package turso

import "base:runtime"
import "core:c"
import "core:dynlib"
import "core:fmt"

@(private)
LIB_NAME :: "libturso_sync_sdk_kit.dylib" when ODIN_OS == .Darwin else "libturso_sync_sdk_kit.so"

@(private)
LIB_PLAT :: "darwin-arm64" when (ODIN_OS == .Darwin && ODIN_ARCH == .arm64) else "darwin-amd64" when (ODIN_OS == .Darwin && ODIN_ARCH == .amd64) else "linux-arm64" when (ODIN_OS == .Linux && ODIN_ARCH == .arm64) else "linux-amd64" when (ODIN_OS == .Linux && ODIN_ARCH == .amd64) else ""

when LIB_PLAT == "" {
	#panic("unsupported OS/arch for Turso Odin bindings (darwin-arm64, darwin-amd64, linux-amd64, linux-arm64)")
}

@(private)
LIB :: "libs/" + LIB_PLAT + "/" + LIB_NAME

when !#exists(LIB) {
	#panic("missing " + #directory + LIB + " — clone niveksoft/turso-odin with binaries, or run `make -C bindings/odin install-lib` in the Turso repo")
}

// Local sdk-kit symbols (37) plus turso_sync.h (29). One dylib exports both.
NATIVE_SYMBOL_COUNT :: 66

@(private)
Native_Lib :: struct {
	__handle: dynlib.Library,
	c_version: proc "c" () -> cstring `dynlib:"turso_version"`,
	c_setup: proc "c" (config: ^C_Config, error_opt_out: ^cstring) -> Status_Code `dynlib:"turso_setup"`,
	c_database_new: proc "c" (
		config: ^C_Database_Config,
		database: ^Database,
		error_opt_out: ^cstring,
	) -> Status_Code `dynlib:"turso_database_new"`,
	c_database_open: proc "c" (database: Database, error_opt_out: ^cstring) -> Status_Code `dynlib:"turso_database_open"`,
	c_database_connect: proc "c" (
		self: Database,
		connection: ^Connection,
		error_opt_out: ^cstring,
	) -> Status_Code `dynlib:"turso_database_connect"`,
	c_connection_set_busy_timeout_ms: proc "c" (self: Connection, timeout_ms: i64) `dynlib:"turso_connection_set_busy_timeout_ms"`,
	c_connection_get_autocommit: proc "c" (self: Connection) -> bool `dynlib:"turso_connection_get_autocommit"`,
	c_connection_last_insert_rowid: proc "c" (self: Connection) -> i64 `dynlib:"turso_connection_last_insert_rowid"`,
	c_connection_prepare_single: proc "c" (
		self: Connection,
		sql: cstring,
		statement: ^Statement,
		error_opt_out: ^cstring,
	) -> Status_Code `dynlib:"turso_connection_prepare_single"`,
	c_connection_prepare_first: proc "c" (
		self: Connection,
		sql: cstring,
		statement: ^Statement,
		tail_idx: ^c.size_t,
		error_opt_out: ^cstring,
	) -> Status_Code `dynlib:"turso_connection_prepare_first"`,
	c_connection_close: proc "c" (self: Connection, error_opt_out: ^cstring) -> Status_Code `dynlib:"turso_connection_close"`,
	c_statement_execute: proc "c" (
		self: Statement,
		rows_changes: ^u64,
		error_opt_out: ^cstring,
	) -> Status_Code `dynlib:"turso_statement_execute"`,
	c_statement_step: proc "c" (self: Statement, error_opt_out: ^cstring) -> Status_Code `dynlib:"turso_statement_step"`,
	c_statement_run_io: proc "c" (self: Statement, error_opt_out: ^cstring) -> Status_Code `dynlib:"turso_statement_run_io"`,
	c_statement_reset: proc "c" (self: Statement, error_opt_out: ^cstring) -> Status_Code `dynlib:"turso_statement_reset"`,
	c_statement_finalize: proc "c" (self: Statement, error_opt_out: ^cstring) -> Status_Code `dynlib:"turso_statement_finalize"`,
	c_statement_n_change: proc "c" (self: Statement) -> i64 `dynlib:"turso_statement_n_change"`,
	c_statement_column_count: proc "c" (self: Statement) -> i64 `dynlib:"turso_statement_column_count"`,
	c_statement_column_name: proc "c" (self: Statement, index: c.size_t) -> cstring `dynlib:"turso_statement_column_name"`,
	c_statement_column_decltype: proc "c" (self: Statement, index: c.size_t) -> cstring `dynlib:"turso_statement_column_decltype"`,
	c_statement_row_value_kind: proc "c" (self: Statement, index: c.size_t) -> Type `dynlib:"turso_statement_row_value_kind"`,
	c_statement_row_value_bytes_count: proc "c" (self: Statement, index: c.size_t) -> i64 `dynlib:"turso_statement_row_value_bytes_count"`,
	c_statement_row_value_bytes_ptr: proc "c" (self: Statement, index: c.size_t) -> rawptr `dynlib:"turso_statement_row_value_bytes_ptr"`,
	c_statement_row_value_int: proc "c" (self: Statement, index: c.size_t) -> i64 `dynlib:"turso_statement_row_value_int"`,
	c_statement_row_value_double: proc "c" (self: Statement, index: c.size_t) -> f64 `dynlib:"turso_statement_row_value_double"`,
	c_statement_named_position: proc "c" (self: Statement, name: cstring) -> i64 `dynlib:"turso_statement_named_position"`,
	c_statement_parameters_count: proc "c" (self: Statement) -> i64 `dynlib:"turso_statement_parameters_count"`,
	c_statement_parameter_name: proc "c" (self: Statement, index: i64) -> cstring `dynlib:"turso_statement_parameter_name"`,
	c_statement_bind_positional_null: proc "c" (self: Statement, position: c.size_t) -> Status_Code `dynlib:"turso_statement_bind_positional_null"`,
	c_statement_bind_positional_int: proc "c" (
		self: Statement,
		position: c.size_t,
		value: i64,
	) -> Status_Code `dynlib:"turso_statement_bind_positional_int"`,
	c_statement_bind_positional_double: proc "c" (
		self: Statement,
		position: c.size_t,
		value: f64,
	) -> Status_Code `dynlib:"turso_statement_bind_positional_double"`,
	c_statement_bind_positional_blob: proc "c" (
		self: Statement,
		position: c.size_t,
		ptr: [^]u8,
		len: c.size_t,
	) -> Status_Code `dynlib:"turso_statement_bind_positional_blob"`,
	c_statement_bind_positional_text: proc "c" (
		self: Statement,
		position: c.size_t,
		ptr: [^]u8,
		len: c.size_t,
	) -> Status_Code `dynlib:"turso_statement_bind_positional_text"`,
	c_str_deinit: proc "c" (self: cstring) `dynlib:"turso_str_deinit"`,
	c_database_deinit: proc "c" (self: Database) `dynlib:"turso_database_deinit"`,
	c_connection_deinit: proc "c" (self: Connection) `dynlib:"turso_connection_deinit"`,
	c_statement_deinit: proc "c" (self: Statement) `dynlib:"turso_statement_deinit"`,
	c_sync_database_new: proc "c" (
		db_config: ^C_Database_Config,
		sync_config: ^C_Sync_Database_Config,
		database: ^Sync_Database,
		error_opt_out: ^cstring,
	) -> Status_Code `dynlib:"turso_sync_database_new"`,
	c_sync_database_open: proc "c" (
		self: Sync_Database,
		operation: ^Sync_Operation,
		error_opt_out: ^cstring,
	) -> Status_Code `dynlib:"turso_sync_database_open"`,
	c_sync_database_create: proc "c" (
		self: Sync_Database,
		operation: ^Sync_Operation,
		error_opt_out: ^cstring,
	) -> Status_Code `dynlib:"turso_sync_database_create"`,
	c_sync_database_connect: proc "c" (
		self: Sync_Database,
		operation: ^Sync_Operation,
		error_opt_out: ^cstring,
	) -> Status_Code `dynlib:"turso_sync_database_connect"`,
	c_sync_database_stats: proc "c" (
		self: Sync_Database,
		operation: ^Sync_Operation,
		error_opt_out: ^cstring,
	) -> Status_Code `dynlib:"turso_sync_database_stats"`,
	c_sync_database_checkpoint: proc "c" (
		self: Sync_Database,
		operation: ^Sync_Operation,
		error_opt_out: ^cstring,
	) -> Status_Code `dynlib:"turso_sync_database_checkpoint"`,
	c_sync_database_push_changes: proc "c" (
		self: Sync_Database,
		operation: ^Sync_Operation,
		error_opt_out: ^cstring,
	) -> Status_Code `dynlib:"turso_sync_database_push_changes"`,
	c_sync_database_wait_changes: proc "c" (
		self: Sync_Database,
		operation: ^Sync_Operation,
		error_opt_out: ^cstring,
	) -> Status_Code `dynlib:"turso_sync_database_wait_changes"`,
	c_sync_database_apply_changes: proc "c" (
		self: Sync_Database,
		changes: Sync_Changes,
		operation: ^Sync_Operation,
		error_opt_out: ^cstring,
	) -> Status_Code `dynlib:"turso_sync_database_apply_changes"`,
	c_sync_operation_resume: proc "c" (self: Sync_Operation, error_opt_out: ^cstring) -> Status_Code `dynlib:"turso_sync_operation_resume"`,
	c_sync_operation_result_kind: proc "c" (self: Sync_Operation) -> Sync_Result_Kind `dynlib:"turso_sync_operation_result_kind"`,
	c_sync_operation_result_extract_connection: proc "c" (
		self: Sync_Operation,
		connection: ^Connection,
	) -> Status_Code `dynlib:"turso_sync_operation_result_extract_connection"`,
	c_sync_operation_result_extract_changes: proc "c" (
		self: Sync_Operation,
		changes: ^Sync_Changes,
	) -> Status_Code `dynlib:"turso_sync_operation_result_extract_changes"`,
	c_sync_operation_result_extract_stats: proc "c" (
		self: Sync_Operation,
		stats: ^C_Sync_Stats,
	) -> Status_Code `dynlib:"turso_sync_operation_result_extract_stats"`,
	c_sync_database_io_take_item: proc "c" (
		self: Sync_Database,
		item: ^Sync_Io_Item,
		error_opt_out: ^cstring,
	) -> Status_Code `dynlib:"turso_sync_database_io_take_item"`,
	c_sync_database_io_step_callbacks: proc "c" (
		self: Sync_Database,
		error_opt_out: ^cstring,
	) -> Status_Code `dynlib:"turso_sync_database_io_step_callbacks"`,
	c_sync_database_io_request_kind: proc "c" (self: Sync_Io_Item) -> Sync_Io_Kind `dynlib:"turso_sync_database_io_request_kind"`,
	c_sync_database_io_request_http: proc "c" (self: Sync_Io_Item, request: ^C_Sync_Io_Http_Request) -> Status_Code `dynlib:"turso_sync_database_io_request_http"`,
	c_sync_database_io_request_http_header: proc "c" (
		self: Sync_Io_Item,
		index: c.size_t,
		header: ^C_Sync_Io_Http_Header,
	) -> Status_Code `dynlib:"turso_sync_database_io_request_http_header"`,
	c_sync_database_io_request_full_read: proc "c" (
		self: Sync_Io_Item,
		request: ^C_Sync_Io_Full_Read,
	) -> Status_Code `dynlib:"turso_sync_database_io_request_full_read"`,
	c_sync_database_io_request_full_write: proc "c" (
		self: Sync_Io_Item,
		request: ^C_Sync_Io_Full_Write,
	) -> Status_Code `dynlib:"turso_sync_database_io_request_full_write"`,
	c_sync_database_io_poison: proc "c" (self: Sync_Io_Item, err: ^Slice_Ref) -> Status_Code `dynlib:"turso_sync_database_io_poison"`,
	c_sync_database_io_status: proc "c" (self: Sync_Io_Item, status: i32) -> Status_Code `dynlib:"turso_sync_database_io_status"`,
	c_sync_database_io_push_buffer: proc "c" (self: Sync_Io_Item, buffer: ^Slice_Ref) -> Status_Code `dynlib:"turso_sync_database_io_push_buffer"`,
	c_sync_database_io_done: proc "c" (self: Sync_Io_Item) -> Status_Code `dynlib:"turso_sync_database_io_done"`,
	c_sync_database_deinit: proc "c" (self: Sync_Database) `dynlib:"turso_sync_database_deinit"`,
	c_sync_operation_deinit: proc "c" (self: Sync_Operation) `dynlib:"turso_sync_operation_deinit"`,
	c_sync_database_io_item_deinit: proc "c" (self: Sync_Io_Item) `dynlib:"turso_sync_database_io_item_deinit"`,
	c_sync_changes_deinit: proc "c" (self: Sync_Changes) `dynlib:"turso_sync_changes_deinit"`,
}

@(private)
native: Native_Lib

@(init)
load_native_lib :: proc "contextless" () {
	context = runtime.default_context()
	path := #directory + LIB
	count, ok := dynlib.initialize_symbols(&native, path)
	if !ok {
		fmt.panicf("failed to load Turso native library at %s: %s", path, dynlib.last_error())
	}
	if count != NATIVE_SYMBOL_COUNT {
		fmt.panicf("Turso native library is missing symbols (got %d, want %d)", count, NATIVE_SYMBOL_COUNT)
	}
}

Status_Code :: enum i32 {
	Ok              = 0,
	Done            = 1,
	Row             = 2,
	Io              = 3,
	Busy            = 4,
	Interrupt       = 5,
	Busy_Snapshot   = 6,
	Error           = 127,
	Misuse          = 128,
	Constraint      = 129,
	Read_Only       = 130,
	Database_Full   = 131,
	Not_A_Db        = 132,
	Corrupt         = 133,
	Io_Err          = 134,
}

Type :: enum i32 {
	Unknown = 0,
	Integer = 1,
	Real    = 2,
	Text    = 3,
	Blob    = 4,
	Null    = 5,
}

Tracing_Level :: enum i32 {
	Error = 1,
	Warn  = 2,
	Info  = 3,
	Debug = 4,
	Trace = 5,
}

Open_Flags :: enum u32 {
	Default   = 0,
	Read_Only = 1,
}

Sync_Io_Kind :: enum i32 {
	None       = 0,
	Http       = 1,
	Full_Read  = 2,
	Full_Write = 3,
}

Sync_Result_Kind :: enum i32 {
	None       = 0,
	Connection = 1,
	Changes    = 2,
	Stats      = 3,
}

C_Database :: struct {}
C_Connection :: struct {}
C_Statement :: struct {}
C_Sync_Database :: struct {}
C_Sync_Operation :: struct {}
C_Sync_Io_Item :: struct {}
C_Sync_Changes :: struct {}

Database :: ^C_Database
Connection :: ^C_Connection
Statement :: ^C_Statement
Sync_Database :: ^C_Sync_Database
Sync_Operation :: ^C_Sync_Operation
Sync_Io_Item :: ^C_Sync_Io_Item
Sync_Changes :: ^C_Sync_Changes

Slice_Ref :: struct {
	ptr: rawptr,
	len: c.size_t,
}

C_Log :: struct {
	message:   cstring,
	target:    cstring,
	file:      cstring,
	timestamp: u64,
	line:      c.size_t,
	level:     Tracing_Level,
}

C_Config :: struct {
	logger:    proc "c" (log: ^C_Log),
	log_level: cstring,
}

C_Database_Config :: struct {
	async_io:              u64,
	path:                  cstring,
	experimental_features: cstring,
	vfs:                   cstring,
	encryption_cipher:     cstring,
	encryption_hexkey:     cstring,
	page_codec:            rawptr,
	open_flags:            u32,
}

C_Sync_Database_Config :: struct {
	path:                              cstring,
	remote_url:                        cstring,
	client_name:                       cstring,
	long_poll_timeout_ms:              i32,
	bootstrap_if_empty:                bool,
	reserved_bytes:                    i32,
	partial_bootstrap_strategy_prefix: i32,
	partial_bootstrap_strategy_query:  cstring,
	partial_bootstrap_segment_size:    c.size_t,
	partial_bootstrap_prefetch:        bool,
	remote_encryption_key:             cstring,
	remote_encryption_cipher:          cstring,
	push_operations_threshold:         c.size_t,
	pull_bytes_threshold:              c.size_t,
	logical_mvcc_pull:                 bool,
}

C_Sync_Io_Http_Request :: struct {
	url:     Slice_Ref,
	method:  Slice_Ref,
	path:    Slice_Ref,
	body:    Slice_Ref,
	headers: i32,
}

C_Sync_Io_Http_Header :: struct {
	key:   Slice_Ref,
	value: Slice_Ref,
}

C_Sync_Io_Full_Read :: struct {
	path: Slice_Ref,
}

C_Sync_Io_Full_Write :: struct {
	path:    Slice_Ref,
	content: Slice_Ref,
}

C_Sync_Stats :: struct {
	cdc_operations:          i64,
	main_wal_size:           i64,
	revert_wal_size:         i64,
	last_pull_unix_time:     i64,
	last_push_unix_time:     i64,
	network_sent_bytes:      i64,
	network_received_bytes:  i64,
	revision:                Slice_Ref,
}

when ODIN_ARCH == .amd64 || ODIN_ARCH == .arm64 {
	#assert(size_of(C_Database_Config) == 64)
	#assert(offset_of(C_Database_Config, open_flags) == 56)
	#assert(size_of(Slice_Ref) == 16)
	#assert(offset_of(C_Sync_Database_Config, path) == 0)
	#assert(offset_of(C_Sync_Database_Config, remote_url) == 8)
	#assert(offset_of(C_Sync_Database_Config, client_name) == 16)
	#assert(offset_of(C_Sync_Database_Config, long_poll_timeout_ms) == 24)
	#assert(offset_of(C_Sync_Database_Config, bootstrap_if_empty) == 28)
	#assert(offset_of(C_Sync_Database_Config, reserved_bytes) == 32)
	#assert(offset_of(C_Sync_Database_Config, partial_bootstrap_strategy_prefix) == 36)
	#assert(offset_of(C_Sync_Database_Config, partial_bootstrap_strategy_query) == 40)
	#assert(offset_of(C_Sync_Database_Config, partial_bootstrap_segment_size) == 48)
	#assert(offset_of(C_Sync_Database_Config, partial_bootstrap_prefetch) == 56)
	#assert(offset_of(C_Sync_Database_Config, remote_encryption_key) == 64)
	#assert(offset_of(C_Sync_Database_Config, remote_encryption_cipher) == 72)
	#assert(offset_of(C_Sync_Database_Config, push_operations_threshold) == 80)
	#assert(offset_of(C_Sync_Database_Config, pull_bytes_threshold) == 88)
	#assert(offset_of(C_Sync_Database_Config, logical_mvcc_pull) == 96)
	#assert(offset_of(C_Sync_Io_Http_Request, headers) == 64)
	#assert(size_of(C_Sync_Stats) == 72)
}
