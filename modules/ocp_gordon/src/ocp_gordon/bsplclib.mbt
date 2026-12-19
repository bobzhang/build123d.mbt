// The parts of OCCT's BSplCLib that the Gordon pipeline uses, on flat
// arrays: knots and multiplicities, flat knot sequences, parameter
// location, basis functions, knot insertion and removal, degree elevation,
// unperiodization and reparametrization. Poles are "dimension"-sized
// groups of doubles in one array (3 for points, 4 for weighted points,
// 3 * row length for a surface treated as a curve of rows).
//
// Indices are 0-based; the algorithms follow BSplCLib.cxx (the comments
// name the routine each function ports).

///|
/// BSplCLib::FirstUKnotIndex.
fn first_u_knot_index(degree : Int32, mults : Array[Int32]) -> Int32 {
  let mut index = 0
  let mut sigma = mults[0]
  while sigma <= degree {
    index += 1
    sigma += mults[index]
  }
  index
}

///|
/// BSplCLib::LastUKnotIndex.
fn last_u_knot_index(degree : Int32, mults : Array[Int32]) -> Int32 {
  let mut index = mults.length() - 1
  let mut sigma = mults[index]
  while sigma <= degree {
    index -= 1
    sigma += mults[index]
  }
  index
}

///|
/// BSplCLib::NbPoles: the number of poles the knots call for, 0 if the
/// multiplicities are invalid.
fn nb_poles_for(degree : Int32, periodic : Bool, mults : Array[Int32]) -> Int32 {
  let l = mults.length() - 1
  let mf = mults[0]
  let ml = mults[l]
  if mf <= 0 || ml <= 0 {
    return 0
  }
  let mut sigma = 0
  if periodic {
    if mf > degree || ml > degree || mf != ml {
      return 0
    }
    sigma = mf
  } else {
    let deg1 = degree + 1
    if mf > deg1 || ml > deg1 {
      return 0
    }
    sigma = mf + ml - deg1
  }
  for i in 1..<l {
    if mults[i] <= 0 || mults[i] > degree {
      return 0
    }
    sigma += mults[i]
  }
  sigma
}

///|
/// BSplCLib::KnotSequence (non-periodic): every knot repeated by its
/// multiplicity.
fn knot_sequence(knots : Array[Double], mults : Array[Int32]) -> Array[Double] {
  let out = []
  for i in 0..<knots.length() {
    for _ in 0..<mults[i] {
      out.push(knots[i])
    }
  }
  out
}

///|
/// BSplCLib::Knots: the distinct knots and multiplicities of a flat
/// sequence (strict equality).
fn knots_of_sequence(seq : Array[Double]) -> (Array[Double], Array[Int32]) {
  let knots = [seq[0]]
  let mults = [1]
  for j in 1..<seq.length() {
    if seq[j] != knots[knots.length() - 1] {
      knots.push(seq[j])
      mults.push(1)
    } else {
      mults[mults.length() - 1] += 1
    }
  }
  (knots, mults)
}

///|
/// BSplCLib::Hunt: the largest index whose value is below `x` (-1 if
/// none, n if x is above the last value).
fn hunt(arr : Array[Double], x : Double) -> Int32 {
  let n = arr.length()
  if arr[0] > x {
    return -1
  }
  if arr[n - 1] < x {
    return n
  }
  let mut pos = 0
  if n <= 1 {
    return pos
  }
  let mut hi = n - 1
  while hi - pos != 1 {
    let mid = (hi + pos) / 2
    if arr[mid] < x {
      pos = mid
    } else {
      hi = mid
    }
  }
  pos
}

///|
/// BSplCLib::LocateParameter (non-periodic effective computation): the
/// index i in [first, last - 1] of the interval knots[i] <= u < knots[i+1],
/// skipping empty intervals.
fn locate_parameter(
  knots : Array[Double],
  u : Double,
  from_k1 : Int32,
  to_k2 : Int32,
) -> Int32 {
  let (first, last) = if from_k1 < to_k2 {
    (from_k1, to_k2)
  } else {
    (to_k2, from_k1)
  }
  let last1 = last - 1
  let upper = knots.length() - 1
  let mut index = hunt(knots, u)
  let eps = epsilon(@cmp.minimum(knots[upper].abs(), u.abs()))
  if index < upper {
    if index + 1 >= 0 && (u - knots[index + 1]).abs() <= eps {
      index += 1
    }
  }
  if index < first {
    index = first
  }
  if index > last1 {
    index = last1
  }
  if index != last1 {
    let mut k1 = knots[index]
    let mut k2 = knots[index + 1]
    while (k2 - k1).abs() <= eps {
      index += 1
      if index >= upper {
        break
      }
      k1 = k2
      k2 = knots[index + 1]
    }
  }
  index
}

///|
/// The span of `u` in a flat knot sequence of a curve of degree `degree`
/// (BSplCLib::LocateParameter with FromK1 = Degree + 1 and
/// ToK2 = Length - Degree, made 0-based).
fn find_span(flat : Array[Double], degree : Int32, u : Double) -> Int32 {
  locate_parameter(flat, u, degree, flat.length() - degree - 1)
}

///|
/// The values and derivatives up to `n` of the `degree + 1` B-spline basis
/// functions that are non-zero on `span` (BSplCLib::EvalBsplineBasis; The
/// NURBS Book A2.3). Row k holds the k-th derivatives.
fn basis_derivatives(
  span : Int32,
  u : Double,
  degree : Int32,
  n : Int32,
  flat : Array[Double],
) -> Array[Array[Double]] {
  let p = degree
  let ndu = zeros(p + 1, p + 1)
  let left = Array::make(p + 1, 0.0)
  let right = Array::make(p + 1, 0.0)
  ndu[0][0] = 1.0
  for j in 1..<=p {
    left[j] = u - flat[span + 1 - j]
    right[j] = flat[span + j] - u
    let mut saved = 0.0
    for r in 0..<j {
      ndu[j][r] = right[r + 1] + left[j - r]
      let temp = ndu[r][j - 1] / ndu[j][r]
      ndu[r][j] = saved + right[r + 1] * temp
      saved = left[j - r] * temp
    }
    ndu[j][j] = saved
  }
  let ders = zeros(n + 1, p + 1)
  for j in 0..<=p {
    ders[0][j] = ndu[j][p]
  }
  let a = zeros(2, p + 1)
  for r in 0..<=p {
    let mut s1 = 0
    let mut s2 = 1
    a[0][0] = 1.0
    for k in 1..<=n {
      if k > p {
        break
      }
      let mut d = 0.0
      let rk = r - k
      let pk = p - k
      if r >= k {
        a[s2][0] = a[s1][0] / ndu[pk + 1][rk]
        d = a[s2][0] * ndu[rk][pk]
      }
      let j1 = if rk >= -1 { 1 } else { -rk }
      let j2 = if r - 1 <= pk { k - 1 } else { p - r }
      for j in j1..<=j2 {
        a[s2][j] = (a[s1][j] - a[s1][j - 1]) / ndu[pk + 1][rk + j]
        d += a[s2][j] * ndu[rk + j][pk]
      }
      if r <= pk {
        a[s2][k] = -a[s1][k - 1] / ndu[pk + 1][r]
        d += a[s2][k] * ndu[r][pk]
      }
      ders[k][r] = d
      let t = s1
      s1 = s2
      s2 = t
    }
  }
  let mut f = p.to_double()
  for k in 1..<=n {
    if k > p {
      break
    }
    for j in 0..<=p {
      ders[k][j] = ders[k][j] * f
    }
    f = f * (p - k).to_double()
  }
  ders
}

///|
/// The derivatives up to `n` (row k = k-th derivative, `dim` values each)
/// of a non-rational curve given by flat knots and flat poles.
fn eval_flat(
  degree : Int32,
  flat : Array[Double],
  poles : Array[Double],
  dim : Int32,
  u : Double,
  n : Int32,
) -> Array[Array[Double]] {
  let span = find_span(flat, degree, u)
  let ders = basis_derivatives(span, u, degree, n, flat)
  let out = zeros(n + 1, dim)
  for k in 0..<=n {
    for j in 0..<=degree {
      let b = ders[k][j]
      if b != 0.0 {
        let base = (span - degree + j) * dim
        for c in 0..<dim {
          out[k][c] = out[k][c] + b * poles[base + c]
        }
      }
    }
  }
  out
}

///|
/// BSplCLib::PoleIndex.
fn pole_index(
  degree : Int32,
  index : Int32,
  mults : Array[Int32],
  periodic~ : Bool = false,
) -> Int32 {
  let mut pindex = 0
  for i in 0..<=index {
    pindex += mults[i]
  }
  if periodic {
    pindex - mults[0]
  } else {
    pindex - degree - 1
  }
}

///|
/// BSplCLib::BuildKnots (with multiplicities): the 2 * Degree knots around
/// the interval `index`, written to out[offset..].
fn build_knots(
  degree : Int32,
  index : Int32,
  knots : Array[Double],
  mults : Array[Int32],
  out : Array[Double],
  offset : Int32,
  periodic~ : Bool = false,
) -> Unit {
  let upper = mults.length() - 1
  let mut ilow = index
  let mut mlow = 0
  let mut iupp = index + 1
  let mut mupp = 0
  let mut loffset = 0.0
  let mut uoffset = 0.0
  let mut getlow = true
  let mut getupp = true
  let dknot = if periodic { knots[upper] - knots[0] } else { 0.0 }
  if periodic && iupp > upper {
    iupp = 1
    uoffset = dknot
  }
  for i in 0..<degree {
    if getlow {
      mlow += 1
      if mlow > mults[ilow] {
        mlow = 1
        ilow -= 1
        getlow = ilow >= 0
        if periodic && !getlow {
          ilow = upper - 1
          loffset = dknot
          getlow = true
        }
      }
      if getlow {
        out[offset + degree - 1 - i] = knots[ilow] - loffset
      }
    }
    if getupp {
      mupp += 1
      if iupp > upper || mupp > mults[iupp] {
        mupp = 1
        iupp += 1
        getupp = iupp <= upper
        if periodic && !getupp {
          iupp = 1
          uoffset = dknot
          getupp = true
        }
      }
      if getupp {
        out[offset + degree + i] = knots[iupp] + uoffset
      }
    }
  }
}

///|
/// BSplCLib::BoorIndex.
fn boor_index(index : Int32, length : Int32, depth : Int32) -> Int32 {
  if index <= depth {
    index
  } else if index <= length {
    2 * index - depth
  } else {
    length + index - depth
  }
}

///|
/// BSplCLib::AntiBoorScheme: removes `depth` knots `u` from the local
/// poles, failing if a removed pole is further than `tolerance` away.
fn anti_boor_scheme(
  u : Double,
  degree : Int32,
  knots : Array[Double],
  dim : Int32,
  poles : Array[Double],
  depth : Int32,
  length : Int32,
  tolerance : Double,
) -> Bool {
  let mut fp = depth - 1
  if length == 1 {
    let x = (knots[degree] - u) / (knots[degree] - knots[0])
    let y = 1.0 - x
    for k in 0..<dim {
      let z = x * poles[fp * dim + k] + y * poles[(fp + 2) * dim + k]
      if (z - poles[(fp + 1) * dim + k]).abs() > tolerance {
        return false
      }
    }
    return true
  }
  for step_rev in 0..<depth {
    let step = depth - 1 - step_rev
    fp -= 1
    let mut pole = fp
    for i in step..<(length - 1) {
      pole += 2
      let x = (knots[i + degree - step] - u) /
        (knots[i + degree - step] - knots[i])
      let y = 1.0 - x
      for k in 0..<dim {
        poles[(pole + 1) * dim + k] = (
            poles[pole * dim + k] - x * poles[(pole - 1) * dim + k]
          ) /
          y
      }
    }
    pole += 4
    let half_length = (length - 1 + step) / 2
    let mut i = length - 1
    while i > half_length {
      pole -= 2
      let x = (knots[i + degree - step] - u) /
        (knots[i + degree - step] - knots[i])
      let y = 1.0 - x
      for k in 0..<dim {
        let z = (poles[pole * dim + k] - y * poles[(pole + 1) * dim + k]) / x
        if (z - poles[(pole - 1) * dim + k]).abs() > tolerance {
          return false
        }
        poles[(pole - 1) * dim + k] = (poles[(pole - 1) * dim + k] + z) / 2.0
      }
      i -= 1
    }
  }
  true
}

///|
/// BSplCLib::RemoveKnot: lowers the multiplicity of knot `index` to
/// `mult`, or returns None if the curve would move by more than
/// `tolerance`. On a periodic curve the first and last knots are the same
/// (the seam) and the poles wrap around.
fn remove_knot_flat(
  index : Int32,
  mult : Int32,
  degree : Int32,
  dim : Int32,
  poles : Array[Double],
  knots : Array[Double],
  mults : Array[Int32],
  tolerance : Double,
  periodic~ : Bool = false,
) -> (Array[Double], Array[Double], Array[Int32])? {
  let (first, last) = if periodic {
    (0, knots.length() - 1)
  } else {
    (
      first_u_knot_index(degree, mults) + 1,
      last_u_knot_index(degree, mults) - 1,
    )
  }
  if index < first || index > last {
    return None
  }
  let index = if periodic && index == first { last } else { index }
  let depth = mults[index] - mult
  let length = degree - mult
  let lknots = Array::make(4 * degree, 0.0)
  build_knots(degree, index - 1, knots, mults, lknots, 0, periodic~)
  let pindex = pole_index(degree, index - 1, mults, periodic~) + mult
  build_knots(degree, index, knots, mults, lknots, 2 * degree, periodic~)
  for i in 0..<(degree - mult) {
    lknots[i] = lknots[i + mult]
  }
  for i in (degree - mult)..<(2 * degree) {
    lknots[i] = lknots[2 * degree + i]
  }
  let lpoles = Array::make((2 * degree + 1) * dim, 0.0)
  let npoles_old = poles.length() / dim
  let mut p = pindex % npoles_old
  for i in 0..<=(length + depth) {
    let j = dim * boor_index(i, length, depth)
    for k in 0..<dim {
      lpoles[j + k] = poles[p * dim + k]
    }
    p += 1
    if p >= npoles_old {
      p = 0
    }
  }
  if !anti_boor_scheme(
      knots[index],
      degree,
      lknots,
      dim,
      lpoles,
      depth,
      length,
      tolerance,
    ) {
    return None
  }
  // the poles, written cyclically as BSplCLib's Copy and GetPole do
  let n_old = poles.length()
  let n_new = n_old - depth * dim
  let new_poles = Array::make(n_new, 0.0)
  let mut op = 0
  let mut np = 0
  let copy = (count : Int32) => {
    op = op % n_old
    np = np % n_new
    for _ in 0..<count {
      new_poles[np] = poles[op]
      op = (op + 1) % n_old
      np = (np + 1) % n_new
    }
  }
  // unmodified poles before
  copy((pindex + 1) * dim)
  // modified
  for i in 1..<=length {
    let b = boor_index(i, length, 0) * dim
    for k in 0..<dim {
      new_poles[np] = lpoles[b + k]
      np += 1
    }
    if np >= n_new {
      np = 0
    }
  }
  // unmodified poles after
  op += (length + depth) * dim
  if op != 0 {
    copy(n_old - op)
  }
  if mult > 0 {
    let nm = mults.copy()
    nm[index] = mult
    if periodic {
      if index == first {
        nm[last] = mult
      }
      if index == last {
        nm[first] = mult
      }
    }
    Some((new_poles, knots.copy(), nm))
  } else if !periodic || (index != first && index != last) {
    let nk = []
    let nm = []
    for i in 0..<knots.length() {
      if i != index {
        nk.push(knots[i])
        nm.push(mults[i])
      }
    }
    Some((new_poles, nk, nm))
  } else {
    // a periodic curve whose seam knot is removed
    let nk = []
    let nm = []
    for i in first..<(last - 1) {
      nk.push(knots[i + 1])
      nm.push(mults[i + 1])
    }
    nk.push(nk[first] + knots[last] - knots[first])
    nm.push(nm[first])
    Some((new_poles, nk, nm))
  }
}

///|
/// Inserts `u` `r` times (Boehm; The NURBS Book A5.1) into the curve with
/// flat knots `flat`; `k` is the last flat index with flat[k] <= u and `s`
/// the multiplicity u already has.
fn insert_knot_boehm(
  degree : Int32,
  dim : Int32,
  flat : Array[Double],
  poles : Array[Double],
  u : Double,
  k : Int32,
  s : Int32,
  r : Int32,
) -> Array[Double] {
  let p = degree
  let np = poles.length() / dim - 1
  let q = Array::make((np + 1 + r) * dim, 0.0)
  for i in 0..<=(k - p) {
    for c in 0..<dim {
      q[i * dim + c] = poles[i * dim + c]
    }
  }
  for i in (k - s)..<=np {
    for c in 0..<dim {
      q[(i + r) * dim + c] = poles[i * dim + c]
    }
  }
  let rw = Array::make((p - s + 1) * dim, 0.0)
  for i in 0..<=(p - s) {
    for c in 0..<dim {
      rw[i * dim + c] = poles[(k - p + i) * dim + c]
    }
  }
  let mut l = 0
  for j in 1..<=r {
    l = k - p + j
    for i in 0..<=(p - j - s) {
      let alpha = (u - flat[l + i]) / (flat[i + k + 1] - flat[l + i])
      for c in 0..<dim {
        rw[i * dim + c] = alpha * rw[(i + 1) * dim + c] +
          (1.0 - alpha) * rw[i * dim + c]
      }
    }
    for c in 0..<dim {
      q[l * dim + c] = rw[c]
      q[(k + r - j - s) * dim + c] = rw[(p - j - s) * dim + c]
    }
  }
  for i in (l + 1)..<(k - s) {
    for c in 0..<dim {
      q[i * dim + c] = rw[(i - l) * dim + c]
    }
  }
  q
}

///|
/// BSplCLib::PrepareInsertKnots and InsertKnots (non-periodic): inserts
/// `add_knots` with multiplicities `add_mults` (None: each once). With
/// `add`, multiplicities are added to existing ones (capped at the degree);
/// otherwise an existing knot is raised to the requested multiplicity.
/// Returns None where OCCT's PrepareInsertKnots fails (knots out of range
/// or not sorted).
fn insert_knots_flat(
  degree : Int32,
  dim : Int32,
  poles : Array[Double],
  knots : Array[Double],
  mults : Array[Int32],
  add_knots : Array[Double],
  add_mults : Array[Int32]?,
  tolerance : Double,
  add : Bool,
) -> (Array[Double], Array[Double], Array[Int32])? {
  if add_knots.length() == 0 {
    return Some((poles.copy(), knots.copy(), mults.copy()))
  }
  // (OCCT reads Mults(i) for every knot: out of range if it is shorter)
  if add_mults is Some(m) && m.length() < add_knots.length() {
    return None
  }
  let first = first_u_knot_index(degree, mults)
  let last = last_u_knot_index(degree, mults)
  if knots[first] - add_knots[0] > tolerance {
    return None
  }
  if add_knots[add_knots.length() - 1] - knots[last] > tolerance {
    return None
  }
  for i in 1..<add_knots.length() {
    if add_knots[i] < add_knots[i - 1] {
      return None
    }
  }
  let mut cur_poles = poles.copy()
  let cur_knots = knots.copy()
  let cur_mults = mults.copy()
  for kn in 0..<add_knots.length() {
    let u = add_knots[kn]
    let eps = @cmp.maximum(tolerance, epsilon(u))
    // the last knot not beyond u + eps
    let mut k = -1
    while k + 1 < cur_knots.length() && cur_knots[k + 1] - u <= eps {
      k += 1
    }
    let sameknot = k >= 0 && (u - cur_knots[k]).abs() <= eps
    let u = if sameknot { cur_knots[k] } else { u }
    let mut depth = match add_mults {
      None => 1
      Some(m) => @cmp.minimum(degree, m[kn])
    }
    if sameknot {
      if add {
        if cur_mults[k] + depth > degree {
          depth = degree - cur_mults[k]
        }
      } else {
        depth = @cmp.maximum(0, depth - cur_mults[k])
      }
    }
    if depth <= 0 {
      continue
    }
    let flat = knot_sequence(cur_knots, cur_mults)
    // flat index of the last knot <= u
    let mut fk = -1
    for i in 0..<=k {
      fk += cur_mults[i]
    }
    let s = if sameknot { cur_mults[k] } else { 0 }
    cur_poles = insert_knot_boehm(degree, dim, flat, cur_poles, u, fk, s, depth)
    if sameknot {
      cur_mults[k] += depth
    } else {
      cur_knots.insert(k + 1, u)
      cur_mults.insert(k + 1, depth)
    }
  }
  Some((cur_poles, cur_knots, cur_mults))
}

///|
/// BSplCLib::IncreaseDegreeCountKnots (non-periodic).
fn increase_degree_count_knots(
  degree : Int32,
  new_degree : Int32,
  mults : Array[Int32],
) -> Int32 {
  let f = first_u_knot_index(degree, mults)
  let l = last_u_knot_index(degree, mults)
  let step = new_degree - degree
  let mut removed = 0
  let mut i = 0
  let mut m = degree + (f - i + 1) * step + 1
  while m > new_degree + 1 {
    removed += 1
    m -= mults[i] + step
    i += 1
  }
  if m < new_degree + 1 {
    removed -= 1
  }
  i = mults.length() - 1
  m = degree + (i - l + 1) * step + 1
  while m > new_degree + 1 {
    removed += 1
    m -= mults[i] + step
    i -= 1
  }
  if m < new_degree + 1 {
    removed -= 1
  }
  mults.length() - removed
}

///|
/// BSplCLib::IncreaseDegree: degree elevation by averaging (H. Prautzsch,
/// "Degree elevation of B-spline curves", CAGD 1984). A periodic curve stays
/// periodic (same knots, raised multiplicities).
fn increase_degree_flat(
  degree : Int32,
  new_degree : Int32,
  dim : Int32,
  poles : Array[Double],
  knots : Array[Double],
  mults : Array[Int32],
  periodic~ : Bool = false,
) -> (Array[Double], Array[Double], Array[Int32]) {
  let nk = knots.length()
  let f = first_u_knot_index(degree, mults)
  let l = last_u_knot_index(degree, mults)
  let mut pf0 = 0
  let mut pl0 = 0
  let wknots = []
  let wmults = []
  if periodic {
    // the knots around the period are repeated to make it non-periodic
    pf0 = -degree - 1
    for i in 0..<=f {
      pf0 += mults[i]
    }
    pl0 = -degree - 1
    for i in l..<nk {
      pl0 += mults[i]
    }
    let period = knots[nk - 1] - knots[0]
    for k in l..<(nk - 1) {
      wknots.push(knots[k] - period)
      wmults.push(mults[k])
    }
    for k in 0..<nk {
      wknots.push(knots[k])
      wmults.push(mults[k])
    }
    for k in 1..<=f {
      wknots.push(knots[k] + period)
      wmults.push(mults[k])
    }
  } else {
    for k in 0..<nk {
      wknots.push(knots[k])
      wmults.push(mults[k])
    }
  }
  let nbwknots = wknots.length()
  // first and last multiplicities become Degree + 1, padded with null poles
  pf0 += degree + 1 - wmults[0]
  wmults[0] = degree + 1
  pl0 += degree + 1 - wmults[nbwknots - 1]
  wmults[nbwknots - 1] = degree + 1
  let mut nbwpoles = 0
  for i in 0..<nbwknots {
    nbwpoles += wmults[i]
  }
  nbwpoles -= degree + 1
  let total = nbwpoles + (nbwknots - 1) * (new_degree - degree)
  let wpoles = Array::make(total * dim, 0.0)
  let mut kk = 0
  let npoles_in = poles.length()
  for i in (pf0 * dim)..<((nbwpoles - pl0) * dim) {
    wpoles[i] = poles[kk]
    kk += 1
    if kk >= npoles_in {
      kk = 0
    }
  }
  let mut nbwp = nbwpoles
  for cur_deg in degree..<new_degree {
    let nbp = nbwp
    nbwp = nbp + nbwknots - 1
    let nwpoles = Array::make(nbwp * dim, 0.0)
    for step in 0..<=cur_deg {
      if step != 0 {
        for i in 0..<nbwknots {
          wmults[i] -= 1
        }
      }
      // the current poles, those congruent to step duplicated
      let tempc1 = []
      for i in 0..<nbp {
        for c in 0..<dim {
          tempc1.push(wpoles[i * dim + c])
        }
        if i % (cur_deg + 1) == step {
          for c in 0..<dim {
            tempc1.push(wpoles[i * dim + c])
          }
        }
      }
      // multiplicities are raised where the running sum is congruent to step
      let mut stepmult = step + 1
      let iknots = []
      let mut smult = 0
      for k in 0..<nbwknots {
        smult += wmults[k]
        if smult >= stepmult {
          stepmult += cur_deg + 1
          wmults[k] += 1
        } else {
          iknots.push(wknots[k])
        }
      }
      if iknots.length() > 0 {
        let (ncurve, _, nmults) = insert_knots_flat(
          cur_deg + 1,
          dim,
          tempc1,
          wknots,
          wmults,
          iknots,
          None,
          0.0,
          true,
        ).unwrap()
        for i in 0..<nmults.length() {
          wmults[i] = nmults[i]
        }
        for i in 0..<(nbwp * dim) {
          nwpoles[i] += ncurve[i]
        }
      } else {
        for i in 0..<(nbwp * dim) {
          nwpoles[i] += tempc1[i]
        }
      }
    }
    for i in 0..<(nbwp * dim) {
      wpoles[i] = nwpoles[i] / (cur_deg + 1).to_double()
    }
  }
  // drop the knots before the curve's first knot
  let firstknot = if periodic { nk - l - 1 } else { f }
  let mut m = 0
  for k in 0..<=firstknot {
    m += wmults[k]
  }
  let mut k = 0
  let mut pf = 0
  while m > new_degree + 1 {
    k += 1
    m -= wmults[k]
    pf += wmults[k]
  }
  if m < new_degree + 1 {
    k -= 1
    wmults[k] += m - new_degree - 1
    pf += m - new_degree - 1
  }
  // on a periodic curve the knots start with firstknot
  if periodic {
    k = firstknot
  }
  let nbknots = if periodic {
    nk
  } else {
    increase_degree_count_knots(degree, new_degree, mults)
  }
  let new_knots = []
  let new_mults = []
  for i in 0..<nbknots {
    new_knots.push(wknots[k + i])
    new_mults.push(wmults[k + i])
  }
  // Geom_BSplineCurve::IncreaseDegree's pole count
  let nbnew = poles.length() / dim +
    (new_degree - degree) * (if periodic { nk - 1 } else { l - f })
  let new_poles = []
  for i in 0..<(nbnew * dim) {
    new_poles.push(wpoles[pf * dim + i])
  }
  (new_poles, new_knots, new_mults)
}

///|
/// BSplCLib::PrepareUnperiodize and Unperiodize: the non-periodic form of a
/// periodic curve (same parameters).
fn unperiodize_flat(
  degree : Int32,
  dim : Int32,
  mults : Array[Int32],
  knots : Array[Double],
  poles : Array[Double],
) -> (Array[Int32], Array[Double], Array[Double]) {
  let nk = knots.length()
  // sizes (PrepareUnperiodize)
  let mut nb_knots = nk
  let mut nb_poles = -degree - 1
  for i in 0..<nk {
    nb_poles += mults[i]
  }
  // (k wraps around the period when there are fewer spans than the degree)
  let mut sigma = mults[0]
  let mut k = nk - 2
  while sigma < degree + 1 {
    sigma += mults[k]
    nb_poles += mults[k]
    k -= 1
    if k < 0 {
      k = nk - 2
    }
    nb_knots += 1
  }
  if sigma > degree + 1 {
    nb_poles -= sigma - degree - 1
  }
  sigma = mults[nk - 1]
  k = 1
  while sigma < degree + 1 {
    sigma += mults[k]
    nb_poles += mults[k]
    k += 1
    if k >= nk {
      k = 1
    }
    nb_knots += 1
  }
  if sigma > degree + 1 {
    nb_poles -= sigma - degree - 1
  }
  // Unperiodize (1-based arrays as in OCCT)
  let new_knots = Array::make(nb_knots + 1, 0.0)
  let new_mults = Array::make(nb_knots + 1, 0)
  sigma = mults[0]
  k = nk - 2
  let mut index = 0
  while sigma < degree + 1 {
    sigma += mults[k]
    k -= 1
    if k < 0 {
      k = nk - 2
    }
    index += 1
  }
  let period = knots[nk - 1] - knots[0]
  for kk in 1..<=nk {
    new_knots[kk + index] = knots[kk - 1]
    new_mults[kk + index] = mults[kk - 1]
  }
  for kk = index; kk >= 1; kk = kk - 1 {
    new_knots[kk] = new_knots[kk + nk - 1] - period
    new_mults[kk] = new_mults[kk + nk - 1]
  }
  new_mults[1] -= sigma - degree - 1
  sigma = new_mults[index + nk]
  for kk in (nk + index + 1)..<=nb_knots {
    new_knots[kk] = new_knots[kk - nk + 1] + period
    new_mults[kk] = new_mults[kk - nk + 1]
    sigma += new_mults[kk - nk + 1]
  }
  new_mults[nb_knots] -= sigma - degree - 1
  let npoles_in = poles.length() / dim
  let new_poles = []
  for kk in 0..<nb_poles {
    let src = kk % npoles_in
    for c in 0..<dim {
      new_poles.push(poles[src * dim + c])
    }
  }
  (new_mults[1:].to_owned(), new_knots[1:].to_owned(), new_poles)
}

///|
/// BSplCLib::KnotForm: whether the knots are evenly spaced.
fn knots_uniform(knots : Array[Double], from_k1 : Int32, to_k2 : Int32) -> Bool {
  if from_k1 + 1 > knots.length() - 1 {
    return true
  }
  let mut ui = knots[from_k1].abs()
  let mut uj = knots[from_k1 + 1].abs()
  let mut du0 = (uj - ui).abs()
  let mut eps0 = epsilon(ui) + epsilon(uj) + epsilon(du0)
  let mut i = from_k1 + 1
  while i < to_k2 {
    ui = knots[i].abs()
    i += 1
    uj = knots[i].abs()
    let du1 = (uj - ui).abs()
    if (du1 - du0).abs() > eps0 {
      return false
    }
    du0 = du1
    eps0 = epsilon(ui) + epsilon(uj) + epsilon(du0)
  }
  true
}

///|
/// BSplCLib::Reparametrize: maps the knots linearly onto [u1, u2].
fn reparametrize_knots(u1 : Double, u2 : Double, knots : Array[Double]) -> Unit {
  let lower = 0
  let upper = knots.length() - 1
  let ufirst = @cmp.minimum(u1, u2)
  let ulast = @cmp.maximum(u1, u2)
  let new_length = ulast - ufirst
  if knots_uniform(knots, lower, upper) {
    let du = new_length / (upper - lower).to_double()
    knots[lower] = ufirst
    for i in (lower + 1)..<=upper {
      knots[i] = knots[i - 1] + du
    }
  } else {
    let mut k1 = knots[lower]
    let length = knots[upper] - knots[lower]
    knots[lower] = ufirst
    for i in (lower + 1)..<=upper {
      let k2 = knots[i]
      let ratio = (k2 - k1) / length
      knots[i] = knots[i - 1] + new_length * ratio
      let eps = epsilon(knots[i - 1].abs())
      if knots[i] - knots[i - 1] <= eps {
        knots[i] = next_after(knots[i - 1] + eps, @double.max_value)
      }
      k1 = k2
    }
  }
}

///|
/// BSplCLib::Reverse for knots: the reversed knot sequence on the same
/// range.
fn reverse_knots(knots : Array[Double]) -> Unit {
  let mut first = 0
  let mut last = knots.length() - 1
  let mut kfirst = knots[first]
  let mut klast = knots[last]
  let mut tfirst = kfirst
  let mut tlast = klast
  first += 1
  last -= 1
  while first <= last {
    tfirst += klast - knots[last]
    tlast -= knots[first] - kfirst
    kfirst = knots[first]
    klast = knots[last]
    knots[first] = tfirst
    knots[last] = tlast
    first += 1
    last -= 1
  }
}

///|
/// BSplCLib::KnotAnalysis's maximum interior multiplicity (0 if there is
/// no interior knot).
fn max_interior_mult(
  degree : Int32,
  periodic : Bool,
  mults : Array[Int32],
) -> Int32 {
  let first = if periodic { 0 } else { first_u_knot_index(degree, mults) }
  let last = if periodic {
    mults.length() - 1
  } else {
    last_u_knot_index(degree, mults)
  }
  let mut max = 0
  if last - first != 1 {
    for i in (first + 1)..<last {
      max = @cmp.maximum(max, mults[i])
    }
  }
  max
}
