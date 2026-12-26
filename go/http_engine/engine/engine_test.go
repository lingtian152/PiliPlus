package engine
import("testing")
func TestMediaEDLUTF8(t *testing.T){v,e:=ProcessMediaJSON(`{"video":"文件.mp4","audio":"音频.m4a"}`);if e!=nil{t.Fatal(e)};if got:=v.(map[string]any)["uri"];got!="edl://!no_chapters;%10%文件.mp4;!new_stream;!no_chapters;%10%音频.m4a"{t.Fatalf("unexpected URI %v",got)}}
func TestHLSDetection(t *testing.T){for _,u:=range []string{"https://cdn.test/live.m3u8","https://cdn.test/live%2Em3u8?token=x","https://cdn.test/play?format=.m3u8"}{if !IsHLS(u){t.Errorf("missed HLS %s",u)}};if IsHLS("https://cdn.test/video.mp4"){t.Fatal("false positive")}}
func TestAudioEQ(t *testing.T){v,e:=ProcessAudioJSON(`{"gains":[6,0,-3,0,0,0,0,0,0,0],"volume":1}`);if e!=nil{t.Fatal(e)};m:=v.(map[string]any);if m["filter"]!="equalizer=f=31:t=q:w=1:g=6.0,equalizer=f=125:t=q:w=1:g=-3.0,alimiter=level_in=1.000:limit=1:level=0"{t.Fatalf("filter %v",m["filter"])}}
func TestBufferOptions(t *testing.T){v,e:=ProcessBufferOptionsJSON(`{"buffer_size_mb":64,"buffer_secs":20,"playback_speed":1.5}`);if e!=nil{t.Fatal(e)};m:=v.(map[string]string);if m["cache-secs"]!="30.000"||m["demuxer-max-bytes"]!="67108864"||m["demuxer-hysteresis-secs"]!="20.000"{t.Fatalf("options %#v",m)}}
func TestDanmakuTrack(t *testing.T){v,e:=SelectDanmakuTrackJSON(`{"tracks":[{"x":950,"width":100},null],"view_width":1000,"new_width":100}`);if e!=nil{t.Fatal(e)};if v!=1{t.Fatalf("got %d",v)}}
