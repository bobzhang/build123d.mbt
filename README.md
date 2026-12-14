# build123d.mbt

A port of [build123d](https://github.com/gumyr/build123d), the Python CAD
library, to [MoonBit](https://www.moonbitlang.com).

**[Try it in the browser](https://bobzhang.github.io/build123d.mbt/)**: a
gallery of parametric parts modelled in MoonBit (a filleted plate, a coil
spring, involute spur/helical/herringbone gears, a twisted tower, a turned
vase, torus knots, a flanged pipe elbow and a modern electric saloon
assembled from 30-odd coloured parts), with OpenCascade compiled to
WebAssembly.

Like build123d it is built on [OpenCascade](https://dev.opencascade.org) (OCCT), reached through a small C++
shim. It runs natively and, through OpenCascade compiled to WebAssembly, in the browser.

**Status:** build123d is ported apart from the few pieces listed below the table.

| build123d | here | state |
|---|---|---|
| `geometry.py` (Vector, Axis, Location, Plane, Matrix, BoundBox, Color, ...) | `src/geometry` | complete, checked against OCCT and build123d's tests |
| `build_enums.py` | `src/enums` | the enums used by the ported modules |
| `topology/` (shape_core, zero_d, one_d, two_d, three_d, composite) | `src/topology` | all shape types and their methods: selectors, booleans, split, intersect, offsets, fillets and chamfers (2D and 3D), trimming, projection, surfaces, sweeps, lofts, drafts, tapers, hulls, tessellation |
| `constrained_lines.py`, `silhouette.py`, `uv_write.py`, `uv_offset.py` | `src/topology` | arcs and lines tangent to curves (OCCT's Geom2dGcc solvers); silhouettes, visible regions and shadows; `Hit.VISIBLE` projection; wrapping shapes onto curved faces and offsetting on them; convexity of vertices, edges and faces |
| algebra mode: `objects_part.py`, `objects_sketch.py`, `objects_curve.py`, Part/Sketch/Curve, `Pos`/`Rot`, location lists | `src/build123d` | the objects with build123d's names, arguments and defaults; operators `+ - &` |
| `operations_part.py`, `operations_generic.py`, `operations_sketch.py` | `src/build123d` | extrude (amount, taper, until), revolve, loft, sweep, section, thicken, draft, mirror, offset, split, scale, project, bounding_box, make_face, make_hull, trace |
| builder mode: `build_part.py`, `build_sketch.py`, `build_line.py` | `src/build123d/builders.mbt` | BuildPart, BuildSketch, BuildLine with modes, locations, workplanes, pending faces/edges and `Select.LAST`/`NEW` selectors |
| `joints.py`, `pack.py` | `src/build123d` | Rigid, Revolute, Linear, Cylindrical and Ball joints (kept in a `JointDict` beside the part); `pack` |
| `drafting.py`, `objects_sketch.py` Text, text in `composite.py` | `src/build123d`, `src/topology/text.mbt` | Text (system fonts and build123d's single-line font), Drafting, Arrow, DimensionLine, ExtensionLine, TechnicalDrawing; in the web build with build123d's bundled single-line font or a font file (browsers have no system fonts) |
| `build_sheet.py`, `operations_sheet.py`, `sheet_utils.py` | `src/build123d` | BuildSheet, flange, bend, jog, hem, miter, corner and bend reliefs, unfold, thickening |
| `importers.py`, `import_dxf.py` | `src/importers` | STEP (with assemblies, names, colours), BREP, STL, DXF, SVG; `detect_primitives` (`brep_from_stl.py`) rebuilds planes, cylinders and spheres from a mesh |
| `exporters.py`, `exporters3d.py`, `mesher.py` | `src/exporters` | STEP (with assemblies), BREP, STL, glTF, OBJ, 3MF; SVG and DXF drawings with hidden-line removal |

Two companion modules port build123d's own dependencies, in a `moon.work`
workspace: `modules/ocp_gordon` (Gordon surfaces, pure MoonBit B-spline
mathematics, behind `Face.make_gordon_surface`) and `modules/bd_materials`
(`set_material`, `mass`, PBR looks in glTF export). Pickling is
`dumps`/`loads` (binary BREP in memory) and the notebook display is
`shape_to_html`/`export_html`.

## Example

In algebra mode:

```moonbit
let hole = Cylinder(5, 10)
let plate = Box(60, 40, 10)
  .sub(hole.at(Pos(x=15)))
  .sub(hole.at(Pos(x=-15)))
let part = plate
  .fillet(1.5, plate.edges().group_by(axis=@geometry.Axis::z())[-1].to_array())
  .add(Cylinder(8, 10).at(Pos(z=10)))
let bracket = Rectangle(30, 10).extrude(amount=5)
let holes = Cylinder(1, 20).at_each(GridLocations(10, 10, 2, 2))
let drilled = Box(30, 30, 5).cut(holes)
```

In builder mode, the same plate as build123d's `with BuildPart() as p:`:

```moonbit
let p = BuildPart(b => {
  b.add(Box(60, 40, 10))
  b.locate(Locations::points([(15.0, 0.0), (-15.0, 0.0)]), () => {
    b.sub(Cylinder(5, 10))
  })
  ignore(b.fillet(b.edges().group_by(axis=@geometry.Axis::z())[-1].to_array(), 1.5))
  let top = b.faces().sort_by(@geometry.Axis::z())[-1]
  ignore(b.sketch(s => s.add(Circle(8)), on=[top.to_plane()]))
  ignore(b.extrude(amount=10))
})
@topology.export_step(p.part(), "part.step")
```

(inside another package, prefix the names with `@build123d.`.)

The topology layer underneath can be used directly:

```moonbit
let plate = @topology.Solid::make_box(60.0, 40.0, 10.0)
let hole = @topology.Solid::make_cylinder(5.0, 10.0)
  .translate(@geometry.Vector::new(30.0, 20.0, 0.0))
let part = plate.sub([hole]).to_solid().unwrap()
let top_edges = part.edges().group_by(axis=@geometry.Axis::z())[-1]
let rounded = part.fillet(1.5, top_edges.to_array())
```

`src/demo/main.mbt` is a longer example that checks its results and
confirms no OpenCascade shapes leak (MoonBit's reference counting frees them).

## Using it in your project

The native build links OpenCascade, so a project that uses build123d needs
OpenCascade installed and the shim built once, into the project's `lib/`.
macOS and Linux are supported; Windows hasn't been tried.

1. Install OpenCascade 7.9: `brew install opencascade` on macOS; on Linux
   conda-forge's `occt` package (`conda install -c conda-forge occt=7.9`,
   then build with that environment active), or any install with
   `include/opencascade` and `lib/libTK*.so` under one prefix, given as
   `OCCT_PREFIX`.
2. Add the module: `moon add bobzhang/build123d`.
3. From the project root, build the shim into `lib/` (on a new machine run
   `moon update` first; the build script uses `moonbitlang/async`):

   ```bash
   moonx .mooncakes/bobzhang/build123d/shim/build.mbtx
   ```

4. Link it from your main package's `moon.pkg` (moon doesn't pass a
   dependency's link flags on to your program):

   ```moonbit
   import {
     "bobzhang/build123d/build123d",
     "bobzhang/build123d/geometry",
     "bobzhang/build123d/topology",
   }

   options(
     "is-main": true,
     link: { "native": { "cc-link-flags": "-L./lib -locc_shim -Wl,-rpath,./lib" } },
   )
   ```

5. `moon run --target native src/main`, from the project root (the program
   finds `lib/` relative to the directory it runs in).

`moonx tools/check_install.mbtx` runs these steps on a fresh project built
from this checkout's package; CI runs it on macOS and Linux.

## Building

To work on this repository: install OpenCascade as above and the MoonBit
toolchain, whose `moonx` runs the build scripts (`*.mbtx`, MoonBit scripts;
on a new machine run `moon update` once first: they import
`moonbitlang/async` and `moonbitlang/x` from the registry).

```bash
moonx shim/build.mbtx
```

```bash
moon test --target native
```

```bash
moon run --target native src/demo
```

Run `moon` from the repository root: the link flags point at `./lib`, where
`shim/build.mbtx` puts `libocc_shim.dylib` (`libocc_shim.so` on Linux).
`shim/build.mbtx` finds OpenCascade through its argument, `OCCT_PREFIX`,
then Homebrew on macOS or `CONDA_PREFIX` on Linux.

## WebAssembly

The library, OpenCascade included, also compiles to WebAssembly with
Emscripten: MoonBit's native backend emits C, which `emcc` builds together
with the MoonBit runtime, the C++ shim and a static wasm build of
OpenCascade. `wasm/build.mbtx` does all of it (the first run fetches and builds
OpenCascade, a few minutes):

```bash
EXTRA_LDFLAGS=-sNODERAWFS=1 moonx wasm/build.mbtx src/demo
```

```bash
node _build/wasm/demo.js
```

The demo gives the same results in Node as natively. The wasm file is 15 MB,
about 4.8 MB gzipped. It uses no threads, so a plain static host such as
GitHub Pages can serve it.

The browser gallery is MoonBit too: `src/web` holds the models
(`models.mbt`, `car.mbt`) and, in `src/web/spec`, their parameters with
their ranges, defaults and blurbs; `web/ui` is the page, written with
[rabbita](https://mooncakes.io/docs/moonbit-community/rabbita) on the JS
backend, with three.js drawing through JS FFI. The models run in a Web
Worker (`web/worker.js`), so the page stays responsive while a part builds,
and the page shows each model's MoonBit source, extracted from
`models.mbt` at build time. Build it into `_build/site` and serve that
folder (`UI_ONLY=1` rebuilds just the page):

```bash
moonx web/build.mbtx
```

```bash
npx http-server _build/site
```

The page's logic (links, undo, framing, dimension placement) has tests
that run under Node:

```bash
moon test --target js -p bobzhang/gallery/logic -p bobzhang/build123d/web/spec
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
- Arguments that build123d accepts as one of several types take one type:
  `Solid.revolve` and `Solid.sweep` take a `Face` (make one with
  `Face::new(wire, inner_wires=...)`), sweep paths are `Wire`s, and loft
  sections are an `Array[&AnyShape]` of wires and vertices. `Edge.close`
  always returns a `Wire`. `sweep` supports `frame`, `normal` and
  `binormal`, not yet `support` or `guide`.
- Each object (`Box`, `Circle`, `Line`, ...) is its own type, built with
  build123d's name and labelled arguments: `Box(60, 40, 10, align=Some((Min,
  Min, Min)))`. Its booleans return the algebra type, so `Box(...).sub(...)`
  is a `Part`; `+`, `-` and `&` work between two `Part`s (or `Sketch`es),
  aborting on a kernel failure, while the `add`/`sub`/`intersect` methods
  raise. `Pos(x=15) * obj` is `obj.at(Pos(x=15))`, and
  `GridLocations(...) * obj` is `obj.at_each(GridLocations(...))`.
- Builders take their body as a function, `BuildPart(b => { ... })`, and
  their operations are methods (`b.extrude(amount=5)`, `b.fillet(edges,
  r)`); `with Locations(...):` is `b.locate(places, () => { ... })`,
  `with BuildSketch(plane):` is `b.sketch(s => { ... }, on=[plane])`, and
  `mode=Mode.SUBTRACT` is `b.sub(obj)` or `b.add(obj, mode=Subtract)`.
- Operations that find their target through a shape's parent in build123d
  (`draft`, 2D `fillet`/`chamfer`) take it explicitly.
- Errors are raised: `ValueError` as in build123d, `OcctError` for failures
  inside OpenCascade.

## Layout

- `src/geometry`, `src/enums`, `src/topology`: the library's lower layers;
  `src/build123d`: the algebra objects, operations and builders;
  `src/importers`, `src/exporters`: file formats.
  `tools/gen_objects.mbtx` generates the trait plumbing each object shares.
- `shim/`: the C++ side, one `*_shim.cpp` per area (`make`, `one_d`,
  `two_d`, `three_d`, `io`, ...) with one function per OpenCascade
  operation; `tools/gen_ffi.mbtx` generates the C header, the MoonBit externs
  (`src/topology/ffi.mbt`) and the C glue (`src/topology/stub.c`) from the
  `shim/*.spec` files. `tools/gen_extends.mbtx` generates `src/topology/extends.mbt`.
  The generators are MoonBit scripts: run them from the repository root with
  `moonx tools/<name>.mbtx`. `tools/gen_reference.mbtx` regenerates the
  OpenCascade reference tables of the geometry tests.

## License

Apache License 2.0, as build123d. See `LICENSE` and `NOTICE`.
