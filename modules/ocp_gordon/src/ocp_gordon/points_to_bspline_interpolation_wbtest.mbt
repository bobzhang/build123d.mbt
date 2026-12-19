// Port of ocp_gordon's tests/test_points_to_bspline_interpolation.py.

///|
test "PointsToBSplineInterpolation validation" {
  let e = error_of(fn() raise GordonError {
    PointsToBSplineInterpolation::new([p3(0, 0, 0), p3(1, 1, 0)], max_degree=0)
    |> ignore
  })
  assert_eq(
    e,
    ValueError("Degree must be larger than 1 in PointsToBSplineInterpolation!"),
  )
  let e = error_of(fn() raise GordonError {
    PointsToBSplineInterpolation::new([p3(0, 0, 0)]) |> ignore
  })
  assert_eq(e, ValueError("Too few points in PointsToBSplineInterpolation"))
  let e = error_of(fn() raise GordonError {
    PointsToBSplineInterpolation::new([p3(0, 0, 0), p3(1, 1, 0)], parameters=[
      0.0,
    ])
    |> ignore
  })
  assert_eq(
    e,
    ValueError(
      "Number of parameters 1 and points 2 don't match in PointsToBSplineInterpolation",
    ),
  )
}

///|
test "PointsToBSplineInterpolation open curves" {
  let pts = [p3(0, 0, 0), p3(1, 0, 0), p3(2, 0, 0)]
  let interp = PointsToBSplineInterpolation::new(pts, max_degree=1)
  let curve = interp.curve()
  assert_eq(curve.degree(), 1)
  assert_eq(curve.nb_poles(), 3)
  for i, p in pts {
    assert_pnt_near(curve.value(interp.params[i]), p, tol=1.0e-8)
  }
  let pts = [p3(0, 0, 0), p3(1, 1, 0), p3(2, 0, 0), p3(3, 1, 0)]
  let interp = PointsToBSplineInterpolation::new(pts, max_degree=3)
  let curve = interp.curve()
  assert_eq(curve.degree(), 3)
  assert_eq(curve.nb_poles(), 4)
  for i, p in pts {
    assert_pnt_near(curve.value(interp.params[i]), p, tol=1.0e-8)
  }
  let interp = PointsToBSplineInterpolation::new(
    [p3(0, 0, 0), p3(1, 1, 0), p3(2, 0, 0)],
    max_degree=2,
  )
  assert_eq(interp.curve().degree(), 2)
}

///|
test "PointsToBSplineInterpolation closed curve" {
  let pts = [p3(0, 0, 0), p3(1, 0, 0), p3(1, 1, 0), p3(0, 1, 0), p3(0, 0, 0)]
  let interp = PointsToBSplineInterpolation::new(
    pts,
    max_degree=3,
    continuous_if_closed=true,
  )
  let curve = interp.curve()
  assert_true(curve.is_closed())
  assert_true(interp.is_closed())
  assert_eq(curve.nb_poles(), pts.length() + interp.degree() - 1)
  for i, p in pts {
    assert_pnt_near(curve.value(interp.params[i]), p, tol=1.0e-6)
  }
  // C2 at the seam
  let (t0, t1) = (curve.first_parameter(), curve.last_parameter())
  assert_pnt_near(curve.dn(t0, 1), curve.dn(t1, 1), tol=1.0e-9)
  assert_pnt_near(curve.dn(t0, 2), curve.dn(t1, 2), tol=1.0e-9)
}

///|
test "PointsToBSplineInterpolation degree, closed and shifting" {
  let pts = [p3(0, 0, 0), p3(1, 1, 0), p3(2, 0, 0), p3(3, 1, 0), p3(4, 0, 0)]
  assert_eq(PointsToBSplineInterpolation::new(pts, max_degree=2).degree(), 2)
  assert_eq(PointsToBSplineInterpolation::new(pts, max_degree=4).degree(), 4)
  let square = [p3(0, 0, 0), p3(1, 0, 0), p3(1, 1, 0), p3(0, 1, 0), p3(0, 0, 0)]
  let closed = PointsToBSplineInterpolation::new(
    square,
    max_degree=3,
    continuous_if_closed=true,
  )
  assert_eq(closed.degree(), 3)
  assert_true(closed.is_closed())
  assert_true(!closed.needs_shifting())
  assert_true(
    !PointsToBSplineInterpolation::new([p3(0, 0, 0), p3(1, 1, 0), p3(2, 0, 0)]).is_closed(),
  )
  let tri = [p3(0, 0, 0), p3(1, 0, 0), p3(1, 1, 0), p3(0, 0, 0)]
  assert_true(
    PointsToBSplineInterpolation::new(tri, continuous_if_closed=true).is_closed(),
  )
  assert_true(
    !PointsToBSplineInterpolation::new(tri, continuous_if_closed=false).is_closed(),
  )
  let open = PointsToBSplineInterpolation::new(
    [p3(0, 0, 0), p3(1, 1, 0), p3(2, 0, 0), p3(3, 1, 0)],
    max_degree=3,
  )
  assert_true(!open.is_closed())
  assert_true(!open.needs_shifting())
  let even = PointsToBSplineInterpolation::new(
    [p3(0, 0, 0), p3(1, 0, 0), p3(0.5, 1, 0), p3(0, 0, 0)],
    max_degree=2,
    continuous_if_closed=true,
  )
  assert_true(even.is_closed())
  assert_eq(even.degree(), 2)
  assert_true(even.needs_shifting())
  // the shifted even-degree closed curve still interpolates and closes C1
  let c = even.curve()
  assert_true(c.is_closed())
  for i, p in [p3(0, 0, 0), p3(1, 0, 0), p3(0.5, 1, 0), p3(0, 0, 0)] {
    assert_pnt_near(c.value(even.params[i]), p, tol=1.0e-9)
  }
  assert_pnt_near(
    c.dn(c.first_parameter(), 1),
    c.dn(c.last_parameter(), 1),
    tol=1.0e-9,
  )
}
