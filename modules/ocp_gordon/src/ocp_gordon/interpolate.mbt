// Point interpolation as OCCT does it: BSplCLib::Interpolate and
// GeomAPI_Interpolate / Geom2dAPI_Interpolate (non-periodic, without
// tangents; 2D points are points with z = 0), and the point projection
// GeomAPI_ProjectPointOnCurve::LowerDistanceParameter.

///|
/// BSplCLib::Interpolate: the poles of the curve of degree `degree` on
/// `flat` knots whose derivative of order contact[i] at params[i] is
/// values[i]. None if the system is singular.
fn bsplclib_interpolate(
  degree : Int32,
  flat : Array[Double],
  params : Array[Double],
  contact : Array[Int32],
  values : Array[Pnt],
) -> Array[Pnt]? {
  let n = params.length()
  let a = zeros(n, n)
  for i in 0..<n {
    let span = find_span(flat, degree, params[i])
    let ders = basis_derivatives(span, params[i], degree, contact[i], flat)
    for j in 0..<=degree {
      let col = span - degree + j
      if col >= 0 && col < n {
        a[i][col] = ders[contact[i]][j]
      }
    }
  }
  let b = values.map(p => [p.x, p.y, p.z])
  let x = solve_linear(a, b) catch { _ => return None }
  Some(x.map(r => Pnt::new(r[0], r[1], r[2])))
}

///|
/// The first derivative at `x` of the polynomial through (t[i], y[i]) for
/// i in [from, from + degree] (PLib::EvalLagrange with DerivativeRequest 1).
fn lagrange_derivative(
  x : Double,
  t : Array[Double],
  y : Array[Pnt],
  from : Int32,
  degree : Int32,
) -> Pnt {
  // Newton divided differences
  let c = Array::makei(degree + 1, i => y[from + i])
  for k in 1..<=degree {
    for ii in 0..<=(degree - k) {
      let i = degree - ii
      c[i] = (c[i] - c[i - 1]).scale(1.0 / (t[from + i] - t[from + i - k]))
    }
  }
  let mut p = c[degree]
  let mut dp = Pnt::new(0.0, 0.0, 0.0)
  for kk in 0..<degree {
    let k = degree - 1 - kk
    let dx = x - t[from + k]
    dp = dp.scale(dx) + p
    p = p.scale(dx) + c[k]
  }
  dp
}

///|
/// GeomAPI_Interpolate (and Geom2dAPI_Interpolate) for an open curve
/// without tangent constraints: degree 1 through 2 points, 2 through 3,
/// otherwise a cubic with end tangents from the Lagrange polynomial
/// through the end points. `parameters` default to the cumulated chord
/// lengths.
pub fn interpolate_points(
  points : Array[Pnt],
  parameters? : Array[Double],
  tolerance~ : Double = 1.0e-6,
) -> BSplineCurve raise GordonError {
  let num_points = points.length()
  if num_points < 2 {
    raise Occt("GeomAPI_Interpolate: too few points")
  }
  for i in 0..<(num_points - 1) {
    if points[i].square_distance(points[i + 1]) < tolerance * tolerance {
      raise Occt("GeomAPI_Interpolate: points too close")
    }
  }
  let params = match parameters {
    Some(p) => {
      if p.length() != num_points {
        raise Occt("GeomAPI_Interpolate: wrong number of parameters")
      }
      for i in 0..<(num_points - 1) {
        if p[i + 1] - p[i] < 2.2250738585072014e-308 {
          raise Occt("GeomAPI_Interpolate: parameters not increasing")
        }
      }
      p.copy()
    }
    None => {
      let p = [0.0]
      for i in 0..<(num_points - 1) {
        p.push(p[i] + points[i].distance(points[i + 1]))
      }
      p
    }
  }
  if num_points == 2 {
    return BSplineCurve::new(points, params, [2, 2], 1)
  }
  if num_points == 3 {
    let flat = [
      params[0],
      params[0],
      params[0],
      params[2],
      params[2],
      params[2],
    ]
    match bsplclib_interpolate(2, flat, params, [0, 0, 0], points) {
      Some(poles) =>
        return BSplineCurve::new(poles, [params[0], params[2]], [3, 3], 2)
      None => raise Occt("GeomAPI_Interpolate: not done")
    }
  }
  // degree 3 with end tangents from the Lagrange polynomial of degree 3
  let ldeg = 3
  let t1 = lagrange_derivative(params[0], params, points, 0, ldeg)
  let tn = lagrange_derivative(
    params[num_points - 1],
    params,
    points,
    num_points - 1 - ldeg,
    ldeg,
  )
  let iparams = [params[0], params[0]]
  let values = [points[0], t1]
  let contact = [0, 1]
  for i in 1..<(num_points - 1) {
    iparams.push(params[i])
    values.push(points[i])
    contact.push(0)
  }
  iparams.push(params[num_points - 1])
  iparams.push(params[num_points - 1])
  values.push(tn)
  values.push(points[num_points - 1])
  contact.push(1)
  contact.push(0)
  let flat = [params[0], params[0], params[0]]
  for p in params {
    flat.push(p)
  }
  for _ in 0..<3 {
    flat.push(params[num_points - 1])
  }
  let mults = Array::make(num_points, 1)
  mults[0] = 4
  mults[num_points - 1] = 4
  match bsplclib_interpolate(3, flat, iparams, contact, values) {
    Some(poles) => BSplineCurve::new(poles, params, mults, 3)
    None => raise Occt("GeomAPI_Interpolate: not done")
  }
}

///|
/// GeomAPI_ProjectPointOnCurve(...).LowerDistanceParameter(): the
/// parameter of the curve point closest to `p` (sampling, then a
/// golden-section and Newton refinement of the nearest samples).
pub fn project_point_on_curve(p : Pnt, curve : BSplineCurve) -> Double {
  let u0 = curve.first_parameter()
  let u1 = curve.last_parameter()
  let n = @cmp.maximum(100, 10 * curve.nb_poles())
  let dist = (u : Double) => curve.value(u).square_distance(p)
  let samples = Array::makei(n + 1, i => {
    u0 + (u1 - u0) * i.to_double() / n.to_double()
  })
  let d = samples.map(dist)
  let mut best_u = u0
  let mut best_d = d[0]
  if d[n] < best_d {
    best_u = u1
    best_d = d[n]
  }
  // refines a local minimum in [lo, hi]
  let refine = (lo : Double, hi : Double) => {
    let mut a = lo
    let mut b = hi
    let gr = (5.0.sqrt() - 1.0) / 2.0
    let mut c = b - gr * (b - a)
    let mut e = a + gr * (b - a)
    let mut fc = dist(c)
    let mut fe = dist(e)
    for _ in 0..<200 {
      if (b - a).abs() <= 1.0e-15 * @cmp.maximum(1.0, b.abs()) {
        break
      }
      if fc < fe {
        b = e
        e = c
        fe = fc
        c = b - gr * (b - a)
        fc = dist(c)
      } else {
        a = c
        c = e
        fc = fe
        e = a + gr * (b - a)
        fe = dist(e)
      }
    }
    let mut u = (a + b) / 2.0
    // Newton on (C(u) - p) . C'(u) = 0
    for _ in 0..<10 {
      let (pt, d1, d2) = curve.d2(u)
      let diff = pt - p
      let f = diff.dot(d1)
      let df = d1.dot(d1) + diff.dot(d2)
      if df.abs() < 1.0e-300 {
        break
      }
      let nu = u - f / df
      if nu < lo || nu > hi {
        break
      }
      if dist(nu) > dist(u) {
        break
      }
      u = nu
    }
    let du = dist(u)
    if du < best_d {
      best_d = du
      best_u = u
    }
  }
  // a minimum within the first or last sample interval
  if d[0] <= d[1] {
    refine(samples[0], samples[1])
  }
  if d[n] <= d[n - 1] {
    refine(samples[n - 1], samples[n])
  }
  for i in 1..<n {
    if d[i] <= d[i - 1] && d[i] <= d[i + 1] {
      refine(samples[i - 1], samples[i + 1])
    }
  }
  best_u
}
