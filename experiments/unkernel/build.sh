#!/usr/bin/env bash
# Build a separate static site. The regular WebAssembly demo is untouched.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
root="$(cd "$here/../.." && pwd)"
out="$root/_build/unkernel"
site="$out/site"
mkdir -p "$site"

fetch() {
  if [ ! -s "$out/download/$2" ]; then
    curl --retry 3 -fsSL "https://cli.moonbitlang.com/$1" -o "$out/download/$2.tmp"
    mv "$out/download/$2.tmp" "$out/download/$2"
  fi
}

case "${1:-}" in
  "")
    mkdir -p "$out/download" "$out/apt"
    version=1.0.0-rc2%2Bca74ebe6d
    fetch "binaries/$version/moonbit-linux-aarch64.tar.gz" moon.tar.gz
    fetch "cores/core-$version.tar.gz" core.tar.gz
    # Mount sources read-only. Keep the apt cache under _build.
    docker run --rm --platform linux/arm64 \
      -v "$out/apt:/var/cache/apt/archives" -v "$out/download:/input:ro" \
      -v "$root/src:/project/src:ro" -v "$root/shim:/project/shim:ro" \
      -v "$root/moon.mod:/project/moon.mod:ro" \
      -v "$here/guest.sh:/guest.sh:ro" \
      debian:trixie-slim bash /guest.sh > "$out/guest.tar.gz.tmp"
    mv "$out/guest.tar.gz.tmp" "$site/guest.tar.gz"
    ;;
  --site-only) test -s "$site/guest.tar.gz" || { echo "Build the guest first" >&2; exit 1; } ;;
  *) echo "usage: $0 [--site-only]" >&2; exit 2 ;;
esac

cd "$here"
npm ci --ignore-scripts --no-fund --no-audit
mkdir -p "$site/uk" "$site/three"
cp site/* "$site/"
cp -R node_modules/unkernel/dist/{_chunks,web.mjs,unkernel.wasm} "$site/uk/"
cp node_modules/unkernel/{LICENSE,LICENSE-MIT,THIRD-PARTY.md} "$site/uk/"
cp node_modules/three/{LICENSE,build/three.module.min.js} "$site/three/"
cp node_modules/three/examples/jsm/{controls/OrbitControls,loaders/STLLoader,utils/BufferGeometryUtils}.js "$site/three/"
echo "Ready in $site"
