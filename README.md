# Turso Database for Odin

Odin package for Turso. The engine is `libturso_sync_sdk_kit` (local SQL plus Turso Cloud sync in one library). This package hides the C ABI behind Odin types, `or_return` errors, and `defer destroy`.

Turso has not reached 1.0. Keep backups — see the [FAQ](https://github.com/tursodatabase/turso#faq).

The published clone lives at [niveksoft/turso-odin](https://github.com/niveksoft/turso-odin). That repo is generated from `bindings/odin` in this Turso fork.

## Use it from another project

Odin has no package registry. Clone the released package into a collection folder named `turso`:

```bash
mkdir -p shared
git clone --depth 1 https://github.com/niveksoft/turso-odin.git shared/turso
```

The folder must be named `turso`. `ols.json` belongs at the project root, next to `shared/` and `src/`:

```json
{
    "collections": [
        { "name": "shared", "path": "shared" }
    ]
}
```

```odin
package main

import "core:fmt"
import turso "shared:turso"

main :: proc() {
    db, err := turso.open(":memory:") // or turso.open("app.db")
    if err != nil {
        fmt.eprintfln("%s", turso.error_message(err))
        return
    }
    defer turso.destroy(db)

    if _, err = turso.exec(db, "CREATE TABLE t (foo INTEGER, bar TEXT)"); err != nil {
        fmt.eprintfln("%s", turso.error_message(err))
        return
    }
    if _, err = turso.exec(db, "INSERT INTO t VALUES (?, ?)", 42, "turso"); err != nil {
        fmt.eprintfln("%s", turso.error_message(err))
        return
    }

    rows: turso.Rows
    rows, err = turso.query(db, "SELECT foo, bar FROM t")
    if err != nil {
        fmt.eprintfln("%s", turso.error_message(err))
        return
    }
    defer turso.destroy(&rows)

    for turso.next(&rows) {
        bar := turso.column_text(&rows, 1)
        fmt.printf("%d, %s\n", turso.column_int(&rows, 0), bar)
        delete(bar)
    }
}
```

From the project root:

```bash
odin build src -collection:shared=./shared
```

If `main.odin` is at the root instead of `src/`, use `odin build . -collection:shared=./shared`.

The clone includes `libturso_sync_sdk_kit` under `libs/<os>-<arch>/`. You do not need Rust. You do not pass `-lturso_sync_sdk_kit`. Turso Cloud sync uses the system libcurl at runtime (`libcurl.4.dylib` on macOS, `libcurl.so.4` on Linux).

### In memory, file, or Turso Cloud

`turso.open(path)` takes a SQLite path:

| Path | Example |
| --- | --- |
| Memory | `turso.open(":memory:")` |
| File | `turso.open("app.db")` |

Busy timeout defaults to 5000ms, matching Go. Pass `Open_Options{busy_timeout_ms = -1}` to disable it, or a positive value to override.

`begin` / `commit` / `rollback` wrap `BEGIN` / `COMMIT` / `ROLLBACK`.

Turso Cloud needs a local replica file, a remote URL, and an auth token. `libsql://` and `turso://` URLs are treated as `https://`.

```odin
db, err := turso.open_sync("app.db", os.get_env("TURSO_DATABASE_URL", context.allocator), os.get_env("TURSO_AUTH_TOKEN", context.allocator))
if err != nil {
    fmt.eprintfln("%s", turso.error_message(err))
    return
}
defer turso.destroy(db)

if _, err = turso.exec(db, "CREATE TABLE IF NOT EXISTS t (foo INTEGER, bar TEXT)"); err != nil {
    fmt.eprintfln("%s", turso.error_message(err))
    return
}
if err = turso.push(db); err != nil {
    fmt.eprintfln("%s", turso.error_message(err))
    return
}
applied, err := turso.pull(db)
_ = applied
```

`push` sends local CDC to the cloud. `pull` waits for remote changes and applies them. `stats` and `checkpoint` match the Go driver. Optional `Sync_Options` cover namespace, client name (`turso-sync-odin` by default), long-poll timeout, and `skip_bootstrap`.

[`examples/cloud`](examples/cloud) is the end-to-end replica example.

```bash
make -C bindings/odin example            # :memory:
make -C bindings/odin example-file       # app.db
make -C bindings/odin example-cloud      # needs TURSO_DATABASE_URL and TURSO_AUTH_TOKEN
make -C bindings/odin example-collection # same API via shared:turso
```

Shipped binaries in `turso-odin`:

- `darwin-arm64`
- `linux-amd64`

Other Unix platforms can build the library from this repository with `make -C bindings/odin install-lib`. Windows is not supported yet.

`exec` with no bind args runs every statement in the string. With args, it binds `?` parameters from `int`, `i64`, `f64`, `string`, `[]u8`, `bool`, or `nil`.

`column_text` / `column_blob` / `column_name` copy out of the row. `delete` them when you are done.

## Develop in this repository

```bash
make -C bindings/odin test
make -C bindings/odin example
make -C bindings/odin example-file
make -C bindings/odin example-collection
```

That builds `turso_sync_sdk_kit`, copies it into `bindings/odin/libs/<os>-<arch>/`, then compiles. Requires the [Odin compiler](https://odin-lang.org) and a Rust toolchain.

## Publishing

`.github/workflows/odin-publish.yml` is the Odin release. On a `v*` tag or manual dispatch it builds `libturso_sync_sdk_kit` and pushes this package to [niveksoft/turso-odin](https://github.com/niveksoft/turso-odin). It does not go through the Go driver or `turso-go-platform-libs`.

That needs a `TURSO_ODIN_TOKEN` secret on `niveksoft/turso` with write access to `niveksoft/turso-odin`.
