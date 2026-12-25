// gp_Pnt / gp_Vec: the 3D points (and vectors) of the B-spline maths.

///|
/// A point or vector in 3D space.
#derive(Eq, Debug)
pub(all) struct Pnt {
  x : Double
  y : Double
  z : Double
}

///|
pub impl Show for Pnt with fn output(self, logger) {
  logger.write_string("(\{self.x}, \{self.y}, \{self.z})")
}

///|
#alias(new, pending_deprecated="Use `Pnt(...)` instead")
pub fn Pnt::Pnt(x : Double, y : Double, z : Double) -> Pnt {
  { x, y, z, }
}

///|
pub impl Add for Pnt with fn add(self, other) {
  { x: self.x + other.x, y: self.y + other.y, z: self.z + other.z, }
}

///|
pub impl Sub for Pnt with fn sub(self, other) {
  { x: self.x - other.x, y: self.y - other.y, z: self.z - other.z, }
}

///|
pub fn Pnt::scale(self : Pnt, s : Double) -> Pnt {
  { x: self.x * s, y: self.y * s, z: self.z * s, }
}

///|
pub fn Pnt::dot(self : Pnt, other : Pnt) -> Double {
  self.x * other.x + self.y * other.y + self.z * other.z
}

///|
pub fn Pnt::cross(self : Pnt, other : Pnt) -> Pnt {
  {
    x: self.y * other.z - self.z * other.y,
    y: self.z * other.x - self.x * other.z,
    z: self.x * other.y - self.y * other.x,
  }
}

///|
pub fn Pnt::square_magnitude(self : Pnt) -> Double {
  self.dot(self)
}

///|
pub fn Pnt::magnitude(self : Pnt) -> Double {
  self.square_magnitude().sqrt()
}

///|
pub fn Pnt::square_distance(self : Pnt, other : Pnt) -> Double {
  (self - other).square_magnitude()
}

///|
pub fn Pnt::distance(self : Pnt, other : Pnt) -> Double {
  self.square_distance(other).sqrt()
}

///|
/// gp_Pnt::IsEqual: the distance is at most `tolerance`.
pub fn Pnt::is_equal(self : Pnt, other : Pnt, tolerance : Double) -> Bool {
  self.distance(other) <= tolerance
}

///|
/// gp_Vec::Angle: the angle between two vectors, in [0, pi].
pub fn Pnt::angle(self : Pnt, other : Pnt) -> Double {
  let cosinus = self.dot(other) / (self.magnitude() * other.magnitude())
  if cosinus > -0.70710678118655 && cosinus < 0.70710678118655 {
    @math.acos(cosinus)
  } else {
    let sinus = self.cross(other).magnitude() /
      (self.magnitude() * other.magnitude())
    if cosinus < 0.0 {
      @math.PI - @math.asin(sinus)
    } else {
      @math.asin(sinus)
    }
  }
}

///|
/// gp_Pnt::BaryCenter: (alpha * self + beta * other) / (alpha + beta).
pub fn Pnt::bary_center(
  self : Pnt,
  alpha : Double,
  other : Pnt,
  beta : Double,
) -> Pnt {
  let s = alpha + beta
  {
    x: (alpha * self.x + beta * other.x) / s,
    y: (alpha * self.y + beta * other.y) / s,
    z: (alpha * self.z + beta * other.z) / s,
  }
}
