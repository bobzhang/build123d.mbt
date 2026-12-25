// build123d.geometry.Location, Rotation and Pos

///|
/// A position and orientation in space (OCCT TopLoc_Location / gp_Trsf).
/// build123d's `Rotation`/`Rot` and `Pos` are constructors of this type:
/// `Location::rotation`, `Location::pos`, and the short forms `rot`/`pos`.
struct Location {
  trsf : Trsf
}

///|
fn Location::of_trsf(trsf : Trsf) -> Location {
  { trsf, }
}

///|
/// `Location()`: no translation or rotation.
pub fn Location::identity() -> Location {
  { trsf: Trsf::identity(), }
}

///|
/// `Location(position, orientation, ordering)`: Euler angles in degrees,
/// applied in `ordering` (default intrinsic XYZ).
#alias(new, pending_deprecated="Use `Location(...)` instead")
pub fn Location::Location(
  position~ : Vector = Vector::zero(),
  orientation? : Vector,
  ordering~ : @enums.RotationOrder = IntrinsicXYZ,
) -> Location {
  let t = match orientation {
    Some(o) =>
      Trsf::from_quaternion(
        Quaternion::from_euler(
          ordering,
          radians(o.x),
          radians(o.y),
          radians(o.z),
        ),
      )
    None => Trsf::identity()
  }
  { trsf: t.with_translation(position), }
}

///|
/// `Location(position, angle)` / `Location(position, direction, angle)`:
/// rotated by `angle` degrees about `direction` (default Z) through the
/// global origin, then placed at `position`.
pub fn Location::from_axis_angle(
  position : Vector,
  angle : Double,
  direction~ : Vector = Vector::new(0, 0, 1),
) -> Location raise ValueError {
  if direction.length() <= gp_resolution {
    raise ValueError("direction must be non null")
  }
  let t = Trsf::rotation_about(
    Vector::zero(),
    direction.normalized_unchecked(),
    radians(angle),
  )
  { trsf: t.with_translation(position), }
}

///|
/// `Location(plane)`: origin and axes of the plane.
pub fn Location::from_plane(plane : Plane) -> Location {
  // SetTransformation(ax3) then Invert, in OCCT's operation order
  { trsf: Trsf::to_frame(plane.frame()).inverse(), }
}

///|
/// `Rotation(X, Y, Z, ordering)` / `Rot(...)`: rotation by Euler angles in
/// degrees, default intrinsic XYZ.
pub fn Location::rotation(
  x~ : Double = 0.0,
  y~ : Double = 0.0,
  z~ : Double = 0.0,
  ordering~ : @enums.RotationOrder = IntrinsicXYZ,
) -> Location {
  Location::new(orientation=Vector::new(x, y, z), ordering~)
}

///|
/// `Rotation(axis, angle)`: rotation by `angle` degrees about an axis,
/// which moves the origin when the axis does not pass through it.
pub fn Location::rotation_about(axis : Axis, angle : Double) -> Location {
  if angle == 0.0 {
    return Location::identity()
  }
  { trsf: Trsf::rotation_about(axis.position, axis.direction, radians(angle)), }
}

///|
/// `Pos(X, Y, Z)`: a translation only.
pub fn Location::pos(
  x~ : Double = 0.0,
  y~ : Double = 0.0,
  z~ : Double = 0.0,
) -> Location {
  Location::new(position=Vector::new(x, y, z))
}

///|
/// Short form of `Location::rotation` (build123d's `Rot`).
pub fn rot(
  x~ : Double = 0.0,
  y~ : Double = 0.0,
  z~ : Double = 0.0,
  ordering~ : @enums.RotationOrder = IntrinsicXYZ,
) -> Location {
  Location::rotation(x~, y~, z~, ordering~)
}

///|
/// Short form of `Location::pos` (build123d's `Pos`).
pub fn pos(x~ : Double = 0.0, y~ : Double = 0.0, z~ : Double = 0.0) -> Location {
  Location::pos(x~, y~, z~)
}

///|
/// Short form of `Location::pos` from a vector.
pub fn pos_v(v : Vector) -> Location {
  Location::new(position=v)
}

///|
/// The translation part.
pub fn Location::position(self : Location) -> Vector {
  self.trsf.loc
}

///|
/// The rotation as intrinsic XYZ Euler angles in degrees.
pub fn Location::orientation(self : Location) -> Vector {
  let (a, b, c) = self.trsf.rotation_quaternion().to_euler(IntrinsicXYZ)
  Vector::new(degrees(a), degrees(b), degrees(c))
}

///|
/// `(position, orientation)`, build123d's `tuple(location)`.
pub fn Location::to_tuple(self : Location) -> (Vector, Vector) {
  (self.position(), self.orientation())
}

///|
/// Same orientation, new position (build123d's `position` setter).
pub fn Location::with_position(self : Location, value : Vector) -> Location {
  let orientation = Trsf::from_quaternion(self.trsf.rotation_quaternion())
  { trsf: Trsf::translation(value).mul(orientation), }
}

///|
/// Same position, new intrinsic XYZ orientation in degrees (build123d's
/// `orientation` setter).
pub fn Location::with_orientation(
  self : Location,
  rotation : Vector,
) -> Location {
  let q = Quaternion::from_euler(
    IntrinsicXYZ,
    radians(rotation.x),
    radians(rotation.y),
    radians(rotation.z),
  )
  { trsf: Trsf::translation(self.trsf.loc).mul(Trsf::from_quaternion(q)), }
}

///|
pub fn Location::x_axis(self : Location) -> Axis {
  let plane = Plane::from_location(self)
  Axis::raw(plane.origin, plane.x_dir)
}

///|
pub fn Location::y_axis(self : Location) -> Axis {
  let plane = Plane::from_location(self)
  Axis::raw(plane.origin, plane.y_dir)
}

///|
pub fn Location::z_axis(self : Location) -> Axis {
  let plane = Plane::from_location(self)
  Axis::raw(plane.origin, plane.z_dir)
}

///|
pub fn Location::inverse(self : Location) -> Location {
  { trsf: self.trsf.inverse(), }
}

///|
/// `self * other`: apply `other` in this location's frame.
pub fn Location::mul(self : Location, other : Location) -> Location {
  { trsf: self.trsf.mul(other.trsf), }
}

///|
pub impl Mul for Location with fn mul(self, other) {
  Location::mul(self, other)
}

///|
/// `self * [locations]`.
pub fn Location::mul_all(
  self : Location,
  others : Array[Location],
) -> Array[Location] {
  others.map(fn(o) { self * o })
}

///|
/// `self * plane`: the plane moved by this location.
pub fn Location::mul_plane(self : Location, plane : Plane) -> Plane {
  plane.moved(self)
}

///|
/// `self ** exponent`.
pub fn Location::pow(self : Location, exponent : Int32) -> Location {
  { trsf: self.trsf.power(exponent), }
}

///|
/// Flip the orientation without changing the position.
pub fn Location::flipped(self : Location) -> Location {
  Location::from_plane(Plane::from_location(self).reverse())
}

///|
pub impl Neg for Location with fn neg(self) {
  self.flipped()
}

///|
/// The position (shared interface with shapes, useful for sorting).
pub fn Location::center(self : Location) -> Vector {
  self.position()
}

///|
/// Mirror across a plane, keeping a right-handed frame: X and Z are
/// reflected and Y recomputed.
pub fn Location::mirror(self : Location, mirror_plane : Plane) -> Location {
  let mirror_dir = fn(v : Vector) {
    v - mirror_plane.z_dir.multiply(2.0 * v.dot(mirror_plane.z_dir))
  }
  let to_plane = self.position() - mirror_plane.origin
  let distance = to_plane.dot(mirror_plane.z_dir)
  let pos = self.position() - mirror_plane.z_dir.multiply(2.0 * distance)
  let loc_plane = Plane::from_location(self)
  let plane = Plane::new(
    origin=pos,
    x_dir=mirror_dir(loc_plane.x_dir),
    z_dir=mirror_dir(loc_plane.z_dir),
  ) catch {
    _ => abort("mirrored frame is degenerate")
  }
  Location::from_plane(plane)
}

///|
/// The quaternion of the rotation with a canonical sign, for equality.
fn canonical_quaternion_key(q : Quaternion) -> (Double, Double, Double, Double) {
  let c = [q.x, q.y, q.z, q.w]
  let mut flip = false
  for v in c {
    if v.abs() > tolerance {
      flip = v < 0.0
      break
    }
  }
  let s = if flip { -1.0 } else { 1.0 }
  (
    key_round(s * c[0]),
    key_round(s * c[1]),
    key_round(s * c[2]),
    key_round(s * c[3]),
  )
}

///|
fn Location::key(
  self : Location,
) -> ((Double, Double, Double), (Double, Double, Double, Double)) {
  (
    self.position().key(),
    canonical_quaternion_key(self.trsf.rotation_quaternion()),
  )
}

///|
/// Equal when positions agree to 5 decimals and so do the rotations.
pub impl Eq for Location with fn equal(self, other) {
  self.key() == other.key()
}

///|
pub impl Hash for Location with fn hash_combine(self, hasher) {
  let (p, q) = self.key()
  hasher.combine(p.0)
  hasher.combine(p.1)
  hasher.combine(p.2)
  hasher.combine(q.0)
  hasher.combine(q.1)
  hasher.combine(q.2)
  hasher.combine(q.3)
}

///|
/// Python's `format(location, spec)`.
pub fn Location::format(self : Location, spec : String) -> String {
  if spec.has_suffix("f") || spec.has_suffix("g") {
    "(\{self.position().format(spec)}, \{self.orientation().format(spec)})"
  } else {
    "(\{self.position().format("")}, \{self.orientation().format("")})"
  }
}

///|
/// build123d's `repr(location)`.
pub fn Location::repr(self : Location) -> String {
  "Location" + self.format(".\{tol_digits}g")
}

///|
pub impl Show for Location with fn output(self, logger) {
  let spec = ".\{tol_digits}g"
  logger.write_string(
    "Location: (position=\{self.position().format(spec)}, orientation=\{self.orientation().format(spec)})",
  )
}

///|
/// The 3x4 matrix of this location's transform.
pub fn Location::to_matrix(self : Location) -> Matrix {
  Matrix::from_trsf(self.trsf)
}

///|
/// Intersection with another geometric object.
pub fn Location::intersect(self : Location, other : GeomObj) -> GeomObj? {
  match other {
    Ax(axis) => axis.intersect(Loc(self))
    Pln(plane) => plane.intersect(Loc(self))
    Vec(v) => if self.position() == v { Some(Vec(v)) } else { None }
    Loc(location) =>
      if self == location {
        Some(Loc(self))
      } else if self.position() == location.position() {
        Some(Vec(self.position()))
      } else {
        None
      }
  }
}

///|
/// The raw parts of the underlying gp_Trsf, for passing a location to
/// OpenCascade unchanged: `[scale, r11, r12, r13, r21, .., r33, x, y, z]`
/// (13 values; the rotation part excludes the scale, as in gp_Trsf).
pub fn Location::to_trsf_parts(self : Location) -> FixedArray[Double] {
  let t = self.trsf
  let out = FixedArray::make(13, 0.0)
  out[0] = t.scale
  for i in 0..<9 {
    out[1 + i] = t.rot.a[i]
  }
  out[10] = t.loc.x
  out[11] = t.loc.y
  out[12] = t.loc.z
  out
}

///|
/// Inverse of `to_trsf_parts`: a location from the raw parts of a gp_Trsf.
pub fn Location::from_trsf_parts(parts : ArrayView[Double]) -> Location {
  let a = FixedArray::make(9, 0.0)
  for i in 0..<9 {
    a[i] = parts[1 + i]
  }
  Location::of_trsf({
    scale: parts[0],
    rot: { a, },
    loc: Vector::new(parts[10], parts[11], parts[12]),
  })
}
