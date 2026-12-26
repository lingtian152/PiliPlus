//go:build cgo
package main
/*
#include <stdlib.h>
#include <stdint.h>
*/
import "C"
import (
	"encoding/binary"
	"encoding/json"
	"unsafe"

	"github.com/lingtian152/PiliPlus/go/http_engine/engine"
)

func jsonResult(input *C.char, op func(string) (any, error)) *C.char {
	if input == nil {
		return C.CString(`{"error":"input is null"}`)
	}
	v, err := op(C.GoString(input))
	if err != nil {
		b, _ := json.Marshal(map[string]string{"error": err.Error()})
		return C.CString(string(b))
	}
	b, err := json.Marshal(v)
	if err != nil {
		return C.CString(`{"error":"response serialization failed"}`)
	}
	return C.CString(string(b))
}

func requestResult(input *C.char) *C.char { return jsonResult(input, engine.ExecuteRequestJSON) }
func videoResult(input *C.char) *C.char   { return jsonResult(input, engine.VideoURLJSON) }

//export pili_http_engine_init
func pili_http_engine_init() C.int { return 0 }

//export pili_http_string_free
func pili_http_string_free(v *C.char) {
	if v != nil {
		C.free(unsafe.Pointer(v))
	}
}

//export pili_http_request
func pili_http_request(v *C.char) *C.char { return requestResult(v) }

//export pili_http_video_url
func pili_http_video_url(v *C.char) *C.char { return videoResult(v) }

//export pili_http_request_binary
func pili_http_request_binary(input *C.char, outLen *C.size_t) *C.uchar {
	if outLen == nil {
		return nil
	}
	*outLen = 0
	if input == nil {
		return nil
	}
	result, err := engine.ExecuteRequestJSON(C.GoString(input))
	if err != nil {
		result = map[string]any{"error": err.Error()}
	}
	var metadata, body []byte
	if response, ok := result.(engine.HTTPResponse); ok {
		metadata, _ = json.Marshal(map[string]any{
			"status": response.Status, "url": response.URL, "headers": response.Headers,
		})
		body = response.Body
	} else {
		metadata, _ = json.Marshal(result)
	}
	total := 4 + len(metadata) + len(body)
	ptr := C.malloc(C.size_t(total))
	if ptr == nil {
		return nil
	}
	buf := unsafe.Slice((*byte)(ptr), total)
	binary.LittleEndian.PutUint32(buf[:4], uint32(len(metadata)))
	copy(buf[4:], metadata)
	copy(buf[4+len(metadata):], body)
	*outLen = C.size_t(total)
	return (*C.uchar)(ptr)
}

//export pili_http_bytes_free
func pili_http_bytes_free(buffer *C.uchar, length C.size_t) {
	if buffer != nil {
		C.free(unsafe.Pointer(buffer))
	}
}

//export pili_http_proxy_start
func pili_http_proxy_start() *C.char {
	endpoint, err := engine.StartProxy()
	if err != nil {
		b, _ := json.Marshal(map[string]string{"error": err.Error()})
		return C.CString(string(b))
	}
	b, err := json.Marshal(endpoint)
	if err != nil {
		return C.CString(`{"error":"proxy response serialization failed"}`)
	}
	return C.CString(string(b))
}

//export pili_http_proxy_stop
func pili_http_proxy_stop() { engine.StopProxy() }

//export pili_player_media_plan
func pili_player_media_plan(v *C.char) *C.char { return jsonResult(v, engine.PlanMediaJSON) }

//export pili_cache_measure
func pili_cache_measure(v *C.char) *C.char { return jsonResult(v, engine.MeasureCacheJSON) }

//export pili_cache_clear
func pili_cache_clear(v *C.char) *C.char { return jsonResult(v, engine.ClearCacheJSON) }

//export pili_file_writer_open
func pili_file_writer_open(path *C.char, appendMode C.int) unsafe.Pointer {
	if path == nil {
		return nil
	}
	id := engine.OpenFileWriter(C.GoString(path), appendMode != 0)
	if id == 0 {
		return nil
	}
	ptr := C.malloc(C.size_t(8))
	if ptr == nil {
		engine.CloseFileWriter(id)
		return nil
	}
	*(*C.uint64_t)(ptr) = C.uint64_t(id)
	return ptr
}

//export pili_file_writer_write
func pili_file_writer_write(handle unsafe.Pointer, data *C.uchar, length C.size_t) C.int {
	if handle == nil || (data == nil && length != 0) {
		return -1
	}
	id := uint64(*(*C.uint64_t)(handle))
	if uint64(length) > uint64(^uint(0)>>1) {
		return -1
	}
	var bytes []byte
	if length > 0 {
		bytes = unsafe.Slice((*byte)(unsafe.Pointer(data)), int(length))
	}
	return C.int(engine.WriteFileWriter(id, bytes))
}

//export pili_file_writer_close
func pili_file_writer_close(handle unsafe.Pointer) C.int {
	if handle == nil {
		return 0
	}
	id := uint64(*(*C.uint64_t)(handle))
	result := engine.CloseFileWriter(id)
	C.free(handle)
	return C.int(result)
}

//export pili_player_state_process
func pili_player_state_process(v *C.char) *C.char { return jsonResult(v, engine.ManagedStateJSON) }

//export pili_player_progress_process
func pili_player_progress_process(v *C.char) *C.char { return jsonResult(v, engine.ProgressJSON) }

//export pili_player_heartbeat_policy
func pili_player_heartbeat_policy(v *C.char) *C.char { return jsonResult(v, engine.ManagedHeartbeatJSON) }

//export pili_player_heartbeat_reset
func pili_player_heartbeat_reset(v *C.char) *C.char { return jsonResult(v, engine.ResetManagedHeartbeatJSON) }

//export pili_player_lifecycle_process
func pili_player_lifecycle_process(v *C.char) *C.char { return jsonResult(v, engine.ManagedLifecycleJSON) }

//export pili_player_queue_completion
func pili_player_queue_completion(v *C.char) *C.char { return jsonResult(v, engine.QueueCompletionJSON) }

//export pili_player_error_policy
func pili_player_error_policy(v *C.char) *C.char { return jsonResult(v, engine.ErrorPolicyJSON) }

//export pili_audio_effect_process
func pili_audio_effect_process(v *C.char) *C.char { return jsonResult(v, engine.ProcessAudioJSON) }

//export pili_player_media_process
func pili_player_media_process(v *C.char) *C.char { return jsonResult(v, engine.ProcessMediaJSON) }

//export pili_player_buffer_options
func pili_player_buffer_options(v *C.char) *C.char { return jsonResult(v, engine.ProcessBufferOptionsJSON) }

//export pili_danmaku_select_track
func pili_danmaku_select_track(v *C.char) C.int {
	if v == nil {
		return -1
	}
	n, err := engine.SelectDanmakuTrackJSON(C.GoString(v))
	if err != nil {
		return -1
	}
	return C.int(n)
}

func main() {}
