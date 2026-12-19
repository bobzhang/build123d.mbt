// Geom_BSplineCurve: a (possibly rational, possibly periodic) B-spline
// curve, with the subset of OCCT's methods the pipeline calls. Like OCCT's
// it is mutable: reverse, segment, insert_knot, increase_degree,
// set_knots... change the curve in place; `copy` makes an independent
// copy (ocp_gordon's clone_bspline).
//
// Indices of knots, multiplicities, poles and weights are 1-based as in
// OCCT (`knot(1)` is the first knot). Periodic curves evaluate as in OCCT;
// increase_degree and remove_knot keep them periodic as OCCT does, the
// other operations that modify one first make it non-periodic (same
// geometry and parameters, OCCT's SetNotPeriodic).

///|
struct BSplineCurve {
  mut degree : Int32
  mut periodic : Bool
  mut knots : Array[Double]
  mut mults : Array[Int32]
  mut poles : Array[Pnt]
  mut weights : Array[Double]?
}

///|
/// Geom_BSplineCurve's CheckCurveData.
fn check_curve_data(
  poles : Int32,
  knots : Array[Double],
  mults : Array[Int32],
  degree : Int32,
  periodic : Bool,
) -> Unit raise GordonError {
  if degree < 1 || degree > 25 {
    raise Occt("BSpline curve: invalid degree")
  }
  if poles < 2 {
    raise Occt("BSpline curve: at least 2 poles required")
  }
  if knots.length() != mults.length() {
    raise Occt("BSpline curve: Knot and Mult array size mismatch")
  }
  for i in 0..<(knots.length() - 1) {
    if knots[i + 1] - knots[i] <= epsilon(knots[i].abs()) {
      raise Occt("BSpline curve: Knots interval values too close")
    }
  }
  if poles != nb_poles_for(degree, periodic, mults) {
    raise Occt("BSpline curve: # Poles and degree mismatch")
  }
}

///|
/// Whether the weights differ (OCCT's Rational check).
fn weights_rational(weights : Array[Double]) -> Bool {
  for i in 0..<(weights.length() - 1) {
    if (weights[i] - weights[i + 1]).abs() > gp_resolution {
      return true
    }
  }
  false
}

///|
/// A B-spline curve from its poles, distinct knots and multiplicities
/// (Geom_BSplineCurve's constructors). `weights` makes it rational (unless
/// they are all equal).
pub fn BSplineCurve::new(
  poles : Array[Pnt],
  knots : Array[Double],
  mults : Array[Int32],
  degree : Int32,
  weights? : Array[Double],
  periodic~ : Bool = false,
) -> BSplineCurve raise GordonError {
  check_curve_data(poles.length(), knots, mults, degree, periodic)
  let w = match weights {
    None => None
    Some(w) => {
      if w.length() != poles.length() {
        raise Occt("Geom_BSplineCurve: Weights and Poles array size mismatch")
      }
      for x in w {
        if x <= gp_resolution {
          raise Occt("Geom_BSplineCurve: Weights values too small")
        }
      }
      if weights_rational(w) {
        Some(w.copy())
      } else {
        None
      }
    }
  }
  {
    degree,
    periodic,
    knots: knots.copy(),
    mults: mults.copy(),
    poles: poles.copy(),
    weights: w,
  }
}

///|
/// An independent copy (Geom_BSplineCurve::Copy, ocp_gordon's
/// clone_bspline).
pub fn BSplineCurve::copy(self : BSplineCurve) -> BSplineCurve {
  {
    degree: self.degree,
    periodic: self.periodic,
    knots: self.knots.copy(),
    mults: self.mults.copy(),
    poles: self.poles.copy(),
    weights: self.weights.map(w => w.copy()),
  }
}

///|
pub fn BSplineCurve::degree(self : BSplineCurve) -> Int32 {
  self.degree
}

///|
pub fn BSplineCurve::is_periodic(self : BSplineCurve) -> Bool {
  self.periodic
}

///|
pub fn BSplineCurve::is_rational(self : BSplineCurve) -> Bool {
  self.weights is Some(_)
}

///|
pub fn BSplineCurve::nb_poles(self : BSplineCurve) -> Int32 {
  self.poles.length()
}

///|
pub fn BSplineCurve::nb_knots(self : BSplineCurve) -> Int32 {
  self.knots.length()
}

///|
/// The knot of 1-based index `i`.
pub fn BSplineCurve::knot(self : BSplineCurve, i : Int32) -> Double {
  self.knots[i - 1]
}

///|
/// The multiplicity of the knot of 1-based index `i`.
pub fn BSplineCurve::multiplicity(self : BSplineCurve, i : Int32) -> Int32 {
  self.mults[i - 1]
}

///|
/// The pole of 1-based index `i`.
pub fn BSplineCurve::pole(self : BSplineCurve, i : Int32) -> Pnt {
  self.poles[i - 1]
}

///|
/// The weight of 1-based index `i` (1 for a non-rational curve).
pub fn BSplineCurve::weight(self : BSplineCurve, i : Int32) -> Double {
  match self.weights {
    None => 1.0
    Some(w) => w[i - 1]
  }
}

///|
/// The distinct knots.
pub fn BSplineCurve::knots(self : BSplineCurve) -> Array[Double] {
  self.knots.copy()
}

///|
/// The knot multiplicities.
pub fn BSplineCurve::multiplicities(self : BSplineCurve) -> Array[Int32] {
  self.mults.copy()
}

///|
pub fn BSplineCurve::poles(self : BSplineCurve) -> Array[Pnt] {
  self.poles.copy()
}

///|
/// The weights (all 1 for a non-rational curve).
pub fn BSplineCurve::weights(self : BSplineCurve) -> Array[Double] {
  match self.weights {
    None => Array::make(self.poles.length(), 1.0)
    Some(w) => w.copy()
  }
}

///|
/// The flat knot sequence (Geom_BSplineCurve::KnotSequence).
fn BSplineCurve::flat_knots(self : BSplineCurve) -> Array[Double] {
  if self.periodic {
    let (m, k, _) = unperiodize_flat(
      self.degree,
      1,
      self.mults,
      self.knots,
      Array::make(self.poles.length(), 0.0),
    )
    knot_sequence(k, m)
  } else {
    knot_sequence(self.knots, self.mults)
  }
}

///|
pub fn BSplineCurve::first_parameter(self : BSplineCurve) -> Double {
  if self.periodic {
    self.knots[0]
  } else {
    self.flat_knots()[self.degree]
  }
}

///|
pub fn BSplineCurve::last_parameter(self : BSplineCurve) -> Double {
  if self.periodic {
    self.knots[self.knots.length() - 1]
  } else {
    let flat = self.flat_knots()
    flat[flat.length() - self.degree - 1]
  }
}

///|
/// The poles as one flat array: (x, y, z) or, for a rational curve, the
/// weighted (w x, w y, w z, w).
fn BSplineCurve::homogeneous(self : BSplineCurve) -> (Array[Double], Int32) {
  let out = []
  match self.weights {
    None => {
      for p in self.poles {
        out.push(p.x)
        out.push(p.y)
        out.push(p.z)
      }
      (out, 3)
    }
    Some(w) => {
      for i, p in self.poles {
        out.push(p.x * w[i])
        out.push(p.y * w[i])
        out.push(p.z * w[i])
        out.push(w[i])
      }
      (out, 4)
    }
  }
}

///|
/// Sets poles (and weights) from a flat array as `homogeneous` gives it.
fn BSplineCurve::set_homogeneous(
  self : BSplineCurve,
  flat : Array[Double],
  dim : Int32,
) -> Unit {
  let n = flat.length() / dim
  if dim == 3 {
    self.poles = Array::makei(n, i => {
      x: flat[3 * i],
      y: flat[3 * i + 1],
      z: flat[3 * i + 2],
    })
    self.weights = None
  } else {
    let w = Array::makei(n, i => flat[4 * i + 3])
    self.poles = Array::makei(n, i => {
      x: flat[4 * i] / w[i],
      y: flat[4 * i + 1] / w[i],
      z: flat[4 * i + 2] / w[i],
    })
    self.weights = if weights_rational(w) { Some(w) } else { None }
  }
}

///|
/// Geom_BSplineCurve::SetNotPeriodic: the same curve as a non-periodic
/// B-spline.
pub fn BSplineCurve::set_not_periodic(self : BSplineCurve) -> Unit {
  if !self.periodic {
    return
  }
  let (h, dim) = self.homogeneous()
  let (m, k, p) = unperiodize_flat(self.degree, dim, self.mults, self.knots, h)
  self.mults = m
  self.knots = k
  self.periodic = false
  self.set_homogeneous(p, dim)
}

///|
/// The derivatives 0..n at `u`.
fn BSplineCurve::derivatives(
  self : BSplineCurve,
  u : Double,
  n : Int32,
) -> Array[Pnt] {
  let c = if self.periodic {
    let c = self.copy()
    c.set_not_periodic()
    c
  } else {
    self
  }
  let mut u = u
  if self.periodic {
    let first = self.first_parameter()
    let last = self.last_parameter()
    let period = last - first
    while u > last {
      u = u - period
    }
    while u < first {
      u = u + period
    }
  }
  let (h, dim) = c.homogeneous()
  let d = eval_flat(c.degree, c.flat_knots(), h, dim, u, n)
  if dim == 3 {
    return d.map(r => Pnt::new(r[0], r[1], r[2]))
  }
  // rational: C(k) = (A(k) - sum_{i=1..k} C(k,i) w(i) C(k-i)) / w
  let out : Array[Pnt] = []
  for k in 0..<=n {
    let mut v = Pnt::new(d[k][0], d[k][1], d[k][2])
    let mut binom = 1.0
    for i in 1..<=k {
      binom = binom * (k - i + 1).to_double() / i.to_double()
      v = v - out[k - i].scale(binom * d[i][3])
    }
    out.push(v.scale(1.0 / d[0][3]))
  }
  out
}

///|
/// The point at parameter `u` (Geom_Curve::Value).
pub fn BSplineCurve::value(self : BSplineCurve, u : Double) -> Pnt {
  self.derivatives(u, 0)[0]
}

///|
/// The point and first derivative at `u` (D1).
pub fn BSplineCurve::d1(self : BSplineCurve, u : Double) -> (Pnt, Pnt) {
  let d = self.derivatives(u, 1)
  (d[0], d[1])
}

///|
/// The point and first two derivatives at `u` (D2).
pub fn BSplineCurve::d2(self : BSplineCurve, u : Double) -> (Pnt, Pnt, Pnt) {
  let d = self.derivatives(u, 2)
  (d[0], d[1], d[2])
}

///|
/// The n-th derivative at `u` (DN).
pub fn BSplineCurve::dn(self : BSplineCurve, u : Double, n : Int32) -> Pnt {
  self.derivatives(u, n)[n]
}

///|
pub fn BSplineCurve::start_point(self : BSplineCurve) -> Pnt {
  if !self.periodic && self.mults[0] == self.degree + 1 {
    self.poles[0]
  } else {
    self.value(self.first_parameter())
  }
}

///|
pub fn BSplineCurve::end_point(self : BSplineCurve) -> Pnt {
  if !self.periodic && self.mults[self.mults.length() - 1] == self.degree + 1 {
    self.poles[self.poles.length() - 1]
  } else {
    self.value(self.last_parameter())
  }
}

///|
/// Geom_BSplineCurve::IsClosed: the end points are within 1e-8.
pub fn BSplineCurve::is_closed(self : BSplineCurve) -> Bool {
  self.start_point().square_distance(self.end_point()) <= 1.0e-16
}

///|
/// Geom_BSplineCurve::IsCN: whether the curve is C^n everywhere.
pub fn BSplineCurve::is_cn(self : BSplineCurve, n : Int32) -> Bool {
  let max = max_interior_mult(self.degree, self.periodic, self.mults)
  if max == 0 {
    return true
  }
  match self.degree - max {
    0 => n <= 0
    1 => n <= 1
    2 => n <= 2
    _ => {
      let mut all = self.mults[1]
      for i in 1..<(self.mults.length() - 1) {
        all = @cmp.maximum(all, self.mults[i])
      }
      n <= 3 || n <= self.degree - all
    }
  }
}

///|
/// Geom_BSplineCurve::IsEqual: same degree, numbers of knots and poles,
/// multiplicities and weights, and poles within `preci` coordinate by
/// coordinate. Like OCCT's (whose knot loop reuses the pole index), the
/// knot values are only compared beyond the pole count, so in practice not
/// at all.
pub fn BSplineCurve::is_equal(
  self : BSplineCurve,
  other : BSplineCurve,
  preci : Double,
) -> Bool {
  if self.degree != other.degree {
    return false
  }
  if self.knots.length() != other.knots.length() ||
    self.poles.length() != other.poles.length() {
    return false
  }
  for i in 0..<self.poles.length() {
    let a = self.poles[i]
    let b = other.poles[i]
    if (a.x - b.x).abs() > preci ||
      (a.y - b.y).abs() > preci ||
      (a.z - b.z).abs() > preci {
      return false
    }
  }
  // OCCT continues the pole index into the knot loop
  for i in self.poles.length()..<self.knots.length() {
    if (self.knots[i] - other.knots[i]).abs() > preci * 0.01 {
      return false
    }
  }
  for i in 0..<self.mults.length() {
    if self.mults[i] != other.mults[i] {
      return false
    }
  }
  match (self.weights, other.weights) {
    (None, None) => true
    (Some(a), Some(b)) => {
      for i in 0..<a.length() {
        if (a[i] - b[i]).abs() > epsilon(a[i]) {
          return false
        }
      }
      true
    }
    _ => false
  }
}

///|
/// Geom_BSplineCurve::Reverse: the same curve run backwards on the same
/// parameter range.
pub fn BSplineCurve::reverse(self : BSplineCurve) -> Unit {
  self.set_not_periodic()
  reverse_knots(self.knots)
  self.mults.rev_in_place()
  self.poles.rev_in_place()
  match self.weights {
    Some(w) => w.rev_in_place()
    None => ()
  }
}

///|
/// Geom_BSplineCurve::SetKnots: replaces the knot values.
pub fn BSplineCurve::set_knots(
  self : BSplineCurve,
  knots : Array[Double],
) -> Unit raise GordonError {
  check_curve_data(
    self.poles.length(),
    knots,
    self.mults,
    self.degree,
    self.periodic,
  )
  self.knots = knots.copy()
}

///|
/// Geom_BSplineCurve::InsertKnots.
pub fn BSplineCurve::insert_knots(
  self : BSplineCurve,
  knots : Array[Double],
  mults : Array[Int32],
  tolerance~ : Double = 0.0,
  add~ : Bool = false,
) -> Unit raise GordonError {
  self.set_not_periodic()
  let (h, dim) = self.homogeneous()
  match
    insert_knots_flat(
      self.degree,
      dim,
      h,
      self.knots,
      self.mults,
      knots,
      Some(mults),
      tolerance,
      add,
    ) {
    None => raise Occt("Geom_BSplineCurve::InsertKnots")
    Some((p, k, m)) => {
      self.knots = k
      self.mults = m
      self.set_homogeneous(p, dim)
    }
  }
}

///|
/// Geom_BSplineCurve::InsertKnot.
pub fn BSplineCurve::insert_knot(
  self : BSplineCurve,
  u : Double,
  mult~ : Int32 = 1,
  tolerance~ : Double = 0.0,
  add~ : Bool = true,
) -> Unit raise GordonError {
  self.insert_knots([u], [mult], tolerance~, add~)
}

///|
/// Geom_BSplineCurve::IncreaseMultiplicity: raises knot `index` (1-based)
/// to multiplicity `m`.
pub fn BSplineCurve::increase_multiplicity(
  self : BSplineCurve,
  index : Int32,
  m : Int32,
) -> Unit raise GordonError {
  let k = self.knots[index - 1]
  let add = m - self.mults[index - 1]
  self.insert_knots([k], [add], tolerance=epsilon(1.0), add=true)
}

///|
/// Geom_BSplineCurve::IncreaseDegree.
pub fn BSplineCurve::increase_degree(
  self : BSplineCurve,
  degree : Int32,
) -> Unit raise GordonError {
  if degree == self.degree {
    return
  }
  if degree < self.degree || degree > 25 {
    raise Occt("BSpline curve: IncreaseDegree: bad degree value")
  }
  let (h, dim) = self.homogeneous()
  let (p, k, m) = increase_degree_flat(
    self.degree,
    degree,
    dim,
    h,
    self.knots,
    self.mults,
    periodic=self.periodic,
  )
  self.degree = degree
  self.knots = k
  self.mults = m
  self.set_homogeneous(p, dim)
}

///|
/// Geom_BSplineCurve::RemoveKnot: lowers knot `index` (1-based) to
/// multiplicity `m` if the curve moves by at most `tolerance`.
pub fn BSplineCurve::remove_knot(
  self : BSplineCurve,
  index : Int32,
  m : Int32,
  tolerance : Double,
) -> Bool raise GordonError {
  if m < 0 {
    return true
  }
  let idx = index - 1
  let out_of_range = if self.periodic {
    idx < 0 || idx >= self.knots.length()
  } else {
    idx <= first_u_knot_index(self.degree, self.mults) ||
    idx >= last_u_knot_index(self.degree, self.mults)
  }
  if out_of_range {
    raise Occt("BSpline curve: RemoveKnot: index out of range")
  }
  if self.mults[idx] - m <= 0 {
    return true
  }
  let (h, dim) = self.homogeneous()
  match
    remove_knot_flat(
      idx,
      m,
      self.degree,
      dim,
      h,
      self.knots,
      self.mults,
      tolerance,
      periodic=self.periodic,
    ) {
    None => false
    Some((p, k, mm)) => {
      self.knots = k
      self.mults = mm
      self.set_homogeneous(p, dim)
      true
    }
  }
}

///|
/// Geom_BSplineCurve::Segment: keeps the part between u1 and u2, clamped.
pub fn BSplineCurve::segment(
  self : BSplineCurve,
  u1 : Double,
  u2 : Double,
  tolerance~ : Double = PRECISION_PCONFUSION,
) -> Unit raise GordonError {
  if u2 < u1 {
    raise Occt("Geom_BSplineCurve::Segment")
  }
  self.set_not_periodic()
  let deg = self.degree
  let abs_u_max = @cmp.maximum(
    @cmp.maximum(u1.abs(), u2.abs()),
    @cmp.maximum(self.first_parameter().abs(), self.last_parameter().abs()),
  )
  let eps = @cmp.maximum(epsilon(abs_u_max), tolerance)
  self.insert_knots([u1, u2], [deg, deg], tolerance=eps, add=false)
  let nk = self.knots.length()
  let mut index1 = locate_parameter(self.knots, u1, 0, nk - 1)
  if (self.knots[index1 + 1] - u1).abs() <= eps {
    index1 += 1
  }
  let mut index2 = locate_parameter(self.knots, u2, 0, nk - 1)
  if (self.knots[index2 + 1] - u2).abs() <= eps || index2 == index1 {
    index2 += 1
  }
  let new_knots = self.knots[index1:index2 + 1].to_owned()
  let new_mults = self.mults[index1:index2 + 1].to_owned()
  new_mults[0] = deg + 1
  new_mults[new_mults.length() - 1] = deg + 1
  let pindex1 = pole_index(deg, index1, self.mults) + 1
  let pindex2 = @cmp.minimum(
    pole_index(deg, index2, self.mults) + 1,
    self.poles.length(),
  )
  let new_poles = self.poles[pindex1 - 1:pindex2].to_owned()
  let new_weights = self.weights.map(w => w[pindex1 - 1:pindex2].to_owned())
  self.knots = new_knots
  self.mults = new_mults
  self.poles = new_poles
  self.weights = new_weights
}

///|
/// Geom_BSplineCurve::SetPole.
pub fn BSplineCurve::set_pole(self : BSplineCurve, i : Int32, p : Pnt) -> Unit {
  self.poles[i - 1] = p
}
