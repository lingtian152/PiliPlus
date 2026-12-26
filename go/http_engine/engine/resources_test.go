package engine

import (
 "encoding/json"
 "os"
 "path/filepath"
 "testing"
)
func TestCacheMeasureAndClearPreserveExcludedChild(t *testing.T){
 root:=t.TempDir();keep:=filepath.Join(root,"keep");if e:=os.MkdirAll(keep,0755);e!=nil{t.Fatal(e)}
 if e:=os.WriteFile(filepath.Join(root,"a.bin"),[]byte("12345678"),0644);e!=nil{t.Fatal(e)}
 if e:=os.WriteFile(filepath.Join(keep,"b.bin"),[]byte("1234"),0644);e!=nil{t.Fatal(e)}
 nested:=filepath.Join(root,"nested");if e:=os.MkdirAll(nested,0755);e!=nil{t.Fatal(e)}
 if e:=os.WriteFile(filepath.Join(nested,"c.bin"),[]byte("1234567890123456"),0644);e!=nil{t.Fatal(e)}
 input,_:=json.Marshal(cacheSpec{Path:root,Exclude:keep});v,e:=MeasureCacheJSON(string(input));if e!=nil{t.Fatal(e)};if v.(map[string]any)["bytes"]!=int64(24){t.Fatalf("unexpected size %#v",v)}
 if _,e=ClearCacheJSON(string(input));e!=nil{t.Fatal(e)};if _,e=os.Stat(filepath.Join(keep,"b.bin"));e!=nil{t.Fatal("excluded directory was removed")};if _,e=os.Stat(filepath.Join(root,"a.bin"));!os.IsNotExist(e){t.Fatal("cache file remains")};if _,e=os.Stat(nested);!os.IsNotExist(e){t.Fatal("nested cache remains")}
}
func TestCacheMissingDirectoryIsEmpty(t *testing.T){v,e:=MeasureCacheJSON(`{"path":"/this/path/should/not/exist/piliplus"}`);if e!=nil{t.Fatal(e)};if v.(map[string]any)["bytes"]!=int64(0){t.Fatalf("unexpected result %#v",v)}}
func TestBufferedFileWriterCreatesAndAppends(t *testing.T){
 path:=filepath.Join(t.TempDir(),"nested","file.bin");id:=OpenFileWriter(path,false);if id==0{t.Fatal("open failed")};if WriteFileWriter(id,[]byte("hello"))!=0{t.Fatal("write failed")};if CloseFileWriter(id)!=0{t.Fatal("close failed")}
 id=OpenFileWriter(path,true);if id==0{t.Fatal("append open failed")};if WriteFileWriter(id,[]byte(" world"))!=0{t.Fatal("append write failed")};if CloseFileWriter(id)!=0{t.Fatal("append close failed")}
 got,e:=os.ReadFile(path);if e!=nil{t.Fatal(e)};if string(got)!="hello world"{t.Fatalf("got %q",got)}
}
