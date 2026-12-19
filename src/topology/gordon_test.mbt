// Port of build123d's tests/test_direct_api/test_face.py
// test_make_gordon_surface and test_make_gordon_surface_input_types.

///|
fn gordon_vec_near(
  a : @geometry.Vector,
  b : @geometry.Vector,
  tol : Double,
) -> Bool {
  near(a.x, b.x, tol~) && near(a.y, b.y, tol~) && near(a.z, b.z, tol~)
}

///|
fn any_edges(edges : Array[@topology.Edge]) -> Array[&@topology.AnyShape] {
  edges.map(e => e)
}

///|
test "make_gordon_surface" {
  let pts = Array::makei(3, i => {
    Array::makei(4, j => {
      let u = i.to_double() / 2.0
      let w = j.to_double() / 3.0
      v(u, w, 0.2 * @math.sin(u * pi) * @math.cos(w * pi))
    })
  })
  let profiles = any_edges(pts.map(row => @topology.Edge::make_spline(row)))
  let guide_edges = Array::makei(4, j => {
    @topology.Edge::make_spline(pts.map(row => row[j]))
  })
  let guides = any_edges(guide_edges)
  let tolerance = 3.0e-4
  let face = @topology.Face::make_gordon_surface(profiles, guides, tolerance~)
  let p0 = @topology.Edge::make_spline(pts[0])
  let p2 = @topology.Edge::make_spline(pts[2])
  assert_true(
    gordon_vec_near(
      face.position_at(0.0, 0.0),
      guide_edges[0].position_at(0.0),
      tolerance,
    ),
  )
  assert_true(
    gordon_vec_near(face.position_at(1.0, 0.0), p0.position_at(1.0), tolerance),
  )
  assert_true(
    gordon_vec_near(
      face.position_at(0.0, 1.0),
      guide_edges[0].position_at(1.0),
      tolerance,
    ),
  )
  assert_true(
    gordon_vec_near(face.position_at(1.0, 1.0), p2.position_at(1.0), tolerance),
  )
  // the surface passes through the network's intersection points
  assert_true(
    gordon_vec_near(face.position_at(0.5, 0.5), v(0.5, 0.5, 0.0), 1.0e-3),
  )
  // the area of z = 0.2 sin(pi u) cos(pi v) over the unit square is 1.0933
  assert_true(near(face.area(), 1.0933, tol=0.01))
  let saved = profiles[0]
  profiles[0] = @topology.Edge::empty()
  assert_eq(
    failure(() => {
      @topology.Face::make_gordon_surface(profiles, guides, tolerance~)
    }),
    "input Edge cannot be empty",
  )
  profiles[0] = saved
  guides[0] = @topology.Edge::empty()
  assert_eq(
    failure(() => {
      @topology.Face::make_gordon_surface(profiles, guides, tolerance~)
    }),
    "input Edge cannot be empty",
  )
}

///|
test "make_gordon_surface input types" {
  let tolerance = 3.0e-4
  let points = [v(0, 0, 0), v(10, 0, 0), v(12, 20, 1), v(4, 22, -1)]
  let line = (a, b) => @topology.Edge::make_line(a, b)
  let check = (face : @topology.Face, u, w, expected : @geometry.Vector) => {
    let p = face.position_at(u, w)
    if !gordon_vec_near(p, expected, tolerance) {
      fail("position_at(\{u}, \{w}) = \{p}, expected \{expected}")
    }
  }
  // lines
  let face = @topology.Face::make_gordon_surface(
    [line(points[0], points[1]), line(points[3], points[2])],
    [line(points[0], points[3]), line(points[1], points[2])],
    tolerance~,
  )
  check(
    face,
    0.5,
    0.5,
    (points[0] + points[1] + points[2] + points[3]).multiply(0.25),
  )
  // three-point arcs (conics, approximated)
  let arcs = [
    @topology.Edge::make_three_point_arc(
      points[0],
      (points[0] + points[1]).multiply(0.5) + v(0, 0, 2),
      points[1],
    ),
    @topology.Edge::make_three_point_arc(
      points[3],
      (points[3] + points[2]).multiply(0.5) + v(0, 0, 3),
      points[2],
    ),
  ]
  let guides = [
    line(arcs[0].position_at(0.0), arcs[1].position_at(0.0)),
    line(arcs[0].position_at(1.0), arcs[1].position_at(1.0)),
  ]
  let face = @topology.Face::make_gordon_surface(
    any_edges(arcs),
    any_edges(guides),
    tolerance~,
  )
  check(face, 0.0, 0.5, guides[0].position_at(0.5))
  check(face, 1.0, 0.5, guides[1].position_at(0.5))
  // the middle of the first arc, which an approximation would miss
  check(face, 0.5, 0.0, arcs[0].position_at(0.5))
  // beziers
  let beziers = [
    @topology.Edge::make_bezier([
      points[0],
      points[0] + v(1, 0, 1),
      points[1] - v(1, 0, 1),
      points[1],
    ]),
    @topology.Edge::make_bezier([
      points[3],
      points[3] + v(1, 0, 1),
      points[2] - v(1, 0, 1),
      points[2],
    ]),
  ]
  let guides = [
    line(beziers[0].position_at(0.0), beziers[1].position_at(0.0)),
    line(beziers[0].position_at(1.0), beziers[1].position_at(1.0)),
  ]
  let face = @topology.Face::make_gordon_surface(
    any_edges(beziers),
    any_edges(guides),
    tolerance~,
  )
  check(face, 0.0, 0.5, guides[0].position_at(0.5))
  check(face, 1.0, 0.5, guides[1].position_at(0.5))
  // full ellipses (closed periodic curves)
  let ellipses = [
    @topology.Edge::make_ellipse(10.0, 6.0),
    @topology.Edge::make_ellipse(8.0, 7.0).translate(v(1, 2, 10)),
  ]
  let guides = [
    line(ellipses[0].position_at(0.0), ellipses[1].position_at(0.0)),
    line(ellipses[0].position_at(0.5), ellipses[1].position_at(0.5)),
  ]
  let face = @topology.Face::make_gordon_surface(
    any_edges(ellipses),
    any_edges(guides),
    tolerance~,
  )
  check(face, 0.0, 0.5, guides[0].position_at(0.5))
  check(face, 1.0, 0.5, guides[0].position_at(0.5))
  // point profiles at both ends
  let arc = @topology.Edge::make_three_point_arc(
    points[1],
    (points[1] + points[3]).multiply(0.5) + v(0, 0, 2),
    points[3],
  )
  let guides = [
    @topology.Edge::make_spline([points[0], arc.position_at(0.0), points[2]]),
    @topology.Edge::make_spline([points[0], arc.position_at(1.0), points[2]]),
  ]
  let face = @topology.Face::make_gordon_surface(
    [@topology.Vertex::new(0, 0, 0), arc, @topology.Vertex::new(12, 20, 1)],
    any_edges(guides),
    tolerance~,
  )
  check(face, 0.0, 1.0, guides[0].position_at(1.0))
  check(face, 1.0, 1.0, guides[1].position_at(1.0))
  check(face, 1.0, 0.0, points[0])
  // a point profile in the middle
  let middle = (points[0] + points[2]).multiply(0.5)
  let first = line(points[0], points[1])
  let last = line(points[3], points[2])
  let guides : Array[&@topology.AnyShape] = [
    @topology.Edge::make_spline([
      first.position_at(0.0),
      middle,
      last.position_at(0.0),
    ]),
    @topology.Edge::make_spline([
      first.position_at(1.0),
      middle,
      last.position_at(1.0),
    ]),
  ]
  let msg = failure(() => {
    @topology.Face::make_gordon_surface(
      [first, @topology.Vertex::new(middle.x, middle.y, middle.z), last],
      guides,
      tolerance~,
    )
  })
  assert_true(msg.has_prefix("Profile#1 is a point"))
}
