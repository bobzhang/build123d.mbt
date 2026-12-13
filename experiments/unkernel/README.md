# MoonBit Native playground

Try a new CAD operation by editing MoonBit in the browser. The existing
[web demo](../../web/) exposes parameters of a precompiled model. This
experiment lets you change the program itself, including which native
OpenCascade operations it calls. A static file server is enough.

## Run locally

From the repository root, use Bash, curl, Docker with Linux ARM64 support,
Node.js 24.20 or newer with WebAssembly JSPI, and npm. The first build
downloads the MoonBit SDK and core library, Debian packages and JS dependencies.

```sh
experiments/unkernel/build.sh
node --test experiments/unkernel/test.mjs
python3 -m http.server 8754 --bind 127.0.0.1 --directory _build/unkernel/site
```

Open [the playground](http://127.0.0.1:8754/) in a browser with WebGL 2,
WebAssembly JSPI and gzip decompression streams. Use
`experiments/unkernel/build.sh --site-only` to refresh the web files and
examples after the first build. Rebuild the guest after changing the
library, shim or build scripts.

## Try an edit

Select **Through hole**. Replace the cylinder and its placement with a
centred rectangular cut, then press **Compile and run** (Ctrl or Cmd + Enter).

```moonbit
let hole = @topology.Solid::make_box(20.0, 12.0, 14.0)
  .translate(@geometry.Vector::new(20.0, 14.0, -2.0))
```

The volume should change from 23,214.602 to 21,600 mm³. Try misspelling
`make_box` to see a compiler diagnostic. The last successful preview stays
visible. Fix the typo and recompile to enable **Save STL** again.

## How it works

1. [guest.sh](guest.sh) builds the repository's C++ shim and MoonBit C stub
   against Debian's OCCT in a disposable ARM64 container. It packages the
   native compiler, TinyCC, runtime, shared libraries and compiled dependencies.
   The two compiler commands come from `moon build --dry-run`.
2. A web worker starts [unkernel](https://github.com/pithings/unkernel) and
   unpacks the archive into a temporary Linux filesystem. The kernel runs as
   WebAssembly and the user programs run as emulated ARM64 Linux binaries.
3. On each run, [compiler.js](site/compiler.js) writes the editor contents to
   `src/demo/main.mbt` via stdin. In the guest, `moonc` compiles the package
   and generates C. TinyCC runs it against the native shim and OCCT. The
   browser reads the binary STL and displays it with Three.js.

The editor covers one file with the [demo's imports](../../src/demo/moon.pkg).
Keep the example's output contract. Print `valid=true` and `volume=<number>`
on separate lines, then export `part.stl` in the working directory. The
Node test shares the compiler path and checks both examples, a radius edit,
a compiler error and recovery with a rectangular cut.

## Limits

- The local build produced about 60 MiB of static files, including a 44 MiB
  compressed guest archive. The guest has 1 GiB of configured memory.
  Repeated compiles reuse the guest. **Restart Linux** terminates the worker,
  discards the guest filesystem and reruns the editor contents.
- Use trusted programs only. The worker sets up no guest network or host
  filesystem mounts. A program can still hang or exhaust resources.
- Generated files stay under `_build/unkernel`. Review the redistribution
  terms of the bundled toolchain, libraries and runtime before publishing
  any generated site. The normal web build and Pages workflow are unchanged.
