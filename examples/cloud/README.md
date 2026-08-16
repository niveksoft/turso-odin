This example opens a local replica that tracks a Turso Cloud database, then `push`es local writes.

```bash
TURSO_DATABASE_URL=https://<db>.turso.io \
TURSO_AUTH_TOKEN=... \
TURSO_PATH=app.db \
make -C bindings/odin example-cloud
```

`turso db show <db>` prints the URL. `turso db tokens create <db>` prints a token.

`libsql://` and `turso://` URLs work; they are treated as `https://`. Cloud sync loads system libcurl at runtime.
