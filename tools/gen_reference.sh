#!/bin/sh
# Regenerate the OpenCascade reference tables used by the geometry tests.
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
prefix="${OCCT_PREFIX:-$(brew --prefix opencascade)}"
lib="$prefix/lib"
bin="${TMPDIR:-/tmp}/occt_reference"
tk_libs=$(ls "$lib"/libTK*.dylib | sed -E 's#.*/lib(TK[^.]*)\.dylib#-l\1#' | sort -u | tr '\n' ' ')
c++ -std=c++17 -O1 -w -I"$prefix/include/opencascade" "$here/occt_reference.cpp" \
  -L"$lib" $tk_libs -Wl,-rpath,"$lib" -o "$bin"
"$bin" "$here/../src/geometry/occt_color_table.mbt" > "$here/../src/geometry/occt_reference_wbtest.mbt"
echo "wrote src/geometry/occt_reference_wbtest.mbt and occt_color_table.mbt"
