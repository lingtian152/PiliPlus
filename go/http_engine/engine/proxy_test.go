package engine

import (
 "net/http"
 "strings"
 "testing"
 "fmt"
)
func TestBlockedHostPolicy(t *testing.T){
 for _,host:=range []string{"localhost","media.local","a.localhost","127.0.0.1","10.0.0.1","192.168.1.5","[::1]","169.254.1.2"}{if !blockedHost(host){t.Errorf("expected blocked host %s",host)}}
 for _,host:=range []string{"example.com","1.1.1.1","2606:4700:4700::1111"}{if blockedHost(host){t.Errorf("unexpected blocked public host %s",host)}}
}
func TestProxyLifecycleAndToken(t *testing.T){
 StopProxy()
 endpoint,e:=StartProxy();if e!=nil{t.Fatal(e)}
 again,e:=StartProxy();if e!=nil{t.Fatal(e)};if again!=endpoint{t.Fatalf("proxy start is not idempotent: %#v %#v",endpoint,again)}
 response,e:=http.Get("http://127.0.0.1:"+fmt.Sprint(endpoint.Port)+"/stream/wrong-token");if e!=nil{t.Fatal(e)};response.Body.Close();if response.StatusCode!=http.StatusNotFound{t.Fatalf("wrong token status %d",response.StatusCode)}
 StopProxy()
}
func TestMediaPlanUsesProxyForVODAndSkipsLiveHLS(t *testing.T){
 StopProxy()
 got,e:=PlanMediaJSON(`{"video":"https://cdn.example/video.m4s","audio":"https://cdn.example/audio.m4s","use_proxy":true,"headers":{"referer":"https://www.example/"}}`);if e!=nil{t.Fatal(e)}
 uri:=got.(map[string]any)["uri"].(string);if strings.Count(uri,"/stream/")!=2{t.Fatalf("expected both streams proxied: %s",uri)}
 live,e:=PlanMediaJSON(`{"video":"https://cdn.example/live.m3u8","use_proxy":true,"is_live":true}`);if e!=nil{t.Fatal(e)};if live.(map[string]any)["uri"]!="https://cdn.example/live.m3u8"{t.Fatalf("live media unexpectedly proxied: %#v",live)}
 StopProxy()
}
func TestProxyRejectsLocalUpstreamURL(t *testing.T){if _,e:=validateUpstream("http://127.0.0.1:8000/secret");e==nil{t.Fatal("expected local upstream to be rejected")}}
