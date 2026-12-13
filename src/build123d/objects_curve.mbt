// build123d's objects_curve.py. Lines and arcs are Edges, Polyline a
// Wire. Where build123d also takes a shape to end an arc or line at
// (arc_size or length given as a shape), only the numeric form is here.

///|
/// A line from the first point to the second.
pub fn[P : VectorLike] Line::Line(start : P, end : P) -> Line raise {
  { base: @topology.Edge::make_line(start.to_vector(), end.to_vector()) }
}

///|
/// Lines through the points, joined into a wire; `close` adds the line
/// back to the first.
pub fn[P : VectorLike] Polyline::Polyline(
  pts : Array[P],
  close? : Bool = false,
) -> Polyline raise {
  if pts.length() < 2 {
    raise @geometry.ValueError("Polyline requires two or more pts")
  }
  let p = vectors(pts)
  let edges = Array::makei(p.length() - 1, i => (p[i], p[i + 1])).map(
    pair => @topology.Edge::make_line(pair.0, pair.1),
  )
  if close && (p[0] - p[p.length() - 1]).length() > 1.0e-5 {
    edges.push(@topology.Edge::make_line(p[p.length() - 1], p[0]))
  }
  { base: @topology.Wire::new(edges) }
}

///|
/// An arc through three points.
pub fn[P : VectorLike] ThreePointArc::ThreePointArc(
  start : P,
  middle : P,
  end : P,
) -> ThreePointArc raise {
  {
    base: @topology.Edge::make_three_point_arc(
      start.to_vector(),
      middle.to_vector(),
      end.to_vector(),
    ),
  }
}

///|
/// An arc about `center` of `radius`, from `start_angle` round
/// `arc_size` degrees (negative: clockwise).
pub fn[P : VectorLike] CenterArc::CenterArc(
  center : P,
  radius : Double,
  start_angle : Double,
  arc_size : Double,
) -> CenterArc raise {
  let direction : @enums.AngularDirection = if arc_size > 0.0 {
    CounterClockwise
  } else {
    Clockwise
  }
  // Python's % is a floored modulo (MoonBit's truncates): keep it in [0, 360)
  let rem = (arc_size + 360.0) % 360.0
  let normalized = if rem < 0.0 { rem + 360.0 } else { rem }
  let end_angle = start_angle + normalized
  let start_angle = if normalized == 360.0 { end_angle } else { start_angle }
  {
    base: @topology.Edge::make_circle(
      radius,
      plane=@geometry.Plane::new(origin=center.to_vector()),
      start_angle~,
      end_angle~,
      angular_direction=direction,
    ),
  }
}

///|
/// An elliptical arc about `center`, from `start_angle` round `arc_size`
/// degrees, the ellipse turned `rotation` degrees.
pub fn[P : VectorLike] EllipticalCenterArc::EllipticalCenterArc(
  center : P,
  x_radius : Double,
  y_radius : Double,
  start_angle? : Double = 0.0,
  arc_size? : Double = 90.0,
  rotation? : Double = 0.0,
) -> EllipticalCenterArc raise {
  let direction : @enums.AngularDirection = if arc_size >= 0.0 {
    CounterClockwise
  } else {
    Clockwise
  }
  let edge = @topology.Edge::make_ellipse(
    x_radius,
    y_radius,
    start_angle~,
    end_angle=start_angle + arc_size,
    angular_direction=direction,
  )
  {
    base: edge
      .rotate(@geometry.Axis::z(), rotation)
      .translate(center.to_vector()),
  }
}

///|
/// An arc from `start_point` to `end_point` whose middle is `sagitta` off
/// the chord (positive: to the left going from start to end).
pub fn[P : VectorLike] SagittaArc::SagittaArc(
  start_point : P,
  end_point : P,
  sagitta : Double,
) -> SagittaArc raise {
  let start = start_point.to_vector()
  let end = end_point.to_vector()
  let mid = (end + start).multiply(0.5)
  let offset = (end - start)
    .normalized()
    .multiply(sagitta.abs())
    .rotate(@geometry.Axis::z(), if sagitta > 0.0 { 90.0 } else { -90.0 })
  { base: @topology.Edge::make_three_point_arc(start, mid + offset, end) }
}

///|
/// An arc of `radius` from `start_point` to `end_point`; the shorter one
/// unless `short_sagitta` is false. A negative radius bends the other way.
pub fn[P : VectorLike] RadiusArc::RadiusArc(
  start_point : P,
  end_point : P,
  radius : Double,
  short_sagitta? : Bool = true,
) -> RadiusArc raise {
  let start = start_point.to_vector()
  let end = end_point.to_vector()
  let half = (end - start).length() / 2.0
  let d = radius * radius - half * half
  if d < 0.0 {
    raise @geometry.ValueError(
      "Arc radius is not large enough to reach the end point.",
    )
  }
  let sagitta = if short_sagitta {
    radius.abs() - d.sqrt()
  } else {
    -radius.abs() - d.sqrt()
  }
  let arc = SagittaArc::SagittaArc(
    start,
    end,
    if radius > 0.0 {
      sagitta
    } else {
      -sagitta
    },
  )
  { base: arc.as_edge() }
}

///|
/// An arc between two points, leaving the first (or, when
/// `tangent_from_first` is false, arriving at the last) along `tangent`.
pub fn[P : VectorLike, T : VectorLike] TangentArc::TangentArc(
  start : P,
  end : P,
  tangent~ : T,
  tangent_from_first? : Bool = true,
) -> TangentArc raise {
  let t = tangent.to_vector().normalized()
  let (a, b) = if tangent_from_first {
    (start.to_vector(), end.to_vector())
  } else {
    (end.to_vector(), start.to_vector())
  }
  { base: @topology.Edge::make_tangent_arc(a, t, b) }
}

///|
/// An arc leaving `start` along `tangent`, of `radius`, turning
/// `arc_size` degrees (positive: to the left).
pub fn[P : VectorLike, T : VectorLike] JernArc::JernArc(
  start : P,
  tangent : T,
  radius : Double,
  arc_size : Double,
) -> JernArc raise {
  let start = start.to_vector()
  let start_tangent = tangent.to_vector().normalized()
  let mut arc_normal = v3(0, 0, 1)
  if start_tangent.dot(arc_normal).abs() > @geometry.tolerance {
    arc_normal = start_tangent.cross(arc_normal)
    if arc_normal.length() <= @geometry.tolerance {
      arc_normal = start_tangent.cross(v3(1, 0, 0))
    }
    arc_normal = arc_normal.normalized()
  }
  let direction = if arc_size < 0.0 { -1.0 } else { 1.0 }
  let axis = @geometry.Axis::new(start, arc_normal)
  let center = start +
    start_tangent.rotate(axis, direction * 90.0).multiply(radius.abs())
  let end_of_arc = center + (start - center).rotate(axis, arc_size)
  let arc = if arc_size.abs() >= 360.0 {
    let plane = @geometry.Plane::new(
      origin=center,
      x_dir=start - center,
      z_dir=arc_normal,
    )
    // a counter-clockwise circle in the plane leaves its start along
    // z x x_dir; reverse it if that is against the tangent
    let leaving = arc_normal.cross((start - center).normalized())
    if leaving.dot(start_tangent) < 0.0 {
      @topology.Edge::make_circle(
        radius,
        plane~,
        angular_direction=Clockwise,
      )
    } else {
      @topology.Edge::make_circle(radius, plane~)
    }
  } else {
    @topology.Edge::make_tangent_arc(start, start_tangent, end_of_arc)
  }
  { base: arc }
}

///|
/// A line from `start`, `length` long at `angle` degrees from x (or along
/// `direction`); `length_mode` says whether the length is along the line
/// or its x or y extent.
pub fn[P : VectorLike] PolarLine::PolarLine(
  start : P,
  length : Double,
  angle? : Double,
  direction? : @geometry.Vector,
  length_mode? : @enums.LengthMode = Diagonal,
) -> PolarLine raise {
  let start = start.to_vector()
  let (dir, angle) = match (direction, angle) {
    (Some(d), _) => {
      let d = d.normalized()
      (d, v3(1, 0, 0).get_angle(d))
    }
    (None, Some(a)) => (v3(1, 0, 0).rotate(@geometry.Axis::z(), a), a)
    (None, None) =>
      raise @geometry.ValueError("Either angle or direction must be provided")
  }
  let scale = match length_mode {
    Diagonal => length
    Horizontal => (length / @math.cos(deg(angle))).abs()
    Vertical => (length / @math.sin(deg(angle))).abs()
  }
  { base: @topology.Edge::make_line(start, start + dir.multiply(scale)) }
}

///|
/// A spline through the points, optionally with tangents at the ends (or
/// at every point); `tangent_scalars` scale them.
pub fn[P : VectorLike] Spline::Spline(
  pts : Array[P],
  tangents? : Array[@geometry.Vector],
  tangent_scalars? : Array[Double],
  periodic? : Bool = false,
) -> Spline raise {
  let ts = match tangents {
    None => []
    Some(ts) => {
      let scalars = match tangent_scalars {
        Some(s) => s
        None => Array::make(ts.length(), 1.0)
      }
      // paired up as Python's zip does, to the shorter of the two lists
      let n = @cmp.minimum(ts.length(), scalars.length())
      Array::makei(n, i => ts[i].normalized().multiply(scalars[i]))
    }
  }
  {
    base: @topology.Edge::make_spline(
      vectors(pts),
      tangents=ts,
      periodic~,
      scale=tangent_scalars is None,
    ),
  }
}

///|
/// A Bezier curve on the control points, rational when `weights` are
/// given.
pub fn[P : VectorLike] Bezier::Bezier(
  points : Array[P],
  weights? : Array[Double] = [],
) -> Bezier raise {
  { base: @topology.Edge::make_bezier(vectors(points), weights~) }
}

///|
/// A helix of `pitch`, `height` tall and of `radius`, about `direction`
/// through `center`; `cone_angle` makes it conical.
pub fn Helix::Helix(
  pitch : Double,
  height : Double,
  radius : Double,
  center? : @geometry.Vector = v3(0, 0, 0),
  direction? : @geometry.Vector = v3(0, 0, 1),
  cone_angle? : Double = 0.0,
  lefthand? : Bool = false,
) -> Helix raise {
  {
    base: @topology.Edge::make_helix(
      pitch,
      height,
      radius,
      center~,
      normal=direction,
      angle=cone_angle,
      lefthand~,
    ),
  }
}

///|
/// A B-spline from control points, a knot vector (repeated knots give
/// multiplicities) and a degree.
pub fn[P : VectorLike] BSpline::BSpline(
  control_points : Array[P],
  knots : Array[Double],
  degree : Int,
  weights? : Array[Double] = [],
  periodic? : Bool = false,
) -> BSpline raise {
  {
    base: @topology.Edge::make_bspline(
      vectors(control_points),
      knots,
      degree,
      weights~,
      periodic~,
    ),
  }
}

///|
/// A parabolic arc with its vertex at `vertex`, from `start_angle` round
/// `arc_size` degrees, turned `rotation` degrees.
pub fn[P : VectorLike] ParabolicCenterArc::ParabolicCenterArc(
  vertex : P,
  focal_length : Double,
  start_angle? : Double = 0.0,
  arc_size? : Double = 90.0,
  rotation? : Double = 0.0,
) -> ParabolicCenterArc raise {
  let edge = @topology.Edge::make_parabola(
    focal_length,
    start_angle~,
    end_angle=start_angle + arc_size,
    angular_direction=if arc_size >= 0.0 { CounterClockwise } else { Clockwise },
  )
  {
    base: edge
      .rotate(@geometry.Axis::z(), rotation)
      .translate(vertex.to_vector()),
  }
}

///|
/// A hyperbolic arc about `center`, from `start_angle` round `arc_size`
/// degrees, turned `rotation` degrees.
pub fn[P : VectorLike] HyperbolicCenterArc::HyperbolicCenterArc(
  center : P,
  x_radius : Double,
  y_radius : Double,
  start_angle? : Double = 0.0,
  arc_size? : Double = 90.0,
  rotation? : Double = 0.0,
) -> HyperbolicCenterArc raise {
  let edge = @topology.Edge::make_hyperbola(
    x_radius,
    y_radius,
    start_angle~,
    end_angle=start_angle + arc_size,
    angular_direction=if arc_size >= 0.0 { CounterClockwise } else { Clockwise },
  )
  {
    base: edge
      .rotate(@geometry.Axis::z(), rotation)
      .translate(center.to_vector()),
  }
}

///|
/// Lines through the points with each corner rounded to `radius` (one
/// radius per corner, or the same for all), as one wire.
pub fn[P : VectorLike] FilletPolyline::FilletPolyline(
  pts : Array[P],
  radius : Array[Double],
  close? : Bool = false,
) -> FilletPolyline raise {
  let p = vectors(pts)
  let mut close = close
  if p.length() > 1 && (p[0] - p[p.length() - 1]).length() < @geometry.tolerance {
    close = true
    ignore(p.pop())
  }
  if p.length() < 2 {
    raise @geometry.ValueError("FilletPolyline requires two or more pts")
  }
  let corners = if close { p.length() } else { p.length() - 2 }
  let radii = if radius.length() == 1 {
    Array::make(corners, radius[0])
  } else if radius.length() == corners {
    radius
  } else {
    raise @geometry.ValueError(
      "radius list length (\{radius.length()}) must match angle count (\{corners})",
    )
  }
  for r in radii {
    if r < 0.0 {
      raise @geometry.ValueError("radius \{r} must be non-negative")
    }
  }
  let mut wire = Polyline::Polyline(p, close~).as_wire()
  // the corners in order: interior points, and both ends when closed
  let corner_points = if close { p } else { p[1:p.length() - 1].to_array() }
  for i, point in corner_points {
    if radii[i] == 0.0 {
      continue
    }
    let vertex = wire
      .vertices()
      .to_array()
      .filter(v => (v.to_vector() - point).length() < 1.0e-6)
    wire = wire.fillet_2d(radii[i], vertex)
  }
  { base: wire }
}
