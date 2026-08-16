package turso

import "core:c"
import "core:fmt"
import "core:io"
import "core:os"
import "core:path/filepath"
import "core:strings"

DEFAULT_SYNC_CLIENT_NAME :: "turso-sync-odin"

Sync_Options :: struct {
	namespace:                  string,
	client_name:                string,
	long_poll_timeout_ms:       i32,
	skip_bootstrap:             bool,
	experimental_features:      string,
	encryption:                 Database_Encryption,
	remote_encryption_key:      string,
	remote_encryption_cipher:   string,
	busy_timeout_ms:            i64,
	open_flags:                 Open_Flags,
	partial_bootstrap_prefix:   i32,
	partial_bootstrap_query:    string,
	partial_bootstrap_segment:  uint,
	partial_bootstrap_prefetch: bool,
	push_operations_threshold:  uint,
	pull_bytes_threshold:       uint,
	logical_mvcc_pull:          bool,
}

Sync_Stats :: struct {
	cdc_operations:         i64,
	main_wal_size:          i64,
	revert_wal_size:        i64,
	last_pull_unix_time:    i64,
	last_push_unix_time:    i64,
	network_sent_bytes:     i64,
	network_received_bytes: i64,
	revision:               string,
}

@(private)
Sync_Engine :: struct {
	handle:     Sync_Database,
	base_url:   string,
	auth_token: string,
	namespace:  string,
}

@(private)
slice_ref_to_string :: proc(s: Slice_Ref, allocator := context.allocator) -> string {
	if s.ptr == nil || s.len == 0 {
		return ""
	}
	bytes := ([^]u8)(s.ptr)[:s.len]
	return strings.clone_from_bytes(bytes, allocator)
}

@(private)
slice_ref_to_bytes :: proc(s: Slice_Ref, allocator := context.allocator) -> []u8 {
	if s.ptr == nil || s.len == 0 {
		return nil
	}
	bytes := ([^]u8)(s.ptr)[:s.len]
	out := make([]u8, int(s.len), allocator)
	copy(out, bytes)
	return out
}

@(private)
slice_from_bytes :: proc(b: []u8) -> Slice_Ref {
	if len(b) == 0 {
		return {}
	}
	return Slice_Ref{ptr = raw_data(b), len = c.size_t(len(b))}
}

@(private)
slice_from_string :: proc(s: string) -> Slice_Ref {
	if len(s) == 0 {
		return {}
	}
	return Slice_Ref{ptr = raw_data(s), len = c.size_t(len(s))}
}

@(private)
io_status_err :: proc(code: Status_Code, err_ptr: cstring) -> Error {
	if code == .Ok || code == .Done || code == .Io {
		return nil
	}
	return status_to_error(code, take_c_string(err_ptr))
}

normalize_url :: proc(base: string, allocator := context.allocator) -> string {
	if strings.has_prefix(base, "libsql://") {
		return strings.concatenate({"https://", base[len("libsql://"):]}, allocator)
	}
	if strings.has_prefix(base, "turso://") {
		return strings.concatenate({"https://", base[len("turso://"):]}, allocator)
	}
	return strings.clone(base, allocator)
}

join_url :: proc(base, p: string, allocator := context.allocator) -> string {
	path := p
	if !strings.has_prefix(path, "/") {
		path = strings.concatenate({"/", path}, context.temp_allocator)
	}
	return strings.concatenate({strings.trim_right(base, "/"), path}, allocator)
}

@(private)
host_from_url :: proc(url: string) -> string {
	rest := url
	if i := strings.index(url, "://"); i >= 0 {
		rest = url[i + 3:]
	}
	if i := strings.index_any(rest, "/?"); i >= 0 {
		rest = rest[:i]
	}
	return rest
}

@(private)
build_hostname :: proc(base_url, namespace: string, allocator := context.allocator) -> string {
	host := host_from_url(base_url)
	if len(namespace) == 0 {
		return strings.clone(host, allocator)
	}
	return strings.concatenate({namespace, ".", host}, allocator)
}

@(private)
sync_start_op :: proc(
	call: proc "c" (self: Sync_Database, operation: ^Sync_Operation, error_opt_out: ^cstring) -> Status_Code,
	self: Sync_Database,
) -> (
	op: Sync_Operation,
	err: Error,
) {
	err_ptr: cstring
	code := call(self, &op, &err_ptr)
	if code == .Ok {
		return op, nil
	}
	return nil, status_to_error(code, take_c_string(err_ptr))
}

@(private)
drive_until_done :: proc(db: ^DB, op: Sync_Operation) -> (kind: Sync_Result_Kind, err: Error) {
	for {
		err_ptr: cstring
		code := native.c_sync_operation_resume(op, &err_ptr)
		switch code {
		case .Done:
			return native.c_sync_operation_result_kind(op), nil
		case .Io:
			process_io_queue(db) or_return
		case .Ok:
			continue
		case .Row, .Busy, .Interrupt, .Busy_Snapshot, .Error, .Misuse, .Constraint, .Read_Only,
		     .Database_Full, .Not_A_Db, .Corrupt, .Io_Err:
			return .None, status_to_error(code, take_c_string(err_ptr))
		}
	}
}

@(private)
run_void_op :: proc(
	db: ^DB,
	call: proc "c" (self: Sync_Database, operation: ^Sync_Operation, error_opt_out: ^cstring) -> Status_Code,
) -> Error {
	if db == nil || db.sync == nil {
		return Misuse{"database is not opened with open_sync"}
	}
	op := sync_start_op(call, db.sync.handle) or_return
	_, err := drive_until_done(db, op)
	native.c_sync_operation_deinit(op)
	return err
}

@(private)
process_one_io_cb :: proc(data: rawptr) -> Error {
	return process_one_io((^DB)(data))
}

@(private)
db_extra :: proc(db: ^DB) -> Extra_IO {
	if db == nil || db.sync == nil {
		return {}
	}
	return Extra_IO{data = db, call = process_one_io_cb}
}

@(private)
process_one_io :: proc(db: ^DB) -> Error {
	if db == nil || db.sync == nil {
		return nil
	}
	item, err := io_take_item(db.sync.handle)
	if err != nil {
		return err
	}
	if item != nil {
		_ = handle_io_item(db, item)
		native.c_sync_database_io_item_deinit(item)
	}
	return io_step_callbacks(db.sync.handle)
}

@(private)
process_io_queue :: proc(db: ^DB) -> Error {
	if db == nil || db.sync == nil {
		return nil
	}
	for {
		item := io_take_item(db.sync.handle) or_return
		if item == nil {
			break
		}
		_ = handle_io_item(db, item)
		native.c_sync_database_io_item_deinit(item)
	}
	return io_step_callbacks(db.sync.handle)
}

@(private)
io_take_item :: proc(self: Sync_Database) -> (item: Sync_Io_Item, err: Error) {
	err_ptr: cstring
	code := native.c_sync_database_io_take_item(self, &item, &err_ptr)
	if code == .Ok {
		return item, nil
	}
	return nil, status_to_error(code, take_c_string(err_ptr))
}

@(private)
io_step_callbacks :: proc(self: Sync_Database) -> Error {
	err_ptr: cstring
	code := native.c_sync_database_io_step_callbacks(self, &err_ptr)
	return io_status_err(code, err_ptr)
}

@(private)
io_poison :: proc(item: Sync_Io_Item, message: string) {
	ref := slice_from_string(message)
	_ = native.c_sync_database_io_poison(item, &ref)
}

@(private)
io_done :: proc(item: Sync_Io_Item) {
	_ = native.c_sync_database_io_done(item)
}

@(private)
io_push_bytes :: proc(item: Sync_Io_Item, data: []u8) -> Error {
	chunk := 64 * 1024
	if len(data) == 0 {
		return nil
	}
	for offset := 0; offset < len(data); offset += chunk {
		end := min(offset + chunk, len(data))
		ref := slice_from_bytes(data[offset:end])
		code := native.c_sync_database_io_push_buffer(item, &ref)
		if code != .Ok {
			return status_to_error(code, "")
		}
	}
	return nil
}

@(private)
handle_io_item :: proc(db: ^DB, item: Sync_Io_Item) -> Error {
	switch native.c_sync_database_io_request_kind(item) {
	case .Http:
		return handle_http(db, item)
	case .Full_Read:
		return handle_full_read(item)
	case .Full_Write:
		return handle_full_write(item)
	case .None:
		io_done(item)
		return nil
	}
	io_done(item)
	return nil
}

@(private)
handle_http :: proc(db: ^DB, item: Sync_Io_Item) -> Error {
	creq: C_Sync_Io_Http_Request
	code := native.c_sync_database_io_request_http(item, &creq)
	if code != .Ok {
		msg := error_message(status_to_error(code, ""))
		io_poison(item, msg)
		io_done(item)
		return status_to_error(code, "")
	}

	method := slice_ref_to_string(creq.method, context.temp_allocator)
	path := slice_ref_to_string(creq.path, context.temp_allocator)
	body := slice_ref_to_bytes(creq.body, context.temp_allocator)
	url := join_url(db.sync.base_url, path, context.temp_allocator)

	hdrs := make([][2]string, int(creq.headers) + 3, context.temp_allocator)
	n := 0
	has_ua := false
	for i in 0 ..< int(creq.headers) {
		ch: C_Sync_Io_Http_Header
		hcode := native.c_sync_database_io_request_http_header(item, c.size_t(i), &ch)
		if hcode != .Ok {
			msg := "failed to read HTTP header"
			io_poison(item, msg)
			io_done(item)
			return status_to_error(hcode, "")
		}
		key := slice_ref_to_string(ch.key, context.temp_allocator)
		value := slice_ref_to_string(ch.value, context.temp_allocator)
		if len(key) == 0 {
			continue
		}
		if strings.equal_fold(key, "User-Agent") {
			has_ua = true
		}
		hdrs[n] = {key, value}
		n += 1
	}
	if len(db.sync.auth_token) > 0 {
		hdrs[n] = {"Authorization", fmt.tprintf("Bearer %s", db.sync.auth_token)}
		n += 1
	}
	host := build_hostname(db.sync.base_url, db.sync.namespace, context.temp_allocator)
	if len(host) > 0 {
		hdrs[n] = {"Host", host}
		n += 1
	}

	ua := ""
	if !has_ua {
		ua = DEFAULT_SYNC_CLIENT_NAME
	}

	resp, err := http_request(method, url, hdrs[:n], body, ua)
	if err != nil {
		io_poison(item, error_message(err))
		io_done(item)
		return err
	}
	defer delete(resp.body)

	_ = native.c_sync_database_io_status(item, resp.status)
	if push_err := io_push_bytes(item, resp.body); push_err != nil {
		io_poison(item, error_message(push_err))
		io_done(item)
		return push_err
	}
	io_done(item)
	return nil
}

@(private)
handle_full_read :: proc(item: Sync_Io_Item) -> Error {
	req: C_Sync_Io_Full_Read
	code := native.c_sync_database_io_request_full_read(item, &req)
	if code != .Ok {
		io_poison(item, "failed to read full-read request")
		io_done(item)
		return status_to_error(code, "")
	}
	path := slice_ref_to_string(req.path, context.temp_allocator)
	f, ferr := os.open(path)
	if ferr == .Not_Exist {
		io_done(item)
		return nil
	}
	if ferr != nil {
		msg := fmt.tprintf("%v", ferr)
		io_poison(item, msg)
		io_done(item)
		return Io_Err{strings.clone(msg)}
	}
	defer os.close(f)

	buf := make([]u8, 64 * 1024, context.temp_allocator)
	for {
		n, rerr := os.read(f, buf)
		if n > 0 {
			if push_err := io_push_bytes(item, buf[:n]); push_err != nil {
				io_poison(item, error_message(push_err))
				io_done(item)
				return push_err
			}
		}
		if rerr == io.Error.EOF || (rerr == nil && n == 0) {
			break
		}
		if rerr != nil {
			msg := fmt.tprintf("%v", rerr)
			io_poison(item, msg)
			io_done(item)
			return Io_Err{strings.clone(msg)}
		}
	}
	io_done(item)
	return nil
}

@(private)
handle_full_write :: proc(item: Sync_Io_Item) -> Error {
	req: C_Sync_Io_Full_Write
	code := native.c_sync_database_io_request_full_write(item, &req)
	if code != .Ok {
		io_poison(item, "failed to read full-write request")
		io_done(item)
		return status_to_error(code, "")
	}
	path := slice_ref_to_string(req.path, context.temp_allocator)
	content: []u8
	if req.content.ptr != nil && req.content.len > 0 {
		content = ([^]u8)(req.content.ptr)[:req.content.len]
	}

	dir := filepath.dir(path)
	if len(dir) > 0 && dir != "." {
		_ = os.make_directory_all(dir)
	}
	tmp := strings.concatenate({path, ".tmp"}, context.temp_allocator)
	if werr := os.write_entire_file(tmp, content); werr != nil {
		msg := fmt.tprintf("%v", werr)
		io_poison(item, msg)
		io_done(item)
		return Io_Err{strings.clone(msg)}
	}
	if rerr := os.rename(tmp, path); rerr != nil {
		msg := fmt.tprintf("%v", rerr)
		io_poison(item, msg)
		io_done(item)
		return Io_Err{strings.clone(msg)}
	}
	io_done(item)
	return nil
}

@(private)
apply_busy_timeout :: proc(conn: Connection, timeout_ms: i64) {
	timeout := timeout_ms
	if timeout == 0 {
		timeout = DEFAULT_BUSY_TIMEOUT_MS
	} else if timeout < 0 {
		timeout = 0
	}
	if timeout > 0 {
		connection_set_busy_timeout_ms(conn, timeout)
	}
}

@(private)
destroy_sync_engine :: proc(engine: ^Sync_Engine) {
	if engine == nil {
		return
	}
	if engine.handle != nil {
		native.c_sync_database_deinit(engine.handle)
	}
	delete(engine.base_url)
	delete(engine.auth_token)
	delete(engine.namespace)
	free(engine)
}

// open_sync opens a local replica that tracks a Turso Cloud database.
// SQL uses the same exec/query API as open. Call push and pull to move changes.
open_sync :: proc(
	path: string,
	remote_url: string,
	auth_token: string,
	opts := Sync_Options{},
) -> (
	db: ^DB,
	err: Error,
) {
	if len(strings.trim_space(path)) == 0 {
		return nil, Misuse{"empty path"}
	}

	client_name := opts.client_name
	if len(client_name) == 0 {
		client_name = DEFAULT_SYNC_CLIENT_NAME
	}
	base_url := normalize_url(remote_url)

	db_cfg := Database_Config {
		path                  = path,
		experimental_features = opts.experimental_features,
		async_io              = true,
		encryption            = opts.encryption,
		open_flags            = opts.open_flags,
	}

	c_db: C_Database_Config
	c_db.async_io = 1
	c_db.path = required_cstring(db_cfg.path)
	c_db.experimental_features = optional_cstring(db_cfg.experimental_features)
	c_db.encryption_cipher = optional_cstring(db_cfg.encryption.cipher)
	c_db.encryption_hexkey = optional_cstring(db_cfg.encryption.hexkey)
	c_db.open_flags = u32(db_cfg.open_flags)

	c_sync: C_Sync_Database_Config
	c_sync.path = required_cstring(path)
	c_sync.remote_url = optional_cstring(base_url)
	c_sync.client_name = required_cstring(client_name)
	c_sync.long_poll_timeout_ms = opts.long_poll_timeout_ms
	c_sync.bootstrap_if_empty = !opts.skip_bootstrap
	c_sync.partial_bootstrap_strategy_prefix = opts.partial_bootstrap_prefix
	c_sync.partial_bootstrap_strategy_query = optional_cstring(opts.partial_bootstrap_query)
	c_sync.partial_bootstrap_segment_size = c.size_t(opts.partial_bootstrap_segment)
	c_sync.partial_bootstrap_prefetch = opts.partial_bootstrap_prefetch
	c_sync.remote_encryption_key = optional_cstring(opts.remote_encryption_key)
	c_sync.remote_encryption_cipher = optional_cstring(opts.remote_encryption_cipher)
	c_sync.push_operations_threshold = c.size_t(opts.push_operations_threshold)
	c_sync.pull_bytes_threshold = c.size_t(opts.pull_bytes_threshold)
	c_sync.logical_mvcc_pull = opts.logical_mvcc_pull

	engine := new(Sync_Engine)
	engine.base_url = strings.clone(strings.trim_right(base_url, "/"))
	engine.auth_token = strings.clone(strings.trim_space(auth_token))
	engine.namespace = strings.clone(opts.namespace)
	delete(base_url)

	err_ptr: cstring
	code := native.c_sync_database_new(&c_db, &c_sync, &engine.handle, &err_ptr)
	if code != .Ok {
		destroy_sync_engine(engine)
		return nil, status_to_error(code, take_c_string(err_ptr))
	}

	db = new(DB)
	db.sync = engine
	defer if err != nil {
		destroy(db)
		db = nil
	}

	create_op := sync_start_op(native.c_sync_database_create, engine.handle) or_return
	_, err = drive_until_done(db, create_op)
	native.c_sync_operation_deinit(create_op)
	if err != nil {
		return
	}

	connect_op := sync_start_op(native.c_sync_database_connect, engine.handle) or_return
	kind: Sync_Result_Kind
	kind, err = drive_until_done(db, connect_op)
	if err != nil {
		native.c_sync_operation_deinit(connect_op)
		return
	}
	if kind != .Connection {
		native.c_sync_operation_deinit(connect_op)
		err = Misuse{"unexpected result when connecting a synced database"}
		return
	}
	code = native.c_sync_operation_result_extract_connection(connect_op, &db.conn)
	native.c_sync_operation_deinit(connect_op)
	if code != .Ok {
		err = status_to_error(code, "")
		return
	}

	apply_busy_timeout(db.conn, opts.busy_timeout_ms)
	return db, nil
}

push :: proc(db: ^DB) -> Error {
	return run_void_op(db, native.c_sync_database_push_changes)
}

pull :: proc(db: ^DB) -> (applied: bool, err: Error) {
	if db == nil || db.sync == nil {
		return false, Misuse{"database is not opened with open_sync"}
	}
	wait_op := sync_start_op(native.c_sync_database_wait_changes, db.sync.handle) or_return
	kind: Sync_Result_Kind
	kind, err = drive_until_done(db, wait_op)
	if err != nil {
		native.c_sync_operation_deinit(wait_op)
		return
	}
	if kind != .Changes {
		native.c_sync_operation_deinit(wait_op)
		return false, Misuse{"unexpected result for wait_changes"}
	}
	changes: Sync_Changes
	code := native.c_sync_operation_result_extract_changes(wait_op, &changes)
	native.c_sync_operation_deinit(wait_op)
	if code != .Ok {
		return false, status_to_error(code, "")
	}
	if changes == nil {
		return false, nil
	}

	err_ptr: cstring
	apply_op: Sync_Operation
	code = native.c_sync_database_apply_changes(db.sync.handle, changes, &apply_op, &err_ptr)
	if code != .Ok {
		return false, status_to_error(code, take_c_string(err_ptr))
	}
	_, err = drive_until_done(db, apply_op)
	native.c_sync_operation_deinit(apply_op)
	if err != nil {
		return
	}
	return true, nil
}

stats :: proc(db: ^DB) -> (out: Sync_Stats, err: Error) {
	if db == nil || db.sync == nil {
		return {}, Misuse{"database is not opened with open_sync"}
	}
	op := sync_start_op(native.c_sync_database_stats, db.sync.handle) or_return
	kind: Sync_Result_Kind
	kind, err = drive_until_done(db, op)
	if err != nil {
		native.c_sync_operation_deinit(op)
		return
	}
	if kind != .Stats {
		native.c_sync_operation_deinit(op)
		return {}, Misuse{"unexpected result for stats"}
	}
	raw: C_Sync_Stats
	code := native.c_sync_operation_result_extract_stats(op, &raw)
	if code != .Ok {
		native.c_sync_operation_deinit(op)
		return {}, status_to_error(code, "")
	}
	out = Sync_Stats {
		cdc_operations         = raw.cdc_operations,
		main_wal_size          = raw.main_wal_size,
		revert_wal_size        = raw.revert_wal_size,
		last_pull_unix_time    = raw.last_pull_unix_time,
		last_push_unix_time    = raw.last_push_unix_time,
		network_sent_bytes     = raw.network_sent_bytes,
		network_received_bytes = raw.network_received_bytes,
		revision               = slice_ref_to_string(raw.revision),
	}
	native.c_sync_operation_deinit(op)
	return out, nil
}

checkpoint :: proc(db: ^DB) -> Error {
	return run_void_op(db, native.c_sync_database_checkpoint)
}
