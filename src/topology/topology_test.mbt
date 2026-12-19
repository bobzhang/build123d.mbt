// Topology foundation tests. Expected values follow build123d's behaviour
// (tests/test_direct_api) for the same calls.

///|
fn near(a : Double, b : Double, tol~ : Double = 1.0e-6) -> Bool {
  (a - b).abs() <= tol
}

///|
fn vec_near(a : @geometry.Vector, x : Double, y : Double, z : Double) -> Bool {
  near(a.x, x) && near(a.y, y) && near(a.z, z)
}

///|
test "box topology and measures" {
  let b = @topology.Solid::make_box(1.0, 2.0, 3.0)
  assert_eq(b.faces().length(), 6)
  assert_eq(b.edges().length(), 12)
  assert_eq(b.vertices().length(), 8)
  assert_eq(b.wires().length(), 6)
  assert_eq(b.shells().length(), 1)
  assert_true(near(b.volume(), 6.0))
  assert_true(near(b.area(), 22.0))
  assert_true(vec_near(b.center(), 0.5, 1.0, 1.5))
  assert_true(b.is_valid())
  assert_eq(b.dim(), Some(3))
  let bb = b.bounding_box()
  assert_true(vec_near(bb.size, 1.0, 2.0, 3.0))
  inspect(b.shape_type(), content="Solid")
  inspect(b, content="Solid")
}

///|
test "selectors: group, filter, sort" {
  let b = @topology.Solid::make_box(1.0, 2.0, 3.0)
  let groups = b.faces().group_by(axis=@geometry.Axis::z())
  assert_eq(groups.length(), 3)
  assert_eq(groups.iter().map(g => g.length()).collect(), [1, 4, 1])
  assert_eq(groups.keys(), [0.0, 1.5, 3.0])
  assert_eq(b.faces().filter_by_axis(@geometry.Axis::z()).length(), 2)
  assert_eq(b.edges().filter_by_axis(@geometry.Axis::z()).length(), 4)
  assert_eq(b.faces().filter_by_plane(@geometry.Plane::xy()).length(), 2)
  assert_eq(b.edges().filter_by_geom_type(Line).length(), 12)
  let top = b.faces().sort_by(@geometry.Axis::z())[-1]
  assert_true(vec_near(top.center(), 0.5, 1.0, 3.0))
  let bottom = b.faces().sort_by(@geometry.Axis::z(), reverse=true)[-1]
  assert_true(vec_near(bottom.center(), 0.5, 1.0, 0.0))
  let mid = b.faces().filter_by_position(@geometry.Axis::z(), 1.0, 2.0)
  assert_eq(mid.length(), 4)
  let sides = b.faces() - groups[0] - groups[-1]
  assert_eq(sides.length(), 4)
  assert_eq((b.faces() & groups[1]).length(), 4)
  inspect(top.geom_type(), content="<GeomType.PLANE>")
  let big = b.faces().filter_by_value(f => f.area(), 6.0)
  assert_eq(big.length(), 2)
}

///|
test "edges and wires: positions" {
  let b = @topology.Solid::make_box(1.0, 2.0, 3.0)
  let zedge = b
    .edges()
    .filter_by_axis(@geometry.Axis::z())
    .sort_by(@geometry.Axis::x())[0]
  assert_true(near(zedge.length(), 3.0))
  assert_true(near(zedge.center().z, 1.5))
  let top_wire = b.faces().sort_by(@geometry.Axis::z())[-1].wire()
  assert_true(near(top_wire.length(), 6.0))
  assert_eq(top_wire.edges().length(), 4)
  // walking the wire visits connected edges in order
  let edges = top_wire.edges()
  for i in 0..<(edges.length() - 1) {
    let shared = edges[i].vertices() & edges[i + 1].vertices()
    assert_eq(shared.length(), 1)
  }
}

///|
test "primitives" {
  let pi = @math.PI
  let c = @topology.Solid::make_cylinder(2.0, 5.0)
  assert_true(near(c.volume(), pi * 4.0 * 5.0, tol=1.0e-6))
  assert_eq(c.faces().length(), 3)
  let cyl_face = c.faces().filter_by_geom_type(Cylinder)[0]
  let axis = cyl_face.axis_of_rotation().unwrap()
  assert_true(axis.is_parallel(@geometry.Axis::z()))
  assert_eq(c.faces().filter_by_axis(@geometry.Axis::z()).length(), 3)
  let s = @topology.Solid::make_sphere(1.0)
  assert_true(near(s.volume(), 4.0 / 3.0 * pi, tol=1.0e-6))
  let cone = @topology.Solid::make_cone(2.0, 0.0, 3.0)
  assert_true(near(cone.volume(), pi * 4.0 * 3.0 / 3.0, tol=1.0e-6))
  let t = @topology.Solid::make_torus(5.0, 1.0)
  assert_true(near(t.volume(), 2.0 * pi * pi * 5.0, tol=1.0e-6))
  let half = @topology.Solid::make_cylinder(1.0, 1.0, angle=180.0)
  assert_true(near(half.volume(), pi / 2.0, tol=1.0e-6))
  let w = @topology.Solid::make_wedge(1.0, 1.0, 1.0, 0.0, 0.0, 0.5, 1.0)
  assert_true(w.is_valid())
  let on_plane = @topology.Solid::make_box(
    1.0,
    1.0,
    1.0,
    plane=@geometry.Plane::xy().offset(10.0),
  )
  assert_true(near(on_plane.center().z, 10.5))
}

///|
test "booleans" {
  let a = @topology.Solid::make_box(2.0, 2.0, 2.0)
  let b = @topology.Solid::make_box(2.0, 2.0, 2.0).translate(
    @geometry.Vector::new(1.0, 0.0, 0.0),
  )
  let fused = a.fuse([b])
  assert_true(near(fused.volume(), 12.0))
  // cleaning merges the coplanar faces
  assert_eq(fused.faces().length(), 6)
  inspect(fused.shape_type(), content="Solid")
  let cut = a.cut([b])
  assert_true(near(cut.volume(), 4.0))
  let added = a.add([b])
  assert_true(near(added.volume(), 12.0))
  let subtracted = a.sub([b])
  assert_true(near(subtracted.volume(), 4.0))
  // two disjoint solids fuse into a compound of both
  let far = @topology.Solid::make_box(1.0, 1.0, 1.0).translate(
    @geometry.Vector::new(10.0, 0.0, 0.0),
  )
  let both = a.fuse([far])
  inspect(both.shape_type(), content="Compound")
  assert_eq(both.solids().length(), 2)
  assert_true(near(both.volume(), 9.0))
  // a face can't be subtracted from... the other way round
  let face = a.faces()[0]
  let r = try a.sub([face]) catch {
    e => Err(e)
  } noraise {
    s => Ok(s)
  }
  assert_true(r is Err(_))
}

///|
test "fillet and chamfer" {
  let b = @topology.Solid::make_box(10.0, 10.0, 10.0)
  let filleted = b.fillet(
    1.0,
    b.edges().filter_by_axis(@geometry.Axis::z()).to_array(),
  )
  assert_true(filleted.volume() < 1000.0)
  assert_eq(filleted.faces().length(), 10)
  let chamfered = b.chamfer(1.0, b.edges().group_by()[-1].to_array())
  assert_true(
    near(chamfered.volume(), 1000.0 - 4.0 * 10.0 * 0.5 + 4.0 / 3.0, tol=1.0e-6),
  )
  let r = try b.fillet(20.0, b.edges().to_array()) catch {
    e => Err(e)
  } noraise {
    s => Ok(s)
  }
  assert_true(r is Err(_))
}

///|
test "placement" {
  let b = @topology.Solid::make_box(1.0, 1.0, 1.0)
  let moved = b.moved(@geometry.Location::pos(x=5.0))
  assert_true(vec_near(moved.center(), 5.5, 0.5, 0.5))
  assert_true(vec_near(b.center(), 0.5, 0.5, 0.5))
  assert_true(vec_near(moved.position(), 5.0, 0.0, 0.0))
  let rotated = b.rotate(@geometry.Axis::z(), 90.0)
  assert_true(vec_near(rotated.center(), -0.5, 0.5, 0.5))
  let mirrored = b.mirror(mirror_plane=@geometry.Plane::yz())
  assert_true(vec_near(mirrored.center(), -0.5, 0.5, 0.5))
  let scaled = b.scale(2.0)
  assert_true(near(scaled.volume(), 8.0))
  let c = @topology.Solid::make_box(1.0, 1.0, 1.0)
  c.move_by(@geometry.Location::pos(z=3.0)) |> ignore
  assert_true(vec_near(c.center(), 0.5, 0.5, 3.5))
  c.locate(@geometry.Location::pos(y=1.0)) |> ignore
  assert_true(vec_near(c.center(), 0.5, 1.5, 0.5))
  // the identity location round-trips exactly
  let loc = b.location()
  inspect(loc.repr(), content="Location((0, 0, 0), (0, 0, 0))")
}

///|
test "distance" {
  let a = @topology.Solid::make_box(1.0, 1.0, 1.0)
  let b = @topology.Solid::make_box(1.0, 1.0, 1.0).translate(
    @geometry.Vector::new(3.0, 0.0, 0.0),
  )
  assert_true(near(a.distance_to(b), 2.0))
  assert_true(
    near(a.distance_to_point(@geometry.Vector::new(0.5, 0.5, 5.0)), 4.0),
  )
  let (p1, p2) = a.closest_points(b)
  assert_true(near(p1.x, 1.0) && near(p2.x, 3.0))
}

///|
test "vertices" {
  let v = @topology.Vertex::new(1.0, 2.0, 3.0)
  inspect(v, content="Vertex(1.0, 2.0, 3.0)")
  inspect(
    v.add(@geometry.Vector::new(1.0, 1.0, 1.0)),
    content="Vertex(2.0, 3.0, 4.0)",
  )
  assert_eq(v.to_tuple(), (1.0, 2.0, 3.0))
  assert_true(vec_near(v.center(), 1.0, 2.0, 3.0))
}

///|
test "equality, hashing, topo parents" {
  let b = @topology.Solid::make_box(1.0, 1.0, 1.0)
  let f1 = b.faces()[0]
  let f2 = b.faces()[0]
  assert_true(f1.as_shape() == f2.as_shape())
  assert_eq(f1.hash_code(), f2.hash_code())
  assert_true(f1.as_shape() != b.faces()[1].as_shape())
  assert_true(f1.topo_parent().unwrap() == b.as_shape())
  b.set_label("part")
  inspect(b, content="Solid(part)")
}

///|
test "empty shapes" {
  let e = @topology.Compound::empty()
  assert_true(e.is_empty())
  assert_eq(e.faces().length(), 0)
  assert_true(e.bounding_box().is_empty())
  inspect(e, content="Compound()")
  let b = @topology.Solid::make_box(1.0, 1.0, 1.0)
  assert_true(near(b.fuse([e]).volume(), 1.0))
}

///|
test "compound" {
  let a = @topology.Solid::make_box(1.0, 1.0, 1.0)
  let b = @topology.Solid::make_box(1.0, 1.0, 1.0).translate(
    @geometry.Vector::new(2.0, 0.0, 0.0),
  )
  let c = @topology.Compound::new([a, b])
  assert_eq(c.children().length(), 2)
  assert_eq(c.solids().length(), 2)
  assert_true(near(c.volume(), 2.0))
  assert_true(vec_near(c.center(), 1.5, 0.5, 0.5))
  assert_eq(c.dim(), Some(3))
}

///|
test "export" {
  let b = @topology.Solid::make_box(1.0, 1.0, 1.0)
  @topology.export_step(b, "_build/b123d_test.step")
  @topology.export_stl(b, "_build/b123d_test.stl")
}

///|
test "tessellate" {
  let b = @topology.Solid::make_box(1.0, 2.0, 3.0)
  let (vertices, triangles) = b.tessellate(1.0e-3)
  // each face of a box is two triangles over its four corners
  assert_eq(vertices.length(), 24)
  assert_eq(triangles.length(), 12)
  // triangles wind outwards: their normals point away from the centre
  let c = b.center()
  for t in triangles {
    let (i, j, k) = t
    let n = (vertices[j] - vertices[i]).cross(vertices[k] - vertices[i])
    assert_true(n.dot(vertices[i] - c) > 0.0)
  }
  assert_eq(b.edge_polylines(1.0e-3).length(), 12)
  let s = @topology.Solid::make_sphere(1.0)
  let (sv, st) = s.tessellate(1.0e-2)
  assert_true(sv.length() > 50 && st.length() > 50)
}
