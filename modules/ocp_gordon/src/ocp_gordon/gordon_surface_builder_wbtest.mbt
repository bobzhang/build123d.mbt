// Port of ocp_gordon's tests/test_gordon_surface_builder.py.

///|
test "GordonSurfaceBuilder basic construction" {
  let profiles = [0.0, 1.0, 2.0].map(k => {
    curve_from_poles([p3(0, k, k), p3(1, k, k), p3(2, k, k)], degree=1)
  })
  let guides = [0.0, 2.0 / 3.0, 4.0 / 3.0, 2.0].map(x => {
    curve_from_poles([p3(x, 0, 0), p3(x, 1, 1), p3(x, 2, 2)], degree=1)
  })
  let pu = [0.0, 1.0 / 3.0, 2.0 / 3.0, 1.0]
  let pv = [0.0, 0.5, 1.0]
  let tolerance = 1.0e-6
  let builder = GordonSurfaceBuilder::new(profiles, guides, pu, pv, tolerance)
  let gordon = builder.surface_gordon()
  let sp = builder.surface_profiles()
  let sg = builder.surface_guides()
  let si = builder.surface_intersections()
  assert_true(gordon.nb_u_poles() > 0 && gordon.nb_v_poles() > 0)
  // the three surfaces share degrees and knots
  assert_eq(sp.u_knots(), sg.u_knots())
  assert_eq(sg.v_knots(), si.v_knots())
  let (u1, u2, v1, v2) = gordon.bounds()
  assert_pnt_near(gordon.value(u1, v1), profiles[0].value(0.0), tol=tolerance)
  assert_pnt_near(gordon.value(u1, v1), guides[0].value(0.0), tol=tolerance)
  assert_pnt_near(gordon.value(u2, v1), profiles[0].value(1.0), tol=tolerance)
  assert_pnt_near(gordon.value(u2, v1), guides[3].value(0.0), tol=tolerance)
  assert_pnt_near(gordon.value(u1, v2), profiles[2].value(0.0), tol=tolerance)
  assert_pnt_near(gordon.value(u1, v2), guides[0].value(1.0), tol=tolerance)
  assert_pnt_near(gordon.value(u2, v2), profiles[2].value(1.0), tol=tolerance)
  assert_pnt_near(gordon.value(u2, v2), guides[3].value(1.0), tol=tolerance)
  // the network is planar, so is the surface
  assert_pnt_near(gordon.value(0.4, 0.7), p3(0.8, 1.4, 1.4), tol=1.0e-9)
}

///|
test "GordonSurfaceBuilder insufficient curves" {
  let profile1 = curve_from_poles(
    [p3(0, 0, 0), p3(1, 0.5, 0), p3(2, 0, 0)],
    degree=1,
  )
  let guide1 = curve_from_poles(
    [p3(0, 0, 0), p3(0, 1, 1), p3(0, 2, 2)],
    degree=1,
  )
  let e = error_of(fn() raise GordonError {
    GordonSurfaceBuilder::new(
      [profile1],
      [guide1],
      [0.0, 1.0],
      [0.0, 1.0],
      1.0e-6,
    ).surface_gordon()
    |> ignore
  })
  assert_eq(
    e,
    Error(
      "There must be at least two profiles for the gordon surface.",
      MathError,
    ),
  )
  let profile2 = curve_from_poles([p3(0, 0, 0), p3(1, 1, 1)], degree=1)
  let e = error_of(fn() raise GordonError {
    GordonSurfaceBuilder::new(
      [profile1, profile2],
      [guide1],
      [0.0, 1.0],
      [0.0, 1.0],
      1.0e-6,
    ).surface_gordon()
    |> ignore
  })
  assert_eq(
    e,
    Error(
      "There must be at least two guides for the gordon surface.",
      MathError,
    ),
  )
}
