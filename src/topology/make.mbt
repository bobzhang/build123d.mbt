// Constructors and sweeps: build123d's Edge.make_*, Wire.make_*, Face(...),
// Face.make_rect and the extrude, revolve, loft and sweep class methods of
// Edge, Face, Shell and Solid. Angles are in degrees, as in build123d.

///|
/// A new shape of the expected type from an OpenCascade result.
fn[S : ShapeLike] typed(
  raw : RawShape,
  expected : ShapeType,
  what : String,
) -> S raise {
  let raw = check(raw)
  let t = raw_type(raw)
  if t != expected {
    raise OcctError("\{what} made a \{t}, not a \{expected}")
  }
  ShapeLike::from_data(ShapeData::new(raw))
}

///|
fn xyz(points : Array[@geometry.Vector]) -> FixedArray[Double] {
  let out = FixedArray::make(points.length() * 3, 0.0)
  for i, p in points {
    out[3 * i] = p.x
    out[3 * i + 1] = p.y
    out[3 * i + 2] = p.z
  }
  out
}

///|
fn axis_parts(axis : @geometry.Axis) -> FixedArray[Double] {
  xyz([axis.position, axis.direction])
}

// ---------------------------------------------------------------------------
// Edges

///|
/// A straight edge between two points.
pub fn Edge::make_line(
  point1 : @geometry.Vector,
  point2 : @geometry.Vector,
) -> Edge raise {
  typed(raw_make_line(xyz([point1, point2])), Edge, "make_line")
}

///|
/// A circle centred on the plane's origin, or the arc of it from
/// `start_angle` to `end_angle` (equal angles give the full circle).
pub fn Edge::make_circle(
  radius : Double,
  plane~ : @geometry.Plane = @geometry.Plane::xy(),
  start_angle~ : Double = 360.0,
  end_angle~ : Double = 360.0,
  angular_direction~ : @enums.AngularDirection = CounterClockwise,
) -> Edge raise {
  typed(
    raw_make_circle(
      ax2_of(plane),
      radius,
      start_angle,
      end_angle,
      angular_direction == CounterClockwise,
    ),
    Edge,
    "make_circle",
  )
}

///|
/// An ellipse centred on the plane's origin with `x_radius` along the
/// plane's x direction, or the arc of it between the two angles.
pub fn Edge::make_ellipse(
  x_radius : Double,
  y_radius : Double,
  plane~ : @geometry.Plane = @geometry.Plane::xy(),
  start_angle~ : Double = 360.0,
  end_angle~ : Double = 360.0,
  angular_direction~ : @enums.AngularDirection = CounterClockwise,
) -> Edge raise {
  typed(
    raw_make_ellipse(
      ax2_of(plane),
      x_radius,
      y_radius,
      start_angle,
      end_angle,
      angular_direction == CounterClockwise,
    ),
    Edge,
    "make_ellipse",
  )
}

///|
/// The circular arc through three points.
pub fn Edge::make_three_point_arc(
  point1 : @geometry.Vector,
  point2 : @geometry.Vector,
  point3 : @geometry.Vector,
) -> Edge raise {
  typed(
    raw_make_three_point_arc(xyz([point1, point2, point3])),
    Edge,
    "make_three_point_arc",
  )
}

///|
/// The circular arc from `start`, leaving in the direction of `tangent`,
/// to `end`.
pub fn Edge::make_tangent_arc(
  start : @geometry.Vector,
  tangent : @geometry.Vector,
  end : @geometry.Vector,
) -> Edge raise {
  typed(
    raw_make_tangent_arc(xyz([start, tangent, end])),
    Edge,
    "make_tangent_arc",
  )
}

///|
/// A spline through the points (GeomAPI_Interpolate). `tangents` gives
/// either the two end tangents or one per point; `parameters` gives the
/// curve parameter at each point (one more if `periodic`); `scale` uses
/// only the tangents' directions.
pub fn Edge::make_spline(
  points : Array[@geometry.Vector],
  tangents~ : Array[@geometry.Vector] = [],
  periodic~ : Bool = false,
  parameters? : Array[Double],
  scale~ : Bool = true,
  tol~ : Double = 1.0e-6,
) -> Edge raise {
  let params = match parameters {
    None => []
    Some(p) => {
      let wanted = points.length() + (if periodic { 1 } else { 0 })
      if p.length() != wanted {
        raise value_error(
          "There must be one parameter for each interpolation point (plus one if periodic), or none specified. Parameter count: \{p.length()}, point count: \{points.length()}",
        )
      }
      p
    }
  }
  if tangents.length() > 0 &&
    !(tangents.length() == 2 && points.length() != 2) &&
    tangents.length() != points.length() {
    raise value_error(
      "There must be one tangent for each interpolation point, or just two end point tangents. Tangent count: \{tangents.length()}, point count: \{points.length()}",
    )
  }
  typed(
    raw_make_spline(
      xyz(points),
      points.length(),
      xyz(tangents),
      tangents.length(),
      periodic,
      FixedArray::from_array(params),
      params.length(),
      scale,
      tol,
    ),
    Edge,
    "make_spline",
  )
}

///|
/// A Bézier curve on 2 to 25 control points, rational when `weights`
/// (one per point) are given.
pub fn Edge::make_bezier(
  points : Array[@geometry.Vector],
  weights~ : Array[Double] = [],
) -> Edge raise {
  if points.length() < 2 {
    raise value_error(
      "At least two control points must be provided (start, end)",
    )
  }
  if points.length() > 25 {
    raise value_error("The maximum number of control points is 25")
  }
  if weights.length() > 0 && weights.length() != points.length() {
    raise value_error("A weight must be provided for each control point")
  }
  typed(
    raw_make_bezier(
      xyz(points),
      points.length(),
      FixedArray::from_array(weights),
      weights.length(),
    ),
    Edge,
    "make_bezier",
  )
}

///|
/// A helix of the given pitch, height and radius around `normal` through
/// `center`; on a cone of half-angle `angle` (degrees) when it is not 0.
pub fn Edge::make_helix(
  pitch : Double,
  height : Double,
  radius : Double,
  center~ : @geometry.Vector = @geometry.Vector::new(0, 0, 0),
  normal~ : @geometry.Vector = @geometry.Vector::new(0, 0, 1),
  angle~ : Double = 0.0,
  lefthand~ : Bool = false,
) -> Edge raise {
  typed(
    raw_make_helix(
      pitch,
      height,
      radius,
      xyz([center, normal]),
      angle,
      lefthand,
    ),
    Edge,
    "make_helix",
  )
}

///|
/// Extrude a vertex into a straight edge (build123d `Edge.extrude`).
pub fn Edge::extrude(obj : Vertex, direction : @geometry.Vector) -> Edge raise {
  if obj.is_empty() {
    raise value_error("Can't extrude empty vertex")
  }
  typed(extrude_raw(obj.data.raw, direction), Edge, "extrude")
}

///|
fn extrude_raw(raw : RawShape, direction : @geometry.Vector) -> RawShape {
  raw_extrude(raw, direction.x, direction.y, direction.z)
}

///|
/// The centre of the circle or ellipse the edge lies on.
pub fn Edge::arc_center(self : Edge) -> @geometry.Vector raise {
  needs_geometry(self, "arc center")
  let out = FixedArray::make(3, 0.0)
  if !raw_edge_arc_center(self.data.raw, out) {
    check_ok()
    raise value_error("\{self.geom_type()} has no arc center")
  }
  @geometry.Vector::new(out[0], out[1], out[2])
}

// ---------------------------------------------------------------------------
// Wires

///|
/// A wire of the edges (build123d `Wire(edges, sequenced)`). With
/// `sequenced`, each next edge is the one nearest the end so far.
pub fn Wire::new(edges : Array[Edge], sequenced~ : Bool = false) -> Wire raise {
  let edges = if sequenced && edges.length() > 1 {
    let placed = [edges[0]]
    let unplaced = edges[1:].to_owned()
    while unplaced.length() > 0 {
      let target = Wire::new(placed).position_at(1.0)
      let mut best = 0
      let mut best_distance = 1.0e308
      for i, e in unplaced {
        let d0 = (target - e.position_at(0.0)).length()
        let d1 = (target - e.position_at(1.0)).length()
        let d = if d0 < d1 { d0 } else { d1 }
        if d < best_distance {
          best = i
          best_distance = d
        }
      }
      placed.push(unplaced.remove(best))
    }
    placed
  } else {
    edges
  }
  let raws = edges.filter(e => !e.is_empty()).map(e => e.data.raw)
  typed(raw_make_wire(FixedArray::from_array(raws)), Wire, "Wire")
}

///|
/// A circle centred on the plane's origin.
pub fn Wire::make_circle(
  radius : Double,
  plane~ : @geometry.Plane = @geometry.Plane::xy(),
) -> Wire raise {
  Wire::new([Edge::make_circle(radius, plane~)])
}

///|
/// An ellipse, or an elliptical arc closed by a line when `closed`.
pub fn Wire::make_ellipse(
  x_radius : Double,
  y_radius : Double,
  plane~ : @geometry.Plane = @geometry.Plane::xy(),
  start_angle~ : Double = 360.0,
  end_angle~ : Double = 360.0,
  angular_direction~ : @enums.AngularDirection = CounterClockwise,
  closed~ : Bool = true,
) -> Wire raise {
  let arc = Edge::make_ellipse(
    x_radius,
    y_radius,
    plane~,
    start_angle~,
    end_angle~,
    angular_direction~,
  )
  if start_angle != end_angle && closed {
    Wire::new([arc, Edge::make_line(arc.end_point(), arc.start_point())])
  } else {
    Wire::new([arc])
  }
}

///|
/// A polygon through the points, closed back to the first unless
/// `close` is false.
pub fn Wire::make_polygon(
  points : Array[@geometry.Vector],
  close~ : Bool = true,
) -> Wire raise {
  if points.is_empty() {
    raise value_error("A polygon needs points")
  }
  let points = points.copy()
  if close &&
    (points[0] - points[points.length() - 1]).length() > @geometry.tolerance {
    points.push(points[0])
  }
  typed(raw_make_polygon(xyz(points), points.length()), Wire, "make_polygon")
}

///|
/// A rectangle centred on the plane's origin, `width` along its x
/// direction.
pub fn Wire::make_rect(
  width : Double,
  height : Double,
  plane~ : @geometry.Plane = @geometry.Plane::xy(),
) -> Wire raise {
  let corners = [
    (width / 2, height / 2),
    (width / 2, height / -2),
    (width / -2, height / -2),
    (width / -2, height / 2),
  ].map(c => plane.from_local_coords(@geometry.Vector::new(c.0, c.1, 0)))
  Wire::make_polygon(corners, close=true)
}

///|
/// The wire, closed by a straight edge from its end to its start if open.
pub fn Wire::close(self : Wire) -> Wire raise {
  if self.is_closed() {
    self
  } else {
    let closing = Edge::make_line(self.end_point(), self.start_point())
    Wire::new([..self.edges().to_array(), closing])
  }
}

///|
/// The edge as a wire, closed by a straight edge if open (build123d
/// `Edge.close`, which keeps a closed edge an edge).
pub fn Edge::close(self : Edge) -> Wire raise {
  Wire::new([self]).close()
}

// ---------------------------------------------------------------------------
// Faces and shells

///|
/// A planar face bounded by `outer_wire`, with `inner_wires` as holes
/// (build123d `Face(outer_wire, inner_wires)`).
pub fn Face::new(
  outer_wire : Wire,
  inner_wires~ : Array[Wire] = [],
) -> Face raise {
  needs_geometry(outer_wire, "face boundary")
  let inners = FixedArray::from_array(inner_wires.map(w => w.data.raw))
  typed(raw_make_face(outer_wire.data.raw, inners), Face, "Face")
}

///|
/// A rectangle on the plane, centred on its origin.
pub fn Face::make_rect(
  width : Double,
  height : Double,
  plane~ : @geometry.Plane = @geometry.Plane::xy(),
) -> Face raise {
  typed(raw_make_plane_face(ax2_of(plane), width, height), Face, "make_rect")
}

///|
/// The face's outer boundary.
pub fn Face::outer_wire(self : Face) -> Wire raise {
  needs_geometry(self, "outer wire")
  let wire : Wire = typed(raw_outer_wire(self.data.raw), Wire, "outer_wire")
  wire.data.topo_path = [..self.data.topo_path, self.as_shape()]
  wire
}

///|
/// The boundaries of the face's holes.
pub fn Face::inner_wires(self : Face) -> ShapeList[Wire] raise {
  if self.is_empty() {
    return ShapeList::new([])
  }
  let outer = self.outer_wire()
  self.wires().filter_by(w => !w.is_same(outer))
}

///|
/// Extrude an edge into a face (build123d `Face.extrude`).
pub fn Face::extrude(obj : Edge, direction : @geometry.Vector) -> Face raise {
  if obj.is_empty() {
    raise value_error("Can't extrude empty object")
  }
  typed(extrude_raw(obj.data.raw, direction), Face, "extrude")
}

///|
/// Revolve an edge about the axis by `angle` degrees.
pub fn Face::revolve(
  profile : Edge,
  angle : Double,
  axis : @geometry.Axis,
) -> Face raise {
  needs_geometry(profile, "profile")
  typed(raw_revolve(profile.data.raw, axis_parts(axis), angle), Face, "revolve")
}

///|
/// Extrude a wire into a shell (build123d `Shell.extrude`).
pub fn Shell::extrude(obj : Wire, direction : @geometry.Vector) -> Shell raise {
  needs_geometry(obj, "profile")
  typed(extrude_raw(obj.data.raw, direction), Shell, "extrude")
}

///|
/// The surface through the sections (build123d `Shell.loft`).
pub fn Shell::loft(
  sections : Array[&AnyShape],
  ruled~ : Bool = false,
) -> Shell raise {
  typed(loft_raw(sections, false, ruled), Shell, "loft")
}

// ---------------------------------------------------------------------------
// Solids

///|
/// build123d's _make_loft: wires, optionally with a vertex at either end.
fn loft_raw(
  sections : Array[&AnyShape],
  filled : Bool,
  ruled : Bool,
) -> RawShape raise {
  if sections.length() < 2 {
    raise value_error("More than one wire is required")
  }
  let is_vertex = sections.map(s => any_class_type(s) == Vertex)
  let last = sections.length() - 1
  let vertex_count = is_vertex.iter().filter(v => v).count()
  if vertex_count > 2 {
    raise value_error("Only two vertices are allowed")
  }
  if vertex_count == 1 && !(is_vertex[0] || is_vertex[last]) {
    raise value_error(
      "The vertex must be either at the beginning or end of the list",
    )
  }
  if vertex_count == 2 {
    if sections.length() == 2 {
      raise value_error(
        "You can't have only 2 vertices to loft; try adding some wires",
      )
    }
    if !(is_vertex[0] && is_vertex[last]) {
      raise value_error(
        "The vertices must be at the beginning and end of the list",
      )
    }
  }
  for s in sections {
    let t = any_class_type(s)
    if (t != Vertex && t != Wire) || any_is_empty(s) {
      raise value_error("A loft section must be a Vertex or a Wire")
    }
  }
  check(raw_loft(FixedArray::from_array(sections.map(any_raw)), filled, ruled))
}

///|
/// Extrude a face into a solid (build123d `Solid.extrude`).
pub fn Solid::extrude(obj : Face, direction : @geometry.Vector) -> Solid raise {
  needs_geometry(obj, "profile")
  typed(extrude_raw(obj.data.raw, direction), Solid, "extrude")
}

///|
/// Revolve a face about the axis by `angle` degrees.
pub fn Solid::revolve(
  section : Face,
  angle : Double,
  axis : @geometry.Axis,
) -> Solid raise {
  needs_geometry(section, "section")
  typed(
    raw_revolve(section.data.raw, axis_parts(axis), angle),
    Solid,
    "revolve",
  )
}

///|
/// The solid through the sections: wires, optionally with a vertex at
/// either end (build123d `Solid.loft`).
pub fn Solid::loft(
  sections : Array[&AnyShape],
  ruled~ : Bool = false,
) -> Solid raise {
  typed(loft_raw(sections, true, ruled), Solid, "loft")
}

///|
/// Sweep a face along a path (build123d `Solid.sweep`). The section is
/// carried by `frame`, or turned to face `normal` and then carried without
/// turning, or kept upright against `binormal`; only one of `normal` and
/// `binormal` may be given. Holes in the face are swept and cut out.
pub fn Solid::sweep(
  section : Face,
  path : Wire,
  transition~ : @enums.Transition = Transformed,
  frame~ : @enums.SweepFrame = Corrected,
  normal? : @geometry.Vector,
  binormal? : @geometry.Vector,
  tolerance~ : Double = @geometry.tolerance,
) -> Solid raise {
  needs_geometry(section, "section")
  needs_geometry(path, "path")
  let (mode, direction) = match (normal, binormal) {
    (Some(_), Some(_)) =>
      raise value_error(
        "Only one of normal, binormal, support and guide can be given, not normal and binormal",
      )
    (Some(n), None) => {
      if frame == Frenet {
        raise value_error("normal can't be combined with frame=\{frame}")
      }
      (3, [path.start_point(), n])
    }
    (None, Some(b)) => {
      if frame != Corrected {
        raise value_error("binormal can't be combined with frame=\{frame}")
      }
      (4, [b, b])
    }
    (None, None) =>
      (
        match frame {
          Corrected => 0
          Fixed => 1
          Frenet => 2
        },
        [],
      )
  }
  let transition_mode = match transition {
    Transformed => 0
    Round => 1
    Right => 2
  }
  let sweep_one = (wire : Wire) => {
    let raw = check(
      raw_sweep(
        wire.data.raw,
        path.data.raw,
        true,
        transition_mode,
        mode,
        xyz(direction),
        tolerance,
      ),
    )
    Shape::cast_raw(raw)
  }
  let outer = sweep_one(section.outer_wire())
  let inners = section.inner_wires().to_array().map(sweep_one)
  let result = if inners.is_empty() {
    outer
  } else {
    outer.cut(inners.map(s => (s : &AnyShape)))
  }
  match result {
    Solid(s) => s
    other => raise OcctError("sweep made a \{other.class_type()}, not a Solid")
  }
}
