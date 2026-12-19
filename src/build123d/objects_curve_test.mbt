///|
test "lines" {
  assert_true(close(@build123d.Line((0.0, 0.0), (3.0, 4.0)).length(), 5.0))
  let tri = @build123d.Polyline(
    [(0.0, 0.0), (1.0, 0.0), (1.0, 1.0)],
    close=true,
  )
  assert_true(close(tri.length(), 2.0 + 2.0.sqrt()))
  assert_true(tri.is_closed())
  let polar = @build123d.PolarLine((0.0, 0.0), 2, angle=30)
  assert_true(at(polar.end_point(), 3.0.sqrt(), 1, 0))
  let wide = @build123d.PolarLine(
    (0.0, 0.0),
    2,
    angle=60,
    length_mode=Horizontal,
  )
  assert_true(at(wide.end_point(), 2, 2.0 * 3.0.sqrt(), 0))
}

///|
test "arcs" {
  let pi = @math.PI
  let three = @build123d.ThreePointArc((0.0, 0.0), (1.0, 1.0), (2.0, 0.0))
  assert_true(close(three.length(), pi))
  let ccw = @build123d.CenterArc((0.0, 0.0), 1, 0, 90)
  assert_true(close(ccw.length(), pi / 2.0))
  assert_true(at(ccw.end_point(), 0, 1, 0))
  let cw = @build123d.CenterArc((0.0, 0.0), 1, 0, -90)
  assert_true(at(cw.end_point(), 0, -1, 0))
  assert_true(
    close(@build123d.CenterArc((0.0, 0.0), 1, 0, 360).length(), 2.0 * pi),
  )
  assert_true(
    close(@build123d.RadiusArc((0.0, 0.0), (2.0, 0.0), 1).length(), pi),
  )
  let shallow = @build123d.RadiusArc((0.0, 0.0), (2.0, 0.0), 2)
  assert_true(close(shallow.length(), 2.0 * pi / 3.0))
  let long = @build123d.RadiusArc(
    (0.0, 0.0),
    (2.0, 0.0),
    2,
    short_sagitta=false,
  )
  assert_true(close(long.length(), 2.0 * pi * 2.0 - 2.0 * pi / 3.0))
  let sag = @build123d.SagittaArc((0.0, 0.0), (2.0, 0.0), 1)
  assert_true(at(sag.position_at(0.5), 1, 1, 0))
  let tangent = @build123d.TangentArc(
    (0.0, 0.0),
    (2.0, 0.0),
    tangent=(0.0, 1.0),
  )
  assert_true(close(tangent.length(), pi))
  assert_true(at(tangent.position_at(0.5), 1, 1, 0))
  let jern = @build123d.JernArc((0.0, 0.0), (1.0, 0.0), 1, 90)
  assert_true(at(jern.end_point(), 1, 1, 0))
  assert_true(close(jern.length(), pi / 2.0))
  let right = @build123d.JernArc((0.0, 0.0), (1.0, 0.0), 1, -90)
  assert_true(at(right.end_point(), 1, -1, 0))
  let full = @build123d.JernArc((0.0, 0.0), (1.0, 0.0), 1, 360)
  assert_true(close(full.length(), 2.0 * pi))
  assert_true(at(full.position_at(0.25), 1, 1, 0))
  let quarter = @build123d.EllipticalCenterArc((0.0, 0.0), 2, 1)
  assert_true(at(quarter.start_point(), 2, 0, 0))
  assert_true(at(quarter.end_point(), 0, 1, 0))
}

///|
test "splines and helices" {
  let pi = @math.PI
  let s = @build123d.Spline([(0.0, 0.0), (1.0, 1.0), (2.0, 0.0)])
  assert_true(s.length() > 2.0 * 2.0.sqrt() - 1.0e-9)
  assert_true(at(s.end_point(), 2, 0, 0))
  let b = @build123d.Bezier([(0.0, 0.0), (1.0, 2.0), (2.0, 0.0)])
  // position_at(0.5) is half way along; the curve is symmetric about x = 1
  let mid = b.position_at(0.5)
  // OCCT finds the half-way point approximately, as in build123d
  assert_true(close(mid.x, 1.0, tol=1.0e-2) && close(mid.y, 1.0, tol=1.0e-2))
  let h = @build123d.Helix(1, 2, 1)
  let turn = (4.0 * pi * pi + 1.0).sqrt()
  assert_true(close(h.length(), 2.0 * turn, tol=1.0e-4))
  // a closed profile of curve objects becomes a face
  let edges = [
    @build123d.Line((0.0, 0.0), (2.0, 0.0)).as_edge(),
    @build123d.ThreePointArc((2.0, 0.0), (1.0, 1.0), (0.0, 0.0)).as_edge(),
  ]
  let face = @topology.Face::new(@topology.Wire::new(edges))
  assert_true(close(face.area(), pi / 2.0))
}
