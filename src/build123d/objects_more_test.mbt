///|
test "slots" {
  let pi = @math.PI
  let area = 8.0 * 2.0 + pi
  assert_true(close(@build123d.SlotOverall(10, 2).area(), area, tol=1.0e-6))
  assert_true(
    close(@build123d.SlotCenterToCenter(8, 2).area(), area, tol=1.0e-6),
  )
  assert_true(close(@build123d.SlotCenterToCenter(0, 2).area(), pi, tol=1.0e-6))
  let point = @build123d.SlotCenterPoint((0.0, 0.0), (4.0, 0.0), 2)
  assert_true(close(point.area(), area, tol=1.0e-6))
  let curve = @build123d.SlotCurve(@build123d.Line((0.0, 0.0), (8.0, 0.0)), 2)
  assert_true(close(curve.area(), area, tol=1.0e-6))
  let arc = @build123d.SlotCurve(@build123d.CenterArc((0.0, 0.0), 5, 0, 90), 2)
  // an annular quarter plus two half-disc ends
  assert_true(close(arc.area(), pi / 4.0 * (36.0 - 16.0) + pi, tol=1.0e-6))
}

///|
test "fillet polyline, b-spline, conic arcs, convex polyhedron" {
  let pi = @math.PI
  let corner = @build123d.FilletPolyline([(0.0, 0.0), (2.0, 0.0), (2.0, 2.0)], [
    0.5,
  ])
  assert_true(close(corner.length(), 3.0 + pi / 4.0, tol=1.0e-6))
  let square = @build123d.FilletPolyline(
    [(0.0, 0.0), (2.0, 0.0), (2.0, 2.0), (0.0, 2.0)],
    [0.5],
    close=true,
  )
  assert_true(close(square.length(), 4.0 + pi, tol=1.0e-6))
  let line = @build123d.BSpline(
    [(0.0, 0.0), (3.0, 4.0)],
    [0.0, 0.0, 1.0, 1.0],
    1,
  )
  assert_true(close(line.length(), 5.0))
  let parabola = @build123d.ParabolicCenterArc((0.0, 0.0), 1, arc_size=45)
  assert_true(parabola.length() > 0.0)
  let hyperbola = @build123d.HyperbolicCenterArc((0.0, 0.0), 2, 1)
  assert_true(hyperbola.length() > 0.0)
  let cube = @build123d.ConvexPolyhedron([
    (0.0, 0.0, 0.0),
    (1.0, 0.0, 0.0),
    (0.0, 1.0, 0.0),
    (1.0, 1.0, 0.0),
    (0.0, 0.0, 1.0),
    (1.0, 0.0, 1.0),
    (0.0, 1.0, 1.0),
    (1.0, 1.0, 1.0),
    (0.5, 0.5, 0.5),
  ])
  assert_true(close(cube.volume(), 1.0, tol=1.0e-6))
  assert_eq(cube.faces().length(), 6)
}

///|
test "offset edges and make_hull, trace" {
  let pi = @math.PI
  let outline = @build123d.offset([@build123d.Line((0.0, 0.0), (4.0, 0.0))], 1).curve()
  // a closed outline round the line: two sides and two half circles
  assert_true(close(outline.length(), 8.0 + 2.0 * pi, tol=1.0e-6))
  let hull = @build123d.make_hull([
    @build123d.Circle(1).edges()[0],
    @build123d.Circle(1).at(@build123d.Pos(x=4)).edges()[0],
  ])
  assert_true(close(hull.area(), 8.0 + pi, tol=1.0e-2))
  let traced = @build123d.trace(
    [@build123d.Line((0.0, 0.0), (4.0, 0.0))],
    line_width=1,
  )
  assert_true(close(traced.area(), 4.0, tol=1.0e-6))
}
