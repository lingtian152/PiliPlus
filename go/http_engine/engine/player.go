package engine
import("encoding/json";"fmt";"math";"net/url";"strings")
type mediaSpec struct {
 Video string `json:"video"`
 Audio string `json:"audio"`
 OnlyPlayAudio bool `json:"only_play_audio"`
 UseProxy bool `json:"use_proxy"`
 IsLive bool `json:"is_live"`
 Headers map[string]string `json:"headers"`
}
func IsHLS(raw string) bool {
 clean:=strings.SplitN(raw,"#",2)[0]; path:=strings.SplitN(clean,"?",2)[0]
 if decoded,e:=url.PathUnescape(path);e==nil {path=decoded}
 if strings.HasSuffix(strings.ToLower(path),".m3u8"){return true}
 u,e:=url.Parse(clean);if e!=nil{return strings.Contains(strings.ToLower(clean),".m3u8")}
 for k,vs:=range u.Query(){if strings.Contains(strings.ToLower(k),".m3u8"){return true};for _,v:=range vs{if strings.Contains(strings.ToLower(v),".m3u8"){return true}}}
 return false
}
func normalizeMediaURL(raw string) string {
 raw=strings.TrimSpace(raw);if !strings.HasPrefix(strings.ToLower(raw),"http://")&&!strings.HasPrefix(strings.ToLower(raw),"https://"){return raw}
 u,e:=url.Parse(raw);if e!=nil||u.Host==""||(u.Scheme!="http"&&u.Scheme!="https"){return raw};return u.String()
}
func composeMedia(s mediaSpec, endpoint *ProxyEndpoint) (any,error) {
 video:=normalizeMediaURL(s.Video);audio:=normalizeMediaURL(s.Audio)
 shouldProxy:=s.UseProxy&&!s.IsLive&&!IsHLS(video)
 if shouldProxy {
  if endpoint==nil{return nil,fmt.Errorf("streaming proxy is unavailable")}
  hasAudio:=audio!=""
  if !s.OnlyPlayAudio||!hasAudio {var e error;video,e=ProxyURL(video,s.Headers,*endpoint);if e!=nil{return nil,e}}
  if hasAudio {var e error;audio,e=ProxyURL(audio,s.Headers,*endpoint);if e!=nil{return nil,e}}
 }
 uri:=video
 if s.OnlyPlayAudio&&audio!=""{uri=audio}else if audio!=""{uri=fmt.Sprintf("edl://!no_chapters;%%%d%%%s;!new_stream;!no_chapters;%%%d%%%s",len(video),video,len(audio),audio)}
 return map[string]any{"uri":uri,"is_hls":IsHLS(uri)},nil
}
func ProcessMediaJSON(input string)(any,error){
 if e:=requireJSONFields(input,"video");e!=nil{return nil,fmt.Errorf("invalid playback media JSON: %w",e)};var s mediaSpec;if e:=json.Unmarshal([]byte(input),&s);e!=nil{return nil,fmt.Errorf("invalid playback media JSON: %w",e)}
 return composeMedia(s,nil)
}
func PlanMediaJSON(input string)(any,error){
 if e:=requireJSONFields(input,"video");e!=nil{return nil,fmt.Errorf("invalid playback media JSON: %w",e)}
 var s mediaSpec;if e:=json.Unmarshal([]byte(input),&s);e!=nil{return nil,fmt.Errorf("invalid playback media JSON: %w",e)}
 video:=normalizeMediaURL(s.Video)
 if s.UseProxy&&!s.IsLive&&!IsHLS(video){endpoint,e:=StartProxy();if e!=nil{return nil,e};return composeMedia(s,&endpoint)}
 return composeMedia(s,nil)
}

type bufferSpec struct {
 IsLive bool `json:"is_live"`
 AudioOnly bool `json:"audio_only"`
 BufferSizeMB float64 `json:"buffer_size_mb"`
 BufferSecs float64 `json:"buffer_secs"`
 PlaybackSpeed float64 `json:"playback_speed"`
 LiveBufferSizeMB float64 `json:"live_buffer_size_mb"`
 LiveBufferSecs float64 `json:"live_buffer_secs"`
}
func boundedSize(v,d,m float64)float64{if math.IsNaN(v)||math.IsInf(v,0)||v<=0{return math.Min(d,m)};return math.Max(1,math.Min(v,m))}
func mbBytes(v float64)string{return fmt.Sprintf("%.0f",math.Round(v*1048576))}
func ProcessBufferOptionsJSON(input string)(any,error){
 if e:=requireJSONFields(input,"buffer_size_mb","buffer_secs");e!=nil{return nil,fmt.Errorf("invalid player buffer options JSON: %w",e)};var s bufferSpec;if e:=json.Unmarshal([]byte(input),&s);e!=nil{return nil,fmt.Errorf("invalid player buffer options JSON: %w",e)}
 max:=256.0;if s.AudioOnly{max=16};size:=boundedSize(s.BufferSizeMB,4,max);speed:=s.PlaybackSpeed
 if math.IsNaN(speed)||math.IsInf(speed,0)||speed<=0{speed=1};speed=math.Max(.25,math.Min(speed,4))
 o:=map[string]string{"cache":"yes","demuxer-max-back-bytes":"0"}
 if s.IsLive{lm:=512.0;if s.AudioOnly{lm=16};requested:=s.LiveBufferSizeMB;if math.IsNaN(requested)||math.IsInf(requested,0)||requested<=0{requested=size*2};live:=boundedSize(requested,math.Min(size*2,lm),lm);o["demuxer-max-bytes"]=mbBytes(live)
 if s.LiveBufferSecs>0&&!math.IsInf(s.LiveBufferSecs,0)&&!math.IsNaN(s.LiveBufferSecs){secs:=math.Min(s.LiveBufferSecs,600);o["cache-secs"]=fmt.Sprintf("%.3f",secs);o["demuxer-hysteresis-secs"]=fmt.Sprintf("%.3f",secs/1.5)}
 }else{secs:=s.BufferSecs;if math.IsNaN(secs)||math.IsInf(secs,0)||secs<0{secs=16};secs=math.Min(secs,600)*speed;b:=mbBytes(size);o["cache-secs"]=fmt.Sprintf("%.3f",secs);o["demuxer-hysteresis-secs"]=fmt.Sprintf("%.3f",secs/1.5);o["demuxer-max-bytes"]=b;if s.AudioOnly{o["demuxer-max-back-bytes"]=mbBytes(size/4)}else{o["demuxer-max-back-bytes"]=b}}
 return o,nil
}
