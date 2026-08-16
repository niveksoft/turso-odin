# Native libraries for the Odin package (`libturso_sync_sdk_kit`)

This is the combined C ABI: local SQL (`turso.h`) plus Turso Cloud sync (`turso_sync.h`). Do not also ship `libturso_sdk_kit` — two engine copies in one process.

Layout:

```
libs/darwin-arm64/libturso_sync_sdk_kit.dylib
libs/darwin-amd64/libturso_sync_sdk_kit.dylib
libs/linux-amd64/libturso_sync_sdk_kit.so
libs/linux-arm64/libturso_sync_sdk_kit.so
```

The published [turso-odin](https://github.com/niveksoft/turso-odin) repo currently ships `darwin-arm64` and `linux-amd64`. Windows is not supported yet.

In the Turso monorepo, generate the file for this machine with:

```bash
make -C bindings/odin install-lib
```
