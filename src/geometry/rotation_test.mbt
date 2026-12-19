// Port of build123d tests/test_direct_api/test_rotation.py
// Python `Rotation` is `Location::rotation` (or the short form `rot`).

///|
/// Python `assertAlmostEqual(a, b, places)` for Vectors: passes when
/// `a == b` (build123d Vector equality), else `round(abs(a - b), places) == 0`.
fn rot_t_almost_v(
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
test "Rotation: test_rotation_parameters" {
  let expected = @geometry.Vector::new(10, 20, 30)
  // Rotation(10, 20, 30)
  let r = @geometry.Location::rotation(x=10, y=20, z=30)
  rot_t_almost_v(r.orientation(), expected, 5)
  // Rotation(10, 20, Z=30)
  let r = @geometry.rot(x=10, y=20, z=30)
  rot_t_almost_v(r.orientation(), expected, 5)
  // Rotation(10, 20, Z=30, ordering=Intrinsic.XYZ)
  let r = @geometry.Location::rotation(
    x=10,
    y=20,
    z=30,
    ordering=@enums.RotationOrder::IntrinsicXYZ,
  )
  rot_t_almost_v(r.orientation(), expected, 5)
  // Rotation(10, Y=20, Z=30)
  let r = @geometry.rot(x=10, y=20, z=30)
  rot_t_almost_v(r.orientation(), expected, 5)
  // Rotation((10, 20, 30)): no tuple overload; Location::new(orientation=)
  let r = @geometry.Location::new(orientation=@geometry.Vector::new(10, 20, 30))
  rot_t_almost_v(r.orientation(), expected, 5)
  // Rotation(10, 20, 30, Intrinsic.XYZ)
  let r = @geometry.rot(
    x=10,
    y=20,
    z=30,
    ordering=@enums.RotationOrder::IntrinsicXYZ,
  )
  rot_t_almost_v(r.orientation(), expected, 5)
  // Rotation((30, 20, 10), Extrinsic.ZYX)
  let r = @geometry.Location::new(
    orientation=@geometry.Vector::new(30, 20, 10),
    ordering=@enums.RotationOrder::ExtrinsicZYX,
  )
  rot_t_almost_v(r.orientation(), expected, 5)
  // Rotation((30, 20, 10), ordering=Extrinsic.ZYX)
  let r = @geometry.Location::rotation(
    x=30,
    y=20,
    z=10,
    ordering=@enums.RotationOrder::ExtrinsicZYX,
  )
  rot_t_almost_v(r.orientation(), expected, 5)
  // skipped: Rotation(x=10) TypeError - ruled out by the type system
}

// skipped: TestRotationValidation.test_too_many_positional_arguments - TypeError (type system)
// skipped: TestRotationValidation.test_invalid_first_positional_argument - TypeError (type system)
// skipped: TestRotationValidation.test_axis_angle_type_checks - TypeError (type system)
// skipped: TestRotationValidation.test_rotation_like_conflicts_with_euler_angles - TypeError (type system: no combined rotation/X overload)
// skipped: TestRotationValidation.test_ordering_must_be_an_enum - TypeError (type system)
// skipped: TestRotationValidation.test_euler_angles_must_be_numbers - TypeError (type system)
// skipped: TestRotationValidation.test_rotation_like_must_be_a_supported_type - TypeError (type system)
