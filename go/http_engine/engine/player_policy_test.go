package engine
import("encoding/json";"testing")
func TestErrorPolicy(t *testing.T){
 v,e:=ErrorPolicyJSON(`{"event":"Failed to open https://cdn.example/video","is_network":true,"rust_available":true}`);if e!=nil{t.Fatal(e)};if v.(map[string]any)["retry_with_proxy"]!=true{t.Fatalf("policy %#v",v)}
 v,e=ErrorPolicyJSON(`{"event":"tcp: ffurl_read returned -1","is_live":true}`);if e!=nil{t.Fatal(e)};if v.(map[string]any)["refresh_live"]!=true{t.Fatalf("policy %#v",v)}
}
func TestProgressPolicy(t *testing.T){v,e:=ProgressJSON(`{"previous_seconds":12,"position_milliseconds":0,"is_playing":true}`);if e!=nil{t.Fatal(e)};m:=v.(map[string]any);if m["update_state_at_zero"]!=true||m["heartbeat_seconds"]!=int64(0){t.Fatalf("progress %#v",m)}}
func TestHeartbeatPolicy(t *testing.T){v,e:=HeartbeatJSON(`{"progress":10,"previous_progress":5,"event":"playing","enabled":true}`);if e!=nil{t.Fatal(e)};m:=v.(map[string]any);if m["should_send"]!=true||m["next_progress"]!=int64(10){t.Fatalf("heartbeat %#v",m)}
 v,e=HeartbeatJSON(`{"progress":98,"previous_progress":95,"event":"completed","enabled":true,"is_completed":true,"near_end":true}`);if e!=nil{t.Fatal(e)};if v.(map[string]any)["report_progress"]!=int64(-1){t.Fatalf("completion %#v",v)}
}
func TestQueueCompletionPolicy(t *testing.T){for i,want:=range []string{"pause","stop","replay","wrap","related"}{raw,_:=json.Marshal(map[string]int{"repeat_mode":i});v,e:=QueueCompletionJSON(string(raw));if e!=nil{t.Fatal(e)};if v.(map[string]any)["action"]!=want{t.Fatalf("mode %d: %#v",i,v)}}}
func TestManagedLifecycleAndState(t *testing.T){
 playerManager.Lock();playerManager.playerCount=0;playerManager.status="paused";playerManager.heartDuration=0;playerManager.Unlock()
 v,e:=ManagedLifecycleJSON(`{"event":"acquire"}`);if e!=nil{t.Fatal(e)};if v.(map[string]any)["player_count"]!=uint32(1){t.Fatalf("lifecycle %#v",v)}
 v,e=ManagedStateJSON(`{"event":"play"}`);if e!=nil{t.Fatal(e)};if v.(map[string]any)["status"]!="playing"{t.Fatalf("state %#v",v)}
 v,e=ManagedLifecycleJSON(`{"event":"release"}`);if e!=nil{t.Fatal(e)};if v.(map[string]any)["should_dispose"]!=true{t.Fatalf("lifecycle %#v",v)}
}
func TestManagedHeartbeatReset(t *testing.T){v,e:=ResetManagedHeartbeatJSON(`{"progress":15}`);if e!=nil{t.Fatal(e)};if v.(map[string]any)["progress"]!=int64(15){t.Fatalf("reset %#v",v)}}
