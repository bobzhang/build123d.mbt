// ocp_gordon/internal/interpolate_curve_network.py: the entry point. It
// intersects profiles and guides, sorts the network, makes the curves
// compatible by reparametrization and builds the Gordon surface.

///|
/// Interpolates the curve network by a B-spline surface with the Gordon
/// method. The u curves and v curves must intersect each other within
/// `tolerance`. The curves are reparametrized to make the network
/// compatible, which may introduce a small error.
pub fn interpolate_curve_network(
  ucurves : Array[BSplineCurve],
  vcurves : Array[BSplineCurve],
  tolerance~ : Double = 3.0e-4,
) -> BSplineSurface raise GordonError {
  InterpolateCurveNetwork::new(
    to_bsplines(ucurves),
    to_bsplines(vcurves),
    tolerance,
  ).surface()
}

///|
/// Curve network interpolation with Gordon surfaces
/// (InterpolateCurveNetwork).
struct InterpolateCurveNetwork {
  mut profiles : Array[BSplineCurve]
  mut guides : Array[BSplineCurve]
  spatial_tol : Double
  mut intersection_params_u : Array[Double]
  mut intersection_params_v : Array[Double]
  mut result : (BSplineSurface, BSplineSurface, BSplineSurface, BSplineSurface)?
}

///|
/// Removes duplicates (equal within Precision::PConfusion) and checks that
/// two profiles and two guides remain.
pub fn InterpolateCurveNetwork::new(
  profiles : Array[BSplineCurve],
  guides : Array[BSplineCurve],
  spatial_tolerance : Double,
) -> InterpolateCurveNetwork raise GordonError {
  if profiles.length() < 2 {
    raise InvalidInput(
      "There must be at least two profiles for the curve network interpolation.",
    )
  }
  if guides.length() < 2 {
    raise InvalidInput(
      "There must be at least two guides for the curve network interpolation.",
    )
  }
  let unique = (curves : Array[BSplineCurve]) => {
    let out : Array[BSplineCurve] = []
    for c in curves {
      if !out.iter().any(u => c.is_equal(u, PRECISION_PCONFUSION)) {
        out.push(c)
      }
    }
    out
  }
  let unique_profiles = unique(profiles)
  let unique_guides = unique(guides)
  if unique_profiles.length() < 2 {
    raise InvalidInput(
      "There must be at least two unique profiles for the curve network interpolation.",
    )
  }
  if unique_guides.length() < 2 {
    raise InvalidInput(
      "There must be at least two unique guides for the curve network interpolation.",
    )
  }
  {
    profiles: unique_profiles,
    guides: unique_guides,
    spatial_tol: spatial_tolerance,
    intersection_params_u: [],
    intersection_params_v: [],
    result: None,
  }
}

///|
fn InterpolateCurveNetwork::perform(
  self : InterpolateCurveNetwork,
) -> (BSplineSurface, BSplineSurface, BSplineSurface, BSplineSurface) raise GordonError {
  match self.result {
    Some(r) => return r
    None => ()
  }
  self.make_curves_compatible()
  let builder = GordonSurfaceBuilder::new(
    self.profiles,
    self.guides,
    self.intersection_params_u,
    self.intersection_params_v,
    self.spatial_tol,
  )
  let gordon = builder.surface_gordon()
  let r = (
    gordon,
    builder.surface_profiles(),
    builder.surface_guides(),
    builder.surface_intersections(),
  )
  self.ensure_c2(gordon)
  self.result = Some(r)
  r
}

///|
/// The Gordon surface.
pub fn InterpolateCurveNetwork::surface(
  self : InterpolateCurveNetwork,
) -> BSplineSurface raise GordonError {
  self.perform().0
}

///|
/// The surface skinning the profiles.
pub fn InterpolateCurveNetwork::surface_profiles(
  self : InterpolateCurveNetwork,
) -> BSplineSurface raise GordonError {
  self.perform().1
}

///|
/// The surface skinning the guides.
pub fn InterpolateCurveNetwork::surface_guides(
  self : InterpolateCurveNetwork,
) -> BSplineSurface raise GordonError {
  self.perform().2
}

///|
/// The surface interpolating the intersection points.
pub fn InterpolateCurveNetwork::surface_intersections(
  self : InterpolateCurveNetwork,
) -> BSplineSurface raise GordonError {
  self.perform().3
}

///|
/// The parameters of the guides on the profiles (as in the Python, which
/// notes that the C++ returns the other list).
pub fn InterpolateCurveNetwork::parameters_profiles(
  self : InterpolateCurveNetwork,
) -> Array[Double] raise GordonError {
  self.perform() |> ignore
  self.intersection_params_u
}

///|
/// The parameters of the profiles on the guides.
pub fn InterpolateCurveNetwork::parameters_guides(
  self : InterpolateCurveNetwork,
) -> Array[Double] raise GordonError {
  self.perform() |> ignore
  self.intersection_params_v
}

///|
/// The intersection parameters of every profile with every guide
/// ([profile][guide] on the profile, and on the guide).
fn InterpolateCurveNetwork::compute_intersections_matrix(
  self : InterpolateCurveNetwork,
) -> (Array[Array[Double]], Array[Array[Double]]) raise GordonError {
  let np = self.profiles.length()
  let ng = self.guides.length()
  let pu = zeros(np, ng)
  let pv = zeros(np, ng)
  for i in 0..<np {
    for j in 0..<ng {
      let ints = intersect_bsplines(
        self.profiles[i],
        self.guides[j],
        tolerance=self.spatial_tol,
      )
      match ints.length() {
        0 =>
          raise Intersection(
            "U-directional B-spline \{i} and V-directional B-spline \{j} don't intersect!",
          )
        1 => {
          pu[i][j] = ints[0].parm_on_curve1
          pv[i][j] = ints[0].parm_on_curve2
        }
        2 => {
          pu[i][j] = @cmp.minimum(
            ints[0].parm_on_curve1,
            ints[1].parm_on_curve1,
          )
          pv[i][j] = @cmp.minimum(
            ints[0].parm_on_curve2,
            ints[1].parm_on_curve2,
          )
        }
        _ =>
          raise Intersection(
            "U-directional B-spline \{i} and V-directional B-spline \{j} have more than two intersections! " +
            "Closed in both U and V directions surface isn't supported at this time.",
          )
      }
    }
  }
  (pu, pv)
}

///|
fn InterpolateCurveNetwork::make_curves_compatible(
  self : InterpolateCurveNetwork,
) -> Unit raise GordonError {
  // 1. reparametrize into [0, 1]
  for p in self.profiles {
    reparametrize_bspline(p, 0.0, 1.0)
  }
  for g in self.guides {
    reparametrize_bspline(g, 0.0, 1.0)
  }
  // 2. intersections
  let (init_u, init_v) = self.compute_intersections_matrix()
  // 3. sort
  let sorter = CurveNetworkSorter::new(
    self.profiles.copy(),
    self.guides.copy(),
    init_u,
    init_v,
  )
  sorter.perform()
  self.profiles = to_bsplines(sorter.profiles())
  self.guides = to_bsplines(sorter.guides())
  for i in 1..<(self.profiles.length() - 1) {
    if is_zero_length_curve(self.profiles[i]) {
      raise ValueError(
        "Profile#\{i} is a point. Points are only permitted at the beginning and end.",
      )
    }
  }
  for i in 1..<(self.guides.length() - 1) {
    if is_zero_length_curve(self.guides[i]) {
      raise ValueError(
        "Guides#\{i} is a point. Points are only permitted at the beginning and end.",
      )
    }
  }
  let sorted_u = sorter.parms_inters_profiles()
  let sorted_v = sorter.parms_inters_guides()
  // 4. closed curves
  let first_profile = find_first_non_zero_length_index(self.profiles)
  let first_guide = find_first_non_zero_length_index(self.guides)
  if first_profile == -1 {
    raise Compatibility(
      "No non-zero-length profile found for closed curve check.",
    )
  }
  if first_guide == -1 {
    raise Compatibility(
      "No non-zero-length guide found for closed curve check.",
    )
  }
  let fp = self.profiles[first_profile]
  let fg = self.guides[first_guide]
  let is_closed_profile = fp.is_closed() || fp.is_periodic()
  let is_closed_guides = fg.is_closed() || fg.is_periodic()
  if is_closed_profile && is_closed_guides {
    raise Compatibility(
      "Both profiles and guides cannot be closed simultaneously.",
    )
  }
  let mut final_u = sorted_u
  let mut final_v = sorted_v
  if is_closed_profile {
    // duplicate the first guide at the end
    self.guides.push(self.guides[0])
    final_u = sorted_u.map(row => {
      let r = row.copy()
      r.push(if row[0].abs() < PAR_CHECK_TOL { 1.0 } else { row[0] })
      r
    })
    final_v = sorted_v.map(row => {
      let r = row.copy()
      r.push(row[0])
      r
    })
  } else if is_closed_guides {
    // duplicate the first profile at the end
    self.profiles.push(self.profiles[0])
    final_u = sorted_u.map(row => row.copy())
    final_u.push(sorted_u[0].copy())
    final_v = sorted_v.map(row => row.copy())
    final_v.push(
      sorted_v[0].map(x => if x.abs() < PAR_CHECK_TOL { 1.0 } else { x }),
    )
  }
  // 5. eliminate inaccuracies
  eliminate_inaccuracies_network_intersections(
    self.profiles,
    self.guides,
    final_u,
    final_v,
  )
  // 6. average parameters
  let np = self.profiles.length()
  let ng = self.guides.length()
  let new_parameters_profiles = Array::makei(ng, j => {
    let mut sum = 0.0
    let mut count = 0
    for i in 0..<np {
      if is_zero_length_curve(self.profiles[i]) {
        continue
      }
      sum += final_u[i][j]
      count += 1
    }
    if count > 0 {
      sum / count.to_double()
    } else {
      0.0
    }
  })
  let new_parameters_guides = Array::makei(np, i => {
    let mut sum = 0.0
    let mut count = 0
    for j in 0..<ng {
      if is_zero_length_curve(self.guides[j]) {
        continue
      }
      sum += final_v[i][j]
      count += 1
    }
    if count > 0 {
      sum / count.to_double()
    } else {
      0.0
    }
  })
  if new_parameters_profiles[0] > PAR_CHECK_TOL ||
    new_parameters_guides[0] > PAR_CHECK_TOL {
    raise Compatibility(
      "At least one B-spline has no intersection at the beginning.",
    )
  }
  // 7. number of control points
  let mut max_cp_u = 0
  for p in self.profiles {
    max_cp_u = @cmp.maximum(max_cp_u, p.nb_poles())
  }
  let mut max_cp_v = 0
  for g in self.guides {
    max_cp_v = @cmp.maximum(max_cp_v, g.nb_poles())
  }
  let min_cp = 10
  let max_cp = 120
  let min_u = @cmp.maximum(ng + 2, min_cp)
  let min_v = @cmp.maximum(np + 2, min_cp)
  let max_u = @cmp.maximum(min_u, max_cp)
  let max_v = @cmp.maximum(min_v, max_cp)
  let final_max_cp_u = clamp_int(max_cp_u + 10, min_u, max_u)
  let final_max_cp_v = clamp_int(max_cp_v + 10, min_v, max_v)
  // 8. reparametrize
  let skip = (
    curve : BSplineCurve,
    old_p : Array[Double],
    new_p : Array[Double],
  ) => {
    !curve.is_rational() &&
    !curve.is_periodic() &&
    old_p
    .iter()
    .zip(new_p.iter())
    .all(pair => (pair.0 - pair.1).abs() < PRECISION_PCONFUSION)
  }
  let fix_ends = (old_p : Array[Double], new_p : Array[Double]) => {
    let last = old_p.length() - 1
    if old_p[0].abs() < PAR_CHECK_TOL {
      old_p[0] = 0.0
    }
    if new_p[0].abs() < PAR_CHECK_TOL {
      new_p[0] = 0.0
    }
    if (old_p[last] - 1.0).abs() < PAR_CHECK_TOL {
      old_p[last] = 1.0
    }
    if (new_p[new_p.length() - 1] - 1.0).abs() < PAR_CHECK_TOL {
      new_p[new_p.length() - 1] = 1.0
    }
  }
  for i in 0..<np {
    if is_zero_length_curve(self.profiles[i]) {
      continue
    }
    let old_parameters = Array::makei(ng, j => final_u[i][j])
    if skip(self.profiles[i], old_parameters, new_parameters_profiles) {
      continue
    }
    fix_ends(old_parameters, new_parameters_profiles)
    let result = reparametrize_bspline_continuously_approx(
      self.profiles[i],
      old_parameters,
      new_parameters_profiles,
      final_max_cp_u,
    )
    self.profiles[i] = result.curve
  }
  for j in 0..<ng {
    if is_zero_length_curve(self.guides[j]) {
      continue
    }
    let old_parameters = Array::makei(np, i => final_v[i][j])
    if skip(self.guides[j], old_parameters, new_parameters_guides) {
      continue
    }
    fix_ends(old_parameters, new_parameters_guides)
    let result = reparametrize_bspline_continuously_approx(
      self.guides[j],
      old_parameters,
      new_parameters_guides,
      final_max_cp_v,
    )
    self.guides[j] = result.curve
  }
  self.intersection_params_u = new_parameters_profiles
  self.intersection_params_v = new_parameters_guides
}

///|
/// Snaps intersection parameters near the first and last knots onto them.
fn eliminate_inaccuracies_network_intersections(
  sorted_splines_u : Array[BSplineCurve],
  sorted_splines_v : Array[BSplineCurve],
  intersection_params_u : Array[Array[Double]],
  intersection_params_v : Array[Array[Double]],
) -> Unit {
  let n_profiles = sorted_splines_u.length()
  let n_guides = sorted_splines_v.length()
  let first_u = sorted_splines_u[0].knot(1)
  for i in 0..<n_profiles {
    if (intersection_params_u[i][0] - first_u).abs() < 0.001 {
      intersection_params_u[i][0] = if first_u.abs() < 1.0e-10 {
        0.0
      } else {
        first_u
      }
    }
  }
  let first_v = sorted_splines_v[0].knot(1)
  for j in 0..<n_guides {
    if (intersection_params_v[0][j] - first_v).abs() < 0.001 {
      intersection_params_v[0][j] = if first_v.abs() < 1.0e-10 {
        0.0
      } else {
        first_v
      }
    }
  }
  let last_u = sorted_splines_u[0].knot(sorted_splines_u[0].nb_knots())
  for i in 0..<n_profiles {
    if (intersection_params_u[i][n_guides - 1] - last_u).abs() < 0.001 {
      intersection_params_u[i][n_guides - 1] = last_u
    }
  }
  let last_v = sorted_splines_v[0].knot(sorted_splines_v[0].nb_knots())
  for j in 0..<n_guides {
    if (intersection_params_v[n_profiles - 1][j] - last_v).abs() < 0.001 {
      intersection_params_v[n_profiles - 1][j] = last_v
    }
  }
}

///|
/// Lowers inner knot multiplicities to degree - 2 where the surface moves
/// by at most the spatial tolerance.
fn InterpolateCurveNetwork::ensure_c2(
  self : InterpolateCurveNetwork,
  surface : BSplineSurface,
) -> Unit raise GordonError {
  let min_u_mult = @cmp.maximum(1, surface.u_degree() - 2)
  let min_v_mult = @cmp.maximum(1, surface.v_degree() - 2)
  for i in 2..<surface.nb_u_knots() {
    if surface.u_multiplicity(i) > min_u_mult {
      surface.remove_u_knot(i, min_u_mult, self.spatial_tol) |> ignore
    }
  }
  for i in 2..<surface.nb_v_knots() {
    if surface.v_multiplicity(i) > min_v_mult {
      surface.remove_v_knot(i, min_v_mult, self.spatial_tol) |> ignore
    }
  }
}

///|
/// _clamp.
fn clamp_int(
  v : Int32,
  min_val : Int32,
  max_val : Int32,
) -> Int32 raise GordonError {
  if min_val > max_val {
    raise ValueError("Minimum may not be larger than maximum in clamp!")
  }
  @cmp.maximum(min_val, @cmp.minimum(v, max_val))
}
