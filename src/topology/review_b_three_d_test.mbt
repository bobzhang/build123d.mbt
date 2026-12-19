// Review fixes in three_d.mbt (second reviewer pass).

///|
test "review: sweep_multi without make_solid is not a Solid" {
  let f0 = @topology.Face::make_rect(1, 1)
  let f1 = @topology.Face::make_rect(2, 2).translate(v(0, 0, 5))
  let path = @topology.Wire::new([
    @topology.Edge::make_line(v(0, 0, 0), v(0, 0, 5)),
  ])
  // as build123d's TopoDS.Solid cast, a shell is refused rather than
  // returned as a Solid
  let msg = failure(() => {
    @topology.Solid::sweep_multi([f0, f1], path, make_solid=false)
  })
  inspect(msg, content="sweep_multi made a Shell, not a Solid")
  let solid = @topology.Solid::sweep_multi([f0, f1], path)
  assert_true(solid.is_valid())
}

///|
test "review: extrude_until with a profile whose centre is in its hole" {
  let ring = @topology.Face::new(@topology.Wire::make_circle(1.0), inner_wires=[
    @topology.Wire::make_circle(0.5),
  ])
  let box = @topology.Solid::make_box(4, 4, 1, plane=at(-2, -2, 3))
  let ring_area = pi * (1.0 - 0.25)
  let next = @topology.Solid::extrude_until(ring, box, v(0, 0, 1))
  assert_true(near(next.volume(), 3.0 * ring_area, tol=1.0e-3))
  let last = @topology.Solid::extrude_until(ring, box, v(0, 0, 1), until=Last)
  assert_true(near(last.volume(), 4.0 * ring_area, tol=1.0e-3))
}

///|
test "review: a section with an empty operand is empty" {
  let face = @topology.Face::make_rect(1, 1)
  assert_eq(face.intersect([@topology.Edge::empty()]).length(), 0)
  assert_eq(
    @topology.ShapeOps::intersect(@topology.Edge::empty(), [face]).length(),
    0,
  )
}
