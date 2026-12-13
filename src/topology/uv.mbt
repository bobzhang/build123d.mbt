// The remaining surface helpers of build123d's topology package:
// Face.axes_of_symmetry (two_d.py) with OrientedBoundBox.corners
// (geometry.py), and Shape.project_faces (shape_core.py).
//
// Not ported: uv_write.py and uv_offset.py (UVFrame, Face.wrap,
// Face.wrap_faces, Face.uv_face and the uv-space offsets of non-planar
// faces). They are some 3400 lines built on a parameter-space writer
// (seam and period handling, curve re-fitting through the surface's
// parametrisation, arc-length frames on developable surfaces) that has no
// counterpart in the shim yet; Face.offset_2d of a non-planar face still
// raises. Edge and Wire.intersect with faces, shells, solids and compounds
// delegate to those shapes' own intersection (one_d.mbt, intersect_1d).

///|
/// The corners of the shape's oriented bounding box (build123d
/// `OrientedBoundBox(shape).corners`): two for a line, four in polygon order
/// for a flat shape, eight otherwise.
pub fn[S : ShapeLike] oriented_box_corners(shape : S) -> Array[@geometry.Vector] raise {
  if shape.is_empty() {
    return []
  }
  let raw = check(raw_obb_corners(raw_of(shape)))
  raw_children(raw).map(r => Shape::cast_raw(r).center())
}

///|
/// The axes of symmetry of a planar face, through its centre (build123d
/// `Face.axes_of_symmetry`): each candidate direction (toward the holes'
/// centres, or toward points along the outer wire and its oriented bounding
/// box) splits the face, and the direction is kept when one half mirrored
/// covers the other.
pub fn Face::axes_of_symmetry(self : Face) -> Array[@geometry.Axis] raise {
  if self.is_empty() {
    raise value_error("Can't determine axes_of_symmetry of empty face")
  }
  if self.is_planar() is None {
    raise value_error("axes_of_symmetry only supports for planar faces")
  }
  let cog = self.center()
  let normal = self.normal_at()
  let holes = self.inner_wires().to_array()
  let cross_dirs = if !holes.is_empty() {
    let hole_faces = holes.map(w => Face::new(w))
    // Face.combined_center: the area-weighted centre
    let mut total = 0.0
    let mut weighted = @geometry.Vector::zero()
    for f in hole_faces {
      let a = f.area()
      total = total + a
      weighted = weighted + f.center().multiply(a)
    }
    let holes_centroid = weighted.multiply(1.0 / total)
    if (holes_centroid - cog).length() > @geometry.tolerance {
      [(holes_centroid - cog).normalized()]
    } else {
      hole_faces.map(f => (f.center() - cog).normalized())
    }
  } else {
    let shape_edges = self.outer_wire().edges().to_array()
    let curved = shape_edges.filter(e => {
      let t = e.geom_type() catch { _ => Other }
      t != Line
    })
    let edges = if curved.is_empty() {
      shape_edges
    } else {
      let corners = oriented_box_corners(self)
      let obb_edges = []
      for i in 0..<4 {
        obb_edges.push(Edge::make_line(corners[i], corners[(i + 1) % 4]))
      }
      [..shape_edges, ..obb_edges]
    }
    let dirs = []
    for e in edges {
      for p in [0.0, 0.5, 1.0] {
        dirs.push((e.position_at(p) - cog).normalized())
      }
    }
    dirs
  }
  let symmetry_dirs : Array[@geometry.Vector] = []
  for cross_dir in cross_dirs {
    let split_plane = @geometry.Plane::new(
      origin=cog,
      x_dir=cross_dir,
      z_dir=cross_dir.cross(normal),
    )
    let (top, bottom) = self.split_both(ByPlane(split_plane))
    if top.length() == 0 || bottom.length() == 0 {
      continue
    }
    if top.length() != bottom.length() {
      continue
    }
    let axis = @geometry.Axis::new(cog, cross_dir)
    let bottom_list = bottom.sort_by(axis).to_array()
    let flipped = ShapeList::new(
      top.to_array().map(f => ShapeLike::mirror(f, mirror_plane=split_plane)),
    )
      .sort_by(axis)
      .to_array()
    let bottom_area = bottom_list.fold(init=0.0, (s, f) => s + f.area())
    // as build123d: the area of the last pair's overlap is the one compared
    let mut intersect_area = 0.0
    for i, flipped_face in flipped {
      let intersection = flipped_face.intersect([bottom_list[i]])
      if intersection.length() == 0 {
        intersect_area = -1.0
        break
      }
      intersect_area = 0.0
      for item in intersection {
        for f in item.faces() {
          intersect_area = intersect_area + f.area()
        }
      }
    }
    if intersect_area == -1.0 {
      continue
    }
    if (intersect_area - bottom_area).abs() < @geometry.tolerance {
      if symmetry_dirs.contains(cross_dir) {
        continue
      }
      let opposite = symmetry_dirs
        .iter()
        .any(d => d.dot(cross_dir) < -1.0 + @geometry.tolerance)
      if !opposite {
        symmetry_dirs.push(cross_dir)
      }
    }
  }
  symmetry_dirs.map(d => @geometry.Axis::new(cog, d))
}

///|
fn path_wire(path : &AnyShape) -> Wire raise {
  match Shape::of_any(path) {
    Edge(e) => Wire::new([e])
    Wire(w) => w
    _ => raise value_error("path must be an Edge or a Wire")
  }
}

///|
/// Shape.project_faces: each face, drawn on Plane.XY, laid along the path
/// by its x position and projected onto the target along the surface
/// normal there; the nearest region met is kept.
fn project_faces_on(
  target : Shape,
  faces : Array[Face],
  path : &AnyShape,
  start : Double,
) -> ShapeList[Shape] raise {
  if faces.is_empty() {
    return ShapeList::new([])
  }
  let path = path_wire(path)
  let path_length = path.length()
  let shape_center = target.center()
  let first_face_min_x = faces[0].bounding_box().min.x
  let target_faces = target.faces().to_array()
  let closed = path.is_closed()
  let projected = []
  for face in faces {
    let bbox = face.bounding_box()
    let face_center_x = (bbox.min.x + bbox.max.x) / 2.0
    let mut t = start + (face_center_x - first_face_min_x) / path_length
    if closed {
      // Python's % 1.0
      t = t - t.floor()
    }
    let path_position = path.position_at(t)
    let path_tangent = path.tangent_at(position=t)
    let mut surface_point = path_position
    let mut surface_normal = @geometry.Vector::zero()
    for target_face in target_faces {
      if target_face.distance_to_point(path_position) < @geometry.tolerance {
        surface_normal = surface_normal +
          target_face.normal_at(surface_point=path_position)
      }
    }
    if surface_normal.length() < @geometry.tolerance {
      let ray = @geometry.Axis::new(path_position, shape_center - path_position)
      let hits = intersection_points_of(target, ray, @geometry.tolerance)
      if hits.is_empty() {
        raise value_error("the path's ray toward the shape's centre misses it")
      }
      surface_point = hits[0].0
      surface_normal = hits[0].1
    }
    let surface_normal = surface_normal.normalized()
    let clearance = 0.5 * (if bbox.size.x > bbox.size.y { bbox.size.x } else { bbox.size.y })
    let plane = @geometry.Plane::new(
      origin=surface_point + surface_normal.multiply(clearance),
      x_dir=path_tangent,
      z_dir=surface_normal,
    )
    let projection_face = face
      .moved(@geometry.Location::new(position=@geometry.Vector::new(-face_center_x, 0, 0)))
      .moved(@geometry.Location::from_plane(plane))
    let regions = projection_face.project_to_shape(target, surface_normal.multiply(-1.0))
    if regions.length() == 0 {
      raise value_error("a face projected onto nothing")
    }
    projected.push(regions[0])
  }
  ShapeList::new(projected)
}

///|
/// Lay a row of planar faces, drawn on Plane.XY, along `path` (an Edge or
/// Wire on this shape) and project each onto the shape along the surface
/// normal there (build123d `Shape.project_faces`). The leftmost point of
/// the faces lands `start` of the way along the path; a closed path is
/// followed round. Each result is a Face, or a Shell where a face spans
/// several faces of the shape.
pub fn Solid::project_faces(
  self : Solid,
  faces : Array[Face],
  path : &AnyShape,
  start? : Double = 0.0,
) -> ShapeList[Shape] raise {
  project_faces_on(Solid(self), faces, path, start)
}

///|
/// Compound version of `Solid::project_faces`.
pub fn Compound::project_faces(
  self : Compound,
  faces : Array[Face],
  path : &AnyShape,
  start? : Double = 0.0,
) -> ShapeList[Shape] raise {
  project_faces_on(Compound(self), faces, path, start)
}

///|
/// Shell version of `Solid::project_faces`.
pub fn Shell::project_faces(
  self : Shell,
  faces : Array[Face],
  path : &AnyShape,
  start? : Double = 0.0,
) -> ShapeList[Shape] raise {
  project_faces_on(Shell(self), faces, path, start)
}

///|
/// Face version of `Solid::project_faces`.
pub fn Face::project_faces(
  self : Face,
  faces : Array[Face],
  path : &AnyShape,
  start? : Double = 0.0,
) -> ShapeList[Shape] raise {
  project_faces_on(Face(self), faces, path, start)
}
