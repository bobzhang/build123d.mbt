// build123d tests of Face.uv_face_with_map (test_direct_api/test_face.py
// test_uv_face, test_sheet_utils.py test_raw_uv_face_edge_provenance) and
// of a bend strip rolled a whole turn round (operations_sheet._wrap_strip
// through UVFrame).

///|
test "Face.uv_face_with_map" {
  // test_uv_face: the dome of a box less a cylinder
  let dome = @topology.Solid::make_sphere(1.0).rotate(@geometry.Axis::x(), 90.0)
  let box = @topology.Solid::make_box(
    1.0,
    1.0,
    1.0,
    plane=@geometry.Plane::new(origin=v(-0.5, -0.5, 0)),
  )
  let domed_box = box
    .common([dome])
    .sub([@topology.Solid::make_cylinder(0.1, 1.0)])
  let spherical_face = domed_box.faces().filter_by_geom_type(Sphere)[0]
  let (mapped_uv_face, edge_map) = spherical_face.uv_face_with_map()
  assert_true(mapped_uv_face.is_valid())
  assert_eq(edge_map.length(), spherical_face.edges().length())
  for source_key, pair in edge_map {
    let (source_edge, mapped_edge) = pair
    assert_eq(source_key, source_edge.hash_code())
    assert_true(mapped_uv_face.edges().iter().any(e => mapped_edge.is_same(e)))
  }
  // it is the uv face
  assert_true(
    near(mapped_uv_face.area(), spherical_face.uv_face().area(), tol=1.0e-9),
  )
}

///|
test "uv_face_with_map of a face with a seam" {
  // test_raw_uv_face_edge_provenance: the side of a cylinder, its seam
  // edge one entry for its two occurrences
  let face = @topology.Solid::make_cylinder(2, 3)
    .faces()
    .filter_by_geom_type(Cylinder)[0]
  let (developed, edge_map) = face.uv_face_with_map()
  assert_eq(edge_map.length(), face.edges().length())
  inspect(edge_map.length(), content="3")
  for source_key, pair in edge_map {
    let (source_edge, developed_edge) = pair
    assert_eq(source_key, source_edge.hash_code())
    assert_true(developed.edges().iter().any(e => developed_edge.is_same(e)))
  }
  // the uv rectangle of the side: 2 pi round, 3 along
  assert_true(near(developed.area(), 2.0 * @math.PI * 3.0, tol=1.0e-6))
}

///|
test "wrap_strip a whole turn round" {
  // a strip as long as the bend's circumference rolled through 360 degrees
  // at radius 2 closes on itself: UVFrame writes it with a seam edge
  let arc = 4.0 * @math.PI
  let strip = @topology.Face::make_rect(arc, 10).translate(v(arc / 2.0, 0, 0))
  let rolled = strip.wrap_strip(v(0, 0, 0), v(1, 0, 0), v(0, 0, 1), 360, 2, arc)
  assert_true(rolled.is_valid())
  assert_true(rolled.geom_type() == Cylinder)
  assert_true(near(rolled.area(), 2.0 * @math.PI * 2.0 * 10.0, tol=1.0e-5))
  // the tube: from the near line round over the axis at (0, 0, 2)
  let box = rolled.bounding_box()
  assert_true(near(box.min.x, -2, tol=1.0e-5) && near(box.max.x, 2, tol=1.0e-5))
  assert_true(near(box.min.z, 0, tol=1.0e-5) && near(box.max.z, 4, tol=1.0e-5))
  // a seam edge: one edge used twice by the face
  let occurrences = rolled.edges().length()
  inspect(occurrences, content="3")
  // folding the other way round turns about an axis below
  let under = strip.wrap_strip(v(0, 0, 0), v(1, 0, 0), v(0, 0, 1), -360, 2, arc)
  assert_true(under.is_valid())
  assert_true(near(under.bounding_box().min.z, -4, tol=1.0e-5))
  // further than a whole turn the strip would overlap itself
  let longer = @topology.Face::make_rect(arc * 1.25, 10).translate(
    v(arc * 0.625, 0, 0),
  )
  inspect(
    failure(() => {
      longer.wrap_strip(v(0, 0, 0), v(1, 0, 0), v(0, 0, 1), 450, 2, arc * 1.25)
    }),
    content="the shape would overlap itself wrapped around the face: it spans a whole turn or more where it is not sheared",
  )
  // short of a whole turn the strip is written directly, as before
  let half = @topology.Face::make_rect(arc / 2.0, 10).translate(
    v(arc / 4.0, 0, 0),
  )
  let bent = half.wrap_strip(
    v(0, 0, 0),
    v(1, 0, 0),
    v(0, 0, 1),
    180,
    2,
    arc / 2.0,
  )
  assert_true(near(bent.area(), 2.0 * @math.PI * 10.0, tol=1.0e-5))
}
