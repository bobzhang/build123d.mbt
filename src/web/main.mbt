// The browser demo's model: build123d's classic plate with two holes,
// filleted top edges and a boss, rebuilt from the page's parameters.
// web_stub.c connects it to the page (web/index.html).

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
  rebuild : FuncRef[(Double, Double, Double, Double, Double, Double, Double) -> Unit],
  exporter : FuncRef[(Int) -> Unit],
) -> Unit = "web_register"

///|
/// The last part built, for export.
let current : Ref[@topology.Shape?] = { val: None }

///|
fn cylinder_at(
  radius : Double,
  height : Double,
  x : Double,
  y : Double,
  z : Double,
) -> @topology.Solid raise {
  @topology.Solid::make_cylinder(radius, height).translate(
    @geometry.Vector::new(x, y, z),
  )
}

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
/// The part, as in build123d:
///   plate = Box(length, width, thickness) - holes at x = +-length/4
///   plate = fillet(plate.edges().group_by(Axis.Z)[-1], fillet_radius)
///   part = plate + boss on top
fn build_part(
  length : Double,
  width : Double,
  thickness : Double,
  hole_radius : Double,
  fillet_radius : Double,
  boss_radius : Double,
  boss_height : Double,
) -> @topology.Shape raise {
  let block = @topology.Solid::make_box(length, width, thickness).translate(
    @geometry.Vector::new(-length / 2.0, -width / 2.0, -thickness / 2.0),
  )
  let mut plate : @topology.Shape = Solid(block)
  if hole_radius > 0.0 {
    let holes : Array[&@topology.AnyShape] = [
      cylinder_at(hole_radius, 2.0 * thickness, length / 4.0, 0.0, -thickness),
      cylinder_at(hole_radius, 2.0 * thickness, -length / 4.0, 0.0, -thickness),
    ]
    plate = block.sub(holes)
  }
  if fillet_radius > 0.0 {
    guard plate.to_solid() is Some(solid) else {
      raise PartError("the holes split the plate in two")
    }
    let top = solid.edges().group_by(axis=@geometry.Axis::z())[-1].to_array()
    plate = Solid(
      solid.fillet(fillet_radius, top) catch {
        _ => raise PartError(fillet_advice(solid, top, fillet_radius, thickness))
      },
    )
  }
  if boss_radius > 0.0 && boss_height > 0.0 {
    plate = plate.add([
      cylinder_at(boss_radius, boss_height, 0.0, 0.0, thickness / 2.0),
    ])
  }
  plate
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
fn show(part : @topology.Shape) -> Unit raise {
  let bb = part.bounding_box()
  let tolerance = @cmp.maximum(bb.diagonal() * 5.0e-4, 1.0e-3)
  let (vertices, triangles) = part.tessellate(tolerance, angular_tolerance=0.2)
  let tri = FixedArray::make(3 * triangles.length(), 0.0)
  for i, t in triangles {
    tri[3 * i] = t.0.to_double()
    tri[3 * i + 1] = t.1.to_double()
    tri[3 * i + 2] = t.2.to_double()
  }
  // outlines as line segments: each polyline's consecutive point pairs
  let segments = []
  for line in part.edge_polylines(tolerance, angular_tolerance=0.2) {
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
fn rebuild(
  length : Double,
  width : Double,
  thickness : Double,
  hole_radius : Double,
  fillet_radius : Double,
  boss_radius : Double,
  boss_height : Double,
) -> Unit {
  try {
    let part = build_part(
      length, width, thickness, hole_radius, fillet_radius, boss_radius, boss_height,
    )
    show(part)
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
    fn(a, b, c, d, e, f, g) { rebuild(a, b, c, d, e, f, g) },
    fn(kind) { export_part(kind) },
  )
}
