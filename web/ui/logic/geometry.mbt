///|
/// A point or direction in the part's space (millimetres, z up).
#derive(Eq, Debug)
pub(all) struct V3 {
  x : Double
  y : Double
  z : Double
}

///|
#alias(new, pending_deprecated="Use `V3(...)` instead")
pub fn V3::V3(x : Double, y : Double, z : Double) -> V3 {
  { x, y, z, }
}

///|
pub impl Add for V3 with fn add(a, b) {
  { x: a.x + b.x, y: a.y + b.y, z: a.z + b.z, }
}

///|
pub impl Sub for V3 with fn sub(a, b) {
  { x: a.x - b.x, y: a.y - b.y, z: a.z - b.z, }
}

///|
pub fn V3::scale(self : V3, k : Double) -> V3 {
  { x: self.x * k, y: self.y * k, z: self.z * k, }
}

///|
pub fn V3::dot(self : V3, o : V3) -> Double {
  self.x * o.x + self.y * o.y + self.z * o.z
}

///|
pub fn V3::cross(self : V3, o : V3) -> V3 {
  {
    x: self.y * o.z - self.z * o.y,
    y: self.z * o.x - self.x * o.z,
    z: self.x * o.y - self.y * o.x,
  }
}

///|
pub fn V3::length(self : V3) -> Double {
  self.dot(self).sqrt()
}

///|
pub fn V3::normalize(self : V3) -> V3 {
  let l = self.length()
  if l == 0.0 {
    self
  } else {
    self.scale(1.0 / l)
  }
}

///|
/// Component `axis` (0 = x, 1 = y, 2 = z).
pub fn V3::get(self : V3, axis : Int32) -> Double {
  match axis {
    0 => self.x
    1 => self.y
    _ => self.z
  }
}

///|
/// `self` with component `axis` set to `value`.
pub fn V3::with_axis(self : V3, axis : Int32, value : Double) -> V3 {
  match axis {
    0 => { ..self, x: value, }
    1 => { ..self, y: value, }
    _ => { ..self, z: value, }
  }
}

///|
/// A camera's orientation: `back` points from what it looks at towards it;
/// `right` and `up` are the screen's directions. All unit and square.
#derive(Eq, Debug)
pub(all) struct Frame {
  right : V3
  up : V3
  back : V3
}

///|
/// The frame of a camera looking back along `back` with `up` roughly up
/// (z up, as the part is modelled).
pub fn Frame::looking(back : V3, up~ : V3 = V3::new(0, 0, 1)) -> Frame {
  let back = back.normalize()
  let mut right = up.cross(back)
  if right.length() < 1.0e-9 {
    // straight down or up: the screen's up is +y
    right = V3::new(0, 1, 0).cross(back)
  }
  let right = right.normalize()
  { right, up: back.cross(right), back, }
}

///|
/// The standard views, by name, as the direction from the part to the
/// camera. Top and bottom tilt a hair so the screen's up stays +y.
pub let views : Array[(String, V3)] = [
  ("Isometric", V3::new(0.95, -1.35, 0.8)),
  ("Top", V3::new(0, -1.0e-5, 1)),
  ("Front", V3::new(0, -1, 0)),
  ("Right", V3::new(1, 0, 0)),
  ("Back", V3::new(0, 1, 0)),
  ("Left", V3::new(-1, 0, 0)),
  ("Bottom", V3::new(0, -1.0e-5, -1)),
]

///|
/// The standard view a camera looking back along `back` shows, if any.
pub fn view_name(back : V3) -> String? {
  let b = back.normalize()
  for v in views {
    if b.dot(v.1.normalize()) > 0.99999 {
      return Some(v.0)
    }
  }
  None
}

///|
/// The free part of the view that the part should fill, as the tangents
/// of the angles from the view's axis to its left, right, bottom and top
/// edges (each > 0 when the area straddles the axis).
#derive(Eq, Debug)
pub(all) struct Window {
  left : Double
  right : Double
  bottom : Double
  top : Double
}

///|
/// The window left in a `width` × `height` view with a vertical field of
/// view of `fov` degrees, after margins in pixels on each side. None when
/// the margins leave nothing.
pub fn Window::new(
  width : Double,
  height : Double,
  fov : Double,
  left~ : Double,
  right~ : Double,
  top~ : Double,
  bottom~ : Double,
) -> Window? {
  if width <= 0.0 || height <= 0.0 {
    return None
  }
  let tan_v = @math.tan(fov * 3.141592653589793 / 360.0)
  let tan_h = tan_v * width / height
  let w : Window = {
    left: (1.0 - 2.0 * left / width) * tan_h,
    right: (1.0 - 2.0 * right / width) * tan_h,
    bottom: (1.0 - 2.0 * bottom / height) * tan_v,
    top: (1.0 - 2.0 * top / height) * tan_v,
  }
  if w.left + w.right <= 0.0 || w.bottom + w.top <= 0.0 {
    None
  } else {
    Some(w)
  }
}

///|
/// Where a camera of a given orientation must stand to show every point
/// in a window: the point it looks at and its distance from it.
#derive(Eq, Debug)
pub(all) struct Fit {
  target : V3
  distance : Double
}

///|
/// Gathers the points to frame, one at a time (a mesh has many).
///
/// A point at (x, y, z) in the camera's frame, seen from a camera at
/// distance D behind the target shifted by (sx, sy), lies in the window
/// when -left (D - z) <= x - sx <= right (D - z), and likewise for y. Each
/// side is linear in sx and D, so the smallest D for which some sx fits
/// all points depends only on max(x + right z) and min(x - left z): no
/// search is needed.
pub struct Fitter {
  origin : V3
  frame : Frame
  window : Window
  mut x_hi : Double
  mut x_lo : Double
  mut y_hi : Double
  mut y_lo : Double
  mut z_hi : Double
  mut count : Int32
}

///|
/// A fitter for a camera with `frame`, around `origin` (any point near
/// the part: the box's centre).
#alias(new, pending_deprecated="Use `Fitter(...)` instead")
pub fn Fitter::Fitter(origin : V3, frame : Frame, window : Window) -> Fitter {
  let inf = 1.0e300
  {
    origin,
    frame,
    window,
    x_hi: -inf,
    x_lo: inf,
    y_hi: -inf,
    y_lo: inf,
    z_hi: -inf,
    count: 0,
  }
}

///|
pub fn Fitter::add(self : Fitter, p : V3) -> Unit {
  let d = p - self.origin
  let x = d.dot(self.frame.right)
  let y = d.dot(self.frame.up)
  let z = d.dot(self.frame.back)
  let w = self.window
  self.x_hi = self.x_hi.max(x + w.right * z)
  self.x_lo = self.x_lo.min(x - w.left * z)
  self.y_hi = self.y_hi.max(y + w.top * z)
  self.y_lo = self.y_lo.min(y - w.bottom * z)
  self.z_hi = self.z_hi.max(z)
  self.count += 1
}

///|
/// The nearest camera that shows every point added, centred in the window
/// along the tighter direction; or, given `distance`, where to look from
/// there (a camera farther than the nearest also shows every point). None
/// before any point.
pub fn Fitter::fit(self : Fitter, distance? : Double) -> Fit? {
  if self.count == 0 {
    return None
  }
  let w = self.window
  let distance = match distance {
    Some(d) => d.max(self.nearest())
    None => self.nearest()
  }
  // sx lies in [x_hi - right D, x_lo + left D]: take the middle
  let sx = 0.5 *
    (self.x_hi - w.right * distance + self.x_lo + w.left * distance)
  let sy = 0.5 *
    (self.y_hi - w.top * distance + self.y_lo + w.bottom * distance)
  let target = self.origin +
    self.frame.right.scale(sx) +
    self.frame.up.scale(sy)
  Some({ target, distance, })
}

///|
/// A point on the screen, in pixels from the view's top left.
#derive(Eq, Debug)
pub(all) struct P2 {
  x : Double
  y : Double
}

///|
#alias(new, pending_deprecated="Use `P2(...)` instead")
pub fn P2::P2(x : Double, y : Double) -> P2 {
  { x, y, }
}

///|
/// A dimension as drawn: the line with arrows at both ends, the two
/// extension lines from the part to it, and where its label goes.
#derive(Eq, Debug)
pub(all) struct Placed {
  start : P2
  end : P2
  extensions : Array[(P2, P2)]
  label : P2
}

///|
/// Place a dimension along `axis` from `from` to `to` on a box from `lo`
/// to `hi`: on the box edge along that axis that lies outermost on screen
/// (below the part for x and y, left of it for z), `offset` pixels out.
/// None when the edge shows shorter than `shortest` pixels or behind the
/// camera.
pub fn place_dimension(
  lo : V3,
  hi : V3,
  axis : Int32,
  from : Double,
  to : Double,
  project : (V3) -> P2?,
  offset~ : Double = 30.0,
  shortest~ : Double = 40.0,
) -> Placed? {
  let b = (axis + 1) % 3
  let c = (axis + 2) % 3
  let centre = (lo + hi).scale(0.5)
  guard project(centre) is Some(pc) else { return None }
  let mut best : (Double, P2, P2, P2)? = None // score, start, end, normal
  for sb in [lo.get(b), hi.get(b)] {
    for sc in [lo.get(c), hi.get(c)] {
      let base = centre.with_axis(b, sb).with_axis(c, sc)
      guard project(base.with_axis(axis, from)) is Some(s0) else { continue }
      guard project(base.with_axis(axis, to)) is Some(s1) else { continue }
      let dx = s1.x - s0.x
      let dy = s1.y - s0.y
      let len = (dx * dx + dy * dy).sqrt()
      if len < shortest {
        continue
      }
      // the normal on the preferred side: down the screen for x and y,
      // left for z
      let mut n = P2::new(-dy / len, dx / len)
      let flip = if axis == 2 {
        n.x > 0.0
      } else {
        n.y < -1.0e-3 || (n.y.abs() <= 1.0e-3 && n.x > 0.0)
      }
      if flip {
        n = P2::new(-n.x, -n.y)
      }
      let mid = P2::new(0.5 * (s0.x + s1.x) - pc.x, 0.5 * (s0.y + s1.y) - pc.y)
      let score = mid.x * n.x + mid.y * n.y
      match best {
        Some((s, _, _, _)) if s >= score => ()
        _ => best = Some((score, s0, s1, n))
      }
    }
  }
  guard best is Some((_, s0, s1, n)) else { return None }
  let at = (p : P2, d : Double) => P2::new(p.x + n.x * d, p.y + n.y * d)
  Some({
    start: at(s0, offset),
    end: at(s1, offset),
    extensions: [
      (at(s0, 5.0), at(s0, offset + 7.0)),
      (at(s1, 5.0), at(s1, offset + 7.0)),
    ],
    label: at(P2::new(0.5 * (s0.x + s1.x), 0.5 * (s0.y + s1.y)), offset),
  })
}

///|
/// The least distance at which every point added shows in the window.
pub fn Fitter::nearest(self : Fitter) -> Double {
  let w = self.window
  let dx = (self.x_hi - self.x_lo) / (w.left + w.right)
  let dy = (self.y_hi - self.y_lo) / (w.bottom + w.top)
  // never closer than the nearest point (a flat part seen edge on has
  // no size, so keep some distance)
  let reach = (self.x_hi - self.x_lo).max(self.y_hi - self.y_lo).max(1.0e-6)
  dx.max(dy).max(self.z_hi + 0.05 * reach)
}
