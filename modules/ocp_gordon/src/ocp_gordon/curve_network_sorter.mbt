// ocp_gordon/internal/curve_network_sorter.py: orders profiles and guides
// by their intersection parameters and reverses curves running the wrong
// way. Zero-length curves (points) are skipped where the order is decided.

///|
/// Whether all poles of the curve are within `tol` of the first.
pub fn is_zero_length_curve(
  curve : BSplineCurve,
  tol~ : Double = 1.0e-9,
) -> Bool {
  let first = curve.pole(1)
  for i in 2..<=curve.nb_poles() {
    if first.distance(curve.pole(i)) > tol {
      return false
    }
  }
  true
}

///|
/// The index of the first curve that is not a point (-1 if none).
pub fn find_first_non_zero_length_index(curves : Array[BSplineCurve]) -> Int32 {
  for i, c in curves {
    if !is_zero_length_curve(c) {
      return i
    }
  }
  -1
}

///|
/// Sorts a curve network (CurveNetworkSorter). The matrices are indexed
/// [profile][guide]; the curves and matrices are updated in place.
struct CurveNetworkSorter {
  profiles : Array[BSplineCurve]
  guides : Array[BSplineCurve]
  parms_inters_profiles : Array[Array[Double]]
  parms_inters_guides : Array[Array[Double]]
  prof_idx : Array[String]
  guid_idx : Array[String]
  mut has_performed : Bool
}

///|
pub fn CurveNetworkSorter::new(
  profiles : Array[BSplineCurve],
  guides : Array[BSplineCurve],
  parms_inters_profiles : Array[Array[Double]],
  parms_inters_guides : Array[Array[Double]],
) -> CurveNetworkSorter raise GordonError {
  let n_profiles = profiles.length()
  let n_guides = guides.length()
  if n_profiles != parms_inters_profiles.length() {
    raise error("Invalid row size of parms_inters_profiles matrix.")
  }
  if n_profiles != parms_inters_guides.length() {
    raise error("Invalid row size of parms_inters_guides matrix.")
  }
  if parms_inters_profiles.iter().any(r => r.length() != n_guides) {
    raise error("Invalid col size of parms_inters_profiles matrix.")
  }
  if parms_inters_guides.iter().any(r => r.length() != n_guides) {
    raise error("Invalid col size of parms_inters_guides matrix.")
  }
  {
    profiles,
    guides,
    parms_inters_profiles,
    parms_inters_guides,
    prof_idx: Array::makei(n_profiles, i => i.to_string()),
    guid_idx: Array::makei(n_guides, i => i.to_string()),
    has_performed: false,
  }
}

///|
pub fn CurveNetworkSorter::profiles(
  self : CurveNetworkSorter,
) -> Array[BSplineCurve] {
  self.profiles
}

///|
pub fn CurveNetworkSorter::guides(
  self : CurveNetworkSorter,
) -> Array[BSplineCurve] {
  self.guides
}

///|
pub fn CurveNetworkSorter::parms_inters_profiles(
  self : CurveNetworkSorter,
) -> Array[Array[Double]] {
  self.parms_inters_profiles
}

///|
pub fn CurveNetworkSorter::parms_inters_guides(
  self : CurveNetworkSorter,
) -> Array[Array[Double]] {
  self.parms_inters_guides
}

///|
pub fn CurveNetworkSorter::n_profiles(self : CurveNetworkSorter) -> Int32 {
  self.profiles.length()
}

///|
pub fn CurveNetworkSorter::n_guides(self : CurveNetworkSorter) -> Int32 {
  self.guides.length()
}

///|
/// The original index of each profile, "-" marking a reversed one.
pub fn CurveNetworkSorter::profile_indices(
  self : CurveNetworkSorter,
) -> Array[String] {
  self.prof_idx
}

///|
/// The original index of each guide, "-" marking a reversed one.
pub fn CurveNetworkSorter::guide_indices(
  self : CurveNetworkSorter,
) -> Array[String] {
  self.guid_idx
}

///|
/// The column of the largest value of row `irow`, skipping point guides
/// (-1 if all are points).
pub fn CurveNetworkSorter::max_row_index(
  self : CurveNetworkSorter,
  m : Array[Array[Double]],
  irow : Int32,
) -> Int32 {
  let mut best = -1
  for j in 0..<m[irow].length() {
    if is_zero_length_curve(self.guides[j]) {
      continue
    }
    if best == -1 || m[irow][j] > m[irow][best] {
      best = j
    }
  }
  best
}

///|
pub fn CurveNetworkSorter::max_col_index(
  self : CurveNetworkSorter,
  m : Array[Array[Double]],
  jcol : Int32,
) -> Int32 {
  let mut best = -1
  for i in 0..<m.length() {
    if is_zero_length_curve(self.profiles[i]) {
      continue
    }
    if best == -1 || m[i][jcol] > m[best][jcol] {
      best = i
    }
  }
  best
}

///|
pub fn CurveNetworkSorter::min_row_index(
  self : CurveNetworkSorter,
  m : Array[Array[Double]],
  irow : Int32,
) -> Int32 {
  let mut best = -1
  for j in 0..<m[irow].length() {
    if is_zero_length_curve(self.guides[j]) {
      continue
    }
    if best == -1 || m[irow][j] < m[irow][best] {
      best = j
    }
  }
  best
}

///|
pub fn CurveNetworkSorter::min_col_index(
  self : CurveNetworkSorter,
  m : Array[Array[Double]],
  jcol : Int32,
) -> Int32 {
  let mut best = -1
  for i in 0..<m.length() {
    if is_zero_length_curve(self.profiles[i]) {
      continue
    }
    if best == -1 || m[i][jcol] < m[best][jcol] {
      best = i
    }
  }
  best
}

///|
/// Sorts and orients the network.
pub fn CurveNetworkSorter::perform(
  self : CurveNetworkSorter,
) -> Unit raise GordonError {
  if self.has_performed {
    return
  }
  let (prof_start, guide_start, guide_must_be_reversed) = self.get_start_curve_indices()
  self.swap_profiles(0, prof_start)
  self.swap_guides(0, guide_start)
  if guide_must_be_reversed {
    self.reverse_guide(0)
  }
  let n_guides = self.n_guides()
  let n_profiles = self.n_profiles()
  // bubble sort of the guides along the first profile
  let mut n = n_guides
  while n > 1 {
    for j in 0..<(n - 1) {
      if self.parms_inters_profiles[0][j] > self.parms_inters_profiles[0][j + 1] {
        self.swap_guides(j, j + 1)
      }
    }
    n -= 1
  }
  let first_guide = find_first_non_zero_length_index(self.guides)
  if first_guide == -1 {
    raise error("No non-zero-length guide found to sort profiles.")
  }
  n = n_profiles
  while n > 1 {
    for i in 0..<(n - 1) {
      if self.parms_inters_guides[i][first_guide] >
        self.parms_inters_guides[i + 1][first_guide] {
        self.swap_profiles(i, i + 1)
      }
    }
    n -= 1
  }
  for i in 1..<n_profiles {
    if self.parms_inters_profiles[i][0] >
      self.parms_inters_profiles[i][n_guides - 1] {
      self.reverse_profile(i)
    }
  }
  for j in 1..<n_guides {
    if self.parms_inters_guides[0][j] >
      self.parms_inters_guides[n_profiles - 1][j] {
      self.reverse_guide(j)
    }
  }
  self.has_performed = true
}

///|
pub fn CurveNetworkSorter::swap_profiles(
  self : CurveNetworkSorter,
  idx1 : Int32,
  idx2 : Int32,
) -> Unit {
  if idx1 == idx2 {
    return
  }
  self.profiles.swap(idx1, idx2)
  self.prof_idx.swap(idx1, idx2)
  self.parms_inters_guides.swap(idx1, idx2)
  self.parms_inters_profiles.swap(idx1, idx2)
}

///|
pub fn CurveNetworkSorter::swap_guides(
  self : CurveNetworkSorter,
  idx1 : Int32,
  idx2 : Int32,
) -> Unit {
  if idx1 == idx2 {
    return
  }
  self.guides.swap(idx1, idx2)
  self.guid_idx.swap(idx1, idx2)
  for row in self.parms_inters_guides {
    row.swap(idx1, idx2)
  }
  for row in self.parms_inters_profiles {
    row.swap(idx1, idx2)
  }
}

///|
/// The profile and guide the network starts with, and whether the guide
/// must be reversed.
pub fn CurveNetworkSorter::get_start_curve_indices(
  self : CurveNetworkSorter,
) -> (Int32, Int32, Bool) raise GordonError {
  for irow in 0..<self.n_profiles() {
    if is_zero_length_curve(self.profiles[irow]) {
      continue
    }
    let jmin = self.min_row_index(self.parms_inters_profiles, irow)
    if jmin == -1 {
      continue
    }
    let imin = self.min_col_index(self.parms_inters_guides, jmin)
    if imin == -1 {
      continue
    }
    if imin == irow {
      return (imin, jmin, false)
    }
  }
  // a loop: the start of a profile hits the end of a guide
  for irow in 0..<self.n_profiles() {
    if is_zero_length_curve(self.profiles[irow]) {
      continue
    }
    let jmin = self.min_row_index(self.parms_inters_profiles, irow)
    if jmin == -1 {
      continue
    }
    let imax = self.max_col_index(self.parms_inters_guides, jmin)
    if imax == -1 {
      continue
    }
    if imax == irow {
      return (imax, jmin, true)
    }
  }
  raise error("Cannot find starting curves of curve network.")
}

///|
pub fn CurveNetworkSorter::reverse_profile(
  self : CurveNetworkSorter,
  profile_idx : Int32,
) -> Unit {
  let profile = self.profiles[profile_idx]
  let last = profile.last_parameter()
  let first = profile.first_parameter()
  let row = self.parms_inters_profiles[profile_idx]
  for j in 0..<self.n_guides() {
    row[j] = -row[j] + first + last
  }
  profile.reverse()
  self.prof_idx[profile_idx] = "-" + self.prof_idx[profile_idx]
}

///|
pub fn CurveNetworkSorter::reverse_guide(
  self : CurveNetworkSorter,
  guide_idx : Int32,
) -> Unit {
  let guide = self.guides[guide_idx]
  let last = guide.last_parameter()
  let first = guide.first_parameter()
  for i in 0..<self.n_profiles() {
    let row = self.parms_inters_guides[i]
    row[guide_idx] = -row[guide_idx] + first + last
  }
  guide.reverse()
  self.guid_idx[guide_idx] = "-" + self.guid_idx[guide_idx]
}
