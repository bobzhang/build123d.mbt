// Runs the MoonBit models (part.mjs: MoonBit + OpenCascade as WebAssembly)
// off the page's main thread, so the page stays responsive while a part
// builds.
//
// In:  { type: "build", id, model, params, draft }
//      { type: "export", kind, paint } (paint: 0xRRGGBB, or -1 for the model's)
// Out: { type: "ready" }
//      { type: "mesh", id, ms, vertices, triangles, lines, stats, groups }
//      { type: "error", id, ms, message }
//      { type: "file", name, bytes }   { type: "failed", message }
import createPart from "./part.mjs";

let reply = null;
let file = null;

const part = await createPart({
  onMesh(vertices, triangles, lines, stats, groups) {
    reply = { type: "mesh", vertices, triangles, lines, stats, groups };
  },
  onError(message) {
    reply = { type: "error", message };
  },
  onExport(path) {
    file = path;
  },
  print: (text) => console.log(text),
  printErr: (text) => console.warn(text),
});

function transferables(r) {
  return r.type === "mesh"
    ? [r.vertices.buffer, r.triangles.buffer, r.lines.buffer, r.stats.buffer, r.groups.buffer]
    : [];
}

self.onmessage = ({ data }) => {
  try {
    if (data.type === "build") {
      const p = [...data.params, 0, 0, 0, 0, 0, 0, 0, 0].slice(0, 8);
      reply = null;
      const t0 = performance.now();
      part._web_rebuild(data.model, data.draft ? 1 : 0, ...p);
      const r = reply ?? { type: "error", message: "the model produced nothing" };
      r.id = data.id;
      r.ms = performance.now() - t0;
      self.postMessage(r, transferables(r));
    } else if (data.type === "export") {
      file = null;
      reply = null;
      part._web_export(data.kind, data.paint ?? -1);
      if (file) {
        const bytes = part.FS.readFile(file);
        self.postMessage({ type: "file", name: file.slice(1), bytes }, [bytes.buffer]);
      } else {
        self.postMessage({ type: "failed", message: reply?.message ?? "export failed" });
      }
    }
  } catch (e) {
    // an abort inside the module: report it rather than going silent
    if (data.type === "export") self.postMessage({ type: "failed", message: String(e) });
    else self.postMessage({ type: "error", id: data.id, ms: 0, message: String(e) });
  }
};

self.postMessage({ type: "ready" });
