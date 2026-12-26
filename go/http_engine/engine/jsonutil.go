package engine
import("bytes";"encoding/json";"fmt")
func requireJSONFields(input string,fields ...string)error{
 var raw map[string]json.RawMessage;if e:=json.Unmarshal([]byte(input),&raw);e!=nil{return e}
 for _,field:=range fields{value,ok:=raw[field];if !ok||bytes.Equal(bytes.TrimSpace(value),[]byte("null")){return fmt.Errorf("missing required field %q",field)}}
 return nil
}
