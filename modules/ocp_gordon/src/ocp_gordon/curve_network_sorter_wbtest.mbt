// Port of ocp_gordon's tests/test_curve_network_sorter.py.

///|
fn line(a : Pnt, b : Pnt) -> BSplineCurve raise {
  BSplineCurve::new([a, b], [0.0, 1.0], [2, 2], 1)
}

///|
fn sorter_curves() -> (Array[BSplineCurve], Array[BSplineCurve]) raise {
  (
    [
      line(p3(0, 0, 0), p3(1, 0, 0)),
      line(p3(0, 1, 0), p3(1, 1, 0)),
      line(p3(0, 2, 0), p3(1, 2, 0)),
    ],
    [
      line(p3(0, 0, 0), p3(0, 2, 0)),
      line(p3(0.5, 0, 0), p3(0.5, 2, 0)),
      line(p3(1, 0, 0), p3(1, 2, 0)),
    ],
  )
}

///|
fn sorter_curves_with_zero_length() -> (
  Array[BSplineCurve],
  Array[BSplineCurve],
) raise {
  (
    [
      line(p3(0, 0, 0), p3(0, 0, 0)),
      line(p3(0, 1, 0), p3(1, 1, 0)),
      line(p3(0, 2, 0), p3(0, 2, 0)),
    ],
    [
      line(p3(0, 0, 0), p3(0, 2, 0)),
      line(p3(0.5, 0, 0), p3(0.5, 0, 0)),
      line(p3(1, 0, 0), p3(1, 2, 0)),
    ],
  )
}

///|
fn zero_params() -> (Array[Array[Double]], Array[Array[Double]]) {
  (
    [[0.0, 0.0, 0.0], [0.2, 0.0, 0.8], [0.0, 0.0, 0.0]],
    [[0.0, 0.0, 0.0], [0.5, 0.0, 0.7], [0.0, 0.0, 0.0]],
  )
}

///|
fn default_params() -> (Array[Array[Double]], Array[Array[Double]]) {
  (
    [[0.1, 0.5, 0.9], [0.2, 0.6, 0.8], [0.3, 0.7, 0.75]],
    [[0.1, 0.2, 0.3], [0.5, 0.6, 0.7], [0.9, 0.8, 0.75]],
  )
}

///|
test "CurveNetworkSorter constructor" {
  let (profiles, guides) = sorter_curves()
  let (pp, pg) = default_params()
  let sorter = CurveNetworkSorter::new(profiles, guides, pp, pg)
  assert_eq(sorter.n_profiles(), 3)
  assert_eq(sorter.n_guides(), 3)
  assert_true(!sorter.has_performed)
  let e = error_of(fn() raise GordonError {
    CurveNetworkSorter::new(profiles, guides, [[0.1, 0.5]], pg) |> ignore
  })
  assert_eq(
    e,
    Error("Invalid row size of parms_inters_profiles matrix.", GenericError),
  )
  let e = error_of(fn() raise GordonError {
    CurveNetworkSorter::new(profiles, guides, [[0.1], [0.2], [0.3]], pg)
    |> ignore
  })
  assert_eq(
    e,
    Error("Invalid col size of parms_inters_profiles matrix.", GenericError),
  )
}

///|
test "CurveNetworkSorter swap" {
  let (profiles, guides) = sorter_curves()
  let (pp, pg) = default_params()
  let sorter = CurveNetworkSorter::new(profiles.copy(), guides.copy(), pp, pg)
  sorter.swap_profiles(0, 2)
  assert_true(physical_equal(sorter.profiles[0], profiles[2]))
  assert_true(physical_equal(sorter.profiles[2], profiles[0]))
  assert_eq(sorter.profile_indices(), ["2", "1", "0"])
  assert_eq(sorter.parms_inters_profiles[0], [0.3, 0.7, 0.75])
  assert_eq(sorter.parms_inters_guides[0], [0.9, 0.8, 0.75])
  let (pp, pg) = default_params()
  let sorter = CurveNetworkSorter::new(profiles.copy(), guides.copy(), pp, pg)
  sorter.swap_guides(0, 2)
  assert_true(physical_equal(sorter.guides[0], guides[2]))
  assert_eq(sorter.guide_indices(), ["2", "1", "0"])
  assert_eq(sorter.parms_inters_profiles.map(r => r[0]), [0.9, 0.8, 0.75])
  assert_eq(sorter.parms_inters_guides.map(r => r[0]), [0.3, 0.7, 0.75])
}

///|
test "CurveNetworkSorter reverse" {
  let (profiles, guides) = sorter_curves()
  profiles[1] = line(p3(0.2, 1, 0), p3(0.8, 1, 0))
  let (pp, pg) = default_params()
  pp[1] = [0.7, 0.5, 0.3]
  let sorter = CurveNetworkSorter::new(profiles, guides, pp, pg)
  sorter.reverse_profile(1)
  assert_eq(sorter.profiles[1].first_parameter(), 0.0)
  assert_eq(sorter.profiles[1].last_parameter(), 1.0)
  assert_list_near(sorter.parms_inters_profiles[1], [0.3, 0.5, 0.7])
  assert_eq(sorter.profile_indices()[1], "-1")
  assert_pnt_near(sorter.profiles[1].start_point(), p3(0.8, 1, 0))
  let (profiles, guides) = sorter_curves()
  guides[1] = line(p3(0.5, 0.3, 0), p3(0.5, 0.7, 0))
  let (pp, pg) = default_params()
  pg[0][1] = 0.6
  pg[1][1] = 0.4
  pg[2][1] = 0.2
  let sorter = CurveNetworkSorter::new(profiles, guides, pp, pg)
  sorter.reverse_guide(1)
  assert_list_near(sorter.parms_inters_guides.map(r => r[1]), [0.4, 0.6, 0.8])
  assert_eq(sorter.guide_indices()[1], "-1")
}

///|
test "CurveNetworkSorter get_start_curve_indices" {
  let (profiles, guides) = sorter_curves()
  let sorter = CurveNetworkSorter::new(
    profiles,
    guides,
    [[0.1, 0.5, 0.9], [0.6, 0.2, 0.8], [0.7, 0.3, 0.75]],
    [[0.1, 0.2, 0.3], [0.5, 0.6, 0.7], [0.9, 0.8, 0.75]],
  )
  assert_eq(sorter.get_start_curve_indices(), (0, 0, false))
  let sorter = CurveNetworkSorter::new(
    profiles,
    guides,
    [[0.1, 0.5, 0.9], [0.6, 0.2, 0.8], [0.7, 0.3, 0.75]],
    [[0.9, 0.2, 0.3], [0.5, 0.6, 0.7], [0.1, 0.8, 0.75]],
  )
  assert_eq(sorter.get_start_curve_indices(), (0, 0, true))
  let sorter = CurveNetworkSorter::new(
    profiles,
    guides,
    [[0.5, 0.1, 0.9], [0.9, 0.5, 0.1], [0.1, 0.9, 0.5]],
    [[0.1, 0.8, 0.9], [0.9, 0.1, 0.8], [0.8, 0.9, 0.1]],
  )
  let e = error_of(fn() raise GordonError {
    sorter.get_start_curve_indices() |> ignore
  })
  assert_eq(
    e,
    Error("Cannot find starting curves of curve network.", GenericError),
  )
}

///|
test "CurveNetworkSorter perform" {
  let (profiles, guides) = sorter_curves()
  let pp = [[0.1, 0.2, 0.3], [0.4, 0.5, 0.6], [0.7, 0.8, 0.9]]
  let pg = [[0.1, 0.4, 0.7], [0.2, 0.5, 0.8], [0.3, 0.6, 0.9]]
  let sorter = CurveNetworkSorter::new(
    profiles,
    guides,
    pp.map(r => r.copy()),
    pg.map(r => r.copy()),
  )
  sorter.perform()
  assert_true(sorter.has_performed)
  assert_eq(sorter.parms_inters_profiles, pp)
  assert_eq(sorter.parms_inters_guides, pg)
  assert_eq(sorter.profile_indices(), ["0", "1", "2"])
  assert_eq(sorter.guide_indices(), ["0", "1", "2"])
  let (profiles, guides) = sorter_curves()
  let sorter = CurveNetworkSorter::new(
    profiles,
    guides,
    [[0.5, 0.6, 0.7], [0.4, 0.3, 0.2], [0.8, 0.1, 0.9]],
    [[0.5, 0.2, 0.8], [0.4, 0.3, 0.7], [0.6, 1.0, 0.9]],
  )
  sorter.perform()
  assert_eq(sorter.profile_indices(), ["1", "-0", "-2"])
  assert_eq(sorter.guide_indices(), ["2", "1", "0"])
}

///|
test "CurveNetworkSorter with zero-length curves" {
  let (profiles, guides) = sorter_curves_with_zero_length()
  let (pp, pg) = zero_params()
  let sorter = CurveNetworkSorter::new(profiles, guides, pp, pg)
  assert_eq(sorter.get_start_curve_indices(), (1, 0, false))
  assert_eq(sorter.min_row_index(pp, 1), 0)
  assert_eq(sorter.max_row_index(pp, 1), 2)
  assert_eq(sorter.min_col_index(pg, 0), 1)
  assert_eq(sorter.max_col_index(pg, 0), 1)
  let point = line(p3(0, 0, 0), p3(0, 0, 0))
  let all_zero = CurveNetworkSorter::new(
    [point, point, point],
    [point, point, point],
    zeros(3, 3),
    zeros(3, 3),
  )
  assert_eq(all_zero.min_row_index([[0.1, 0.2, 0.3]], 0), -1)
  assert_eq(all_zero.max_row_index([[0.1, 0.2, 0.3]], 0), -1)
  assert_eq(all_zero.min_col_index([[0.1], [0.2], [0.3]], 0), -1)
  assert_eq(all_zero.max_col_index([[0.1], [0.2], [0.3]], 0), -1)
  let (pp, pg) = zero_params()
  let sorter = CurveNetworkSorter::new(profiles, guides, pp, pg)
  sorter.perform()
  assert_eq(sorter.profile_indices(), ["0", "2", "1"])
  assert_eq(sorter.guide_indices(), ["1", "0", "2"])
}
