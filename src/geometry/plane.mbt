// build123d.geometry.Plane

///|
/// A right-handed coordinate system whose XY plane is the plane: `origin`,
/// `x_dir`, `y_dir` and the normal `z_dir` (OCCT gp_Pln / gp_Ax3).
pub struct Plane {
  origin : Vector
  x_dir : Vector
  y_dir : Vector
  z_dir : Vector
}

///|
fn Plane::from_frame(f : Frame) -> Plane {
  { origin: f.origin, x_dir: f.x_dir, y_dir: f.y_dir, z_dir: f.z_dir, }
}

///|
fn Plane::frame(self : Plane) -> Frame {
  {
    origin: self.origin,
    x_dir: self.x_dir,
    y_dir: self.y_dir,
    z_dir: self.z_dir,
  }
}

///|
/// `Plane(origin, x_dir, z_dir)`. Without `x_dir`, OCCT's default for the
/// normal is used. Raises for null directions or `x_dir` along `z_dir`.
pub fn Plane::new(
  origin~ : Vector = Vector::zero(),
  x_dir? : Vector,
  z_dir~ : Vector = Vector::new(0, 0, 1),
) -> Plane raise ValueError {
  if z_dir.length() == 0.0 {
    raise ValueError("z_dir must be non null")
  }
  let z = z_dir.normalized()
  let x = match x_dir {
    None => Frame::from_normal(origin, z).x_dir.normalized_unchecked()
    Some(x) => {
      if x.length() == 0.0 {
        raise ValueError("x_dir must be non null")
      }
      x.normalized_unchecked()
    }
  }
  Plane::from_frame(Frame::new(origin, z, x))
}

///|
/// `Plane(origin, x_dir, y_dir=...)`: normal is `x_dir x y_dir`.
pub fn Plane::from_x_y(
  origin : Vector,
  x_dir : Vector,
  y_dir : Vector,
) -> Plane raise ValueError {
  if x_dir.length() == 0.0 {
    raise ValueError("x_dir must be non null")
  }
  if y_dir.length() == 0.0 {
    raise ValueError("y_dir must be non null")
  }
  let x0 = x_dir.normalized_unchecked()
  let y_input = y_dir.normalized_unchecked()
  let z_from_xy = x0.cross(y_input)
  if z_from_xy.length() == 0.0 {
    raise ValueError("x_dir and y_dir must not be parallel")
  }
  let z = z_from_xy.normalized_unchecked()
  let y = z.cross(x0).normalized_unchecked()
  let x = y.cross(z).normalized_unchecked()
  Plane::from_frame(Frame::new(origin, z, x))
}

///|
/// `Plane([p0, p1, p2])`: through three points, x along p0 -> p1.
pub fn Plane::from_points(
  p0 : Vector,
  p1 : Vector,
  p2 : Vector,
) -> Plane raise ValueError {
  let x_dir = p1 - p0
  let z_dir = x_dir.cross(p2 - p0)
  Plane::new(origin=p0, x_dir~, z_dir~)
}

///|
/// `Plane(location)`: the location's XY plane.
pub fn Plane::from_location(location : Location) -> Plane {
  let t = location.trsf
  // build123d builds a face, moves it and reads back its axes, rounded
  let x_dir = t.apply_dir(Vector::new(1, 0, 0)).round(14)
  let z_dir = t.apply_dir(Vector::new(0, 0, 1)).round(14)
  Plane::new(origin=location.position(), x_dir~, z_dir~) catch {
    _ => abort("a location always has an orthonormal frame")
  }
}

///|
/// `Plane(axis, x_dir)`: normal along the axis.
pub fn Plane::from_axis(axis : Axis, x_dir? : Vector) -> Plane raise ValueError {
  Plane::new(origin=axis.position, x_dir?, z_dir=axis.direction)
}

///|
pub fn Plane::xy() -> Plane {
  Plane::fixed(Vector::new(1, 0, 0), Vector::new(0, 0, 1))
}

///|
pub fn Plane::yz() -> Plane {
  Plane::fixed(Vector::new(0, 1, 0), Vector::new(1, 0, 0))
}

///|
pub fn Plane::zx() -> Plane {
  Plane::fixed(Vector::new(0, 0, 1), Vector::new(0, 1, 0))
}

///|
pub fn Plane::xz() -> Plane {
  Plane::fixed(Vector::new(1, 0, 0), Vector::new(0, -1, 0))
}

///|
pub fn Plane::yx() -> Plane {
  Plane::fixed(Vector::new(0, 1, 0), Vector::new(0, 0, -1))
}

///|
pub fn Plane::zy() -> Plane {
  Plane::fixed(Vector::new(0, 0, 1), Vector::new(-1, 0, 0))
}

///|
pub fn Plane::front() -> Plane {
  Plane::fixed(Vector::new(1, 0, 0), Vector::new(0, -1, 0))
}

///|
pub fn Plane::back() -> Plane {
  Plane::fixed(Vector::new(-1, 0, 0), Vector::new(0, 1, 0))
}

///|
pub fn Plane::left() -> Plane {
  Plane::fixed(Vector::new(0, -1, 0), Vector::new(-1, 0, 0))
}

///|
pub fn Plane::right() -> Plane {
  Plane::fixed(Vector::new(0, 1, 0), Vector::new(1, 0, 0))
}

///|
pub fn Plane::top() -> Plane {
  Plane::fixed(Vector::new(1, 0, 0), Vector::new(0, 0, 1))
}

///|
pub fn Plane::bottom() -> Plane {
  Plane::fixed(Vector::new(1, 0, 0), Vector::new(0, 0, -1))
}

///|
pub fn Plane::isometric() -> Plane {
  Plane::fixed(
    Vector::new(1.0 / 2.0.sqrt(), 1.0 / 2.0.sqrt(), 0),
    Vector::new(1.0 / 3.0.sqrt(), -1.0 / 3.0.sqrt(), 1.0 / 3.0.sqrt()),
  )
}

///|
fn Plane::fixed(x_dir : Vector, z_dir : Vector) -> Plane {
  Plane::new(x_dir~, z_dir~) catch {
    _ => abort("named planes are valid")
  }
}

///|
/// Move the plane by `amount` along its normal.
pub fn Plane::offset(self : Plane, amount : Double) -> Plane {
  Plane::new(
    origin=self.origin + self.z_dir.multiply(amount),
    x_dir=self.x_dir,
    z_dir=self.z_dir,
  ) catch {
    _ => abort("unreachable")
  }
}

///|
/// Same origin and x direction, normal reversed.
pub fn Plane::reverse(self : Plane) -> Plane {
  Plane::new(origin=self.origin, x_dir=self.x_dir, z_dir=-self.z_dir) catch {
    _ => abort("unreachable")
  }
}

///|
pub impl Neg for Plane with fn neg(self) {
  self.reverse()
}

///|
/// New origin, same axes (build123d's `origin` setter).
pub fn Plane::with_origin(self : Plane, origin : Vector) -> Plane {
  { ..self, origin, }
}

///|
/// New x direction, projected into the plane (build123d's `x_dir` setter).
pub fn Plane::with_x_dir(
  self : Plane,
  direction : Vector,
) -> Plane raise ValueError {
  if direction.length() <= gp_resolution {
    raise ValueError("x_dir must be non null")
  }
  Plane::from_frame(Frame::new(self.origin, self.z_dir, direction))
}

///|
/// New y direction, projected into the plane (build123d's `y_dir` setter).
pub fn Plane::with_y_dir(
  self : Plane,
  direction : Vector,
) -> Plane raise ValueError {
  if direction.length() <= gp_resolution {
    raise ValueError("y_dir must be non null")
  }
  let xr = direction.normalized_unchecked().cross(self.z_dir)
  if xr.length() <= gp_resolution {
    raise ValueError("y_dir must not be parallel to z_dir")
  }
  let x = xr.normalized_unchecked()
  let y = self.z_dir.cross(x).normalized_unchecked()
  { ..self, x_dir: x, y_dir: y, }
}

///|
/// Equality key: origin, x direction and normal to 5 decimals.
fn Plane::key(self : Plane) -> Array[Double] {
  let (a, b, c) = self.origin.key()
  let (d, e, f) = self.x_dir.key()
  let (g, h, i) = self.z_dir.key()
  [a, b, c, d, e, f, g, h, i]
}

///|
pub impl Eq for Plane with fn equal(self, other) {
  self.key() == other.key()
}

///|
pub impl Hash for Plane with fn hash_combine(self, hasher) {
  for v in self.key() {
    hasher.combine(v)
  }
}

///|
/// `plane * location`: the location expressed in this plane.
pub fn Plane::mul(self : Plane, other : Location) -> Location {
  Location::from_plane(self) * other
}

///|
/// `plane * plane`.
pub fn Plane::mul_plane(self : Plane, other : Plane) -> Location {
  Location::from_plane(self) * other.location()
}

///|
/// `plane * [locations]`.
pub fn Plane::mul_all(
  self : Plane,
  others : Array[Location],
) -> Array[Location] {
  let base = Location::from_plane(self)
  others.map(fn(o) { base * o })
}

///|
/// Python's `format(plane, spec)`.
pub fn Plane::format(self : Plane, spec : String) -> String {
  let s = if spec.has_suffix("f") || spec.has_suffix("g") { spec } else { "" }
  "(\{self.origin.format(s)}, \{self.x_dir.format(s)}, \{self.z_dir.format(s)})"
}

///|
/// build123d's `repr(plane)`.
pub fn Plane::repr(self : Plane) -> String {
  "Plane" + self.format(".\{tol_digits}g")
}

///|
pub impl Show for Plane with fn output(self, logger) {
  let spec = ".\{tol_digits}g"
  logger.write_string(
    "Plane: (origin=\{self.origin.format(spec)}, x_dir=\{self.x_dir.format(spec)}, z_dir=\{self.z_dir.format(spec)})",
  )
}

///|
/// A plane with its origin moved to a global point within it.
pub fn Plane::shift_origin(
  self : Plane,
  point : Vector,
) -> Plane raise ValueError {
  if !self.contains(point) {
    raise ValueError("\{point.repr()} is not located within plane")
  }
  self.with_origin(point)
}

///|
/// A plane with its origin moved to local coordinates (x, y) of this plane
/// (build123d's `shift_origin((x, y))`).
pub fn Plane::shift_origin_local(self : Plane, x : Double, y : Double) -> Plane {
  self.with_origin(self.from_local_coords(Vector::new(x, y, 0)))
}

///|
/// A plane with its origin moved to where `axis` crosses it.
pub fn Plane::shift_origin_axis(
  self : Plane,
  axis : Axis,
) -> Plane raise ValueError {
  match self.intersect(Ax(axis)) {
    Some(Vec(p)) => self.with_origin(p)
    _ => raise ValueError("\{axis.repr()} doesn't intersect the plane")
  }
}

///|
/// A copy rotated about its own axes by Euler angles in degrees
/// (default intrinsic XYZ). The origin does not move.
pub fn Plane::rotated(
  self : Plane,
  rotation~ : Vector = Vector::zero(),
  ordering~ : @enums.RotationOrder = IntrinsicXYZ,
) -> Plane {
  Plane::from_location(
    self.location() *
    Location::rotation(x=rotation.x, y=rotation.y, z=rotation.z, ordering~),
  )
}

///|
/// A copy moved by a relative location.
pub fn Plane::moved(self : Plane, loc : Location) -> Plane {
  Plane::from_location(self.location() * loc)
}

///|
/// A copy moved by another plane's location.
pub fn Plane::moved_by_plane(self : Plane, other : Plane) -> Plane {
  self.moved(other.location())
}

///|
/// Matrix taking global coordinates to this plane's local ones.
pub fn Plane::forward_transform(self : Plane) -> Matrix {
  Matrix::from_trsf(Trsf::between(Frame::global(), self.frame()))
}

///|
/// Matrix taking this plane's local coordinates to global ones.
pub fn Plane::reverse_transform(self : Plane) -> Matrix {
  Matrix::from_trsf(Trsf::between(self.frame(), Frame::global()))
}

///|
pub fn Plane::location(self : Plane) -> Location {
  Location::from_plane(self)
}

///|
/// A global point in this plane's local coordinates.
pub fn Plane::to_local_coords(self : Plane, v : Vector) -> Vector {
  self.forward_transform().apply(v)
}

///|
/// A local point of this plane in global coordinates.
pub fn Plane::from_local_coords(self : Plane, v : Vector) -> Vector {
  self.reverse_transform().apply(v)
}

///|
/// A bounding box re-expressed in this plane's local coordinates.
pub fn Plane::bound_box_to_local(self : Plane, bb : BoundBox) -> BoundBox {
  bb.transformed(Trsf::between(Frame::global(), self.frame()))
}

///|
/// A local bounding box of this plane in global coordinates.
pub fn Plane::bound_box_from_local(self : Plane, bb : BoundBox) -> BoundBox {
  bb.transformed(Trsf::between(self.frame(), Frame::global()))
}

///|
/// The location taking this plane to `other`.
pub fn Plane::location_between(self : Plane, other : Plane) -> Location {
  Location::of_trsf(Trsf::between(self.frame(), other.frame()))
}

///|
/// Is the point within `tolerance` of the plane?
pub fn Plane::contains(
  self : Plane,
  point : Vector,
  tolerance~ : Double = tolerance,
) -> Bool {
  point.distance_to_plane(self) <= tolerance
}

///|
/// Does the whole axis lie in the plane?
pub fn Plane::contains_axis(
  self : Plane,
  axis : Axis,
  tolerance~ : Double = tolerance,
) -> Bool {
  self.contains(axis.position, tolerance~) &&
  dir_is_normal(self.z_dir, axis.direction, tolerance)
}

///|
/// gp_Pln::Coefficients: A x + B y + C z + D = 0.
fn Plane::coefficients(self : Plane) -> (Double, Double, Double, Double) {
  let d = self.z_dir
  let o = self.origin
  (d.x, d.y, d.z, -(d.x * o.x + d.y * o.y + d.z * o.z))
}

///|
/// Precision::Angular()
let plane_parallel_tolerance = 1.0e-8

///|
let angular_precision : Double = 1.0e-12

///|
fn Plane::intersect_axis(self : Plane, axis : Axis) -> GeomObj? {
  if self.contains_axis(axis) {
    return Some(Ax(axis))
  }
  // IntAna_IntConicQuad, line / plane
  let (a, b, c, d) = self.coefficients()
  let l = axis.position
  let dir = axis.direction
  let direction = a * dir.x + b * dir.y + c * dir.z
  if direction.abs() < angular_precision {
    return None
  }
  let dis = a * l.x + b * l.y + c * l.z + d
  let param = -dis / direction
  Some(
    Vec(
      Vector::new(l.x + param * dir.x, l.y + param * dir.y, l.z + param * dir.z),
    ),
  )
}

///|
fn Plane::intersect_plane(self : Plane, plane : Plane) -> GeomObj? {
  if self.contains(plane.origin) && self.z_dir == plane.z_dir {
    return Some(Pln(self))
  }
  // IntAna_QuadQuadGeo, plane / plane
  let (a1, b1, c1, d1) = self.coefficients()
  let (a2, b2, c2, d2) = plane.coefficients()
  let n1 = Vector::new(a1, b1, c1)
  let n2 = Vector::new(a2, b2, c2)
  let vd = n1.cross(n2)
  let p1 = self.origin
  let p2 = plane.origin
  let dist1 = a2 * p1.x + b2 * p1.y + c2 * p1.z + d2
  let dist2 = a1 * p2.x + b1 * p2.y + c1 * p2.z + d1
  // GeomAPI_IntSS hands planes to IntAna_QuadQuadGeo with an angular
  // tolerance of 1e-8: closer to parallel than that is no intersection.
  if vd.length() <= plane_parallel_tolerance {
    return None
  }
  let denom0 = a1 * a2 + b1 * b2 + c1 * c2
  let ddenom = 1.0 - denom0 * denom0
  let denom = if ddenom.abs() <= 1.0e-16 { 1.0e-16 } else { ddenom }
  let par1 = dist1 / denom
  let par2 = -dist2 / denom
  let inter1 = n1.cross(vd)
  let inter2 = n2.cross(vd)
  let x1 = p1.x + par1 * inter1.x
  let y1 = p1.y + par1 * inter1.y
  let z1 = p1.z + par1 * inter1.z
  let x2 = p2.x + par2 * inter2.x
  let y2 = p2.y + par2 * inter2.y
  let z2 = p2.z + par2 * inter2.z
  let point = Vector::new((x1 + x2) * 0.5, (y1 + y2) * 0.5, (z1 + z2) * 0.5)
  Some(Ax(Axis::raw(point, vd.normalized_unchecked())))
}

///|
fn Plane::intersect_location(self : Plane, location : Location) -> GeomObj? {
  let location_plane = Plane::from_location(location)
  if !self.contains(location_plane.origin) {
    return None
  }
  if self.z_dir == location_plane.z_dir {
    Some(Loc(location))
  } else {
    Some(Vec(location_plane.origin))
  }
}

///|
/// Intersection with another geometric object: a point, line (axis), the
/// plane itself, a location, or nothing.
pub fn Plane::intersect(self : Plane, other : GeomObj) -> GeomObj? {
  match other {
    Ax(axis) => self.intersect_axis(axis)
    Pln(plane) => self.intersect_plane(plane)
    Vec(v) => if self.contains(v) { Some(Vec(v)) } else { None }
    Loc(location) => self.intersect_location(location)
  }
}
