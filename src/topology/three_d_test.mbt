// Shape-level operations, Mixin3D, Solid, Compound and Vertex extras,
// ported from build123d's test_shape.py, test_mixin3_d.py, test_solid.py,
// test_compound.py and test_vertex.py with their expected values.

///|
fn at(x : Double, y : Double, z : Double) -> @geometry.Plane raise {
  @geometry.Plane::new(origin=v(x, y, z))
}

///|
/// build123d's centred `Box(l, w, h)`.
fn centred_box(l : Double, w : Double, h : Double) -> @topology.Solid raise {
  @topology.Solid::make_box(l, w, h, plane=at(-l / 2, -w / 2, -h / 2))
}

///|
fn total_volume(shapes : @topology.ShapeList[@topology.Shape]) -> Double {
  shapes.iter().fold(init=0.0, (sum, s) => sum + s.volume())
}

///|
fn edge_length(s : @topology.Shape) -> Double {
  match s {
    Edge(e) => e.length()
    Wire(w) => w.length()
    _ => -1.0
  }
}

// --- intersect and &

///|
test "intersect: axis through a box gives its entry and exit points" {
  let box = @topology.Solid::make_box(1, 1, 1)
  let axis = @geometry.Axis::new(v(0.5, 0.5, 4), v(0, 0, -1))
  let found = box.intersect_geometry([Ax(axis)])
  let points = found.vertices().sort_by(@geometry.Axis::z())
  assert_eq(points.length(), 2)
  assert_true(vec_near(points[0].to_vector(), 0.5, 0.5, 0))
  assert_true(vec_near(points[1].to_vector(), 0.5, 0.5, 1))
  // the segment inside the box
  let edges = found.to_array().filter(s => s is Edge(_))
  assert_eq(edges.length(), 1)
  assert_true(near(edge_length(edges[0]), 1.0))
}

///|
test "intersect: an empty shape gives nothing" {
  let box = @topology.Solid::make_box(1, 2, 3)
  let zero = @topology.Compound::empty()
  assert_eq(box.intersect([zero]).length(), 0)
  assert_eq(zero.intersect([box]).length(), 0)
  assert_eq(
    centred_box(1, 2, 3).split_all([ByPlane(@geometry.Plane::xy())]).length(),
    2,
  )
  assert_eq(zero.split_all([ByPlane(@geometry.Plane::xy())]).length(), 0)
}

///|
test "intersect: solids, chained and with faces" {
  let a = @topology.Solid::make_box(2, 2, 2)
  let b = @topology.Solid::make_box(2, 2, 2, plane=at(1, 1, 1))
  let common = a.intersect([b])
  assert_eq(common.length(), 1)
  assert_true(near(common[0].volume(), 1.0))
  // a ∩ b ∩ c
  let c = @topology.Solid::make_box(2, 2, 2, plane=at(1.5, 1, 1))
  assert_true(near(total_volume(a.intersect([b, c])), 0.5))
  // a face through the box gives the face's part inside it
  let face = @topology.Face::make_rect(
    10,
    10,
    plane=@geometry.Plane::xy().offset(1),
  )
  let inside = a.intersect([face])
  assert_eq(inside.length(), 1)
  assert_true(near(inside[0].area(), 4.0))
  // two crossing lines meet at a point
  let l1 = @topology.Edge::make_line(v(-1, 0, 0), v(1, 0, 0))
  let l2 = @topology.Edge::make_line(v(0, -1, 0), v(0, 1, 0))
  let crossing = ShapeOps::intersect(l1, [l2])
  assert_eq(crossing.length(), 1)
  assert_true(crossing[0] is Vertex(_))
  assert_true(vec_near(crossing[0].center(), 0, 0, 0))
  // two faces cross along a line
  let xz = @topology.Face::make_rect(4, 4, plane=@geometry.Plane::xz())
  let xy = @topology.Face::make_rect(4, 4)
  let line = xy.intersect([xz])
  assert_eq(line.length(), 1)
  assert_true(near(edge_length(line[0]), 4.0))
  // a plane cuts an edge at a point
  let edge = @topology.Edge::make_line(v(0, 0, -1), v(0, 0, 1))
  let pierce = edge.intersect_geometry([Pln(@geometry.Plane::xy())])
  assert_eq(pierce.length(), 1)
  assert_true(vec_near(pierce[0].center(), 0, 0, 0))
}

///|
test "intersect: a vertex is kept where it lies on the other shape" {
  let vertex = @topology.Vertex::new(1, 2, 0)
  assert_eq(vertex.intersect([@topology.Face::make_rect(5, 5)]).length(), 1)
  assert_eq(vertex.intersect([@topology.Face::make_rect(1, 1)]).length(), 0)
  assert_eq(vertex.intersect_geometry([Pln(@geometry.Plane::xy())]).length(), 1)
  assert_eq(
    vertex
    .intersect_geometry([Ax(@geometry.Axis::new(v(0, 2, 0), v(1, 0, 0)))])
    .length(),
    1,
  )
  let box = @topology.Solid::make_box(2, 3, 1)
  assert_eq(box.intersect([vertex]).length(), 1)
}

///|
test "intersect: include_touched finds faces where boxes touch" {
  let a = @topology.Solid::make_box(1, 1, 1)
  let b = @topology.Solid::make_box(1, 1, 1, plane=at(1, 0, 0))
  assert_eq(a.intersect([b]).length(), 0)
  let touching = a.intersect([b], include_touched=true)
  assert_eq(touching.length(), 1)
  assert_true(touching[0] is Face(_))
  assert_true(near(touching[0].area(), 1.0))
  // touch alone, and an edge contact
  assert_eq(a.touch(b).length(), 1)
  let c = @topology.Solid::make_box(1, 1, 1, plane=at(1, 1, 0))
  let edge_contact = a.touch(c)
  assert_eq(edge_contact.length(), 1)
  assert_true(near(edge_length(edge_contact[0]), 1.0))
  let d = @topology.Solid::make_box(1, 1, 1, plane=at(1, 1, 1))
  let corner = a.touch(d)
  assert_eq(corner.length(), 1)
  assert_true(vec_near(corner[0].center(), 1, 1, 1))
}

///|
test "common: the & operator" {
  let a = @topology.Solid::make_box(2, 2, 2)
  let b = @topology.Solid::make_box(2, 2, 2, plane=at(1, 0, 0))
  let both = a.common([b])
  assert_true(both is Solid(_))
  assert_true(near(both.volume(), 4.0))
  // no overlap: the empty shape, a Compound for a Compound
  let left = @topology.Compound::new([@topology.Solid::make_box(1, 1, 1)])
  let right = @topology.Compound::new([
    @topology.Solid::make_box(1, 1, 1, plane=at(10, 0, 0)),
  ])
  let none = left.common([right])
  assert_true(none is Compound(_))
  assert_true(none.is_empty())
  let far = @topology.Solid::make_box(1, 1, 1, plane=at(10, 0, 0))
  assert_true(a.common([far]).is_empty())
}

///|
test "intersect: a bar through two blocks" {
  let bar = @topology.Solid::make_box(10, 1, 1)
  let blocks = @topology.Compound::new([
    @topology.Solid::make_box(2, 2, 2, plane=at(1, -0.5, -0.5)),
    @topology.Solid::make_box(2, 2, 2, plane=at(6, -0.5, -0.5)),
  ])
  let found = bar.intersect([blocks])
  assert_eq(found.solids().length(), 2)
  assert_true(near(total_volume(found), 4.0))
}

// --- split

///|
test "split: by a plane, top and bottom" {
  let shape = centred_box(1, 1, 1).cut([
    centred_box(1, 0.5, 0.5).translate(v(0, 0, -0.25)),
  ])
  let bottom = shape.split(ByPlane(@geometry.Plane::xy()), keep=Bottom)
  assert_eq(bottom.length(), 2)
  assert_true(near(total_volume(bottom), 0.25, tol=1.0e-5))
  let top = shape.split(ByPlane(@geometry.Plane::xy()), keep=Top)
  assert_eq(top.length(), 1)
  assert_true(top[0] is Solid(_))
  assert_true(near(top[0].volume(), 0.5, tol=1.0e-5))
  // by a sphere's face
  let cone = @topology.Solid::make_cone(
    1,
    0.5,
    2,
    plane=@geometry.Plane::yz().offset(10),
  )
  let tool = @topology.Solid::make_sphere(11)
    .rotate(@geometry.Axis::z(), 90)
    .face()
  let piece = total_volume(cone.split(ByFace(tool), keep=Top))
  assert_true(piece < cone.volume())
  assert_true(piece > 0.0)
}

///|
test "split: by shells, both sides and all pieces" {
  let box = @topology.Solid::make_box(1, 1, 1)
  let tool = @topology.Shell::extrude(
    @topology.Wire::make_circle(1.0),
    v(0, 0, 1),
  )
  let (top, bottom) = box.split_both(ByShell(tool))
  assert_true(total_volume(top) > total_volume(bottom))
  let box = @topology.Solid::make_box(5, 5, 1)
  let tool = @topology.Shell::extrude(
    @topology.Wire::make_rect(4, 4),
    v(0, 0, 1),
  )
  assert_true(
    near(total_volume(box.split(ByShell(tool))), 25.0 - 4.0, tol=1.0e-5),
  )
  let all = centred_box(1, 1, 1).split(ByPlane(@geometry.Plane::xy()), keep=All)
  assert_eq(all.length(), 2)
}

///|
test "split: shells and wires are reassembled" {
  let shell = centred_box(10, 10, 10).shell()
  let top = shell.split(ByPlane(@geometry.Plane::xy()))
  assert_eq(top.length(), 1)
  assert_true(top[0] is Shell(_))
  assert_eq(top[0].faces().length(), 5)
  assert_true(near(top[0].bounding_box().min.z, 0, tol=1.0e-5))
  let (top, bottom) = shell.split_both(ByPlane(@geometry.Plane::xy()))
  assert_eq(bottom[0].faces().length(), 5)
  assert_true(near(bottom[0].bounding_box().max.z, 0, tol=1.0e-5))
  assert_true(near(top[0].area() + bottom[0].area(), shell.area(), tol=1.0e-5))
  let by_face = shell.split(ByFace(@topology.Face::make_rect(20, 20)))
  assert_eq(by_face[0].faces().length(), 5)
  // Plane.XZ's normal points to -Y, so its top is the -Y side
  let wire = @topology.Wire::make_rect(10, 10)
  let top = wire.split(ByPlane(@geometry.Plane::xz()))
  assert_eq(top.length(), 1)
  assert_true(top[0] is Wire(_))
  assert_eq(top[0].edges().length(), 3)
  assert_true(near(top[0].bounding_box().max.y, 0, tol=1.0e-5))
  let (top, bottom) = wire.split_both(ByPlane(@geometry.Plane::xz()))
  assert_true(
    near(
      edge_length(top[0]) + edge_length(bottom[0]),
      wire.length(),
      tol=1.0e-5,
    ),
  )
  let u_wire = @topology.Wire::make_polygon(
    [v(-5, 5, 0), v(-5, -5, 0), v(5, -5, 0), v(5, 5, 0)],
    close=false,
  )
  assert_eq(u_wire.split(ByPlane(@geometry.Plane::xz()))[0].edges().length(), 3)
  let bottom = u_wire.split(ByPlane(@geometry.Plane::xz()), keep=Bottom)
  assert_eq(bottom.length(), 2)
  assert_true(bottom.iter().all(p => p is Wire(_)))
}

///|
test "split: an edge by a shell" {
  let edge = @topology.Edge::make_line(v(-5, 0, 0), v(5, 0, 0))
  let tool = @topology.Shell::extrude(
    @topology.Wire::make_rect(4, 4),
    v(0, 0, 1),
  )
  let top = edge.split(ByShell(tool))
  assert_eq(top.length(), 2)
  assert_true(near(edge_length(top[0]), 3.0, tol=1.0e-5))
}

///|
test "split: several tools" {
  let pieces = centred_box(2, 2, 2).split_all([
    ByPlane(@geometry.Plane::xy()),
    ByPlane(@geometry.Plane::yz()),
    ByPlane(@geometry.Plane::xz()),
  ])
  assert_eq(pieces.length(), 8)
  assert_true(pieces.iter().all(p => near(p.volume(), 1.0, tol=1.0e-5)))
  let far_box = centred_box(2, 2, 2).translate(v(100, 50, 20))
  let pieces = far_box.split_all([
    ByPlane(@geometry.Plane::xy().offset(20)),
    ByPlane(@geometry.Plane::yz().offset(100)),
  ])
  assert_eq(pieces.length(), 4)
  assert_true(near(total_volume(pieces), 8.0, tol=1.0e-5))
  // crossing faces seal off a quadrant together
  let horizontal = @topology.Face::make_rect(4, 6).translate(v(1, 0, 0))
  let vertical = @topology.Face::make_rect(6, 4, plane=@geometry.Plane::yz()).translate(
    v(0, 0, 1),
  )
  let pieces = centred_box(4, 4, 4).split_all([
    ByFace(horizontal),
    ByFace(vertical),
  ])
  assert_eq(pieces.length(), 2)
  let volumes = pieces.to_array().map(p => p.volume())
  volumes.sort()
  assert_true(near(volumes[0], 16.0, tol=1.0e-5))
  assert_true(near(volumes[1], 48.0, tol=1.0e-5))
  let edge = @topology.Edge::make_line(v(-2, 0, 0), v(2, 0, 0))
  let lengths = edge
    .split_all([
      ByPlane(@geometry.Plane::yz()),
      ByPlane(@geometry.Plane::yz().offset(1)),
    ])
    .to_array()
    .map(edge_length)
  lengths.sort()
  assert_eq(lengths.length(), 3)
  assert_true(near(lengths[2], 2.0, tol=1.0e-5))
}

///|
test "split: errors" {
  let box = centred_box(1, 1, 1)
  inspect(
    failure(() => box.split(ByPlane(@geometry.Plane::xy()), keep=Inside)),
    content="Keep.INSIDE is invalid",
  )
  inspect(
    failure(() => box.split(ByPlane(@geometry.Plane::xy()), keep=Outside)),
    content="Keep.OUTSIDE is invalid",
  )
  inspect(
    failure(() => box.split_all([])),
    content="Can't split without a tool",
  )
  inspect(
    failure(() => box.split(ByPlane(@geometry.Plane::xy()), keep=Both)),
    content="Keep.BOTH gives two sides: use split_both",
  )
  inspect(
    failure(() => {
      box
      .split_all([
        ByPlane(@geometry.Plane::xy()),
        ByPlane(@geometry.Plane::yz()),
      ])
      .length()
    }),
    content="",
  )
  inspect(
    failure(() => {
      @topology.Vertex::new(0, 0, 0).split(ByPlane(@geometry.Plane::xy()))
    }),
    content="Vertices cannot be split.",
  )
  assert_true(
    near(
      box.split_all([ByPlane(@geometry.Plane::xy())])[0].volume() +
      box.split_all([ByPlane(@geometry.Plane::xy())])[1].volume(),
      1.0,
    ),
  )
}

// --- axis queries, sections

///|
test "faces_intersected_by_axis and find_intersection_points" {
  let box = @topology.Solid::make_box(1, 1, 1, plane=at(0, 0, 1))
  let hit = box.faces_intersected_by_axis(@geometry.Axis::z())
  let faces = box.faces().sort_by(@geometry.Axis::z())
  assert_eq(hit.length(), 2)
  assert_true(hit.iter().any(f => f.is_same(faces[0])))
  assert_true(hit.iter().any(f => f.is_same(faces[faces.length() - 1])))
  let cube = @topology.Solid::make_box(1, 1, 1)
  let points = cube.find_intersection_points(
    @geometry.Axis::new(v(0.5, 0.5, 4), v(0, 0, -1)),
  )
  assert_eq(points.length(), 2)
  assert_true(vec_near(points[0].0, 0.5, 0.5, 1))
  assert_true(vec_near(points[1].0, 0.5, 0.5, 0))
  assert_true(vec_near(points[0].1, 0, 0, 1))
}

///|
test "ocp_section" {
  let (verts, edges) = @topology.Vertex::new(1, 2, 0).ocp_section(
    @topology.Vertex::new(1, 2, 0),
  )
  assert_eq(verts.length(), 1)
  assert_eq(edges.length(), 0)
  assert_true(vec_near(verts[0].to_vector(), 1, 2, 0))
  let (verts, edges) = @topology.Vertex::new(1, 2, 0).ocp_section(
    @topology.Edge::make_line(v(0, 0, 0), v(2, 4, 0)),
  )
  assert_eq(verts.length(), 1)
  assert_eq(edges.length(), 0)
  let (verts, edges) = @topology.Vertex::new(1, 2, 0).ocp_section(
    @topology.Face::make_rect(5, 5),
  )
  assert_true(vec_near(verts[0].to_vector(), 1, 2, 0))
  assert_eq(edges.length(), 0)
  let (_, edges) = @topology.Solid::make_box(2, 2, 2, plane=at(-1, -1, -1)).ocp_section(
    @topology.Face::make_rect(5, 5),
  )
  assert_eq(edges.length(), 4)
}

// --- transforms and copies

///|
test "transform_shape, transform_geometry and transformed" {
  let box = @topology.Solid::make_box(1, 2, 3)
  let m = @geometry.Matrix::identity()
  m.rotate(@geometry.Axis::z(), 90.0)
  let turned = box.transform_shape(m)
  let size = turned.bounding_box().size
  assert_true(near(size.x, 2.0, tol=1.0e-5))
  assert_true(near(size.y, 1.0, tol=1.0e-5))
  assert_true(near(turned.volume(), 6.0))
  let stretch = @geometry.Matrix::from_rows([
    [2.0, 0, 0, 0],
    [0.0, 1, 0, 0],
    [0.0, 0, 1, 0],
    [0.0, 0, 0, 1],
  ])
  inspect(
    failure(() => box.transform_shape(stretch)),
    content="transform_shape: the matrix is not a rotation, translation, mirror or uniform scale; use transform_geometry",
  )
  let stretched = box.transform_geometry(stretch)
  assert_true(near(stretched.volume(), 12.0, tol=1.0e-5))
  let vertex = @topology.Vertex::new(1, 0, 0).transform_shape(m)
  assert_true(vec_near(vertex.to_vector(), 0, 1, 0))
  let moved = box.transformed(rotate=v(0, 0, 90), offset=v(10, 0, 0))
  let bb = moved.bounding_box()
  assert_true(near(bb.min.x, 8.0, tol=1.0e-5))
  assert_true(near(bb.max.x, 10.0, tol=1.0e-5))
}

///|
test "copy and deep_copy" {
  let moved = @topology.Vertex::new(1, 0, 0).moved(
    @geometry.Location::pos(x=10),
  )
  let reference = moved.copy()
  assert_true(vec_near(reference.to_vector(), 11, 0, 0))
  assert_true(reference.is_same(moved))
  let duplicate = moved.deep_copy()
  assert_true(vec_near(duplicate.to_vector(), 11, 0, 0))
  assert_true(near(duplicate.location().position().x, 10.0))
  assert_false(duplicate.is_same(moved))
  let box = @topology.Solid::make_box(1, 2, 3)
  assert_true(near(box.deep_copy().volume(), 6.0))
}

///|
test "is_manifold" {
  let box = @topology.Solid::make_box(1, 1, 1)
  assert_true(box.shell().is_manifold())
  let open = @topology.Shell::extrude(
    @topology.Wire::make_rect(4, 4),
    v(0, 0, 1),
  )
  assert_false(open.is_manifold())
}

// --- Mixin3D

///|
test "hollow" {
  let shell_box = @topology.Solid::make_box(1, 1, 1).hollow([], -0.1)
  assert_true(near(shell_box.volume(), 1.0 - 0.8 * 0.8 * 0.8, tol=1.0e-5))
  let box = @topology.Solid::make_box(1, 1, 1)
  let open = box.hollow(
    box.faces().filter_by_axis(@geometry.Axis::z()).to_array(),
    0.1,
    kind=Intersection,
  )
  assert_true(near(open.volume(), 1.2 * 1.2 - 1.0, tol=1.0e-5))
  let closed = @topology.Solid::make_box(1, 1, 1).hollow(
    [],
    0.1,
    kind=Intersection,
  )
  assert_true(near(closed.volume(), 1.2 * 1.2 * 1.2 - 1.0, tol=1.0e-5))
  inspect(
    failure(() => {
      @topology.Solid::make_box(1, 1, 1).hollow([], 0.1, kind=Tangent)
    }),
    content="Kind.TANGENT not supported",
  )
}

///|
test "offset_3d" {
  inspect(
    failure(() => {
      @topology.Solid::make_box(1, 1, 1).offset_3d([], 0.1, kind=Tangent)
    }),
    content="Kind.TANGENT not supported",
  )
  let box = @topology.Solid::make_box(30, 20, 10)
  let top = [box.faces().sort_by(@geometry.Axis::z()).last()]
  for amount in [2.0, -2.0] {
    for kind in [@enums.Kind::Arc, Intersection] {
      let shelled = box.offset_3d(top, amount, kind~)
      assert_true(shelled.volume() > 0.0)
      assert_true(shelled.is_valid())
    }
  }
  // a closed offset grows each side by the amount
  let grown = @topology.Solid::make_box(1, 1, 1).offset_3d(
    [],
    0.5,
    kind=Intersection,
  )
  assert_true(near(grown.volume(), 8.0, tol=1.0e-5))
  let cone = @topology.Solid::make_cone(22.5, 33.75, 40)
  let cup = cone.offset_3d(
    [cone.faces().sort_by(@geometry.Axis::z()).last()],
    3,
    kind=Intersection,
  )
  assert_true(cup.volume() > 0.0)
}

///|
test "is_inside" {
  let box = @topology.Solid::make_box(1, 1, 1)
  assert_true(box.is_inside(v(0.5, 0.5, 0.5)))
  assert_true(box.is_inside(v(1, 0.5, 0.5)))
  assert_false(box.is_inside(v(2, 0.5, 0.5)))
}

///|
test "dprism" {
  let base = () => @topology.Solid::make_box(1, 1, 1, plane=at(-0.5, -0.5, 0))
  let f = @topology.Face::make_rect(0.5, 0.5)
  let d = base().dprism(None, [f], additive=false)
  assert_true(d.is_valid())
  assert_true(near(d.volume(), 1.0 - 0.25, tol=1.0e-5))
  let d = base().dprism(None, [f], depth=0.5, thru_all=false, additive=false)
  assert_true(d.is_valid())
  assert_true(near(d.volume(), 1.0 - 0.125, tol=1.0e-5))
  let limit = @topology.Face::make_rect(1, 1, plane=at(0, 0, 0.5))
  let d = base().dprism(
    None,
    [f],
    up_to_face=limit,
    thru_all=false,
    additive=false,
  )
  assert_true(d.is_valid())
  assert_true(near(d.volume(), 1.0 - 0.125, tol=1.0e-5))
  // from a wire
  let w = @topology.Wire::make_rect(0.5, 0.5)
  let d = base().dprism(None, [w], additive=false)
  assert_true(near(d.volume(), 1.0 - 0.25, tol=1.0e-5))
}

// --- Solid

///|
test "from_shell" {
  let box = @topology.Solid::from_shell(
    @topology.Solid::make_box(1, 1, 1).shell(),
  )
  assert_true(near(box.area(), 6.0, tol=1.0e-5))
  assert_true(near(box.volume(), 1.0, tol=1.0e-5))
  assert_true(box.is_valid())
  let open = @topology.Shell::extrude(
    @topology.Wire::make_rect(4, 4),
    v(0, 0, 1),
  )
  inspect(
    failure(() => @topology.Solid::from_shell(open)),
    content="the shell is not closed, so it does not enclose a solid: check shell.is_manifold",
  )
}

///|
test "from_bounding_box" {
  let cyl = @topology.Solid::make_cylinder(0.001, 10).locate(
    @geometry.Location::from_plane(@geometry.Plane::isometric()),
  )
  let rbb = @topology.Solid::from_bounding_box(cyl.bounding_box())
  assert_true((rbb.volume() - 1000.0 * 3.0.sqrt() / 9.0).abs() < 0.5)
  let box = @topology.Solid::make_box(1, 2, 3, plane=at(5, 6, 7))
  let same = @topology.Solid::from_bounding_box(box.bounding_box())
  assert_true(near(same.volume(), 6.0, tol=1.0e-5))
  assert_true(vec_near(same.bounding_box().min, 5, 6, 7))
}

///|
test "make_convex_hull" {
  let corners = []
  for x in [0.0, 1.0] {
    for y in [0.0, 2.0] {
      for z in [0.0, 3.0] {
        corners.push(v(x, y, z))
      }
    }
  }
  // inner points don't change the hull
  corners.push(v(0.5, 1, 1.5))
  corners.push(v(0.2, 0.3, 0.4))
  let hull = @topology.Solid::make_convex_hull(corners)
  assert_true(hull.is_valid())
  assert_true(near(hull.volume(), 6.0, tol=1.0e-5))
  assert_eq(hull.faces().length(), 6)
  let tetra = @topology.Solid::make_convex_hull([
    v(0, 0, 0),
    v(1, 0, 0),
    v(0, 1, 0),
    v(0, 0, 1),
  ])
  assert_true(near(tetra.volume(), 1.0 / 6.0, tol=1.0e-6))
}

///|
test "thicken" {
  let square = @topology.Face::make_rect(10, 10)
  let bbox = @topology.Solid::thicken(square, 1, normal_override=v(0, 0, -1)).bounding_box()
  assert_true(vec_near(bbox.min, -5, -5, -1))
  assert_true(vec_near(bbox.max, 5, 5, 0))
  let up = @topology.Solid::thicken(square, 1)
  assert_true(near(up.volume(), 100.0, tol=1.0e-5))
  assert_true(near(up.bounding_box().max.z, 1.0, tol=1.0e-5))
}

///|
test "draft" {
  let box = centred_box(10, 10, 10)
  let sides = box
    .faces()
    .filter_by_axis(@geometry.Axis::z(), reverse=true)
    .to_array()
  let bottom = box.faces().sort_by(@geometry.Axis::z())[0]
  let neutral = @geometry.Plane::new(origin=bottom.center(), z_dir=v(0, 0, -1))
  let drafted = box.draft(sides, neutral, 5)
  assert_true(drafted.is_valid())
  assert_true((drafted.volume() - box.volume()).abs() > 1.0)
  let torus = @topology.Solid::make_torus(5, 1)
  let msg = failure(() => torus.draft([torus.faces()[0]], neutral, 5))
  assert_true(msg.contains("unsupported geometry type TORUS"))
}

///|
test "extrude_taper" {
  let a = 1.0
  let rect = @topology.Face::make_rect(a, a)
  for direction in [v(0, 0, 2), v(0, 0, -2)] {
    for taper in [10.0, -10.0] {
      let offset_amt = -direction.length() * @math.tan(taper * pi / 180.0)
      let solid = @topology.Solid::extrude_taper(rect, direction, taper)
      let h = direction.length()
      let b = a + 2.0 * offset_amt
      let expected = h * (a * a + b * b + a * b) / 3.0
      assert_true(near(solid.volume(), expected, tol=1.0e-5))
      let bbox = solid.bounding_box()
      if direction.z > 0.0 {
        assert_true(near(bbox.min.z, 0.0, tol=1.0e-5))
        assert_true(near(bbox.max.z, h, tol=1.0e-5))
      } else {
        assert_true(near(bbox.min.z, -h, tol=1.0e-5))
        assert_true(near(bbox.max.z, 0.0, tol=1.0e-5))
      }
    }
  }
  // the sides stay planar
  let tapered = @topology.Solid::extrude_taper(
    @topology.Face::make_rect(10, 10),
    v(0, 0, 5),
    -10,
  )
  assert_true(
    tapered
    .faces()
    .iter()
    .all(f => (f.geom_type() catch { _ => Sphere }) == Plane),
  )
  // a hole widens as the outside narrows
  let holed = @topology.Face::new(@topology.Wire::make_rect(1, 1), inner_wires=[
    @topology.Wire::make_circle(0.25),
  ])
  let direction = v(0, 0, 0.5)
  let solid = @topology.Solid::extrude_taper(holed, direction, 10)
  let offset_amt = -0.5 * @math.tan(10.0 * pi / 180.0)
  let hole = solid
    .edges()
    .filter_by_geom_type(Circle)
    .sort_by(@geometry.Axis::z())
    .last()
  // the hole's circle: its length is 2 pi r
  assert_true(near(hole.length() / (2.0 * pi), 0.25 - offset_amt, tol=1.0e-5))
  // a curved profile is lofted
  let ellipse = @topology.Face::new(
    @topology.Wire::new([@topology.Edge::make_ellipse(8, 4)]),
  )
  let lofted = @topology.Solid::extrude_taper(ellipse, v(0, 0, 5), 10)
  assert_true(lofted.is_valid())
  assert_true(lofted.volume() < ellipse.area() * 5.0)
  assert_true(near(lofted.bounding_box().max.z, 5.0, tol=1.0e-5))
}

///|
test "extrude_linear_with_rotation" {
  let base = @topology.Face::make_rect(1, 1)
  let twist = @topology.Solid::extrude_linear_with_rotation(
    base,
    v(0, 0, 0),
    v(0, 0, 1),
    45,
  )
  assert_true(near(twist.volume(), 1.0, tol=1.0e-5))
  let faces = twist.faces().sort_by(@geometry.Axis::z())
  let top = faces.last().rotate(@geometry.Axis::z(), 45)
  let bottom = faces[0]
  let overlap = top.translate(v(0, 0, -1)).intersect([bottom])
  let area = overlap.faces().iter().fold(init=0.0, (s, f) => s + f.area())
  assert_true(near(area, 1.0, tol=1.0e-5))
  let wire_twist = @topology.Solid::extrude_linear_with_rotation(
    @topology.Wire::make_rect(1, 1),
    v(0, 0, 0),
    v(0, 0, 1),
    45,
  )
  assert_true(near(wire_twist.volume(), 1.0, tol=1.0e-5))
  let square = @topology.Face::make_rect(2, 2)
  let tight = @topology.Solid::extrude_linear_with_rotation(
    square,
    v(0, 0, 0),
    v(0, 0, 10),
    90,
  )
  assert_true(near(tight.volume(), 40.0, tol=1.0e-5))
  let loose = @topology.Solid::extrude_linear_with_rotation(
    square,
    v(0, 0, 0),
    v(0, 0, 10),
    90,
    tolerance=1.0e-2,
  )
  assert_true((loose.volume() - 40.0).abs() > 1.0e-3)
}

///|
test "extrude_until" {
  let square = @topology.Face::make_rect(1, 1)
  let box = @topology.Solid::make_box(4, 4, 1, plane=at(-2, -2, 3))
  let last = @topology.Solid::extrude_until(square, box, v(0, 0, 1), until=Last)
  assert_true(near(last.volume(), 4.0, tol=1.0e-5))
  let next = @topology.Solid::extrude_until(square, box, v(0, 0, 1))
  assert_true(near(next.volume(), 3.0, tol=1.0e-5))
  let below = @topology.Solid::make_box(4, 4, 1, plane=at(-2, -2, -3))
  let previous = @topology.Solid::extrude_until(
    square,
    below,
    v(0, 0, 1),
    until=Previous,
  )
  assert_true(near(previous.volume(), 2.0, tol=1.0e-5))
  let aside = @topology.Solid::make_box(1, 1, 1, plane=at(10, 10, 3))
  inspect(
    failure(() => @topology.Solid::extrude_until(square, aside, v(0, 0, 1))),
    content="No intersection: extrusion does not contact target",
  )
}

///|
test "sweep_multi" {
  let f0 = @topology.Face::make_rect(1, 1)
  let f1 = @topology.Face::new(@topology.Wire::make_circle(1.0)).translate(
    v(10, 0, 0),
  )
  let path = @topology.Wire::new([
    @topology.Edge::make_spline([v(0, 0, 0), v(10, 0, 0)], tangents=[
      v(0, 0, 1),
      v(0, 0, -1),
    ]),
  ])
  let guide = @topology.Wire::new([
    @topology.Edge::make_line(v(0, 1, 0), v(10, 1, 0)),
  ])
  let swept = @topology.Solid::sweep_multi([f0, f1], path, guide~)
  assert_true((swept.volume() - 23.775).abs() < 0.01)
  let path = @topology.Wire::new([
    @topology.Edge::make_spline([v(0, 0, 0), v(10, 0, 0)], tangents=[
      v(0, 0, 1),
      v(1, 0, 0),
    ]),
  ])
  let swept = @topology.Solid::sweep_multi([f0, f1], path, normal=v(5, 0, 1))
  assert_true((swept.volume() - 20.75).abs() < 0.01)
  inspect(
    failure(() => {
      @topology.Solid::sweep_multi(
        [f0, f1],
        path,
        normal=v(0, 0, 1),
        binormal=v(0, 0, 1),
      )
    }),
    content="Only one of normal, binormal, support and guide can be given, not normal and binormal",
  )
  let arc = @topology.Wire::new([
    @topology.Edge::make_circle(30, start_angle=0, end_angle=90),
  ])
  let sphere_face = @topology.Solid::make_sphere(3).faces()[0]
  assert_true(
    failure(() => @topology.Solid::sweep_multi([sphere_face, sphere_face], arc)).contains(
      "degenerate edge",
    ),
  )
}

// --- Compound

///|
test "compound: unwrap, compounds and get_type" {
  let box = @topology.Solid::make_box(1, 2, 3)
  let nested = @topology.Compound::new([@topology.Compound::new([box])])
  assert_true(nested.unwrap() is Solid(_))
  match nested.unwrap(fully=false) {
    Compound(c) => assert_eq(c.children().length(), 1)
    _ => fail("expected a compound")
  }
  assert_eq(nested.compounds().length(), 2)
  assert_eq(nested.get_type(Solid).length(), 1)
  assert_true(near(nested.get_type(Solid)[0].volume(), 6.0))
  let pair = @topology.Compound::new([box, @topology.Solid::make_box(1, 1, 1)])
  assert_true(pair.unwrap() is Compound(_))
  assert_eq(pair.get_type(Solid).length(), 2)
  assert_eq(pair.get_type(Face).length(), 0)
}

///|
test "compound: do_children_intersect" {
  let apart = @topology.Compound::new([
    @topology.Solid::make_box(1, 1, 1),
    @topology.Solid::make_box(1, 1, 1, plane=at(2, 0, 0)),
  ])
  let (hit, _, volume) = apart.do_children_intersect()
  assert_false(hit)
  assert_eq(volume, 0.0)
  let touching = @topology.Compound::new([
    @topology.Solid::make_box(1, 1, 1),
    @topology.Solid::make_box(1, 1, 1, plane=at(1, 0, 0)),
  ])
  assert_false(touching.do_children_intersect().0)
  let overlapping = @topology.Compound::new([
    @topology.Solid::make_box(1, 1, 1),
    @topology.Solid::make_box(1, 1, 1, plane=at(0.5, 0, 0)),
  ])
  let (hit, (a, b), volume) = overlapping.do_children_intersect()
  assert_true(hit)
  assert_true(a is Some(_) && b is Some(_))
  assert_true(near(volume, 0.5, tol=1.0e-5))
}

///|
test "compound: is_inside, hollow and find_intersection_points" {
  let c = @topology.Compound::new([@topology.Solid::make_box(1, 1, 1)])
  assert_true(c.is_inside(v(0.5, 0.5, 0.5)))
  assert_eq(
    c
    .find_intersection_points(@geometry.Axis::new(v(0.5, 0.5, 4), v(0, 0, -1)))
    .length(),
    2,
  )
  let hollow = c.hollow([], -0.1)
  assert_true(near(hollow.volume(), 1.0 - 0.8 * 0.8 * 0.8, tol=1.0e-5))
}

///|
test "topo_explore_common_vertex" {
  let box = @topology.Solid::make_box(1, 1, 1)
  let edges = box.edges()
  let e0 = edges[0]
  let mut shared = 0
  for e in edges {
    if !e.is_same(e0) && !@topology.topo_explore_common_vertex(e0, e).is_empty() {
      shared += 1
    }
  }
  assert_eq(shared, 4)
}
