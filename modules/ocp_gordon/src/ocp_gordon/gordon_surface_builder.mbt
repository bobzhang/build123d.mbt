// ocp_gordon/internal/gordon_surface_builder.py: the Gordon surface
// S = S_profiles + S_guides - S_tensor_product of a compatible network.

///|
/// Interpolates a point matrix by a surface (rows along U) at the given
/// parameters (BSplineAlgorithms::pointsToSurface).
pub fn points_to_surface(
  points : Array[Array[Pnt]],
  u_params : Array[Double],
  v_params : Array[Double],
  make_u_closed : Bool,
  make_v_closed : Bool,
) -> BSplineSurface raise GordonError {
  let u_curves = []
  for j in 0..<points[0].length() {
    let line = points.map(row => row[j])
    let interpolator = PointsToBSplineInterpolation::new(
      line,
      parameters=u_params,
      continuous_if_closed=make_u_closed,
    )
    u_curves.push(interpolator.curve())
  }
  CurvesToSurface::new(
    u_curves,
    parameters=v_params,
    continuous_if_closed=make_v_closed,
  ).surface()
}

///|
/// Copies of the surfaces with common knot vectors in the given
/// direction(s) (createCommonKnotsVectorSurface).
pub fn create_common_knots_vector_surface(
  surfaces : Array[BSplineSurface],
  direction : SurfaceDirection,
  tol~ : Double = 1.0e-7,
) -> Array[BSplineSurface] raise GordonError {
  let result = surfaces.map(s => s.copy())
  let common = (
    knots_of : (BSplineSurface) -> Array[Double],
    mults_of : (BSplineSurface) -> Array[Int32],
  ) => {
    let all : Array[Double] = []
    for s in result {
      for k in knots_of(s) {
        if !all.contains(k) {
          all.push(k)
        }
      }
    }
    all.sort()
    let mults = all.map(knot => {
      let mut m = 0
      for s in result {
        let ks = knots_of(s)
        let ms = mults_of(s)
        for i in 0..<ks.length() {
          if (ks[i] - knot).abs() < tol {
            m = @cmp.maximum(m, ms[i])
            break
          }
        }
      }
      m
    })
    (all, mults)
  }
  if direction is (U | Both) {
    let (knots, mults) = common(s => s.u_knots(), s => s.u_multiplicities())
    for s in result {
      s.insert_u_knots(knots, mults, tolerance=tol, add=false)
    }
  }
  if direction is (V | Both) {
    let (knots, mults) = common(s => s.v_knots(), s => s.v_multiplicities())
    for s in result {
      s.insert_v_knots(knots, mults, tolerance=tol, add=false)
    }
  }
  result
}

///|
/// Builds the Gordon surface of a compatible network: profiles along U
/// meeting guide j at intersection_params_spline_u[j], guides along V
/// meeting profile i at intersection_params_spline_v[i]
/// (GordonSurfaceBuilder).
struct GordonSurfaceBuilder {
  profiles : Array[BSplineCurve]
  guides : Array[BSplineCurve]
  intersection_params_spline_u : Array[Double]
  intersection_params_spline_v : Array[Double]
  tolerance : Double
  mut result : (BSplineSurface, BSplineSurface, BSplineSurface, BSplineSurface)?
}

///|
#alias(new, pending_deprecated="Use `GordonSurfaceBuilder(...)` instead")
pub fn GordonSurfaceBuilder::GordonSurfaceBuilder(
  profiles : Array[BSplineCurve],
  guides : Array[BSplineCurve],
  intersection_params_spline_u : Array[Double],
  intersection_params_spline_v : Array[Double],
  tolerance : Double,
) -> GordonSurfaceBuilder {
  {
    profiles,
    guides,
    intersection_params_spline_u,
    intersection_params_spline_v,
    tolerance,
    result: None,
  }
}

///|
/// (gordon, profiles, guides, intersections) surfaces.
fn GordonSurfaceBuilder::perform(
  self : GordonSurfaceBuilder,
) -> (BSplineSurface, BSplineSurface, BSplineSurface, BSplineSurface) raise GordonError {
  match self.result {
    Some(r) => r
    None => {
      let r = self.create_gordon_surface()
      self.result = Some(r)
      r
    }
  }
}

///|
/// The Gordon surface.
pub fn GordonSurfaceBuilder::surface_gordon(
  self : GordonSurfaceBuilder,
) -> BSplineSurface raise GordonError {
  self.perform().0
}

///|
/// The surface skinning the profiles (degrees and knots matched).
pub fn GordonSurfaceBuilder::surface_profiles(
  self : GordonSurfaceBuilder,
) -> BSplineSurface raise GordonError {
  self.perform().1
}

///|
/// The surface skinning the guides (degrees and knots matched).
pub fn GordonSurfaceBuilder::surface_guides(
  self : GordonSurfaceBuilder,
) -> BSplineSurface raise GordonError {
  self.perform().2
}

///|
/// The surface interpolating the intersection points.
pub fn GordonSurfaceBuilder::surface_intersections(
  self : GordonSurfaceBuilder,
) -> BSplineSurface raise GordonError {
  self.perform().3
}

///|
fn assert_range(
  curve : BSplineCurve,
  umin : Double,
  umax : Double,
  tol : Double,
) -> Unit raise GordonError {
  if (curve.first_parameter() - umin).abs() > tol ||
    (curve.last_parameter() - umax).abs() > tol {
    raise error("Curve not in range [\{umin}, \{umax}].", code=MathError)
  }
}

///|
fn GordonSurfaceBuilder::check_curve_network_compatibility(
  self : GordonSurfaceBuilder,
) -> Unit raise GordonError {
  let pu = self.intersection_params_spline_u
  let pv = self.intersection_params_spline_v
  let tol = self.tolerance
  let splines_scale = 0.5 *
    (scale_curves(self.profiles) + scale_curves(self.guides))
  if pu[0].abs() > splines_scale * tol ||
    (pu[pu.length() - 1] - 1.0).abs() > splines_scale * tol {
    raise error(
      "WARNING: B-splines in u-direction mustn't stick out, spline network must be 'closed'!",
      code=MathError,
    )
  }
  if pv[0].abs() > splines_scale * tol ||
    (pv[pv.length() - 1] - 1.0).abs() > splines_scale * tol {
    raise error(
      "WARNING: B-splines in v-direction mustn't stick out, spline network must be 'closed'!",
      code=MathError,
    )
  }
  for iu in 0..<pu.length() {
    let spline_v = self.guides[iu]
    for iv in 0..<pv.length() {
      let spline_u = self.profiles[iv]
      let distance = spline_u.value(pu[iu]).distance(spline_v.value(pv[iv]))
      if distance > splines_scale * tol {
        raise error(
          "B-spline network is incompatible (e.g. wrong parametrization) or intersection parameters are in a wrong order!",
          code=MathError,
        )
      }
    }
  }
}

///|
fn GordonSurfaceBuilder::create_gordon_surface(
  self : GordonSurfaceBuilder,
) -> (BSplineSurface, BSplineSurface, BSplineSurface, BSplineSurface) raise GordonError {
  let profiles = self.profiles
  let guides = self.guides
  if profiles.length() < 2 {
    raise error(
      "There must be at least two profiles for the gordon surface.",
      code=MathError,
    )
  }
  if guides.length() < 2 {
    raise error(
      "There must be at least two guides for the gordon surface.",
      code=MathError,
    )
  }
  let umin = profiles[0].first_parameter()
  let umax = profiles[0].last_parameter()
  for p in profiles {
    assert_range(p, umin, umax, 1.0e-5)
  }
  let vmin = guides[0].first_parameter()
  let vmax = guides[0].last_parameter()
  for g in guides {
    assert_range(g, vmin, vmax, 1.0e-5)
  }
  self.check_curve_network_compatibility()
  let pu = self.intersection_params_spline_u
  let pv = self.intersection_params_spline_v
  // intersection_points[iu][iv] = profile iv at pu[iu]
  let intersection_points = Array::makei(pu.length(), iu => {
    Array::makei(pv.length(), iv => profiles[iv].value(pu[iu]))
  })
  let curve_u_tolerance = REL_TOL_CLOSED * scale_curves(guides)
  let curve_v_tolerance = REL_TOL_CLOSED * scale_curves(profiles)
  let tp_tolerance = REL_TOL_CLOSED * scale_points_matrix(intersection_points)
  let make_u_closed = is_u_dir_closed(intersection_points, tp_tolerance) &&
    guides[0].is_equal(guides[guides.length() - 1], curve_u_tolerance)
  let make_v_closed = is_v_dir_closed(intersection_points, tp_tolerance) &&
    profiles[0].is_equal(profiles[profiles.length() - 1], curve_v_tolerance)
  let surf_profiles = CurvesToSurface::new(
    profiles,
    parameters=pv,
    continuous_if_closed=make_v_closed,
  ).surface()
  let surf_guides = flip_surface(
    CurvesToSurface::new(
      guides,
      parameters=pu,
      continuous_if_closed=make_u_closed,
    ).surface(),
  )
  let tensor_prod_surf = points_to_surface(
    intersection_points, pu, pv, make_u_closed, make_v_closed,
  )
  let degree_u = @cmp.maximum(
    surf_guides.u_degree(),
    @cmp.maximum(surf_profiles.u_degree(), tensor_prod_surf.u_degree()),
  )
  let degree_v = @cmp.maximum(
    surf_guides.v_degree(),
    @cmp.maximum(surf_profiles.v_degree(), tensor_prod_surf.v_degree()),
  )
  surf_guides.increase_degree(degree_u, degree_v)
  surf_profiles.increase_degree(degree_u, degree_v)
  tensor_prod_surf.increase_degree(degree_u, degree_v)
  let surfaces = create_common_knots_vector_surface(
    [surf_guides, surf_profiles, tensor_prod_surf],
    Both,
  )
  let s_guides = surfaces[0]
  let s_profiles = surfaces[1]
  let s_inter = surfaces[2]
  if s_guides.nb_u_poles() != s_profiles.nb_u_poles() ||
    s_profiles.nb_u_poles() != s_inter.nb_u_poles() ||
    s_guides.nb_v_poles() != s_profiles.nb_v_poles() ||
    s_profiles.nb_v_poles() != s_inter.nb_v_poles() {
    raise error("The skinning surfaces are incompatible.", code=MathError)
  }
  let gordon = s_profiles.copy()
  for i in 1..<=gordon.nb_u_poles() {
    for j in 1..<=gordon.nb_v_poles() {
      gordon.set_pole(
        i,
        j,
        s_profiles.pole(i, j) + s_guides.pole(i, j) - s_inter.pole(i, j),
      )
    }
  }
  (gordon, s_profiles, s_guides, s_inter)
}
