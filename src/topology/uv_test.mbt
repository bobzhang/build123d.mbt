// build123d's TestFace.test_axes_of_symmetry (test_face.py), the
// project_faces tests of test_projection.py that need no text, and the
// Edge / Wire rows of test_intersection.py's 2d and 3d matrices, read from
// the curve's side (build123d's Mixin1D._intersect delegates them).

///|
fn uv_rect(w : Double, h : Double) -> @topology.Face raise {
  @topology.Face::make_rect(w, h)
}

///|
fn uv_circle(
  r : Double,
  x~ : Double = 0.0,
  y~ : Double = 0.0,
) -> @topology.Face raise {
  @topology.Face::new(@topology.Wire::make_circle(r)).translate(v(x, y, 0))
}

///|
fn uv_cut(
  f : @topology.Face,
  holes : Array[@topology.Face],
) -> @topology.Face raise {
  f.sub(holes.map(h => (h : &@topology.AnyShape))).faces()[0]
}

///|
fn uv_rot_z(f : @topology.Face, angle : Double) -> @topology.Face raise {
  f.rotate(@geometry.Axis::z(), angle)
}

///|
fn uv_dir(angle : Double) -> @geometry.Vector {
  let a = angle * pi / 180.0
  v(@math.cos(a), @math.sin(a), 0)
}

///|
/// The face's axes of symmetry match the directions, in any order.
fn uv_axes_match(
  face : @topology.Face,
  dirs : Array[@geometry.Vector],
) -> Bool raise {
  let axes = face.axes_of_symmetry()
  if axes.length() != dirs.length() {
    return false
  }
  let cog = face.center()
  for a in axes {
    if !vec_near(a.position, cog.x, cog.y, cog.z) {
      return false
    }
    let d = a.direction
    if !dirs.iter().any(t => (d - t.normalized()).length() < 1.0e-5) {
      return false
    }
  }
  true
}

///|
test "uv: axes of symmetry" {
  let side = @topology.Solid::make_cylinder(1, 2)
    .faces()
    .filter_by_geom_type(Cylinder)[0]
  inspect(
    failure(() => side.axes_of_symmetry()),
    content="axes_of_symmetry only supports for planar faces",
  )
  let min_rect = uv_rect(1, 2).translate(v(0.5, 1, 0))
  let holed = uv_cut(min_rect, [uv_circle(0.2, x=0.5, y=0.75)])
  let polar = (r : Double, cx : Double, cy : Double) => {
    [0.0, 120.0, 240.0].map(a => {
      let d = uv_dir(a)
      uv_circle(r, x=cx + d.x, y=cy + d.y)
    })
  }
  let cases : Array[(@topology.Face, Array[@geometry.Vector])] = [
    (uv_rect(1, 1), [v(-1, 1, 0), v(-1, 0, 0), v(-1, -1, 0), v(0, -1, 0)]),
    (min_rect, [v(-1, 0, 0), v(0, -1, 0)]),
    (uv_rot_z(uv_rect(1, 2), 10), [uv_dir(190), uv_dir(280)]),
    (holed, [v(0, -1, 0)]),
    (uv_rot_z(holed, 10), [uv_dir(280)]),
    (
      @topology.Face::new(
        @topology.Wire::make_polygon([v(0, 0, 0), v(1, 0, 0), v(0, 0.5, 0)]),
      ),
      [],
    ),
    (
      uv_cut(uv_circle(2), [uv_rect(0.5, 0.5).translate(v(0.1, 0, 0))]),
      [v(1, 0, 0)],
    ),
    (
      uv_cut(uv_circle(2), [uv_rect(0.5, 0.5).translate(v(0.1, 0.1, 0))]),
      [v(1, 1, 0)],
    ),
    (uv_cut(uv_circle(2), polar(0.3, 0.1, 0.1)), []),
    (uv_cut(uv_circle(2), polar(0.3, 0.5, 0)), [v(1, 0, 0)]),
    (
      uv_cut(uv_circle(2), polar(0.3, 0, 0)),
      [uv_dir(0), uv_dir(120), uv_dir(240)],
    ),
    (
      uv_rot_z(@topology.Face::new(@topology.Wire::make_ellipse(1, 2)), 10),
      [uv_dir(10), uv_dir(100)],
    ),
  ]
  for i, case in cases {
    let (face, dirs) = case
    // the directions' signs follow the candidate order; compare up to sign
    // where build123d's test only checks the count
    let axes = face.axes_of_symmetry()
    assert_eq(axes.length(), dirs.length(), msg="shape \{i}")
    let cog = face.center()
    for a in axes {
      assert_true(vec_near(a.position, cog.x, cog.y, cog.z))
      assert_true(
        dirs
        .iter()
        .any(t => a.direction.cross(t.normalized()).length() < 1.0e-5),
        msg="shape \{i}: \{a.direction}",
      )
    }
  }
  assert_true(uv_axes_match(min_rect, [v(-1, 0, 0), v(0, -1, 0)]))
}

///|
test "uv: project faces along a path" {
  let squares = [1.0, 5.0].map(x => uv_rect(2, 2).translate(v(x, 0, 0)))
  // round the bore of a tube, whose centre is in front of the wall
  let tube = @topology.Solid::make_cylinder(20, 30).sub([
    @topology.Solid::make_cylinder(15, 30),
  ])
  let bore = @topology.Edge::make_circle(
    15,
    plane=@geometry.Plane::xy().offset(15.0),
  )
  let on_tube = match tube {
    Solid(s) => s.project_faces(squares, bore, start=0.1)
    Compound(c) => c.project_faces(squares, bore, start=0.1)
    _ => fail("unexpected tube")
  }
  inspect(on_tube.length(), content="2")
  for square in on_tube {
    let c = square.center()
    assert_true(near(v(c.x, c.y, 0).length(), 15.0, tol=0.1))
  }
  // round the hole of a torus
  let torus = @topology.Solid::make_torus(30, 8)
  for
    square in torus.project_faces(
      squares,
      @topology.Edge::make_circle(22),
      start=0.1,
    ) {
    assert_true(near(square.center().length(), 22.0, tol=0.1))
  }
  // along an edge two faces share, the normal is that of both
  let block = @topology.Solid::make_box(40, 40, 20)
  let rim = block.faces().sort_by(@geometry.Axis::z())[5]
    .edges()
    .sort_by(@geometry.Axis::y())[0]
  for square in block.project_faces(squares, rim, start=0.2) {
    inspect(square.faces().length(), content="2")
  }
  // a path off the shape still finds the surface beneath it
  let above = @topology.Edge::make_line(v(5, 20, 25), v(35, 20, 25))
  for square in block.project_faces(squares, above, start=0.2) {
    assert_true(near(square.center().z, 20.0, tol=1.0e-5))
    assert_true(near(square.area(), 4.0, tol=1.0e-5))
  }
  // two squares 10 apart, started near the end of a circle round a cylinder
  let cylinder = @topology.Solid::make_cylinder(10, 20)
  let circle = @topology.Wire::new([
    @topology.Edge::make_circle(10, plane=@geometry.Plane::xy().offset(10.0)),
  ])
  let squares = [1.0, 11.0].map(x => uv_rect(2, 2).translate(v(x, 0, 0)))
  let landed = cylinder.project_faces(squares, circle, start=0.9)
  inspect(landed.length(), content="2")
  let len = circle.length()
  let first = circle.position_at(0.9 + 1.0 / len)
  let second = circle.position_at(11.0 / len - 0.1)
  assert_true((landed[0].center() - first).length() < 0.1)
  assert_true((landed[1].center() - second).length() < 0.1)
}

///|
fn uv_kinds(items : @topology.ShapeList[@topology.Shape]) -> String {
  let names = items
    .to_array()
    .map(s => {
      match s {
        Vertex(_) => "Vertex"
        Edge(_) => "Edge"
        Wire(_) => "Wire"
        Face(_) => "Face"
        Shell(_) => "Shell"
        Solid(_) => "Solid"
        Compound(_) => "Compound"
      }
    })
  names.sort()
  names.join(",")
}

///|
test "uv: edges and wires intersect faces and solids" {
  let fc1 = uv_rect(5, 5)
  let fc3 = uv_rect(5, 5).rotate(@geometry.Axis::y(), 90)
  let fc4 = uv_rect(5, 5).rotate(@geometry.Axis::z(), 45)
  let ed1 = @topology.Edge::make_line(v(0, 0, 0), v(5, 0, 0))
  let ed3 = @topology.Edge::make_line(v(0, 0, 5), v(5, 0, 5))
  let ed4 = @topology.Edge::make_circle(
    2,
    plane=@geometry.Plane::new(origin=v(3, 1, 0)),
  )
  let wi4 = @topology.Wire::make_polygon(
    [v(0, 1, 0), v(2, -1, 0), v(3, -1, 0)],
    close=false,
  )
  let wi5 = @topology.Wire::make_polygon(
    [v(0, 1, 0), v(2, -1, 0), v(3, -1, 0), v(4, 1, 0)],
    close=false,
  )
  let wi6 = @topology.Wire::make_polygon(
    [v(0, 1, 1), v(2, -1, 1), v(4, 1, 1)],
    close=false,
  )
  let sl1 = @topology.Solid::make_box(2, 2, 2).translate(v(-1, -1, -1))
  // Edge with Face (shape_2d_matrix read from the edge)
  inspect(uv_kinds(ed3.intersect(fc1)), content="")
  inspect(uv_kinds(ed1.intersect(fc3.translate(v(1, 0, 0)))), content="Vertex")
  inspect(uv_kinds(ed1.intersect(fc1)), content="Edge")
  inspect(
    uv_kinds(ed4.intersect(fc3.translate(v(1.1, 0, 0)))),
    content="Vertex,Vertex",
  )
  inspect(uv_kinds(wi6.intersect(fc1)), content="")
  inspect(uv_kinds(wi4.intersect(fc3.translate(v(1, 0, 0)))), content="Vertex")
  inspect(
    uv_kinds(wi5.intersect(fc4.rotate(@geometry.Axis::x(), 90))),
    content="Vertex,Vertex",
  )
  // Edge and Wire with Solid (shape_3d_matrix)
  inspect(uv_kinds(ed3.intersect(sl1)), content="")
  inspect(uv_kinds(ed1.intersect(sl1)), content="Edge")
  inspect(uv_kinds(ed1.translate(v(0, 1, 1)).intersect(sl1)), content="Edge")
  inspect(
    uv_kinds(ed4.intersect(sl1.translate(v(2.1, 1, 0)))),
    content="Edge,Edge",
  )
  inspect(
    uv_kinds(ed4.intersect(sl1.translate(v(2.1, 1, -1)))),
    content="Edge,Edge",
  )
  inspect(uv_kinds(wi6.intersect(sl1.translate(v(2, 0.5, -1)))), content="")
  inspect(
    uv_kinds(wi6.intersect(sl1.translate(v(2, 0.5, 1)))),
    content="Edge,Edge",
  )
  inspect(
    uv_kinds(wi6.intersect(sl1.translate(v(2, 0.5, 2)))),
    content="Edge,Edge",
  )
  // the edge inside the box is the part that's kept
  let inside = ed1.intersect(sl1)
  guard inside[0] is Edge(e) else { fail("expected an edge") }
  assert_true(near(e.length(), 1.0))
  // Edge with a Compound distributes over its children
  let pair = @topology.Compound::new([sl1, sl1.translate(v(3, 0, 0))])
  inspect(uv_kinds(ed1.intersect(pair)), content="Edge,Edge")
}
