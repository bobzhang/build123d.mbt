// Port of ocp_gordon's tests/test_curves_to_surface.py.

///|
fn periodic_curve(poles : Array[Pnt], degree : Int32) -> BSplineCurve raise {
  let n = poles.length()
  BSplineCurve::new(
    poles,
    Array::makei(n + 1, i => i.to_double()),
    Array::make(n + 1, 1),
    degree,
    periodic=true,
  )
}

///|
test "clamp_bspline" {
  let poles = [p3(0, 0, 0), p3(1, 1, 0), p3(2, 0, 0), p3(1, -1, 0), p3(0, 0, 0)]
  let periodic = periodic_curve(poles, 2)
  assert_true(periodic.is_periodic())
  let reference = periodic.copy()
  let clamped = clamp_bspline(periodic).unwrap()
  assert_true(!clamped.is_periodic())
  assert_near(clamped.first_parameter(), reference.first_parameter())
  assert_near(clamped.last_parameter(), reference.last_parameter())
  // same geometry, now clamped at its ends
  for i in 0..<=20 {
    let u = 5.0 * i.to_double() / 20.0
    assert_pnt_near(clamped.value(u), reference.value(u), tol=1.0e-12)
  }
  assert_eq(clamped.multiplicity(1), 3)
  assert_pnt_near(clamped.pole(1), reference.value(0.0), tol=1.0e-12)
  let open = curve_from_poles(poles[0:4].to_owned(), degree=2)
  assert_true(clamp_bspline(open) is None)
}

///|
fn two_lines() -> (BSplineCurve, BSplineCurve) raise {
  (
    curve_from_poles([p3(0, 0, 0), p3(1, 0, 0), p3(2, 0, 0)], degree=1),
    curve_from_poles([p3(0, 1, 1), p3(1, 1, 1), p3(2, 1, 1)], degree=1),
  )
}

///|
test "CurvesToSurface basic" {
  let (c1, c2) = two_lines()
  let surface = CurvesToSurface::new([c1, c2]).surface()
  assert_true(surface.nb_u_poles() > 0 && surface.nb_v_poles() > 0)
  assert_eq(surface.u_degree(), 1)
  assert_true(surface.v_degree() >= 1)
  let skinner = CurvesToSurface::new([c1, c2], parameters=[0.0, 1.0])
  let s = skinner.surface()
  assert_eq(skinner.get_parameters(), [0.0, 1.0])
  let (u1, u2, v1, v2) = s.bounds()
  assert_pnt_near(s.value(u1, v1), c1.value(0.0), tol=1.0e-4)
  assert_pnt_near(s.value(u2, v1), c1.value(1.0), tol=1.0e-4)
  assert_pnt_near(s.value(u1, v2), c2.value(0.0), tol=1.0e-4)
  assert_pnt_near(s.value(u2, v2), c2.value(1.0), tol=1.0e-4)
  assert_pnt_near(s.value(0.5, 0.5), p3(1, 0.5, 0.5), tol=1.0e-12)
}

///|
test "CurvesToSurface empty input" {
  let e = error_of(fn() raise GordonError {
    CurvesToSurface::new([]).surface() |> ignore
  })
  assert_eq(e, RuntimeError("Surface could not be created."))
}

///|
test "CurvesToSurface set_max_degree" {
  let (c1, c2) = two_lines()
  let skinner = CurvesToSurface::new([c1, c2])
  assert_eq(skinner.surface().v_degree(), 1)
  skinner.set_max_degree(2)
  assert_eq(skinner.surface().v_degree(), 1)
  let c3 = curve_from_poles([p3(0, 2, 0), p3(1, 2, 0), p3(2, 2, 0)], degree=1)
  let c4 = curve_from_poles([p3(0, 3, 1), p3(1, 3, 1), p3(2, 3, 1)], degree=1)
  let more = CurvesToSurface::new([c1, c2, c3, c4])
  assert_eq(more.surface().v_degree(), 3)
  more.set_max_degree(2)
  assert_eq(more.surface().v_degree(), 2)
  let e = error_of(fn() raise GordonError { skinner.set_max_degree(0) })
  assert_eq(e, ValueError("Degree must be positive."))
}

///|
test "CurvesToSurface closed continuity" {
  let (c1, c2) = two_lines()
  let c3 = curve_from_poles([p3(0, 0, 0), p3(1, 0, 0), p3(2, 0, 0)], degree=1)
  let skinner = CurvesToSurface::new([c1, c2, c3], continuous_if_closed=true)
  let surface = skinner.surface()
  let (_, _, v1, v2) = surface.bounds()
  // closed along V: the first and last curves coincide
  assert_pnt_near(surface.value(0.3, v1), surface.value(0.3, v2), tol=1.0e-12)
  assert_pnt_near(surface.value(0.3, v1), c1.value(0.3), tol=1.0e-12)
}

///|
test "CurvesToSurface parameter mismatch" {
  let (c1, c2) = two_lines()
  let e = error_of(fn() raise GordonError {
    CurvesToSurface::new([c1, c2], parameters=[0.0]).surface() |> ignore
  })
  assert_eq(
    e,
    Error(
      "The amount of given parameters has to be equal to the amount of given B-splines!",
      MathError,
    ),
  )
}
