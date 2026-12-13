// Algebra objects: values as build123d gives them for the same calls.

///|
fn close(a : Double, b : Double, tol? : Double = 1.0e-6) -> Bool {
  (a - b).abs() <= tol
}

///|
fn at(v : @geometry.Vector, x : Double, y : Double, z : Double) -> Bool {
  close(v.x, x) && close(v.y, y) && close(v.z, z)
}

///|
test "box and cylinder are centred by default" {
  let b = @build123d.Box(10, 20, 30)
  assert_true(close(b.volume(), 6000.0))
  let bb = b.bounding_box()
  assert_true(at(bb.min, -5, -10, -15))
  assert_true(at(bb.max, 5, 10, 15))
  let c = @build123d.Cylinder(
    2,
    10,
    align=Some((Min, Min, Min)),
  )
  assert_true(at(c.bounding_box().min, 0, 0, 0))
  let r = @build123d.Box(10, 20, 30, rotation=(0, 0, 90))
  assert_true(close(r.bounding_box().size.x, 20.0))
  inspect(b.shape_type(), content="Compound")
  assert_eq(b.solids().length(), 1)
}

///|
test "the demo plate in algebra style" {
  let pi = @math.PI
  let hole = @build123d.Cylinder(5, 20)
  let plate = @build123d.Box(60, 40, 10)
    .sub(hole.at(@build123d.Pos(x=15)))
    .sub(hole.at(@build123d.Pos(x=-15)))
  assert_true(close(plate.volume(), 24000.0 - 2.0 * pi * 25.0 * 10.0))
  let top = plate.edges().group_by(axis=@geometry.Axis::z())[-1]
  let part = plate
    .fillet(1.5, top.to_array())
    .add(@build123d.Cylinder(8, 10).at(@build123d.Pos(z=10)))
  assert_true(close(part.bounding_box().size.z, 20.0))
  assert_eq(part.solids().length(), 1)
  assert_true(part.is_valid())
  // the same with copies at each location, and operators on Parts
  let holes = hole.at_each([@build123d.Pos(x=15), @build123d.Pos(x=-15)])
  let plate2 = @build123d.Box(60, 40, 10).cut(holes)
  assert_true(close(plate2.volume(), plate.volume()))
  let plate3 = @build123d.Box(60, 40, 10).part() -
    hole.at(@build123d.Pos(x=15)).part() -
    hole.at(@build123d.Pos(x=-15)).part()
  assert_true(close(plate3.volume(), plate.volume()))
}

///|
test "other part objects" {
  let pi = @math.PI
  assert_true(close(@build123d.Sphere(2).volume(), 4.0 / 3.0 * pi * 8.0, tol=1.0e-6))
  assert_true(
    close(@build123d.Cone(2, 0, 3).volume(), pi * 4.0 * 3.0 / 3.0, tol=1.0e-6),
  )
  assert_true(
    close(@build123d.Torus(5, 1).volume(), 2.0 * pi * pi * 5.0, tol=1.0e-6),
  )
  let half = @build123d.Cylinder(1, 2, arc_size=180)
  assert_true(close(half.volume(), pi, tol=1.0e-6))
  let w = @build123d.Wedge(1, 1, 1, 0, 0, 0, 0)
  assert_true(close(w.volume(), 1.0 / 3.0, tol=1.0e-6))
  let hole = @build123d.Hole(1, depth=4)
  assert_true(close(hole.bounding_box().size.z, 4.0))
  let bore = @build123d.CounterBoreHole(1, 2, 1, depth=5)
  // the counterbore reaches up as far as the hole goes down, to cut from above
  assert_true(close(bore.volume(), pi * 4.0 * 6.0 + pi * 4.0, tol=1.0e-6))
  let sink = @build123d.CounterSinkHole(1, 2, depth=5)
  assert_true(sink.volume() > pi * 5.0)
  let pointed = @build123d.Hole(1, depth=4, point_angle=90)
  assert_true(pointed.volume() > pi * 4.0)
}
