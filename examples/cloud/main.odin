package main

import "core:fmt"
import "core:os"
import turso "../.."

main :: proc() {
	url, has_url := os.lookup_env("TURSO_DATABASE_URL", context.allocator)
	token, has_token := os.lookup_env("TURSO_AUTH_TOKEN", context.allocator)
	path := os.get_env("TURSO_PATH", context.allocator)
	if path == "" {
		path = "app.db"
	}

	if !has_url || url == "" || !has_token || token == "" {
		fmt.eprintfln("set TURSO_DATABASE_URL and TURSO_AUTH_TOKEN")
		fmt.eprintfln("optional: TURSO_PATH (local replica file, default app.db)")
		fmt.eprintfln("example: TURSO_DATABASE_URL=https://<db>.turso.io TURSO_AUTH_TOKEN=... odin run examples/cloud")
		os.exit(1)
	}

	db, err := turso.open_sync(path, url, token)
	if err != nil {
		fmt.eprintfln("open_sync: %s", turso.error_message(err))
		os.exit(1)
	}
	defer turso.destroy(db)

	if _, err = turso.exec(db, "CREATE TABLE IF NOT EXISTS t (foo INTEGER, bar TEXT)"); err != nil {
		fmt.eprintfln("create: %s", turso.error_message(err))
		return
	}
	if _, err = turso.exec(db, "INSERT INTO t VALUES (?, ?)", 42, "turso"); err != nil {
		fmt.eprintfln("insert: %s", turso.error_message(err))
		return
	}

	rows: turso.Rows
	rows, err = turso.query(db, "SELECT foo, bar FROM t")
	if err != nil {
		fmt.eprintfln("query: %s", turso.error_message(err))
		return
	}
	defer turso.destroy(&rows)

	for turso.next(&rows) {
		bar := turso.column_text(&rows, 1)
		fmt.printf("%d, %s\n", turso.column_int(&rows, 0), bar)
		delete(bar)
	}
	if rows.err != nil {
		fmt.eprintfln("step: %s", turso.error_message(rows.err))
		return
	}

	if err = turso.push(db); err != nil {
		fmt.eprintfln("push: %s", turso.error_message(err))
		return
	}
	fmt.println("pushed")
}
