package main

/*
#include <stdlib.h>
*/
import "C"

import (
	"bufio"
	"bytes"
	"context"
	"crypto/md5"
	"crypto/rand"
	"encoding/base64"
	"encoding/binary"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"math/big"
	"net"
	"net/http"
	"net/url"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"time"
	"unsafe"
)

const maxResponseBytes = 16 << 20
const maxPlayURLBytes = 8 << 20

var (
	clientOnce sync.Once
	httpClient *http.Client
	clientErr error
	writerMu sync.Mutex
	writers = map[unsafe.Pointer]*bufio.Writer{}
	proxyMu sync.Mutex
	proxyServer *http.Server
	proxyListener net.Listener
	proxyToken string
)

func getClient() (*http.Client, error) {
	clientOnce.Do(func() {
		transport := http.DefaultTransport.(*http.Transport).Clone()
		transport.MaxIdleConns = 32
		transport.MaxIdleConnsPerHost = 2
		transport.IdleConnTimeout = 30 * time.Second
		transport.TLSHandshakeTimeout = 10 * time.Second
		transport.ResponseHeaderTimeout = 30 * time.Second
		httpClient = &http.Client{Transport: transport, CheckRedirect: func(req *http.Request, via []*http.Request) error {
			if len(via) >= 10 { return errors.New("stopped after 10 redirects") }
			return nil
		}}
	})
	return httpClient, clientErr
}

type requestSpec struct {
	Method string `json:"method"`
	URL string `json:"url"`
	Headers map[string]string `json:"headers"`
	Query map[string]interface{} `json:"query"`
	Body interface{} `json:"body"`
	TimeoutMS int64 `json:"timeout_ms"`
	RetryCount int `json:"retry_count"`
	RetryDelayMS int64 `json:"retry_delay_ms"`
}

type responseData struct {
	Status int `json:"status"`
	URL string `json:"url"`
	Headers map[string]string `json:"headers"`
	BodyBase64 string `json:"body_base64"`
}

func jsonError(err error) []byte {
	b, _ := json.Marshal(map[string]interface{}{"error": err.Error()})
	return b
}
func parseSpec(input *C.char) (requestSpec, error) {
	var spec requestSpec
	if input == nil { return spec, errors.New("request is null") }
	if err := json.Unmarshal([]byte(C.GoString(input)), &spec); err != nil { return spec, err }
	if spec.URL == "" { return spec, errors.New("url is required") }
	if spec.Method == "" { spec.Method = http.MethodGet }
	return spec, nil
}
func executeRequest(spec requestSpec, limit int64) ([]byte, error) {
	u, err := url.Parse(spec.URL); if err != nil || (u.Scheme != "http" && u.Scheme != "https") || u.Host == "" { return nil, errors.New("invalid HTTP URL") }
	q := u.Query()
	for k, v := range spec.Query { if v != nil { q.Set(k, fmt.Sprint(v)) } }
	u.RawQuery = q.Encode()
	var body io.Reader
	if spec.Body != nil { b, e := json.Marshal(spec.Body); if e != nil { return nil, e }; body = bytes.NewReader(b) }
	timeout := time.Duration(spec.TimeoutMS) * time.Millisecond
	if timeout <= 0 { timeout = 30*time.Second }
	ctx, cancel := context.WithTimeout(context.Background(), timeout); defer cancel()
	req, err := http.NewRequestWithContext(ctx, strings.ToUpper(spec.Method), u.String(), body); if err != nil { return nil, err }
	for k,v := range spec.Headers { req.Header.Set(k,v) }
	if spec.Body != nil && req.Header.Get("Content-Type") == "" { req.Header.Set("Content-Type","application/json") }
	c, err := getClient(); if err != nil { return nil, err }
	retries := spec.RetryCount; if retries < 0 { retries = 0 }; if retries > 5 { retries = 5 }
	delay := spec.RetryDelayMS; if delay <= 0 { delay = 250 }
	var last error
	for attempt:=0; attempt<=retries; attempt++ {
		resp, e := c.Do(req)
		if e != nil {
			last=e
			if attempt < retries && (isTemporary(e) || errors.Is(e, context.DeadlineExceeded)) { time.Sleep(time.Duration(delay)*time.Millisecond*time.Duration(1<<min(attempt,4))); continue }
			return nil, fmt.Errorf("HTTP request failed: %w",e)
		}
		if int64(resp.ContentLength)>limit { resp.Body.Close(); return nil, fmt.Errorf("HTTP response exceeds the %d-byte limit",limit) }
		data,e:=io.ReadAll(io.LimitReader(resp.Body,limit+1)); resp.Body.Close()
		if e!=nil { last=e; if attempt<retries { time.Sleep(time.Duration(delay)*time.Millisecond*time.Duration(1<<min(attempt,4))); continue }; return nil,e }
		if int64(len(data))>limit { return nil,fmt.Errorf("HTTP response exceeds the %d-byte limit",limit) }
		if isTransient(resp.StatusCode) && attempt<retries { time.Sleep(time.Duration(delay)*time.Millisecond*time.Duration(1<<min(attempt,4))); continue }
		headers:=map[string]string{}; for k,vs:=range resp.Header { headers[strings.ToLower(k)]=strings.Join(vs,", ") }
		out:=responseData{Status:resp.StatusCode,URL:resp.Request.URL.String(),Headers:headers,BodyBase64:base64.StdEncoding.EncodeToString(data)}
		return json.Marshal(out)
	}
	if last==nil { last=errors.New("request failed") }; return nil,last
}
func isTransient(code int) bool { switch code {case 408,425,429,500,502,503,504:return true};return false }
func isTemporary(err error) bool { var ne net.Error; return errors.As(err,&ne) && (ne.Timeout()||ne.Temporary()) }

func allocCString(data []byte) *C.char { return C.CString(string(data)) }

//export pili_http_engine_init
func pili_http_engine_init() C.int { if _,err:=getClient();err!=nil{return -1};return 0 }

//export pili_http_string_free
func pili_http_string_free(value *C.char) { if value!=nil { C.free(unsafe.Pointer(value)) } }

//export pili_http_request
func pili_http_request(input *C.char) *C.char {
	spec,err:=parseSpec(input); if err!=nil{return allocCString(jsonError(err))}
	data,err:=executeRequest(spec,maxResponseBytes); if err!=nil{return allocCString(jsonError(err))}
	return allocCString(data)
}

//export pili_http_request_binary
func pili_http_request_binary(input *C.char, outLen *C.size_t) *C.uchar {
	if outLen==nil{return nil}
	spec,err:=parseSpec(input); var payload []byte
	if err!=nil { payload=jsonError(err) } else { payload,err=executeRequest(spec,maxResponseBytes); if err!=nil{payload=jsonError(err)} }
	var meta map[string]interface{}
	_ = json.Unmarshal(payload,&meta)
	// The binary ABI is [4-byte little-endian metadata length][JSON metadata][raw body].
	if _,ok:=meta["body_base64"]; !ok { out:=C.CBytes(payload); *outLen=C.size_t(len(payload)); return (*C.uchar)(out) }
	raw,_:=base64.StdEncoding.DecodeString(fmt.Sprint(meta["body_base64"]))
	delete(meta,"body_base64"); m,_:=json.Marshal(meta)
	buf:=make([]byte,4+len(m)+len(raw)); binary.LittleEndian.PutUint32(buf,uint32(len(m))); copy(buf[4:],m); copy(buf[4+len(m):],raw)
	out:=C.CBytes(buf); *outLen=C.size_t(len(buf)); return (*C.uchar)(out)
}

//export pili_http_bytes_free
func pili_http_bytes_free(data *C.uchar, _ C.size_t) { if data!=nil { C.free(unsafe.Pointer(data)) } }

func queryValue(v interface{}) string { switch x:=v.(type) {case string:return x;case nil:return "";default:return fmt.Sprint(x)} }
func randomDM(n int) string {
	const chars="0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"
	var b strings.Builder
	for i:=0;i<n;i++ { x,_:=rand.Int(rand.Reader,big.NewInt(int64(len(chars)))); b.WriteByte(chars[x.Int64()]) }
	return b.String()
}
func encodeWBI(s string) string { r:=url.QueryEscape(s); r=strings.ReplaceAll(r,"+","%20"); for _,p:=range []string{"!","'","(",")","*"} { r=strings.ReplaceAll(r,p,fmt.Sprintf("%%%02X",p[0])) }; return r }

//export pili_http_video_url
func pili_http_video_url(input *C.char) *C.char {
	var spec struct { URL string `json:"url"`; Params map[string]interface{} `json:"params"`; MixinKey string `json:"mixin_key"`; Headers map[string]string `json:"headers"`; TimeoutMS int64 `json:"timeout_ms"`; RetryCount int `json:"retry_count"`; RetryDelayMS int64 `json:"retry_delay_ms"` }
	if input==nil{return allocCString(jsonError(errors.New("request is null")))}
	if err:=json.Unmarshal([]byte(C.GoString(input)),&spec);err!=nil{return allocCString(jsonError(err))}
	if spec.MixinKey=="" { return allocCString(jsonError(errors.New("invalid WBI mixin key"))) }
	params:=map[string]string{}
	for k,v:=range spec.Params { if v!=nil { params[k]=queryValue(v) } }
	params["dm_img_str"]=randomDM(16); params["dm_cover_img_str"]=randomDM(32); params["dm_img_list"]="[]"; params["dm_img_inter"]="{\"ds\":[],\"wh\":[0,0,0],\"of\":[0,0,0]}"
	params["wts"]=strconv.FormatInt(time.Now().Unix(),10)
	keys:=make([]string,0,len(params));for k:=range params{keys=append(keys,k)}; sortStrings(keys)
	parts:=make([]string,0,len(keys));for _,k:=range keys{v:=strings.NewReplacer("!","","'","","(","",")","","*","").Replace(params[k]);parts=append(parts,encodeWBI(k)+"="+encodeWBI(v))}
	sum:=md5.Sum([]byte(strings.Join(parts,"&")+spec.MixinKey));params["w_rid"]=hex.EncodeToString(sum[:])
	q:=url.Values{};for k,v:=range params{q.Set(k,v)}
	spec2:=requestSpec{Method:"GET",URL:spec.URL,Headers:spec.Headers,TimeoutMS:spec.TimeoutMS,RetryCount:spec.RetryCount,RetryDelayMS:spec.RetryDelayMS}
	u,e:=url.Parse(spec2.URL);if e!=nil{return allocCString(jsonError(e))};u.RawQuery=q.Encode();spec2.URL=u.String()
	raw,e:=executeRequest(spec2,maxPlayURLBytes);if e!=nil{return allocCString(jsonError(e))}
	var resp map[string]interface{};_ = json.Unmarshal(raw,&resp)
	body,_:=base64.StdEncoding.DecodeString(fmt.Sprint(resp["body_base64"]))
	var api interface{};if len(body)>3 && bytes.HasPrefix(body,[]byte{0xef,0xbb,0xbf}){body=body[3:]}
	if e=json.Unmarshal(body,&api);e!=nil{return allocCString(jsonError(fmt.Errorf("invalid play URL JSON response: %w",e)))}
	// Recover Set-Cookie values from the response by issuing through the common transport is handled by request metadata in the next compatibility increment.
	out,_:=json.Marshal(map[string]interface{}{"status":resp["status"],"url":resp["url"],"set_cookie":[]string{},"body":api})
	return allocCString(out)
}
func sortStrings(s []string){for i:=1;i<len(s);i++{for j:=i;j>0&&s[j]<s[j-1];j--{s[j],s[j-1]=s[j-1],s[j]}}}

//export pili_danmaku_select_track
func pili_danmaku_select_track(input *C.char) C.int {
	var s struct { Tracks []*struct{X float64 `json:"x"`;Width float64 `json:"width"`} `json:"tracks"`; ViewWidth float64 `json:"view_width"`; NewWidth float64 `json:"new_width"`; Fixed bool `json:"fixed_velocity"` }
	if input==nil||json.Unmarshal([]byte(C.GoString(input)),&s)!=nil||s.ViewWidth<=0||s.NewWidth<=0{return -1}
	for i,t:=range s.Tracks { if t==nil{return C.int(i)};right:=t.X+t.Width;if s.ViewWidth<right{continue};if !s.Fixed&&t.Width<s.NewWidth&&right*s.NewWidth>s.ViewWidth*(s.ViewWidth-t.X){continue};return C.int(i) };return -1
}

//export pili_cache_measure
func pili_cache_measure(input *C.char) *C.char {
	var s struct{Path string `json:"path"`;Exclude string `json:"exclude"`};if input==nil||json.Unmarshal([]byte(C.GoString(input)),&s)!=nil{return allocCString(jsonError(errors.New("invalid cache request")))}
	var total int64;err:=filepath.WalkDir(s.Path,func(p string,d os.DirEntry,e error)error{if e!=nil{return e};if p==s.Path{return nil};if filepath.Dir(p)==s.Path&&s.Exclude!=""{a,_:=filepath.Abs(p);b,_:=filepath.Abs(s.Exclude);if a==b{return filepath.SkipDir}};if !d.IsDir(){info,e:=d.Info();if e!=nil{return e};total+=info.Size()};return nil})
	if os.IsNotExist(err){err=nil};if err!=nil{return allocCString(jsonError(err))};b,_:=json.Marshal(map[string]int64{"bytes":total});return allocCString(b)
}

//export pili_cache_clear
func pili_cache_clear(input *C.char) *C.char {
	var s struct{Path string `json:"path"`;Exclude string `json:"exclude"`};if input==nil||json.Unmarshal([]byte(C.GoString(input)),&s)!=nil{return allocCString(jsonError(errors.New("invalid cache request")))}
	entries,err:=os.ReadDir(s.Path);if os.IsNotExist(err){err=nil};if err==nil{for _,e:=range entries{p:=filepath.Join(s.Path,e.Name());a,_:=filepath.Abs(p);b,_:=filepath.Abs(s.Exclude);if s.Exclude!=""&&a==b{continue};if e.IsDir(){err=os.RemoveAll(p)}else{err=os.Remove(p)};if err!=nil{break}}}
	if err!=nil{return allocCString(jsonError(err))};return allocCString([]byte("{\"ok\":true}"))
}

//export pili_file_writer_open
func pili_file_writer_open(path *C.char, appendMode C.int) unsafe.Pointer {
	if path==nil{return nil};p:=C.GoString(path);if err:=os.MkdirAll(filepath.Dir(p),0755);err!=nil{return nil}
	flags:=os.O_CREATE|os.O_WRONLY;if appendMode!=0{flags|=os.O_APPEND}else{flags|=os.O_TRUNC}
	f,err:=os.OpenFile(p,flags,0644);if err!=nil{return nil}
	token:=C.malloc(1);if token==nil{f.Close();return nil}
	writerMu.Lock();writers[token]=bufio.NewWriterSize(f,64*1024);writerMu.Unlock();return token
}

//export pili_file_writer_write
func pili_file_writer_write(handle unsafe.Pointer,data *C.uchar,n C.size_t) C.int {
	if handle==nil||(data==nil&&n>0){return -1};writerMu.Lock();defer writerMu.Unlock();w:=writers[handle];if w==nil{return -1}
	if n==0{return 0};b:=C.GoBytes(unsafe.Pointer(data),C.int(n));if _,err:=w.Write(b);err!=nil{return -1};return 0
}

//export pili_file_writer_close
func pili_file_writer_close(handle unsafe.Pointer) C.int {
	if handle==nil{return 0};writerMu.Lock();w:=writers[handle];delete(writers,handle);writerMu.Unlock();if w==nil{return -1};err:=w.Flush();if c,ok:=w.Writer.(*os.File);ok{if e:=c.Close();err==nil{err=e}};C.free(handle);if err!=nil{return -1};return 0
}

func privateHost(host string) bool { ip:=net.ParseIP(host);return ip!=nil&&(ip.IsLoopback()||ip.IsPrivate()||ip.IsLinkLocalUnicast()||ip.IsLinkLocalMulticast()||ip.IsUnspecified()) }
func proxyHandler(w http.ResponseWriter,r *http.Request) {
	if r.URL.Path!="/stream/"+proxyToken { http.NotFound(w,r);return }
	raw:=r.URL.Query().Get("url");u,e:=url.Parse(raw);if e!=nil||(u.Scheme!="http"&&u.Scheme!="https")||u.Host==""||privateHost(u.Hostname()){http.Error(w,"invalid upstream URL",http.StatusBadRequest);return}
	headers:=http.Header{};if encoded:=r.URL.Query().Get("headers");encoded!=""{b,e:=base64.StdEncoding.DecodeString(encoded);if e!=nil{http.Error(w,"invalid headers",400);return};var h map[string]string;if json.Unmarshal(b,&h)!=nil{http.Error(w,"invalid headers",400);return};for k,v:=range h{headers.Set(k,v)}}
	for _,k:=range []string{"Range","If-Range","If-None-Match","If-Modified-Since"}{if v:=r.Header.Get(k);v!=""{headers.Set(k,v)}}
	for _,k:=range []string{"Range","If-Range","If-None-Match","If-Modified-Since"}{if v:=r.Header.Get(k);v!=""{headers.Set(k,v)}}
	req,e:=http.NewRequestWithContext(r.Context(),http.MethodGet,u.String(),nil);if e!=nil{http.Error(w,"invalid request",400);return};req.Header=headers
	c,_:=getClient();resp,e:=c.Do(req);if e!=nil{http.Error(w,"upstream request failed",http.StatusBadGateway);return};defer resp.Body.Close()
	for _,k:=range []string{"Content-Type","Content-Length","Content-Range","Accept-Ranges","ETag","Last-Modified","Cache-Control","Expires"}{if v:=resp.Header.Get(k);v!=""{w.Header().Set(k,v)}}
	w.WriteHeader(resp.StatusCode);_,_=io.Copy(w,resp.Body)
}

//export pili_http_proxy_start
func pili_http_proxy_start() *C.char {
	proxyMu.Lock();defer proxyMu.Unlock();if proxyServer!=nil{b,_:=json.Marshal(map[string]interface{}{"port":proxyListener.Addr().(*net.TCPAddr).Port,"token":proxyToken});return allocCString(b)}
	token:=make([]byte,24);if _,e:=rand.Read(token);e!=nil{return allocCString(jsonError(e))};proxyToken=hex.EncodeToString(token)
	ln,e:=net.Listen("tcp","127.0.0.1:0");if e!=nil{return allocCString(jsonError(e))}
	proxyListener=ln;proxyServer=&http.Server{Handler:http.HandlerFunc(proxyHandler),ReadHeaderTimeout:5*time.Second}
	go func(){_ = proxyServer.Serve(ln)}()
	b,_:=json.Marshal(map[string]interface{}{"port":ln.Addr().(*net.TCPAddr).Port,"token":proxyToken});return allocCString(b)
}

//export pili_http_proxy_stop
func pili_http_proxy_stop() { proxyMu.Lock();defer proxyMu.Unlock();if proxyServer!=nil{ctx,cancel:=context.WithTimeout(context.Background(),2*time.Second);defer cancel();_ = proxyServer.Shutdown(ctx);proxyServer=nil;proxyListener=nil;proxyToken=""} }

func main() {}
