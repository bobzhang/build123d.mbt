// Port of ocp_gordon's tests/test_interpolate_curve_network.py, with value
// checks of the surfaces where the Python only checks the type.

///|
fn grid_network(
  num_profiles : Int32,
  num_guides : Int32,
  u_range : Double,
  v_range : Double,
) -> (Array[BSplineCurve], Array[BSplineCurve], Array[Array[Pnt]]) raise {
  let pts = Array::makei(num_profiles, i => {
    Array::makei(num_guides, j => {
      let u = i.to_double() * u_range / (num_profiles - 1).to_double()
      let v = j.to_double() * v_range / (num_guides - 1).to_double()
      p3(u, v, 0.5 * @math.sin(u * 0.5) * @math.cos(v * 0.5))
    })
  })
  let profiles = pts.map(row => create_bspline_curve(row))
  let guides = Array::makei(num_guides, j => {
    create_bspline_curve(pts.map(row => row[j]))
  })
  (profiles, guides, pts)
}

///|
fn line_network() -> (Array[BSplineCurve], Array[BSplineCurve]) raise {
  let u1 = curve_from_poles([p3(0, 0, 0), p3(1, 0, 0)], degree=1)
  let u2 = curve_from_poles([p3(0, 1, 0), p3(1, 1, 0)], degree=1)
  let v1 = curve_from_poles([p3(0, 0, 0), p3(0, 1, 0)], degree=1)
  let v2 = curve_from_poles([p3(0.5, 0, 0), p3(0.5, 1, 0)], degree=1)
  let v3 = curve_from_poles([p3(1, 0, 0), p3(1, 1, 0)], degree=1)
  ([u1, u2], [v1, v2, v3])
}

///|
test "interpolate_curve_network basic" {
  let (ucurves, vcurves) = line_network()
  let surface = interpolate_curve_network(ucurves, vcurves)
  // the unit square, flat
  assert_pnt_near(surface.value(0.0, 0.0), p3(0, 0, 0))
  assert_pnt_near(surface.value(1.0, 1.0), p3(1, 1, 0))
  assert_pnt_near(surface.value(0.25, 0.75), p3(0.25, 0.75, 0))
  // the inputs are not modified
  assert_eq(ucurves[0].knots(), [0.0, 1.0])
}

///|
test "interpolate_curve_network grids" {
  let data_set = [
    (3, 4, 5.0, 5.0),
    (4, 6, 5.0, 8.0),
    (4, 4, 8.0, 5.0),
    (5, 6, 5.0, 8.0),
    (7, 8, 8.0, 5.0),
    (8, 8, 3.0, 9.0),
    (9, 9, 5.0, 8.0),
  ]
  for data in data_set {
    let (np, ng, ur, vr) = data
    let (profiles, guides, pts) = grid_network(np, ng, ur, vr)
    let network = InterpolateCurveNetwork::new(profiles, guides, 0.0003)
    let surface = network.surface()
    let pu = network.parameters_profiles()
    let pv = network.parameters_guides()
    assert_eq(pu.length(), ng)
    assert_eq(pv.length(), np)
    // the surface passes through every intersection point
    for i in 0..<np {
      for j in 0..<ng {
        assert_pnt_near(surface.value(pu[j], pv[i]), pts[i][j], tol=3.0e-4)
      }
    }
    // and follows the profiles between them
    let mid = profiles[np / 2]
    let t = 0.37
    let p = surface.value(t, pv[np / 2])
    let (_, d) = project_on_curve(p, mid, t)
    assert_true(d < 1.0e-3)
  }
}

///|
/// misc.concat_two_bsplines for curves meeting end to start
/// (GeomConvert_CompCurveToBSplineCurve with the derivative ratio).
fn concat_two_bsplines(
  c1 : BSplineCurve,
  c2 : BSplineCurve,
) -> BSplineCurve raise {
  let l1 = c1.dn(c1.last_parameter(), 1).magnitude()
  let l2 = c2.dn(c2.first_parameter(), 1).magnitude()
  let ratio = l1 / l2
  let delta1 = ratio * c1.knot(c1.nb_knots()) - c2.knot(1)
  let knots = c1.knots().map(k => ratio * k - delta1)
  let mults = c1.multiplicities()
  mults[mults.length() - 1] = c1.degree()
  for i in 2..<=c2.nb_knots() {
    knots.push(c2.knot(i))
    mults.push(c2.multiplicity(i))
  }
  let poles = c1.poles()
  for i in 2..<=c2.nb_poles() {
    poles.push(c2.pole(i))
  }
  BSplineCurve::new(poles, knots, mults, c1.degree())
}

///|
test "interpolate_curve_network with a kink" {
  let curve1 = BSplineCurve::new(
    [p3(0, 0, 0), p3(2, 0.6, 0), p3(4, 1, 0)],
    [0.0, 1.0],
    [3, 3],
    2,
  )
  let curve2 = BSplineCurve::new(
    [p3(4, 1, 0), p3(6, 0.4, 0), p3(8, 0, 0)],
    [0.0, 1.0],
    [3, 3],
    2,
  )
  let profile1 = concat_two_bsplines(curve1, curve2)
  assert_eq(get_kink_parameters(profile1).length(), 1)
  let profile2 = create_bspline_curve([p3(0, 8, 0), p3(4, 8, 2), p3(8, 8, 0)])
  let profiles = [profile1, profile2]
  let guides = [
    create_bspline_curve([profile1.start_point(), profile2.start_point()]),
    create_bspline_curve([profile1.end_point(), profile2.end_point()]),
  ]
  let surface = interpolate_curve_network(profiles, guides, tolerance=1.0e-6)
  let (u1, u2, v1, v2) = surface.bounds()
  assert_pnt_near(surface.value(u1, v1), p3(0, 0, 0), tol=1.0e-6)
  assert_pnt_near(surface.value(u2, v2), p3(8, 8, 0), tol=1.0e-6)
  guides.push(create_bspline_curve([p3(4.0, 1.0, 0.0), profile2.value(0.5)]))
  let surface = interpolate_curve_network(profiles, guides, tolerance=1.0e-6)
  // the kink of the first profile survives as a full-multiplicity knot
  let (uk, _) = get_kink_parameters_surface(surface)
  assert_eq(uk.length(), 1)
  assert_pnt_near(surface.value(uk[0], 0.0), p3(4, 1, 0), tol=1.0e-6)
}

///|
test "interpolate_curve_network with a single point" {
  let (ucurves, _) = line_network()
  let single = p3(0.5, 0.5, 0)
  let profiles = [
    ucurves[0],
    curve_from_poles([single, single], degree=1),
    ucurves[1],
  ]
  let guides = [
    create_bspline_curve([
      ucurves[0].start_point(),
      single,
      ucurves[1].start_point(),
    ]),
    create_bspline_curve([
      ucurves[0].end_point(),
      single,
      ucurves[1].end_point(),
    ]),
  ]
  let e = error_of(fn() raise GordonError {
    interpolate_curve_network(profiles, guides, tolerance=1.0e-6) |> ignore
  })
  assert_eq(
    e,
    ValueError(
      "Profile#1 is a point. Points are only permitted at the beginning and end.",
    ),
  )
  let profiles = [
    curve_from_poles([single, single], degree=1),
    ucurves[0],
    ucurves[1],
  ]
  let guides = [
    create_bspline_curve([
      single,
      ucurves[0].start_point(),
      ucurves[1].start_point(),
    ]),
    create_bspline_curve([
      single,
      ucurves[0].end_point(),
      ucurves[1].end_point(),
    ]),
  ]
  let surface = interpolate_curve_network(profiles, guides, tolerance=1.0e-6)
  let (u1, u2, v1, _) = surface.bounds()
  // the side at the point degenerates to it
  assert_pnt_near(surface.value(u1, v1), single, tol=1.0e-6)
  assert_pnt_near(surface.value(u2, v1), single, tol=1.0e-6)
}

///|
test "InterpolateCurveNetwork input checks" {
  let (ucurves, vcurves) = line_network()
  let e = error_of(fn() raise GordonError {
    InterpolateCurveNetwork::new([ucurves[0]], vcurves, 1.0e-4) |> ignore
  })
  assert_eq(
    e,
    InvalidInput(
      "There must be at least two profiles for the curve network interpolation.",
    ),
  )
  let e = error_of(fn() raise GordonError {
    InterpolateCurveNetwork::new(ucurves, [vcurves[0]], 1.0e-4) |> ignore
  })
  assert_eq(
    e,
    InvalidInput(
      "There must be at least two guides for the curve network interpolation.",
    ),
  )
  // duplicates are removed
  let dup_u = curve_from_poles([p3(0, 0, 0), p3(1, 0, 0)], degree=1)
  let net = InterpolateCurveNetwork::new(
    [ucurves[0], dup_u, ucurves[1]],
    vcurves,
    1.0e-4,
  )
  assert_eq(net.profiles.length(), 2)
  let dup_v = curve_from_poles([p3(0, 0, 0), p3(0, 1, 0)], degree=1)
  let net = InterpolateCurveNetwork::new(
    ucurves,
    [vcurves[0], dup_v, vcurves[1]],
    1.0e-4,
  )
  assert_eq(net.guides.length(), 2)
  let e = error_of(fn() raise GordonError {
    InterpolateCurveNetwork::new([ucurves[0], dup_u], vcurves, 1.0e-4) |> ignore
  })
  assert_eq(
    e,
    InvalidInput(
      "There must be at least two unique profiles for the curve network interpolation.",
    ),
  )
  let e = error_of(fn() raise GordonError {
    InterpolateCurveNetwork::new(ucurves, [vcurves[0], dup_v], 1.0e-4) |> ignore
  })
  assert_eq(
    e,
    InvalidInput(
      "There must be at least two unique guides for the curve network interpolation.",
    ),
  )
}

///|
test "InterpolateCurveNetwork accessors" {
  let (ucurves, vcurves) = line_network()
  let net = InterpolateCurveNetwork::new(ucurves, vcurves, 1.0e-4)
  let s = net.surface()
  let sp = net.surface_profiles()
  let sg = net.surface_guides()
  let si = net.surface_intersections()
  assert_eq(net.parameters_profiles().length(), 3)
  assert_eq(net.parameters_guides().length(), 2)
  // all four interpolate the corners
  for surf in [s, sp, sg, si] {
    assert_pnt_near(surf.value(1.0, 1.0), p3(1, 1, 0))
  }
}

///|
test "clamp" {
  assert_eq(clamp_int(5, 0, 10), 5)
  assert_eq(clamp_int(-1, 0, 10), 0)
  assert_eq(clamp_int(11, 0, 10), 10)
  let e = error_of(fn() raise GordonError { clamp_int(5, 10, 0) |> ignore })
  assert_eq(e, ValueError("Minimum may not be larger than maximum in clamp!"))
}

///|
test "interpolate_curve_network with zero-length inputs" {
  let profiles = [
    curve_from_poles([p3(0, 0, 0), p3(0, 0, 0)], degree=1),
    create_bspline_curve([p3(0, 1, 0), p3(1, 1, 0)]),
    curve_from_poles([p3(0, 2, 0), p3(0, 2, 0)], degree=1),
  ]
  let guides = [
    create_bspline_curve([p3(0, 0, 0), p3(0, 2, 0)]),
    create_bspline_curve([p3(0, 0, 0), p3(0.5, 1, 0), p3(0, 2, 0)]),
    create_bspline_curve([p3(0, 0, 0), p3(1, 1, 0), p3(0, 2, 0)]),
  ]
  let surface = interpolate_curve_network(profiles, guides)
  assert_pnt_near(surface.value(0.5, 0.5), p3(0.5, 1, 0), tol=1.0e-4)
}
