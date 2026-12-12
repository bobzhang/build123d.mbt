#!/usr/bin/env bash
# Build the browser demo into _build/site (src/web compiled to WebAssembly,
# plus the page in web/). Serve that folder with any static file server.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
site="$here/_build/site"
rm -rf "$site"
mkdir -p "$site"
OUT="$site/part.mjs" EXTRA_LDFLAGS="-sMODULARIZE=1 -sEXPORT_ES6=1 \
  -sEXPORT_NAME=createPart -sENVIRONMENT=web -sFORCE_FILESYSTEM=1 \
  -sEXPORTED_FUNCTIONS=_main,_web_rebuild,_web_export \
  -sEXPORTED_RUNTIME_METHODS=FS,HEAPF64,UTF8ToString" \
  "$here/wasm/build.sh" src/web
cp "$here"/web/index.html "$here"/web/style.css "$here"/web/app.js "$site/"
echo "site ready in $site"
