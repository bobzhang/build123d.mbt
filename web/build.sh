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
python3 - "$site/models.json" "$here/src/web/models.mbt" "$here/src/web/car.mbt" <<'EOF'
import json, sys
models, current, block = {}, None, []
lines = [l for f in sys.argv[2:] for l in open(f, encoding="utf-8").read().splitlines()]
for line in lines:
    if line.startswith("// model: "):
        current, block = line[len("// model: "):].strip(), []
    elif line.strip() == "// end model" and current:
        text = "\n".join(block).strip("\n")
        models[current] = models[current] + "\n\n" + text if current in models else text
        current = None
    elif current is not None and line.strip() != "///|":
        block.append(line)
json.dump(models, open(sys.argv[1], "w", encoding="utf-8"), indent=1)
print("models.json:", ", ".join(models))
EOF
echo "site ready in $site"
