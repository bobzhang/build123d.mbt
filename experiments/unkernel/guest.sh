#!/usr/bin/env bash
# Runs in a disposable ARM64 Debian container. Only the tarball goes to stdout.
set -euo pipefail
exec 3>&1 1>&2
cd /input
sha256sum -c - <<'CHECKSUMS'
ab5b837a6e6fdd2fdea86d096447070e397c5e1c962c9a132d54f57cfebe9883  moon.tar.gz
34512ac4ba2847b4c372424dd068baf82a862a7c103bedac259f5b977cff8b64  core.tar.gz
CHECKSUMS
rm -f /etc/apt/apt.conf.d/docker-clean
apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends g++ libocct-data-exchange-dev

mkdir -p /work/{lib,moon}
cd /work
cp -R /project/{moon.mod,src,shim} .
export MOON_HOME=/work/moon PATH="/work/moon/bin:$PATH"
tar -xzf /input/moon.tar.gz -C moon
tar -xzf /input/core.tar.gz -C moon/lib
chmod +x moon/bin/* moon/bin/internal/*
(cd moon/lib/core && moon bundle --target native --quiet)

# Build a Linux shared library from the same shim as the macOS demo.
g++ -std=c++17 -O2 -fPIC -shared -I/usr/include/opencascade shim/topo_shim.cpp \
  -Wl,--as-needed -Wl,-z,defs -o lib/libocc_shim.so \
  -lTKDESTEP -lTKXSBase -lTKDESTL -lTKBool -lTKFillet -lTKMesh -lTKShHealing -lTKBO \
  -lTKPrim -lTKOffset -lTKTopAlgo -lTKGeomAlgo -lTKGeomBase -lTKBRep \
  -lTKG3d -lTKG2d -lTKMath -lTKernel
# Keep system headers, the C++ compiler and OCCT headers out of the guest.
cc -O2 -shared -fPIC -fwrapv -fno-strict-aliasing -ffp-contract=off \
  -DMOONBIT_ALLOCATOR=MOONBIT_ALLOCATOR_SYSTEM -Imoon/include \
  moon/lib/runtime/{runtime,env,utf,backtrace}.c src/topology/stub.c \
  -Llib -locc_shim -lm -Wl,-z,defs -o lib/libcad.so

# Keep Moon's dependency order and flags for the two commands that must run
# again after editing main.mbt. No compiled demo is copied to the guest.
export LD_LIBRARY_PATH=/work/lib
moon build --target native --release src/demo --dry-run > plan
moon build --target native --release src/demo
dest=/guest/work
build=_build/native/release/build
mkdir -p "/guest/lib" "$dest"/{lib,src/demo,moon/bin/internal,moon/lib,"$build"/demo}
grep '^moonc build-package .*src/demo/main.mbt ' plan > "$dest/compile.sh"
grep '^moonc link-core .* -main bobzhang/build123d/demo ' plan > "$dest/link.sh"
test "$(wc -l < "$dest/compile.sh")" -eq 1
test "$(wc -l < "$dest/link.sh")" -eq 1
cp src/demo/moon.pkg "$dest/src/demo/"
cp -R "$build"/{all_pkgs.json,enums,geometry,topology} "$dest/$build/"
cp moon/bin/moonc "$dest/moon/bin/"
cp moon/bin/internal/tcc "$dest/moon/bin/internal/"
cp moon/lib/{libtcc1.a,runmain.o} "$dest/moon/lib/"
cp -R moon/include "$dest/moon/"
find moon/lib/core/_build/native/release/bundle \( -name '*.core' -o -name '*.mi' \) \
  -exec cp --parents -t "$dest" {} +

# Flatten the shared library closure into the base system's /lib.
cp lib/*.so "$dest/lib/"
ldd lib/libcad.so moon/bin/{moonc,internal/tcc} > dependencies
if grep 'not found' dependencies; then exit 1; fi
awk '$2 == "=>" && $3 ~ /^\// && $3 !~ /^\/work\// { print $3 }' dependencies \
  | sort -u | xargs cp -L -t /guest/lib/
cp -L /lib/ld-linux-aarch64.so.1 /guest/lib/
ln /guest/lib/libc.so.6 "$dest/lib/libc.so"
ln /guest/lib/libm.so.6 "$dest/lib/libm.so"
tar --format=gnu -C /guest -czf - work lib >&3
