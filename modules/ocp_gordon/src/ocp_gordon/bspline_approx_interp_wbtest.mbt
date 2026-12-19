// Port of ocp_gordon's tests/test_bspline_approx_interp.py.

///|
fn simple_points() -> Array[Pnt] {
  [p3(0, 0, 0), p3(1, 1, 0), p3(2, -1, 0), p3(3, 0, 0)]
}

///|
fn linear_points() -> Array[Pnt] {
  [p3(0, 0, 0), p3(1, 0, 0), p3(2, 0, 0)]
}

///|
fn closed_points() -> Array[Pnt] {
  [p3(0, 0, 0), p3(1, 0, 0), p3(1, 1, 0), p3(0, 1, 0), p3(0, 0, 0)]
}

///|
test "BSplineApproxInterp init and interpolate_point" {
  let interp = BSplineApproxInterp::new(simple_points(), 5, degree=3)
  assert_eq(interp.pnts.length(), 4)
  assert_eq(interp.index_of_approximated.length(), 4)
  assert_eq(interp.index_of_interpolated.length(), 0)
  assert_eq(interp.degree, 3)
  assert_eq(interp.ncp, 5)
  assert_true(!interp.c2_continuous)
  interp.interpolate_point(1)
  assert_true(!interp.index_of_approximated.contains(1))
  assert_true(interp.index_of_interpolated.contains(1))
  assert_eq(interp.index_of_kinks.length(), 0)
  interp.interpolate_point(2, with_kink=true)
  assert_true(interp.index_of_kinks.contains(2))
  let e = error_of(fn() raise GordonError { interp.interpolate_point(1) })
  assert_eq(e.get_code(), Some(IndexError))
}

///|
test "BSplineApproxInterp bounding box, closed, first and last" {
  let d = bounding_box_diagonal(simple_points())
  assert_near(d, p3(0, -1, 0).distance(p3(3, 1, 0)), tol=1.0e-12)
  assert_true(!BSplineApproxInterp::new(closed_points(), 5).is_closed())
  assert_true(
    BSplineApproxInterp::new(closed_points(), 5, continuous_if_closed=true).is_closed(),
  )
  assert_true(
    !BSplineApproxInterp::new(simple_points(), 5, continuous_if_closed=true).is_closed(),
  )
  let interp = BSplineApproxInterp::new(simple_points(), 5)
  assert_true(!interp.first_and_last_interpolated())
  interp.interpolate_point(0)
  assert_true(!interp.first_and_last_interpolated())
  interp.interpolate_point(3)
  assert_true(interp.first_and_last_interpolated())
}

///|
test "BSplineApproxInterp compute_parameters and knots" {
  let interp = BSplineApproxInterp::new(simple_points(), 5, degree=3)
  let params = interp.compute_parameters(0.5)
  assert_eq(params.length(), 4)
  assert_near(params[0], 0.0)
  assert_near(params[3], 1.0)
  assert_true(
    params[0] <= params[1] && params[1] <= params[2] && params[2] <= params[3],
  )
  let lin = BSplineApproxInterp::new(linear_points(), 3, degree=1)
  assert_list_near(lin.compute_parameters(0.5), [0.0, 0.5, 1.0])
  let (knots, mults) = interp.compute_knots(5, params)
  assert_eq(mults.fold(init=0, (a, b) => a + b), 9)
  assert_eq(mults[0], 4)
  assert_eq(mults[mults.length() - 1], 4)
  assert_eq(knots.length(), 3)
  let kinked = BSplineApproxInterp::new(simple_points(), 5, degree=3)
  kinked.interpolate_point(1, with_kink=true)
  let (knots, mults) = kinked.compute_knots(5, params)
  assert_true(mults.fold(init=0, (a, b) => a + b) >= 9)
  let mut found = false
  for i, k in knots {
    if (k - params[1]).abs() <= 1.0e-4 * params[1] {
      assert_true(mults[i] >= 3)
      found = true
    }
  }
  assert_true(found)
  let e = error_of(fn() raise GordonError {
    interp.compute_knots(3, params) |> ignore
  })
  assert_eq(e, Error("Number of control points too small!", MathError))
}

///|
test "BSplineApproxInterp fit_curve" {
  let interp = BSplineApproxInterp::new(linear_points(), 3, degree=1)
  let result = interp.fit_curve()
  assert_true(result.error() >= 0.0 && result.error() < 1.0e-6)
  let params = interp.compute_parameters(0.5)
  for i, p in linear_points() {
    assert_pnt_near(result.curve().value(params[i]), p, tol=1.0e-6)
  }
  let result = BSplineApproxInterp::new(linear_points(), 3, degree=1).fit_curve_optimal()
  assert_true(result.error() < 1.0e-6)
  for i, p in linear_points() {
    assert_pnt_near(result.curve().value(params[i]), p, tol=1.0e-6)
  }
}

///|
test "BSplineApproxInterp fit_curve with interpolation and kinks" {
  let interp = BSplineApproxInterp::new(simple_points(), 4, degree=3)
  interp.interpolate_point(0)
  interp.interpolate_point(3)
  let result = interp.fit_curve()
  let params = interp.compute_parameters(0.5)
  assert_pnt_near(result.curve().value(params[0]), p3(0, 0, 0), tol=1.0e-6)
  assert_pnt_near(result.curve().value(params[3]), p3(3, 0, 0), tol=1.0e-6)
  let interp = BSplineApproxInterp::new(simple_points(), 5, degree=2)
  interp.interpolate_point(1, with_kink=true)
  let result = interp.fit_curve()
  let kink = params[1]
  let c = result.curve()
  let mut found = false
  for i in 1..<=c.nb_knots() {
    if (c.knot(i) - kink).abs() <= 1.0e-4 * kink {
      assert_true(c.multiplicity(i) >= 2)
      found = true
    }
  }
  assert_true(found)
  assert_pnt_near(c.value(kink), p3(1, 1, 0), tol=1.0e-9)
}

///|
test "BSplineApproxInterp closed curve" {
  let interp = BSplineApproxInterp::new(
    closed_points(),
    6,
    degree=3,
    continuous_if_closed=true,
  )
  interp.interpolate_point(0)
  interp.interpolate_point(4)
  let c = interp.fit_curve().curve()
  // C1 and C2 at the seam
  assert_pnt_near(c.dn(0.0, 1), c.dn(1.0, 1), tol=1.0e-9)
  assert_pnt_near(c.dn(0.0, 2), c.dn(1.0, 2), tol=1.0e-9)
}

///|
test "project_on_curve" {
  let curve = BSplineCurve::new(
    [p3(0, 0, 0), p3(2, 0, 0)],
    [0.0, 1.0],
    [2, 2],
    1,
  )
  let (t, d) = project_on_curve(p3(1, 0, 0), curve, 0.5)
  assert_near(t, 0.5, tol=1.0e-6)
  assert_true(d < 1.0e-6)
  let (t, d) = project_on_curve(p3(1, 1, 0), curve, 0.5)
  assert_near(t, 0.5, tol=1.0e-6)
  assert_near(d, 1.0, tol=1.0e-6)
}
