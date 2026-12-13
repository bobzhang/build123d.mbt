// The browser gallery: builds the models of models.mbt from the page's
// parameters, meshes them and sends them back. web_stub.c connects it to
// the page (web/worker.js runs it off the page's main thread).

///|
#borrow(vertices, triangles, lines, stats)
extern "C" fn emit_mesh(
  vertices : FixedArray[Double],
  triangles : FixedArray[Double],
  lines : FixedArray[Double],
  stats : FixedArray[Double],
) -> Unit = "web_emit_mesh"

///|
#borrow(msg)
extern "C" fn emit_error(msg : Bytes) -> Unit = "web_emit_error"

///|
#borrow(path)
extern "C" fn emit_export(path : Bytes) -> Unit = "web_emit_export"

///|
extern "C" fn register(
  rebuild : FuncRef[
    (Int, Double, Double, Double, Double, Double, Double, Double, Double) -> Unit,
  ],
  exporter : FuncRef[(Int) -> Unit],
) -> Unit = "web_register"

///|
/// The last part built, for export.
let current : Ref[@topology.Shape?] = { val: None }

///|
/// A part the parameters can't make, with a message for the page.
suberror PartError {
  PartError(String)
}

///|
/// A millimetre value for messages: 2 decimals at most, rounded down.
fn mm(x : Double) -> String {
  "\{(x * 100.0).floor() / 100.0} mm"
}

///|
/// Why a top fillet doesn't fit, and the largest that does.
fn fillet_advice(
  solid : @topology.Solid,
  edges : Array[@topology.Edge],
  radius : Double,
  thickness : Double,
) -> String {
  let why = if radius >= thickness {
    "a \{mm(radius)} top fillet doesn't fit a plate \{mm(thickness)} thick"
  } else {
    "a \{mm(radius)} top fillet doesn't fit the walls around the holes"
  }
  let largest = solid.max_fillet(edges, tolerance=0.01, max_iterations=30) catch {
    _ => 0.0
  }
  if largest > 0.0 {
    "\{why}; the largest that fits is about \{mm(largest)}"
  } else {
    "\{why}, and no fillet fits these edges"
  }
}

///|
/// An error's message without its type name.
fn message_of(e : Error) -> String {
  match e {
    PartError(m) => m
    @geometry.ValueError(m) => m
    @topology.OcctError(m) => m
    Failure(m) => m
    e => "\{e}"
  }
}

///|
fn flat(points : Array[@geometry.Vector]) -> FixedArray[Double] {
  let out = FixedArray::make(3 * points.length(), 0.0)
  for i, p in points {
    out[3 * i] = p.x
    out[3 * i + 1] = p.y
    out[3 * i + 2] = p.z
  }
  out
}

///|
/// Mesh the part and send it to the page with its measures.
fn show(part : @topology.Shape, angle : Double) -> Unit raise {
  let bb = part.bounding_box()
  // a deflection relative to the part's size keeps long swept surfaces light
  let tolerance = @cmp.maximum(bb.diagonal() * 1.0e-3, 1.0e-3)
  let (vertices, triangles) = part.tessellate(tolerance, angular_tolerance=angle)
  let tri = FixedArray::make(3 * triangles.length(), 0.0)
  for i, t in triangles {
    tri[3 * i] = t.0.to_double()
    tri[3 * i + 1] = t.1.to_double()
    tri[3 * i + 2] = t.2.to_double()
  }
  // outlines as line segments: each polyline's consecutive point pairs
  let segments = []
  for line in part.edge_polylines(tolerance, angular_tolerance=angle) {
    for i in 1..<line.length() {
      segments.push(line[i - 1])
      segments.push(line[i])
    }
  }
  let stats = FixedArray::from_array([
    part.volume(),
    part.area(),
    part.faces().length().to_double(),
    part.edges().length().to_double(),
    part.vertices().length().to_double(),
    bb.size.x,
    bb.size.y,
    bb.size.z,
    triangles.length().to_double(),
    if part.is_valid() { 1.0 } else { 0.0 },
  ])
  emit_mesh(flat(vertices), tri, flat(segments), stats)
}

///|
/// Build model `index` from the page's parameters and send it back.
fn rebuild(index : Int, params : Array[Double]) -> Unit {
  try {
    let part = build_model(index, params)
    // thin tubes (spring, knot) mesh finely enough with coarser angles
    show(part, if index == 1 || index == 5 { 0.35 } else { 0.2 })
    current.val = Some(part)
  } catch {
    e => emit_error(@utf8.encode(message_of(e)))
  }
}

///|
/// Write the current part to the page's in-memory file system:
/// 0 = STEP, 1 = STL.
fn export_part(kind : Int) -> Unit {
  guard current.val is Some(part) else { return }
  let path = if kind == 0 { "/part.step" } else { "/part.stl" }
  try {
    if kind == 0 {
      @topology.export_step(part, path)
    } else {
      @topology.export_stl(part, path, tolerance=1.0e-2)
    }
    emit_export(@utf8.encode(path))
  } catch {
    e => emit_error(@utf8.encode(message_of(e)))
  }
}

///|
fn main {
  register(
    fn(index, a, b, c, d, e, f, g, h) { rebuild(index, [a, b, c, d, e, f, g, h]) },
    fn(kind) { export_part(kind) },
  )
}
