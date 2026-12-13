#!/usr/bin/env bash
# Build a MoonBit program of this repository (default: src/demo) as
# WebAssembly with Emscripten, OpenCascade included.
#
#   wasm/build.sh [package-dir]       -> _build/wasm/<name>.js + .wasm
#
# Environment: OUT sets the output file (e.g. site/part.mjs);
# EXTRA_LDFLAGS adds link flags (e.g. -sNODERAWFS=1 to use the real file
# system under Node, or -sMODULARIZE=1 ... for a web page).
#
# Needs emcc, cmake and ninja on PATH (macOS: brew install emscripten cmake
# ninja). The first run downloads OpenCascade 7.9.3 into $OCCT_WASM (default
# ~/src/occt-wasm) and builds the toolkits used here as static wasm
# libraries (a few minutes on a laptop); later runs reuse them.
#
# Notes:
# - Native wasm exceptions (-fwasm-exceptions) everywhere: the shim catches
#   OpenCascade's C++ exceptions.
# - OpenCascade is built without OCC_CONVERT_SIGNALS: its setjmp/longjmp
#   error handler inside C++ try blocks is miscompiled for wasm (invalid
#   br_table in ShapeUpgrade_ShapeDivide::Perform), and there are no signals.
# - No threads, so the page needs no cross-origin isolation (GitHub Pages
#   cannot send those headers); the shim turns OpenCascade's parallel
#   algorithms off under __EMSCRIPTEN__.
# - Text: OpenCascade's fonts (TKService, TKV3d) use Emscripten's FreeType
#   port (-sUSE_FREETYPE=1, downloaded and built by Emscripten on first
#   use). An OpenCascade built here before FreeType was used is
#   reconfigured with it once (everything is recompiled). The shim compiles
#   build123d's single-line font into the binary; there are no system fonts.
set -euo pipefail

here="$(cd "$(dirname "$0")/.." && pwd)"
pkg="${1:-src/demo}"
name="$(basename "$pkg")"
occt="${OCCT_WASM:-$HOME/src/occt-wasm}"
occt_tag="V7_9_3"
toolkits="TKDESTEP TKDESTL TKBool TKFillet TKMesh TKShHealing TKBO TKPrim TKOffset TKFeat TKHLR TKRWMesh TKDEGLTF TKXCAF TKLCAF TKCAF TKXmlL TKBinL TKDE TKXSBase TKService TKV3d"
out="$here/_build/wasm"
mkdir -p "$out"

# --- OpenCascade -------------------------------------------------------------
find_occt_lib() { find "$occt/build" -name libTKDESTL.a 2>/dev/null | head -1; }
# Emscripten's sysroot (with EGL/GLES2 headers OCCT's configure looks for,
# and the FreeType port's headers) exists only after a first compile.
configure_occt() {
  echo 'int main(void){return 0;}' > "$out/probe.c"
  emcc -sUSE_FREETYPE=1 "$out/probe.c" -o "$out/probe.js"
  sysroot="$(em-config CACHE)/sysroot"
  sysinc="$sysroot/include"
  emcmake cmake -G Ninja -S "$occt/src" -B "$occt/build" \
    -DCMAKE_BUILD_TYPE=Release -DBUILD_LIBRARY_TYPE=Static \
    -DBUILD_MODULE_Draw=OFF -DBUILD_MODULE_DETools=OFF -DBUILD_DOC_Overview=OFF \
    -DUSE_FREETYPE=ON -D3RDPARTY_FREETYPE_DIR="$sysroot" \
    -D3RDPARTY_FREETYPE_INCLUDE_DIR_ft2build="$sysinc/freetype2" \
    -D3RDPARTY_FREETYPE_INCLUDE_DIR_freetype2="$sysinc/freetype2" \
    -DUSE_TK=OFF -DUSE_TCL=OFF -DUSE_FREEIMAGE=OFF \
    -D3RDPARTY_EGL_INCLUDE_DIR="$sysinc" -D3RDPARTY_GLES2_INCLUDE_DIR="$sysinc" \
    -DCMAKE_C_FLAGS="-fwasm-exceptions" -DCMAKE_CXX_FLAGS="-fwasm-exceptions"
}
if [ -z "$(find_occt_lib)" ]; then
  mkdir -p "$occt"
  if [ ! -f "$occt/src/CMakeLists.txt" ]; then
    curl -sSL -o "$occt/occt.tar.gz" \
      "https://github.com/Open-Cascade-SAS/OCCT/archive/refs/tags/$occt_tag.tar.gz"
    mkdir -p "$occt/src"
    tar -xzf "$occt/occt.tar.gz" -C "$occt/src" --strip-components=1
  fi
  flags="$occt/src/adm/cmake/occt_defs_flags.cmake"
  if ! grep -q 'NOT EMSCRIPTEN' "$flags"; then
    # no signals to convert in WebAssembly: wrap the first
    # add_definitions(-DOCC_CONVERT_SIGNALS) in `if (NOT EMSCRIPTEN)`
    text="$(cat "$flags"; printf x)"
    text="${text%x}"
    old=$'  add_definitions(-DOCC_CONVERT_SIGNALS)\nendif()'
    new=$'  if (NOT EMSCRIPTEN)\n    add_definitions(-DOCC_CONVERT_SIGNALS)\n  endif()\nendif()'
    case "$text" in
      *"$old"*) printf '%s%s%s' "${text%%"$old"*}" "$new" "${text#*"$old"}" >"$flags" ;;
    esac
  fi
  configure_occt
  ninja -C "$occt/build" $toolkits
fi
# an OpenCascade built without FreeType (before text was supported):
# reconfigure with it, which recompiles every toolkit
if grep -q '^USE_FREETYPE:BOOL=OFF' "$occt/build/CMakeCache.txt"; then
  configure_occt
  ninja -C "$occt/build" $toolkits
fi
# a toolkit added to the list since OCCT was built: build just that
missing=""
for tk in $toolkits; do
  [ -n "$(find "$occt/build" -name "lib$tk.a" 2>/dev/null | head -1)" ] || missing="$missing $tk"
done
if [ -n "$missing" ]; then
  ninja -C "$occt/build" $missing
fi
occt_inc="$occt/build/include/opencascade"
occt_lib="$(dirname "$(find_occt_lib)")"

# --- MoonBit -> C ------------------------------------------------------------
cd "$here"
# In the moon.work workspace the output sits under the module's full name.
module="$(sed -n 's/^name = "\(.*\)"/\1/p' moon.mod)"
gens=("_build/native/release/build/$module/$name/$name.c" "_build/native/release/build/$name/$name.c")
rm -f "${gens[@]}"
# Only the generated C is needed here. Where the native shim is not built
# (as in CI) the native link fails after the C is written; carry on then.
built=true
moon build --target native --release "$pkg" || built=false
gen=""
for g in "${gens[@]}"; do [ -f "$g" ] && gen="$g" && break; done
[ -n "$gen" ] || { echo "moon build failed before generating ${gens[0]}" >&2; exit 1; }
$built || echo "(native link failed; using the generated C)"

moon_home="${MOON_HOME:-$HOME/.moon}"
rt="$moon_home/lib/runtime"
cflags=(-O2 -fwasm-exceptions -fwrapv -fno-strict-aliasing -ffp-contract=off
        -Wno-unused-value -DMOONBIT_ALLOCATOR=MOONBIT_ALLOCATOR_SYSTEM
        -I"$moon_home/include")
objs=()
for src in "$gen" "$rt/runtime.c" "$rt/env.c" "$rt/backtrace.c" "$rt/utf.c" \
           src/topology/stub.c $(ls "$pkg"/*.c 2>/dev/null); do
  obj="$out/$(basename "$src" .c).o"
  emcc "${cflags[@]}" -c "$src" -o "$obj"
  objs+=("$obj")
done
for src in shim/*.cpp; do
  obj="$out/$(basename "${src%.cpp}").o"
  em++ -std=c++17 -O2 -fwasm-exceptions -I"$occt_inc" -c "$src" -o "$obj"
  objs+=("$obj")
done

# --- link --------------------------------------------------------------------
libs=$(ls "$occt_lib"/libTK*.a | sed -E 's#.*/lib(TK[^.]*)\.a#-l\1#' | tr '\n' ' ')
target="${OUT:-$out/$name.js}"
mkdir -p "$(dirname "$target")"
em++ -O2 -fwasm-exceptions "${objs[@]}" -L"$occt_lib" $libs \
  -sUSE_FREETYPE=1 -sALLOW_MEMORY_GROWTH=1 -sSTACK_SIZE=8MB ${EXTRA_LDFLAGS:-} \
  -o "$target"
echo "built $target ($(du -h "${target%.*}.wasm" | cut -f1) wasm)"
