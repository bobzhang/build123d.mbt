// The rest of build123d's objects_curve.py: the constrained arcs and
// lines, DoubleTangentArc, EllipticalStartArc, BlendCurve, Airfoil and
// IntersectingLine.
//
// Tangencies are @topology.Tangent values (`Tangent::of(line)`,
// `OnEdge(edge, Enclosing)`, `OnAxis(Axis::x(), Unqualified)`,
// `Through(point)`); a selector is a function from the solutions to the
// ones to keep. Airfoil's metadata (code, camber, thickness, camber line)
// is an `AirfoilSection`, from `Airfoil::section`.

///|
fn edge_like(s : &@topology.AnyShape, what : String) -> @topology.Edge raise {
  match @topology.Shape::of_any(s) {
    Edge(e) => e
    _ => raise @geometry.ValueError("\{what} must be an Edge")
  }
}

///|
fn selected(
  found : @topology.ShapeList[@topology.Edge],
  selector : ((@topology.ShapeList[@topology.Edge]) -> @topology.ShapeList[
    @topology.Edge,
  ] raise)?,
) -> Curve raise {
  let chosen = match selector {
    Some(f) => f(found)
    None => found
  }
  if chosen.length() == 0 {
    raise @geometry.ValueError(
      "selector must return an Edge or list of Edges, not None",
    )
  }
  Curve::Curve(chosen.to_array().map(e => (e : &@topology.AnyShape)))
}

///|
/// Arcs on Plane.XY constrained by tangencies and a radius, a centre or a
/// curve the centre lies on (build123d `ConstrainedArcs`; see
/// `@topology.Edge::make_constrained_arcs`), as a Curve of the arcs
/// `selector` keeps (all by default).
pub fn ConstrainedArcs::ConstrainedArcs(
  tangencies : Array[@topology.Tangent],
  radius? : Double,
  center? : @geometry.Vector,
  center_on? : &@topology.AnyShape,
  sagitta~ : @enums.Sagitta = Short,
  selector? : (@topology.ShapeList[@topology.Edge]) -> @topology.ShapeList[
    @topology.Edge,
  ] raise,
) -> ConstrainedArcs raise {
  let center_on = match center_on {
    Some(s) => Some(edge_like(s, "center_on"))
    None => None
  }
  let arcs = @topology.Edge::make_constrained_arcs(
    tangencies,
    radius?,
    center?,
    center_on?,
    sagitta~,
  )
  { base: selected(arcs, selector), }
}

///|
/// Lines on Plane.XY tangent to a curve and to a second curve, through a
/// point, or at `angle` (or along `direction`) to a reference axis
/// (build123d `ConstrainedLines`; see
/// `@topology.Edge::make_constrained_lines`), as a Curve of the lines
/// `selector` keeps.
pub fn ConstrainedLines::ConstrainedLines(
  tangency_one : @topology.Tangent,
  tangency_two : @topology.Tangent,
  angle? : Double,
  direction? : @geometry.Vector,
  selector? : (@topology.ShapeList[@topology.Edge]) -> @topology.ShapeList[
    @topology.Edge,
  ] raise,
) -> ConstrainedLines raise {
  let lines = @topology.Edge::make_constrained_lines(
    tangency_one,
    tangency_two,
    angle?,
    direction?,
  )
  { base: selected(lines, selector), }
}

///|
/// The smallest r >= 0 at which `d(r) - r` reaches zero, d being
/// 1-Lipschitz so that `d(r) - r` never increases; `hi` if it doesn't.
fn first_tangent_radius(
  d : (Double) -> Double raise,
  hi : Double,
) -> Double raise {
  if d(0.0) <= 0.0 {
    return 0.0
  }
  if d(hi) - hi > 0.0 {
    return hi
  }
  let mut lo = 0.0
  let mut hi = hi
  for _ in 0..<200 {
    let mid = (lo + hi) / 2.0
    if d(mid) - mid > 0.0 {
      lo = mid
    } else {
      hi = mid
    }
    if hi - lo < 1.0e-12 {
      break
    }
  }
  hi
}

///|
/// An arc leaving `pnt` along `tangent` that ends tangent to `other`
/// (build123d `DoubleTangentArc`); `keep` picks TOP or BOTTOM when there
/// are two. build123d minimises |distance - radius| with SciPy's
/// Nelder-Mead from radius 0; here the same first solution is found by
/// bisection.
pub fn[P : VectorLike, T : VectorLike, C : @topology.Mixin1D] DoubleTangentArc::DoubleTangentArc(
  pnt : P,
  tangent : T,
  other : C,
  keep~ : @enums.Keep = Top,
) -> DoubleTangentArc raise {
  if keep != Top && keep != Bottom {
    raise @geometry.ValueError(
      "Only the TOP or BOTTOM options are supported not \{keep}",
    )
  }
  let arc_pt = pnt.to_vector()
  let arc_tangent = tangent.to_vector().normalized()
  let others = @topology.ShapeLike::edges(other)
    .to_array()
    .map(e => (e : &@topology.AnyShape))
  let coplane = @topology.Edge::make_line(arc_pt, arc_pt + arc_tangent).common_plane(
    lines=others,
  )
  guard coplane is Some(coplane) else {
    raise @geometry.ValueError("DoubleTangentArc only works on a single plane")
  }
  let workplane = -coplane
  let rotation_axis = @geometry.Axis::new(v3(0, 0, 0), workplane.z_dir)
  let max_size = 10.0 *
    @topology.ShapeLike::bounding_box(other).add_point(arc_pt).diagonal()
  let arc_centers = []
  for angle in [90.0, -90.0] {
    let bisector = arc_tangent.rotate(rotation_axis, angle)
    let arc_radius = first_tangent_radius(
      r => {
        @topology.ShapeLike::distance_to(
          other,
          @topology.Vertex::at(arc_pt + bisector.multiply(r)),
        )
      },
      max_size,
    )
    let arc_center = arc_pt + bisector.multiply(arc_radius)
    let circle = @topology.Edge::make_circle(
      arc_radius,
      plane=@geometry.Plane::new(
        origin=arc_center,
        z_dir=rotation_axis.direction,
      ),
    ) catch {
      _ => continue
    }
    let (dist, p1, p2) = @topology.ShapeLike::distance_to_with_closest_points(
      other, circle,
    )
    if dist > @geometry.tolerance {
      continue
    }
    let other_axis = @geometry.Axis::new(p1, other.tangent_at_point(p1))
    let circle_axis = @geometry.Axis::new(p2, circle.tangent_at_point(p2))
    if other_axis.is_parallel(circle_axis, angular_tolerance=0.05) {
      arc_centers.push(arc_center)
    }
  }
  if arc_centers.is_empty() {
    raise @topology.occt_error("No double tangent arcs found")
  }
  let center = if keep == Top {
    arc_centers[0]
  } else {
    arc_centers[arc_centers.length() - 1]
  }
  let (_, p1, _) = @topology.ShapeLike::distance_to_with_closest_points(
    other,
    @topology.Vertex::at(center),
  )
  { base: @topology.Edge::make_tangent_arc(arc_pt, arc_tangent, p1), }
}

///|
/// An elliptical arc leaving `start_pnt` along `start_tangent`, of the
/// radii, `arc_size` degrees round (negative: clockwise), the start at
/// `start_angle` on the ellipse or its major axis along `major_axis_dir`
/// (build123d `EllipticalStartArc`, on Plane.XY). Given `limit`, the arc
/// instead runs from the start to where it first meets the limit, the
/// shorter way.
pub fn[P : VectorLike, T : VectorLike] EllipticalStartArc::EllipticalStartArc(
  start_pnt : P,
  start_tangent : T,
  x_radius : Double,
  y_radius : Double,
  arc_size : Double,
  start_angle? : Double,
  major_axis_dir? : @geometry.Vector,
  limit? : &@topology.AnyShape,
) -> EllipticalStartArc raise {
  let proj = (v : @geometry.Vector, n : @geometry.Vector) => {
    let n = n.normalized()
    v - n.multiply(v.dot(n))
  }
  let start = start_pnt.to_vector()
  let start_tangent = start_tangent.to_vector().normalized()
  let pln_normal = v3(0, 0, 1)
  let (pln_x_dir, pln_origin, start_angle) = match
    (start_angle, major_axis_dir) {
    (Some(a), _) => {
      let rad = deg(a)
      let pln_tangent = proj(start_tangent, pln_normal).normalized()
      let a_radius = -x_radius * @math.sin(rad)
      let b_radius = y_radius * @math.cos(rad)
      let x_dir = (pln_tangent.multiply(a_radius) -
      pln_normal.cross(pln_tangent).multiply(b_radius)).divide(
        a_radius * a_radius + b_radius * b_radius,
      )
      let x_dir = x_dir.normalized()
      let y_dir = pln_normal.cross(x_dir)
      let origin = start -
        x_dir.multiply(x_radius * @math.cos(rad)) -
        y_dir.multiply(y_radius * @math.sin(rad))
      (x_dir, origin, a)
    }
    (None, Some(major)) => {
      let x_dir = proj(major, pln_normal).normalized()
      let y_dir = pln_normal.cross(x_dir)
      let pln_tangent = proj(start_tangent, pln_normal)
      let px = pln_tangent.dot(x_dir)
      let py = pln_tangent.dot(y_dir)
      let rad = @math.atan2(-(px / x_radius), py / y_radius)
      let origin = start -
        x_dir.multiply(x_radius * @math.cos(rad)) -
        y_dir.multiply(y_radius * @math.sin(rad))
      (x_dir, origin, rad * 180.0 / @math.PI)
    }
    (None, None) =>
      raise @geometry.ValueError(
        "Either start_angle or major_axis_dir must be provided",
      )
  }
  let plane = @geometry.Plane::new(
    origin=pln_origin,
    x_dir=pln_x_dir,
    z_dir=pln_normal,
  )
  match limit {
    None => {
      let direction : @enums.AngularDirection = if arc_size >= 0.0 {
        CounterClockwise
      } else {
        Clockwise
      }
      {
        base: @topology.Edge::make_ellipse(
          x_radius,
          y_radius,
          plane~,
          start_angle~,
          end_angle=start_angle + arc_size,
          angular_direction=direction,
        ),
      }
    }
    Some(limit) => {
      let ellipse = @topology.Edge::make_ellipse(
        x_radius,
        y_radius,
        plane~,
        start_angle~,
        end_angle=start_angle + 360.0,
      )
      let found = [
        ellipse.trim_to_other(limit),
        ellipse.reversed(reconstruct=true).trim_to_other(limit),
      ].filter(e => !e.is_empty())
      if found.is_empty() {
        raise @geometry.ValueError(
          "EllipticalStartArc doesn't intersect arc limit",
        )
      }
      { base: @topology.ShapeList::new(found).sort_by_key(e => e.length())[0], }
    }
  }
}

///|
/// A Bézier joining an end of `curve0` to an end of `curve1` (the nearest
/// pair unless `end_points` names them) matching position (C0), tangent
/// (C1) or curvature too (C2); `tangent_scalars` scale the end
/// derivatives (build123d `BlendCurve`).
pub fn BlendCurve::BlendCurve(
  curve0 : &@topology.AnyShape,
  curve1 : &@topology.AnyShape,
  continuity~ : @enums.ContinuityLevel = C2,
  end_points? : (@geometry.Vector, @geometry.Vector),
  tangent_scalars~ : (Double, Double) = (1.0, 1.0),
) -> BlendCurve raise {
  let curve0 = edge_like(curve0, "curve0")
  let curve1 = edge_like(curve1, "curve1")
  let end_pnts = match end_points {
    Some(pair) => pair
    None => {
      let mut best : (@geometry.Vector, @geometry.Vector)? = None
      let mut best_d = 0.0
      for a in curve0.vertices() {
        for b in curve1.vertices() {
          let d = (a.to_vector() - b.to_vector()).length()
          if best is None || d < best_d {
            best = Some((a.to_vector(), b.to_vector()))
            best_d = d
          }
        }
      }
      best.unwrap()
    }
  }
  let curves = [curve0, curve1]
  let given = [end_pnts.0, end_pnts.1]
  let end_params = [0.0, 0.0]
  for i in 0..<2 {
    let p = given[i]
    if (p - curves[i].position_at(0.0)).length() < @geometry.tolerance {
      end_params[i] = 0.0
    } else if (p - curves[i].position_at(1.0)).length() < @geometry.tolerance {
      end_params[i] = 1.0
    } else {
      raise @geometry.ValueError(
        "end_points must be at either the start or end of a curve",
      )
    }
  }
  let start_pos = curve0.position_at(end_params[0])
  let end_pos = curve1.position_at(end_params[1])
  let start_deriv = curve0
    .derivative_at(end_params[0], order=1)
    .multiply(tangent_scalars.0)
  let end_deriv = curve1
    .derivative_at(end_params[1], order=1)
    .multiply(tangent_scalars.1)
  let edge = match continuity {
    C0 => @topology.Edge::make_line(start_pos, end_pos)
    C1 =>
      @topology.Edge::make_bezier([
        start_pos,
        start_pos + start_deriv.divide(3.0),
        end_pos - end_deriv.divide(3.0),
        end_pos,
      ])
    C2 => {
      let start_curv = curve0.derivative_at(end_params[0], order=2)
      let end_curv = curve1.derivative_at(end_params[1], order=2)
      @topology.Edge::make_bezier([
        start_pos,
        start_pos + start_deriv.divide(5.0),
        start_pos +
        start_deriv.multiply(2.0).divide(5.0) +
        start_curv.divide(20.0),
        end_pos - end_deriv.multiply(2.0).divide(5.0) + end_curv.divide(20.0),
        end_pos - end_deriv.divide(5.0),
        end_pos,
      ])
    }
  }
  { base: edge, }
}

///|
/// A line from `start` along `direction` to where it first meets `other`
/// (build123d `IntersectingLine`, deprecated there for PolarLine).
pub fn[P : VectorLike, D : VectorLike, C : @topology.AnyShape] IntersectingLine::IntersectingLine(
  start : P,
  direction : D,
  other : C,
) -> IntersectingLine raise {
  let start = start.to_vector()
  let direction = direction.to_vector().normalized()
  let axis = @geometry.Axis::new(start, direction)
  let points = []
  for edge in @topology.Shape::of_any(other).edges() {
    for p in edge.find_intersection_points_axis(axis) {
      points.push(p)
    }
  }
  if points.is_empty() {
    raise @geometry.ValueError("No intersections found")
  }
  let length = points.fold(init=@double.infinity, (m, p) => {
    @cmp.minimum(m, (start - p).length())
  })
  {
    base: @topology.Edge::make_line(start, start + direction.multiply(length)),
  }
}

///|
/// A NACA four-digit airfoil section (build123d's Airfoil metadata).
pub struct AirfoilSection {
  /// The NACA code, e.g. "2412"
  code : String
  /// Maximum camber as a fraction of the chord
  max_camber : Double
  /// Chordwise position of the maximum camber (0 to 1)
  camber_pos : Double
  /// Maximum thickness as a fraction of the chord
  thickness : Double
  /// A finite (blunt) trailing edge
  finite_te : Bool
  /// The points of the camber line
  camber_points : Array[@geometry.Vector]
  /// The upper surface from the trailing edge, then the lower one
  priv upper : Array[@geometry.Vector]
  priv lower : Array[@geometry.Vector]
}

///|
/// The value of a run of decimal digits.
fn naca_digits(code : String, cs : ArrayView[Char]) -> Double raise {
  if cs.length() == 0 {
    raise @geometry.ValueError("invalid NACA code \{code}")
  }
  let mut value = 0.0
  for c in cs {
    if c < '0' || c > '9' {
      raise @geometry.ValueError("invalid NACA code \{code}")
    }
    value = value * 10.0 + (c.to_int() - '0'.to_int()).to_double()
  }
  value
}

///|
/// Max camber, its position and the thickness, as fractions of the chord,
/// of a NACA 4-digit or fractional code such as "2412" or "2213.323"
/// (build123d `Airfoil.parse_naca4`).
pub fn Airfoil::parse_naca4(value : String) -> (Double, Double, Double) raise {
  let cs : Array[Char] = value
    .replace(old="NACA", new="")
    .iter()
    .filter(c => c != ' ')
    .collect()
  let (int_part, frac_part) = match cs.search('.') {
    Some(dot) => (cs[:dot], Some(cs[dot + 1:]))
    None => (cs[:], None)
  }
  if int_part.length() < 3 {
    raise @geometry.ValueError("invalid NACA code \{value}")
  }
  let m = naca_digits(value, int_part[0:1]) / 100.0
  let p = naca_digits(value, int_part[1:2]) / 10.0
  let mut t = naca_digits(value, int_part[2:])
  if frac_part is Some(frac) {
    t = t +
      naca_digits(value, frac) / @math.pow(10.0, frac.length().to_double())
  }
  (m, p, t / 100.0)
}

///|
/// The section of a NACA code sampled at `n_points` cosine-spaced chord
/// positions.
pub fn Airfoil::section(
  code : String,
  n_points~ : Int32 = 50,
  finite_te~ : Bool = false,
) -> AirfoilSection raise {
  let (m, p, t) = Airfoil::parse_naca4(code)
  let a4 = if finite_te { -0.1015 } else { -0.1036 }
  let camber_points = []
  let upper = []
  let lower = []
  for i in 0..<n_points {
    let beta = if n_points == 1 {
      0.0
    } else {
      @math.PI * i.to_double() / (n_points - 1).to_double()
    }
    let x = (1.0 - @math.cos(beta)) / 2.0
    let yt = 5.0 *
      t *
      (
        0.2969 * x.sqrt() -
        0.1260 * x -
        0.3516 * x * x +
        0.2843 * x * x * x +
        a4 * x * x * x * x
      )
    let (yc, dyc) = if m == 0.0 || p == 0.0 || p == 1.0 {
      (0.0, 0.0)
    } else if x < p {
      (m / (p * p) * (2.0 * p * x - x * x), 2.0 * m / (p * p) * (p - x))
    } else {
      (
        m / ((1.0 - p) * (1.0 - p)) * (1.0 - 2.0 * p + 2.0 * p * x - x * x),
        2.0 * m / ((1.0 - p) * (1.0 - p)) * (p - x),
      )
    }
    let theta = @math.atan(dyc)
    camber_points.push(v3(x, yc, 0))
    upper.push(v3(x - yt * @math.sin(theta), yc + yt * @math.cos(theta), 0))
    lower.push(v3(x + yt * @math.sin(theta), yc - yt * @math.cos(theta), 0))
  }
  {
    code,
    max_camber: m,
    camber_pos: p,
    thickness: t,
    finite_te,
    camber_points,
    upper,
    lower,
  }
}

///|
/// The camber line of the section as an Edge.
pub fn AirfoilSection::camber_line(
  self : AirfoilSection,
) -> @topology.Edge raise {
  @topology.Edge::make_spline(self.camber_points)
}

///|
/// The outline of a NACA 4-digit airfoil of unit chord on Plane.XY
/// (build123d `Airfoil`): a periodic spline through the upper and lower
/// surfaces, or with `finite_te` an open spline closed by a line across
/// the trailing edge. `Airfoil::section` gives its metadata.
pub fn Airfoil::Airfoil(
  airfoil_code : String,
  n_points~ : Int32 = 50,
  finite_te~ : Bool = false,
) -> Airfoil raise {
  let section = Airfoil::section(airfoil_code, n_points~, finite_te~)
  // upper surface from the trailing edge, then the lower one, duplicates
  // dropped by rounded value (Python's dict.fromkeys of Vectors)
  let points : Array[@geometry.Vector] = []
  for p in section.upper.rev().iter().concat(section.lower.iter()) {
    if !points.iter().any(q => q == p) {
      points.push(p)
    }
  }
  let surface = @topology.Edge::make_spline(points, periodic=!finite_te)
  let profile = if finite_te {
    let trailing = @topology.Edge::make_line(
      surface.position_at(0.0),
      surface.position_at(1.0),
    )
    @topology.Wire::new([surface, trailing])
  } else {
    @topology.Wire::new([surface])
  }
  { base: profile, }
}
