// build123d/topology/silhouette.py: the silhouette of a shape seen along a
// direction or from an eye point, the faces split along it, the fragments
// that face the viewer, Hit.VISIBLE projections, and the shadows faces and
// curves cast on a plane.
//
// The contour of a face comes from OpenCascade's Contap_Contour (in
// shim/leftover_shim.cpp). A walking contour is interpolated on the uv
// plane and written onto the face as its pcurve, as build123d does through
// an identity UVFrame; lines and circles are built from the geometry.
// split_by_silhouette returns the split shape and the ShapeHistory of the
// split, from each face to its fragments. Face.interior_point, which the
// facing tests sample at, is the parametric centre when it is on the face,
// else the inside point of a 24 x 24 grid nearest the centre.

///|
/// Where a shape is seen from (build123d `Viewer`): along a direction, from
/// the viewer toward the shape (parallel), or from an eye point
/// (perspective).
pub(all) enum Viewer {
  Along(@geometry.Vector)
  At(@geometry.Vector)
}

///|
/// A parallel view along `direction` (build123d `Viewer.along`).
pub fn Viewer::along(direction : @geometry.Vector) -> Viewer raise {
  Along(direction.normalized())
}

///|
/// The viewing direction through `point`, toward the shape.
pub fn Viewer::direction_at(
  self : Viewer,
  point : @geometry.Vector,
) -> @geometry.Vector raise {
  match self {
    Along(d) => d.normalized()
    At(eye) => (point - eye).normalized()
  }
}

///|
fn Viewer::raw(self : Viewer) -> (Bool, FixedArray[Double]) {
  match self {
    Along(d) => (false, pnt(d))
    At(e) => (true, pnt(e))
  }
}

///|
fn viewer_of(
  direction : @geometry.Vector?,
  eye : @geometry.Vector?,
) -> Viewer raise {
  match (direction, eye) {
    (Some(d), None) => Viewer::along(d)
    (None, Some(e)) => At(e)
    _ => raise value_error("one of direction or eye must be given")
  }
}

///|
/// The contour of the face for the view, as edges on its surface
/// (build123d `contour_edges`).
pub fn contour_edges(face : Face, viewer : Viewer) -> ShapeList[Edge] raise {
  needs_geometry(face, "contour")
  let (eye, view) = viewer.raw()
  edges_of_compound(check(raw_contour_edges(face.data.raw, eye, view)))
}

///|
/// _off_the_boundary: the contour edges not running along the face's own
/// edges.
fn off_the_boundary(
  face : Face,
  edges : ShapeList[Edge],
) -> ShapeList[Edge] raise {
  let boundary = face.edges().to_array()
  let kept = []
  for edge in edges {
    let mut on_boundary = true
    for t in [0.0, 0.5, 1.0] {
      let p = Vertex::at(edge.position_at(t))
      let nearest = boundary.fold(init=1.0e300, (m, b) => {
        let d = b.distance_to(p) catch { _ => 1.0e300 }
        if d < m {
          d
        } else {
          m
        }
      })
      if !(nearest < @geometry.tolerance) {
        on_boundary = false
        break
      }
    }
    if !on_boundary {
      kept.push(edge)
    }
  }
  ShapeList::new(kept)
}

///|
/// The silhouette of the face for the view: its contour, less any edge
/// running along one the face already has (build123d `silhouette_edges`).
pub fn silhouette_edges_of(
  face : Face,
  viewer : Viewer,
) -> ShapeList[Edge] raise {
  let edges = off_the_boundary(face, contour_edges(face, viewer))
  if edges.length() == 0 {
    let (eye, view) = viewer.raw()
    let turns = raw_normal_turns_through(face.data.raw, eye, view)
    if turns < 0 {
      check_ok()
    }
    if turns == 1 {
      raise OcctError(
        "a \{geom_type_name(face.geom_type())} face turns through the viewing direction but the kernel found no contour on it",
      )
    }
  }
  edges
}

///|
/// The silhouette of the face seen along `direction` or from `eye` (one
/// of them): the curves on its surface where the normal is perpendicular
/// to the line of sight, less those along the face's own boundary
/// (build123d `Face.silhouette_edges`).
pub fn Face::silhouette_edges(
  self : Face,
  direction? : @geometry.Vector,
  eye? : @geometry.Vector,
) -> ShapeList[Edge] raise {
  silhouette_edges_of(self, viewer_of(direction, eye))
}

///|
/// The shape with each face split along its silhouette, and the record of
/// the split: which fragments each face became (build123d
/// `split_by_silhouette`). With no silhouette to split along, the shape
/// itself and a record that changes nothing.
pub fn split_by_silhouette(
  shape : &AnyShape,
  viewer : Viewer,
) -> (Shape, ShapeHistory) raise {
  let s = Shape::of_any(shape)
  let tools = []
  for face in s.faces() {
    for edge in silhouette_edges_of(face, viewer) {
      tools.push(edge.data.raw)
    }
  }
  if tools.is_empty() {
    return (s, ShapeHistory::new(before=[s]))
  }
  let result = Shape::cast_raw(
    check(raw_split_by_edges(raw_of(s), FixedArray::from_array(tools))),
  )
  let history = match taken_history([raw_of(s)], []) {
    Some(h) => h
    None => ShapeHistory::new(before=[s])
  }
  (result, history)
}

///|
/// The faces that look toward the viewer (build123d `front_facing`).
pub fn front_facing(
  faces : ShapeList[Face],
  viewer : Viewer,
) -> ShapeList[Face] raise {
  let (eye, view) = viewer.raw()
  let kept = []
  for face in faces {
    let r = raw_front_facing(face.data.raw, eye, view)
    if r < 0 {
      check_ok()
    }
    if r == 1 {
      kept.push(face)
    }
  }
  ShapeList::new(kept)
}

///|
/// The faces of the shape, split along its silhouette, that look toward
/// the viewer (build123d `visible_faces`).
pub fn visible_faces(
  shape : &AnyShape,
  viewer : Viewer,
) -> ShapeList[Face] raise {
  front_facing(split_by_silhouette(shape, viewer).0.faces(), viewer)
}

///|
fn max_dimension(shapes : Array[&AnyShape]) -> Double raise {
  Compound::new(shapes).bounding_box(optimal=true).diagonal()
}

///|
fn faces_compound(faces : ShapeList[Face]) -> Compound raise {
  Compound::new(faces.to_array().map(f => (f : &AnyShape)))
}

///|
/// _shadows: the volume behind each face along the direction.
fn shadows(
  faces : Array[Face],
  direction : @geometry.Vector,
  reach : Double,
) -> Array[Solid] raise {
  faces.map(face => Solid::extrude(face, direction.multiply(reach)))
}

///|
/// The parts of the target's surface the profile covers that a viewer
/// behind it, looking along `direction`, sees, nearest first (build123d
/// `visible_regions`).
pub fn visible_regions(
  profile : Face,
  target : &AnyShape,
  direction : @geometry.Vector,
) -> ShapeList[Face] raise {
  let viewer = Viewer::along(direction)
  let dir = viewer.direction_at(@geometry.Vector::zero())
  let front = visible_faces(target, viewer)
  if front.length() == 0 {
    return ShapeList::new([])
  }
  let regions = profile.project_to_shape(faces_compound(front), dir)
  let faces = []
  for region in regions {
    for f in region.faces() {
      faces.push(f)
    }
  }
  let reach = max_dimension([profile, target])
  let shadow = shadows(faces, dir, reach)
  let kept = []
  for index, face in faces {
    let others = []
    for other, s in shadow {
      if other != index {
        others.push((s : &AnyShape))
      }
    }
    let remain = if others.is_empty() {
      Shape::Face(face)
    } else {
      face.cut(others)
    }
    for piece in remain.faces() {
      if piece.area() > @geometry.tolerance {
        kept.push(piece)
      }
    }
  }
  ShapeList::new(kept).sort_by(@geometry.Axis::new(profile.center(), dir))
}

///|
/// The projection of the curve onto the parts of the target a viewer
/// behind it, looking along `direction`, sees (build123d `visible_curves`).
pub fn visible_curves(
  curve : Wire,
  target : &AnyShape,
  direction : @geometry.Vector,
) -> ShapeList[Wire] raise {
  let viewer = Viewer::along(direction)
  let dir = viewer.direction_at(@geometry.Vector::zero())
  let front = visible_faces(target, viewer)
  if front.length() == 0 {
    return ShapeList::new([])
  }
  let own_center = curve.center()
  let pieces = curve
    .project_to_shape(faces_compound(front), direction=dir)
    .to_array()
    .filter(piece => (piece.center() - own_center).dot(dir) >= 0.0)
  let reach = max_dimension([curve, target])
  let front_faces = front.to_array()
  let shadow = shadows(front_faces, dir, reach)
  let kept : Array[&AnyShape] = []
  for piece in pieces {
    for edge in piece.edges() {
      let middle = Vertex::at(edge.position_at(0.5))
      let mut host = 0
      let mut best = 1.0e300
      for i, face in front_faces {
        let d = face.distance_to(middle)
        if d < best {
          best = d
          host = i
        }
      }
      let others = []
      for i, s in shadow {
        if i != host {
          others.push((s : &AnyShape))
        }
      }
      let remain = if others.is_empty() {
        Shape::Edge(edge)
      } else {
        edge.cut(others)
      }
      for e in remain.edges() {
        if e.length() > @geometry.tolerance {
          kept.push(e)
        }
      }
    }
  }
  if kept.is_empty() {
    ShapeList::new([])
  } else {
    Wire::combine(kept)
  }
}

///|
/// The silhouette of the shape on the plane, seen from the shape's side:
/// the faces that look toward the plane, projected onto it and fused
/// (build123d `silhouette_on_plane`).
pub fn silhouette_on_plane(
  shape : &AnyShape,
  plane : @geometry.Plane,
) -> ShapeList[Face] raise {
  let s = Shape::of_any(shape)
  let above = plane.to_local_coords(s.center()).z > 0.0
  let direction = if above { -plane.z_dir } else { plane.z_dir }
  let front = visible_faces(s, Viewer::along(direction))
  if front.length() == 0 {
    return ShapeList::new([])
  }
  let to_plane = @geometry.Location::from_plane(plane)
  let footprint = s.moved(to_plane.inverse()).bounding_box(optimal=false)
  let depth = if above { footprint.min.z - 1.0 } else { footprint.max.z + 1.0 }
  let half_width = footprint.size.x + 0.5
  let half_height = footprint.size.y + 0.5
  let fc = footprint.center()
  let screen = Face::make_rect(2.0 * half_width, 2.0 * half_height)
    .moved(
      @geometry.Location::new(position=@geometry.Vector::new(fc.x, fc.y, depth)),
    )
    .moved(to_plane)
  let flat = []
  for fragment in front {
    for region in fragment.project_to_shape(screen, direction) {
      for f in region.faces() {
        flat.push(f)
      }
    }
  }
  if flat.is_empty() {
    return ShapeList::new([])
  }
  let union = if flat.length() > 1 {
    flat[0]
    .fuse(flat.iter().drop(1).map(f => (f : &AnyShape)).collect())
    .clean()
  } else {
    Shape::Face(flat[0])
  }
  union
  .moved(@geometry.Location::new(position=plane.z_dir.multiply(-depth)))
  .faces()
}

///|
/// The shadow a face casts on a screen along a direction: the face split
/// along its silhouette, each fragment that isn't edge-on projected, and
/// the shadows fused (build123d `face_shadow`).
pub fn face_shadow(
  face : Face,
  screen : Face,
  direction : @geometry.Vector,
) -> ShapeList[Face] raise {
  let fragments = if face.is_planar() is Some(_) {
    [face]
  } else {
    split_by_silhouette(face, Viewer::along(direction)).0.faces().to_array()
  }
  let shadows = []
  for fragment in fragments {
    if edge_on(fragment, direction) {
      continue
    }
    for piece in fragment.project_to_shape(screen, direction) {
      for f in piece.faces() {
        shadows.push(f)
      }
    }
  }
  if shadows.length() > 1 {
    shadows[0]
    .fuse(shadows.iter().drop(1).map(f => (f : &AnyShape)).collect())
    .clean()
    .faces()
  } else {
    ShapeList::new(shadows)
  }
}

///|
/// The shadow an edge casts on a plane along a direction (build123d
/// `curve_shadow`): its curve projected onto the plane; an edge-on planar
/// curve casts the segment spanning its extent across the direction.
pub fn curve_shadow(
  edge : Edge,
  plane : @geometry.Plane,
  direction : @geometry.Vector,
) -> Array[Edge] raise {
  let mut edge = edge
  match edge.common_plane() {
    Some(curve_plane) if curve_plane.z_dir.dot(direction).abs() <
      @geometry.tolerance => {
      let across = curve_plane.z_dir.cross(direction).normalized()
      let frame = @geometry.Plane::new(
        origin=edge.position_at(0.0),
        x_dir=across,
        z_dir=direction,
      )
      let to_frame = @geometry.Location::from_plane(frame)
      let extent = edge.moved(to_frame.inverse()).bounding_box(optimal=true)
      if extent.size.x < @geometry.tolerance {
        return []
      }
      edge = Edge::make_line(
        frame.from_local_coords(@geometry.Vector::new(extent.min.x, 0, 0)),
        frame.from_local_coords(@geometry.Vector::new(extent.max.x, 0, 0)),
      )
    }
    _ => ()
  }
  let raw = raw_curve_shadow(edge.data.raw, ax2_of(plane), pnt(direction))
  guard optional_raw(raw) is Some(raw) else { return [] }
  let shadow : Edge = { data: ShapeData::new(raw), }
  if shadow.length() < @geometry.tolerance {
    return []
  }
  if shadow.geom_type() == Line {
    let key = (p : @geometry.Vector) => {
      let l = plane.to_local_coords(p)
      (
        (l.x / @geometry.tolerance).round() * @geometry.tolerance,
        (l.y / @geometry.tolerance).round() * @geometry.tolerance,
      )
    }
    let a = shadow.position_at(0.0)
    let b = shadow.position_at(1.0)
    let (ka, kb) = (key(a), key(b))
    let in_order = ka.0 < kb.0 || (ka.0 == kb.0 && ka.1 <= kb.1)
    return [
      if in_order {
        Edge::make_line(a, b)
      } else {
        Edge::make_line(b, a)
      },
    ]
  }
  [shadow]
}
