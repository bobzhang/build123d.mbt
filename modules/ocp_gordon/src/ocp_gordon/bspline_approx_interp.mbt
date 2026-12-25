// ocp_gordon/internal/bspline_approx_interp.py and approx_result.py:
// least-squares B-spline approximation of points, with some points
// interpolated exactly (and optionally kinks and closed-curve continuity).

///|
/// The result of an approximation: the curve and its largest distance to
/// the approximated points.
pub struct ApproxResult {
  curve : BSplineCurve
  error : Double
}

///|
pub fn ApproxResult::curve(self : ApproxResult) -> BSplineCurve {
  self.curve
}

///|
pub fn ApproxResult::error(self : ApproxResult) -> Double {
  self.error
}

///|
/// Approximation and interpolation of points by a B-spline curve.
struct BSplineApproxInterp {
  pnts : Array[Pnt]
  index_of_approximated : Array[Int32]
  index_of_interpolated : Array[Int32]
  index_of_kinks : Array[Int32]
  degree : Int32
  ncp : Int32
  c2_continuous : Bool
}

///|
#alias(new, pending_deprecated="Use `BSplineApproxInterp(...)` instead")
pub fn BSplineApproxInterp::BSplineApproxInterp(
  points : Array[Pnt],
  n_control_points : Int32,
  degree~ : Int32 = 3,
  continuous_if_closed~ : Bool = false,
) -> BSplineApproxInterp {
  {
    pnts: points.copy(),
    index_of_approximated: Array::makei(points.length(), i => i),
    index_of_interpolated: [],
    index_of_kinks: [],
    degree,
    ncp: n_control_points,
    c2_continuous: continuous_if_closed,
  }
}

///|
/// Interpolates point `point_index` exactly instead of approximating it.
pub fn BSplineApproxInterp::interpolate_point(
  self : BSplineApproxInterp,
  point_index : Int32,
  with_kink~ : Bool = false,
) -> Unit raise GordonError {
  match self.index_of_approximated.search(point_index) {
    None =>
      raise error(
        "Invalid index in BSplineApproxInterp::interpolate_point",
        code=IndexError,
      )
    Some(pos) => {
      self.index_of_approximated.remove(pos) |> ignore
      self.index_of_interpolated.push(point_index)
      if with_kink {
        self.index_of_kinks.push(point_index)
      }
    }
  }
}

///|
/// The diagonal of the points' bounding box.
fn bounding_box_diagonal(points : Array[Pnt]) -> Double {
  if points.length() == 0 {
    return 0.0
  }
  let mut lo = points[0]
  let mut hi = points[0]
  for p in points {
    lo = Pnt::new(
      @cmp.minimum(lo.x, p.x),
      @cmp.minimum(lo.y, p.y),
      @cmp.minimum(lo.z, p.z),
    )
    hi = Pnt::new(
      @cmp.maximum(hi.x, p.x),
      @cmp.maximum(hi.y, p.y),
      @cmp.maximum(hi.z, p.z),
    )
  }
  (hi - lo).magnitude()
}

///|
fn BSplineApproxInterp::is_closed(self : BSplineApproxInterp) -> Bool {
  if !self.c2_continuous {
    return false
  }
  let error_val = 1.0e-12 * bounding_box_diagonal(self.pnts)
  self.pnts[0].is_equal(self.pnts[self.pnts.length() - 1], error_val)
}

///|
fn BSplineApproxInterp::first_and_last_interpolated(
  self : BSplineApproxInterp,
) -> Bool {
  self.index_of_interpolated.contains(0) &&
  self.index_of_interpolated.contains(self.pnts.length() - 1)
}

///|
/// Centripetal parameters of the points in [0, 1].
fn BSplineApproxInterp::compute_parameters(
  self : BSplineApproxInterp,
  alpha : Double,
) -> Array[Double] {
  let n = self.pnts.length()
  let params = Array::make(n, 0.0)
  let mut sum = 0.0
  for i in 1..<n {
    let len2 = self.pnts[i - 1].square_distance(self.pnts[i])
    sum += @math.pow(len2, alpha / 2.0)
    params[i] = sum
  }
  let tmax = params[n - 1]
  if tmax < 1.0e-10 {
    for i in 0..<n {
      params[i] = if n > 1 { i.to_double() / (n - 1).to_double() } else { 0.0 }
    }
  } else {
    for i in 1..<n {
      params[i] = params[i] / tmax
    }
  }
  if n > 0 {
    params[n - 1] = 1.0
  }
  params
}

///|
/// Uniform clamped knots for `ncp` control points, with the kinks
/// inserted to full multiplicity.
fn BSplineApproxInterp::compute_knots(
  self : BSplineApproxInterp,
  ncp : Int32,
  params : Array[Double],
) -> (Array[Double], Array[Int32]) raise GordonError {
  let order = self.degree + 1
  if ncp < order {
    raise error("Number of control points too small!", code=MathError)
  }
  let mut umin = params[0]
  let mut umax = params[0]
  for p in params {
    umin = @cmp.minimum(umin, p)
    umax = @cmp.maximum(umax, p)
  }
  let knots = Array::make(ncp - self.degree + 1, 0.0)
  let mults = Array::make(ncp - self.degree + 1, 0)
  knots[0] = umin
  mults[0] = order
  let n = ncp - order
  for i in 1..<=n {
    knots[i] = umin + (umax - umin) * i.to_double() / (n + 1).to_double()
    mults[i] = 1
  }
  knots[n + 1] = umax
  mults[n + 1] = order
  for kink in self.index_of_kinks {
    insert_knot_with_multiplicity(
      params[kink],
      self.degree,
      self.degree,
      knots,
      mults,
      tol=1.0e-4,
    )
  }
  (knots, mults)
}

///|
/// Fits the curve with the given (or centripetal) parameters.
pub fn BSplineApproxInterp::fit_curve(
  self : BSplineApproxInterp,
  initial_params~ : Array[Double] = [],
) -> ApproxResult raise GordonError {
  let params = if initial_params.length() > 0 {
    initial_params
  } else {
    self.compute_parameters(0.5)
  }
  if params.length() != self.pnts.length() {
    raise error("Number of parameters don't match number of points")
  }
  let (knots, mults) = self.compute_knots(self.ncp, params)
  self.solve(params, knots, mults)
}

///|
/// Fits the curve, then repeatedly moves the parameters to the points'
/// projections on the curve and refits while the error drops.
/// `initial_params` is updated with the final parameters.
pub fn BSplineApproxInterp::fit_curve_optimal(
  self : BSplineApproxInterp,
  initial_params~ : Array[Double] = [],
  max_iter~ : Int32 = 10,
) -> ApproxResult raise GordonError {
  let params = if initial_params.length() > 0 {
    initial_params
  } else {
    self.compute_parameters(0.5)
  }
  if params.length() != self.pnts.length() {
    raise error("Number of parameters don't match number of points")
  }
  let (knots, mults) = self.compute_knots(self.ncp, params)
  let mut iteration = 0
  let mut result = self.solve(params, knots, mults)
  let mut old_error = result.error * 2.0
  while result.error > 0.0 &&
        (old_error - result.error) / @cmp.maximum(result.error, 1.0e-6) > 1.0e-3 &&
        iteration < max_iter {
    old_error = result.error
    self.optimize_parameters(result.curve, params)
    result = self.solve(params, knots, mults)
    iteration += 1
  }
  result
}

///|
/// Newton projection of `pnt` on the curve from `initial_param`:
/// (parameter, distance).
fn project_on_curve(
  pnt : Pnt,
  curve : BSplineCurve,
  initial_param : Double,
) -> (Double, Double) {
  let max_iter = 10
  let eps = 1.0e-6
  let mut t_new = initial_param
  let mut t = t_new
  let mut diff = Pnt::new(0.0, 0.0, 0.0)
  for _ in 0..<max_iter {
    t = t_new
    let (p, d1, d2) = curve.d2(t)
    diff = p - pnt
    let df = diff.dot(d1)
    let d2f = diff.dot(d2) + d1.square_magnitude()
    if d2f.abs() < 1.0e-12 {
      break
    }
    let dt = -df / d2f
    if dt.abs() < eps {
      break
    }
    t_new = t + dt
    if t_new < curve.first_parameter() || t_new > curve.last_parameter() {
      break
    }
  }
  (t, diff.magnitude())
}

///|
/// The closed-curve continuity rows (C1, C2 and, unless the end points
/// are interpolated, C0 between the curve's start and end).
fn BSplineApproxInterp::continuity_matrix(
  self : BSplineApproxInterp,
  n_ctr_pnts : Int32,
  contin_cons : Int32,
  params : Array[Double],
  flat_knots : Array[Double],
) -> Array[Array[Double]] {
  let entries = zeros(contin_cons, n_ctr_pnts)
  let p1 = [params[0]]
  let p2 = [params[params.length() - 1]]
  let row = (order : Int32) => {
    let a = bspline_basis_mat(self.degree, flat_knots, p1, deriv_order=order)
    let b = bspline_basis_mat(self.degree, flat_knots, p2, deriv_order=order)
    Array::makei(n_ctr_pnts, j => a[0][j] - b[0][j])
  }
  entries[0] = row(1)
  entries[1] = row(2)
  if !self.first_and_last_interpolated() {
    entries[2] = row(0)
  }
  entries
}

///|
/// Solves the constrained least-squares system for the given parameters
/// and knots.
fn BSplineApproxInterp::solve(
  self : BSplineApproxInterp,
  params : Array[Double],
  knots : Array[Double],
  mults : Array[Int32],
) -> ApproxResult raise GordonError {
  let flat = knot_sequence(knots, mults)
  let n_approximated = self.index_of_approximated.length()
  let n_interpolated = self.index_of_interpolated.length()
  let make_closed = self.is_closed()
  let mut n_continuity = 0
  if make_closed {
    n_continuity = 3
    if self.first_and_last_interpolated() {
      n_continuity -= 1
    }
  }
  let n_ctr_pnts = flat.length() - self.degree - 1
  if n_ctr_pnts < n_interpolated + n_continuity ||
    n_ctr_pnts < self.degree + 1 + n_continuity {
    raise error("Too few control points for curve interpolation!")
  }
  if n_approximated == 0 && n_ctr_pnts != n_interpolated + n_continuity {
    raise error("Wrong number of control points for curve interpolation!")
  }
  let n_vars = n_ctr_pnts + n_interpolated + n_continuity
  let lhs = zeros(n_vars, n_vars)
  let rhs = zeros(n_vars, 3)
  if n_approximated > 0 {
    let app_params = self.index_of_approximated.map(i => params[i])
    let a = bspline_basis_mat(self.degree, flat, app_params)
    // A^T A and A^T b, using the band structure of A
    for r in 0..<n_approximated {
      let row = a[r]
      let p = self.pnts[self.index_of_approximated[r]]
      for i in 0..<n_ctr_pnts {
        let ai = row[i]
        if ai != 0.0 {
          for j in 0..<n_ctr_pnts {
            let aj = row[j]
            if aj != 0.0 {
              lhs[i][j] = lhs[i][j] + ai * aj
            }
          }
          rhs[i][0] = rhs[i][0] + ai * p.x
          rhs[i][1] = rhs[i][1] + ai * p.y
          rhs[i][2] = rhs[i][2] + ai * p.z
        }
      }
    }
  }
  if n_interpolated + n_continuity > 0 {
    if n_interpolated > 0 {
      let interp_params = self.index_of_interpolated.map(i => params[i])
      let c = bspline_basis_mat(self.degree, flat, interp_params)
      for r in 0..<n_interpolated {
        for j in 0..<n_ctr_pnts {
          lhs[j][n_ctr_pnts + r] = c[r][j]
          lhs[n_ctr_pnts + r][j] = c[r][j]
        }
        let p = self.pnts[self.index_of_interpolated[r]]
        rhs[n_ctr_pnts + r][0] = p.x
        rhs[n_ctr_pnts + r][1] = p.y
        rhs[n_ctr_pnts + r][2] = p.z
      }
    }
    if make_closed {
      let entries = self.continuity_matrix(
        n_ctr_pnts, n_continuity, params, flat,
      )
      let start = n_ctr_pnts + n_interpolated
      for r in 0..<n_continuity {
        for j in 0..<n_ctr_pnts {
          lhs[start + r][j] = entries[r][j]
          lhs[j][start + r] = entries[r][j]
        }
      }
    }
  }
  // regularization against a singular matrix
  for i in 0..<n_vars {
    lhs[i][i] = lhs[i][i] + 1.0e-15
  }
  let cp = solve_linear(lhs, rhs) catch {
    _ => raise error("Singular Matrix", code=MathError)
  }
  let poles = Array::makei(n_ctr_pnts, i => {
    Pnt::new(cp[i][0], cp[i][1], cp[i][2])
  })
  let curve = BSplineCurve::new(poles, knots, mults, self.degree)
  let mut max_error = 0.0
  for idx in self.index_of_approximated {
    let e = curve.value(params[idx]).distance(self.pnts[idx])
    max_error = @cmp.maximum(max_error, e)
  }
  { curve, error: max_error, }
}

///|
/// Moves each approximated point's parameter to its projection.
fn BSplineApproxInterp::optimize_parameters(
  self : BSplineApproxInterp,
  curve : BSplineCurve,
  params : Array[Double],
) -> Unit {
  for idx in self.index_of_approximated {
    let (t, _) = project_on_curve(self.pnts[idx], curve, params[idx])
    params[idx] = t
  }
}
