package turso

import "core:fmt"

// DB is an open Turso database and its connection.
DB :: struct {
	raw:  Database,
	conn: Connection,
}

Open_Options :: struct {
	experimental_features: string,
	async_io:              bool,
	vfs:                    string,
	encryption:             Database_Encryption,
	open_flags:             Open_Flags,
	busy_timeout_ms:        i64,
}

// Rows is an in-progress SELECT (or RETURNING) statement.
// Call next until it returns false, then destroy.
Rows :: struct {
	stmt: Statement,
	err:  Error,
}

// Stmt is a prepared statement for repeated bind/exec or query.
Stmt :: struct {
	handle: Statement,
}

open :: proc(path: string, opts := Open_Options{}) -> (db: ^DB, err: Error) {
	raw, create_err := database_create(Database_Config {
		path                  = path,
		experimental_features = opts.experimental_features,
		async_io              = opts.async_io,
		vfs                   = opts.vfs,
		encryption            = opts.encryption,
		open_flags            = opts.open_flags,
	})
	if create_err != nil {
		return nil, create_err
	}

	if err = database_open(raw); err != nil {
		database_deinit(raw)
		return nil, err
	}

	conn: Connection
	conn, err = database_connect(raw)
	if err != nil {
		database_deinit(raw)
		return nil, err
	}

	if opts.busy_timeout_ms > 0 {
		connection_set_busy_timeout_ms(conn, opts.busy_timeout_ms)
	}

	db = new(DB)
	db.raw = raw
	db.conn = conn
	return db, nil
}

destroy_db :: proc(db: ^DB) {
	if db == nil {
		return
	}
	if db.conn != nil {
		_ = connection_close(db.conn)
		connection_deinit(db.conn)
	}
	if db.raw != nil {
		database_deinit(db.raw)
	}
	free(db)
}

destroy_rows :: proc(rows: ^Rows) {
	if rows == nil || rows.stmt == nil {
		return
	}
	_ = statement_finalize(rows.stmt)
	statement_deinit(rows.stmt)
	rows.stmt = nil
}

destroy_stmt :: proc(stmt: ^Stmt) {
	if stmt == nil || stmt.handle == nil {
		return
	}
	_ = statement_finalize(stmt.handle)
	statement_deinit(stmt.handle)
	stmt.handle = nil
}

destroy :: proc {
	destroy_db,
	destroy_rows,
	destroy_stmt,
}

autocommit :: proc(db: ^DB) -> bool {
	return connection_get_autocommit(db.conn)
}

last_insert_rowid :: proc(db: ^DB) -> i64 {
	return connection_last_insert_rowid(db.conn)
}

exec :: proc(db: ^DB, sql: string, args: ..any) -> (changes: u64, err: Error) {
	if len(args) == 0 {
		return exec_script(db, sql)
	}

	stmt := connection_prepare(db.conn, sql) or_return
	defer finish_handle(stmt)
	for arg, i in args {
		bind_arg(stmt, i + 1, arg) or_return
	}
	return statement_execute(stmt)
}

query :: proc(db: ^DB, sql: string, args: ..any) -> (rows: Rows, err: Error) {
	stmt := connection_prepare(db.conn, sql) or_return
	for arg, i in args {
		if err = bind_arg(stmt, i + 1, arg); err != nil {
			finish_handle(stmt)
			return {}, err
		}
	}
	return Rows{stmt = stmt}, nil
}

next :: proc(rows: ^Rows) -> bool {
	if rows == nil || rows.stmt == nil {
		return false
	}
	has_row: bool
	has_row, rows.err = statement_step(rows.stmt)
	if rows.err != nil {
		return false
	}
	return has_row
}

column_count :: proc(rows: ^Rows) -> int {
	return statement_column_count(rows.stmt)
}

column_name :: proc(rows: ^Rows, index: int) -> string {
	return statement_column_name(rows.stmt, index)
}

column_type :: proc(rows: ^Rows, index: int) -> Type {
	return statement_row_type(rows.stmt, index)
}

column_int :: proc(rows: ^Rows, index: int) -> i64 {
	return statement_row_int(rows.stmt, index)
}

column_float :: proc(rows: ^Rows, index: int) -> f64 {
	return statement_row_float(rows.stmt, index)
}

column_text :: proc(rows: ^Rows, index: int, allocator := context.allocator) -> string {
	return statement_row_text(rows.stmt, index, allocator)
}

column_blob :: proc(rows: ^Rows, index: int, allocator := context.allocator) -> []u8 {
	return statement_row_blob(rows.stmt, index, allocator)
}

prepare :: proc(db: ^DB, sql: string) -> (stmt: Stmt, err: Error) {
	handle := connection_prepare(db.conn, sql) or_return
	return Stmt{handle = handle}, nil
}

bind :: proc(stmt: Stmt, position: int, arg: any) -> Error {
	return bind_arg(stmt.handle, position, arg)
}

parameter_index :: proc(stmt: Stmt, name: string) -> int {
	return statement_named_position(stmt.handle, name)
}

exec_stmt :: proc(stmt: Stmt) -> (changes: u64, err: Error) {
	return statement_execute(stmt.handle)
}

finish_handle :: proc(stmt: Statement) {
	_ = statement_finalize(stmt)
	statement_deinit(stmt)
}

exec_script :: proc(db: ^DB, sql: string) -> (total: u64, err: Error) {
	start := 0
	for start < len(sql) {
		stmt, tail, prep_err := connection_prepare_first(db.conn, sql[start:])
		if prep_err != nil {
			return total, prep_err
		}
		if stmt == nil || tail <= 0 {
			break
		}

		if statement_column_count(stmt) == 0 {
			changes: u64
			changes, err = statement_execute(stmt)
			total += changes
		} else {
			for {
				has_row: bool
				has_row, err = statement_step(stmt)
				if !has_row {
					break
				}
			}
		}
		finish_handle(stmt)
		if err != nil {
			return total, err
		}
		start += tail
	}
	return total, nil
}

bind_arg :: proc(stmt: Statement, position: int, arg: any) -> Error {
	if arg.id == nil || arg.data == nil {
		return statement_bind_null(stmt, position)
	}

	switch arg.id {
	case int:
		return statement_bind_int(stmt, position, (^int)(arg.data)^)
	case i8:
		return statement_bind_i64(stmt, position, i64((^i8)(arg.data)^))
	case i16:
		return statement_bind_i64(stmt, position, i64((^i16)(arg.data)^))
	case i32:
		return statement_bind_i64(stmt, position, i64((^i32)(arg.data)^))
	case i64:
		return statement_bind_i64(stmt, position, (^i64)(arg.data)^)
	case u8:
		return statement_bind_i64(stmt, position, i64((^u8)(arg.data)^))
	case u16:
		return statement_bind_i64(stmt, position, i64((^u16)(arg.data)^))
	case u32:
		return statement_bind_i64(stmt, position, i64((^u32)(arg.data)^))
	case u64:
		return statement_bind_i64(stmt, position, i64((^u64)(arg.data)^))
	case f32:
		return statement_bind_f64(stmt, position, f64((^f32)(arg.data)^))
	case f64:
		return statement_bind_f64(stmt, position, (^f64)(arg.data)^)
	case bool:
		return statement_bind_int(stmt, position, 1 if (^bool)(arg.data)^ else 0)
	case string:
		return statement_bind_text(stmt, position, (^string)(arg.data)^)
	case []u8:
		return statement_bind_blob(stmt, position, (^[]u8)(arg.data)^)
	}

	return Misuse{fmt.tprintf("unsupported bind type %v", arg.id)}
}
