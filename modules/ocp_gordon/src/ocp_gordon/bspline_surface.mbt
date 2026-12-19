// Geom_BSplineSurface: a non-rational, non-periodic B-spline surface (the
// only kind the Gordon pipeline builds), with the subset of OCCT's methods
// the pipeline calls. Mutable like OCCT's; indices are 1-based. Pole (i, j)
// has U index i and V index j.

///|
struct BSplineSurface {
  mut u_degree : Int32
  mut v_degree : Int32
  mut u_knots : Array[Double]
  mut v_knots : Array[Double]
  mut u_mults : Array[Int32]
  mut v_mults : Array[Int32]
  // poles[i][j]: U index i, V index j (0-based)
  mut poles : Array[Array[Pnt]]
}

///|
/// A surface from its poles (rows along U), distinct knots and
/// multiplicities (Geom_BSplineSurface's non-rational constructor).
pub fn BSplineSurface::new(
  poles : Array[Array[Pnt]],
  u_knots : Array[Double],
  v_knots : Array[Double],
  u_mults : Array[Int32],
  v_mults : Array[Int32],
  u_degree : Int32,
  v_degree : Int32,
) -> BSplineSurface raise GordonError {
  if poles.length() == 0 {
    raise Occt("BSpline surface: no poles")
  }
  let nv = poles[0].length()
  for row in poles {
    if row.length() != nv {
      raise Occt("BSpline surface: ragged pole array")
    }
  }
  check_curve_data(poles.length(), u_knots, u_mults, u_degree, false)
  check_curve_data(nv, v_knots, v_mults, v_degree, false)
  {
    u_degree,
    v_degree,
    u_knots: u_knots.copy(),
    v_knots: v_knots.copy(),
    u_mults: u_mults.copy(),
    v_mults: v_mults.copy(),
    poles: poles.map(r => r.copy()),
  }
}

///|
/// An independent copy (ocp_gordon's clone_bspline_surface).
pub fn BSplineSurface::copy(self : BSplineSurface) -> BSplineSurface {
  {
    u_degree: self.u_degree,
    v_degree: self.v_degree,
    u_knots: self.u_knots.copy(),
    v_knots: self.v_knots.copy(),
    u_mults: self.u_mults.copy(),
    v_mults: self.v_mults.copy(),
    poles: self.poles.map(r => r.copy()),
  }
}

///|
pub fn BSplineSurface::u_degree(self : BSplineSurface) -> Int32 {
  self.u_degree
}

///|
pub fn BSplineSurface::v_degree(self : BSplineSurface) -> Int32 {
  self.v_degree
}

///|
pub fn BSplineSurface::nb_u_poles(self : BSplineSurface) -> Int32 {
  self.poles.length()
}

///|
pub fn BSplineSurface::nb_v_poles(self : BSplineSurface) -> Int32 {
  self.poles[0].length()
}

///|
pub fn BSplineSurface::nb_u_knots(self : BSplineSurface) -> Int32 {
  self.u_knots.length()
}

///|
pub fn BSplineSurface::nb_v_knots(self : BSplineSurface) -> Int32 {
  self.v_knots.length()
}

///|
pub fn BSplineSurface::u_knot(self : BSplineSurface, i : Int32) -> Double {
  self.u_knots[i - 1]
}

///|
pub fn BSplineSurface::v_knot(self : BSplineSurface, i : Int32) -> Double {
  self.v_knots[i - 1]
}

///|
pub fn BSplineSurface::u_multiplicity(
  self : BSplineSurface,
  i : Int32,
) -> Int32 {
  self.u_mults[i - 1]
}

///|
pub fn BSplineSurface::v_multiplicity(
  self : BSplineSurface,
  i : Int32,
) -> Int32 {
  self.v_mults[i - 1]
}

///|
pub fn BSplineSurface::u_knots(self : BSplineSurface) -> Array[Double] {
  self.u_knots.copy()
}

///|
pub fn BSplineSurface::v_knots(self : BSplineSurface) -> Array[Double] {
  self.v_knots.copy()
}

///|
pub fn BSplineSurface::u_multiplicities(self : BSplineSurface) -> Array[Int32] {
  self.u_mults.copy()
}

///|
pub fn BSplineSurface::v_multiplicities(self : BSplineSurface) -> Array[Int32] {
  self.v_mults.copy()
}

///|
/// The pole of 1-based indices (i, j).
pub fn BSplineSurface::pole(self : BSplineSurface, i : Int32, j : Int32) -> Pnt {
  self.poles[i - 1][j - 1]
}

///|
/// The poles, rows along U.
pub fn BSplineSurface::poles(self : BSplineSurface) -> Array[Array[Pnt]] {
  self.poles.map(r => r.copy())
}

///|
pub fn BSplineSurface::set_pole(
  self : BSplineSurface,
  i : Int32,
  j : Int32,
  p : Pnt,
) -> Unit {
  self.poles[i - 1][j - 1] = p
}

///|
/// The parameter bounds (u1, u2, v1, v2).
pub fn BSplineSurface::bounds(
  self : BSplineSurface,
) -> (Double, Double, Double, Double) {
  let fu = knot_sequence(self.u_knots, self.u_mults)
  let fv = knot_sequence(self.v_knots, self.v_mults)
  (
    fu[self.u_degree],
    fu[fu.length() - self.u_degree - 1],
    fv[self.v_degree],
    fv[fv.length() - self.v_degree - 1],
  )
}

///|
/// The point at (u, v).
pub fn BSplineSurface::value(
  self : BSplineSurface,
  u : Double,
  v : Double,
) -> Pnt {
  self.derivatives(u, v, 0).0
}

///|
/// The point and the first partial derivatives at (u, v) (D1).
pub fn BSplineSurface::d1(
  self : BSplineSurface,
  u : Double,
  v : Double,
) -> (Pnt, Pnt, Pnt) {
  self.derivatives(u, v, 1)
}

///|
fn BSplineSurface::derivatives(
  self : BSplineSurface,
  u : Double,
  v : Double,
  n : Int32,
) -> (Pnt, Pnt, Pnt) {
  let fu = knot_sequence(self.u_knots, self.u_mults)
  let fv = knot_sequence(self.v_knots, self.v_mults)
  let su = find_span(fu, self.u_degree, u)
  let sv = find_span(fv, self.v_degree, v)
  let bu = basis_derivatives(su, u, self.u_degree, n, fu)
  let bv = basis_derivatives(sv, v, self.v_degree, n, fv)
  let mut p = Pnt::new(0.0, 0.0, 0.0)
  let mut du = Pnt::new(0.0, 0.0, 0.0)
  let mut dv = Pnt::new(0.0, 0.0, 0.0)
  for i in 0..<=self.u_degree {
    for j in 0..<=self.v_degree {
      let q = self.poles[su - self.u_degree + i][sv - self.v_degree + j]
      p = p + q.scale(bu[0][i] * bv[0][j])
      if n >= 1 {
        du = du + q.scale(bu[1][i] * bv[0][j])
        dv = dv + q.scale(bu[0][i] * bv[1][j])
      }
    }
  }
  (p, du, dv)
}

///|
/// Geom_BSplineSurface::ExchangeUV: swaps the parametric directions.
pub fn BSplineSurface::exchange_uv(self : BSplineSurface) -> Unit {
  let nu = self.poles.length()
  let nv = self.poles[0].length()
  self.poles = Array::makei(nv, j => Array::makei(nu, i => self.poles[i][j]))
  let d = self.u_degree
  self.u_degree = self.v_degree
  self.v_degree = d
  let k = self.u_knots
  self.u_knots = self.v_knots
  self.v_knots = k
  let m = self.u_mults
  self.u_mults = self.v_mults
  self.v_mults = m
}

///|
/// The poles flattened as a curve along U (each U row is one "pole" of
/// dimension 3 * NbVPoles), or along V.
fn BSplineSurface::flat_poles(
  self : BSplineSurface,
  along_u : Bool,
) -> Array[Double] {
  let nu = self.poles.length()
  let nv = self.poles[0].length()
  let out = []
  if along_u {
    for i in 0..<nu {
      for j in 0..<nv {
        let p = self.poles[i][j]
        out.push(p.x)
        out.push(p.y)
        out.push(p.z)
      }
    }
  } else {
    for j in 0..<nv {
      for i in 0..<nu {
        let p = self.poles[i][j]
        out.push(p.x)
        out.push(p.y)
        out.push(p.z)
      }
    }
  }
  out
}

///|
fn BSplineSurface::set_flat_poles(
  self : BSplineSurface,
  flat : Array[Double],
  along_u : Bool,
  other_count : Int32,
) -> Unit {
  let count = flat.length() / (3 * other_count)
  let at = (a : Int32, b : Int32) => {
    let k = 3 * (a * other_count + b)
    Pnt::new(flat[k], flat[k + 1], flat[k + 2])
  }
  if along_u {
    self.poles = Array::makei(count, i => {
      Array::makei(other_count, j => at(i, j))
    })
  } else {
    self.poles = Array::makei(other_count, i => {
      Array::makei(count, j => at(j, i))
    })
  }
}

///|
/// Geom_BSplineSurface::IncreaseDegree.
pub fn BSplineSurface::increase_degree(
  self : BSplineSurface,
  u_degree : Int32,
  v_degree : Int32,
) -> Unit raise GordonError {
  if u_degree != self.u_degree {
    if u_degree < self.u_degree || u_degree > 25 {
      raise Occt("Geom_BSplineSurface::IncreaseDegree")
    }
    let nv = self.nb_v_poles()
    let (p, k, m) = increase_degree_flat(
      self.u_degree,
      u_degree,
      3 * nv,
      self.flat_poles(true),
      self.u_knots,
      self.u_mults,
    )
    self.u_degree = u_degree
    self.u_knots = k
    self.u_mults = m
    self.set_flat_poles(p, true, nv)
  }
  if v_degree != self.v_degree {
    if v_degree < self.v_degree || v_degree > 25 {
      raise Occt("Geom_BSplineSurface::IncreaseDegree")
    }
    let nu = self.nb_u_poles()
    let (p, k, m) = increase_degree_flat(
      self.v_degree,
      v_degree,
      3 * nu,
      self.flat_poles(false),
      self.v_knots,
      self.v_mults,
    )
    self.v_degree = v_degree
    self.v_knots = k
    self.v_mults = m
    self.set_flat_poles(p, false, nu)
  }
}

///|
/// Geom_BSplineSurface::InsertUKnots.
pub fn BSplineSurface::insert_u_knots(
  self : BSplineSurface,
  knots : Array[Double],
  mults : Array[Int32],
  tolerance~ : Double = 0.0,
  add~ : Bool = true,
) -> Unit raise GordonError {
  let nv = self.nb_v_poles()
  match
    insert_knots_flat(
      self.u_degree,
      3 * nv,
      self.flat_poles(true),
      self.u_knots,
      self.u_mults,
      knots,
      Some(mults),
      tolerance,
      add,
    ) {
    None => raise Occt("Geom_BSplineSurface::InsertUKnots")
    Some((p, k, m)) => {
      self.u_knots = k
      self.u_mults = m
      self.set_flat_poles(p, true, nv)
    }
  }
}

///|
/// Geom_BSplineSurface::InsertVKnots.
pub fn BSplineSurface::insert_v_knots(
  self : BSplineSurface,
  knots : Array[Double],
  mults : Array[Int32],
  tolerance~ : Double = 0.0,
  add~ : Bool = true,
) -> Unit raise GordonError {
  let nu = self.nb_u_poles()
  match
    insert_knots_flat(
      self.v_degree,
      3 * nu,
      self.flat_poles(false),
      self.v_knots,
      self.v_mults,
      knots,
      Some(mults),
      tolerance,
      add,
    ) {
    None => raise Occt("Geom_BSplineSurface::InsertVKnots")
    Some((p, k, m)) => {
      self.v_knots = k
      self.v_mults = m
      self.set_flat_poles(p, false, nu)
    }
  }
}

///|
/// Geom_BSplineSurface::RemoveUKnot: lowers U knot `index` (1-based) to
/// multiplicity `m` if the surface moves by at most `tolerance`.
pub fn BSplineSurface::remove_u_knot(
  self : BSplineSurface,
  index : Int32,
  m : Int32,
  tolerance : Double,
) -> Bool raise GordonError {
  self.remove_knot_dir(true, index, m, tolerance)
}

///|
/// Geom_BSplineSurface::RemoveVKnot.
pub fn BSplineSurface::remove_v_knot(
  self : BSplineSurface,
  index : Int32,
  m : Int32,
  tolerance : Double,
) -> Bool raise GordonError {
  self.remove_knot_dir(false, index, m, tolerance)
}

///|
fn BSplineSurface::remove_knot_dir(
  self : BSplineSurface,
  along_u : Bool,
  index : Int32,
  m : Int32,
  tolerance : Double,
) -> Bool raise GordonError {
  if m < 0 {
    return true
  }
  let (degree, knots, mults) = if along_u {
    (self.u_degree, self.u_knots, self.u_mults)
  } else {
    (self.v_degree, self.v_knots, self.v_mults)
  }
  let other = if along_u { self.nb_v_poles() } else { self.nb_u_poles() }
  let idx = index - 1
  let i1 = first_u_knot_index(degree, mults)
  let i2 = last_u_knot_index(degree, mults)
  if idx <= i1 || idx >= i2 {
    raise Occt("Geom_BSplineSurface::RemoveKnot: index out of range")
  }
  if mults[idx] - m <= 0 {
    return true
  }
  match
    remove_knot_flat(
      idx,
      m,
      degree,
      3 * other,
      self.flat_poles(along_u),
      knots,
      mults,
      tolerance,
    ) {
    None => false
    Some((p, k, mm)) => {
      if along_u {
        self.u_knots = k
        self.u_mults = mm
      } else {
        self.v_knots = k
        self.v_mults = mm
      }
      self.set_flat_poles(p, along_u, other)
      true
    }
  }
}
