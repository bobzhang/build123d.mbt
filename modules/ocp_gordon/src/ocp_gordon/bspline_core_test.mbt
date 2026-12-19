// Checks of the OCCT-equivalent B-spline operations: knot insertion,
// degree elevation, segmentation, knot removal and reversal keep the
// curve's geometry.

///|
fn sample_curve() -> @ocp_gordon.BSplineCurve raise {
  @ocp_gordon.interpolate_points([
    @ocp_gordon.Pnt::new(0.0, 0.0, 0.0),
    @ocp_gordon.Pnt::new(1.0, 2.0, 0.5),
    @ocp_gordon.Pnt::new(2.0, 1.5, -0.5),
    @ocp_gordon.Pnt::new(3.5, 0.0, 1.0),
    @ocp_gordon.Pnt::new(4.0, -1.0, 0.0),
    @ocp_gordon.Pnt::new(5.0, 0.5, 0.2),
  ])
}

///|
fn max_deviation(
  a : @ocp_gordon.BSplineCurve,
  b : @ocp_gordon.BSplineCurve,
  u0 : Double,
  u1 : Double,
) -> Double {
  let mut m = 0.0
  for i in 0..<=50 {
    let u = u0 + (u1 - u0) * i.to_double() / 50.0
    let d = a.value(u).distance(b.value(u))
    if d > m {
      m = d
    }
  }
  m
}

///|
test "interpolate passes through the points" {
  let c = sample_curve()
  assert_eq(c.degree(), 3)
  assert_eq(c.nb_poles(), 8)
  let p = c.value(c.knot(3))
  assert_true(p.distance(@ocp_gordon.Pnt::new(2.0, 1.5, -0.5)) < 1.0e-12)
  assert_true(
    c.end_point().distance(@ocp_gordon.Pnt::new(5.0, 0.5, 0.2)) < 1.0e-12,
  )
}

///|
test "insert knots, elevate degree, remove knots" {
  let c = sample_curve()
  let u0 = c.first_parameter()
  let u1 = c.last_parameter()
  let d = c.copy()
  d.insert_knot(0.3 * u1, mult=2)
  assert_eq(d.nb_poles(), 10)
  assert_true(max_deviation(c, d, u0, u1) < 1.0e-12)
  let e = c.copy()
  e.increase_degree(5)
  assert_eq(e.degree(), 5)
  assert_eq(e.multiplicities(), [6, 3, 3, 3, 3, 6])
  assert_true(max_deviation(c, e, u0, u1) < 1.0e-12)
  // the knot inserted twice comes out again
  let idx = 3
  assert_true(d.remove_knot(idx, 0, 1.0e-9))
  assert_eq(d.nb_poles(), 8)
  assert_true(max_deviation(c, d, u0, u1) < 1.0e-9)
  // an original knot cannot be removed exactly
  let f = c.copy()
  assert_true(!f.remove_knot(3, 0, 1.0e-9))
}

///|
test "segment and reverse" {
  let c = sample_curve()
  let u0 = c.first_parameter()
  let u1 = c.last_parameter()
  let a = u0 + 0.21 * (u1 - u0)
  let b = u0 + 0.77 * (u1 - u0)
  let s = c.copy()
  s.segment(a, b)
  assert_true((s.first_parameter() - a).abs() < 1.0e-15)
  assert_true((s.last_parameter() - b).abs() < 1.0e-15)
  assert_true(max_deviation(c, s, a, b) < 1.0e-12)
  let r = c.copy()
  r.reverse()
  assert_true(r.value(u0).distance(c.value(u1)) < 1.0e-12)
  let m = 0.4 * u1
  assert_true(r.value(u0 + u1 - m).distance(c.value(m)) < 1.0e-12)
}

///|
test "rational curve: a quarter circle" {
  let w = 2.0.sqrt() / 2.0
  let c = @ocp_gordon.BSplineCurve::new(
    [
      @ocp_gordon.Pnt::new(1.0, 0.0, 0.0),
      @ocp_gordon.Pnt::new(1.0, 1.0, 0.0),
      @ocp_gordon.Pnt::new(0.0, 1.0, 0.0),
    ],
    [0.0, 1.0],
    [3, 3],
    2,
    weights=[1.0, w, 1.0],
  )
  assert_true(c.is_rational())
  for i in 0..<=10 {
    let p = c.value(i.to_double() / 10.0)
    assert_true((p.magnitude() - 1.0).abs() < 1.0e-14)
  }
  let e = c.copy()
  e.increase_degree(4)
  e.insert_knot(0.37)
  assert_true(max_deviation(c, e, 0.0, 1.0) < 1.0e-14)
  let (_, d1) = c.d1(0.0)
  assert_true(d1.distance(@ocp_gordon.Pnt::new(0.0, 2.0 * w, 0.0)) < 1.0e-12)
}
