package turso

import "core:math"
import "core:os"
import "core:slice"
import "core:strings"
import "core:testing"

open_memory :: proc(t: ^testing.T) -> (db: ^DB, ok: bool) {
	err: Error
	db, err = open(":memory:")
	if !testing.expectf(t, err == nil, "open: %s", error_message(err)) {
		return nil, false
	}
	return db, true
}

must_exec :: proc(t: ^testing.T, db: ^DB, sql: string, args: ..any) -> bool {
	_, err := exec(db, sql, ..args)
	return testing.expectf(t, err == nil, "exec %q: %s", sql, error_message(err))
}

must_query :: proc(t: ^testing.T, db: ^DB, sql: string, args: ..any) -> (rows: Rows, ok: bool) {
	err: Error
	rows, err = query(db, sql, ..args)
	if !testing.expectf(t, err == nil, "query %q: %s", sql, error_message(err)) {
		return {}, false
	}
	return rows, true
}

@(test)
open_memory_autocommit :: proc(t: ^testing.T) {
	db, ok := open_memory(t)
	if !ok {
		return
	}
	defer destroy(db)

	testing.expect(t, autocommit(db), "autocommit should be true")
	if must_exec(t, db, "CREATE TABLE t(id INTEGER PRIMARY KEY, a INTEGER)") {
		testing.expect_value(t, last_insert_rowid(db), i64(0))
	}
}

@(test)
exec_script_multiple_statements :: proc(t: ^testing.T) {
	db, ok := open_memory(t)
	if !ok {
		return
	}
	defer destroy(db)

	if !must_exec(t, db, "CREATE TABLE t(a INT); INSERT INTO t(a) VALUES(1); SELECT a FROM t;") {
		return
	}

	rows, qok := must_query(t, db, "SELECT a FROM t")
	if !qok {
		return
	}
	defer destroy(&rows)
	testing.expect(t, next(&rows))
	testing.expect_value(t, column_int(&rows, 0), i64(1))
	testing.expect(t, !next(&rows))
}

@(test)
insert_returning_partial_fetch_commits :: proc(t: ^testing.T) {
	db, ok := open_memory(t)
	if !ok {
		return
	}
	defer destroy(db)
	if !must_exec(t, db, "CREATE TABLE t(a INT)") {
		return
	}

	rows, qok := must_query(t, db, "INSERT INTO t(a) VALUES (1),(2) RETURNING a")
	if !qok {
		return
	}
	testing.expect(t, next(&rows))
	testing.expect_value(t, column_int(&rows, 0), i64(1))
	destroy(&rows)

	count, cok := must_query(t, db, "SELECT COUNT(*) FROM t")
	if !cok {
		return
	}
	defer destroy(&count)
	testing.expect(t, next(&count))
	testing.expect_value(t, column_int(&count, 0), i64(2))
}

@(test)
insert_returning_explicit_transaction :: proc(t: ^testing.T) {
	db, ok := open_memory(t)
	if !ok {
		return
	}
	defer destroy(db)
	if !must_exec(t, db, "CREATE TABLE t(a INT)") {
		return
	}
	if !must_exec(t, db, "BEGIN") {
		return
	}

	rows, qok := must_query(t, db, "INSERT INTO t(a) VALUES (10),(20) RETURNING a")
	if !qok {
		return
	}
	testing.expect(t, next(&rows))
	testing.expect_value(t, column_int(&rows, 0), i64(10))
	destroy(&rows)

	if !must_exec(t, db, "COMMIT") {
		return
	}

	count, cok := must_query(t, db, "SELECT COUNT(*) FROM t")
	if !cok {
		return
	}
	defer destroy(&count)
	testing.expect(t, next(&count))
	testing.expect_value(t, column_int(&count, 0), i64(2))
}

@(test)
on_conflict_do_nothing_returning :: proc(t: ^testing.T) {
	db, ok := open_memory(t)
	if !ok {
		return
	}
	defer destroy(db)
	if !must_exec(t, db, "CREATE TABLE t(a INT PRIMARY KEY)") {
		return
	}
	if !must_exec(t, db, "INSERT INTO t(a) VALUES(1)") {
		return
	}

	rows, qok := must_query(t, db, "INSERT INTO t(a) VALUES(1) ON CONFLICT(a) DO NOTHING RETURNING a")
	if !qok {
		return
	}
	defer destroy(&rows)
	testing.expect(t, !next(&rows), "conflict do nothing should produce no rows")

	count, cok := must_query(t, db, "SELECT COUNT(*) FROM t")
	if !cok {
		return
	}
	defer destroy(&count)
	testing.expect(t, next(&count))
	testing.expect_value(t, column_int(&count, 0), i64(1))
}

@(test)
subqueries :: proc(t: ^testing.T) {
	db, ok := open_memory(t)
	if !ok {
		return
	}
	defer destroy(db)
	if !must_exec(t, db, "CREATE TABLE t(a INT)") {
		return
	}
	if !must_exec(t, db, "INSERT INTO t(a) VALUES (1),(2),(3),(4)") {
		return
	}

	rows, qok := must_query(t, db, "SELECT a FROM (SELECT a FROM t WHERE a > 1) WHERE a < 4 ORDER BY a")
	if !qok {
		return
	}
	defer destroy(&rows)

	got: [dynamic]i64
	defer delete(got)
	for next(&rows) {
		append(&got, column_int(&rows, 0))
	}
	testing.expect(t, slice.equal(got[:], []i64{2, 3}))
}

@(test)
join_query :: proc(t: ^testing.T) {
	db, ok := open_memory(t)
	if !ok {
		return
	}
	defer destroy(db)
	if !must_exec(t, db, "CREATE TABLE t1(id INT PRIMARY KEY, name TEXT)") {
		return
	}
	if !must_exec(t, db, "CREATE TABLE t2(id INT PRIMARY KEY, age INT)") {
		return
	}
	if !must_exec(t, db, "INSERT INTO t1(id, name) VALUES (1,'a'),(2,'b'),(3,'c')") {
		return
	}
	if !must_exec(t, db, "INSERT INTO t2(id, age) VALUES (1,10),(3,30)") {
		return
	}

	rows, qok := must_query(t, db, "SELECT t1.id, t1.name, t2.age FROM t1 JOIN t2 ON t1.id = t2.id ORDER BY t1.id")
	if !qok {
		return
	}
	defer destroy(&rows)

	names: [dynamic]string
	defer {
		for name in names {
			delete(name)
		}
		delete(names)
	}

	i := 0
	for next(&rows) {
		id := column_int(&rows, 0)
		name := column_text(&rows, 1)
		age := column_int(&rows, 2)
		append(&names, name)
		if i == 0 {
			testing.expect_value(t, id, i64(1))
			testing.expect_value(t, age, i64(10))
		} else if i == 1 {
			testing.expect_value(t, id, i64(3))
			testing.expect_value(t, age, i64(30))
		}
		i += 1
	}
	testing.expect_value(t, i, 2)
	if len(names) == 2 {
		testing.expect_value(t, names[0], "a")
		testing.expect_value(t, names[1], "c")
	}
}

@(test)
alter_table :: proc(t: ^testing.T) {
	db, ok := open_memory(t)
	if !ok {
		return
	}
	defer destroy(db)
	if !must_exec(t, db, "CREATE TABLE t(id INT PRIMARY KEY)") {
		return
	}
	if !must_exec(t, db, "ALTER TABLE t ADD COLUMN name TEXT") {
		return
	}
	if !must_exec(t, db, "INSERT INTO t(id, name) VALUES(1, 'hello')") {
		return
	}

	rows, qok := must_query(t, db, "SELECT name FROM t WHERE id = 1")
	if !qok {
		return
	}
	defer destroy(&rows)
	testing.expect(t, next(&rows))
	name := column_text(&rows, 0)
	defer delete(name)
	testing.expect_value(t, name, "hello")
}

@(test)
generate_series :: proc(t: ^testing.T) {
	db, ok := open_memory(t)
	if !ok {
		return
	}
	defer destroy(db)

	rows, qok := must_query(t, db, "SELECT value FROM generate_series(1,5)")
	if !qok {
		return
	}
	defer destroy(&rows)

	got: [dynamic]i64
	defer delete(got)
	for next(&rows) {
		append(&got, column_int(&rows, 0))
	}
	testing.expect(t, slice.equal(got[:], []i64{1, 2, 3, 4, 5}))
}

@(test)
json_functions :: proc(t: ^testing.T) {
	db, ok := open_memory(t)
	if !ok {
		return
	}
	defer destroy(db)

	rows, qok := must_query(t, db, "SELECT json_extract('{\"x\": [1,2,3]}', '$.x[1]'), json_array_length('[1,2,3]')")
	if !qok {
		return
	}
	defer destroy(&rows)
	testing.expect(t, next(&rows))
	testing.expect_value(t, column_type(&rows, 0), Type.Integer)
	testing.expect_value(t, column_type(&rows, 1), Type.Integer)
	testing.expect_value(t, column_int(&rows, 0), i64(2))
	testing.expect_value(t, column_int(&rows, 1), i64(3))
}

@(test)
bindings_positional_and_named :: proc(t: ^testing.T) {
	db, ok := open_memory(t)
	if !ok {
		return
	}
	defer destroy(db)
	if !must_exec(t, db, "CREATE TABLE t(i INTEGER, r REAL, s TEXT, b BLOB, n NULL)") {
		return
	}

	blob := []u8{0xde, 0xad, 0xbe, 0xef}
	if !must_exec(t, db, "INSERT INTO t(i,r,s,b,n) VALUES (?1,?2,?3,?4,?5)", 42, 3.14, "hello", blob, nil) {
		return
	}

	stmt, err := prepare(db, "INSERT INTO t(i,r,s,b,n) VALUES (:i,:r,:s,:b,:n)")
	if !testing.expectf(t, err == nil, "prepare: %s", error_message(err)) {
		return
	}
	defer destroy(&stmt)

	testing.expect_value(t, parameter_index(stmt, ":i"), 1)
	testing.expect_value(t, parameter_index(stmt, ":r"), 2)
	testing.expect_value(t, parameter_index(stmt, ":s"), 3)
	testing.expect_value(t, parameter_index(stmt, ":b"), 4)
	testing.expect_value(t, parameter_index(stmt, ":n"), 5)

	_ = bind(stmt, 1, 7)
	_ = bind(stmt, 2, f64(-1.5))
	_ = bind(stmt, 3, "world")
	_ = bind(stmt, 4, []u8{})
	_ = bind(stmt, 5, nil)
	_, err = exec_stmt(stmt)
	if !testing.expectf(t, err == nil, "named insert: %s", error_message(err)) {
		return
	}

	rows, qok := must_query(t, db, "SELECT i,r,s,b,n FROM t")
	if !qok {
		return
	}
	defer destroy(&rows)

	testing.expect(t, next(&rows))
	testing.expect_value(t, column_type(&rows, 0), Type.Integer)
	testing.expect_value(t, column_int(&rows, 0), i64(42))
	testing.expect_value(t, column_type(&rows, 1), Type.Real)
	testing.expect(t, math.abs(column_float(&rows, 1) - 3.14) < 1e-9)
	testing.expect_value(t, column_type(&rows, 2), Type.Text)
	text := column_text(&rows, 2)
	defer delete(text)
	testing.expect_value(t, text, "hello")
	testing.expect_value(t, column_type(&rows, 3), Type.Blob)
	got_blob := column_blob(&rows, 3)
	defer delete(got_blob)
	testing.expect(t, slice.equal(got_blob, []u8{0xde, 0xad, 0xbe, 0xef}))
	testing.expect_value(t, column_type(&rows, 4), Type.Null)

	testing.expect(t, next(&rows))
	testing.expect_value(t, column_int(&rows, 0), i64(7))
	testing.expect(t, math.abs(column_float(&rows, 1) - -1.5) < 1e-9)
	text2 := column_text(&rows, 2)
	defer delete(text2)
	testing.expect_value(t, text2, "world")
	testing.expect(t, column_blob(&rows, 3) == nil)
}

@(test)
column_metadata :: proc(t: ^testing.T) {
	db, ok := open_memory(t)
	if !ok {
		return
	}
	defer destroy(db)
	if !must_exec(t, db, "CREATE TABLE t(id INT, name TEXT)") {
		return
	}
	if !must_exec(t, db, "INSERT INTO t(id, name) VALUES (1, 'alice')") {
		return
	}

	rows, qok := must_query(t, db, "SELECT id, name FROM t")
	if !qok {
		return
	}
	defer destroy(&rows)

	testing.expect_value(t, column_count(&rows), 2)
	n0 := column_name(&rows, 0)
	n1 := column_name(&rows, 1)
	defer delete(n0)
	defer delete(n1)
	testing.expect_value(t, n0, "id")
	testing.expect_value(t, n1, "name")

	testing.expect(t, next(&rows))
	testing.expect_value(t, column_int(&rows, 0), i64(1))
	name := column_text(&rows, 1)
	defer delete(name)
	testing.expect_value(t, name, "alice")
}

@(test)
last_insert_rowid_and_changes :: proc(t: ^testing.T) {
	db, ok := open_memory(t)
	if !ok {
		return
	}
	defer destroy(db)
	if !must_exec(t, db, "CREATE TABLE t(id INTEGER PRIMARY KEY, name TEXT)") {
		return
	}

	changes, err := exec(db, "INSERT INTO t(name) VALUES ('x')")
	if !testing.expectf(t, err == nil, "insert: %s", error_message(err)) {
		return
	}
	testing.expect_value(t, changes, u64(1))
	testing.expect_value(t, last_insert_rowid(db), i64(1))
}

@(test)
constraint_error_message :: proc(t: ^testing.T) {
	db, ok := open_memory(t)
	if !ok {
		return
	}
	defer destroy(db)
	if !must_exec(t, db, "CREATE TABLE t(a INT PRIMARY KEY)") {
		return
	}
	if !must_exec(t, db, "INSERT INTO t(a) VALUES(1)") {
		return
	}

	_, err := exec(db, "INSERT INTO t(a) VALUES(1)")
	if !testing.expect(t, err != nil, "duplicate insert should fail") {
		return
	}
	_, is_constraint := err.(Constraint)
	testing.expect(t, is_constraint, "expected constraint error")
	testing.expect(t, len(error_message(err)) > 0, "constraint error should include a message")
	delete(error_message(err))
}

@(test)
begin_commit_rollback_helpers :: proc(t: ^testing.T) {
	db, ok := open_memory(t)
	if !ok {
		return
	}
	defer destroy(db)
	if !must_exec(t, db, "CREATE TABLE t(a INT)") {
		return
	}

	err := begin(db)
	if !testing.expectf(t, err == nil, "begin: %s", error_message(err)) {
		return
	}
	testing.expect(t, !autocommit(db), "transaction should disable autocommit")
	if !must_exec(t, db, "INSERT INTO t(a) VALUES(1)") {
		return
	}
	err = rollback(db)
	if !testing.expectf(t, err == nil, "rollback: %s", error_message(err)) {
		return
	}
	testing.expect(t, autocommit(db), "rollback should restore autocommit")

	count, cok := must_query(t, db, "SELECT COUNT(*) FROM t")
	if !cok {
		return
	}
	defer destroy(&count)
	testing.expect(t, next(&count))
	testing.expect_value(t, column_int(&count, 0), i64(0))

	err = begin(db)
	if !testing.expectf(t, err == nil, "begin: %s", error_message(err)) {
		return
	}
	if !must_exec(t, db, "INSERT INTO t(a) VALUES(2)") {
		return
	}
	err = commit(db)
	if !testing.expectf(t, err == nil, "commit: %s", error_message(err)) {
		return
	}

	count2, cok2 := must_query(t, db, "SELECT a FROM t")
	if !cok2 {
		return
	}
	defer destroy(&count2)
	testing.expect(t, next(&count2))
	testing.expect_value(t, column_int(&count2, 0), i64(2))
}

@(test)
normalize_and_join_sync_urls :: proc(t: ^testing.T) {
	a := normalize_url("libsql://db.turso.io")
	defer delete(a)
	testing.expect_value(t, a, "https://db.turso.io")

	b := normalize_url("turso://db.turso.io")
	defer delete(b)
	testing.expect_value(t, b, "https://db.turso.io")

	c := normalize_url("https://db.turso.io")
	defer delete(c)
	testing.expect_value(t, c, "https://db.turso.io")

	d := join_url("https://db.turso.io/", "pull")
	defer delete(d)
	testing.expect_value(t, d, "https://db.turso.io/pull")

	e := join_url("https://db.turso.io", "/pull")
	defer delete(e)
	testing.expect_value(t, e, "https://db.turso.io/pull")
}

@(test)
http_request_setopt_passes_url_to_curl :: proc(t: ^testing.T) {
	// Connection is expected to fail. A broken Apple Silicon varargs call to
	// curl_easy_setopt never delivers CURLOPT_URL, so curl reports a missing URL.
	_, err := http_request("GET", "http://127.0.0.1:1/", nil, nil, "turso-odin-test")
	if err == nil {
		return
	}
	msg := error_message(err)
	defer if io, ok := err.(Io_Err); ok {
		delete(io.message)
	}
	if strings.contains(msg, "libcurl not found") {
		return
	}
	testing.expectf(
		t,
		!strings.contains(msg, "bad/illegal format") && !strings.contains(msg, "missing URL"),
		"curl_easy_setopt must receive CURLOPT_URL; got %s",
		msg,
	)
}

@(test)
open_sync_rejects_empty_path :: proc(t: ^testing.T) {
	db, err := open_sync("", "https://example.turso.io", "token")
	testing.expect(t, db == nil)
	_, is_misuse := err.(Misuse)
	testing.expect(t, is_misuse)
}

@(test)
push_pull_on_local_db_are_misuse :: proc(t: ^testing.T) {
	db, ok := open_memory(t)
	if !ok {
		return
	}
	defer destroy(db)

	_, is_misuse := push(db).(Misuse)
	testing.expect(t, is_misuse)

	_, err := pull(db)
	_, is_misuse = err.(Misuse)
	testing.expect(t, is_misuse)

	_, err = stats(db)
	_, is_misuse = err.(Misuse)
	testing.expect(t, is_misuse)

	_, is_misuse = checkpoint(db).(Misuse)
	testing.expect(t, is_misuse)
}

@(test)
open_sync_skip_bootstrap_local_replica :: proc(t: ^testing.T) {
	dir, derr := os.make_directory_temp("", "turso-odin-sync-*", context.allocator)
	if !testing.expectf(t, derr == nil, "temp dir: %v", derr) {
		return
	}
	defer os.remove_all(dir)
	defer delete(dir)

	path := strings.concatenate({dir, "/replica.db"})
	defer delete(path)

	db, err := open_sync(path, "https://127.0.0.1:1", "token", Sync_Options{skip_bootstrap = true})
	if !testing.expectf(t, err == nil, "open_sync skip_bootstrap: %s", error_message(err)) {
		return
	}
	defer destroy(db)

	if !must_exec(t, db, "CREATE TABLE t(a INT)") {
		return
	}
	if !must_exec(t, db, "INSERT INTO t(a) VALUES(1)") {
		return
	}

	rows, qok := must_query(t, db, "SELECT a FROM t")
	if !qok {
		return
	}
	defer destroy(&rows)
	testing.expect(t, next(&rows))
	testing.expect_value(t, column_int(&rows, 0), i64(1))
}
