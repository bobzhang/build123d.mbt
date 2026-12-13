// Regression tests for review findings in any.mbt .. text.mbt (chunks
// topology-1 to topology-4 of the library review).

///|
fn review_a_bytes(hex : String) -> Bytes {
  let digit = (c : Char) => {
    let k = c.to_int()
    if k >= '0'.to_int() && k <= '9'.to_int() {
      k - '0'.to_int()
    } else {
      k - 'a'.to_int() + 10
    }
  }
  let chars = hex.to_array()
  Bytes::makei(chars.length() / 2, i => {
    (digit(chars[2 * i]) * 16 + digit(chars[2 * i + 1])).to_byte()
  })
}

///|
/// A CompSolid holding one (shell-less) solid, as binary BREP.
let review_a_compsolid_brep : String = "0a4f70656e204341534341444520546f706f6c6f67792056342c20286329204f70656e20436173636164650a4c6f636174696f6e7320300a437572766532647320300a43757276657320300a506f6c79676f6e334420300a506f6c79676f6e4f6e547269616e67756c6174696f6e7320300a537572666163657320300a547269616e67756c6174696f6e7320300a0a5453686170657320320a02000100000000002a01010100000000000002000000000000002a000100000000000000"

///|
test "loads_as takes a CompSolid as a Solid or a Shape" {
  let shape = @topology.deserialize_shape(review_a_bytes(review_a_compsolid_brep))
  inspect(shape.shape_type(), content="CompSolid")
  let data = @topology.dumps(shape)
  let solid : @topology.Solid = @topology.loads_as(data)
  inspect(solid.shape_type(), content="CompSolid")
  let any : @topology.Shape = @topology.loads_as(data)
  inspect(any.shape_type(), content="CompSolid")
  // still refused as another type
  inspect(
    failure(() => (@topology.loads_as(data) : @topology.Face)),
    content="loads: the data is a CompSolid, not a Face",
  )
}

///|
test "loads rejects a huge length instead of panicking" {
  let data = @topology.dumps(@topology.Vertex::new(1, 2, 3)).to_array()
  // header (6) + label length (4) + colour flag (1), then the BREP length
  data[11] = b'\xff'
  data[12] = b'\xff'
  data[13] = b'\xff'
  data[14] = b'\x7f'
  inspect(
    failure(() => @topology.loads(Bytes::from_array(data))),
    content="loads: the data is truncated",
  )
}

///|
test "Assembly::loads rejects a child count out of range" {
  let leaf = @topology.Assembly::leaf(@topology.Vertex::new(1, 2, 3))
  let top = @topology.Assembly::new([leaf])
  let data = top.dumps().to_array()
  // header (6) + label length (4) + colour flag (1), then the child count
  inspect(data[11], content="1")
  data[11] = b'\x00'
  data[14] = b'\x80'
  inspect(
    failure(() => @topology.Assembly::loads(Bytes::from_array(data))),
    content="loads: the data is corrupt (a count out of range)",
  )
}

///|
test "Shape keeps the material of the shape it wraps when moved" {
  let shape = @topology.Shape::Solid(@topology.Solid::make_box(1, 2, 3))
  shape.set_material(Some(@bd_materials.brass()))
  let moved = shape.translate(v(1, 0, 0))
  inspect(moved.material() is Some(_), content="true")
}

///|
test "Shape forwards compounds, edges and a shell's volume" {
  let box = @topology.Solid::make_box(1, 2, 3)
  let compound = @topology.Compound::new([box])
  inspect(compound.compounds().length(), content="1")
  inspect(@topology.Shape::Compound(compound).compounds().length(), content="1")
  let shell = box.shells()[0]
  assert_true(near(shell.volume(), 6.0))
  assert_true(near(@topology.Shape::Shell(shell).volume(), 6.0))
  let wire = @topology.Wire::make_polygon([v(0, 0, 0), v(2, 0, 0), v(2, 1, 0)])
  let direct = wire.edges().to_array().map(e => e.position_at(0.0))
  let wrapped = @topology.Shape::Wire(wire)
    .edges()
    .to_array()
    .map(e => e.position_at(0.0))
  assert_true(direct.length() == 3 && wrapped.length() == 3)
  for i in 0..<3 {
    assert_true(vec_near(direct[i], wrapped[i].x, wrapped[i].y, wrapped[i].z))
  }
}

///|
test "is_last and is_new say no for an empty shape" {
  let box = @topology.Solid::make_box(1, 1, 1)
  let other = @topology.Solid::make_box(1, 1, 1).translate(v(0.5, 0, 0))
  let fused = box.fuse([other])
  guard fused.history() is Some(h) else { fail("no record") }
  inspect(h.is_last(@topology.Edge::empty()), content="false")
  inspect(h.is_new(@topology.Edge::empty()), content="false")
}

///|
test "Face::revolve of an empty edge is a ValueError" {
  inspect(
    failure(() => @topology.Face::revolve(
      @topology.Edge::empty(),
      90,
      @geometry.Axis::z(),
    )),
    content="An empty Edge has no profile",
  )
}

///|
test "make_text checks text_path before placing glyphs" {
  let face = @topology.Face::make_rect(10, 10)
  inspect(
    failure(() => @topology.Compound::make_text("", 10.0, text_path=face)),
    content="text_path must be an Edge or a Wire",
  )
  inspect(
    failure(() => @topology.Compound::make_text("ab", 10.0, text_path=face)),
    content="text_path must be an Edge or a Wire",
  )
}
