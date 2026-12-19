// The gallery's models. Each takes the page's parameters, in the order
// spec/spec.mbt lists them with their ranges and defaults, and returns the
// part. web/build.mbtx copies the code between each `// model:` marker and
// the next `// end model` into the page, so what the page shows is exactly
// what runs.

///|
fn v(x : Double, y : Double, z : Double) -> @geometry.Vector {
  @geometry.Vector::new(x, y, z)
}

///|
fn deg(radians : Double) -> Double {
  radians * 180.0 / @math.PI
}

///|
fn rad(degrees : Double) -> Double {
  degrees * @math.PI / 180.0
}

///|
fn shapes(items : Array[&@topology.AnyShape]) -> Array[&@topology.AnyShape] {
  items
}

///|
fn gcd(a : Int32, b : Int32) -> Int32 {
  if b == 0 {
    a
  } else {
    gcd(b, a % b)
  }
}

// model: plate

///|
/// build123d's classic: a plate with two holes, filleted top edges and a
/// boss. Shows booleans, edge selection and fillets.
fn plate(p : Array[Double]) -> @topology.Shape raise {
  let (length, width, thickness) = (p[0], p[1], p[2])
  let (hole_radius, fillet_radius) = (p[3], p[4])
  let (boss_radius, boss_height) = (p[5], p[6])
  let block = @topology.Solid::make_box(length, width, thickness).translate(
    v(-length / 2.0, -width / 2.0, -thickness / 2.0),
  )
  let mut part : @topology.Shape = Solid(block)
  if hole_radius > 0.0 {
    let hole = (x : Double) => {
      @topology.Solid::make_cylinder(hole_radius, 2.0 * thickness).translate(
        v(x, 0, -thickness),
      )
    }
    part = block.sub(shapes([hole(length / 4.0), hole(-length / 4.0)]))
  }
  if fillet_radius > 0.0 {
    guard part.to_solid() is Some(solid) else {
      raise PartError("the holes split the plate in two")
    }
    let top = solid.edges().group_by(axis=@geometry.Axis::z())[-1].to_array()
    part = Solid(
      solid.fillet(fillet_radius, top) catch {
        _ =>
          raise PartError(fillet_advice(solid, top, fillet_radius, thickness))
      },
    )
  }
  if boss_radius > 0.0 && boss_height > 0.0 {
    let boss = @topology.Solid::make_cylinder(boss_radius, boss_height).translate(
      v(0, 0, thickness / 2.0),
    )
    part = part.add(shapes([boss]))
  }
  part
}
// end model

// model: spring

///|
/// A coil spring: a circle swept along a helix. The Frenet frame keeps
/// the section square to the wire all the way round.
fn spring(p : Array[Double]) -> @topology.Shape raise {
  let (turns, pitch, coil_radius, wire_radius) = (p[0], p[1], p[2], p[3])
  if wire_radius >= coil_radius {
    raise PartError("the wire is thicker than the coil is wide")
  }
  // the gap between turns, measured square to the wire, which leans by the
  // helix angle: pitch * cos(angle)
  let circ = 2.0 * @math.PI * coil_radius
  let thick = 2.0 * wire_radius
  if pitch * circ / (circ * circ + pitch * pitch).sqrt() <= thick {
    let least = thick * circ / (circ * circ - thick * thick).sqrt()
    raise PartError(
      "the coils would touch: the wire (\{mm(thick)} thick) needs a pitch above \{mm(least)}",
    )
  }
  let helix = @topology.Edge::make_helix(pitch, pitch * turns, coil_radius)
  // the section starts square to the helix, which leaves (R, 0, 0) rising
  // along (0, 2πR, pitch)
  let start = @geometry.Plane::new(
    origin=v(coil_radius, 0, 0),
    z_dir=v(0, 2.0 * @math.PI * coil_radius, pitch),
  )
  let section = @topology.Face::new(
    @topology.Wire::make_circle(wire_radius, plane=start),
  )
  Solid(
    @topology.Solid::sweep(section, @topology.Wire::new([helix]), frame=Frenet),
  )
}
// end model

// model: gear

///|
/// An involute gear: each tooth flank is a spline through points of the
/// involute of the base circle. Spur gears are extruded, helical gears
/// extruded while turning, and herringbone gears lofted through turned
/// copies of the profile.
fn gear(p : Array[Double]) -> @topology.Shape raise {
  let teeth = p[0].to_int()
  let (module_, thickness, helix_angle, bore) = (p[1], p[2], p[3], p[4])
  let style = p[5].to_int() // 0 spur, 1 helical, 2 herringbone
  let pressure = rad(20.0)
  let pitch_r = module_ * teeth.to_double() / 2.0
  let base_r = pitch_r * @math.cos(pressure)
  let tip_r = pitch_r + module_
  let root_r = pitch_r - 1.25 * module_
  if bore >= root_r - module_ {
    raise PartError(
      "the bore must leave a rim under the teeth: keep it below \{mm(root_r - module_)}",
    )
  }
  let profile = gear_profile(teeth, base_r, tip_r, root_r, pressure)
  // the profile turns by this much over the gear's thickness
  let twist = deg(thickness * @math.tan(rad(helix_angle)) / pitch_r)
  let body : @topology.Shape = match style {
    0 =>
      Solid(
        @topology.Solid::extrude(
          @topology.Face::new(profile),
          v(0, 0, thickness),
        ),
      )
    1 =>
      // swept up the axis while turning: exact helical flanks
      Solid(
        @topology.Solid::extrude_linear_with_rotation(
          @topology.Face::new(profile),
          v(0, 0, 0),
          v(0, 0, thickness),
          twist,
        ),
      )
    _ => {
      // herringbone: turn one way to the middle, then back, through ruled
      // sections. The loft pairs each section with the nearest turn of the
      // next, so they turn by less than half a tooth (and 10 degrees) each.
      let step = @cmp.minimum(10.0, 0.45 * 360.0 / teeth.to_double())
      let count = 2 *
        @cmp.maximum(1, (0.5 * twist.abs() / step).ceil().to_int())
      let sections : Array[&@topology.AnyShape] = Array::makei(count + 1, i => {
        let t = i.to_double() / count.to_double()
        profile
        .rotate(@geometry.Axis::z(), @cmp.minimum(t, 1.0 - t) * twist)
        .translate(v(0, 0, t * thickness))
      })
      Solid(@topology.Solid::loft(sections, ruled=true))
    }
  }
  if bore <= 0.0 {
    return body
  }
  let hole = @topology.Solid::make_cylinder(bore, 3.0 * thickness).translate(
    v(0, 0, -thickness),
  )
  body.sub(shapes([hole]))
}
// end model

// model: gear

///|
/// The outline of an involute gear: per tooth, a root arc, the rising
/// flank, the tip arc and the falling flank.
fn gear_profile(
  teeth : Int32,
  base_r : Double,
  tip_r : Double,
  root_r : Double,
  pressure : Double,
) -> @topology.Wire raise {
  let z = teeth.to_double()
  let polar = (r : Double, a : Double) => {
    v(r * @math.cos(a), r * @math.sin(a), 0)
  }
  // half the tooth's angular width at the base circle
  let half = @math.PI / (2.0 * z) + (@math.tan(pressure) - pressure)
  let t_max = (tip_r / base_r * (tip_r / base_r) - 1.0).sqrt()
  let start_r = @cmp.maximum(base_r, root_r)
  let t_min = (start_r / base_r * (start_r / base_r) - 1.0).sqrt()
  let steps = 8
  let gap = 2.0 * @math.PI / z
  // per tooth: its edges from the root on one side to the root on the other
  let teeth_edges = []
  let ends = []
  for k in 0..<teeth {
    let centre = gap * k.to_double()
    let flank = (sign : Double) => {
      let points = []
      for i in 0..<=steps {
        let t = t_min + (t_max - t_min) * i.to_double() / steps.to_double()
        let r = base_r * (1.0 + t * t).sqrt()
        points.push(polar(r, centre + sign * (half - (t - @math.atan(t)))))
      }
      points
    }
    let left = flank(-1.0)
    let right = flank(1.0).rev()
    let edges = []
    let mut first = left[0]
    let mut last = right[steps]
    if root_r < base_r {
      // a radial line from the root up to where the involute starts
      first = polar(root_r, centre - half)
      last = polar(root_r, centre + half)
      edges.push(@topology.Edge::make_line(first, left[0]))
    }
    edges.push(@topology.Edge::make_spline(left))
    edges.push(
      @topology.Edge::make_three_point_arc(
        left[steps],
        polar(tip_r, centre),
        right[0],
      ),
    )
    edges.push(@topology.Edge::make_spline(right))
    if root_r < base_r {
      edges.push(@topology.Edge::make_line(right[steps], last))
    }
    teeth_edges.push(edges)
    ends.push((first, last, centre))
  }
  let edges = []
  for k in 0..<teeth {
    edges.append(teeth_edges[k])
    // the root arc to the next tooth
    let (_, last, centre) = ends[k]
    let (next, _, _) = ends[(k + 1) % teeth]
    edges.push(
      @topology.Edge::make_three_point_arc(
        last,
        polar(root_r, centre + gap / 2.0),
        next,
      ),
    )
  }
  @topology.Wire::new(edges)
}
// end model

// model: tower

///|
/// A twisted tower: a loft through regular polygons that turn, taper and
/// bulge on the way up, hollowed by a second loft inside it.
fn tower(p : Array[Double]) -> @topology.Shape raise {
  let sides = p[0].to_int()
  let (radius, height, twist, taper, bulge, wall) = (
    p[1],
    p[2],
    p[3],
    p[4],
    p[5],
    p[6],
  )
  let levels = 8
  let level = (t : Double, inset : Double, z : Double) => {
    let r = radius * (1.0 + bulge * @math.sin(@math.PI * t)) * (1.0 - taper * t) -
      inset
    let turn = rad(twist * t)
    let corners = []
    for i in 0..<sides {
      let a = turn + 2.0 * @math.PI * i.to_double() / sides.to_double()
      corners.push(v(r * @math.cos(a), r * @math.sin(a), z))
    }
    @topology.Wire::make_polygon(corners)
  }
  let outer : Array[&@topology.AnyShape] = []
  for i in 0..<=levels {
    let t = i.to_double() / levels.to_double()
    outer.push(level(t, 0.0, t * height))
  }
  let body = @topology.Solid::loft(outer)
  if wall <= 0.0 {
    return Solid(body)
  }
  let thinnest = radius *
    (1.0 - taper) *
    @cmp.minimum(1.0, 1.0 + bulge) *
    @math.cos(@math.PI / sides.to_double())
  if wall >= thinnest {
    raise PartError(
      "the wall is thicker than the tower: keep it below \{mm(thinnest)}",
    )
  }
  // the inside follows the outside, from the floor to past the top: levels
  // spread over that height, each inset from the outside at its own height
  let inner : Array[&@topology.AnyShape] = []
  for i in 0..<=levels {
    let z = wall + (height + 1.0 - wall) * i.to_double() / levels.to_double()
    inner.push(level(@cmp.minimum(z / height, 1.0), wall, z))
  }
  body.sub(shapes([@topology.Solid::loft(inner)]))
}
// end model

// model: vase

///|
/// A vase turned from a spline profile, hollowed by a second revolution
/// a wall's thickness inside the first.
fn vase(p : Array[Double]) -> @topology.Shape raise {
  let (height, foot, belly, neck, lip, wall) = (
    p[0],
    p[1],
    p[2],
    p[3],
    p[4],
    p[5],
  )
  let narrowest = @cmp.minimum(@cmp.minimum(neck, foot), lip)
  if wall * 2.0 >= narrowest {
    raise PartError(
      "the wall is too thick for the narrowest part (\{mm(narrowest)}): keep it below \{mm(narrowest / 2.0)}",
    )
  }
  // (radius, height) points of the outside, foot to lip
  let outline = [
    (foot, 0.0),
    (belly, 0.35 * height),
    (neck, 0.8 * height),
    (lip, height),
  ]
  let solid_of = (inset : Double, bottom : Double, top : Double) => {
    let points = outline.map(rz => v(rz.0 - inset, 0, rz.1))
    points[0] = v(foot - inset, 0, bottom)
    points[points.length() - 1] = v(lip - inset, 0, top)
    let side = @topology.Edge::make_spline(points)
    let profile = @topology.Wire::new([
      @topology.Edge::make_line(v(0, 0, bottom), points[0]),
      side,
      @topology.Edge::make_line(points[points.length() - 1], v(0, 0, top)),
      @topology.Edge::make_line(v(0, 0, top), v(0, 0, bottom)),
    ])
    @topology.Solid::revolve(
      @topology.Face::new(profile),
      360.0,
      @geometry.Axis::z(),
    )
  }
  let outside = solid_of(0.0, 0.0, height)
  if wall <= 0.0 {
    return Solid(outside)
  }
  outside.sub(shapes([solid_of(wall, wall, height + 1.0)]))
}
// end model

// model: knot

///|
/// A (p, q) torus knot: a curve that winds p times around the axis and
/// q times through the hole, made into a tube by lofting through circles
/// placed along it.
fn knot(p : Array[Double]) -> @topology.Shape raise {
  let (wind, loop_) = (p[0].to_int(), p[1].to_int())
  let (major, minor, tube) = (p[2], p[3], p[4])
  if gcd(wind, loop_) != 1 {
    let mut q = loop_ + 1
    while gcd(wind, q) != 1 {
      q += 1
    }
    raise PartError(
      "p and q must have no common factor, or the curve closes early: try \{wind} and \{q}",
    )
  }
  if tube >= minor {
    raise PartError("the tube is wider than the knot's loops")
  }
  if minor >= major {
    raise PartError(
      "the loops would cross the axis: keep the minor radius below the major radius (\{mm(major)})",
    )
  }
  // the q passes nearest the axis lie on a circle of radius major - minor,
  // spaced evenly round it
  let gap = if loop_ > 1 {
    (major - minor) * @math.sin(@math.PI / loop_.to_double())
  } else {
    major - minor
  }
  if tube >= gap {
    raise PartError(
      "the tube would run into itself where the loops pass the axis: keep it below \{mm(gap)}",
    )
  }
  let at = (phi : Double) => {
    let r = major + minor * @math.cos(loop_.to_double() * phi)
    v(
      r * @math.cos(wind.to_double() * phi),
      r * @math.sin(wind.to_double() * phi),
      minor * @math.sin(loop_.to_double() * phi),
    )
  }
  let step = 1.0e-4
  let tangent = (phi : Double) => at(phi + step) - at(phi - step)
  // circles square to the curve, lofted: each circle's x direction is the
  // last one made square to the new tangent, so the tube doesn't twist.
  // Two halves, as a loft closed on itself has no free ends to start from.
  let count = 6 * @cmp.maximum(wind, loop_)
  let half = (from : Double) => {
    let sections : Array[&@topology.AnyShape] = []
    let mut x = v(0, 0, 1)
    for i in 0..<=count {
      let phi = from + @math.PI * i.to_double() / count.to_double()
      let t = tangent(phi)
      x = (x - t.multiply(x.dot(t) / t.dot(t))).normalized()
      let plane = @geometry.Plane::new(origin=at(phi), x_dir=x, z_dir=t)
      sections.push(@topology.Wire::make_circle(tube, plane~))
    }
    @topology.Solid::loft(sections)
  }
  Compound(@topology.Compound::new([half(0.0), half(@math.PI)]))
}
// end model

// model: elbow

///|
/// A pipe elbow with bolted flanges: a ring swept along a straight, a bend
/// and a straight, and a flange extruded square to each end.
fn elbow(p : Array[Double]) -> @topology.Shape raise {
  let (radius, wall, bend_radius, bend, straight) = (
    p[0],
    p[1],
    p[2],
    p[3],
    p[4],
  )
  let bolts = p[5].to_int()
  if wall >= radius {
    raise PartError("the wall is thicker than the pipe")
  }
  if bend_radius <= radius {
    raise PartError(
      "the bend is tighter than the pipe: raise the bend radius above \{mm(radius)}",
    )
  }
  // the bend turns from +z towards +x about a centre at (R, 0, straight)
  let a = rad(bend)
  let arc_at = (t : Double) => {
    v(
      bend_radius - bend_radius * @math.cos(t),
      0,
      straight + bend_radius * @math.sin(t),
    )
  }
  let end_dir = v(@math.sin(a), 0, @math.cos(a))
  let edges = [@topology.Edge::make_line(v(0, 0, 0), v(0, 0, straight))]
  if bend > 0.0 {
    edges.push(
      @topology.Edge::make_three_point_arc(
        arc_at(0.0),
        arc_at(a / 2.0),
        arc_at(a),
      ),
    )
  }
  let end = arc_at(a) + end_dir.multiply(straight)
  edges.push(@topology.Edge::make_line(arc_at(a), end))
  let path = @topology.Wire::new(edges)
  let ring = @topology.Face::new(@topology.Wire::make_circle(radius), inner_wires=[
    @topology.Wire::make_circle(radius - wall),
  ])
  let pipe = @topology.Solid::sweep(ring, path)
  let flange = (plane : @geometry.Plane) => {
    let outer = radius * 2.2
    let holes = [@topology.Wire::make_circle(radius - wall, plane~)]
    for i in 0..<bolts {
      let b = 2.0 * @math.PI * i.to_double() / bolts.to_double()
      let at = plane.shift_origin_local(
        1.6 * radius * @math.cos(b),
        1.6 * radius * @math.sin(b),
      )
      holes.push(@topology.Wire::make_circle(radius * 0.18, plane=at))
    }
    let face = @topology.Face::new(
      @topology.Wire::make_circle(outer, plane~),
      inner_wires=holes,
    )
    @topology.Solid::extrude(face, plane.z_dir.multiply(radius * 0.5))
  }
  let start = @geometry.Plane::new(origin=v(0, 0, 0), z_dir=v(0, 0, 1))
  let finish = @geometry.Plane::new(origin=end, z_dir=end_dir.multiply(-1.0))
  pipe.add(shapes([flange(start), flange(finish)]))
}
// end model

///|
/// The models in the page's order.
fn build_model(index : Int32, p : Array[Double]) -> @topology.Shape raise {
  match index {
    0 => plate(p)
    1 => spring(p)
    2 => gear(p)
    3 => tower(p)
    4 => vase(p)
    5 => knot(p)
    6 => elbow(p)
    _ => raise PartError("no model \{index}")
  }
}
