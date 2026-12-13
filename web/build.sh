#!/usr/bin/env bash
# Stage the browser demo in _build/site. Frontend work can reuse the model.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
site="$here/_build/site"
case "${1:-}" in
  --ui-only)
    mkdir -p "$site"
    if [[ ! -s "$site/part.mjs" || ! -s "$site/part.wasm" ]]; then
      echo "Fetching the published model for UI preview"
      temp="$(mktemp -d)"
      trap 'rm -rf "$temp"' EXIT
      for file in part.mjs part.wasm; do
        curl -fsSL --retry 2 "https://bobzhang.github.io/build123d.mbt/$file" -o "$temp/$file"
      done
      mv "$temp"/part.* "$site/"
    fi
    ;;
  "")
    rm -rf "$site"
    mkdir -p "$site"
    OUT="$site/part.mjs" EXTRA_LDFLAGS="-sMODULARIZE=1 -sEXPORT_ES6=1 \
      -sEXPORT_NAME=createPart -sENVIRONMENT=web,worker -sFORCE_FILESYSTEM=1 \
      -sEXPORTED_FUNCTIONS=_main,_web_rebuild,_web_export \
      -sEXPORTED_RUNTIME_METHODS=FS,HEAPF64,UTF8ToString" \
      "$here/wasm/build.sh" src/web
    ;;
  *) echo "usage: web/build.sh [--ui-only]" >&2; exit 2 ;;
esac
cp "$here"/web/*.{html,css,js,mjs,svg} "$here"/src/web/main.mbt "$site/"
echo "site ready in $site"
