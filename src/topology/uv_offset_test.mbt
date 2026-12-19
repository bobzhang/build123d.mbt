// build123d's tests/test_direct_api/test_uv_offset.py: Face.offset_2d of a
// face grown or shrunk within its own surface (uv_offset.mbt). The plane
// tests are those of two_d_test.mbt, a planar face keeping its own path.

///|
/// The area the planar offset gives, the reference for a surface that
/// unrolls without distortion (test_uv_offset.flat_area).
fn uo_flat_area(
  planar : @topology.Face,
  amount : Double,
  kind~ : @enums.Kind = Arc,
) -> Double raise {
  let mut total = 0.0
  for face in planar.offset_2d(amount, kind~) {
    total += face.area()
  }
  total
}

///|
/// The one face of an offset.
fn uo_one(faces : @topology.ShapeList[@topology.Face]) -> @topology.Face raise {
  assert_eq(faces.length(), 1)
  faces[0]
}

///|
/// Two discs joined by a bar too thin to survive a shrink of 0.4.
fn uo_dumbbell() -> @topology.Face raise {
  uv_circle(1.5, x=-3).fuse([uv_rect(6, 0.6), uv_circle(1.5, x=3)]).faces()[0]
}

///|
fn uo_holed() -> @topology.Face raise {
  uv_cut(uv_rect(8, 5), [uv_circle(1)])
}

///|
fn uo_cylinder_places(
  surface : @topology.Face,
) -> Array[@geometry.Location] raise {
  [
    surface.location_at_uv(0.25, 0.5),
    surface.location_at_uv(0.0, 0.5, x_dir=v(0, 1, 0)),
  ]
}

///|
fn uo_wrap(
  surface : @topology.Face,
  planar : @topology.Face,
  location : @geometry.Location,
) -> @topology.Face raise {
  guard surface.wrap(planar, location) is Face(face) else {
    fail("the wrapped shape is not a face")
  }
  face
}

///|
/// Valid, on the cylinder of radius 5 about Z, and facing as it does.
fn uo_on_the_cylinder(
  surface : @topology.Face,
  face : @topology.Face,
) -> Unit raise {
  assert_true(face.is_valid())
  let middle = face.position_at(0.5, 0.5)
  assert_true(near(@math.hypot(middle.x, middle.y), 5.0, tol=1.0e-6))
  for vertex in face.vertices() {
    let p = vertex.to_vector()
    assert_true(near(@math.hypot(p.x, p.y), 5.0, tol=1.0e-6))
  }
  let normal = face.normal_at(surface_point=middle)
  assert_true(
    (normal - surface.normal_at(surface_point=middle)).length() < 1.0e-6,
  )
}

///|
/// Valid, on the surface, and facing as the surface does.
fn uo_on(
  surface : @topology.Face,
  face : @topology.Face,
  tol~ : Double = 1.0e-5,
) -> Unit raise {
  assert_true(face.is_valid())
  let middle = face.position_at(0.5, 0.5)
  assert_true(surface.distance_to_point(middle) < 1.0e-6)
  let normal = face.normal_at(surface_point=middle)
  assert_true((normal - surface.normal_at(surface_point=middle)).length() < tol)
}

///|
test "offset_2d cylinder: a patch offsets as its flat pattern" {
  let surface = uw_side(uw_cylinder())
  let patterns = [
    uv_rect(6, 3),
    uo_holed(),
    uv_rect(6, 1).fuse([uv_rect(1, 6)]).faces()[0],
  ]
  for location in uo_cylinder_places(surface) {
    for pattern in patterns {
      let patch = uo_wrap(surface, pattern, location)
      for amount in [0.4, -0.3] {
        for kind in [@enums.Kind::Arc, Intersection] {
          let result = uo_one(patch.offset_2d(amount, kind~))
          uo_on_the_cylinder(surface, result)
          assert_eq(uw_seams(result), 0)
          assert_true(
            near(
              result.area(),
              uo_flat_area(pattern, amount, kind~),
              tol=1.0e-5,
            ),
          )
        }
      }
    }
  }
}

///|
test "offset_2d cylinder: parts and closes holes" {
  let surface = uw_side(uw_cylinder())
  for location in uo_cylinder_places(surface) {
    let parts = uo_wrap(surface, uo_dumbbell(), location).offset_2d(-0.4)
    assert_eq(parts.length(), 2)
    for part in parts {
      uo_on_the_cylinder(surface, part)
    }
    let holed = uo_wrap(surface, uo_holed(), location)
    let closed = uo_one(holed.offset_2d(1.2))
    assert_eq(closed.inner_wires().length(), 0)
    assert_true(failure(() => holed.offset_2d(-3)).contains("nothing is left"))
  }
}

///|
test "offset_2d cylinder: all the way round stays so" {
  let surface = uw_side(uw_cylinder())
  let turn = 10.0 * pi
  for amount in [-1.0, 1.0] {
    let result = uo_one(surface.offset_2d(amount))
    assert_true(result.is_valid())
    assert_eq(uw_seams(result), 1)
    assert_true(near(result.area(), turn * (10.0 + 2.0 * amount), tol=1.0e-5))
  }
  // a band written round the cylinder, its sides on the seam or away from
  // it, with a hole in the middle and one where its sides meet
  let notched = uv_cut(uv_rect(turn, 4), [
    uv_circle(1, x=turn / 2.0),
    uv_circle(1, x=-turn / 2.0),
    uv_circle(0.8),
  ])
  for where_ in [0.5, 0.2] {
    let frame = surface.uv_frame(
      surface.location_at_uv(where_, 0.5, x_dir=v(1, 0, 0)),
    )
    let band = uo_one(frame.write_face(notched))
    for amount in [-0.3, 0.3] {
      let result = uo_one(band.offset_2d(amount))
      uo_on_the_cylinder(surface, result)
      assert_true(uw_seams(result) >= 1)
      let one = 1.0 - amount
      let other = 0.8 - amount
      assert_true(
        near(
          result.area(),
          turn * (4.0 + 2.0 * amount) - pi * (one * one + other * other),
          tol=1.0e-5,
        ),
      )
    }
  }
}

///|
test "offset_2d cylinder: grown until it meets itself" {
  let surface = uw_side(uw_cylinder())
  let turn = 10.0 * pi
  let band = uo_wrap(
    surface,
    uv_rect(turn - 2.0, 3),
    uo_cylinder_places(surface)[0],
  )
  let still_open = uo_one(band.offset_2d(0.9, kind=Intersection))
  assert_eq(uw_seams(still_open), 0)
  assert_true(near(still_open.area(), (turn - 0.2) * 4.8, tol=1.0e-5))
  let closed = uo_one(band.offset_2d(1.5, kind=Intersection))
  uo_on_the_cylinder(surface, closed)
  assert_eq(uw_seams(closed), 1)
  assert_true(near(closed.area(), turn * 6.0, tol=1.0e-5))
  // rounded corners leave a notch in each rim where the ends meet
  let notched = uo_one(band.offset_2d(1.5))
  assert_eq(uw_seams(notched), 1)
  assert_true(notched.area() < turn * 6.0)
  assert_true(notched.area() > turn * 6.0 - 1.0)
}

///|
test "offset_2d cylinder: walls and moved cylinders" {
  let tube = uw_cylinder()
    .cut([
      @topology.Solid::make_cylinder(
        3.0,
        10.0,
        plane=@geometry.Plane::new(origin=v(0, 0, -5)),
      ),
    ])
    .rotate(@geometry.Axis::x(), 20.0)
    .rotate(@geometry.Axis::y(), 30.0)
    .rotate(@geometry.Axis::z(), 40.0)
    .translate(v(3, -2, 4))
  let walls = tube.faces().filter_by_geom_type(Cylinder)
  assert_eq(walls.length(), 2)
  for wall in walls {
    let patch = uo_wrap(wall, uv_rect(6, 3), wall.location_at_uv(0.3, 0.5))
    let grown = uo_one(patch.offset_2d(0.5))
    assert_true(grown.is_valid())
    assert_true(near(grown.area(), 18.0 + 9.0 + pi * 0.25, tol=1.0e-5))
    let middle = grown.position_at(0.5, 0.5)
    assert_true(wall.distance_to_point(middle) < 1.0e-6)
    assert_true(
      (grown.normal_at(surface_point=middle) -
      wall.normal_at(surface_point=middle)).length() <
      1.0e-6,
    )
  }
}

///|
test "offset_2d cylinder: the result cuts into the cylinder" {
  let solid = uw_cylinder()
  let surface = uw_side(solid)
  let holed = uo_wrap(surface, uo_holed(), uo_cylinder_places(surface)[1])
  let grown = uo_one(holed.offset_2d(0.4))
  let rim = uo_one(surface.offset_2d(-1.0))
  for face in [grown, rim] {
    let sunk = solid.cut([@topology.Solid::thicken(face, -0.5)])
    assert_true(sunk.is_valid())
    assert_true(
      near(
        sunk.volume(),
        solid.volume() - face.area() * (25.0 - 4.5 * 4.5) / 10.0,
        tol=0.01,
      ),
    )
  }
}

///|
test "offset_2d cylinder: a corner the kernel cannot mitre" {
  let surface = uw_side(uw_cylinder())
  let helix = uw_polygon([(0.0, 0.0), (3.0, 0.0), (43.0, 4.0), (40.0, 4.0)])
  let piece = surface.wrap(helix, uo_cylinder_places(surface)[0]).faces()[0]
  let rounded = uo_one(piece.offset_2d(0.2))
  assert_true(rounded.is_valid())
  assert_true(
    failure(() => piece.offset_2d(0.2, kind=Intersection)).contains(
      "2D offset failed",
    ),
  )
}

///|
/// build123d's Cone(base, top, height): centred on the origin.
fn uo_cone(
  base : Double,
  top : Double,
  height : Double,
) -> @topology.Solid raise {
  @topology.Solid::make_cone(
    base,
    top,
    height,
    plane=@geometry.Plane::new(origin=v(0, 0, -height / 2.0)),
  )
}

///|
fn uo_cone_side(solid : @topology.Solid) -> @topology.Face raise {
  solid.faces().filter_by_geom_type(Cone)[0]
}

///|
/// The side of a frustum with both rims moved along its slant.
fn uo_frustum_area(
  wide : Double,
  narrow : Double,
  height : Double,
  amount : Double,
) -> Double {
  let slant = @math.hypot(height, wide - narrow)
  pi * (wide + narrow) * (slant + 2.0 * amount)
}

///|
fn uo_moved(solid : @topology.Shape) -> @topology.Shape raise {
  solid
  .rotate(@geometry.Axis::x(), 20.0)
  .rotate(@geometry.Axis::y(), 30.0)
  .rotate(@geometry.Axis::z(), 40.0)
  .translate(v(3, -2, 4))
}

///|
test "offset_2d cone: a patch offsets as its flat pattern" {
  let surface = uw_cone_side(uw_cone())
  let patterns = [uv_rect(3, 1.5), uv_cut(uv_rect(4, 2.5), [uv_circle(0.5)])]
  for location in uo_cylinder_places(surface) {
    for pattern in patterns {
      let patch = uo_wrap(surface, pattern, location)
      for amount in [0.2, -0.2] {
        for kind in [@enums.Kind::Arc, Intersection] {
          let result = uo_one(patch.offset_2d(amount, kind~))
          uo_on(surface, result)
          assert_eq(uw_seams(result), 0)
          assert_true(
            near(
              result.area(),
              uo_flat_area(pattern, amount, kind~),
              tol=1.0e-3,
            ),
          )
        }
      }
    }
  }
}

///|
test "offset_2d cone: a curved outline unrolls into splines" {
  let surface = uw_cone_side(uw_cone())
  let ellipse = (a : Double, b : Double) => {
    @topology.Face::new(@topology.Wire::make_ellipse(a, b))
  }
  let pattern = uv_cut(
    uv_rect(3, 2).fuse([ellipse(1.2, 1).translate(v(1.5, 0, 0))]).faces()[0],
    [ellipse(0.6, 0.3)],
  )
  for location in uo_cylinder_places(surface) {
    let patch = uo_wrap(surface, pattern, location)
    for amount in [0.2, -0.2] {
      let result = uo_one(patch.offset_2d(amount))
      uo_on(surface, result)
      assert_eq(result.inner_wires().length(), 1)
      assert_true(
        near(result.area(), uo_flat_area(pattern, amount), tol=5.0e-3),
      )
    }
  }
}

///|
test "offset_2d cone: parts" {
  let surface = uw_cone_side(uw_cone())
  let bar = uv_circle(0.75, x=-1.5)
    .fuse([uv_rect(3, 0.3), uv_circle(0.75, x=1.5)])
    .faces()[0]
  for location in uo_cylinder_places(surface) {
    let parts = uo_wrap(surface, bar, location).offset_2d(-0.2)
    assert_eq(parts.length(), 2)
    for part in parts {
      uo_on(surface, part)
    }
  }
}

///|
test "offset_2d cone: all the way round stays so" {
  let cones = [
    (5.0, 2.0, 10.0),
    (2.0, 5.0, 10.0),
    (8.0, 2.0, 6.0),
    (12.0, 1.6, 6.0),
    (2.0, 1.5, 10.0),
  ]
  for sizes in cones {
    let (a, b, h) = sizes
    let surface = uo_cone_side(uo_cone(a, b, h))
    for amount in [-0.4, 0.4] {
      let result = uo_one(surface.offset_2d(amount))
      assert_true(result.is_valid())
      assert_eq(uw_seams(result), 1)
      assert_true(
        near(result.area(), uo_frustum_area(a, b, h, amount), tol=1.0e-4),
      )
    }
  }
}

///|
test "offset_2d cone: a large cone" {
  let surface = uo_cone_side(uo_cone(500, 200, 1000))
  let result = uo_one(surface.offset_2d(-5.0, kind=Intersection))
  assert_true(result.is_valid())
  assert_eq(uw_seams(result), 1)
  let expected = uo_frustum_area(500, 200, 1000, -5)
  assert_true(near(result.area() / expected, 1.0, tol=1.0e-7))
}

///|
test "offset_2d cone: grown until it meets itself" {
  // all but ten degrees of the cone's side
  let partial = @topology.Face::revolve(
    @topology.Edge::make_line(v(5, 0, 0), v(2, 0, 10)),
    350.0,
    @geometry.Axis::z(),
  )
  let shrunk = uo_one(partial.offset_2d(-0.3))
  assert_eq(uw_seams(shrunk), 0)
  let slotted = uo_one(partial.offset_2d(0.2)) // the gap is 0.35 at the narrow rim
  assert_true(slotted.is_valid())
  assert_eq(uw_seams(slotted), 1)
  assert_true(slotted.area() < uo_frustum_area(5, 2, 10, 0.2))
  let closed = uo_one(partial.offset_2d(1.6, kind=Intersection)) // and 0.87 at the wide
  assert_true(closed.is_valid())
  assert_eq(uw_seams(closed), 1)
  assert_true(near(closed.area(), uo_frustum_area(5, 2, 10, 1.6), tol=1.0e-4))
}

///|
test "offset_2d cone: walls and moved cones" {
  let box = @topology.Solid::make_box(
    20,
    20,
    6,
    plane=@geometry.Plane::new(origin=v(-10, -10, -3)),
  )
  let block = uo_moved(box.cut([uo_cone(2, 6, 6)]))
  let wall = block.faces().filter_by_geom_type(Cone)[0]
  let rim = uo_one(wall.offset_2d(-0.3))
  uo_on(wall, rim)
  assert_true(near(rim.area(), uo_frustum_area(2, 6, 6, -0.3), tol=1.0e-4))
  let patch = uo_wrap(wall, uv_rect(3, 1.5), wall.location_at_uv(0.3, 0.5))
  let grown = uo_one(patch.offset_2d(0.3))
  uo_on(wall, grown)
  assert_true(near(grown.area(), 4.5 + 9.0 * 0.3 + pi * 0.09, tol=1.0e-3))
}

///|
test "offset_2d cone: the result cuts into the cone" {
  let solid = uw_cone()
  let rim = uo_one(uw_cone_side(solid).offset_2d(-0.4))
  let sunk = solid.cut([@topology.Solid::thicken(rim, -0.2)])
  assert_true(sunk.is_valid())
  // a layer 0.2 deep under a cone is a little less than area by depth
  let removed = solid.volume() - sunk.volume()
  assert_true(removed < rim.area() * 0.2)
  assert_true(removed > rim.area() * 0.2 * 0.95)
}

///|
test "offset_2d cone: the apex is out of reach" {
  assert_true(
    failure(() => uo_cone_side(uo_cone(5, 0, 10)).offset_2d(-0.5)).contains(
      "reaches the apex of its cone",
    ),
  )
  let patch_cone = uo_cone_side(uo_cone(5, 0.3, 10))
  let patch = uo_wrap(
    patch_cone,
    uv_rect(1, 1),
    patch_cone.location_at_uv(0.25, 0.9),
  )
  let grown = uo_one(patch.offset_2d(0.3))
  assert_true(near(grown.area(), 1.0 + 4.0 * 0.3 + pi * 0.09, tol=1.0e-3))
  assert_true(
    failure(() => patch.offset_2d(3.0)).contains("reaches the apex of the cone"),
  )
}

///|
test "offset_2d cone: no room to lay the cone out" {
  for
    item in [((5.0, 0.3, 10.0), [0.5, -0.5]), ((10.0, 1.0, 1.6), [0.3, -0.05])] {
    let ((a, b, h), amounts) = item
    let surface = uo_cone_side(uo_cone(a, b, h))
    for amount in amounts {
      let result = uo_one(surface.offset_2d(amount))
      assert_true(result.is_valid())
      assert_eq(uw_seams(result), 1)
      assert_true(
        near(result.area(), uo_frustum_area(a, b, h, amount), tol=1.0e-4),
      )
      let message = failure(() => surface.offset_2d(amount, kind=Intersection))
      assert_true(message.contains("apex") || message.contains("nearly flat"))
    }
  }
  // past the apex is refused either way
  assert_true(
    failure(() => uo_cone_side(uo_cone(5, 0.3, 10)).offset_2d(1.2)).contains(
      "reaches the apex of the cone",
    ),
  )
  // a little way off flat there is room, and a patch needs none
  let nearly_flat = uo_cone_side(uo_cone(10, 1, 1.6))
  let mitred = uo_one(nearly_flat.offset_2d(-0.01, kind=Intersection))
  assert_true(
    near(mitred.area(), uo_frustum_area(10, 1, 1.6, -0.01), tol=1.0e-4),
  )
  let patch = uo_wrap(
    nearly_flat,
    uv_rect(3, 1.5),
    nearly_flat.location_at_uv(0.25, 0.5),
  )
  let grown = uo_one(patch.offset_2d(0.3, kind=Intersection))
  assert_true(near(grown.area(), 3.6 * 2.1, tol=1.0e-3))
}

///|
fn uo_ball() -> @topology.Face raise {
  @topology.Solid::make_sphere(5.0).faces()[0]
}

///|
/// A spline surface 12 square, with gentle hills (test_uv_offset.wavy).
fn uo_wavy() -> @topology.Face raise {
  let points = Array::makei(7, i => {
    let x = (-6 + 2 * i).to_double()
    Array::makei(7, j => {
      let y = (-6 + 2 * j).to_double()
      v(x, y, 0.6 * @math.sin(x / 2.0) * @math.cos(y / 2.0))
    })
  })
  @topology.Face::make_surface_from_array_of_points(points)
}

///|
/// A surface of revolution with a waist (test_uv_offset.vase).
fn uo_vase() -> @topology.Face raise {
  let profile = @topology.Edge::make_spline([
    v(4, 0, 0),
    v(6, 0, 3),
    v(3, 0, 7),
    v(5, 0, 10),
  ])
  @topology.Face::revolve(profile, 360.0, @geometry.Axis::z())
}

///|
/// The area of a radius 5 sphere within `reach` of a point of it.
fn uo_cap(reach : Double) -> Double {
  2.0 * pi * 25.0 * (1.0 - @math.cos(reach / 5.0))
}

///|
/// The area of a radius 5 sphere between a latitude and its opposite.
fn uo_zone(latitude : Double) -> Double {
  4.0 * pi * 25.0 * @math.sin(latitude)
}

///|
/// Every point of the result's outline is the amount from the original's,
/// within a part in a hundred.
fn uo_moved_by(
  result : @topology.Face,
  original : @topology.Face,
  amount : Double,
) -> Unit raise {
  let outline = original.outer_wire()
  let mut low = 1.0e308
  let mut high = -1.0e308
  for edge in result.outer_wire().edges() {
    for i in 0..<8 {
      let d = outline.distance_to_point(edge.position_at(i.to_double() / 8.0))
      low = low.min(d)
      high = high.max(d)
    }
  }
  let distance = amount.abs()
  assert_true(near(low, distance, tol=0.01 * distance))
  assert_true(near(high, distance, tol=0.01 * distance))
}

///|
test "offset_2d geodesic: a disc on a sphere stays a disc" {
  let ball = uo_ball()
  let places = [
    ball.location_at_uv(0.25, 0.5),
    ball.location_at_uv(0.0, 0.5, x_dir=v(0, 1, 0)),
    ball.location_at_uv(0.3, 0.8),
  ]
  let mut disc = ball
  for location in places {
    disc = uo_wrap(ball, uv_circle(2), location)
    for amount in [0.5, -0.5] {
      let result = uo_one(disc.offset_2d(amount))
      uo_on(ball, result, tol=1.0e-4)
      assert_true(near(result.area() / uo_cap(2.0 + amount), 1.0, tol=1.0e-4))
    }
  }
  assert_true(failure(() => disc.offset_2d(-2.5)).contains("nothing is left"))
}

///|
test "offset_2d geodesic: a band round a sphere" {
  let ball = uo_ball()
  let band = uo_one(
    @topology.UVFrame::new(
      ball,
      @topology.UVMap::Mapping((x, y) => (x / 5.0 + 1.0, y / 5.0)),
    ).write_face(uw_band(10.0 * pi, 3)),
  )
  assert_true(near(band.area(), uo_zone(0.3), tol=1.0e-5))
  for amount in [0.5, -0.5] {
    let result = uo_one(band.offset_2d(amount))
    assert_true(result.is_valid())
    assert_eq(uw_seams(result), 1)
    assert_true(near(result.area(), uo_zone(0.3 + amount / 5.0), tol=1.0e-4))
  }
  assert_true(failure(() => band.offset_2d(-1.6)).contains("nothing is left"))
  // the poles are 7.1 from its rims
  assert_true(failure(() => band.offset_2d(8.0)).contains("pole"))
}

///|
test "offset_2d geodesic: a patch on each kind of surface" {
  let ball = uo_ball()
  let torus = @topology.Solid::make_torus(10.0, 3.0).faces()[0]
  let wavy = uo_wavy()
  let vase = uo_vase()
  let surfaces = [
    (ball, ball.location_at_uv(0.25, 0.5)),
    (torus, torus.location_at_uv(0.3, 0.0, x_dir=v(0, 0, 1))),
    (wavy, wavy.location_at_uv(0.3, 0.5)),
    (vase, vase.location_at_uv(0.3, 0.5)),
  ]
  for item in surfaces {
    let (surface, location) = item
    let patch = uo_wrap(surface, uv_rect(4, 3), location)
    for amount in [0.4, -0.4] {
      let result = uo_one(patch.offset_2d(amount))
      uo_on(surface, result, tol=1.0e-4)
      uo_moved_by(result, patch, amount)
    }
  }
}

///|
test "offset_2d geodesic: holes, parts and tight corners" {
  let ball = uo_ball()
  let location = ball.location_at_uv(0.25, 0.5)
  let holed = uo_wrap(ball, uv_cut(uv_rect(5, 4), [uv_circle(1)]), location)
  let closed = uo_one(holed.offset_2d(1.2)) // past the middle of the hole
  uo_on(ball, closed, tol=1.0e-4)
  assert_eq(closed.inner_wires().length(), 0)
  let open_still = uo_one(holed.offset_2d(0.3))
  assert_eq(open_still.inner_wires().length(), 1)
  // shrunk by more than the radius of its corners, whose offsets turn back
  // on themselves: RectangleRounded(5, 3, 0.4)
  let rect = uv_rect(5, 3)
  let rounded = uo_wrap(
    ball,
    rect.fillet_2d(0.4, rect.vertices().to_array()),
    location,
  )
  let shrunk = uo_one(rounded.offset_2d(-0.6))
  uo_on(ball, shrunk, tol=1.0e-4)
  uo_moved_by(shrunk, rounded, -0.6)
  let bar = uv_circle(0.75, x=-1.5)
    .fuse([uv_rect(3, 0.3), uv_circle(0.75, x=1.5)])
    .faces()[0]
  let parts = uo_wrap(ball, bar, location).offset_2d(-0.2)
  assert_eq(parts.length(), 2)
  for part in parts {
    uo_on(ball, part, tol=1.0e-4)
  }
}

///|
test "offset_2d geodesic: a surface without a boundary is left alone" {
  for whole in [uo_ball(), @topology.Solid::make_torus(10.0, 3.0).faces()[0]] {
    let result = uo_one(whole.offset_2d(1.0))
    assert_true(result.is_same(whole))
  }
}

///|
test "offset_2d geodesic: only rounded corners" {
  let ball = uo_ball()
  let patch = uo_wrap(ball, uv_rect(4, 3), ball.location_at_uv(0.25, 0.5))
  for kind in [@enums.Kind::Intersection, Tangent] {
    assert_true(failure(() => patch.offset_2d(0.5, kind~)).contains("Kind.ARC"))
  }
}

///|
test "offset_2d geodesic: the poles are out of reach" {
  let ball = uo_ball()
  let hemisphere = @topology.Solid::make_sphere(5.0).split(
      ByPlane(@geometry.Plane::xy()),
    )[0]
    .faces()
    .filter_by_geom_type(Sphere)[0]
  assert_true(
    failure(() => hemisphere.offset_2d(-1.0)).contains(
      "reaches a pole of its surface",
    ),
  )
  let near_pole = uo_wrap(ball, uv_circle(1.5), ball.location_at_uv(0.3, 0.85))
  let short = uo_one(near_pole.offset_2d(0.5)) // the pole is 2.4 from its middle
  assert_true(near(short.area() / uo_cap(2.0), 1.0, tol=1.0e-4))
  assert_true(failure(() => near_pole.offset_2d(2.0)).contains("pole"))
}

///|
test "offset_2d geodesic: the end of a spline surface" {
  let surface = uo_wavy()
  let whole = uo_one(surface.offset_2d(1.0))
  assert_true(whole.is_valid())
  assert_true(near(whole.area(), surface.area(), tol=1.0e-4))
  let inset = uo_one(surface.offset_2d(-1.0))
  uo_moved_by(inset, surface, -1.0)
  let by_the_edge = uo_wrap(
    surface,
    uv_rect(4, 3),
    surface.location_at_uv(0.85, 0.5),
  )
  let clipped = uo_one(by_the_edge.offset_2d(1.0))
  assert_true(clipped.is_valid())
  assert_true(clipped.bounding_box().max.x < 6.0 + 1.0e-6)
  assert_true(clipped.area() > by_the_edge.area())
}

///|
test "offset_2d geodesic: bands round a torus" {
  let ring = @topology.Solid::make_torus(10.0, 3.0).faces()[0]
  let long_way = uw_band(26.0 * pi, 3)
  let short_way = uv_rect(4, 6.0 * pi).translate(v(0, 3.0 * pi, 0))
  let bands : Array[(@topology.PointMap, @topology.Face)] = [
    ((x, y) => (x / 13.0 + 0.7, y / 3.0 + 2.0), long_way),
    ((x, y) => (x / 13.0 + 2.0, y / 3.0 + 0.7), short_way),
  ]
  for item in bands {
    let (mapping, planar) = item
    let band = uo_one(
      @topology.UVFrame::new(ring, Mapping(mapping)).write_face(planar),
    )
    for amount in [0.5, -0.5] {
      let result = uo_one(band.offset_2d(amount))
      assert_true(result.is_valid())
      assert_eq(uw_seams(result), 1)
      assert_true(result.area() * amount > band.area() * amount)
    }
  }
}

///|
test "offset_2d geodesic: walls and moved spheres" {
  let hollow = uo_moved(
    @topology.Solid::make_sphere(6.0).cut([@topology.Solid::make_sphere(5.0)]),
  )
  let walls = hollow.faces()
  assert_eq(walls.length(), 2)
  for wall in walls {
    let patch = uo_wrap(wall, uv_rect(4, 3), wall.location_at_uv(0.3, 0.5))
    let grown = uo_one(patch.offset_2d(0.4))
    uo_on(wall, grown, tol=1.0e-4)
    uo_moved_by(grown, patch, 0.4)
  }
}

///|
test "offset_2d geodesic: the result cuts into the sphere" {
  let solid = @topology.Solid::make_sphere(5.0)
  let ball = solid.faces()[0]
  let disc = uo_wrap(ball, uv_circle(2), ball.location_at_uv(0.25, 0.5))
  let grown = uo_one(disc.offset_2d(0.5))
  let sunk = solid.cut([@topology.Solid::thicken(grown, -0.5)])
  assert_true(sunk.is_valid())
  // a layer 0.5 deep under a sphere narrows towards the centre
  let removed = solid.volume() - sunk.volume()
  assert_true(removed < grown.area() * 0.5)
  assert_true(removed > grown.area() * 0.5 * 0.85)
}

///|
fn uo_letter() -> @topology.Face raise {
  let faces = @topology.Compound::make_text("B", 4.0).faces().to_array()
  faces.sort_by((a, b) => b.area().compare(a.area()))
  faces[0]
}

///|
/// The wall of a hole drilled across Cylinder(6, 20).
fn uo_drilled_wall() -> @topology.Face raise {
  let drilled = @topology.Solid::make_cylinder(
    6.0,
    20.0,
    plane=@geometry.Plane::new(origin=v(0, 0, -10)),
  ).cut([
    @topology.Solid::make_cylinder(
      2.0,
      20.0,
      plane=@geometry.Plane::new(origin=v(-10, 0, 0), z_dir=v(1, 0, 0)),
    ),
  ])
  let walls = drilled.faces().filter_by_geom_type(Cylinder).to_array()
  walls.sort_by((a, b) => a.area().compare(b.area()))
  walls[0]
}

///|
test "offset_2d faces of solids: a letter keeps its counters" {
  let letter = uo_letter()
  let barrel = @topology.Solid::make_cylinder(6.0, 12.0)
    .faces()
    .filter_by_geom_type(Cylinder)[0]
  for face in [letter, uo_wrap(barrel, letter, barrel.location_at_uv(0.3, 0.5))] {
    for amount in [0.05, 0.3, -0.05] {
      let result = uo_one(face.offset_2d(amount))
      assert_true(result.is_valid())
      assert_eq(result.inner_wires().length(), 2)
      assert_true(near(result.area(), uo_flat_area(letter, amount), tol=2.0e-3))
    }
  }
}

///|
test "offset_2d faces of solids: the wall of a drilled hole" {
  let wall = uo_drilled_wall()
  let inset = uo_one(wall.offset_2d(-1.0))
  assert_true(inset.is_valid())
  assert_eq(uw_seams(inset), 1)
  assert_true(inset.area() < wall.area() - 2.0 * 4.0 * pi * 0.9)
}

///|
test "offset_2d faces of solids: a rim along the seam is still a rim" {
  let half = @topology.Solid::make_torus(12.0, 4.0)
    .common([
      @topology.Solid::make_box(
        60,
        40,
        40,
        plane=@geometry.Plane::new(origin=v(-30, 0, -20)),
      ),
    ])
    .faces()[0]
  let inset = uo_one(half.offset_2d(-0.3))
  assert_true(inset.is_valid())
  // a strip 0.3 wide along each rim, a circle of radius 4
  assert_true(
    near(inset.area(), half.area() - 2.0 * 0.3 * 8.0 * pi, tol=1.0e-2),
  )
}

///|
test "offset_2d faces of solids: a fillet grown across the other seam" {
  let cylinder = @topology.Solid::make_cylinder(
    8.0,
    12.0,
    plane=@geometry.Plane::new(origin=v(0, 0, -6)),
  )
  let rounded = cylinder.fillet(2.0, cylinder.edges().to_array())
  let quarter = rounded.faces().filter_by_geom_type(Torus)[0]
  let inset = uo_one(quarter.offset_2d(-0.3))
  assert_true(inset.is_valid())
  assert_eq(uw_seams(inset), 1)
  let grown = quarter.offset_2d(0.3)
  assert_eq(grown.length(), 2)
  let mut total = 0.0
  for face in grown {
    assert_true(face.is_valid())
    total += face.area()
  }
  assert_true(total > quarter.area())
}

///|
test "offset_2d faces of solids: a kernel offset that comes back in pieces" {
  let cone = uo_cone_side(uo_cone(7, 4, 12))
  let on_the_cone = uo_wrap(cone, uo_letter(), cone.location_at_uv(0.3, 0.5))
  // the kernel's offset breaks up; which step reports it varies by platform
  // (macOS: the offset itself, Linux: making a face of the broken wire)
  let message = failure(() => on_the_cone.offset_2d(-1.0, kind=Intersection))
  if !(message.contains("2D offset failed") ||
    message.contains("nothing is left") ||
    message.contains("closed wires")) {
    fail("unexpected outcome: \{message}")
  }
}
