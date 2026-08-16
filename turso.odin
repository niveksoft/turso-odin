package turso

import "base:runtime"
import "core:c"
import "core:strings"

Log :: struct {
	message:   string,
	target:    string,
	file:      string,
	timestamp: u64,
	line:      uint,
	level:     Tracing_Level,
}

Config :: struct {
	logger:    proc(log: Log),
	log_level: string,
}

Database_Encryption :: struct {
	cipher: string,
	hexkey: string,
}

Database_Config :: struct {
	path:                   string,
	experimental_features:  string,
	async_io:               bool,
	vfs:                    string,
	encryption:             Database_Encryption,
	open_flags:             Open_Flags,
}

@(private)
g_logger: proc(log: Log)

@(private)
c_logger :: proc "c" (log: ^C_Log) {
	context = runtime.default_context()
	if g_logger == nil || log == nil {
		return
	}
	g_logger(Log {
		message   = string(log.message),
		target    = string(log.target),
		file      = string(log.file),
		timestamp = log.timestamp,
		line      = uint(log.line),
		level     = log.level,
	})
}

@(private)
optional_cstring :: proc(s: string) -> cstring {
	if len(s) == 0 {
		return nil
	}
	return strings.clone_to_cstring(s, context.temp_allocator)
}

@(private)
required_cstring :: proc(s: string) -> cstring {
	return strings.clone_to_cstring(s, context.temp_allocator)
}

@(private)
take_c_string :: proc(p: cstring) -> string {
	if p == nil {
		return ""
	}
	s := strings.clone_from_cstring(p)
	native.c_str_deinit(p)
	return s
}

version :: proc() -> string {
	return string(native.c_version())
}

setup :: proc(config: Config) -> Error {
	cconf: C_Config
	if config.logger != nil {
		g_logger = config.logger
		cconf.logger = c_logger
	}
	cconf.log_level = optional_cstring(config.log_level)

	err_ptr: cstring
	code := native.c_setup(&cconf, &err_ptr)
	if code == .Ok {
		return nil
	}
	return status_to_error(code, take_c_string(err_ptr))
}

database_create :: proc(config: Database_Config) -> (db: Database, err: Error) {
	cconf: C_Database_Config
	cconf.async_io = 1 if config.async_io else 0
	cconf.path = required_cstring(config.path)
	cconf.experimental_features = optional_cstring(config.experimental_features)
	cconf.vfs = optional_cstring(config.vfs)
	cconf.encryption_cipher = optional_cstring(config.encryption.cipher)
	cconf.encryption_hexkey = optional_cstring(config.encryption.hexkey)
	cconf.open_flags = u32(config.open_flags)

	err_ptr: cstring
	code := native.c_database_new(&cconf, &db, &err_ptr)
	if code == .Ok {
		return db, nil
	}
	return nil, status_to_error(code, take_c_string(err_ptr))
}

database_open :: proc(db: Database) -> Error {
	err_ptr: cstring
	code := native.c_database_open(db, &err_ptr)
	if code == .Ok {
		return nil
	}
	return status_to_error(code, take_c_string(err_ptr))
}

database_connect :: proc(db: Database) -> (conn: Connection, err: Error) {
	err_ptr: cstring
	code := native.c_database_connect(db, &conn, &err_ptr)
	if code == .Ok {
		return conn, nil
	}
	return nil, status_to_error(code, take_c_string(err_ptr))
}

database_deinit :: proc(db: Database) {
	native.c_database_deinit(db)
}

connection_get_autocommit :: proc(conn: Connection) -> bool {
	return native.c_connection_get_autocommit(conn)
}

connection_set_busy_timeout_ms :: proc(conn: Connection, timeout_ms: i64) {
	native.c_connection_set_busy_timeout_ms(conn, timeout_ms)
}

connection_last_insert_rowid :: proc(conn: Connection) -> i64 {
	return native.c_connection_last_insert_rowid(conn)
}

connection_prepare :: proc(conn: Connection, sql: string) -> (stmt: Statement, err: Error) {
	csql := required_cstring(sql)
	err_ptr: cstring
	code := native.c_connection_prepare_single(conn, csql, &stmt, &err_ptr)
	if code == .Ok {
		return stmt, nil
	}
	return nil, status_to_error(code, take_c_string(err_ptr))
}

connection_prepare_first :: proc(
	conn: Connection,
	sql: string,
) -> (
	stmt: Statement,
	tail: int,
	err: Error,
) {
	csql := required_cstring(sql)
	tail_idx: c.size_t
	err_ptr: cstring
	code := native.c_connection_prepare_first(conn, csql, &stmt, &tail_idx, &err_ptr)
	if code == .Ok {
		return stmt, int(tail_idx), nil
	}
	return nil, 0, status_to_error(code, take_c_string(err_ptr))
}

connection_close :: proc(conn: Connection) -> Error {
	err_ptr: cstring
	code := native.c_connection_close(conn, &err_ptr)
	if code == .Ok {
		return nil
	}
	return status_to_error(code, take_c_string(err_ptr))
}

connection_deinit :: proc(conn: Connection) {
	native.c_connection_deinit(conn)
}

// Extra_IO runs alongside statement_run_io. Sync connections use it to drain the
// Cloud IO queue (HTTP + atomic file read/write) the same way Go's extraIo hook does.
Extra_IO :: struct {
	data: rawptr,
	call: proc(data: rawptr) -> Error,
}

connection_exec :: proc(conn: Connection, sql: string, extra: Extra_IO = {}) -> (changes: u64, err: Error) {
	stmt := connection_prepare(conn, sql) or_return
	defer {
		_ = statement_finalize(stmt, extra)
		statement_deinit(stmt)
	}
	return statement_execute(stmt, extra)
}

statement_run_io :: proc(stmt: Statement, extra: Extra_IO = {}) -> Error {
	if extra.call != nil {
		extra.call(extra.data) or_return
	}
	err_ptr: cstring
	code := native.c_statement_run_io(stmt, &err_ptr)
	if code == .Ok {
		return nil
	}
	return status_to_error(code, take_c_string(err_ptr))
}

statement_execute :: proc(stmt: Statement, extra: Extra_IO = {}) -> (changes: u64, err: Error) {
	for {
		err_ptr: cstring
		code := native.c_statement_execute(stmt, &changes, &err_ptr)
		switch code {
		case .Ok, .Done, .Row:
			return changes, nil
		case .Io:
			statement_run_io(stmt, extra) or_return
		case .Busy, .Interrupt, .Busy_Snapshot, .Error, .Misuse, .Constraint, .Read_Only,
		     .Database_Full, .Not_A_Db, .Corrupt, .Io_Err:
			return 0, status_to_error(code, take_c_string(err_ptr))
		}
	}
}

statement_step :: proc(stmt: Statement, extra: Extra_IO = {}) -> (has_row: bool, err: Error) {
	for {
		err_ptr: cstring
		code := native.c_statement_step(stmt, &err_ptr)
		switch code {
		case .Row:
			return true, nil
		case .Ok, .Done:
			return false, nil
		case .Io:
			statement_run_io(stmt, extra) or_return
		case .Busy, .Interrupt, .Busy_Snapshot, .Error, .Misuse, .Constraint, .Read_Only,
		     .Database_Full, .Not_A_Db, .Corrupt, .Io_Err:
			return false, status_to_error(code, take_c_string(err_ptr))
		}
	}
}

statement_reset :: proc(stmt: Statement, extra: Extra_IO = {}) -> Error {
	for {
		err_ptr: cstring
		code := native.c_statement_reset(stmt, &err_ptr)
		switch code {
		case .Ok, .Done:
			return nil
		case .Io:
			statement_run_io(stmt, extra) or_return
		case .Row, .Busy, .Interrupt, .Busy_Snapshot, .Error, .Misuse, .Constraint, .Read_Only,
		     .Database_Full, .Not_A_Db, .Corrupt, .Io_Err:
			return status_to_error(code, take_c_string(err_ptr))
		}
	}
}

statement_finalize :: proc(stmt: Statement, extra: Extra_IO = {}) -> Error {
	for {
		err_ptr: cstring
		code := native.c_statement_finalize(stmt, &err_ptr)
		switch code {
		case .Ok, .Done:
			return nil
		case .Io:
			statement_run_io(stmt, extra) or_return
		case .Row, .Busy, .Interrupt, .Busy_Snapshot, .Error, .Misuse, .Constraint, .Read_Only,
		     .Database_Full, .Not_A_Db, .Corrupt, .Io_Err:
			return status_to_error(code, take_c_string(err_ptr))
		}
	}
}

statement_changes :: proc(stmt: Statement) -> i64 {
	return native.c_statement_n_change(stmt)
}

statement_column_count :: proc(stmt: Statement) -> int {
	return int(native.c_statement_column_count(stmt))
}

statement_column_name :: proc(stmt: Statement, index: int) -> string {
	return take_c_string(native.c_statement_column_name(stmt, c.size_t(index)))
}

statement_column_decltype :: proc(stmt: Statement, index: int) -> string {
	return take_c_string(native.c_statement_column_decltype(stmt, c.size_t(index)))
}

statement_row_type :: proc(stmt: Statement, index: int) -> Type {
	return native.c_statement_row_value_kind(stmt, c.size_t(index))
}

statement_row_int :: proc(stmt: Statement, index: int) -> i64 {
	return native.c_statement_row_value_int(stmt, c.size_t(index))
}

statement_row_float :: proc(stmt: Statement, index: int) -> f64 {
	return native.c_statement_row_value_double(stmt, c.size_t(index))
}

statement_row_text :: proc(stmt: Statement, index: int, allocator := context.allocator) -> string {
	n := native.c_statement_row_value_bytes_count(stmt, c.size_t(index))
	if n <= 0 {
		return ""
	}
	ptr := native.c_statement_row_value_bytes_ptr(stmt, c.size_t(index))
	if ptr == nil {
		return ""
	}
	bytes := ([^]u8)(ptr)[:n]
	return strings.clone_from_bytes(bytes, allocator)
}

statement_row_blob :: proc(stmt: Statement, index: int, allocator := context.allocator) -> []u8 {
	n := native.c_statement_row_value_bytes_count(stmt, c.size_t(index))
	if n <= 0 {
		return nil
	}
	ptr := native.c_statement_row_value_bytes_ptr(stmt, c.size_t(index))
	if ptr == nil {
		return nil
	}
	bytes := ([^]u8)(ptr)[:n]
	cloned := make([]u8, n, allocator)
	copy(cloned, bytes)
	return cloned
}

statement_named_position :: proc(stmt: Statement, name: string) -> int {
	return int(native.c_statement_named_position(stmt, required_cstring(name)))
}

statement_parameter_count :: proc(stmt: Statement) -> int {
	return int(native.c_statement_parameters_count(stmt))
}

statement_parameter_name :: proc(stmt: Statement, index: int) -> string {
	return take_c_string(native.c_statement_parameter_name(stmt, i64(index)))
}

statement_bind_null :: proc(stmt: Statement, position: int) -> Error {
	code := native.c_statement_bind_positional_null(stmt, c.size_t(position))
	if code == .Ok {
		return nil
	}
	return status_to_error(code, "")
}

statement_bind_int :: proc(stmt: Statement, position: int, value: int) -> Error {
	return statement_bind_i64(stmt, position, i64(value))
}

statement_bind_i64 :: proc(stmt: Statement, position: int, value: i64) -> Error {
	code := native.c_statement_bind_positional_int(stmt, c.size_t(position), value)
	if code == .Ok {
		return nil
	}
	return status_to_error(code, "")
}

statement_bind_f64 :: proc(stmt: Statement, position: int, value: f64) -> Error {
	code := native.c_statement_bind_positional_double(stmt, c.size_t(position), value)
	if code == .Ok {
		return nil
	}
	return status_to_error(code, "")
}

statement_bind_text :: proc(stmt: Statement, position: int, value: string) -> Error {
	ptr: [^]u8
	n: c.size_t
	if len(value) > 0 {
		ptr = raw_data(value)
		n = c.size_t(len(value))
	}
	code := native.c_statement_bind_positional_text(stmt, c.size_t(position), ptr, n)
	if code == .Ok {
		return nil
	}
	return status_to_error(code, "")
}

statement_bind_blob :: proc(stmt: Statement, position: int, value: []u8) -> Error {
	ptr: [^]u8
	n: c.size_t
	if len(value) > 0 {
		ptr = raw_data(value)
		n = c.size_t(len(value))
	}
	code := native.c_statement_bind_positional_blob(stmt, c.size_t(position), ptr, n)
	if code == .Ok {
		return nil
	}
	return status_to_error(code, "")
}

statement_bind :: proc {
	statement_bind_null,
	statement_bind_int,
	statement_bind_f64,
	statement_bind_text,
	statement_bind_blob,
}

statement_deinit :: proc(stmt: Statement) {
	native.c_statement_deinit(stmt)
}
