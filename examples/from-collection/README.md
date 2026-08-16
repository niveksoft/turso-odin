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
