// Regression tests for review findings: periodic B-spline operations
// checked against OCCT 7.9.3 (the expected values are what
// Geom_BSplineCurve gives for the same curves).

///|
fn periodic_cubic() -> BSplineCurve raise {
  BSplineCurve::new(
    [p3(0, 0, 0), p3(1, 0, 0), p3(1, 1, 0), p3(0, 1, 1)],
    [0, 1, 2, 3, 4],
    [1, 1, 1, 1, 1],
    3,
    periodic=true,
  )
}

///|
test "increase_degree keeps a periodic curve periodic (as OCCT)" {
  let c = periodic_cubic()
  let before = [0.0, 0.5, 1.7, 3.9].map(u => c.value(u))
  c.increase_degree(4)
  assert_true(c.is_periodic())
  assert_eq(c.knots(), [0.0, 1.0, 2.0, 3.0, 4.0])
  assert_eq(c.multiplicities(), [2, 2, 2, 2, 2])
  assert_eq(c.nb_poles(), 8)
  for i, u in [0.0, 0.5, 1.7, 3.9] {
    assert_pnt_near(c.value(u), before[i], tol=1.0e-12)
  }
  assert_pnt_near(c.value(1.7), p3(0.352666667, 0.938333333, 0.590166667))
}

///|
test "increase_degree on an unclamped curve matches OCCT" {
  // OCCT's own result (a shifted domain) is reproduced, not corrected
  let c = BSplineCurve::new(
    [p3(0, 0, 0), p3(1, 2, 0), p3(3, 1, 0)],
    [-2, -1, 0, 1, 2, 3],
    [1, 1, 1, 1, 1, 1],
    2,
  )
  c.increase_degree(3)
  assert_eq(c.knots(), [0.0, 1.0, 2.0, 3.0])
  assert_eq(c.multiplicities(), [2, 2, 2, 4])
  assert_eq(c.nb_poles(), 4)
  assert_pnt_near(c.value(0.25), p3(0.03125, -1.34375, 0))
}

///|
fn periodic_five() -> BSplineCurve raise {
  BSplineCurve::new(
    [p3(0, 0, 0), p3(1, 0, 0), p3(1, 1, 0), p3(0, 1, 1), p3(0.5, 0.5, 2)],
    [0, 1, 2, 3, 4, 5],
    [1, 1, 1, 1, 1, 1],
    3,
    periodic=true,
  )
}

///|
test "remove_knot on a periodic curve uses the periodic knot index" {
  let c = BSplineCurve::new(
    [p3(0, 0, 0), p3(1, 0, 0), p3(1, 1, 0), p3(0, 1, 1), p3(0.5, 0.5, 2)],
    [0, 1, 2, 3, 4],
    [1, 2, 1, 1, 1],
    3,
    periodic=true,
  )
  assert_true(c.remove_knot(2, 1, 1.0e9))
  assert_true(c.is_periodic())
  assert_eq(c.multiplicities(), [1, 1, 1, 1, 1])
  assert_eq(c.nb_poles(), 4)
  assert_pnt_near(c.value(0.5), p3(0.669270833, 0.669270833, 0.161458333))
  assert_pnt_near(c.value(3.5), p3(0.497395833, 0.0390625, 0.046875))
  // removing knot 5 of 6 removes 4.0, not another knot
  let d = periodic_five()
  assert_true(d.remove_knot(5, 0, 1.0e9))
  assert_eq(d.knots(), [0.0, 1.0, 2.0, 3.0, 5.0])
  // the seam
  let e = periodic_five()
  assert_true(e.remove_knot(1, 0, 1.0e9))
  assert_eq(e.knots(), [1.0, 2.0, 3.0, 4.0, 6.0])
  assert_pnt_near(e.value(1.5), p3(0.991753472, 0.313802083, -0.105034722))
  // an out-of-range index raises and leaves the curve as it was
  let f = periodic_five()
  let _ = error_of(() => ignore(f.remove_knot(7, 0, 1.0)))
  assert_true(f.is_periodic())
  assert_eq(f.nb_knots(), 6)
}

///|
test "periodic curve with fewer spans than its degree evaluates (as OCCT)" {
  let c = BSplineCurve::new(
    [p3(0, 0, 0), p3(1, 0, 0)],
    [0, 1, 2],
    [1, 1, 1],
    3,
    periodic=true,
  )
  assert_pnt_near(c.value(0.0), p3(0.666666667, 0, 0))
  assert_pnt_near(c.value(1.2), p3(0.368, 0, 0))
  assert_pnt_near(c.value(1.9), p3(0.657333333, 0, 0))
}

///|
test "surface remove_u_knot with a negative multiplicity is a no-op" {
  let s = BSplineSurface::new(
    [[p3(0, 0, 0), p3(0, 1, 0)], [p3(1, 0, 0), p3(1, 1, 0)]],
    [0, 1],
    [0, 1],
    [2, 2],
    [2, 2],
    1,
    1,
  )
  assert_true(s.remove_u_knot(1, -1, 1.0e-9))
  assert_true(s.remove_v_knot(1, -1, 1.0e-9))
}

///|
test "insert_knots with fewer multiplicities than knots raises" {
  let c = curve_from_poles([p3(0, 0, 0), p3(1, 1, 0), p3(2, 0, 0), p3(3, 1, 0)])
  let _ = error_of(() => c.insert_knots([0.25, 0.5], [1]))
  assert_eq(c.nb_knots(), 2)
}

///|
test "project_point_on_curve finds minima in the first and last sample intervals" {
  let line = curve_from_poles([p3(0, 0, 0), p3(1, 0, 0)], degree=1)
  assert_near(project_point_on_curve(p3(0.004, 1, 0), line), 0.004, tol=1.0e-9)
  assert_near(project_point_on_curve(p3(0.996, 1, 0), line), 0.996, tol=1.0e-9)
  assert_near(project_point_on_curve(p3(-1, 1, 0), line), 0.0, tol=1.0e-12)
  assert_near(project_point_on_curve(p3(0.5, 1, 0), line), 0.5, tol=1.0e-9)
}
