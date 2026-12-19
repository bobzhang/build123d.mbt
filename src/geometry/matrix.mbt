// build123d.geometry.Matrix: a 3x4 affine transform (OCCT gp_GTrsf).

///|
/// An affine transformation, the top three rows of a 4x4 matrix.
///
/// Like gp_GTrsf, a similarity (rotation, mirror, uniform scale and
/// translation) is held as a scale factor and an orthonormal matrix; any
/// other affine map (shear, non-uniform scale, projection) as a plain matrix.
struct Matrix {
  general : Bool
  mut scale : Double
  mut m : Mat3
  mut loc : Vector
}

///|
/// The identity transform (`Matrix()`).
pub fn Matrix::identity() -> Matrix {
  { general: false, scale: 1.0, m: Mat3::identity(), loc: Vector::zero(), }
}

///|
fn Matrix::from_trsf(t : Trsf) -> Matrix {
  { general: false, scale: t.scale, m: t.rot, loc: t.loc, }
}

///|
/// The similarity this matrix holds (gp_GTrsf::Trsf).
fn Matrix::to_trsf(self : Matrix) -> Trsf raise ValueError {
  if self.general {
    raise ValueError(
      "Matrix is not a rotation, translation, mirror or uniform scale",
    )
  }
  { scale: self.scale, rot: self.m, loc: self.loc, }
}

///|
/// `Matrix([[m11, m12, m13, m14], [m21, ...], [m31, ...]])`, optionally with
/// a fourth row that must be `[0, 0, 0, 1]`.
pub fn Matrix::from_rows(
  rows : Array[Array[Double]],
) -> Matrix raise ValueError {
  if !(rows.length() is (3 | 4)) || rows.iter().any(fn(r) { r.length() != 4 }) {
    raise ValueError("Matrix constructor requires 2d list of 4x3 or 4x4")
  }
  if rows.length() == 4 && rows[3] != [0.0, 0.0, 0.0, 1.0] {
    raise ValueError("Expected the last row to be [0,0,0,1]")
  }
  let values = FixedArray::make(12, 0.0)
  for i in 0..<3 {
    for j in 0..<4 {
      values[i * 4 + j] = rows[i][j]
    }
  }
  if is_similarity(values) {
    Matrix::from_trsf(trsf_from_values(values))
  } else {
    {
      general: true,
      scale: 1.0,
      m: {
        a: [
          values[0],
          values[1],
          values[2],
          values[4],
          values[5],
          values[6],
          values[8],
          values[9],
          values[10],
        ],
      },
      loc: Vector::new(values[3], values[7], values[11]),
    }
  }
}

///|
/// Is the 3x3 part a rotation or reflection times a uniform scale?
fn is_similarity(v : FixedArray[Double]) -> Bool {
  let m = Mat3::{ a: [v[0], v[1], v[2], v[4], v[5], v[6], v[8], v[9], v[10]], }
  let det = m.determinant()
  if det.abs() < tolerance * tolerance * tolerance {
    return false
  }
  let s = if det >= 0.0 {
    @math.pow(det.abs(), 1.0 / 3.0)
  } else {
    -@math.pow(det.abs(), 1.0 / 3.0)
  }
  for i in 0..<3 {
    for j in 0..<3 {
      let mut dot = 0.0
      for k in 0..<3 {
        dot += m.a[k * 3 + i] * m.a[k * 3 + j]
      }
      dot = dot / (s * s)
      let expected = if i == j { 1.0 } else { 0.0 }
      if (dot - expected).abs() > 1.0e-9 {
        return false
      }
    }
  }
  true
}

///|
/// gp_Trsf::SetValues: factor out the scale and orthogonalise.
fn trsf_from_values(v : FixedArray[Double]) -> Trsf {
  let m = Mat3::{ a: [v[0], v[1], v[2], v[4], v[5], v[6], v[8], v[9], v[10]], }
  let det = m.determinant()
  let s = if det > 0.0 {
    @math.pow(det, 1.0 / 3.0)
  } else {
    -@math.pow(-det, 1.0 / 3.0)
  }
  let unit = Mat3::{
    a: FixedArray::from_iter(m.a.iter().map(fn(x) { x / s })),
  }
  { scale: s, rot: orthogonalize(unit), loc: Vector::new(v[3], v[7], v[11]), }
}

///|
/// Gram-Schmidt on the columns, then on the rows (gp_Trsf::Orthogonalize).
fn orthogonalize(m : Mat3) -> Mat3 {
  let gs = fn(v1 : Vector, v2 : Vector, v3 : Vector) {
    let a = v1.normalized_unchecked()
    let b = (v2 - a.multiply(v2.dot(a))).normalized_unchecked()
    let c = (v3 - (a.multiply(v3.dot(a)) + b.multiply(v3.dot(b)))).normalized_unchecked()
    (a, b, c)
  }
  let (c1, c2, c3) = gs(m.col(1), m.col(2), m.col(3))
  let by_cols = Mat3::from_cols(c1, c2, c3)
  let row = fn(r : Int32) {
    Vector::new(by_cols.at(r, 1), by_cols.at(r, 2), by_cols.at(r, 3))
  }
  let (r1, r2, r3) = gs(row(1), row(2), row(3))
  Mat3::from_rows(r1, r2, r3)
}

///|
/// Element (row, col), zero-based; row 3 is the implied [0, 0, 0, 1].
pub fn Matrix::get(
  self : Matrix,
  row : Int32,
  col : Int32,
) -> Double raise ValueError {
  if row < 0 || row > 3 || col < 0 || col > 3 {
    raise ValueError("Out of bounds access into 4x4 matrix: (\{row}, \{col})")
  }
  if row == 3 {
    return if col == 3 { 1.0 } else { 0.0 }
  }
  self.value(row + 1, col + 1)
}

///|
/// gp_GTrsf::Value, 1-based.
fn Matrix::value(self : Matrix, r : Int32, c : Int32) -> Double {
  if c == 4 {
    match r {
      1 => self.loc.x
      2 => self.loc.y
      _ => self.loc.z
    }
  } else if self.general {
    self.m.at(r, c)
  } else {
    self.scale * self.m.at(r, c)
  }
}

///|
/// gp_GTrsf::Transforms: M v + t.
fn Matrix::apply(self : Matrix, v : Vector) -> Vector {
  let p = self.m.apply(v)
  let p = if !self.general && self.scale != 1.0 {
    p.multiply(self.scale)
  } else {
    p
  }
  p + self.loc
}

///|
/// Compose with a rotation of `angle` degrees about `axis`, applied first
/// (in place, like build123d).
pub fn Matrix::rotate(self : Matrix, axis : Axis, angle : Double) -> Unit {
  let r = Trsf::rotation_about(axis.position, axis.direction, radians(angle))
  if self.general {
    self.loc = self.loc + self.m.apply(r.loc)
    self.m = self.m.mul(r.rot)
  } else {
    let t = Trsf::{ scale: self.scale, rot: self.m, loc: self.loc, }.mul(r)
    self.scale = t.scale
    self.m = t.rot
    self.loc = t.loc
  }
}

///|
/// The inverse transform. Raises for a singular (projecting) matrix.
pub fn Matrix::inverse(self : Matrix) -> Matrix raise ValueError {
  if !self.general {
    return Matrix::from_trsf(
      Trsf::{ scale: self.scale, rot: self.m, loc: self.loc, }.inverse(),
    )
  }
  let a = self.m.a
  let adj = [
    a[4] * a[8] - a[5] * a[7],
    -(a[1] * a[8] - a[2] * a[7]),
    a[1] * a[5] - a[2] * a[4],
    -(a[3] * a[8] - a[5] * a[6]),
    a[0] * a[8] - a[2] * a[6],
    -(a[0] * a[5] - a[2] * a[3]),
    a[3] * a[7] - a[4] * a[6],
    -(a[0] * a[7] - a[1] * a[6]),
    a[0] * a[4] - a[1] * a[3],
  ]
  let det = a[0] * adj[0] + a[1] * adj[3] + a[2] * adj[6]
  if det.abs() <= gp_resolution {
    raise ValueError("Matrix has zero determinant")
  }
  let inv = Mat3::{
    a: FixedArray::from_iter(adj.iter().map(fn(x) { x / det })),
  }
  { general: true, scale: 1.0, m: inv, loc: -inv.apply(self.loc), }
}

///|
/// Transform a point (`matrix.multiply(vector)`).
pub fn Matrix::multiply_vector(self : Matrix, v : Vector) -> Vector {
  self.apply(v)
}

///|
/// The product applying `other` first, then this matrix.
pub fn Matrix::multiply(self : Matrix, other : Matrix) -> Matrix {
  let rows = []
  for row in 0..<3 {
    let r = []
    for col in 0..<4 {
      let mut sum = 0.0
      for k in 0..<3 {
        sum += self.value(row + 1, k + 1) *
          (if k < 3 { other.value(k + 1, col + 1) } else { 0.0 })
      }
      // other's implied fourth row contributes only to the last column
      if col == 3 {
        sum += self.value(row + 1, 4)
      }
      r.push(sum)
    }
    rows.push(r)
  }
  Matrix::from_rows(rows) catch {
    _ => abort("unreachable")
  }
}

///|
pub impl Mul for Matrix with fn mul(self, other) {
  self.multiply(other)
}

///|
/// All 16 values, column by column (glTF order).
pub fn Matrix::transposed_list(self : Matrix) -> Array[Double] {
  let data = []
  for i in 1..<=3 {
    let r = []
    for j in 1..<=4 {
      r.push(self.value(i, j))
    }
    data.push(r)
  }
  data.push([0.0, 0.0, 0.0, 1.0])
  let out = []
  for i in 0..<4 {
    for j in 0..<4 {
      out.push(data[j][i])
    }
  }
  out
}

///|
/// The four rows as nested arrays.
pub fn Matrix::to_rows(self : Matrix) -> Array[Array[Double]] {
  let rows = []
  for i in 1..<=3 {
    rows.push([
      self.value(i, 1),
      self.value(i, 2),
      self.value(i, 3),
      self.value(i, 4),
    ])
  }
  rows.push([0.0, 0.0, 0.0, 1.0])
  rows
}

///|
/// build123d's `repr(matrix)`, a valid Python expression.
pub fn Matrix::repr(self : Matrix) -> String {
  let t = self.transposed_list()
  let rows = []
  for i in 0..<4 {
    rows.push(
      "[" + [t[i], t[i + 4], t[i + 8], t[i + 12]].map(py_repr).join(", ") + "]",
    )
  }
  "Matrix([" + rows.join(",\n        ") + "])"
}

///|
pub impl Show for Matrix with fn output(self, logger) {
  logger.write_string(self.repr())
}

///|
/// Singular value decomposition of the linear part: `left`, the scales and
/// `right`, with linear = left * diag(scales) * right. `left` and `right` are
/// proper rotations; a mirroring transform has a negative last scale.
/// Scales are in descending order of magnitude.
pub fn Matrix::svd(self : Matrix) -> (Matrix, Vector, Matrix) {
  let a = Mat3::{
    a: [
      self.value(1, 1),
      self.value(1, 2),
      self.value(1, 3),
      self.value(2, 1),
      self.value(2, 2),
      self.value(2, 3),
      self.value(3, 1),
      self.value(3, 2),
      self.value(3, 3),
    ],
  }
  let (u, s, vt) = svd3(a)
  let s = s.copy()
  let u = u.a.copy()
  let vt = vt.a.copy()
  if Mat3::{ a: u, }.determinant() < 0.0 {
    for r in 0..<3 {
      u[r * 3 + 2] = -u[r * 3 + 2]
    }
    s[2] = -s[2]
  }
  if Mat3::{ a: vt, }.determinant() < 0.0 {
    for c in 0..<3 {
      vt[6 + c] = -vt[6 + c]
    }
    s[2] = -s[2]
  }
  let as_matrix = fn(m : FixedArray[Double]) {
    Matrix::from_rows([
      [m[0], m[1], m[2], 0.0],
      [m[3], m[4], m[5], 0.0],
      [m[6], m[7], m[8], 0.0],
    ]) catch {
      _ => abort("unreachable")
    }
  }
  (as_matrix(u), Vector::new(s[0], s[1], s[2]), as_matrix(vt))
}

///|
/// SVD of a 3x3 matrix by Jacobi eigen-decomposition of A^T A:
/// returns U, singular values (descending, >= 0) and V^T.
fn svd3(a : Mat3) -> (Mat3, FixedArray[Double], Mat3) {
  // work on A / max|a_ij| so that A^T A neither under- nor overflows and the
  // absolute stopping threshold below is relative to the matrix
  let amax = a.a.fold(init=0.0, fn(m, x) { m.max(x.abs()) })
  if amax == 0.0 {
    return (Mat3::identity(), FixedArray::make(3, 0.0), Mat3::identity())
  }
  let a_unit = a.scaled(1.0 / amax)
  // B = A^T A, symmetric
  let b = a_unit.transpose().mul(a_unit).a.copy()
  let v = Mat3::identity().a.copy()
  for _ in 0..<64 {
    let off = b[1] * b[1] + b[2] * b[2] + b[5] * b[5]
    if off < 1.0e-30 {
      break
    }
    for pq in [(0, 1), (0, 2), (1, 2)] {
      let (p, q) = pq
      let bpq = b[p * 3 + q]
      if bpq.abs() < 1.0e-300 {
        continue
      }
      let theta = (b[q * 3 + q] - b[p * 3 + p]) / (2.0 * bpq)
      let t = (if theta >= 0.0 { 1.0 } else { -1.0 }) /
        (theta.abs() + (theta * theta + 1.0).sqrt())
      let c = 1.0 / (t * t + 1.0).sqrt()
      let s = t * c
      // B = J^T B J
      for k in 0..<3 {
        let bkp = b[k * 3 + p]
        let bkq = b[k * 3 + q]
        b[k * 3 + p] = c * bkp - s * bkq
        b[k * 3 + q] = s * bkp + c * bkq
      }
      for k in 0..<3 {
        let bpk = b[p * 3 + k]
        let bqk = b[q * 3 + k]
        b[p * 3 + k] = c * bpk - s * bqk
        b[q * 3 + k] = s * bpk + c * bqk
      }
      for k in 0..<3 {
        let vkp = v[k * 3 + p]
        let vkq = v[k * 3 + q]
        v[k * 3 + p] = c * vkp - s * vkq
        v[k * 3 + q] = s * vkp + c * vkq
      }
    }
  }
  // sort eigenvalues descending
  let order = [0, 1, 2]
  order.sort_by(fn(i, j) { b[j * 3 + j].compare(b[i * 3 + i]) })
  let sv = FixedArray::make(3, 0.0)
  let vcols = []
  for n in 0..<3 {
    let i = order[n]
    vcols.push(Vector::new(v[i], v[3 + i], v[6 + i]))
  }
  // U columns = A v / sigma. sigma comes from |A v| rather than from the
  // square root of an eigenvalue of A^T A, which is only accurate to
  // sqrt(eps) * sigma_max: a zero singular value would come out as ~1e-8.
  // Each column is made orthogonal to the previous ones; where the remainder
  // vanishes (rank deficiency) the basis is completed instead.
  let ucols : Array[Vector] = []
  let cutoff = 1.0e-12 * a_unit.apply(vcols[0]).length()
  for n in 0..<3 {
    let mut w = a_unit.apply(vcols[n])
    for u in ucols {
      w = w - u.multiply(w.dot(u))
    }
    let len = w.length()
    if len > cutoff {
      sv[n] = len * amax
      ucols.push(w.multiply(1.0 / len))
    } else if n == 2 {
      ucols.push(ucols[0].cross(ucols[1]).normalized_unchecked())
    } else {
      // any unit vector orthogonal to the previous columns
      let mut trial = Vector::new(1, 0, 0)
      if n == 1 && ucols[0].x.abs() >= 0.9 {
        trial = Vector::new(0, 1, 0)
      }
      for u in ucols {
        trial = trial - u.multiply(trial.dot(u))
      }
      ucols.push(trial.normalized_unchecked())
    }
  }
  (
    Mat3::from_cols(ucols[0], ucols[1], ucols[2]),
    sv,
    Mat3::from_rows(vcols[0], vcols[1], vcols[2]),
  )
}
