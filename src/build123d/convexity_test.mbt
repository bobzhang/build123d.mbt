// build123d's convexity and interior_point tests (test_face.py,
// test_vertex.py).

///|
fn count_kinds(
  vertices : @topology.ShapeList[@topology.Vertex],
  kind : @enums.Convexity,
) -> Int32 raise {
  vertices.filter_by_convexity(kind).length()
}

///|
fn ell() -> @topology.Face raise {
  let outline = @build123d.Rectangle(10, 10, align=Some((Min, Min))).sub(
    @build123d.Rectangle(5, 5, align=Some((Min, Min))).at(
      @build123d.Pos(x=5, y=5),
    ),
  )
  @topology.Face::new(outline.faces()[0].outer_wire())
}

///|
test "Face.convexity by surface" {
  assert_true(
    @build123d.Box(1, 1, 1).faces().to_array().all(f => f.convexity() == Smooth),
  )
  let boss = @build123d.Cylinder(3, 5).faces().filter_by_geom_type(Cylinder)[0]
  assert_eq(boss.convexity(), Convex)
  let hole = @build123d.Box(10, 10, 5)
    .sub(@build123d.Cylinder(2, 10))
    .faces()
    .filter_by_geom_type(Cylinder)[0]
  assert_eq(hole.convexity(), Concave)
  assert_eq(@build123d.Sphere(5).faces()[0].convexity(), Convex)
  let cavity = @build123d.Box(20, 20, 20)
    .sub(@build123d.Sphere(5))
    .faces()
    .filter_by_geom_type(Sphere)[0]
  assert_eq(cavity.convexity(), Concave)
  // the inner half of a torus bends the other way to the outer half
  assert_eq(@build123d.Torus(10, 3).faces()[0].convexity(), Saddle)
  assert_true(boss.is_circular_convex() && hole.is_circular_concave())
}

///|
test "Face.convexity of an open box's fillets" {
  let open_box = @build123d.BuildPart(b => {
    b.add(@build123d.Box(20, 20, 5))
    let top = b.faces().sort_by(@geometry.Axis::z())[-1]
    ignore(b.offset(-2, openings=[top]))
    ignore(b.fillet(b.edges().to_array(), 0.5))
  })
  let faces = open_box.faces()
  assert_eq(faces.filter_by(f => f.is_circular_convex()).length(), 24)
  assert_eq(faces.filter_by(f => f.is_circular_concave()).length(), 12)
  // where the rim fillet blends into an inside corner fillet the patch
  // curves both ways
  let blends = faces.filter_by_convexity(Saddle)
  assert_eq(blends.length(), 4)
  assert_true(blends.to_array().all(f => f.geom_type() == Torus))
}

///|
test "Vertex.convexity: corners of a face" {
  let face = ell()
  assert_eq(count_kinds(face.vertices(), Concave), 1)
  assert_eq(count_kinds(face.vertices(), Convex), 5)
  let inner = face.vertices().filter_by_convexity(Concave)[0]
  assert_true(at(inner.to_vector(), 5, 5, 0))
  // an inner wire's corners turn the other way
  let plate = @topology.Face::make_rect(20, 20)
  let holed = plate
    .sub([
      @topology.Solid::make_box(
        4,
        4,
        4,
        plane=@geometry.Plane::new(origin=@geometry.Vector::new(-2, -2, -2)),
      ),
    ])
    .faces()[0]
  assert_eq(count_kinds(holed.vertices(), Concave), 4)
  assert_eq(count_kinds(holed.vertices(), Convex), 4)
}

///|
test "Vertex.convexity: a corner on a curved face" {
  let tube = @topology.Solid::make_cylinder(5, 10)
    .faces()
    .filter_by_geom_type(Cylinder)[0]
  let bitten = tube
    .sub([
      @topology.Solid::make_box(
        4,
        4,
        4,
        plane=@geometry.Plane::new(origin=@geometry.Vector::new(3, -2, 8)),
      ),
    ])
    .faces()[0]
  let concave = bitten.vertices().filter_by_convexity(Concave)
  assert_eq(concave.length(), 2)
  assert_true(concave.to_array().all(v => close(v.to_vector().z, 8.0)))
  // a seam vertex has no single corner in the face's parameters
  let seam = tube.vertices().sort_by(@geometry.Axis::z())[-1]
  let message = try seam.convexity() catch {
    e => "\{e}"
  } noraise {
    _ => ""
  }
  assert_true(message.contains("expected 2"))
}

///|
test "Vertex.convexity: a straight boundary is smooth" {
  let v = @geometry.Vector::new
  let corners = [v(0, 0, 0), v(5, 0, 0), v(10, 0, 0), v(10, 10, 0), v(0, 10, 0)]
  let face = @topology.Face::new(@topology.Wire::make_polygon(corners))
  let middle = face
    .vertices()
    .to_array()
    .filter(p => (p.to_vector() - v(5, 0, 0)).length() < 1.0e-6)[0]
  assert_eq(middle.convexity(), Smooth)
  assert_eq(count_kinds(face.vertices(), Convex), 4)
}

///|
test "Vertex.convexity: vertices of solids" {
  let box = @topology.Solid::make_box(10, 10, 10)
  let top = box.faces().sort_by(@geometry.Axis::z())[-1]
  assert_eq(top.vertices()[0].convexity(), Convex)
  assert_eq(top.edges()[0].vertices()[0].convexity(), Convex)
  assert_true(box.vertices().to_array().all(p => p.convexity() == Convex))
  let pocket = @build123d.Box(20, 20, 10).sub(
    @build123d.Box(10, 10, 10).at(@build123d.Pos(z=5)),
  )
  assert_eq(count_kinds(pocket.vertices(), Convex), 8)
  assert_eq(count_kinds(pocket.vertices(), Concave), 4)
  assert_eq(count_kinds(pocket.vertices(), Saddle), 4)
  assert_true(
    pocket
    .vertices()
    .filter_by_convexity(Saddle)
    .to_array()
    .all(p => close(p.to_vector().z, 5.0)),
  )
}

///|
test "Vertex.convexity: the inner corner of a cross is a saddle" {
  let cross = @build123d.Rectangle(8, 2)
    .add(@build123d.Rectangle(2, 8))
    .extrude(amount=2)
  assert_eq(count_kinds(cross.vertices(), Convex), 16)
  assert_eq(count_kinds(cross.vertices(), Saddle), 8)
  // on the top face alone those corners are concave
  let top = cross.faces().sort_by(@geometry.Axis::z())[-1]
  assert_eq(count_kinds(top.vertices(), Concave), 4)
  let moved = cross.at(@build123d.Pos(x=10))
  assert_eq(count_kinds(moved.vertices(), Saddle), 8)
}

///|
test "Vertex.convexity: sketches and lone vertices" {
  let outline = @build123d.Rectangle(10, 10, align=Some((Min, Min))).sub(
    @build123d.Rectangle(5, 5, align=Some((Min, Min))).at(
      @build123d.Pos(x=5, y=5),
    ),
  )
  let via_sketch = outline.vertices().filter_by_convexity(Concave)
  let via_face = outline.faces()[0].vertices().filter_by_convexity(Concave)
  assert_eq(via_sketch.length(), 1)
  assert_true(via_sketch[0].is_same(via_face[0]))
  let lone = @topology.Vertex::new(1, 2, 3)
  let message = try lone.convexity() catch {
    e => "\{e}"
  } noraise {
    _ => ""
  }
  assert_true(message.contains("not selected from a shape"))
  let empty = try @topology.Face::make_rect(1, 1).convexity() catch {
    e => "\{e}"
  } noraise {
    _ => "no error"
  }
  assert_eq(empty, "no error")
}

///|
test "Face.interior_point" {
  let square = @topology.Face::make_rect(10, 10)
  assert_true(at(square.interior_point(), 0, 0, 0))
  // the centre of a ring is in its hole
  let ring = @build123d.Rectangle(10, 10)
    .sub(@build123d.Rectangle(4, 4))
    .faces()[0]
  assert_false(ring.is_inside(ring.center()))
  assert_true(ring.is_inside(ring.interior_point()))
  // and of a crescent off to its concave side
  let crescent = @build123d.Circle(10)
    .sub(@build123d.Circle(8).at(@build123d.Pos(x=5)))
    .faces()[0]
  assert_true(crescent.is_inside(crescent.interior_point()))
  // a curved face whose parameter range is cut away at its centre
  let top = @build123d.Box(10, 10, 10)
    .sub(@build123d.Cylinder(2, 20))
    .faces()
    .sort_by(@geometry.Axis::z())[-1]
  assert_true(top.is_inside(top.interior_point()))
  let side = @build123d.Cylinder(5, 10).faces().filter_by_geom_type(Cylinder)[0]
  assert_true(side.is_inside(side.interior_point()))
  let sliver = @topology.Face::make_rect(10, 0.001)
  assert_true(sliver.is_inside(sliver.interior_point()))
}
