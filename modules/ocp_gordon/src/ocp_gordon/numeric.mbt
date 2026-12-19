// Numerical helpers: OCCT's Epsilon/NextAfter and Precision constants, and
// a dense linear solver standing in for numpy.linalg.solve.

///|
/// Precision::Confusion().
pub const PRECISION_CONFUSION : Double = 1.0e-7

///|
/// Precision::PConfusion().
pub const PRECISION_PCONFUSION : Double = 1.0e-9

///|
/// Precision::Approximation().
pub const PRECISION_APPROXIMATION : Double = 1.0e-6

///|
/// gp::Resolution().
let gp_resolution : Double = 2.2250738585072014e-308 * 1.0e16

///|
/// The next representable double after `x` in the direction of `toward`.
fn next_after(x : Double, toward : Double) -> Double {
  if x.is_nan() || toward.is_nan() {
    return @double.not_a_number
  }
  if x == toward {
    return toward
  }
  if x == 0.0 {
    let tiny = 1L.reinterpret_as_double()
    return if toward > 0.0 { tiny } else { -tiny }
  }
  let bits = x.reinterpret_as_int64()
  let up = (toward > x) == (x > 0.0)
  (if up { bits + 1L } else { bits - 1L }).reinterpret_as_double()
}

///|
/// OCCT's Epsilon(x): the gap from |x| to the next double away from zero.
fn epsilon(x : Double) -> Double {
  if x >= 0.0 {
    next_after(x, @double.max_value) - x
  } else {
    x - next_after(x, @double.min_value)
  }
}

///|
/// Solve A X = B (A n x n, B n x m, row-major arrays of rows) by LU
/// decomposition with partial pivoting, as numpy.linalg.solve does
/// (LAPACK gesv). Raises when a pivot is exactly zero.
fn solve_linear(
  a : Array[Array[Double]],
  b : Array[Array[Double]],
) -> Array[Array[Double]] raise GordonError {
  let n = a.length()
  let lu = a.map(row => row.copy())
  let x = b.map(row => row.copy())
  for k in 0..<n {
    // pivot: the largest magnitude in column k
    let mut p = k
    let mut best = lu[k][k].abs()
    for i in (k + 1)..<n {
      if lu[i][k].abs() > best {
        best = lu[i][k].abs()
        p = i
      }
    }
    if best == 0.0 {
      raise RuntimeError("Singular matrix")
    }
    if p != k {
      let t = lu[p]
      lu[p] = lu[k]
      lu[k] = t
      let tb = x[p]
      x[p] = x[k]
      x[k] = tb
    }
    let pivot = lu[k][k]
    for i in (k + 1)..<n {
      let f = lu[i][k] / pivot
      if f != 0.0 {
        lu[i][k] = f
        for j in (k + 1)..<n {
          lu[i][j] = lu[i][j] - f * lu[k][j]
        }
        for j in 0..<x[i].length() {
          x[i][j] = x[i][j] - f * x[k][j]
        }
      } else {
        lu[i][k] = 0.0
      }
    }
  }
  // back substitution
  for kk in 0..<n {
    let k = n - 1 - kk
    for j in 0..<x[k].length() {
      let mut s = x[k][j]
      for i in (k + 1)..<n {
        s = s - lu[k][i] * x[i][j]
      }
      x[k][j] = s / lu[k][k]
    }
  }
  x
}

///|
/// A zero matrix of `rows` x `cols`.
fn zeros(rows : Int32, cols : Int32) -> Array[Array[Double]] {
  Array::makei(rows, _ => Array::make(cols, 0.0))
}
