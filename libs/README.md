# Native libraries for the Odin package (`libturso_sdk_kit`)

Layout:

```
libs/darwin-arm64/libturso_sdk_kit.dylib
libs/darwin-amd64/libturso_sdk_kit.dylib
libs/linux-amd64/libturso_sdk_kit.so
libs/linux-arm64/libturso_sdk_kit.so
libs/windows-amd64/turso_sdk_kit.dll
```

The published [turso-odin](https://github.com/niveksoft/turso-odin) repo currently ships `darwin-arm64` and `linux-amd64`. Windows is not supported yet.

In the Turso monorepo, generate the file for this machine with:

```bash
make -C bindings/odin install-lib
```
