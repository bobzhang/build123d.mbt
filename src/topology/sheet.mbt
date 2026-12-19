// build123d's sheet-metal support in the topology layer: the sheet
// invariant on Shell (two_d.py `_make_sheet`, `_cut_sheet`, `_sewn_sheet`,
// `_merge_coplanar_faces`, `fold_lines`, `rims`), Face `fold_lines` and
// `rims`, `topo_explore_connected_faces` (one_d.py), the side of an edge a
// face's material is on (utils.py `_topods_material_side`), and the kernel
// half of sheet_utils.py: `_unfold_shell` and `is_positive_bend`, done in
// shim/sheet_shim.cpp. The parameters, the flat pattern's record and the
// operations are in src/build123d (sheet_utils.mbt, operations_sheet.mbt).
//
// A sheet carries the ShapeHistory of what became of each face (history.mbt):
// the sewing, chained after whatever boolean made a face from a previous
// one, so BuildSheet answers Select.LAST and Select.NEW from it.

///|
/// The faces of `parent` (by default the shape the edge was taken from)
/// that hold `edge`; for a moved copy of one of the parent's edges, moved
/// with it. Empty when the parent doesn't hold the edge.
pub fn topo_explore_connected_faces(
  edge : Edge,
  parent? : &AnyShape,
) -> Array[Face] raise {
  if edge.is_empty() {
    raise value_error("Can't explore from an empty edge")
  }
  let parent : &AnyShape = match parent {
    Some(p) => p
    None =>
      match edge.topo_parent() {
        Some(p) => p
        None => raise value_error("edge has no valid parent")
      }
  }
  if any_is_empty(parent) {
    raise value_error("edge has no valid parent")
  }
  let found = check(raw_sheet_connected_faces(edge.data.raw, any_raw(parent)))
  raw_children(found).map(raw => { data: ShapeData::new(raw), })
}

///|
/// The direction into the face's material across one of its edges: the
/// face normal crossed with the edge's tangent as the face walks it
/// (build123d `_topods_material_side`). A reversed or moved copy of the
/// edge gives the same answer.
pub fn Face::material_side(self : Face, edge : Edge) -> @geometry.Vector raise {
  needs_geometry(self, "material side")
  let out = FixedArray::make(3, 0.0)
  if !raw_sheet_material_side(self.data.raw, edge.data.raw, out) {
    raise value_error(last_error())
  }
  vec_at(out, 0)
}

///|
/// Whether a cylindrical face bends toward its oriented normal
/// (sheet_utils `is_positive_bend`).
pub fn Face::is_positive_bend(self : Face) -> Bool raise {
  if self.geom_type() != Cylinder {
    raise value_error("is_positive_bend takes a cylindrical face")
  }
  let positive = raw_sheet_is_positive_bend(self.data.raw)
  check_ok()
  positive
}

///|
/// Whether two shapes are the same kernel shape, wherever each is placed
/// (OpenCascade's IsPartner, build123d's `find_same_topods` fallback).
pub fn is_partner(a : &AnyShape, b : &AnyShape) -> Bool {
  if any_is_empty(a) || any_is_empty(b) {
    return false
  }
  raw_sheet_is_partner(any_raw(a), any_raw(b))
}

///|
/// Whether two faces are the same kernel face, wherever each is placed;
/// what a flat pattern's face map keys on.
pub fn Face::is_partner(self : Face, other : Face) -> Bool {
  is_partner(self, other)
}

///|
/// The shapes this one was extracted through, outermost first (build123d
/// `topo_path`).
pub fn[S : ShapeLike] topo_path_of(shape : S) -> Array[Shape] {
  data_of(shape).topo_path.copy()
}

///|
/// The two coplanar flats an edge lies between, if that is what it does.
fn coplanar_pair(edge : Edge, sheet : &AnyShape) -> (Face, Face)? raise {
  let beside = topo_explore_connected_faces(edge, parent=sheet)
  if beside.length() != 2 || beside.iter().any(f => f.geom_type() != Plane) {
    return None
  }
  let n0 = beside[0].normal_at(surface_point=beside[0].center())
  let n1 = beside[1].normal_at(surface_point=beside[1].center())
  if n0.cross(n1).length() > @geometry.tolerance {
    return None
  }
  Some((beside[0], beside[1]))
}

///|
/// The lines this sheet can be folded on: straight edges shared by two flats
/// that still lie in one plane.
pub fn Shell::fold_lines(self : Shell) -> ShapeList[Edge] raise {
  let out = []
  for edge in self.edges() {
    if edge.geom_type() == Line && coplanar_pair(edge, self) is Some(_) {
      out.push(edge)
    }
  }
  ShapeList::new(out)
}

///|
/// The free edges of this sheet's flats: what `flange` and `hem` consume.
/// The free edges of bends are not rims.
pub fn Shell::rims(self : Shell) -> ShapeList[Edge] raise {
  let out = []
  for edge in self.edges() {
    let beside = topo_explore_connected_faces(edge, parent=self)
    if beside.length() == 1 && beside[0].geom_type() == Plane {
      out.push(edge)
    }
  }
  ShapeList::new(out)
}

///|
/// The shell this face was taken from, for questions about its neighbours.
fn Face::sheet_selected_from(self : Face) -> Shape raise {
  match self.topo_parent() {
    Some(parent) =>
      if !parent.is_empty() &&
        (parent.faces().length() >= 2 || parent is Shell(_)) {
        return parent
      }
    None => ()
  }
  raise value_error(
    "this face was not selected from a sheet, so its neighbours are unknown - take it from the sheet, as in sheet.flats()[0]",
  )
}

///|
/// The straight edges this flat shares with a coplanar flat of its sheet.
/// The face has to have been taken from its sheet (`sheet.flats()`); the
/// lines carry the face on their route, so `bend` keeps this face still.
pub fn Face::fold_lines(self : Face) -> ShapeList[Edge] raise {
  let sheet = self.sheet_selected_from()
  let out = []
  for edge in self.edges() {
    if edge.geom_type() != Line {
      continue
    }
    match coplanar_pair(edge, sheet) {
      Some((a, b)) => if !a.is_same(self) || !b.is_same(self) { out.push(edge) }
      None => ()
    }
  }
  ShapeList::new(out)
}

///|
/// The free edges of this flat, free of the whole sheet it was taken from.
pub fn Face::rims(self : Face) -> ShapeList[Edge] raise {
  let sheet = self.sheet_selected_from()
  let out = []
  for edge in self.edges() {
    if topo_explore_connected_faces(edge, parent=sheet).length() == 1 {
      out.push(edge)
    }
  }
  ShapeList::new(out)
}

///|
/// Union touching coplanar faces (build123d `_merge_coplanar_faces`). With
/// `fresh`, only pairs with one of those faces in them are joined, so the
/// seams already in a sheet stay where they are.
pub fn merge_coplanar_faces(
  faces : Array[Face],
  fresh? : Array[Face],
) -> Array[Face] raise {
  let merged = faces.copy()
  let movable = merged.map(face => {
    match fresh {
      None => true
      Some(list) => list.iter().any(other => face.is_same(other))
    }
  })
  let mut changed = true
  while changed {
    changed = false
    for i in 0..<merged.length() {
      let first = merged[i]
      if first.geom_type() != Plane {
        continue
      }
      for j in (i + 1)..<merged.length() {
        let second = merged[j]
        if second.geom_type() != Plane ||
          !(movable[i] || movable[j]) ||
          !first.is_coplanar(second.to_plane()) ||
          first.distance_to(second) > @geometry.tolerance {
          continue
        }
        let union = first.fuse([second]).clean()
        let fused = union.faces()
        if fused.length() == 1 {
          // the face carries the record of the fuse that made it
          fused[0].data.made_by(union.history())
          merged[i] = fused[0]
          movable[i] = true
          merged.remove(j) |> ignore
          movable.remove(j) |> ignore
          changed = true
          break
        }
      }
      if changed {
        break
      }
    }
  }
  merged
}

///|
/// Sew faces into a sheet metal reference shell (build123d
/// `Shell._make_sheet`): planar and cylindrical faces sewn into one
/// connected, manifold, valid shell. `merge_coplanar` joins every pair of
/// touching coplanar faces first; `merge` joins only pairs one of those
/// faces is in.
pub fn Shell::make_sheet(
  faces : Array[Face],
  merge_coplanar~ : Bool = false,
  merge? : Array[Face],
) -> Shell raise {
  let faces = if merge_coplanar {
    merge_coplanar_faces(faces)
  } else {
    match merge {
      Some(fresh) if fresh.length() > 0 => merge_coplanar_faces(faces, fresh~)
      _ => faces
    }
  }
  // a fused face carries the record of its fuse, a trimmed one of its cut
  let records = []
  for face in faces {
    if face.data.history is Some(h) {
      records.push(h)
    }
  }
  Shell::sewn_sheet(faces, records)
}

///|
/// Sew faces into a sheet, check the invariant, and record the sewing
/// after `records`, the histories of whatever booleans made `faces` from
/// the sheet's previous faces (build123d `_sewn_sheet`).
fn Shell::sewn_sheet(
  faces : Array[Face],
  records : Array[ShapeHistory],
) -> Shell raise {
  if faces.is_empty() {
    return { data: ShapeData::empty(), }
  }
  for face in faces {
    match face.geom_type() {
      Plane => ()
      Cylinder =>
        match face.radius() {
          Some(r) if r > 0.0 => ()
          _ =>
            raise value_error(
              "a sheet's cylindrical faces need a positive radius",
            )
        }
      _ => raise value_error("a sheet has only planar and cylindrical faces")
    }
  }
  let sewn = Shape::cast_raw(
    check(raw_sew_recorded(raws_of(faces), @geometry.tolerance)),
  )
  let sewing = taken_history(faces.map(f => f.data.raw), [])
  let shell : Shell = match sewn {
    Face(f) => Shell::from_face(f)
    Shell(s) => s
    _ => raise value_error("Sheet faces must sew into one connected shell")
  }
  if !shell.is_valid() {
    raise value_error("Sheet faces produced an invalid shell")
  }
  for edge in shell.edges() {
    if topo_explore_connected_faces(edge, parent=shell).length() > 2 {
      raise value_error("Sheet faces produced non-manifold topology")
    }
  }
  let record = ShapeHistory::new()
  for earlier in records {
    ignore(record.merge(Some(earlier)))
  }
  shell.data.made_by(Some(record.merge(sewing)))
  shell
}

///|
/// Trim this sheet with cutters, keeping its flats and bends (build123d
/// `Shell._cut_sheet`): a Solid cuts every face it passes through, a Face
/// only the planar sheet faces it is coplanar with.
pub fn Shell::cut_sheet(self : Shell, cutters : Array[Shape]) -> Shell raise {
  let mut remaining = self.faces().to_array()
  let records = []
  let solids : Array[&AnyShape] = []
  let planes : Array[Face] = []
  for cutter in cutters {
    match cutter {
      Face(f) => planes.push(f)
      other => if other.dim() == Some(3) { solids.push(other) }
    }
  }
  if solids.length() > 0 {
    let trimmed = []
    for face in remaining {
      let result = face.cut(solids)
      trimmed.append(result.faces().to_array())
      if result.history() is Some(h) {
        records.push(h)
      }
    }
    remaining = trimmed
  }
  if planes.length() > 0 {
    let trimmed = []
    let used = Array::make(planes.length(), false)
    for face in remaining {
      let matching : Array[&AnyShape] = []
      for i, cutter in planes {
        if face.geom_type() == Plane &&
          cutter.geom_type() == Plane &&
          face.is_coplanar(cutter.to_plane()) {
          used[i] = true
          matching.push(cutter)
        }
      }
      if matching.is_empty() {
        trimmed.push(face)
        continue
      }
      let result = face.cut(matching)
      trimmed.append(result.faces().to_array())
      if result.history() is Some(h) {
        records.push(h)
      }
    }
    if used.iter().any(u => !u) {
      raise value_error(
        "A Face cutter must be coplanar with a planar sheet face - use a Solid to cut across bends or curved faces",
      )
    }
    remaining = trimmed
  }
  Shell::sewn_sheet(remaining, records)
}

///|
/// What a face of a flat pattern developed from (sheet_utils
/// `UnfoldedFace`): the face of the folded sheet and, for a bend, its angle,
/// radii, bend line on the pattern and whether it folds toward +Z.
pub(all) struct UnfoldedFace {
  sheet_face : Face
  is_bend : Bool
  angle : Double
  inside_radius : Double
  neutral_radius : Double
  bend_line : Edge?
  up : Bool
}

///|
/// Develop a shell of planes and cylinders onto Plane.XY (sheet_utils
/// `_unfold_shell`). With `parameters` (thickness, k-factor, reference
/// surface) each bend is developed at its neutral radius; without, at the
/// radius of its surface. Returns the flat shell and, for each of its faces,
/// that face with what it developed from.
pub fn unfold_shell(
  shell : Shell,
  parameters? : (Double, Double, @enums.SheetSurface),
) -> (Shell, Array[(Face, UnfoldedFace)]) raise {
  if shell.is_empty() {
    raise value_error("unfold requires a non-empty Shell")
  }
  let (has, thickness, k_factor, surface) = match parameters {
    Some((t, k, s)) => (true, t, k, s)
    None => (false, 0.0, 0.5, @enums.SheetSurface::Inside)
  }
  let surface_code = match surface {
    Inside => 0
    Outside => 1
    Mid => 2
    Neutral => 3
  }
  let raw = raw_sheet_unfold(
    shell.data.raw,
    has,
    thickness,
    k_factor,
    surface_code,
  )
  if raw_is_null(raw) {
    raise value_error(last_error())
  }
  let parts = raw_children(raw)
  let count = (parts.length() - 1) / 2
  let buffer = take_buffer(11 * count)
  let flat : Shell = match Shape::cast_raw(parts[0]) {
    Shell(s) => s
    other => raise OcctError("unfold made a \{other.class_type()}")
  }
  let records = []
  for i in 0..<count {
    let flat_face : Face = { data: ShapeData::new(parts[1 + 2 * i]), }
    let source : Face = { data: ShapeData::new(parts[2 + 2 * i]), }
    let b = 11 * i
    let is_bend = buffer[b] > 0.5
    let bend_line = if is_bend {
      Some(Edge::make_line(vec_at(buffer, b + 4), vec_at(buffer, b + 7)))
    } else {
      None
    }
    records.push(
      (
        flat_face,
        {
          sheet_face: source,
          is_bend,
          angle: buffer[b + 1],
          inside_radius: buffer[b + 2],
          neutral_radius: buffer[b + 3],
          bend_line,
          up: buffer[b + 10] > 0.5,
        },
      ),
    )
  }
  (flat, records)
}

///|
/// Roll a flat strip of the blank onto a bend's cylinder exactly
/// (operations_sheet `_wrap_strip`): distance past the near line becomes
/// angle about the axis at `angle / allowance` per unit, distance along the
/// line stays distance along the axis. Holes, notches and tapers come with
/// it. `across` points away from the fixed face, `normal` is the fixed
/// face's normal (the side a positive angle folds to).
pub fn Face::wrap_strip(
  strip : Face,
  near : @geometry.Vector,
  across : @geometry.Vector,
  normal : @geometry.Vector,
  angle : Double,
  surface_radius : Double,
  allowance : Double,
) -> Face raise {
  // gaps.mbt: a strip going a whole turn round needs a seam
  if strip_goes_round(strip, near, across, angle, surface_radius, allowance) {
    return wrap_strip_through_uv_frame(
      strip, near, across, normal, angle, surface_radius, allowance,
    )
  }
  let raw = raw_sheet_wrap_strip(
    strip.data.raw,
    xyz([near, across, normal]),
    angle,
    surface_radius,
    allowance,
  )
  if raw_is_null(raw) {
    raise OcctError(last_error())
  }
  { data: ShapeData::new(raw), }
}

///|
/// The surface area of a shape integrated to a relative precision `eps`:
/// the default integrator loses ~1e-4 on faces bounded by B-splines, which
/// rolled bends and their flat patterns are.
pub fn precise_area(shape : &AnyShape, eps~ : Double = 1.0e-9) -> Double {
  if any_is_empty(shape) {
    return 0.0
  }
  raw_sheet_precise_area(any_raw(shape), eps)
}
