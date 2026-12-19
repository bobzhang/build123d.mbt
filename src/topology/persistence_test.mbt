// Tests of persistence.mbt, from build123d's tests/test_persistence.py.

///|
test "serialize_shape (test_persistence.test_serialize_shape)" {
  let edge = @topology.Edge::make_line(v(10, 5, 0), v(10, 5, 2))
  let wire = @topology.Wire::make_circle(10.0)
  let face = @topology.Face::make_rect(10.0, 5.0)
  let solid = @topology.Solid::make_box(10.0, 5.0, 2.0)
  let compound = @topology.Compound::new([edge, wire, face, solid])
  let retrieved_edge = @topology.deserialize_shape(
    @topology.serialize_shape(edge),
  )
  guard retrieved_edge is Edge(e) else { fail("not an edge") }
  assert_true(near(edge.length(), e.length()))
  guard @topology.deserialize_shape(@topology.serialize_shape(wire)) is Wire(w) else {
    fail("not a wire")
  }
  assert_eq(wire.edges().length(), w.edges().length())
  guard @topology.deserialize_shape(@topology.serialize_shape(face)) is Face(f) else {
    fail("not a face")
  }
  assert_true(near(face.area(), f.area()))
  guard @topology.deserialize_shape(@topology.serialize_shape(solid))
    is Solid(s) else {
    fail("not a solid")
  }
  assert_true(near(solid.volume(), s.volume()))
  guard @topology.deserialize_shape(@topology.serialize_shape(compound))
    is Compound(c) else {
    fail("not a compound")
  }
  assert_eq(compound.solids().length(), c.solids().length())
  assert_eq(c.faces().length(), compound.faces().length())
}

///|
test "serialize_shape: binary BREP bytes" {
  let box = @topology.Solid::make_box(1.0, 2.0, 3.0)
  let bytes = @topology.serialize_shape(box)
  // OCCT's binary BREP header
  let head = @utf8.decode_lossy(bytes[0:48])
  assert_true(head.contains("Open CASCADE Topology V"), msg=head)
  // the same shape gives the same bytes
  assert_eq(bytes, @topology.serialize_shape(box))
  // a located shape keeps its location
  let moved = box.translate(v(5, 6, 7))
  guard @topology.deserialize_shape(@topology.serialize_shape(moved))
    is Solid(s) else {
    fail("not a solid")
  }
  assert_true(vec_near(s.bounding_box().min, 5, 6, 7))
  assert_true(vec_near(s.bounding_box().max, 6, 8, 10))
}

///|
test "deserialize_shape: not BREP" {
  let err = try @topology.deserialize_shape(b"not a shape") catch {
    e => Some("\{e}")
  } noraise {
    _ => None
  }
  assert_true(err is Some(m) && m.contains("not a binary BREP shape"))
}

///|
test "serialize_location (test_persistence.test_serialize_location)" {
  let loc = @geometry.Location::new(
    position=v(10, 5, 0),
    orientation=v(16, 1, 1),
  )
  let bytes = @topology.serialize_location(loc)
  assert_eq(bytes.length(), 28)
  let back = @topology.deserialize_location(bytes)
  // float32 precision
  assert_true(near(back.position().x, 10.0, tol=1.0e-5))
  assert_true(near(back.position().y, 5.0, tol=1.0e-5))
  assert_true(near(back.position().z, 0.0, tol=1.0e-5))
  let (o, b) = (loc.orientation(), back.orientation())
  assert_true(near(o.x, b.x, tol=1.0e-4))
  assert_true(near(o.y, b.y, tol=1.0e-4))
  assert_true(near(o.z, b.z, tol=1.0e-4))
  // a too short buffer is an error
  let short = try @topology.deserialize_location(b"1234") catch {
    _ => true
  } noraise {
    _ => false
  }
  assert_true(short)
}

///|
test "dumps / loads keep label and colour (Shape.__getstate__)" {
  let box = @topology.Solid::make_box(10.0, 5.0, 2.0)
  box.set_label("plate")
  box.set_color(Some(@geometry.Color::new(1.0, 0.5, 0.0, alpha=0.8)))
  let data = @topology.dumps(box)
  guard @topology.loads(data) is Solid(back) else { fail("not a solid") }
  assert_eq(back.label(), "plate")
  assert_true(
    back.color() == Some(@geometry.Color::new(1.0, 0.5, 0.0, alpha=0.8)),
  )
  assert_true(near(back.volume(), 100.0))
  // typed
  let solid : @topology.Solid = @topology.loads_as(data)
  assert_true(near(solid.volume(), 100.0))
  let wrong = try (@topology.loads_as(data) : @topology.Face) catch {
    _ => true
  } noraise {
    _ => false
  }
  assert_true(wrong)
  // no label nor colour
  let edge = @topology.Edge::make_line(v(10, 5, 0), v(0, 5, 2))
  let e : @topology.Edge = @topology.loads_as(@topology.dumps(edge))
  assert_eq(e.label(), "")
  assert_true(e.color() == None)
  assert_true(near(e.length(), edge.length()))
  // not pickle data
  let bad = try @topology.loads(@topology.serialize_shape(edge)) catch {
    e => Some("\{e}")
  } noraise {
    _ => None
  }
  assert_true(bad is Some(m) && m.contains("not build123d pickle data"))
}

///|
test "dumps / loads of an extracted shape (test_serialize_extracted_shape)" {
  let result = @topology.Solid::make_box(10.0, 5.0, 2.0).sub([
    @topology.Solid::make_cylinder(1.0, 4.0).translate(v(5, 2.5, -1)),
  ])
  let edge = result.edges().sort_by(@geometry.Axis::z())[-1]
  let back : @topology.Edge = @topology.loads_as(@topology.dumps(edge))
  assert_true(near(edge.length(), back.length()))
  assert_true(
    vec_near(back.center(), edge.center().x, edge.center().y, edge.center().z),
  )
}

///|
test "Assembly dumps / loads keep the tree" {
  let red = @geometry.Color::new(1, 0, 0)
  let box = @topology.Solid::make_box(1.0, 1.0, 1.0)
  box.set_label("box")
  box.set_color(Some(red))
  let ball = @topology.Solid::make_sphere(1.0).translate(v(5, 0, 0))
  ball.set_label("ball")
  let inner = @topology.Assembly::new(
    [@topology.Assembly::leaf(ball)],
    label="inner",
    location=@geometry.Location::pos(z=10),
  )
  let top = @topology.Assembly::new(
    [@topology.Assembly::leaf(box), inner],
    label="top",
    color=@geometry.Color::new(0, 0, 1),
  )
  let back = @topology.Assembly::loads(top.dumps())
  assert_eq(back.label(), "top")
  assert_true(back.color() == Some(@geometry.Color::new(0, 0, 1)))
  assert_eq(back.children.length(), 2)
  assert_eq(back.children[0].label(), "box")
  assert_true(back.children[0].color() == Some(red))
  assert_eq(back.children[1].label(), "inner")
  assert_true(vec_near(back.children[1].location().position(), 0, 0, 10))
  assert_eq(back.children[1].children[0].label(), "ball")
  assert_true(near(back.shape.volume(), top.shape.volume()))
  assert_eq(back.pre_order().length(), 4)
  // the whole compound is rebuilt at the group's location
  let bb = back.children[1].shape.bounding_box()
  assert_true(near(bb.min.z, 9.0, tol=1.0e-6))
  // the two formats are not mixed up
  let mixed = try @topology.loads(top.dumps()) catch {
    _ => true
  } noraise {
    _ => false
  }
  assert_true(mixed)
}
