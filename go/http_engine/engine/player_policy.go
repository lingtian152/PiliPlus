package engine

import (
 "encoding/json"
 "fmt"
  "strings"
 "sync"
)

var playerManager struct{sync.Mutex;playerCount uint32;status string;heartDuration int64}
func init(){playerManager.status="paused"}

type stateEvent struct{Status string `json:"status"`;Event string `json:"event"`}
func ProcessStateJSON(input string)(any,error){if e:=requireJSONFields(input,"event");e!=nil{return nil,fmt.Errorf("invalid playback state JSON: %w",e)};var s stateEvent;if e:=json.Unmarshal([]byte(input),&s);e!=nil{return nil,fmt.Errorf("invalid playback state JSON: %w",e)};if s.Status==""{s.Status="paused"};status,e:=nextStatus(s);if e!=nil{return nil,e};return map[string]any{"status":status},nil}
func nextStatus(s stateEvent)(string,error){switch s.Event{case "play":return "playing",nil;case "pause":return "paused",nil;case "complete":return "completed",nil;case "toggle":if s.Status=="playing"{return "paused",nil};return "playing",nil;default:return "",fmt.Errorf("unsupported playback event: %s",s.Event)}}
func ManagedStateJSON(input string)(any,error){if e:=requireJSONFields(input,"event");e!=nil{return nil,fmt.Errorf("invalid playback state JSON: %w",e)};var s stateEvent;if e:=json.Unmarshal([]byte(input),&s);e!=nil{return nil,fmt.Errorf("invalid playback state JSON: %w",e)};playerManager.Lock();defer playerManager.Unlock();s.Status=playerManager.status;next,e:=nextStatus(s);if e!=nil{return nil,e};playerManager.status=next;return map[string]any{"status":next},nil}

type errorPolicySpec struct{Event string `json:"event"`;IsLive bool `json:"is_live"`;IsNetwork bool `json:"is_network"`;IsHLS bool `json:"is_hls"`;ProxyFallback bool `json:"proxy_fallback"`;ProxyFallbackPending bool `json:"proxy_fallback_pending"`;RustAvailable bool `json:"rust_available"`}
func ErrorPolicyJSON(input string)(any,error){if e:=requireJSONFields(input,"event");e!=nil{return nil,fmt.Errorf("invalid playback error JSON: %w",e)};var s errorPolicySpec;if e:=json.Unmarshal([]byte(input),&s);e!=nil{return nil,fmt.Errorf("invalid playback error JSON: %w",e)}
 remote:=strings.HasPrefix(s.Event,"Failed to open https://")||strings.HasPrefix(s.Event,"Can not open external file https://")
 stream:=strings.HasPrefix(s.Event,"tcp: ffurl_read returned ")
 proxy:=strings.HasPrefix(s.Event,"Failed to open http://127.0.0.1:")||strings.HasPrefix(s.Event,"Can not open external file http://127.0.0.1:")
 refreshLive:=s.IsLive&&(remote||stream);retry:=!s.IsLive&&s.IsNetwork&&!s.IsHLS&&!s.ProxyFallback&&!s.ProxyFallbackPending&&s.RustAvailable&&(remote||stream)
 return map[string]any{"retry_with_proxy":retry,"proxy_open_failure":proxy,"refresh_live":refreshLive,"refresh":remote||stream||proxy},nil
}
type progressSpec struct{PreviousSeconds int64 `json:"previous_seconds"`;PositionMilliseconds int64 `json:"position_milliseconds"`;IsPlaying bool `json:"is_playing"`}
func ProgressJSON(input string)(any,error){if e:=requireJSONFields(input,"previous_seconds","position_milliseconds");e!=nil{return nil,fmt.Errorf("invalid playback progress JSON: %w",e)};var s progressSpec;if e:=json.Unmarshal([]byte(input),&s);e!=nil{return nil,fmt.Errorf("invalid playback progress JSON: %w",e)};ms:=s.PositionMilliseconds;if ms<0{ms=0};seconds:=ms/1000;changed:=seconds!=s.PreviousSeconds;var heartbeat any;if changed{heartbeat=seconds};return map[string]any{"position_seconds":seconds,"changed":changed,"update_state_at_zero":changed&&seconds==0&&s.IsPlaying,"heartbeat_seconds":heartbeat},nil}
type heartbeatSpec struct{Progress int64 `json:"progress"`;PreviousProgress int64 `json:"previous_progress"`;Event string `json:"event"`;IsLive bool `json:"is_live"`;Enabled bool `json:"enabled"`;IsPaused bool `json:"is_paused"`;IsManual bool `json:"is_manual"`;IsCompleted bool `json:"is_completed"`;NearEnd bool `json:"near_end"`}
func heartbeatDecision(s heartbeatSpec)(map[string]any,int64){completed:=s.Event=="completed";eligible:=!s.IsLive&&s.Enabled&&(s.IsManual||!s.IsPaused)&&(s.Progress!=0||completed);send:=false;if eligible{if completed{send=true}else{threshold:=int64(5);if s.Event=="status"{threshold=2};send=s.Progress-s.PreviousProgress>=threshold}}
 next:=s.PreviousProgress;if send&&!completed{next=s.Progress};report:=s.Progress;if completed&&s.IsCompleted&&s.NearEnd{report=-1}
 return map[string]any{"should_send":send,"next_progress":next,"report_progress":report},next
}
func HeartbeatJSON(input string)(any,error){if e:=requireJSONFields(input,"progress","previous_progress");e!=nil{return nil,fmt.Errorf("invalid heartbeat policy JSON: %w",e)};var s heartbeatSpec;if e:=json.Unmarshal([]byte(input),&s);e!=nil{return nil,fmt.Errorf("invalid heartbeat policy JSON: %w",e)};result,_:=heartbeatDecision(s);return result,nil}
func ManagedHeartbeatJSON(input string)(any,error){if e:=requireJSONFields(input,"progress","previous_progress");e!=nil{return nil,fmt.Errorf("invalid heartbeat policy JSON: %w",e)};var s heartbeatSpec;if e:=json.Unmarshal([]byte(input),&s);e!=nil{return nil,fmt.Errorf("invalid heartbeat policy JSON: %w",e)};playerManager.Lock();defer playerManager.Unlock();s.PreviousProgress=playerManager.heartDuration;result,next:=heartbeatDecision(s);playerManager.heartDuration=next;return result,nil}
func ResetManagedHeartbeatJSON(input string)(any,error){if e:=requireJSONFields(input,"progress");e!=nil{return nil,fmt.Errorf("invalid heartbeat reset JSON: %w",e)};var s struct{Progress int64 `json:"progress"`};if e:=json.Unmarshal([]byte(input),&s);e!=nil{return nil,fmt.Errorf("invalid heartbeat reset JSON: %w",e)};if s.Progress<0{s.Progress=0};playerManager.Lock();playerManager.heartDuration=s.Progress;playerManager.Unlock();return map[string]any{"progress":s.Progress},nil}
func QueueCompletionJSON(input string)(any,error){if e:=requireJSONFields(input,"repeat_mode");e!=nil{return nil,fmt.Errorf("invalid queue completion JSON: %w",e)};var s struct{RepeatMode uint8 `json:"repeat_mode"`};if e:=json.Unmarshal([]byte(input),&s);e!=nil{return nil,fmt.Errorf("invalid queue completion JSON: %w",e)};actions:=[]string{"pause","stop","replay","wrap","related"};if int(s.RepeatMode)>=len(actions){return nil,fmt.Errorf("unknown playback repeat mode")};return map[string]any{"action":actions[s.RepeatMode]},nil}
func ManagedLifecycleJSON(input string)(any,error){if e:=requireJSONFields(input,"event");e!=nil{return nil,fmt.Errorf("invalid player lifecycle JSON: %w",e)};var s struct{Event string `json:"event"`;ForceClose bool `json:"force_close"`};if e:=json.Unmarshal([]byte(input),&s);e!=nil{return nil,fmt.Errorf("invalid player lifecycle JSON: %w",e)};playerManager.Lock();defer playerManager.Unlock();count:=playerManager.playerCount;dispose:=false
 switch s.Event{case "acquire":if count!=^uint32(0){count++};case "release":if s.ForceClose||count<=1{count=0;dispose=true}else{count--};default:return nil,fmt.Errorf("unknown player lifecycle event")}
 playerManager.playerCount=count;if s.Event=="release"{playerManager.heartDuration=0};if dispose{playerManager.status="paused"}
 return map[string]any{"player_count":count,"should_dispose":dispose},nil
}
