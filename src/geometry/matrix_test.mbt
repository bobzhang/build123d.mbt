// Port of build123d tests/test_direct_api/test_matrix.py
// Python `Matrix(rows)` is `Matrix::from_rows`, `m[r, c]` is `Matrix::get`,
// `m.multiply(vector)` is `Matrix::multiply_vector`.

///|
/// Python `assertAlmostEqual(a, b, places)` for floats.
fn mat_t_almost_f(a : Double, b : Double, places~ : Int32 = 7) -> Unit raise {
  if a == b {
    return
  }
  let d = (a - b).abs()
  if @geometry.py_round(d, places) != 0.0 {
    fail("\{a} != \{b} within \{places} places (diff \{d})")
  }
}

///|
/// Python `assertAlmostEqual(a, b, places)` for Vectors: passes when
/// `a == b` (build123d Vector equality), else `round(abs(a - b), places) == 0`.
fn mat_t_almost_v(
  a : @geometry.Vector,
  b : @geometry.Vector,
  places : Int32,
) -> Unit raise {
  if a == b {
    return
  }
  let d = (a - b).length()
  if @geometry.py_round(d, places) != 0.0 {
    fail("\{a.repr()} != \{b.repr()} within \{places} places (diff \{d})")
  }
}

///|
fn mat_t_v(x : Double, y : Double, z : Double) -> @geometry.Vector {
  @geometry.Vector::new(x, y, z)
}

///|
fn mat_t_vals(m : @geometry.Matrix) -> Array[Array[Double]] raise {
  let out = []
  for r in 0..<4 {
    let row = []
    for c in 0..<4 {
      row.push(m.get(r, c))
    }
    out.push(row)
  }
  out
}

///|
fn mat_t_raises(f : () -> Unit raise) -> Bool {
  try {
    f()
    false
  } catch {
    _ => true
  }
}

///|
fn mat_t_almost_equal(
  m : @geometry.Matrix,
  target : Array[Array[Double]],
) -> Unit raise {
  for r, row in target {
    for c, target_value in row {
      mat_t_almost_f(m.get(r, c), target_value)
    }
  }
}

///|
test "Matrix: test_matrix_creation_and_access" {
  // default constructor creates a 4x4 identity matrix
  let m = @geometry.Matrix::identity()
  let identity : Array[Array[Double]] = [
    [1.0, 0.0, 0.0, 0.0],
    [0.0, 1.0, 0.0, 0.0],
    [0.0, 0.0, 1.0, 0.0],
    [0.0, 0.0, 0.0, 1.0],
  ]
  assert_eq(identity, mat_t_vals(m))
  let vals4x4 : Array[Array[Double]] = [
    [1.0, 0.0, 0.0, 1.0],
    [0.0, 1.0, 0.0, 2.0],
    [0.0, 0.0, 1.0, 3.0],
    [0.0, 0.0, 0.0, 1.0],
  ]

  // test constructor with 16-value input (list and tuple are the same here)
  let m = @geometry.Matrix::from_rows(vals4x4)
  assert_eq(vals4x4, mat_t_vals(m))

  // test constructor with 12-value input (the last 4 are an implied [0,0,0,1])
  let m = @geometry.Matrix::from_rows(vals4x4[:3].to_owned())
  assert_eq(vals4x4, mat_t_vals(m))

  // Test 16-value input with invalid values for the last 4
  let invalid : Array[Array[Double]] = [
    [1.0, 0.0, 0.0, 1.0],
    [0.0, 1.0, 0.0, 2.0],
    [0.0, 0.0, 1.0, 3.0],
    [1.0, 2.0, 3.0, 4.0],
  ]
  assert_true(
    mat_t_raises(fn() raise { @geometry.Matrix::from_rows(invalid) |> ignore }),
  )
  // skipped: Matrix("invalid") TypeError - ruled out by the type system
  // Test input with invalid size (Python: TypeError; here ValueError)
  assert_true(
    mat_t_raises(fn() raise {
      @geometry.Matrix::from_rows([[1, 2, 3, 4], [1, 2, 3], [1, 2, 3, 4]])
      |> ignore
    }),
  )
  // skipped: Matrix([1, 2, 3]) TypeError - flat list ruled out by the type system
  // skipped: Matrix([[1, 2, 3, 4], "abc", [1, 2, 3, 4]]) TypeError - ruled out by the type system

  // test out-of-bounds access (Python: IndexError; here ValueError)
  let m = @geometry.Matrix::identity()
  assert_true(mat_t_raises(fn() raise { m.get(0, 4) |> ignore }))
  assert_true(mat_t_raises(fn() raise { m.get(4, 0) |> ignore }))
  // skipped: m["ab"] IndexError - ruled out by the type system

  // test __repr__ methods
  let m = @geometry.Matrix::from_rows(vals4x4)
  let m_repr = "Matrix([[1.0, 0.0, 0.0, 1.0],\n        [0.0, 1.0, 0.0, 2.0],\n        [0.0, 0.0, 1.0, 3.0],\n        [0.0, 0.0, 0.0, 1.0]])"
  assert_eq(m.repr(), m_repr)
  // str(eval(repr(m))): rebuild from the rows and take str()
  assert_eq("\{@geometry.Matrix::from_rows(m.to_rows())}", m_repr)
}

///|
test "Matrix: test_matrix_functionality" {
  // Test rotate methods
  let root_3_over_2 = 3.0.sqrt() / 2.0
  let m_rotate_x_30 : Array[Array[Double]] = [
    [1, 0, 0, 0],
    [0, root_3_over_2, -1.0 / 2.0, 0],
    [0, 1.0 / 2.0, root_3_over_2, 0],
    [0, 0, 0, 1],
  ]
  let mx = @geometry.Matrix::identity()
  mx.rotate(@geometry.Axis::x(), 30)
  mat_t_almost_equal(mx, m_rotate_x_30)
  let m_rotate_y_30 : Array[Array[Double]] = [
    [root_3_over_2, 0, 1.0 / 2.0, 0],
    [0, 1, 0, 0],
    [-1.0 / 2.0, 0, root_3_over_2, 0],
    [0, 0, 0, 1],
  ]
  let my = @geometry.Matrix::identity()
  my.rotate(@geometry.Axis::y(), 30)
  mat_t_almost_equal(my, m_rotate_y_30)
  let m_rotate_z_30 : Array[Array[Double]] = [
    [root_3_over_2, -1.0 / 2.0, 0, 0],
    [1.0 / 2.0, root_3_over_2, 0, 0],
    [0, 0, 1, 0],
    [0, 0, 0, 1],
  ]
  let mz = @geometry.Matrix::identity()
  mz.rotate(@geometry.Axis::z(), 30)
  mat_t_almost_equal(mz, m_rotate_z_30)

  // Test matrix multiply vector
  let v = mat_t_v(1, 0, 0)
  mat_t_almost_v(mz.multiply_vector(v), mat_t_v(root_3_over_2, 1.0 / 2.0, 0), 7)

  // The same rotation written as a list must multiply a vector too
  let mz_list = @geometry.Matrix::from_rows(m_rotate_z_30)
  mat_t_almost_v(
    mz_list.multiply_vector(v),
    mat_t_v(root_3_over_2, 1.0 / 2.0, 0),
    7,
  )

  // A list-built matrix rotated afterwards keeps working
  let m_list_identity = @geometry.Matrix::from_rows([
    [1, 0, 0, 0],
    [0, 1, 0, 0],
    [0, 0, 1, 0],
  ])
  m_list_identity.rotate(@geometry.Axis::z(), 30)
  mat_t_almost_v(
    m_list_identity.multiply_vector(v),
    mat_t_v(root_3_over_2, 1.0 / 2.0, 0),
    7,
  )

  // Test matrix multiply matrix
  let m_rotate_xy_30 : Array[Array[Double]] = [
    [root_3_over_2, 0, 1.0 / 2.0, 0],
    [1.0 / 4.0, root_3_over_2, -root_3_over_2 / 2.0, 0],
    [-root_3_over_2 / 2.0, 1.0 / 2.0, 3.0 / 4.0, 0],
    [0, 0, 0, 1],
  ]
  let mxy = mx.multiply(my)
  mat_t_almost_equal(mxy, m_rotate_xy_30)

  // Test matrix inverse
  let vals4x4 : Array[Array[Double]] = [
    [1, 2, 3, 4],
    [5, 1, 6, 7],
    [8, 9, 1, 10],
    [0, 0, 0, 1],
  ]
  let vals4x4_invert : Array[Array[Double]] = [
    [-53.0 / 144.0, 25.0 / 144.0, 1.0 / 16.0, -53.0 / 144.0],
    [43.0 / 144.0, -23.0 / 144.0, 1.0 / 16.0, -101.0 / 144.0],
    [37.0 / 144.0, 7.0 / 144.0, -1.0 / 16.0, -107.0 / 144.0],
    [0, 0, 0, 1],
  ]
  let m = @geometry.Matrix::from_rows(vals4x4).inverse()
  mat_t_almost_equal(m, vals4x4_invert)

  // Test matrix created from transfer function. Python builds a gp_Trsf
  // rotation of pi about X; the closest public route is a Location's matrix.
  let theta = @math.PI
  let m = @geometry.Location::rotation_about(
    @geometry.Axis::x(),
    theta * 180.0 / @math.PI,
  ).to_matrix()
  let rot_x_matrix : Array[Array[Double]] = [
    [1, 0, 0, 0],
    [0, @math.cos(theta), -@math.sin(theta), 0],
    [0, @math.sin(theta), @math.cos(theta), 0],
    [0, 0, 0, 1],
  ]
  mat_t_almost_equal(m, rot_x_matrix)
  // skipped: copy.copy / copy.deepcopy of the matrix - copy
}

// skipped: TestMatrixValidation.test_unexpected_positional_type - TypeError (type system)

// skipped: TestMatrixValidation.test_unexpected_keyword - Python kwargs dispatch

// skipped: TestMatrixValidation.test_elements_must_be_numbers - TypeError (type system)

///|
test "Matrix: test_list_translation_multiplies_vector" {
  let translation = @geometry.Matrix::from_rows([
    [1, 0, 0, 1],
    [0, 1, 0, 2],
    [0, 0, 1, 3],
    [0, 0, 0, 1],
  ])
  // skipped: translation.wrapped.Form() != gp_Other - OCCT wrapped object
  mat_t_almost_v(
    translation.multiply_vector(mat_t_v(10, 20, 30)),
    mat_t_v(11, 22, 33),
    7,
  )
  assert_eq(translation.get(0, 0), 1.0)
  assert_eq(translation.get(1, 3), 2.0)
}

///|
test "Matrix: test_list_similarity_is_recognised" {
  let c = @math.cos(30.0 * @math.PI / 180.0)
  let s = @math.sin(30.0 * @math.PI / 180.0)
  let rotation_scale_mirror = @geometry.Matrix::from_rows([
    [-2.0 * c, 2.0 * s, 0, 5],
    [2.0 * s, 2.0 * c, 0, 0],
    [0, 0, 2, 0],
  ])
  // skipped: rotation_scale_mirror.wrapped.Form() != gp_Other - OCCT wrapped object
  mat_t_almost_v(
    rotation_scale_mirror.multiply_vector(mat_t_v(1, 0, 0)),
    mat_t_v(5.0 - 2.0 * c, 2.0 * s, 0),
    7,
  )
  // skipped: rotation_scale_mirror.wrapped.Trsf() - OCCT wrapped object
}

///|
fn mat_t_reconstruct(matrix : @geometry.Matrix) -> @geometry.Vector raise {
  let (left, scales, right) = matrix.svd()
  let diagonal = @geometry.Matrix::from_rows([
    [scales.x, 0, 0, 0],
    [0, scales.y, 0, 0],
    [0, 0, scales.z, 0],
  ])
  let product = left.multiply(diagonal).multiply(right)
  for r in 0..<3 {
    for col in 0..<3 {
      mat_t_almost_f(product.get(r, col), matrix.get(r, col), places=9)
    }
  }
  // both factors are proper rotations
  for factor in [left, right] {
    mat_t_almost_f(
      factor
      .multiply_vector(mat_t_v(1, 0, 0))
      .cross(factor.multiply_vector(mat_t_v(0, 1, 0)))
      .dot(factor.multiply_vector(mat_t_v(0, 0, 1))),
      1.0,
      places=9,
    )
  }
  scales
}

///|
test "Matrix: test_svd_of_rotation_scale_and_mirror" {
  let c = @math.cos(30.0 * @math.PI / 180.0)
  let s = @math.sin(30.0 * @math.PI / 180.0)
  let rotation = @geometry.Matrix::from_rows([
    [c, -s, 0, 0],
    [s, c, 0, 0],
    [0, 0, 1, 0],
  ])
  mat_t_almost_v(mat_t_reconstruct(rotation), mat_t_v(1, 1, 1), 9)
  let uniform = @geometry.Matrix::from_rows([
    [2, 0, 0, 5],
    [0, 2, 0, 0],
    [0, 0, 2, 0],
  ])
  mat_t_almost_v(mat_t_reconstruct(uniform), mat_t_v(2, 2, 2), 9)
  let stretch = @geometry.Matrix::from_rows([
    [3, 0, 0, 0],
    [0, 1, 0, 0],
    [0, 0, 2, 0],
  ])
  mat_t_almost_v(mat_t_reconstruct(stretch), mat_t_v(3, 2, 1), 9)
  let mirror = @geometry.Matrix::from_rows([
    [-1, 0, 0, 0],
    [0, 1, 0, 0],
    [0, 0, 1, 0],
  ])
  mat_t_almost_v(mat_t_reconstruct(mirror), mat_t_v(1, 1, -1), 9)
}

// skipped: TestMatrixValidation.test_copies_are_independent_for_any_matrix - copy/deepcopy

///|
test "Matrix: test_svd_of_a_planar_transform" {
  // A map acting only in a plane sorts its zero scale last.
  let planar = @geometry.Matrix::from_rows([
    [0.2, 0, 0, 0],
    [0, 1, 0, 0],
    [0, 0, 0, 0],
  ])
  let (left, scales, _right) = planar.svd()
  mat_t_almost_v(scales, mat_t_v(1, 0.2, 0), 9)
  // the in-plane axes have no component across the plane
  mat_t_almost_f(left.get(2, 0), 0, places=9)
  mat_t_almost_f(left.get(2, 1), 0, places=9)
  mat_t_almost_f(left.get(2, 2).abs(), 1, places=9)
}

///|
test "Matrix: test_list_general_affine_multiplies_vector" {
  let non_uniform = @geometry.Matrix::from_rows([
    [2, 0, 0, 0],
    [0, 1, 0, 0],
    [0, 0, 1, 0],
  ])
  // skipped: non_uniform.wrapped.Form() == gp_Other - OCCT wrapped object
  mat_t_almost_v(
    non_uniform.multiply_vector(mat_t_v(1, 1, 1)),
    mat_t_v(2, 1, 1),
    7,
  )
  let shear = @geometry.Matrix::from_rows([
    [1, 0.5, 0, 0],
    [0, 1, 0, 0],
    [0, 0, 1, 0],
  ])
  mat_t_almost_v(
    shear.multiply_vector(mat_t_v(10, 20, 30)),
    mat_t_v(20, 20, 30),
    7,
  )
  let projection = @geometry.Matrix::from_rows([
    [1, 0, 0, 0],
    [0, 1, 0, 0],
    [0, 0, 0, 0],
  ])
  mat_t_almost_v(
    projection.multiply_vector(mat_t_v(10, 20, 30)),
    mat_t_v(10, 20, 0),
    7,
  )
}

///|
test "Matrix: test_product_keeps_a_similaritys_scale_and_mirror" {
  // A mirror or a uniform scale is kept by OCCT as a rotation and a
  // factor; the product with a general affine matrix must carry the factor
  let mirror = @geometry.Matrix::from_rows([
    [-1, 0, 0, 0],
    [0, 1, 0, 0],
    [0, 0, 1, 0],
  ])
  let scale = @geometry.Matrix::from_rows([
    [2, 0, 0, 0],
    [0, 2, 0, 0],
    [0, 0, 2, 0],
  ])
  // not a similarity
  let general = @geometry.Matrix::from_rows([
    [2, 0, 0, 1],
    [0, 3, 0, 2],
    [0, 0, 0, 3],
  ])
  let swap = @geometry.Matrix::from_rows([
    [0, 1, 0, 0],
    [1, 0, 0, 0],
    [0, 0, 1, 0],
  ])
  for
    pair in [
      (mirror, general),
      (general, mirror),
      (scale, general),
      (swap, general),
      (swap, scale),
    ] {
    let (left, right) = pair
    let product = left.multiply(right)
    for row in 0..<3 {
      for col in 0..<4 {
        let mut expected = 0.0
        for k in 0..<3 {
          expected += left.get(row, k) * right.get(k, col)
        }
        expected += if col == 3 { left.get(row, 3) } else { 0.0 }
        mat_t_almost_f(product.get(row, col), expected, places=12)
      }
    }
    // the product applies the right matrix first
    let point = mat_t_v(1, 2, 3)
    mat_t_almost_v(
      product.multiply_vector(point),
      left.multiply_vector(right.multiply_vector(point)),
      12,
    )
  }
}
