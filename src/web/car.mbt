// The gallery's car: an assembly of coloured parts rather than one solid.

///|
/// What each part is made of; the page picks the colour and finish.
#derive(Eq)
enum Finish {
  Paint
  Glass
  Rubber
  Chrome
  Lamp
  TailLamp
  Trim
  Alloy
}

///|
fn Finish::index(self : Finish) -> Int32 {
  match self {
    Paint => 0
    Glass => 1
    Rubber => 2
    Chrome => 3
    Lamp => 4
    TailLamp => 5
    Trim => 6
    Alloy => 7
  }
}

// model: car

///|
/// A modern electric saloon, about 1:10. The body is lofted through
/// cross-sections along its length and four cylinders cut its wheel
/// arches; the cabin is a second loft whose roof is one long arc. The
/// lamps and intake are thin strips lofted through quads placed where
/// fans of rays leave the body, so they hug it round the corners; handles
/// sit where rays meet it, and the wheels are revolved tyres on drilled
/// alloy rims.
fn car(p : Array[Double]) -> Array[(@topology.Shape, Finish)] raise {
  let (length, width, height) = (p[0], p[1], p[2])
  let (cabin, shift, wheel) = (p[3], p[4], p[5])
  let style = p[6].to_int() // 0 saloon, 1 fastback, 2 crossover
  let glass_roof = p[7] < 0.5
  let clearance = (if style == 2 { 0.62 } else { 0.42 }) * wheel
  let arch_top = wheel + 1.14 * wheel // the top of the wheel arch
  // the beltline (where the glass starts) clears the arches
  let belt_base = @cmp.maximum(arch_top + 0.13 * height, 0.63 * height)
  let crown = 0.04 * (belt_base - clearance)
  if height < belt_base + 0.24 * height {
    raise PartError(
      "the roof needs to sit higher above the wheels: raise the height to \{mm(belt_base / 0.76 + 1.0)} or use smaller wheels",
    )
  }
  // t runs from the rear bumper (0) to the nose (1)
  let axle_t = [0.2, 0.8]
  // the arches (a little wider than the wheels) stay clear of the bumpers
  let arch = 1.14 * wheel / length
  if arch > 0.14 {
    raise PartError(
      "wheels of radius \{mm(wheel)} don't fit a car \{mm(length)} long; the largest that fit are about \{mm(0.14 / 1.14 * length)}",
    )
  }
  let mid = 0.47 + shift
  let screen = 0.2 // the windscreen's run along the car
  let (rear_glass, roof_start) = match style {
    0 => (0.24, mid - cabin / 2.0) // a saloon: a short boot behind the glass
    1 => (0.31, mid - cabin / 2.0) // a fastback: glass almost to the tail
    _ => (0.16, mid - cabin / 2.0 - 0.07) // a crossover: a longer roof
  }
  let roof_end = mid + cabin / 2.0
  if roof_start - rear_glass < 0.06 || roof_end + screen > 0.8 {
    raise PartError(
      "the cabin doesn't fit between the bumpers: shorten it or move it back to the middle",
    )
  }
  let smooth = (a : Double, b : Double, t : Double) => {
    let s = @cmp.minimum(@cmp.maximum((t - a) / (b - a), 0.0), 1.0)
    s * s * (3.0 - 2.0 * s)
  }
  // 1 at the bumpers, falling to 0 a short way in: rounds the ends
  let end_round = (t : Double, span : Double) => {
    let d = @cmp.maximum(1.0 - @cmp.minimum(t, 1.0 - t) / span, 0.0)
    d * d
  }
  let half_width = (t : Double) => {
    width / 2.0 * (0.8 + 0.2 * @math.pow(@math.sin(@math.PI * t), 0.35))
  }
  // the underside: flat, rising a little under the nose and tail
  let bottom = (t : Double) => clearance + 0.45 * wheel * end_round(t, 0.07)
  // the beltline: the bonnet falls to a low nose, the boot ends in a lip
  let belt = (t : Double) => {
    belt_base *
    (1.0 - 0.13 * smooth(0.78, 1.0, t)) *
    (1.0 + 0.025 * smooth(0.0, 0.05, t) * (1.0 - smooth(0.05, 0.14, t)))
  }
  // the ends, rounded in plan and in side view
  let ends = (t : Double) => 1.0 - 0.3 * end_round(t, 0.05)
  // how far the cabin rises at t: 0 over the bonnet and boot, 1 under the roof
  let rise = (t : Double) => {
    smooth(roof_start - rear_glass, roof_start, t) *
    (1.0 - smooth(roof_end, roof_end + screen, t))
  }
  // a closed spline through the points of one side, mirrored to the other,
  // in the cross-section at x
  let loop_ = (x : Double, side : Array[(Double, Double)]) => {
    let points = []
    for q in side {
      points.push(v(x, -q.0, q.1))
    }
    for i in 1..<(side.length() - 1) {
      let q = side[side.length() - 1 - i]
      points.push(v(x, q.0, q.1))
    }
    // the same parameters in every section keep the lofted surface simple
    let params = Array::makei(points.length() + 1, i => i.to_double())
    @topology.Wire::new([
      @topology.Edge::make_spline(points, periodic=true, parameters=params),
    ])
  }
  // the body below the glass: widest low down, a shoulder, a crowned top
  let body_section = (t : Double) => {
    let f = ends(t)
    let (zb, zt) = (bottom(t), belt(t))
    let zm = zb + 0.45 * (zt - zb)
    let g = 0.6 + 0.4 * f
    let (w, zb, zt) = (
      half_width(t) * f,
      zm - (zm - zb) * g,
      zm + (zt - zm) * g,
    )
    let crown = crown * f
    let side = zt - zb
    loop_((t - 0.5) * length, [
      (0.0, zb),
      (0.78 * w, zb),
      (w, zb + 0.32 * side),
      (0.98 * w, zb + 0.76 * side),
      (0.88 * w, zt),
      (0.0, zt + crown),
    ])
  }
  // the cabin: its foot sunk into the body; where it doesn't rise it
  // stays under the body's surface. The roof is one long arc.
  let span = (roof_end + screen - (roof_start - rear_glass)) / 2.0
  let centre = (roof_end + screen + roof_start - rear_glass) / 2.0
  let cabin_section = (t : Double) => {
    let (w, zt, r) = (half_width(t), belt(t), rise(t))
    let arc = 0.035 * height * ((t - centre) / span) * ((t - centre) / span)
    let top = zt - 0.3 * crown + (height - zt + 0.3 * crown) * r - arc * r
    let h = top - zt
    let foot = @cmp.maximum(zt - 0.035 * height, arch_top + 0.5)
    loop_((t - 0.5) * length, [
      (0.0, foot),
      (0.87 * w, foot),
      (0.84 * w, zt + 0.1 * h),
      (0.75 * w, zt + 0.55 * h),
      (0.56 * w, top - 0.04 * height * r),
      (0.28 * w, top - 0.008 * height * r),
      (0.0, top),
    ])
  }
  // the body changes slowly but for its ends: sections at even steps,
  // closer at the bumpers
  let stations = [
    0.0, 0.015, 0.035, 0.09, 0.2, 0.32, 0.44, 0.56, 0.68, 0.8, 0.91, 0.965, 0.985,
    1.0,
  ]
  let (g0, g1) = (roof_start - rear_glass - 0.01, roof_end + screen + 0.01)
  // the cabin's key stations, filled in to an even spacing: a loft through
  // unevenly spaced sections overshoots between the far-apart ones
  let keys = [
    g0,
    roof_start - rear_glass / 2.0,
    roof_start,
    roof_end,
    roof_end + screen / 2.0,
    g1,
  ]
  let cabin_stations : Array[Double] = []
  for i in 0..<(keys.length() - 1) {
    let (a, b) = (keys[i], keys[i + 1])
    let steps = @cmp.maximum(((b - a) / 0.07).ceil().to_int(), 1)
    for k in 0..<steps {
      cabin_stations.push(a + (b - a) * k.to_double() / steps.to_double())
    }
  }
  cabin_stations.push(g1)
  let body = @topology.Solid::loft(
    stations.map(t => body_section(t) as &@topology.AnyShape),
  )
  let cabin : @topology.Shape = Solid(
    @topology.Solid::loft(
      cabin_stations.map(t => cabin_section(t) as &@topology.AnyShape),
    ),
  )
  let parts : Array[(@topology.Shape, Finish)] = []
  if glass_roof {
    parts.push((cabin, Glass))
  } else {
    // a body-colour roof panel over the glass
    let roof_z = height - 0.1 * (height - belt_base)
    let (roof_parts, glass_parts) = cabin.split_both(
      ByPlane(@geometry.Plane::new(origin=v(0, 0, roof_z))),
    )
    for g in glass_parts {
      parts.push((g, Glass))
    }
    for r in roof_parts {
      parts.push((r, Paint))
    }
  }
  let (front, rear) = (length / 2.0, -length / 2.0)
  // where a ray from `from` along `dir` first meets the body, and the
  // surface's outward normal there
  let on_body = (from : @geometry.Vector, dir : @geometry.Vector, what : String) => {
    let hits = body.find_intersection_points(@geometry.Axis::new(from, dir))
    guard hits.length() > 0 else {
      raise PartError("\{what} would miss the body")
    }
    let mut best = hits[0]
    for h in hits {
      if (h.0 - from).length() < (best.0 - from).length() {
        best = h
      }
    }
    let n = best.1.normalized()
    (best.0, if n.dot(dir) > 0.0 { -n } else { n })
  }
  // where a ray from `from` inside the body, going along `dir`, leaves
  // it, and the surface's outward normal there
  let out_of_body = (
    from : @geometry.Vector,
    dir : @geometry.Vector,
    what : String,
  ) => {
    // a ray can slip through the surface numerically: nudge it and retry
    let mut ahead = []
    for nudge in [0.0, 0.37, -0.53] {
      if ahead.is_empty() {
        let start = from + v(0, 0, nudge)
        ahead = body
          .find_intersection_points(@geometry.Axis::new(start, dir))
          .filter(h => (h.0 - start).dot(dir) > 0.0)
      }
    }
    guard ahead.length() > 0 else {
      raise PartError("\{what} would miss the body")
    }
    let mut best = ahead[0]
    for h in ahead {
      if (h.0 - from).dot(dir) < (best.0 - from).dot(dir) {
        best = h
      }
    }
    let n = best.1.normalized()
    (best.0, if n.dot(dir) < 0.0 { -n } else { n })
  }
  // a strip hugging the body: rays from `centre`, turning through
  // `angles` in the horizontal plane (`dir` gives each one's direction),
  // leave the body at the height `level` gives; there a thin flat quad,
  // `tall` high along the surface and from `depth` inside it to `proud`
  // outside, is one section of a loft
  let strip = (
    centre : @geometry.Vector,
    angles : Array[Double],
    dir : (Double) -> @geometry.Vector,
    level : (Double) -> (Double, Double),
  ) => {
    let (proud, depth) = (0.8, 2.5)
    let sections : Array[&@topology.AnyShape] = []
    for a in angles {
      let (z, tall) = level(a)
      let (point, n) = out_of_body(v(centre.x, centre.y, z), dir(a), "a lamp")
      // up the surface: vertical, made square to the normal
      let up = (v(0, 0, 1) - n.multiply(n.z)).normalized().multiply(tall / 2.0)
      let (p0, p1) = (point - up, point + up)
      sections.push(
        @topology.Wire::make_polygon(
          [
            p0 + n.multiply(proud),
            p1 + n.multiply(proud),
            p1 - n.multiply(depth),
            p0 - n.multiply(depth),
          ],
          close=true,
        ),
      )
    }
    @topology.Shape::Solid(@topology.Solid::loft(sections))
  }
  let fan = (from : Double, to : Double, n : Int32) => {
    Array::makei(n, i => {
      from + (to - from) * i.to_double() / (n - 1).to_double()
    })
  }
  // slim headlamps wrapping round the front corners, rising as they go
  let lamp_z = bottom(0.96) + 0.68 * (belt(0.96) - bottom(0.96))
  // tail lamps wrapping round the rear corners, under the boot lip
  let tail_z = belt(0.03) - 0.07 * height
  for s in [-1.0, 1.0] {
    let head = strip(
      v(front - 0.07 * length, s * 0.2 * width, 0),
      fan(0.0, 72.0, 6),
      a => v(@math.cos(rad(a)), s * @math.sin(rad(a)), 0),
      a => {
        (
          lamp_z + 0.02 * height * a / 72.0,
          0.02 * height + 0.022 * height * @math.sin(@math.PI * a / 80.0),
        )
      },
    )
    parts.push((head, Lamp))
    let tail = strip(
      v(rear + 0.09 * length, s * 0.16 * width, 0),
      fan(0.0, 78.0, 6),
      a => v(-@math.cos(rad(a)), s * @math.sin(rad(a)), 0),
      a => {
        (
          tail_z,
          0.03 * height + 0.015 * height * @math.sin(@math.PI * a / 78.0),
        )
      },
    )
    parts.push((tail, TailLamp))
  }
  // a dark intake low across the nose
  let intake_z = bottom(0.99) + 0.25 * (belt(0.99) - bottom(0.99))
  let intake = strip(
    v(front - 0.04 * length, 0, 0),
    fan(-14.0, 14.0, 4),
    a => v(@math.cos(rad(a)), @math.sin(rad(a)), 0),
    _ => (intake_z, 0.044 * height),
  )
  parts.push((intake, Trim))
  // flush door handles, just proud of the doors
  let handle_z = belt(0.45) - 0.1 * height
  for t in [0.36, 0.56] {
    for s in [-1.0, 1.0] {
      let (point, n) = on_body(
        v((t - 0.5) * length, s * width, handle_z),
        v(0, -s, 0),
        "a door handle",
      )
      let (hl, hh) = (0.04 * length, 0.012 * height)
      parts.push(
        (
          Solid(
            @topology.Solid::make_box(
              hl,
              hh,
              2.5,
              plane=@geometry.Plane::new(
                origin=point - n.multiply(1.8) - v(hl / 2.0, 0, hh / 2.0),
                x_dir=v(1, 0, 0),
                z_dir=n,
              ),
            ),
          ),
          Trim,
        ),
      )
    }
  }
  // mirrors at the foot of the windscreen, standing out past the doors
  let mirror_t = roof_end + 0.75 * screen
  for s in [-1.0, 1.0] {
    let w = half_width(mirror_t)
    let (ml, mh) = (0.045 * length, 0.05 * height)
    let (inner, outer) = (0.8 * w, w + 0.07 * width)
    let mirror = @topology.Solid::make_box(
      ml,
      outer - inner,
      mh,
      plane=@geometry.Plane::new(
        origin=v(
          (mirror_t - 0.5) * length - ml / 2.0,
          if s > 0.0 {
            inner
          } else {
            -outer
          },
          belt(mirror_t) + 0.015 * height,
        ),
      ),
    )
    let round = 0.45 * @cmp.minimum(ml, mh)
    parts.push((Solid(mirror.fillet(round, mirror.edges().to_array())), Paint))
  }
  // the wheel arches: a cylinder into each side, leaving a wheel well
  let tyre_w = 0.13 * width
  let arches : Array[&@topology.AnyShape] = []
  for a in axle_t {
    let w = half_width(a)
    for s in [-1.0, 1.0] {
      let plane = @geometry.Plane::new(
        origin=v((a - 0.5) * length, s * (w - tyre_w - 6.0), wheel),
        x_dir=v(1, 0, 0),
        z_dir=v(0, s, 0),
      )
      arches.push(
        @topology.Solid::make_cylinder(1.14 * wheel, tyre_w + 20.0, plane~),
      )
      // a dark liner at the back of the well, seen through the rims
      let liner = @topology.Solid::make_cylinder(wheel - 0.2, 1.0, plane~)
      parts.push((Solid(liner), Trim))
    }
  }
  parts.push((body.sub(arches), Paint))
  // one wheel, made at the origin facing +z, then placed four times
  let rim_r = 0.74 * wheel
  let profile = @topology.Face::new(
    @topology.Wire::make_polygon(
      [
        v(rim_r, 0, 0.04 * tyre_w),
        v(wheel - 0.1 * wheel, 0, 0),
        v(wheel, 0, 0.12 * tyre_w),
        v(wheel, 0, 0.88 * tyre_w),
        v(wheel - 0.1 * wheel, 0, tyre_w),
        v(rim_r, 0, 0.96 * tyre_w),
      ],
      close=true,
    ),
  )
  let tyre = @topology.Solid::revolve(profile, 360.0, @geometry.Axis::z())
  let disc = @topology.Solid::make_cylinder(rim_r, 0.9 * tyre_w)
  let holes : Array[&@topology.AnyShape] = []
  for i in 0..<5 {
    let a = 2.0 * @math.PI * i.to_double() / 5.0
    let c = 0.6 * rim_r
    holes.push(
      @topology.Solid::make_cylinder(
        0.24 * rim_r,
        tyre_w,
        plane=@geometry.Plane::new(
          origin=v(c * @math.cos(a), c * @math.sin(a), -1.0),
        ),
      ),
    )
  }
  // the face is dished, set back inside the rim's lip
  holes.push(
    @topology.Solid::make_cylinder(
      0.9 * rim_r,
      0.3 * tyre_w,
      plane=@geometry.Plane::new(origin=v(0, 0, 0.65 * tyre_w)),
    ),
  )
  let rim = disc.sub(holes)
  let cap = @topology.Solid::make_cylinder(0.2 * rim_r, 0.88 * tyre_w)
  let wheel_parts : Array[(@topology.Shape, Finish)] = [
    (Solid(tyre), Rubber),
    (rim, Alloy),
    (Solid(cap), Trim),
  ]
  for a in axle_t {
    let w = half_width(a)
    for s in [-1.0, 1.0] {
      for wp in wheel_parts {
        // turn the wheel's axis from +z to face outwards, then place it
        let turned = wp.0.rotate(
          @geometry.Axis::x(),
          if s > 0.0 {
            -90.0
          } else {
            90.0
          },
        )
        let placed = turned.translate(
          v((a - 0.5) * length, s * (w - tyre_w - 1.0), wheel),
        )
        parts.push((placed, wp.1))
      }
    }
  }
  parts
}
// end model
