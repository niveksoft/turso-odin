This is what an Odin program looks like **outside** the Turso repository.

From this repository:

```bash
make -C bindings/odin example-collection
```

That points `shared:turso` at this package. A real app does the same after cloning the published package:

```bash
mkdir -p shared
git clone https://github.com/niveksoft/turso-odin.git shared/turso
odin build . -collection:shared=./shared
```

`ols.json` must sit next to `shared/` and `src/` (or `.` if `main.odin` is at the root). The clone folder must be named `turso`:

```text
your-app/
  ols.json
  src/main.odin          # import turso "shared:turso"
  shared/turso/          # git clone … shared/turso
```

Use `turso.open("app.db")` for a file, or see [`../file`](../file) and [`../cloud`](../cloud).
