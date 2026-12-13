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
}

///|
fn Finish::index(self : Finish) -> Int {
  match self {
    Paint => 0
    Glass => 1
    Rubber => 2
    Chrome => 3
    Lamp => 4
    TailLamp => 5
    Trim => 6
  }
}

// model: car
///|
/// A car body lofted through cross-sections along its length, cut by a
/// plane into glass and paint. Boxes cut lamps, grille and bumpers out
/// of the body and the same boxes intersected with it give the parts that
/// fill those cuts. Cylinders cut the wheel arches; the wheels are
/// revolved tyres, rims with a ring of holes, and hubs.
fn car(p : Array[Double]) -> Array[(@topology.Shape, Finish)] raise {
  let (length, width, height) = (p[0], p[1], p[2])
  let (cabin, shift, wheel) = (p[3], p[4], p[5])
  let style = p[6].to_int() // 0 coupe, 1 saloon, 2 hatchback
  let spoiler = p[7] >= 0.5
  let clearance = 0.32 * wheel
  // the beltline (where the glass starts) clears the wheel tops
  let belt_base = @cmp.maximum(2.0 * wheel + 0.11 * height, 0.55 * height)
  let crown = 0.05 * (belt_base - clearance)
  if height < belt_base + 0.22 * height {
    raise PartError(
      "the roof needs to sit higher above the wheels: raise the height to \{mm((belt_base + 0.22 * height) + 1.0)} or use smaller wheels",
    )
  }
  // each arch spans this much of the length either side of its axle
  let arch = 1.9 * wheel / length
  if arch > 0.17 {
    raise PartError(
      "wheels of radius \{mm(wheel)} don't fit a car \{mm(length)} long; the largest that fit are about \{mm(0.17 / 1.9 * length)}",
    )
  }
  // t runs from the rear bumper (0) to the nose (1)
  let roof_start = 0.47 + shift - cabin / 2.0 // where the roof begins, at the back
  let roof_end = 0.47 + shift + cabin / 2.0
  let screen = 0.16 // length of the windscreen's slope
  let rear_glass = match style {
    0 => 0.2 // a long fastback
    1 => 0.11 // a notchback, with a boot behind
    _ => 0.035 // a hatchback's near-vertical tailgate
  }
  let roof_start = if style == 2 {
    @cmp.maximum(roof_start - 0.12, 0.09)
  } else {
    roof_start
  }
  if roof_start - rear_glass < 0.04 || roof_end + screen > 0.9 {
    raise PartError(
      "the cabin doesn't fit between the bumpers: shorten it or move it back to the middle",
    )
  }
  let smooth = (a : Double, b : Double, t : Double) => {
    let s = @cmp.minimum(@cmp.maximum((t - a) / (b - a), 0.0), 1.0)
    s * s * (3.0 - 2.0 * s)
  }
  let end_round = (t : Double) => {
    let d = @cmp.maximum(1.0 - @cmp.minimum(t, 1.0 - t) / 0.08, 0.0)
    d * d
  }
  let half_width = (t : Double) => width / 2.0 *
    (0.84 + 0.16 * @math.pow(@math.sin(@math.PI * t), 0.4))
  let axle_t = [0.2, 0.8]
  // the underside, lifted over each wheel in a round arch
  let bottom = (t : Double) => {
    let mut z = clearance + 0.5 * wheel * end_round(t)
    for a in axle_t {
      let u = (t - a) / arch
      if u.abs() < 1.0 {
        // a bell that leaves the sill smoothly and clears the tyre
        let bell = 1.0 - u * u
        z = @cmp.maximum(z, clearance + (2.13 * wheel - clearance) * bell * bell.sqrt())
      }
    }
    z
  }
  let belt = (t : Double) => belt_base *
    (1.0 - 0.07 * t) *
    (1.0 - 0.22 * end_round(t))
  // how far the cabin rises at t: 0 over the bonnet and boot, 1 under the roof
  let rise = (t : Double) => smooth(roof_start - rear_glass, roof_start, t) *
    (1.0 - smooth(roof_end, roof_end + screen, t))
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
  // the body below the glass, with a crowned top
  let body_section = (t : Double) => {
    let (w, zb, zt) = (half_width(t), bottom(t), belt(t))
    let side = zt - zb
    loop_((t - 0.5) * length, [
      (0.0, zb),
      (0.75 * w, zb),
      (w, zb + 0.3 * side),
      (w, zb + 0.75 * side),
      (0.9 * w, zt),
      (0.0, zt + crown),
    ])
  }
  // the cabin: its foot sunk into the body; where it doesn't rise it
  // stays under the body's surface
  let cabin_section = (t : Double) => {
    let (w, zt, r) = (half_width(t), belt(t), rise(t))
    let top = zt - 0.3 * crown + (height - zt + 0.3 * crown) * r
    // the glass leans in towards the roof
    let glass_w = w * (0.86 - 0.24 * r)
    // the foot stays inside the body, clear of the wheel arches
    let foot = @cmp.maximum(zt - 0.035 * height, 2.13 * wheel + 0.5)
    loop_((t - 0.5) * length, [
      (0.0, foot),
      (0.85 * w, foot),
      (glass_w, zt + 0.5 * (top - zt)),
      (0.62 * glass_w, top - 0.02 * height * r),
      (0.0, top),
    ])
  }
  // stations close together over the arches, so the loft follows them
  let body_stations = [0.0, 0.03]
  for a in axle_t {
    for u in [-1.0, -0.6, -0.3, 0.0, 0.3, 0.6, 1.0] {
      body_stations.push(a + u * arch)
    }
    if a < 0.5 {
      // the sill between the arches, held flat
      let (s0, s1) = (a + arch, 0.8 - arch)
      for k in [0.25, 0.5, 0.75] {
        body_stations.push(s0 + (s1 - s0) * k)
      }
    }
  }
  body_stations.push(0.97)
  body_stations.push(1.0)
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
    body_stations.map(t => body_section(t) as &@topology.AnyShape),
  )
  let cabin = @topology.Shape::Solid(
    @topology.Solid::loft(cabin_stations.map(t => cabin_section(t) as &@topology.AnyShape)),
  )
  let parts : Array[(@topology.Shape, Finish)] = []
  // a roof panel over the glass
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
  let cut_z = belt(0.0) + crown
  let (front, rear) = (length / 2.0, -length / 2.0)
  // where a ray from `from` along `dir` first meets the body, and the
  // surface's outward normal there
  let on_body = (from : @geometry.Vector, dir : @geometry.Vector) => {
    let hits = body.find_intersection_points(@geometry.Axis::new(from, dir))
    guard hits.length() > 0 else { raise PartError("a lamp missed the body") }
    let mut best = hits[0]
    for h in hits {
      if (h.0 - from).length() < (best.0 - from).length() {
        best = h
      }
    }
    let n = best.1.normalized()
    (best.0, if n.dot(dir) > 0.0 { -n } else { n })
  }
  // a part set into the body at a surface point: `depth` deep, `proud`
  // of it, square to the normal
  let set_in = (at : (@geometry.Vector, @geometry.Vector), depth : Double) => {
    let (point, n) = at
    @geometry.Plane::new(origin=point - n.multiply(depth), x_dir=v(0, 0, 1).cross(n), z_dir=n)
  }
  let lamp_r = 0.07 * width
  let tail_t = 0.03
  for s in [-1.0, 1.0] {
    // round headlamps in a chrome ring
    let z = bottom(0.97) + 0.62 * (belt(0.97) - bottom(0.97))
    let at = on_body(v(front + 50.0, s * 0.3 * width, z), v(-1, 0, 0))
    parts.push(
      (Solid(@topology.Solid::make_cylinder(lamp_r, 6.0, plane=set_in(at, 4.0))), Lamp),
    )
    parts.push(
      (
        Solid(@topology.Solid::make_cylinder(lamp_r + 2.5, 5.0, plane=set_in(at, 4.0))),
        Chrome,
      ),
    )
    // tail lamps: wide lenses on the tail
    let z = bottom(tail_t) + 0.6 * (belt(tail_t) - bottom(tail_t))
    let (point, n) = on_body(v(rear - 50.0, s * 0.27 * width, z), v(1, 0, 0))
    let across = v(0, 0, 1).cross(n).normalized()
    let up = n.cross(across)
    let (lw, lh) = (0.2 * width, 0.055 * height)
    let corner = point - n.multiply(4.0) - across.multiply(lw / 2.0) - up.multiply(lh / 2.0)
    parts.push(
      (
        Solid(
          @topology.Solid::make_box(
            lw,
            lh,
            6.0,
            plane=@geometry.Plane::new(origin=corner, x_dir=across, z_dir=n),
          ),
        ),
        TailLamp,
      ),
    )
  }
  // a grille between the headlamps
  let z = bottom(0.985) + 0.3 * (belt(0.985) - bottom(0.985))
  let (point, n) = on_body(v(front + 50.0, 0, z), v(-1, 0, 0))
  let (gw, gh) = (0.3 * width, 0.07 * height)
  parts.push(
    (
      Solid(
        @topology.Solid::make_box(
          gw,
          gh,
          8.0,
          plane=@geometry.Plane::new(
            origin=point - n.multiply(6.0) - v(0, gw / 2.0, gh / 2.0),
            x_dir=v(0, 1, 0),
            z_dir=n,
          ),
        ),
      ),
      Trim,
    ),
  )
  // bumpers: bars with rounded ends across the nose and tail
  let bar_r = 0.032 * height
  for end in [(front, bottom(1.0)), (rear, bottom(0.0))] {
    let (x, zb) = end
    let half = 0.43 * width
    let z = zb + 0.6 * bar_r
    let bar = @topology.Solid::make_cylinder(
      bar_r,
      2.0 * half,
      plane=@geometry.Plane::new(origin=v(x, -half, z), x_dir=v(1, 0, 0), z_dir=v(0, 1, 0)),
    )
    parts.push((Solid(bar), Trim))
    for y in [-half, half] {
      parts.push(
        (Solid(@topology.Solid::make_sphere(bar_r, plane=@geometry.Plane::new(origin=v(x, y, z)))), Trim),
      )
    }
  }
  let axles = axle_t.map(a => (a - 0.5) * length)
  let tyre_w = 0.16 * width
  parts.push((Solid(body), Paint))
  // one wheel, made at the origin facing +y, then placed four times
  let rim_r = 0.66 * wheel
  let profile = @topology.Face::new(
    @topology.Wire::make_polygon(
      [
        v(rim_r, 0, 0),
        v(wheel - 0.12 * wheel, 0, 0),
        v(wheel, 0, 0.15 * tyre_w),
        v(wheel, 0, 0.85 * tyre_w),
        v(wheel - 0.12 * wheel, 0, tyre_w),
        v(rim_r, 0, tyre_w),
      ],
      close=true,
    ),
  )
  let tyre = @topology.Solid::revolve(profile, 360.0, @geometry.Axis::z())
  let disc = @topology.Solid::make_cylinder(rim_r, 0.8 * tyre_w)
  let holes : Array[&@topology.AnyShape] = []
  for i in 0..<5 {
    let a = 2.0 * @math.PI * i.to_double() / 5.0
    let c = 0.55 * rim_r
    holes.push(
      @topology.Solid::make_cylinder(
        0.2 * rim_r,
        tyre_w,
        plane=@geometry.Plane::new(origin=v(c * @math.cos(a), c * @math.sin(a), -1.0)),
      ),
    )
  }
  holes.push(
    @topology.Solid::make_cylinder(
      0.85 * rim_r,
      0.3 * tyre_w,
      plane=@geometry.Plane::new(origin=v(0, 0, 0.6 * tyre_w)),
    ),
  )
  let rim = disc.sub(holes)
  let hub = @topology.Solid::make_cylinder(
    0.22 * rim_r,
    0.85 * tyre_w,
    plane=@geometry.Plane::new(origin=v(0, 0, 0.0)),
  )
  let wheel_parts : Array[(@topology.Shape, Finish)] = [
    (Solid(tyre), Rubber),
    (rim, Chrome),
    (Solid(hub), Chrome),
  ]
  for x in axles {
    let w = half_width(if x < 0.0 { 0.2 } else { 0.8 })
    for s in [-1.0, 1.0] {
      for wp in wheel_parts {
        // turn the wheel's axis from +z to face outwards, then place it
        let turned = wp.0.rotate(@geometry.Axis::x(), if s > 0.0 { -90.0 } else { 90.0 })
        let placed = turned.translate(v(x, s * (w - tyre_w - 2.0), wheel))
        parts.push((placed, wp.1))
      }
    }
  }
  // mirrors at the foot of the windscreen
  let mirror_t = roof_end + 0.6 * screen
  let mirror_x = (mirror_t - 0.5) * length
  for s in [-1.0, 1.0] {
    let w = half_width(mirror_t)
    let y0 = if s > 0.0 { w - 6.0 } else { -w - 0.1 * width + 6.0 }
    let mirror = @topology.Solid::make_box(
      0.04 * length,
      0.1 * width,
      0.05 * height,
      plane=@geometry.Plane::new(origin=v(mirror_x, y0, cut_z)),
    )
    let round = 0.45 * @cmp.minimum(0.04 * length, 0.05 * height)
    parts.push((Solid(mirror.fillet(round, mirror.edges().to_array())), Paint))
  }
  // twin exhausts
  for y in [-0.25 * width, -0.15 * width] {
    let pipe = @topology.Solid::make_cylinder(
      0.035 * height,
      0.08 * length,
      plane=@geometry.Plane::new(
        origin=v(rear + 0.05 * length, y, bottom(0.0) + 0.05 * height),
        x_dir=v(0, 1, 0),
        z_dir=v(-1, 0, 0),
      ),
    )
    parts.push((Solid(pipe), Chrome))
  }
  if spoiler {
    // a wing on two posts over the tail
    let z = belt(0.03) + 0.12 * height
    let wing : @topology.Shape = Solid(
      @topology.Solid::make_box(
        0.08 * length,
        0.8 * width,
        0.025 * height,
        plane=@geometry.Plane::new(origin=v(rear + 0.01 * length, -0.4 * width, z)),
      ),
    )
    parts.push((wing.rotate(@geometry.Axis::new(v(rear, 0, z), v(0, 1, 0)), -8.0), Trim))
    for y in [-0.28 * width, 0.25 * width] {
      let post = @topology.Solid::make_box(
        0.03 * length,
        0.03 * width,
        z - belt(0.03) + 0.02 * height,
        plane=@geometry.Plane::new(origin=v(rear + 0.03 * length, y, belt(0.03) - 0.02 * height)),
      )
      parts.push((Solid(post), Trim))
    }
  }
  parts
}
// end model
