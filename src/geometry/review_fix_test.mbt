// Regression tests for fixes from the external library review.

///|
fn rf_close(a : Double, b : Double, tol : Double, what : String) -> Unit raise {
  if !((a - b).abs() <= tol) {
    fail("\{what}: \{a} != \{b} (tol \{tol})")
  }
}

///|
/// `left` and `right` are orthonormal with determinant +1, and
/// left * diag(scales) * right reproduces the matrix (relative to its size).
fn rf_check_svd(m : @geometry.Matrix, expected : Array[Double]) -> Unit raise {
  let (left, scales, right) = m.svd()
  let size = expected.fold(init=0.0, fn(acc, s) { acc.max(s.abs()) })
  let s = scales.to_array()
  for i in 0..<3 {
    rf_close(s[i], expected[i], size * 1.0e-9, "scale \{i}")
  }
  for factor in [left, right] {
    for i in 0..<3 {
      for j in 0..<3 {
        let mut dot = 0.0
        for k in 0..<3 {
          dot += factor.get(k, i) * factor.get(k, j)
        }
        rf_close(dot, if i == j { 1.0 } else { 0.0 }, 1.0e-9, "orthonormal")
      }
    }
    let x = factor.multiply_vector(@geometry.Vector::new(1, 0, 0))
    let y = factor.multiply_vector(@geometry.Vector::new(0, 1, 0))
    let z = factor.multiply_vector(@geometry.Vector::new(0, 0, 1))
    rf_close(x.cross(y).dot(z), 1.0, 1.0e-9, "determinant")
  }
  let diagonal = @geometry.Matrix::from_rows([
    [s[0], 0, 0, 0],
    [0, s[1], 0, 0],
    [0, 0, s[2], 0],
  ])
  let product = left.multiply(diagonal).multiply(right)
  for r in 0..<3 {
    for c in 0..<3 {
      rf_close(product.get(r, c), m.get(r, c), size * 1.0e-9, "product")
    }
  }
}

///|
test "svd of a rotated rank-1 matrix" {
  // u v^T with u = v = (1, 1, 0) / sqrt 2
  rf_check_svd(
    @geometry.Matrix::from_rows([
      [0.5, 0.5, 0, 0],
      [0.5, 0.5, 0, 0],
      [0, 0, 0, 0],
    ]),
    [1.0, 0.0, 0.0],
  )
}

///|
test "svd of a tilted rank-2 projection" {
  // I - n n^T, n = (1, 1, 1) / sqrt 3
  let a = 2.0 / 3.0
  let b = -1.0 / 3.0
  rf_check_svd(
    @geometry.Matrix::from_rows([[a, b, b, 0], [b, a, b, 0], [b, b, a, 0]]),
    [1.0, 1.0, 0.0],
  )
}

///|
test "svd of a small and of a large matrix" {
  let s1 = (3.0 + 5.0.sqrt()).sqrt()
  let s3 = (3.0 - 5.0.sqrt()).sqrt()
  for k in [1.0e-100, 1.0e-8, 1.0, 1.0e100] {
    rf_check_svd(
      @geometry.Matrix::from_rows([
        [2.0 * k, k, 0, 0],
        [0, k, 0, 0],
        [0, 0, k, 0],
      ]),
      [s1 * k, k, s3 * k],
    )
  }
  rf_check_svd(
    @geometry.Matrix::from_rows([[0, 0, 0, 1], [0, 0, 0, 2], [0, 0, 0, 3]]),
    [0.0, 0.0, 0.0],
  )
}

///|
test "intersect anti-parallel coincident axes" {
  // numpy's least-squares (minimum norm) answer, as in build123d: the midpoint
  let a = @geometry.Axis::new(
    @geometry.Vector::new(0, 0, 0),
    @geometry.Vector::new(1, 0, 0),
  )
  let b = @geometry.Axis::new(
    @geometry.Vector::new(5, 0, 0),
    @geometry.Vector::new(-1, 0, 0),
  )
  let mid = @geometry.Vec(@geometry.Vector::new(2.5, 0, 0))
  assert_true(a.intersect(Ax(b)) == Some(mid))
  assert_true(b.intersect(Ax(a)) == Some(mid))
}

///|
test "location power with large exponents" {
  let quarter = @geometry.Location::rotation(z=90.0)
  assert_true(quarter.pow(1_000_000_001) == quarter)
  assert_true(quarter.pow(-2147483648) == @geometry.Location::identity())
  assert_true(quarter.pow(-3) == quarter)
  let moved = @geometry.Location::pos(x=1, y=2, z=3)
  assert_true(moved.pow(-5).position() == @geometry.Vector::new(-5, -10, -15))
}

///|
test "hex colour names with non-BMP characters raise" {
  for name in ["#😀1", "#12😀", "#😀😀😀", "#1234😀"] {
    rf_raises(name, () => @geometry.Color::from_name(name) |> ignore)
  }
}

///|
test "categorical_set with a negative count raises" {
  rf_raises("count -1", () => @geometry.Color::categorical_set(-1) |> ignore)
  assert_eq(@geometry.Color::categorical_set(0).length(), 0)
}

///|
test "py_round rounds the exact binary value, like Python" {
  let cases : Array[(Double, Int32, Double)] = [
    (0.15, 1, 0.1),
    (0.35, 1, 0.3),
    (0.295, 2, 0.29),
    (2.675, 2, 2.67),
    (0.5e-5, 5, 1.0e-5),
    (-1.5e-5, 5, -2.0e-5),
    (2.5, 0, 2.0),
    (1234.5, -1, 1230.0),
    (123.0, -400, 0.0),
    (1.0e-310, 309, 0.0),
    (5.0e17 + 64.0, -2, 5.0e17 + 128.0),
    (1.0e300, 400, 1.0e300),
  ]
  for c in cases {
    let (x, n, want) = c
    let got = @geometry.py_round(x, n)
    if got != want {
      fail("round(\{x}, \{n}) = \{got}, want \{want}")
    }
  }
  // signed zeros
  assert_true(1.0 / @geometry.py_round(-0.4, 0) < 0.0)
  assert_true(1.0 / @geometry.py_round(-123.0, -400) < 0.0)
}

///|
test "py_format_f and py_format_g use the exact binary value" {
  let f : Array[(Double, Int32, String)] = [
    (2.675, 2, "2.67"),
    (0.15, 1, "0.1"),
    (0.005, 2, "0.01"),
    (0.1, 20, "0.10000000000000000555"),
    (123456789.0, 3, "123456789.000"),
    (0.5, 0, "0"),
    (1.5, 0, "2"),
    (2.5, 0, "2"),
    (9.995, 2, "9.99"),
    (-0.0, 2, "-0.00"),
    (1.0e16, 2, "10000000000000000.00"),
  ]
  for c in f {
    let (x, p, want) = c
    assert_eq(@geometry.py_format_f(x, p), want)
  }
  let g : Array[(Double, Int32, String)] = [
    (2.675, 3, "2.67"),
    (0.1, 20, "0.10000000000000000555"),
    (1.0e22, 3, "1e+22"),
    (5.0e-324, 3, "4.94e-324"),
    (99999.5, 5, "1e+05"),
    (0.0001234, 3, "0.000123"),
  ]
  for c in g {
    let (x, p, want) = c
    assert_eq(@geometry.py_format_g(x, p), want)
  }
}

///|
fn rf_raises(what : String, f : () -> Unit raise) -> Unit raise {
  let raised = try {
    f()
    false
  } catch {
    @geometry.ValueError(_) => true
    _ => false
  }
  if !raised {
    fail("\{what}: expected ValueError")
  }
}

///|
test "svd of generic rank-deficient matrices" {
  let u = [1.0, 2.0, 3.0]
  let v = [0.3, -0.5, 0.7]
  let w = [-0.2, 0.9, 0.4]
  let nu = (1.0 + 4.0 + 9.0).sqrt()
  let nv = (0.09 + 0.25 + 0.49).sqrt()
  // rank 1: u v^T
  let rank1 = @geometry.Matrix::from_rows(
    (0)
    .until(3)
    .map(i => [u[i] * v[0], u[i] * v[1], u[i] * v[2], 0.0])
    .collect(),
  )
  rf_check_svd(rank1, [nu * nv, 0.0, 0.0])
  // rank 2: u v^T + w w^T has singular values from the 2x2 problem; just
  // check the zero one and the factorisation
  let rank2 = @geometry.Matrix::from_rows(
    (0)
    .until(3)
    .map(i => {
      [
        u[i] * v[0] + w[i] * w[0],
        u[i] * v[1] + w[i] * w[1],
        u[i] * v[2] + w[i] * w[2],
        0.0,
      ]
    })
    .collect(),
  )
  let (_, s, _) = rank2.svd()
  rf_check_svd(rank2, [s.x, s.y, 0.0])
}
