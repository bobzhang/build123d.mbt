// The scipy.optimize pieces ocp_gordon uses: minimize_scalar with the
// "Bounded" method (Brent's fminbound) and minimize with "BFGS"
// (math_BFGS in misc.py, with its finite-difference initial inverse
// Hessian). The BFGS line search is scipy's line_search_wolfe2 (scipy
// tries MINPACK's dcsrch first and falls back to it).

///|
/// scipy.optimize.minimize_scalar(func, bounds=(x1, x2), method="Bounded",
/// options={"xatol": xatol}): returns (x, fun, success).
fn minimize_scalar_bounded(
  func : (Double) -> Double,
  x1 : Double,
  x2 : Double,
  xatol~ : Double = 1.0e-5,
  maxiter~ : Int32 = 500,
) -> (Double, Double, Bool) {
  let sqrt_eps = 2.2e-16.sqrt()
  let golden_mean = 0.5 * (3.0 - 5.0.sqrt())
  let mut a = x1
  let mut b = x2
  let mut fulc = a + golden_mean * (b - a)
  let mut nfc = fulc
  let mut xf = fulc
  let mut rat = 0.0
  let mut e = 0.0
  let mut x = xf
  let mut fx = func(x)
  let mut num = 1
  let mut fu = @double.infinity
  let mut ffulc = fx
  let mut fnfc = fx
  let mut xm = 0.5 * (a + b)
  let mut tol1 = sqrt_eps * xf.abs() + xatol / 3.0
  let mut tol2 = 2.0 * tol1
  let mut flag = 0
  let sign = (v : Double) => {
    if v > 0.0 {
      1.0
    } else if v < 0.0 {
      -1.0
    } else {
      0.0
    }
  }
  while (xf - xm).abs() > tol2 - 0.5 * (b - a) {
    let mut golden = true
    if e.abs() > tol1 {
      golden = false
      let mut r = (xf - nfc) * (fx - ffulc)
      let mut q = (xf - fulc) * (fx - fnfc)
      let mut p = (xf - fulc) * q - (xf - nfc) * r
      q = 2.0 * (q - r)
      if q > 0.0 {
        p = -p
      }
      q = q.abs()
      r = e
      e = rat
      if p.abs() < (0.5 * q * r).abs() && p > q * (a - xf) && p < q * (b - xf) {
        rat = (p + 0.0) / q
        x = xf + rat
        if x - a < tol2 || b - x < tol2 {
          let si = sign(xm - xf) + (if xm - xf == 0.0 { 1.0 } else { 0.0 })
          rat = tol1 * si
        }
      } else {
        golden = true
      }
    }
    if golden {
      e = if xf >= xm { a - xf } else { b - xf }
      rat = golden_mean * e
    }
    let si = sign(rat) + (if rat == 0.0 { 1.0 } else { 0.0 })
    x = xf + si * @cmp.maximum(rat.abs(), tol1)
    fu = func(x)
    num += 1
    if fu <= fx {
      if x >= xf {
        a = xf
      } else {
        b = xf
      }
      fulc = nfc
      ffulc = fnfc
      nfc = xf
      fnfc = fx
      xf = x
      fx = fu
    } else {
      if x < xf {
        a = x
      } else {
        b = x
      }
      if fu <= fnfc || nfc == xf {
        fulc = nfc
        ffulc = fnfc
        nfc = x
        fnfc = fu
      } else if fu <= ffulc || fulc == xf || fulc == nfc {
        fulc = x
        ffulc = fu
      }
    }
    xm = 0.5 * (a + b)
    tol1 = sqrt_eps * xf.abs() + xatol / 3.0
    tol2 = 2.0 * tol1
    if num >= maxiter {
      flag = 1
      break
    }
  }
  if xf.is_nan() || fx.is_nan() || fu.is_nan() {
    flag = 2
  }
  (xf, fx, flag == 0)
}

///|
/// scipy's _cubicmin.
fn cubicmin(
  a : Double,
  fa : Double,
  fpa : Double,
  b : Double,
  fb : Double,
  c : Double,
  fc : Double,
) -> Double? {
  let cc = fpa
  let db = b - a
  let dc = c - a
  let denom = db * dc * (db * dc) * (db - dc)
  let r0 = fb - fa - cc * db
  let r1 = fc - fa - cc * dc
  let aa = (dc * dc * r0 - db * db * r1) / denom
  let bb = (-dc * dc * dc * r0 + db * db * db * r1) / denom
  let radical = bb * bb - 3.0 * aa * cc
  let xmin = a + (-bb + radical.sqrt()) / (3.0 * aa)
  if xmin.is_nan() || xmin.is_inf() {
    None
  } else {
    Some(xmin)
  }
}

///|
/// scipy's _quadmin.
fn quadmin(
  a : Double,
  fa : Double,
  fpa : Double,
  b : Double,
  fb : Double,
) -> Double? {
  let db = b - a
  let bb = (fb - fa - fpa * db) / (db * db)
  let xmin = a - fpa / (2.0 * bb)
  if xmin.is_nan() || xmin.is_inf() {
    None
  } else {
    Some(xmin)
  }
}

///|
/// scipy's _zoom: (alpha, phi, derphi) or None.
fn wolfe_zoom(
  a_lo0 : Double,
  a_hi0 : Double,
  phi_lo0 : Double,
  phi_hi0 : Double,
  derphi_lo0 : Double,
  phi : (Double) -> Double,
  derphi : (Double) -> Double,
  phi0 : Double,
  derphi0 : Double,
  c1 : Double,
  c2 : Double,
) -> (Double, Double, Double)? {
  let maxiter = 10
  let delta1 = 0.2
  let delta2 = 0.1
  let mut a_lo = a_lo0
  let mut a_hi = a_hi0
  let mut phi_lo = phi_lo0
  let mut phi_hi = phi_hi0
  let mut derphi_lo = derphi_lo0
  let mut phi_rec = phi0
  let mut a_rec = 0.0
  let mut i = 0
  while true {
    let dalpha = a_hi - a_lo
    let (a, b) = if dalpha < 0.0 { (a_hi, a_lo) } else { (a_lo, a_hi) }
    let mut a_j : Double? = None
    let mut cchk = 0.0
    if i > 0 {
      cchk = delta1 * dalpha
      a_j = cubicmin(a_lo, phi_lo, derphi_lo, a_hi, phi_hi, a_rec, phi_rec)
    }
    let bad = match a_j {
      None => true
      Some(v) => i == 0 || v > b - cchk || v < a + cchk
    }
    if bad {
      let qchk = delta2 * dalpha
      a_j = quadmin(a_lo, phi_lo, derphi_lo, a_hi, phi_hi)
      match a_j {
        Some(v) if !(v > b - qchk || v < a + qchk) => ()
        _ => a_j = Some(a_lo + 0.5 * dalpha)
      }
    }
    let aj = a_j.unwrap()
    let phi_aj = phi(aj)
    if phi_aj > phi0 + c1 * aj * derphi0 || phi_aj >= phi_lo {
      phi_rec = phi_hi
      a_rec = a_hi
      a_hi = aj
      phi_hi = phi_aj
    } else {
      let derphi_aj = derphi(aj)
      if derphi_aj.abs() <= -c2 * derphi0 {
        return Some((aj, phi_aj, derphi_aj))
      }
      if derphi_aj * (a_hi - a_lo) >= 0.0 {
        phi_rec = phi_hi
        a_rec = a_hi
        a_hi = a_lo
        phi_hi = phi_lo
      } else {
        phi_rec = phi_lo
        a_rec = a_lo
      }
      a_lo = aj
      phi_lo = phi_aj
      derphi_lo = derphi_aj
    }
    i += 1
    if i > maxiter {
      return None
    }
  }
  None
}

///|
/// scipy's scalar_search_wolfe2: the step alpha, or None if the line
/// search fails.
fn scalar_search_wolfe2(
  phi : (Double) -> Double,
  derphi : (Double) -> Double,
  phi0 : Double,
  old_phi0 : Double,
  derphi0 : Double,
  c1 : Double,
  c2 : Double,
  amax : Double,
) -> Double? {
  let maxiter = 10
  let mut alpha0 = 0.0
  let mut alpha1 = if derphi0 != 0.0 {
    let a = @cmp.minimum(1.0, 1.01 * 2.0 * (phi0 - old_phi0) / derphi0)
    if a < 0.0 {
      1.0
    } else {
      a
    }
  } else {
    1.0
  }
  alpha1 = @cmp.minimum(alpha1, amax)
  let mut phi_a1 = phi(alpha1)
  let mut phi_a0 = phi0
  let mut derphi_a0 = derphi0
  for i in 0..<maxiter {
    if alpha1 == 0.0 || alpha0 > amax {
      return None
    }
    if phi_a1 > phi0 + c1 * alpha1 * derphi0 || (phi_a1 >= phi_a0 && i > 0) {
      return wolfe_zoom(
        alpha0, alpha1, phi_a0, phi_a1, derphi_a0, phi, derphi, phi0, derphi0, c1,
        c2,
      ).map(r => r.0)
    }
    let derphi_a1 = derphi(alpha1)
    if derphi_a1.abs() <= -c2 * derphi0 {
      return Some(alpha1)
    }
    if derphi_a1 >= 0.0 {
      return wolfe_zoom(
        alpha1, alpha0, phi_a1, phi_a0, derphi_a1, phi, derphi, phi0, derphi0, c1,
        c2,
      ).map(r => r.0)
    }
    let alpha2 = @cmp.minimum(2.0 * alpha1, amax)
    alpha0 = alpha1
    alpha1 = alpha2
    phi_a0 = phi_a1
    phi_a1 = phi(alpha1)
    derphi_a0 = derphi_a1
  }
  Some(alpha1)
}

///|
/// Symmetric 2x2 eigen-decomposition: (eigenvalues, eigenvectors as
/// columns).
fn eigh2(m : Array[Array[Double]]) -> (Array[Double], Array[Array[Double]]) {
  let a = m[0][0]
  let b = m[0][1]
  let d = m[1][1]
  if b == 0.0 {
    if a <= d {
      return ([a, d], [[1.0, 0.0], [0.0, 1.0]])
    } else {
      return ([d, a], [[0.0, 1.0], [1.0, 0.0]])
    }
  }
  let tr = a + d
  let disc = ((a - d) * (a - d) / 4.0 + b * b).sqrt()
  let l1 = tr / 2.0 - disc
  let l2 = tr / 2.0 + disc
  let vec = (l : Double) => {
    let (x, y) = if (a - l).abs() > (d - l).abs() {
      (-b, a - l)
    } else {
      (d - l, -b)
    }
    let n = (x * x + y * y).sqrt()
    (x / n, y / n)
  }
  let (x1, y1) = vec(l1)
  let (x2, y2) = vec(l2)
  ([l1, l2], [[x1, x2], [y1, y2]])
}

///|
/// misc.py's estimate_initial_inv_hessian for two variables.
fn estimate_initial_inv_hessian(
  f : (Array[Double]) -> (Double, Array[Double]),
  x0 : Array[Double],
) -> Array[Array[Double]] {
  let rel_eps = 1.0e-8
  let reg = 1.0e-8
  let n = 2
  let h = zeros(n, n)
  for j in 0..<n {
    let eps = rel_eps * @cmp.maximum(1.0, x0[j].abs())
    let xp = x0.copy()
    xp[j] = xp[j] + eps
    let xm = x0.copy()
    xm[j] = xm[j] - eps
    let (_, gp) = f(xp)
    let (_, gm) = f(xm)
    for i in 0..<n {
      h[i][j] = (gp[i] - gm[i]) / (2.0 * eps)
    }
  }
  let off = 0.5 * (h[0][1] + h[1][0])
  h[0][1] = off
  h[1][0] = off
  let diag_scale = @cmp.maximum(@cmp.maximum(h[0][0].abs(), h[1][1].abs()), 1.0)
  let a = h[0][0] + reg * diag_scale
  let d = h[1][1] + reg * diag_scale
  let det = a * d - off * off
  let fallback = () => {
    let avg = @cmp.maximum(1.0e-8, (h[0][0].abs() + h[1][1].abs()) / 2.0)
    [[1.0 / avg, 0.0], [0.0, 1.0 / avg]]
  }
  if det == 0.0 || det.is_nan() {
    return fallback()
  }
  let inv = [[d / det, -off / det], [-off / det, a / det]]
  let (vals, vecs) = eigh2(inv)
  let l = vals.map(v => @cmp.maximum(v, rel_eps))
  let out = zeros(2, 2)
  for i in 0..<2 {
    for j in 0..<2 {
      out[i][j] = vecs[i][0] * l[0] * vecs[j][0] +
        vecs[i][1] * l[1] * vecs[j][1]
    }
  }
  let s = 0.5 * (out[0][1] + out[1][0])
  out[0][1] = s
  out[1][0] = s
  if out[0][0].is_nan() || out[1][1].is_nan() || s.is_nan() {
    return fallback()
  }
  out
}

///|
/// misc.py's math_BFGS: scipy.optimize.minimize(method="BFGS",
/// tol=tolerance) of the two-variable function `f` (value and gradient)
/// from `x`, with the estimated initial inverse Hessian. Updates `x` and
/// returns whether scipy would report success.
fn math_bfgs(
  f : (Array[Double]) -> (Double, Array[Double]),
  x : Array[Double],
  tolerance : Double,
) -> Bool {
  let n = x.length()
  let gtol = tolerance
  let maxiter = 200 * n
  let c1 = 1.0e-4
  let c2 = 0.9
  let mut hk = estimate_initial_inv_hessian(f, x)
  let norm_inf = (v : Array[Double]) => {
    let mut m = 0.0
    for e in v {
      m = @cmp.maximum(m, e.abs())
    }
    m
  }
  let norm2 = (v : Array[Double]) => {
    let mut s = 0.0
    for e in v {
      s += e * e
    }
    s.sqrt()
  }
  let (f0, g0) = f(x)
  let mut old_fval = f0
  let mut gfk = g0
  let mut old_old_fval = old_fval + norm2(gfk) / 2.0
  let mut xk = x.copy()
  let mut k = 0
  let mut warnflag = 0
  let mut gnorm = norm_inf(gfk)
  while gnorm > gtol && k < maxiter {
    let pk = Array::makei(n, i => {
      let mut s = 0.0
      for j in 0..<n {
        s -= hk[i][j] * gfk[j]
      }
      s
    })
    // the line search along pk
    let xk0 = xk
    let mut last_alpha = @double.not_a_number
    let mut last_val = 0.0
    let mut last_grad : Array[Double] = []
    let eval = (alpha : Double) => {
      if alpha != last_alpha {
        let xa = Array::makei(n, i => xk0[i] + alpha * pk[i])
        let (v, g) = f(xa)
        last_alpha = alpha
        last_val = v
        last_grad = g
      }
      (last_val, last_grad)
    }
    let phi = (alpha : Double) => eval(alpha).0
    let derphi = (alpha : Double) => {
      let g = eval(alpha).1
      let mut s = 0.0
      for i in 0..<n {
        s += g[i] * pk[i]
      }
      s
    }
    let mut derphi0 = 0.0
    for i in 0..<n {
      derphi0 += gfk[i] * pk[i]
    }
    let alpha = match
      scalar_search_wolfe2(
        phi, derphi, old_fval, old_old_fval, derphi0, c1, c2, 1.0e100,
      ) {
      None => {
        warnflag = 2
        break
      }
      Some(a) => a
    }
    let (fnew, gnew) = eval(alpha)
    old_old_fval = old_fval
    old_fval = fnew
    let sk = pk.map(p => alpha * p)
    xk = Array::makei(n, i => xk0[i] + sk[i])
    let yk = Array::makei(n, i => gnew[i] - gfk[i])
    gfk = gnew
    k += 1
    gnorm = norm_inf(gfk)
    if gnorm <= gtol {
      break
    }
    if alpha * norm2(pk) <= 0.0 {
      break
    }
    if old_fval.is_nan() || old_fval.is_inf() {
      warnflag = 2
      break
    }
    let mut rhok_inv = 0.0
    for i in 0..<n {
      rhok_inv += yk[i] * sk[i]
    }
    let rhok = if rhok_inv == 0.0 { 1000.0 } else { 1.0 / rhok_inv }
    // Hk = (I - rho s y^T) Hk (I - rho y s^T) + rho s s^T
    let a1 = Array::makei(n, i => {
      Array::makei(n, j => {
        (if i == j { 1.0 } else { 0.0 }) - sk[i] * yk[j] * rhok
      })
    })
    let a2 = Array::makei(n, i => {
      Array::makei(n, j => {
        (if i == j { 1.0 } else { 0.0 }) - yk[i] * sk[j] * rhok
      })
    })
    let t = zeros(n, n)
    for i in 0..<n {
      for j in 0..<n {
        let mut s = 0.0
        for l in 0..<n {
          s += hk[i][l] * a2[l][j]
        }
        t[i][j] = s
      }
    }
    let nh = zeros(n, n)
    for i in 0..<n {
      for j in 0..<n {
        let mut s = 0.0
        for l in 0..<n {
          s += a1[i][l] * t[l][j]
        }
        nh[i][j] = s + rhok * sk[i] * sk[j]
      }
    }
    hk = nh
  }
  for i in 0..<n {
    x[i] = xk[i]
  }
  if warnflag == 2 {
    false
  } else if k >= maxiter {
    false
  } else if gnorm.is_nan() || old_fval.is_nan() {
    false
  } else {
    true
  }
}
