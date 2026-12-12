// Port of build123d tests/test_direct_api/test_location.py

///|
/// Python `assertAlmostEqual(a, b, places)` for Vectors: passes when
/// `a == b` (build123d Vector equality), else `round(abs(a - b), places) == 0`.
fn loc_t_almost_v(
  a : @geometry.Vector,
  b : @geometry.Vector,
  places : Int,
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
/// Python `assertAlmostEqual(a, b, places)` for floats.
fn loc_t_almost_f(
  a : Double,
  b : Double,
  places? : Int = 7,
) -> Unit raise {
  if a == b {
    return
  }
  let d = (a - b).abs()
  if @geometry.py_round(d, places) != 0.0 {
    fail("\{a} != \{b} within \{places} places (diff \{d})")
  }
}

///|
/// `assertEqual` for values without a Debug impl.
fn[T : Eq + Show] loc_t_eq(a : T, b : T) -> Unit raise {
  if a != b {
    fail("\{a} != \{b}")
  }
}

///|
fn loc_t_v(x : Double, y : Double, z : Double) -> @geometry.Vector {
  @geometry.Vector::new(x, y, z)
}

///|
/// The rotation angle in degrees of a location (Python:
/// `degrees(loc.wrapped.Transformation().GetRotation().GetRotationAngle())`),
/// computed from the trace of the rotation matrix.
fn loc_t_rotation_angle(l : @geometry.Location) -> Double raise {
  let m = l.to_matrix()
  let tr = m.get(0, 0) + m.get(1, 1) + m.get(2, 2)
  let c = ((tr - 1.0) / 2.0).clamp(min=-1.0, max=1.0)
  @math.acos(c) * 180.0 / @math.PI
}

///|
test "Location: test_location" {
  let loc0 = @geometry.Location::identity()
  loc_t_almost_v(loc0.position(), loc_t_v(0, 0, 0), 5)
  loc_t_almost_f(0, loc_t_rotation_angle(loc0))

  // Tuple
  let loc0 = @geometry.Location::new(position=loc_t_v(0, 0, 1))
  loc_t_almost_v(loc0.position(), loc_t_v(0, 0, 1), 5)

  // List
  let loc0 = @geometry.Location::new(
    position=@geometry.Vector::from_array([0.0, 0.0, 1.0]),
  )
  loc_t_almost_v(loc0.position(), loc_t_v(0, 0, 1), 5)

  // Vector
  let loc1 = @geometry.Location::new(position=loc_t_v(0, 0, 1))
  loc_t_almost_v(loc1.position(), loc_t_v(0, 0, 1), 5)

  // rotation + translation
  let loc2 = @geometry.Location::from_axis_angle(
    loc_t_v(0, 0, 1),
    45,
    direction=loc_t_v(0, 0, 1),
  )
  loc_t_almost_f(45, loc_t_rotation_angle(loc2))

  // skipped: gp_Trsf constructor (loc3 = Location(gp_Trsf)) - OCCT wrapped object
  // skipped: Location(gp_Trsf()) (loc4) - OCCT wrapped object

  // Test composition
  let loc4 = @geometry.Location::from_axis_angle(
    loc_t_v(0, 0, 0),
    15,
    direction=loc_t_v(0, 0, 1),
  )
  let loc5 = loc1 * loc4
  let loc6 = loc4 * loc4
  let loc7 = loc4.pow(2)
  loc_t_almost_v(loc5.position(), loc_t_v(0, 0, 1), 5)
  loc_t_almost_f(15, loc_t_rotation_angle(loc5))
  loc_t_almost_f(30, loc_t_rotation_angle(loc6))
  loc_t_almost_f(30, loc_t_rotation_angle(loc7))

  // skipped: Location("xy_plane") TypeError - ruled out by the type system

  // Test that the computed rotation matrix and intrinsic euler angles return
  // the same. Python uses gp_Trsf rotations and random angles; here the
  // rotations are built with Location::rotation_about and fixed samples in
  // (-2 pi, 2 pi).
  let samples : Array[(Double, Double, Double)] = [
    (1.1, -2.3, 4.5),
    (-5.9, 0.7, -3.2),
    (6.1, 5.0, -6.2),
    (-0.4, -1.5, 2.9),
  ]
  for s in samples {
    let (about_x, about_y, about_z) = s
    let dx = about_x * 180.0 / @math.PI
    let dy = about_y * 180.0 / @math.PI
    let dz = about_z * 180.0 / @math.PI
    let loc1 = @geometry.Location::rotation_about(@geometry.Axis::x(), dx) *
      @geometry.Location::rotation_about(@geometry.Axis::y(), dy) *
      @geometry.Location::rotation_about(@geometry.Axis::z(), dz)
    let loc2 = @geometry.Location::rotation(
      x=dx,
      y=dy,
      z=dz,
      ordering=@enums.RotationOrder::IntrinsicXYZ,
    )
    loc_t_almost_v(loc1.to_tuple().0, loc2.to_tuple().0, 5)
    loc_t_almost_v(loc1.to_tuple().1, loc2.to_tuple().1, 5)
  }
  let loc1 = @geometry.Location::from_axis_angle(@geometry.Vector::xy(1, 2), 34)
  loc_t_almost_v(loc1.to_tuple().0, loc_t_v(1, 2, 0), 5)
  loc_t_almost_v(loc1.to_tuple().1, loc_t_v(0, 0, 34), 5)
  let rot_angles = loc_t_v(-115.00, 35.00, -135.00)
  let loc2 = @geometry.Location::new(
    position=loc_t_v(1, 2, 3),
    orientation=rot_angles,
  )
  loc_t_almost_v(loc2.to_tuple().0, loc_t_v(1, 2, 3), 5)
  loc_t_almost_v(loc2.to_tuple().1, rot_angles, 5)

  // Location(loc2): copy constructor; Location is an immutable value here
  let loc3 = loc2
  loc_t_almost_v(loc3.to_tuple().0, loc_t_v(1, 2, 3), 5)
  loc_t_almost_v(loc3.to_tuple().1, rot_angles, 5)
}

///|
test "Location: test_location_kwarg_parameters" {
  let loc = @geometry.Location::new(position=loc_t_v(10, 20, 30))
  loc_t_almost_v(loc.position(), loc_t_v(10, 20, 30), 5)
  let loc = @geometry.Location::new(
    position=loc_t_v(10, 20, 30),
    orientation=loc_t_v(10, 20, 30),
  )
  loc_t_almost_v(loc.position(), loc_t_v(10, 20, 30), 5)
  loc_t_almost_v(loc.orientation(), loc_t_v(10, 20, 30), 5)
  let loc = @geometry.Location::new(
    position=loc_t_v(10, 20, 30),
    orientation=loc_t_v(90, 0, 90),
    ordering=@enums.RotationOrder::ExtrinsicXYZ,
  )
  loc_t_almost_v(loc.position(), loc_t_v(10, 20, 30), 5)
  loc_t_almost_v(loc.orientation(), loc_t_v(0, 90, 90), 5)
  let loc = @geometry.Location::new(
    position=loc_t_v(10, 20, 30),
    orientation=loc_t_v(10, 20, 30),
  )
  loc_t_almost_v(loc.position(), loc_t_v(10, 20, 30), 5)
  loc_t_almost_v(loc.orientation(), loc_t_v(10, 20, 30), 5)
  let loc = @geometry.Location::from_plane(@geometry.Plane::isometric())
  loc_t_almost_v(loc.position(), loc_t_v(0, 0, 0), 5)
  loc_t_almost_v(loc.orientation(), loc_t_v(45.00, 35.26, 30.00), 2)
  // Location(location=Location()): copy of the identity
  let loc = @geometry.Location::identity()
  loc_t_almost_v(loc.position(), loc_t_v(0, 0, 0), 5)
}

///|
test "Location: test_location_parameters" {
  let loc = @geometry.Location::new(position=loc_t_v(10, 20, 30))
  loc_t_almost_v(loc.position(), loc_t_v(10, 20, 30), 5)
  let loc = @geometry.Location::new(
    position=loc_t_v(10, 20, 30),
    orientation=loc_t_v(10, 20, 30),
  )
  loc_t_almost_v(loc.position(), loc_t_v(10, 20, 30), 5)
  loc_t_almost_v(loc.orientation(), loc_t_v(10, 20, 30), 5)
  let loc = @geometry.Location::new(
    position=loc_t_v(10, 20, 30),
    orientation=loc_t_v(10, 20, 30),
    ordering=@enums.RotationOrder::IntrinsicXYZ,
  )
  loc_t_almost_v(loc.position(), loc_t_v(10, 20, 30), 5)
  loc_t_almost_v(loc.orientation(), loc_t_v(10, 20, 30), 5)
  let loc = @geometry.Location::new(
    position=loc_t_v(10, 20, 30),
    orientation=loc_t_v(30, 20, 10),
    ordering=@enums.RotationOrder::ExtrinsicZYX,
  )
  loc_t_almost_v(loc.position(), loc_t_v(10, 20, 30), 5)
  loc_t_almost_v(loc.orientation(), loc_t_v(10, 20, 30), 5)
  // skipped: Location(x=10), Location(pos, rot, tuple), Location(Intrinsic.XYZ) TypeErrors - ruled out by the type system
}

///|
test "Location: test_location_repr_and_str" {
  let l = @geometry.Location::new(
    position=loc_t_v(1, 2, 3),
    orientation=loc_t_v(4, 5, 6),
  )
  assert_eq(l.format(".2f"), "((1.00, 2.00, 3.00), (4.00, 5.00, 6.00))")
  assert_eq(l.format(".2g"), "((1, 2, 3), (4, 5, 6))")
  assert_true(l.format(".2t").contains("((1.0, 2.0, 3.0), "))
  assert_eq(
    @geometry.Location::identity().repr(),
    "Location((0, 0, 0), (0, 0, 0))",
  )
  assert_eq(
    "\{@geometry.Location::identity()}",
    "Location: (position=(0, 0, 0), orientation=(0, 0, 0))",
  )
  let loc = @geometry.Location::new(
    position=loc_t_v(1, 2, 3),
    orientation=loc_t_v(33, 45, 67),
  )
  assert_eq(
    "\{loc}",
    "Location: (position=(1, 2, 3), orientation=(33, 45, 67))",
  )
}

///|
test "Location: test_location_inverted" {
  let loc = @geometry.Location::from_plane(@geometry.Plane::xz())
  loc_t_almost_v(loc.inverse().orientation(), loc_t_v(-90, 0, 0), 6)
}

///|
test "Location: test_set_position" {
  let loc = @geometry.Location::from_plane(@geometry.Plane::xz())
  let loc = loc.with_position(loc_t_v(1, 2, 3))
  loc_t_almost_v(loc.position(), loc_t_v(1, 2, 3), 6)
  loc_t_almost_v(loc.orientation(), loc_t_v(90, 0, 0), 6)
}

///|
test "Location: test_set_orientation" {
  let loc = @geometry.Location::new(
    position=loc_t_v(1, 2, 3),
    orientation=loc_t_v(90, 0, 0),
  )
  let loc = loc.with_orientation(loc_t_v(-90, 0, 0))
  loc_t_almost_v(loc.position(), loc_t_v(1, 2, 3), 6)
  loc_t_almost_v(loc.orientation(), loc_t_v(-90, 0, 0), 6)
}

// skipped: test_copy - copy/deepcopy

///|
test "Location: test_equal" {
  let loc = @geometry.Location::new(
    position=loc_t_v(1, 2, 3),
    orientation=loc_t_v(4, 5, 6),
  )
  let same = @geometry.Location::new(
    position=loc_t_v(1, 2, 3),
    orientation=loc_t_v(4, 5, 6),
  )
  loc_t_eq(loc, same)
  // skipped: loc == AlwaysEqual() - Python-only __eq__ cooperation
}

///|
test "Location: test_not_equal" {
  let loc = @geometry.Location::new(
    position=loc_t_v(1, 2, 3),
    orientation=loc_t_v(40, 50, 60),
  )
  let diff_position = @geometry.Location::new(
    position=loc_t_v(3, 2, 1),
    orientation=loc_t_v(40, 50, 60),
  )
  let diff_orientation = @geometry.Location::new(
    position=loc_t_v(1, 2, 3),
    orientation=loc_t_v(60, 50, 40),
  )
  assert_true(loc != diff_position)
  assert_true(loc != diff_orientation)
  // skipped: loc != object() - Python-only type dispatch
}

///|
test "Location: test_set" {
  let l0 = @geometry.Location::new(
    position=loc_t_v(0, 1, 2),
    orientation=loc_t_v(3, 4, 5),
  )
  for i in 1..<8 {
    for j in 1..<8 {
      let l1 = @geometry.Location::new(
        position=loc_t_v(
          l0.position().x + 1.0 / @math.pow(10.0, i.to_double()),
          l0.position().y,
          l0.position().z,
        ),
        orientation=loc_t_v(
          l0.orientation().x + 1.0 / @math.pow(10.0, j.to_double()),
          l0.orientation().y,
          l0.orientation().z,
        ),
      )
      let set : Map[@geometry.Location, Unit] = Map::new()
      set[l0] = ()
      set[l1] = ()
      if l0 == l1 {
        assert_eq(set.length(), 1)
      } else {
        assert_eq(set.length(), 2)
      }
    }
  }
}

///|
test "Location: test_neg" {
  let loc = @geometry.Location::new(
    position=loc_t_v(1, 2, 3),
    orientation=loc_t_v(0, 35, 127),
  )
  let n_loc = -loc
  loc_t_almost_v(n_loc.position(), loc_t_v(1, 2, 3), 5)
  loc_t_almost_v(n_loc.orientation(), loc_t_v(180, -35, -127), 5)
}

///|
test "Location: test_mult_iterable" {
  // GridLocations(4, 4, 2, 1) (build_common, not in the geometry package)
  // yields Pos(-2, 0, 0) and Pos(2, 0, 0)
  let grid = [@geometry.pos(x=-2), @geometry.pos(x=2)]
  let locs = @geometry.Location::new(position=loc_t_v(1, 2, 0)).mul_all(grid)
  loc_t_almost_v(locs[0].position(), loc_t_v(-1, 2, 0), 5)
  loc_t_almost_v(locs[1].position(), loc_t_v(3, 2, 0), 5)
}

///|
test "Location: test_intersection" {
  // Edge.make_line((0, 0, 0), (1, 1, 1)).location_at(0 / 1): a location at the
  // line's ends with its Z axis along the line (Edge not in this package)
  let line_dir = loc_t_v(1, 1, 1)
  let l0 = @geometry.Location::from_plane(
    @geometry.Plane::new(origin=loc_t_v(0, 0, 0), z_dir=line_dir),
  )
  let l1 = @geometry.Location::from_plane(
    @geometry.Plane::new(origin=loc_t_v(1, 1, 1), z_dir=line_dir),
  )
  assert_true(l0.intersect(Loc(l1)) is None)
  loc_t_eq(l1.intersect(Loc(l1)), Some(Loc(l1)))
  match l1.intersect(Vec(loc_t_v(1, 1, 1))) {
    Some(Vec(i)) => loc_t_almost_v(i, loc_t_v(1, 1, 1), 5)
    other => fail("expected a Vector, got \{other}")
  }
  let axis = @geometry.Axis::new(loc_t_v(0.5, 0.5, 0.5), loc_t_v(1, 1, 1))
  match l1.intersect(Ax(axis)) {
    Some(Loc(i)) => loc_t_eq(i, l1)
    other => fail("expected a Location, got \{other}")
  }
  let p = @geometry.Plane::xy()
    .rotated(rotation=loc_t_v(45, 0, 0))
    .shift_origin(loc_t_v(1, 0, 0))
  let l = @geometry.Location::from_axis_angle(
    loc_t_v(1, 0, 0),
    45,
    direction=loc_t_v(1, 0, 0),
  )
  match l.intersect(Pln(p)) {
    Some(Loc(i)) => {
      loc_t_almost_v(i.position(), loc_t_v(1, 0, 0), 5)
      loc_t_almost_v(i.orientation(), l.orientation(), 5)
    }
    other => fail("expected a Location, got \{other}")
  }
  // skipped: Location & Solid, Edge/Solid intersect assertions - need Shapes
}

///|
test "Location: test_pos" {
  // skipped: Pos(0, "foo") TypeError - ruled out by the type system
  loc_t_eq(@geometry.pos(x=1, y=2, z=3).position(), loc_t_v(1, 2, 3))
  // Pos((1, 2, 3))
  loc_t_eq(@geometry.pos_v(loc_t_v(1, 2, 3)).position(), loc_t_v(1, 2, 3))
  // Pos(v=(1, 2, 3))
  loc_t_eq(@geometry.pos_v(loc_t_v(1, 2, 3)).position(), loc_t_v(1, 2, 3))
  loc_t_eq(@geometry.Location::pos(x=1, y=2, z=3).position(), loc_t_v(1, 2, 3))
  // Pos(Vector(1, 2, 3))
  loc_t_eq(@geometry.pos_v(loc_t_v(1, 2, 3)).position(), loc_t_v(1, 2, 3))
  loc_t_eq(@geometry.pos(x=1, y=2, z=3).position(), loc_t_v(1, 2, 3))
}

///|
test "Location: test_center" {
  loc_t_eq(
    @geometry.Location::new(
      position=loc_t_v(2, 4, 8),
      orientation=loc_t_v(1, 2, 3),
    ).center(),
    loc_t_v(2, 4, 8),
  )
}

///|
test "Location: test_mirror_location" {
  // Original location: positioned at (10, 0, 5) with a rotated orientation
  let loc = @geometry.Location::new(
    position=loc_t_v(10, 0, 5),
    orientation=loc_t_v(30, 45, 60),
  )
  // Mirror across the YZ plane (X-flip)
  let mirrored = loc.mirror(@geometry.Plane::yz())
  // Check mirrored position
  loc_t_eq(mirrored.position(), loc_t_v(-10, 0, 5))
  // Check that the mirrored orientation is still right-handed
  let plane = @geometry.Plane::from_location(mirrored)
  let cross = plane.x_dir.cross(plane.y_dir)
  let dot = cross.dot(plane.z_dir)
  assert_true(dot > 0.999, msg="Orientation is not right-handed")
}

// skipped: TestPosValidation.test_unexpected_keyword - Python kwargs dispatch
