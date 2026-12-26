package engine
import("encoding/json";"fmt";"math")
var frequencies=[...]int{31,62,125,250,500,1000,2000,4000,8000,16000}
type audioSpec struct{Gains []float64 `json:"gains"`;Volume float64 `json:"volume"`}
func ProcessAudioJSON(input string)(any,error){
 if e:=requireJSONFields(input,"gains","volume");e!=nil{return nil,fmt.Errorf("invalid audio effect JSON: %w",e)}
 var s audioSpec;if e:=json.Unmarshal([]byte(input),&s);e!=nil{return nil,fmt.Errorf("invalid audio effect JSON: %w",e)}
 if len(s.Gains)!=10{return nil,fmt.Errorf("expected 10 EQ gains, got %d",len(s.Gains))}
 if math.IsNaN(s.Volume)||math.IsInf(s.Volume,0)||s.Volume<0||s.Volume>10{return nil,fmt.Errorf("volume must be between 0 and 10")}
 filter:="";for i,g:=range s.Gains{if math.IsNaN(g)||math.IsInf(g,0){return nil,fmt.Errorf("EQ gains must be finite numbers")};g=math.Max(-12,math.Min(g,12));if math.Abs(g)<.5{continue};if filter!=""{filter+=","};filter+=fmt.Sprintf("equalizer=f=%d:t=q:w=1:g=%.1f",frequencies[i],g)}
 var limiter any;if s.Volume>1{limiter=s.Volume}else if filter!=""{limiter=1.0};if limiter!=nil{gain:=limiter.(float64);if filter!=""{filter+=","};filter+=fmt.Sprintf("alimiter=level_in=%.3f:limit=1:level=0",gain)}
 volume:=math.Min(s.Volume*100,100);return map[string]any{"filter":filter,"player_volume":volume,"limiter_gain":limiter},nil
}
