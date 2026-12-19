// build123d.geometry.Axis

///|
/// A line in space: a position and a unit direction (OCCT gp_Ax1).
pub struct Axis {
  position : Vector
  direction : Vector
}

///|
/// `Axis(origin, direction)`. Raises for a null direction.
pub fn Axis::new(origin : Vector, direction : Vector) -> Axis raise ValueError {
  if direction.length() <= gp_resolution {
    raise ValueError("Invalid Axis parameters")
  }
  // build123d normalises, then gp_Dir normalises again
  {
    position: origin,
    direction: direction.normalized_unchecked().normalized_unchecked(),
  }
}

///|
/// `Axis(origin, end_point=...)`.
pub fn Axis::from_points(
  origin : Vector,
  end_point : Vector,
) -> Axis raise ValueError {
  Axis::new(origin, end_point - origin)
}

///|
/// `Axis(location)`: the location's Z axis.
pub fn Axis::from_location(location : Location) -> Axis {
  Axis::z().located(location)
}

///|
/// Unchecked constructor for directions that are already unit length.
fn Axis::raw(position : Vector, direction : Vector) -> Axis {
  { position, direction, }
}

///|
pub fn Axis::x() -> Axis {
  Axis::raw(Vector::zero(), Vector::new(1, 0, 0))
}

///|
pub fn Axis::y() -> Axis {
  Axis::raw(Vector::zero(), Vector::new(0, 1, 0))
}

///|
pub fn Axis::z() -> Axis {
  Axis::raw(Vector::zero(), Vector::new(0, 0, 1))
}

///|
pub fn Axis::with_position(self : Axis, position : Vector) -> Axis {
  { ..self, position, }
}

///|
pub fn Axis::with_direction(
  self : Axis,
  direction : Vector,
) -> Axis raise ValueError {
  Axis::new(self.position, direction)
}

///|
/// The axis as a location: origin at `position`, Z along `direction`.
pub fn Axis::location(self : Axis) -> Location {
  Location::from_plane(
    Plane::from_frame(Frame::from_normal(self.position, self.direction)),
  )
}

///|
/// Move by a location, which may change position and direction.
pub fn Axis::located(self : Axis, new_location : Location) -> Axis {
  let t = new_location.trsf
  Axis::raw(
    t.apply_point(self.position),
    t.apply_dir(self.direction).normalized_unchecked(),
  )
}

///|
/// Same line, same direction, within the tolerances (degrees, length).
pub fn Axis::is_coaxial(
  self : Axis,
  other : Axis,
  angular_tolerance~ : Double = 1.0e-5,
  linear_tolerance~ : Double = 1.0e-5,
) -> Bool {
  let d1 = (self.position - other.position).cross(other.direction).length()
  let d2 = (other.position - self.position).cross(self.direction).length()
  dir_angle(self.direction, other.direction) <= angular_tolerance * (pi / 180.0) &&
  d1 <= linear_tolerance &&
  d2 <= linear_tolerance
}

///|
pub fn Axis::is_normal(
  self : Axis,
  other : Axis,
  angular_tolerance~ : Double = 1.0e-5,
) -> Bool {
  dir_is_normal(
    self.direction,
    other.direction,
    angular_tolerance * (pi / 180.0),
  )
}

///|
pub fn Axis::is_opposite(
  self : Axis,
  other : Axis,
  angular_tolerance~ : Double = 1.0e-5,
) -> Bool {
  dir_is_opposite(
    self.direction,
    other.direction,
    angular_tolerance * (pi / 180.0),
  )
}

///|
pub fn Axis::is_parallel(
  self : Axis,
  other : Axis,
  angular_tolerance~ : Double = 1.0e-5,
) -> Bool {
  dir_is_parallel(
    self.direction,
    other.direction,
    angular_tolerance * (pi / 180.0),
  )
}

///|
/// The axes never meet: either distinct parallel axes, or axes that are
/// neither parallel nor coplanar. Coincident axes are not skew.
pub fn Axis::is_skew(
  self : Axis,
  other : Axis,
  tolerance~ : Double = 1.0e-5,
) -> Bool {
  if self.is_parallel(other, angular_tolerance=tolerance) {
    let parallel_offset = (self.position - other.position).cross(self.direction)
    return parallel_offset.length() > tolerance
  }
  let coplanarity = (self.position - other.position).dot(
    self.direction.cross(other.direction),
  )
  coplanarity.abs() > tolerance
}

///|
/// Angle between the directions, in degrees.
pub fn Axis::angle_between(self : Axis, other : Axis) -> Double {
  degrees(dir_angle(self.direction, other.direction))
}

///|
/// Same position, reversed direction.
pub fn Axis::reverse(self : Axis) -> Axis {
  Axis::raw(self.position, -self.direction)
}

///|
pub impl Neg for Axis with fn neg(self) {
  self.reverse()
}

///|
fn Axis::key(
  self : Axis,
) -> ((Double, Double, Double), (Double, Double, Double)) {
  (self.position.key(), self.direction.key())
}

///|
pub impl Eq for Axis with fn equal(self, other) {
  self.key() == other.key()
}

///|
pub impl Hash for Axis with fn hash_combine(self, hasher) {
  Hash::hash_combine(self.position, hasher)
  Hash::hash_combine(self.direction, hasher)
}

///|
/// Python's `format(axis, spec)`.
pub fn Axis::format(self : Axis, spec : String) -> String {
  if spec.has_suffix("f") || spec.has_suffix("g") {
    "(\{self.position.format(spec)}, \{self.direction.format(spec)})"
  } else {
    "(\{self.position.format("")}, \{self.direction.format("")})"
  }
}

///|
/// build123d's `repr(axis)`: `Axis((0, 0, 0), (0, 0, 1))`.
pub fn Axis::repr(self : Axis) -> String {
  "Axis" + self.format(".\{tol_digits}g")
}

///|
pub impl Show for Axis with fn output(self, logger) {
  let spec = ".\{tol_digits}g"
  logger.write_string(
    "Axis: (position=\{self.position.format(spec)}, direction=\{self.direction.format(spec)})",
  )
}

///|
fn Axis::intersect_axis(self : Axis, axis : Axis) -> GeomObj? {
  if self.is_coaxial(axis) {
    return Some(Ax(self))
  }
  if self.is_skew(axis) {
    return None
  }
  // Least-squares solve of p1 + t1 d1 = p2 + t2 d2 (+ t3 d1 x d2), as numpy does
  let d1 = self.direction
  let d2 = axis.direction
  let n = d1.cross(d2)
  let rhs = axis.position - self.position
  let a = Mat3::from_cols(d1, -d2, n)
  // numpy (rcond = 3 eps) drops singular values below ~9.4e-16; the smallest
  // one here is about |d1 x d2| / sqrt 2
  let t1 = if n.length() > 1.33e-15 {
    // Cramer's rule for the first unknown
    Mat3::from_cols(rhs, -d2, n).determinant() / a.determinant()
  } else {
    // d2 = -d1 (coincident, opposite directions): numpy's minimum-norm
    // least-squares answer splits the offset evenly (t1 = t2): the midpoint
    rhs.dot(d1) / 2.0
  }
  Some(Vec(self.position + d1.multiply(t1)))
}

///|
fn Axis::intersect_vector(self : Axis, vector : Vector) -> GeomObj? {
  let vec_to_point = vector - self.position
  let projected_length = vec_to_point.dot(self.direction)
  let projected = self.direction.multiply(projected_length) + self.position
  if vector == projected {
    Some(Vec(vector))
  } else {
    None
  }
}

///|
fn Axis::intersect_location(self : Axis, location : Location) -> GeomObj? {
  let location_dir = Plane::from_location(location).z_dir
  if self.intersect_vector(location.position()) is None {
    return None
  }
  if location_dir == self.direction {
    Some(Loc(location))
  } else {
    Some(Vec(location.position()))
  }
}

///|
/// Intersection with another geometric object: a point, the axis itself
/// (coaxial), a location, or nothing.
pub fn Axis::intersect(self : Axis, other : GeomObj) -> GeomObj? {
  match other {
    Ax(axis) => self.intersect_axis(axis)
    Pln(plane) => plane.intersect(Ax(self))
    Vec(vector) => self.intersect_vector(vector)
    Loc(location) => self.intersect_location(location)
  }
}
