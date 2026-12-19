// Port of build123d tests/test_direct_api/test_axis.py

///|
/// unittest's assertAlmostEqual for Vectors: equal (5-digit key) passes,
/// otherwise round(abs(a - b), places) == 0.
fn axt_almost_vec(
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
fn axt_almost(a : Double, b : Double, places~ : Int32 = 7) -> Unit raise {
  if a == b {
    return
  }
  let d = (a - b).abs()
  if @geometry.py_round(d, places) != 0.0 {
    fail("\{a} != \{b} within \{places} places (diff \{d})")
  }
}

///|
fn axt_v(x : Double, y : Double, z : Double) -> @geometry.Vector {
  @geometry.Vector::new(x, y, z)
}

///|
fn axt_axis(p : @geometry.Vector, d : @geometry.Vector) -> @geometry.Axis raise {
  @geometry.Axis::new(p, d)
}

///|
/// The Vector of an intersection result (fails on anything else).
fn axt_as_vec(r : @geometry.GeomObj?) -> @geometry.Vector raise {
  match r {
    Some(Vec(v)) => v
    Some(_) => fail("expected a Vector, got another GeomObj")
    None => fail("expected a Vector, got None")
  }
}

///|
test "Axis: test_axis_init" {
  let test_axis = axt_axis(axt_v(1, 2, 3), axt_v(0, 0, 1))
  axt_almost_vec(test_axis.position, axt_v(1, 2, 3), places=5)
  axt_almost_vec(test_axis.direction, axt_v(0, 0, 1), places=5)

  // Axis((1, 2, 3), direction=(0, 0, 1))
  let test_axis = axt_axis(axt_v(1, 2, 3), axt_v(0, 0, 1))
  axt_almost_vec(test_axis.position, axt_v(1, 2, 3), places=5)
  axt_almost_vec(test_axis.direction, axt_v(0, 0, 1), places=5)

  // Axis(origin=(1, 2, 3), direction=(0, 0, 1))
  let test_axis = axt_axis(axt_v(1, 2, 3), axt_v(0, 0, 1))
  axt_almost_vec(test_axis.position, axt_v(1, 2, 3), places=5)
  axt_almost_vec(test_axis.direction, axt_v(0, 0, 1), places=5)

  let test_axis = @geometry.Axis::from_points(axt_v(1, 2, 3), axt_v(1, 2, 4))
  axt_almost_vec(test_axis.position, axt_v(1, 2, 3), places=5)
  axt_almost_vec(test_axis.direction, axt_v(0, 0, 1), places=5)

  let test_axis = @geometry.Axis::from_points(axt_v(1, 2, 3), axt_v(2, 3, 3))
  axt_almost_vec(test_axis.position, axt_v(1, 2, 3), places=5)
  axt_almost_vec(test_axis.direction, axt_v(1, 1, 0).normalized(), places=5)

  // skipped Axis(Edge.make_line(...)) and Axis(edge=...): needs Edge
  // skipped Axis("one"), Axis("one", "up"), Axis(one="up"): type dispatch ruled out by the type system
  // skipped Axis(..., direction=..., end_point=...): conflicting keyword overloads ruled out by the API
  let raised = try {
    @geometry.Axis::from_points(axt_v(1, 2, 3), axt_v(1, 2, 3)) |> ignore
    false
  } catch {
    @geometry.ValueError(_) => true
    _ => false
  }
  assert_true(raised)
  // skipped Axis(edge=bad_edge): needs Edge/Vertex .wrapped
  // skipped Axis(gp_ax1=Edge...): needs Edge / OCCT gp_Ax1
}

// skipped Axis: test_axis_from_occt: OCCT gp_Ax1

///|
test "Axis: test_axis_repr_and_str" {
  let a = axt_axis(axt_v(1, 2, 3), axt_v(4, 5, 6))
  assert_eq(a.format(".2f"), "((1.00, 2.00, 3.00), (0.46, 0.57, 0.68))")
  assert_eq(a.format(".2g"), "((1, 2, 3), (0.46, 0.57, 0.68))")
  assert_true(a.format(".2t").contains("((1.0, 2.0, 3.0), "))
  assert_eq(@geometry.Axis::x().repr(), "Axis((0, 0, 0), (1, 0, 0))")
  assert_eq(
    Show::to_string(@geometry.Axis::y()),
    "Axis: (position=(0, 0, 0), direction=(0, 1, 0))",
  )
}

// skipped Axis: test_axis_copy: copy/deepcopy

///|
test "Axis: test_axis_to_location" {
  let x_location = @geometry.Axis::x().location()
  // isinstance(x_location, Location) holds by type
  axt_almost_vec(x_location.position(), axt_v(0, 0, 0), places=5)
  axt_almost_vec(x_location.orientation(), axt_v(0, 90, 180), places=5)
}

///|
test "Axis: test_axis_located" {
  let y_axis = @geometry.Axis::z().located(
    @geometry.Location::new(
      position=axt_v(0, 0, 1),
      orientation=axt_v(-90, 0, 0),
    ),
  )
  axt_almost_vec(y_axis.position, axt_v(0, 0, 1), places=5)
  axt_almost_vec(y_axis.direction, axt_v(0, 1, 0), places=5)
}

///|
test "Axis: test_from_location" {
  let axis = @geometry.Axis::from_location(
    @geometry.Location::new(
      position=axt_v(1, 2, 3),
      orientation=axt_v(-90, 0, 0),
    ),
  )
  axt_almost_vec(axis.position, axt_v(1, 2, 3), places=6)
  axt_almost_vec(axis.direction, axt_v(0, 1, 0), places=6)
}

///|
test "Axis: test_axis_is_coaxial" {
  let x = @geometry.Axis::x()
  assert_true(x.is_coaxial(axt_axis(axt_v(0, 0, 0), axt_v(1, 0, 0))))
  assert_true(!x.is_coaxial(axt_axis(axt_v(0, 0, 1), axt_v(1, 0, 0))))
  assert_true(!x.is_coaxial(axt_axis(axt_v(0, 0, 0), axt_v(0, 1, 0))))
}

///|
test "Axis: test_axis_is_normal" {
  assert_true(@geometry.Axis::x().is_normal(@geometry.Axis::y()))
  assert_true(!@geometry.Axis::x().is_normal(@geometry.Axis::x()))
}

///|
test "Axis: test_axis_is_opposite" {
  assert_true(
    @geometry.Axis::x().is_opposite(axt_axis(axt_v(1, 1, 1), axt_v(-1, 0, 0))),
  )
  assert_true(!@geometry.Axis::x().is_opposite(@geometry.Axis::x()))
}

///|
test "Axis: test_axis_is_parallel" {
  assert_true(
    @geometry.Axis::x().is_parallel(axt_axis(axt_v(1, 1, 1), axt_v(1, 0, 0))),
  )
  assert_true(!@geometry.Axis::x().is_parallel(@geometry.Axis::y()))
}

///|
test "Axis: test_axis_is_skew" {
  let x = @geometry.Axis::x()
  // Skew Axes
  assert_true(x.is_skew(axt_axis(axt_v(0, 1, 1), axt_v(0, 0, 1))))
  // Perpendicular but intersecting
  assert_true(!x.is_skew(@geometry.Axis::y()))
  // Parallel coincident axes
  assert_true(!x.is_skew(x))
  // Parallel but distinct axes
  assert_true(x.is_skew(axt_axis(axt_v(0, 1, 0), axt_v(1, 0, 0))))
  // Coplanar but not intersecting
  assert_true(
    axt_axis(axt_v(0, 0, 0), axt_v(1, 1, 0)).is_skew(
      axt_axis(axt_v(0, 1, 0), axt_v(1, 1, 0)),
    ),
  )
}

///|
test "Axis: test_axis_angle_between" {
  axt_almost(
    @geometry.Axis::x().angle_between(@geometry.Axis::y()),
    90,
    places=5,
  )
  axt_almost(
    @geometry.Axis::x().angle_between(axt_axis(axt_v(1, 1, 1), axt_v(-1, 0, 0))),
    180,
    places=5,
  )
}

///|
test "Axis: test_axis_reverse" {
  axt_almost_vec(
    @geometry.Axis::x().reverse().direction,
    axt_v(-1, 0, 0),
    places=5,
  )
}

///|
test "Axis: test_axis_reverse_op" {
  let axis = -@geometry.Axis::x()
  axt_almost_vec(axis.direction, axt_v(-1, 0, 0), places=5)
}

// skipped Axis: test_axis_as_edge: needs Edge

///|
test "Axis: test_axis_intersect" {
  let x = @geometry.Axis::x()
  // skipped Axis.X.intersect(Edge.make_line(...)) and Axis.X & Edge: needs Edge
  let intersection = axt_as_vec(
    x.intersect(Ax(axt_axis(axt_v(1, 0, 0), axt_v(0, 1, 0)))),
  )
  axt_almost_vec(intersection, axt_v(1, 0, 0), places=5)
  let i = x.intersect(Ax(axt_axis(axt_v(1, 0, 0), axt_v(1, 0, 0))))
  match i {
    Some(Ax(a)) => assert_true(a == x)
    _ => fail("expected Axis.X")
  }

  // Skew case
  assert_true(x.intersect(Ax(axt_axis(axt_v(0, 1, 1), axt_v(0, 0, 1)))) is None)
  let intersection = axt_as_vec(
    axt_axis(axt_v(1, 2, 3), axt_v(0, 0, 1)).intersect(
      Pln(@geometry.Plane::xy()),
    ),
  )
  axt_almost_vec(intersection, axt_v(1, 2, 0), places=5)

  // skipped arc / ax0 intersections: needs Edge.make_circle
  let i = axt_axis(axt_v(0, 0, 1), axt_v(1, 1, 1)).intersect(
    Vec(axt_v(0.5, 0.5, 1.5)),
  )
  // isinstance(i, Vector)
  let i = axt_as_vec(i)
  axt_almost_vec(i, axt_v(0.5, 0.5, 1.5), places=5)
  assert_true(@geometry.Axis::y().intersect(Vec(axt_v(2, 0, 0))) is None)
  // skipped Axis.Z & (Edge ^ 1) and Axis.Z & Edge...location_at(1): needs Edge
}

///|
test "Axis: test_axis_equal" {
  assert_true(@geometry.Axis::x() == @geometry.Axis::x())
  assert_true(@geometry.Axis::y() == @geometry.Axis::y())
  assert_true(@geometry.Axis::z() == @geometry.Axis::z())
  // skipped Axis.X == AlwaysEqual(): Python-only __eq__ cooperation with foreign types
}

///|
test "Axis: test_axis_not_equal" {
  assert_true(@geometry.Axis::x() != @geometry.Axis::y())
  // skipped Axis.X != object(): Python-only comparison with foreign types
}

///|
test "Axis: test_set" {
  let a0 = axt_axis(axt_v(0, 1, 2), axt_v(3, 4, 5))
  for i in 1..<8 {
    for j in 1..<8 {
      let a1 = axt_axis(
        axt_v(
          a0.position.x + 1.0 / @math.pow(10.0, i.to_double()),
          a0.position.y,
          a0.position.z,
        ),
        axt_v(
          a0.direction.x + 1.0 / @math.pow(10.0, j.to_double()),
          a0.direction.y,
          a0.direction.z,
        ),
      )
      let set : Map[@geometry.Axis, Unit] = Map([])
      set[a0] = ()
      set[a1] = ()
      if a0 == a1 {
        assert_eq(set.length(), 1)
      } else {
        assert_eq(set.length(), 2)
      }
    }
  }
}

///|
test "Axis: test_position_property" {
  let axis = @geometry.Axis::x()
  let axis = axis.with_position(axt_v(1, 2, 3))
  axt_almost_vec(axis.position, axt_v(1, 2, 3))
  let axis = axis.with_position(axis.position + axt_v(1, 2, 3))
  axt_almost_vec(axis.position, axt_v(2, 4, 6))
  // skipped Axis(axis.wrapped): OCCT .wrapped
}

///|
test "Axis: test_direction_property" {
  let axis = @geometry.Axis::x()
  let axis = axis.with_direction(axt_v(1, 2, 3))
  axt_almost_vec(axis.direction, axt_v(1, 2, 3).normalized())
  let axis = axis.with_direction(axis.direction + axt_v(5, 3, 1))
  let expected = (axt_v(1, 2, 3).normalized() + axt_v(5, 3, 1)).normalized()
  axt_almost_vec(axis.direction, expected)
  // skipped Axis(axis.wrapped): OCCT .wrapped
}
