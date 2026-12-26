package engine

import (
 "context"
 "crypto/rand"
 "encoding/base64"
 "encoding/hex"
 "encoding/json"
 "fmt"
 "io"
 "net"
 "net/http"
 "net/netip"
 "net/url"
 "strconv"
 "strings"
 "sync"
 "time"
)

type ProxyEndpoint struct { Port int `json:"port"`; Token string `json:"token"` }
type proxyInstance struct { endpoint ProxyEndpoint; server *http.Server; listener net.Listener }
var proxyState struct { sync.Mutex; current *proxyInstance }

func privateAddress(ip netip.Addr)bool{
 if !ip.IsValid(){return true}
 return ip.IsPrivate()||ip.IsLoopback()||ip.IsLinkLocalUnicast()||ip.IsLinkLocalMulticast()||ip.IsUnspecified()||ip.IsMulticast()||ip.Is4In6()&&privateAddress(ip.Unmap())
}
func blockedHost(host string)bool{
 host=strings.TrimSuffix(strings.Trim(host,"[]"),".")
 if strings.EqualFold(host,"localhost")||strings.HasSuffix(strings.ToLower(host),".localhost")||strings.HasSuffix(strings.ToLower(host),".local"){return true}
 if ip,e:=netip.ParseAddr(host);e==nil{return privateAddress(ip)}
 return false
}
func validateUpstream(raw string)(*url.URL,error){
 u,e:=url.Parse(raw);if e!=nil||u.Hostname()==""||(u.Scheme!="http"&&u.Scheme!="https"){return nil,fmt.Errorf("invalid upstream URL")}
 if blockedHost(u.Hostname()){return nil,fmt.Errorf("local upstream addresses are blocked")}
 return u,nil
}
func StartProxy()(ProxyEndpoint,error){
 proxyState.Lock();defer proxyState.Unlock()
 if proxyState.current!=nil{return proxyState.current.endpoint,nil}
 listener,e:=net.Listen("tcp4","127.0.0.1:0");if e!=nil{return ProxyEndpoint{},fmt.Errorf("failed to bind video proxy: %w",e)}
 port:=listener.Addr().(*net.TCPAddr).Port
 tokenBytes:=make([]byte,16);if _,e=rand.Read(tokenBytes);e!=nil{listener.Close();return ProxyEndpoint{},e}
 token:=hex.EncodeToString(tokenBytes)
 endpoint:=ProxyEndpoint{Port:port,Token:token}
 client:=&http.Client{Transport:&http.Transport{Proxy:http.ProxyFromEnvironment,DialContext:(&net.Dialer{Timeout:15*time.Second,KeepAlive:30*time.Second}).DialContext,ForceAttemptHTTP2:true,DisableCompression:true,MaxIdleConns:32,MaxIdleConnsPerHost:4,IdleConnTimeout:30*time.Second},CheckRedirect:func(req *http.Request,via []*http.Request)error{if len(via)>=8{return fmt.Errorf("too many upstream redirects")};if blockedHost(req.URL.Hostname()){return fmt.Errorf("redirect to local address blocked")};return nil}}
 handler:=http.HandlerFunc(func(w http.ResponseWriter,r *http.Request){
  if r.URL.Path!="/stream/"+token{http.NotFound(w,r);return}
  upstream,e:=validateUpstream(r.URL.Query().Get("url"));if e!=nil{http.Error(w,e.Error(),http.StatusBadRequest);return}
  headers:=http.Header{}
  if encoded:=r.URL.Query().Get("headers");encoded!=""{raw,e:=base64.StdEncoding.DecodeString(encoded);if e!=nil{http.Error(w,"invalid headers encoding",400);return};custom:=map[string]string{};if e=json.Unmarshal(raw,&custom);e!=nil{http.Error(w,"invalid headers JSON",400);return};for name,value:=range custom{key:=http.CanonicalHeaderKey(name);switch strings.ToLower(name){case "host","content-length","connection","transfer-encoding","accept-encoding":continue};if key!=""{headers.Set(key,value)}}}
  for _,name:=range []string{"Range","If-Range","If-None-Match","If-Modified-Since"}{if v:=r.Header.Values(name);len(v)>0{headers.Del(name);for _,item:=range v{headers.Add(name,item)}}}
  method:=http.MethodGet;if r.Method==http.MethodHead{method=http.MethodHead}
  var resp *http.Response;var last error
  for attempt:=0;attempt<=2;attempt++{req,e:=http.NewRequestWithContext(r.Context(),method,upstream.String(),nil);if e!=nil{last=e;break};req.Header=headers.Clone();resp,e=client.Do(req);if e==nil{if (resp.StatusCode==408||resp.StatusCode==425||resp.StatusCode==429||resp.StatusCode==500||resp.StatusCode==502||resp.StatusCode==503||resp.StatusCode==504)&&attempt<2{io.Copy(io.Discard,resp.Body);resp.Body.Close();time.Sleep(delay(250,uint32(attempt)));continue};break};last=e;if attempt<2{time.Sleep(delay(250,uint32(attempt)))}}
  if resp==nil{_ = last;http.Error(w,"upstream request failed",http.StatusBadGateway);return};defer resp.Body.Close()
  allowed:=[]string{"Content-Type","Content-Length","Content-Range","Accept-Ranges","ETag","Last-Modified","Cache-Control","Expires","Content-Encoding"}
  for _,name:=range allowed{for _,value:=range resp.Header.Values(name){w.Header().Add(name,value)}}
  w.WriteHeader(resp.StatusCode);if method==http.MethodHead||resp.StatusCode==http.StatusNotModified{return};_,_=io.Copy(w,resp.Body)
 })
 server:=&http.Server{Handler:handler,ReadHeaderTimeout:5*time.Second,IdleTimeout:60*time.Second}
 inst:=&proxyInstance{endpoint:endpoint,server:server,listener:listener};proxyState.current=inst
 go func(){_ = server.Serve(listener)}()
 return endpoint,nil
}
func StopProxy(){proxyState.Lock();inst:=proxyState.current;proxyState.current=nil;proxyState.Unlock();if inst!=nil{ctx,cancel:=context.WithTimeout(context.Background(),time.Second);defer cancel();_ = inst.server.Shutdown(ctx)}}
func ProxyURL(raw string,headers map[string]string,endpoint ProxyEndpoint)(string,error){
 if headers==nil{headers=map[string]string{}};b,e:=json.Marshal(headers);if e!=nil{return "",e}
 u:=url.URL{Scheme:"http",Host:net.JoinHostPort("127.0.0.1",strconv.Itoa(endpoint.Port)),Path:"/stream/"+endpoint.Token}
 q:=u.Query();q.Set("url",raw);q.Set("headers",base64.StdEncoding.EncodeToString(b));u.RawQuery=q.Encode();return u.String(),nil
}
