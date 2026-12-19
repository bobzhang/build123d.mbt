// More of build123d's operations: draft, project, project_workplane and
// scale (operations_part.py, operations_generic.py).

///|
/// Draft `faces` of `target` (a single solid) by `angle` degrees about
/// `neutral_plane` (build123d `draft`; the faces' solid is given
/// explicitly here, as there is no parent link).
pub fn draft(
  target : &@topology.AnyShape,
  faces : Array[@topology.Face],
  neutral_plane : @geometry.Plane,
  angle : Double,
) -> Part raise {
  let unsupported = []
  for f in faces {
    let t = f.geom_type()
    if !(t is (Plane | Cylinder | Cone)) {
      // build123d prints the enum member's name: <GeomType.SPHERE> -> SPHERE
      let shown = "\{t}"
      let name = match shown.rev_find(".") {
        Some(i) => shown[i + 1:shown.length() - 1].to_owned()
        None => shown
      }
      if !unsupported.contains(name) {
        unsupported.push(name)
      }
    }
  }
  if unsupported.length() > 0 {
    raise @geometry.ValueError(
      "Draft not supported on face(s) with geometry: \{unsupported.join(", ")}",
    )
  }
  let solids = shape(target).solids().to_array()
  if solids.length() != 1 {
    raise @geometry.ValueError("Topological parent must be a single Solid")
  }
  Part::from_shape(solids[0].draft(faces, neutral_plane, angle).as_shape())
}

///|
/// The workplane `distance` along `projection_dir` from `origin`, its x
/// axis the projection of `x_dir` (build123d `project_workplane`).
pub fn[P : VectorLike, Q : VectorLike, R : VectorLike] project_workplane(
  origin : P,
  x_dir : Q,
  projection_dir : R,
  distance : Double,
) -> @geometry.Plane raise {
  let origin = origin.to_vector()
  let x_dir = x_dir.to_vector().normalized()
  let d = projection_dir.to_vector().normalized()
  let workplane_origin = origin + d.multiply(distance)
  // where the line from origin + x_dir along d meets the workplane
  let p = origin + x_dir
  let hit = p + d.multiply((workplane_origin - p).dot(d))
  let workplane_x = hit - workplane_origin
  if workplane_x.length() <= @geometry.tolerance {
    raise @geometry.ValueError("x_dir perpendicular to projection_dir")
  }
  @geometry.Plane::new(origin=workplane_origin, x_dir=workplane_x, z_dir=d)
}

///|
/// `objects` scaled by `by` about `about` (default the origin).
pub fn scale(
  objects : Array[&@topology.AnyShape],
  by : Double,
  about? : @geometry.Vector,
) -> Compound3 raise {
  let made = objects.map(o => shape(o).scale(by, about?).as_any())
  compound3(objects, made)
}

///|
/// Project the faces, edges and wires of `objects` onto `target` (by
/// default a large rectangle on `workplane`) along the workplane's normal
/// (build123d `project` in algebra mode).
pub fn project(
  objects : Array[&@topology.AnyShape],
  workplane : @geometry.Plane,
  target? : &@topology.AnyShape,
) -> Compound3 raise {
  if objects.is_empty() {
    raise @geometry.ValueError("No object to project")
  }
  let size = @topology.Compound::new(objects).bounding_box().diagonal()
  let target : &@topology.AnyShape = match target {
    Some(t) => t
    None => @topology.Face::make_rect(3.0 * size, 3.0 * size, plane=workplane)
  }
  let target_center = shape(target).center()
  let made : Array[&@topology.AnyShape] = []
  for o in objects {
    let s = shape(o)
    // towards the target along the workplane normal (build123d reads the
    // direction as a point with from_local_coords, right only on a plane
    // through the origin)
    let towards = target_center - s.center()
    let direction = if towards.dot(workplane.z_dir) < 0.0 {
      workplane.z_dir.reverse()
    } else {
      workplane.z_dir
    }
    match s {
      Face(f) =>
        for p in f.project_to_shape(target, direction) {
          for face in p.faces() {
            made.push(face)
          }
        }
      Edge(e) =>
        for p in e.project_to_shape(target, direction~) {
          made.push(p)
        }
      Wire(w) =>
        for p in w.project_to_shape(target, direction~) {
          made.push(p)
        }
      _ => raise @geometry.ValueError("project takes faces, edges and wires")
    }
  }
  compound3(objects, made)
}

///|
/// Points projected along `workplane`'s normal onto it, in its local
/// coordinates (build123d `project` of points).
pub fn[P : VectorLike] project_points(
  points : Array[P],
  workplane : @geometry.Plane,
) -> Array[@geometry.Vector] {
  points.map(p => {
    let local = workplane.to_local_coords(p.to_vector())
    @geometry.Vector::new(local.x, local.y, 0)
  })
}

///|
/// The edges of `parent` sharing a vertex with `edge` (build123d
/// `topo_explore_connected_edges`).
fn connected_edges(
  edge : @topology.Edge,
  parent : @topology.Shape,
) -> Array[@topology.Edge] raise {
  let ends = [edge.start_point(), edge.end_point()]
  parent
  .edges()
  .to_array()
  .filter(e => {
    !e.is_same(edge) &&
    [e.start_point(), e.end_point()]
    .iter()
    .any(p => ends.iter().any(q => (p - q).length() < 1.0e-6))
  })
}

///|
/// The point equally far from the three edges, found by minimising the
/// spread of the distances (build123d picks it among the vertices of a
/// Voronoi diagram of points sampled on the edges; this finds the same
/// centre without one).
fn equidistant_center(
  edges : Array[@topology.Edge],
  z : Double,
) -> @geometry.Vector raise {
  let spread = fn(x : Double, y : Double) -> Double raise {
    let c = v3(x, y, z)
    let d = edges.map(e => e.distance_to_point(c))
    let avg = (d[0] + d[1] + d[2]) / 3.0
    d.fold(init=0.0, (acc, di) => acc + (di - avg) * (di - avg))
  }
  // Nelder-Mead from inside the face, half the rounded edge's length in from
  // its middle, towards the edges either side. The spread also falls
  // towards zero far outside the face, so a start nearer the edges either
  // side than the rounded one (as the centroid of the three midpoints is on
  // a long, narrow face) wanders off there
  let edge = edges[0]
  let mid = edge.position_at(0.5)
  let tangent = edge.tangent_at()
  let to_sides = (edges[1].position_at(0.5) + edges[2].position_at(0.5)).divide(
      2.0,
    ) -
    mid
  let inward = to_sides - tangent.multiply(to_sides.dot(tangent))
  let (start, size) = if inward.length() > @geometry.tolerance {
    (
      mid + inward.normalized().multiply(edge.length() / 2.0),
      edge.length() / 4.0,
    )
  } else {
    (
      edges
      .fold(init=v3(0, 0, 0), (acc, e) => acc + e.position_at(0.5))
      .divide(3.0),
      edges.fold(init=0.0, (acc, e) => acc + e.length()) / 6.0,
    )
  }
  let pts = [
    (start.x, start.y),
    (start.x + size, start.y),
    (start.x, start.y + size),
  ]
  let vals = []
  for p in pts {
    vals.push(spread(p.0, p.1))
  }
  for _ in 0..<400 {
    // order best to worst
    let order = [0, 1, 2]
    order.sort_by((a, b) => vals[a].compare(vals[b]))
    let (b, m, w) = (order[0], order[1], order[2])
    let cx = (pts[b].0 + pts[m].0) / 2.0
    let cy = (pts[b].1 + pts[m].1) / 2.0
    let rx = cx + (cx - pts[w].0)
    let ry = cy + (cy - pts[w].1)
    let fr = spread(rx, ry)
    if fr < vals[b] {
      let ex = cx + 2.0 * (cx - pts[w].0)
      let ey = cy + 2.0 * (cy - pts[w].1)
      let fe = spread(ex, ey)
      if fe < fr {
        pts[w] = (ex, ey)
        vals[w] = fe
      } else {
        pts[w] = (rx, ry)
        vals[w] = fr
      }
    } else if fr < vals[m] {
      pts[w] = (rx, ry)
      vals[w] = fr
    } else {
      let kx = cx + 0.5 * (pts[w].0 - cx)
      let ky = cy + 0.5 * (pts[w].1 - cy)
      let fk = spread(kx, ky)
      if fk < vals[w] {
        pts[w] = (kx, ky)
        vals[w] = fk
      } else {
        for i in [m, w] {
          pts[i] = (
            pts[b].0 + 0.5 * (pts[i].0 - pts[b].0),
            pts[b].1 + 0.5 * (pts[i].1 - pts[b].1),
          )
          vals[i] = spread(pts[i].0, pts[i].1)
        }
      }
    }
  }
  let order = [0, 1, 2]
  order.sort_by((a, b) => vals[a].compare(vals[b]))
  if vals[order[0]].sqrt() > 1.0e-3 * edge.length() {
    raise @geometry.ValueError("Invalid geometry to create the end arc")
  }
  v3(pts[order[0]].0, pts[order[0]].1, z)
}

///|
/// Replace `edge` of the sketch `parent` with the arc tangent to it and the
/// two edges either side, rounding that end fully (build123d
/// `full_round`; `invert` bends the arc the other way). Returns the new
/// sketch.
pub fn full_round(
  parent : &@topology.AnyShape,
  edge : @topology.Edge,
  invert~ : Bool = false,
) -> Sketch raise {
  let parent = shape(parent)
  let connected = connected_edges(edge, parent)
  if connected.length() != 2 {
    raise @geometry.ValueError("Invalid geometry - 3 or more edges required")
  }
  let group = [edge] + connected
  let center = equidistant_center(group, edge.start_point().z)
  let at_center = @topology.Vertex::at(center)
  let ends = connected.map(e => e.distance_to_with_closest_points(at_center).1)
  let mut middle = edge.distance_to_with_closest_points(at_center).1
  let origin = (ends[0] + ends[1]).divide(2.0)
  let x_dir = (ends[1] - ends[0]).normalized()
  let to_arc = origin - middle
  let z_dir = (to_arc - x_dir.multiply(to_arc.dot(x_dir))).normalized()
  let split_plane = @geometry.Plane::new(origin~, x_dir~, z_dir~)
  let trimmed = connected.map(e => {
    let pieces = e.split(ByPlane(split_plane)).to_array()
    match pieces.iter().find_first(p => p is Edge(_)) {
      Some(Edge(piece)) => piece
      _ => raise @geometry.ValueError("Invalid geometry to create the end arc")
    }
  })
  if invert {
    middle = center.multiply(2.0) - middle
  }
  let arc = @topology.Edge::make_three_point_arc(ends[0], middle, ends[1])
  let others = parent
    .edges()
    .to_array()
    .filter(e => !group.iter().any(g => g.is_same(e)))
  let wires = @topology.Wire::combine(anys(trimmed + [arc] + others)).to_array()
  wires.sort_by((a, b) => b.length().compare(a.length()))
  let mut face = @topology.Face::new(wires[0], inner_wires=wires[1:].to_owned())
  let reference = parent.faces()
  if reference.length() > 0 &&
    (reference[0].normal_at() - face.normal_at()).length() > 1.0e-6 {
    face = face.negate()
  }
  { base: @topology.Compound::new([face]), }
}
