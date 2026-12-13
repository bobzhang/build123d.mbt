// Tests of persistence.mbt, from build123d's tests/test_persistence.py.

///|
test "pickle objects (test_persistence.test_serialize_obj)" {
  let line = @build123d.Line((10.0, 5.0, 0.0), (0.0, 5.0, 2.0))
  let face = @build123d.Circle(50)
  let solid = @build123d.Box(10, 5, 2)
  let retrieved_line = @build123d.Curve::from_bytes(@topology.dumps(line))
  assert_true(close(line.length(), retrieved_line.length()))
  let retrieved_face = @build123d.Sketch::from_bytes(@topology.dumps(face))
  assert_true(close(face.area(), retrieved_face.area()))
  let retrieved_solid = @build123d.Part::from_bytes(@topology.dumps(solid))
  assert_true(close(solid.volume(), retrieved_solid.volume()))
  assert_true(close(retrieved_solid.volume(), 100.0))
}

///|
test "pickle operation results (test_persistence.test_serialize_operation_result)" {
  let builder = @build123d.BuildPart(b => {
    b.add(@build123d.Box(10, 5, 2))
    // Hole takes its depth from the builder in build123d; given here
    b.sub(@build123d.Hole(1, depth=2))
  })
  let box = @build123d.Box(10, 5, 2)
  let results = [
    ("cut", box.sub(@build123d.Cylinder(1, 4))),
    ("fillet", box.part().fillet(0.5, box.edges().to_array())),
    ("chamfer", box.part().chamfer(0.5, box.edges().to_array())),
    ("builder part", builder.part()),
  ]
  for item in results {
    let (name, result) = item
    let retrieved = @build123d.Part::from_bytes(result.to_bytes())
    assert_true(retrieved.is_valid(), msg=name)
    assert_true(close(result.volume(), retrieved.volume()), msg=name)
    assert_eq(result.faces().length(), retrieved.faces().length(), msg=name)
  }
}

///|
test "pickle keeps label and colour" {
  let part = @build123d.Box(10, 5, 2).sub(@build123d.Cylinder(1, 4))
  part.set_label("plate")
  part.set_color(Some(@geometry.Color::from_name("red")))
  let back = @build123d.Part::from_bytes(part.to_bytes())
  assert_eq(back.label(), "plate")
  assert_true(back.color() == Some(@geometry.Color::from_name("red")))
  let sketch = @build123d.Sketch([@build123d.Rectangle(4, 2)])
  sketch.set_label("outline")
  let back = @build123d.Sketch::from_bytes(sketch.to_bytes())
  assert_eq(back.label(), "outline")
  assert_true(close(back.area(), 8.0))
  let curve = @build123d.Curve([@build123d.Line((0.0, 0.0), (3.0, 4.0))])
  let back = @build123d.Curve::from_bytes(curve.to_bytes())
  assert_true(close(back.length(), 5.0))
}
