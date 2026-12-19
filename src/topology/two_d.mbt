// build123d/topology/two_d.py: the rest of Mixin2D, Face and Shell.
//
// Python overloads become separate functions: `normal_at(point)` and
// `normal_at_uv(u, v)`, `location_at(point)` and `location_at_uv(u, v)`,
// `is_inside(point)` and `is_inside_uv(u, v)`. Mixin2D methods shared by
// Face and Shell are inherent methods of both. RuntimeError becomes
// OcctError with build123d's message; ValueError and TypeError become
// @geometry.ValueError.
//
// make_gordon_surface is in gordon.mbt (the interpolation is the ocp_gordon
// module). convexity and interior_point are in convexity.mbt, unfold
// and the sheet-metal helpers in sheet.mbt. axes_of_symmetry is in uv.mbt, silhouette_edges and
// Hit.VISIBLE projections in silhouette.mbt, wrap, wrap_faces, uv_frame
// and uv_face in uv_write.mbt, and offset_2d of non-planar faces in
// uv_offset.mbt.

///|
fn vec_at(out : FixedArray[Double], i : Int32) -> @geometry.Vector {
  @geometry.Vector::new(out[i], out[i + 1], out[i + 2])
}

///|
fn empty_face() -> Face {
  { data: ShapeData::empty(), }
}

///|
fn[S : AnyShape] raws_of(items : Array[S]) -> FixedArray[RawShape] {
  FixedArray::from_array(items.map(s => data_of(s).raw))
}

///|
/// The edges of an Edge, Wire or other shape.
fn edges_of(s : &AnyShape) -> Array[Edge] raise {
  if any_is_empty(s) {
    return []
  }
  Shape::cast_raw(any_raw(s)).edges().to_array()
}

// ---------------------------------------------------------------------------
// Surface queries

///|
/// The face's parameter range: u min, u max, v min, v max.
fn Face::uv_bounds(self : Face) -> (Double, Double, Double, Double) raise {
  needs_geometry(self, "surface")
  let out = FixedArray::make(4, 0.0)
  raw_face_uv_bounds(self.data.raw, out)
  check_ok()
  (out[0], out[1], out[2], out[3])
}

///|
/// Surface parameters of normalised (u, v).
fn Face::uv_params(
  self : Face,
  u : Double,
  v : Double,
) -> (Double, Double) raise {
  let (u0, u1, v0, v1) = self.uv_bounds()
  (u0 + u * (u1 - u0), v0 + v * (v1 - v0))
}

///|
/// Surface parameters where a point projects onto the surface.
fn Face::projected_params(
  self : Face,
  point : @geometry.Vector,
) -> (Double, Double) raise {
  let out = FixedArray::make(2, 0.0)
  if !raw_face_project_uv(self.data.raw, xyz([point]), out) {
    raise OcctError(last_error())
  }
  (out[0], out[1])
}

///|
/// The unit normal at surface parameters, the face's orientation included.
fn Face::normal_at_params(
  self : Face,
  u : Double,
  v : Double,
) -> @geometry.Vector raise {
  let out = FixedArray::make(6, 0.0)
  raw_face_normal_raw(self.data.raw, u, v, out)
  check_ok()
  vec_at(out, 3).normalized()
}

///|
/// The face's normal where `surface_point` projects onto its surface, or
/// at the middle of its parameter range when no point is given (build123d
/// `normal_at(surface_point)`).
pub fn Face::normal_at(
  self : Face,
  surface_point? : @geometry.Vector,
) -> @geometry.Vector raise {
  needs_geometry(self, "normal")
  match surface_point {
    None => self.normal_at_uv(0.5, 0.5)
    Some(p) => {
      let (u, v) = self.projected_params(p)
      self.normal_at_params(u, v)
    }
  }
}

///|
/// The face's normal at normalised (u, v) of its parameter range (build123d
/// `normal_at(u, v)`).
pub fn Face::normal_at_uv(
  self : Face,
  u : Double,
  v : Double,
) -> @geometry.Vector raise {
  needs_geometry(self, "normal")
  let (u, v) = self.uv_params(u, v)
  self.normal_at_params(u, v)
}

///|
fn Face::location_at_params(
  self : Face,
  u : Double,
  v : Double,
  x_dir : @geometry.Vector?,
) -> @geometry.Location raise {
  let out = FixedArray::make(9, 0.0)
  raw_face_d1(self.data.raw, u, v, out)
  check_ok()
  let origin = vec_at(out, 0)
  let du = vec_at(out, 3)
  let dv = vec_at(out, 6)
  let z = du.cross(dv).normalized()
  // the surface ignores the face's orientation; follow it as normal_at does
  let z = if raw_orientation(self.data.raw) == 1 { -z } else { z }
  let x = match x_dir {
    Some(d) => d.normalized()
    None => du.normalized()
  }
  @geometry.Location::from_plane(
    @geometry.Plane::new(origin~, x_dir=x, z_dir=z),
  )
}

///|
/// A location on the face where `surface_point` projects onto its surface,
/// z along the normal and x along the u direction or `x_dir`; at the middle
/// of the parameter range when no point is given (build123d
/// `location_at(surface_point)`).
pub fn Face::location_at(
  self : Face,
  surface_point? : @geometry.Vector,
  x_dir? : @geometry.Vector,
) -> @geometry.Location raise {
  needs_geometry(self, "location")
  match surface_point {
    None => self.location_at_uv(0.5, 0.5, x_dir?)
    Some(p) => {
      let (u, v) = self.projected_params(p)
      self.location_at_params(u, v, x_dir)
    }
  }
}

///|
/// A location at normalised (u, v) of the face (build123d
/// `location_at(u, v)`).
pub fn Face::location_at_uv(
  self : Face,
  u : Double,
  v : Double,
  x_dir? : @geometry.Vector,
) -> @geometry.Location raise {
  needs_geometry(self, "location")
  let (u, v) = self.uv_params(u, v)
  self.location_at_params(u, v, x_dir)
}

///|
/// The location at the middle of the face's parameters, z along the normal
/// there (build123d `center_location`).
pub fn Face::center_location(self : Face) -> @geometry.Location raise {
  needs_geometry(self, "center")
  let origin = self.position_at(0.5, 0.5)
  @geometry.Plane::new(origin~, z_dir=self.normal_at(surface_point=origin)).location()
}

///|
/// A partial derivative of the face's surface, `u_order` times in u and
/// `v_order` times in v; with `normalize`, (u, v) and the derivative are in
/// fractions of the face's parameter range.
pub fn Face::derivative_at(
  self : Face,
  u : Double,
  v : Double,
  u_order : Int32,
  v_order : Int32,
  normalize~ : Bool = true,
) -> @geometry.Vector raise {
  if self.is_empty() {
    raise value_error("Can't find derivative on empty face")
  }
  if u_order < 0 || v_order < 0 || u_order + v_order == 0 {
    raise value_error("orders must not be negative and must not both be zero")
  }
  let (u, v, scale) = if normalize {
    let (u0, u1, v0, v1) = self.uv_bounds()
    let mut scale = 1.0
    for _ in 0..<u_order {
      scale *= u1 - u0
    }
    for _ in 0..<v_order {
      scale *= v1 - v0
    }
    (u0 + u * (u1 - u0), v0 + v * (v1 - v0), scale)
  } else {
    (u, v, 1.0)
  }
  let out = FixedArray::make(3, 0.0)
  raw_face_dn(self.data.raw, u, v, u_order, v_order, out)
  check_ok()
  vec_at(out, 0).multiply(scale)
}

///|
/// The plane the face lies on, or None when it is not planar (build123d
/// `is_planar`, even for a face whose geom_type is not PLANE).
pub fn Face::is_planar(self : Face) -> @geometry.Plane? {
  if self.is_empty() {
    return None
  }
  let out = FixedArray::make(9, 0.0)
  if !raw_face_plane(self.data.raw, @geometry.tolerance, out) {
    return None
  }
  try
    @geometry.Plane::new(
      origin=vec_at(out, 0),
      x_dir=vec_at(out, 6),
      z_dir=vec_at(out, 3),
    )
  catch {
    _ => None
  } noraise {
    p => Some(p)
  }
}

///|
/// build123d's `Plane(face, x_dir)`: the plane of a planar face, through
/// its centre of area.
pub fn Face::to_plane(
  self : Face,
  x_dir? : @geometry.Vector,
) -> @geometry.Plane raise {
  needs_geometry(self, "plane")
  if self.is_planar() is None {
    raise value_error("Planes can only be created from planar faces")
  }
  let origin = gprops(self.data.raw, 1).center
  let out = FixedArray::make(6, 0.0)
  raw_face_plane_dirs(self.data.raw, out)
  check_ok()
  let x = match x_dir {
    Some(d) => d
    None => vec_at(out, 0)
  }
  @geometry.Plane::new(
    origin~,
    x_dir=x.round(14),
    z_dir=vec_at(out, 3).round(14),
  )
}

///|
/// Whether this face lies in the plane, facing either way.
pub fn Face::is_coplanar(self : Face, plane : @geometry.Plane) -> Bool raise {
  let (u0, _, v0, _) = self.uv_bounds()
  let out = FixedArray::make(6, 0.0)
  raw_face_normal_raw(self.data.raw, u0, v0, out)
  check_ok()
  plane.contains(vec_at(out, 0)) &&
  1.0 - plane.z_dir.dot(vec_at(out, 3)).abs() < @geometry.tolerance
}

///|
/// Whether the point lies on the face, its boundary included (build123d
/// `is_inside(point)`).
pub fn Face::is_inside(
  self : Face,
  point : @geometry.Vector,
  tolerance~ : Double = 1.0e-6,
) -> Bool raise {
  needs_geometry(self, "inside test")
  raw_face_point_on(self.data.raw, xyz([point]), tolerance)
}

///|
/// Whether normalised (u, v) is on the face's material, its boundary
/// included (build123d `is_inside(u, v)`).
pub fn Face::is_inside_uv(
  self : Face,
  u : Double,
  v : Double,
  tolerance~ : Double = 1.0e-6,
) -> Bool raise {
  let (u, v) = self.uv_params(u, v)
  raw_face_classify_uv(self.data.raw, u, v, tolerance)
}

///|
/// The surface parameters of a point on the face's surface, the inverse of
/// `position_at`; normalised to the face's range unless `normalize` is
/// false.
pub fn Face::param_at_point(
  self : Face,
  point : @geometry.Vector,
  normalize~ : Bool = true,
) -> (Double, Double) raise {
  if self.is_empty() {
    raise value_error("Can't find param on empty face")
  }
  let out = FixedArray::make(5, 0.0)
  raw_face_value_of_uv(self.data.raw, xyz([point]), @geometry.tolerance, out)
  check_ok()
  let separation = out[2]
  if separation > @geometry.tolerance {
    raise value_error(
      "point (\{point}) is \{separation} from the face's surface",
    )
  }
  let (u0, u1, v0, v1) = self.uv_bounds()
  let nearest = (value : Double, period : Double, low : Double, high : Double) => {
    if period == 0.0 {
      value
    } else {
      value + period * @math.floor(((low + high) / 2.0 - value) / period + 0.5)
    }
  }
  let u = nearest(out[0], out[3], u0, u1)
  let v = nearest(out[1], out[4], v0, v1)
  if normalize {
    ((u - u0) / (u1 - u0), (v - v0) / (v1 - v0))
  } else {
    (u, v)
  }
}

///|
/// The radius of a cylindrical or spherical face, else None.
pub fn Face::radius(self : Face) -> Double? raise {
  if self.is_empty() {
    return None
  }
  match self.geom_type() {
    Cylinder | Sphere => Some(self.surface_info()[0])
    _ => None
  }
}

///|
/// The major and minor radii of a toroidal face, else None.
pub fn Face::radii(self : Face) -> (Double, Double)? raise {
  if self.is_empty() {
    return None
  }
  match self.geom_type() {
    Torus => {
      let info = self.surface_info()
      Some((info[1], info[2]))
    }
    _ => None
  }
}

///|
/// The semi-angle in degrees of a conical face, else None.
pub fn Face::semi_angle(self : Face) -> Double? raise {
  if self.is_empty() {
    return None
  }
  match self.geom_type() {
    Cone => Some(self.surface_info()[3] * 180.0 / @math.PI)
    _ => None
  }
}

///|
/// The unit direction a surface of linear extrusion is swept along, else
/// None (looking through trimmed and offset surfaces).
pub fn Face::extrusion_direction(self : Face) -> @geometry.Vector? raise {
  if self.is_empty() {
    return None
  }
  let info = self.surface_info()
  if info[7] == 0.0 {
    None
  } else {
    Some(vec_at(info, 4))
  }
}

///|
fn Face::surface_info(self : Face) -> FixedArray[Double] raise {
  let out = FixedArray::make(8, 0.0)
  raw_face_surface_info(self.data.raw, out)
  check_ok()
  out
}

///|
/// The extents of the face's boundary in its parameter space (the size of
/// build123d's `uv_face` bounding box).
fn Face::boundary_uv_size(self : Face) -> (Double, Double) raise {
  let out = FixedArray::make(4, 0.0)
  raw_face_pcurve_bounds(self.data.raw, out)
  check_ok()
  (out[1] - out[0], out[3] - out[2])
}

///|
/// The face's vertices in the coordinates of its own plane.
fn Face::local_vertices(
  self : Face,
  plane : @geometry.Plane,
) -> Array[@geometry.Vector] raise {
  self.vertices().to_array().map(v => plane.to_local_coords(v.to_vector()))
}

///|
/// The length of a planar face (its extent along its plane's x direction)
/// or of a cylindrical one (along its axis), else None.
pub fn Face::length(self : Face) -> Double? raise {
  if self.is_empty() {
    return None
  }
  if self.is_planar() is Some(_) {
    let xs = self.local_vertices(self.to_plane()).map(p => p.x)
    return Some(max_of(xs) - min_of(xs))
  }
  if self.geom_type() == Cylinder {
    return Some(self.boundary_uv_size().1)
  }
  None
}

///|
/// The width of a planar face (its extent along its plane's y direction)
/// or of a cylindrical one (the arc it wraps through), else None.
pub fn Face::width(self : Face) -> Double? raise {
  if self.is_empty() {
    return None
  }
  if self.is_planar() is Some(_) {
    let ys = self.local_vertices(self.to_plane()).map(p => p.y)
    return Some(max_of(ys) - min_of(ys))
  }
  if self.geom_type() == Cylinder {
    match self.radius() {
      Some(r) => return Some(self.boundary_uv_size().0 * r)
      None => ()
    }
  }
  None
}

///|
fn max_of(values : Array[Double]) -> Double {
  values.fold(init=-1.0e308, (a, b) => if b > a { b } else { a })
}

///|
fn min_of(values : Array[Double]) -> Double {
  values.fold(init=1.0e308, (a, b) => if b < a { b } else { a })
}

///|
/// "POLYGON", "RECTANGLE" or "SQUARE" for a planar face bounded by lines,
/// else None (build123d `geometry`).
pub fn Face::geometry(self : Face) -> String? raise {
  if self.is_empty() || self.is_planar() is None {
    return None
  }
  let edges = self.edges().to_array()
  for e in edges {
    if e.geom_type() != Line {
      return None
    }
  }
  if edges.length() != 4 {
    return Some("POLYGON")
  }
  let direction = (e : Edge) => (e.end_point() - e.start_point()).normalized()
  for vertex in self.vertices().to_array() {
    let pair = edges.filter(e => {
      e.vertices().to_array().iter().any(w => w.is_same(vertex))
    })
    if pair.length() != 2 {
      return Some("POLYGON")
    }
    let angle = direction(pair[0]).get_angle(direction(pair[1]))
    if (angle - 90.0).abs() > 1.0e-9 {
      return Some("POLYGON")
    }
  }
  let first = edges[0].length()
  if edges.iter().all(e => (e.length() - first).abs() <= @geometry.tolerance) {
    Some("SQUARE")
  } else {
    Some("RECTANGLE")
  }
}

///|
/// The face's seam edges (where a closed surface meets itself).
pub fn Face::seams(self : Face) -> ShapeList[Edge] raise {
  if self.is_empty() {
    return ShapeList::new([])
  }
  self.edges().filter_by(e => raw_is_seam(e.data.raw, self.data.raw))
}

// ---------------------------------------------------------------------------
// Faces from planes, wires on surfaces, holes

///|
/// An unbounded planar face on the plane (build123d `Face(plane)`).
pub fn Face::from_plane(plane : @geometry.Plane) -> Face raise {
  typed(raw_plane_face(ax2_of(plane)), Face, "Face")
}

///|
/// A face on `surface`'s surface bounded by `outer_wire`, with
/// `inner_wires` as holes (build123d `Face(outer_wire, inner_wires,
/// surface=surface)`). The surface is used untrimmed; the wires must lie
/// on it.
pub fn Face::new_on_surface(
  outer_wire : Wire,
  inner_wires~ : Array[Wire] = [],
  surface~ : Face,
) -> Face raise {
  needs_geometry(outer_wire, "face boundary")
  for w in [outer_wire, ..inner_wires] {
    if w.is_empty() || !raw_is_closed(w.data.raw) {
      raise value_error("Face can only be created with closed wires")
    }
  }
  if surface.is_empty() {
    raise value_error("Can't build a face on an empty surface")
  }
  let raw = raw_face_on_surface(
    surface.data.raw,
    outer_wire.data.raw,
    raws_of(inner_wires),
  )
  if raw_is_null(raw) {
    let msg = last_error()
    if msg.has_prefix("Cannot build face(s): ") && !msg.contains(" wires ") {
      raise value_error(msg)
    }
    raise OcctError(msg)
  }
  typed(raw, Face, "Face")
}

///|
/// The face with holes cut by `interior_wires`, which must lie inside it
/// (build123d `make_holes`).
pub fn Face::make_holes(
  self : Face,
  interior_wires : Array[Wire],
) -> Face raise {
  needs_geometry(self, "surface")
  let face : Face = typed(
    raw_face_add_holes(self.data.raw, raws_of(interior_wires)),
    Face,
    "make_holes",
  )
  face.fix()
}

///|
/// The face with its holes filled (build123d `without_holes`).
pub fn Face::without_holes(self : Face) -> Face raise {
  if self.is_empty() {
    raise value_error("Cannot remove holes from an empty face")
  }
  let inner = self.inner_wires().to_array()
  if inner.is_empty() {
    return self
  }
  let raw = check(raw_remove_subshapes(self.data.raw, raws_of(inner)))
  { data: self.data.with_raw(raw), }
}

///|
/// The area of the face with its holes filled; 0 for an empty face.
pub fn Face::area_without_holes(self : Face) -> Double {
  if self.is_empty() {
    return 0.0
  }
  (self.without_holes() catch { _ => return 0.0 }).area()
}

///|
/// The face with its normal reversed (build123d `-face`).
pub fn Face::negate(self : Face) -> Face raise {
  if self.is_empty() {
    raise value_error("Invalid Shape")
  }
  let data = self.data.with_raw(check(raw_complemented(self.data.raw)))
  // the surface has changed, so the parent no longer holds it
  data.topo_path = []
  { data, }
}

///|
/// `-face`: the face reversed; an empty face stays empty.
pub impl Neg for Face with fn neg(self) {
  self.negate() catch {
    _ => self
  }
}

///|
/// The shell with its normals reversed (build123d `-shell`).
pub fn Shell::negate(self : Shell) -> Shell raise {
  if self.is_empty() {
    raise value_error("Invalid Shape")
  }
  let data = self.data.with_raw(check(raw_complemented(self.data.raw)))
  data.topo_path = []
  { data, }
}

///|
/// `-shell`: the shell reversed; an empty shell stays empty.
pub impl Neg for Shell with fn neg(self) {
  self.negate() catch {
    _ => self
  }
}

// ---------------------------------------------------------------------------
// Surfaces

///|
/// A potentially non-planar face bounded by the `exterior` edges, refined
/// to pass through `surface_points`, with `interior_wires` as holes
/// (build123d `make_surface`; pass a wire's `edges()` for a Wire exterior).
pub fn Face::make_surface(
  exterior : Array[Edge],
  surface_points~ : Array[@geometry.Vector] = [],
  interior_wires~ : Array[Wire] = [],
) -> Face raise {
  if exterior.iter().any(e => e.is_empty()) {
    raise value_error("exterior contains empty edges")
  }
  let raw = raw_filling(
    [],
    [],
    [],
    raws_of(exterior),
    [],
    xyz(surface_points),
    surface_points.length(),
    true,
  )
  let mut face : Face = typed(raw, Face, "make_surface")
  if interior_wires.length() > 0 {
    if interior_wires.iter().any(w => w.is_empty()) {
      raise value_error("interior_wires contain an empty wire")
    }
    face = typed(
      raw_face_add_holes(face.data.raw, raws_of(interior_wires)),
      Face,
      "make_surface",
    )
  }
  let face = face.fix()
  if !face.is_valid() {
    raise OcctError("non planar face is invalid")
  }
  face
}

///|
/// A Bézier surface on a grid of 2 to 25 by 2 to 25 control points,
/// rational with `weights` (one per point).
pub fn Face::make_bezier_surface(
  points : Array[Array[@geometry.Vector]],
  weights~ : Array[Array[Double]] = [],
) -> Face raise {
  if points.length() < 2 || points[0].length() < 2 {
    raise value_error(
      "At least two control points must be provided (start, end)",
    )
  }
  if points.length() > 25 || points[0].length() > 25 {
    raise value_error("The maximum number of control points is 25")
  }
  if weights.length() > 0 &&
    (
      points.length() != weights.length() ||
      points[0].length() != weights[0].length()
    ) {
    raise value_error("A weight must be provided for each control point")
  }
  let rows = points.length()
  let cols = points[0].length()
  let flat = []
  for row in points {
    if row.length() != cols {
      raise value_error("Every row of control points must be the same length")
    }
    flat.append(row)
  }
  let flat_weights = []
  for row in weights {
    // every row, not just the first: the shim reads rows * cols weights
    if row.length() != cols {
      raise value_error("A weight must be provided for each control point")
    }
    flat_weights.append(row)
  }
  typed(
    raw_make_bezier_surface(
      xyz(flat),
      rows,
      cols,
      FixedArray::from_array(flat_weights),
      flat_weights.length(),
    ),
    Face,
    "make_bezier_surface",
  )
}

///|
/// A B-spline surface approximating a grid of points, rows along v and
/// columns along u; `smoothing` gives the three weights of variational
/// smoothing (which raises `max_deg` to at least 6).
pub fn Face::make_surface_from_array_of_points(
  points : Array[Array[@geometry.Vector]],
  tol~ : Double = 1.0e-2,
  smoothing? : (Double, Double, Double),
  min_deg~ : Int32 = 1,
  max_deg~ : Int32 = 3,
) -> Face raise {
  if points.is_empty() || points[0].is_empty() {
    raise value_error("B-spline approximation failed")
  }
  let rows = points.length()
  let cols = points[0].length()
  let flat = []
  for row in points {
    if row.length() != cols {
      raise value_error("B-spline approximation failed")
    }
    flat.append(row)
  }
  let (smooth, weights) = match smoothing {
    Some((a, b, c)) => (true, [a, b, c])
    None => (false, [0.0, 0.0, 0.0])
  }
  let raw = raw_make_points_surface(
    xyz(flat),
    rows,
    cols,
    tol,
    smooth,
    FixedArray::from_array(weights),
    min_deg,
    max_deg,
  )
  if raw_is_null(raw) {
    let msg = last_error()
    if msg == "B-spline approximation failed" {
      raise value_error(msg)
    }
    raise OcctError(msg)
  }
  typed(raw, Face, "make_surface_from_array_of_points")
}

///|
/// The ruled surface between two edges (build123d
/// `make_surface_from_curves(edge1, edge2)`).
pub fn Face::make_surface_from_curves(edge1 : Edge, edge2 : Edge) -> Face raise {
  needs_geometry(edge1, "curve")
  needs_geometry(edge2, "curve")
  typed(
    raw_ruled_surface(edge1.data.raw, edge2.data.raw),
    Face,
    "make_surface_from_curves",
  )
}

///|
/// The ruled surface between two wires of the same number of edges
/// (build123d `make_surface_from_curves(wire1, wire2)`, a Shell).
pub fn Face::make_surface_from_wires(wire1 : Wire, wire2 : Wire) -> Shell raise {
  needs_geometry(wire1, "curve")
  needs_geometry(wire2, "curve")
  typed(
    raw_ruled_surface(wire1.data.raw, wire2.data.raw),
    Shell,
    "make_surface_from_curves",
  )
}

///|
/// A potentially non-planar patch bounded by edges, those of
/// `edge_face_constraints` meeting their support face with the given
/// continuity, shaped by `point_constraints` and `interior_edges` (build123d
/// `make_surface_patch`).
pub fn Face::make_surface_patch(
  edge_face_constraints~ : Array[(Edge, Face, @enums.ContinuityLevel)] = [],
  edge_constraints~ : Array[Edge] = [],
  point_constraints~ : Array[@geometry.Vector] = [],
  interior_edges~ : Array[Edge] = [],
) -> Face raise {
  let orders = edge_face_constraints.map(c => {
    match c.2 {
      C0 => 0.0
      C1 => 1.0
      C2 => 2.0
    }
  })
  let raw = raw_filling(
    raws_of(edge_face_constraints.map(c => c.0)),
    raws_of(edge_face_constraints.map(c => c.1)),
    FixedArray::from_array(orders),
    raws_of(edge_constraints),
    raws_of(interior_edges),
    xyz(point_constraints),
    point_constraints.length(),
    false,
  )
  let face : Face = typed(raw, Face, "make_surface_patch")
  let face = face.fix()
  if !face.is_valid() || face.is_empty() {
    raise OcctError("Non planar face is invalid")
  }
  face
}

// ---------------------------------------------------------------------------
// Sewing and shells

///|
/// Group the faces into the contiguous sets they sew into (build123d
/// `Face.sew_faces`).
pub fn Face::sew_faces(faces : Array[Face]) -> Array[ShapeList[Face]] raise {
  let sewn = check(raw_sew_faces(raws_of(faces), @geometry.tolerance))
  let out = []
  for raw in top_level_raw(sewn) {
    match Shape::cast_raw(raw) {
      Face(f) => out.push(ShapeList::new([f]))
      Shell(s) => out.push(s.faces())
      Solid(s) => out.push(s.faces())
      other =>
        raise OcctError(
          "SewedShape returned a \{other.class_type()} which was unexpected",
        )
    }
  }
  out
}

///|
/// A shell of the faces, sewn where their edges coincide within
/// `tolerance` (build123d `Shell(faces)`).
pub fn Shell::new(
  faces : Array[Face],
  tolerance~ : Double = @geometry.tolerance,
) -> Shell raise {
  if tolerance <= 0.0 {
    raise value_error("tolerance must be positive")
  }
  if faces.length() == 1 && faces[0].is_empty() {
    raise value_error("Can't create a Shell from empty Face")
  }
  let raw = raw_make_shell(raws_of(faces), tolerance)
  if raw_is_null(raw) {
    raise value_error(last_error())
  }
  typed(raw, Shell, "Shell")
}

///|
/// A shell holding one face (build123d `Shell(face)`).
pub fn Shell::from_face(face : Face) -> Shell raise {
  Shell::new([face])
}

///|
/// The volume a manifold shell encloses; 0 for an open one.
pub impl ShapeLike for Shell with fn volume(self) {
  if self.is_empty() || !raw_is_manifold(self.data.raw) {
    return 0.0
  }
  raw_shell_volume(self.data.raw)
}

///|
/// The cylindrical faces (the bends of a sheet metal shell).
pub fn Shell::bends(self : Shell) -> ShapeList[Face] raise {
  self.faces().filter_by_geom_type(Cylinder)
}

///|
/// The planar faces (the flats of a sheet metal shell).
pub fn Shell::flats(self : Shell) -> ShapeList[Face] raise {
  self.faces().filter_by_geom_type(Plane)
}

///|
/// A location on the shell at the face nearest `surface_point`.
pub fn Shell::location_at(
  self : Shell,
  surface_point : @geometry.Vector,
  x_dir? : @geometry.Vector,
) -> @geometry.Location raise {
  let point = Vertex::at(surface_point)
  let faces = self.faces().to_array()
  if faces.is_empty() {
    raise value_error("Can't find a location on an empty shell")
  }
  let mut best = faces[0]
  let mut best_distance = 1.0e308
  for f in faces {
    let d = f.distance_to(point)
    if d < best_distance {
      best = f
      best_distance = d
    }
  }
  best.location_at(surface_point~, x_dir?)
}

///|
/// build123d's sort_wires_by_build_order: the wires grouped into faces,
/// each outer wire followed by its holes.
pub fn sort_wires_by_build_order(
  wires : Array[Wire],
) -> Array[Array[Wire]] raise {
  if wires.length() < 2 {
    return [wires]
  }
  let faces = Face::new(wires[0], inner_wires=wires[1:].to_owned()).faces()
  faces.to_array().map(f => [f.outer_wire(), ..f.inner_wires().to_array()])
}

// ---------------------------------------------------------------------------
// Offsets

///|
fn surface_offset_raw(
  raw : RawShape,
  amount : Double,
  kind : String,
) -> Shape raise {
  let result = raw_surface_offset(raw, amount, @geometry.tolerance)
  if raw_is_null(result) {
    raise value_error("Unable to offset \{kind} by \{amount}")
  }
  Shape::cast_raw(result)
}

///|
/// The face moved `amount` along its own normals: a cylinder changes
/// radius (build123d `Mixin2D.offset`).
pub fn Face::offset(self : Face, amount : Double) -> Face raise {
  needs_geometry(self, "offset")
  if amount == 0.0 {
    return { data: self.data.with_raw(self.data.raw), }
  }
  let result = surface_offset_raw(self.data.raw, amount, "Face")
  let faces = result.faces().to_array()
  if faces.length() != 1 {
    raise OcctError(
      "Offsetting the Face by \{amount} made \{faces.length()} faces",
    )
  }
  let face = faces[0]
  if face.area() <= @geometry.tolerance {
    raise value_error("Offsetting by \{amount} collapsed the Face onto itself")
  }
  face.data.topo_path = []
  copy_attributes(self.data, face.data)
  face
}

///|
/// The shell moved `amount` along its own normals, its faces staying
/// joined (build123d `Mixin2D.offset`).
pub fn Shell::offset(self : Shell, amount : Double) -> Shell raise {
  needs_geometry(self, "offset")
  if amount == 0.0 {
    return { data: self.data.with_raw(self.data.raw), }
  }
  let shell = match surface_offset_raw(self.data.raw, amount, "Shell") {
    Shell(s) => s
    other =>
      raise OcctError("Offsetting the Shell made a \{other.class_type()}")
  }
  if shell.area() <= @geometry.tolerance {
    raise value_error("Offsetting by \{amount} collapsed the Shell onto itself")
  }
  copy_attributes(self.data, shell.data)
  shell
}

///|
/// The closed wires a closed planar wire becomes when what it encloses
/// grows by `distance` (uv_offset._offset_wire).
fn offset_wire_2d(
  wire : Wire,
  distance : Double,
  kind : @enums.Kind,
) -> Array[Wire] raise {
  let kind_code = (k : @enums.Kind) => {
    match k {
      Arc => 0
      Intersection => 1
      Tangent => 2
    }
  }
  let attempt = (k : @enums.Kind) => {
    let raw = raw_offset_wire_2d(wire.data.raw, distance, kind_code(k))
    if raw_is_null(raw) {
      None
    } else {
      Some(
        raw_children(raw).map(r => {
          (ShapeLike::from_data(ShapeData::new(r)) : Wire)
        }),
      )
    }
  }
  match attempt(kind) {
    None =>
      if distance > 0.0 || Face::new(wire).area() > -distance * wire.length() {
        raise OcctError("2D offset failed with distance \{distance}")
      } else {
        []
      }
    Some(wires) => {
      if distance > 0.0 && kind != Arc {
        match attempt(Arc) {
          Some(rounded) if rounded.length() != wires.length() =>
            raise OcctError(
              "2D offset with \{kind} closes the outline on itself and loses the gap inside; Kind.ARC keeps it",
            )
          _ => ()
        }
      }
      wires
    }
  }
}

///|
/// The faces the offset wires of one closed wire enclose, each facing
/// along `normal` (uv_offset._enclosed).
fn enclosed_faces(
  wires : Array[Wire],
  normal : @geometry.Vector,
) -> Array[Face] raise {
  let loops = []
  for w in wires {
    let face = Face::new(w)
    if face.area() > @geometry.tolerance {
      loops.push(
        if face.normal_at().dot(normal) < 0.0 {
          face.negate()
        } else {
          face
        },
      )
    }
  }
  loops.sort_by((a, b) => b.area().compare(a.area()))
  if loops.length() < 2 {
    return loops
  }
  let points = loops.map(l => l.vertices().first().to_vector())
  let around = []
  for inner in 0..<loops.length() {
    let outers = []
    for outer in 0..<inner {
      if loops[outer].is_inside(points[inner]) {
        outers.push(outer)
      }
    }
    around.push(outers)
  }
  let out = []
  for index, loop_ in loops {
    if around[index].length() % 2 == 1 {
      continue // the outline of a hole
    }
    let holes : Array[&AnyShape] = []
    for inner in (index + 1)..<loops.length() {
      if around[inner].length() > 0 &&
        around[inner][around[inner].length() - 1] == index {
        holes.push(loops[inner])
      }
    }
    if holes.is_empty() {
      out.push(loop_)
    } else {
      out.append(loop_.cut(holes).faces().to_array())
    }
  }
  out
}

///|
/// Grow (positive `amount`) or shrink the face within its own plane: the
/// outline moves outwards and the holes inwards, square to themselves,
/// with corners shaped by `kind` (build123d `offset_2d`). A face that is
/// not planar is grown within its own surface by uv_offset.mbt. Shrinking
/// can part the face, so every face of the result is returned.
pub fn Face::offset_2d(
  self : Face,
  amount : Double,
  kind~ : @enums.Kind = Arc,
  tolerance~ : Double = 1.0e-4,
) -> ShapeList[Face] raise {
  if self.is_empty() {
    raise value_error("Can't offset an empty face")
  }
  if amount == 0.0 {
    return ShapeList::new([self])
  }
  if self.is_planar() is None {
    return offset_face_2d(self, amount, kind, tolerance) // uv_offset.mbt
  }
  let normal = self.normal_at()
  let regions = enclosed_faces(
    offset_wire_2d(self.outer_wire(), amount, kind),
    normal,
  )
  let holes : Array[&AnyShape] = []
  for inner in self.inner_wires().to_array() {
    for hole in enclosed_faces(offset_wire_2d(inner, -amount, kind), normal) {
      holes.push(hole)
    }
  }
  let pieces = if holes.is_empty() {
    regions
  } else {
    let out = []
    for region in regions {
      out.append(region.cut(holes).faces().to_array())
    }
    out
  }
  if pieces.is_empty() {
    raise value_error("nothing is left of the face")
  }
  let oriented = pieces.map(p => {
    if p.normal_at().dot(normal) < 0.0 {
      p.negate()
    } else {
      p
    }
  })
  ShapeList::new(oriented)
}

// ---------------------------------------------------------------------------
// 2D fillets and chamfers

///|
/// The face's wires with `change` applied to those holding any of the
/// vertices, rebuilt into a face facing as this one does.
fn Face::rebuild_wires(
  self : Face,
  vertices : Array[Vertex],
  change : (Wire, Array[Vertex]) -> Wire raise,
) -> Face raise {
  let wires = [self.outer_wire(), ..self.inner_wires().to_array()]
  // each changed wire's record, then the face rebuilt from them
  let record = ShapeHistory::new()
  let changed = wires.map(wire => {
    let wire_vertices = wire.vertices().to_array()
    let inside = vertices.filter(v => {
      wire_vertices.iter().any(w => w.is_same(v))
    })
    if inside.is_empty() {
      wire
    } else {
      let new_wire = change(wire, inside)
      ignore(record.merge(new_wire.data.history))
      new_wire
    }
  })
  let face = Face::new(changed[0], inner_wires=changed[1:].to_owned())
  let face = if self.normal_at() != face.normal_at() {
    face.negate()
  } else {
    face
  }
  face.data.made_by(Some(record.add_modified(self, face)))
  face
}

///|
/// Round the corners of the face at the vertices (build123d `fillet_2d`;
/// each corner by BRepFilletAPI_MakeFillet2d).
pub fn Face::fillet_2d(
  self : Face,
  radius : Double,
  vertices : Array[Vertex],
) -> Face raise {
  let vertices = vertices.filter(v => !v.is_empty())
  if vertices.is_empty() {
    return self
  }
  self.rebuild_wires(vertices, (wire, vs) => {
    let filleted : Wire = typed(
      raw_wire_fillet_2d(wire.data.raw, raws_of(vs), radius),
      Wire,
      "fillet_2d",
    )
    // ShapeHistory.from_algorithm of BRepFilletAPI_MakeFillet2d
    filleted.data.made_by(taken_history([wire.data.raw], []))
    filleted
  })
}

///|
/// Chamfer the corners of the face at the vertices, `distance` along
/// `edge` (when given, it must hold the vertices) and `distance2` along the
/// other side (build123d `chamfer_2d`).
pub fn Face::chamfer_2d(
  self : Face,
  distance : Double,
  distance2 : Double,
  vertices : Array[Vertex],
  edge? : Edge,
) -> Face raise {
  let vertices = vertices.filter(v => !v.is_empty())
  if vertices.is_empty() {
    return self
  }
  let (reference, has_reference) = match edge {
    Some(e) => (e.data.raw, true)
    None => (self.data.raw, false)
  }
  self.rebuild_wires(vertices, (wire, vs) => {
    let raw = raw_wire_chamfer_2d(
      wire.data.raw,
      raws_of(vs),
      distance,
      distance2,
      reference,
      has_reference,
    )
    if raw_is_null(raw) {
      let msg = last_error()
      if msg == "reference edge not in edges" {
        raise value_error(msg)
      }
      raise OcctError(msg)
    }
    let chamfered : Wire = typed(raw, Wire, "chamfer_2d")
    // ShapeHistory.from_algorithm of BRepFilletAPI_MakeFillet2d
    chamfered.data.made_by(taken_history([wire.data.raw], []))
    chamfered
  })
}

// ---------------------------------------------------------------------------
// Split, intersect, touch, project (Mixin2D)

///|
/// Left and right faces of build123d's split_by_perimeter, each made a
/// Face (or the empty Face), a Shell, or a Compound of faces.
fn split_by_perimeter_raw(
  raw : RawShape,
  perimeter : &AnyShape,
  keep : @enums.Keep,
) -> (Shape, Shape) raise {
  if keep != Inside && keep != Outside && keep != Both {
    raise value_error(
      "keep must be one of Keep.INSIDE, Keep.OUTSIDE, or Keep.BOTH",
    )
  }
  let t = any_class_type(perimeter)
  if any_is_empty(perimeter) ||
    (t != Edge && t != Wire) ||
    !raw_is_closed(any_raw(perimeter)) {
    raise value_error("perimeter must be a closed Wire or Edge")
  }
  let edges = edges_of(perimeter)
  let split = check(
    raw_split_by_perimeter(raw, raws_of(edges), @geometry.tolerance),
  )
  let sides = raw_children(split)
  let process = (side : RawShape) => {
    let faces = raw_children(side)
    if faces.is_empty() {
      Shape::Face(empty_face())
    } else if faces.length() == 1 {
      Shape::cast_raw(faces[0])
    } else {
      let sewn = check(
        raw_sew_faces(FixedArray::from_array(faces), @geometry.tolerance),
      )
      if raw_type(sewn) == Shell {
        Shape::cast_raw(sewn)
      } else {
        Shape::cast_raw(raw_compound(faces))
      }
    }
  }
  let left = process(sides[0])
  let right = process(sides[1])
  let perimeter_length = edges.fold(init=0.0, (s, e) => s + e.length())
  let side_length = (s : Shape) => {
    if s.is_empty() {
      0.0
    } else {
      s.edges().to_array().fold(init=0.0, (sum, e) => sum + e.length())
    }
  }
  let left_inside = (perimeter_length - side_length(left)).abs() <
    (perimeter_length - side_length(right)).abs()
  if left_inside {
    (left, right)
  } else {
    (right, left)
  }
}

///|
/// The faces inside (Keep.INSIDE) or outside (Keep.OUTSIDE) a closed
/// perimeter lying on the face: a Face (empty when there is none), a Shell,
/// or a Compound of faces that don't sew (build123d `split_by_perimeter`;
/// for Keep.BOTH use `split_by_perimeter_both`).
pub fn Face::split_by_perimeter(
  self : Face,
  perimeter : &AnyShape,
  keep~ : @enums.Keep = Inside,
) -> Shape raise {
  needs_geometry(self, "split")
  if keep == Both {
    raise value_error("use split_by_perimeter_both for Keep.BOTH")
  }
  let (inside, outside) = split_by_perimeter_raw(self.data.raw, perimeter, keep)
  if keep == Inside {
    inside
  } else {
    outside
  }
}

///|
/// The (inside, outside) parts of `split_by_perimeter` with Keep.BOTH.
pub fn Face::split_by_perimeter_both(
  self : Face,
  perimeter : &AnyShape,
) -> (Shape, Shape) raise {
  needs_geometry(self, "split")
  split_by_perimeter_raw(self.data.raw, perimeter, Both)
}

///|
/// The faces of the shell inside or outside a closed perimeter (see
/// `Face::split_by_perimeter`).
pub fn Shell::split_by_perimeter(
  self : Shell,
  perimeter : &AnyShape,
  keep~ : @enums.Keep = Inside,
) -> Shape raise {
  needs_geometry(self, "split")
  if keep == Both {
    raise value_error("use split_by_perimeter_both for Keep.BOTH")
  }
  let (inside, outside) = split_by_perimeter_raw(self.data.raw, perimeter, keep)
  if keep == Inside {
    inside
  } else {
    outside
  }
}

///|
/// The (inside, outside) parts of `split_by_perimeter` with Keep.BOTH.
pub fn Shell::split_by_perimeter_both(
  self : Shell,
  perimeter : &AnyShape,
) -> (Shape, Shape) raise {
  needs_geometry(self, "split")
  split_by_perimeter_raw(self.data.raw, perimeter, Both)
}

///|
fn intersection_points_raw(
  raw : RawShape,
  axis : @geometry.Axis,
  tolerance : Double,
) -> Array[(@geometry.Vector, @geometry.Vector)] raise {
  let n = raw_axis_intersections(raw, axis_parts(axis), tolerance)
  let buffer = take_buffer(if n < 0 { -1 } else { n * 6 })
  Array::makei(n, i => (vec_at(buffer, 6 * i), vec_at(buffer, 6 * i + 3)))
}

///|
/// Where the axis's line crosses the face, with the normal there, in order
/// along the axis (build123d `find_intersection_points`).
pub fn Face::find_intersection_points(
  self : Face,
  other : @geometry.Axis,
  tolerance~ : Double = @geometry.tolerance,
) -> Array[(@geometry.Vector, @geometry.Vector)] raise {
  if self.is_empty() {
    return []
  }
  intersection_points_raw(self.data.raw, other, tolerance)
}

///|
/// Where the axis's line crosses the shell, with the normal there, in order
/// along the axis.
pub fn Shell::find_intersection_points(
  self : Shell,
  other : @geometry.Axis,
  tolerance~ : Double = @geometry.tolerance,
) -> Array[(@geometry.Vector, @geometry.Vector)] raise {
  if self.is_empty() {
    return []
  }
  intersection_points_raw(self.data.raw, other, tolerance)
}

///|
/// The boundary contacts of two 2D shapes (Mixin2D.touch for Face/Shell
/// operands): the points where they meet that are not on a face or
/// crossing edge of their intersection, and not where edges of both cross
/// away from a vertex.
fn touch_2d(
  a : &AnyShape,
  b : &AnyShape,
  tolerance : Double,
) -> ShapeList[Vertex] raise {
  let self_shape = Shape::cast_raw(any_raw(a))
  let other_shape = Shape::cast_raw(any_raw(b))
  // the intersection: coplanar overlaps and crossing edges
  let common = raw_boolean(
    2,
    FixedArray::from_array([any_raw(a)]),
    FixedArray::from_array([any_raw(b)]),
    0.0,
    false,
  )
  let found_faces = if raw_is_null(common) {
    []
  } else {
    Shape::cast_raw(common).faces().to_array()
  }
  let section = raw_section(any_raw(a), any_raw(b))
  let section_edges = if raw_is_null(section) {
    []
  } else {
    Shape::cast_raw(section).edges().to_array()
  }
  let common_edges = found_faces
    .map(f => f.edges().to_array())
    .fold(init=[], (acc, es) => {
      acc.append(es)
      acc
    })
  let found_edges = section_edges.filter(e => {
    !common_edges
    .iter()
    .any(c => {
      let d = e.distance_to(c) catch { _ => 1.0e308 }
      d <= tolerance
    })
  })
  let n = raw_contact_points(any_raw(a), any_raw(b), tolerance)
  let buffer = take_buffer(if n < 0 { -1 } else { n * 3 })
  let self_edges = self_shape.edges().to_array()
  let other_edges = other_shape.edges().to_array()
  let self_vertices = self_shape.vertices().to_array().map(v => v.to_vector())
  let other_vertices = other_shape.vertices().to_array().map(v => v.to_vector())
  let on_edges = (v : Vertex, edges : Array[Edge]) => {
    edges
    .iter()
    .any(e => {
      let d = v.distance_to(e) catch { _ => 1.0e308 }
      d <= tolerance
    })
  }
  let on_faces = (v : Vertex, faces : Array[Face]) => {
    faces
    .iter()
    .any(f => {
      let d = v.distance_to(f) catch { _ => 1.0e308 }
      d <= tolerance
    })
  }
  let results = []
  let found_points : Array[@geometry.Vector] = []
  for i in 0..<n {
    let point = vec_at(buffer, 3 * i)
    if found_points.contains(point) {
      continue
    }
    let vertex = Vertex::at(point)
    if on_edges(vertex, self_edges) &&
      on_edges(vertex, other_edges) &&
      !self_vertices.contains(point) &&
      !other_vertices.contains(point) {
      continue
    }
    if !on_faces(vertex, found_faces) && !on_edges(vertex, found_edges) {
      results.push(vertex)
      found_points.push(point)
    }
  }
  ShapeList::new(results)
}

///|
/// The vertices where the face touches another face or shell without
/// overlapping or crossing it there (build123d `touch` for 2D operands).
pub fn Face::touch(
  self : Face,
  other : &AnyShape,
  tolerance~ : Double = 1.0e-6,
) -> ShapeList[Vertex] raise {
  let t = any_class_type(other)
  if t != Face && t != Shell {
    raise value_error("touch is only supported between Faces and Shells here")
  }
  if self.is_empty() || any_is_empty(other) {
    return ShapeList::new([])
  }
  touch_2d(self, other, tolerance)
}

///|
/// The vertices where the shell touches another face or shell (see
/// `Face::touch`).
pub fn Shell::touch(
  self : Shell,
  other : &AnyShape,
  tolerance~ : Double = 1.0e-6,
) -> ShapeList[Vertex] raise {
  let t = any_class_type(other)
  if t != Face && t != Shell {
    raise value_error("touch is only supported between Faces and Shells here")
  }
  if self.is_empty() || any_is_empty(other) {
    return ShapeList::new([])
  }
  touch_2d(self, other, tolerance)
}

///|
/// silhouette._edge_on: a face along the direction casts no shadow.
fn edge_on(face : Face, direction : @geometry.Vector) -> Bool raise {
  if face.is_empty() {
    return false
  }
  let direction = direction.normalized()
  match face.is_planar() {
    Some(plane) => return plane.z_dir.dot(direction).abs() < @geometry.tolerance
    None => ()
  }
  let along = match face.geom_type() {
    Cylinder =>
      match face.axis_of_rotation() {
        Some(axis) => axis.direction
        None => return false
      }
    Extrusion =>
      match face.extrusion_direction() {
        Some(d) => d
        None => return false
      }
    _ => return false
  }
  along.cross(direction).length() < @geometry.tolerance
}

///|
/// Project the face along `direction` onto the target's surfaces: the
/// regions met, each a Face or a Shell, nearest first (Hit.ALL), or just
/// the nearest or farthest, or the visible ones (Hit.VISIBLE, silhouette.mbt)
/// (build123d `project_to_shape`; selector callables are not supported).
pub fn Face::project_to_shape(
  self : Face,
  target_object : &AnyShape,
  direction : @geometry.Vector,
  hit~ : @enums.Hit = All,
) -> ShapeList[Shape] raise {
  needs_geometry(self, "projection")
  if any_class_type(target_object) == Vertex {
    raise value_error("projection to a vertex is not supported")
  }
  if hit == Visible {
    return ShapeList::new(
      visible_regions(self, target_object, direction)
      .to_array()
      .map(f => Face(f)),
    )
  }
  let target = Shape::cast_raw(any_raw(target_object))
  let both = Compound::new([self, target])
  let max_dimension = both.bounding_box().diagonal()
  let reach = direction.normalized().multiply(max_dimension)
  // build123d sweeps by direction * max_dimension
  let reach = if direction.length() != 0.0 {
    direction.multiply(max_dimension)
  } else {
    reach
  }
  let found = check(
    raw_project_faces(self.data.raw, any_raw(target_object), xyz([reach])),
  )
  let faces = raw_children(found).filter(r => {
    let face : Face = ShapeLike::from_data(ShapeData::new(r))
    !(edge_on(face, direction) catch { _ => false })
  })
  if faces.is_empty() {
    return ShapeList::new([])
  }
  let sewn = check(
    raw_sew_faces(FixedArray::from_array(faces), @geometry.tolerance),
  )
  let regions = []
  for raw in top_level_raw(sewn) {
    match Shape::cast_raw(raw) {
      Face(_) | Shell(_) as region => regions.push(region)
      Vertex(_) | Edge(_) => ()
      other => raise OcctError("Invalid sewn shape \{other.class_type()}")
    }
  }
  let sorted = ShapeList::new(regions)
    .sort_by(@geometry.Axis::new(self.center(), direction))
    .to_array()
  // as Python's regions[:1] and regions[-1:], empty when nothing was met
  let chosen = match hit {
    _ if sorted.is_empty() => []
    Nearest => sorted[:1].to_owned()
    Farthest => sorted[sorted.length() - 1:].to_owned()
    _ => sorted
  }
  ShapeList::new(
    chosen.map(region => {
      let region_faces = region.faces().to_array() catch { _ => [] }
      if region_faces.length() == 1 {
        Shape::Face(region_faces[0])
      } else {
        region
      }
    }),
  )
}

// ---------------------------------------------------------------------------
// Sweeps of 1D profiles

///|
/// build123d's _set_sweep_mode: the shim's frame code, its directions and
/// the support or guide shape.
fn sweep_mode(
  path_start : @geometry.Vector,
  frame : @enums.SweepFrame,
  normal : @geometry.Vector?,
  binormal : @geometry.Vector?,
  support : &AnyShape?,
  guide : &AnyShape?,
) -> (Int32, Array[@geometry.Vector], RawShape?) raise {
  let given = []
  if normal is Some(_) {
    given.push("normal")
  }
  if binormal is Some(_) {
    given.push("binormal")
  }
  if support is Some(_) {
    given.push("support")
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
  match (normal, binormal, support, guide) {
    (Some(n), _, _, _) => (3, [path_start, n], None)
    (_, Some(b), _, _) => (4, [b, b], None)
    (_, _, Some(s), _) => (5, [], Some(any_raw(s)))
    (_, _, _, Some(g)) => (6, [], Some(any_raw(g)))
    _ =>
      (
        match frame {
          Corrected => 0
          Fixed => 1
          Frenet => 2
        },
        [],
        None,
      )
  }
}

///|
fn transition_code(transition : @enums.Transition) -> Int32 {
  match transition {
    Transformed => 0
    Round => 1
    Right => 2
  }
}

///|
/// The shim's sweep of wires of the profiles' edges along a wire of the
/// path's edges.
fn sweep_raw(
  profiles : Array[RawShape],
  path : RawShape,
  path_start : @geometry.Vector,
  transition : Int32,
  frame : @enums.SweepFrame,
  normal : @geometry.Vector?,
  binormal : @geometry.Vector?,
  support : &AnyShape?,
  guide : &AnyShape?,
  tolerance : Double,
) -> RawShape raise {
  let (code, directions, aux) = sweep_mode(
    path_start, frame, normal, binormal, support, guide,
  )
  let raw = raw_sweep_profiles(
    FixedArray::from_array(profiles),
    path,
    transition,
    code,
    xyz(directions),
    aux.unwrap_or(path),
    tolerance,
  )
  if raw_is_null(raw) {
    let msg = last_error()
    if msg.has_prefix("The path doesn't lie on support") {
      raise value_error(msg)
    }
    raise OcctError(msg)
  }
  raw
}

///|
/// Sweep a single-edge profile along a single-edge path into a face
/// (build123d `Face.sweep`). The profile is carried by `frame`, or kept
/// facing as it starts (`normal`), upright against `binormal`, at its angle
/// to `support` (a Face or Shell the path's edges belong to), or turning
/// towards `guide` (an Edge or Wire); only one of those may be given.
pub fn Face::sweep(
  profile : &AnyShape,
  path : &AnyShape,
  transition~ : @enums.Transition = Transformed,
  frame~ : @enums.SweepFrame = Corrected,
  normal? : @geometry.Vector,
  binormal? : @geometry.Vector,
  support? : &AnyShape,
  guide? : &AnyShape,
  tolerance~ : Double = @geometry.tolerance,
) -> Face raise {
  let profile_edges = edges_of(profile)
  let path_edges = edges_of(path)
  if profile_edges.length() != 1 || path_edges.length() != 1 {
    raise value_error("Use Shell.sweep for multi Edge objects")
  }
  let raw = sweep_raw(
    [profile_edges[0].data.raw],
    path_edges[0].data.raw,
    path_edges[0].start_point(),
    transition_code(transition),
    frame,
    normal,
    binormal,
    support,
    guide,
    tolerance,
  )
  let faces = Shape::cast_raw(raw).faces().to_array()
  if faces.length() != 1 {
    raise OcctError("sweep made \{faces.length()} faces, not one")
  }
  faces[0].clean()
}

///|
/// Sweep through a sequence of single-edge profiles along a single-edge
/// path (build123d `Face.sweep_multi`).
pub fn Face::sweep_multi(
  profiles : Array[&AnyShape],
  path : &AnyShape,
  frame~ : @enums.SweepFrame = Corrected,
  normal? : @geometry.Vector,
  binormal? : @geometry.Vector,
  support? : &AnyShape,
  guide? : &AnyShape,
  tolerance~ : Double = @geometry.tolerance,
) -> Face raise {
  for curve in [..profiles, path] {
    if edges_of(curve).length() != 1 {
      raise value_error("Use Shell.sweep_multi for multi Edge objects")
    }
  }
  Shell::sweep_multi(
    profiles,
    path,
    frame~,
    normal?,
    binormal?,
    support?,
    guide?,
    tolerance~,
  ).face()
}

///|
/// The wire of a shape's edges, for sweeps.
fn wire_raw_of(s : &AnyShape) -> RawShape raise {
  if any_class_type(s) == Wire {
    return any_raw(s)
  }
  Wire::new(edges_of(s)).data.raw
}

///|
/// Sweep a 1D profile along a 1D path into a shell (build123d
/// `Shell.sweep`; see `Face::sweep` for the orientation options).
pub fn Shell::sweep(
  profile : &AnyShape,
  path : &AnyShape,
  transition~ : @enums.Transition = Transformed,
  frame~ : @enums.SweepFrame = Corrected,
  normal? : @geometry.Vector,
  binormal? : @geometry.Vector,
  support? : &AnyShape,
  guide? : &AnyShape,
  tolerance~ : Double = @geometry.tolerance,
) -> Shell raise {
  let path_wire = wire_raw_of(path)
  let start : Wire = ShapeLike::from_data(ShapeData::new(path_wire))
  let raw = sweep_raw(
    [wire_raw_of(profile)],
    path_wire,
    start.start_point(),
    transition_code(transition),
    frame,
    normal,
    binormal,
    support,
    guide,
    tolerance,
  )
  let shell : Shell = typed(raw, Shell, "sweep")
  shell.clean()
}

///|
/// Sweep through a sequence of 1D profiles along a path (build123d
/// `Shell.sweep_multi`).
pub fn Shell::sweep_multi(
  profiles : Array[&AnyShape],
  path : &AnyShape,
  frame~ : @enums.SweepFrame = Corrected,
  normal? : @geometry.Vector,
  binormal? : @geometry.Vector,
  support? : &AnyShape,
  guide? : &AnyShape,
  tolerance~ : Double = @geometry.tolerance,
) -> Shell raise {
  let path_wire = wire_raw_of(path)
  let start : Wire = ShapeLike::from_data(ShapeData::new(path_wire))
  let wires = []
  for p in profiles {
    wires.push(wire_raw_of(p))
  }
  let raw = sweep_raw(
    wires,
    path_wire,
    start.start_point(),
    -1,
    frame,
    normal,
    binormal,
    support,
    guide,
    tolerance,
  )
  let shell : Shell = typed(raw, Shell, "sweep_multi")
  shell.clean()
}

///|
/// Revolve a 1D profile about the axis by `angle` degrees into a shell
/// (build123d `Shell.revolve`).
pub fn Shell::revolve(
  profile : &AnyShape,
  angle : Double,
  axis : @geometry.Axis,
) -> Shell raise {
  if any_is_empty(profile) {
    raise value_error("Can't revolve an empty profile")
  }
  typed(
    raw_revolve_wire(any_raw(profile), axis_parts(axis), angle),
    Shell,
    "revolve",
  )
}
