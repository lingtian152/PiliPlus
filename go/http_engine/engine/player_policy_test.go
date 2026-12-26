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

// Managed player manager integration tests cover the shared state that used to
// live behind Rust's PLAYER_MANAGER mutex.
func TestManagedPlayerManagerLifecycleAndState(t *testing.T) {
	// Acquire two references and transition the shared state to playing.
	for i := 0; i < 2; i++ {
		got, err := ManagedLifecycleJSON(`{"event":"acquire"}`)
		if err != nil {
			t.Fatal(err)
		}
		if got.(map[string]any)["should_dispose"] != false {
			t.Fatalf("acquire unexpectedly disposed manager: %#v", got)
		}
	}
	state, err := ManagedStateJSON(`{"event":"play"}`)
	if err != nil || state.(map[string]any)["status"] != "playing" {
		t.Fatalf("managed play transition = %#v, %v", state, err)
	}

	// First release retains the shared player and its state.
	first, err := ManagedLifecycleJSON(`{"event":"release"}`)
	if err != nil {
		t.Fatal(err)
	}
	if got := first.(map[string]any); got["player_count"] != uint32(1) || got["should_dispose"] != false {
		t.Fatalf("first release = %#v", got)
	}
	toggle, err := ManagedStateJSON(`{"event":"toggle"}`)
	if err != nil || toggle.(map[string]any)["status"] != "paused" {
		t.Fatalf("shared state after toggle = %#v, %v", toggle, err)
	}

	// Last release resets status and heartbeat checkpoint for the next player.
	last, err := ManagedLifecycleJSON(`{"event":"release"}`)
	if err != nil {
		t.Fatal(err)
	}
	if got := last.(map[string]any); got["player_count"] != uint32(0) || got["should_dispose"] != true {
		t.Fatalf("last release = %#v", got)
	}
	next, err := ManagedStateJSON(`{"event":"toggle"}`)
	if err != nil || next.(map[string]any)["status"] != "playing" {
		t.Fatalf("new player did not start from paused state: %#v, %v", next, err)
	}
}

func TestManagedHeartbeatCheckpointIsSharedAndResetOnRelease(t *testing.T) {
	// Leave a single manager reference so the release below exercises final cleanup.
	if _, err := ManagedLifecycleJSON(`{"event":"acquire"}`); err != nil {
		t.Fatal(err)
	}
	if _, err := ManagedHeartbeatJSON(`{"progress":10,"event":"playing","enabled":true}`); err != nil {
		t.Fatal(err)
	}
	result, err := ManagedHeartbeatJSON(`{"progress":14,"event":"playing","enabled":true}`)
	if err != nil {
		t.Fatal(err)
	}
	if got := result.(map[string]any); got["should_send"] != false {
		t.Fatalf("heartbeat checkpoint was not retained: %#v", got)
	}
	if _, err := ManagedLifecycleJSON(`{"event":"release"}`); err != nil {
		t.Fatal(err)
	}
	if _, err := ManagedLifecycleJSON(`{"event":"acquire"}`); err != nil {
		t.Fatal(err)
	}
	result, err = ManagedHeartbeatJSON(`{"progress":1,"event":"playing","enabled":true}`)
	if err != nil {
		t.Fatal(err)
	}
	if got := result.(map[string]any); got["should_send"] != false || got["next_progress"] != int64(0) {
		t.Fatalf("heartbeat checkpoint was not reset after final release: %#v", got)
	}
	if _, err := ManagedLifecycleJSON(`{"event":"release"}`); err != nil {
		t.Fatal(err)
	}
}
