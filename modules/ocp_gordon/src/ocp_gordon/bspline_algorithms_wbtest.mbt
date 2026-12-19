// Port of ocp_gordon's tests/test_bspline_algorithms.py (the conversion of
// circles and ellipses, which needs OpenCascade, is tested in the root
// module's gordon_test.mbt).

///|
fn assert_list_near(
  a : Array[Double],
  b : Array[Double],
  tol~ : Double = 1.0e-7,
) -> Unit raise {
  assert_eq(a.length(), b.length())
  for i in 0..<a.length() {
    assert_near(a[i], b[i], tol~)
  }
}

///|
fn simple_bspline_curve() -> BSplineCurve raise {
  BSplineCurve::new(
    [p3(0, 0, 0), p3(1, 1, 0), p3(2, -1, 0), p3(3, 0, 0)],
    [0.0, 0.5, 1.0],
    [3, 1, 3],
    2,
  )
}

///|
test "linspace_with_breaks" {
  let r = linspace_with_breaks(0.0, 1.0, 5, [0.25, 0.75])
  assert_list_near(r, [0.0, 0.25, 0.5, 0.75, 1.0])
  let r = linspace_with_breaks(0.0, 1.0, 5, [0.0, 0.5, 1.0])
  assert_list_near(r, [0.0, 0.25, 0.5, 0.75, 1.0])
  let r = linspace_with_breaks(0.0, 1.0, 5, [-0.1, 1.1])
  assert_eq(r.length(), 7)
  assert_near(r[0], -0.1)
  assert_near(r[1], 0.0)
  assert_near(r[6], 1.1)
}

///|
test "is_u_dir_closed / is_v_dir_closed" {
  assert_true(
    is_u_dir_closed(
      [[p3(0, 0, 0), p3(1, 0, 0)], [p3(0, 0, 0), p3(1, 0, 0)]],
      1.0e-6,
    ),
  )
  assert_true(
    !is_u_dir_closed(
      [[p3(0, 0, 0), p3(1, 0, 0)], [p3(0, 1, 0), p3(1, 1, 0)]],
      1.0e-6,
    ),
  )
  assert_true(
    is_v_dir_closed(
      [[p3(0, 0, 0), p3(0, 0, 0)], [p3(0, 1, 0), p3(0, 1, 0)]],
      1.0e-6,
    ),
  )
  assert_true(
    !is_v_dir_closed(
      [[p3(0, 0, 0), p3(1, 0, 0)], [p3(0, 1, 0), p3(1, 1, 0)]],
      1.0e-6,
    ),
  )
}

///|
test "compute_params_bspline_curve" {
  let params = compute_params_bspline_curve([
    p3(0, 0, 0),
    p3(1, 0, 0),
    p3(2, 0, 0),
  ])
  assert_list_near(params, [0.0, 0.5, 1.0])
  let params = compute_params_bspline_curve([
    p3(0, 0, 0),
    p3(1, 0, 0),
    p3(3, 0, 0),
    p3(4, 0, 0),
  ])
  let s2 = 2.0.sqrt()
  assert_list_near(params, [0.0, 1.0 / (2.0 + s2), (1.0 + s2) / (2.0 + s2), 1.0])
}

///|
test "get_kink_parameters" {
  assert_eq(get_kink_parameters(simple_bspline_curve()).length(), 0)
  let curve = BSplineCurve::new(
    [p3(0, 0, 0), p3(1, 1, 0), p3(1, 0, 0), p3(2, 1, 0), p3(3, 0, 0)],
    [0.0, 0.5, 1.0],
    [3, 2, 3],
    2,
  )
  let kinks = get_kink_parameters(curve)
  assert_eq(kinks.length(), 1)
  assert_near(kinks[0], 0.5)
}

///|
test "trim_curve" {
  let c = simple_bspline_curve()
  let t = trim_curve(c, 0.25, 0.75)
  assert_near(t.first_parameter(), 0.25)
  assert_near(t.last_parameter(), 0.75)
  assert_pnt_near(t.value(0.6), c.value(0.6), tol=1.0e-12)
  assert_true(!t.is_equal(c, 1.0e-9))
}

///|
test "match_parameter_range" {
  let c = simple_bspline_curve()
  let c2 = BSplineCurve::new(
    [p3(0, 0, 0), p3(1, 1, 0), p3(2, -1, 0), p3(3, 0, 0)],
    [0.5, 1.0, 1.5],
    [3, 1, 3],
    2,
  )
  let curves = [c.copy(), c2]
  match_parameter_range(curves)
  assert_near(curves[1].first_parameter(), c.first_parameter())
  assert_near(curves[1].last_parameter(), c.last_parameter())
  assert_near(curves[0].first_parameter(), c.first_parameter())
  assert_near(curves[0].last_parameter(), c.last_parameter())
}

///|
test "match_degree" {
  let c1 = simple_bspline_curve()
  let c2 = BSplineCurve::new(
    [p3(0, 0, 0), p3(1, 1, 0), p3(2, -1, 0), p3(3, 1, 0), p3(4, 0, 0)],
    [0.0, 0.5, 1.0],
    [4, 1, 4],
    3,
  )
  let curves = [c1.copy(), c2]
  match_degree(curves)
  assert_eq(curves[0].degree(), 3)
  assert_eq(curves[1].degree(), 3)
  assert_pnt_near(curves[0].value(0.3), c1.value(0.3), tol=1.0e-12)
}

///|
test "reparametrize_bspline" {
  let c = simple_bspline_curve()
  let r = c.copy()
  reparametrize_bspline(r, 10.0, 20.0)
  assert_near(r.first_parameter(), 10.0)
  assert_near(r.last_parameter(), 20.0)
  assert_pnt_near(r.value(15.0), c.value(0.5), tol=1.0e-6)
}

///|
test "to_bsplines and scale" {
  let c = simple_bspline_curve()
  let b = to_bsplines([c])
  assert_eq(b.length(), 1)
  assert_true(b[0].is_equal(c, 1.0e-12))
  let s = scale_curve(c)
  assert_true(s > 0.0 && s < 10.0)
  let line = BSplineCurve::new(
    [p3(0, 0, 0), p3(10, 0, 0)],
    [0.0, 1.0],
    [2, 2],
    1,
  )
  assert_near(scale_curves([c, line]), 10.0, tol=1.0)
}

///|
test "get_kink_parameters_surface" {
  let s = BSplineSurface::new(
    [[p3(0, 0, 0), p3(1, 0, 0)], [p3(0, 1, 0), p3(1, 1, 0)]],
    [0.0, 1.0],
    [0.0, 1.0],
    [2, 2],
    [2, 2],
    1,
    1,
  )
  let (u, v) = get_kink_parameters_surface(s)
  assert_eq(u.length(), 0)
  assert_eq(v.length(), 0)
}

///|
test "knots_from_curve_parameters" {
  let params = [0.0, 0.25, 0.5, 0.75, 1.0]
  let knots = knots_from_curve_parameters(params, 2)
  assert_list_near(knots, [0.0, 0.0, 0.0, 0.375, 0.625, 1.0, 1.0, 1.0])
  let knots = knots_from_curve_parameters(params.copy(), 2, closed_curve=true)
  assert_eq(knots.length(), 9)
  assert_true(knots[0] <= knots[1] && knots[8] >= knots[7])
  let knots = knots_from_curve_parameters(params.copy(), 3, closed_curve=true)
  assert_eq(knots.length(), 11)
  assert_true(knots[0] <= knots[1] && knots[10] >= knots[9])
  let e = error_of(fn() raise GordonError {
    knots_from_curve_parameters([0.0], 2) |> ignore
  })
  assert_eq(e, ValueError("Parameters must contain two or more elements."))
}

///|
test "compute_params_bspline_surf" {
  let pts = Array::makei(3, i => {
    Array::makei(3, j => p3(j.to_double(), i.to_double(), 0.0))
  })
  let (pu, pv) = compute_params_bspline_surf(pts)
  assert_list_near(pu, [0.0, 0.5, 1.0])
  assert_list_near(pv, [0.0, 0.5, 1.0])
}

///|
test "insert_knot_with_multiplicity" {
  let knots = [0.0, 0.5, 1.0]
  let mults = [4, 1, 4]
  insert_knot_with_multiplicity(0.25, 3, 3, knots, mults)
  insert_knot_with_multiplicity(0.5, 3, 3, knots, mults)
  assert_eq(knots, [0.0, 0.25, 0.5, 1.0])
  assert_eq(mults, [4, 3, 3, 4])
  let e = error_of(fn() raise GordonError {
    insert_knot_with_multiplicity(2.0, 1, 3, knots, mults)
  })
  assert_eq(e, Error("knot out of range", InvalidArgument))
}

///|
test "reparametrize_bspline_continuously_approx" {
  let c = create_bspline_curve([
    p3(0, 0, 0),
    p3(1, 1, 0),
    p3(2, 0.5, 0),
    p3(3, 0, 1),
    p3(4, 1, 0),
  ])
  reparametrize_bspline(c, 0.0, 1.0)
  let old_p = [0.0, 0.3, 0.6, 1.0]
  let new_p = [0.0, 0.5, 0.7, 1.0]
  let r = reparametrize_bspline_continuously_approx(c, old_p, new_p, 20)
  // the old parameters' points now sit at the new parameters
  for i in 0..<old_p.length() {
    assert_pnt_near(r.curve().value(new_p[i]), c.value(old_p[i]), tol=1.0e-9)
  }
  assert_true(r.error() < 1.0e-3)
  let e = error_of(fn() raise GordonError {
    reparametrize_bspline_continuously_approx(c, [0.0, 1.0], [0.0], 20)
    |> ignore
  })
  assert_eq(e, Error("parameter sizes dont match", GenericError))
}
