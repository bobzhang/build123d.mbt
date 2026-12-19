///|
fn positions(locs : Array[@geometry.Location]) -> String {
  locs
  .map(l => {
    let p = l.position()
    "(\{p.x.to_string()}, \{p.y.to_string()})"
  })
  .join(" ")
}

///|
test "grid locations" {
  let g = @build123d.GridLocations(10, 5, 3, 2)
  inspect(
    positions(g.locations()),
    content="(-10, -2.5) (-10, 2.5) (0, -2.5) (0, 2.5) (10, -2.5) (10, 2.5)",
  )
  let corner = @build123d.GridLocations(10, 5, 2, 2, align=(Min, Min))
  inspect(
    positions(corner.locations()),
    content="(0, 0) (0, 5) (10, 0) (10, 5)",
  )
}

///|
test "polar locations face outward" {
  let p = @build123d.PolarLocations(10, 4)
  let locs = p.locations()
  assert_eq(locs.length(), 4)
  assert_true(at(locs[1].position(), 0, 10, 0))
  assert_true(close(locs[1].orientation().z, 90.0))
  let ends = @build123d.PolarLocations(1, 3, angular_range=180, endpoint=true)
  assert_true(at(ends.locations()[2].position(), -1, 0, 0))
}

///|
test "hex locations" {
  let h = @build123d.HexLocations(1, 2, 2, align=(Min, Min))
  let locs = h.locations()
  assert_eq(locs.length(), 4)
  assert_true(at(locs[0].position(), 0, 0, 0))
  // columns 1.5 diagonals apart, rows 2 apothems apart, odd columns raised
  let d = 4.0 / 3.0.sqrt()
  assert_true(at(locs[2].position(), 0.75 * d, 1, 0))
}

///|
test "objects at many locations" {
  let pi = @math.PI
  let holes = @build123d.Cylinder(1, 20).at_each(
    @build123d.GridLocations(10, 10, 2, 2),
  )
  let plate = @build123d.Box(30, 30, 5).cut(holes)
  assert_true(close(plate.volume(), 30.0 * 30.0 * 5.0 - 4.0 * pi * 5.0))
  let ring = @build123d.Box(2, 1, 1).at_each(@build123d.PolarLocations(10, 6))
  assert_eq(ring.length(), 6)
  // outward-facing: the long side runs radially
  assert_true(close(ring[0].bounding_box().size.x, 2.0))
  let pts = @build123d.Locations::points([(1.0, 2.0), (3.0, 4.0)])
  assert_true(at(pts.locations()[1].position(), 3, 4, 0))
  let mixed = @build123d.Sphere(1).at_each([
    @build123d.Pos(x=5),
    @build123d.Pos(y=5),
  ])
  assert_true(at(mixed[1].center(), 0, 5, 0))
}
