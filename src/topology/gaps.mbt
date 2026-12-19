// Gaps earlier ports left: build123d's Shape.tessellate_with_uvs
// (topology/shape_core.py), Face.uv_face_with_map (two_d.py, with
// sheet_utils._uv_topods_face_with_map behind it) and the whole-turn case
// of operations_sheet._wrap_strip, which build123d writes through UVFrame.
//
// API differences: uv_face_with_map's keys are the source edges'
// `hash_code()`s (build123d's `hash(edge.wrapped)`), in a Map that keeps
// build123d's dict order.

///|
/// One face's share of the atlas: where its uvs start, how many, and the
/// arc lengths giving its size.
priv struct UVRange {
  start : Int32
  count : Int32
  w : Double
  h : Double
}

///|
/// Triangulate the faces with per-vertex normals and texture coordinates
/// (build123d `tessellate_with_uvs`): each face's uv parameters are
/// normalized to [0, 1] and, with `atlas_packing`, packed into one atlas in
/// which each face keeps the aspect ratio of the arc lengths of its
/// iso-curves, inset by `atlas_gutter` on every side. Returns the vertices,
/// the triangles, the normals and the uvs.
impl ShapeLike with fn tessellate_with_uvs(
  self,
  tolerance,
  angular_tolerance~ = 0.1,
  atlas_packing~ = true,
  atlas_gutter~ = 0.0,
) {
  if self.is_empty() {
    raise value_error("Cannot tessellate an empty shape")
  }
  let buf = take_buffer(
    raw_gaps_tessellate_uvs(raw_of(self), tolerance, angular_tolerance),
  )
  let vertices : Array[@geometry.Vector] = []
  let triangles : Array[(Int32, Int32, Int32)] = []
  let normals : Array[@geometry.Vector] = []
  let uvs : Array[(Double, Double)] = []
  let ranges : Array[UVRange] = []
  let nfaces = buf[0].to_int()
  let mut at = 1
  for _ in 0..<nfaces {
    let n = buf[at].to_int()
    let nt = buf[at + 1].to_int()
    let has_uv = buf[at + 2] > 0.5
    let arc_w = buf[at + 3]
    let arc_h = buf[at + 4]
    at += 5
    let offset = vertices.length()
    for i in 0..<n {
      vertices.push(vec_at(buf, at + 3 * i))
    }
    at += 3 * n
    for i in 0..<n {
      normals.push(vec_at(buf, at + 3 * i))
    }
    at += 3 * n
    if has_uv {
      ranges.push({ start: uvs.length(), count: n, w: arc_w, h: arc_h, })
      for i in 0..<n {
        uvs.push((buf[at + 2 * i], buf[at + 2 * i + 1]))
      }
      at += 2 * n
    } else {
      for _ in 0..<n {
        uvs.push((0.0, 0.0))
      }
      ranges.push({ start: uvs.length() - n, count: n, w: 1.0, h: 1.0, })
    }
    for i in 0..<nt {
      triangles.push(
        (
          buf[at + 3 * i].to_int() + offset,
          buf[at + 3 * i + 1].to_int() + offset,
          buf[at + 3 * i + 2].to_int() + offset,
        ),
      )
    }
    at += 3 * nt
  }
  if atlas_packing && !ranges.is_empty() {
    // each face a rectangle of its arc lengths, packed and the packed
    // extent normalized into [0, 1]
    let positions = pack2d(ranges, r => r.w, r => r.h)
    let mut pack_w = 0.0
    let mut pack_h = 0.0
    for i, r in ranges {
      pack_w = pack_w.max(positions[i].0 + r.w)
      pack_h = pack_h.max(positions[i].1 + r.h)
    }
    let mut scale = pack_w.max(pack_h)
    if scale < @geometry.tolerance {
      scale = 1.0
    }
    let inv_scale = 1.0 / scale
    for i, r in ranges {
      let (px, py) = positions[i]
      // the island inset by the gutter, never by more than half of it
      let mut bw = r.w * inv_scale
      let mut bh = r.h * inv_scale
      let gutter_u = atlas_gutter.min(bw * 0.5)
      let gutter_v = atlas_gutter.min(bh * 0.5)
      let bx = px * inv_scale + gutter_u
      let by = py * inv_scale + gutter_v
      bw -= 2.0 * gutter_u
      bh -= 2.0 * gutter_v
      for j in r.start..<(r.start + r.count) {
        let (u, v) = uvs[j]
        uvs[j] = (u * bw + bx, v * bh + by)
      }
    }
  }
  (vertices, triangles, normals, uvs)
}

///|
/// The planar uv face (`uv_face`) with, for each source edge, that edge as
/// this face holds it and the edge of the uv face it became (build123d
/// `Face.uv_face_with_map`): the wire and face builders may replace the
/// edges they are given, so they are matched after construction. Keyed by
/// the source edge's `hash_code()`, which a seam's two occurrences share.
///
/// Raises ValueError if a uv edge can't be matched to exactly one edge of
/// the uv face.
pub fn Face::uv_face_with_map(
  self : Face,
) -> (Face, Map[Int64, (Edge, Edge)]) raise {
  needs_geometry(self, "surface")
  let raw = raw_sheet_uv_face_with_map(self.data.raw)
  if raw_is_null(raw) {
    raise value_error(last_error())
  }
  let parts = raw_children(raw)
  let face : Face = { data: ShapeData::new(parts[0]), }
  let map : Map[Int64, (Edge, Edge)] = {}
  for i = 1; i + 1 < parts.length(); i = i + 2 {
    let source : Edge = { data: ShapeData::new(parts[i]), }
    let uv : Edge = { data: ShapeData::new(parts[i + 1]), }
    map.set(source.hash_code(), (source, uv))
  }
  (face, map)
}

///|
/// `_wrap_strip` as build123d does it, through UVFrame: the strip moved
/// into the frame of the roll and written onto the bend's cylinder through
/// the affine map from distance past the near line to angle. UVFrame lays
/// a strip going a whole turn round with a seam edge where its sides meet,
/// and refuses one going further.
fn wrap_strip_through_uv_frame(
  strip : Face,
  near : @geometry.Vector,
  across : @geometry.Vector,
  normal : @geometry.Vector,
  angle : Double,
  surface_radius : Double,
  allowance : Double,
) -> Face raise {
  let sign = if angle > 0.0 { 1.0 } else { -1.0 }
  let along = across.cross(normal).multiply(sign).normalized()
  let spoke = normal.multiply(-sign).normalized()
  let axis_point = near + normal.multiply(surface_radius * sign)
  let cylinder : Face = typed(
    raw_gaps_roll_cylinder(xyz([axis_point, along, spoke]), surface_radius),
    Face,
    "wrap_strip",
  )
  let frame = @geometry.Plane::new(
    origin=near,
    x_dir=across,
    z_dir=across.cross(along),
  )
  let flat : Face = typed(
    raw_transform(strip.data.raw, loc_parts(frame.location().inverse()), false),
    Face,
    "wrap_strip",
  )
  let turn = angle.abs() * @math.PI / 180.0 / allowance
  let to_angle = @geometry.Matrix::from_rows([
    [turn, 0.0, 0.0, 0.0],
    [0.0, 1.0, 0.0, 0.0],
    [0.0, 0.0, 1.0, 0.0],
  ])
  let written = UVFrame::new(cylinder, Affine(to_angle)).write_face(flat)
  guard written.length() == 1 else {
    raise OcctError("rolling the strip made \{written.length()} faces, not one")
  }
  written[0]
}

///|
/// Whether a strip rolled at `angle / allowance` per unit goes a whole turn
/// round the bend or further, its sides meeting (within the tolerance) or
/// overlapping: the shim writes strips that don't directly; those that do
/// need UVFrame's seam handling.
fn strip_goes_round(
  strip : Face,
  near : @geometry.Vector,
  across : @geometry.Vector,
  angle : Double,
  surface_radius : Double,
  allowance : Double,
) -> Bool raise {
  let across = across.normalized()
  let mut low = 1.0e300
  let mut high = -1.0e300
  for p in strip.edge_polylines(1.0e-4) {
    for q in p {
      let x = (q - near).dot(across)
      low = low.min(x)
      high = high.max(x)
    }
  }
  let turn = angle.abs() * @math.PI / 180.0 / allowance
  (high - low) * turn * surface_radius >=
  2.0 * @math.PI * surface_radius - @geometry.tolerance
}
