package engine

import (
 "bytes"
 "crypto/md5"
 "crypto/rand"
 "encoding/base64"
 "encoding/hex"
 "encoding/json"
 "fmt"
 "io"
 "math"
 "net"
 "net/http"
 "net/url"
 "sort"
 "strings"
 "time"
)

const maxHTTPResponseBytes=16<<20
const maxPlayURLResponseBytes=8<<20
var sharedHTTPTransport=func()*http.Transport{t:=http.DefaultTransport.(*http.Transport).Clone();t.DialContext=(&net.Dialer{Timeout:10*time.Second,KeepAlive:30*time.Second}).DialContext;t.TLSHandshakeTimeout=10*time.Second;t.MaxIdleConns=32;t.MaxIdleConnsPerHost=4;t.IdleConnTimeout=30*time.Second;return t}()

type RequestSpec struct {
 Method string `json:"method"`
 URL string `json:"url"`
 Headers map[string]string `json:"headers"`
 Query any `json:"query"`
 Body any `json:"body"`
 TimeoutMS uint64 `json:"timeout_ms"`
 RetryCount uint32 `json:"retry_count"`
 RetryDelayMS uint64 `json:"retry_delay_ms"`
}
type HTTPResponse struct { Status int `json:"status"`; URL string `json:"url"`; Headers map[string]string `json:"headers"`; BodyBase64 string `json:"body_base64"`; Body []byte `json:"-"` }
type VideoURLSpec struct {
 URL string `json:"url"`
 Params map[string]any `json:"params"`
 MixinKey string `json:"mixin_key"`
 Headers map[string]string `json:"headers"`
 TimeoutMS uint64 `json:"timeout_ms"`
 RetryCount uint32 `json:"retry_count"`
 RetryDelayMS uint64 `json:"retry_delay_ms"`
}
func defaults(s *RequestSpec, raw map[string]json.RawMessage){if _,ok:=raw["timeout_ms"];!ok{s.TimeoutMS=30000};if _,ok:=raw["retry_count"];!ok{s.RetryCount=2};if _,ok:=raw["retry_delay_ms"];!ok{s.RetryDelayMS=250};if s.Headers==nil{s.Headers=map[string]string{}}}
func transient(status int)bool{switch status{case 408,425,429,500,502,503,504:return true};return false}
func delay(base uint64,attempt uint32)time.Duration{shift:=attempt;if shift>4{shift=4};factor:=uint64(1)<<shift;if base>4000/factor{return 4*time.Second};return time.Duration(base*factor)*time.Millisecond}
func timeoutDuration(ms uint64)time.Duration{if ms==0{ms=1};max:=uint64(math.MaxInt64/int64(time.Millisecond));if ms>max{ms=max};return time.Duration(ms)*time.Millisecond}
func retryable(method string)bool{switch method{case "GET","HEAD","OPTIONS","PUT","DELETE":return true};return false}
func readLimited(r io.Reader,limit int64)([]byte,error){b,e:=io.ReadAll(io.LimitReader(r,limit+1));if e!=nil{return nil,fmt.Errorf("failed to read HTTP response body: %w",e)};if int64(len(b))>limit{return nil,fmt.Errorf("HTTP response exceeds the %d-byte limit",limit)};return b,nil}
func requestOnce(client *http.Client,s RequestSpec)(*http.Response,[]byte,error){
 var body io.Reader
 if s.Body!=nil{b,e:=json.Marshal(s.Body);if e!=nil{return nil,nil,e};body=bytes.NewReader(b)}
 req,e:=http.NewRequest(strings.ToUpper(strings.TrimSpace(s.Method)),s.URL,body);if e!=nil{return nil,nil,fmt.Errorf("invalid HTTP request: %w",e)}
 for k,v:=range s.Headers{req.Header.Set(k,v)}
 if s.Body!=nil&&req.Header.Get("Content-Type")==""{req.Header.Set("Content-Type","application/json")}
 if s.Query!=nil {u:=*req.URL;q:=u.Query();switch v:=s.Query.(type){case map[string]any:for k,x:=range v{q.Add(k,queryString(x))};case map[string]string:for k,x:=range v{q.Add(k,x)}};u.RawQuery=q.Encode();req.URL=&u}
 resp,e:=client.Do(req);if e!=nil{return nil,nil,fmt.Errorf("request failed: %w",e)}
 data,e:=readLimited(resp.Body,maxHTTPResponseBytes);resp.Body.Close();if e!=nil{return resp,nil,e};return resp,data,nil
}
func queryString(v any)string{switch x:=v.(type){case string:return x;case nil:return "";default:b,_:=json.Marshal(x);return string(b)}}
func ExecuteRequestJSON(input string)(any,error){
 var s RequestSpec;var raw map[string]json.RawMessage;if e:=json.Unmarshal([]byte(input),&s);e!=nil{return nil,fmt.Errorf("invalid request JSON: %w",e)};if e:=json.Unmarshal([]byte(input),&raw);e!=nil{return nil,e};defaults(&s,raw)
 s.Method=strings.ToUpper(strings.TrimSpace(s.Method));if s.Method==""||s.URL==""{return nil,fmt.Errorf("method and URL are required")}
 client:=&http.Client{Transport:sharedHTTPTransport,Timeout:timeoutDuration(s.TimeoutMS),CheckRedirect:func(req *http.Request,via []*http.Request)error{if len(via)>=10{return fmt.Errorf("stopped after 10 redirects")};return nil}}
 max:=s.RetryCount;if max>5{max=5};var last error
 for attempt:=uint32(0);attempt<=max;attempt++{resp,body,e:=requestOnce(client,s);last=e
  if e!=nil {if retryable(s.Method)&&attempt<max&&!strings.Contains(e.Error(),"exceeds the"){time.Sleep(delay(s.RetryDelayMS,attempt));continue};return nil,e}
  if retryable(s.Method)&&transient(resp.StatusCode)&&attempt<max{time.Sleep(delay(s.RetryDelayMS,attempt));continue}
  headers:=map[string]string{};for k,v:=range resp.Header{headers[strings.ToLower(k)]=strings.Join(v,", ")}
  return HTTPResponse{Status:resp.StatusCode,URL:resp.Request.URL.String(),Headers:headers,BodyBase64:base64.StdEncoding.EncodeToString(body),Body:body},nil
 };return nil,last
}
func randomDMString(min,max int)(string,error){var b [1]byte;if _,e:=rand.Read(b[:]);e!=nil{return "",e};n:=min+int(b[0])%(max-min+1);raw:=make([]byte,n);if _,e:=rand.Read(raw);e!=nil{return "",e};for i:=range raw{raw[i]=0x26+raw[i]%0x59};v:=base64.StdEncoding.EncodeToString(raw);if len(v)>2{v=v[:len(v)-2]}else{v=""};return v,nil}
func encodeComponent(s string,filter bool)string{var b strings.Builder;const hexchars="0123456789ABCDEF";for i:=0;i<len(s);i++{c:=s[i];if (c>='a'&&c<='z')||(c>='A'&&c<='Z')||(c>='0'&&c<='9')||strings.ContainsRune("-_.~",rune(c)){b.WriteByte(c)}else if filter&&strings.ContainsRune("!'()*",rune(c)){}else{b.WriteByte('%');b.WriteByte(hexchars[c>>4]);b.WriteByte(hexchars[c&15])}};return b.String()}
func canonicalQuery(params map[string]string)string{keys:=make([]string,0,len(params));for k:=range params{keys=append(keys,k)};sort.Strings(keys);var parts []string;for _,k:=range keys{parts=append(parts,encodeComponent(k,false)+"="+encodeComponent(params[k],true))};return strings.Join(parts,"&")}
func VideoURLJSON(input string)(any,error){
 if e:=requireJSONFields(input,"url","params","mixin_key");e!=nil{return nil,fmt.Errorf("invalid video URL JSON: %w",e)};var s VideoURLSpec;var raw map[string]json.RawMessage;if e:=json.Unmarshal([]byte(input),&s);e!=nil{return nil,fmt.Errorf("invalid video URL JSON: %w",e)};if e:=json.Unmarshal([]byte(input),&raw);e!=nil{return nil,e};if _,ok:=raw["timeout_ms"];!ok{s.TimeoutMS=30000};if s.MixinKey==""{return nil,fmt.Errorf("invalid WBI mixin key")}
 params:=map[string]string{};for k,v:=range s.Params{if v!=nil{params[k]=queryString(v)}}
 dm,e:=randomDMString(16,64);if e!=nil{return nil,e};cover,e:=randomDMString(32,128);if e!=nil{return nil,e}
 params["dm_img_str"]=dm;params["dm_cover_img_str"]=cover;params["dm_img_list"]="[]";params["dm_img_inter"]=`{"ds":[],"wh":[0,0,0],"of":[0,0,0]}`;params["wts"]=fmt.Sprint(time.Now().Unix())
 sum:=md5.Sum([]byte(canonicalQuery(params)+s.MixinKey));params["w_rid"]=hex.EncodeToString(sum[:])
 u,e:=url.Parse(s.URL);if e!=nil{return nil,fmt.Errorf("invalid URL: %w",e)};q:=u.Query();for k,v:=range params{q.Add(k,v)};u.RawQuery=q.Encode()
 req:=RequestSpec{Method:"GET",URL:u.String(),Headers:s.Headers,TimeoutMS:s.TimeoutMS,RetryCount:s.RetryCount,RetryDelayMS:s.RetryDelayMS}
 // Play URL defaults intentionally match the Rust ABI: no retry unless requested.
 client:=&http.Client{Transport:sharedHTTPTransport,Timeout:timeoutDuration(req.TimeoutMS)};if req.Headers==nil{req.Headers=map[string]string{}}
 max:=req.RetryCount;if max>5{max=5};var last error
 for attempt:=uint32(0);attempt<=max;attempt++{r,e:=http.NewRequest("GET",req.URL,nil);if e!=nil{return nil,e};for k,v:=range req.Headers{r.Header.Set(k,v)};resp,e:=client.Do(r);if e!=nil{last=fmt.Errorf("play URL request failed: %w",e);if attempt<max{time.Sleep(delay(req.RetryDelayMS,attempt));continue};return nil,last}
  cookies:=append([]string(nil),resp.Header.Values("Set-Cookie")...);body,e:=readLimited(resp.Body,maxPlayURLResponseBytes);resp.Body.Close();if e!=nil{last=e;if attempt<max&&!strings.Contains(e.Error(),"exceeds the"){time.Sleep(delay(req.RetryDelayMS,attempt));continue};return nil,e}
  if transient(resp.StatusCode)&&attempt<max{time.Sleep(delay(req.RetryDelayMS,attempt));continue};body=bytes.TrimPrefix(body,[]byte{0xef,0xbb,0xbf});var parsed any;if e=json.Unmarshal(body,&parsed);e!=nil{return nil,fmt.Errorf("invalid play URL JSON response: %w",e)}
  return map[string]any{"status":resp.StatusCode,"url":resp.Request.URL.String(),"set_cookie":cookies,"body":parsed},nil
 };return nil,last
}
var _=math.MaxInt
