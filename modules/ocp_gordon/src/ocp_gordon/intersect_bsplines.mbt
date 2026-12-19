// ocp_gordon/internal/intersect_bsplines.py: intersections of two
// B-spline curves by bounding-box subdivision, end point checks and a 2D
// minimisation of the distance.

///|
/// An intersection: the parameters on both curves and the point midway.
pub struct IntersectionResult {
  parm_on_curve1 : Double
  parm_on_curve2 : Double
  point : Pnt
}

///|
pub fn IntersectionResult::parm_on_curve1(self : IntersectionResult) -> Double {
  self.parm_on_curve1
}

///|
pub fn IntersectionResult::parm_on_curve2(self : IntersectionResult) -> Double {
  self.parm_on_curve2
}

///|
pub fn IntersectionResult::point(self : IntersectionResult) -> Pnt {
  self.point
}

///|
fn min_coords(a : Pnt, b : Pnt) -> Pnt {
  Pnt::new(
    @cmp.minimum(a.x, b.x),
    @cmp.minimum(a.y, b.y),
    @cmp.minimum(a.z, b.z),
  )
}

///|
fn max_coords(a : Pnt, b : Pnt) -> Pnt {
  Pnt::new(
    @cmp.maximum(a.x, b.x),
    @cmp.maximum(a.y, b.y),
    @cmp.maximum(a.z, b.z),
  )
}

///|
/// The bounding box of a curve's poles over a parameter range.
priv struct BoundingBox {
  range_min : Double
  range_max : Double
  low : Pnt
  high : Pnt
}

///|
fn BoundingBox::of_curve(curve : BSplineCurve) -> BoundingBox {
  let mut low = curve.pole(1)
  let mut high = low
  for i in 2..<=curve.nb_poles() {
    low = min_coords(low, curve.pole(i))
    high = max_coords(high, curve.pole(i))
  }
  {
    range_min: curve.first_parameter(),
    range_max: curve.last_parameter(),
    low,
    high,
  }
}

///|
fn BoundingBox::intersects(
  self : BoundingBox,
  other : BoundingBox,
  eps : Double,
) -> Bool {
  let lo = max_coords(self.low, other.low)
  let hi = min_coords(self.high, other.high)
  lo.x < hi.x + eps && lo.y < hi.y + eps && lo.z < hi.z + eps
}

///|
fn BoundingBox::same_range(self : BoundingBox, other : BoundingBox) -> Bool {
  let eps = 1.0e-15
  (self.range_min - other.range_min).abs() < eps &&
  (self.range_max - other.range_max).abs() < eps
}

///|
/// A box covering both boxes (merge_boxes).
fn BoundingBox::merged(self : BoundingBox, other : BoundingBox) -> BoundingBox {
  {
    range_min: self.range_min,
    range_max: other.range_max,
    low: min_coords(self.low, other.low),
    high: max_coords(self.high, other.high),
  }
}

///|
/// The ratio of the control polygon length to the chord (curvature in the
/// Python).
fn polygon_curvature(curve : BSplineCurve) -> Double {
  let len_curve = curve.pole(1).distance(curve.pole(curve.nb_poles()))
  let mut total = 0.0
  for i in 1..<curve.nb_poles() {
    total += curve.pole(i).distance(curve.pole(i + 1))
  }
  if len_curve.abs() < 1.0e-15 {
    return if total < 1.0e-15 { 1.0 } else { 1.0e9 }
  }
  @cmp.maximum(total / len_curve, 1.0)
}

///|
/// Where to split a curve: its knot of highest inner multiplicity if that
/// is above 1, otherwise the middle of the range.
fn find_split_point(curve : BSplineCurve) -> Double {
  let mid = 0.5 * (curve.first_parameter() + curve.last_parameter())
  if curve.is_cn(curve.degree() - 1) {
    return mid
  }
  let mut best = 2
  for i in 3..<curve.nb_knots() {
    if curve.multiplicity(i) > curve.multiplicity(best) {
      best = i
    }
  }
  if curve.multiplicity(best) > 1 {
    curve.knot(best)
  } else {
    mid
  }
}

///|
/// The pairs of nearly straight pieces of the curves whose boxes meet.
fn ranges_of_intersection(
  curve1 : BSplineCurve,
  curve2 : BSplineCurve,
  tolerance : Double,
) -> Array[(BoundingBox, BoundingBox)] raise GordonError {
  let h1 = BoundingBox::of_curve(curve1)
  let h2 = BoundingBox::of_curve(curve2)
  if !h1.intersects(h2, tolerance) {
    return []
  }
  let c1_curv = polygon_curvature(curve1)
  let c2_curv = polygon_curvature(curve2)
  let max_curvature = 1.0005
  if c1_curv <= max_curvature && c2_curv <= max_curvature {
    return [(h1, h2)]
  }
  let mid1 = find_split_point(curve1)
  let mid2 = find_split_point(curve2)
  let results = []
  if c1_curv > max_curvature && c2_curv > max_curvature {
    let c11 = trim_curve(curve1, curve1.first_parameter(), mid1)
    let c12 = trim_curve(curve1, mid1, curve1.last_parameter())
    let c21 = trim_curve(curve2, curve2.first_parameter(), mid2)
    let c22 = trim_curve(curve2, mid2, curve2.last_parameter())
    results.append(ranges_of_intersection(c11, c21, tolerance))
    results.append(ranges_of_intersection(c11, c22, tolerance))
    results.append(ranges_of_intersection(c12, c21, tolerance))
    results.append(ranges_of_intersection(c12, c22, tolerance))
  } else if c1_curv <= max_curvature && max_curvature < c2_curv {
    let c21 = trim_curve(curve2, curve2.first_parameter(), mid2)
    let c22 = trim_curve(curve2, mid2, curve2.last_parameter())
    results.append(ranges_of_intersection(curve1, c21, tolerance))
    results.append(ranges_of_intersection(curve1, c22, tolerance))
  } else if c2_curv <= max_curvature && max_curvature < c1_curv {
    let c11 = trim_curve(curve1, curve1.first_parameter(), mid1)
    let c12 = trim_curve(curve1, mid1, curve1.last_parameter())
    results.append(ranges_of_intersection(c11, curve2, tolerance))
    results.append(ranges_of_intersection(c12, curve2, tolerance))
  }
  results
}

///|
/// Merges neighbouring boxes whose ranges touch, except at kinks
/// (replace_adjacent_in_list with is_adjacent and merge_boxes).
fn merge_adjacent_boxes(
  avoid_u_values : Array[Double],
  boxes : Array[BoundingBox],
) -> Unit {
  let eps = 1.0e-15
  let is_adjacent = (b1 : BoundingBox, b2 : BoundingBox) => {
    if avoid_u_values.length() > 0 {
      let mut m = @double.infinity
      for u in avoid_u_values {
        m = @cmp.minimum(
          m,
          @cmp.minimum((b1.range_max - u).abs(), (b2.range_min - u).abs()),
        )
      }
      if m < eps {
        return false
      }
    }
    (b1.range_max - b2.range_min).abs() < eps
  }
  let mut i = 0
  while i + 1 < boxes.length() {
    if is_adjacent(boxes[i], boxes[i + 1]) {
      let merged = boxes[i].merged(boxes[i + 1])
      boxes.remove(i) |> ignore
      boxes[i] = merged
    } else {
      i += 1
    }
  }
}

///|
/// Whether `point` may lie on a curve whose chord is the segment, and the
/// parameter of its projection on the segment (is_point_on_line_segment).
fn is_point_on_line_segment(
  point : Pnt,
  segment_start : Pnt,
  segment_end : Pnt,
  max_curvature~ : Double = 1.0005,
) -> (Double, Bool) {
  let vec_segment = segment_end - segment_start
  let vec_point = point - segment_start
  let line_length = vec_segment.magnitude()
  if line_length < 1.0e-9 {
    return (0.0, vec_point.square_magnitude() < 1.0e-9)
  }
  let t = vec_point.dot(vec_segment) / (line_length * line_length)
  let mut possible = true
  let rel_sagitta = 0.6123724 * (max_curvature - 1.0).sqrt()
  let max_distance = 1.2 * rel_sagitta * line_length
  if t * line_length < -max_distance ||
    t * line_length > line_length + max_distance {
    possible = false
  }
  let closest = segment_start.bary_center(1.0 - t, segment_end, t)
  if point.distance(closest) > max_distance {
    possible = false
  }
  (t, possible)
}

///|
/// The parameters of the closest points of two chords and whether curves
/// with those chords may intersect (line_line_intersection_3d).
fn line_line_intersection_3d(
  p1_start : Pnt,
  p1_end : Pnt,
  p2_start : Pnt,
  p2_end : Pnt,
  max_curvature : Double,
) -> (Double, Double, Bool) {
  let u = p1_end - p1_start
  let v = p2_end - p2_start
  let w = p2_start - p1_start
  let a = u.dot(u)
  let b = u.dot(v)
  let c = v.dot(v)
  let d = u.dot(w)
  let e = v.dot(w)
  let denom = a * c - b * b
  let (t, s) = if denom.abs() < 1.0e-12 {
    (0.5, 0.5)
  } else {
    ((c * d - b * e) / denom, (b * d - a * e) / denom)
  }
  let mut possible = true
  let p1_mag = a.sqrt()
  let p2_mag = c.sqrt()
  let rel_sagitta = 0.6123724 * (max_curvature - 1.0).sqrt()
  let max_distance = 1.2 * rel_sagitta * (p1_mag + p2_mag)
  if t * p1_mag < -max_distance || t * p1_mag > p1_mag + max_distance {
    possible = false
  }
  if s * p2_mag < -max_distance || s * p2_mag > p2_mag + max_distance {
    possible = false
  }
  let cp1 = p1_start.bary_center(1.0 - t, p1_end, t)
  let cp2 = p2_start.bary_center(1.0 - s, p2_end, s)
  if cp1.distance(cp2) > max_distance {
    possible = false
  }
  (t, s, possible)
}

///|
/// The intersections of two curves within `tolerance` (IntersectBSplines).
pub fn intersect_bsplines(
  curve1 : BSplineCurve,
  curve2 : BSplineCurve,
  tolerance~ : Double = 1.0e-5,
) -> Array[IntersectionResult] raise GordonError {
  let hulls = ranges_of_intersection(curve1, curve2, tolerance)
  let sort_unique = (boxes : Array[BoundingBox]) => {
    // a stable sort by range start, as Python's list.sort
    let sorted : Array[BoundingBox] = []
    for b in boxes {
      let mut pos = sorted.length()
      while pos > 0 && sorted[pos - 1].range_min > b.range_min {
        pos -= 1
      }
      sorted.insert(pos, b)
    }
    let unique : Array[BoundingBox] = []
    for i, b in sorted {
      if i == 0 || !b.same_range(sorted[i - 1]) {
        unique.push(b)
      }
    }
    unique
  }
  let curve1_ints = sort_unique(hulls.map(h => h.0))
  let curve2_ints = sort_unique(hulls.map(h => h.1))
  let avoid = (curve : BSplineCurve) => {
    let out = []
    for i in 2..<curve.nb_knots() {
      if curve.multiplicity(i) > 1 {
        out.push(curve.knot(i))
      }
    }
    out
  }
  merge_adjacent_boxes(avoid(curve1), curve1_ints)
  merge_adjacent_boxes(avoid(curve2), curve2_ints)
  let candidates = []
  for b1 in curve1_ints {
    for b2 in curve2_ints {
      if b1.intersects(b2, tolerance) {
        candidates.push((b1, b2))
      }
    }
  }
  let results : Array[IntersectionResult] = []
  let append_result = (r : IntersectionResult) => {
    for x in results {
      if (x.parm_on_curve1 - r.parm_on_curve1).abs() < tolerance &&
        (x.parm_on_curve2 - r.parm_on_curve2).abs() < tolerance {
        return
      }
    }
    results.push(r)
  }
  let tolerance_distance = @cmp.maximum(
    1.0e-10,
    @cmp.minimum(1.0e-5, tolerance),
  )
  for boxes in candidates {
    let c1 = trim_curve(curve1, boxes.0.range_min, boxes.0.range_max)
    let c2 = trim_curve(curve2, boxes.1.range_min, boxes.1.range_max)
    let mid_point = (u : Double, v : Double) => {
      c1.value(u).bary_center(1.0, c2.value(v), 1.0)
    }
    let make = (u : Double, v : Double) => {
      parm_on_curve1: u,
      parm_on_curve2: v,
      point: mid_point(u, v),
    }
    // whether cx1(param1) lies on cx2: the parameter on cx2
    let check_point_on_curve2 = (
      cx1 : BSplineCurve,
      param1 : Double,
      cx2 : BSplineCurve,
    ) => {
      let p = cx1.value(param1)
      let v0 = cx2.first_parameter()
      let first_point = cx2.value(v0)
      if p.distance(first_point) < tolerance_distance {
        return Some(v0)
      }
      let v1 = cx2.last_parameter()
      let last_point = cx2.value(v1)
      if p.distance(last_point) < tolerance_distance {
        return Some(v1)
      }
      let (_, possible) = is_point_on_line_segment(
        p,
        first_point,
        last_point,
        max_curvature=@cmp.maximum(
          polygon_curvature(cx1),
          polygon_curvature(cx2),
        ),
      )
      if !possible {
        return None
      }
      let (x, fun, success) = minimize_scalar_bounded(
        v => p.square_distance(cx2.value(v)),
        v0,
        v1,
        xatol=0.1 * tolerance_distance * tolerance_distance,
      )
      if success && fun < tolerance_distance * tolerance_distance {
        Some(x)
      } else {
        None
      }
    }
    match check_point_on_curve2(c1, c1.first_parameter(), c2) {
      Some(v) => {
        append_result(make(c1.first_parameter(), v))
        continue
      }
      None => ()
    }
    match check_point_on_curve2(c1, c1.last_parameter(), c2) {
      Some(v) => {
        append_result(make(c1.last_parameter(), v))
        continue
      }
      None => ()
    }
    match check_point_on_curve2(c2, c2.first_parameter(), c1) {
      Some(u) => {
        append_result(make(u, c2.first_parameter()))
        continue
      }
      None => ()
    }
    match check_point_on_curve2(c2, c2.last_parameter(), c1) {
      Some(u) => {
        append_result(make(u, c2.last_parameter()))
        continue
      }
      None => ()
    }
    // the 2D minimisation from the chords' closest points
    let u0 = c1.first_parameter()
    let u1 = c1.last_parameter()
    let v0 = c2.first_parameter()
    let v1 = c2.last_parameter()
    let (t_closest, s_closest, possible) = line_line_intersection_3d(
      c1.value(u0),
      c1.value(u1),
      c2.value(v0),
      c2.value(v1),
      @cmp.maximum(polygon_curvature(c1), polygon_curvature(c2)),
    )
    if !possible {
      continue
    }
    let get_u = (x : Double) => x * (u1 - u0) + u0
    let get_v = (x : Double) => x * (v1 - v0) + v0
    let objective = (x : Array[Double]) => {
      let (p1, d1) = c1.d1(get_u(x[0]))
      let (p2, d2) = c2.d1(get_v(x[1]))
      let diff = p1 - p2
      (
        diff.square_magnitude(),
        [2.0 * diff.dot(d1) * (u1 - u0), -2.0 * diff.dot(d2) * (v1 - v0)],
      )
    }
    let guess = [t_closest, s_closest]
    for _ in 0..<2 {
      if math_bfgs(objective, guess, tolerance_distance * tolerance_distance) {
        break
      }
    }
    let u = get_u(guess[0])
    let v = get_v(guess[1])
    if u < @cmp.minimum(u0, u1) - tolerance_distance ||
      u > @cmp.maximum(u0, u1) + tolerance_distance {
      continue
    }
    if v < @cmp.minimum(v0, v1) - tolerance_distance ||
      v > @cmp.maximum(v0, v1) + tolerance_distance {
      continue
    }
    if c1.value(u).distance(c2.value(v)) < tolerance {
      append_result(make(u, v))
    }
  }
  results
}
