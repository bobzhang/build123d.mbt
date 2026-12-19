// Port of build123d tests/test_direct_api/test_plane.py

///|
fn plt_v(x : Double, y : Double, z : Double) -> @geometry.Vector {
  @geometry.Vector::new(x, y, z)
}

///|
/// Python `assertAlmostEqual(vec_a, vec_b, places)`: `round(abs(a - b), places) == 0`.
fn plt_assert_vec_almost(
  a : @geometry.Vector,
  b : @geometry.Vector,
  places~ : Int32 = 7,
) -> Unit raise {
  if @geometry.py_round((a - b).length(), places) != 0.0 {
    fail("\{a.repr()} != \{b.repr()} within \{places} places")
  }
}

///|
/// Python `assertAlmostEqual(a, b, places)` for floats.
fn plt_assert_float_almost(
  a : Double,
  b : Double,
  places~ : Int32 = 7,
) -> Unit raise {
  if @geometry.py_round(a - b, places) != 0.0 {
    fail("\{a} != \{b} within \{places} places")
  }
}

///|
fn plt_expect_value_error(f : () -> Unit raise) -> Unit raise {
  try f() catch {
    @geometry.ValueError(_) => ()
    e => fail("expected ValueError, got \{e}")
  } noraise {
    _ => fail("expected ValueError")
  }
}

///|
fn plt_expect_some_error(f : () -> Unit raise) -> Unit raise {
  try f() catch {
    _ => ()
  } noraise {
    _ => fail("expected an error")
  }
}

///|
fn plt_expect_vec(o : @geometry.GeomObj?) -> @geometry.Vector raise {
  match o {
    Some(Vec(p)) => p
    other =>
      fail(
        "expected a Vector, got \{match other { Some(g) => Show::to_string(g); None => "None" }}",
      )
  }
}

///|
/// `assertEqual` for types with Eq + Show (geometry types have no Debug impl).
fn[T : Eq + Show] plt_check_eq(a : T, b : T) -> Unit raise {
  if a != b {
    fail("\{a} != \{b}")
  }
}

///|
fn plt_axis(p : @geometry.Vector, d : @geometry.Vector) -> @geometry.Axis raise {
  @geometry.Axis::new(p, d)
}

///|
test "Plane: test_class_properties" {
  let s2 = 2.0.sqrt()
  let s3 = 3.0.sqrt()
  let planes : Array[(@geometry.Plane, @geometry.Vector, @geometry.Vector)] = [
    (@geometry.Plane::xy(), plt_v(1, 0, 0), plt_v(0, 0, 1)),
    (@geometry.Plane::yz(), plt_v(0, 1, 0), plt_v(1, 0, 0)),
    (@geometry.Plane::zx(), plt_v(0, 0, 1), plt_v(0, 1, 0)),
    (@geometry.Plane::xz(), plt_v(1, 0, 0), plt_v(0, -1, 0)),
    (@geometry.Plane::yx(), plt_v(0, 1, 0), plt_v(0, 0, -1)),
    (@geometry.Plane::zy(), plt_v(0, 0, 1), plt_v(-1, 0, 0)),
    (@geometry.Plane::front(), plt_v(1, 0, 0), plt_v(0, -1, 0)),
    (@geometry.Plane::back(), plt_v(-1, 0, 0), plt_v(0, 1, 0)),
    (@geometry.Plane::left(), plt_v(0, -1, 0), plt_v(-1, 0, 0)),
    (@geometry.Plane::right(), plt_v(0, 1, 0), plt_v(1, 0, 0)),
    (@geometry.Plane::top(), plt_v(1, 0, 0), plt_v(0, 0, 1)),
    (@geometry.Plane::bottom(), plt_v(1, 0, 0), plt_v(0, 0, -1)),
    (
      @geometry.Plane::isometric(),
      plt_v(1.0 / s2, 1.0 / s2, 0),
      plt_v(1.0 / s3, -1.0 / s3, 1.0 / s3),
    ),
  ]
  for t in planes {
    let (plane, x_dir, z_dir) = t
    plt_assert_vec_almost(plane.x_dir, x_dir, places=5)
    plt_assert_vec_almost(plane.z_dir, z_dir, places=5)
  }
}

///|
test "Plane: test_plane_init (from origin)" {
  let o = plt_v(0, 0, 0)
  let x = plt_v(1, 0, 0)
  let y = plt_v(0, 1, 0)
  let z = plt_v(0, 0, 1)
  let planes = [
    @geometry.Plane::new(origin=o),
    @geometry.Plane::new(origin=o, x_dir=x),
    @geometry.Plane::new(origin=o, x_dir=x, z_dir=z),
    @geometry.Plane::new(origin=o, x_dir=x, z_dir=z),
    @geometry.Plane::new(origin=o, x_dir=x, z_dir=z),
    @geometry.Plane::new(origin=o, x_dir=x),
    @geometry.Plane::new(origin=o, z_dir=z),
    @geometry.Plane::new(origin=o, x_dir=x, z_dir=z),
    @geometry.Plane::new(origin=o, x_dir=x),
    @geometry.Plane::new(origin=o, z_dir=z),
  ]
  for p in planes {
    plt_assert_vec_almost(p.origin, o, places=6)
    plt_assert_vec_almost(p.x_dir, x, places=6)
    plt_assert_vec_almost(p.y_dir, y, places=6)
    plt_assert_vec_almost(p.z_dir, z, places=6)
  }
  // skipped: Plane() / Plane(o, z_dir="up") / Plane(o, forward="up") TypeErrors are ruled out by MoonBit types
}

///|
test "Plane: test_plane_init (from location)" {
  let h = 2.0.sqrt() / 2.0
  // rotated location around z
  let loc = @geometry.Location::new(
    position=plt_v(0, 0, 0),
    orientation=plt_v(0, 0, 45),
  )
  let p_from_loc = @geometry.Plane::from_location(loc)
  let p_from_named_loc = @geometry.Plane::from_location(loc)
  for p in [p_from_loc, p_from_named_loc] {
    plt_assert_vec_almost(p.origin, plt_v(0, 0, 0), places=6)
    plt_assert_vec_almost(p.x_dir, plt_v(h, h, 0), places=6)
    plt_assert_vec_almost(p.y_dir, plt_v(-h, h, 0), places=6)
    plt_assert_vec_almost(p.z_dir, plt_v(0, 0, 1), places=6)
    plt_assert_vec_almost(loc.position(), p.location().position(), places=6)
    plt_assert_vec_almost(
      loc.orientation(),
      p.location().orientation(),
      places=6,
    )
  }

  // rotated location around x and origin <> (0,0,0)
  let loc = @geometry.Location::new(
    position=plt_v(0, 2, -1),
    orientation=plt_v(45, 0, 0),
  )
  let p = @geometry.Plane::from_location(loc)
  plt_assert_vec_almost(p.origin, plt_v(0, 2, -1), places=6)
  plt_assert_vec_almost(p.x_dir, plt_v(1, 0, 0), places=6)
  plt_assert_vec_almost(p.y_dir, plt_v(0, h, h), places=6)
  plt_assert_vec_almost(p.z_dir, plt_v(0, -h, h), places=6)
  plt_assert_vec_almost(loc.position(), p.location().position(), places=6)
  plt_assert_vec_almost(loc.orientation(), p.location().orientation(), places=6)
  // skipped: from a face / face with x_dir / gp_pln / deepcopy / Edge TypeError — need Shapes or OCCT
}

///|
test "Plane: test_plane_init (from three points)" {
  // from three points, with the first two points defining x_dir and all
  // three points defining the normal
  let point_plane = @geometry.Plane::from_points(
    plt_v(0, 1, 2),
    plt_v(-3, 4, 5),
    plt_v(6, 7, -8),
  )
  plt_assert_vec_almost(point_plane.origin, plt_v(0, 1, 2), places=6)
  plt_assert_vec_almost(
    point_plane.x_dir,
    plt_v(-3, 3, 3).normalized(),
    places=6,
  )
  plt_assert_vec_almost(
    point_plane.z_dir,
    plt_v(-3, 3, 3).cross(plt_v(6, 6, -10)).normalized(),
    places=6,
  )
  plt_expect_value_error(fn() raise {
    @geometry.Plane::from_points(plt_v(0, 0, 0), plt_v(1, 1, 1), plt_v(2, 2, 2))
    |> ignore
  })
  // skipped: Plane([2 points]) / Plane([object()...]) TypeErrors are ruled out by MoonBit types
  // skipped: lofted trapezoid faces — needs Solid.loft / Face / BRepGProp
}

// skipped: test_plane_from_face_with_origin_warns — needs Face (and Python warnings)

///|
test "Plane: test_plane_from_axis" {
  let origin = plt_v(1, 2, 3)
  let direction = plt_v(0, 0, 1)
  let ax = plt_axis(origin, direction)
  let plane = @geometry.Plane::from_axis(ax)
  plt_check_eq(plane.origin, origin)
  // Python: assertTrue(plane.z_dir, direction.normalized()) — only checks that
  // z_dir is truthy (a Vector always is); the second argument is the message.
  direction.normalized() |> ignore
  plt_assert_float_almost(plane.x_dir.length(), 1.0, places=12)
  plt_assert_float_almost(plane.y_dir.length(), 1.0, places=12)
  plt_assert_float_almost(plane.z_dir.length(), 1.0, places=12)
}

///|
test "Plane: test_plane_from_axis_with_x_dir" {
  let origin = plt_v(0, 0, 0)
  let z_dir = plt_v(0, 0, 1)
  let x_dir = plt_v(1, 0, 0)
  let ax = plt_axis(origin, z_dir)
  let plane = @geometry.Plane::from_axis(ax, x_dir~)
  plt_check_eq(plane.origin, origin)
  plt_check_eq(plane.z_dir, z_dir.normalized())
  plt_check_eq(plane.x_dir, x_dir.normalized())
  plt_check_eq(plane.y_dir, z_dir.cross(x_dir).normalized())
}

///|
test "Plane: test_plane_from_axis_with_kwargs" {
  let ax = plt_axis(plt_v(0, 0, 0), plt_v(0, 1, 0))
  let x_dir = plt_v(1, 0, 0)
  let plane = @geometry.Plane::from_axis(ax, x_dir~)
  plt_check_eq(plane.z_dir, plt_v(0, 1, 0))
  plt_check_eq(plane.x_dir, x_dir.normalized())
}

///|
test "Plane: test_plane_from_axis_without_x_dir" {
  let ax = plt_axis(plt_v(0, 0, 0), plt_v(1, 0, 0))
  let plane = @geometry.Plane::from_axis(ax)
  plt_check_eq(plane.z_dir, plt_v(1, 0, 0))
  plt_assert_float_almost(plane.x_dir.length(), 1.0, places=12)
  plt_assert_float_almost(plane.y_dir.length(), 1.0, places=12)
  assert_true(plane.z_dir.cross(plane.x_dir).dot(plane.y_dir) > 0.99)
}

///|
test "Plane: test_plane_from_axis_invalid_x_dir" {
  let ax = plt_axis(plt_v(0, 0, 0), plt_v(0, 0, 1))
  plt_expect_value_error(fn() raise {
    @geometry.Plane::from_axis(ax, x_dir=plt_v(0, 0, 0)) |> ignore
  })
  // skipped: Plane(axis, "front") TypeError is ruled out by MoonBit types
}

// skipped: test_not_left_handed — needs OCCT gp_Pln.Mirrored / wrapped

///|
test "Plane: test_set_origin" {
  // Ensure changing `origin` doesn't change `z_dir` and `x_dir`
  let p0 = @geometry.Plane::new(
    origin=plt_v(1, 2, 3),
    x_dir=plt_v(4, 5, 6),
    z_dir=plt_v(7, 8, 9),
  )
  let p = p0.with_origin(plt_v(10, 11, 12))
  plt_assert_vec_almost(p.origin, plt_v(10, 11, 12))
  plt_assert_vec_almost(p.z_dir, p0.z_dir)
  plt_assert_vec_almost(p.x_dir, p0.x_dir)
}

///|
test "Plane: test_set_x_dir" {
  // Ensure changing `x_dir` doesn't change `origin` and `z_dir`
  let p0 = @geometry.Plane::xy().offset(-1)
  let p = p0.with_x_dir(plt_v(1, 2, 0))
  plt_assert_vec_almost(p.x_dir, plt_v(1, 2, 0).normalized())
  plt_assert_vec_almost(p.origin, p0.origin)
  plt_assert_vec_almost(p.z_dir, p0.z_dir)
}

///|
test "Plane: test_set_y_dir" {
  // Ensure changing `y_dir` doesn't change `origin` and `z_dir`
  let p0 = @geometry.Plane::xy().offset(-1)
  let p = p0.with_y_dir(plt_v(-2, 1, 0))
  plt_assert_vec_almost(p.y_dir, plt_v(-2, 1, 0).normalized())
  plt_assert_vec_almost(p.origin, p0.origin)
  plt_assert_vec_almost(p.z_dir, p0.z_dir)
}

///|
test "Plane: test_plane_neg" {
  let p = @geometry.Plane::new(
    origin=plt_v(1, 2, 3),
    x_dir=plt_v(1, 2, 3).normalized(),
    z_dir=plt_v(4, 5, 6).normalized(),
  )
  let p2 = -p
  plt_assert_vec_almost(p2.origin, p.origin, places=6)
  plt_assert_vec_almost(p2.x_dir, p.x_dir, places=6)
  plt_assert_vec_almost(p2.z_dir, -p.z_dir, places=6)
  plt_assert_vec_almost(
    p2.y_dir,
    (-p.z_dir).cross(p.x_dir).normalized(),
    places=6,
  )
  let p3 = p.reverse()
  plt_assert_vec_almost(p3.origin, p.origin, places=6)
  plt_assert_vec_almost(p3.x_dir, p.x_dir, places=6)
  plt_assert_vec_almost(p3.z_dir, -p.z_dir, places=6)
  plt_assert_vec_almost(
    p3.y_dir,
    (-p.z_dir).cross(p.x_dir).normalized(),
    places=6,
  )
}

///|
test "Plane: test_plane_mul_location" {
  let h = 2.0.sqrt() / 2.0
  let p = @geometry.Plane::new(
    origin=plt_v(1, 2, 3),
    x_dir=plt_v(1, 0, 0),
    z_dir=plt_v(0, 0, 1),
  )
  let p2 = @geometry.Location::new(
    position=plt_v(1, 2, -1),
    orientation=plt_v(0, 0, 45),
  ).mul_plane(p)
  plt_assert_vec_almost(p2.origin, plt_v(2, 4, 2), places=6)
  plt_assert_vec_almost(p2.x_dir, plt_v(h, h, 0), places=6)
  plt_assert_vec_almost(p2.y_dir, plt_v(-h, h, 0), places=6)
  plt_assert_vec_almost(p2.z_dir, plt_v(0, 0, 1), places=6)

  let p2 = @geometry.Location::new(
    position=plt_v(1, 2, -1),
    orientation=plt_v(0, 45, 0),
  ).mul_plane(p)
  plt_assert_vec_almost(p2.origin, plt_v(2, 4, 2), places=6)
  plt_assert_vec_almost(p2.x_dir, plt_v(h, 0, -h), places=6)
  plt_assert_vec_almost(p2.y_dir, plt_v(0, 1, 0), places=6)
  plt_assert_vec_almost(p2.z_dir, plt_v(h, 0, h), places=6)

  let p2 = @geometry.Location::new(
    position=plt_v(1, 2, -1),
    orientation=plt_v(45, 0, 0),
  ).mul_plane(p)
  plt_assert_vec_almost(p2.origin, plt_v(2, 4, 2), places=6)
  plt_assert_vec_almost(p2.x_dir, plt_v(1, 0, 0), places=6)
  plt_assert_vec_almost(p2.y_dir, plt_v(0, h, h), places=6)
  plt_assert_vec_almost(p2.z_dir, plt_v(0, -h, h), places=6)
}

// skipped: test_plane_mul_error — TypeError for Vector/int operands is ruled out by MoonBit types
// skipped: test_plane_rmul_error — TypeError for int/tuple operands is ruled out by MoonBit types

///|
test "Plane: test_plane_mul_locations" {
  let p = @geometry.Plane::xy()
  let l1 = @geometry.pos(x=1, y=2, z=3)
  let l2 = @geometry.pos(x=4, y=5, z=6)
  plt_check_eq(p.mul_all([l1, l2]), [p.mul(l1), p.mul(l2)])
}

///|
test "Plane: test_plane_mul_planes" {
  let p = @geometry.Plane::xy()
  let p1 = @geometry.Plane::xz().offset(1)
  let p2 = @geometry.Plane::zy().offset(-2)
  // Python `p * (p1, p2)`: no Array[Plane] overload; Python converts each
  // plane to its location, which is what is passed here.
  plt_check_eq(p.mul_all([p1.location(), p2.location()]), [
    p.mul_plane(p1),
    p.mul_plane(p2),
  ])
}

///|
test "Plane: test_plane_rmul_locations" {
  let p = @geometry.Plane::xy()
  let l1 = @geometry.pos(x=1, y=2, z=3)
  let l2 = @geometry.pos(x=4, y=5, z=6)
  // Python `(l1, l2) * p`: no public Array[Location] * Plane; mapped instead.
  let result = [l1, l2].map(fn(l) { l.mul_plane(p) })
  plt_check_eq(result, [l1.mul_plane(p), l2.mul_plane(p)])
  plt_check_eq(result[0].origin, plt_v(1, 2, 3))
  plt_check_eq(result[1].origin, plt_v(4, 5, 6))
}

///|
test "Plane: test_plane_rmul_planes" {
  // when multiplying multiple planes with a single plane,
  // the multiple planes are treated as locations
  let p = @geometry.Plane::xy()
  let p1 = @geometry.Plane::xz().offset(1)
  let p2 = @geometry.Plane::zy().offset(-2)
  // Python `(p1, p2) * p`: no public Array[Plane] * Plane; mapped instead.
  let result = [p1, p2].map(fn(q) { q.location().mul_plane(p) })
  plt_check_eq(result, [
    @geometry.Location::from_plane(p1).mul_plane(p),
    @geometry.Location::from_plane(p2).mul_plane(p),
  ])
}

// skipped: test_plane_mul_shape — needs Box
// skipped: test_plane_methods — needs Solid (and to_local_coords("box") TypeError-like check)

///|
test "Plane: test_localize_vertex" {
  // Python uses random.random(); fixed values stand in for them.
  let (v_x, v_y, v_z) = (
    0.6394267984578837, 0.025010755222666936, 0.27502931836911926,
  )
  plt_assert_vec_almost(
    @geometry.Plane::yz().to_local_coords(plt_v(v_x, v_y, v_z)),
    plt_v(v_y, v_z, v_x),
    places=5,
  )
  // skipped: Plane.YZ.to_local_coords(Vertex) — needs Vertex
}

///|
test "Plane: test_localize_bound_box" {
  // A box is its own bounding box, so its bounding box moved to a plane
  // is the bounding box of the box moved to that plane.
  // Solid.make_box(1, 2, 3) is replaced by its 8 corners (no Solid here).
  let bb = @geometry.BoundBox::from_extents(plt_v(0, 0, 0), plt_v(1, 2, 3))
  let corners = []
  for x in [0.0, 1.0] {
    for y in [0.0, 2.0] {
      for z in [0.0, 3.0] {
        corners.push(plt_v(x, y, z))
      }
    }
  }
  for
    plane in [
      @geometry.Plane::xz(),
      @geometry.Plane::new(
        origin=plt_v(1, 2, 3),
        x_dir=plt_v(1, 1, 0),
        z_dir=plt_v(1, -1, 1),
      ),
    ] {
    let local = plane.bound_box_to_local(bb)
    let mut expected = @geometry.BoundBox::empty()
    for c in corners {
      expected = expected.add_point(plane.to_local_coords(c), tol=0.0)
    }
    plt_assert_vec_almost(local.min, expected.min, places=5)
    plt_assert_vec_almost(local.max, expected.max, places=5)
    let empty = plane.bound_box_to_local(@geometry.BoundBox::empty())
    assert_true(empty.is_empty())
  }
}

///|
test "Plane: test_repr" {
  // note that input directions are not orthogonal so x_dir won't show up as-is.
  let p = @geometry.Plane::new(
    origin=plt_v(1, 2, 3),
    x_dir=plt_v(4, 5, 6),
    z_dir=plt_v(7, 8, 9),
  )
  plt_check_eq(
    p.format(".2f"),
    "((1.00, 2.00, 3.00), (-0.76, -0.06, 0.64), (0.50, 0.57, 0.65))",
  )
  plt_check_eq(
    p.format(".2g"),
    "((1, 2, 3), (-0.76, -0.06, 0.64), (0.5, 0.57, 0.65))",
  )
  assert_true(p.format(".2t").contains("((1.0, 2.0, 3.0), "))
  plt_check_eq(
    @geometry.Plane::xy().repr(),
    "Plane((0, 0, 0), (1, 0, 0), (0, 0, 1))",
  )
  plt_check_eq(
    Show::to_string(@geometry.Plane::xy()),
    "Plane: (origin=(0, 0, 0), x_dir=(1, 0, 0), z_dir=(0, 0, 1))",
  )
}

// skipped: test_shift_origin_axis — needs Cylinder / BuildPart
// skipped: test_shift_origin_vertex — needs Box / BuildPart
// skipped: test_shift_origin_vector — needs BuildPart / fillet

///|
test "Plane: test_shift_origin_local_tuple" {
  let plane = @geometry.Plane::new(
    origin=plt_v(10, 20, 30),
    x_dir=plt_v(0, 1, 0),
    z_dir=plt_v(1, 0, 0),
  )
  let cases = [
    ((0.0, 0.0), plt_v(10, 20, 30)),
    ((1.0, 2.0), plt_v(10, 21, 32)),
    ((-2.0, 3.0), plt_v(10, 18, 33)),
  ]
  for c in cases {
    let ((px, py), expected) = c
    let shifted = plane.shift_origin_local(px, py)
    plt_check_eq(shifted.origin, expected)
    plt_check_eq(shifted.x_dir, plane.x_dir)
    plt_check_eq(shifted.z_dir, plane.z_dir)
  }
  plt_check_eq(plane.origin, plt_v(10, 20, 30))
}

///|
test "Plane: test_shift_origin_local_tuple_isometric" {
  let plane = @geometry.Plane::isometric().offset(10)
  let shifted = plane.shift_origin_local(1, 2)
  plt_check_eq(
    shifted.origin,
    plane.origin + plane.x_dir + plane.y_dir.multiply(2),
  )
  plt_check_eq(shifted.x_dir, plane.x_dir)
  plt_check_eq(shifted.z_dir, plane.z_dir)
}

///|
test "Plane: test_shift_origin_local_tuple_transition_warning" {
  // skipped: the FutureWarning checks themselves (Python warnings); values kept
  let shifted = @geometry.Plane::yx().shift_origin_local(1, 2)
  plt_check_eq(shifted.origin, plt_v(2, 1, 0))
  @geometry.Plane::xy().shift_origin_local(5, 5).shift_origin_local(1, 2)
  |> ignore
  plt_check_eq(
    @geometry.Plane::xy().shift_origin_local(1, 2).origin,
    plt_v(1, 2, 0),
  )
  @geometry.Plane::isometric().offset(10).shift_origin_local(1, 2) |> ignore
}

///|
test "Plane: test_shift_origin_global_points" {
  let plane = @geometry.Plane::new(
    origin=plt_v(10, 20, 30),
    x_dir=plt_v(0, 1, 0),
    z_dir=plt_v(1, 0, 0),
  )
  for point in [plt_v(10, 1, 2), plt_v(10, 1, 2)] {
    plt_check_eq(plane.shift_origin(point).origin, plt_v(10, 1, 2))
  }
  for point in [plt_v(1, 2, 0), @geometry.Vector::xy(1, 2)] {
    plt_expect_value_error(fn() raise { plane.shift_origin(point) |> ignore })
  }
}

///|
test "Plane: test_shift_origin_error" {
  // skipped: shift_origin(Vertex(1, 1, 1)) — needs Vertex
  plt_expect_value_error(fn() raise {
    @geometry.Plane::xy().shift_origin(plt_v(1, 1, 1)) |> ignore
  })
  plt_expect_value_error(fn() raise {
    @geometry.Plane::xy().shift_origin_axis(
      plt_axis(plt_v(0, 0, 1), plt_v(0, 1, 0)),
    )
    |> ignore
  })
  // skipped: shift_origin(Edge) TypeError — needs Edge
}

///|
test "Plane: test_moved" {
  let original = @geometry.Plane::xy()
  let pln = original.moved(@geometry.Location::new(position=plt_v(1, 2, 3)))
  plt_assert_vec_almost(pln.origin, plt_v(1, 2, 3), places=5)
  plt_assert_vec_almost(original.origin, plt_v(0, 0, 0), places=5)
}

// skipped: test_move — missing API: in-place Plane.move (Plane is immutable; assertIs identity)
// skipped: test_move_plane — missing API: in-place Plane.move(plane)

///|
test "Plane: test_rotated" {
  let rotated_plane = @geometry.Plane::xy()
    .offset(2)
    .rotated(rotation=plt_v(45, 0, 0))
  plt_assert_vec_almost(rotated_plane.x_dir, plt_v(1, 0, 0), places=5)
  plt_assert_vec_almost(
    rotated_plane.z_dir,
    plt_v(0, -2.0.sqrt() / 2.0, 2.0.sqrt() / 2.0),
    places=5,
  )
  plt_assert_vec_almost(rotated_plane.origin, plt_v(0, 0, 2), places=5)
}

///|
test "Plane: test_rotated_about_the_planes_own_axes" {
  // Issue #1166: the angles are about the plane's x, y and z directions
  // A turn about the normal keeps the plane where it is
  let turned = @geometry.Plane::xz().rotated(rotation=plt_v(0, 0, 90))
  plt_assert_vec_almost(turned.z_dir, @geometry.Plane::xz().z_dir, places=5)
  plt_assert_vec_almost(turned.x_dir, plt_v(0, 0, 1), places=5)
  plt_assert_vec_almost(turned.y_dir, plt_v(-1, 0, 0), places=5)
  // A turn about the plane's x tips the normal towards the plane's y
  let tipped = @geometry.Plane::yz().rotated(rotation=plt_v(90, 0, 0))
  plt_assert_vec_almost(tipped.x_dir, @geometry.Plane::yz().x_dir, places=5)
  plt_assert_vec_almost(tipped.z_dir, plt_v(0, 0, -1), places=5)
  // The origin stays put, wherever the plane is
  let elsewhere = @geometry.Plane::xz()
    .offset(5)
    .rotated(rotation=plt_v(0, 0, 90))
  plt_assert_vec_almost(
    elsewhere.origin,
    @geometry.Plane::xz().offset(5).origin,
    places=5,
  )
  plt_assert_vec_almost(elsewhere.x_dir, plt_v(0, 0, 1), places=5)
  // The ordering gives the composition order; ZYX reads the angles as (z, y, x)
  plt_check_eq(
    @geometry.Plane::xz().rotated(
      rotation=plt_v(0, 0, 90),
      ordering=IntrinsicZYX,
    ),
    @geometry.Plane::xz().rotated(rotation=plt_v(90, 0, 0)),
  )
  // The same rotation applied as a Rotation in the plane's frame
  for
    ordering in [
      @enums.RotationOrder::IntrinsicXYZ,
      @enums.RotationOrder::ExtrinsicXYZ,
      @enums.RotationOrder::IntrinsicZYX,
    ] {
    plt_check_eq(
      @geometry.Plane::yz().rotated(rotation=plt_v(30, 20, 10), ordering~),
      @geometry.Plane::from_location(
        @geometry.Plane::yz().location() *
        @geometry.Location::rotation(x=30, y=20, z=10, ordering~),
      ),
    )
  }
}

///|
test "Plane: test_invalid_plane" {
  // Test plane creation error handling
  plt_expect_value_error(fn() raise {
    @geometry.Plane::new(
      origin=plt_v(0, 0, 0),
      x_dir=plt_v(0, 0, 0),
      z_dir=plt_v(0, 1, 1),
    )
    |> ignore
  })
  plt_expect_value_error(fn() raise {
    @geometry.Plane::new(
      origin=plt_v(0, 0, 0),
      x_dir=plt_v(1, 0, 0),
      z_dir=plt_v(0, 0, 0),
    )
    |> ignore
  })
}

///|
fn plt_pl(
  o : @geometry.Vector,
  x : @geometry.Vector,
  z : @geometry.Vector,
) -> @geometry.Plane raise {
  @geometry.Plane::new(origin=o, x_dir=x, z_dir=z)
}

///|
test "Plane: test_plane_equal" {
  // default orientation
  plt_check_eq(
    plt_pl(plt_v(0, 0, 0), plt_v(1, 0, 0), plt_v(0, 0, 1)),
    plt_pl(plt_v(0, 0, 0), plt_v(1, 0, 0), plt_v(0, 0, 1)),
  )
  // moved origin
  plt_check_eq(
    plt_pl(plt_v(2, 1, -1), plt_v(1, 0, 0), plt_v(0, 0, 1)),
    plt_pl(plt_v(2, 1, -1), plt_v(1, 0, 0), plt_v(0, 0, 1)),
  )
  // moved x-axis
  plt_check_eq(
    plt_pl(plt_v(0, 0, 0), plt_v(1, 1, 0), plt_v(0, 0, 1)),
    plt_pl(plt_v(0, 0, 0), plt_v(1, 1, 0), plt_v(0, 0, 1)),
  )
  // moved z-axis
  plt_check_eq(
    plt_pl(plt_v(0, 0, 0), plt_v(1, 0, 0), plt_v(0, 1, 1)),
    plt_pl(plt_v(0, 0, 0), plt_v(1, 0, 0), plt_v(0, 1, 1)),
  )
  // skipped: __eq__ cooperation with AlwaysEqual — Python-only
}

///|
test "Plane: test_plane_not_equal" {
  // skipped: type difference (None, 0, 1, "abc") — ruled out by MoonBit types
  // origin difference
  assert_true(
    plt_pl(plt_v(0, 0, 0), plt_v(1, 0, 0), plt_v(0, 0, 1)) !=
    plt_pl(plt_v(0, 0, 1), plt_v(1, 0, 0), plt_v(0, 0, 1)),
  )
  // x-axis difference
  assert_true(
    plt_pl(plt_v(0, 0, 0), plt_v(1, 0, 0), plt_v(0, 0, 1)) !=
    plt_pl(plt_v(0, 0, 0), plt_v(1, 1, 0), plt_v(0, 0, 1)),
  )
  // z-axis difference
  assert_true(
    plt_pl(plt_v(0, 0, 0), plt_v(1, 0, 0), plt_v(0, 0, 1)) !=
    plt_pl(plt_v(0, 0, 0), plt_v(1, 0, 0), plt_v(0, 1, 1)),
  )
}

///|
test "Plane: test_set" {
  // Plane equality and hashing use the same rounded comparison key.
  let plane = plt_pl(plt_v(0, 1, 2), plt_v(1, 1, 0), plt_v(0, 0, 1))

  let equal_plane = plt_pl(
    plt_v(plane.origin.x + 1.0e-7, plane.origin.y, plane.origin.z),
    plt_v(plane.x_dir.x + 1.0e-7, plane.x_dir.y, plane.x_dir.z),
    plt_v(plane.z_dir.x + 1.0e-7, plane.z_dir.y, plane.z_dir.z),
  )
  plt_check_eq(plane, equal_plane)
  plt_check_eq(Hash::hash(plane), Hash::hash(equal_plane))
  let s1 : Map[@geometry.Plane, Unit] = Map([])
  s1.set(plane, ())
  s1.set(equal_plane, ())
  plt_check_eq(s1.length(), 1)

  let unequal_plane = plt_pl(
    plt_v(plane.origin.x + 1.0e-4, plane.origin.y, plane.origin.z),
    plt_v(plane.x_dir.x + 1.0e-4, plane.x_dir.y, plane.x_dir.z),
    plt_v(plane.z_dir.x + 1.0e-4, plane.z_dir.y, plane.z_dir.z),
  )
  assert_true(plane != unequal_plane)
  let s2 : Map[@geometry.Plane, Unit] = Map([])
  s2.set(plane, ())
  s2.set(unequal_plane, ())
  plt_check_eq(s2.length(), 2)
}

///|
test "Plane: test_to_location" {
  let loc = plt_pl(plt_v(1, 2, 3), plt_v(0, 1, 0), plt_v(0, 0, 1)).location()
  plt_assert_vec_almost(loc.position(), plt_v(1, 2, 3), places=5)
  plt_assert_vec_almost(loc.orientation(), plt_v(0, 0, 90), places=5)
}

///|
test "Plane: test_intersect" {
  plt_assert_vec_almost(
    plt_expect_vec(
      @geometry.Plane::xy().intersect(
        Ax(plt_axis(plt_v(1, 2, 3), plt_v(0, 0, -1))),
      ),
    ),
    plt_v(1, 2, 0),
    places=5,
  )
  assert_true(
    @geometry.Plane::xy().intersect(
      Ax(plt_axis(plt_v(1, 2, 3), plt_v(0, 1, 0))),
    )
    is None,
  )
  assert_true(
    @geometry.Plane::xy().intersect(Pln(@geometry.Plane::xz())) ==
    Some(Ax(@geometry.Axis::x())),
  )
  assert_true(
    @geometry.Plane::xy().intersect(Pln(@geometry.Plane::xy().offset(1)))
    is None,
  )
  // skipped: intersect("Plane.XZ") / intersect(pln=...) ValueErrors — argument types ruled out by MoonBit types
}

// skipped: test_from_non_planar_face — needs Face / Solid

///|
test "Plane: test_plane_intersect" {
  // skipped: Plane.XY.intersect(Solid) / Plane.XY & Solid sections — need Solid
  assert_true(
    @geometry.Plane::xy().intersect(Pln(@geometry.Plane::xz())) ==
    Some(Ax(@geometry.Axis::x())),
  )
  let i = @geometry.Plane::xy().intersect(Vec(@geometry.Vector::xy(1, 2)))
  assert_true(i is Some(Vec(_)))
  plt_assert_vec_almost(plt_expect_vec(i), plt_v(1, 2, 0), places=5)

  let a = plt_axis(plt_v(0, 0, 0), plt_v(1, 1, 0))
  let i = @geometry.Plane::xy().intersect(Ax(a))
  assert_true(i is Some(Ax(_)))
  assert_true(i == Some(Ax(a)))

  let a = plt_axis(plt_v(1, 2, -1), plt_v(0, 0, 1))
  let i = @geometry.Plane::xy().intersect(Ax(a))
  assert_true(i is Some(Vec(_)))
  plt_assert_vec_almost(plt_expect_vec(i), plt_v(1, 2, 0), places=5)
}

///|
test "Plane: test_plane_origin_setter" {
  // Python reads the origin back from `pln.wrapped.Location()`; the MoonBit
  // plane has no wrapped object, so its origin field is read instead.
  let pln = @geometry.Plane::xy().with_origin(plt_v(1, 2, 3))
  plt_assert_vec_almost(pln.origin, plt_v(1, 2, 3), places=5)
}

///|
test "Plane: test_plane_init_with_y_dir" {
  let o = plt_v(1, 2, 3)
  let x = plt_v(2, 0, 0) // non-unit on purpose
  let y = plt_v(0, 3, 0) // non-unit on purpose
  let planes = [
    @geometry.Plane::from_x_y(o, x, y),
    @geometry.Plane::from_x_y(o, x, y),
  ]
  for p in planes {
    plt_assert_vec_almost(p.origin, o, places=6)
    plt_assert_vec_almost(p.x_dir, plt_v(1, 0, 0), places=6)
    plt_assert_vec_almost(p.y_dir, plt_v(0, 1, 0), places=6)
    plt_assert_vec_almost(p.z_dir, plt_v(0, 0, 1), places=6)

    // Right-handed frame consistency
    plt_assert_vec_almost(
      p.z_dir,
      p.x_dir.cross(p.y_dir).normalized(),
      places=6,
    )
    plt_assert_vec_almost(
      p.y_dir,
      p.z_dir.cross(p.x_dir).normalized(),
      places=6,
    )
  }
}

///|
test "Plane: test_plane_init_with_y_dir_errors" {
  let o = plt_v(0, 0, 0)
  // skipped: y_dir without x_dir — from_x_y requires x_dir, ruled out by MoonBit types
  // skipped: both y_dir and z_dir TypeError — ruled out by MoonBit types

  // x_dir must be non-null
  plt_expect_value_error(fn() raise {
    @geometry.Plane::from_x_y(o, plt_v(0, 0, 0), plt_v(0, 1, 0)) |> ignore
  })
  // y_dir must be non-null
  plt_expect_value_error(fn() raise {
    @geometry.Plane::from_x_y(o, plt_v(1, 0, 0), plt_v(0, 0, 0)) |> ignore
  })
  // x_dir and y_dir must not be parallel
  plt_expect_value_error(fn() raise {
    @geometry.Plane::from_x_y(o, plt_v(1, 0, 0), plt_v(2, 0, 0)) |> ignore
  })
  // skipped: bad y_dir type ("up") TypeError — ruled out by MoonBit types
}

///|
test "PlaneValidation: test_constructor_wraps_unexpected_errors" {
  // Python re-reports the failure as TypeError("Expected gp_Pln ..."); the
  // Python-specific error class is not reproducible, so any error is accepted.
  plt_expect_some_error(fn() raise {
    @geometry.Plane::new(origin=plt_v(0, 0, 0), x_dir=plt_v(0, 0, 0)) |> ignore
  })
}

// skipped: test_local_coords_of_an_unknown_shape_type — needs TopoDS_CompSolid / Solid
