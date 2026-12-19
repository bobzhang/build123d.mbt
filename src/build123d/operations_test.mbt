///|
test "extrude and revolve" {
  let pi = @math.PI
  let r = @build123d.Rectangle(10, 5)
  assert_true(close(r.extrude(amount=3).volume(), 150.0))
  assert_true(close(r.extrude(amount=3, both=true).volume(), 300.0))
  let slanted = r.extrude(amount=3, dir=@geometry.Vector::new(1, 0, 1))
  assert_true(close(slanted.volume(), 150.0 / 2.0.sqrt(), tol=1.0e-6))
  let tapered = @build123d.Rectangle(10, 10).extrude(amount=2, taper=10)
  let top = 10.0 - 2.0 * 2.0 * @math.tan(10.0 * pi / 180.0)
  let frustum = 2.0 / 3.0 * (100.0 + top * top + 10.0 * top)
  assert_true(close(tapered.volume(), frustum, tol=1.0e-6))
  let ring = @build123d.Rectangle(1, 2, align=Some((Min, Center)))
    .at(@build123d.Pos(x=2))
    .revolve(axis=@geometry.Axis::y())
  assert_true(close(ring.volume(), 10.0 * pi, tol=1.0e-6))
  let half = @build123d.revolve(
    @build123d.Rectangle(1, 2, align=Some((Min, Center))).at(
      @build123d.Pos(x=2),
    ),
    axis=@geometry.Axis::y(),
    revolution_arc=180,
  )
  assert_true(close(half.volume(), 5.0 * pi, tol=1.0e-6))
}

///|
test "extrude until a target" {
  let target = @build123d.Box(10, 10, 2).at(@build123d.Pos(z=10))
  let post = @build123d.extrude(@build123d.Rectangle(2, 2), until=Next, target~)
  assert_true(close(post.bounding_box().max.z, 9.0))
}

///|
test "loft, section and thicken" {
  let pi = @math.PI
  let prism = @build123d.loft([
    @build123d.Rectangle(2, 2),
    @build123d.Rectangle(2, 2).at(@build123d.Pos(z=3)),
  ])
  assert_true(close(prism.volume(), 12.0))
  let tube = @build123d.Rectangle(4, 4).sub(@build123d.Circle(1))
  let hollow = @build123d.loft([tube, tube.at(@build123d.Pos(z=3))])
  assert_true(close(hollow.volume(), (16.0 - pi) * 3.0, tol=1.0e-6))
  let cone = @build123d.loft([
    @build123d.Circle(1),
    @topology.Vertex::new(0, 0, 3),
  ])
  assert_true(close(cone.volume(), pi / 3.0 * 3.0, tol=1.0e-3))
  let cut = @build123d.section(@build123d.Box(2, 2, 2))
  assert_true(close(cut.area(), 4.0))
  let slab = @build123d.thicken(@build123d.Rectangle(2, 2), 1)
  assert_true(close(slab.volume(), 4.0))
  let both = @build123d.thicken(@build123d.Rectangle(2, 2), 1, both=true)
  assert_true(close(both.volume(), 8.0))
}

///|
test "generic operations" {
  let pi = @math.PI
  let boxed = @build123d.bounding_box([@build123d.Sphere(1)]).part()
  assert_true(close(boxed.volume(), 8.0, tol=1.0e-6))
  let flat = @build123d.bounding_box([@build123d.Circle(1)]).sketch()
  assert_true(close(flat.area(), 4.0, tol=1.0e-6))
  let mirrored = @build123d.mirror([
    @build123d.Box(1, 1, 1).at(@build123d.Pos(y=2)),
  ]).part()
  assert_true(at(mirrored.center(), 0, -2, 0))
  let square = @build123d.Rectangle(2, 2)
  let corners = square.vertices().to_array()
  assert_true(
    close(square.fillet(0.5, corners).area(), 4.0 - (4.0 - pi) * 0.25),
  )
  assert_true(close(square.chamfer(0.5, corners).area(), 3.5))
  assert_true(close(square.offset(1).area(), 12.0 + pi))
  let grown = @build123d.offset([@build123d.Box(2, 2, 2)], 1, kind=Intersection).part()
  assert_true(close(grown.volume(), 64.0, tol=1.0e-6))
  let cup = @build123d.Box(2, 2, 2)
  let lid = cup.faces().sort_by(@geometry.Axis::z())[-1]
  let shelled = @build123d.offset(
    [cup],
    -0.1,
    openings=[lid],
    kind=Intersection,
  ).part()
  assert_true(close(shelled.volume(), 8.0 - 1.8 * 1.8 * 1.9, tol=1.0e-6))
  let halved = @build123d.split([@build123d.Box(2, 2, 2)]).part()
  assert_true(close(halved.volume(), 4.0))
  // Plane.XZ faces -y, so the top half is y <= 0
  assert_true(close(halved.bounding_box().max.y, 0.0))
  let pieces = @build123d.split([@build123d.Box(2, 2, 2)], keep=Both).part()
  assert_eq(pieces.solids().length(), 2)
  let rod = @build123d.sweep(
    [@build123d.Circle(1)],
    @build123d.Line((0.0, 0.0, 0.0), (0.0, 0.0, 5.0)),
  ).part()
  assert_true(close(rod.volume(), 5.0 * pi, tol=1.0e-6))
  let common = @build123d.Box(2, 2, 2).part() &
    @build123d.Box(2, 2, 2).at(@build123d.Pos(x=1)).part()
  assert_true(close(common.volume(), 4.0))
}
