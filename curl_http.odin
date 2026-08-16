package turso

import "base:runtime"
import "core:c"
import "core:dynlib"
import "core:fmt"
import "core:strings"

@(private)
CURL_SYMBOL_COUNT :: 9

@(private)
Curl_Lib :: struct {
	__handle:       dynlib.Library,
	easy_init:      proc "c" () -> rawptr `dynlib:"curl_easy_init"`,
	// curl_easy_setopt/getinfo are C varargs. On Apple Silicon those extra
	// arguments go on the stack, so a fixed 3-arg proc pointer never delivers
	// CURLOPT_URL and curl reports "URL using bad/illegal format or missing URL".
	easy_setopt:    proc "c" (easy: rawptr, opt: c.int, #c_vararg args: ..any) -> c.int `dynlib:"curl_easy_setopt"`,
	easy_perform:   proc "c" (easy: rawptr) -> c.int `dynlib:"curl_easy_perform"`,
	easy_cleanup:   proc "c" (easy: rawptr) `dynlib:"curl_easy_cleanup"`,
	easy_getinfo:   proc "c" (easy: rawptr, info: c.int, #c_vararg args: ..any) -> c.int `dynlib:"curl_easy_getinfo"`,
	easy_strerror:  proc "c" (code: c.int) -> cstring `dynlib:"curl_easy_strerror"`,
	slist_append:   proc "c" (list: rawptr, data: cstring) -> rawptr `dynlib:"curl_slist_append"`,
	slist_free_all: proc "c" (list: rawptr) `dynlib:"curl_slist_free_all"`,
	global_init:    proc "c" (flags: c.long) -> c.int `dynlib:"curl_global_init"`,
}

@(private)
curl_lib: Curl_Lib

@(private)
curl_loaded: bool

@(private)
CURL_OPTTYPE_LONG :: 0
@(private)
CURL_OPTTYPE_OBJECTPOINT :: 10000
@(private)
CURL_OPTTYPE_FUNCTIONPOINT :: 20000
@(private)
CURL_INFO_LONG :: 0x200000

@(private)
CURLOPT_WRITEDATA :: CURL_OPTTYPE_OBJECTPOINT + 1
@(private)
CURLOPT_URL :: CURL_OPTTYPE_OBJECTPOINT + 2
@(private)
CURLOPT_WRITEFUNCTION :: CURL_OPTTYPE_FUNCTIONPOINT + 11
@(private)
CURLOPT_POSTFIELDS :: CURL_OPTTYPE_OBJECTPOINT + 15
@(private)
CURLOPT_USERAGENT :: CURL_OPTTYPE_OBJECTPOINT + 18
@(private)
CURLOPT_HTTPHEADER :: CURL_OPTTYPE_OBJECTPOINT + 23
@(private)
CURLOPT_CUSTOMREQUEST :: CURL_OPTTYPE_OBJECTPOINT + 36
@(private)
CURLOPT_POSTFIELDSIZE :: CURL_OPTTYPE_LONG + 60
@(private)
CURLOPT_FOLLOWLOCATION :: CURL_OPTTYPE_LONG + 52
@(private)
CURLOPT_NOSIGNAL :: CURL_OPTTYPE_LONG + 99
@(private)
CURLOPT_CONNECTTIMEOUT :: CURL_OPTTYPE_LONG + 78
@(private)
CURLINFO_RESPONSE_CODE :: CURL_INFO_LONG + 2
@(private)
CURL_GLOBAL_DEFAULT :: 3
@(private)
CURLE_OK :: 0

@(private)
curl_candidates :: []string {
	"libcurl.4.dylib",
	"libcurl.dylib",
	"/usr/lib/libcurl.4.dylib",
	"/usr/lib/libcurl.dylib",
} when ODIN_OS == .Darwin else []string {
	"libcurl.so.4",
	"libcurl.so",
}

@(private)
ensure_curl :: proc() -> Error {
	if curl_loaded {
		return nil
	}
	for path in curl_candidates {
		count, ok := dynlib.initialize_symbols(&curl_lib, path)
		if ok && count == CURL_SYMBOL_COUNT {
			if curl_lib.global_init(CURL_GLOBAL_DEFAULT) != CURLE_OK {
				return Io_Err{"failed to initialize libcurl"}
			}
			curl_loaded = true
			return nil
		}
	}
	return Io_Err{"libcurl not found; install libcurl to use Turso Cloud sync"}
}

@(private)
curl_check :: proc(code: c.int) -> Error {
	if code == CURLE_OK {
		return nil
	}
	msg := string(curl_lib.easy_strerror(code))
	return Io_Err{fmt.aprintf("curl: %s", msg)}
}

@(private)
Http_Body :: struct {
	data: [dynamic]u8,
}

@(private)
curl_write_cb :: proc "c" (ptr: rawptr, size, nmemb: c.size_t, userdata: rawptr) -> c.size_t {
	context = runtime.default_context()
	n := int(size * nmemb)
	if n <= 0 {
		return 0
	}
	body := (^Http_Body)(userdata)
	bytes := ([^]u8)(ptr)[:n]
	append(&body.data, ..bytes)
	return c.size_t(n)
}

@(private)
Http_Response :: struct {
	status: i32,
	body:   []u8,
}

@(private)
http_request :: proc(
	method: string,
	url: string,
	headers: [][2]string,
	body: []u8,
	user_agent: string,
) -> (
	resp: Http_Response,
	err: Error,
) {
	ensure_curl() or_return

	easy := curl_lib.easy_init()
	if easy == nil {
		return {}, Io_Err{"curl_easy_init failed"}
	}
	defer curl_lib.easy_cleanup(easy)

	collected: Http_Body
	defer delete(collected.data)

	curl_url := strings.clone_to_cstring(url, context.temp_allocator)
	curl_check(curl_lib.easy_setopt(easy, CURLOPT_URL, curl_url)) or_return
	curl_check(curl_lib.easy_setopt(easy, CURLOPT_WRITEFUNCTION, curl_write_cb)) or_return
	curl_check(curl_lib.easy_setopt(easy, CURLOPT_WRITEDATA, &collected)) or_return
	curl_check(curl_lib.easy_setopt(easy, CURLOPT_FOLLOWLOCATION, c.long(1))) or_return
	curl_check(curl_lib.easy_setopt(easy, CURLOPT_NOSIGNAL, c.long(1))) or_return
	curl_check(curl_lib.easy_setopt(easy, CURLOPT_CONNECTTIMEOUT, c.long(30))) or_return

	if len(user_agent) > 0 {
		ua := strings.clone_to_cstring(user_agent, context.temp_allocator)
		curl_check(curl_lib.easy_setopt(easy, CURLOPT_USERAGENT, ua)) or_return
	}

	if len(method) > 0 && method != "GET" {
		cm := strings.clone_to_cstring(method, context.temp_allocator)
		curl_check(curl_lib.easy_setopt(easy, CURLOPT_CUSTOMREQUEST, cm)) or_return
	}

	if len(body) > 0 {
		curl_check(curl_lib.easy_setopt(easy, CURLOPT_POSTFIELDS, raw_data(body))) or_return
		curl_check(curl_lib.easy_setopt(easy, CURLOPT_POSTFIELDSIZE, c.long(len(body)))) or_return
	}

	list: rawptr
	defer if list != nil {
		curl_lib.slist_free_all(list)
	}
	for h in headers {
		if len(h[0]) == 0 {
			continue
		}
		line := fmt.tprintf("%s: %s", h[0], h[1])
		list = curl_lib.slist_append(list, strings.clone_to_cstring(line, context.temp_allocator))
	}
	if list != nil {
		curl_check(curl_lib.easy_setopt(easy, CURLOPT_HTTPHEADER, list)) or_return
	}

	curl_check(curl_lib.easy_perform(easy)) or_return

	status: c.long
	curl_check(curl_lib.easy_getinfo(easy, CURLINFO_RESPONSE_CODE, &status)) or_return

	out := make([]u8, len(collected.data))
	copy(out, collected.data[:])
	return Http_Response{status = i32(status), body = out}, nil
}
