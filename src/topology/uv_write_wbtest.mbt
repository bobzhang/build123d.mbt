// The tests of build123d's test_uv_write.py that call uv_write's private
// maps (_cone_inverse_map, _sphere_map, _geodesic_map, _affine_map).

///|
fn uww_vec(x : Double, y : Double, z : Double) -> @geometry.Vector {
  @geometry.Vector::new(x, y, z)
}

///|
fn uww_near(a : Double, b : Double, tol : Double) -> Bool {
  (a - b).abs() <= tol
}

///|
fn uww_cone(base : Double, top : Double) -> Solid raise {
  Solid::make_cone(
    base,
    top,
    10.0,
    plane=@geometry.Plane::new(origin=uww_vec(0, 0, -5)),
  )
}

///|
fn uww_cone_side(solid : Solid) -> Face raise {
  solid.faces().filter_by_geom_type(Cone)[0]
}

///|
test "uv_write cone: the inverse map undoes the map" {
  // widening and narrowing cones, wherever and however the frame sits
  for radii in [(5.0, 2.0), (2.0, 5.0)] {
    let solid = uww_cone(radii.0, radii.1)
      .rotate(@geometry.Axis::x(), 20.0)
      .rotate(@geometry.Axis::y(), 30.0)
      .rotate(@geometry.Axis::z(), 40.0)
      .translate(uww_vec(3, -2, 4))
    let surface = uww_cone_side(solid)
    let location = surface.location_at_uv(0.3, 0.6, x_dir=uww_vec(1, 1, 0))
    let frame = surface.uv_frame(location)
    let to_flat = cone_inverse_map(surface, location)
    guard frame.mapping is Mapping(mapping) else { fail("not a function") }
    for flat in [(0.0, 0.0), (2.0, 1.0), (-3.0, 2.0), (1.5, -2.5)] {
      let (u, v) = mapping(flat.0, flat.1)
      let back = to_flat(u, v)
      assert_true(uww_near(back.0, flat.0, 1.0e-9))
      assert_true(uww_near(back.1, flat.1, 1.0e-9))
    }
  }
}

///|
test "uv_write cone: the inverse map lays the rim on an arc" {
  let surface = uww_cone_side(uww_cone(5, 2))
  let location = surface.location_at_uv(0.5, 0.5, x_dir=uww_vec(1, 0, 0))
  let to_flat = cone_inverse_map(surface, location)
  let slant = @math.hypot(10, 3)
  let v_apex = 2.0 * slant / 3.0 + slant // past the narrow rim, from the wide one
  let (ax, ay) = to_flat(0.0, v_apex)
  let apex = uww_vec(ax, ay, 0)
  let rim = [0.0, 1.0, 2.0].map(u => {
    let (x, y) = to_flat(u, 0.0)
    uww_vec(x, y, 0)
  })
  let distance = 5.0 * slant / 3.0 // the wide rim's distance from the apex
  for point in rim {
    assert_true(uww_near((point - apex).length(), distance, 1.0e-9))
  }
  // one radian of the rim is its radius long, and so is its arc
  let turned = (rim[0] - apex).get_angle(rim[1] - apex)
  assert_true(uww_near(turned * @math.PI / 180.0 * distance, 5.0, 1.0e-9))
}

///|
test "uv_write cone: the whole face goes flat and back" {
  let cone = uww_cone(5, 2)
  let surface = uww_cone_side(cone)
  for where_ in [0.5, 0.2] {
    let location = surface.location_at_uv(where_, 0.5, x_dir=uww_vec(1, 0, 0))
    let to_flat = cone_inverse_map(surface, location)
    let (_, _, v_min, v_max) = surface.uv_bounds()
    let rims = [v_min, v_max].map(v => {
      [0.0, @math.PI, 2.0 * @math.PI].map(u => {
        let (x, y) = to_flat(u, v)
        uww_vec(x, y, 0)
      })
    })
    let sector = Face::new(
      Wire::new([
        Edge::make_three_point_arc(rims[0][0], rims[0][1], rims[0][2]),
        Edge::make_line(rims[0][2], rims[1][2]),
        Edge::make_three_point_arc(rims[1][2], rims[1][1], rims[1][0]),
        Edge::make_line(rims[1][0], rims[0][0]),
      ]),
    )
    assert_true(uww_near(sector.area(), surface.area(), 1.0e-5))
    let written = surface.uv_frame(location).write_face(sector)
    assert_eq(written.length(), 1)
    let written = written[0]
    assert_true(written.is_valid())
    assert_true(uww_near(written.area(), surface.area(), 1.0e-4))
    assert_eq(written.uv_face().edges().length() - written.edges().length(), 1)
    // it covers the cone's face exactly
    assert_eq(surface.cut([written]).faces().length(), 0)
    let sunk = cone.cut([Solid::thicken(written, -0.3)])
    assert_true(sunk.is_valid())
    assert_true(sunk.volume() < cone.volume())
  }
}

///|
test "uv_write geodesic: agrees with the closed forms" {
  let sphere = Solid::make_sphere(5.0).faces()[0]
  let location = sphere.location_at_uv(0.3, 0.6, x_dir=uww_vec(1, 0, 0))
  let geodesic = geodesic_map(sphere, location, 1.0e-4)
  let closed_form = sphere_map(sphere, location)
  let cylinder = Solid::make_cylinder(5.0, 10.0)
    .faces()
    .filter_by_geom_type(Cylinder)[0]
  let location = cylinder.location_at_uv(0.3, 0.6, x_dir=uww_vec(0, 0, 1))
  let unrolled = geodesic_map(cylinder, location, 1.0e-4)
  let affine = affine_map(cylinder, location)
  for flat in [(1.0, 0.0), (0.0, 1.0), (-2.0, 1.5), (3.0, -3.0), (0.1, 4.0)] {
    let (x, y) = flat
    let (gu, gv) = geodesic(x, y)
    let (cu, cv) = closed_form(x, y)
    assert_true(uww_near(gu, cu, 1.0e-6))
    assert_true(uww_near(gv, cv, 1.0e-6))
    let image = affine.multiply_vector(uww_vec(x, y, 0))
    let (uu, uv) = unrolled(x, y)
    assert_true(uww_near(uu, image.x, 1.0e-9))
    assert_true(uww_near(uv, image.y, 1.0e-9))
  }
}

///|
test "uv_write geodesic: poles are refused" {
  let sphere = Solid::make_sphere(5.0).faces()[0]
  let message = (f : () -> (Double, Double) raise) => {
    try f() catch {
      @geometry.ValueError(m) => m
      e => "\{e}"
    } noraise {
      _ => ""
    }
  }
  let at_pole = geodesic_map(
    sphere,
    sphere.location_at_uv(0.5, 1.0, x_dir=uww_vec(1, 0, 0)),
    1.0e-4,
  )
  assert_true(message(() => at_pole(1.0, 0.0)).contains("pole"))
  // a geodesic from the equator straight up runs into the pole
  let from_equator = geodesic_map(
    sphere,
    sphere.location_at_uv(0.5, 0.5, x_dir=uww_vec(1, 0, 0)),
    1.0e-4,
  )
  assert_true(
    message(() => from_equator(0.0, 5.0 * @math.PI / 2.0)).contains("pole"),
  )
}

///|
test "uv_write: an empty face" {
  let message = (f : () -> Unit raise) => {
    try f() catch {
      @geometry.ValueError(m) => m
      e => "\{e}"
    } noraise {
      _ => ""
    }
  }
  let target = @geometry.Location::identity()
  let edge = Edge::make_line(uww_vec(0, 0, 0), uww_vec(1, 1, 0))
  assert_true(
    message(() => ignore(empty_face().wrap(edge, target))).contains(
      "empty face",
    ),
  )
  assert_true(
    message(() => ignore(empty_face().uv_face())).contains(
      "An empty Face has no surface",
    ),
  )
}
