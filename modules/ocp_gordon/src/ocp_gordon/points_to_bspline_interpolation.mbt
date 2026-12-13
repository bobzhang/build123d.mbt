// ocp_gordon/internal/points_to_bspline_interpolation.py: B-spline
// interpolation of points with Park's (2000) choice of knots, optionally
// closed with C2 continuity.

///|
/// GeomConvert::CurveToBSplineCurve(Geom_TrimmedCurve(curve, u1, u2)) for
/// a non-periodic B-spline: a copy segmented to [u1, u2].
pub fn trimmed_to_bspline(
  curve : BSplineCurve,
  u1 : Double,
  u2 : Double,
) -> BSplineCurve raise GordonError {
  if u1 == u2 {
    raise Occt("Geom_TrimmedCurve::U1 == U2")
  }
  let c = curve.copy()
  c.set_not_periodic()
  let (t1, t2) = if u1 < u2 { (u1, u2) } else { (u2, u1) }
  if c.first_parameter() - t1 > PRECISION_PCONFUSION ||
    t2 - c.last_parameter() > PRECISION_PCONFUSION {
    raise Occt("Geom_TrimmedCurve::parameters out of range")
  }
  c.segment(t1, t2)
  c
}

///|
/// Interpolates points by a B-spline (PointsToBSplineInterpolation).
pub struct PointsToBSplineInterpolation {
  priv pnts : Array[Pnt]
  priv params : Array[Double]
  priv max_degree : Int
  priv c2_continuous : Bool
}

///|
/// `parameters` default to centripetal parameters; with
/// `continuous_if_closed`, a closed point sequence gives a C2 closed curve.
pub fn PointsToBSplineInterpolation::new(
  points : Array[Pnt],
  parameters? : Array[Double],
  max_degree? : Int = 3,
  continuous_if_closed? : Bool = false,
) -> PointsToBSplineInterpolation raise GordonError {
  let params = match parameters {
    Some(p) => p
    None => compute_params_bspline_curve(points)
  }
  if max_degree < 1 {
    raise ValueError(
      "Degree must be larger than 1 in PointsToBSplineInterpolation!",
    )
  }
  if points.length() < 2 {
    raise ValueError("Too few points in PointsToBSplineInterpolation")
  }
  if params.length() != points.length() {
    raise ValueError(
      "Number of parameters \{params.length()} and points \{points.length()} don't match in PointsToBSplineInterpolation",
    )
  }
  {
    pnts: points,
    params,
    max_degree,
    c2_continuous: continuous_if_closed,
  }
}

///|
/// The degree of the interpolation: the maximum degree, limited by the
/// number of points.
pub fn PointsToBSplineInterpolation::degree(
  self : PointsToBSplineInterpolation,
) -> Int raise GordonError {
  let mut max_degree = self.pnts.length() - 1
  if self.is_closed() {
    max_degree -= 1
  }
  let degree = @cmp.minimum(max_degree, self.max_degree)
  if degree <= 0 {
    raise ValueError("Invalid degree computed")
  }
  degree
}

///|
/// Whether a closed curve is built.
pub fn PointsToBSplineInterpolation::is_closed(
  self : PointsToBSplineInterpolation,
) -> Bool {
  is_closed_points(self.pnts, c2_continuous=self.c2_continuous)
}

///|
fn PointsToBSplineInterpolation::needs_shifting(
  self : PointsToBSplineInterpolation,
) -> Bool raise GordonError {
  self.degree() % 2 == 0 && self.is_closed()
}

///|
/// The interpolating curve.
pub fn PointsToBSplineInterpolation::curve(
  self : PointsToBSplineInterpolation,
) -> BSplineCurve raise GordonError {
  let degree = self.degree()
  let closed = self.is_closed()
  let mut params = self.params.copy()
  let knots = knots_from_curve_parameters(params, degree, closed_curve=closed)
  if closed {
    params = params[0:params.length() - 1].to_owned()
  }
  let bspl_mat = bspline_basis_mat(degree, knots, params)
  let n_params = params.length()
  let lhs = Array::makei(n_params, i => Array::makei(n_params, j => bspl_mat[i][j]))
  if closed {
    for j in 0..<degree {
      for i in 0..<n_params {
        lhs[i][j] = lhs[i][j] + bspl_mat[i][n_params + j]
      }
    }
  }
  let rhs = Array::makei(n_params, i => {
    let p = self.pnts[i]
    [p.x, p.y, p.z]
  })
  let cp = solve_linear(lhs, rhs) catch {
    e =>
      raise ValueError(
        "Singular Matrix in linear system solution: \{GordonError::message(e)}",
      )
  }
  let poles = Array::makei(n_params, i => Pnt::new(cp[i][0], cp[i][1], cp[i][2]))
  if closed {
    for i in 0..<degree {
      poles.push(poles[i])
    }
  }
  if self.needs_shifting() {
    let deg = degree
    knots.push(knots[knots.length() - 1] + knots[2 * deg + 1] - knots[2 * deg])
    poles.push(poles[degree])
    for i in 0..<knots.length() {
      knots[i] = knots[i] - params[0]
    }
  }
  let (uknots, mults) = knots_of_sequence(knots)
  let result = BSplineCurve::new(poles, uknots, mults, degree)
  if closed {
    trimmed_to_bspline(result, self.params[0], self.params[self.params.length() - 1])
  } else {
    result
  }
}
