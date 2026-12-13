// OpenCascade runs synchronously. Keep its model and virtual filesystem on
// the same worker so orbiting and typing never have to wait on a boolean.
import createPart from "./part.mjs";

const part = await createPart({
  onMesh(vertices, triangles, lines, stats) {
    // web_emit_mesh has already copied these arrays out of the wasm heap.
    postMessage({ type: "mesh", vertices, triangles, lines, stats, ms: performance.now() - started },
      [vertices.buffer, triangles.buffer, lines.buffer, stats.buffer]);
  },
  onError(message) { postMessage({ type: "error", message }); },
  onExport(path) {
    const bytes = part.FS.readFile(path);
    postMessage({ type: "file", path, bytes }, [bytes.buffer]);
  },
});

let started;
self.onmessage = ({ data }) => {
  started = performance.now();
  if (data.type === "build") part._web_rebuild(...data.values);
  else part._web_export(data.kind);
};
postMessage({ type: "ready" });
