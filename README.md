# build123d.mbt

A port of [build123d](https://github.com/gumyr/build123d), the Python CAD
library, to [MoonBit](https://www.moonbitlang.com).

**[Try it in the browser](https://bobzhang.github.io/build123d.mbt/)**: a
parametric part modelled in MoonBit, with OpenCascade compiled to WebAssembly.

Like build123d it is built on [OpenCascade](https://dev.opencascade.org) (OCCT), reached through a small C++
shim. It runs on MoonBit's native target.

**Status: early.** Ported so far:

| build123d | here | state |
|---|---|---|
| `geometry.py` (Vector, Axis, Location, Plane, Matrix, BoundBox, Color, ...) | `src/geometry` | complete, checked against OCCT and build123d's tests |
| `build_enums.py` | `src/enums` | the enums used so far |
| `topology/` | `src/topology` | foundation: all shape types, ShapeList/GroupBy selectors, booleans, placement, measures, solid primitives, fillet, chamfer, STEP/STL export |

Still to come: the rest of Edge/Wire/Face/Shell/Solid/Compound operations
(extrude, revolve, loft, sweep, offset, ...), the builders (BuildPart, ...),
algebra-mode objects (Box, Cylinder, ...), joints, importers and drawing.

## Example

```moonbit
let plate = @topology.Solid::make_box(60.0, 40.0, 10.0)
let hole = @topology.Solid::make_cylinder(5.0, 10.0)
  .translate(@geometry.Vector::new(30.0, 20.0, 0.0))
let part = plate.sub([hole]).to_solid().unwrap()
let top_edges = part.edges().group_by(axis=@geometry.Axis::z())[-1]
let rounded = part.fillet(1.5, top_edges.to_array())
@topology.export_step(rounded, "part.step")
```

`src/demo/main.mbt` is a longer example that checks its results and
confirms no OpenCascade shapes leak (MoonBit's reference counting frees them).

## Building

Requires macOS with [Homebrew](https://brew.sh) (Linux support for the shim
build script is still to do).

```bash
brew install opencascade
```

```bash
shim/build.sh
```

```bash
moon test --target native
```

```bash
moon run --target native src/demo
```

Run `moon` from the repository root: the link flags point at `./lib`, where
`shim/build.sh` puts `libocc_shim.dylib`.

## WebAssembly

The library, OpenCascade included, also compiles to WebAssembly with
Emscripten: MoonBit's native backend emits C, which `emcc` builds together
with the MoonBit runtime, the C++ shim and a static wasm build of
OpenCascade. `wasm/build.sh` does all of it (the first run fetches and builds
OpenCascade, a few minutes):

```bash
EXTRA_LDFLAGS=-sNODERAWFS=1 wasm/build.sh src/demo
```

```bash
node _build/wasm/demo.js
```

The demo gives the same results in Node as natively. The wasm file is 15 MB,
about 4.8 MB gzipped. It uses no threads, so a plain static host such as
GitHub Pages can serve it.

The browser demo is `src/web` (the model, in MoonBit) and `web/` (the page,
with a three.js viewer). Build it into `_build/site` and serve that folder:

```bash
web/build.sh
```

```bash
python3 -m http.server --directory _build/site
```

`.github/workflows/pages.yml` builds and publishes it on every push to
`main`.

## How it differs from build123d

MoonBit has no inheritance, keyword overloading or run-time type dispatch, so
some of build123d's API changes shape:

- Shapes are separate types (`Vertex`, `Edge`, `Wire`, `Face`, `Shell`,
  `Solid`, `Compound`) sharing traits (`ShapeLike`, `Mixin1D`, `Mixin3D`).
  `Shape` is an enum of all of them, for results whose type depends on the
  inputs (a boolean can give a Solid or a Compound).
- Operator arguments are arrays: `a.fuse([b, c])`, `a.sub([b])`.
- `filter_by` is split by argument: `filter_by(predicate)`,
  `filter_by_axis`, `filter_by_plane`, `filter_by_geom_type`; likewise
  `sort_by(axis)` / `sort_by_key(f)` and `group_by(axis~)` / `group_by_key(f)`.
- In-place `move` is `move_by` (`move` is reserved in MoonBit).
- Errors are raised: `ValueError` as in build123d, `OcctError` for failures
  inside OpenCascade.

## Layout

- `src/geometry`, `src/enums`, `src/topology`: the library.
- `shim/`: the C++ side. `topo_shim.cpp` holds one function per OpenCascade
  operation; `tools/gen_ffi.py` generates its C header, the MoonBit externs
  (`src/topology/ffi.mbt`) and the C glue (`src/topology/stub.c`) from one
  spec. `tools/gen_extends.py` generates `src/topology/extends.mbt`.

## License

Apache License 2.0, as build123d. See `LICENSE` and `NOTICE`.
