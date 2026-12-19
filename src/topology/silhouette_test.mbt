// build123d's tests/test_direct_api/test_silhouette.py with its expected
// values. build123d's centred Box, Cylinder and Cone objects are the
// topology constructors moved to be centred where a position matters.

///|
fn sil_area(faces : Array[@topology.Face]) -> Double {
  faces.fold(init=0.0, (s, f) => s + f.area())
}

///|
/// front_area: the area of the split shape's fragments facing the viewer,
/// and the split shape.
fn sil_front(
  shape : &@topology.AnyShape,
  viewer : @topology.Viewer,
) -> (Double, @topology.Shape) raise {
  let (split, _) = @topology.split_by_silhouette(shape, viewer)
  let fragments = split.faces()
  for f in fragments {
    assert_true(f.is_valid())
  }
  (sil_area(@topology.front_facing(fragments, viewer).to_array()), split)
}

///|
fn sil_along(x : Double, y : Double, z : Double) -> @topology.Viewer raise {
  @topology.Viewer::along(v(x, y, z))
}

///|
fn sil_box(l : Double) -> @topology.Solid raise {
  @topology.Solid::make_box(l, l, l).translate(v(-l / 2.0, -l / 2.0, -l / 2.0))
}

///|
test "silhouette: viewer" {
  let along = sil_along(2, 0, 0)
  assert_true(vec_near(along.direction_at(v(5, 5, 5)), 1, 0, 0))
  let at : @topology.Viewer = At(v(0, 0, 10))
  assert_true(vec_near(at.direction_at(v(0, 0, 0)), 0, 0, -1))
}

///|
test "silhouette: contour edges" {
  let sphere = @topology.Solid::make_sphere(10.0).faces()[0]
  let edges = @topology.contour_edges(sphere, sil_along(1, 0.3, 0.2))
  let total = edges.to_array().fold(init=0.0, (s, e) => s + e.length())
  assert_true(near(total, 2.0 * pi * 10.0, tol=1.0e-5))
  for e in edges {
    inspect(e.geom_type(), content="<GeomType.CIRCLE>")
    assert_true(
      sphere.distance_to(@topology.Vertex::at(e.position_at(0.3))) < 1.0e-6,
    )
  }
  let side = @topology.Solid::make_cylinder(5, 20)
    .faces()
    .filter_by_geom_type(Cylinder)[0]
  let lines = @topology.contour_edges(side, sil_along(1, 0.5, 0))
  inspect(lines.length(), content="2")
  for e in lines {
    inspect(e.geom_type(), content="<GeomType.LINE>")
    assert_true(near(e.length(), 20.0))
  }
  // the kernel's own outline edges sit 4e-4 off a torus; the written
  // contour is on it
  let torus = @topology.Solid::make_torus(10, 3).faces()[0]
  let edges = @topology.contour_edges(torus, sil_along(1, 0, 0.4))
  assert_true(edges.length() > 1)
  for e in edges {
    for t in [0.1, 0.5, 0.9] {
      assert_true(
        torus.distance_to(@topology.Vertex::at(e.position_at(t))) < 1.0e-5,
      )
    }
  }
  inspect(
    @topology.contour_edges(@topology.Face::make_rect(5, 5), sil_along(1, 1, 1)).length(),
    content="0",
  )
}

///|
test "silhouette: split a sphere, cone, cylinder and torus" {
  let (area, split) = sil_front(
    @topology.Solid::make_sphere(10),
    sil_along(1, 0.3, 0.2),
  )
  inspect(split.faces().length(), content="2")
  assert_true(near(area, 2.0 * pi * 100.0, tol=0.01))
  // cuts that end at a pole
  for d in [v(1, 0, 0), v(0, 1, 0), v(1, 1, 0)] {
    let (area, split) = sil_front(
      @topology.Solid::make_sphere(10),
      @topology.Viewer::along(d),
    )
    assert_true(split.is_valid())
    assert_true(near(area, 2.0 * pi * 100.0, tol=0.01))
    let cone = @topology.Solid::make_cone(10, 0, 15)
    let (area, split) = sil_front(cone, @topology.Viewer::along(d))
    assert_true(split.is_valid())
    assert_true(near(area, (cone.area() - pi * 100.0) / 2.0, tol=0.01))
  }
  // a cone seen along its axis has no contour
  let cone = @topology.Solid::make_cone(10, 0, 15)
  let side_area = cone.area() - pi * 100.0
  for case in [(v(0, 0, 1), pi * 100.0), (v(0, 0, -1), side_area)] {
    let (d, seen) = case
    let (area, split) = sil_front(cone, @topology.Viewer::along(d))
    inspect(split.faces().length(), content="2")
    assert_true(near(area, seen, tol=0.01))
  }
  let (area, split) = sil_front(
    @topology.Solid::make_cylinder(5, 20),
    sil_along(1, 0.5, 0),
  )
  inspect(split.faces().length(), content="5")
  assert_true(near(area, pi * 5.0 * 20.0, tol=0.01))
  let tilted = @topology.Solid::make_cylinder(5, 20).moved(
    @geometry.Location::rotation(x=30.0, y=40.0, z=0.0),
  )
  let (area, _) = sil_front(tilted, sil_along(1, 0.5, 0))
  assert_true(area > pi * 5.0 * 20.0)
  assert_true(area < pi * 5.0 * 20.0 + pi * 25.0 + 1.0e-6)
  let torus = @topology.Solid::make_torus(10, 3)
  let (area, split) = sil_front(torus, sil_along(1, 0, 0.4))
  inspect(split.faces().length(), content="5")
  assert_true(near(area, torus.area() / 2.0, tol=0.01))
}

///|
test "silhouette: a box does not split" {
  let box = sil_box(10)
  let viewer = sil_along(1, 1, 1)
  let (split, history) = @topology.split_by_silhouette(box, viewer)
  inspect(split.faces().length(), content="6")
  let trace = history.trace([box])
  for face in split.faces() {
    assert_true(trace.is_untouched(face))
  }
  let front = @topology.front_facing(split.faces(), viewer)
  inspect(front.length(), content="3")
  assert_true(near(sil_area(front.to_array()), 300.0, tol=1.0e-5))
  let front = @topology.front_facing(box.faces(), sil_along(0, 0, -1))
  inspect(front.length(), content="1")
  assert_true(near(front[0].center().z, 5.0, tol=1.0e-5))
  let visible = @topology.visible_faces(box, sil_along(1, 1, 1))
  inspect(visible.length(), content="3")
  for f in visible {
    assert_true(f.normal_at().dot(v(1, 1, 1)) < 0.0)
  }
}

///|
test "silhouette: holes, perspective, fillets and placement" {
  let shape = @topology.Solid::make_sphere(10).sub([
    @topology.Solid::make_cylinder(3, 30).translate(v(0, 0, -15)),
  ])
  let (area, split) = sil_front(shape, sil_along(1, 0.3, 0.2))
  inspect(split.faces().length(), content="6")
  assert_true(near(area, shape.area() / 2.0, tol=0.01))
  // from an eye at distance d the visible cap of a sphere of radius r has
  // area 2 pi r^2 (1 - r / d)
  let eye = v(30, 10, 5)
  let (area, _) = sil_front(@topology.Solid::make_sphere(10), At(eye))
  assert_true(
    near(area, 2.0 * pi * 100.0 * (1.0 - 10.0 / eye.length()), tol=0.05),
  )
  let (area, split) = sil_front(
    @topology.Solid::make_cone(10, 3, 15),
    sil_along(1, 0.2, 0.1),
  )
  inspect(split.faces().length(), content="5")
  assert_true(area > 0.0)
  let box = sil_box(10)
  let rounded = box.fillet(
    2.0,
    box.edges().filter_by_axis(@geometry.Axis::z()).to_array(),
  )
  let (area, split) = sil_front(rounded, sil_along(1, 0.4, 0.2))
  inspect(split.faces().length(), content="12")
  assert_true(near(area, rounded.area() / 2.0, tol=0.01))
  let viewer = sil_along(1, 0, 0.4)
  let (area, _) = sil_front(@topology.Solid::make_torus(10, 3), viewer)
  let (moved, _) = sil_front(
    @topology.Solid::make_torus(10, 3).moved(
      @geometry.Location::new(position=v(100, 50, 20)),
    ),
    viewer,
  )
  assert_true(near(moved, area, tol=0.01))
}

///|
test "silhouette: fragments meet the view only along their edges" {
  let viewer = sil_along(1, 0.3, 0.2)
  for
    shape in [
      @topology.Solid::make_sphere(10),
      @topology.Solid::make_torus(10, 3),
      @topology.Solid::make_cone(10, 3, 15),
    ] {
    let (split, _) = @topology.split_by_silhouette(shape, viewer)
    for fragment in split.faces() {
      inspect(
        fragment.silhouette_edges(direction=v(1, 0.3, 0.2)).length(),
        content="0",
      )
    }
  }
}

///|
test "silhouette: Face.silhouette_edges" {
  let ball = @topology.Solid::make_sphere(10).faces()[0]
  let edges = ball.silhouette_edges(direction=v(1, 0, 0))
  let total = edges.to_array().fold(init=0.0, (s, e) => s + e.length())
  assert_true(near(total, 2.0 * pi * 10.0, tol=1.0e-4))
  for e in edges {
    assert_true(e.position_at(0.5).x.abs() < 1.0e-6)
  }
  let side = @topology.Solid::make_cylinder(5, 20)
    .faces()
    .filter_by_geom_type(Cylinder)[0]
  let lines = side.silhouette_edges(direction=v(1, 0, 0))
  inspect(lines.length(), content="2")
  assert_true(near(lines[0].length() + lines[1].length(), 40.0, tol=1.0e-5))
  // seen along Y the seam at +X is itself a silhouette line, left out
  inspect(side.silhouette_edges(direction=v(0, 1, 0)).length(), content="1")
  inspect(
    @topology.Face::make_rect(5, 5)
    .silhouette_edges(direction=v(1, 1, 1))
    .length(),
    content="0",
  )
  // seen from nearby the silhouette is a smaller circle, nearer the eye
  let near_edges = ball.silhouette_edges(eye=v(20, 0, 0))
  let total = near_edges.to_array().fold(init=0.0, (s, e) => s + e.length())
  assert_true(near(total, 2.0 * pi * 75.0.sqrt(), tol=1.0e-3))
  for e in near_edges {
    assert_true((e.position_at(0.5).x - 5.0).abs() < 1.0e-6)
  }
  inspect(
    failure(() => ball.silhouette_edges()),
    content="one of direction or eye must be given",
  )
  inspect(
    failure(() => ball.silhouette_edges(direction=v(1, 0, 0), eye=v(20, 0, 0))),
    content="one of direction or eye must be given",
  )
}

///|
test "silhouette: front facing ring" {
  let ring = @topology.Face::make_rect(10, 10)
    .sub([@topology.Face::make_rect(4, 4)])
    .faces()[0]
  let faces = @topology.ShapeList::new([ring])
  inspect(
    @topology.front_facing(faces, sil_along(0, 0, -1)).length(),
    content="1",
  )
  inspect(
    @topology.front_facing(faces, sil_along(0, 0, 1)).length(),
    content="0",
  )
}

///|
test "silhouette: a sphere seen just off its equator" {
  let sphere = @topology.Solid::make_sphere(10)
  for rise in [0.0, 0.005, 0.02, 0.035, 0.06] {
    let (area, _) = sil_front(sphere, sil_along(0, 1, rise))
    assert_true(near(area, sphere.area() / 2.0, tol=0.01))
  }
  // which is what a projection of what can be seen goes by
  let disc = @topology.Face::new(@topology.Wire::make_circle(3.0))
    .moved(@geometry.Location::rotation(x=90.0))
    .moved(@geometry.Location::new(position=v(0, -30, -0.6)))
  let landed = disc.project_to_shape(sphere, v(0, 1, 0.02), hit=Visible)
  inspect(landed.length(), content="1")
  assert_true(near(landed[0].area(), 28.94, tol=0.05))
}

///|
fn sil_stepped() -> @topology.Shape raise {
  let base = @topology.Solid::make_box(20, 20, 2).translate(v(-10, -10, -1))
  let step = @topology.Solid::make_box(4, 20, 6).translate(v(-2, -10, 1))
  base.add([step])
}

///|
test "silhouette: visible regions and curves" {
  let stepped = sil_stepped()
  let label = @topology.Face::make_rect(
    10,
    10,
    plane=@geometry.Plane::xy().offset(20.0),
  )
  let regions = @topology.visible_regions(label, stepped, v(0, 0, -1))
  let areas = regions.to_array().map(f => (f.area() * 1.0e6).round() / 1.0e6)
  inspect(areas.map(x => x.to_string()).join(","), content="40,30,30")
  assert_true(near(regions[0].center().z, 7.0))
  inspect(
    @topology.visible_regions(label, stepped, v(0, 0, 1)).length(),
    content="0",
  )
  // and through Face.project_to_shape
  let landed = label.project_to_shape(stepped, v(0, 0, -1), hit=Visible)
  inspect(landed.length(), content="3")
  let line = @topology.Wire::new([
    @topology.Edge::make_line(v(-5, 0, 20), v(5, 0, 20)),
  ])
  let wires = @topology.visible_curves(line, stepped, v(0, 0, -1))
  let lengths = wires.to_array().map(w => (w.length() * 1.0e6).round() / 1.0e6)
  lengths.sort()
  inspect(lengths.map(x => x.to_string()).join(","), content="3,3,4")
  inspect(
    @topology.visible_curves(line, stepped, v(0, 0, 1)).length(),
    content="0",
  )
  // and through Wire / Edge.project_to_shape
  let projected = line.project_to_shape(
    stepped,
    direction=v(0, 0, -1),
    hit=Visible,
  )
  inspect(projected.length(), content="3")
  let edges = line.edges()[0].project_to_shape(
    stepped,
    direction=v(0, 0, -1),
    hit=Visible,
  )
  inspect(edges.length(), content="3")
  inspect(
    failure(() => {
      line.project_to_shape(stepped, center=v(0, 0, 50), hit=Visible)
    }),
    content="Hit.VISIBLE needs a direction, not a center",
  )
}

///|
test "silhouette: on a plane" {
  let disc = @topology.silhouette_on_plane(
    @topology.Solid::make_sphere(10),
    @geometry.Plane::xy(),
  )
  inspect(disc.length(), content="1")
  assert_true(near(disc[0].area(), pi * 100.0, tol=1.0e-3))
  assert_true(disc[0].center().z.abs() < 1.0e-6)
  let below = @topology.silhouette_on_plane(
    @topology.Solid::make_sphere(10).translate(v(0, 0, -30)),
    @geometry.Plane::xy(),
  )
  assert_true(near(below[0].area(), pi * 100.0, tol=1.0e-3))
  assert_true(below[0].center().z.abs() < 1.0e-6)
  // a cone side-on: its silhouette lines coincide with its seam
  let cone = @topology.silhouette_on_plane(
    @topology.Solid::make_cone(10, 3, 15).translate(v(0, 0, -7.5)),
    @geometry.Plane::xz(),
  )
  assert_true(near(sil_area(cone.to_array()), 13.0 * 15.0, tol=1.0e-3))
  let pillars = @topology.Compound::new(
    [-7.0, 0.0, 7.0].map(x => {
      (
        @topology.Solid::make_box(4, 4, 10).translate(v(x - 2.0, -2, -5)) :
        &@topology.AnyShape)
    }),
  )
  inspect(
    @topology.silhouette_on_plane(pillars, @geometry.Plane::xy()).length(),
    content="3",
  )
  inspect(
    @topology.silhouette_on_plane(
      @topology.Face::make_rect(5, 5),
      @geometry.Plane::xy(),
    ).length(),
    content="0",
  )
}

///|
test "silhouette: shadows" {
  // a hemisphere's shadow straight down is a disc of its radius
  let dome = @topology.Solid::make_sphere(5).faces()[0]
  let screen = @topology.Face::make_rect(
    40,
    40,
    plane=@geometry.Plane::xy().offset(-20.0),
  )
  let shadow = @topology.face_shadow(dome, screen, v(0, 0, -1))
  assert_true(near(sil_area(shadow.to_array()), pi * 25.0, tol=1.0e-3))
  // a circle seen edge-on casts its diameter
  let circle = @topology.Edge::make_circle(2.0, plane=@geometry.Plane::xz())
  let edges = @topology.curve_shadow(circle, @geometry.Plane::xy(), v(0, 0, -1))
  inspect(edges.length(), content="1")
  assert_true(near(edges[0].length(), 4.0, tol=1.0e-6))
  // an arc on the plane's normal projects to itself, flattened
  let tilted = @topology.Edge::make_line(v(0, 0, 3), v(3, 4, 5))
  let flat = @topology.curve_shadow(tilted, @geometry.Plane::xy(), v(0, 0, -1))
  assert_true(near(flat[0].length(), 5.0))
  assert_true(flat[0].position_at(0.0).z.abs() < 1.0e-9)
  // a curve along the direction casts nothing
  let upright = @topology.Edge::make_line(v(1, 1, 0), v(1, 1, 5))
  inspect(
    @topology.curve_shadow(upright, @geometry.Plane::xy(), v(0, 0, -1)).length(),
    content="0",
  )
}

///|
test "silhouette: the history maps each face to its fragments" {
  let sphere = @topology.Solid::make_sphere(10)
  let (_, history) = @topology.split_by_silhouette(sphere, sil_along(0, 0, 1))
  let fragments = history.modified(sphere.faces()[0])
  inspect(fragments.length(), content="2")
}
