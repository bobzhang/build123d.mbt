// build123d's operations_sheet.py, continued: `miter`, `corner_relief` and
// `bend_relief`, with the parameter-space reshaping they share (a face laid
// out on its (u, v) plane, a planar boolean there, the result written back
// onto the surface - `@topology.UVFrame`, shim/sheet2_shim.cpp).
//
// As in operations_sheet.mbt, each operation is a free function for algebra
// mode taking `sheet_parameters`, and a `BuildSheet` method that takes them
// from the builder; both run one implementation with `ctx : BuildSheet?`.
// Python's single function takes a vertex, a face or a list of them; here
// they are always an array, and the checks that only a Vertex (or a Face) is
// given are left to the types.

///|
let relief_probe = 1.0e-3 // fraction of the local size used when testing for material

// ---------------------------------------------------------------------------
// Shared helpers

///|
/// Whether `edge` has `vertex` as one of its ends.
fn contains_vertex(
  edge : @topology.Edge,
  vertex : @topology.Vertex,
) -> Bool raise {
  edge.vertices().iter().any(c => vertex.is_same(c))
}

///|
/// The end of `edge` opposite `vertex`.
fn other_vertex(
  edge : @topology.Edge,
  vertex : @topology.Vertex,
) -> @topology.Vertex raise {
  for c in edge.vertices() {
    if !vertex.is_same(c) {
      return c
    }
  }
  raise sheet_error("the edge has no other end")
}

///|
/// The builder's sheet, after checking each vertex names a place on it (a
/// face rebuilt around a cut keeps its other corners where they were, though
/// none is the same vertex), or in algebra mode the shell the vertices were
/// taken from (build123d `_owning_shell` for vertices).
fn owning_shell_of_vertices(
  ctx : BuildSheet?,
  vertices : Array[@topology.Vertex],
  what : String,
) -> @topology.Shell raise {
  match ctx {
    Some(c) => {
      let sheet = c.sheet_local()
      let candidates = sheet.vertices().to_array().map(v => v.to_vector())
      for vertex in vertices {
        let p = vertex.to_vector()
        if !candidates.iter().any(q => (q - p).length() <= @geometry.tolerance) {
          raise stale(what)
        }
      }
      return sheet
    }
    None => ()
  }
  let shells = []
  for vertex in vertices {
    if vertex.topo_parent() is Some(Shell(s)) {
      shells.push(s)
    }
  }
  if shells.is_empty() || shells.length() != vertices.length() {
    raise sheet_error("\{what} must belong to a sheet Shell")
  }
  for s in shells[1:] {
    if !shells[0].is_same(s) {
      raise sheet_error("\{what} must belong to the same sheet Shell")
    }
  }
  shells[0]
}

///|
/// The direction across a fold line that points away from a planar face,
/// read from how the face walks the line (build123d `_fold_outward`).
fn fold_outward(
  face : @topology.Face,
  fold : @topology.Edge,
) -> @geometry.Vector raise {
  -face.material_side(fold)
}

///|
/// A face's normal at its centre.
fn centre_normal(face : @topology.Face) -> @geometry.Vector raise {
  face.normal_at(surface_point=face.center())
}

///|
/// The faces a boolean left.
fn shape_faces(shape : @topology.Shape) -> Array[@topology.Face] raise {
  shape.faces().to_array()
}

///|
/// The face whose outline in `face`'s parameters is `developed` - the
/// inverse of `Face.uv_face` (build123d `_onto_surface`).
fn onto_surface(
  face : @topology.Face,
  developed : @topology.Face,
) -> @topology.Face raise {
  @topology.UVFrame::identity(face).write_face(developed)[0]
}

///|
/// The most area a strip thinner than TOLERANCE can cover on a shell.
fn shell_negligible_area(shell : @topology.Shell) -> Double raise {
  let mut total = 0.0
  for edge in shell.edges() {
    total += edge.length()
  }
  @geometry.tolerance * total
}

///|
/// The flat frame of a planar or cylindrical face whose flat point (x, y)
/// lies at `origin + axes.0 * (x - origin_at.0) + axes.1 * (y - origin_at.1)`
/// as far as the face is flat; a flat axis running into a bend is scaled by
/// `scales` (build123d `_affine_frame`).
fn affine_frame(
  face : @topology.Face,
  origin : @geometry.Vector,
  axes : (@geometry.Vector, @geometry.Vector),
  scales~ : (Double, Double) = (1.0, 1.0),
  origin_at~ : (Double, Double) = (0.0, 0.0),
) -> @topology.UVFrame raise {
  let (u0, v0) = face.param_at_point(origin, normalize=false)
  let d_u = face.derivative_at(u0, v0, 1, 0, normalize=false)
  let d_v = face.derivative_at(u0, v0, 0, 1, normalize=false)
  let d_u = d_u.multiply(1.0 / d_u.dot(d_u))
  let d_v = d_v.multiply(1.0 / d_v.dot(d_v))
  let r00 = axes.0.dot(d_u) * scales.0
  let r01 = axes.0.dot(d_v) * scales.0
  let r10 = axes.1.dot(d_u) * scales.1
  let r11 = axes.1.dot(d_v) * scales.1
  let u0 = u0 - (r00 * origin_at.0 + r10 * origin_at.1)
  let v0 = v0 - (r01 * origin_at.0 + r11 * origin_at.1)
  @topology.UVFrame::affine(face, r00, r10, u0, r01, r11, v0)
}

///|
/// Rebuild a shell with some faces swapped, then re-sew (build123d
/// `_replace_relief_faces`).
fn replace_relief_faces(
  shell : @topology.Shell,
  replacements : Array[(@topology.Face, @topology.Face)],
) -> @topology.Shell raise {
  let faces = []
  for face in shell.faces() {
    match replacements.search_by(r => r.0.is_same(face)) {
      Some(i) => {
        // the replacement records that it was rebuilt from the face it
        // stands in for, so the sheet's history follows the face
        let replacement = replacements[i].1
        @topology.made_by(
          replacement,
          Some(@topology.ShapeHistory::new().add_modified(face, replacement)),
        )
        faces.push(replacement)
      }
      None => faces.push(face)
    }
  }
  let result = @topology.Shell::make_sheet(faces)
  // one relief follows another on the same shell, so each record carries
  // on from the one before it
  let record = @topology.ShapeHistory::new()
    .merge(shell.history())
    .merge(result.history())
  @topology.made_by(result, Some(record))
  result
}

// ---------------------------------------------------------------------------
// miter

///|
/// Find the flange face, rim, bend junction and side for a rim vertex
/// (build123d `_miter_support`).
fn miter_support(
  vertex : @topology.Vertex,
  target : @topology.Shell,
) -> (@topology.Face, @topology.Edge, @topology.Edge, @topology.Edge) raise {
  let candidates = []
  for face in target.faces().filter_by_geom_type(Plane) {
    if !face.vertices().iter().any(c => vertex.is_same(c)) {
      continue
    }
    let lines = face.edges().to_array().filter(e => e.geom_type() == Line)
    let bend_edges = []
    for edge in lines {
      let adjacent = neighbours(edge, target)
      if adjacent.length() == 2 &&
        adjacent.iter().any(c => is_kind(c, Cylinder) && !c.is_same(face)) {
        bend_edges.push(edge)
      }
    }
    for bend_edge in bend_edges {
      let bend_direction = bend_edge.tangent_at()
      for rim_edge in lines {
        if !contains_vertex(rim_edge, vertex) {
          continue
        }
        if neighbours(rim_edge, target).length() != 1 {
          continue
        }
        if (bend_direction.dot(rim_edge.tangent_at()).abs() - 1.0).abs() >
          @geometry.tolerance {
          continue
        }
        for side_edge in lines {
          if side_edge.is_same(rim_edge) || !contains_vertex(side_edge, vertex) {
            continue
          }
          let other = other_vertex(side_edge, vertex)
          if bend_edge.vertices().iter().any(b => other.is_same(b)) {
            candidates.push((face, rim_edge, bend_edge, side_edge))
          }
        }
      }
    }
  }
  if candidates.length() != 1 {
    raise sheet_error(
      "Each miter vertex must identify exactly one free flange rim endpoint",
    )
  }
  candidates[0]
}

///|
/// One miter: where its cut line runs and how far along the rim it eats
/// (build123d `_MiterCut`).
priv struct MiterCut {
  rim : @topology.Edge
  vertex : @topology.Vertex
  far_vertex : @topology.Vertex // the other end of the rim
  anchor : @geometry.Vector // the bend end of the cut, which does not move
  moved : @geometry.Vector // where the rim end of the cut goes
  inward : @geometry.Vector // along the rim, away from this end
}

///|
/// Which way the cut runs, from the bend toward the rim.
fn MiterCut::direction(self : MiterCut) -> @geometry.Vector raise {
  (self.moved - self.anchor).normalized()
}

///|
/// How much of the rim this miter takes.
fn MiterCut::travel(self : MiterCut) -> Double {
  (self.moved - self.vertex.to_vector()).dot(self.inward)
}

///|
/// Where a vertex goes, by place: a vertex moves to the last point recorded
/// for it.
priv struct Moves {
  items : Array[(@topology.Vertex, @geometry.Vector)]
}

///|
fn Moves::set(
  self : Moves,
  vertex : @topology.Vertex,
  point : @geometry.Vector,
) -> Unit {
  match self.items.search_by(item => item.0.is_same(vertex)) {
    Some(i) => self.items[i] = (vertex, point)
    None => self.items.push((vertex, point))
  }
}

///|
/// Where two lines in a flange's plane cross (build123d `_lines_meet`).
fn lines_meet(
  origin : @geometry.Vector,
  heading : @geometry.Vector,
  other : @geometry.Vector,
  other_heading : @geometry.Vector,
) -> @geometry.Vector raise {
  let first = @geometry.Axis::new(origin, heading)
  let second = @geometry.Axis::new(other, other_heading)
  match first.intersect(Ax(second)) {
    Some(Vec(meeting)) => meeting
    _ => raise sheet_error("the miter cuts on this flange run parallel")
  }
}

///|
/// Send a miter that eats past the rim to where its cut really ends: two
/// that pass each other meet inside the flange, a lone one leaves through
/// the side beyond the rim (build123d `_meet_crossing_miters`).
fn meet_crossing_miters(
  face : @topology.Face,
  cuts : Array[MiterCut],
  replacements : Moves,
) -> Unit raise {
  let paired = []
  for index, first in cuts {
    if paired.contains(index) {
      continue // already met by the miter at the other end of its rim
    }
    let mut found = None
    for other in (index + 1)..<cuts.length() {
      if cuts[other].rim.is_same(first.rim) {
        found = Some(other)
        break
      }
    }
    match found {
      Some(f) => {
        let partner = cuts[f]
        paired.push(f)
        if first.travel() + partner.travel() <=
          first.rim.length() + @geometry.tolerance {
          continue
        }
        let meeting = lines_meet(
          first.anchor,
          first.direction(),
          partner.anchor,
          partner.direction(),
        )
        replacements.set(first.vertex, meeting)
        replacements.set(partner.vertex, meeting)
      }
      None =>
        if first.travel() > first.rim.length() + @geometry.tolerance {
          // the cut passes the far end of the rim and leaves through the
          // side beyond it, taking the whole rim with it
          let mut far_side = None
          for edge in face.edges() {
            if !edge.is_same(first.rim) &&
              contains_vertex(edge, first.far_vertex) {
              far_side = Some(edge)
              break
            }
          }
          guard far_side is Some(far_side) else {
            raise sheet_error("the flange has no side past the rim")
          }
          let meeting = lines_meet(
            first.anchor,
            first.direction(),
            far_side.position_at(0.0),
            far_side.tangent_at(),
          )
          replacements.set(first.vertex, meeting)
          replacements.set(first.far_vertex, meeting)
        }
    }
  }
}

///|
/// A flange with some of its corners moved, the rest of its outline kept:
/// only edges ending on a moved corner are redrawn, as straight lines, and
/// the holes come along untouched (build123d `_remodel_flange`).
fn remodel_flange(face : @topology.Face, moved : Moves) -> @topology.Face raise {
  let corner = (point : @geometry.Vector) => {
    for item in moved.items {
      if (item.0.to_vector() - point).length() < @geometry.tolerance {
        return Some(item.1)
      }
    }
    None
  }
  let edges = []
  for edge in face.outer_wire().order_edges() {
    let start = edge.position_at(0.0)
    let end = edge.position_at(1.0)
    match (corner(start), corner(end)) {
      (None, None) => edges.push(edge)
      (new_start, new_end) => {
        let new_start = new_start.unwrap_or(start)
        let new_end = new_end.unwrap_or(end)
        if (new_end - new_start).length() > @geometry.tolerance {
          edges.push(@topology.Edge::make_line(new_start, new_end))
        }
      }
    }
  }
  let across = sheet_error("the miter cuts across a hole in the flange")
  let remodelled = @topology.Face::new(
    @topology.Wire::new(edges),
    inner_wires=face.inner_wires().to_array(),
  ) catch {
    _ => raise across
  }
  if !remodelled.is_valid() {
    raise across
  }
  remodelled
}

///|
/// The bend a flange folds about, and how wide it develops: its bend
/// allowance (build123d `_bend_beyond`).
fn bend_beyond(
  shell : @topology.Shell,
  fold : @topology.Edge,
  parameters : SheetMetalParameters,
) -> (@topology.Face, Double) raise {
  let bends = neighbours(fold, shell, kind=Cylinder)
  if bends.length() != 1 {
    raise sheet_error(
      "miter through_bend needs the flange to meet a single bend along its base, and \{bends.length()} were found",
    )
  }
  let cylinder = bends[0]
  match (cylinder.radius(), cylinder.width()) {
    (Some(radius), Some(width)) => {
      let neutral = neutral_radius(
        radius,
        parameters,
        cylinder.is_positive_bend(),
      )
      (cylinder, width * neutral / radius)
    }
    _ => raise sheet_error("miter through_bend expects a cylindrical bend")
  }
}

///|
/// Where a miter's cut continues across the bend, in the bend's flat frame
/// (build123d `_bend_miter_cut`).
fn bend_miter_cut(
  shell : @topology.Shell,
  cylinder : @topology.Face,
  corner : @geometry.Vector,
  inward : @geometry.Vector,
  reach : Double,
  allowance : Double,
  parameters : SheetMetalParameters,
) -> (@topology.Face, @topology.UVFrame, Double, Double) raise {
  let tangents = cylinder.edges().to_array().filter(e => e.geom_type() == Line)
  if tangents.is_empty() {
    raise sheet_error("the bend has no straight tangent edges")
  }
  let mut fold = tangents[0]
  let mut farthest = fold.distance_to_point(corner)
  for edge in tangents[1:] {
    let d = edge.distance_to_point(corner)
    if d > farthest {
      fold = edge
      farthest = d
    }
  }
  let a = fold.position_at(0.0)
  let b = fold.position_at(1.0)
  let end = if (b - corner).length() < (a - corner).length() { b } else { a }
  let (frames, _, _, _) = bend_end_frames(shell, end, -inward, parameters)
  // the frame is in developed units, so the far tangent sits one bend
  // allowance across it
  (cylinder, frames[1], reach, allowance)
}

///|
/// A bend with one end re-cut along a miter, in its development (build123d
/// `_remodel_bend`).
fn remodel_bend(
  cylinder : @topology.Face,
  frame : @topology.UVFrame,
  reach : Double,
  allowance : Double,
) -> @topology.Face raise {
  if reach.abs() < @geometry.tolerance {
    return cylinder
  }
  let developed = cylinder.uv_face()
  let corners = [
    frame.to_uv(0.0, 0.0),
    frame.to_uv(0.0, allowance),
    frame.to_uv(-reach, allowance),
  ]
  // the same way up as the development, or the fuse leaves them as two faces
  let triangle = orient_face(
    @topology.Face::new(@topology.Wire::make_polygon(corners)),
    centre_normal(developed),
  )
  let reshaped = if reach > 0.0 {
    developed.cut([triangle])
  } else {
    developed.fuse([triangle])
  }
  let pieces = shape_faces(reshaped)
  if pieces.length() != 1 {
    raise sheet_error("the miter cuts the bend into pieces")
  }
  orient_face(onto_surface(cylinder, pieces[0]), centre_normal(cylinder))
}

///|
/// Apply every miter that reaches a bend, one after another (build123d
/// `_remodel_mitered_bends`).
fn remodel_mitered_bends(
  cuts : Array[(@topology.Face, @topology.UVFrame, Double, Double)],
) -> Array[(@topology.Face, @topology.Face)] raise {
  let remodelled : Array[(@topology.Face, @topology.Face)] = []
  for cut in cuts {
    let (cylinder, frame, reach, allowance) = cut
    let index = match remodelled.search_by(item => item.0.is_same(cylinder)) {
      Some(i) => i
      None => {
        remodelled.push((cylinder, cylinder))
        remodelled.length() - 1
      }
    }
    let (source, current) = remodelled[index]
    remodelled[index] = (source, remodel_bend(current, frame, reach, allowance))
  }
  remodelled
}

///|
fn miter_impl(
  ctx : BuildSheet?,
  vertices : Array[@topology.Vertex],
  angle : Double,
  through_bend : Bool,
  sheet_parameters : SheetMetalParameters?,
) -> @topology.Shell raise {
  if vertices.is_empty() {
    raise sheet_error("miter requires at least one vertex")
  }
  if !(-90.0 < angle && angle < 90.0) {
    raise sheet_error("angle must be strictly between -90 and 90 degrees")
  }
  let parameters = if through_bend {
    Some(resolve_sheet_parameters(ctx, sheet_parameters))
  } else {
    None
  }
  let target = owning_shell_of_vertices(ctx, vertices, "miter vertices")
  let face_selections : Array[
    (
      @topology.Face,
      Array[(@topology.Edge, @topology.Edge, @topology.Edge, @topology.Vertex)],
    ),
  ] = []
  for vertex in vertices {
    let (face, rim, fold, side) = miter_support(vertex, target)
    match face_selections.search_by(item => item.0.is_same(face)) {
      Some(i) => face_selections[i].1.push((rim, fold, side, vertex))
      None => face_selections.push((face, [(rim, fold, side, vertex)]))
    }
  }
  let slope = @math.tan(radians(angle))
  let replacements : Array[(@topology.Face, Moves)] = []
  let bend_cuts = []
  for selection in face_selections {
    let (face, items) = selection
    let moves = { items: [], }
    replacements.push((face, moves))
    let cuts = []
    for item in items {
      let (rim, fold, side, vertex) = item
      let other_rim_vertex = other_vertex(rim, vertex)
      let bend_vertex = other_vertex(side, vertex)
      let at = vertex.to_vector()
      let inward = (other_rim_vertex.to_vector() - at).normalized()
      let rim_projection = at +
        inward.multiply((bend_vertex.to_vector() - at).dot(inward))
      let flange_length = (bend_vertex.to_vector() - rim_projection).length()
      let mut anchor = bend_vertex.to_vector()
      let mut reach = 0.0
      match parameters {
        Some(p) => {
          let (cylinder, allowance) = bend_beyond(target, fold, p)
          reach = allowance * slope
          anchor = anchor + inward.multiply(reach)
          moves.set(bend_vertex, anchor)
          bend_cuts.push(
            bend_miter_cut(
              target,
              cylinder,
              bend_vertex.to_vector(),
              inward,
              reach,
              allowance,
              p,
            ),
          )
        }
        None => ()
      }
      let moved = rim_projection +
        inward.multiply(flange_length * slope + reach)
      moves.set(vertex, moved)
      cuts.push({
        rim,
        vertex,
        far_vertex: other_rim_vertex,
        anchor,
        moved,
        inward,
      })
    }
    meet_crossing_miters(face, cuts, moves)
  }
  let remodelled_bends = remodel_mitered_bends(bend_cuts)
  let new_faces = []
  for face in target.faces() {
    match remodelled_bends.search_by(item => item.0.is_same(face)) {
      Some(i) => {
        new_faces.push(remodelled_bends[i].1)
        continue
      }
      None => ()
    }
    match replacements.search_by(item => item.0.is_same(face)) {
      None => new_faces.push(face)
      Some(i) =>
        new_faces.push(
          orient_face(
            remodel_flange(face, replacements[i].1),
            centre_normal(face),
          ),
        )
    }
  }
  publish(ctx, @topology.Shell::make_sheet(new_faces))
}

///|
/// Angle the sides of planar flanges (build123d `miter`, algebra mode).
/// Each vertex is an endpoint of a free flange rim, the corner where the
/// flange's free end meets a straight side running back to its bend. A
/// positive angle trims the rim toward its other end, a negative one
/// extends it; the angle (strictly between -90 and 90 degrees) is measured
/// from the side square to the rim. `through_bend` carries the cut on
/// across the bend to the fold line, as a mitered corner is on the flat
/// pattern, and needs `sheet_parameters`.
pub fn miter(
  vertices : Array[@topology.Vertex],
  angle~ : Double = 0.0,
  through_bend~ : Bool = false,
  sheet_parameters? : SheetMetalParameters,
) -> @topology.Shell raise {
  miter_impl(None, vertices, angle, through_bend, sheet_parameters)
}

///|
/// Angle the sides of the sheet's planar flanges (build123d `miter` in a
/// BuildSheet).
pub fn BuildSheet::miter(
  self : BuildSheet,
  vertices : Array[@topology.Vertex],
  angle~ : Double = 0.0,
  through_bend~ : Bool = false,
) -> @topology.Shell raise {
  miter_impl(Some(self), vertices, angle, through_bend, None)
}

// ---------------------------------------------------------------------------
// relief: shared
//
// A relief is cut in the flat blank before forming, so each face it crosses
// is trimmed inside its own (u, v) domain: laid out flat, the profile's exact
// image taken out of it by a planar boolean, and written back onto its
// surface. Every sheet face is planar or cylindrical, so the map from the
// blank's coordinates to a face's parameters is affine.

///|
/// Refuse, by name, dimension keywords a relief type does not take
/// (build123d `_reject_unwanted_relief_keywords`).
fn reject_unwanted_relief_keywords(
  relief_type : @enums.ReliefType,
  supplied : Array[(String, Double?)],
  required : Array[String],
) -> Unit raise {
  let extra = []
  for item in supplied {
    if item.1 is Some(_) && !required.contains(item.0) {
      extra.push(item.0)
    }
  }
  extra.sort()
  if !extra.is_empty() {
    raise sheet_error(
      "\{relief_type.name()} does not accept \{extra.join(", ")} - it takes \{required.join(", ")}",
    )
  }
}

///|
/// A flat profile cut out of the frame's face, or None where it misses
/// (build123d `_trim_face`).
fn trim_face(
  frame : @topology.UVFrame,
  profile : @topology.Face,
) -> @topology.Face? raise {
  let developed = frame.face.uv_face()
  let pieces = shape_faces(developed.cut([frame.lift(profile)]))
  if pieces.length() > 1 {
    raise sheet_error("the cut separates part of the face from the rest")
  }
  if pieces.is_empty() ||
    (pieces[0].area() - developed.area()).abs() < negligible_area(developed) {
    return None
  }
  Some(onto_surface(frame.face, pieces[0]))
}

///|
/// Cut a profile into every face it crosses (build123d `_trim_faces`).
fn trim_faces(
  frames : Array[@topology.UVFrame],
  profile : @topology.Face,
) -> Array[(@topology.Face, @topology.Face)] raise {
  let trimmed = []
  for frame in frames {
    match trim_face(frame, profile) {
      Some(result) => trimmed.push((frame.face, result))
      None => ()
    }
  }
  trimmed
}

///|
/// A circular relief, centred on the corner (build123d
/// `_round_relief_profile`).
fn round_relief_profile(radius : Double) -> @topology.Face raise {
  @topology.Face::new(@topology.Wire::make_circle(radius))
}

///|
/// A square relief aligned with the two bend lines (build123d
/// `_square_relief_profile`).
fn square_relief_profile(size : Double) -> @topology.Face raise {
  @topology.Face::make_rect(size, size)
}

///|
/// A slot long on the corner's diagonal (build123d
/// `_obround_relief_profile`).
fn obround_relief_profile(
  length : Double,
  width : Double,
) -> @topology.Face raise {
  let radius = width / 2.0
  let flank = length / 2.0 - radius
  let slot = @topology.Face::new(
    @topology.Wire::new([
      @topology.Edge::make_line(sv(-flank, -radius, 0), sv(flank, -radius, 0)),
      @topology.Edge::make_circle(
        radius,
        plane=@geometry.Plane::new(origin=sv(flank, 0, 0)),
        start_angle=-90.0,
        end_angle=90.0,
      ),
      @topology.Edge::make_line(sv(flank, radius, 0), sv(-flank, radius, 0)),
      @topology.Edge::make_circle(
        radius,
        plane=@geometry.Plane::new(origin=sv(-flank, 0, 0)),
        start_angle=90.0,
        end_angle=270.0,
      ),
    ]),
  )
  slot.rotate(@geometry.Axis::z(), 45.0)
}

// ---------------------------------------------------------------------------
// corner relief

///|
/// A corner of a planar face where two bends meet, laid out flat once
/// (build123d `_Corner`).
priv struct Corner {
  base : @topology.Face
  point : @geometry.Vector
  frames : Array[@topology.UVFrame] // the base's frame, then the two bends'
  flanges : Array[@topology.UVFrame] // the flats past the bends, where there are any
  axes : Array[@geometry.Vector] // the 3D directions into the two bends
  wrapped : Bool // the sheet wraps around the corner rather than stopping
}

///|
/// The normal of the plane bisecting the corner.
fn Corner::mirror_normal(self : Corner) -> @geometry.Vector raise {
  (self.axes[0].normalized() - self.axes[1].normalized()).normalized()
}

///|
/// The flat frame of the flange past a bend, in the corner's coordinates,
/// or None where nothing planar follows the bend (build123d
/// `_flange_frame`).
fn flange_frame(
  shell : @topology.Shell,
  base : @topology.Face,
  fold : @topology.Edge,
  cylinder : @topology.Face,
  corner : @geometry.Vector,
  outward : @geometry.Vector,
  flat_axes : (@geometry.Vector, @geometry.Vector),
  rolling : Double,
) -> @topology.UVFrame? raise {
  let along = fold.tangent_at()
  let mut far = None
  for candidate in cylinder.edges() {
    if candidate.geom_type() != Line {
      continue
    }
    if candidate.tangent_at().dot(along).abs() < 1.0 - @geometry.tolerance {
      continue
    }
    let planes = neighbours(candidate, shell, kind=Plane).filter(f => {
      !f.is_same(base)
    })
    if !planes.is_empty() {
      far = Some((candidate, planes[0]))
      break
    }
  }
  guard far is Some((far_edge, flat)) else { return None }
  let (u_min, u_max, _, _) = cylinder.uv_extent()
  let width = rolling * (u_max - u_min)
  let start = far_edge.position_at(0.0)
  let offset = corner - start
  let origin = start + along.multiply(offset.dot(along))
  let into = -fold_outward(flat, far_edge)
  let axes = (
    along.multiply(flat_axes.0.dot(along)) +
    into.multiply(flat_axes.0.dot(outward)),
    along.multiply(flat_axes.1.dot(along)) +
    into.multiply(flat_axes.1.dot(outward)),
  )
  let origin_at = (
    width * outward.dot(flat_axes.0),
    width * outward.dot(flat_axes.1),
  )
  Some(affine_frame(flat, origin, axes, origin_at~))
}

///|
/// Does the sheet wrap around this corner rather than stop at it
/// (build123d `_corner_is_concave`)?
fn corner_is_concave(
  base : @topology.Face,
  corner : @geometry.Vector,
  axis_dir : Array[@geometry.Vector],
) -> Bool raise {
  let shortest = @cmp.minimum(axis_dir[0].length(), axis_dir[1].length())
  let step = @cmp.maximum(shortest * 1.0e-5, 1.0e-5)
  base.is_inside(corner + (axis_dir[0] - axis_dir[1]).multiply(step))
}

///|
/// Lay a corner out flat: the frames of the base and the two bends sharing
/// the blank's coordinates with their origin on the corner, those of the
/// flanges past the bends, the directions into the bends, and whether the
/// sheet wraps around the corner (build123d `_corner_frames`/`_corner_at`).
fn corner_at(
  shell : @topology.Shell,
  base : @topology.Face,
  corner : @geometry.Vector,
  parameters : SheetMetalParameters,
) -> Corner raise {
  // the two bends whose tangent lines cross at this corner, found by line
  // rather than by adjacency: a flange gap pulls a bend back from the corner
  // without moving the line it folds about
  let touching = []
  for edge in base.edges() {
    let bends = neighbours(edge, shell, kind=Cylinder).filter(f => {
      !f.is_same(base)
    })
    if bends.is_empty() {
      continue
    }
    let start = edge.position_at(0.0)
    let along = edge.tangent_at()
    let offset = corner - start
    if (offset - along.multiply(offset.dot(along))).length() >
      @geometry.tolerance {
      continue // the corner is not on this fold line
    }
    touching.push((edge, bends[0]))
  }
  if touching.length() != 2 {
    raise sheet_error(
      "\{touching.length()} fold line(s) pass through this corner, expected 2",
    )
  }
  let axis_dir = touching.map(t => fold_outward(base, t.0).normalized())
  let bisector = (axis_dir[0] + axis_dir[1]).normalized()
  let square = (axis_dir[0] - axis_dir[1]).normalized()
  let root2 = 2.0.sqrt()
  let flat_axes = (
    (bisector + square).multiply(1.0 / root2),
    (bisector - square).multiply(1.0 / root2),
  )
  let frames = [affine_frame(base, corner, flat_axes)]
  let flanges = []
  for i, item in touching {
    let (edge, cylinder) = item
    let outward = axis_dir[i]
    // measured on the neutral axis, so the flat coordinates are the blank's
    guard cylinder.radius() is Some(radius) else {
      raise sheet_error("relief expects a cylindrical bend face")
    }
    let rolling = neutral_radius(
      radius,
      parameters,
      cylinder.is_positive_bend(),
    )
    let along = edge.tangent_at()
    let shrink = radius / rolling
    let on_bend = (
      along.multiply(flat_axes.0.dot(along)) +
      outward.multiply(flat_axes.0.dot(outward) * shrink),
      along.multiply(flat_axes.1.dot(along)) +
      outward.multiply(flat_axes.1.dot(outward) * shrink),
    )
    frames.push(affine_frame(cylinder, corner, on_bend))
    match
      flange_frame(
        shell, base, edge, cylinder, corner, outward, flat_axes, rolling,
      ) {
      Some(frame) => flanges.push(frame)
      None => ()
    }
  }
  {
    base,
    point: corner,
    frames,
    flanges,
    axes: axis_dir,
    wrapped: corner_is_concave(base, corner, axis_dir),
  }
}

///|
/// The bends meeting at a corner and the walls they carry (build123d
/// `_corner_faces`).
fn corner_faces(
  shell : @topology.Shell,
  at : Corner,
) -> Array[@topology.Face] raise {
  if at.wrapped {
    raise sheet_error(
      "the sheet wraps around this corner, so its flanges have no single gap to carry through - a constant width relief is not defined here",
    )
  }
  let faces = at.frames[1:].to_owned().map(frame => frame.face)
  for cylinder in faces.copy() {
    for edge in cylinder.edges() {
      for f in neighbours(edge, shell, kind=Plane) {
        if !f.is_same(at.base) && !faces.iter().any(g => g.is_same(f)) {
          faces.push(f)
        }
      }
    }
  }
  faces
}

///|
/// The gap the two flanges leave at a corner, measured from the sheet
/// (build123d `_flange_gap`).
fn flange_gap(
  shell : @topology.Shell,
  at : Corner,
  faces? : Array[@topology.Face],
) -> Double raise {
  let corner = at.point
  let faces = match faces {
    Some(f) => f
    None => corner_faces(shell, at)
  }
  let walls = faces.filter(f => is_kind(f, Plane))
  if walls.length() != 2 {
    raise sheet_error("corner carries \{walls.length()} wall(s), expected 2")
  }
  for edge in walls[0].edges() {
    if neighbours(edge, shell).iter().any(other => walls[1].is_same(other)) {
      raise sheet_error(
        "the flanges touch at this corner, so there is no gap between them to carry through - a constant width relief is not defined here",
      )
    }
  }
  let edges = []
  for wall in walls {
    let free = []
    for e in wall.edges() {
      if neighbours(e, shell).length() == 1 {
        free.push(e)
      }
    }
    if free.is_empty() {
      raise sheet_error("flange wall has no free edge")
    }
    let mut nearest = free[0]
    let mut best = nearest.distance_to_point(corner)
    for e in free[1:] {
      let d = e.distance_to_point(corner)
      if d < best {
        nearest = e
        best = d
      }
    }
    edges.push(nearest)
  }
  let directions = edges.map(e => e.tangent_at())
  if directions[0].cross(directions[1]).length() > @geometry.tolerance {
    raise sheet_error(
      "flange edges at this corner are not parallel, so the gap between them is not constant - a constant width relief is not defined here",
    )
  }
  edges[0].distance_to(edges[1])
}

///|
/// A solid bounded by two planes parallel to the corner's mirror plane, half
/// the flange gap either side of it, that cuts a constant width relief
/// (build123d `_constant_width_cutter`).
fn constant_width_cutter(
  shell : @topology.Shell,
  at : Corner,
  depth : Double,
) -> @topology.Shape raise {
  let base = at.base
  let corner = at.point
  let faces = corner_faces(shell, at)
  let width = flange_gap(shell, at, faces~)
  let normal = at.mirror_normal()
  let up = centre_normal(base)
  // in the base plane, along the mirror plane, pointing away from the base
  let mut along = up.cross(normal).normalized()
  if (base.center() - corner).dot(along) > 0.0 {
    along = -along
  }
  // the rounded end pulls the cut back by its own radius, so the slot has to
  // reach the far side of the corner plus that radius
  let mut reach = -1.0e308
  for face in faces {
    for vertex in face.vertices() {
      let d = (vertex.to_vector() - corner).dot(along)
      if d > reach {
        reach = d
      }
    }
  }
  let overshoot = reach + width / 2.0 + @geometry.tolerance
  let span = shell.bounding_box().diagonal()
  let length = depth + overshoot
  let body_plane = @geometry.Plane::new(
    origin=corner + along.multiply(overshoot - length / 2.0) - up.multiply(span),
    z_dir=up,
    x_dir=along,
  )
  // Face.make_rect(width, length, body_plane.rotated((0, 0, 90))): `length`
  // along the mirror plane
  let body = @topology.Solid::extrude(
    @topology.Face::make_rect(length, width, plane=body_plane),
    up.multiply(2.0 * span),
  )
  let cap_plane = @geometry.Plane::new(
    origin=corner - along.multiply(depth) - up.multiply(span),
    z_dir=up,
    x_dir=along,
  )
  let cap = @topology.Solid::make_cylinder(
    width / 2.0,
    2.0 * span,
    plane=cap_plane,
  )
  body.fuse([cap]).clean()
}

///|
/// A corner relief must remove the corner, and remove something (build123d
/// `_check_corner_detached`).
fn check_corner_detached(
  before : @topology.Shell,
  after : @topology.Shell,
  corner : @geometry.Vector,
  centred : Bool,
) -> Unit raise {
  if centred &&
    after
    .vertices()
    .iter()
    .any(v => (v.to_vector() - corner).length() < @geometry.tolerance) {
    raise sheet_error(
      "the corner vertex survived the relief - the profile closes at or before the corner instead of opening through it",
    )
  }
  if before.area() - after.area() <= shell_negligible_area(before) {
    raise sheet_error("the relief removed nothing")
  }
}

///|
/// Cut one corner, by whichever route the relief type is defined in
/// (build123d `_cut_corner_relief`).
fn cut_corner_relief(
  shell : @topology.Shell,
  vertex : @topology.Vertex,
  relief_type : @enums.ReliefType,
  profile : @topology.Face?,
  depth : Double,
  parameters : SheetMetalParameters,
  offset : Double,
) -> @topology.Shell raise {
  let corner = vertex.to_vector()
  let touching = []
  for face in shell.faces() {
    if is_kind(face, Plane) &&
      face.distance_to_point(corner) < @geometry.tolerance {
      touching.push(face)
    }
  }
  if touching.is_empty() {
    raise sheet_error(
      "corner_relief vertices must be a corner of a planar face",
    )
  }
  let mut base = touching[0]
  for face in touching[1:] {
    if face.area() > base.area() {
      base = face
    }
  }
  let at = corner_at(shell, base, corner, parameters)
  let result = if relief_type == ConstantWidth {
    let cutter = constant_width_cutter(shell, at, depth)
    let cut = shell.cut([cutter])
    let shells = cut.shells().to_array()
    if cut is Shell(s) {
      s
    } else if shells.length() == 1 {
      shells[0]
    } else {
      // flanges closed over the corner with a negative gap cross the line
      // of the relief, and the slot cuts free what lies beyond it; that
      // falls out of the blank, so only the piece the base is part of stays
      let mut far = base.vertices()[0].to_vector()
      for v in base.vertices() {
        if (v.to_vector() - corner).length() > (far - corner).length() {
          far = v.to_vector()
        }
      }
      let mut nearest = shells[0]
      let mut best = nearest.distance_to_point(far)
      for piece in shells[1:] {
        let d = piece.distance_to_point(far)
        if d < best {
          nearest = piece
          best = d
        }
      }
      nearest
    }
  } else {
    guard profile is Some(profile) else {
      raise sheet_error("no profile built for \{relief_type.name()}")
    }
    let profile = if offset != 0.0 {
      // the corner's flat axes are the miter line turned 45 degrees each
      // way, so a step along the miter is the same in x and y
      let step = offset / 2.0.sqrt()
      profile.translate(sv(step, step, 0))
    } else {
      profile
    }
    replace_relief_faces(shell, trim_faces(at.frames + at.flanges, profile))
  }
  check_corner_detached(shell, result, corner, offset == 0.0)
  result
}

///|
fn corner_relief_impl(
  ctx : BuildSheet?,
  vertices : Array[@topology.Vertex],
  relief_type : @enums.ReliefType,
  radius : Double?,
  size : Double?,
  length : Double?,
  width : Double?,
  depth : Double?,
  offset : Double,
  sheet_parameters : SheetMetalParameters?,
) -> @topology.Shell raise {
  if vertices.is_empty() {
    raise sheet_error("corner_relief requires at least one vertex")
  }
  let parameters = resolve_sheet_parameters(ctx, sheet_parameters)
  let supplied = [
    ("radius", radius),
    ("size", size),
    ("length", length),
    ("width", width),
    ("depth", depth),
  ]
  let required = match relief_type {
    Round => ["radius"]
    Square => ["size"]
    Obround => ["length", "width"]
    ConstantWidth => ["depth"]
  }
  let values : Map[String, Double] = Map([])
  for name in required {
    let value = supplied[supplied.search_by(s => s.0 == name).unwrap()].1
    guard value is Some(value) else {
      raise sheet_error("\{name} is required for \{relief_type.name()}")
    }
    if value <= 0.0 {
      raise sheet_error("\{name} must be positive")
    }
    values[name] = value
  }
  reject_unwanted_relief_keywords(relief_type, supplied, required)
  if offset != 0.0 && relief_type == ConstantWidth {
    raise sheet_error(
      "\{relief_type.name()} does not accept offset - it carries the gap between the flanges through the corner, so there is no centre to move",
    )
  }
  let mut profile = None
  let mut reach = 0.0
  match relief_type {
    Round => profile = Some(round_relief_profile(values["radius"]))
    Square => profile = Some(square_relief_profile(values["size"]))
    Obround => {
      let length = values["length"]
      let width = values["width"]
      if width >= length {
        raise sheet_error("length must exceed width")
      }
      profile = Some(obround_relief_profile(length, width))
    }
    ConstantWidth => reach = values["depth"]
  }
  // a fresh shell, so the relief's record starts at the sheet as it is
  let mut target = @topology.unrecorded(
    owning_shell_of_vertices(ctx, vertices, "corner_relief vertices"),
  )
  for vertex in vertices {
    target = cut_corner_relief(
      target, vertex, relief_type, profile, reach, parameters, offset,
    )
  }
  publish(ctx, target)
}

///|
/// Cut corner relief where two bends meet (build123d `corner_relief`,
/// algebra mode). Each vertex is a corner of a planar face with a bend on
/// both sides of it. ROUND takes `radius`, SQUARE `size`, OBROUND `length`
/// and `width` - cut on the blank and centred on the corner, or `offset`
/// along its miter line (outward when positive) - and CONSTANT_WIDTH takes
/// `depth`, carrying the gap the flanges leave through the corner.
pub fn corner_relief(
  vertices : Array[@topology.Vertex],
  relief_type~ : @enums.ReliefType = Round,
  radius? : Double,
  size? : Double,
  length? : Double,
  width? : Double,
  depth? : Double,
  offset~ : Double = 0.0,
  sheet_parameters? : SheetMetalParameters,
) -> @topology.Shell raise {
  corner_relief_impl(
    None,
    vertices,
    relief_type,
    radius,
    size,
    length,
    width,
    depth,
    offset,
    sheet_parameters,
  )
}

///|
/// Cut corner relief where two of the sheet's bends meet (build123d
/// `corner_relief` in a BuildSheet).
pub fn BuildSheet::corner_relief(
  self : BuildSheet,
  vertices : Array[@topology.Vertex],
  relief_type~ : @enums.ReliefType = Round,
  radius? : Double,
  size? : Double,
  length? : Double,
  width? : Double,
  depth? : Double,
  offset~ : Double = 0.0,
) -> @topology.Shell raise {
  corner_relief_impl(
    Some(self),
    vertices,
    relief_type,
    radius,
    size,
    length,
    width,
    depth,
    offset,
    None,
  )
}

// ---------------------------------------------------------------------------
// bend relief
//
// Flat-pattern coordinates at a bend end put the origin on the end of the
// fold line, x running along the line away from the bend and y past the line
// into the bend.

///|
/// The conventional relief size, measured from the fold line (build123d
/// `_relief_default`).
fn relief_default(
  name : String,
  bend_radius : Double,
  parameters : SheetMetalParameters,
) -> Double {
  if name == "width" || name == "radius" {
    parameters.thickness
  } else {
    bend_radius + parameters.thickness
  }
}

///|
/// A point just past a bend end and just inside the face beside it
/// (build123d `_bend_end_probe`).
fn bend_end_probe(
  point : @geometry.Vector,
  away : @geometry.Vector,
  outward : @geometry.Vector,
  step : Double,
) -> @geometry.Vector {
  point + away.multiply(step) - outward.multiply(step)
}

///|
/// The fold lines of a bend, each with the planar face it joins (build123d
/// `_bend_folds`).
fn bend_folds(
  cylinder : @topology.Face,
  shell : @topology.Shell,
) -> Array[(@topology.Edge, @topology.Face)] raise {
  let folds = []
  for edge in cylinder.edges() {
    if edge.geom_type() != Line {
      continue
    }
    let planes = neighbours(edge, shell, kind=Plane)
    if planes.length() == 1 {
      folds.push((edge, planes[0]))
    }
  }
  if folds.is_empty() {
    raise sheet_error("bend_relief expects a bend joined to a planar face")
  }
  folds
}

///|
/// Each end of a bend that stops inside material, as (point, away, radius)
/// (build123d `_bend_ends`).
fn bend_ends(
  cylinder : @topology.Face,
  shell : @topology.Shell,
) -> Array[(@geometry.Vector, @geometry.Vector, Double)] raise {
  guard cylinder.radius() is Some(radius) else {
    raise sheet_error("bend_relief takes only cylindrical bend faces")
  }
  let folds = bend_folds(cylinder, shell)
  let first = folds[0].0
  let along = first.tangent_at()
  let step = relief_probe * @cmp.minimum(first.length(), radius)
  let middle = cylinder.center()
  let ends = []
  for direction in [along, -along] {
    let found = []
    for fold in folds {
      let (edge, plane) = fold
      let c0 = edge.position_at(0.0)
      let c1 = edge.position_at(1.0)
      let point = if (c0 - middle).dot(direction) > (c1 - middle).dot(direction) {
        c0
      } else {
        c1
      }
      let outward = fold_outward(plane, edge)
      let probe = bend_end_probe(point, direction, outward, step)
      if plane.distance_to_point(probe) < step / 2.0 {
        found.push(point)
      }
    }
    if found.length() > 1 {
      raise sheet_error(
        "this bend ends with material on both sides of the fold line, which needs the sheet ripped rather than notched",
      )
    }
    if !found.is_empty() {
      ends.push((found[0], direction, radius))
    }
  }
  ends
}

///|
/// How far a face's material carries on from `start` along `outward`
/// (build123d `_base_reach`).
fn base_reach(
  base : @topology.Face,
  start : @geometry.Vector,
  outward : @geometry.Vector,
  step : Double,
) -> Double raise {
  if !base.is_inside(start + outward.multiply(step)) {
    return 0.0
  }
  let ray = @geometry.Axis::new(start, outward)
  let mut nearest = None
  for edge in base.edges() {
    for hit in edge.intersect_axis(ray) {
      if hit is Vertex(v) {
        let d = (v.to_vector() - start).dot(outward)
        if d > step {
          nearest = match nearest {
            Some(n) if n <= d => Some(n)
            _ => Some(d)
          }
        }
      }
    }
  }
  nearest.unwrap_or(0.0)
}

///|
/// Flat frames for the base and the bend meeting at the end of a fold line,
/// with a probe point past the end, the probe's step, and how far the base
/// carries on past the fold line beside the end (build123d
/// `_bend_end_frames`).
fn bend_end_frames(
  shell : @topology.Shell,
  point : @geometry.Vector,
  away : @geometry.Vector,
  parameters : SheetMetalParameters,
) -> (Array[@topology.UVFrame], @geometry.Vector, Double, Double) raise {
  let mut fold = None
  for edge in shell.edges() {
    if edge.geom_type() != Line {
      continue
    }
    let d0 = (edge.position_at(0.0) - point).length()
    let d1 = (edge.position_at(1.0) - point).length()
    if @cmp.minimum(d0, d1) > @geometry.tolerance {
      continue
    }
    if edge.tangent_at().dot(away).abs() < 1.0 - @geometry.tolerance {
      continue // a fold line crossing this one, not the one ending here
    }
    let planes = neighbours(edge, shell, kind=Plane)
    let bends = neighbours(edge, shell, kind=Cylinder)
    if planes.length() == 1 && bends.length() == 1 {
      fold = Some((edge, planes[0], bends[0]))
      break
    }
  }
  guard fold is Some((edge, base, cylinder)) else {
    raise sheet_error("no fold line ends at this point")
  }
  let outward = fold_outward(base, edge)
  guard cylinder.radius() is Some(radius) else {
    raise sheet_error("relief expects a cylindrical bend face")
  }
  // measured on the neutral axis, so the flat coordinates are the blank's
  let rolling = neutral_radius(radius, parameters, cylinder.is_positive_bend())
  let frames = [
    affine_frame(base, point, (away, outward)),
    affine_frame(
      cylinder,
      point,
      (away, outward),
      scales=(1.0, radius / rolling),
    ),
  ]
  let step = relief_probe * @cmp.minimum(edge.length(), radius)
  // the notch's open ends stop where the base does, a probe's step past it
  let setback = base_reach(base, point + away.multiply(step), outward, step)
  let reach = if setback > @geometry.tolerance { setback + step } else { 0.0 }
  (frames, bend_end_probe(point, away, outward, step), step, reach)
}

///|
/// A square-cornered notch across the fold line (build123d
/// `_bend_square_profile`).
fn bend_square_profile(
  depth : Double,
  width : Double,
  reach : Double,
) -> @topology.Face raise {
  @topology.Face::make_rect(width, depth + reach).moved(
    @geometry.Location::new(position=sv(width / 2.0, (reach - depth) / 2.0, 0)),
  )
}

///|
/// A round-ended notch across the fold line (build123d
/// `_bend_obround_profile`).
fn bend_obround_profile(
  depth : Double,
  width : Double,
  reach : Double,
) -> @topology.Face raise {
  let radius = width / 2.0
  let flank = depth - radius
  @topology.Face::new(
    @topology.Wire::new([
      @topology.Edge::make_line(sv(0, reach, 0), sv(0, -flank, 0)),
      @topology.Edge::make_circle(
        radius,
        plane=@geometry.Plane::new(origin=sv(radius, -flank, 0)),
        start_angle=180.0,
        end_angle=360.0,
      ),
      @topology.Edge::make_line(sv(width, -flank, 0), sv(width, reach, 0)),
      @topology.Edge::make_line(sv(width, reach, 0), sv(0, reach, 0)),
    ]),
  )
}

///|
/// The relief must take away the material past the end of the fold line
/// (build123d `_check_bend_end_relieved`).
fn check_bend_end_relieved(
  after : @topology.Shell,
  probe : @geometry.Vector,
  step : Double,
) -> Unit raise {
  if after.distance_to_point(probe) < step / 2.0 {
    raise sheet_error(
      "the sheet still carries on past the end of the bend - the relief did not cut it away",
    )
  }
}

///|
/// Notch one end of a fold line (build123d `_cut_bend_relief`).
fn cut_bend_relief(
  shell : @topology.Shell,
  point : @geometry.Vector,
  away : @geometry.Vector,
  relief_type : @enums.ReliefType,
  values : Map[String, Double],
  parameters : SheetMetalParameters,
) -> @topology.Shell raise {
  let (frames, probe, step, reach) = bend_end_frames(
    shell, point, away, parameters,
  )
  let profile = match relief_type {
    Round => round_relief_profile(values["radius"])
    Square => bend_square_profile(values["depth"], values["width"], reach)
    _ => bend_obround_profile(values["depth"], values["width"], reach)
  }
  // a notch stops at the fold line, so it lands on the base alone; a round
  // relief is a hole centred on the end of the line and reaches into the
  // bend as well
  let result = replace_relief_faces(shell, trim_faces(frames, profile))
  check_bend_end_relieved(result, probe, step)
  result
}

///|
fn bend_relief_impl(
  ctx : BuildSheet?,
  bends : Array[@topology.Face],
  relief_type : @enums.ReliefType,
  radius : Double?,
  depth : Double?,
  width : Double?,
  sheet_parameters : SheetMetalParameters?,
) -> @topology.Shell raise {
  if bends.is_empty() {
    raise sheet_error("bend_relief requires at least one bend face")
  }
  if bends.iter().any(bend => !is_kind(bend, Cylinder)) {
    raise sheet_error("bend_relief takes only cylindrical bend faces")
  }
  let supplied = [("radius", radius), ("depth", depth), ("width", width)]
  let required = match relief_type {
    Round => ["radius"]
    Square | Obround => ["depth", "width"]
    ConstantWidth =>
      raise sheet_error(
        "\{relief_type.name()} is only defined where two flanges meet - use corner_relief",
      )
  }
  reject_unwanted_relief_keywords(relief_type, supplied, required)
  for name in required {
    match supplied[supplied.search_by(s => s.0 == name).unwrap()].1 {
      Some(value) if value <= 0.0 =>
        raise sheet_error("\{name} must be positive")
      _ => ()
    }
  }
  let parameters = resolve_sheet_parameters(ctx, sheet_parameters)
  let mut target = owning_shell(ctx, bends, "bend_relief faces")
  // every end is measured on the shell as given, before any of the cuts
  // move the faces around
  let plans = []
  for cylinder in bends {
    for end in bend_ends(cylinder, target) {
      let (point, away, bend_radius) = end
      let values : Map[String, Double] = Map([])
      for name in required {
        values[name] = match
          supplied[supplied.search_by(s => s.0 == name).unwrap()].1 {
          Some(given) => given
          None => relief_default(name, bend_radius, parameters)
        }
      }
      if relief_type == Obround && values["depth"] <= values["width"] / 2.0 {
        raise sheet_error("depth must exceed half the width")
      }
      plans.push((point, away, values))
    }
  }
  // a fresh shell, so the record the reliefs chain up starts from this sheet
  target = @topology.unrecorded(target)
  for plan in plans {
    let (point, away, values) = plan
    target = cut_bend_relief(
      target, point, away, relief_type, values, parameters,
    )
  }
  publish(ctx, target)
}

///|
/// Cut relief where a bend ends inside the sheet (build123d `bend_relief`,
/// algebra mode). Both ends of every bend are relieved; an end that runs to
/// the edge of the blank is left alone. ROUND takes `radius` (default one
/// thickness), a hole centred on the end of the fold line; SQUARE and
/// OBROUND take `depth` (default the bend radius plus one thickness) and
/// `width` (default one thickness), a notch into the face beside the bend.
pub fn bend_relief(
  bends : Array[@topology.Face],
  relief_type~ : @enums.ReliefType = Round,
  radius? : Double,
  depth? : Double,
  width? : Double,
  sheet_parameters? : SheetMetalParameters,
) -> @topology.Shell raise {
  bend_relief_impl(
    None,
    bends,
    relief_type,
    radius,
    depth,
    width,
    sheet_parameters,
  )
}

///|
/// Cut relief where the sheet's bends end inside it (build123d
/// `bend_relief` in a BuildSheet).
pub fn BuildSheet::bend_relief(
  self : BuildSheet,
  bends : Array[@topology.Face],
  relief_type~ : @enums.ReliefType = Round,
  radius? : Double,
  depth? : Double,
  width? : Double,
) -> @topology.Shell raise {
  bend_relief_impl(Some(self), bends, relief_type, radius, depth, width, None)
}

// ---------------------------------------------------------------------------
// Generic operations on a sheet (operations_generic.py's BuildSheet and Shell
// branches of chamfer, fillet, mirror and split)

///|
/// The sheet a fillet or chamfer works on: the builder's, or in algebra mode
/// the shell the vertices were taken from.
fn sheet_corner_target(
  ctx : BuildSheet?,
  vertices : Array[@topology.Vertex],
  what : String,
) -> @topology.Shell raise {
  match ctx {
    Some(c) => {
      let sheet = c.sheet_local()
      if sheet.faces().is_empty() {
        raise sheet_error("No objects provided")
      }
      sheet
    }
    None =>
      match vertices.get(0).map(v => v.topo_parent()) {
        Some(Some(Shell(s))) => s
        Some(Some(_)) =>
          raise sheet_error("\{what} vertices must belong to a sheet Shell")
        _ => raise sheet_error("Nothing to \{what}")
      }
  }
}

///|
/// Apply a 2D corner operation to the faces holding `vertices`, each of
/// which must be on the free boundary of exactly one planar face.
fn sheet_corner_op(
  ctx : BuildSheet?,
  vertices : Array[@topology.Vertex],
  what : String,
  op : (@topology.Face, Array[@topology.Vertex]) -> @topology.Face raise,
) -> @topology.Shell raise {
  let target = sheet_corner_target(ctx, vertices, what)
  let target_faces = target.faces().to_array()
  for vertex in vertices {
    let supporting = []
    for face in target_faces {
      if face.vertices().iter().any(v => v.is_same(vertex)) {
        supporting.push(face)
      }
    }
    if supporting.length() != 1 {
      raise sheet_error(
        "BuildSheet \{what} vertices must be on the free boundary of one face",
      )
    }
    if !is_kind(supporting[0], Plane) {
      raise sheet_error("BuildSheet can only \{what} planar faces")
    }
  }
  let new_faces = []
  for face in target_faces {
    let mine = face
      .vertices()
      .to_array()
      .filter(v => vertices.iter().any(w => v.is_same(w)))
    new_faces.push(if mine.is_empty() { face } else { op(face, mine) })
  }
  match ctx {
    Some(c) => {
      c.add_to_context(face_shapes(new_faces), Replace)
      c.sheet_local()
    }
    None => @topology.Shell::make_sheet(new_faces)
  }
}

///|
/// Round corners of a sheet's planar faces (build123d `fillet` of a Shell's
/// vertices, algebra mode): the vertices must come from the sheet, each on
/// the free boundary of one planar face.
pub fn fillet_sheet(
  vertices : Array[@topology.Vertex],
  radius : Double,
) -> @topology.Shell raise {
  sheet_corner_op(None, vertices, "fillet", (face, mine) => {
    face.fillet_2d(radius, mine)
  })
}

///|
/// Round corners of the sheet's planar faces (build123d `fillet` in a
/// BuildSheet).
pub fn BuildSheet::fillet(
  self : BuildSheet,
  vertices : Array[@topology.Vertex],
  radius : Double,
) -> @topology.Shell raise {
  sheet_corner_op(Some(self), vertices, "fillet", (face, mine) => {
    face.fillet_2d(radius, mine)
  })
}

///|
/// Chamfer corners of a sheet's planar faces (build123d `chamfer` of a
/// Shell's vertices, algebra mode): `length` along `reference` (when given)
/// and `length2` - or `angle` degrees - along the other side.
pub fn chamfer_sheet(
  vertices : Array[@topology.Vertex],
  length : Double,
  length2? : Double,
  angle? : Double,
  reference? : @topology.Edge,
) -> @topology.Shell raise {
  let second = chamfer_length2(length, length2, angle)
  sheet_corner_op(None, vertices, "chamfer", (face, mine) => {
    face.chamfer_2d(length, second, mine, edge?=reference)
  })
}

///|
/// Chamfer corners of the sheet's planar faces (build123d `chamfer` in a
/// BuildSheet).
pub fn BuildSheet::chamfer(
  self : BuildSheet,
  vertices : Array[@topology.Vertex],
  length : Double,
  length2? : Double,
  angle? : Double,
  reference? : @topology.Edge,
) -> @topology.Shell raise {
  let second = chamfer_length2(length, length2, angle)
  sheet_corner_op(Some(self), vertices, "chamfer", (face, mine) => {
    face.chamfer_2d(length, second, mine, edge?=reference)
  })
}

///|
/// Mirror faces about a plane into the sheet (build123d `mirror` in a
/// BuildSheet). The mirrored faces are reversed, so their normals keep the
/// sheet's material side; by default the whole sheet is mirrored. With
/// `mode=Private` the mirrored faces are returned as a shell of their own.
pub fn BuildSheet::mirror(
  self : BuildSheet,
  faces? : Array[@topology.Face],
  about~ : @geometry.Plane = @geometry.Plane::xz(),
  mode~ : @enums.Mode = Add,
) -> @topology.Shell raise {
  let source = match faces {
    Some(f) => f
    None => {
      if self.sheet_local().faces().is_empty() {
        raise sheet_error("objects must be provided")
      }
      self.sheet_local().faces().to_array()
    }
  }
  // reflection changes handedness, so the mirrored faces are reversed to
  // keep the material-side normal convention
  let mirrored = []
  for face in source {
    mirrored.push(face.mirror(mirror_plane=about).negate())
  }
  if mode == Private {
    return @topology.Shell::make_sheet(mirrored, merge_coplanar=true)
  }
  self.add_to_context(face_shapes(mirrored), mode)
  self.sheet_local()
}

///|
/// Split faces of the sheet (by default all of them) and keep the `keep`
/// side (build123d `split` in a BuildSheet). `mode` is Replace, which makes
/// the result the sheet, or Private, which only returns it.
pub fn BuildSheet::split(
  self : BuildSheet,
  faces? : Array[@topology.Face],
  bisect_by~ : @topology.SplitTool = ByPlane(@geometry.Plane::xz()),
  keep~ : @enums.Keep = Top,
  mode~ : @enums.Mode = Replace,
) -> @topology.Shell raise {
  if mode != Replace && mode != Private {
    raise sheet_error("BuildSheet split requires Mode.REPLACE or Mode.PRIVATE")
  }
  let current_faces = self.sheet_local().faces().to_array()
  let selected = match faces {
    Some(f) => f
    None => {
      if current_faces.is_empty() {
        raise sheet_error("objects must be provided")
      }
      current_faces
    }
  }
  if selected.iter().any(f => !current_faces.iter().any(c => c.is_same(f))) {
    raise sheet_error(
      "BuildSheet split objects must belong to the current sheet",
    )
  }
  let split_faces = []
  for face in selected {
    let pieces = match keep {
      Both => {
        let (top, bottom) = face.split_both(bisect_by)
        top.to_array() + bottom.to_array()
      }
      _ => face.split(bisect_by, keep~).to_array()
    }
    for piece in pieces {
      match piece {
        // a face keeps the record of the split that made it
        Face(f) if !f.is_empty() => split_faces.push(f)
        _ if !piece.is_empty() => split_faces.append(piece.faces().to_array())
        _ => ()
      }
    }
  }
  let untouched = current_faces.filter(f => {
    !selected.iter().any(s => s.is_same(f))
  })
  let all = untouched + split_faces
  if all.is_empty() {
    raise sheet_error("split removed the entire sheet")
  }
  let result = @topology.Shell::make_sheet(all)
  if mode == Replace {
    self.add_to_context([Shell(result)], Replace)
    return self.sheet_local()
  }
  result
}
