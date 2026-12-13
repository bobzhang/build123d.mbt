// ocp_gordon/internal/curves_to_surface.py: skinning a surface through
// compatible B-spline curves.

///|
/// clamp_bspline: the non-periodic, clamped form of a periodic curve (None
/// for a non-periodic one).
pub fn clamp_bspline(curve : BSplineCurve) -> BSplineCurve? raise GordonError {
  if !curve.is_periodic() {
    return None
  }
  curve.set_not_periodic()
  Some(
    trimmed_to_bspline(curve, curve.first_parameter(), curve.last_parameter()),
  )
}

///|
/// Skins a surface through curves: the curves run along U, the surface
/// interpolates them along V at `parameters` (CurvesToSurface).
pub struct CurvesToSurface {
  priv input_curves : Array[BSplineCurve]
  priv parameters : Array[Double]
  priv continuous_if_closed : Bool
  priv mut max_degree : Int
  priv mut skinned_surface : BSplineSurface?
  priv compatible_splines : Array[BSplineCurve]
}

///|
/// `parameters` default to averaged centripetal parameters of the poles.
pub fn CurvesToSurface::new(
  curves : Array[BSplineCurve],
  parameters? : Array[Double] = [],
  continuous_if_closed? : Bool = false,
  tolerance? : Double = 1.0e-14,
) -> CurvesToSurface raise GordonError {
  let input_curves = curves.map(c => c.copy())
  match_degree(input_curves)
  let compatible = create_common_knots_vector_curve(input_curves, tolerance)
  let params = if parameters.length() == 0 && input_curves.length() > 0 {
    let first = compatible[0]
    let nu = first.nb_poles()
    let matrix = Array::makei(nu, i => compatible.map(s => s.pole(i + 1)))
    compute_params_bspline_surf(matrix, alpha=0.5).1
  } else {
    parameters
  }
  {
    input_curves,
    parameters: params,
    continuous_if_closed,

    max_degree: 3,
    skinned_surface: None,
    compatible_splines: compatible,
  }
}

///|
/// Sets the maximum degree along V.
pub fn CurvesToSurface::set_max_degree(
  self : CurvesToSurface,
  degree : Int,
) -> Unit raise GordonError {
  if degree <= 0 {
    raise ValueError("Degree must be positive.")
  }
  self.max_degree = degree
  self.skinned_surface = None
}

///|
/// The parameters of the curves along V.
pub fn CurvesToSurface::get_parameters(self : CurvesToSurface) -> Array[Double] {
  self.parameters
}

///|
/// The skinned surface.
pub fn CurvesToSurface::surface(
  self : CurvesToSurface,
) -> BSplineSurface raise GordonError {
  match self.skinned_surface {
    Some(s) => return s
    None => ()
  }
  match self.perform() {
    Some(s) => {
      self.skinned_surface = Some(s)
      s
    }
    None => raise RuntimeError("Surface could not be created.")
  }
}

///|
fn CurvesToSurface::perform(
  self : CurvesToSurface,
) -> BSplineSurface? raise GordonError {
  let n_curves = self.input_curves.length()
  if n_curves < 2 {
    return None
  }
  if self.parameters.length() != n_curves {
    raise error(
      "The amount of given parameters has to be equal to the amount of given B-splines!",
      code=MathError,
    )
  }
  let tolerance = scale_curves(self.input_curves) * REL_TOL_CLOSED
  let make_closed = self.continuous_if_closed &&
    self.input_curves[0].is_equal(self.input_curves[n_curves - 1], tolerance)
  let first_curve = self.compatible_splines[0]
  let num_u = first_curve.nb_poles()
  let mut degree_v = 0
  let mut knots_v : Array[Double] = []
  let mut mults_v : Array[Int] = []
  let cp_surf : Array[Array[Pnt]] = []
  for cp_u_idx in 1..=num_u {
    let pts = self.compatible_splines.map(s => s.pole(cp_u_idx))
    let interpolator = PointsToBSplineInterpolation::new(
      pts,
      parameters=self.parameters,
      max_degree=self.max_degree,
      continuous_if_closed=make_closed,
    )
    let mut spline = interpolator.curve()
    if make_closed {
      match clamp_bspline(spline) {
        Some(c) => spline = c
        None => ()
      }
    }
    if cp_u_idx == 1 {
      degree_v = spline.degree()
      knots_v = spline.knots()
      mults_v = spline.multiplicities()
    }
    cp_surf.push(spline.poles())
    if cp_u_idx > 1 && degree_v != spline.degree() {
      raise error(
        "Inconsistent degree_v found at U index \{cp_u_idx}. Expected \{degree_v}, got \{spline.degree()}.",
        code=MathError,
      )
    }
  }
  Some(
    BSplineSurface::new(
      cp_surf,
      first_curve.knots(),
      knots_v,
      first_curve.multiplicities(),
      mults_v,
      first_curve.degree(),
      degree_v,
    ),
  )
}
