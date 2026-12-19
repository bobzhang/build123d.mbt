// build123d's operations_sheet.py: surface-native sheet metal operations
// on a reference Shell of flats (planes) and bends (cylinders).
//
// Each operation is a free function for algebra mode, taking the sheet's
// `SheetMetalParameters`, and a method of `BuildSheet` (build_sheet.mbt)
// that takes the parameters from the builder and applies the result to its
// sheet. Python's single function finds the builder from its context; here
// both call the same private implementation with `ctx : BuildSheet?`.
//
// Ported: flange (gaps, negative gaps mitred on the blank, position,
// length_mode, length_from), bend, jog, hem, unfold, sheet_shells, and the
// sheet branch of thicken (operations_part `_thicken_sheet`). miter,
// corner_relief and bend_relief are in operations_sheet2.mbt.

///|
fn sv(x : Double, y : Double, z : Double) -> @geometry.Vector {
  @geometry.Vector::new(x, y, z)
}

///|
/// Whether a face is of a geometry type.
fn is_kind(face : @topology.Face, kind : @enums.GeomType) -> Bool {
  !face.is_empty() &&
  (try face.geom_type() catch {
    _ => false
  } noraise {
    t => t == kind
  })
}

///|
fn sheet_error(msg : String) -> Error {
  @geometry.ValueError(msg)
}

///|
/// Python's `f"{value:.4g}"`.
fn g4(value : Double) -> String {
  if value == 0.0 {
    return "0"
  }
  let exponent = @math.floor(@math.log10(value.abs())).to_int()
  if exponent < -4 || exponent >= 4 {
    let mantissa = value / @math.pow(10.0, exponent.to_double())
    let m = round_to(mantissa, 3)
    let text = strip_zeros(m.to_string())
    let e = if exponent < 0 { "-" } else { "+" }
    let digits = exponent.abs()
    return text +
      "e" +
      e +
      (if digits < 10 { "0" } else { "" }) +
      digits.to_string()
  }
  let decimals = @cmp.maximum(0, 3 - exponent)
  strip_zeros(fixed(value, decimals))
}

///|
fn round_to(value : Double, decimals : Int32) -> Double {
  let scale = @math.pow(10.0, decimals.to_double())
  @math.round(value * scale) / scale
}

///|
fn fixed(value : Double, decimals : Int32) -> String {
  let r = round_to(value, decimals)
  let negative = r < 0.0
  let a = r.abs()
  let limit = @math.pow(10.0, decimals.to_double())
  let mut whole = @math.floor(a).to_int64()
  let mut frac = @math.round((a - @math.floor(a)) * limit).to_int64()
  if frac.to_double() >= limit {
    frac = frac - limit.to_int64()
    whole = whole + 1L
  }
  let buf = StringBuilder()
  if negative {
    buf.write_string("-")
  }
  buf.write_string(whole.to_string())
  if decimals > 0 {
    let f = frac.to_string()
    buf.write_string(".")
    for _ in 0..<(decimals - f.length()) {
      buf.write_string("0")
    }
    buf.write_string(f)
  }
  buf.to_string()
}

///|
fn strip_zeros(text : String) -> String {
  let chars = text.to_array()
  if !chars.contains('.') || chars.contains('e') {
    return text
  }
  let mut end = chars.length()
  while end > 0 && chars[end - 1] == '0' {
    end -= 1
  }
  if end > 0 && chars[end - 1] == '.' {
    end -= 1
  }
  String::from_array(chars[:end].to_owned())
}

// ---------------------------------------------------------------------------
// Shared helpers

///|
/// A face turned so its normal agrees with `desired_normal`.
fn orient_face(
  face : @topology.Face,
  desired_normal : @geometry.Vector,
) -> @topology.Face raise {
  if face
    .normal_at(surface_point=face.center())
    .dot(desired_normal.normalized()) <
    0.0 {
    face.negate()
  } else {
    face
  }
}

///|
/// The faces of a shell that share an edge, optionally of one geometry type.
fn neighbours(
  edge : @topology.Edge,
  shell : @topology.Shell,
  kind? : @enums.GeomType,
) -> Array[@topology.Face] raise {
  let faces = @topology.topo_explore_connected_faces(edge, parent=shell)
  match kind {
    None => faces
    Some(k) => faces.filter(f => is_kind(f, k))
  }
}

///|
/// The inside bend radius an operation was given, or the sheet's default.
fn operation_bend_radius(
  parameters : SheetMetalParameters,
  radius : Double?,
) -> Double raise {
  match radius {
    None => parameters.resolved_bend_radius()
    Some(r) => {
      if r < 0.0 {
        raise sheet_error("radius can't be negative")
      }
      r
    }
  }
}

///|
/// A fold's signed angle: non-zero and no more than three quarters of a turn.
fn check_bend_angle(angle : Double) -> Unit raise {
  if angle == 0.0 || angle.abs() > 270.0 {
    raise sheet_error("angle must be in [-270, 270] degrees and non-zero")
  }
}

///|
/// The single sheet face beside a free boundary edge.
fn support_face(
  edge : @topology.Edge,
  target : @topology.Shell,
) -> @topology.Face raise {
  if edge.geom_type() != Line {
    raise sheet_error("flange/hem edges must be linear")
  }
  let adjacent = neighbours(edge, target)
  if adjacent.length() != 1 {
    raise sheet_error(
      "Selected edge must be a free sheet boundary with exactly one adjacent face, found \{adjacent.length()}",
    )
  }
  adjacent[0]
}

///|
/// The in-plane direction out of a face across one of its edges, and the
/// face's normal there (build123d `_outward_direction`).
pub fn outward_direction(
  edge : @topology.Edge,
  support : @topology.Face,
) -> (@geometry.Vector, @geometry.Vector) raise {
  let outward = -support.material_side(edge)
  (outward, support.normal_at(surface_point=edge.position_at(0.5)))
}

///|
/// Whether `shape` (an edge or a face) is one of `candidates`, allowing for
/// a moved copy (build123d `find_same_topods`).
fn[T : @topology.ShapeLike] found_in(shape : T, candidates : Array[T]) -> Bool {
  candidates.iter().any(c => c.is_same(shape)) ||
  candidates.iter().any(c => @topology.is_partner(c, shape))
}

///|
fn stale(what : String) -> Error {
  sheet_error(
    "\{what} are not part of the current sheet. Every operation resews the shell, so a selection made before an earlier operation is stale - select again from the sheet as it is now",
  )
}

///|
/// The builder's sheet, after checking the edges are part of it.
fn current_sheet_edges(
  ctx : BuildSheet,
  edges : Array[@topology.Edge],
  what : String,
) -> @topology.Shell raise {
  let sheet = ctx.sheet_local()
  let candidates = sheet.edges().to_array()
  for edge in edges {
    if !found_in(edge, candidates) {
      raise stale(what)
    }
  }
  sheet
}

///|
/// The builder's sheet, after checking the faces are part of it.
fn current_sheet_faces(
  ctx : BuildSheet,
  faces : Array[@topology.Face],
  what : String,
) -> @topology.Shell raise {
  let sheet = ctx.sheet_local()
  let candidates = sheet.faces().to_array()
  for face in faces {
    if !found_in(face, candidates) {
      raise stale(what)
    }
  }
  sheet
}

///|
/// The sheet some edges belong to (build123d `_target_shell`): in algebra
/// mode the shell on the first edge's route, or a blank made of the face or
/// sketch it came from.
fn target_shell(
  ctx : BuildSheet?,
  edges : Array[@topology.Edge],
) -> @topology.Shell raise {
  match ctx {
    Some(c) => return current_sheet_edges(c, edges, "the selected edges")
    None => ()
  }
  let path = @topology.topo_path_of(edges[0])
  for step in path {
    if step is Shell(s) {
      return s
    }
  }
  match edges[0].topo_parent() {
    Some(Shell(s)) => s
    Some(Face(f)) => @topology.Shell::from_face(f)
    Some(Compound(c)) if c.faces().length() > 0 =>
      @topology.Shell::make_sheet(c.faces().to_array())
    _ =>
      raise sheet_error("edges must belong to a sheet Face, Sketch, or Shell")
  }
}

///|
/// The parameters of the builder, or those given in algebra mode.
fn resolve_sheet_parameters(
  ctx : BuildSheet?,
  supplied : SheetMetalParameters?,
) -> SheetMetalParameters raise {
  match (ctx, supplied) {
    (Some(c), None) => c.sheet_parameters()
    (Some(_), Some(_)) =>
      raise sheet_error(
        "sheet_parameters is supplied by the active BuildSheet context",
      )
    (None, Some(p)) => p
    (None, None) =>
      raise sheet_error("sheet_parameters is required in Algebra mode")
  }
}

///|
/// The most area a strip thinner than TOLERANCE can cover on a shape.
fn negligible_area(face : @topology.Face) -> Double raise {
  let mut total = 0.0
  for edge in face.edges() {
    total += edge.length()
  }
  @geometry.tolerance * total
}

///|
/// The faces a boolean on planar faces left, slivers dropped. A face is
/// taken as it is, record and all (build123d `_faces_of`).
fn planar_pieces(
  shapes : Array[@topology.Shape],
) -> Array[@topology.Face] raise {
  let out = []
  for s in shapes {
    let faces = match s {
      Face(f) if !f.is_empty() => [f]
      _ => s.faces().to_array()
    }
    for face in faces {
      if face.area() > negligible_area(face) {
        out.push(face)
      }
    }
  }
  out
}

///|
fn face_shapes(faces : Array[@topology.Face]) -> Array[@topology.Shape] {
  faces.map(f => @topology.Shape::Face(f))
}

///|
fn face_anys(faces : Array[@topology.Face]) -> Array[&@topology.AnyShape] {
  faces.map(f => (f : &@topology.AnyShape))
}

///|
/// The pieces of planar faces where `a` and every one of `others` overlap.
fn face_intersect(
  a : @topology.Face,
  others : Array[@topology.Face],
) -> Array[@topology.Face] raise {
  planar_pieces(@topology.ShapeOps::intersect(a, face_anys(others)).to_array())
}

///|
fn face_cut(
  a : @topology.Face,
  others : Array[@topology.Face],
) -> Array[@topology.Face] raise {
  planar_pieces([a.cut(face_anys(others))])
}

///|
fn face_fuse(faces : Array[@topology.Face]) -> Array[@topology.Face] raise {
  if faces.length() <= 1 {
    return faces
  }
  planar_pieces([faces[0].fuse(face_anys(faces[1:].to_owned())).clean()])
}

///|
/// The parts of a planar face on one side of a line through it.
fn fold_pieces(
  face : @topology.Face,
  origin : @geometry.Vector,
  across : @geometry.Vector,
  beyond : Bool,
) -> Array[@topology.Face] raise {
  let plane = @geometry.Plane::new(origin~, z_dir=across)
  let pieces = @topology.ShapeOps::split(
    face,
    ByPlane(plane),
    keep=if beyond { Top } else { Bottom },
  )
  let out = []
  for p in pieces {
    out.append(p.faces().to_array())
  }
  out
}

///|
/// Hand a rebuilt sheet to the builder, or return it in algebra mode.
fn publish(ctx : BuildSheet?, sheet : @topology.Shell) -> @topology.Shell raise {
  match ctx {
    Some(c) => {
      c.add_to_context([Shell(sheet)], Replace)
      c.sheet_local()
    }
    None => sheet
  }
}

///|
/// Sew surface additions into the builder's sheet or an algebra-mode shell;
/// faces of the target in `replaced` leave it.
fn apply_faces(
  ctx : BuildSheet?,
  target : @topology.Shell,
  additions : Array[@topology.Face],
  replaced~ : Array[@topology.Face] = [],
) -> @topology.Shell raise {
  let kept = target
    .faces()
    .to_array()
    .filter(face => !replaced.iter().any(old => face.is_same(old)))
  let faces = kept + additions
  match ctx {
    Some(c) => {
      c.add_to_context(face_shapes(faces), Replace)
      c.sheet_local()
    }
    None => {
      let joined = @topology.Shell::make_sheet(faces)
      if joined.history() is Some(h) {
        ignore(h.with_inputs([target], anys(additions)))
      }
      joined
    }
  }
}

// ---------------------------------------------------------------------------
// Where a bend sits

///|
/// Where a flange's bend starts, in the frame of the edge it comes from.
priv struct BendZone {
  edge : @topology.Edge // the free edge, with the gaps taken off its ends
  near : @topology.Edge // the bend's near tangent line, set back from the edge
  outward : @geometry.Vector // in the face, away from it across the edge
  normal : @geometry.Vector // the face normal, where a positive angle folds
}

///|
fn bend_zone(
  edge : @topology.Edge,
  support : @topology.Face,
  gaps : (Double, Double),
  setback : Double,
) -> BendZone raise {
  let (outward, normal) = outward_direction(edge, support)
  let p0 = edge.position_at(0.0)
  let p1 = edge.position_at(1.0)
  let tangent = edge.tangent_at()
  if gaps.0 + gaps.1 >= edge.length() {
    raise sheet_error("gaps leave no bend width on the edge")
  }
  let gapped = @topology.Edge::make_line(
    p0 + tangent.multiply(gaps.0),
    p1 - tangent.multiply(gaps.1),
  )
  {
    edge: gapped,
    near: gapped.translate(-outward.multiply(setback)),
    outward,
    normal,
  }
}

///|
/// How far past one end of an edge the strip its bend takes has to run, so
/// a side leaning away leaves no sliver (build123d `_oblique_reach`).
fn oblique_reach(
  edge : @topology.Edge,
  support : @topology.Face,
  zone : BendZone,
  setback : Double,
  gap : Double,
  end : Int32,
) -> Double raise {
  if gap > 0.0 {
    return 0.0
  }
  let corner = edge.position_at(end.to_double())
  let along = edge.tangent_at().multiply(if end == 0 { 1.0 } else { -1.0 })
  for side in support.edges() {
    if side.is_same(edge) || side.geom_type() != Line {
      continue
    }
    let ends = [side.position_at(0.0), side.position_at(1.0)]
    if @cmp.minimum((ends[0] - corner).length(), (ends[1] - corner).length()) >
      @geometry.tolerance {
      continue
    }
    let far = if (ends[0] - corner).length() >= (ends[1] - corner).length() {
      ends[0]
    } else {
      ends[1]
    }
    let away = far - corner
    let back = -away.dot(zone.outward)
    let lean = -away.dot(along)
    if back < setback - @geometry.tolerance ||
      !(0.0 < lean && lean <= back * (1.0 + 1.0e-9)) {
      return 0.0
    }
    return setback * lean / back
  }
  0.0
}

///|
fn zone_span(
  edge : @topology.Edge,
  support : @topology.Face,
  zone : BendZone,
  gaps : (Double, Double),
  setback : Double,
) -> (Double, Double) raise {
  let r0 = oblique_reach(edge, support, zone, setback, gaps.0, 0)
  let r1 = oblique_reach(edge, support, zone, setback, gaps.1, 1)
  (-r0, zone.near.length() + r1)
}

///|
/// The strip a set-back bend takes out of the face behind its line.
fn strip_take(
  zone : BendZone,
  span : (Double, Double),
  setback : Double,
) -> @topology.Face raise {
  let tangent = zone.near.tangent_at()
  let start = zone.near.position_at(0.0)
  let strip = @topology.Edge::make_line(
    start + tangent.multiply(span.0),
    start + tangent.multiply(span.1),
  )
  orient_face(
    @topology.Face::extrude(strip, zone.outward.multiply(setback)),
    zone.normal,
  )
}

///|
/// Place bends on free edges and take their setbacks out of the faces
/// behind them (build123d `_bend_zones`): each zone with the flat pieces its
/// setback takes, the faces rebuilt without them, and the faces replaced.
fn bend_zones(
  target : @topology.Shell,
  edges : Array[@topology.Edge],
  gaps : (Double, Double),
  setback : Double,
) -> (
  Array[(BendZone, Array[@topology.Face])],
  Array[@topology.Face],
  Array[@topology.Face],
) raise {
  let by_support : Array[(@topology.Face, Array[@topology.Edge])] = []
  for edge in edges {
    let support = support_face(edge, target)
    match by_support.search_by(g => g.0.is_same(support)) {
      Some(i) => by_support[i].1.push(edge)
      None => by_support.push((support, [edge]))
    }
  }
  let zoned = []
  let rebuilt = []
  let replaced = []
  for group in by_support {
    let (support, list) = group
    let zones = list.map(edge => bend_zone(edge, support, gaps, setback))
    if setback < @geometry.tolerance {
      for zone in zones {
        zoned.push((zone, []))
      }
      continue
    }
    let takes = []
    for i, edge in list {
      takes.push(
        strip_take(
          zones[i],
          zone_span(edge, support, zones[i], gaps, setback),
          setback,
        ),
      )
    }
    for index, take in takes {
      for other in takes[:index] {
        if face_intersect(take, [other]).length() > 0 {
          raise sheet_error(
            "the bends of two flanged edges overlap where they are set back from their edges - leave gaps wider than \{g4(setback)} at the ends that meet",
          )
        }
      }
    }
    let remainder = face_cut(support, takes)
    if remainder.is_empty() {
      raise sheet_error(
        "the bend does not fit - it takes \{g4(setback)} of sheet before the edge and there is no face left behind it",
      )
    }
    for i, zone in zones {
      zoned.push((zone, face_intersect(support, [takes[i]])))
    }
    rebuilt.append(remainder)
    replaced.push(support)
  }
  (zoned, rebuilt, replaced)
}

///|
/// The axis a bend rolls about: a radius from the near line, along it.
fn bend_axis(
  near : @geometry.Vector,
  across : @geometry.Vector,
  normal : @geometry.Vector,
  angle : Double,
  radius : Double,
) -> @geometry.Axis raise {
  let sign = if angle > 0.0 { 1.0 } else { -1.0 }
  @geometry.Axis::new(
    near + normal.multiply(radius * sign),
    across.cross(normal),
  )
}

///|
fn spin_axis(direction : @geometry.Vector) -> @geometry.Axis raise {
  @geometry.Axis::new(sv(0, 0, 0), direction)
}

///|
/// The parts of some coplanar faces between two lines across them, fused;
/// no `end` takes everything beyond `start`.
fn band(
  faces : Array[@topology.Face],
  near : @geometry.Vector,
  across : @geometry.Vector,
  start : Double,
  end : Double?,
) -> Array[@topology.Face] raise {
  let pieces = []
  for face in faces {
    for beyond in fold_pieces(face, near + across.multiply(start), across, true) {
      match end {
        None => pieces.push(beyond)
        Some(e) =>
          pieces.append(
            fold_pieces(beyond, near + across.multiply(e), across, false),
          )
      }
    }
  }
  if pieces.length() > 1 {
    return face_fuse(pieces)
  }
  pieces
}

///|
/// Roll flat material from its near line into a bend (build123d `_roll`):
/// the bend's faces, and the axis and angle that carry what lies beyond.
fn roll(
  pieces : Array[@topology.Face],
  near : @geometry.Vector,
  across : @geometry.Vector,
  normal : @geometry.Vector,
  angle : Double,
  radius : Double,
  allowance : Double,
) -> (Array[@topology.Face], Carry) raise {
  let axis = bend_axis(near, across, normal, angle, radius)
  let inside = normal.rotate(spin_axis(axis.direction), angle / 2.0)
  let faces = []
  for piece in band(pieces, near, across, 0.0, Some(allowance)) {
    faces.push(
      orient_face(
        @topology.Face::wrap_strip(
          piece, near, across, normal, angle, radius, allowance,
        ),
        inside,
      ),
    )
  }
  (faces, { shift: -across.multiply(allowance), axis, angle, })
}

///|
/// What carries material attached beyond a bend round with it: slide it up
/// to the bend, then swing it about the axis.
priv struct Carry {
  shift : @geometry.Vector
  axis : @geometry.Axis
  angle : Double
}

///|
fn Carry::apply(self : Carry, face : @topology.Face) -> @topology.Face raise {
  face.translate(self.shift).rotate(self.axis, self.angle)
}

///|
/// The cylindrical bend and planar leg of a flange (build123d
/// `_bend_and_leg`). With `flat` (pieces from the near line on, and the
/// allowance) the bend is rolled from them and the rest swung up as the leg.
fn bend_and_leg(
  zone : BendZone,
  angle : Double,
  radius : Double,
  leg_length : Double,
  flat? : (Array[@topology.Face], Double),
) -> Array[@topology.Face] raise {
  let near = zone.near.position_at(0.0)
  match flat {
    None => {
      let axis = bend_axis(near, zone.outward, zone.normal, angle, radius)
      let spin = spin_axis(axis.direction)
      let inside = zone.normal.rotate(spin, angle / 2.0)
      let faces = [
        orient_face(@topology.Face::revolve(zone.near, angle, axis), inside),
      ]
      if leg_length > 0.0 {
        let end_edge = zone.near.rotate(axis, angle)
        let leg = @topology.Face::extrude(
          end_edge,
          zone.outward.rotate(spin, angle).multiply(leg_length),
        )
        faces.push(orient_face(leg, zone.normal.rotate(spin, angle)))
      }
      faces
    }
    Some((pieces, allowance)) => {
      let (faces, carry) = roll(
        pieces,
        near,
        zone.outward,
        zone.normal,
        angle,
        radius,
        allowance,
      )
      for piece in band(pieces, near, zone.outward, allowance, None) {
        faces.push(carry.apply(piece))
      }
      faces
    }
  }
}

///|
/// The faces flanging some edges adds to a sheet, and those it takes out
/// (build123d `_flange_faces`).
fn flange_faces(
  target : @topology.Shell,
  edges : Array[@topology.Edge],
  inside_radius : Double,
  angle : Double,
  leg_length : Double,
  parameters : SheetMetalParameters,
  gaps~ : (Double, Double) = (0.0, 0.0),
  position~ : @enums.BendPosition = BendOutside,
) -> (Array[@topology.Face], Array[@topology.Face]) raise {
  let radius = reference_radius(inside_radius, parameters, angle)
  let allowance = bend_allowance(inside_radius, angle, parameters)
  let setback = fold_setback(
    position,
    angle,
    inside_radius,
    parameters.thickness,
    allowance,
  )
  let (zoned, additions, replaced) = bend_zones(target, edges, gaps, setback)
  // the new material each flange is made of, flat: from the edge on
  let reach = allowance - setback + leg_length
  let beyond : Array[Array[@topology.Face]] = zoned.map(item => {
    let zone = item.0
    [
      orient_face(
        @topology.Face::extrude(zone.edge, zone.outward.multiply(reach)),
        zone.normal,
      ),
    ]
  })
  let mitred = Array::make(zoned.length(), false)
  if @cmp.minimum(gaps.0, gaps.1) < 0.0 {
    // flanges run past the ends of their edges can lie over each other on
    // the blank; each gives up its share of the overlap along the miter line
    for first in 0..<zoned.length() {
      for second in (first + 1)..<zoned.length() {
        if beyond[first].is_empty() || beyond[second].is_empty() {
          continue
        }
        let z0 = zoned[first].0
        let z1 = zoned[second].0
        let overlap = []
        for face in beyond[first] {
          overlap.append(face_intersect(face, beyond[second]))
        }
        let bisector = z0.outward + z1.outward
        if overlap.is_empty() || bisector.length() < @geometry.tolerance {
          continue
        }
        let starts = [z0.edge.position_at(0.0), z1.edge.position_at(0.0)]
        let along = [z0.edge.tangent_at(), z1.edge.tangent_at()]
        let crossing = along[0].cross(along[1]).dot(z0.normal)
        let corner = if crossing.abs() < @geometry.tolerance {
          overlap[0].center()
        } else {
          starts[0] +
          along[0].multiply(
            (starts[1] - starts[0]).cross(along[1]).dot(z0.normal) / crossing,
          )
        }
        let across = bisector.cross(z0.normal)
        let middles = [
          z0.edge.position_at(0.5) - corner,
          z1.edge.position_at(0.5) - corner,
        ]
        let sides = [middles[0].dot(across), middles[1].dot(across)]
        if sides[0] * sides[1] >= 0.0 {
          continue
        }
        // at an inside corner the flanges overlap whatever their gaps are
        if crossing.abs() >= @geometry.tolerance &&
          (middles[1].dot(z0.outward) > 0.0 || middles[0].dot(z1.outward) > 0.0) {
          continue
        }
        for pair in [(first, sides[0]), (second, sides[1])] {
          let (index, own) = pair
          let lost = []
          for piece in overlap {
            lost.append(fold_pieces(piece, corner, across, own < 0.0))
          }
          let kept = []
          for face in beyond[index] {
            kept.append(face_cut(face, lost))
          }
          beyond[index] = kept
          mitred[index] = true
        }
      }
    }
  }
  let out = additions.copy()
  for i, item in zoned {
    let (zone, taken) = item
    if setback < @geometry.tolerance && !mitred[i] {
      out.append(bend_and_leg(zone, angle, radius, leg_length))
      continue
    }
    out.append(
      bend_and_leg(
        zone,
        angle,
        radius,
        leg_length,
        flat=(taken + beyond[i], allowance),
      ),
    )
  }
  (out, replaced)
}

///|
/// The wall a drawing's length means, from the side of the wall's triangle
/// it is (build123d `_wall_length`).
fn wall_length(
  length : Double,
  length_mode : @enums.LengthMode,
  angle : Double,
) -> Double raise {
  let turn = radians(angle.abs())
  match length_mode {
    Diagonal => length
    Vertical => {
      if @math.sin(turn).abs() < @geometry.tolerance {
        raise sheet_error(
          "a 180 degree wall lies along its face and has no height - length_mode VERTICAL needs another angle",
        )
      }
      length / @math.sin(turn).abs()
    }
    Horizontal => {
      if @math.cos(turn).abs() < @geometry.tolerance {
        raise sheet_error(
          "a 90 degree wall stands square to its face and has no run along it - length_mode HORIZONTAL needs another angle",
        )
      }
      length / @math.cos(turn).abs()
    }
  }
}

///|
/// How far back from the bend line the bend's near tangent sits.
fn fold_setback(
  position : @enums.BendPosition,
  angle : Double,
  radius : Double,
  thickness : Double,
  allowance : Double,
) -> Double raise {
  match position {
    BendOutside => 0.0
    Center => allowance / 2.0
    MaterialInside =>
      virtual_sharp(angle, radius, thickness, false, position.name())
    MaterialOutside =>
      virtual_sharp(angle, radius, thickness, true, position.name())
  }
}

///|
/// How far past the bend tangent line the virtual sharp lies.
fn virtual_sharp(
  angle : Double,
  radius : Double,
  thickness : Double,
  outer : Bool,
  asked_by : String,
) -> Double raise {
  if angle.abs() >= 180.0 {
    raise sheet_error(
      "\{asked_by} needs a mould line, where the extended faces of the formed part meet, and the faces of a 180 degree bend never meet",
    )
  }
  let reach = @math.tan(radians(angle.abs()) / 2.0)
  (if outer { radius + thickness } else { radius }) * reach
}

// ---------------------------------------------------------------------------
// flange

///|
fn flange_impl(
  ctx : BuildSheet?,
  edges : Array[@topology.Edge],
  length : Double,
  angle : Double,
  radius : Double?,
  gaps : (Double, Double),
  position : @enums.BendPosition,
  length_mode : @enums.LengthMode,
  length_from : @enums.LengthFrom,
  sheet_parameters : SheetMetalParameters?,
) -> @topology.Shell raise {
  if edges.is_empty() {
    raise sheet_error("flange requires at least one edge")
  }
  if length <= 0.0 {
    raise sheet_error("length must be positive")
  }
  check_bend_angle(angle)
  let parameters = resolve_sheet_parameters(ctx, sheet_parameters)
  let radius = operation_bend_radius(parameters, radius)
  let mut leg_length = wall_length(length, length_mode, angle)
  if length_from != Tangent {
    let to_sharp = virtual_sharp(
      angle,
      radius,
      parameters.thickness,
      length_from == OuterSharp,
      length_from.name(),
    )
    leg_length -= to_sharp
    if leg_length <= @geometry.tolerance {
      raise sheet_error(
        "length must exceed the \{g4(to_sharp)} from the virtual sharp to the bend tangent, or the flange has no wall",
      )
    }
  }
  let target = target_shell(ctx, edges)
  let (additions, replaced) = flange_faces(
    target,
    edges,
    radius,
    angle,
    leg_length,
    parameters,
    gaps~,
    position~,
  )
  apply_faces(ctx, target, additions, replaced~)
}

///|
/// Add cylindrical bends and planar walls to free sheet edges (build123d
/// `flange`, algebra mode). Positive angles fold toward the face normal;
/// `radius` is the physical inside bend radius (default the sheet's);
/// `gaps` trims (negative: extends) the bend at the edge's start and end;
/// `position` sets the bend back onto the face; `length_mode` and
/// `length_from` say which length of the wall `length` is.
pub fn flange(
  edges : Array[@topology.Edge],
  length~ : Double,
  angle~ : Double = 90.0,
  radius? : Double,
  gaps~ : (Double, Double) = (0.0, 0.0),
  position~ : @enums.BendPosition = BendOutside,
  length_mode~ : @enums.LengthMode = Diagonal,
  length_from~ : @enums.LengthFrom = Tangent,
  sheet_parameters? : SheetMetalParameters,
) -> @topology.Shell raise {
  flange_impl(
    None,
    edges,
    length,
    angle,
    radius,
    gaps,
    position,
    length_mode,
    length_from,
    sheet_parameters,
  )
}

// ---------------------------------------------------------------------------
// bend

///|
/// The face a bend line was selected through: the innermost face on its
/// route.
fn selected_face(bend_line : @topology.Edge) -> @topology.Face raise {
  let path = @topology.topo_path_of(bend_line)
  for i = path.length() - 1; i >= 0; i = i - 1 {
    if path[i] is Face(f) {
      return f
    }
  }
  raise sheet_error(
    "bend_line was not selected through a face, so which side of it stays put is unknown - take the edge from the face that stays, as in sheet.faces()[0].edges()[0]",
  )
}

///|
/// The planar face of a sheet that a fold line was selected through.
fn fold_face(
  target : @topology.Shell,
  line : @topology.Edge,
  what : String,
) -> @topology.Face raise {
  let selected = selected_face(line)
  let faces = target.faces().to_array()
  let face = match faces.search_by(f => f.is_same(selected)) {
    Some(i) => faces[i]
    None =>
      raise sheet_error(
        "the face \{what} was selected from is not part of the sheet being folded",
      )
  }
  if face.geom_type() != Plane {
    raise sheet_error("\{what} must be selected through a planar face")
  }
  face
}

///|
/// The shell a face belongs to, in builder or algebra mode.
fn owning_shell(
  ctx : BuildSheet?,
  faces : Array[@topology.Face],
  what : String,
) -> @topology.Shell raise {
  match ctx {
    Some(c) => return current_sheet_faces(c, faces, what)
    None => ()
  }
  let parents = faces.map(f => f.topo_parent())
  let shells = []
  for p in parents {
    if p is Some(Shell(s)) {
      shells.push(s)
    }
  }
  if shells.is_empty() || shells.length() != parents.length() {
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
/// Faces reached from `seeds` without passing through `blocked`.
fn reachable_faces(
  shell : @topology.Shell,
  seeds : Array[@topology.Face],
  blocked : @topology.Face,
) -> Array[@topology.Face] raise {
  let found = seeds.copy()
  let frontier = seeds.copy()
  while frontier.pop() is Some(current) {
    for edge in current.edges() {
      for neighbour in neighbours(edge, shell) {
        if neighbour.is_same(blocked) ||
          found.iter().any(seen => neighbour.is_same(seen)) {
          continue
        }
        found.push(neighbour)
        frontier.push(neighbour)
      }
    }
  }
  found
}

///|
/// The coplanar face on the other side of a bend line.
fn fold_partner(
  shell : @topology.Shell,
  face : @topology.Face,
  bend_line : @topology.Edge,
) -> @topology.Face raise {
  let beyond = neighbours(bend_line, shell).filter(o => !o.is_same(face))
  if beyond.length() != 1 {
    raise sheet_error(
      "bend_line must be shared with exactly one other face, and \{beyond.length()} were found",
    )
  }
  let partner = beyond[0]
  if partner.geom_type() != Plane {
    raise sheet_error("the face across bend_line is already bent, not flat")
  }
  let normal = face.normal_at(surface_point=face.center())
  let other = partner.normal_at(surface_point=partner.center())
  if normal.cross(other).length() > @geometry.tolerance {
    raise sheet_error("the face across bend_line is not coplanar with it")
  }
  partner
}

///|
/// Everything that swings with the far side of a bend line.
fn fold_moving_faces(
  shell : @topology.Shell,
  face : @topology.Face,
  partner : @topology.Face,
) -> Array[@topology.Face] raise {
  let moving = reachable_faces(shell, [partner], face)
  let staying = reachable_faces(shell, [face], partner)
  if staying.iter().any(near => moving.iter().any(far => near.is_same(far))) {
    raise sheet_error(
      "material reaches around the bend line to both sides, so the fold would tear it rather than carry it",
    )
  }
  moving
}

///|
/// Whether two faces share a stretch of boundary, not just a point.
fn touch_along_an_edge(
  first : @topology.Face,
  second : @topology.Face,
) -> Bool raise {
  for pair in [(first, second), (second, first)] {
    let (one, other) = pair
    for edge in one.edges() {
      let mut all = true
      for t in [0.25, 0.5, 0.75] {
        if other.distance_to_point(edge.position_at(t)) >= @geometry.tolerance {
          all = false
          break
        }
      }
      if all {
        return true
      }
    }
  }
  false
}

///|
/// A fold line on a sheet, with the frame the fold is made in.
priv struct FoldSite {
  partner : @topology.Face
  moving : Array[@topology.Face]
  normal : @geometry.Vector
  across : @geometry.Vector
  near : @geometry.Vector
  fixed : Array[@topology.Face]
  beyond : Array[@topology.Face]
  rolled : Array[@topology.Face]
  carried : Array[@topology.Face]
}

///|
fn contains_face(list : Array[@topology.Face], face : @topology.Face) -> Bool {
  list.iter().any(f => physical_equal(f, face))
}

///|
/// Where a fold along a line of a planar face happens, and what it moves
/// (build123d `_fold_site`).
fn fold_site(
  shell : @topology.Shell,
  face : @topology.Face,
  line : @topology.Edge,
  setback : Double,
  reach : Double,
  what : String,
) -> FoldSite raise {
  let partner = fold_partner(shell, face, line)
  let moving = fold_moving_faces(shell, face, partner)
  let zone = bend_zone(line, face, (0.0, 0.0), setback)
  let across = zone.outward
  let normal = zone.normal
  let near = zone.near.position_at(0.0)
  let far = near + across.multiply(setback + reach)
  let before = planar_pieces(
    face_shapes(fold_pieces(partner, near, across, false)),
  )
  let band_pieces = []
  let onward = []
  for piece in fold_pieces(partner, near, across, true) {
    band_pieces.append(
      planar_pieces(face_shapes(fold_pieces(piece, far, across, false))),
    )
    onward.append(
      planar_pieces(face_shapes(fold_pieces(piece, far, across, true))),
    )
  }
  // a cut-out on the line leaves it in several stretches: one fold
  let start = line.position_at(0.0)
  let direction = line.tangent_at()
  let stretches = []
  for edge in face.edges().filter_by_geom_type(Line) {
    if !neighbours(edge, shell).iter().any(o => o.is_same(partner)) {
      continue
    }
    if (edge.position_at(0.0) - start).cross(direction).length() <
      @geometry.tolerance &&
      (edge.position_at(1.0) - start).cross(direction).length() <
      @geometry.tolerance {
      stretches.push(edge)
    }
  }
  let rolled = []
  for piece in band_pieces {
    let mut touches = false
    for stretch in stretches {
      if touch_along_edge_face(piece, stretch) {
        touches = true
        break
      }
    }
    if touches {
      rolled.push(piece)
    }
  }
  let stays = []
  for piece in before {
    let mut touches = false
    for other in rolled {
      if touch_along_an_edge(piece, other) {
        touches = true
        break
      }
    }
    if touches {
      stays.push(piece)
    }
  }
  let mut carried = band_pieces.filter(p => !contains_face(rolled, p)) +
    before.filter(p => !contains_face(stays, p)) +
    onward
  if carried.length() > 1 {
    carried = face_fuse(carried)
  }
  let swinging = carried + moving.filter(o => !o.is_same(partner))
  for kept in stays {
    for other in swinging {
      if touch_along_an_edge(kept, other) {
        raise sheet_error(
          "the face across the \{what} line reaches back behind the line, and that material is joined to what the fold moves, so the fold would tear it - split the sheet so the line runs across it, or relieve it",
        )
      }
    }
  }
  let (fixed, beyond) = if setback < @geometry.tolerance {
    ([face], [])
  } else {
    let span = zone_span(line, face, zone, (0.0, 0.0), setback)
    let mut low = span.0
    let mut high = span.1
    let tangent = zone.near.tangent_at()
    for piece in rolled {
      for vertex in piece.vertices() {
        let along = (vertex.to_vector() - near).dot(tangent)
        low = @cmp.minimum(low, along)
        high = @cmp.maximum(high, along)
      }
    }
    let take = strip_take(zone, (low, high), setback)
    (face_cut(face, [take]), face_intersect(face, [take]))
  }
  if fixed.is_empty() {
    raise sheet_error(
      "the \{what} does not fit - it takes \{g4(setback)} of sheet before its line",
    )
  }
  {
    partner,
    moving,
    normal,
    across,
    near,
    fixed: fixed + stays,
    beyond,
    rolled,
    carried,
  }
}

///|
/// Whether a face and an edge share a stretch of boundary
/// (`_touch_along_an_edge` of a piece and a stretch of the fold line).
fn touch_along_edge_face(
  face : @topology.Face,
  edge : @topology.Edge,
) -> Bool raise {
  for own in face.edges() {
    let mut on = true
    for t in [0.25, 0.5, 0.75] {
      if edge.distance_to_point(own.position_at(t)) >= @geometry.tolerance {
        on = false
        break
      }
    }
    if on {
      return true
    }
  }
  for t in [0.25, 0.5, 0.75] {
    if face.distance_to_point(edge.position_at(t)) >= @geometry.tolerance {
      return false
    }
  }
  true
}

///|
/// The folded shell: the faces a fold made, and the rest, moved if they
/// swung.
fn reassemble(
  shell : @topology.Shell,
  face : @topology.Face,
  site : FoldSite,
  faces : Array[@topology.Face],
  carried : (@topology.Face) -> @topology.Face raise,
) -> @topology.Shell raise {
  let rebuilt = faces.copy()
  for other in shell.faces() {
    if other.is_same(face) || other.is_same(site.partner) {
      continue
    }
    let swings = site.moving.iter().any(moved => other.is_same(moved))
    rebuilt.push(if swings { carried(other) } else { other })
  }
  @topology.Shell::make_sheet(rebuilt)
}

///|
/// Fold a shell along an edge of one of its planar faces (build123d
/// `_fold`).
fn fold(
  shell : @topology.Shell,
  face : @topology.Face,
  bend_line : @topology.Edge,
  angle : Double,
  radius : Double,
  position : @enums.BendPosition,
  parameters : SheetMetalParameters,
) -> @topology.Shell raise {
  let surface_radius = reference_radius(radius, parameters, angle)
  let allowance = bend_allowance(radius, angle, parameters)
  let setback = fold_setback(
    position,
    angle,
    radius,
    parameters.thickness,
    allowance,
  )
  let site = fold_site(
    shell,
    face,
    bend_line,
    setback,
    allowance - setback,
    "bend",
  )
  let flat = site.beyond + site.rolled
  let (bend_faces, folded) = roll(
    flat,
    site.near,
    site.across,
    site.normal,
    angle,
    surface_radius,
    allowance,
  )
  let moving_legs = band(flat, site.near, site.across, allowance, None) +
    site.carried
  if bend_faces.is_empty() || moving_legs.is_empty() {
    raise sheet_error(
      "the bend does not fit - it takes \{g4(allowance)} of sheet past the bend line and \{g4(setback)} before it",
    )
  }
  let faces = site.fixed + bend_faces
  for leg in moving_legs {
    faces.push(folded.apply(leg))
  }
  reassemble(shell, face, site, faces, f => folded.apply(f))
}

///|
fn bend_impl(
  ctx : BuildSheet?,
  bend_line : @topology.Edge,
  angle : Double,
  radius : Double?,
  position : @enums.BendPosition,
  sheet_parameters : SheetMetalParameters?,
) -> @topology.Shell raise {
  if bend_line.geom_type() != Line {
    raise sheet_error("bend_line must be a straight Edge")
  }
  check_bend_angle(angle)
  let parameters = resolve_sheet_parameters(ctx, sheet_parameters)
  let radius = operation_bend_radius(parameters, radius)
  let target = owning_shell(
    ctx,
    [selected_face(bend_line)],
    "the face bend_line came from",
  )
  let face = fold_face(target, bend_line, "bend_line")
  let result = fold(
    target, face, bend_line, angle, radius, position, parameters,
  )
  publish(ctx, result)
}

///|
/// Fold existing sheet material along a line (build123d `bend`, algebra
/// mode). `bend_line` is a straight edge of a planar face, shared with a
/// coplanar face, selected through the face that stays put (as in
/// `sheet.faces()[i].edges()[j]` or `flat.fold_lines()[0]`); everything on
/// the far side swings through `angle`.
pub fn bend(
  bend_line : @topology.Edge,
  angle~ : Double = 90.0,
  radius? : Double,
  position~ : @enums.BendPosition = BendOutside,
  sheet_parameters? : SheetMetalParameters,
) -> @topology.Shell raise {
  bend_impl(None, bend_line, angle, radius, position, sheet_parameters)
}

// ---------------------------------------------------------------------------
// jog

///|
/// A jog's stations along the flat, from the first bend's near line on.
priv struct JogProfile {
  angle : Double // the first bend's signed angle; the second undoes it
  surface_1 : Double
  surface_2 : Double
  allowance_1 : Double
  allowance_2 : Double
  run : Double
  rise : Double
}

///|
fn JogProfile::stations(self : JogProfile) -> (Double, Double, Double) {
  let run_start = self.allowance_1
  (run_start, run_start + self.run, run_start + self.run + self.allowance_2)
}

///|
fn JogProfile::consumed(self : JogProfile) -> Double {
  self.stations().2
}

///|
fn JogProfile::reach(self : JogProfile) -> Double {
  let turn = radians(self.angle.abs())
  (self.surface_1 + self.surface_2) * @math.sin(turn) +
  self.run * @math.cos(turn)
}

///|
fn jog_profile(
  offset : Double,
  angle : Double,
  radius : Double,
  parameters : SheetMetalParameters,
) -> JogProfile raise {
  let signed = if offset > 0.0 { angle } else { -angle }
  let surface_1 = reference_radius(radius, parameters, signed)
  let surface_2 = reference_radius(radius, parameters, -signed)
  let turn = radians(angle)
  let climbed = (surface_1 + surface_2) * (1.0 - @math.cos(turn))
  let run = (offset.abs() - climbed) / @math.sin(turn)
  if run <= @geometry.tolerance {
    raise sheet_error(
      "offset must exceed \{g4(climbed)}, the step the two bends make on their own at this radius and angle",
    )
  }
  {
    angle: signed,
    surface_1,
    surface_2,
    allowance_1: bend_allowance(radius, signed, parameters),
    allowance_2: bend_allowance(radius, -signed, parameters),
    run,
    rise: offset,
  }
}

///|
/// Fold flat material through a jog: bend, run, bend back, and on; returns
/// the faces and the translation the far side gets.
fn jog_faces(
  flat : Array[@topology.Face],
  near : @geometry.Vector,
  across : @geometry.Vector,
  normal : @geometry.Vector,
  profile : JogProfile,
  carried~ : Array[@topology.Face] = [],
) -> (Array[@topology.Face], @geometry.Vector) raise {
  let (start_2, start_3, end) = profile.stations()
  let spin = spin_axis(across.cross(normal))
  let climb = across.rotate(spin, profile.angle)
  let normal_1 = normal.rotate(spin, profile.angle)
  let shift = across.multiply(profile.reach() - profile.consumed()) +
    normal.multiply(profile.rise)
  let (bend_1, incline) = roll(
    flat,
    near,
    across,
    normal,
    profile.angle,
    profile.surface_1,
    profile.allowance_1,
  )
  let run = []
  for piece in band(flat, near, across, start_2, Some(start_3)) {
    run.push(incline.apply(piece))
  }
  let axis_1 = bend_axis(near, across, normal, profile.angle, profile.surface_1)
  let foot = axis_1.position +
    (near - axis_1.position).rotate(spin, profile.angle)
  let near_2 = foot + climb.multiply(profile.run)
  let second = []
  for piece in band(flat, near, across, start_3, None) {
    second.push(incline.apply(piece))
  }
  let (bend_2, _) = roll(
    second,
    near_2,
    climb,
    normal_1,
    -profile.angle,
    profile.surface_2,
    profile.allowance_2,
  )
  let onward = []
  for piece in band(flat, near, across, end, None) + carried {
    onward.push(piece.translate(shift))
  }
  if bend_1.is_empty() ||
    run.is_empty() ||
    bend_2.is_empty() ||
    onward.is_empty() {
    raise sheet_error(
      "the jog does not fit - it takes \{g4(profile.consumed())} of sheet past its line and more beyond",
    )
  }
  (bend_1 + run + bend_2 + onward, shift)
}

///|
fn jog_fold(
  shell : @topology.Shell,
  face : @topology.Face,
  line : @topology.Edge,
  profile : JogProfile,
  setback : Double,
) -> @topology.Shell raise {
  let site = fold_site(
    shell,
    face,
    line,
    setback,
    profile.consumed() - setback,
    "jog",
  )
  let (folded, shift) = jog_faces(
    site.beyond + site.rolled,
    site.near,
    site.across,
    site.normal,
    profile,
    carried=site.carried,
  )
  reassemble(shell, face, site, site.fixed + folded, f => f.translate(shift))
}

///|
fn jog_impl(
  ctx : BuildSheet?,
  edges : Array[@topology.Edge],
  offset : Double,
  angle : Double,
  length : Double?,
  radius : Double?,
  gaps : (Double, Double),
  position : @enums.BendPosition,
  sheet_parameters : SheetMetalParameters?,
) -> @topology.Shell raise {
  if edges.is_empty() {
    raise sheet_error("jog requires at least one edge")
  }
  for e in edges {
    if e.geom_type() != Line {
      raise sheet_error("jog edges must be straight")
    }
  }
  if offset == 0.0 {
    raise sheet_error(
      "offset must be non-zero - its sign says which way to step",
    )
  }
  if !(0.0 < angle && angle < 180.0) {
    raise sheet_error(
      "angle must be in (0, 180) degrees - the sign of offset gives the direction",
    )
  }
  let parameters = resolve_sheet_parameters(ctx, sheet_parameters)
  let radius = operation_bend_radius(parameters, radius)
  let profile = jog_profile(offset, angle, radius, parameters)
  let setback = fold_setback(
    position,
    profile.angle,
    radius,
    parameters.thickness,
    profile.allowance_1,
  )
  let target = target_shell(ctx, edges)
  let beside = edges.map(edge => neighbours(edge, target).length())
  if beside.iter().all(count => count == 1) {
    let length = match length {
      Some(l) if l > 0.0 => l
      _ => raise sheet_error("a jog off a free edge needs a positive length")
    }
    let (zoned, additions, replaced) = bend_zones(target, edges, gaps, setback)
    let out = additions.copy()
    for item in zoned {
      let (zone, taken) = item
      let beyond = @topology.Face::extrude(
        zone.edge,
        zone.outward.multiply(profile.consumed() - setback + length),
      )
      let (folded, _) = jog_faces(
        taken + [orient_face(beyond, zone.normal)],
        zone.near.position_at(0.0),
        zone.outward,
        zone.normal,
        profile,
      )
      out.append(folded)
    }
    return apply_faces(ctx, target, out, replaced~)
  }
  if beside != [2] {
    raise sheet_error(
      "jog takes either free edges or a single fold line shared by two faces",
    )
  }
  if length is Some(_) {
    raise sheet_error(
      "length applies to a jog off a free edge, not a fold line",
    )
  }
  if gaps.0 != 0.0 || gaps.1 != 0.0 {
    raise sheet_error("gaps apply to a jog off a free edge, not a fold line")
  }
  let face = fold_face(target, edges[0], "the fold line")
  publish(ctx, jog_fold(target, face, edges[0], profile, setback))
}

///|
/// Step a sheet sideways through two opposite bends (build123d `jog`,
/// algebra mode): off a fold line the far side steps across by `offset`;
/// off free edges it is a stepped flange running on for `length`.
pub fn jog(
  edges : Array[@topology.Edge],
  offset~ : Double,
  angle~ : Double = 90.0,
  length? : Double,
  radius? : Double,
  gaps~ : (Double, Double) = (0.0, 0.0),
  position~ : @enums.BendPosition = BendOutside,
  sheet_parameters? : SheetMetalParameters,
) -> @topology.Shell raise {
  jog_impl(
    None,
    edges,
    offset,
    angle,
    length,
    radius,
    gaps,
    position,
    sheet_parameters,
  )
}

// ---------------------------------------------------------------------------
// hem

///|
/// Brent's method for a root of `f` between `a` and `b` (scipy's brentq);
/// raises when f does not change sign.
fn brentq(f : (Double) -> Double, a : Double, b : Double) -> Double raise {
  let mut a = a
  let mut b = b
  let mut fa = f(a)
  let mut fb = f(b)
  if fa * fb > 0.0 {
    raise sheet_error("f(a) and f(b) must have different signs")
  }
  if fa == 0.0 {
    return a
  }
  if fb == 0.0 {
    return b
  }
  let mut c = a
  let mut fc = fa
  let mut d = b - a
  let mut e = d
  for _ in 0..<200 {
    if fb * fc > 0.0 {
      c = a
      fc = fa
      d = b - a
      e = d
    }
    if fc.abs() < fb.abs() {
      a = b
      b = c
      c = a
      fa = fb
      fb = fc
      fc = fa
    }
    let tol = 2.0 * 2.220446049250313e-16 * b.abs() + 1.0e-12
    let m = 0.5 * (c - b)
    if m.abs() <= tol || fb == 0.0 {
      return b
    }
    if e.abs() < tol || fa.abs() <= fb.abs() {
      d = m
      e = m
    } else {
      let s = fb / fa
      let mut p = 0.0
      let mut q = 0.0
      if a == c {
        p = 2.0 * m * s
        q = 1.0 - s
      } else {
        let qq = fa / fc
        let r = fb / fc
        p = s * (2.0 * m * qq * (qq - r) - (b - a) * (r - 1.0))
        q = (qq - 1.0) * (r - 1.0) * (s - 1.0)
      }
      if p > 0.0 {
        q = -q
      } else {
        p = -p
      }
      if 2.0 * p < @cmp.minimum(3.0 * m * q - (tol * q).abs(), (e * q).abs()) {
        e = d
        d = p / q
      } else {
        d = m
        e = m
      }
    }
    a = b
    fa = fb
    b = if d.abs() > tol {
      b + d
    } else {
      b + (if m > 0.0 { tol } else { -tol })
    }
    fb = f(b)
  }
  b
}

///|
/// A hem's `(leg_length, bend_angle, physical_inside_radius)` (build123d
/// `_hem_parameters`).
pub fn hem_parameters(
  hem_type : @enums.HemType,
  thickness : Double,
  width : Double?,
  opening : Double,
  radius : Double?,
  roll_angle : Double?,
) -> (Double, Double, Double) raise {
  match hem_type {
    Flat | Open => {
      if opening < 0.0 {
        raise sheet_error("opening must be positive")
      }
      let width = match width {
        Some(w) => w
        None => raise sheet_error("width is required for \{hem_type.name()}")
      }
      let bend_radius = @cmp.maximum(0.5 * opening, min_bend_radius)
      if width <= bend_radius + thickness {
        raise sheet_error(
          "width must be greater than the bend width (bend radius + thickness)",
        )
      }
      (width - (bend_radius + thickness), 180.0, bend_radius)
    }
    Rolled => {
      let radius = match radius {
        Some(r) if r > 0.0 => r
        _ => raise sheet_error("a positive radius is required for a rolled hem")
      }
      let max_roll_angle = 270.0 +
        degrees(@math.asin(radius / (radius + thickness)))
      match roll_angle {
        None => (0.0, max_roll_angle, radius)
        Some(a) => {
          if a <= 0.0 {
            raise sheet_error("roll_angle must be strictly positive")
          }
          if a > max_roll_angle {
            raise sheet_error(
              "roll_angle must not exceed physical maximum (\{max_roll_angle}°)",
            )
          }
          (0.0, a, radius)
        }
      }
    }
    Teardrop => {
      let radius = match radius {
        Some(r) if r > 0.0 => r
        _ =>
          raise sheet_error("a positive radius is required for a teardrop hem")
      }
      if opening < 0.0 {
        raise sheet_error("opening must be positive")
      }
      let width = match width {
        Some(w) => w
        None => raise sheet_error("width is required for a teardrop hem")
      }
      let bend_width = radius + thickness
      if width < 2.0 * bend_width {
        raise sheet_error(
          "width must be greater or equal than twice the bend width (bend radius + thickness)",
        )
      }
      if width == 2.0 * bend_width {
        if opening >= radius {
          raise sheet_error("opening must be smaller than bend radius")
        }
        return (radius - opening, 270.0, radius)
      }
      let equation = (leg : Double) => {
        leg -
        width +
        bend_width +
        thickness * @math.sin(2.0 * @math.atan(radius / leg))
      }
      let leg = brentq(
        equation,
        width - bend_width - thickness,
        width - bend_width,
      ) catch {
        _ => raise sheet_error("Teardrop hem has unexpected incorrect geometry")
      }
      if opening == 0.0 {
        let theta = @math.atan(radius / leg)
        return (leg, 180.0 + 2.0 * degrees(theta), radius)
      }
      if opening == 2.0 * radius {
        return hem_parameters(
          Open,
          thickness,
          Some(width - bend_width),
          opening,
          None,
          None,
        )
      }
      let theta = @math.atan(
        (leg - (leg * leg - 2.0 * radius * opening + opening * opening).sqrt()) /
        opening,
      )
      let leg_length = opening *
        (@math.cos(2.0 * theta) - 1.0) /
        @math.sin(2.0 * theta) +
        leg
      (leg_length, 180.0 + 2.0 * degrees(theta), radius)
    }
  }
}

///|
fn hem_impl(
  ctx : BuildSheet?,
  edges : Array[@topology.Edge],
  hem_type : @enums.HemType,
  width : Double?,
  opening : Double?,
  radius : Double?,
  roll_angle : Double?,
  sheet_parameters : SheetMetalParameters?,
) -> @topology.Shell raise {
  if edges.is_empty() {
    raise sheet_error("hem requires at least one edge")
  }
  let profile_opening = match hem_type {
    Flat => {
      if width is None {
        raise sheet_error("width is required for HemType.FLAT")
      }
      if opening is Some(_) || radius is Some(_) || roll_angle is Some(_) {
        raise sheet_error("HemType.FLAT only accepts width")
      }
      0.0
    }
    Open => {
      if width is None {
        raise sheet_error("width is required for HemType.OPEN")
      }
      let o = match opening {
        Some(o) if o > 0.0 => o
        _ =>
          raise sheet_error("a positive opening is required for HemType.OPEN")
      }
      if radius is Some(_) || roll_angle is Some(_) {
        raise sheet_error("HemType.OPEN only accepts width and opening")
      }
      o
    }
    Teardrop => {
      if width is None {
        raise sheet_error("width is required for HemType.TEARDROP")
      }
      if roll_angle is Some(_) {
        raise sheet_error("HemType.TEARDROP doesn't accept roll_angle")
      }
      opening.unwrap_or(0.0)
    }
    Rolled => {
      if width is Some(_) || opening is Some(_) {
        raise sheet_error("HemType.ROLLED only accepts radius and roll_angle")
      }
      0.0
    }
  }
  let parameters = resolve_sheet_parameters(ctx, sheet_parameters)
  let radius = operation_bend_radius(parameters, radius)
  let (leg_length, bend_angle, bend_radius) = hem_parameters(
    hem_type,
    parameters.thickness,
    width,
    profile_opening,
    Some(radius),
    roll_angle,
  )
  let target = target_shell(ctx, edges)
  let (additions, _) = flange_faces(
    target, edges, bend_radius, bend_angle, leg_length, parameters,
  )
  apply_faces(ctx, target, additions)
}

///|
/// A flat, open, teardrop or rolled hem on free sheet edges (build123d
/// `hem`, algebra mode). FLAT takes `width`; OPEN `width` and `opening`;
/// TEARDROP `width`, `radius` and `opening`; ROLLED `radius` and
/// `roll_angle`.
pub fn hem(
  edges : Array[@topology.Edge],
  hem_type~ : @enums.HemType = Flat,
  width? : Double,
  opening? : Double,
  radius? : Double,
  roll_angle? : Double,
  sheet_parameters? : SheetMetalParameters,
) -> @topology.Shell raise {
  hem_impl(
    None,
    edges,
    hem_type,
    width,
    opening,
    radius,
    roll_angle,
    sheet_parameters,
  )
}

// ---------------------------------------------------------------------------
// unfold

///|
fn unfold_impl(
  ctx : BuildSheet?,
  sheet : @topology.Shell?,
  sheet_parameters : SheetMetalParameters?,
  align : Array[@enums.Align],
) -> UnfoldOutput raise {
  let sheet = match (sheet, ctx) {
    (Some(s), _) => s
    (None, Some(c)) => c.sheet_local()
    (None, None) => raise sheet_error("unfold requires a sheet Shell")
  }
  if sheet.is_empty() || sheet.faces().length() == 0 {
    raise sheet_error("Can't unfold an empty sheet Shell")
  }
  let output = unfold_sheet(
    sheet,
    resolve_sheet_parameters(ctx, sheet_parameters),
  )
  // one value aligns the pattern in x and y alike
  let align = if align.length() == 1 { [align[0], align[0]] } else { align }
  let offset = @geometry.Location::new(
    position=output.flat.bounding_box().to_align_offset(align),
  )
  let aligned = FaceMap::new()
  for face in output.face_map.faces() {
    let record = output.face_map.at(face)
    let moved = match record.bend_line {
      Some(line) => { ..record, bend_line: Some(line.moved(offset)), }
      None => record
    }
    // the move keeps each face's kernel shape, so lookups match either way;
    // keyed on the moved face, `faces()` gives the pattern's own faces
    aligned.set(face.moved(offset), moved)
  }
  { flat: output.flat.moved(offset), face_map: aligned, }
}

///|
/// Develop a sheet's reference shell into its flat pattern on Plane.XY
/// (build123d `unfold`, algebra mode): the pattern, and for each of its faces
/// what it developed from. `align` places the pattern within Plane.XY (one
/// value for x and y, or two); the default leaves it registered with the
/// sheet.
pub fn unfold(
  sheet : @topology.Shell,
  sheet_parameters~ : SheetMetalParameters,
  align~ : Array[@enums.Align] = [NoAlign],
) -> UnfoldOutput raise {
  unfold_impl(None, Some(sheet), Some(sheet_parameters), align)
}

// ---------------------------------------------------------------------------
// thicken (operations_part `_thicken_sheet`)

///|
/// The material of a reference shell: one thickening pass, the shell first
/// offset to the outside of the material when the reference surface lies
/// within it (build123d `thicken(sheet, sheet_parameters=...)`).
pub fn thicken_sheet(
  sheet : @topology.Shell,
  sheet_parameters~ : SheetMetalParameters,
) -> Part raise {
  if sheet.is_empty() || sheet.faces().length() == 0 {
    raise sheet_error("Can't thicken an empty sheet Shell")
  }
  let thickness = sheet_parameters.thickness
  let (inside, outside) = material_offsets(sheet_parameters)
  let material = if outside == 0.0 {
    @topology.Solid::thicken(sheet, thickness)
  } else if inside == 0.0 {
    @topology.Solid::thicken(sheet, -thickness)
  } else {
    @topology.Solid::thicken(sheet.offset(outside), thickness)
  }
  let solids = material.solids().to_array()
  let part = Part::from_shape(@topology.Compound::new(anys(solids)).as_shape())
  if !part.is_valid() || solids.is_empty() {
    raise sheet_error("Unable to create valid material from the sheet Shell")
  }
  part
}

// ---------------------------------------------------------------------------
// sheet_shells

///|
/// The two surfaces of each bend, and the distance between them: coaxial
/// cylinders side by side (build123d `_bend_pairs`).
pub fn bend_pairs(
  faces : Array[@topology.Face],
) -> Array[(@topology.Face, @topology.Face, Double)] raise {
  let cylinders = faces.filter(f => is_kind(f, Cylinder))
  let pairs = []
  for i in 0..<cylinders.length() {
    for j in (i + 1)..<cylinders.length() {
      let first = cylinders[i]
      let second = cylinders[j]
      guard first.axis_of_rotation() is Some(axis) else { continue }
      guard second.axis_of_rotation() is Some(other) else { continue }
      if !axis.is_coaxial(other) {
        continue
      }
      let span = (face : @topology.Face) => {
        let values = face
          .vertices()
          .to_array()
          .map(v => (v.to_vector() - axis.position).dot(axis.direction))
        (
          values.fold(init=1.0e300, (a, b) => @cmp.minimum(a, b)),
          values.fold(init=-1.0e300, (a, b) => @cmp.maximum(a, b)),
        )
      }
      let s0 = span(first)
      let s1 = span(second)
      if @cmp.minimum(s0.1, s1.1) - @cmp.maximum(s0.0, s1.0) <= 0.0 {
        continue
      }
      let r0 = first.radius().unwrap()
      let r1 = second.radius().unwrap()
      if (r0 - r1).abs() > @geometry.tolerance {
        pairs.push((first, second, (r0 - r1).abs()))
      }
    }
  }
  pairs
}

///|
/// Each planar face with the nearest planar face behind it facing the other
/// way in its shadow, and the distance between (build123d `_flat_pairs`).
fn flat_pairs(
  faces : Array[@topology.Face],
  reach : Double,
) -> Array[(@topology.Face, @topology.Face, Double)] raise {
  let planes = faces.filter(f => is_kind(f, Plane))
  let pairs = []
  for face in planes {
    let normal = face.normal_at()
    let shadow = @topology.Solid::extrude(face, -normal.multiply(reach))
    let behind = []
    for other in planes {
      if normal.dot(other.normal_at()) <= -1.0 + @geometry.tolerance {
        behind.push((face.distance_to(other), other))
      }
    }
    behind.sort_by((a, b) => a.0.compare(b.0))
    for item in behind {
      let (distance, other) = item
      let hit = @topology.ShapeOps::intersect(shadow, [other])
      let mut has_face = false
      for h in hit {
        if h.faces().length() > 0 {
          has_face = true
        }
      }
      if has_face {
        pairs.push((face, other, distance))
        break
      }
    }
  }
  pairs
}

///|
/// Take a constant-thickness solid apart into its two sheet surfaces and its
/// thickness (build123d `sheet_shells`): the two surfaces, larger area
/// first, and the thickness. A known `thickness` is taken as given.
pub fn sheet_shells(
  solid : &@topology.AnyShape,
  thickness? : Double,
  tolerance~ : Double = 1.0e-4,
) -> (@topology.Shell, @topology.Shell, Double) raise {
  if tolerance <= 0.0 {
    raise sheet_error("tolerance must be positive")
  }
  match thickness {
    Some(t) if t <= 0.0 => raise sheet_error("thickness must be positive")
    _ => ()
  }
  let solids = shape(solid).solids()
  if solids.length() != 1 {
    raise sheet_error("sheet_shells takes one solid, given \{solids.length()}")
  }
  let faces = solids[0].faces().to_array()
  let bends = bend_pairs(faces)
  let flats = flat_pairs(faces, solids[0].bounding_box().diagonal())
  if bends.is_empty() && flats.is_empty() {
    raise sheet_error("no pair of faces has a sheet between them")
  }
  let agreed = (
    pairs : Array[(@topology.Face, @topology.Face, Double)],
    weigh : Bool,
  ) => {
    let sorted = pairs.copy()
    sorted.sort_by((a, b) => a.2.compare(b.2))
    // by area: every pair at a distance weighs what all of them there do
    let by_distance : Map[Double, Double] = Map([])
    if weigh {
      for item in pairs {
        let key = round_to(item.2, 12)
        by_distance[key] = by_distance.get(key).unwrap_or(0.0) +
          item.0.area_without_holes()
      }
    }
    let clusters : Array[Array[(Double, Double)]] = []
    for item in sorted {
      let distance = item.2
      let weight = if weigh {
        by_distance.get(round_to(distance, 12)).unwrap_or(0.0)
      } else {
        1.0
      }
      match clusters.last() {
        Some(cluster) if distance - cluster[cluster.length() - 1].0 <=
          tolerance * distance => cluster.push((distance, weight))
        _ => clusters.push([(distance, weight)])
      }
    }
    let mut best = clusters[0]
    let mut best_weight = -1.0
    for cluster in clusters {
      let w = cluster.fold(init=0.0, (acc, x) => acc + x.1)
      if w > best_weight {
        best = cluster
        best_weight = w
      }
    }
    let ds = best.map(x => x.0)
    ds.sort()
    let n = ds.length()
    if n % 2 == 1 {
      ds[n / 2]
    } else {
      (ds[n / 2 - 1] + ds[n / 2]) / 2.0
    }
  }
  let thickness = match thickness {
    Some(t) => t
    None =>
      if bends.length() > 0 {
        agreed(bends, false)
      } else {
        agreed(flats, true)
      }
  }
  let sheet_faces : Array[@topology.Face] = []
  for item in bends + flats {
    let (first, second, distance) = item
    if (distance - thickness).abs() <= tolerance * thickness {
      for face in [first, second] {
        if !sheet_faces.iter().any(known => face.is_same(known)) {
          sheet_faces.push(face)
        }
      }
    }
  }
  let groups = if sheet_faces.is_empty() {
    []
  } else {
    @topology.Face::sew_faces(sheet_faces)
  }
  if groups.length() != 2 {
    raise sheet_error(
      "the faces \{g_general(thickness)} apart form \{groups.length()} surfaces, not the two sides of a sheet",
    )
  }
  let shells = groups.map(g => @topology.Shell::new(g.to_array()))
  if shells[0].area() >= shells[1].area() {
    (shells[0], shells[1], thickness)
  } else {
    (shells[1], shells[0], thickness)
  }
}

///|
/// Python's `f"{value:g}"` (six significant digits).
fn g_general(value : Double) -> String {
  if value == 0.0 {
    return "0"
  }
  let exponent = @math.floor(@math.log10(value.abs())).to_int()
  if exponent < -4 || exponent >= 6 {
    return value.to_string()
  }
  strip_zeros(fixed(value, @cmp.maximum(0, 5 - exponent)))
}
