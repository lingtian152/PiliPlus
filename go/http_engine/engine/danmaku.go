package engine
import("encoding/json";"fmt";"math")
type track struct{X float64 `json:"x"`;Width float64 `json:"width"`}
type danmakuSpec struct{Tracks []*track `json:"tracks"`;ViewWidth float64 `json:"view_width"`;NewWidth float64 `json:"new_width"`;FixedVelocity bool `json:"fixed_velocity"`}
func SelectDanmakuTrackJSON(input string)(int,error){
 if e:=requireJSONFields(input,"tracks","view_width","new_width");e!=nil{return -1,fmt.Errorf("invalid danmaku layout JSON: %w",e)}
 var s danmakuSpec;if e:=json.Unmarshal([]byte(input),&s);e!=nil{return -1,fmt.Errorf("invalid danmaku layout JSON: %w",e)}
 if math.IsNaN(s.ViewWidth)||math.IsInf(s.ViewWidth,0)||s.ViewWidth<=0||math.IsNaN(s.NewWidth)||math.IsInf(s.NewWidth,0)||s.NewWidth<=0{return -1,fmt.Errorf("invalid danmaku layout dimensions")}
 for i,t:=range s.Tracks{if t==nil{return i,nil};right:=t.X+t.Width;if s.ViewWidth<right{continue};if !s.FixedVelocity&&t.Width<s.NewWidth&&right*s.NewWidth>s.ViewWidth*(s.ViewWidth-t.X){continue};return i,nil};return -1,nil
}
