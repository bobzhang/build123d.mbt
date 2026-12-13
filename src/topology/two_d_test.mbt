// Faces and shells: build123d's tests/test_direct_api/test_face.py and
// test_shells.py, with build123d's sketch and part objects replaced by the
// equivalent direct calls (Cylinder(r, h) is Solid::make_cylinder, which
// starts at z = 0 rather than being centred).

///|
fn cylinder_wall(radius : Double, height : Double) -> @topology.Face raise {
  @topology.Solid::make_cylinder(radius, height)
  .faces()
  .filter_by_geom_type(Cylinder)
  .first()
}

///|
fn ring_face() -> @topology.Face raise {
  holed(10.0, 4.0)
}

///|
/// build123d's `Face.make_rect(outer, outer) - Face.make_rect(inner, inner)`.
fn holed(outer : Double, inner : Double) -> @topology.Face raise {
  @topology.Face::make_rect(outer, outer)
  .cut([@topology.Face::make_rect(inner, inner)])
  .face()
}

///|
test "normal_at" {
  let face = @topology.Face::make_rect(1.0, 1.0)
  assert_true(vec_near(face.normal_at_uv(0.0, 0.0), 0, 0, 1))
  assert_true(vec_near(face.normal_at(), 0, 0, 1))
  assert_true(
    vec_near(face.normal_at(surface_point=face.position_at(0.0, 0.0)), 0, 0, 1),
  )
  let wall = cylinder_wall(1.0, 1.0)
  assert_true(vec_near(wall.normal_at_uv(0.0, 1.0), 1, 0, 0))
  // Face(Plane.XY)
  let plane_face = @topology.Face::from_plane(@geometry.Plane::xy())
  assert_true(vec_near(plane_face.normal_at(), 0, 0, 1))
}

///|
test "location_at" {
  let face = @topology.Face::make_rect(1.0, 1.0)
  let loc = face.location_at_uv(0.0, 0.0)
  assert_true(vec_near(loc.position(), -0.5, -0.5, 0))
  assert_true(vec_near(loc.z_axis().direction, 0, 0, 1))
  let loc2 = face.location_at(surface_point=face.position_at(0.0, 0.0))
  assert_true(vec_near(loc2.position(), -0.5, -0.5, 0))
  assert_true(vec_near(loc2.z_axis().direction, 0, 0, 1))
  let wall = cylinder_wall(1.0, 1.0)
  assert_true(
    vec_near(wall.location_at_uv(0.0, 1.0).z_axis().direction, 1, 0, 0),
  )
  let centre = wall.location_at()
  assert_true(vec_near(centre.position(), -1, 0, 0.5))
  assert_true(vec_near(centre.z_axis().direction, -1, 0, 0))
  // a reversed face's z follows its orientation
  let rect = @topology.Face::make_rect(34.0, 10.0)
  assert_true(vec_near(rect.location_at().z_axis().direction, 0, 0, 1))
  assert_true(vec_near((-rect).location_at().z_axis().direction, 0, 0, -1))
  // a box's bottom and front faces
  let box = @topology.Solid::make_box(1.0, 2.0, 3.0)
  let bottom = box.faces().sort_by(@geometry.Axis::z())[0]
  let loc = bottom.location_at_uv(0.5, 0.5)
  assert_true(vec_near(loc.position(), 0.5, 1, 0))
  // build123d (on OCCT 8) reads (-180, 0, -180): its box's bottom surface
  // runs its u the other way; z is the outward normal either way
  assert_true(vec_near(loc.orientation().round(5), 180, 0, 0))
  assert_true(vec_near(loc.z_axis().direction, 0, 0, -1))
  let front = box.faces().sort_by(@geometry.Axis::x())[0]
  let loc = front.location_at_uv(0.5, 0.5, x_dir=v(0, 0, 1))
  assert_true(vec_near(loc.position(), 0, 1, 1.5))
  assert_true(vec_near(loc.orientation().round(5), 0, -90, 0))
}

///|
test "center_location, position_at, is_coplanar" {
  let square = @topology.Face::make_rect(1.0, 1.0, plane=@geometry.Plane::xz())
  let cl = square.center_location()
  assert_true(vec_near(cl.position(), 0, 0, 0))
  assert_true(vec_near(cl.z_axis().direction, 0, -1, 0))
  let square2 = @topology.Face::make_rect(
    2.0,
    2.0,
    plane=@geometry.Plane::xz().offset(1.0),
  )
  assert_true(vec_near(square2.position_at(0.25, 0.75), -0.5, -1.0, 0.5))
  assert_true(square.is_coplanar(@geometry.Plane::xz()))
  assert_true((-square).is_coplanar(@geometry.Plane::xz()))
  assert_false(square.is_coplanar(@geometry.Plane::xy()))
  let sphere = @topology.Solid::make_sphere(1.0).faces()[0]
  assert_false(sphere.is_coplanar(@geometry.Plane::xy()))
}

///|
test "is_planar" {
  assert_true(@topology.Face::make_rect(1.0, 1.0).is_planar() is Some(_))
  assert_true(cylinder_wall(1.0, 1.0).is_planar() is None)
  match
    @topology.Face::make_rect(1.0, 1.0, plane=@geometry.Plane::xz()).is_planar() {
    Some(p) => assert_true(vec_near(p.z_dir, 0, -1, 0))
    None => fail("planar")
  }
  // a loft between rectangles: its faces are BSPLINE yet planar
  let mount = @topology.Solid::loft([
    @topology.Wire::make_polygon([
      v(0, -10, 0),
      v(21, -10, 0),
      v(21, 10, 0),
      v(0, 10, 0),
    ]),
    @topology.Wire::make_polygon([
      v(1, -10, 4),
      v(17, -10, 4),
      v(17, 10, 4),
      v(1, 10, 4),
    ]),
  ])
  assert_true(
    mount.faces().to_array().iter().all(f => f.is_planar() is Some(_)),
  )
}

///|
test "is_inside" {
  let square = @topology.Face::make_rect(10.0, 10.0)
  assert_true(square.is_inside(v(1, 1, 0)))
  assert_false(square.is_inside(v(20, 1, 0)))
  let ring = ring_face()
  assert_true(ring.is_inside_uv(0.1, 0.5))
  assert_false(ring.is_inside_uv(0.5, 0.5))
  assert_true(ring.is_inside_uv(0.3, 0.5)) // on the hole's edge
  assert_true(ring.is_inside_uv(0.1, 0.5, tolerance=1.0e-3))
  assert_false(ring.is_inside(ring.center()))
}

///|
test "param_at_point and derivative_at" {
  let wall = cylinder_wall(5.0, 10.0)
  let torus = @topology.Solid::make_torus(10.0, 2.0).faces()[0]
  let patch = @topology.Face::make_rect(4.0, 2.0)
    .rotate(@geometry.Axis::new(v(0, 0, 0), v(1, 1, 0)), 35.0)
    .translate(v(1, 2, 3))
  for face in [wall, torus, patch] {
    for uv in [(0.1, 0.2), (0.5, 0.5), (0.9, 0.7)] {
      let (u, w) = face.param_at_point(face.position_at(uv.0, uv.1))
      assert_true(near(u, uv.0))
      assert_true(near(w, uv.1))
    }
  }
  // the kernel's own parameters: angle about the axis, distance along it
  let (u, w) = wall.param_at_point(wall.position_at(0.25, 0.5), normalize=false)
  assert_true(near(u, pi / 2.0))
  assert_true(near(w, 5.0))
  // beyond the boundary
  let (u, _) = patch.param_at_point(patch.position_at(1.5, 0.5))
  assert_true(near(u, 1.5))
  assert_true(
    failure(() => wall.param_at_point(v(0, 0, 5))).contains(
      "from the face's surface",
    ),
  )
  // derivatives: the kernel's own on a cylinder
  let (u, w) = wall.param_at_point(wall.position_at(0.25, 0.5), normalize=false)
  assert_true(
    vec_near(wall.derivative_at(u, w, 1, 0, normalize=false), -5, 0, 0),
  )
  assert_true(
    vec_near(wall.derivative_at(u, w, 0, 1, normalize=false), 0, 0, 1),
  )
  // normalised derivatives match central differences of position_at
  let h = 1.0e-4
  let at = (du : Double, dv : Double) => wall.position_at(0.3 + du, 0.6 + dv)
  let expected = (at(h, 0.0) - at(-h, 0.0)).multiply(1.0 / (2.0 * h))
  let got = wall.derivative_at(0.3, 0.6, 1, 0)
  assert_true((got - expected).length() < 1.0e-3)
  assert_true(
    failure(() => wall.derivative_at(0.5, 0.5, 0, 0)).contains("orders"),
  )
}

///|
test "radius, radii, semi_angle, extrusion_direction" {
  let wall = cylinder_wall(1.5, 2.0)
  assert_eq(wall.radius(), Some(1.5))
  let sphere = @topology.Solid::make_sphere(3.0).faces()[0]
  assert_true(near(sphere.radius().unwrap(), 3.0))
  assert_eq(@topology.Solid::make_box(1.0, 1.0, 1.0).faces()[0].radius(), None)
  let torus = @topology.Solid::make_torus(5.0, 1.0).faces()[0]
  let (major, minor) = torus.radii().unwrap()
  assert_true(near(major, 5.0) && near(minor, 1.0))
  assert_eq(sphere.radii(), None)
  for case in [(5.0, 0.0, 5.0), (5.0, 0.0, 10.0), (5.0, 2.0, 5.0)] {
    let (bottom, top, height) = case
    let lateral = @topology.Solid::make_cone(bottom, top, height)
      .faces()
      .filter_by_geom_type(Cone)
      .first()
    let expected = @math.atan((bottom - top) / height) * 180.0 / pi
    assert_true(near(lateral.semi_angle().unwrap().abs(), expected))
  }
  assert_eq(wall.semi_angle(), None)
  let profile = @topology.Edge::make_spline([v(0, 0, 0), v(1, 1, 0), v(2, 0, 0)])
  let swept = @topology.Face::extrude(profile, v(0, 1, 3))
  inspect(swept.geom_type(), content="<GeomType.EXTRUSION>")
  let direction = swept.extrusion_direction().unwrap()
  assert_true(near(direction.length(), 1.0))
  assert_true(near(direction.dot(v(0, 1, 3).normalized()).abs(), 1.0))
  assert_true(@topology.Face::make_rect(1.0, 1.0).extrusion_direction() is None)
  assert_true(wall.extrusion_direction() is None)
}

///|
test "length, width, geometry" {
  let face = @topology.Face::make_rect(8.0, 10.0, plane=@geometry.Plane::xz())
  assert_true(near(face.length().unwrap(), 8.0))
  assert_true(near(face.width().unwrap(), 10.0))
  let wall = cylinder_wall(1.0, 4.0)
  assert_true(near(wall.length().unwrap(), 4.0))
  assert_true(near(wall.width().unwrap(), 2.0 * pi))
  assert_true(near(wall.length().unwrap() * wall.width().unwrap(), wall.area()))
  let tilted = cylinder_wall(1.0, 4.0).rotate(
    @geometry.Axis::new(v(0, 0, 0), v(1, 2, 0)),
    22.0,
  )
  assert_true(near(tilted.length().unwrap(), 4.0))
  assert_true(near(tilted.width().unwrap(), 2.0 * pi))
  let sphere = @topology.Solid::make_sphere(5.0).faces()[0]
  assert_eq(sphere.length(), None)
  assert_eq(sphere.width(), None)
  let box = @topology.Solid::make_box(1.0, 1.0, 2.0)
  assert_eq(
    box.faces().sort_by(@geometry.Axis::z())[-1].geometry(),
    Some("SQUARE"),
  )
  assert_eq(
    box.faces().sort_by(@geometry.Axis::y())[-1].geometry(),
    Some("RECTANGLE"),
  )
  let triangle = @topology.Face::new(
    @topology.Wire::make_polygon([v(0, 0, 0), v(1, 0, 0), v(0, 1, 0)]),
  )
  assert_eq(triangle.geometry(), Some("POLYGON"))
  assert_eq(sphere.geometry(), None)
}

///|
test "seams" {
  assert_eq(@topology.Face::make_rect(1.0, 1.0).seams().length(), 0)
  assert_eq(@topology.Solid::make_sphere(1.0).faces()[0].seams().length(), 1)
  assert_eq(
    @topology.Solid::make_torus(4.0, 1.0).faces()[0].seams().length(),
    2,
  )
}

///|
test "negate" {
  let square = @topology.Face::make_rect(1.0, 1.0)
  assert_true(vec_near(square.normal_at(), 0, 0, 1))
  let flipped = -square
  assert_true(vec_near(flipped.normal_at(), 0, 0, -1))
  // the parent is cleared, so edges taken from it lead back to it
  let edge = flipped.edges().sort_by(@geometry.Axis::x())[0]
  match edge.topo_parent() {
    Some(Face(parent)) => assert_true(vec_near(parent.normal_at(), 0, 0, -1))
    _ => fail("an edge of the face has it as parent")
  }
  inspect(
    failure(() => @topology.Shell::new([])),
    content="a shell needs at least one face",
  )
  let shell = @topology.Solid::make_box(1.0, 1.0, 1.0).shells()[0]
  let inverted = -shell
  assert_true(
    vec_near(
      inverted.faces().sort_by(@geometry.Axis::z())[-1].normal_at(),
      0,
      0,
      -1,
    ),
  )
}

///|
test "without_holes and area_without_holes" {
  let frame = @topology.Face::new(@topology.Wire::make_rect(1.0, 1.0), inner_wires=[
    @topology.Wire::make_rect(0.5, 0.5),
  ])
  let filled = frame.without_holes()
  assert_eq(frame.inner_wires().length(), 1)
  assert_eq(filled.inner_wires().length(), 0)
  assert_true(near(frame.area(), 0.75))
  assert_true(near(filled.area(), 1.0))
  assert_true(near(frame.area_without_holes(), 1.0))
  let rect = @topology.Face::make_rect(1.0, 1.0)
  assert_true(rect.without_holes().is_same(rect))
  // a cylinder wall with two holes through it
  let pierced = @topology.Solid::make_cylinder(
      1.0,
      3.0,
      plane=@geometry.Plane::xy().offset(-1.5),
    )
    .sub([
      @topology.Solid::make_cylinder(
        0.5,
        3.0,
        plane=@geometry.Plane::xz().offset(-1.5),
      ),
    ])
    .faces()
    .sort_by_key(f => f.area())[-1]
  let filled = pierced.without_holes()
  assert_eq(pierced.inner_wires().length(), 2)
  assert_eq(filled.inner_wires().length(), 0)
  assert_true(pierced.area() < filled.area())
  assert_true(near(pierced.area_without_holes(), filled.area(), tol=1.0e-5))
}

///|
test "make_holes" {
  let sphere = @topology.Solid::make_sphere(5.0).faces()[0]
  // a hole clear of the seam, clockwise seen from outside
  let circle = @topology.Wire::make_circle(
    3.0,
    plane=@geometry.Plane::new(origin=v(-4, 0, 0), z_dir=v(1, 0, 0)),
  )
  let pierced = sphere.make_holes([circle])
  assert_true(near(sphere.area(), 4.0 * pi * 25.0, tol=1.0e-6))
  assert_true(pierced.is_valid())
  assert_true(pierced.area() < sphere.area())
  // the cap beyond x = -4 is gone: 2 pi r h with h = 1
  assert_true(
    near(sphere.area() - pierced.area(), 2.0 * pi * 5.0 * 1.0, tol=1.0e-3),
  )
  // the other way round the hole is invalid, and fixed
  let anticlockwise = @topology.Wire::make_circle(
    3.0,
    plane=@geometry.Plane::new(origin=v(-4, 0, 0), z_dir=v(-1, 0, 0)),
  )
  let fixed = sphere.make_holes([anticlockwise])
  assert_true(fixed.is_valid())
  assert_true(near(fixed.area(), pierced.area(), tol=1.0e-3))
}

///|
test "face on a surface" {
  let wall = cylinder_wall(2.0, 10.0)
  let top = @topology.Wire::new([
    @topology.Edge::make_circle(2.0, plane=@geometry.Plane::xy().offset(7.0)),
  ])
  let bottom = @topology.Wire::new([
    @topology.Edge::make_circle(2.0, plane=@geometry.Plane::xy().offset(3.0)),
  ])
  let band = @topology.Face::new_on_surface(
    top,
    inner_wires=[bottom],
    surface=wall,
  )
  assert_true(band.is_valid())
  inspect(band.geom_type(), content="<GeomType.CYLINDER>")
  assert_true(near(band.area(), 2.0 * pi * 2.0 * 4.0, tol=1.0e-5))
  let cone = @topology.Solid::make_cone(4.0, 0.0, 4.0)
    .faces()
    .filter_by_geom_type(Cone)
    .first()
  let outer = @topology.Wire::new([
    @topology.Edge::make_circle(3.0, plane=@geometry.Plane::xy().offset(1.0)),
  ])
  let inner = @topology.Wire::new([
    @topology.Edge::make_circle(1.0, plane=@geometry.Plane::xy().offset(3.0)),
  ])
  let frustum = @topology.Face::new_on_surface(
    outer,
    inner_wires=[inner],
    surface=cone,
  )
  assert_true(frustum.is_valid())
  assert_true(near(frustum.area(), pi * (3.0 + 1.0) * 8.0.sqrt(), tol=1.0e-5))
  let square = @topology.Wire::make_rect(4.0, 4.0)
  let on_plane = @topology.Face::new_on_surface(
    square,
    surface=@topology.Face::make_rect(1.0, 1.0),
  )
  assert_true(near(on_plane.area(), 16.0))
  let shift = v(10, 0, 0)
  let shifted = @topology.Face::new_on_surface(
    top.translate(shift),
    inner_wires=[bottom.translate(shift)],
    surface=wall.translate(shift),
  )
  assert_true(near(shifted.bounding_box().center().x, 10.0, tol=1.0e-5))
  assert_true(near(shifted.area(), band.area(), tol=1.0e-5))
  inspect(
    failure(() => {
      @topology.Face::new_on_surface(
        @topology.Wire::new([@topology.Edge::make_line(v(0, 0, 7), v(2, 0, 7))]),
        surface=wall,
      )
    }),
    content="Face can only be created with closed wires",
  )
  assert_true(
    failure(() => {
      @topology.Face::new_on_surface(
        @topology.Wire::new([
          @topology.Edge::make_circle(
            3.0,
            plane=@geometry.Plane::xy().offset(7.0),
          ),
        ]),
        surface=wall,
      )
    }).has_prefix("Cannot build face(s)"),
  )
}

///|
test "surfaces from points and curves" {
  let pnts = Array::makei(11, y => {
    Array::makei(11, x => {
      let x = x.to_double()
      let y = y.to_double()
      v(x, y, @math.cos(pi * x / 10.0) + @math.sin(pi * y / 10.0))
    })
  })
  let surface = @topology.Face::make_surface_from_array_of_points(pnts)
  let bbox = surface.bounding_box()
  assert_true(vec_near(bbox.min.round(3), 0, 0, -1))
  assert_true(
    near(bbox.max.x, 10.0, tol=1.0e-2) && near(bbox.max.z, 2.0, tol=1.0e-2),
  )
  let smoothed = @topology.Face::make_surface_from_array_of_points(
    pnts,
    smoothing=(1.0, 1.0, 1.0),
  )
  assert_true(near(smoothed.area(), surface.area(), tol=0.5))
  // Bézier surfaces
  let points = Array::makei(3, j => {
    Array::makei(3, i => {
      let x = i - 1
      let y = j - 1
      v(
        x.to_double(),
        y.to_double(),
        if x == 0 && y == 0 {
          2.0
        } else if x == 0 || y == 0 {
          1.0
        } else {
          0.0
        },
      )
    })
  })
  let bezier = @topology.Face::make_bezier_surface(points)
  let bbox = bezier.bounding_box()
  assert_true(vec_near(bbox.min.round(3), -1, -1, 0))
  assert_true(bbox.max.z < 1.0)
  let weights = Array::makei(3, j => {
    Array::makei(3, i => if i == 1 || j == 1 { 2.0 } else { 1.0 })
  })
  let weighted = @topology.Face::make_bezier_surface(points, weights~)
  assert_true(weighted.bounding_box().max.z > 1.0)
  inspect(
    failure(() => @topology.Face::make_bezier_surface([[v(0, 0, 0)]])),
    content="At least two control points must be provided (start, end)",
  )
  inspect(
    failure(() => {
      @topology.Face::make_bezier_surface(points, weights=[[1, 1], [1, 1]])
    }),
    content="A weight must be provided for each control point",
  )
  inspect(
    failure(() => {
      @topology.Face::make_bezier_surface(
        Array::makei(28, _ => Array::makei(28, i => v(i.to_double(), 0, 0))),
      )
    }),
    content="The maximum number of control points is 25",
  )
  // ruled surfaces
  let bottom_edge = @topology.Edge::make_circle(1.0, end_angle=90.0)
  let top_edge = @topology.Edge::make_circle(
    1.0,
    plane=@geometry.Plane::xy().offset(1.0),
    end_angle=90.0,
  )
  let curved = @topology.Face::make_surface_from_curves(bottom_edge, top_edge)
  assert_true(curved.is_valid())
  assert_true(near(curved.area(), pi / 2.0, tol=1.0e-5))
  let s2 = 2.0.sqrt() / 2.0
  let normal = curved.normal_at()
  assert_true(
    near(normal.x, s2, tol=1.0e-5) &&
    near(normal.y, s2, tol=1.0e-5) &&
    near(normal.z, 0.0, tol=1.0e-5),
  )
  let tube = @topology.Face::make_surface_from_wires(
    @topology.Wire::make_circle(1.0),
    @topology.Wire::make_circle(1.0, plane=@geometry.Plane::xy().offset(1.0)),
  )
  assert_true(tube.is_valid())
  assert_true(near(tube.area(), 2.0 * pi, tol=1.0e-5))
}

///|
test "make_surface" {
  let corners = [
    v(-50.5, -24.5, 0),
    v(-50.5, 24.5, 0),
    v(50.5, -24.5, 0),
    v(50.5, 24.5, 0),
  ]
  let exterior = [
    @topology.Edge::make_line(corners[3], corners[1]),
    @topology.Edge::make_line(corners[1], corners[0]),
    @topology.Edge::make_line(corners[0], corners[2]),
    @topology.Edge::make_three_point_arc(
      corners[2],
      (corners[2] + corners[3]).multiply(0.5) - v(0, 0, 3),
      corners[3],
    ),
  ]
  let surface = @topology.Face::make_surface(exterior)
  let bbox = surface.bounding_box()
  assert_true(vec_near(bbox.min.round(5), -50.5, -24.5, -3))
  assert_true(vec_near(bbox.max.round(5), 50.5, 24.5, 0))
  let surface = @topology.Face::make_surface(exterior, surface_points=[
    v(0, 0, -5),
  ])
  inspect(surface.geom_type(), content="<GeomType.BSPLINE>")
  let bbox = surface.bounding_box()
  // build123d (OCCT 8) reaches -5.113393280136395
  assert_true(near(bbox.min.z, -5.113393280136395, tol=2.0e-2))
  assert_true(vec_near(bbox.max.round(5), 50.5, 24.5, 0))
  let disc = @topology.Face::make_surface([@topology.Edge::make_circle(50.0)], surface_points=[
    v(0, 0, -5),
  ])
  let bbox = disc.bounding_box()
  assert_true(vec_near(bbox.min.round(5), -50, -50, -5))
  assert_true(vec_near(bbox.max.round(5), 50, 50, 0))
  // with a hole
  let holed = @topology.Face::make_surface(
    [@topology.Edge::make_circle(50.0)],
    // a hole runs the other way round from the outline
    interior_wires=[
      @topology.Wire::make_circle(10.0, plane=@geometry.Plane::xy().reverse()),
    ],
  )
  assert_true(holed.is_valid())
  // the filling surface only approximates the plane
  assert_true(near(holed.area(), pi * (2500.0 - 100.0), tol=5.0e-2))
  assert_true(
    failure(() => {
      @topology.Face::make_surface([
        @topology.Edge::make_line(v(0, 0, 0), v(1, 0, 0)),
      ])
    }) !=
    "",
  )
}

///|
test "make_surface_patch" {
  let m1 = @topology.Edge::make_spline([v(0, 0, 0), v(1, 0, 0), v(10, 0, -10)])
  let m2 = @topology.Edge::make_spline([v(0, 0, 0), v(0, 1, 0), v(0, 10, -10)])
  let m3 = @topology.Edge::make_spline([
    m1.end_point(),
    v(7, 7, -10),
    m2.end_point(),
  ])
  let patch = @topology.Face::make_surface_patch(edge_constraints=[m1, m2, m3])
  assert_true(near(patch.area(), 157.186, tol=1.0e-3))
  let f1 = @topology.Face::extrude(m1, v(0, -1, 0))
  let f2 = @topology.Face::extrude(m2, v(-1, 0, 0))
  let f3 = @topology.Face::extrude(m3, v(0, 0, -1))
  let patch2 = @topology.Face::make_surface_patch(edge_face_constraints=[
    (m1, f1, C1),
    (m2, f2, C1),
    (m3, f3, C1),
  ])
  assert_true(near(patch2.area(), 152.670, tol=1.0e-3))
  let patch3 = @topology.Face::make_surface_patch(
    edge_face_constraints=[(m1, f1, C1), (m2, f2, C1)],
    edge_constraints=[m3],
  )
  assert_true(near(patch3.area(), 151.672, tol=1.0e-3))
  let point = patch.position_at(0.5, 0.5) + v(0.5, 0.5, 0)
  let patch4 = @topology.Face::make_surface_patch(
    edge_constraints=[m1, m2, m3],
    point_constraints=[point],
  )
  assert_true(near(patch4.area(), 164.618, tol=1.0e-3))
  // interior edges shape the patch without joining its boundary
  let corners = [v(0, 0, 0), v(10, 0, 0), v(10, 10, 0), v(0, 10, 0)]
  let perimeter = Array::makei(4, i => {
    @topology.Edge::make_line(corners[i], corners[(i + 1) % 4])
  })
  let crest = @topology.Edge::make_three_point_arc(
    v(2, 5, 0),
    v(5, 5, 3),
    v(8, 5, 0),
  )
  let shaped = @topology.Face::make_surface_patch(edge_constraints=perimeter, interior_edges=[
    crest,
  ])
  assert_eq(shaped.edges().length(), 4)
  assert_true(shaped.distance_to_point(crest.position_at(0.5)) < 1.0e-3)
  inspect(
    failure(() => {
      @topology.Face::make_surface_patch(edge_constraints=[
        @topology.Edge::make_line(v(0, 0, 0), v(1, 0, 0)),
      ])
    }),
    content="Error building non-planar face with provided constraints",
  )
  inspect(
    failure(() => @topology.Face::make_surface_patch(edge_constraints=[])),
    content="Error building non-planar face with provided constraints",
  )
}

///|
test "sew_faces and Shell::new" {
  let patches = []
  for x in 0..<2 {
    for y in 0..<2 {
      for z in 0..<3 {
        patches.push(
          @topology.Face::make_rect(
            1.0,
            1.0,
            plane=@geometry.Plane::new(
              origin=v(x.to_double(), y.to_double(), z.to_double()),
            ),
          ),
        )
      }
    }
  }
  let sheets = @topology.Face::sew_faces(patches)
  assert_eq(sheets.length(), 3)
  assert_eq(sheets[0].length(), 4)
  let box_faces = @topology.Solid::make_box(1.0, 1.0, 1.0).faces().to_array()
  let shell = @topology.Shell::new(box_faces)
  assert_true(shell.is_valid())
  assert_true(near(shell.volume(), 1.0, tol=1.0e-5))
  assert_true(vec_near(shell.center(), 0.5, 0.5, 0.5))
  let open = @topology.Shell::new(box_faces[1:].to_owned())
  assert_true(near(open.volume(), 0.0))
  let cone_face = @topology.Solid::make_cone(1.0, 0.0, 2.0)
    .faces()
    .filter_by_geom_type(Cone)
    .first()
  assert_true(@topology.Shell::from_face(cone_face).is_valid())
  // a lid 1e-5 above the sides only sews with a larger tolerance
  let sorted = @topology.Solid::make_box(1.0, 1.0, 1.0)
    .faces()
    .sort_by(@geometry.Axis::z())
    .to_array()
  let lifted = [..sorted[:5], sorted[5].translate(v(0, 0, 1.0e-5))]
  inspect(
    failure(() => @topology.Shell::new(lifted)),
    content="the faces do not sew into one connected shell",
  )
  let sewn = @topology.Shell::new(lifted, tolerance=1.0e-4)
  assert_true(near(sewn.volume(), 1.0, tol=1.0e-3))
  inspect(
    failure(() => @topology.Shell::new(lifted, tolerance=0.0)),
    content="tolerance must be positive",
  )
  let wires = @topology.sort_wires_by_build_order([
    @topology.Wire::make_rect(10.0, 10.0),
    @topology.Wire::make_circle(
      1.0,
      plane=@geometry.Plane::new(origin=v(-2, 0, 0)),
    ),
    @topology.Wire::make_circle(
      1.0,
      plane=@geometry.Plane::new(origin=v(2, 0, 0)),
    ),
  ])
  assert_eq(wires.length(), 1)
  assert_eq(wires[0].length(), 3)
  assert_true(near(wires[0][0].length(), 40.0))
  assert_true(near(wires[0][1].length(), 2.0 * pi))
}

///|
test "shell location_at, bends and flats" {
  let shell = @topology.Solid::make_cylinder(1.0, 2.0).shells()[0]
  let top = shell.location_at(v(0, 0, 2))
  assert_true(vec_near(top.position(), 0, 0, 2))
  assert_true(vec_near(top.z_axis().direction, 0, 0, 1))
  assert_true(vec_near(top.x_axis().direction, 1, 0, 0))
  let tube = @topology.Shell::new(
    @topology.Solid::make_cylinder(5.0, 10.0).faces().to_array(),
  )
  assert_eq(tube.bends().length(), 1)
  assert_eq(tube.flats().length(), 2)
  let ball = @topology.Shell::new(
    @topology.Solid::make_sphere(5.0).faces().to_array(),
  )
  assert_eq(ball.bends().length(), 0)
}

///|
test "offset along normals" {
  let face = @topology.Face::make_rect(10.0, 10.0)
  for amount in [2.0, -2.0] {
    let moved = face.offset(amount)
    assert_true(near(moved.center().z, amount))
    assert_true(near(moved.area(), face.area()))
  }
  let bbox = @topology.Face::make_rect(2.0, 2.0).offset(5.0).bounding_box()
  assert_true(vec_near(bbox.min, -1, -1, 5))
  assert_true(vec_near(bbox.max, 1, 1, 5))
  let quarter = @topology.Face::extrude(
    @topology.Edge::make_circle(5.0, start_angle=0.0, end_angle=90.0),
    v(0, 0, 10),
  )
  let outward = quarter.offset(-1.0)
  let inward = quarter.offset(1.0)
  assert_true(near(outward.radius().unwrap(), 6.0))
  assert_true(near(inward.radius().unwrap(), 4.0))
  assert_true(near(outward.area(), quarter.area() * 6.0 / 5.0))
  let sphere = @topology.Solid::make_sphere(5.0).faces()[0]
  assert_true(near(sphere.offset(1.0).area(), 4.0 * pi * 36.0, tol=1.0e-4))
  assert_true(near(sphere.offset(-1.0).area(), 4.0 * pi * 16.0, tol=1.0e-4))
  let box_shell = @topology.Solid::make_box(10.0, 10.0, 10.0).shells()[0]
  let bigger = box_shell.offset(0.5)
  assert_eq(bigger.faces().length(), 6)
  assert_true(near(bigger.area(), 6.0 * 11.0 * 11.0))
  assert_true(near(face.offset(0.0).area(), face.area()))
  assert_true(failure(() => quarter.offset(5.0)).contains("collapsed"))
  face.set_label("plate")
  assert_eq(face.offset(1.0).label(), "plate")
}

///|
test "offset_2d of planar faces" {
  let square = @topology.Face::make_rect(10.0, 10.0)
  let grown = square.offset_2d(1.0)
  assert_eq(grown.length(), 1)
  assert_true(near(grown[0].area(), 100.0 + 40.0 + pi, tol=1.0e-4))
  assert_true(vec_near(grown[0].normal_at(), 0, 0, 1))
  let sharp = square.offset_2d(1.0, kind=Intersection)
  assert_true(near(sharp[0].area(), 144.0, tol=1.0e-4))
  let shrunk = square.offset_2d(-1.0)
  assert_true(near(shrunk[0].area(), 64.0, tol=1.0e-4))
  // the hole shrinks as the face grows
  let ring = ring_face()
  let ring_grown = ring.offset_2d(0.5, kind=Intersection)
  assert_eq(ring_grown.length(), 1)
  assert_true(near(ring_grown[0].area(), 121.0 - 9.0, tol=1.0e-4))
  assert_eq(ring_grown[0].inner_wires().length(), 1)
  // on another plane, facing as the face did
  let upright = @topology.Face::make_rect(4.0, 2.0, plane=@geometry.Plane::xz())
  let upright_grown = upright.offset_2d(1.0, kind=Intersection)
  assert_true(near(upright_grown[0].area(), 6.0 * 4.0, tol=1.0e-4))
  assert_true(vec_near(upright_grown[0].normal_at(), 0, -1, 0))
  assert_true(failure(() => square.offset_2d(-6.0)) != "")
}

///|
test "fillet_2d and chamfer_2d" {
  let face = @topology.Face::make_rect(10.0, 10.0)
  let chamfered = face.chamfer_2d(1.0, 2.0, face.vertices().to_array())
  assert_true(near(chamfered.area(), 100.0 - 4.0 * 0.5 * 1.0 * 2.0))
  let edge = face.edges().sort_by(@geometry.Axis::y())[0]
  let vertex = edge.vertices().sort_by(@geometry.Axis::x())[0]
  let one = face.chamfer_2d(1.0, 2.0, [vertex], edge~)
  assert_true(near(one.area(), 100.0 - 0.5 * 1.0 * 2.0))
  assert_true(near(one.edges().sort_by(@geometry.Axis::y())[0].length(), 9.0))
  assert_true(near(one.edges().sort_by(@geometry.Axis::x())[0].length(), 8.0))
  let inverted = face.chamfer_2d(2.0, 1.0, [vertex], edge~)
  assert_true(
    near(inverted.edges().sort_by(@geometry.Axis::y())[0].length(), 8.0),
  )
  assert_true(
    near(inverted.edges().sort_by(@geometry.Axis::x())[0].length(), 9.0),
  )
  let other_edge = face.edges().sort_by(@geometry.Axis::y())[-1]
  inspect(
    failure(() => face.chamfer_2d(1.0, 2.0, [vertex], edge=other_edge)),
    content="reference edge not in edges",
  )
  assert_true(face.chamfer_2d(2.0, 2.0, []).is_same(face))
  // with a hole
  let hole_face = holed(20.0, 5.0)
  let corner = hole_face.vertices().group_by(axis=@geometry.Axis::y())[-1].sort_by(
      @geometry.Axis::x(),
    )[0]
  let chamfered = hole_face.chamfer_2d(2.0, 2.0, [corner])
  assert_true(chamfered.is_valid())
  assert_eq(chamfered.inner_wires().length(), 1)
  assert_true(near(chamfered.area(), 375.0 - 2.0, tol=1.0e-5))
  let hole_vertices = hole_face.inner_wires()[0].vertices().to_array()
  let chamfered = hole_face.chamfer_2d(1.0, 1.0, hole_vertices)
  assert_eq(chamfered.inner_wires().length(), 1)
  assert_true(near(chamfered.area(), 375.0 + 4.0 * 0.5, tol=1.0e-5))
  let reversed = -hole_face
  let corner = reversed.vertices().group_by(axis=@geometry.Axis::y())[-1].sort_by(
      @geometry.Axis::x(),
    )[0]
  let chamfered = reversed.chamfer_2d(2.0, 2.0, [corner])
  assert_true(vec_near(reversed.normal_at(), 0, 0, -1))
  assert_true(vec_near(chamfered.normal_at(), 0, 0, -1))
  assert_true(near(chamfered.area(), 375.0 - 2.0, tol=1.0e-5))
  // fillets
  let filleted = face.fillet_2d(1.0, face.vertices().to_array())
  assert_true(filleted.is_valid())
  assert_true(near(filleted.area(), 100.0 - 4.0 + pi, tol=1.0e-5))
  assert_eq(filleted.edges().filter_by_geom_type(Circle).length(), 4)
  assert_true(face.fillet_2d(1.0, []).is_same(face))
  let holed = hole_face.fillet_2d(0.5, hole_vertices)
  assert_eq(holed.inner_wires().length(), 1)
  assert_true(near(holed.area(), 375.0 + 4.0 * (0.25 - pi / 16.0), tol=1.0e-5))
}

///|
test "split_by_perimeter" {
  let sphere = @topology.Solid::make_sphere(10.0)
  let target = sphere.faces()[0]
  // a circle of latitude: the cap above z = 6 and the rest
  let circle = @topology.Edge::make_circle(
    8.0,
    plane=@geometry.Plane::xy().offset(6.0),
  )
  let (inside, outside) = target.split_by_perimeter_both(circle)
  assert_true(inside.area() < outside.area())
  assert_true(near(inside.area(), 2.0 * pi * 10.0 * 4.0, tol=1.0e-3))
  assert_true(near(inside.area() + outside.area(), target.area(), tol=1.0e-3))
  // a circle crossing the sphere's seam is split there first
  let across = @topology.Edge::make_circle(
    6.0,
    plane=@geometry.Plane::new(origin=v(8, 0, 0), z_dir=v(1, 0, 0)),
  )
  assert_true(target.seams()[0].distance_to(across) < 1.0e-5)
  let (inside3, outside3) = target.split_by_perimeter_both(across)
  assert_true(inside3.area() < outside3.area())
  assert_true(near(inside3.area(), 2.0 * pi * 10.0 * 2.0, tol=1.0e-3))
  assert_true(near(inside3.area() + outside3.area(), target.area(), tol=1.0e-3))
  let cap = target.split_by_perimeter(circle)
  assert_true(near(cap.area(), inside.area(), tol=1.0e-6))
  // a square on the +x side of a box's shell
  let box = @topology.Solid::make_box(
    1.0,
    10.0,
    10.0,
    plane=@geometry.Plane::new(origin=v(-0.5, -5, -5)),
  )
  let shell = box.shells()[0]
  let square = @topology.Wire::make_rect(
    3.0,
    3.0,
    plane=@geometry.Plane::new(origin=v(0.5, 0, 0), z_dir=v(1, 0, 0)),
  )
  let outside = shell.split_by_perimeter(square, keep=Outside)
  assert_true(outside is Shell(_))
  let inside = shell.split_by_perimeter(square, keep=Inside)
  assert_true(inside is Face(_))
  assert_true(near(inside.area(), 9.0))
  inspect(
    failure(() => {
      shell.split_by_perimeter(
        @topology.Edge::make_line(v(0, 0, 0), v(1, 0, 0)),
        keep=Inside,
      )
    }),
    content="perimeter must be a closed Wire or Edge",
  )
  inspect(
    failure(() => {
      shell.split_by_perimeter(@topology.Edge::make_circle(1.0), keep=Top)
    }),
    content="keep must be one of Keep.INSIDE, Keep.OUTSIDE, or Keep.BOTH",
  )
}

///|
test "find_intersection_points and touch" {
  let box = @topology.Solid::make_box(1.0, 1.0, 1.0)
  let shell = box.shells()[0]
  let hits = shell.find_intersection_points(
    @geometry.Axis::new(v(0.5, 0.5, -5), v(0, 0, 1)),
  )
  assert_eq(hits.length(), 2)
  assert_true(vec_near(hits[0].0, 0.5, 0.5, 0))
  assert_true(vec_near(hits[0].1, 0, 0, -1))
  assert_true(vec_near(hits[1].0, 0.5, 0.5, 1))
  assert_true(vec_near(hits[1].1, 0, 0, 1))
  let square = @topology.Face::make_rect(1.0, 1.0)
  let through = square.find_intersection_points(@geometry.Axis::z())
  assert_eq(through.length(), 1)
  assert_true(vec_near(through[0].0, 0, 0, 0))
  assert_eq(square.find_intersection_points(@geometry.Axis::x()).length(), 0)
  // two squares meeting at a corner
  let other = @topology.Face::make_rect(
    1.0,
    1.0,
    plane=@geometry.Plane::new(origin=v(1, 1, 0)),
  )
  let contacts = square.touch(other)
  assert_eq(contacts.length(), 1)
  assert_true(vec_near(contacts[0].to_vector(), 0.5, 0.5, 0))
  // sharing an edge is an intersection, not a touch
  let beside = @topology.Face::make_rect(
    1.0,
    1.0,
    plane=@geometry.Plane::new(origin=v(1, 0, 0)),
  )
  assert_eq(square.touch(beside).length(), 0)
  // a vertical square standing on the middle of another touches along
  // an edge, crossing it: no vertices
  let crossing = @topology.Face::make_rect(
    1.0,
    1.0,
    plane=@geometry.Plane::xz(),
  )
  assert_eq(square.touch(crossing).length(), 0)
}

///|
test "project_to_shape" {
  let source = @topology.Face::make_rect(
    1.0,
    1.0,
    plane=@geometry.Plane::xy().offset(1.0),
  )
  let target = @topology.Compound::new([
    @topology.Face::make_rect(3.0, 3.0),
    @topology.Face::make_rect(
      3.0,
      3.0,
      plane=@geometry.Plane::xy().offset(-1.0),
    ),
  ])
  let projected = source.project_to_shape(target, v(0, 0, -1))
  assert_eq(projected.length(), 2)
  assert_true(projected.to_array().iter().all(s => s is Face(_)))
  assert_true(near(projected[0].center().z, 0.0, tol=1.0e-5))
  assert_true(near(projected[1].center().z, -1.0, tol=1.0e-5))
  assert_true(near(projected[0].area(), 1.0, tol=1.0e-5))
  let nearest = source.project_to_shape(target, v(0, 0, -1), hit=Nearest)
  assert_eq(nearest.length(), 1)
  assert_true(near(nearest[0].center().z, 0.0, tol=1.0e-5))
  let farthest = source.project_to_shape(target, v(0, 0, -1), hit=Farthest)
  assert_true(near(farthest[0].center().z, -1.0, tol=1.0e-5))
  // onto a box: the near and far faces
  let box = @topology.Solid::make_box(
    4.0,
    4.0,
    2.0,
    plane=@geometry.Plane::new(origin=v(-2, -2, -3)),
  )
  let on_box = source.project_to_shape(box, v(0, 0, -1))
  assert_eq(on_box.length(), 2)
  assert_true(near(on_box[0].center().z, -1.0, tol=1.0e-5))
  assert_true(near(on_box[1].center().z, -3.0, tol=1.0e-5))
  inspect(
    failure(() => {
      source.project_to_shape(@topology.Vertex::new(0, 0, 5), v(0, 0, -1))
    }),
    content="projection to a vertex is not supported",
  )
}

///|
test "Face::sweep, sweep_multi, Shell sweeps and revolve" {
  let edge = @topology.Edge::make_line(v(1, 0, 0), v(2, 0, 0))
  let path = @topology.Wire::make_circle(1.0)
  let annulus = @topology.Face::sweep(edge, path)
  assert_true(near(annulus.area(), pi * (4.0 - 1.0), tol=1.0e-5))
  inspect(
    failure(() => {
      @topology.Face::sweep(
        edge,
        @topology.Wire::make_polygon(
          [v(0, 0, 0), v(0.1, 0, 0), v(0.2, 0.1, 0)],
          close=false,
        ),
      )
    }),
    content="Use Shell.sweep for multi Edge objects",
  )
  // a radial line kept level along a helix sweeps out a helicoid
  let helix = @topology.Edge::make_helix(5.0, 20.0, 10.0)
  let profile = @topology.Edge::make_line(v(10, 0, 0), v(12, 0, 0))
  let lead = 5.0 / (2.0 * pi)
  let swept_to = (radius : Double) => {
    let reach = radius * (radius * radius + lead * lead).sqrt()
    4.0 * pi * (reach + lead * lead * @math.asinh(radius / lead))
  }
  let helicoid = swept_to(12.0) - swept_to(10.0)
  let axis = @topology.Edge::make_line(v(0, 0, 0), v(0, 0, 20))
  let frenet = @topology.Face::sweep(profile, helix, frame=Frenet)
  assert_true(near(frenet.area(), helicoid, tol=1.0e-4))
  let guided = @topology.Face::sweep(profile, helix, guide=axis)
  assert_true(near(guided.area(), helicoid, tol=1.0e-4))
  let upright = @topology.Face::sweep(profile, helix, binormal=v(0, 0, 1))
  assert_true(near(upright.area(), helicoid, tol=1.0e-4))
  assert_true(
    (@topology.Face::sweep(profile, helix).area() - helicoid).abs() > 1.0,
  )
  let shell_frenet = @topology.Shell::sweep(profile, helix, frame=Frenet)
  assert_true(near(shell_frenet.area(), helicoid, tol=1.0e-4))
  // a fixed frame keeps the profile parallel to itself
  let arc = @topology.Edge::make_circle(10.0, start_angle=0.0, end_angle=60.0)
  let fixed = @topology.Face::sweep(profile, arc, frame=Fixed)
  assert_true(near(fixed.area(), 20.0 * @math.sin(pi / 3.0), tol=1.0e-4))
  let facing = @topology.Face::sweep(profile, arc, normal=v(0, 0, 1))
  assert_true(near(facing.area(), 20.0 * @math.sin(pi / 3.0), tol=1.0e-4))
  inspect(
    failure(() => {
      @topology.Face::sweep(profile, arc, normal=v(0, 0, 1), guide=axis)
    }),
    content="Only one of normal, binormal, support and guide can be given, not normal and guide",
  )
  inspect(
    failure(() => @topology.Face::sweep(profile, arc, frame=Frenet, guide=axis)),
    content="guide can't be combined with frame=<SweepFrame.FRENET>",
  )
  // a circle swept along a helix covers its circumference times the length
  let ring = @topology.Edge::make_circle(
    1.0,
    plane=@geometry.Plane::new(
      origin=helix.start_point(),
      z_dir=helix.position_at(1.0e-6) - helix.start_point(),
    ),
  )
  let tube = @topology.Shell::sweep(ring, helix)
  assert_true(near(tube.area(), 2.0 * pi * helix.length(), tol=1.0e-2))
  // multi-section
  let start = @topology.Edge::make_line(v(10, 0, 0), v(12, 0, 0))
  let end = @topology.Edge::make_line(v(10, 0, 20), v(14, 0, 20))
  for
    multi in [
      @topology.Face::sweep_multi([start, end], helix, frame=Frenet),
      @topology.Face::sweep_multi([start, end], helix, guide=axis),
    ] {
    assert_eq(multi.faces().length(), 1)
    let widest = multi.edges().sort_by(@geometry.Axis::z())[-1]
    assert_true(near(widest.length(), 4.0, tol=1.0e-5))
    assert_true(multi.area() > 554.4 && multi.area() < 1150.6)
  }
  let shell_multi = @topology.Shell::sweep_multi(
    [start, end],
    helix,
    frame=Frenet,
  )
  assert_eq(shell_multi.faces().length(), 1)
  // revolve
  let l1 = @topology.Edge::make_line(v(3, 0, 0), v(3, 2, 0))
  let revolved = @topology.Face::revolve(l1, 360.0, @geometry.Axis::y())
  assert_true(near(revolved.area(), 2.0 * pi * 3.0 * 2.0, tol=1.0e-5))
  let l2 = @topology.Edge::make_line(v(3, 2, 0), v(1, 2, 0))
  let shell = @topology.Shell::revolve(
    @topology.Wire::new([l1, l2]),
    180.0,
    @geometry.Axis::y(),
  )
  assert_eq(shell.faces().length(), 2)
  assert_true(
    near(shell.area(), pi * 3.0 * 2.0 + pi * (9.0 - 1.0) / 2.0, tol=1.0e-5),
  )
}
