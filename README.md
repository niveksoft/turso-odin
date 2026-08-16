# Turso Database for Odin

Odin package for Turso. The engine is `libturso_sdk_kit`; this package hides the C ABI behind Odin types, `or_return` errors, and `defer destroy`.

Turso has not reached 1.0. Keep backups — see the [FAQ](https://github.com/tursodatabase/turso#faq).

The published clone lives at [niveksoft/turso-odin](https://github.com/niveksoft/turso-odin). That repo is generated from `bindings/odin` in this Turso fork.

## Use it from another project

Odin has no package registry. Clone the released package into a collection folder named `turso`:

```bash
mkdir -p shared
git clone --depth 1 https://github.com/niveksoft/turso-odin.git shared/turso
```

`ols.json` in your project:

```json
{
  "collections": {
    "shared": "shared"
  }
}
```

```odin
package main

import "core:fmt"
import turso "shared:turso"

main :: proc() {
    db, err := turso.open(":memory:") // or "app.db"
    if err != nil {
        fmt.eprintfln("%s", turso.error_message(err))
        return
    }
    defer turso.destroy(db)

    turso.exec(db, "CREATE TABLE t (foo INTEGER, bar TEXT)")
    turso.exec(db, "INSERT INTO t VALUES (?, ?)", 42, "turso")

    rows, err := turso.query(db, "SELECT foo, bar FROM t")
    defer turso.destroy(&rows)
    for turso.next(&rows) {
        bar := turso.column_text(&rows, 1)
        fmt.printf("%d, %s\n", turso.column_int(&rows, 0), bar)
        delete(bar)
    }
}
```

```bash
odin build . -collection:shared=./shared
```

The clone includes `libturso_sdk_kit` under `libs/<os>-<arch>/`. You do not need Rust. You do not pass `-lturso_sdk_kit`.

Shipped binaries in `turso-odin`:

- `darwin-arm64`
- `linux-amd64`

Other Unix platforms can build the library from this repository with `make -C bindings/odin install-lib`. Windows is not supported yet.

A copy of the collection layout is [`examples/from-collection`](examples/from-collection).

`exec` with no bind args runs every statement in the string. With args, it binds `?` parameters from `int`, `i64`, `f64`, `string`, `[]u8`, `bool`, or `nil`.

`column_text` / `column_blob` / `column_name` copy out of the row. `delete` them when you are done.

## Develop in this repository

```bash
make -C bindings/odin test
make -C bindings/odin example
make -C bindings/odin example-collection
```

That builds `turso_sdk_kit`, copies it into `bindings/odin/libs/<os>-<arch>/`, then compiles. Requires the [Odin compiler](https://odin-lang.org) and a Rust toolchain.

## Publishing

`.github/workflows/odin-publish.yml` is the Odin release. On a `v*` tag or manual dispatch it builds `libturso_sdk_kit` and pushes this package to [niveksoft/turso-odin](https://github.com/niveksoft/turso-odin). It does not go through the Go driver or `turso-go-platform-libs`.

That needs a `TURSO_ODIN_TOKEN` secret on `niveksoft/turso` with write access to `niveksoft/turso-odin`.
