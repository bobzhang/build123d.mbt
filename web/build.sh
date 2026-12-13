#!/usr/bin/env bash
# Build the browser gallery into _build/site: src/web compiled to
# WebAssembly (run in a Web Worker by web/worker.js), the page in web/, and
# models.json, the MoonBit source of each model for the page's code panel.
# Serve that folder with any static file server.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
site="$here/_build/site"
rm -rf "$site"
mkdir -p "$site"
OUT="$site/part.mjs" EXTRA_LDFLAGS="-sMODULARIZE=1 -sEXPORT_ES6=1 \
  -sEXPORT_NAME=createPart -sENVIRONMENT=worker -sFORCE_FILESYSTEM=1 \
  -sEXPORTED_FUNCTIONS=_main,_web_rebuild,_web_export \
  -sEXPORTED_RUNTIME_METHODS=FS,HEAPF64,UTF8ToString" \
  "$here/wasm/build.sh" src/web
cp "$here"/web/index.html "$here"/web/style.css "$here"/web/app.js "$here"/web/worker.js "$site/"

# the code between "// model: <id>" and "// end model" in models.mbt and
# car.mbt, by id
(cd "$here" && moon run tools/web_models.mbtx "$site/models.json" \
  "$here/src/web/models.mbt" "$here/src/web/car.mbt")
echo "site ready in $site"
