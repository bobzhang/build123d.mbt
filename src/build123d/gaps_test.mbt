// DoubleTangentArc's radius search (build123d minimises |distance - radius|
// with SciPy's Nelder-Mead to TOLERANCE; here bisection finds the same
// first root): the arcs of test_build_line.py test_double_tangent_arc
// against their exact radii, which both methods approach.

///|
test "DoubleTangentArc radii are the exact tangent radii" {
  // from (0, 5) heading +X, tangent to the line y = x - 10: the arc
  // centred above, (0, 5 + r), touches it where (15 + r) / sqrt 2 = r
  let l1 = @build123d.Line((10.0, 0.0), (30.0, 20.0))
  let l2 = @build123d.DoubleTangentArc((0.0, 5.0), (1.0, 0.0), l1)
  let r = 15.0 / (2.0.sqrt() - 1.0)
  assert_true((l2.radius() - r).abs() < 1.0e-6)
  let c = l2.edge().arc_center()
  assert_true(c.x.abs() < 1.0e-6 && (c.y - (5.0 + r)).abs() < 1.0e-6)
  // it ends on the line, where the line's tangent is its own
  let e = l2.end_point()
  assert_true((e.y - (e.x - 10.0)).abs() < 1.0e-6)
  // from the origin tangent to y = 10 - x: centred below at (0, -r) with
  // (10 + r) / sqrt 2 = r; the arc centred above would touch the segment
  // only at its end, not tangentially, so is not a solution
  let l3 = @build123d.Line((10.0, 0.0), (20.0, -10.0))
  let l4 = @build123d.DoubleTangentArc((0.0, 0.0), (1.0, 0.0), l3)
  let r = 10.0 / (2.0.sqrt() - 1.0)
  assert_true((l4.radius() - r).abs() < 1.0e-6)
  // a polyline symmetric about the X axis has both: TOP above, BOTTOM below
  let l5 = @build123d.Polyline([(20.0, -10.0), (10.0, 0.0), (20.0, 10.0)])
  let bottom = @build123d.DoubleTangentArc(
    (0.0, 0.0),
    (1.0, 0.0),
    l5,
    keep=Bottom,
  )
  let top = @build123d.DoubleTangentArc((0.0, 0.0), (1.0, 0.0), l5, keep=Top)
  assert_true((bottom.radius() - r).abs() < 1.0e-6)
  assert_true((top.radius() - r).abs() < 1.0e-6)
  assert_true(bottom.edge().arc_center().y < 0.0)
  assert_true(top.edge().arc_center().y > 0.0)
}
