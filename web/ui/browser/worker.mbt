///|
/// web/worker.js: MoonBit models and OpenCascade as WebAssembly, off the
/// page's main thread.
#external
pub type Worker

///|
/// A mesh as the worker sends it: typed arrays of vertices, triangles,
/// edge segments, measures and per-part finishes (src/web/main.mbt).
#external
pub type Mesh

///|
/// A file's bytes, as exported by the worker.
#external
pub type FileBytes

///|
/// What the worker says.
pub(all) struct WorkerEvents {
  ready : () -> Unit
  /// a build's id, its time in ms, and the mesh
  mesh : (Int32, Double, Mesh) -> Unit
  /// a build's id, its time in ms, and why it failed
  error : (Int32, Double, String) -> Unit
  /// an exported file's name and bytes
  file : (String, FileBytes) -> Unit
  /// why an export failed
  failed : (String) -> Unit
  /// the worker itself failed (to load, say)
  crashed : (String) -> Unit
}

///|
extern "js" fn new_worker(
  ready : () -> Unit,
  mesh : (Int32, Double, Mesh) -> Unit,
  error : (Int32, Double, String) -> Unit,
  file : (String, FileBytes) -> Unit,
  failed : (String) -> Unit,
  crashed : (String) -> Unit,
) -> Worker =
  #|(ready, mesh, error, file, failed, crashed) => {
  #|  const w = new Worker(new URL("./worker.js", import.meta.url), { type: "module" });
  #|  w.onmessage = ({ data }) => {
  #|    switch (data.type) {
  #|      case "ready": ready(); break;
  #|      case "mesh": mesh(data.id, data.ms, data); break;
  #|      case "error": error(data.id ?? -1, data.ms ?? 0, String(data.message)); break;
  #|      case "file": file(data.name, data.bytes); break;
  #|      case "failed": failed(String(data.message)); break;
  #|    }
  #|  };
  #|  w.onerror = (e) => crashed(String(e.message ?? e));
  #|  return w;
  #|}

///|
pub fn Worker::start(events : WorkerEvents) -> Worker {
  new_worker(
    events.ready,
    events.mesh,
    events.error,
    events.file,
    events.failed,
    events.crashed,
  )
}

///|
extern "js" fn post_build(
  w : Worker,
  id : Int32,
  model : Int32,
  params : FixedArray[Double],
  draft : Bool,
) -> Unit =
  #|(w, id, model, params, draft) =>
  #|  w.postMessage({ type: "build", id, model, params: Array.from(params), draft })

///|
/// Build model `model` with `params`; the reply carries `id`.
pub fn Worker::build(
  self : Worker,
  id : Int32,
  model : Int32,
  params : Array[Double],
  draft~ : Bool = false,
) -> Unit {
  post_build(self, id, model, FixedArray::from_array(params), draft)
}

///|
/// Export the last part built: 0 = STEP, 1 = STL, 2 = glTF, painted
/// `paint` (0xRRGGBB; the model's own colour when left out). The file
/// comes back named after the model.
pub fn Worker::export_file(
  self : Worker,
  kind : Int32,
  paint~ : Int32 = -1,
) -> Unit {
  post_export(self, kind, paint)
}

///|
extern "js" fn post_export(w : Worker, kind : Int32, paint : Int32) -> Unit =
  #|(w, kind, paint) => w.postMessage({ type: "export", kind, paint })

///|
/// The mesh's measures: volume, area, faces, edges, vertices, size x, y,
/// z, triangles, valid (1/0), parts.
extern "js" fn mesh_stats(m : Mesh) -> FixedArray[Double] =
  #|(m) => Array.from(m.stats)

///|
/// Save `bytes` as a file called `name`.
pub extern "js" fn download(name : String, bytes : FileBytes) -> Unit =
  #|(name, bytes) => {
  #|  const a = document.createElement("a");
  #|  a.href = URL.createObjectURL(new Blob([bytes], { type: "application/octet-stream" }));
  #|  a.download = name;
  #|  document.body.append(a);
  #|  a.click();
  #|  a.remove();
  #|  setTimeout(() => URL.revokeObjectURL(a.href), 30000);
  #|}

///|
/// The mesh's measures: volume, area, faces, edges, vertices, size x, y,
/// z, triangles, valid (1/0), parts.
pub fn Mesh::stats(self : Mesh) -> Array[Double] {
  let s = mesh_stats(self)
  Array::makei(s.length(), i => s[i])
}
