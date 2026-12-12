#!/bin/sh
# Build libocc_shim.dylib against an OpenCascade install.
# Usage: shim/build.sh [occt-prefix]   (default: $(brew --prefix opencascade))
set -eu

here="$(cd "$(dirname "$0")" && pwd)"
prefix="${1:-${OCCT_PREFIX:-$(brew --prefix opencascade)}}"
inc="$prefix/include/opencascade"
lib="$prefix/lib"
out="$here/../lib"
mkdir -p "$out"

# Link every OpenCascade toolkit; the linker drops what is unused.
tk_libs=$(ls "$lib"/libTK*.dylib | sed -E 's#.*/lib(TK[^.]*)\.dylib#-l\1#' | sort -u | tr '\n' ' ')

c++ -std=c++17 -O2 -fPIC -shared \
  -I"$inc" "$here/topo_shim.cpp" \
  -L"$lib" $tk_libs -Wl,-dead_strip_dylibs \
  -Wl,-rpath,"$lib" \
  -install_name "@rpath/libocc_shim.dylib" \
  -o "$out/libocc_shim.dylib"

echo "built $out/libocc_shim.dylib against $prefix"
