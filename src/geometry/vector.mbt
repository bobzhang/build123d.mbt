// build123d.geometry.Vector

///|
/// A 3D vector or point. build123d's `X`, `Y`, `Z` are `x`, `y`, `z` here.
/// Values are immutable: build123d's setters become `with_x` and friends.
pub(all) struct Vector {
  x : Double
  y : Double
  z : Double
}

///|
/// `Vector(x, y, z)`.
#alias(new, pending_deprecated="Use `Vector(...)` instead")
pub fn Vector::Vector(x : Double, y : Double, z : Double) -> Vector {
  { x, y, z, }
}

///|
/// `Vector(x, y)`: z is 0.
pub fn Vector::xy(x : Double, y : Double) -> Vector {
  { x, y, z: 0.0, }
}

///|
pub fn Vector::zero() -> Vector {
  { x: 0, y: 0, z: 0, }
}

///|
/// `Vector(sequence)`: missing values are 0, values past the third are
/// ignored (as Python's `values[0:3]`).
pub fn Vector::from_array(values : ArrayView[Double]) -> Vector {
  let get = fn(i) { if i < values.length() { values[i] } else { 0.0 } }
  { x: get(0), y: get(1), z: get(2), }
}

///|
pub fn Vector::with_x(self : Vector, x : Double) -> Vector {
  { ..self, x, }
}

///|
pub fn Vector::with_y(self : Vector, y : Double) -> Vector {
  { ..self, y, }
}

///|
pub fn Vector::with_z(self : Vector, z : Double) -> Vector {
  { ..self, z, }
}

///|
/// The components as `[x, y, z]` (build123d's `tuple(v)`).
pub fn Vector::to_array(self : Vector) -> Array[Double] {
  [self.x, self.y, self.z]
}

///|
pub fn Vector::length(self : Vector) -> Double {
  (self.x * self.x + self.y * self.y + self.z * self.z).sqrt()
}

///|
/// Same as `length` (build123d's `abs(v)`).
pub fn Vector::abs(self : Vector) -> Double {
  self.length()
}

///|
pub fn Vector::cross(self : Vector, v : Vector) -> Vector {
  {
    x: self.y * v.z - self.z * v.y,
    y: self.z * v.x - self.x * v.z,
    z: self.x * v.y - self.y * v.x,
  }
}

///|
pub fn Vector::dot(self : Vector, v : Vector) -> Double {
  self.x * v.x + self.y * v.y + self.z * v.z
}

///|
pub fn Vector::add(self : Vector, v : Vector) -> Vector {
  { x: self.x + v.x, y: self.y + v.y, z: self.z + v.z, }
}

///|
pub fn Vector::sub(self : Vector, v : Vector) -> Vector {
  { x: self.x - v.x, y: self.y - v.y, z: self.z - v.z, }
}

///|
pub fn Vector::multiply(self : Vector, scale : Double) -> Vector {
  { x: self.x * scale, y: self.y * scale, z: self.z * scale, }
}

///|
/// `v / denom`
pub fn Vector::divide(self : Vector, denom : Double) -> Vector {
  self.multiply(1.0 / denom)
}

///|
pub impl Add for Vector with fn add(self, other) {
  Vector::add(self, other)
}

///|
pub impl Sub for Vector with fn sub(self, other) {
  Vector::sub(self, other)
}

///|
pub impl Neg for Vector with fn neg(self) {
  self.multiply(-1.0)
}

///|
/// Unit vector, dividing by the length like gp_Dir.
fn Vector::normalized_unchecked(self : Vector) -> Vector {
  let d = self.length()
  { x: self.x / d, y: self.y / d, z: self.z / d, }
}

///|
/// Scale to length 1. Raises for a null vector, as OCCT does.
pub fn Vector::normalized(self : Vector) -> Vector raise ValueError {
  if self.length() <= gp_resolution {
    raise ValueError("Cannot normalize a null vector")
  }
  self.normalized_unchecked()
}

///|
/// Same magnitude, opposite direction.
pub fn Vector::reverse(self : Vector) -> Vector {
  self.multiply(-1.0)
}

///|
/// The centre of a vector is itself (shared interface with shapes).
pub fn Vector::center(self : Vector) -> Vector {
  self
}

///|
fn check_non_null(a : Vector, b : Vector) -> Unit raise ValueError {
  if a.length() <= gp_resolution || b.length() <= gp_resolution {
    raise ValueError("vectors must be non null")
  }
}

///|
/// Unsigned angle between vectors, in degrees.
pub fn Vector::get_angle(
  self : Vector,
  vec : Vector,
) -> Double raise ValueError {
  check_non_null(self, vec)
  degrees(dir_angle(self.normalized_unchecked(), vec.normalized_unchecked()))
}

///|
/// Signed angle in degrees, positive when `self x vec` points along
/// `normal` (default (0, 0, -1), as in build123d).
pub fn Vector::get_signed_angle(
  self : Vector,
  vec : Vector,
  normal~ : Vector = Vector::new(0, 0, -1),
) -> Double raise ValueError {
  check_non_null(self, vec)
  if normal.length() <= gp_resolution {
    raise ValueError("normal must be non null")
  }
  degrees(
    dir_angle_with_ref(
      self.normalized_unchecked(),
      vec.normalized_unchecked(),
      normal.normalized_unchecked(),
    ),
  )
}

///|
/// Is the angle between the vectors 90° within `angular_tolerance` degrees?
pub fn Vector::is_normal(
  self : Vector,
  other : Vector,
  angular_tolerance~ : Double = 1.0e-5,
) -> Bool raise ValueError {
  check_non_null(self, other)
  dir_is_normal(
    self.normalized_unchecked(),
    other.normalized_unchecked(),
    radians(angular_tolerance),
  )
}

///|
/// Are the vectors parallel with opposite directions?
pub fn Vector::is_opposite(
  self : Vector,
  other : Vector,
  angular_tolerance~ : Double = 1.0e-5,
) -> Bool raise ValueError {
  check_non_null(self, other)
  dir_is_opposite(
    self.normalized_unchecked(),
    other.normalized_unchecked(),
    radians(angular_tolerance),
  )
}

///|
/// Are the vectors parallel, in the same or opposite direction?
pub fn Vector::is_parallel(
  self : Vector,
  other : Vector,
  angular_tolerance~ : Double = 1.0e-5,
) -> Bool raise ValueError {
  check_non_null(self, other)
  dir_is_parallel(
    self.normalized_unchecked(),
    other.normalized_unchecked(),
    radians(angular_tolerance),
  )
}

///|
/// Projection of this vector onto the line along `line`.
pub fn Vector::project_to_line(self : Vector, line : Vector) -> Vector {
  let len = line.length()
  line.multiply(self.dot(line) / (len * len))
}

///|
/// Unsigned distance from the plane.
pub fn Vector::distance_to_plane(self : Vector, plane : Plane) -> Double {
  let o = plane.origin
  let d = plane.z_dir
  (d.x * (self.x - o.x) + d.y * (self.y - o.y) + d.z * (self.z - o.z)).abs()
}

///|
/// Signed distance from the plane, positive on the side `z_dir` points to.
pub fn Vector::signed_distance_from_plane(
  self : Vector,
  plane : Plane,
) -> Double {
  (self - plane.origin).dot(plane.z_dir)
}

///|
/// The point projected onto the plane.
pub fn Vector::project_to_plane(self : Vector, plane : Plane) -> Vector {
  let base = plane.origin
  let normal = plane.z_dir
  let len = normal.length()
  self - normal.multiply((self - base).dot(normal) / (len * len))
}

///|
/// Components rounded to `ndigits` decimals (build123d's `round(v, n)`).
pub fn Vector::round(self : Vector, ndigits : Int32) -> Vector {
  {
    x: py_round(self.x, ndigits),
    y: py_round(self.y, ndigits),
    z: py_round(self.z, ndigits),
  }
}

///|
/// Apply an affine matrix. A direction is turned but not moved, and is
/// returned with unit length.
pub fn Vector::transform(
  self : Vector,
  affine_transform : Matrix,
  is_direction~ : Bool = false,
) -> Vector raise ValueError {
  let p = affine_transform.apply(self)
  if is_direction {
    let origin = affine_transform.apply(Vector::zero())
    (p - origin).normalized()
  } else {
    p
  }
}

///|
/// Rotate about the direction of `axis` by `angle` degrees. Like OCCT's
/// gp_Vec::Rotated, the axis position does not matter for a vector.
pub fn Vector::rotate(self : Vector, axis : Axis, angle : Double) -> Vector {
  let t = Trsf::rotation_about(axis.position, axis.direction, radians(angle))
  t.rot.apply(self)
}

///|
/// Equality key: components rounded to 5 decimals.
fn Vector::key(self : Vector) -> (Double, Double, Double) {
  (key_round(self.x), key_round(self.y), key_round(self.z))
}

///|
/// Vectors are equal when they agree to 5 decimal places, like build123d.
pub impl Eq for Vector with fn equal(self, other) {
  self.key() == other.key()
}

///|
pub impl Hash for Vector with fn hash_combine(self, hasher) {
  let (a, b, c) = self.key()
  hasher.combine(a)
  hasher.combine(b)
  hasher.combine(c)
}

///|
fn trim_float(x : Double, precision : Int32) -> Double {
  if x.abs() > tolerance {
    py_round(x, precision)
  } else {
    0.0
  }
}

///|
/// Python's `format(v, spec)`: spec is "" (tuple form) or ".Nf" / ".Ng".
pub fn Vector::format(self : Vector, spec : String) -> String {
  let last = if spec.length() > 0 {
    Some(spec[spec.length() - 1])
  } else {
    None
  }
  match last {
    Some('f') | Some('g') as c => {
      let is_f = c == Some('f')
      let precision = match spec.find(".") {
        Some(i) => parse_small_int(spec[i + 1:spec.length() - 1].to_owned())
        None => if is_f { 6 } else { 12 }
      }
      let f = fn(v : Double) {
        let t = trim_float(v, precision)
        if is_f {
          py_format_f(t, precision)
        } else {
          py_format_g(t, precision)
        }
      }
      "(\{f(self.x)}, \{f(self.y)}, \{f(self.z)})"
    }
    _ => py_tuple(self.to_array())
  }
}

///|
/// build123d's `repr(v)`: `Vector(1, 2, 3)`.
pub fn Vector::repr(self : Vector) -> String {
  "Vector" + self.format(".13g")
}

///|
/// build123d's `str(v)`: `Vector: (X=1, Y=2, Z=3)`.
pub impl Show for Vector with fn output(self, logger) {
  let f = fn(v) { py_format_g(trim_float(v, 6), 6) }
  logger.write_string(
    "Vector: (X=\{f(self.x)}, Y=\{f(self.y)}, Z=\{f(self.z)})",
  )
}

///|
/// Intersection with another geometric object.
pub fn Vector::intersect(self : Vector, other : GeomObj) -> GeomObj? {
  match other {
    Ax(axis) => axis.intersect(Vec(self))
    Pln(plane) => plane.intersect(Vec(self))
    Vec(v) => if self == v { Some(Vec(v)) } else { None }
    Loc(location) => location.intersect(Vec(self))
  }
}
