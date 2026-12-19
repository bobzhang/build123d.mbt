// build123d's convexity of faces and vertices (two_d.py, zero_d.py; the
// edge's is in one_d.mbt) and Face.interior_point.

///|
fn convexity_of_code(code : Int32) -> @enums.Convexity raise {
  match code {
    0 => Convex
    1 => Concave
    2 => Smooth
    3 => Saddle
    _ => {
      let msg = last_error()
      raise value_error(
        if msg.has_prefix("convexity: ") {
          msg.unsafe_substring(start=11, end=msg.length())
        } else {
          msg
        },
      )
    }
  }
}

///|
/// How the material behind this face sits against it, read from the
/// surface's principal curvatures against the outward normal at nine
/// samples: Convex (a boss, a sphere), Concave (a hole), Smooth (a plane)
/// or Saddle (the inside of a torus, or a face curving both ways). The
/// face's orientation says which side is material (build123d
/// `Face.convexity`).
pub fn Face::convexity(self : Face) -> @enums.Convexity raise {
  if self.is_empty() {
    raise value_error("an empty face has no convexity")
  }
  convexity_of_code(raw_face_convexity(self.data.raw))
}

///|
/// How the shape this vertex was selected from sits around it (build123d
/// `Vertex.convexity`). Selected through a face (`face.vertices()`), or off
/// a sketch whose one face holds it, it is a corner of that face: Convex
/// at the corner of a plate, Concave at the step of an L, Smooth where the
/// boundary runs straight on. Selected off a solid or shell, it is
/// classified by the creases meeting there: Convex or Concave when they all
/// turn one way, Saddle when both kinds meet; smooth edges do not count.
pub fn Vertex::convexity(self : Vertex) -> @enums.Convexity raise {
  let face = match self.owning_face() {
    Some(f) => Some(f)
    None => self.only_face()
  }
  match face {
    Some(f) =>
      convexity_of_code(raw_vertex_corner_convexity(self.data.raw, f.data.raw))
    None => self.crease_convexity()
  }
}

///|
/// The innermost face this vertex was selected through.
fn Vertex::owning_face(self : Vertex) -> Face? {
  let path = self.data.topo_path
  for i = path.length() - 1; i >= 0; i = i - 1 {
    if path[i] is Face(f) && !f.is_empty() {
      return Some(f)
    }
  }
  None
}

///|
fn Vertex::holds(self : Vertex, shape : &AnyShape) -> Bool raise {
  Shape::of_any(shape).vertices().iter().any(v => v.is_same(self))
}

///|
/// The one face of a parent with no solids or shells (a sketch, a lone
/// face) that holds this vertex.
fn Vertex::only_face(self : Vertex) -> Face? raise {
  let parent = match ShapeLike::topo_parent(self) {
    Some(p) if !p.is_empty() => p
    _ => return None
  }
  if parent.solids().length() > 0 || parent.shells().length() > 0 {
    return None
  }
  let holding = parent.faces().to_array().filter(f => self.holds(f))
  if holding.length() > 1 {
    raise value_error(
      "this vertex is a corner of \{holding.length()} faces of the \{AnyShape::class_type(parent)} it was selected from, and classifies differently in each - select it through the face meant",
    )
  }
  holding.get(0)
}

///|
/// Classify by the creases meeting at this vertex of a solid or shell.
fn Vertex::crease_convexity(self : Vertex) -> @enums.Convexity raise {
  let parent = match ShapeLike::topo_parent(self) {
    Some(p) if !p.is_empty() => p
    _ =>
      raise value_error(
        "this vertex was not selected from a shape, so there is nothing to classify it against - take it from a face or solid",
      )
  }
  let edges = parent.edges().to_array().filter(e => self.holds(e))
  if edges.is_empty() {
    raise value_error("this vertex is not part of its topo_parent")
  }
  let mut convex = false
  let mut concave = false
  for e in edges {
    match convexity_of_code(raw_convexity(e.data.raw, raw_of(parent))) {
      Convex => convex = true
      Concave => concave = true
      Saddle => {
        convex = true
        concave = true
      }
      Smooth => ()
    }
  }
  match (convex, concave) {
    (true, true) => Saddle
    (true, false) => Convex
    (false, true) => Concave
    (false, false) => Smooth
  }
}

///|
/// A point on the face's material (build123d `interior_point`): the
/// parametric centre when that lies on the face, else, in parameter space,
/// halfway across the region where a line from the centre through the
/// nearest boundary point first crosses it. Unlike `center`, the result is
/// always on the face.
pub fn Face::interior_point(self : Face) -> @geometry.Vector raise {
  needs_geometry(self, "interior point")
  if self.is_inside_uv(0.5, 0.5) {
    return self.position_at(0.5, 0.5)
  }
  let (u0, u1, v0, v1) = self.uv_bounds()
  let region = self.uv_face()
  let centre = @geometry.Vector::new((u0 + u1) / 2.0, (v0 + v1) / 2.0, 0.0)
  let (_, _, nearest) = Vertex::at(centre).distance_to_with_closest_points(
    region,
  )
  let reach = @geometry.Vector::new(u1 - u0, v1 - v0, 0.0).length()
  let probe = Edge::make_line(
    centre,
    centre + (nearest - centre).normalized().multiply(reach),
  )
  let pieces = ShapeOps::intersect(probe, [region])
    .to_array()
    .map(s => s.edges().to_array())
    .fold(init=[], (acc, es) => acc + es)
  if pieces.is_empty() {
    raise OcctError("the face has no interior")
  }
  let mut first = pieces[0]
  let mut best = first.distance_to_point(nearest)
  for piece in pieces[1:] {
    let d = piece.distance_to_point(nearest)
    if d < best {
      first = piece
      best = d
    }
  }
  let inside = first.position_at(0.5)
  self.position_at((inside.x - u0) / (u1 - u0), (inside.y - v0) / (v1 - v0))
}

///|
/// Does this face curve away from the material behind it, as a boss or an
/// outside fillet does? (`convexity == Convex`)
pub fn Face::is_circular_convex(self : Face) -> Bool raise {
  self.convexity() == Convex
}

///|
/// Does this face curve into the material behind it, as a hole or an
/// inside fillet does? (`convexity == Concave`)
pub fn Face::is_circular_concave(self : Face) -> Bool raise {
  self.convexity() == Concave
}

///|
/// The convexity of a vertex, edge or face against the shape it was
/// selected from; other shapes have none.
pub fn convexity_of(shape : &AnyShape) -> @enums.Convexity raise {
  match Shape::of_any(shape) {
    Vertex(v) => v.convexity()
    Edge(e) => e.convexity()
    Face(f) => f.convexity()
    other =>
      raise value_error(
        "a \{other.class_type()} has no convexity - only a Vertex, Edge or Face selected from a larger shape does",
      )
  }
}

///|
/// The shapes whose convexity is `convexity` (build123d
/// `filter_by(Convexity.X)`).
pub fn[T : ShapeLike] ShapeList::filter_by_convexity(
  self : ShapeList[T],
  convexity : @enums.Convexity,
  reverse~ : Bool = false,
) -> ShapeList[T] raise {
  self.filter_by(reverse~, s => convexity_of(s) == convexity)
}
