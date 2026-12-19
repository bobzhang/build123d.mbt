// build123d.geometry.BoundBox, over a pure-MoonBit model of OCCT's Bnd_Box.

///|
/// OCCT Bnd_Box: raw extents plus a gap that enlarges them when read.
priv struct BndBox {
  is_void : Bool
  xmin : Double
  ymin : Double
  zmin : Double
  xmax : Double
  ymax : Double
  zmax : Double
  gap : Double
}

///|
fn BndBox::empty(gap~ : Double = 0.0) -> BndBox {
  {
    is_void: true,
    xmin: 0,
    ymin: 0,
    zmin: 0,
    xmax: 0,
    ymax: 0,
    zmax: 0,
    gap: gap.abs(),
  }
}

///|
/// Extents including the gap (Bnd_Box::Get).
fn BndBox::get(
  self : BndBox,
) -> (Double, Double, Double, Double, Double, Double) {
  let g = self.gap
  (
    self.xmin - g,
    self.ymin - g,
    self.zmin - g,
    self.xmax + g,
    self.ymax + g,
    self.zmax + g,
  )
}

///|
/// Bnd_Box::Add(Bnd_Box).
fn BndBox::add_box(self : BndBox, other : BndBox) -> BndBox {
  if other.is_void {
    self
  } else if self.is_void {
    other
  } else {
    {
      is_void: false,
      xmin: self.xmin.min(other.xmin),
      ymin: self.ymin.min(other.ymin),
      zmin: self.zmin.min(other.zmin),
      xmax: self.xmax.max(other.xmax),
      ymax: self.ymax.max(other.ymax),
      zmax: self.zmax.max(other.zmax),
      gap: self.gap.max(other.gap),
    }
  }
}

///|
/// Bnd_Box::Update(x, y, z).
fn BndBox::add_point(self : BndBox, p : Vector) -> BndBox {
  if self.is_void {
    {
      is_void: false,
      xmin: p.x,
      ymin: p.y,
      zmin: p.z,
      xmax: p.x,
      ymax: p.y,
      zmax: p.z,
      gap: self.gap,
    }
  } else {
    {
      ..self,
      xmin: self.xmin.min(p.x),
      ymin: self.ymin.min(p.y),
      zmin: self.zmin.min(p.z),
      xmax: self.xmax.max(p.x),
      ymax: self.ymax.max(p.y),
      zmax: self.zmax.max(p.z),
    }
  }
}

///|
/// Bnd_Box::Distance: gap between the (gap-enlarged) boxes, 0 if they meet.
fn BndBox::distance(self : BndBox, other : BndBox) -> Double {
  let (ax0, ay0, az0, ax1, ay1, az1) = self.get()
  let (bx0, by0, bz0, bx1, by1, bz1) = other.get()
  let d = fn(a0 : Double, a1 : Double, b0 : Double, b1 : Double) {
    if a1 < b0 {
      b0 - a1
    } else if b1 < a0 {
      a0 - b1
    } else {
      0.0
    }
  }
  let dx = d(ax0, ax1, bx0, bx1)
  let dy = d(ay0, ay1, by0, by1)
  let dz = d(az0, az1, bz0, bz1)
  (dx * dx + dy * dy + dz * dz).sqrt()
}

///|
/// Bnd_Box::Transformed: the box around the moved corners, gap kept.
fn BndBox::transformed(self : BndBox, t : Trsf) -> BndBox {
  if self.is_void {
    return BndBox::empty()
  }
  let mut out = BndBox::empty(gap=self.gap)
  for x in [self.xmin, self.xmax] {
    for y in [self.ymin, self.ymax] {
      for z in [self.zmin, self.zmax] {
        out = out.add_point(t.apply_point(Vector::new(x, y, z)))
      }
    }
  }
  out
}

///|
/// An axis-aligned bounding box with spatial predicates.
///
/// `covers`/`covered_by` test inclusive enclosure; `contains`/`within`
/// require enclosure with a shared interior; `contains_properly` also
/// excludes boundary contact. `intersects`/`disjoint` compare the distance
/// between boxes with the tolerance; `touches` is contact without shared
/// interior; `overlaps` is shared interior where neither contains the other.
/// An axis that is degenerate in both boxes at the same coordinate is left
/// out of interior comparisons, so coplanar rectangles compare in 2D.
pub struct BoundBox {
  /// minimum corner
  min : Vector
  /// maximum corner
  max : Vector
  /// overall size
  size : Vector
  priv box : BndBox
}

///|
fn BoundBox::of_bnd(box : BndBox) -> BoundBox {
  if box.is_void {
    return {
      min: Vector::zero(),
      max: Vector::zero(),
      size: Vector::zero(),
      box,
    }
  }
  let (x0, y0, z0, x1, y1, z1) = box.get()
  {
    min: Vector::new(x0, y0, z0),
    max: Vector::new(x1, y1, z1),
    size: Vector::new(x1 - x0, y1 - y0, z1 - z0),
    box,
  }
}

///|
/// The bounding box of nothing.
pub fn BoundBox::empty() -> BoundBox {
  BoundBox::of_bnd(BndBox::empty())
}

///|
/// A box with the given corners; `gap` enlarges it on every side.
pub fn BoundBox::from_extents(
  min : Vector,
  max : Vector,
  gap~ : Double = 0.0,
) -> BoundBox {
  BoundBox::of_bnd(BndBox::empty(gap~).add_point(min).add_point(max))
}

///|
/// True for the bounding box of nothing.
pub fn BoundBox::is_empty(self : BoundBox) -> Bool {
  self.box.is_void
}

///|
/// Length, area or volume, ignoring sizes not above `tolerance`.
pub fn BoundBox::measure(self : BoundBox) -> Double {
  let mut p = 1.0
  for v in self.size.to_array() {
    if v > tolerance {
      p *= v
    }
  }
  p
}

///|
/// Length of the body diagonal (the object's maximum size).
pub fn BoundBox::diagonal(self : BoundBox) -> Double {
  if self.box.is_void {
    return 0.0
  }
  let s = self.size
  // Python's `** 0.5`, not sqrt
  @math.pow(s.x * s.x + s.y * s.y + s.z * s.z, 0.5)
}

///|
pub fn BoundBox::center(self : BoundBox) -> Vector {
  (self.min + self.max).divide(2.0)
}

///|
/// A new box that also encloses `point`. As in build123d (and OCCT), the
/// gap `tol` (default 0.01) applies only when this box is empty.
pub fn BoundBox::add_point(
  self : BoundBox,
  point : Vector,
  tol~ : Double = tol,
) -> BoundBox {
  BoundBox::of_bnd(BndBox::empty(gap=tol).add_box(self.box).add_point(point))
}

///|
/// A new box enclosing both boxes.
pub fn BoundBox::add_box(
  self : BoundBox,
  other : BoundBox,
  tol~ : Double = tol,
) -> BoundBox {
  BoundBox::of_bnd(BndBox::empty(gap=tol).add_box(self.box).add_box(other.box))
}

///|
fn BoundBox::transformed(self : BoundBox, t : Trsf) -> BoundBox {
  BoundBox::of_bnd(self.box.transformed(t))
}

///|
/// Per-axis (self_min, self_max, other_min, other_max) relevant to an interior
/// comparison, or None when a shared degenerate axis sits at different places.
fn BoundBox::interior_axes(
  self : BoundBox,
  other : BoundBox,
  tolerance : Double,
) -> Array[(Double, Double, Double, Double)]? {
  let axes = []
  let s0 = self.min.to_array()
  let s1 = self.max.to_array()
  let o0 = other.min.to_array()
  let o1 = other.max.to_array()
  for i in 0..<3 {
    let self_degenerate = s1[i] - s0[i] <= tolerance
    let other_degenerate = o1[i] - o0[i] <= tolerance
    if self_degenerate && other_degenerate {
      let sc = (s0[i] + s1[i]) / 2.0
      let oc = (o0[i] + o1[i]) / 2.0
      if (sc - oc).abs() > tolerance {
        return None
      }
    } else {
      axes.push((s0[i], s1[i], o0[i], o1[i]))
    }
  }
  Some(axes)
}

///|
fn BoundBox::has_interior_overlap(
  self : BoundBox,
  other : BoundBox,
  tolerance : Double,
) -> Bool {
  if self.box.is_void || other.box.is_void {
    return false
  }
  match self.interior_axes(other, tolerance) {
    None => false
    Some(axes) =>
      axes.iter().all(fn(a) { a.0.max(a.2) < a.1.min(a.3) - tolerance })
  }
}

///|
/// Does this box include every point of `other` (boundary included)?
pub fn BoundBox::covers(
  self : BoundBox,
  other : BoundBox,
  tolerance~ : Double = tolerance,
) -> Bool {
  if self.box.is_void || other.box.is_void {
    return false
  }
  let s0 = self.min.to_array()
  let s1 = self.max.to_array()
  let o0 = other.min.to_array()
  let o1 = other.max.to_array()
  for i in 0..<3 {
    if !(s0[i] <= o0[i] + tolerance && o1[i] <= s1[i] + tolerance) {
      return false
    }
  }
  true
}

///|
pub fn BoundBox::covered_by(
  self : BoundBox,
  other : BoundBox,
  tolerance~ : Double = tolerance,
) -> Bool {
  other.covers(self, tolerance~)
}

///|
/// Encloses `other`, which must have an interior point in this box.
pub fn BoundBox::contains(
  self : BoundBox,
  other : BoundBox,
  tolerance~ : Double = tolerance,
) -> Bool {
  self.covers(other, tolerance~) && self.has_interior_overlap(other, tolerance)
}

///|
/// Encloses `other` without touching this box's boundary.
pub fn BoundBox::contains_properly(
  self : BoundBox,
  other : BoundBox,
  tolerance~ : Double = tolerance,
) -> Bool {
  if self.box.is_void || other.box.is_void {
    return false
  }
  match self.interior_axes(other, tolerance) {
    None => false
    Some(axes) =>
      axes.length() > 0 &&
      axes.iter().all(fn(a) { a.0 + tolerance < a.2 && a.3 < a.1 - tolerance })
  }
}

///|
pub fn BoundBox::within(
  self : BoundBox,
  other : BoundBox,
  tolerance~ : Double = tolerance,
) -> Bool {
  other.contains(self, tolerance~)
}

///|
/// Is the distance between the boxes within `tolerance`?
pub fn BoundBox::intersects(
  self : BoundBox,
  other : BoundBox,
  tolerance~ : Double = tolerance,
) -> Bool {
  if self.box.is_void || other.box.is_void {
    return false
  }
  self.box.distance(other.box) <= tolerance
}

///|
pub fn BoundBox::disjoint(
  self : BoundBox,
  other : BoundBox,
  tolerance~ : Double = tolerance,
) -> Bool {
  !self.intersects(other, tolerance~)
}

///|
/// The boxes meet without sharing interior.
pub fn BoundBox::touches(
  self : BoundBox,
  other : BoundBox,
  tolerance~ : Double = tolerance,
) -> Bool {
  self.intersects(other, tolerance~) &&
  !self.has_interior_overlap(other, tolerance)
}

///|
/// The boxes share interior but neither contains the other.
pub fn BoundBox::overlaps(
  self : BoundBox,
  other : BoundBox,
  tolerance~ : Double = tolerance,
) -> Bool {
  self.has_interior_overlap(other, tolerance) &&
  !self.contains(other, tolerance~) &&
  !other.contains(self, tolerance~)
}

///|
/// Offset that moves the box to the requested alignment.
pub fn BoundBox::to_align_offset(
  self : BoundBox,
  align : Array[@enums.Align],
) -> Vector {
  to_align_offset(self.min, self.max, align)
}

///|
pub impl Show for BoundBox with fn output(self, logger) {
  let r = py_repr
  logger.write_string(
    "bbox: \{r(self.min.x)} <= x <= \{r(self.max.x)}, \{r(self.min.y)} <= y <= \{r(self.max.y)}, \{r(self.min.z)} <= z <= \{r(self.max.z)}",
  )
}

///|
/// Offset to move a box from `min_point` to `max_point` to an alignment:
/// one `Align` per axis (two for 2D, three for 3D).
pub fn to_align_offset(
  min_point : Vector,
  max_point : Vector,
  align : Array[@enums.Align],
  center? : Vector,
) -> Vector {
  let c = match center {
    Some(c) => c
    None => (min_point + max_point).divide(2.0)
  }
  let mins = min_point.to_array()
  let maxs = max_point.to_array()
  let cs = c.to_array()
  let out = [0.0, 0.0, 0.0]
  for i in 0..<align.length().min(3) {
    out[i] = match align[i] {
      Min => -mins[i]
      Center => -cs[i]
      Max => -maxs[i]
      NoAlign => 0.0
    }
  }
  Vector::new(out[0], out[1], out[2])
}
