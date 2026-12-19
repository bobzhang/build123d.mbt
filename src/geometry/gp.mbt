// Pure-MoonBit re-implementation of the parts of OpenCascade's `gp` package
// that build123d's geometry.py calls: 3x3 matrices, rigid/similarity
// transforms (gp_Trsf), quaternions with OCCT's Euler conventions
// (gp_Quaternion), right-handed frames (gp_Ax3) and gp_Dir angle tests.
//
// Operation order follows OCCT so results agree to the last bits in most
// cases; occt_reference_wbtest.mbt checks them against values OCCT computed.

///|
/// gp::Resolution(): below this a vector is treated as null.
let gp_resolution : Double = 2.2250738585072014e-308.sqrt()

///|
let pi : Double = 3.141592653589793

///|
/// Row-major 3x3 matrix.
priv struct Mat3 {
  a : FixedArray[Double]
}

///|
fn Mat3::identity() -> Mat3 {
  { a: [1, 0, 0, 0, 1, 0, 0, 0, 1], }
}

///|
fn Mat3::from_rows(r1 : Vector, r2 : Vector, r3 : Vector) -> Mat3 {
  { a: [r1.x, r1.y, r1.z, r2.x, r2.y, r2.z, r3.x, r3.y, r3.z], }
}

///|
fn Mat3::from_cols(c1 : Vector, c2 : Vector, c3 : Vector) -> Mat3 {
  { a: [c1.x, c2.x, c3.x, c1.y, c2.y, c3.y, c1.z, c2.z, c3.z], }
}

///|
/// 1-based access, like gp_Mat::Value.
fn Mat3::at(self : Mat3, r : Int32, c : Int32) -> Double {
  self.a[(r - 1) * 3 + (c - 1)]
}

///|
fn Mat3::col(self : Mat3, c : Int32) -> Vector {
  { x: self.at(1, c), y: self.at(2, c), z: self.at(3, c), }
}

///|
fn Mat3::mul(self : Mat3, o : Mat3) -> Mat3 {
  let r = FixedArray::make(9, 0.0)
  for i in 0..<3 {
    for j in 0..<3 {
      r[i * 3 + j] = self.a[i * 3] * o.a[j] +
        self.a[i * 3 + 1] * o.a[3 + j] +
        self.a[i * 3 + 2] * o.a[6 + j]
    }
  }
  { a: r, }
}

///|
/// M * v (gp_XYZ::Multiply(gp_Mat)).
fn Mat3::apply(self : Mat3, v : Vector) -> Vector {
  let a = self.a
  {
    x: a[0] * v.x + a[1] * v.y + a[2] * v.z,
    y: a[3] * v.x + a[4] * v.y + a[5] * v.z,
    z: a[6] * v.x + a[7] * v.y + a[8] * v.z,
  }
}

///|
fn Mat3::transpose(self : Mat3) -> Mat3 {
  let a = self.a
  { a: [a[0], a[3], a[6], a[1], a[4], a[7], a[2], a[5], a[8]], }
}

///|
fn Mat3::scaled(self : Mat3, s : Double) -> Mat3 {
  { a: FixedArray::from_iter(self.a.iter().map(fn(v) { v * s })), }
}

///|
/// gp_Mat::SetRotation: rotation by `angle` radians about direction `axis`.
fn Mat3::rotation(axis : Vector, angle : Double) -> Mat3 {
  let v = axis.normalized_unchecked()
  let s = @math.sin(angle)
  let c1 = 1.0 - @math.cos(angle)
  let (a, b, c) = (v.x, v.y, v.z)
  // I + sin * [v]x + (1 - cos) * [v]x^2, built in OCCT's order
  {
    a: [
      1.0 + c1 * (-c * c - b * b),
      -c * s + c1 * (a * b),
      b * s + c1 * (a * c),
      c * s + c1 * (a * b),
      1.0 + c1 * (-a * a - c * c),
      -a * s + c1 * (b * c),
      -b * s + c1 * (a * c),
      a * s + c1 * (b * c),
      1.0 + c1 * (-a * a - b * b),
    ],
  }
}

///|
fn Mat3::determinant(self : Mat3) -> Double {
  let a = self.a
  a[0] * (a[4] * a[8] - a[5] * a[7]) -
  a[1] * (a[3] * a[8] - a[5] * a[6]) +
  a[2] * (a[3] * a[7] - a[4] * a[6])
}

// ---------------------------------------------------------------------------
// gp_Trsf: x' = scale * rot * x + loc

///|
priv struct Trsf {
  scale : Double
  rot : Mat3
  loc : Vector
}

///|
fn Trsf::identity() -> Trsf {
  { scale: 1.0, rot: Mat3::identity(), loc: Vector::zero(), }
}

///|
fn Trsf::translation(v : Vector) -> Trsf {
  { scale: 1.0, rot: Mat3::identity(), loc: v, }
}

///|
/// gp_Trsf::SetRotation(gp_Ax1, angle): rotation about an axis through a point.
fn Trsf::rotation_about(point : Vector, dir : Vector, angle : Double) -> Trsf {
  let rot = Mat3::rotation(dir, angle)
  // loc = P - R * P
  let rp = rot.apply(point)
  { scale: 1.0, rot, loc: point - rp, }
}

///|
/// gp_Trsf::SetRotation(gp_Quaternion).
fn Trsf::from_quaternion(q : Quaternion) -> Trsf {
  { scale: 1.0, rot: q.to_matrix(), loc: Vector::zero(), }
}

///|
fn Trsf::with_translation(self : Trsf, v : Vector) -> Trsf {
  { ..self, loc: v, }
}

///|
/// Value(r, c) of the 3x4 matrix, 1-based (gp_Trsf::Value).
fn Trsf::value(self : Trsf, r : Int32, c : Int32) -> Double {
  if c == 4 {
    match r {
      1 => self.loc.x
      2 => self.loc.y
      _ => self.loc.z
    }
  } else {
    self.scale * self.rot.at(r, c)
  }
}

///|
/// self * other: apply `other` first.
fn Trsf::mul(self : Trsf, other : Trsf) -> Trsf {
  let t = self.rot.apply(other.loc)
  {
    scale: self.scale * other.scale,
    rot: self.rot.mul(other.rot),
    loc: self.loc + t.multiply(self.scale),
  }
}

///|
fn Trsf::inverse(self : Trsf) -> Trsf {
  let rt = self.rot.transpose()
  let s = 1.0 / self.scale
  let l = rt.apply(self.loc).multiply(s)
  { scale: s, rot: rt, loc: -l, }
}

///|
/// TopLoc_Location::Powered.
fn Trsf::power(self : Trsf, n : Int32) -> Trsf {
  if n == 0 {
    return Trsf::identity()
  }
  // by squaring, as gp_Trsf::Power; Int64 so that -min_value doesn't overflow
  let mut base = if n < 0 { self.inverse() } else { self }
  let mut k = n.to_int64().abs()
  let mut result = Trsf::identity()
  while k > 0L {
    if k % 2L == 1L {
      result = result.mul(base)
    }
    k = k / 2L
    if k > 0L {
      base = base.mul(base)
    }
  }
  result
}

///|
fn Trsf::apply_point(self : Trsf, p : Vector) -> Vector {
  self.rot.apply(p).multiply(self.scale) + self.loc
}

///|
/// gp_Dir::Transform: rotation only, reversed by a negative scale.
fn Trsf::apply_dir(self : Trsf, d : Vector) -> Vector {
  let r = self.rot.apply(d)
  if self.scale < 0.0 {
    -r
  } else {
    r
  }
}

///|
/// gp_Trsf::GetRotation.
fn Trsf::rotation_quaternion(self : Trsf) -> Quaternion {
  Quaternion::from_matrix(self.rot)
}

///|
/// gp_Trsf::SetTransformation(ToA3): global coordinates to the frame's local ones.
fn Trsf::to_frame(frame : Frame) -> Trsf {
  let m = Mat3::from_rows(frame.x_dir, frame.y_dir, frame.z_dir)
  { scale: 1.0, rot: m, loc: -m.apply(frame.origin), }
}

///|
/// gp_Trsf::SetTransformation(FromA1, ToA2).
fn Trsf::between(from : Frame, to : Frame) -> Trsf {
  let m = Mat3::from_rows(to.x_dir, to.y_dir, to.z_dir)
  let loc = -m.apply(to.origin)
  let ma1 = Mat3::from_cols(from.x_dir, from.y_dir, from.z_dir)
  let ma1loc = m.apply(from.origin)
  { scale: 1.0, rot: m.mul(ma1), loc: loc + ma1loc, }
}

// ---------------------------------------------------------------------------
// gp_Quaternion with OCCT's Euler-angle conventions (Ken Shoemake's scheme)

///|
priv struct Quaternion {
  x : Double
  y : Double
  z : Double
  w : Double
}

///|
/// OCCT's gp_EulerSequence_Parameters: first axis i (1-based), parity,
/// repeated-axis flag and whether rotations are about fixed axes.
priv struct EulerParams {
  i : Int32
  j : Int32
  k : Int32
  odd : Bool
  two : Bool
  extrinsic : Bool
}

///|
fn euler_params(order : @enums.RotationOrder) -> EulerParams {
  let (i, odd, two, extrinsic) = match order {
    ExtrinsicXYZ => (1, false, false, true)
    ExtrinsicXZY => (1, true, false, true)
    ExtrinsicYZX => (2, false, false, true)
    ExtrinsicYXZ => (2, true, false, true)
    ExtrinsicZXY => (3, false, false, true)
    ExtrinsicZYX => (3, true, false, true)
    // Intrinsic rotations equal extrinsic ones in reverse order
    IntrinsicXYZ => (3, true, false, false)
    IntrinsicXZY => (2, false, false, false)
    IntrinsicYZX => (1, true, false, false)
    IntrinsicYXZ => (3, false, false, false)
    IntrinsicZXY => (2, true, false, false)
    IntrinsicZYX => (1, false, false, false)
    ExtrinsicXYX => (1, false, true, true)
    ExtrinsicXZX => (1, true, true, true)
    ExtrinsicYZY => (2, false, true, true)
    ExtrinsicYXY => (2, true, true, true)
    ExtrinsicZXZ => (3, false, true, true)
    ExtrinsicZYZ => (3, true, true, true)
    IntrinsicXYX => (1, false, true, false)
    IntrinsicXZX => (1, true, true, false)
    IntrinsicYZY => (2, false, true, false)
    IntrinsicYXY => (2, true, true, false)
    IntrinsicZXZ => (3, false, true, false)
    IntrinsicZYZ => (3, true, true, false)
  }
  let p = if odd { 1 } else { 0 }
  { i, j: 1 + (i + p) % 3, k: 1 + (i + 1 - p) % 3, odd, two, extrinsic, }
}

///|
/// gp_Quaternion::SetEulerAngles (angles in radians).
fn Quaternion::from_euler(
  order : @enums.RotationOrder,
  alpha : Double,
  beta : Double,
  gamma : Double,
) -> Quaternion {
  let o = euler_params(order)
  let (a, c) = if o.extrinsic { (alpha, gamma) } else { (gamma, alpha) }
  let b = if o.odd { -beta } else { beta }
  let ti = 0.5 * a
  let tj = 0.5 * b
  let th = 0.5 * c
  let ci = @math.cos(ti)
  let cj = @math.cos(tj)
  let ch = @math.cos(th)
  let si = @math.sin(ti)
  let sj = @math.sin(tj)
  let sh = @math.sin(th)
  let cc = ci * ch
  let cs = ci * sh
  let sc = si * ch
  let ss = si * sh
  let v = FixedArray::make(4, 0.0) // w, x, y, z
  if o.two {
    v[o.i] = cj * (cs + sc)
    v[o.j] = sj * (cc + ss)
    v[o.k] = sj * (cs - sc)
    v[0] = cj * (cc - ss)
  } else {
    v[o.i] = cj * sc - sj * cs
    v[o.j] = cj * ss + sj * cc
    v[o.k] = cj * cs - sj * sc
    v[0] = cj * cc + sj * ss
  }
  if o.odd {
    v[o.j] = -v[o.j]
  }
  { x: v[1], y: v[2], z: v[3], w: v[0], }
}

///|
/// gp_Quaternion::GetMatrix.
fn Quaternion::to_matrix(self : Quaternion) -> Mat3 {
  let { x, y, z, w, } = self
  let s = 2.0 / (x * x + y * y + z * z + w * w)
  let x2 = x * s
  let y2 = y * s
  let z2 = z * s
  let xx = x * x2
  let xy = x * y2
  let xz = x * z2
  let yy = y * y2
  let yz = y * z2
  let zz = z * z2
  let wx = w * x2
  let wy = w * y2
  let wz = w * z2
  {
    a: [
      1.0 - (yy + zz),
      xy - wz,
      xz + wy,
      xy + wz,
      1.0 - (xx + zz),
      yz - wx,
      xz - wy,
      yz + wx,
      1.0 - (xx + yy),
    ],
  }
}

///|
/// gp_Quaternion::SetMatrix followed by Normalize.
fn Quaternion::from_matrix(m : Mat3) -> Quaternion {
  let tr = m.at(1, 1) + m.at(2, 2) + m.at(3, 3)
  let (x, y, z, w) = if tr > 0.0 {
    (
      m.at(3, 2) - m.at(2, 3),
      m.at(1, 3) - m.at(3, 1),
      m.at(2, 1) - m.at(1, 2),
      tr + 1.0,
    )
  } else if m.at(1, 1) > m.at(2, 2) && m.at(1, 1) > m.at(3, 3) {
    (
      1.0 + m.at(1, 1) - m.at(2, 2) - m.at(3, 3),
      m.at(1, 2) + m.at(2, 1),
      m.at(1, 3) + m.at(3, 1),
      m.at(3, 2) - m.at(2, 3),
    )
  } else if m.at(2, 2) > m.at(3, 3) {
    (
      m.at(1, 2) + m.at(2, 1),
      1.0 + m.at(2, 2) - m.at(1, 1) - m.at(3, 3),
      m.at(2, 3) + m.at(3, 2),
      m.at(1, 3) - m.at(3, 1),
    )
  } else {
    (
      m.at(1, 3) + m.at(3, 1),
      m.at(2, 3) + m.at(3, 2),
      1.0 + m.at(3, 3) - m.at(1, 1) - m.at(2, 2),
      m.at(2, 1) - m.at(1, 2),
    )
  }
  let n = (x * x + y * y + z * z + w * w).sqrt()
  let s = 1.0 / n
  { x: x * s, y: y * s, z: z * s, w: w * s, }
}

///|
/// gp_Quaternion::GetEulerAngles (radians).
fn Quaternion::to_euler(
  self : Quaternion,
  order : @enums.RotationOrder,
) -> (Double, Double, Double) {
  let m = self.to_matrix()
  let o = euler_params(order)
  let eps16 = 16.0 * 2.220446049250313e-16
  let mut alpha = 0.0
  let mut beta = 0.0
  let mut gamma = 0.0
  if o.two {
    let sy = (m.at(o.i, o.j) * m.at(o.i, o.j) + m.at(o.i, o.k) * m.at(o.i, o.k)).sqrt()
    if sy > eps16 {
      alpha = @math.atan2(m.at(o.i, o.j), m.at(o.i, o.k))
      gamma = @math.atan2(m.at(o.j, o.i), -m.at(o.k, o.i))
    } else {
      alpha = @math.atan2(-m.at(o.j, o.k), m.at(o.j, o.j))
      gamma = 0.0
    }
    beta = @math.atan2(sy, m.at(o.i, o.i))
  } else {
    let cy = (m.at(o.i, o.i) * m.at(o.i, o.i) + m.at(o.j, o.i) * m.at(o.j, o.i)).sqrt()
    if cy > eps16 {
      alpha = @math.atan2(m.at(o.k, o.j), m.at(o.k, o.k))
      gamma = @math.atan2(m.at(o.j, o.i), m.at(o.i, o.i))
    } else {
      alpha = @math.atan2(-m.at(o.j, o.k), m.at(o.j, o.j))
      gamma = 0.0
    }
    beta = @math.atan2(-m.at(o.k, o.i), cy)
  }
  if o.odd {
    alpha = -alpha
    beta = -beta
    gamma = -gamma
  }
  if o.extrinsic {
    (alpha, beta, gamma)
  } else {
    (gamma, beta, alpha)
  }
}

// ---------------------------------------------------------------------------
// gp_Ax3: a right-handed frame (build123d planes are always right-handed)

///|
priv struct Frame {
  origin : Vector
  x_dir : Vector
  y_dir : Vector
  z_dir : Vector
}

///|
/// gp_Ax3(P, N): the X direction OCCT picks when only the normal is given.
fn default_x_dir(n : Vector) -> Vector {
  let a = n.x
  let b = n.y
  let c = n.z
  let aa = a.abs()
  let ba = b.abs()
  let ca = c.abs()
  let d = if ba <= aa && ba <= ca {
    if aa > ca {
      Vector::new(-c, 0, a)
    } else {
      Vector::new(c, 0, -a)
    }
  } else if aa <= ba && aa <= ca {
    if ba > ca {
      Vector::new(0, -c, b)
    } else {
      Vector::new(0, c, -b)
    }
  } else if aa > ba {
    Vector::new(-b, a, 0)
  } else {
    Vector::new(b, -a, 0)
  }
  // already orthogonal to N; gp_Dir only normalises it
  d.normalized_unchecked()
}

///|
/// gp_Ax3(P, N, Vx): X is Vx projected onto the plane normal to N.
fn Frame::new(
  origin : Vector,
  n : Vector,
  vx : Vector,
) -> Frame raise ValueError {
  let z = n.normalized_unchecked()
  let xr = z.cross(vx.normalized_unchecked().cross(z))
  if xr.length() <= gp_resolution {
    raise ValueError("x_dir must not be parallel to z_dir")
  }
  let x = xr.normalized_unchecked()
  { origin, x_dir: x, y_dir: z.cross(x).normalized_unchecked(), z_dir: z, }
}

///|
fn Frame::from_normal(origin : Vector, n : Vector) -> Frame {
  let z = n.normalized_unchecked()
  let x = default_x_dir(z)
  { origin, x_dir: x, y_dir: z.cross(x).normalized_unchecked(), z_dir: z, }
}

///|
fn Frame::global() -> Frame {
  {
    origin: Vector::zero(),
    x_dir: Vector::new(1, 0, 0),
    y_dir: Vector::new(0, 1, 0),
    z_dir: Vector::new(0, 0, 1),
  }
}

// ---------------------------------------------------------------------------
// gp_Dir angle tests

///|
/// gp_Dir::Angle for unit vectors: accurate near 0 and pi.
fn dir_angle(a : Vector, b : Vector) -> Double {
  let cosinus = a.dot(b)
  if cosinus > -0.70710678118655 && cosinus < 0.70710678118655 {
    @math.acos(cosinus)
  } else {
    let sinus = a.cross(b).length()
    if cosinus < 0.0 {
      pi - @math.asin(sinus)
    } else {
      @math.asin(sinus)
    }
  }
}

///|
/// gp_Dir::AngleWithRef for unit vectors.
fn dir_angle_with_ref(a : Vector, b : Vector, vref : Vector) -> Double {
  let xyz = a.cross(b)
  let ang = dir_angle(a, b)
  if xyz.dot(vref) >= 0.0 {
    ang
  } else {
    -ang
  }
}

///|
fn dir_is_normal(a : Vector, b : Vector, tol : Double) -> Bool {
  (pi / 2.0 - dir_angle(a, b)).abs() <= tol
}

///|
fn dir_is_opposite(a : Vector, b : Vector, tol : Double) -> Bool {
  pi - dir_angle(a, b) <= tol
}

///|
fn dir_is_parallel(a : Vector, b : Vector, tol : Double) -> Bool {
  let ang = dir_angle(a, b)
  ang <= tol || pi - ang <= tol
}
