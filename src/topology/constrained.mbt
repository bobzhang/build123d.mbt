// build123d/topology/constrained_lines.py with Edge.make_constrained_arcs
// and Edge.make_constrained_lines (topology/one_d.py): circles, arcs and
// lines on Plane.XY tangent to curves, through points, of a radius or with
// their centre on a curve, from OpenCascade's Geom2dGcc solvers (in
// shim/leftover_shim.cpp).
//
// build123d takes each tangency as an Edge, Axis, Vertex, point or an
// (Edge | Axis, Tangency) pair; here it is a `Tangent`: `OnEdge(e, q)`,
// `OnAxis(axis, q)` or `Through(point)`, and `Tangent::of(shape)` makes one
// from an Edge or Vertex. A Tangency given with an Axis is used as with an
// Edge. build123d's TypeErrors and ValueErrors are @geometry.ValueError,
// its RuntimeErrors OcctError, with build123d's messages.

///|
/// A tangency target of a constrained arc or line: a curve to touch, with
/// how to touch it, or a point to pass through.
pub(all) enum Tangent {
  OnEdge(Edge, @enums.Tangency)
  OnAxis(@geometry.Axis, @enums.Tangency)
  Through(@geometry.Vector)
}

///|
/// An Edge as a curve to touch, a Vertex as a point to pass through.
pub fn Tangent::of(
  shape : &AnyShape,
  tangency~ : @enums.Tangency = Unqualified,
) -> Tangent raise {
  match Shape::of_any(shape) {
    Edge(e) => OnEdge(e, tangency)
    Vertex(v) => Through(v.to_vector())
    other => raise value_error("Invalid tangency: \{other.class_type()}")
  }
}

///|
/// A point to pass through.
pub fn Tangent::at(x : Double, y : Double, z~ : Double = 0.0) -> Tangent {
  Through(@geometry.Vector::new(x, y, z))
}

///|
/// An OcctError (build123d's RuntimeError) for the packages built on this
/// one.
pub fn occt_error(msg : String) -> OcctError {
  OcctError(msg)
}

///|
/// A tangency input once an Axis is made an Edge.
priv enum Input {
  Curve(Edge, @enums.Tangency)
  Point(@geometry.Vector)
}

///|
fn Input::is_point(self : Input) -> Bool {
  self is Point(_)
}

///|
fn input_of(t : Tangent) -> Input raise {
  match t {
    OnEdge(e, q) => Curve(e, q)
    OnAxis(a, q) => Curve(Edge::from_axis(a), q)
    Through(p) => Point(p)
  }
}

///|
/// The solver's arguments: the edges in order and (is_edge, tangency, x, y)
/// per input after `head`.
fn solver_args(
  inputs : Array[Input],
  head : Array[Double],
  extra_edges : Array[Edge],
) -> (FixedArray[RawShape], FixedArray[Double]) raise {
  let edges = []
  let args = head.copy()
  for input in inputs {
    match input {
      Curve(e, q) => {
        if e.is_empty() {
          raise value_error("Can't create a qualified curve from empty edge")
        }
        edges.push(e.data.raw)
        args.append([1.0, q.to_int().to_double(), 0.0, 0.0])
      }
      Point(p) => args.append([0.0, 0.0, p.x, p.y])
    }
  }
  for e in extra_edges {
    if e.is_empty() {
      raise value_error("Can't create a qualified curve from empty edge")
    }
    edges.push(e.data.raw)
  }
  (FixedArray::from_array(edges), FixedArray::from_array(args))
}

///|
fn edges_of_compound(raw : RawShape) -> ShapeList[Edge] {
  ShapeList::new(raw_children(raw).map(r => { data: ShapeData::new(r), }))
}

///|
fn sagitta_code(s : @enums.Sagitta) -> Double {
  match s {
    Short => 0.0
    Long => 1.0
    Both => 2.0
  }
}

///|
/// Circular arcs or circles on Plane.XY constrained by tangencies and one
/// of (build123d `Edge.make_constrained_arcs`):
/// - two tangencies and a `radius`;
/// - two tangencies and `center_on`, a curve the centre lies on (an Axis
///   as `Edge::from_axis`);
/// - three tangencies;
/// - one tangency and a `center` (full circles);
/// - one tangency, a `radius` and `center_on` (full circles).
///
/// Arcs run from the first tangency to the second; `sagitta` keeps the
/// shorter, the longer or both of the arcs between them on each circle.
pub fn Edge::make_constrained_arcs(
  tangencies : Array[Tangent],
  radius? : Double,
  center? : @geometry.Vector,
  center_on? : Edge,
  sagitta~ : @enums.Sagitta = Short,
) -> ShapeList[Edge] raise {
  let given = tangencies.map(input_of)
  // points go last, remembering where the first two went: the arcs run
  // from the first tangency to the second
  let order = Array::makei(given.length(), i => i).filter(i => {
    !given[i].is_point()
  })
  order.append(
    Array::makei(given.length(), i => i).filter(i => given[i].is_point()),
  )
  let inputs = order.map(i => given[i])
  let (arc_start, arc_end) = if order.length() > 1 {
    (order.search(0).unwrap(), order.search(1).unwrap())
  } else {
    (0, 1)
  }
  let count = inputs.length()
  if count < 1 || count > 3 {
    raise value_error("Provide 1 to 3 tangency targets.")
  }
  if radius is Some(r) && r <= 0.0 {
    raise value_error("radius must be > 0.0")
  }
  let kind = match (count, radius, center, center_on) {
    (2, Some(_), None, None) => 0
    (2, None, None, Some(_)) => 1
    (3, None, None, None) => 2
    (1, None, Some(_), None) => 3
    (1, Some(_), _, Some(_)) => 4
    _ =>
      raise value_error("Unsupported or ambiguous combination of constraints.")
  }
  let c = center.unwrap_or(@geometry.Vector::new(0.0, 0.0, 0.0))
  let head = [
    kind.to_double(),
    count.to_double(),
    sagitta_code(sagitta),
    arc_start.to_double(),
    arc_end.to_double(),
    radius.unwrap_or(0.0),
    c.x,
    c.y,
  ]
  let extra = match center_on {
    Some(e) => [e]
    None => []
  }
  let (edges, args) = solver_args(inputs, head, extra)
  edges_of_compound(check(raw_constrained_arcs(edges, args, args.length())))
}

///|
/// Lines on Plane.XY tangent to a curve and (build123d
/// `Edge.make_constrained_lines`): tangent to a second curve, through a
/// point, or, given `angle` (degrees) or `direction`, at that angle to the
/// reference axis `tangency_two` (`OnAxis`), running from the tangency to
/// the reference axis.
pub fn Edge::make_constrained_lines(
  tangency_one : Tangent,
  tangency_two : Tangent,
  angle? : Double,
  direction? : @geometry.Vector,
) -> ShapeList[Edge] raise {
  let is_ref = angle is Some(_) || direction is Some(_)
  // (input, reference axis)
  let items : Array[(Input?, @geometry.Axis?)] = []
  for i, t in [tangency_one, tangency_two] {
    match t {
      OnAxis(a, _) if i == 1 && is_ref => items.push((None, Some(a)))
      t => items.push((Some(input_of(t)), None))
    }
  }
  // points and the reference axis go last (a stable partition)
  let last = (item : (Input?, @geometry.Axis?)) => {
    match item {
      (Some(Point(_)), _) | (None, _) => true
      _ => false
    }
  }
  let all_items = items
  let items = all_items.filter(item => !last(item))
  items.append(all_items.filter(last))
  match items[0].0 {
    Some(Curve(_)) => ()
    _ =>
      raise value_error(
        "Internal error - 1st tangency can't be an Axis | Vector",
      )
  }
  let first = items[0].0.unwrap()
  if is_ref {
    guard items[1].1 is Some(reference) else {
      raise value_error("Internal error - 2nd tangency must be an Axis")
    }
    let ang_rad = match (angle, direction) {
      (Some(a), _) => a * @math.PI / 180.0
      (None, Some(d)) => @math.atan2(d.y, d.x)
      _ => 0.0
    }
    let dir = reference.direction
    if (dir.z.abs() - 1.0).abs() < @geometry.tolerance {
      raise value_error("reference Axis can't be perpendicular to Plane.XY")
    }
    let p = reference.position
    let head = [1.0, p.x, p.y, p.z, dir.x, dir.y, dir.z, ang_rad]
    let (edges, args) = solver_args([first], head, [])
    return edges_of_compound(
      check(raw_constrained_lines(edges, args, args.length())),
    )
  }
  guard items[1].0 is Some(second) else {
    raise value_error("Internal error - 2nd tangency can't be an Axis")
  }
  let head = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
  let (edges, args) = solver_args([first, second], head, [])
  edges_of_compound(check(raw_constrained_lines(edges, args, args.length())))
}
