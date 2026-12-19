// Port of build123d tests/test_direct_api/test_json.py

///|
/// json.dumps(obj, cls=GeomEncoder) then json.loads(..., object_hook=geometry_hook).
/// The test package does not import moonbitlang/core/json (no @json.parse),
/// so the Json value is decoded directly, without going through text.
fn[T : ToJson] js_round_trip(obj : T) -> @geometry.GeomValue raise {
  @geometry.geometry_from_json(obj.to_json())
}

///|
/// unittest assertAlmostEqual(first, second, places) for Vectors
fn js_assert_vec_almost(
  a : @geometry.Vector,
  b : @geometry.Vector,
  places : Int32,
) -> Unit raise {
  if a == b {
    return
  }
  let diff = (a - b).length()
  if @geometry.py_round(diff, places) != 0.0 {
    fail("\{a} != \{b} within \{places} places (diff \{diff})")
  }
}

///|
test "TestGeomEncode: test_as_json" {
  guard js_round_trip(@geometry.Axis::y()) is GAxis(axis) else {
    fail("expected an Axis")
  }
  assert_true(@geometry.Axis::y() == axis, msg="\{axis}")

  guard js_round_trip(@geometry.Color::from_name("red")) is GColor(color) else {
    fail("expected a Color")
  }
  assert_true(
    @geometry.Color::from_name("red").to_array() == color.to_array(),
    msg="\{color.to_array()}",
  )

  let loc = @geometry.Location::new(
    position=@geometry.Vector::new(0, 1, 2),
    orientation=@geometry.Vector::new(4, 8, 16),
  )
  guard js_round_trip(loc) is GLocation(loc_json) else {
    fail("expected a Location")
  }
  js_assert_vec_almost(loc.position(), loc_json.position(), 5)
  js_assert_vec_almost(loc.orientation(), loc_json.orientation(), 5)

  guard js_round_trip(@geometry.Plane::xz()) is GPlane(plane) else {
    fail("expected a Plane")
  }
  assert_true(@geometry.Plane::xz() == plane, msg="\{plane}")

  // Rotation((0, 1, 4))
  let rot = @geometry.Location::rotation(x=0, y=1, z=4)
  guard js_round_trip(rot) is GLocation(rotation) else {
    fail("expected a Location")
  }
  js_assert_vec_almost(rot.position(), rotation.position(), 5)
  js_assert_vec_almost(rot.orientation(), rotation.orientation(), 5)

  guard js_round_trip(@geometry.Vector::new(1, 2, 4)) is GVector(vector) else {
    fail("expected a Vector")
  }
  assert_true(@geometry.Vector::new(1, 2, 4) == vector, msg="\{vector}")
}

///|
test "TestGeomEncode: test_as_json_error" {
  // skipped: json.dumps(Matrix(), cls=GeomEncoder) TypeError - Matrix has no ToJson (compile-time)
  // '{"Vector": [1.0, 2.0, 4.0], "Color": [0, 0, 0, 0]}', as a Json value
  let parsed : Json = { "Vector": [1.0, 2.0, 4.0], "Color": [0, 0, 0, 0] }
  try {
    @geometry.geometry_from_json(parsed) |> ignore
    fail("expected ValueError")
  } catch {
    @geometry.ValueError(_) => ()
    e => fail("expected ValueError, got \{e}")
  }
}
