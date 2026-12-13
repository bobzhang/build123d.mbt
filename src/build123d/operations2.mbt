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
        Some(i) => shown[i + 1:shown.length() - 1].to_string()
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
    None =>
      @topology.Face::make_rect(3.0 * size, 3.0 * size, plane=workplane)
  }
  let target_center = shape(target).center()
  let made : Array[&@topology.AnyShape] = []
  for o in objects {
    let s = shape(o)
    let towards = (target_center - s.center()).normalized()
    let direction = if workplane.to_local_coords(towards).z < 0.0 {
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
