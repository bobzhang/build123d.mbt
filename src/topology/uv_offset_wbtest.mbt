// The tests of build123d's test_uv_offset.py that call uv_offset's private
// _boundary and _prove, and the empty face.

///|
fn uow_message(f : () -> Unit raise) -> String {
  try f() catch {
    @geometry.ValueError(m) => m
    OcctError(m) => m
    e => "\{e}"
  } noraise {
    _ => ""
  }
}

///|
test "uv_offset: a result that is not the offset is refused" {
  let ball = Solid::make_sphere(5.0).faces()[0]
  let planar = Face::new(Wire::make_circle(2.0))
  let disc = match ball.wrap(planar, ball.location_at_uv(0.25, 0.5)) {
    Face(face) => face
    _ => fail("not a face")
  }
  let grown = disc.offset_2d(0.5)[0]
  let (boundary, _) = boundary_of(disc)
  prove(boundary, [grown], 0.5, false) // the real offset passes
  for item in [([disc], 0.5), ([grown, disc], 0.5), ([grown], 0.2)] {
    let (faces, amount) = item
    assert_true(
      uow_message(() => prove(boundary, faces, amount, false)).contains(
        "could not be built",
      ),
    )
  }
}

///|
test "uv_offset: an empty face is refused" {
  assert_true(
    uow_message(() => ignore(empty_face().offset_2d(1.0))).contains("empty"),
  )
}

///|
/// test_a_failed_kernel_offset_is_followed_along_geodesics, without the
/// mock of _kernel_try: the geodesic offset that by_surface falls back on
/// is called directly, on a plane, a cylinder and a cone alike.
test "uv_offset: the geodesic fallback on surfaces that unroll" {
  let drilled = Solid::make_cylinder(
    6.0,
    20.0,
    plane=@geometry.Plane::new(origin=@geometry.Vector::new(0, 0, -10)),
  ).cut([
    Solid::make_cylinder(
      2.0,
      20.0,
      plane=@geometry.Plane::new(
        origin=@geometry.Vector::new(-10, 0, 0),
        z_dir=@geometry.Vector::new(1, 0, 0),
      ),
    ),
  ])
  let walls = drilled.faces().filter_by_geom_type(Cylinder).to_array()
  walls.sort_by((a, b) => a.area().compare(b.area()))
  let wall = walls[0]
  let inset = offset_geodesic(wall, -1.0, Arc, 1.0e-4)
  assert_eq(inset.length(), 1)
  assert_true(inset[0].is_valid())
  assert_eq(inset[0].uv_face().edges().length() - inset[0].edges().length(), 1)
  assert_true(inset[0].area() < wall.area() - 2.0 * 4.0 * @math.PI * 0.9)
  let plate = Face::make_rect(8, 5)
    .sub([Face::new(Wire::make_circle(1.0))])
    .faces()[0]
  let cone = Solid::make_cone(
      7.0,
      4.0,
      12.0,
      plane=@geometry.Plane::new(origin=@geometry.Vector::new(0, 0, -6)),
    )
    .faces()
    .filter_by_geom_type(Cone)[0]
  let on_the_cone = match cone.wrap(plate, cone.location_at_uv(0.3, 0.5)) {
    Face(face) => face
    _ => fail("not a face")
  }
  // by 0.4 the flat plate keeps 7.2 by 4.2 less a hole of radius 1.4
  let left_of_plate = 7.2 * 4.2 - @math.PI * 1.4 * 1.4
  for face in [plate, on_the_cone] {
    let inset = offset_geodesic(face, -0.4, Arc, 1.0e-4)
    assert_eq(inset.length(), 1)
    assert_true(inset[0].is_valid())
    assert_true((inset[0].area() - left_of_plate).abs() < 1.0e-3)
  }
  // nor is the apex of a cone stepped over
  let pointed = Solid::make_cone(
      4.0,
      0.5,
      6.0,
      plane=@geometry.Plane::new(origin=@geometry.Vector::new(0, 0, -3)),
    )
    .faces()
    .filter_by_geom_type(Cone)[0]
  assert_true(
    uow_message(() => ignore(pointed.offset_2d(2.0))).contains("apex"),
  )
}
