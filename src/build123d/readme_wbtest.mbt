// The README's examples, kept compiling and correct.

///|
test "readme algebra" {
  let hole = Cylinder(5, 10)
  let plate = Box(60, 40, 10).sub(hole.at(Pos(x=15))).sub(hole.at(Pos(x=-15)))
  let part = plate
    .fillet(
      1.5,
      plate.edges().group_by(axis=@geometry.Axis::z())[-1].to_array(),
    )
    .add(Cylinder(8, 10).at(Pos(z=10)))
  let bracket = Rectangle(30, 10).extrude(amount=5)
  let holes = Cylinder(1, 20).at_each(GridLocations(10, 10, 2, 2))
  let drilled = Box(30, 30, 5).cut(holes)
  assert_true(part.is_valid() && bracket.is_valid() && drilled.is_valid())
}

///|
test "readme builder" {
  let p = BuildPart(b => {
    b.add(Box(60, 40, 10))
    b.locate(Locations::points([(15.0, 0.0), (-15.0, 0.0)]), () => {
      b.sub(Cylinder(5, 10))
    })
    ignore(
      b.fillet(b.edges().group_by(axis=@geometry.Axis::z())[-1].to_array(), 1.5),
    )
    let top = b.faces().sort_by(@geometry.Axis::z())[-1]
    ignore(b.sketch(s => s.add(Circle(8)), on=[top.to_plane()]))
    ignore(b.extrude(amount=10))
  })
  assert_true(p.part().is_valid())
  assert_true((p.part().bounding_box().size.z - 20.0).abs() < 1.0e-6)
}
