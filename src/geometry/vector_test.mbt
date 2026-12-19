// Port of build123d tests/test_direct_api/test_vector.py

///|
/// unittest's assertAlmostEqual for Vectors: equal (5-digit key) passes,
/// otherwise round(abs(a - b), places) == 0.
fn vt_almost_vec(
  a : @geometry.Vector,
  b : @geometry.Vector,
  places~ : Int32 = 7,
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
/// unittest's assertAlmostEqual for floats.
fn vt_almost(a : Double, b : Double, places~ : Int32 = 7) -> Unit raise {
  if a == b {
    return
  }
  let d = (a - b).abs()
  if @geometry.py_round(d, places) != 0.0 {
    fail("\{a} != \{b} within \{places} places (diff \{d})")
  }
}

///|
/// assertEqual for Vectors (build123d __eq__: 5-digit key).
fn vt_eq(a : @geometry.Vector, b : @geometry.Vector) -> Unit raise {
  if a != b {
    fail("\{a.repr()} != \{b.repr()}")
  }
}

///|
fn vt_expect_value_error(f : () -> Unit raise) -> Unit raise {
  let raised = try {
    f()
    false
  } catch {
    @geometry.ValueError(_) => true
    e => fail("expected ValueError, got \{e}")
  }
  if !raised {
    fail("expected ValueError")
  }
}

///|
/// The Vector of an intersection result (fails on anything else).
fn vt_as_vec(r : @geometry.GeomObj?) -> @geometry.Vector raise {
  match r {
    Some(Vec(v)) => v
    Some(_) => fail("expected a Vector, got another GeomObj")
    None => fail("expected a Vector, got None")
  }
}

///|
test "Vector: test_vector_constructors" {
  let v1 = @geometry.Vector::new(1, 2, 3)
  let v2 = @geometry.Vector::from_array([1, 2, 3])
  // skipped v3: gp_Vec is an OCCT wrapped object
  let v4 = @geometry.Vector::from_array([1, 2, 3])
  // skipped v5: gp_XYZ is an OCCT wrapped object
  let v5b = @geometry.Vector::new(1, 2, 3)
  // skipped v5c: gp_XYZ is an OCCT wrapped object
  for v in [v1, v2, v4, v5b] {
    vt_almost_vec(v, @geometry.Vector::new(1, 2, 3), places=4)
  }
  let v6 = @geometry.Vector::from_array([1, 2])
  let v7 = @geometry.Vector::from_array([1, 2])
  let v8 = @geometry.Vector::xy(1, 2)
  let v8b = @geometry.Vector::xy(1, 2)
  for v in [v6, v7, v8, v8b] {
    vt_almost_vec(v, @geometry.Vector::new(1, 2, 0), places=4)
  }
  let v9 = @geometry.Vector::zero()
  vt_almost_vec(v9, @geometry.Vector::new(0, 0, 0), places=4)
  let v9 = v9.with_x(1.0).with_y(2.0).with_z(3.0)
  vt_almost_vec(v9, @geometry.Vector::new(1, 2, 3), places=4)
  // Vector(1, 2, 3, 4): see "Vector: test_vector_constructors (four values)"
  let v10 = @geometry.Vector::from_array([1])
  let v11 = @geometry.Vector::from_array([1])
  let v12 = @geometry.Vector::from_array([1])
  let v13 = @geometry.Vector::zero().with_x(1)
  for v in [v10, v11, v12, v13] {
    vt_almost_vec(v, @geometry.Vector::new(1, 0, 0), places=4)
  }
  // skipped Vector(vertex): needs Vertex
  // skipped Vector("vector") TypeError: ruled out by the type system
  // skipped Vector(x=1) ValueError: unknown keyword arguments are ruled out by the type system
}

///|
test "Vector: test_vector_constructors (four values)" {
  // Python: Vector(1, 2, 3, 4) keeps the first three values
  let v = @geometry.Vector::from_array([1, 2, 3, 4])
  vt_almost_vec(v, @geometry.Vector::new(1, 2, 3), places=4)
}

///|
test "Vector: test_vector_rotate" {
  let vector_x = @geometry.Vector::new(1, 0, 1).rotate(@geometry.Axis::x(), 45)
  let vector_y = @geometry.Vector::new(1, 2, 1).rotate(@geometry.Axis::y(), 45)
  let vector_z = @geometry.Vector::new(-1, -1, 3).rotate(
    @geometry.Axis::z(),
    45,
  )
  let s = 2.0.sqrt()
  vt_almost_vec(vector_x, @geometry.Vector::new(1, -s / 2, s / 2), places=7)
  vt_almost_vec(vector_y, @geometry.Vector::new(s, 2, 0), places=7)
  vt_almost_vec(vector_z, @geometry.Vector::new(0, -s, 3), places=7)
}

///|
test "Vector: test_get_signed_angle" {
  let a = @math.PI / 3
  let v1 = @geometry.Vector::new(1, 0, 0)
  let v2 = @geometry.Vector::new(@math.cos(a), -@math.sin(a), 0)
  let d1 = v1.get_signed_angle(v2)
  let d2 = v1.get_signed_angle(v2, normal=@geometry.Vector::new(0, 0, 1))
  vt_almost(d1, a * 180 / @math.PI)
  vt_almost(d2, -a * 180 / @math.PI)
}

///|
test "Vector: test_is_parallel" {
  let v = @geometry.Vector::new(1, 2, 3)
  assert_true(v.is_parallel(@geometry.Vector::new(2, 4, 6)))
  assert_true(v.is_parallel(@geometry.Vector::new(-0.5, -1, -1.5)))
  assert_true(
    @geometry.Vector::new(1.0e-9, 0, 0).is_parallel(
      @geometry.Vector::new(1.0e9, 0, 0),
    ),
  )
  assert_true(!v.is_parallel(@geometry.Vector::new(3, 2, 1)))
  assert_true(!v.is_parallel(@geometry.Vector::new(3, 0, -1)))
}

///|
test "Vector: test_is_normal" {
  let v = @geometry.Vector::new(1, 2, 3)
  assert_true(v.is_normal(@geometry.Vector::new(3, 0, -1)))
  assert_true(v.is_normal(@geometry.Vector::new(0, -3, 2)))
  assert_true(@geometry.Vector::xy(1, 1).is_normal(@geometry.Vector::xy(-1, 1)))
  assert_true(!v.is_normal(v))
  assert_true(!v.is_normal(@geometry.Vector::new(3, 2, 1)))
}

///|
test "Vector: test_is_opposite" {
  let v = @geometry.Vector::new(1, 2, 3)
  assert_true(v.is_opposite(@geometry.Vector::new(-0.5, -1, -1.5)))
  assert_true(v.is_opposite(v.multiply(-4)))
  assert_true(!v.is_opposite(@geometry.Vector::new(2, 4, 6)))
  assert_true(!v.is_opposite(@geometry.Vector::new(3, 0, -1)))
}

///|
/// One subTest of test_is_parallel_normal_opposite_tolerance.
fn vt_tolerance_subtest(
  check : (@geometry.Vector, Double?) -> Bool raise,
  target : @geometry.Vector,
) -> Unit raise {
  let z = @geometry.Axis::z()
  assert_true(check(target.rotate(z, 1.0e-6), None))
  assert_true(!check(target.rotate(z, 1.0e-4), None))
  assert_true(check(target.rotate(z, 1), Some(1.1)))
  assert_true(!check(target.rotate(z, 1), Some(0.9)))
}

///|
test "Vector: test_is_parallel_normal_opposite_tolerance (is_parallel)" {
  let x_dir = @geometry.Vector::new(1, 0, 0)
  vt_tolerance_subtest(
    fn(v, t) raise {
      match t {
        Some(t) => x_dir.is_parallel(v, angular_tolerance=t)
        None => x_dir.is_parallel(v)
      }
    },
    @geometry.Vector::new(1, 0, 0),
  )
}

///|
test "Vector: test_is_parallel_normal_opposite_tolerance (is_normal)" {
  let x_dir = @geometry.Vector::new(1, 0, 0)
  vt_tolerance_subtest(
    fn(v, t) raise {
      match t {
        Some(t) => x_dir.is_normal(v, angular_tolerance=t)
        None => x_dir.is_normal(v)
      }
    },
    @geometry.Vector::new(0, 1, 0),
  )
}

///|
test "Vector: test_is_parallel_normal_opposite_tolerance (is_opposite)" {
  let x_dir = @geometry.Vector::new(1, 0, 0)
  vt_tolerance_subtest(
    fn(v, t) raise {
      match t {
        Some(t) => x_dir.is_opposite(v, angular_tolerance=t)
        None => x_dir.is_opposite(v)
      }
    },
    @geometry.Vector::new(-1, 0, 0),
  )
}

///|
test "Vector: test_is_parallel_normal_opposite_zero_vector (is_normal)" {
  let zero = @geometry.Vector::new(0, 0, 0)
  let x = @geometry.Vector::new(1, 0, 0)
  vt_expect_value_error(() => zero.is_normal(x) |> ignore)
  vt_expect_value_error(() => x.is_normal(zero) |> ignore)
}

///|
test "Vector: test_is_parallel_normal_opposite_zero_vector (is_opposite)" {
  let zero = @geometry.Vector::new(0, 0, 0)
  let x = @geometry.Vector::new(1, 0, 0)
  vt_expect_value_error(() => zero.is_opposite(x) |> ignore)
  vt_expect_value_error(() => x.is_opposite(zero) |> ignore)
}

///|
test "Vector: test_is_parallel_normal_opposite_zero_vector (is_parallel)" {
  let zero = @geometry.Vector::new(0, 0, 0)
  let x = @geometry.Vector::new(1, 0, 0)
  vt_expect_value_error(() => zero.is_parallel(x) |> ignore)
  vt_expect_value_error(() => x.is_parallel(zero) |> ignore)
}

///|
test "Vector: test_center" {
  let v = @geometry.Vector::new(1, 1, 1)
  vt_almost_vec(v, v.center())
}

///|
test "Vector: test_dot" {
  let v1 = @geometry.Vector::new(2, 2, 2)
  let v2 = @geometry.Vector::new(1, -1, 1)
  assert_eq(2.0, v1.dot(v2))
}

///|
test "Vector: test_vector_add" {
  let result = @geometry.Vector::new(1, 2, 0) + @geometry.Vector::new(0, 0, 3)
  vt_almost_vec(result, @geometry.Vector::new(1.0, 2.0, 3.0), places=3)
}

///|
test "Vector: test_vector_operators" {
  let result = @geometry.Vector::new(1, 1, 1) + @geometry.Vector::new(2, 2, 2)
  vt_eq(@geometry.Vector::new(3, 3, 3), result)
  let result = @geometry.Vector::new(1, 2, 3) - @geometry.Vector::new(3, 2, 1)
  vt_eq(@geometry.Vector::new(-2, 0, 2), result)
  let result = @geometry.Vector::new(1, 2, 3).multiply(2)
  vt_eq(@geometry.Vector::new(2, 4, 6), result)
  // 3 * Vector(1, 2, 3) (__rmul__)
  let result = @geometry.Vector::new(1, 2, 3).multiply(3)
  vt_eq(@geometry.Vector::new(3, 6, 9), result)
  let result = @geometry.Vector::new(2, 4, 6).divide(2)
  vt_eq(@geometry.Vector::new(1, 2, 3), result)
  vt_eq(@geometry.Vector::new(-1, -1, -1), -@geometry.Vector::new(1, 1, 1))
  assert_eq(0.0, @geometry.Vector::new(0, 0, 0).abs())
  assert_eq(1.0, @geometry.Vector::new(1, 0, 0).abs())
  assert_eq(@math.pow(1.0 + 4 + 9, 0.5), @geometry.Vector::new(1, 2, 3).abs())
}

///|
test "Vector: test_vector_equals" {
  let a = @geometry.Vector::new(1, 2, 3)
  let b = @geometry.Vector::new(1, 2, 3)
  let c = @geometry.Vector::new(1, 2, 3.000001)
  vt_eq(a, b)
  vt_eq(a, c)
  // skipped a == AlwaysEqual(): Python-only __eq__ cooperation with foreign types
}

///|
test "Vector: test_vector_not_equal" {
  let a = @geometry.Vector::new(1, 2, 3)
  let b = @geometry.Vector::new(3, 2, 1)
  assert_true(a != b)
  // skipped a != object(): Python-only comparison with foreign types
}

///|
test "Vector: test_vector_sets" {
  // Check that equal and hash work the same way to enable sets
  let a = @geometry.Vector::new(1, 2, 3)
  for i in 1..<8 {
    let v = @geometry.Vector::new(
      a.x + 1.0 / @math.pow(10.0, i.to_double()),
      a.y,
      a.z,
    )
    let set : Map[@geometry.Vector, Unit] = Map([])
    set[a] = ()
    set[v] = ()
    if v == a {
      assert_eq(set.length(), 1)
    } else {
      assert_eq(set.length(), 2)
    }
  }
}

///|
test "Vector: test_vector_distance" {
  let v = @geometry.Vector::new(1, 2, 3)
  vt_almost(1, v.signed_distance_from_plane(@geometry.Plane::yz()))
  vt_almost(2, v.signed_distance_from_plane(@geometry.Plane::zx()))
  vt_almost(3, v.signed_distance_from_plane(@geometry.Plane::xy()))
  vt_almost(-1, v.signed_distance_from_plane(@geometry.Plane::zy()))
  vt_almost(-2, v.signed_distance_from_plane(@geometry.Plane::xz()))
  vt_almost(-3, v.signed_distance_from_plane(@geometry.Plane::yx()))
  vt_almost(1, v.distance_to_plane(@geometry.Plane::yz()))
  vt_almost(2, v.distance_to_plane(@geometry.Plane::zx()))
  vt_almost(3, v.distance_to_plane(@geometry.Plane::xy()))
  vt_almost(1, v.distance_to_plane(@geometry.Plane::zy()))
  vt_almost(2, v.distance_to_plane(@geometry.Plane::xz()))
  vt_almost(3, v.distance_to_plane(@geometry.Plane::yx()))
}

///|
test "Vector: test_vector_project" {
  let decimal_places = 9
  let z_dir = @geometry.Vector::new(1, 2, 3)
  let base = @geometry.Vector::new(5, 7, 9)
  let x_dir = @geometry.Vector::new(1, 0, 0)

  // test passing Plane object
  let point = @geometry.Vector::new(10, 11, 12).project_to_plane(
    @geometry.Plane::new(origin=base, x_dir~, z_dir~),
  )
  vt_almost_vec(
    point,
    @geometry.Vector::new(59.0 / 7, 55.0 / 7, 51.0 / 7),
    places=decimal_places,
  )

  // test line projection
  let vec = @geometry.Vector::new(10, 10, 10)
  let line = @geometry.Vector::new(3, 4, 5)
  let angle = vec.get_angle(line) * @math.PI / 180.0
  let vec_line_projection = vec.project_to_line(line)
  vt_almost_vec(
    vec_line_projection.normalized(),
    line.normalized(),
    places=decimal_places,
  )
  vt_almost(
    vec.length() * @math.cos(angle),
    vec_line_projection.length(),
    places=decimal_places,
  )
}

///|
test "Vector: test_vector_special_methods" {
  assert_eq(
    @geometry.Vector::new(1, 2, 3).format(".3f"),
    "(1.000, 2.000, 3.000)",
  )
  assert_eq(@geometry.Vector::new(1, 2, 3).format(".3g"), "(1, 2, 3)")
  assert_eq(@geometry.Vector::new(1, 2, 3).format(".3t"), "(1.0, 2.0, 3.0)")
  assert_eq(@geometry.Vector::new(1, 2, 3).repr(), "Vector(1, 2, 3)")
  assert_eq(
    Show::to_string(@geometry.Vector::new(1, 2, 3)),
    "Vector: (X=1, Y=2, Z=3)",
  )
  assert_eq(
    Show::to_string(
      @geometry.Vector::new(
        9.99999999999999, -23.649999999999995, -7.37188088351e-15,
      ),
    ),
    "Vector: (X=10, Y=-23.65, Z=0)",
  )
}

///|
test "Vector: test_vector_iter" {
  let mut sum = 0.0
  for v in @geometry.Vector::new(1, 2, 3).to_array() {
    sum += v
  }
  assert_eq(sum, 6.0)
}

///|
test "Vector: test_reverse" {
  vt_almost_vec(
    @geometry.Vector::new(1, 2, 3).reverse(),
    @geometry.Vector::new(-1, -2, -3),
    places=7,
  )
}

// skipped Vector: test_copy: copy/deepcopy

///|
test "Vector: test_radd" {
  let vectors = [
    @geometry.Vector::new(1, 2, 3),
    @geometry.Vector::new(4, 5, 6),
    @geometry.Vector::new(7, 8, 9),
  ]
  // sum() starts from 0, which __radd__ treats as Vector(0, 0, 0)
  let vector_sum = vectors.fold(init=@geometry.Vector::zero(), fn(acc, v) {
    acc + v
  })
  vt_almost_vec(vector_sum, @geometry.Vector::new(12, 15, 18), places=5)
}

///|
test "Vector: test_hash" {
  let vectors = [
    @geometry.Vector::new(1, 2, 3),
    @geometry.Vector::new(4, 5, 6),
    @geometry.Vector::new(7, 8, 9),
    @geometry.Vector::new(1, 2, 3),
  ]
  let unique_vectors : Map[@geometry.Vector, Unit] = Map([])
  for v in vectors {
    unique_vectors[v] = ()
  }
  assert_eq(vectors.length(), 4)
  assert_eq(unique_vectors.length(), 3)
}

///|
test "Vector: test_vector_transform" {
  let a = @geometry.Vector::new(1, 2, 3)
  let pxy = @geometry.Plane::xy()
  let pxy_o1 = @geometry.Plane::xy().offset(1)
  vt_eq(a.transform(pxy.forward_transform(), is_direction=false), a)
  vt_eq(a.transform(pxy.forward_transform(), is_direction=true), a.normalized())
  vt_eq(
    a.transform(pxy_o1.forward_transform(), is_direction=false),
    @geometry.Vector::new(1, 2, 2),
  )
  vt_eq(
    a.transform(pxy_o1.forward_transform(), is_direction=true),
    a.normalized(),
  )

  // matrices that are not similarities are applied too
  let stretch = @geometry.Matrix::from_rows([
    [2, 0, 0, 1],
    [0, 1, 0, 0],
    [0, 0, 1, 0],
  ])
  vt_almost_vec(a.transform(stretch), @geometry.Vector::new(3, 2, 3), places=7)
  vt_almost_vec(
    a.transform(stretch, is_direction=true),
    @geometry.Vector::new(2, 2, 3).normalized(),
    places=7,
  )
  vt_eq(
    a.transform(pxy_o1.reverse_transform(), is_direction=false),
    @geometry.Vector::new(1, 2, 4),
  )
  vt_eq(
    a.transform(pxy_o1.reverse_transform(), is_direction=true),
    a.normalized(),
  )
}

///|
test "Vector: test_intersect" {
  let v1 = @geometry.Vector::new(1, 2, 3)
  vt_almost_vec(
    vt_as_vec(v1.intersect(Vec(@geometry.Vector::new(1, 2, 3)))),
    @geometry.Vector::new(1, 2, 3),
    places=5,
  )
  assert_true(v1.intersect(Vec(@geometry.Vector::new(0, 0, 0))) is None)
  vt_almost_vec(
    vt_as_vec(
      v1.intersect(
        Loc(@geometry.Location::new(position=@geometry.Vector::new(1, 2, 3))),
      ),
    ),
    @geometry.Vector::new(1, 2, 3),
    places=5,
  )
  assert_true(v1.intersect(Loc(@geometry.Location::new())) is None)
  vt_almost_vec(
    vt_as_vec(
      v1.intersect(
        Ax(
          @geometry.Axis::new(
            @geometry.Vector::new(1, 2, 3),
            @geometry.Vector::new(1, 0, 0),
          ),
        ),
      ),
    ),
    @geometry.Vector::new(1, 2, 3),
    places=5,
  )
  assert_true(v1.intersect(Ax(@geometry.Axis::x())) is None)
  vt_almost_vec(
    vt_as_vec(
      v1.intersect(
        Pln(@geometry.Plane::new(origin=@geometry.Vector::new(1, 2, 3))),
      ),
    ),
    @geometry.Vector::new(1, 2, 3),
    places=5,
  )
  assert_true(v1.intersect(Pln(@geometry.Plane::xy())) is None)
  // skipped v1 & Solid.make_box(...): needs Solid/Vertex
}
