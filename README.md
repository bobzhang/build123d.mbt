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
| `topology/` | `src/topology` | all shape types, ShapeList/GroupBy selectors, booleans, placement, measures, solid primitives, fillet, `max_fillet`, chamfer, tessellation, STEP/STL export |
| `topology/` constructors | `src/topology/make.mbt` | lines, circles, ellipses, arcs, splines, Béziers, helices; wires, polygons, rectangles; faces from wires (with holes); extrude, revolve, loft, sweep |

Still to come: the rest of Edge/Wire/Face/Shell/Solid/Compound operations
(offset, trim, project, split, ...), the builders (BuildPart, ...),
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

From a sketch:

```moonbit
let v = @geometry.Vector::new
let outline = @topology.Wire::make_polygon([v(0, 0, 0), v(30, 0, 0), v(30, 10, 0), v(10, 10, 0), v(10, 30, 0), v(0, 30, 0)])
let bracket = @topology.Solid::extrude(@topology.Face::new(outline), v(0, 0, 5))
let ring = @topology.Face::new(@topology.Wire::make_circle(3.0), inner_wires=[@topology.Wire::make_circle(2.0)])
let path = @topology.Wire::new([@topology.Edge::make_line(v(0, 0, 0), v(0, 0, 20))])
let pipe = @topology.Solid::sweep(ring, path)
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

## Browser workbench

For frontend changes, preview the app without installing the CAD toolchain:

```bash
web/build.sh --ui-only
python3 -m http.server 8742 --bind 127.0.0.1 --directory _build/site
```

Open [the local workbench](http://127.0.0.1:8742/). The UI build reuses
`part.mjs` and `part.wasm` in `_build/site`, fetching them from the published
demo if missing. Run `web/build.sh --ui-only` again and refresh after changing
`web/`. Three.js loads from jsDelivr.

For changes to the MoonBit model in `src/web`, the shim or the library,
run `web/build.sh` without flags to compile a fresh model and stage the site.
The Pages workflow uses this full build on every push to `main`. With a
staged site, run `node --test tools/test_web.mjs` to check parameter editing,
the model presets and both export formats.

Choose a preset from the model name. Drag a slider or enter a value in
millimeters. Clicking a dimension selects its input. **Inspect** shows the
last successful build. If a rebuild fails, **Restore** brings back its
parameters. Export is available once the current model is valid.

| Action | Control |
|---|---|
| Orbit, pan, zoom | Drag, Shift + drag, scroll |
| Fit the part, zoom in or out | F, + or − |
| Toggle wireframe, grid or dimensions | W, G or D |
| Undo or redo an edit | Ctrl/⌘ + Z or Ctrl/⌘ + Shift + Z |
| Leave the expanded viewport | Esc |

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
- Arguments that build123d accepts as one of several types take one type:
  `Solid.revolve` and `Solid.sweep` take a `Face` (make one with
  `Face::new(wire, inner_wires=...)`), sweep paths are `Wire`s, and loft
  sections are an `Array[&AnyShape]` of wires and vertices. `Edge.close`
  always returns a `Wire`. `sweep` supports `frame`, `normal` and
  `binormal`, not yet `support` or `guide`.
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
