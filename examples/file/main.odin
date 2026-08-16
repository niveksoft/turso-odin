package main

import "core:fmt"
import turso "../.."

main :: proc() {
	// Same API as :memory:, but the database lives in a SQLite file.
	db, err := turso.open("app.db")
	if err != nil {
		fmt.eprintfln("open: %s", turso.error_message(err))
		return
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
	}
}
