// build123d's operations in algebra form (operations_part.py,
// operations_generic.py, operations_sketch.py): functions taking shapes and
// returning a new Part, Sketch or Curve. The builders call the same
// functions and combine the result with what they hold.

///|
fn shape(s : &@topology.AnyShape) -> @topology.Shape {
  @topology.Shape::of_any(s)
}

///|
fn faces_of(
  objects : Array[&@topology.AnyShape],
) -> Array[@topology.Face] raise {
  let out = []
  for o in objects {
    out.append(shape(o).faces().to_array())
  }
  out
}

///|
fn edges_of(
  objects : Array[&@topology.AnyShape],
) -> Array[@topology.Edge] raise {
  let out = []
  for o in objects {
    out.append(shape(o).edges().to_array())
  }
  out
}

///|
fn[S : @topology.AnyShape] anys(xs : Array[S]) -> Array[&@topology.AnyShape] {
  xs.map(x => (x : &@topology.AnyShape))
}

///|
fn dim_of(s : &@topology.AnyShape) -> Int32? {
  match shape(s) {
    Vertex(_) => Some(0)
    Edge(_) | Wire(_) => Some(1)
    Face(_) | Shell(_) => Some(2)
    Solid(_) => Some(3)
    Compound(c) => @topology.ShapeLike::dim(c)
  }
}

///|
fn all_dim(objects : Array[&@topology.AnyShape], d : Int32) -> Bool {
  objects.length() > 0 && objects.iter().all(o => dim_of(o) == Some(d))
}

// ---------------------------------------------------------------------------
// operations_part.py

///|
/// Extrude the faces of `to_extrude` by `amount` along their normals (or
/// `dir`), both ways when `both`, tapered by `taper` degrees; or, with
/// `until`, up to a face of `target`.
pub fn extrude(
  to_extrude : &@topology.AnyShape,
  amount? : Double,
  dir? : @geometry.Vector,
  until? : @enums.Until,
  target? : &@topology.AnyShape,
  both~ : Bool = false,
  taper~ : Double = 0.0,
  clean~ : Bool = true,
) -> Part raise {
  let faces = faces_of([to_extrude])
  Part::from_shape(
    @topology.Compound::new(
      anys(
        extrude_faces(
          faces,
          amount?,
          dir?,
          until?,
          target?,
          both~,
          taper~,
          clean~,
        ),
      ),
    ).as_shape(),
  )
}

///|
fn extrude_faces(
  faces : Array[@topology.Face],
  amount? : Double,
  dir? : @geometry.Vector,
  until? : @enums.Until,
  target? : &@topology.AnyShape,
  both~ : Bool = false,
  taper~ : Double = 0.0,
  clean~ : Bool = true,
) -> Array[@topology.Solid] raise {
  let directions = []
  for face in faces {
    match dir {
      Some(d) => directions.push(d.normalized())
      None =>
        match face.is_planar() {
          Some(plane) => directions.push(plane.z_dir)
          None =>
            raise @geometry.ValueError(
              "dir must be provided when extruding non-planar faces",
            )
        }
    }
  }
  let solids : Array[@topology.Solid] = []
  for i, face in faces {
    for sign in (if both { [1.0, -1.0] } else { [1.0] }) {
      let z = directions[i].multiply(sign)
      match amount {
        Some(a) =>
          solids.push(
            if taper == 0.0 {
              @topology.Solid::extrude(face, z.multiply(a))
            } else {
              @topology.Solid::extrude_taper(face, z.multiply(a), taper)
            },
          )
        None => {
          guard until is Some(until) else {
            raise @geometry.ValueError(
              "Either amount or until must be provided",
            )
          }
          guard target is Some(target) else {
            raise @geometry.ValueError("A target object must be provided")
          }
          let made = @topology.Solid::extrude_until(
            face,
            target,
            z,
            until~,
            taper~,
          )
          solids.append(made.solids().to_array())
        }
      }
    }
  }
  let solids = if both && solids.length() > 1 {
    let last = solids.pop().unwrap()
    last.fuse(anys(solids)).solids().to_array()
  } else {
    solids
  }
  if clean {
    solids.map(s => s.clean())
  } else {
    solids
  }
}

///|
/// Revolve the faces of `profiles` `revolution_arc` degrees about `axis`.
pub fn revolve(
  profiles : &@topology.AnyShape,
  axis~ : @geometry.Axis = @geometry.Axis::z(),
  revolution_arc~ : Double = 360.0,
  clean~ : Bool = true,
) -> Part raise {
  let solids = revolve_faces(
    faces_of([profiles]),
    axis~,
    revolution_arc~,
    clean~,
  )
  Part::from_shape(@topology.Compound::new(anys(solids)).as_shape())
}

///|
fn revolve_faces(
  faces : Array[@topology.Face],
  axis~ : @geometry.Axis = @geometry.Axis::z(),
  revolution_arc~ : Double = 360.0,
  clean~ : Bool = true,
) -> Array[@topology.Solid] raise {
  if faces.is_empty() {
    raise @geometry.ValueError("No profiles provided")
  }
  let sign = if revolution_arc >= 0.0 { 1.0 } else { -1.0 }
  let mut angle = revolution_arc % (sign * 360.0)
  if angle == 0.0 {
    angle = sign * 360.0
  }
  faces.map(f => {
    let s = @topology.Solid::revolve(f, angle, axis)
    if clean {
      s.clean()
    } else {
      s
    }
  })
}

///|
/// A solid through the outer wires of the sections' faces (and vertices
/// at the ends); matching holes are lofted and cut away.
pub fn loft(
  sections : Array[&@topology.AnyShape],
  ruled~ : Bool = false,
  clean~ : Bool = true,
) -> Part raise {
  Part::from_shape(loft_sections(sections, ruled~, clean~).as_shape())
}

///|
fn loft_sections(
  sections : Array[&@topology.AnyShape],
  ruled~ : Bool = false,
  clean~ : Bool = true,
) -> @topology.Solid raise {
  if sections.is_empty() {
    raise @geometry.ValueError("No sections provided")
  }
  let is_vertex = fn(s) { shape(s) is Vertex(_) }
  let n = sections.length()
  for i, s in sections {
    if is_vertex(s) && i != 0 && i != n - 1 {
      raise @geometry.ValueError(
        "Vertices must be the first, last, or first and last elements",
      )
    }
  }
  let wires : Array[&@topology.AnyShape] = []
  let faces = []
  for s in sections {
    match shape(s) {
      Vertex(v) => wires.push(v)
      _ =>
        for face in shape(s).faces() {
          wires.push(face.outer_wire())
          faces.push(face)
        }
    }
  }
  let hole_counts = faces.map(f => f.inner_wires().length())
  if hole_counts.iter().any(c => c != hole_counts[0]) {
    raise @geometry.ValueError(
      "All sections must have the same number of inner wires",
    )
  }
  let holes : Array[Array[@topology.Wire]] = []
  if hole_counts.length() > 0 && hole_counts[0] > 0 {
    for w in faces[0].inner_wires() {
      holes.push([w])
    }
    for face in faces[1:] {
      let inner = face.inner_wires().to_array()
      let best = best_matching(holes, inner)
      for j, k in best {
        holes[j].push(inner[k])
      }
    }
  }
  let mut solid = @topology.Solid::loft(wires, ruled~)
  if holes.length() > 0 {
    let cutters = holes.map(h => @topology.Solid::loft(anys(h), ruled~))
    solid = match solid.cut(anys(cutters)).solids().to_array() {
      [one] => one
      _ => raise @geometry.ValueError("Failed to create valid loft")
    }
  }
  if !solid.is_valid() {
    let recovery : Array[@topology.Face] = solid.faces().to_array()
    for w in wires {
      if shape(w) is Wire(wire) {
        recovery.push(@topology.Face::new(wire))
      }
    }
    solid = @topology.Solid::from_shell(@topology.Shell::new(recovery))
    if clean {
      solid = solid.clean()
    }
    if !solid.is_valid() {
      raise @geometry.ValueError("Failed to create valid loft")
    }
  }
  if clean {
    solid.clean()
  } else {
    solid
  }
}

///|
/// The pairing of the hole chains with the next section's holes whose
/// centres are closest in total (build123d tries every permutation).
fn best_matching(
  chains : Array[Array[@topology.Wire]],
  inner : Array[@topology.Wire],
) -> Array[Int32] raise {
  let n = chains.length()
  let ends = chains.map(c => c[c.length() - 1].center())
  let centers = inner.map(w => w.center())
  let mut best : Array[Int32] = Array::makei(n, i => i)
  let mut best_quality = @double.infinity
  let perm = Array::makei(n, i => i)
  let used = Array::make(n, false)
  fn search(depth : Int32, quality : Double) -> Unit {
    if quality >= best_quality {
      return
    }
    if depth == n {
      best_quality = quality
      best = perm.copy()
      return
    }
    for k in 0..<n {
      if !used[k] {
        used[k] = true
        perm[depth] = k
        search(depth + 1, quality + (ends[depth] - centers[k]).length())
        used[k] = false
      }
    }
  }

  search(0, 0.0)
  best
}

///|
/// The cross-sections of `obj` on each of `section_by`, offset `height`
/// along their normals.
pub fn section(
  obj : &@topology.AnyShape,
  section_by~ : Array[@geometry.Plane] = [@geometry.Plane::xz()],
  height~ : Double = 0.0,
  clean~ : Bool = true,
) -> Sketch raise {
  let target = shape(obj)
  let bbox = target.bounding_box()
  let mut max_size = 0.0
  for
    v in [
      bbox.min.x,
      bbox.min.y,
      bbox.min.z,
      bbox.max.x,
      bbox.max.y,
      bbox.max.z,
    ] {
    max_size = @cmp.maximum(max_size, v.abs())
  }
  max_size += bbox.diagonal()
  let found : Array[&@topology.AnyShape] = []
  for plane in section_by {
    let cutter = @topology.Face::make_rect(
      2.0 * max_size,
      2.0 * max_size,
      plane=@geometry.Plane::new(
        origin=plane.origin + plane.z_dir.multiply(height),
        z_dir=plane.z_dir,
      ),
    )
    for piece in target.intersect([cutter]) {
      found.push(if clean { piece.clean().as_any() } else { piece.as_any() })
    }
  }
  { base: @topology.Compound::new(found), }
}

///|
/// Thicken the faces of `to_thicken` by `amount` along their normals (or
/// `normal_override`), both ways when `both`.
pub fn thicken(
  to_thicken : &@topology.AnyShape,
  amount : Double,
  normal_override? : @geometry.Vector,
  both~ : Bool = false,
  clean~ : Bool = true,
) -> Part raise {
  let solids = thicken_faces(
    faces_of([to_thicken]),
    amount,
    normal_override?,
    both~,
  )
  let solids = if solids.length() > 1 {
    let first = solids[0]
    first.fuse(anys(solids[1:].to_owned())).solids().to_array()
  } else {
    solids
  }
  let solids = if clean { solids.map(s => s.clean()) } else { solids }
  Part::from_shape(@topology.Compound::new(anys(solids)).as_shape())
}

///|
fn thicken_faces(
  faces : Array[@topology.Face],
  amount : Double,
  normal_override? : @geometry.Vector,
  both~ : Bool = false,
) -> Array[@topology.Solid] raise {
  let solids = []
  for face in faces {
    let normal = match normal_override {
      Some(n) => n
      None => face.normal_at()
    }
    for sign in (if both { [1.0, -1.0] } else { [1.0] }) {
      solids.push(
        @topology.Solid::thicken(
          face,
          amount,
          normal_override=normal.multiply(sign),
        ),
      )
    }
  }
  solids
}

// ---------------------------------------------------------------------------
// operations_generic.py

///|
/// Boxes (or, for 2D objects, rectangles) around each of `objects`.
pub fn bounding_box(objects : Array[&@topology.AnyShape]) -> Compound3 raise {
  if all_dim(objects, 2) {
    let faces = objects.map(o => {
      let bb = shape(o).bounding_box()
      @topology.Face::new(
        @topology.Wire::make_polygon([
          v3(bb.min.x, bb.min.y, 0),
          v3(bb.min.x, bb.max.y, 0),
          v3(bb.max.x, bb.max.y, 0),
          v3(bb.max.x, bb.min.y, 0),
        ]),
      )
    })
    return Sketch2({ base: @topology.Compound::new(anys(faces)), })
  }
  let boxes = []
  for o in objects {
    if shape(o) is Vertex(_) {
      continue
    }
    let bb = shape(o).bounding_box()
    boxes.push(
      @topology.Solid::make_box(
        bb.size.x,
        bb.size.y,
        bb.size.z,
        plane=@geometry.Plane::new(origin=bb.min),
      ),
    )
  }
  Part3({ base: @topology.Compound::new(anys(boxes)), })
}

///|
/// The result of an operation that gives a Part, Sketch or Curve by the
/// dimension of its input.
pub(all) enum Compound3 {
  Part3(Part)
  Sketch2(Sketch)
  Curve1(Curve)
}

///|
/// The Part, failing if the result is not one.
pub fn Compound3::part(self : Compound3) -> Part raise {
  match self {
    Part3(p) => p
    _ => raise @geometry.ValueError("The result is not a Part")
  }
}

///|
/// The Sketch, failing if the result is not one.
pub fn Compound3::sketch(self : Compound3) -> Sketch raise {
  match self {
    Sketch2(s) => s
    _ => raise @geometry.ValueError("The result is not a Sketch")
  }
}

///|
/// The Curve, failing if the result is not one.
pub fn Compound3::curve(self : Compound3) -> Curve raise {
  match self {
    Curve1(c) => c
    _ => raise @geometry.ValueError("The result is not a Curve")
  }
}

///|
fn compound3(
  objects : Array[&@topology.AnyShape],
  made : Array[&@topology.AnyShape],
) -> Compound3 raise {
  let c = @topology.Compound::new(made)
  if all_dim(objects, 3) {
    Part3({ base: c, })
  } else if all_dim(objects, 2) {
    Sketch2({ base: c, })
  } else {
    Curve1({ base: c, })
  }
}

///|
/// Mirror copies of `objects` about the plane `about`.
pub fn mirror(
  objects : Array[&@topology.AnyShape],
  about~ : @geometry.Plane = @geometry.Plane::xz(),
) -> Compound3 raise {
  let made = objects.map(o => shape(o).mirror(mirror_plane=about).as_any())
  compound3(objects, made)
}

///|
/// Round the `vertices` of a sketch's faces to `radius` (build123d's 2D
/// `fillet`).
pub fn fillet_vertices(
  target : &@topology.AnyShape,
  radius : Double,
  vertices : Array[@topology.Vertex],
) -> Sketch raise {
  let faces = faces_of([target]).map(face => {
    let mine = face
      .vertices()
      .to_array()
      .filter(v => vertices.iter().any(w => v.is_same(w)))
    if mine.is_empty() {
      face
    } else {
      face.fillet_2d(radius, mine)
    }
  })
  recorded_sketch(faces)
}

///|
/// Cut the `vertices` of a sketch's faces back by `length` (and `length2`
/// along the second edge, or at `angle` degrees) (build123d's 2D
/// `chamfer`).
pub fn chamfer_vertices(
  target : &@topology.AnyShape,
  length : Double,
  vertices : Array[@topology.Vertex],
  length2? : Double,
  angle? : Double,
  reference? : @topology.Edge,
) -> Sketch raise {
  let length2 = chamfer_length2(length, length2, angle)
  let faces = faces_of([target]).map(face => {
    let mine = face
      .vertices()
      .to_array()
      .filter(v => vertices.iter().any(w => v.is_same(w)))
    if mine.is_empty() {
      face
    } else {
      face.chamfer_2d(length, length2, mine, edge?=reference)
    }
  })
  recorded_sketch(faces)
}

///|
/// A Sketch of `faces` carrying their records (build123d
/// `Sketch(...)._made_by(ShapeHistory.of(*new_faces))`).
fn recorded_sketch(faces : Array[@topology.Face]) -> Sketch raise {
  let c = @topology.Compound::new(anys(faces))
  @topology.made_by(c, @topology.ShapeHistory::of(anys(faces)))
  { base: c, }
}

///|
fn chamfer_length2(
  length : Double,
  length2 : Double?,
  angle : Double?,
) -> Double raise {
  match (length2, angle) {
    (Some(_), Some(_)) =>
      raise @geometry.ValueError(
        "Only one of length2 or angle should be provided",
      )
    (_, Some(a)) => length * @math.tan(deg(a))
    (Some(l), None) => l
    (None, None) => length
  }
}

///|
/// Offset `objects` by `amount`: solids grow (or, with `openings`, are
/// hollowed out), faces grow in their plane with their holes shrinking.
pub fn offset(
  objects : Array[&@topology.AnyShape],
  amount : Double,
  openings~ : Array[@topology.Face] = [],
  kind~ : @enums.Kind = Arc,
  side~ : @enums.Side = Both,
  closed~ : Bool = true,
) -> Compound3 raise {
  let faces = []
  let solids = []
  let edges = []
  for o in objects {
    match shape(o) {
      Solid(s) => solids.push(s)
      Face(f) => faces.push(f)
      Edge(e) => edges.push(e)
      Wire(w) => edges.append(w.edges().to_array())
      Compound(c) =>
        // however deeply nested (build123d `get_type`)
        for
          child in c.get_type(Edge) +
          c.get_type(Wire) +
          c.get_type(Face) +
          c.get_type(Solid) {
          match child {
            Solid(s) => solids.push(s)
            Face(f) => faces.push(f)
            Edge(e) => edges.push(e)
            Wire(w) => edges.append(w.edges().to_array())
            _ => ()
          }
        }
      other =>
        raise @geometry.ValueError("Unsupported type \{other.shape_type()}")
    }
  }
  let made : Array[&@topology.AnyShape] = []
  if edges.length() > 0 {
    let w = if edges.length() == 1 && edges[0].geom_type() == Line {
      edges[0].offset_2d(amount, kind~, side~, closed~)
    } else {
      @topology.Wire::new(edges).offset_2d(amount, kind~, side~, closed~)
    }
    made.push(w.as_any())
  }
  for face in faces {
    for f in face.offset_2d(amount, kind~) {
      made.push(f)
    }
  }
  for solid in solids {
    let mine = openings.filter(o => solid.faces().iter().any(f => f.is_same(o)))
    made.push(solid.offset_3d(mine, amount, kind~).fix())
  }
  compound3(objects, made)
}

///|
/// What `objects` keep on the `keep` side of `bisect_by` (build123d
/// `split`; Keep.Both keeps both sides).
pub fn split(
  objects : Array[&@topology.AnyShape],
  bisect_by~ : @topology.SplitTool = ByPlane(@geometry.Plane::xz()),
  keep~ : @enums.Keep = Top,
) -> Compound3 raise {
  let made : Array[&@topology.AnyShape] = []
  for o in objects {
    let pieces = match keep {
      Both => {
        let (top, bottom) = shape(o).split_both(bisect_by)
        top.to_array() + bottom.to_array()
      }
      _ => shape(o).split(bisect_by, keep~).to_array()
    }
    for p in pieces {
      if !p.is_empty() {
        made.push(p.as_any())
      }
    }
  }
  let result = compound3(objects, made)
  // the pieces carry the record of the split that made them
  let held : &@topology.AnyShape = match result {
    Part3(p) => p as &@topology.AnyShape
    Sketch2(s) => s as &@topology.AnyShape
    Curve1(c) => c as &@topology.AnyShape
  }
  @topology.made_by(held, @topology.ShapeHistory::of(made))
  result
}

///|
/// Sweep the faces of `sections` along `path` into solids, or its edges
/// into a shell; `multisection` makes one sweep through all the sections.
pub fn sweep(
  sections : Array[&@topology.AnyShape],
  path : &@topology.AnyShape,
  multisection~ : Bool = false,
  transition~ : @enums.Transition = Transformed,
  frame~ : @enums.SweepFrame = Corrected,
  normal? : @geometry.Vector,
  binormal? : @geometry.Vector,
  tolerance~ : Double = @geometry.tolerance,
  clean~ : Bool = true,
) -> Compound3 raise {
  if sections.is_empty() {
    raise @geometry.ValueError("No sections provided")
  }
  let path_wire = match shape(path) {
    Wire(w) => w
    other => @topology.Wire::new(other.edges().to_array())
  }
  let faces = []
  let edge_sections = []
  for s in sections {
    match shape(s) {
      Edge(_) | Wire(_) => edge_sections.push(s)
      other =>
        if dim_of(s) == Some(1) {
          edge_sections.push(s)
        } else {
          faces.append(other.faces().to_array())
        }
    }
  }
  let made : Array[&@topology.AnyShape] = []
  if faces.length() > 0 {
    if multisection {
      let wires = faces.map(f => f.outer_wire())
      let s = @topology.Solid::sweep_multi(
        anys(wires),
        path_wire,
        frame~,
        normal?,
        binormal?,
        tolerance~,
      )
      made.push(if clean { s.clean() } else { s })
    } else {
      for face in faces {
        let s = @topology.Solid::sweep(
          face,
          path_wire,
          transition~,
          frame~,
          normal?,
          binormal?,
          tolerance~,
        )
        made.push(if clean { s.clean() } else { s })
      }
    }
    return Part3(Part::from_shape(@topology.Compound::new(made).as_shape()))
  }
  if multisection {
    let s = @topology.Shell::sweep_multi(
      edge_sections,
      path_wire,
      frame~,
      normal?,
      binormal?,
      tolerance~,
    )
    made.push(if clean { s.clean() } else { s })
  } else {
    for sec in edge_sections {
      let s = @topology.Shell::sweep(
        sec,
        path_wire,
        transition~,
        frame~,
        normal?,
        binormal?,
        tolerance~,
      )
      made.push(if clean { s.clean() } else { s })
    }
  }
  Sketch2({ base: @topology.Compound::new(made), })
}

// ---------------------------------------------------------------------------
// operations_sketch.py (full_round, which needs a Voronoi diagram, is not
// ported)

///|
fn up_face(face : @topology.Face) -> @topology.Face raise {
  if face.normal_at().z < 0.0 {
    face.negate()
  } else {
    face
  }
}

///|
/// A face bounded by `edges`, facing +z (build123d `make_face`).
pub fn make_face(edges : Array[@topology.Edge]) -> Sketch raise {
  if edges.is_empty() {
    raise @geometry.ValueError("No objects to create a face")
  }
  let wire = @topology.Wire::combine(anys(edges))[0]
  let face = up_face(@topology.Face::new(wire))
  { base: @topology.Compound::new([face]), }
}

///|
/// The convex hull of `limits`: edges, or vertices (build123d `make_hull`).
pub fn make_hull(limits : Array[&@topology.AnyShape]) -> Sketch raise {
  if limits.is_empty() {
    raise @geometry.ValueError("No objects to create a hull")
  }
  let hull_edges : Array[&@topology.AnyShape] = []
  for l in limits {
    match shape(l) {
      Vertex(v) => hull_edges.push(v)
      Edge(e) => hull_edges.push(e)
      other =>
        for e in other.edges() {
          hull_edges.push(e)
        }
    }
  }
  let face = up_face(
    @topology.Face::new(@topology.Wire::make_convex_hull(hull_edges)),
  )
  { base: @topology.Compound::new([face]), }
}

///|
/// Faces tracing `lines` with a pen `line_width` wide (build123d `trace`).
pub fn trace(
  lines : Array[&@topology.AnyShape],
  line_width~ : Double = 1.0,
) -> Sketch raise {
  let wires = @topology.Wire::combine(anys(edges_of(lines)))
  let faces : Array[@topology.Face] = []
  for w in wires {
    let pen = w.perpendicular_line(line_width, 0.0)
    faces.append(
      @topology.Shell::sweep(pen, w, transition=Right).faces().to_array(),
    )
  }
  if faces.is_empty() {
    return { base: @topology.Compound::empty(), }
  }
  let combined = if faces.length() > 1 {
    faces[0].fuse(anys(faces[1:].to_owned()))
  } else {
    faces[0].as_shape()
  }
  Sketch::from_shape(combined)
}
