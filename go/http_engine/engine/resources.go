package engine

import (
 "bufio"
 "encoding/json"
 "fmt"
 "io"
 "os"
 "path/filepath"
 "sync"
 "sync/atomic"
)

type cacheSpec struct { Path string `json:"path"`; Exclude string `json:"exclude"` }
func canonicalOrRaw(path string)string{if path==""{return ""};v,e:=filepath.EvalSymlinks(path);if e==nil{return v};return path}
func excludedChild(child,excluded string)bool{if excluded==""{return false};return child==excluded||canonicalOrRaw(child)==canonicalOrRaw(excluded)}
func MeasureCacheJSON(input string)(any,error){
 if e:=requireJSONFields(input,"path");e!=nil{return nil,fmt.Errorf("invalid cache measure JSON: %w",e)};var s cacheSpec;if e:=json.Unmarshal([]byte(input),&s);e!=nil{return nil,fmt.Errorf("invalid cache measure JSON: %w",e)}
 info,e:=os.Stat(s.Path);if os.IsNotExist(e){return map[string]any{"bytes":int64(0)},nil};if e!=nil{return nil,fmt.Errorf("cannot inspect %s: %w",s.Path,e)};if !info.IsDir(){return nil,fmt.Errorf("cannot read %s: not a directory",s.Path)}
 var total int64;pending:=[]string{s.Path}
 for len(pending)>0{dir:=pending[len(pending)-1];pending=pending[:len(pending)-1];entries,e:=os.ReadDir(dir);if e!=nil{return nil,fmt.Errorf("cannot read %s: %w",dir,e)}
  for _,entry:=range entries{child:=filepath.Join(dir,entry.Name());if dir==s.Path&&excludedChild(child,s.Exclude){continue};info,e:=os.Lstat(child);if e!=nil{return nil,fmt.Errorf("cannot inspect %s: %w",child,e)};if info.Mode()&os.ModeSymlink!=0{continue};if info.IsDir(){pending=append(pending,child)}else if info.Mode().IsRegular(){total+=info.Size()}}
 }
 return map[string]any{"bytes":total},nil
}
func ClearCacheJSON(input string)(any,error){
 if e:=requireJSONFields(input,"path");e!=nil{return nil,fmt.Errorf("invalid cache clear JSON: %w",e)};var s cacheSpec;if e:=json.Unmarshal([]byte(input),&s);e!=nil{return nil,fmt.Errorf("invalid cache clear JSON: %w",e)}
 entries,e:=os.ReadDir(s.Path);if os.IsNotExist(e){return map[string]any{"ok":true},nil};if e!=nil{return nil,fmt.Errorf("cannot read %s: %w",s.Path,e)}
 for _,entry:=range entries{child:=filepath.Join(s.Path,entry.Name());if excludedChild(child,s.Exclude){continue};info,e:=os.Lstat(child);if e!=nil{return nil,fmt.Errorf("cannot inspect %s: %w",child,e)};if info.Mode()&os.ModeSymlink!=0{continue};if info.IsDir(){e=os.RemoveAll(child)}else{e=os.Remove(child)};if e!=nil{return nil,fmt.Errorf("cannot remove %s: %w",child,e)}}
 return map[string]any{"ok":true},nil
}

type writerEntry struct{file *os.File;writer *bufio.Writer}
var writerState struct{sync.Mutex;items map[uint64]*writerEntry}
var nextWriterID atomic.Uint64
func init(){writerState.items=make(map[uint64]*writerEntry)}
func OpenFileWriter(path string,appendMode bool)uint64{
 if path==""{return 0};parent:=filepath.Dir(path);if parent!="."&&parent!=""{if e:=os.MkdirAll(parent,0755);e!=nil{return 0}}
 flags:=os.O_CREATE|os.O_WRONLY;if appendMode{flags|=os.O_APPEND}else{flags|=os.O_TRUNC}
 file,e:=os.OpenFile(path,flags,0644);if e!=nil{return 0}
 handle:=nextWriterID.Add(1);writerState.Lock();writerState.items[handle]=&writerEntry{file:file,writer:bufio.NewWriterSize(file,64*1024)};writerState.Unlock();return handle
}
func WriteFileWriter(handle uint64,data []byte)int{
 if handle==0{return -1};writerState.Lock();defer writerState.Unlock();entry:=writerState.items[handle];if entry==nil{return -1};if e:=writeAll(entry.writer,data);e!=nil{return -1};return 0
}
func writeAll(w io.Writer,data []byte)error{for len(data)>0{n,e:=w.Write(data);if e!=nil{return e};if n==0{return io.ErrShortWrite};data=data[n:]};return nil}
func CloseFileWriter(handle uint64)int{
 if handle==0{return 0};writerState.Lock();entry:=writerState.items[handle];delete(writerState.items,handle);writerState.Unlock();if entry==nil{return -1}
 result:=0;if e:=entry.writer.Flush();e!=nil{result=-1};if e:=entry.file.Close();e!=nil{result=-1};return result
}
