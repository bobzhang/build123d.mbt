// The browser gallery: builds the models of models.mbt from the page's
// parameters, meshes them and sends them back. web_stub.c connects it to
// the page (web/worker.js runs it off the page's main thread).

///|
#borrow(vertices, triangles, lines, stats, groups)
extern "C" fn emit_mesh(
  vertices : FixedArray[Double],
  triangles : FixedArray[Double],
  lines : FixedArray[Double],
  stats : FixedArray[Double],
  groups : FixedArray[Double],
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
    (Int, Int, Double, Double, Double, Double, Double, Double, Double, Double) -> Unit,
  ],
  exporter : FuncRef[(Int) -> Unit],
) -> Unit = "web_register"

///|
/// A part's mesh as the page gets it: flat vertex coordinates, triangles
/// as vertex indices, and (first triangle, count, finish) per part.
struct Mesh {
  vertices : FixedArray[Double]
  triangles : FixedArray[Double]
  groups : FixedArray[Double]
}

///|
/// The last part built, for export: the shape, its mesh and its model.
let current : Ref[(@topology.Shape, Mesh, @spec.Model)?] = { val: None }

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
/// Mesh the parts and send them to the page with their measures. Each
/// part has a finish (Finish::index); `groups` tells the page which run
/// of triangles has which: (first triangle, count, finish) triples. A
/// `draft` is meshed four times coarser and leaves out the measures that
/// take long (volume, area, validity: NaN), so the part can follow a
/// slider while it is dragged.
fn show(
  parts : Array[(@topology.Shape, Int)],
  angle : Double,
  draft? : Bool = false,
) -> Mesh raise {
  let whole : @topology.Shape = if parts.length() == 1 {
    parts[0].0
  } else {
    Compound(@topology.Compound::new(parts.map(q => q.0 as &@topology.AnyShape)))
  }
  let bb = whole.bounding_box()
  // a deflection relative to the part's size keeps long swept surfaces light
  let tolerance = @cmp.maximum(bb.diagonal() * 1.0e-3, 1.0e-3) *
    (if draft { 4.0 } else { 1.0 })
  let angle = if draft { 0.6 } else { angle }
  let vertices = []
  let tri = []
  let groups = []
  let segments = []
  let mut volume = 0.0
  let mut area = 0.0
  let mut valid = true
  for q in parts {
    let (part, finish) = q
    let (points, triangles) = part.tessellate(tolerance, angular_tolerance=angle)
    let base = vertices.length()
    groups.push((tri.length() / 3).to_double())
    groups.push(triangles.length().to_double())
    groups.push(finish.to_double())
    for t in triangles {
      tri.push((base + t.0).to_double())
      tri.push((base + t.1).to_double())
      tri.push((base + t.2).to_double())
    }
    vertices.push_iter(points.iter())
    // outlines as line segments: each polyline's consecutive point pairs
    for line in part.edge_polylines(tolerance, angular_tolerance=angle) {
      for i in 1..<line.length() {
        segments.push(line[i - 1])
        segments.push(line[i])
      }
    }
    if !draft {
      volume += part.volume()
      area += part.area()
      valid = valid && part.is_valid()
    }
  }
  let unknown = 0.0 / 0.0
  let stats = FixedArray::from_array([
    if draft { unknown } else { volume },
    if draft { unknown } else { area },
    whole.faces().length().to_double(),
    whole.edges().length().to_double(),
    whole.vertices().length().to_double(),
    bb.size.x,
    bb.size.y,
    bb.size.z,
    (tri.length() / 3).to_double(),
    if draft {
      unknown
    } else if valid {
      1.0
    } else {
      0.0
    },
    parts.length().to_double(),
  ])
  let mesh = {
    vertices: flat(vertices),
    triangles: FixedArray::from_array(tri),
    groups: FixedArray::from_array(groups),
  }
  emit_mesh(mesh.vertices, mesh.triangles, flat(segments), stats, mesh.groups)
  mesh
}

///|
/// Model `index`'s parts with their finishes: the car has many, every
/// other model one.
fn model_parts(index : Int, params : Array[Double]) -> Array[(@topology.Shape, Int)] raise {
  if @spec.models[index].id == "car" {
    car(params).map(q => (q.0, q.1.index()))
  } else {
    [(build_model(index, params), 0)]
  }
}

///|
/// Build model `index` from the page's parameters and send it back. The
/// parameters are snapped to the ranges of spec/spec.mbt, as the page's
/// sliders are, so a hand-written link can't ask for more. A `draft` is
/// a quick preview while a slider is held (see `show`).
fn rebuild(index : Int, params : Array[Double], draft? : Bool = false) -> Unit {
  try {
    guard index >= 0 && index < @spec.models.length() else {
      raise PartError("no model \{index}")
    }
    let model = @spec.models[index]
    guard model.accept(params[:model.params.length()]) is Some(params) else {
      raise PartError("\{model.name} takes \{model.params.length()} parameters")
    }
    let parts = model_parts(index, params)
    // thin tubes (spring, knot) and the car mesh finely enough with
    // coarser angles
    let coarse = ["spring", "knot", "car"].contains(model.id)
    let mesh = show(parts, if coarse { 0.35 } else { 0.2 }, draft~)
    let whole : @topology.Shape = if parts.length() == 1 {
      parts[0].0
    } else {
      Compound(@topology.Compound::new(parts.map(q => q.0 as &@topology.AnyShape)))
    }
    current.val = Some((whole, mesh, model))
  } catch {
    e => emit_error(@utf8.encode(message_of(e)))
  }
}

///|
/// Write the current part to the page's in-memory file system:
/// 0 = STEP, 1 = STL, 2 = glTF (binary, .glb, the mesh on screen with its
/// finishes).
fn export_part(kind : Int) -> Unit {
  guard current.val is Some((part, mesh, model)) else {
    emit_error(@utf8.encode("nothing has been built yet"))
    return
  }
  let path = match kind {
    0 => "/part.step"
    1 => "/part.stl"
    _ => "/part.glb"
  }
  try {
    match kind {
      0 => @topology.export_step(part, path)
      1 => @topology.export_stl(part, path, tolerance=1.0e-2)
      _ => @topology.write_file(path, glb(mesh, model.color))
    }
    emit_export(@utf8.encode(path))
  } catch {
    e => emit_error(@utf8.encode(message_of(e)))
  }
}

///|
fn main {
  register(
    fn(index, draft, a, b, c, d, e, f, g, h) {
      rebuild(index, [a, b, c, d, e, f, g, h], draft=draft != 0)
    },
    fn(kind) { export_part(kind) },
  )
}
