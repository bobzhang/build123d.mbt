// The rest of build123d's shape-level operations (shape_core.py: intersect,
// `&`, touch, split, _ocp_section, faces_intersected_by_axis,
// transform_shape, transform_geometry, transformed, is_manifold, copies),
// the Mixin3D and Solid operations of three_d.py (is_inside, offset_3d,
// hollow, dprism, thicken, draft, tapered, twisted and bounded extrusions,
// multi-section sweeps, solids from shells and bounding boxes, convex hulls),
// and the extras of composite.py (Compound) and zero_d.py (Vertex).
//
// The shape-level operations are the trait `ShapeOps`, which every shape
// type implements; the Mixin3D ones are methods of Solid and Compound.

///|
/// A surface to split a shape with (build123d's `Plane | Face | Shell`).
pub(all) enum SplitTool {
  ByPlane(@geometry.Plane)
  ByFace(Face)
  ByShell(Shell)
}

///|
/// Solid.draft could not add the draft to `face` (None: could not build the
/// drafted solid). build123d's DraftAngleError.
pub suberror DraftAngleError {
  DraftAngleError(String, Face?)
}

///|
pub impl Show for DraftAngleError with fn output(self, logger) {
  match self {
    DraftAngleError(msg, _) => logger.write_string("DraftAngleError: " + msg)
  }
}

///|
/// Shape-level operations of build123d's `Shape` beyond those of
/// `ShapeLike`.
pub(open) trait ShapeOps: ShapeLike {
  /// The shapes where this shape and every one of `others` meet (build123d
  /// `intersect`): several arguments chain (a ∩ b ∩ c), a compound
  /// argument distributes over its children.
  fn intersect(
    Self,
    Array[&AnyShape],
    tolerance? : Double,
    include_touched? : Bool,
  ) -> ShapeList[Shape] raise = _
  /// `intersect` with points, locations, axes and planes.
  fn intersect_geometry(
    Self,
    Array[@geometry.GeomObj],
    tolerance? : Double,
    include_touched? : Bool,
  ) -> ShapeList[Shape] raise = _
  /// build123d's `&` operator: the intersection as one shape, the empty
  /// shape when there is none.
  fn common(Self, Array[&AnyShape]) -> Shape raise = _
  /// Where the boundaries of this shape and `other` touch without their
  /// interiors overlapping.
  fn touch(Self, &AnyShape, tolerance? : Double) -> ShapeList[Shape] raise = _
  /// The pieces on one side of `tool`: `Top` (default), `Bottom` or, with
  /// `All`, every piece.
  fn split(Self, SplitTool, keep? : @enums.Keep) -> ShapeList[Shape] raise = _
  /// The pieces on each side of `tool` (build123d's `keep=Keep.BOTH`).
  fn split_both(Self, SplitTool) -> (ShapeList[Shape], ShapeList[Shape]) raise = _
  /// Every piece of a split by several tools at once (`keep=Keep.ALL`).
  fn split_all(Self, Array[SplitTool]) -> ShapeList[Shape] raise = _
  /// The faces a line along `axis` passes through, nearest its position
  /// first.
  fn faces_intersected_by_axis(Self, @geometry.Axis, tol? : Double) -> ShapeList[
    Face,
  ] raise = _
  /// A copy transformed by a rotation, translation, mirror or uniform
  /// scale, keeping the geometry types.
  fn transform_shape(Self, @geometry.Matrix) -> Self raise = _
  /// A copy transformed by any affine matrix (stretches and shears turn
  /// curves and surfaces into B-splines).
  fn transform_geometry(Self, @geometry.Matrix) -> Self raise = _
  /// A copy rotated by the angles (degrees, about x, y then z) and moved.
  fn transformed(Self, rotate? : @geometry.Vector, offset? : @geometry.Vector) -> Self raise = _
  /// Is every edge shared by exactly two consistently oriented faces?
  fn is_manifold(Self) -> Bool = _
  /// A copy sharing the geometry (Python's `copy.copy`).
  fn copy(Self) -> Self raise = _
  /// A copy of the geometry (Python's `copy.deepcopy`).
  fn deep_copy(Self) -> Self raise = _
  /// The vertices and edges of a BRepAlgoAPI_Section with `other`
  /// (build123d `_ocp_section`).
  fn ocp_section(Self, &AnyShape) -> (ShapeList[Vertex], ShapeList[Edge]) raise = _
}

///|
pub impl ShapeOps for Vertex

///|
pub impl ShapeOps for Edge

///|
pub impl ShapeOps for Wire

///|
pub impl ShapeOps for Face

///|
pub impl ShapeOps for Shell

///|
pub impl ShapeOps for Solid

///|
pub impl ShapeOps for Compound

///|
pub impl ShapeOps for Shape

///|
pub extend Vertex with ShapeOps::{
  intersect,
  intersect_geometry,
  common,
  touch,
  split,
  split_both,
  split_all,
  faces_intersected_by_axis,
  transform_shape,
  transform_geometry,
  transformed,
  is_manifold,
  copy,
  deep_copy,
  ocp_section,
}

///|
pub extend Edge with ShapeOps::{
  intersect_geometry,
  common,
  touch,
  split,
  split_both,
  split_all,
  faces_intersected_by_axis,
  transform_shape,
  transform_geometry,
  transformed,
  is_manifold,
  copy,
  deep_copy,
  ocp_section,
}

///|
pub extend Wire with ShapeOps::{
  intersect_geometry,
  common,
  touch,
  split,
  split_both,
  split_all,
  faces_intersected_by_axis,
  transform_shape,
  transform_geometry,
  transformed,
  is_manifold,
  copy,
  deep_copy,
  ocp_section,
}

///|
pub extend Face with ShapeOps::{
  intersect,
  intersect_geometry,
  common,
  split,
  split_both,
  split_all,
  faces_intersected_by_axis,
  transform_shape,
  transform_geometry,
  transformed,
  is_manifold,
  copy,
  deep_copy,
  ocp_section,
}

///|
pub extend Shell with ShapeOps::{
  intersect,
  intersect_geometry,
  common,
  split,
  split_both,
  split_all,
  faces_intersected_by_axis,
  transform_shape,
  transform_geometry,
  transformed,
  is_manifold,
  copy,
  deep_copy,
  ocp_section,
}

///|
pub extend Solid with ShapeOps::{
  intersect,
  intersect_geometry,
  common,
  touch,
  split,
  split_both,
  split_all,
  faces_intersected_by_axis,
  transform_shape,
  transform_geometry,
  transformed,
  is_manifold,
  copy,
  deep_copy,
  ocp_section,
}

///|
pub extend Compound with ShapeOps::{
  intersect,
  intersect_geometry,
  common,
  touch,
  split,
  split_both,
  split_all,
  faces_intersected_by_axis,
  transform_shape,
  transform_geometry,
  transformed,
  is_manifold,
  copy,
  deep_copy,
  ocp_section,
}

///|
pub extend Shape with ShapeOps::{
  intersect,
  intersect_geometry,
  common,
  touch,
  split,
  split_both,
  split_all,
  faces_intersected_by_axis,
  transform_shape,
  transform_geometry,
  transformed,
  is_manifold,
  copy,
  deep_copy,
  ocp_section,
}

// ---------------------------------------------------------------------------
// Helpers

///|
fn any_shape(s : &AnyShape) -> Shape {
  Shape::of_data(s.class_type(), s.shape_data())
}

///|
fn as_any(s : Shape) -> &AnyShape {
  s
}

///|
/// build123d's `ShapeList(dict.fromkeys(...))`: without repeats, in order.
fn dedup(items : Array[Shape]) -> Array[Shape] {
  let out : Array[Shape] = []
  for s in items {
    if !out.iter().any(o => o == s) {
      out.push(s)
    }
  }
  out
}

///|
/// The shape of a kernel result, carrying `base`'s label and colour.
fn cast_from(base : ShapeData, raw : RawShape) -> Shape {
  let s = Shape::cast_raw(raw)
  copy_attributes(base, s.shape_data())
  s
}

///|
/// build123d's `_bool_op_list` for Common (op 2) and Section (op 3): the
/// top-level shapes of the cleaned result.
fn bool_op_list(
  base : Shape,
  args : Array[Shape],
  tools : Array[Shape],
  op : Int32,
) -> Array[Shape] raise {
  let arg = args.filter(a => !a.is_empty()).map(a => a.shape_data().raw)
  let tool = tools.filter(t => !t.is_empty()).map(t => t.shape_data().raw)
  if op == 2 && (arg.is_empty() || tool.is_empty()) {
    return []
  }
  let mut history = None
  let raw = if op == 2 {
    let r = check(
      raw_boolean_recorded(
        2,
        FixedArray::from_array(arg),
        FixedArray::from_array(tool),
        0.0,
        false,
      ),
    )
    history = taken_history(arg, tool)
    r
  } else {
    check(
      raw_section_op(FixedArray::from_array(arg), FixedArray::from_array(tool)),
    )
  }
  let mut result = raw
  let cleaned = raw_clean_recorded(result)
  if !raw_is_null(cleaned) {
    result = cleaned
    if history is Some(h) {
      ignore(h.merge(taken_history([], [])))
    }
  }
  if raw_shape_type(result) == 0 {
    result = unwrap_compound(result, true)
  }
  if raw_is_empty(result) {
    return []
  }
  let data = base.shape_data()
  let pieces = if raw_shape_type(result) == 0 {
    top_level_raw(result).map(r => cast_from(data, r))
  } else {
    [cast_from(data, result)]
  }
  // the same operation made them all
  for piece in pieces {
    piece.shape_data().made_by(history)
  }
  pieces
}

///|
/// build123d's `ShapeList.expand`: compounds dissolved into their children,
/// shells into faces and wires into edges.
fn expand(items : Array[Shape]) -> Array[Shape] raise {
  let out = []
  for s in items {
    let raw = s.shape_data().raw
    match raw_type(raw) {
      Compound => out.append(expand(raw_children(raw).map(Shape::cast_raw)))
      Shell => out.append(s.faces().to_array().map(f => Shape::Face(f)))
      Wire => out.append(s.edges().to_array().map(e => Shape::Edge(e)))
      _ => if !s.is_empty() { out.push(s) }
    }
  }
  out
}

///|
/// An operand of build123d's `_intersect`: a shape or a geometric object.
priv enum Operand {
  Of(Shape)
  Geo(@geometry.GeomObj)
}

///|
/// The line of an axis trimmed around `self` (build123d converts an Axis
/// to an infinite Edge and trims it with `trim_infinite`).
fn axis_edge(self : Shape, axis : @geometry.Axis) -> Shape raise {
  let bbox = self.bounding_box(optimal=false)
  let half = bbox.diagonal() + (axis.position - bbox.center()).length()
  let d = axis.direction.multiply(half)
  Shape::Edge(Edge::make_line(axis.position - d, axis.position + d))
}

///|
fn plane_face(plane : @geometry.Plane) -> Shape raise {
  Shape::cast_raw(check(raw_infinite_face(ax2_of(plane))))
}

///|
/// build123d's `Shape.as_shape` for an operand of `self`'s `_intersect`.
fn operand_shape(self : Shape, other : Operand) -> Shape raise {
  match other {
    Of(s) => s
    Geo(Vec(p)) => Shape::Vertex(Vertex::at(p))
    Geo(Loc(l)) => Shape::Vertex(Vertex::at(l.position()))
    Geo(Ax(a)) => axis_edge(self, a)
    Geo(Pln(p)) => plane_face(p)
  }
}

///|
fn is_vertex(s : Shape) -> Bool {
  s is Vertex(_)
}

///|
fn is_1d(s : Shape) -> Bool {
  s is (Edge(_) | Wire(_))
}

///|
fn is_2d(s : Shape) -> Bool {
  s is (Face(_) | Shell(_))
}

///|
/// One step of build123d's `intersect`: the `_intersect` of each class.
fn intersect_one(
  self : Shape,
  other : Operand,
  tol : Double,
  touched : Bool,
) -> Array[Shape] raise {
  match self {
    Vertex(_) => intersect_0d(self, other, tol, touched)
    Edge(_) | Wire(_) => intersect_curves_3d(self, other, tol, touched)
    Face(_) | Shell(_) => intersect_2d(self, other, tol, touched)
    Solid(_) => intersect_3d(self, other, tol, touched)
    Compound(_) => intersect_compound(self, other, tol, touched)
  }
}

///|
/// Vertex._intersect: the vertex, where it lies on the other shape.
fn intersect_0d(
  self : Shape,
  other : Operand,
  tol : Double,
  touched : Bool,
) -> Array[Shape] raise {
  let center = self.center()
  let other = match other {
    Geo(Ax(a)) =>
      return if a.intersect(Vec(center)) is Some(_) { [self] } else { [] }
    Geo(Pln(p)) =>
      return if p.contains(center, tolerance=tol) { [self] } else { [] }
    _ => operand_shape(self, other)
  }
  if is_vertex(other) {
    return if self.distance_to(other) <= tol { [self] } else { [] }
  }
  intersect_one(other, Of(self), tol, touched)
}

///|
/// Mixin1D._intersect: overlaps and crossing points.
fn intersect_curves_3d(
  self : Shape,
  other : Operand,
  tol : Double,
  touched : Bool,
) -> Array[Shape] raise {
  let results = []
  match other {
    Geo(Pln(p)) => {
      results.append(expand(bool_op_list(self, [self], [plane_face(p)], 3)))
      return results
    }
    _ => ()
  }
  let other = operand_shape(self, other)
  if is_1d(other) {
    results.append(expand(bool_op_list(self, [self], [other], 2)))
    for s in bool_op_list(self, [self], [other], 3) {
      if s is Vertex(_) && !s.is_empty() {
        results.push(s)
      }
    }
  } else if is_vertex(other) {
    if other.distance_to(self) <= tol {
      results.push(other)
    }
  } else {
    results.append(intersect_one(other, Of(self), tol, touched))
  }
  results
}

///|
/// Mixin2D._intersect: overlapping faces, crossing edges, piercing points.
fn intersect_2d(
  self : Shape,
  other : Operand,
  tol : Double,
  touched : Bool,
) -> Array[Shape] raise {
  let other = operand_shape(self, other)
  let results = []
  if is_2d(other) {
    let common_faces = expand(bool_op_list(self, [self], [other], 2))
    results.append(common_faces)
    let section_edges = expand(
      bool_op_list(self, [self], [other], 3).filter(s => s is Edge(_)),
    )
    if common_faces.is_empty() {
      results.append(section_edges)
    } else {
      // drop the section edges that bound the overlap
      let common_edges = []
      for f in common_faces {
        common_edges.append(f.edges().to_array())
      }
      let boxes = common_edges.map(e => e.bounding_box(optimal=false))
      for edge in section_edges {
        let edge_box = edge.bounding_box(optimal=false)
        let mut is_common = false
        for i, ce in common_edges {
          if edge_box.intersects(boxes[i], tolerance=tol) &&
            edge.distance_to(ce) <= tol {
            is_common = true
            break
          }
        }
        if !is_common {
          results.push(edge)
        }
      }
    }
  } else if is_1d(other) {
    results.append(bool_op_list(self, [self], [other], 3))
  } else if is_vertex(other) {
    if other.distance_to(self) <= tol {
      results.push(other)
    }
  } else {
    results.append(intersect_one(other, Of(self), tol, touched))
  }
  if touched && is_2d(other) {
    let found_faces = results.filter(r => r is Face(_))
    let found_edges = results.filter(r => r is Edge(_))
    results.append(
      touch_faces(self, other, tol, Some((found_faces, found_edges))),
    )
  }
  results
}

///|
/// Mixin3D._intersect: the parts of other shapes in or on a solid.
fn intersect_3d(
  self : Shape,
  other : Operand,
  tol : Double,
  touched : Bool,
) -> Array[Shape] raise {
  let other = operand_shape(self, other)
  let mut results = []
  match other {
    Solid(_) | Face(_) | Shell(_) | Edge(_) | Wire(_) =>
      results.append(expand(bool_op_list(self, [self], [other], 2)))
    Vertex(v) =>
      if raw_is_inside(raw_of(self), xyz([v.to_vector()]), tol) {
        results.push(other)
      }
    Compound(_) => results.append(intersect_one(other, Of(self), tol, false))
  }
  if touched && self is Solid(_) {
    results.append(touch_3d(self, other, tol, None))
    results = filter_redundant_touches(dedup(results), tol)
  }
  results
}

///|
/// Mixin3D._intersect's filter: vertices and edges lying on the
/// higher-dimensional results go.
fn filter_redundant_touches(
  items : Array[Shape],
  tol : Double,
) -> Array[Shape] raise {
  let edges = items.filter(r => r is Edge(_))
  let faces = items.filter(r => r is Face(_))
  let solid_faces = []
  for s in items {
    if s is Solid(_) {
      solid_faces.append(s.faces().to_array().map(f => Shape::Face(f)))
    }
  }
  let out = []
  for r in items {
    let redundant = match r {
      Vertex(_) =>
        edges.iter().any(e => (e.distance_to(r) catch { _ => 1.0e100 }) <= tol) ||
        faces.iter().any(f => (f.distance_to(r) catch { _ => 1.0e100 }) <= tol) ||
        solid_faces
        .iter()
        .any(f => (f.distance_to(r) catch { _ => 1.0e100 }) <= tol)
      Edge(_) => {
        let c = r.center()
        faces
        .iter()
        .any(f => (f.distance_to_point(c) catch { _ => 1.0e100 }) <= tol)
      }
      _ => false
    }
    if !redundant {
      out.push(r)
    }
  }
  out
}

///|
/// Compound._intersect: distributed over the children of both sides.
fn intersect_compound(
  self : Shape,
  other : Operand,
  tol : Double,
  touched : Bool,
) -> Array[Shape] raise {
  let self_elements = raw_children(raw_of(self)).map(Shape::cast_raw)
  if self_elements.is_empty() {
    return []
  }
  let other_elements = match other {
    Of(Compound(c)) => raw_children(c.data.raw).map(r => Of(Shape::cast_raw(r)))
    _ => [other]
  }
  let results = []
  for se in self_elements {
    for oe in other_elements {
      results.append(intersect_one(se, oe, tol, touched))
    }
  }
  dedup(results)
}

///|
/// build123d's `Shape.intersect`: chained over the operands.
fn intersect_chain(
  self : Shape,
  operands : Array[Operand],
  tol : Double,
  touched : Bool,
) -> ShapeList[Shape] raise {
  if operands.is_empty() || self.is_empty() {
    return ShapeList::new([])
  }
  for o in operands {
    if o is Of(s) && s.is_empty() {
      return ShapeList::new([])
    }
  }
  let mut common_set = [self]
  for other in operands {
    let next_set = []
    for obj in common_set {
      next_set.append(expand(intersect_one(obj, other, tol, touched)))
    }
    if next_set.is_empty() {
      return ShapeList::new([])
    }
    common_set = dedup(next_set)
  }
  ShapeList::new(common_set)
}

// ---------------------------------------------------------------------------
// Touch

///|
fn distance_or_far(a : Shape, b : Shape) -> Double {
  a.distance_to(b) catch {
    _ => 1.0e100
  }
}

///|
fn on_any(v : Shape, shapes : Array[Shape], tol : Double) -> Bool {
  shapes.iter().any(s => distance_or_far(v, s) <= tol)
}

///|
fn same_point(a : Shape, b : Shape) -> Bool {
  match (a, b) {
    (Vertex(x), Vertex(y)) => x.to_vector() == y.to_vector()
    _ => false
  }
}

///|
/// The solutions of BRepExtrema_DistShapeShape: the distance and the pairs
/// of closest points (distance -1 if it failed).
fn extrema(
  a : Shape,
  b : Shape,
  deflection : Double,
) -> (Double, Array[(@geometry.Vector, @geometry.Vector)]) raise {
  let buf = take_buffer(
    raw_extrema(a.shape_data().raw, b.shape_data().raw, deflection),
  )
  let n = buf[1].to_int()
  let pairs = Array::makei(n, i => {
    let p = 2 + 6 * i
    (
      @geometry.Vector::new(buf[p], buf[p + 1], buf[p + 2]),
      @geometry.Vector::new(buf[p + 3], buf[p + 4], buf[p + 5]),
    )
  })
  (buf[0], pairs)
}

///|
fn vertices_of(s : Shape) -> Array[Shape] raise {
  s.vertices().to_array().map(v => Shape::Vertex(v))
}

///|
fn shape_edges(s : Shape) -> Array[Shape] raise {
  s.edges().to_array().map(e => Shape::Edge(e))
}

///|
fn faces_of(s : Shape) -> Array[Shape] raise {
  s.faces().to_array().map(f => Shape::Face(f))
}

///|
/// Mixin2D.touch: corner and point contacts between faces or shells, not
/// on the faces and edges they share (`found`, else worked out here).
fn touch_faces(
  self : Shape,
  other : Shape,
  tol : Double,
  found : (Array[Shape], Array[Shape])?,
) -> Array[Shape] raise {
  if !is_2d(other) {
    return touch_any(other, self, tol)
  }
  let (found_faces, found_edges) = match found {
    Some(f) => f
    None => {
      let found = intersect_one(self, Of(other), tol, false)
      (found.filter(r => r is Face(_)), found.filter(r => r is Edge(_)))
    }
  }
  let results = []
  let found_vertices = []
  let (value, pairs) = extrema(self, other, tol * 1.0e-3)
  if value >= 0.0 && value <= tol {
    let self_edges = shape_edges(self)
    let other_edges = shape_edges(other)
    let self_vertices = vertices_of(self)
    let other_vertices = vertices_of(other)
    for pair in pairs {
      let (p1, p2) = pair
      if (p1 - p2).length() > tol {
        continue
      }
      let v = Shape::Vertex(Vertex::at(p1))
      if found_vertices.iter().any(o => same_point(v, o)) {
        continue
      }
      if on_any(v, self_edges, tol) &&
        on_any(v, other_edges, tol) &&
        !self_vertices.iter().any(o => same_point(v, o)) &&
        !other_vertices.iter().any(o => same_point(v, o)) {
        continue
      }
      if !on_any(v, found_faces, tol) && !on_any(v, found_edges, tol) {
        results.push(v)
        found_vertices.push(v)
      }
    }
  }
  results
}

///|
/// The point and normal at normalised (u, v) of a face.
fn face_point_normal(
  face : Shape,
  u : Double,
  v : Double,
) -> (@geometry.Vector, @geometry.Vector) {
  let out = FixedArray::make(6, 0.0)
  raw_face_point_normal(face.shape_data().raw, u, v, out)
  (
    @geometry.Vector::new(out[0], out[1], out[2]),
    @geometry.Vector::new(out[3], out[4], out[5]),
  )
}

///|
/// Solid.touch's test of two faces for the same geometry, on a 4 x 4 grid.
fn faces_equal(f1 : Shape, f2 : Shape, tol : Double) -> Bool raise {
  let bb1 = f1.bounding_box(optimal=false)
  let bb2 = f2.bounding_box(optimal=false)
  if !bb1.intersects(bb2, tolerance=tol) {
    return false
  }
  let grid = 4
  for i in 0..<grid {
    let u = i.to_double() / (grid - 1).to_double()
    for j in 0..<grid {
      let v = j.to_double() / (grid - 1).to_double()
      let (pos1, norm1) = face_point_normal(f1, u, v)
      let (pos2, norm2) = face_point_normal(f2, u, v)
      if (pos1 - pos2).length() > tol || norm1.dot(norm2).abs() < 0.99 {
        return false
      }
    }
  }
  true
}

///|
fn is_duplicate(s : Shape, existing : Array[Shape], tol : Double) -> Bool raise {
  match s {
    Vertex(_) => existing.iter().any(o => same_point(s, o))
    Edge(e) =>
      existing
      .iter()
      .any(o => {
        match o {
          Edge(oe) => raw_edge_geom_equal(e.data.raw, oe.data.raw, tol)
          _ => false
        }
      })
    Face(_) => {
      for o in existing {
        if o is Face(_) && faces_equal(s, o, tol) {
          return true
        }
      }
      false
    }
    _ => false
  }
}

///|
fn edge_on_face(base : Shape, e : Shape, f : Shape) -> Bool raise {
  !bool_op_list(base, [e], [f], 2).is_empty()
}

///|
fn edge_on_faces(base : Shape, e : Shape, faces : Array[Shape]) -> Bool raise {
  for f in faces {
    if edge_on_face(base, e, f) {
      return true
    }
  }
  false
}

///|
/// Solid.touch: the faces, edges and vertices where a solid's boundary
/// meets another shape without the interiors overlapping.
fn touch_3d(
  self : Shape,
  other : Shape,
  tol : Double,
  found_solids : Array[Shape]?,
) -> Array[Shape] raise {
  let results = []
  match other {
    Solid(_) | Face(_) | Shell(_) => {
      let intersect_faces = []
      if other is Solid(_) {
        let solids = match found_solids {
          Some(s) => s
          None => intersect_one(self, Of(other), tol, false)
        }
        for s in solids {
          intersect_faces.append(faces_of(s))
        }
      }
      let self_faces = faces_of(self).map(f => {
        (f, f.bounding_box(optimal=false))
      })
      let other_faces = faces_of(other).map(f => {
        (f, f.bounding_box(optimal=false))
      })
      let raw_results = []
      for sp in self_faces {
        let (sf, sf_bb) = sp
        for op in other_faces {
          let (of, of_bb) = op
          if !sf_bb.intersects(of_bb, tolerance=tol) {
            continue
          }
          for r in touch_faces(sf, of, tol, None) {
            if !is_duplicate(r, raw_results, tol) &&
              !on_any(r, intersect_faces, tol) {
              raw_results.push(r)
            }
          }
          for r in intersect_chain(sf, [Of(of)], tol, false) {
            if !is_duplicate(r, raw_results, tol) &&
              !edge_on_faces(self, r, intersect_faces) {
              raw_results.push(r)
            }
          }
        }
      }
      let all_faces = raw_results.filter(r => r is Face(_))
      let all_edges = raw_results.filter(r => r is Edge(_))
      for r in raw_results {
        let maximal = match r {
          Face(_) => true
          Edge(_) => !edge_on_faces(self, r, all_faces)
          Vertex(_) => !on_any(r, all_faces, tol) && !on_any(r, all_edges, tol)
          _ => false
        }
        if maximal {
          results.push(r)
        }
      }
    }
    Edge(_) | Wire(_) => {
      let self_faces = faces_of(self).map(f => {
        (f, f.bounding_box(optimal=false))
      })
      let other_bb = other.bounding_box(optimal=false)
      for ov in vertices_of(other) {
        for sp in self_faces {
          if distance_or_far(ov, sp.0) <= tol {
            results.push(ov)
            break
          }
        }
      }
      for sp in self_faces {
        let (sf, sf_bb) = sp
        if !sf_bb.intersects(other_bb, tolerance=tol) {
          continue
        }
        let (value, pairs) = extrema(sf, other, 0.0)
        if value < 0.0 || value > tol {
          continue
        }
        for pair in pairs {
          let (p1, p2) = pair
          if (p1 - p2).length() > tol {
            continue
          }
          let v = Shape::Vertex(Vertex::at(p1))
          if !is_duplicate(v, results, tol) {
            results.push(v)
          }
        }
      }
    }
    Vertex(_) =>
      for sf in faces_of(self) {
        if distance_or_far(other, sf) <= tol {
          results.push(other)
          break
        }
      }
    Compound(_) => results.append(touch_any(other, self, tol))
  }
  dedup(results)
}

///|
/// `touch` of each class: Face/Shell, Solid and Compound find contacts,
/// the others none.
fn touch_any(self : Shape, other : Shape, tol : Double) -> Array[Shape] raise {
  match self {
    Face(_) | Shell(_) => touch_faces(self, other, tol, None)
    Solid(_) => touch_3d(self, other, tol, None)
    Compound(c) => {
      let results = []
      for child in raw_children(c.data.raw) {
        results.append(touch_any(Shape::cast_raw(child), other, tol))
      }
      dedup(results)
    }
    _ => []
  }
}

// ---------------------------------------------------------------------------
// Split

///|
/// build123d's Shape.split: the pieces of every tool at once (`All`), or
/// those above and below the one tool.
fn[S : ShapeLike] split_pieces(
  self : S,
  tools : Array[SplitTool],
  keep : @enums.Keep,
) -> (Array[Shape], Array[Shape]) raise {
  if AnyShape::class_type(self) == Vertex {
    raise value_error("Vertices cannot be split.")
  }
  if tools.is_empty() {
    raise value_error("Can't split without a tool")
  }
  for t in tools {
    match t {
      ByFace(f) if f.is_empty() =>
        raise value_error("Can't split with an empty tool")
      ByShell(s) if s.is_empty() =>
        raise value_error("Can't split with an empty tool")
      _ => ()
    }
  }
  if self.is_empty() {
    return ([], [])
  }
  match keep {
    Inside => raise value_error("Keep.INSIDE is invalid")
    Outside => raise value_error("Keep.OUTSIDE is invalid")
    _ => ()
  }
  if tools.length() > 1 && keep != All {
    raise value_error(
      "Several tools leave the pieces with no top or bottom; use keep=Keep.ALL",
    )
  }
  // a lone plane is an unbounded face; with several tools each plane is a
  // face spanning this shape
  let planes = []
  let shapes = []
  let mut plane_count = 0
  for t in tools {
    match t {
      ByPlane(p) => {
        plane_count += 1
        let ax2 = ax2_of(p)
        planes.append(Array::makei(ax2.length(), i => ax2[i]))
        if tools.length() == 1 {
          planes.append([0.0, 0.0, 0.0, 0.0, 0.0])
        } else {
          let bbox = self.bounding_box()
          let half_span = bbox.diagonal() + 1.0
          let c = p.to_local_coords(bbox.center())
          planes.append([
            1.0,
            c.x - half_span,
            c.x + half_span,
            c.y - half_span,
            c.y + half_span,
          ])
        }
      }
      ByFace(f) => shapes.push(f.data.raw)
      ByShell(s) => shapes.push(s.data.raw)
    }
  }
  let raw = check(
    raw_split(
      raw_of(self),
      FixedArray::from_array(shapes),
      FixedArray::from_array(planes),
      plane_count,
      keep == All,
    ),
  )
  let data = data_of(self)
  // ShapeHistory.from_boolean of the splitter, before=[self], brought=the
  // tools (the faces the shim makes for planes are not among them)
  let history = taken_history([raw_of(self)], shapes)
  let pieces = (r : RawShape) => {
    raw_children(r).map(p => {
      let piece = cast_from(data, p)
      piece.shape_data().made_by(history)
      piece
    })
  }
  if keep == All {
    (pieces(raw), [])
  } else {
    let sides = raw_children(raw)
    (pieces(sides[0]), pieces(sides[1]))
  }
}

// ---------------------------------------------------------------------------
// The ShapeOps defaults

///|
impl ShapeOps with fn intersect(
  self,
  others,
  tolerance~ = 1.0e-6,
  include_touched~ = false,
) {
  intersect_chain(
    self.as_shape(),
    others.map(o => Of(any_shape(o))),
    tolerance,
    include_touched,
  )
}

///|
impl ShapeOps with fn intersect_geometry(
  self,
  others,
  tolerance~ = 1.0e-6,
  include_touched~ = false,
) {
  intersect_chain(
    self.as_shape(),
    others.map(o => Geo(o)),
    tolerance,
    include_touched,
  )
}

///|
/// build123d's `__and__` (and Compound's, which keeps a Compound).
impl ShapeOps with fn common(self, others) {
  let types = [AnyShape::class_type(self)]
  for o in others {
    if any_is_empty(o) {
      types.push(o.class_type())
    }
  }
  for r in operands(others) {
    types.push(raw_type(r))
  }
  let wrap_compound = (s : Shape) => {
    if AnyShape::class_type(self) == Compound && !(s is Compound(_)) {
      let c = make_composite(if s.is_empty() { [] } else { [s] }, None)
      copy_attributes(data_of(self), c.shape_data())
      c
    } else {
      s
    }
  }
  if self.is_empty() || others.iter().any(o => any_is_empty(o)) {
    return wrap_compound(zero_of(types))
  }
  let found = self.intersect(others)
  if found.is_empty() {
    return wrap_compound(zero_of(types))
  }
  let new_shape = if found.length() == 1 {
    found[0]
  } else {
    make_composite(found.to_array(), None)
  }
  let new_shape = new_shape.clean()
  copy_attributes(data_of(self), new_shape.shape_data())
  wrap_compound(new_shape)
}

///|
impl ShapeOps with fn touch(self, other, tolerance~ = 1.0e-6) {
  if self.is_empty() || any_is_empty(other) {
    return ShapeList::new([])
  }
  ShapeList::new(touch_any(self.as_shape(), any_shape(other), tolerance))
}

///|
impl ShapeOps with fn split(self, tool, keep~ = Top) {
  if keep == Both {
    raise value_error("Keep.BOTH gives two sides: use split_both")
  }
  let (first, second) = split_pieces(self, [tool], keep)
  ShapeList::new(if keep == Bottom { second } else { first })
}

///|
impl ShapeOps with fn split_both(self, tool) {
  let (top, bottom) = split_pieces(self, [tool], Both)
  (ShapeList::new(top), ShapeList::new(bottom))
}

///|
impl ShapeOps with fn split_all(self, tools) {
  ShapeList::new(split_pieces(self, tools, All).0)
}

///|
/// The hits of a line along `axis`: faces, points, normals and distances.
fn line_hits(
  raw : RawShape,
  axis : @geometry.Axis,
  tol : Double,
) -> Array[(Face, @geometry.Vector, @geometry.Vector, Double, Double)] raise {
  let faces = raw_children(check(raw_line_hits(raw, axis_parts(axis), tol)))
  let buf = take_buffer(8 * faces.length())
  Array::makei(faces.length(), i => {
    let p = 8 * i
    (
      { data: ShapeData::new(faces[i]), },
      @geometry.Vector::new(buf[p], buf[p + 1], buf[p + 2]),
      @geometry.Vector::new(buf[p + 3], buf[p + 4], buf[p + 5]),
      buf[p + 6],
      buf[p + 7],
    )
  })
}

///|
impl ShapeOps with fn faces_intersected_by_axis(self, axis, tol~ = 1.0e-4) {
  if self.is_empty() {
    return ShapeList::new([])
  }
  let hits = line_hits(raw_of(self), axis, tol)
  let order = Array::makei(hits.length(), i => i)
  order.sort_by((a, b) => {
    let c = hits[a].4.compare(hits[b].4)
    if c != 0 {
      c
    } else {
      a.compare(b)
    }
  })
  ShapeList::new(order.map(i => hits[i].0))
}

///|
fn matrix_values(m : @geometry.Matrix) -> FixedArray[Double] {
  let out = FixedArray::make(12, 0.0)
  for r, row in m.to_rows() {
    if r < 3 {
      for c in 0..<4 {
        out[4 * r + c] = row[c]
      }
    }
  }
  out
}

///|
impl ShapeOps with fn transform_shape(self, t_matrix) {
  if self.is_empty() {
    return self
  }
  if AnyShape::class_type(self) == Vertex {
    // Vertex.transform_shape: the point transformed
    let p = Vertex::at(
      t_matrix.multiply_vector(Shape::cast_raw(raw_of(self)).center()),
    )
    return placed(self, p.data.raw)
  }
  placed(
    self,
    check(raw_transform_matrix(raw_of(self), matrix_values(t_matrix), false)),
  )
}

///|
impl ShapeOps with fn transform_geometry(self, t_matrix) {
  if self.is_empty() {
    return self
  }
  placed(
    self,
    check(raw_transform_matrix(raw_of(self), matrix_values(t_matrix), true)),
  )
}

///|
impl ShapeOps with fn transformed(self, rotate?, offset?) {
  let r = rotate.unwrap_or(@geometry.Vector::zero())
  let o = offset.unwrap_or(@geometry.Vector::zero())
  if self.is_empty() {
    return self
  }
  let loc = @geometry.Location::pos(x=o.x, y=o.y, z=o.z)
    .mul(@geometry.Location::rotation_about(@geometry.Axis::x(), r.x))
    .mul(@geometry.Location::rotation_about(@geometry.Axis::y(), r.y))
    .mul(@geometry.Location::rotation_about(@geometry.Axis::z(), r.z))
  apply_transform(self, raw_transform(raw_of(self), loc_parts(loc), true))
}

///|
impl ShapeOps with fn is_manifold(self) {
  !self.is_empty() && raw_is_manifold(raw_of(self))
}

///|
impl ShapeOps with fn copy(self) {
  if self.is_empty() {
    return placed(self, empty_compound_raw())
  }
  placed(self, raw_of(self))
}

///|
impl ShapeOps with fn deep_copy(self) {
  if self.is_empty() {
    return placed(self, empty_compound_raw())
  }
  placed(self, check(raw_copy(raw_of(self))))
}

///|
impl ShapeOps with fn ocp_section(self, other) {
  if self.is_empty() || any_is_empty(other) {
    return (ShapeList::new([]), ShapeList::new([]))
  }
  let raw = check(raw_ocp_section(raw_of(self), any_raw(other)))
  let vertices : ShapeList[Vertex] = shape_list_of(Shape::cast_raw(raw), Vertex)
  let edges : ShapeList[Edge] = shape_list_of(Shape::cast_raw(raw), Edge)
  let unique : Array[Vertex] = []
  for v in vertices {
    if !unique.iter().any(u => u.is_same(v)) {
      unique.push(v)
    }
  }
  (ShapeList::new(unique), edges)
}

// ---------------------------------------------------------------------------
// Mixin3D (methods of Solid and Compound)

///|
fn[S : ShapeLike] is_inside_of(
  self : S,
  point : @geometry.Vector,
  tolerance : Double,
) -> Bool {
  if self.is_empty() {
    return false
  }
  raw_is_inside(raw_of(self), xyz([point]), tolerance)
}

///|
/// Is the point inside the solid, or on its surface, within `tolerance`?
pub fn Solid::is_inside(
  self : Solid,
  point : @geometry.Vector,
  tolerance~ : Double = 1.0e-6,
) -> Bool {
  is_inside_of(self, point, tolerance)
}

///|
/// Is the point inside the compound's solids, or on their surface?
pub fn Compound::is_inside(
  self : Compound,
  point : @geometry.Vector,
  tolerance~ : Double = 1.0e-6,
) -> Bool {
  is_inside_of(self, point, tolerance)
}

///|
fn kind_code(kind : @enums.Kind) -> Int32 {
  match kind {
    Arc => 0
    Intersection => 1
    Tangent => 2
  }
}

///|
fn faces_raw(faces : Array[Face]) -> FixedArray[RawShape] {
  FixedArray::from_array(faces.map(f => f.data.raw))
}

///|
fn[S : ShapeLike] offset_3d_raw(
  self : S,
  openings : Array[Face],
  thickness : Double,
  tolerance : Double,
  kind : @enums.Kind,
) -> RawShape raise {
  if kind == Tangent {
    raise value_error("Kind.TANGENT not supported")
  }
  needs_geometry(self, "offset")
  let raw = raw_offset_3d(
    raw_of(self),
    faces_raw(openings),
    thickness,
    tolerance,
    kind_code(kind),
  )
  check(raw)
}

///|
/// The solid offset by `thickness` (outwards when positive), with the
/// `openings` faces removed (build123d `offset_3d`).
pub fn Solid::offset_3d(
  self : Solid,
  openings : Array[Face],
  thickness : Double,
  tolerance~ : Double = 0.0001,
  kind~ : @enums.Kind = Arc,
) -> Solid raise {
  placed(self, offset_3d_raw(self, openings, thickness, tolerance, kind))
}

///|
/// Compound version of `Solid::offset_3d`.
pub fn Compound::offset_3d(
  self : Compound,
  openings : Array[Face],
  thickness : Double,
  tolerance~ : Double = 0.0001,
  kind~ : @enums.Kind = Arc,
) -> Shape raise {
  cast_from(
    self.data,
    offset_3d_raw(self, openings, thickness, tolerance, kind),
  )
}

///|
fn[S : ShapeLike] hollow_raw(
  self : S,
  faces : Array[Face],
  thickness : Double,
  tolerance : Double,
  kind : @enums.Kind,
) -> RawShape raise {
  if kind == Tangent {
    raise value_error("Kind.TANGENT not supported")
  }
  needs_geometry(self, "hollow")
  let raw = check(
    raw_hollow(
      raw_of(self),
      faces_raw(faces),
      thickness,
      tolerance,
      kind_code(kind),
    ),
  )
  if faces.is_empty() {
    // the orientations of the two shells need fixing
    let fixed = Shape::cast_raw(raw).fix()
    fixed.shape_data().raw
  } else {
    raw
  }
}

///|
/// The solid as a shell `thickness` thick (outwards when positive, inwards
/// when negative) with the `faces` removed; with no faces a closed hollow
/// solid (build123d `hollow`).
pub fn Solid::hollow(
  self : Solid,
  faces : Array[Face],
  thickness : Double,
  tolerance~ : Double = 0.0001,
  kind~ : @enums.Kind = Arc,
) -> Solid raise {
  placed(self, hollow_raw(self, faces, thickness, tolerance, kind))
}

///|
/// Compound version of `Solid::hollow`.
pub fn Compound::hollow(
  self : Compound,
  faces : Array[Face],
  thickness : Double,
  tolerance~ : Double = 0.0001,
  kind~ : @enums.Kind = Arc,
) -> Shape raise {
  cast_from(self.data, hollow_raw(self, faces, thickness, tolerance, kind))
}

///|
/// The faces of `dprism`'s bounds: faces as they are, wires made into a
/// face with holes (build123d's sort_wires_by_build_order).
fn bound_faces(bounds : Array[&AnyShape]) -> Array[Face] raise {
  if bounds.is_empty() {
    raise value_error("dprism needs at least one profile")
  }
  if bounds[0].class_type() == Wire {
    let wires : Array[Wire] = bounds.map(b => { data: b.shape_data(), })
    [Face::new(wires[0], inner_wires=wires[1:].to_owned())]
  } else {
    bounds.map(b => { data: b.shape_data(), })
  }
}

///|
fn[S : ShapeLike] dprism_raw(
  self : S,
  basis : Face?,
  bounds : Array[&AnyShape],
  depth : Double?,
  taper : Double,
  up_to_face : Face?,
  thru_all : Bool,
  additive : Bool,
) -> RawShape raise {
  let mut shape = raw_of(self)
  let basis_raw = match basis {
    Some(b) => [b.data.raw]
    None => []
  }
  let until = match up_to_face {
    Some(f) => [f.data.raw]
    None => []
  }
  let mode = if up_to_face is Some(_) {
    2
  } else if thru_all || depth is None {
    0
  } else {
    1
  }
  for face in bound_faces(bounds) {
    shape = check(
      raw_dprism(
        shape,
        face.data.raw,
        FixedArray::from_array(basis_raw),
        taper,
        additive,
        mode,
        depth.unwrap_or(0.0),
        FixedArray::from_array(until),
      ),
    )
  }
  shape
}

///|
/// A prismatic feature (BRepFeat_MakeDPrism), added or cut, for each
/// profile face (or the face the profile wires make): through everything,
/// `depth` deep (with `thru_all=false`), or up to `up_to_face`; `taper` in
/// degrees (build123d `dprism`).
pub fn Solid::dprism(
  self : Solid,
  basis : Face?,
  bounds : Array[&AnyShape],
  depth? : Double,
  taper~ : Double = 0.0,
  up_to_face? : Face,
  thru_all~ : Bool = true,
  additive~ : Bool = true,
) -> Solid raise {
  placed(
    self,
    dprism_raw(
      self, basis, bounds, depth, taper, up_to_face, thru_all, additive,
    ),
  )
}

///|
/// Compound version of `Solid::dprism`.
pub fn Compound::dprism(
  self : Compound,
  basis : Face?,
  bounds : Array[&AnyShape],
  depth? : Double,
  taper~ : Double = 0.0,
  up_to_face? : Face,
  thru_all~ : Bool = true,
  additive~ : Bool = true,
) -> Compound raise {
  placed(
    self,
    dprism_raw(
      self, basis, bounds, depth, taper, up_to_face, thru_all, additive,
    ),
  )
}

///|
fn[S : ShapeLike] intersection_points_of(
  self : S,
  axis : @geometry.Axis,
  tolerance : Double,
) -> Array[(@geometry.Vector, @geometry.Vector)] raise {
  if self.is_empty() {
    return []
  }
  let hits = line_hits(raw_of(self), axis, tolerance)
  let order = Array::makei(hits.length(), i => i)
  order.sort_by((a, b) => {
    let c = hits[a].3.compare(hits[b].3)
    if c != 0 {
      c
    } else {
      a.compare(b)
    }
  })
  order.map(i => (hits[i].1, hits[i].2))
}

///|
/// The points where the axis crosses the surface, with the surface normals
/// there, in order along the axis (build123d `find_intersection_points`).
pub fn Solid::find_intersection_points(
  self : Solid,
  axis : @geometry.Axis,
  tolerance~ : Double = @geometry.tolerance,
) -> Array[(@geometry.Vector, @geometry.Vector)] raise {
  intersection_points_of(self, axis, tolerance)
}

///|
/// Compound version of `Solid::find_intersection_points`.
pub fn Compound::find_intersection_points(
  self : Compound,
  axis : @geometry.Axis,
  tolerance~ : Double = @geometry.tolerance,
) -> Array[(@geometry.Vector, @geometry.Vector)] raise {
  intersection_points_of(self, axis, tolerance)
}

// ---------------------------------------------------------------------------
// Solid

///|
/// The solid a closed shell encloses (build123d `Solid(shell)`).
pub fn Solid::from_shell(shell : Shell) -> Solid raise {
  needs_geometry(shell, "solid")
  if !shell.is_manifold() {
    raise value_error(
      "the shell is not closed, so it does not enclose a solid: check shell.is_manifold",
    )
  }
  typed(raw_solid_from_shell(shell.data.raw), Solid, "Solid")
}

///|
/// A box filling the bounding box.
pub fn Solid::from_bounding_box(bbox : @geometry.BoundBox) -> Solid raise {
  Solid::make_box(bbox.size.x, bbox.size.y, bbox.size.z).locate(
    @geometry.Location::pos(x=bbox.min.x, y=bbox.min.y, z=bbox.min.z),
  )
}

///|
/// The convex hull of the points (build123d's ConvexPolyhedron, whose
/// faces are merged where coplanar).
pub fn Solid::make_convex_hull(points : Array[@geometry.Vector]) -> Solid raise {
  let hull : Solid = typed(
    raw_convex_hull(xyz(points), points.length()),
    Solid,
    "make_convex_hull",
  )
  hull.clean()
}

///|
fn check_sweep_profile(wire : Wire) -> Unit raise {
  if raw_has_degenerate_edge(wire.data.raw) {
    raise value_error(
      "A sweep profile can't have a degenerate edge, as the boundary of a sphere or cone face has at its pole or apex. Sweep a planar profile.",
    )
  }
}

///|
/// Extrude a face, its sides drafted so that it narrows by `taper` degrees
/// (widens for a negative taper); holes taper the other way unless
/// `flip_inner` is false (build123d `extrude_taper`).
pub fn Solid::extrude_taper(
  profile : Face,
  direction : @geometry.Vector,
  taper : Double,
  flip_inner~ : Bool = true,
) -> Solid raise {
  needs_geometry(profile, "profile")
  let dir = xyz([direction])
  let drafted = raw_taper_draft(profile.data.raw, dir, taper, flip_inner)
  if !raw_is_null(drafted) {
    return { data: ShapeData::new(drafted), }
  }
  let lofts = raw_taper_loft(profile.data.raw, dir, taper, flip_inner)
  if raw_is_null(lofts) {
    raise OcctError(
      "Tapered extrusion of \{@geometry.py_repr(taper)} degrees over \{@geometry.py_repr(direction.length())} could not be built. The taper may collapse the profile - reduce the taper or the extrusion distance",
    )
  }
  let solids = raw_children(lofts).map(Shape::cast_raw)
  let result = if solids.length() == 1 {
    solids[0]
  } else {
    solids[0].cut(solids[1:].to_owned().map(as_any))
  }
  match result {
    Solid(s) => s
    other =>
      raise OcctError("extrude_taper made a \{other.class_type()}, not a Solid")
  }
}

///|
/// A twisted prism: the section extruded along `normal` from `center`
/// while turning `angle` degrees about it (build123d
/// `extrude_linear_with_rotation`). A Face brings its holes; for a Wire
/// they are `inner_wires`.
pub fn Solid::extrude_linear_with_rotation(
  section : &AnyShape,
  center : @geometry.Vector,
  normal : @geometry.Vector,
  angle : Double,
  inner_wires~ : Array[Wire] = [],
  tolerance~ : Double = @geometry.tolerance,
) -> Solid raise {
  let (outer, inners) = match any_shape(section) {
    Face(f) => (f.outer_wire(), f.inner_wires().to_array())
    Wire(w) => (w, inner_wires)
    other =>
      raise value_error("Can't extrude a \{other.class_type()} with rotation")
  }
  for w in [outer, ..inners] {
    check_sweep_profile(w)
  }
  typed(
    raw_twist_extrude(
      outer.data.raw,
      FixedArray::from_array(inners.map(w => w.data.raw)),
      xyz([center, normal]),
      angle,
      tolerance,
    ),
    Solid,
    "extrude_linear_with_rotation",
  )
}

///|
/// Sweep a sequence of profiles (wires, or faces' outer wires) along a
/// path (build123d `sweep_multi`). The section is carried by `frame`, or
/// faces `normal`, stays upright against `binormal`, or turns towards
/// `guide`; only one of the three may be given.
pub fn Solid::sweep_multi(
  profiles : Array[&AnyShape],
  path : Wire,
  make_solid~ : Bool = true,
  frame~ : @enums.SweepFrame = Corrected,
  normal? : @geometry.Vector,
  binormal? : @geometry.Vector,
  guide? : Wire,
  tolerance~ : Double = @geometry.tolerance,
) -> Solid raise {
  needs_geometry(path, "path")
  let given = []
  if normal is Some(_) {
    given.push("normal")
  }
  if binormal is Some(_) {
    given.push("binormal")
  }
  if guide is Some(_) {
    given.push("guide")
  }
  if given.length() > 1 {
    raise value_error(
      "Only one of normal, binormal, support and guide can be given, not \{given.join(" and ")}",
    )
  }
  if given.length() == 1 {
    let allowed = if normal is Some(_) {
      frame == Corrected || frame == Fixed
    } else {
      frame == Corrected
    }
    if !allowed {
      raise value_error("\{given[0]} can't be combined with frame=\{frame}")
    }
  }
  let (mode, direction) = match (normal, binormal, guide) {
    (Some(n), _, _) => (3, [path.start_point(), n])
    (_, Some(b), _) => (4, [b, b])
    (_, _, Some(_)) => (5, [])
    _ =>
      (
        match frame {
          Corrected => 0
          Fixed => 1
          Frenet => 2
        },
        [],
      )
  }
  let wires = []
  for p in profiles {
    let wire : Wire = match any_shape(p) {
      Wire(w) => w
      Face(f) => f.outer_wire()
      other =>
        raise value_error(
          "A sweep profile must be a Wire or a Face, not a \{other.class_type()}",
        )
    }
    check_sweep_profile(wire)
    wires.push(wire.data.raw)
  }
  let guide_raw = match guide {
    Some(g) => [g.data.raw]
    None => []
  }
  let raw = check(
    raw_sweep_multi(
      FixedArray::from_array(wires),
      path.data.raw,
      make_solid,
      mode,
      xyz(direction),
      FixedArray::from_array(guide_raw),
      tolerance,
    ),
  )
  // build123d casts with TopoDS.Solid, which refuses a shell
  typed(raw, Solid, "sweep_multi")
}

///|
/// A solid made by thickening a face or shell `depth` along its normals
/// (build123d `thicken`). For a face, `normal_override` picks the side.
pub fn Solid::thicken(
  surface : &AnyShape,
  depth : Double,
  normal_override? : @geometry.Vector,
) -> Solid raise {
  let mut adjusted = depth
  match (any_shape(surface), normal_override) {
    (Face(f), Some(n)) => {
      let c = f.center()
      let out = FixedArray::make(3, 0.0)
      raw_face_normal_at(f.data.raw, xyz([c]), out)
      check_ok()
      let normal = @geometry.Vector::new(out[0], out[1], out[2])
      if normal.dot(n.normalized()) < 0.0 {
        adjusted = -depth
      }
    }
    _ => ()
  }
  if any_is_empty(surface) {
    raise value_error("Can't thicken an empty shape")
  }
  typed(raw_thicken(any_raw(surface), adjusted), Solid, "thicken")
}

///|
/// The geometry type's name, as Python's `GeomType.name`.
fn geom_type_name(t : @enums.GeomType) -> String {
  let s = "\{t}"
  // "<GeomType.PLANE>"
  match s.find(".") {
    Some(i) => s.view(start_offset=i + 1, end_offset=s.length() - 1).to_owned()
    None => s
  }
}

///|
/// The solid with a draft of `angle` degrees on the planar, cylindrical or
/// conical `faces`, about the neutral plane (build123d `draft`).
pub fn Solid::draft(
  self : Solid,
  faces : Array[Face],
  neutral_plane : @geometry.Plane,
  angle : Double,
) -> Solid raise {
  for face in faces {
    let t = face.geom_type()
    if !(t is (Plane | Cylinder | Cone)) {
      raise value_error(
        "Face \{face} has unsupported geometry type \{geom_type_name(t)}. Only PLANAR, CYLINDRICAL, and CONICAL faces are supported.",
      )
    }
  }
  let raw = raw_draft(
    self.data.raw,
    faces_raw(faces),
    xyz([neutral_plane.origin, neutral_plane.z_dir]),
    angle,
  )
  if raw_is_null(raw) {
    let msg = last_error()
    let index = take_buffer(1)[0].to_int()
    raise DraftAngleError(
      msg,
      if index >= 0 {
        Some(faces[index])
      } else {
        None
      },
    )
  }
  placed(self, raw)
}

///|
fn find_max_dimension(shapes : Array[&AnyShape]) -> Double raise {
  Compound::new(shapes).bounding_box().diagonal()
}

///|
/// Extrude `profile` along `direction` until it meets a surface of
/// `target`: the first one (`Next`), the farthest (`Last`), or behind the
/// profile (`Previous`, `First`). `taper` leans the sides as
/// `extrude_taper` does (build123d `extrude_until`).
pub fn Solid::extrude_until(
  profile : Face,
  target : &AnyShape,
  direction : @geometry.Vector,
  until~ : @enums.Until = Next,
  taper~ : Double = 0.0,
) -> Shape raise {
  let (direction, until) = match until {
    Previous => (direction.reverse(), @enums.Until::Next)
    First => (direction.reverse(), @enums.Until::Last)
    u => (direction, u)
  }
  let reach = find_max_dimension([profile, target])
  let mut base = profile
  let extrusion = if taper == 0.0 {
    Solid::extrude(profile, direction.multiply(reach))
  } else {
    let extrusion = Solid::extrude_taper(
      profile,
      direction.multiply(reach),
      taper,
    ) catch {
      OcctError(_) => {
        // the taper closes the profile before it is through the target:
        // no deeper than the straight extrusion is needed
        let straight = Solid::extrude_until(profile, target, direction, until~)
        let ahead = @geometry.Plane::new(
          origin=profile.center(),
          z_dir=direction,
        )
        let depth = 1.05 *
          ahead.bound_box_to_local(straight.bounding_box()).max.z
        Solid::extrude_taper(
          profile,
          direction.normalized().multiply(depth),
          taper,
        )
      }
      e => raise e
    }
    base = extrusion
      .faces()
      .sort_by(@geometry.Axis::new(profile.center(), direction))[0]
    extrusion
  }
  match until {
    Next => extrusion_until_next(extrusion, base, target, direction)
    _ => {
      let far_face = extrusion
        .faces()
        .sort_by(@geometry.Axis::new(profile.center(), direction))
        .last()
      let beyond = extrusion_until_next(
        extrusion,
        far_face,
        target,
        direction.reverse(),
      )
      let solids = extrusion.cut([beyond]).solids()
      if solids.length() != 1 {
        raise OcctError("Extrusion is not a single solid")
      }
      Shape::Solid(solids[0])
    }
  }
}

///|
/// build123d's `_extrusion_until_next`: the pieces of the extrusion, split
/// by the faces of the target ahead of the profile, that hold the profile.
/// (build123d also closes steps in the target with walls swept from the
/// edges of its silhouette; not done here.)
fn extrusion_until_next(
  extrusion : Solid,
  profile : Face,
  target : &AnyShape,
  direction : @geometry.Vector,
) -> Shape raise {
  let ahead = @geometry.Plane::new(origin=profile.center(), z_dir=direction)
  let faces = any_shape(target)
    .faces()
    .filter_by(f => {
      ahead.bound_box_to_local(f.bounding_box()).max.z > -@geometry.tolerance
    })
  let pieces = extrusion.split_all(faces.to_array().map(f => ByFace(f)))
  // a piece holds the profile if it has a face lying on it (build123d
  // follows the profile through the split's history; here a point on the
  // face, not its centre, which may be in a hole, is tested)
  let holding = (piece : Shape) => {
    for f in piece.faces() {
      let in_plane = ahead.bound_box_to_local(f.bounding_box())
      if in_plane.min.z.abs() <= @geometry.tolerance &&
        in_plane.max.z.abs() <= @geometry.tolerance &&
        profile.distance_to_point(f.interior_point()) <= @geometry.tolerance {
        return true
      }
    }
    false
  }
  let holders = pieces.to_array().filter(p => holding(p))
  if pieces.length() == 1 &&
    extrusion.distance(any_shape(target)) > @geometry.tolerance {
    raise value_error("No intersection: extrusion does not contact target")
  }
  if pieces.length() == 1 || holders.is_empty() {
    raise value_error(
      "the surface reached does not cut the extrusion - the profile lies in it, or only touches it",
    )
  }
  if holders.length() == 1 {
    holders[0]
  } else {
    holders[0].fuse(holders[1:].to_owned().map(as_any))
  }
}

// ---------------------------------------------------------------------------
// Compound

///|
/// Extrude a shell into a compound of solids (build123d `Compound.extrude`).
pub fn Compound::extrude(
  obj : Shell,
  direction : @geometry.Vector,
) -> Compound raise {
  needs_geometry(obj, "profile")
  typed(extrude_raw(obj.data.raw, direction), Compound, "extrude")
}

///|
/// build123d's Compound.compounds: the compounds held, however deeply
/// nested, each after the compounds it holds, and this one last.
fn compounds_of(self : Compound) -> ShapeList[Compound] {
  if self.is_empty() || raw_shape_type(self.data.raw) != 0 {
    return ShapeList::new([])
  }
  let out = []
  for child in raw_children(self.data.raw) {
    if raw_shape_type(child) == 0 {
      out.append(compounds_of({ data: ShapeData::new(child), }).to_array())
    }
  }
  out.push(self)
  ShapeList::new(out)
}

///|
/// The children of the given type of this compound and every compound in
/// it (build123d `get_type`); unlike `faces()` etc., shapes inside other
/// shapes are not reached.
pub fn Compound::get_type(
  self : Compound,
  obj_type : ShapeType,
) -> Array[Shape] {
  let results = []
  for comp in compounds_of(self) {
    for child in raw_children(comp.data.raw) {
      if raw_type(child) == obj_type {
        results.push(Shape::cast_raw(child))
      }
    }
  }
  results
}

///|
/// Strip compound wrappers round a single shape (build123d `unwrap`); with
/// `fully` false one compound is left.
pub fn Compound::unwrap(self : Compound, fully~ : Bool = true) -> Shape {
  let children = raw_children(self.data.raw)
  if children.length() != 1 {
    return Shape::Compound(self)
  }
  let single = cast_from(self.data, children[0])
  match single {
    Compound(c) => {
      let unwrapped = c.unwrap(fully~)
      let result = if fully {
        unwrapped
      } else {
        Shape::Compound({ data: ShapeData::new(unwrapped.shape_data().raw), })
      }
      copy_attributes(self.data, result.shape_data())
      result
    }
    _ => if fully { single } else { Shape::Compound(self) }
  }
}

///|
/// Do any two children of the compound share volume? The intersecting
/// pair and their common volume (build123d `do_children_intersect`; the
/// children are the compound's direct children, as for a flat assembly).
pub fn Compound::do_children_intersect(
  self : Compound,
  include_parent~ : Bool = false,
  tolerance~ : Double = 1.0e-5,
) -> (Bool, (Shape?, Shape?), Double) raise {
  let children = self.children()
  let placed_children = children.copy()
  if include_parent {
    children.insert(0, Shape::Compound(self))
    placed_children.insert(
      0,
      if placed_children.is_empty() {
        Shape::Compound(self)
      } else {
        Shape::Compound(Compound::new(placed_children.map(as_any)))
      },
    )
  }
  let boxes = placed_children.map(c => {
    Solid::from_bounding_box(c.bounding_box())
  })
  for i in 0..<children.length() {
    for j in (i + 1)..<children.length() {
      if !boxes[i].intersect([boxes[j]]).is_empty() {
        let common = placed_children[i].intersect([placed_children[j]])
        if !common.is_empty() {
          let volume = common
            .solids()
            .iter()
            .fold(init=0.0, (sum, s) => sum + s.volume())
          if volume > tolerance {
            return (true, (Some(children[i]), Some(children[j])), volume)
          }
        }
      }
    }
  }
  (false, (None, None), 0.0)
}

// ---------------------------------------------------------------------------
// Vertex

///|
/// The vertex two edges share, or the empty Vertex (build123d
/// `topo_explore_common_vertex`).
pub fn topo_explore_common_vertex(edge1 : Edge, edge2 : Edge) -> Vertex raise {
  for v1 in edge1.vertices() {
    for v2 in edge2.vertices() {
      if raw_is_same(v1.data.raw, v2.data.raw) {
        return { data: ShapeData::new(v1.data.raw), }
      }
    }
  }
  { data: ShapeData::empty(), }
}
