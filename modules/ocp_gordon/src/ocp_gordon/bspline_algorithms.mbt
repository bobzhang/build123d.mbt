// ocp_gordon/internal/bspline_algorithms.py: the BSplineAlgorithms
// helpers, as free functions. Point matrices (NCollection_Array2[gp_Pnt])
// are arrays of rows: points[row][col].

///|
/// Tolerance for closed curve detection (BSplineAlgorithms.REL_TOL_CLOSED).
pub const REL_TOL_CLOSED : Double = 1.0e-8

///|
/// Tolerance for comparing curve parameters (BSplineAlgorithms.PAR_CHECK_TOL).
pub const PAR_CHECK_TOL : Double = 1.0e-5

///|
/// The parametric directions of a surface (SurfaceDirection).
pub(all) enum SurfaceDirection {
  U
  V
  Both
}

///|
fn is_inside_tolerance(
  value : Double,
  target : Double,
  tolerance : Double,
) -> Bool {
  (value - target).abs() < tolerance
}

///|
/// `n_values` evenly spaced values over [umin, umax] with the break points
/// inserted (or replacing a value closer than 0.3 steps).
pub fn linspace_with_breaks(
  umin : Double,
  umax : Double,
  n_values : Int32,
  breaks : Array[Double],
) -> Array[Double] {
  if n_values < 2 {
    return if n_values == 1 { [umin] } else { [] }
  }
  let du = (umax - umin) / (n_values - 1).to_double()
  let result = Array::makei(n_values, i => umin + i.to_double() * du)
  let eps = 0.3
  for breakpoint in breaks {
    let mut found = false
    for i in 0..<result.length() {
      if is_inside_tolerance(result[i], breakpoint, du * eps) {
        result[i] = breakpoint
        found = true
        break
      }
    }
    if !found {
      let mut closest = -1
      let mut min_dist = @double.infinity
      for i in 0..<result.length() {
        let dist = (result[i] - breakpoint).abs()
        if dist < min_dist {
          min_dist = dist
          closest = i
        }
      }
      if closest != -1 {
        if result[closest] > breakpoint {
          result.insert(closest, breakpoint)
        } else {
          result.insert(closest + 1, breakpoint)
        }
      } else {
        result.push(breakpoint)
      }
    }
  }
  result
}

///|
/// Whether the first and last rows of the matrix coincide.
pub fn is_u_dir_closed(points : Array[Array[Pnt]], tolerance : Double) -> Bool {
  let last = points.length() - 1
  for j in 0..<points[0].length() {
    if !points[0][j].is_equal(points[last][j], tolerance) {
      return false
    }
  }
  true
}

///|
/// Whether the first and last columns of the matrix coincide.
pub fn is_v_dir_closed(points : Array[Array[Pnt]], tolerance : Double) -> Bool {
  for row in points {
    if !row[0].is_equal(row[row.length() - 1], tolerance) {
      return false
    }
  }
  true
}

///|
/// The inner knots of multiplicity `degree` where the tangent turns.
pub fn get_kink_parameters(curve : BSplineCurve) -> Array[Double] {
  let eps = 1.0e-8
  let kinks = []
  for knot_index in 2..<curve.nb_knots() {
    if curve.multiplicity(knot_index) == curve.degree() {
      let knot = curve.knot(knot_index)
      let tangent1 = curve.dn(knot + eps, 1)
      let tangent2 = curve.dn(knot - eps, 1)
      let angle = tangent1.angle(tangent2)
      let angle_tolerance = 1.0e-4
      if !(angle.abs() < angle_tolerance ||
        (angle - @math.PI).abs() < angle_tolerance) {
        kinks.push(knot)
      }
    }
  }
  kinks
}

///|
/// The inner U and V knots of full multiplicity (BSplineAlgorithms
/// .get_kink_parameters_surface).
pub fn get_kink_parameters_surface(
  surface : BSplineSurface,
) -> (Array[Double], Array[Double]) {
  let u = []
  for i in 2..<surface.nb_u_knots() {
    if surface.u_multiplicity(i) == surface.u_degree() {
      u.push(surface.u_knot(i))
    }
  }
  let v = []
  for i in 2..<surface.nb_v_knots() {
    if surface.v_multiplicity(i) == surface.v_degree() {
      v.push(surface.v_knot(i))
    }
  }
  (u, v)
}

///|
/// A copy of the curve segmented to [umin, umax].
pub fn trim_curve(
  curve : BSplineCurve,
  umin : Double,
  umax : Double,
) -> BSplineCurve raise GordonError {
  let c = curve.copy()
  c.segment(umin, umax)
  c
}

///|
/// Centripetal (alpha = 0.5) parameters of the points, in [0, 1].
pub fn compute_params_bspline_curve(
  points : Array[Pnt],
  alpha~ : Double = 0.5,
) -> Array[Double] {
  let n = points.length()
  if n < 2 {
    return if n == 1 { [0.0, 1.0] } else { [] }
  }
  let chords = []
  let mut total = 0.0
  for i in 1..<n {
    let len = points[i - 1].distance(points[i])
    let c = @math.pow(len, alpha)
    chords.push(c)
    total += c
  }
  let params = [0.0]
  let mut current = 0.0
  for c in chords {
    current += c
    params.push(current / total)
  }
  params
}

///|
/// Raises all curves to the highest degree among them (in place).
pub fn match_degree(bsplines : Array[BSplineCurve]) -> Unit raise GordonError {
  if bsplines.length() == 0 {
    return
  }
  let mut max_degree = 0
  for s in bsplines {
    max_degree = @cmp.maximum(max_degree, s.degree())
  }
  for s in bsplines {
    if s.degree() < max_degree {
      s.increase_degree(max_degree)
    }
  }
}

///|
/// Matches the parameter range of all curves to the first one (in place).
pub fn match_parameter_range(
  bsplines : Array[BSplineCurve],
  tolerance~ : Double = 1.0e-15,
) -> Unit raise GordonError {
  if bsplines.length() == 0 {
    return
  }
  let umin_ref = bsplines[0].first_parameter()
  let umax_ref = bsplines[0].last_parameter()
  for i in 1..<bsplines.length() {
    let s = bsplines[i]
    if (s.first_parameter() - umin_ref).abs() > tolerance ||
      (s.last_parameter() - umax_ref).abs() > tolerance {
      reparametrize_bspline(s, umin_ref, umax_ref)
    }
  }
}

///|
/// The multiplicity of the knot within `tol` of `knot` (0 if none).
fn get_knot_multiplicity(
  spline : BSplineCurve,
  knot : Double,
  tol : Double,
) -> Int32 {
  for i in 1..<=spline.nb_knots() {
    if (spline.knot(i) - knot).abs() < tol {
      return spline.multiplicity(i)
    }
  }
  0
}

///|
/// A copy of the curve with the knots inserted to the given
/// multiplicities (BSplineAlgorithms._insert_knots).
fn insert_knots_into(
  spline : BSplineCurve,
  knots : Array[Double],
  mults : Array[Int32],
  tol : Double,
) -> BSplineCurve raise GordonError {
  let s = spline.copy()
  for k in 0..<knots.length() {
    let knot = knots[k]
    let mult = mults[k]
    let mut exists = false
    for i in 1..<=s.nb_knots() {
      if (s.knot(i) - knot).abs() < tol {
        exists = true
        s.increase_multiplicity(i, mult)
        break
      }
    }
    if !exists {
      s.insert_knot(knot, mult~, tolerance=tol, add=false)
    }
  }
  s
}

///|
/// Copies of the curves with a common knot vector: the union of their
/// knots, each with the highest multiplicity it has.
pub fn create_common_knots_vector_curve(
  splines : Array[BSplineCurve],
  tol : Double,
) -> Array[BSplineCurve] raise GordonError {
  if splines.length() == 0 {
    return []
  }
  let all : Array[Double] = []
  for s in splines {
    for i in 1..<=s.nb_knots() {
      let k = s.knot(i)
      if !all.contains(k) {
        all.push(k)
      }
    }
  }
  all.sort()
  let mults = all.map(knot => {
    let mut m = 0
    for s in splines {
      m = @cmp.maximum(m, get_knot_multiplicity(s, knot, tol))
    }
    m
  })
  splines.map(s => insert_knots_into(s, all, mults, tol))
}

///|
/// Maps the curve's knots linearly onto [umin, umax] (in place;
/// BSplCLib::Reparametrize and SetKnots).
pub fn reparametrize_bspline(
  spline : BSplineCurve,
  umin : Double,
  umax : Double,
) -> Unit raise GordonError {
  let knots = spline.knots()
  reparametrize_knots(umin, umax, knots)
  spline.set_knots(knots)
}

///|
/// Copies of the curves (BSplineAlgorithms.to_bsplines for curves that
/// are already B-splines; other curve types are converted by the caller).
pub fn to_bsplines(curves : Array[BSplineCurve]) -> Array[BSplineCurve] {
  curves.map(c => c.copy())
}

///|
/// The approximate size of the curve: the largest distance from its
/// first pole to another (1 if zero).
pub fn scale_curve(spline : BSplineCurve) -> Double {
  let mut s = 0.0
  let first = spline.pole(1)
  for i in 2..<=spline.nb_poles() {
    s = @cmp.maximum(s, first.distance(spline.pole(i)))
  }
  if s > 0.0 {
    s
  } else {
    1.0
  }
}

///|
/// The size of the biggest curve.
pub fn scale_curves(splines : Array[BSplineCurve]) -> Double {
  let mut s = 0.0
  for c in splines {
    s = @cmp.maximum(s, scale_curve(c))
  }
  if s > 0.0 {
    s
  } else {
    1.0
  }
}

///|
/// The size of a point matrix: the largest distance from the first point
/// of a row to the other points of the row.
pub fn scale_points_matrix(points : Array[Array[Pnt]]) -> Double {
  let mut s = 0.0
  for row in points {
    for j in 1..<row.length() {
      s = @cmp.maximum(s, row[0].distance(row[j]))
    }
  }
  s
}

///|
/// The size of a point list: the largest distance between two points (1
/// if zero).
pub fn scale_points(points : Array[Pnt]) -> Double {
  let s = max_distance_of_bounding_box(points)
  if s > 0.0 {
    s
  } else {
    1.0
  }
}

///|
/// All intersections of two curves, as (parameter on spline1, parameter
/// on spline2); `tolerance` is relative to the curves' size.
pub fn intersections(
  spline1 : BSplineCurve,
  spline2 : BSplineCurve,
  tolerance~ : Double = 3.0e-4,
) -> Array[(Double, Double)] raise GordonError {
  let splines_scale = (scale_curve(spline1) + scale_curve(spline2)) / 2.0
  intersect_bsplines(spline1, spline2, tolerance=tolerance * splines_scale).map(r => {
      (r.parm_on_curve1, r.parm_on_curve2)
    },
  )
}

///|
/// The curve reparametrized so that `old_parameters` move to
/// `new_parameters`, by approximation with at most `n_control_pnts` poles
/// (BSplineAlgorithms.reparametrize_bspline_continuously_approx).
pub fn reparametrize_bspline_continuously_approx(
  spline : BSplineCurve,
  old_parameters : Array[Double],
  new_parameters : Array[Double],
  n_control_pnts : Int32,
) -> ApproxResult raise GordonError {
  if old_parameters.length() != new_parameters.length() {
    raise error("parameter sizes dont match")
  }
  let old_pnts = old_parameters.map(p => Pnt::new(p, 0.0, 0.0))
  let reparametrizing_spline = interpolate_points(
    old_pnts,
    parameters=new_parameters,
    tolerance=1.0e-6,
  ) catch {
    _ => raise error("Cannot reparametrize", code=MathError)
  }
  let mut breaks = []
  for i in 1..<(new_parameters.length() - 1) {
    breaks.push(new_parameters[i])
  }
  let par_tol = 1.0e-10
  let kinks = get_kink_parameters(spline)
  for i in 0..<kinks.length() {
    kinks[i] = project_point_on_curve(
      Pnt::new(kinks[i], 0.0, 0.0),
      reparametrizing_spline,
    )
  }
  breaks = breaks.filter(b => {
    !kinks.iter().any(k => is_inside_tolerance(b, k, par_tol))
  })
  let parameters = linspace_with_breaks(
    new_parameters[0],
    new_parameters[new_parameters.length() - 1],
    @cmp.maximum(101, n_control_pnts * 2),
    breaks,
  )
  for kink in kinks {
    // bisect.insort_left
    let mut pos = 0
    while pos < parameters.length() && parameters[pos] < kink {
      pos += 1
    }
    parameters.insert(pos, kink)
  }
  let points = parameters.map(t => {
    spline.value(reparametrizing_spline.value(t).x)
  })
  let make_continuous = spline.is_closed() &&
    spline
    .dn(spline.first_parameter(), 1)
    .angle(spline.dn(spline.last_parameter(), 1)) <
    6.0 / 180.0 * @math.PI
  let approximation = BSplineApproxInterp::new(
    points,
    n_control_pnts,
    degree=3,
    continuous_if_closed=make_continuous,
  )
  let find_index = (target : Double) => {
    for i in 0..<parameters.length() {
      if (parameters[i] - target).abs() < par_tol {
        return i
      }
    }
    -1
  }
  let breaks_for_interpolation = [new_parameters[0]]
  for b in breaks {
    breaks_for_interpolation.push(b)
  }
  breaks_for_interpolation.push(new_parameters[new_parameters.length() - 1])
  for b in breaks_for_interpolation {
    let idx = find_index(b)
    if idx != -1 {
      approximation.interpolate_point(idx)
    }
  }
  for k in kinks {
    let idx = find_index(k)
    if idx != -1 {
      approximation.interpolate_point(idx, with_kink=true)
    }
  }
  approximation.fit_curve_optimal(initial_params=parameters)
}

///|
/// A copy of the curve linearly reparametrized to [umin, umax].
pub fn reparametrize_bspline_simple(
  spline : BSplineCurve,
  umin : Double,
  umax : Double,
) -> BSplineCurve raise GordonError {
  let cu0 = spline.first_parameter()
  let cu1 = spline.last_parameter()
  let a = (umax - umin) / (cu1 - cu0)
  let b = umin - a * cu0
  BSplineCurve::new(
    spline.poles(),
    spline.knots().map(k => a * k + b),
    spline.multiplicities(),
    spline.degree(),
    weights=spline.weights(),
    periodic=spline.is_periodic(),
  )
}

///|
/// The knot vector (flat) of the curve interpolating at `params`, after
/// Park (2000); `params` is shifted for closed curves of even degree.
pub fn knots_from_curve_parameters(
  params : Array[Double],
  degree : Int32,
  closed_curve~ : Bool = false,
) -> Array[Double] raise GordonError {
  if params.length() < 2 {
    raise ValueError("Parameters must contain two or more elements.")
  }
  let mut n_cp = params.length()
  if closed_curve {
    n_cp += degree - 1
  }
  let n_inner_knots = n_cp - degree + 1
  let mut inner = Array::make(n_inner_knots, 0.0)
  inner[0] = params[0]
  inner[n_inner_knots - 1] = params[params.length() - 1]
  if closed_curve && degree % 2 == 0 {
    let m = params.length() - 2
    let dparm = Array::makei(m + 1, i => params[i + 1] - params[i])
    inner[1] = inner[0] + 0.5 * (dparm[0] + dparm[m])
    for iparm in 1..<m {
      inner[iparm + 1] = inner[iparm] + 0.5 * (dparm[iparm - 1] + dparm[iparm])
    }
    for i in 0..<params.length() {
      params[i] = params[i] + dparm[m] / 2.0
    }
  } else if closed_curve {
    if inner.length() != params.length() {
      raise ValueError(
        "Inner knots size must match parameters size for closed curves",
      )
    }
    inner = params.copy()
  } else {
    for j in 1..<(params.length() - degree) {
      let mut sum = 0.0
      for i in j..<(j + degree) {
        sum += params[i]
      }
      inner[j] = sum / degree.to_double()
    }
  }
  let knots = []
  if closed_curve {
    let offset = inner[0] - inner[n_inner_knots - 1]
    for i in 0..<degree {
      knots.push(offset + inner[n_inner_knots - degree - 1 + i])
    }
    for k in inner {
      knots.push(k)
    }
    for i in 0..<degree {
      knots.push(-offset + inner[i + 1])
    }
  } else {
    for _ in 0..<degree {
      knots.push(inner[0])
    }
    for k in inner {
      knots.push(k)
    }
    for _ in 0..<degree {
      knots.push(inner[n_inner_knots - 1])
    }
  }
  if closed_curve && degree <= 1 {
    let n = knots.length()
    knots[0] = knots[1]
    knots[n - 1] = knots[n - 2]
  }
  knots
}

///|
/// The matrix of the `deriv_order`-th derivatives of the B-spline basis
/// functions on flat `knots` at `params` (rows: parameters, columns:
/// control points).
pub fn bspline_basis_mat(
  degree : Int32,
  knots : Array[Double],
  params : Array[Double],
  deriv_order~ : Int32 = 0,
) -> Array[Array[Double]] {
  let n_cp = knots.length() - degree - 1
  let mat = zeros(params.length(), n_cp)
  for i in 0..<params.length() {
    let u = params[i]
    let span = find_span(knots, degree, u)
    let ders = basis_derivatives(span, u, degree, deriv_order, knots)
    for j in 0..<=degree {
      let col = span - degree + j
      if col >= 0 && col < n_cp {
        mat[i][col] = if deriv_order <= degree {
          ders[deriv_order][j]
        } else {
          0.0
        }
      }
    }
  }
  mat
}

///|
/// The largest distance between two of the points.
pub fn max_distance_of_bounding_box(points : Array[Pnt]) -> Double {
  let mut m = 0.0
  for i in 0..<points.length() {
    for j in (i + 1)..<points.length() {
      m = @cmp.maximum(m, points[i].distance(points[j]))
    }
  }
  m
}

///|
/// Whether the point sequence is closed (first and last point within
/// 1e-6 of its size) and C2 continuity is requested.
pub fn is_closed_points(
  points : Array[Pnt],
  c2_continuous~ : Bool = false,
) -> Bool {
  let error_val = 1.0e-6 * max_distance_of_bounding_box(points)
  points[0].is_equal(points[points.length() - 1], error_val) && c2_continuous
}

///|
/// Averaged centripetal parameters of a point matrix in both directions
/// (BSplineAlgorithms.compute_params_bspline_surf).
pub fn compute_params_bspline_surf(
  points : Array[Array[Pnt]],
  alpha~ : Double = 0.5,
) -> (Array[Double], Array[Double]) {
  let rows = points.length()
  let cols = points[0].length()
  let params_u = Array::make(rows, 0.0)
  for j in 0..<cols {
    let line = compute_params_bspline_curve(
      Array::makei(rows, i => points[i][j]),
      alpha~,
    )
    for i in 0..<line.length() {
      params_u[i] = params_u[i] + line[i]
    }
  }
  for i in 0..<rows {
    params_u[i] = params_u[i] / cols.to_double()
  }
  let params_v = Array::make(cols, 0.0)
  for i in 0..<rows {
    let line = compute_params_bspline_curve(points[i], alpha~)
    for j in 0..<line.length() {
      params_v[j] = params_v[j] + line[j]
    }
  }
  for j in 0..<cols {
    params_v[j] = params_v[j] / rows.to_double()
  }
  (params_u, params_v)
}

///|
/// A copy of the surface with U and V swapped.
pub fn flip_surface(surface : BSplineSurface) -> BSplineSurface {
  let s = surface.copy()
  s.exchange_uv()
  s
}

///|
/// Inserts `knot` with multiplicity `count` (capped at the degree) into
/// the distinct knots and multiplicities (in place).
pub fn insert_knot_with_multiplicity(
  knot : Double,
  count : Int32,
  degree : Int32,
  knots : Array[Double],
  mults : Array[Int32],
  tol~ : Double = 1.0e-5,
) -> Unit raise GordonError {
  if !(knots[0] - tol <= knot && knot <= knots[knots.length() - 1] + tol) {
    raise error("knot out of range", code=InvalidArgument)
  }
  for i in 0..<knots.length() {
    if (knots[i] - knot).abs() < tol {
      mults[i] = @cmp.minimum(mults[i] + count, degree)
      return
    }
  }
  let mut idx = 0
  while idx < knots.length() && knots[idx] < knot {
    idx += 1
  }
  knots.insert(idx, knot)
  mults.insert(idx, @cmp.minimum(count, degree))
}

///|
/// Whether all curves have the same first and last knots as the first
/// (BSplineAlgorithms.have_same_range for curves; like the Python it
/// compares knot(1) and knot(nb_knots), which are the parameter range only
/// for clamped curves).
pub fn have_same_range(
  splines : Array[BSplineCurve],
  par_tolerance : Double,
) -> Bool {
  if splines.length() == 0 {
    return true
  }
  let b = splines[0].knot(1)
  let e = splines[0].knot(splines[0].nb_knots())
  for i in 1..<splines.length() {
    let s = splines[i]
    if (s.knot(1) - b).abs() > par_tolerance ||
      (s.knot(s.nb_knots()) - e).abs() > par_tolerance {
      return false
    }
  }
  true
}
