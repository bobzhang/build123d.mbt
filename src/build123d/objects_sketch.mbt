// build123d's objects_sketch.py. Each object is a Sketch on the XY plane;
// `rotation` turns it about z (degrees) and `align` places its bounding
// box in x and y (None: as built).

///|
let center2 : (@enums.Align, @enums.Align) = (Center, Center)

///|
/// A circle, or a sector of one `arc_size` degrees round.
pub fn Circle::Circle(
  radius : Double,
  arc_size~ : Double = 360.0,
  align~ : (@enums.Align, @enums.Align)? = Some(center2),
) -> Circle raise {
  let face = if arc_size == 360.0 {
    @topology.Face::new(@topology.Wire::make_circle(radius))
  } else {
    @topology.Face::revolve(
      @topology.Edge::make_line(v3(radius, 0, 0), v3(0, 0, 0)),
      arc_size,
      @geometry.Axis::z(),
    )
  }
  { base: sketch_object(face, 0.0, align), }
}

///|
/// An ellipse.
pub fn Ellipse::Ellipse(
  x_radius : Double,
  y_radius : Double,
  rotation~ : Double = 0.0,
  align~ : (@enums.Align, @enums.Align)? = Some(center2),
) -> Ellipse raise {
  let face = @topology.Face::new(
    @topology.Wire::make_ellipse(x_radius, y_radius),
  )
  { base: sketch_object(face, rotation, align), }
}

///|
/// A polygon through `pts`, closed back to the first.
pub fn[P : VectorLike] Polygon::Polygon(
  pts : Array[P],
  rotation~ : Double = 0.0,
  align~ : (@enums.Align, @enums.Align)? = Some((NoAlign, NoAlign)),
) -> Polygon raise {
  let face = @topology.Face::new(@topology.Wire::make_polygon(vectors(pts)))
  { base: sketch_object(face, rotation, align), }
}

///|
/// A rectangle `width` (x) by `height` (y).
pub fn Rectangle::Rectangle(
  width : Double,
  height : Double,
  rotation~ : Double = 0.0,
  align~ : (@enums.Align, @enums.Align)? = Some(center2),
) -> Rectangle raise {
  {
    base: sketch_object(
      @topology.Face::make_rect(width, height),
      rotation,
      align,
    ),
  }
}

///|
/// A regular polygon of `side_count` sides; `radius` is that of the
/// circumscribed circle, or of the inscribed one when `major_radius` is
/// false.
pub fn RegularPolygon::RegularPolygon(
  radius : Double,
  side_count : Int32,
  major_radius~ : Bool = true,
  rotation~ : Double = 0.0,
  align~ : (@enums.Align, @enums.Align) = center2,
) -> RegularPolygon raise {
  if side_count < 3 {
    raise @geometry.ValueError(
      "RegularPolygon must have at least three sides, not \{side_count}",
    )
  }
  let n = side_count.to_double()
  let rad = if major_radius { radius } else { radius / @math.cos(@math.PI / n) }
  let pts = Array::makei(side_count + 1, i => {
    let a = i.to_double() * 2.0 * @math.PI / n + deg(rotation)
    v3(rad * @math.cos(a), rad * @math.sin(a), 0)
  })
  let xs = pts.map(p => p.x)
  let ys = pts.map(p => p.y)
  let mins = v3(min_of(xs), min_of(ys), 0)
  let maxs = v3(max_of(xs), max_of(ys), 0)
  let offset = @geometry.to_align_offset(
    mins,
    maxs,
    [align.0, align.1],
    center=v3(0, 0, 0),
  )
  let face = @topology.Face::new(
    @topology.Wire::make_polygon(pts.map(p => p + offset)),
  )
  { base: sketch_object(face, 0.0, None), }
}

///|
fn min_of(xs : Array[Double]) -> Double {
  xs.fold(init=xs[0], (a, b) => if b < a { b } else { a })
}

///|
fn max_of(xs : Array[Double]) -> Double {
  xs.fold(init=xs[0], (a, b) => if b > a { b } else { a })
}

///|
/// A trapezoid `width` wide at the base and `height` tall, its sides at
/// `left_side_angle` and `right_side_angle` degrees to the base.
pub fn Trapezoid::Trapezoid(
  width : Double,
  height : Double,
  left_side_angle : Double,
  right_side_angle? : Double,
  rotation~ : Double = 0.0,
  align~ : (@enums.Align, @enums.Align)? = Some(center2),
) -> Trapezoid raise {
  let right_side_angle = match right_side_angle {
    Some(a) if a != 0.0 => a
    _ => left_side_angle
  }
  let reduction = fn(angle : Double) {
    if angle == 90.0 {
      0.0
    } else {
      height / @math.tan(deg(angle))
    }
  }
  let reduction_left = reduction(left_side_angle)
  let reduction_right = reduction(right_side_angle)
  let mut top_left = width / 2.0
  let mut top_right = width / 2.0
  let mut bot_left = width / 2.0
  let mut bot_right = width / 2.0
  if reduction_left > 0.0 {
    top_left -= reduction_left
  } else {
    bot_left += reduction_left
  }
  if reduction_right > 0.0 {
    top_right -= reduction_right
  } else {
    bot_right += reduction_right
  }
  if bot_left + bot_right < 0.0 {
    raise @geometry.ValueError("Trapezoid bottom invalid - change angles")
  }
  if top_left + top_right < 0.0 {
    raise @geometry.ValueError("Trapezoid top invalid - change angles")
  }
  let pts = [
    v3(-bot_left, -height / 2.0, 0),
    v3(bot_right, -height / 2.0, 0),
    v3(top_right, height / 2.0, 0),
    v3(-top_left, height / 2.0, 0),
  ]
  pts.push(pts[0])
  let face = @topology.Face::new(@topology.Wire::make_polygon(pts))
  { base: sketch_object(face, rotation, align), }
}

///|
/// A triangle from one side length and two more of its sides `a`, `b`,
/// `c` and angles `A`, `B`, `C` (degrees; angle A is opposite side a).
/// Side a lies along x from the origin before centring.
pub fn Triangle::Triangle(
  a? : Double,
  b? : Double,
  c? : Double,
  a_angle? : Double,
  b_angle? : Double,
  c_angle? : Double,
  align? : (@enums.Align, @enums.Align),
  rotation~ : Double = 0.0,
) -> Triangle raise {
  let (ar, _br, cr, _, br_angle, _) = solve_triangle(
    a, b, c, a_angle, b_angle, c_angle,
  )
  let b_dir = v3(@math.cos(br_angle), @math.sin(br_angle), 0)
  let corners = [v3(0, 0, 0), v3(ar, 0, 0), b_dir.multiply(cr)]
  let centroid = (corners[0] + corners[1] + corners[2]).divide(3.0)
  let face = @topology.Face::new(
    @topology.Wire::make_polygon(corners.map(p => p - centroid)),
  )
  { base: sketch_object(face, rotation, align), }
}

///|
/// Solve a triangle from three of its sides and angles (radians out),
/// as the trianglesolver package build123d uses: SSS, SAS, ASA and AAS;
/// the ambiguous SSA case is refused.
fn solve_triangle(
  a : Double?,
  b : Double?,
  c : Double?,
  a_deg : Double?,
  b_deg : Double?,
  c_deg : Double?,
) -> (Double, Double, Double, Double, Double, Double) raise {
  let sides = [a, b, c]
  let angles = [a_deg, b_deg, c_deg].map(x => x.map(deg))
  let n_sides = sides.filter(x => x is Some(_)).length()
  let n_angles = angles.filter(x => x is Some(_)).length()
  if n_sides == 0 || n_sides + n_angles != 3 {
    raise @geometry.ValueError(
      "One length and two other values must be provided",
    )
  }
  if sides.iter().any(x => x is Some(v) && !(v > 0.0)) {
    raise @geometry.ValueError("Triangle sides must be positive")
  }
  if [a_deg, b_deg, c_deg]
    .iter()
    .any(x => x is Some(v) && !(v > 0.0 && v < 180.0)) {
    raise @geometry.ValueError(
      "Triangle angles must be between 0 and 180 degrees",
    )
  }
  let s = sides.map(x => x.unwrap_or(0.0))
  let t = angles.map(x => x.unwrap_or(0.0))
  let pi = @math.PI
  // the angle opposite side i, from all three sides (the cosine kept in
  // [-1, 1] against rounding on a thin triangle)
  let opposite = fn(i : Int32) {
    let x = s[i]
    let y = s[(i + 1) % 3]
    let z = s[(i + 2) % 3]
    let cosine = (y * y + z * z - x * x) / (2.0 * y * z)
    @math.acos(@cmp.maximum(-1.0, @cmp.minimum(1.0, cosine)))
  }
  if n_sides == 3 {
    for i in 0..<3 {
      if s[i] >= s[(i + 1) % 3] + s[(i + 2) % 3] {
        raise @geometry.ValueError("Those sides do not make a triangle")
      }
    }
    for i in 0..<3 {
      t[i] = opposite(i)
    }
  } else if n_sides == 2 {
    let missing = sides.search_by(x => x is None).unwrap()
    guard angles[missing] is Some(included) else {
      raise @geometry.ValueError(
        "Two sides and an angle not between them have two solutions",
      )
    }
    let y = s[(missing + 1) % 3]
    let z = s[(missing + 2) % 3]
    s[missing] = (y * y + z * z - 2.0 * y * z * @math.cos(included)).sqrt()
    for i in 0..<3 {
      t[i] = opposite(i)
    }
  } else {
    let unknown = angles.search_by(x => x is None).unwrap()
    t[unknown] = pi - (t[0] + t[1] + t[2])
    if t[unknown] <= 0.0 {
      raise @geometry.ValueError("Those angles do not make a triangle")
    }
    let known = sides.search_by(x => x is Some(_)).unwrap()
    let ratio = s[known] / @math.sin(t[known])
    for i in 0..<3 {
      s[i] = ratio * @math.sin(t[i])
    }
  }
  (s[0], s[1], s[2], t[0], t[1], t[2])
}

///|
/// A superellipse |x/a|^n + |y/b|^n = 1, `width` by `height`, of the given
/// `order`; drawn with splines through `point_count` points a quadrant.
pub fn Superellipse::Superellipse(
  width : Double,
  height : Double,
  order~ : Double = 4.0,
  point_count~ : Int32 = 16,
  rotation~ : Double = 0.0,
  align~ : (@enums.Align, @enums.Align)? = Some(center2),
) -> Superellipse raise {
  if order <= 0.0 {
    raise @geometry.ValueError("Order must be greater than zero.")
  }
  let top_right = if order == 1.0 {
    @topology.Edge::make_line(v3(width / 2.0, 0, 0), v3(0, height / 2.0, 0))
  } else if order == 2.0 {
    @topology.Edge::make_ellipse(
      width / 2.0,
      height / 2.0,
      start_angle=0.0,
      end_angle=90.0,
    )
  } else {
    let pts = [v3(width / 2.0, 0, 0)]
    for i in 1..<(point_count - 1) {
      let t = i.to_double() * @math.PI / point_count.to_double() / 2.0
      let ct = @math.cos(t)
      let st = @math.sin(t)
      let x = @math.pow(ct.abs(), 2.0 / order) * width * sign(ct) / 2.0
      let y = @math.pow(st.abs(), 2.0 / order) * height * sign(st) / 2.0
      pts.push(v3(x, y, 0))
    }
    pts.push(v3(0, height / 2.0, 0))
    @topology.Edge::make_spline(pts)
  }
  let top_left = top_right.mirror(mirror_plane=@geometry.Plane::yz())
  let edges = [
    top_right,
    top_left,
    top_left.mirror(mirror_plane=@geometry.Plane::xz()),
    top_right.mirror(mirror_plane=@geometry.Plane::xz()),
  ]
  let face = @topology.Face::new(@topology.Wire::new(edges))
  { base: sketch_object(face, rotation, align), }
}

///|
fn sign(x : Double) -> Double {
  if x < 0.0 {
    -1.0
  } else {
    1.0
  }
}

///|
/// A rectangle with its corners rounded to `radius`.
pub fn RectangleRounded::RectangleRounded(
  width : Double,
  height : Double,
  radius : Double,
  rotation~ : Double = 0.0,
  align~ : (@enums.Align, @enums.Align)? = Some(center2),
) -> RectangleRounded raise {
  if width <= 2.0 * radius || height <= 2.0 * radius {
    raise @geometry.ValueError("width and height must be > 2*radius")
  }
  let face = @topology.Face::make_rect(width, height)
  let face = face.fillet_2d(radius, face.vertices().to_array())
  { base: sketch_object(face, rotation, align), }
}

///|
/// A slot around `curve` (an Edge or Wire), `height` wide.
pub fn SlotCurve::SlotCurve(
  curve : &@topology.AnyShape,
  height : Double,
  rotation~ : Double = 0.0,
) -> SlotCurve raise {
  let wire = match shape(curve) {
    Wire(w) => w
    other => @topology.Wire::new(other.edges().to_array())
  }
  let outline = wire.offset_2d(height / 2.0)
  let face = @topology.Face::new(outline.wires()[0])
  { base: sketch_object(face, rotation, None), }
}

///|
/// build123d's deprecated `SlotArc`: a SlotCurve round an arc.
pub fn SlotArc::SlotArc(
  arc : &@topology.AnyShape,
  height : Double,
  rotation~ : Double = 0.0,
) -> SlotArc raise {
  { base: SlotCurve::SlotCurve(arc, height, rotation~).sketch(), }
}

///|
/// A slot centred on `center` reaching to `point` at one end.
pub fn[P : VectorLike] SlotCenterPoint::SlotCenterPoint(
  center : P,
  point : P,
  height : Double,
  rotation~ : Double = 0.0,
) -> SlotCenterPoint raise {
  let c = center.to_vector()
  let p = point.to_vector()
  let half = p - c
  if half.length() <= 0.0 {
    raise @geometry.ValueError(
      "Distance between center and point must be greater than 0 Got: distance = \{half.length()} (computed)",
    )
  }
  let wire = @topology.Wire::new([
    @topology.Edge::make_line(p, c),
    @topology.Edge::make_line(c, c - half),
  ])
  let face = @topology.Face::new(wire.offset_2d(height / 2.0).wires()[0])
  { base: sketch_object(face, rotation, None), }
}

///|
/// A slot whose end centres are `center_separation` apart.
pub fn SlotCenterToCenter::SlotCenterToCenter(
  center_separation : Double,
  height : Double,
  rotation~ : Double = 0.0,
) -> SlotCenterToCenter raise {
  if center_separation < 0.0 {
    raise @geometry.ValueError(
      "Requires center_separation > 0. Got: center_separation=\{center_separation}",
    )
  }
  let face = if center_separation > 0.0 {
    slot_face(center_separation / 2.0, height)
  } else {
    Circle::Circle(height / 2.0).faces()[0]
  }
  { base: sketch_object(face, rotation, None), }
}

///|
/// A slot `width` long overall and `height` wide.
pub fn SlotOverall::SlotOverall(
  width : Double,
  height : Double,
  rotation~ : Double = 0.0,
  align~ : (@enums.Align, @enums.Align)? = Some(center2),
) -> SlotOverall raise {
  if width < height {
    raise @geometry.ValueError(
      "Slot requires that width > height. Got: width=\{width}, height=\{height}",
    )
  }
  let face = if width > height {
    slot_face(width / 2.0 - height / 2.0, height)
  } else {
    Circle::Circle(width / 2.0).faces()[0]
  }
  { base: sketch_object(face, rotation, align), }
}

///|
/// A slot round the line from -half to +half along x.
fn slot_face(half : Double, height : Double) -> @topology.Face raise {
  let wire = @topology.Wire::new([
    @topology.Edge::make_line(v3(-half, 0, 0), v3(0, 0, 0)),
    @topology.Edge::make_line(v3(0, 0, 0), v3(half, 0, 0)),
  ])
  @topology.Face::new(wire.offset_2d(height / 2.0).wires()[0])
}
