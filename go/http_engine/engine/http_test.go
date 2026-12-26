package engine
import("crypto/md5";"encoding/base64";"encoding/hex";"encoding/json";"net/http";"net/http/httptest";"testing")
func TestRequestDefaultsAndRetryHelpers(t *testing.T){
 var s RequestSpec;var raw map[string]json.RawMessage;_ = json.Unmarshal([]byte(`{"method":"GET","url":"https://example.test"}`),&s);_ = json.Unmarshal([]byte(`{"method":"GET","url":"https://example.test"}`),&raw);defaults(&s,raw)
 if s.TimeoutMS!=30000||s.RetryCount!=2||s.RetryDelayMS!=250{t.Fatalf("defaults %#v",s)}
 var explicit RequestSpec;var explicitRaw map[string]json.RawMessage;_ = json.Unmarshal([]byte(`{"method":"GET","url":"https://example.test","retry_count":0}`),&explicit);_ = json.Unmarshal([]byte(`{"method":"GET","url":"https://example.test","retry_count":0}`),&explicitRaw);defaults(&explicit,explicitRaw);if explicit.RetryCount!=0{t.Fatal("explicit zero retry count was overwritten")}
 if !transient(503)||transient(404)||!retryable("GET")||retryable("POST"){t.Fatal("retry policy mismatch")}
}
func TestWBIQueryEncoding(t *testing.T){p:=map[string]string{"foo":"a!'()* b","z":"1"};if got:=canonicalQuery(p);got!="foo=a%20b&z=1"{t.Fatalf("canonical query %s",got)}}
func TestHTTPRequestAndResponseBody(t *testing.T){
 server:=httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter,r *http.Request){if r.URL.Query().Get("q")!="hello world"{t.Errorf("query not applied: %s",r.URL.RawQuery)};if r.Header.Get("X-Test")!="ok"{t.Error("header missing")};w.Header().Set("X-Reply","yes");w.WriteHeader(http.StatusCreated);_,_=w.Write([]byte("binary\x00body"))}));defer server.Close()
 input:=`{"method":"GET","url":"`+server.URL+`","headers":{"X-Test":"ok"},"query":{"q":"hello world"},"retry_count":0}`
 v,e:=ExecuteRequestJSON(input);if e!=nil{t.Fatal(e)};got:=v.(HTTPResponse);if got.Status!=201||got.Headers["x-reply"]!="yes"{t.Fatalf("response %#v",got)};decoded,e:=base64.StdEncoding.DecodeString(got.BodyBase64);if e!=nil{t.Fatal(e)};if string(decoded)!="binary\x00body"{t.Fatalf("body %q",decoded)}
}
func TestHTTPResponseShape(t *testing.T){v:=HTTPResponse{Status:200,URL:"https://example.test",Headers:map[string]string{},BodyBase64:base64.StdEncoding.EncodeToString([]byte("ok"))};b,_:=json.Marshal(v);if string(b)==""{t.Fatal("empty response")}}

func TestVideoURLSigningAndRawCookies(t *testing.T){
 const mixin="test-mixin-key"
 server:=httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter,r *http.Request){
  q:=r.URL.Query();signature:=q.Get("w_rid");q.Del("w_rid");params:=map[string]string{};for k,values:=range q{if len(values)>0{params[k]=values[0]}}
  sum:=md5.Sum([]byte(canonicalQuery(params)+mixin));if signature!=hex.EncodeToString(sum[:]){t.Errorf("invalid WBI signature: %s",signature)}
  if q.Get("dm_img_list")!="[]"||q.Get("dm_img_inter")==""||q.Get("wts")==""{t.Error("missing WBI dm parameters")}
  w.Header().Add("Set-Cookie","sid=abc; Path=/; HttpOnly");w.Header().Set("Content-Type","application/json");_,_=w.Write([]byte(`{"code":0,"data":{"ok":true}}`))
 }));defer server.Close()
 input:=`{"url":"`+server.URL+`","params":{"foo":"bar"},"mixin_key":"`+mixin+`","headers":{},"timeout_ms":1000,"retry_count":0}`
 result,e:=VideoURLJSON(input);if e!=nil{t.Fatal(e)};m:=result.(map[string]any);if m["status"]!=200{t.Fatalf("status %#v",m["status"])};cookies:=m["set_cookie"].([]string);if len(cookies)!=1||cookies[0]!="sid=abc; Path=/; HttpOnly"{t.Fatalf("cookies %#v",cookies)}
}
