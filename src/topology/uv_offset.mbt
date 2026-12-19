// build123d's topology/uv_offset.py: Face.offset_2d of a face that is not
// planar, grown or shrunk within its own surface.
//
// A cylinder (or a plane) is laid out flat through an affine map of its
// parameters, a cone is unrolled into a sector about its apex, and either
// is offset there with the planar offset and written back through a
// UVFrame; a face going round a cylinder or a cone is laid out once per
// turn its offset can reach and one period kept. Any other surface is
// offset along geodesics: bands beside the edges and discs about the
// corners, laid on the surface's parameters scaled to its lengths, are
// joined to the face's outline or cut from it with planar booleans.
//
// Face::offset_2d (two_d.mbt) calls `offset_face_2d` for a face that is
// not planar; a planar face keeps its own in-plane offset there.

///|
/// The area under which a flat face is no face (uv_offset._NO_AREA).
let uo_no_area : Double = @geometry.tolerance

///|
/// How far before the start of a period a flat face may begin and still be
/// the copy of that period (uv_offset._AT_START).
let uo_at_start : Double = 1.0e-6

///|
/// How far short of a whole circle about the apex the flat work on an
/// unrolled cone stays (uv_offset._SHORT_OF_A_CIRCLE).
let uo_short_of_a_circle : Double = 1.0e-3

///|
/// The least of a neighbouring turn laid out beside a face that goes round
/// a cone (uv_offset._NEIGHBOUR).
let uo_neighbour : Double = 0.05

///|
/// The angle under which two edges meet smoothly enough to need no disc
/// between them (uv_offset._SMOOTH).
let uo_smooth : Double = 0.02

///|
/// The most an edge may turn between two of its samples where the offsets
/// from them cross (uv_offset._FAN).
let uo_fan : Double = 0.5

///|
/// The most intervals an edge or a disc's rim is sampled at
/// (uv_offset._MOST_SAMPLES).
let uo_most_samples : Int32 = 512

///|
/// How near the ends of two edges of a flat outline are to meet as they are
/// (uv_offset._MEETING).
let uo_meeting : Double = 1.0e-9

///|
/// The length under which an edge of a flat outline is left out when the
/// outline is made again (uv_offset._TOO_SHORT).
let uo_too_short : Double = 1.0e-5

///|
/// A face that goes round a cone cannot be laid out flat with enough of the
/// turns beside it (uv_offset._NoRoom, a ValueError).
priv suberror NoRoom {
  NoRoom(String)
}

///|
/// A face grown (positive `amount`) or shrunk within its own surface
/// (build123d uv_offset.offset_face_2d): every face of the result.
fn offset_face_2d(
  face : Face,
  amount : Double,
  kind : @enums.Kind,
  tolerance : Double,
) -> ShapeList[Face] raise {
  if amount == 0.0 {
    return ShapeList::new([face])
  }
  let faces = by_surface(face, amount, kind, tolerance)
  if faces.is_empty() {
    raise value_error("nothing is left of the face")
  }
  ShapeList::new(faces)
}

///|
/// A face offset the way its surface allows: laid out flat where it
/// unrolls, along geodesics where it does not, or where laying it out
/// fails with round corners asked for (uv_offset._by_surface).
fn by_surface(
  face : Face,
  amount : Double,
  kind : @enums.Kind,
  tolerance : Double,
) -> Array[Face] raise {
  let surface = face.geom_type()
  let unrolls = surface is (Plane | Cylinder | Cone)
  if !unrolls {
    return offset_geodesic(face, amount, kind, tolerance)
  }
  let attempt = try {
    if surface is Cone {
      offset_cone(face, amount, kind, tolerance)
    } else {
      offset_affine(face, amount, kind, tolerance)
    }
  } catch {
    NoRoom(message) =>
      if kind != Arc {
        raise value_error(message)
      } else {
        None
      }
    OcctError(_) as error => if kind != Arc { raise error } else { None }
    error => raise error
  } noraise {
    faces => Some(faces)
  }
  match attempt {
    Some(faces) =>
      if !faces.is_empty() || kind != Arc || !something_is_left(face, amount) {
        return faces
      }
    None => ()
  }
  if surface is Cone {
    // a geodesic steps over the apex without noticing
    let (_, _, apex) = cone_info(face)
    if amount >= face.distance_to_point(apex) - tolerance {
      raise value_error("the offset reaches the apex of the cone")
    }
  }
  offset_geodesic(face, amount, kind, tolerance)
}

///|
/// Whether the offset of a face is sure to leave something
/// (uv_offset._something_is_left).
fn something_is_left(face : Face, amount : Double) -> Bool raise {
  if amount > 0.0 {
    return true
  }
  let mut boundary = 0.0
  for edge in boundary_of(face).0 {
    boundary += edge.length()
  }
  face.area() > -amount * boundary
}

///|
/// Flat faces written onto the surface through a frame, their outlines made
/// fit to write first (uv_offset._written).
fn written_pieces(pieces : Array[Face], frame : UVFrame) -> Array[Face] raise {
  let out = []
  for piece in pieces {
    out.append(frame.write_face(mended(piece)).to_array())
  }
  out
}

///|
fn uo_scaling(x : Double, y : Double) -> UVMap raise {
  Affine(
    @geometry.Matrix::from_rows([
      [x, 0.0, 0.0, 0.0],
      [0.0, y, 0.0, 0.0],
      [0.0, 0.0, 1.0, 0.0],
    ]),
  )
}

///|
/// A planar or cylindrical face offset on its flat pattern
/// (uv_offset._offset_affine).
fn offset_affine(
  face : Face,
  amount : Double,
  kind : @enums.Kind,
  tolerance : Double,
) -> Array[Face] raise {
  let (carrier, periods) = carrier_of(face)
  let developed = face.uv_face()
  let middle = developed.bounding_box().center()
  let l0 = face
    .derivative_at(middle.x, middle.y, 1, 0, normalize=false)
    .length()
  let l1 = face
    .derivative_at(middle.x, middle.y, 0, 1, normalize=false)
    .length()
  let flat = upward(UVFrame::new(carrier, uo_scaling(l0, l1)).lift(developed))
  let pieces = if !periods.is_empty() {
    let p = periods[0]
    let scale = (p.axis.x * l0 + p.axis.y * l1).abs()
    offset_round(flat, amount, kind, {
      axis: p.axis,
      along_u: p.along_u,
      start: p.start * scale,
      period: p.period * scale,
    })
  } else {
    offset_flat(flat, amount, kind)
  }
  written_pieces(
    pieces,
    UVFrame::new(carrier, uo_scaling(1.0 / l0, 1.0 / l1), tolerance~),
  )
}

///|
/// A face over the whole of the surface a face lies on, placed and
/// oriented as the face is, and that surface's periods (uv_offset._carrier).
fn carrier_of(face : Face) -> (Face, Array[Period]) raise {
  let carrier = uv_face_of(raw_uv_carrier(face.data.raw))
  (carrier, surface_periods(carrier))
}

// ---------------------------------------------------------------------------
// round a periodic surface

///|
fn uo_moved(face : Face, by : @geometry.Vector) -> Face raise {
  face.moved(uv_shift(by))
}

///|
/// A flat face offset as the unrolling of a face on a surface closing on
/// itself along `turn`: one period's worth (uv_offset._offset_round).
fn offset_round(
  flat : Face,
  amount : Double,
  kind : @enums.Kind,
  turn : Period,
) -> Array[Face] raise {
  let length = turn.period
  let reach = 1 + @math.ceil(amount.abs() / length).to_int()
  let shifts = Array::makei(2 * reach + 1, i => {
    turn.axis.multiply((i - reach).to_double() * length)
  })
  let box = flat.bounding_box()
  let regions = if (box.max - box.min).dot(turn.axis) >= length - uo_at_start {
    // all the way round: its turns join into a strip
    let sources = joined(shifts.map(s => uo_moved(flat, s)))
    let out = []
    for source in sources {
      out.append(offset_flat(source, amount, kind))
    }
    out
  } else {
    let parts = offset_flat(flat, amount, kind)
    let copies = []
    for part in parts {
      for s in shifts {
        copies.push(uo_moved(part, s))
      }
    }
    joined(copies)
  }
  one_period(regions, turn)
}

///|
/// The faces of an intersection of two flat faces.
fn intersect_faces(a : Face, b : Face) -> Array[Face] raise {
  let out = []
  for shape in ShapeOps::intersect(a, [b]) {
    out.append(shape.faces().to_array())
  }
  out
}

///|
/// One period's worth of flat regions that repeat every period
/// (uv_offset._one_period).
fn one_period(regions : Array[Face], turn : Period) -> Array[Face] raise {
  let axis = turn.axis
  let length = turn.period
  let start = turn.start
  let pieces = []
  if regions.is_empty() {
    return pieces
  }
  let window = flat_window(regions, axis, start, length)
  for region in regions {
    let box = region.bounding_box()
    let low = box.min.dot(axis)
    if (box.max - box.min).dot(axis) >= length - uo_at_start &&
      !intersect_faces(region, uo_moved(region, axis.multiply(length))).is_empty() {
      // it meets itself a turn on: a strip, of which one period is kept
      pieces.append(intersect_faces(region, window))
    } else if start - uo_at_start <= low && low < start + length - uo_at_start {
      pieces.push(region) // the copy that starts in the surface's range
    }
  }
  pieces
}

///|
/// A flat rectangle over one period along `axis` from `start`, covering
/// every region across it (uv_offset._window).
fn flat_window(
  regions : Array[Face],
  axis : @geometry.Vector,
  start : Double,
  length : Double,
) -> Face raise {
  let across = uv_vec(axis.y, axis.x)
  let mut low = 1.0e308
  let mut high = -1.0e308
  for region in regions {
    let box = region.bounding_box()
    low = low.min(box.min.dot(across))
    high = high.max(box.max.dot(across))
  }
  let low = low - 1.0
  let high = high + 1.0
  flat_region(
    Wire::make_polygon([
      axis.multiply(start) + across.multiply(low),
      axis.multiply(start + length) + across.multiply(low),
      axis.multiply(start + length) + across.multiply(high),
      axis.multiply(start) + across.multiply(high),
    ]),
  )
}

// ---------------------------------------------------------------------------
// round a cone

///|
/// The flat plane about the apex of an unrolled cone (uv_offset._Sector).
priv struct Sector {
  apex : @geometry.Vector
  centre : @geometry.Vector
  turn : Double
}

///|
fn Sector::angle(self : Sector, point : @geometry.Vector) -> Double {
  let offset = point - self.apex
  @math.atan2(self.centre.cross(offset).z, self.centre.dot(offset))
}

///|
fn Sector::wedge(
  self : Sector,
  low : Double,
  high : Double,
  radius : Double,
) -> Face raise {
  let steps = @math.ceil((high - low) / (@math.PI / 6.0)).to_int().max(1)
  let step = (high - low) / steps.to_double()
  let side = uv_vec(-self.centre.y, self.centre.x)
  let reach = radius / @math.cos(step / 2.0) // the chords stay outside the radius
  let points = [self.apex]
  for i in 0..<=steps {
    let a = low + i.to_double() * step
    points.push(
      self.apex +
      (self.centre.multiply(@math.cos(a)) + side.multiply(@math.sin(a))).multiply(
        reach,
      ),
    )
  }
  flat_region(Wire::make_polygon(points))
}

///|
fn Sector::turned(self : Sector, flat : Face, turns : Int32) -> Face raise {
  flat.rotate(
    @geometry.Axis::new(
      self.apex,
      uv_vec(0, 0) + @geometry.Vector::new(0, 0, 1),
    ),
    turns.to_double() * self.turn * 180.0 / @math.PI,
  )
}

///|
/// A conical face offset on its flat pattern, the cone unrolled about its
/// apex (uv_offset._offset_cone).
fn offset_cone(
  face : Face,
  amount : Double,
  kind : @enums.Kind,
  tolerance : Double,
) -> Array[Face] raise {
  let (carrier, _) = carrier_of(face)
  let developed = face.uv_face()
  let box = developed.bounding_box()
  let middle = box.center()
  // the surface's point at the middle, placed as the face is
  let (u0, u1, v0, v1) = face.uv_bounds()
  let origin = face.position_at(
    (middle.x - u0) / (u1 - u0),
    (middle.y - v0) / (v1 - v0),
  )
  let location = @geometry.Location::from_plane(
    @geometry.Plane::new(
      origin~,
      x_dir=face.derivative_at(middle.x, middle.y, 1, 0, normalize=false),
      z_dir=face.normal_at(surface_point=origin),
    ),
  )
  let cone = cone_sector(face, location)
  // how far from the apex the face's near and far ends are
  let a = (box.min.y - cone.v_apex) * cone.sign
  let b = (box.max.y - cone.v_apex) * cone.sign
  let nearest = a.min(b)
  let furthest = a.max(b)
  if nearest <= tolerance {
    raise value_error(
      "a face that reaches the apex of its cone cannot be offset within it",
    )
  }
  // the frame may give its origin a parameter whole turns from the face's
  let u_origin = face.param_at_point(origin, normalize=false).0
  let turns = uv_round((middle.x - u_origin) / (2.0 * @math.PI))
  let developed = if turns != 0.0 {
    uo_moved(developed, uv_vec(-turns * 2.0 * @math.PI, 0))
  } else {
    developed
  }
  let to_flat = cone_inverse_map(face, location)
  let flat = upward(flattened(developed, to_flat, tolerance))
  let (ax, ay) = to_flat(u_origin, cone.v_apex)
  let apex = uv_vec(ax, ay)
  let sector = {
    apex,
    centre: (-apex).normalized(),
    turn: 2.0 * @math.PI * cone.scale,
  }
  // all the way round: a turn wide, measured where the cone is widest
  let round_the_cone = (box.max.x - box.min.x - 2.0 * @math.PI).abs() *
    cone.scale *
    furthest <=
    uo_at_start
  let apex_vertex = Vertex::at(apex)
  let at_the_apex = (flats : Array[Face]) => {
    for flat in flats {
      if flat.distance_to(apex_vertex) <= tolerance {
        return true
      }
    }
    false
  }
  let pieces = if round_the_cone {
    offset_round_cone(flat, amount, kind, sector, nearest)
  } else {
    let pieces = offset_flat(flat, amount, kind)
    if !at_the_apex(pieces) {
      into_one_turn(pieces, sector)
    } else {
      pieces
    }
  }
  if at_the_apex(pieces) {
    raise value_error("the offset reaches the apex of the cone")
  }
  written_pieces(
    pieces,
    UVFrame::new(carrier, Mapping(cone_map(face, location)), tolerance~),
  )
}

///|
/// The unrolling of a face that goes all the way round a cone, offset: one
/// turn's worth (uv_offset._offset_round_cone).
fn offset_round_cone(
  flat : Face,
  amount : Double,
  kind : @enums.Kind,
  sector : Sector,
  nearest : Double,
) -> Array[Face] raise {
  let ratio = 1.5 * amount.abs() / nearest
  if ratio >= 1.0 {
    raise NoRoom("the offset reaches too near the apex of the cone")
  }
  let spare = (2.0 * @math.PI - uo_short_of_a_circle - sector.turn) / 2.0
  let beside = @math.asin(ratio).max(uo_neighbour.min(spare))
  if beside > spare {
    raise NoRoom(
      "the cone is too nearly flat for a face that goes round it to be offset by this much",
    )
  }
  let radius = reach_of(sector.apex, [flat])
  let half = sector.turn / 2.0
  let strip = [flat]
  let mut laid = 0.0
  let mut turns = 1
  while laid < beside {
    let width = sector.turn.min(beside - laid)
    // the start of the turn after, and the end of the turn before
    for
      item in [
        (sector.wedge(-half, -half + width, radius), turns),
        (sector.wedge(half - width, half, radius), -turns),
      ] {
      let (wedge, way) = item
      for piece in intersect_faces(flat, wedge) {
        strip.push(sector.turned(piece, way))
      }
    }
    laid += width
    turns += 1
  }
  let regions = []
  for source in joined(strip) {
    regions.append(offset_flat(source, amount, kind))
  }
  if regions.is_empty() {
    return []
  }
  let window = sector.wedge(-half, half, reach_of(sector.apex, regions))
  let out = []
  for region in regions {
    out.append(intersect_faces(region, window))
  }
  out
}

///|
/// The parts of an offset laid out about the apex, brought into the turn
/// about the middle of the face (uv_offset._into_one_turn).
fn into_one_turn(parts : Array[Face], sector : Sector) -> Array[Face] raise {
  let mut furthest = -1.0
  for part in parts {
    for edge in part.outer_wire().edges() {
      for i in 0..<=16 {
        furthest = furthest.max(
          sector.angle(edge.position_at(i.to_double() / 16.0)).abs(),
        )
      }
    }
  }
  let half = sector.turn / 2.0
  if furthest < 0.0 || furthest < half - 1.0e-9 {
    return parts
  }
  if furthest >= @math.PI - uo_short_of_a_circle {
    raise value_error(
      "the cone is too nearly flat for this offset to be laid out",
    )
  }
  let radius = reach_of(sector.apex, parts)
  let pieces = []
  let beyond = @math.ceil((furthest - half) / sector.turn).to_int()
  for turns in -beyond..<=beyond {
    let t = turns.to_double()
    let low = ((t - 0.5) * sector.turn).max(
      -@math.PI + uo_short_of_a_circle / 2.0,
    )
    let high = ((t + 0.5) * sector.turn).min(
      @math.PI - uo_short_of_a_circle / 2.0,
    )
    if low >= high {
      continue
    }
    let wedge = sector.wedge(low, high, radius)
    for part in parts {
      for piece in intersect_faces(part, wedge) {
        pieces.push(sector.turned(piece, -turns))
      }
    }
  }
  joined(pieces)
}

///|
/// A distance from the apex past the furthest of some flat faces
/// (uv_offset._reach).
fn reach_of(apex : @geometry.Vector, flats : Array[Face]) -> Double raise {
  let mut furthest = 0.0
  for flat in flats {
    let box = flat.bounding_box()
    for x in [box.min.x, box.max.x] {
      for y in [box.min.y, box.max.y] {
        furthest = furthest.max(@math.hypot(x - apex.x, y - apex.y))
      }
    }
  }
  furthest + 1.0
}

///|
/// A face's outline in its parameters laid out flat through a map from
/// (u, v) to flat (x, y) (uv_offset._flattened).
fn flattened(
  developed : Face,
  to_flat : PointMap,
  tolerance : Double,
) -> Face raise {
  let flat_wire = (wire : Wire) => {
    let edges = []
    for edge in wire.order_edges() {
      edges.append(flat_edges(edge, to_flat, tolerance))
    }
    Wire::new(edges)
  }
  Face::new(
    flat_wire(developed.outer_wire()),
    inner_wires=developed.inner_wires().to_array().map(w => flat_wire(w)),
  )
}

///|
/// The flat image of one uv-plane edge: a line or an arc where the image is
/// one to within the tolerance, else a spline refined until it is within
/// it (uv_offset._flat_edges).
fn flat_edges(
  edge : Edge,
  to_flat : PointMap,
  tolerance : Double,
) -> Array[Edge] raise {
  let image = (position : Double) => {
    let uv = edge.position_at(position)
    let (x, y) = to_flat(uv.x, uv.y)
    uv_vec(x, y)
  }
  let mut count = 16
  let mut points = Array::makei(count + 1, i => {
    i.to_double() / count.to_double()
  }).map(image)
  let start = points[0]
  let end = points[count]
  let closed = (end - start).length() <= tolerance
  if !closed {
    let chord = end - start
    if points
      .iter()
      .all(p => chord.cross(p - start).z.abs() <= tolerance * chord.length()) {
      return [Edge::make_line(start, end)]
    }
  }
  match circle_through(start, points[count / 3], points[2 * count / 3]) {
    Some((centre, radius)) if points
      .iter()
      .all(p => ((p - centre).length() - radius).abs() <= tolerance) =>
      if closed {
        return [
          Edge::make_three_point_arc(start, points[4], points[8]),
          Edge::make_three_point_arc(points[8], points[12], start),
        ]
      } else {
        return [Edge::make_three_point_arc(start, points[count / 2], end)]
      }
    _ => ()
  }
  while true {
    let spline = if closed {
      Edge::make_spline(points[:count].to_owned(), periodic=true)
    } else {
      Edge::make_spline(points)
    }
    let mut error = 0.0
    for i in 0..<count {
      error = error.max(
        spline.distance_to_point(
          image((i.to_double() + 0.5) / count.to_double()),
        ),
      )
    }
    if error <= tolerance {
      return [spline]
    }
    if count >= 1024 {
      raise value_error(
        "the flat image of an edge is still \{@geometry.py_format_g(error, 3)} from the edge, over the tolerance of \{@geometry.py_repr(tolerance)}",
      )
    }
    count *= 2
    let c = count
    points = Array::makei(c + 1, i => i.to_double() / c.to_double()).map(image)
  }
  []
}

///|
/// The centre and radius of the circle through three flat points, None
/// when they are in a line (uv_offset._circle).
fn circle_through(
  first : @geometry.Vector,
  second : @geometry.Vector,
  third : @geometry.Vector,
) -> (@geometry.Vector, Double)? {
  let one = second - first
  let other = third - first
  let twice_area = one.cross(other).z
  let size = one.length().max(other.length())
  if twice_area.abs() <= 1.0e-12 * size * size {
    return None
  }
  let centre = first +
    uv_vec(
      (other.y * one.dot(one) - one.y * other.dot(other)) / (2.0 * twice_area),
      (one.x * other.dot(other) - other.x * one.dot(one)) / (2.0 * twice_area),
    )
  Some((centre, (centre - first).length()))
}

// ---------------------------------------------------------------------------
// on a surface that does not unroll

///|
/// A surface's parameters stretched to its own lengths: the work plane
/// (uv_offset._Chart). `carrier` holds the whole surface.
priv struct Chart {
  carrier : Face
  stretch : @geometry.Vector
}

///|
/// S_u, S_v, S_uu, S_vv and S_uv at (u, v).
fn Chart::derivatives(
  self : Chart,
  u : Double,
  v : Double,
) -> Array[@geometry.Vector] raise {
  let out = FixedArray::make(15, 0.0)
  raw_uv_surface_d2(self.carrier.data.raw, u, v, out)
  uv_ok()
  Array::makei(5, i => vec_at(out, 3 * i))
}

///|
fn Chart::work(self : Chart, u : Double, v : Double) -> @geometry.Vector {
  uv_vec(u * self.stretch.x, v * self.stretch.y)
}

///|
/// Where the geodesic leaving (u, v) along the unit tangent `heading` is
/// after `length`, on the work plane.
fn Chart::walk(
  self : Chart,
  u : Double,
  v : Double,
  heading : @geometry.Vector,
  length : Double,
  tolerance : Double,
) -> @geometry.Vector raise {
  let d = self.derivatives(u, v)
  let end = geodesic_end(
    self.carrier,
    (u, v),
    tangent_components(d[0], d[1], heading),
    length,
    tolerance / 10.0 / self.stretch.x.max(self.stretch.y),
  ) catch {
    @geometry.ValueError(_) =>
      raise value_error("the offset reaches a pole of the surface")
    e => raise e
  }
  self.work(end.0, end.1)
}

///|
/// A point of a boundary edge and its offset, on the work plane
/// (uv_offset._Sample).
priv struct Sample {
  parameter : Double
  on_edge : @geometry.Vector
  offset : @geometry.Vector
  tangent : @geometry.Vector
}

///|
/// The pcurve of an edge on a face: its range, and (u, v, du, dv) at each
/// parameter.
fn pcurve_at(
  edge : Edge,
  face : Face,
  params : Array[Double],
) -> ((Double, Double), Array[(Double, Double, Double, Double)]) raise {
  let out = FixedArray::make(2 + 4 * params.length(), 0.0)
  raw_uv_pcurve(
    edge.data.raw,
    face.data.raw,
    FixedArray::from_array(params),
    params.length(),
    out,
  )
  uv_ok()
  (
    (out[0], out[1]),
    Array::makei(params.length(), i => {
      (out[2 + 4 * i], out[3 + 4 * i], out[4 + 4 * i], out[5 + 4 * i])
    }),
  )
}

///|
fn pcurve_range(edge : Edge, face : Face) -> (Double, Double) raise {
  pcurve_at(edge, face, []).0
}

///|
fn not_built() -> Error {
  OcctError(
    "the offset could not be built on this surface; an amount larger than the tightest curve of the boundary is the usual cause",
  )
}

///|
/// A face on any surface offset by following geodesics
/// (uv_offset._offset_geodesic).
fn offset_geodesic(
  face : Face,
  amount : Double,
  kind : @enums.Kind,
  tolerance : Double,
) -> Array[Face] raise {
  if kind != Arc {
    raise value_error(
      "only Kind.ARC corners can be made on a surface that does not unroll",
    )
  }
  let (edges, at_pole) = boundary_of(face)
  if edges.is_empty() {
    return [face] // a whole sphere or torus has no boundary to move
  }
  if at_pole {
    raise value_error(
      "a face that reaches a pole of its surface cannot be offset within it",
    )
  }
  let (carrier, periods) = carrier_of(face)
  let developed = face.uv_face()
  let middle = developed.bounding_box().center()
  let first = { carrier, stretch: @geometry.Vector::new(1, 1, 1), }.derivatives(
    middle.x,
    middle.y,
  )
  let chart = {
    carrier,
    stretch: @geometry.Vector::new(first[0].length(), first[1].length(), 1),
  }
  let sx = chart.stretch.x
  let sy = chart.stretch.y
  let flat = upward(UVFrame::new(carrier, uo_scaling(sx, sy)).lift(developed))
  let mut tools = margin(chart, flat, face, edges, amount, tolerance)
  let turns = periods.map(p => {
    let scale = p.axis.dot(chart.stretch)
    {
      axis: p.axis,
      along_u: p.along_u,
      start: p.start * scale,
      period: p.period * scale,
    }
  })
  let box = flat.bounding_box()
  let round_it = turns.map(t => {
    (box.max - box.min).dot(t.axis) >= t.period - uo_at_start
  })
  // round a turn the face goes all the way round, the margin of its
  // boundary beyond the seam is that of the turn before and after
  for i, t in turns {
    if round_it[i] {
      let reach = 1 + @math.ceil(amount.abs() / t.period).to_int()
      let moved = []
      for tool in tools {
        for k in -reach..<=reach {
          moved.push(uo_moved(tool, t.axis.multiply(k.to_double() * t.period)))
        }
      }
      tools = moved
    }
  }
  let regions = reshaped(flat, tools, amount, turns, round_it) catch {
    _ => raise not_built()
  }
  let mut ended = false
  let regions = if amount > 0.0 {
    let covered = within_the_surface(regions, chart, middle)
    let mut before = 0.0
    let mut after = 0.0
    for r in regions {
      before += r.area()
    }
    for r in covered {
      after += r.area()
    }
    ended = (before - after).abs() > uo_no_area
    covered
  } else {
    regions
  }
  let faces = written_pieces(
    regions,
    UVFrame::new(carrier, uo_scaling(1.0 / sx, 1.0 / sy), tolerance~),
  ) catch {
    _ => raise not_built()
  }
  prove(edges, faces, amount, ended)
  faces
}

///|
/// A flat face with the margin of its boundary joined to it, or cut from it
/// for a negative amount, and one period kept of what repeats
/// (uv_offset._reshaped).
fn reshaped(
  flat : Face,
  tools : Array[Face],
  amount : Double,
  turns : Array[Period],
  round_it : Array[Bool],
) -> Array[Face] raise {
  let margin_faces = joined(tools)
  let mut regions = if amount > 0.0 {
    joined([flat, ..margin_faces])
  } else if margin_faces.is_empty() {
    [flat]
  } else {
    flat.cut(margin_faces.map(f => (f : &AnyShape))).faces().to_array()
  }
  for i, turn in turns {
    if !round_it[i] {
      let reach = 1 + @math.ceil(amount.abs() / turn.period).to_int()
      let copies = []
      for region in regions {
        for k in -reach..<=reach {
          copies.push(
            uo_moved(region, turn.axis.multiply(k.to_double() * turn.period)),
          )
        }
      }
      regions = joined(copies)
    }
    regions = one_period(regions, turn)
  }
  if turns.length() == 2 {
    regions = cut_at_the_other_seam(regions, turns)
  }
  regions
}

///|
/// Check that the faces written are the offset of a boundary
/// (uv_offset._prove).
fn prove(
  boundary : Array[Edge],
  faces : Array[Face],
  amount : Double,
  ended : Bool,
) -> Unit raise {
  if !faces.iter().all(f => f.is_valid()) {
    raise not_built()
  }
  let rim = Compound::new(boundary.map(e => (e : &AnyShape)))
  let points = []
  for i, face in faces {
    for edge in boundary_of(face).0 {
      let point = edge.position_at(0.5)
      let touched = []
      for j, other in faces {
        if j != i && other.distance_to_point(point) < @geometry.tolerance {
          touched.push(other)
        }
      }
      if touched.is_empty() {
        points.push(point)
      } else {
        for other in touched {
          // inside another of the faces: they overlap
          if other
            .wires()
            .iter()
            .all(w => {
              (w.distance_to_point(point) catch { _ => 0.0 }) >
              @geometry.tolerance
            }) {
            raise not_built()
          }
        }
      }
    }
  }
  let distance = amount.abs()
  let step = (points.length() / 48).max(1)
  let mut i = 0
  while i < points.length() {
    let away = rim.distance_to_point(points[i])
    if away > 1.2 * distance + @geometry.tolerance ||
      (!ended && away < distance / 2.0) {
      raise not_built()
    }
    i += step
  }
}

///|
/// Flat regions on a surface closing on itself both ways, each one going
/// all the way round one way cut where it crosses the other's seam
/// (uv_offset._cut_at_the_other_seam).
fn cut_at_the_other_seam(
  regions : Array[Face],
  turns : Array[Period],
) -> Array[Face] raise {
  let pieces = []
  for region in regions {
    let mut parts = [region]
    let box = region.bounding_box()
    for pair in [(turns[0], turns[1]), (turns[1], turns[0])] {
      let (turn, other) = pair
      if (box.max - box.min).dot(turn.axis) < turn.period - uo_at_start {
        continue
      }
      let low = box.min.dot(other.axis)
      let high = box.max.dot(other.axis)
      let crossed = []
      let first = @math.ceil((low - other.start) / other.period).to_int()
      let last = @math.ceil((high - other.start) / other.period).to_int()
      for k in first..<last {
        let at = other.start + k.to_double() * other.period
        if low + uo_at_start < at && at < high - uo_at_start {
          crossed.push(k)
        }
      }
      if !crossed.is_empty() {
        let out = []
        for k in [crossed[0] - 1, ..crossed] {
          let window = flat_window(
            [region],
            other.axis,
            other.start + k.to_double() * other.period,
            other.period,
          )
          out.append(intersect_faces(region, window))
        }
        parts = out
      }
    }
    pieces.append(parts)
  }
  pieces
}

///|
/// A flat face left by an offset or booleans with its outlines made fit to
/// write (uv_offset._mended).
fn mended(flat : Face) -> Face raise {
  let wires = [flat.outer_wire(), ..flat.inner_wires().to_array()]
  let mut changed = false
  let outlines = wires.map(wire => {
    let (outline, remade) = closed_up(wire)
    if remade {
      changed = true
    }
    outline
  })
  if !changed {
    return flat
  }
  upward(Face::new(outlines[0], inner_wires=outlines[1:].to_owned()))
}

///|
/// A closed flat wire whose edges meet end to start and none of which is
/// too short to write, and whether it had to be made again
/// (uv_offset._closed_up).
fn closed_up(wire : Wire) -> (Wire, Bool) raise {
  let too_short = uo_too_short.max(1.0e-6 * wire.bounding_box().diagonal())
  let out = FixedArray::make(1, 0.0)
  let raw = uv_check(
    raw_uv_closed_up(wire.data.raw, too_short, uo_meeting, out),
  )
  if out[0] > 0.5 {
    (typed(raw, Wire, "closed_up"), true)
  } else {
    (wire, false)
  }
}

///|
/// The edges that bound a face's material, and whether the face reaches a
/// pole of its surface (uv_offset._boundary).
fn boundary_of(face : Face) -> (Array[Edge], Bool) raise {
  let out = FixedArray::make(1, 0.0)
  let raw = uv_check(raw_uv_boundary(face.data.raw, out))
  (
    raw_children(raw).map(r => (ShapeLike::from_data(ShapeData::new(r)) : Edge)),
    out[0] > 0.5,
  )
}

///|
/// Flat regions kept to the part of the work plane the surface covers
/// (uv_offset._within_the_surface).
fn within_the_surface(
  regions : Array[Face],
  chart : Chart,
  middle : @geometry.Vector,
) -> Array[Face] raise {
  let bounds = FixedArray::make(4, 0.0)
  raw_uv_surface_bounds(chart.carrier.data.raw, bounds)
  uv_ok()
  let periods = surface_periods(chart.carrier)
  let periodic = [
    periods.iter().any(p => p.along_u),
    periods.iter().any(p => !p.along_u),
  ]
  let mut regions = regions
  for index in 0..<2 {
    let axis = if index == 0 { uv_vec(1, 0) } else { uv_vec(0, 1) }
    if periodic[index] || regions.is_empty() {
      continue
    }
    let across = uv_vec(axis.y, axis.x)
    let scale = axis.dot(chart.stretch)
    for item in [(bounds[2 * index], 1.0), (bounds[2 * index + 1], -1.0)] {
      let (limit, inwards) = item
      if limit.abs() > 1.0e99 {
        continue // the surface carries on for ever
      }
      let boxes = regions.map(r => r.bounding_box())
      let reached = boxes
        .iter()
        .any(box => {
          (box.min.dot(axis) - limit * scale) * inwards <= uo_at_start ||
          (box.max.dot(axis) - limit * scale) * inwards <= uo_at_start
        })
      if !reached {
        continue
      }
      // a pole is where the surface has no length across this direction
      let at = if index == 0 { (limit, middle.y) } else { (middle.x, limit) }
      let lengths = chart.derivatives(at.0, at.1)
      if lengths[1 - index].length() <= 1.0e-9 * across.dot(chart.stretch) {
        raise value_error("the offset reaches a pole of the surface")
      }
      let mut low = 1.0e308
      let mut high = -1.0e308
      let mut far = 0.0
      for box in boxes {
        low = low.min(box.min.dot(across))
        high = high.max(box.max.dot(across))
        far = far.max((box.max - box.min).dot(axis))
      }
      let low = low - 1.0
      let high = high + 1.0
      let far = far + 1.0
      let near = axis.multiply(limit * scale)
      let covered = flat_region(
        Wire::make_polygon([
          near + across.multiply(low),
          near + across.multiply(high),
          near + axis.multiply(inwards * 3.0 * far) + across.multiply(high),
          near + axis.multiply(inwards * 3.0 * far) + across.multiply(low),
        ]),
      )
      let next = []
      for region in regions {
        next.append(intersect_faces(region, covered))
      }
      regions = next
    }
  }
  regions
}

///|
/// The work-plane faces that cover the surface within `amount` of a face's
/// boundary, on the side the offset moves it to: bands along the edges and
/// discs about the corners (uv_offset._margin).
fn margin(
  chart : Chart,
  flat : Face,
  face : Face,
  edges : Array[Edge],
  amount : Double,
  tolerance : Double,
) -> Array[Face] raise {
  let distance = amount.abs()
  let tools = []
  let ends : Array[(@geometry.Vector, @geometry.Vector, (Double, Double))] = []
  for edge in edges {
    let (first, last) = pcurve_range(edge, face)
    let side = outwards(chart, flat, edge, face, distance) *
      (if amount > 0.0 { 1.0 } else { -1.0 })
    tools.append(beside_edge(chart, edge, face, side, distance, tolerance))
    let (_, at) = pcurve_at(edge, face, [first, last])
    for i, leaving in [1.0, -1.0] {
      let (u, v, du, dv) = at[i]
      let d = chart.derivatives(u, v)
      let along = (d[0].multiply(du) + d[1].multiply(dv))
        .normalized()
        .multiply(leaving)
      let place = surface_points(chart.carrier, [uv_vec(u, v)])[0]
      ends.push((place, along, (u, v)))
    }
  }
  let mut ends = ends
  while !ends.is_empty() {
    let (place, along, parameters) = ends.pop().unwrap()
    let here = ends.filter(e => (e.0 - place).length() <= uo_at_start)
    ends = ends.filter(e => (e.0 - place).length() > uo_at_start)
    // two edges that carry straight on through a vertex leave no gap
    if here.length() != 1 || along.dot(here[0].1) > -@math.cos(uo_smooth) {
      tools.push(disc(chart, parameters, distance, tolerance))
    }
  }
  tools
}

///|
/// Which way round the face lies from one of its edges
/// (uv_offset._outwards): 1.0 when the edge's direction crossed with the
/// surface's normal points out of the face.
fn outwards(
  chart : Chart,
  flat : Face,
  edge : Edge,
  face : Face,
  distance : Double,
) -> Double raise {
  let (first, last) = pcurve_range(edge, face)
  let (_, at) = pcurve_at(edge, face, [(first + last) / 2.0])
  let (u, v, du, dv) = at[0]
  let d = chart.derivatives(u, v)
  let along = (d[0].multiply(du) + d[1].multiply(dv)).normalized()
  let across = along.cross(d[0].cross(d[1]).normalized())
  let step = tangent_components(d[0], d[1], across)
  let way = uv_vec(step.0 * chart.stretch.x, step.1 * chart.stretch.y).normalized()
  let on_edge = chart.work(u, v)
  let mut reach = distance / 10.0
  for _ in 0..<8 {
    let beyond = flat.is_inside(on_edge + way.multiply(reach))
    let behind = flat.is_inside(on_edge - way.multiply(reach))
    if beyond != behind {
      return if beyond { -1.0 } else { 1.0 }
    }
    reach /= 4.0 // the face is thinner here than the step
  }
  raise OcctError("could not tell which side of an edge its face is on")
}

///|
/// The work-plane faces covering the surface within `distance` of one edge
/// on one side of it (uv_offset._beside_edge).
fn beside_edge(
  chart : Chart,
  edge : Edge,
  face : Face,
  side : Double,
  distance : Double,
  tolerance : Double,
) -> Array[Face] raise {
  let (first, last) = pcurve_range(edge, face)
  let known : Map[Double, Sample] = Map([])
  let sample = (parameter : Double) => {
    match known.get(parameter) {
      Some(s) => s
      None => {
        let (_, at) = pcurve_at(edge, face, [parameter])
        let (u, v, du, dv) = at[0]
        let d = chart.derivatives(u, v)
        let along = (d[0].multiply(du) + d[1].multiply(dv)).normalized()
        let heading = along.cross(d[0].cross(d[1]).normalized()).multiply(side)
        let s = {
          parameter,
          on_edge: chart.work(u, v),
          offset: chart.walk(u, v, heading, distance, tolerance),
          tangent: uv_vec(du * chart.stretch.x, dv * chart.stretch.y).normalized(),
        }
        known.set(parameter, s)
        s
      }
    }
  }
  let sampled = (count : Int32) => {
    let out = []
    for i in 0..<=count {
      out.push(
        sample(first + (last - first) * i.to_double() / count.to_double()),
      )
    }
    out
  }
  let mut count = 8
  let mut samples = sampled(count)
  let mut finer = []
  while true {
    finer = sampled(2 * count)
    if settled(samples, finer, tolerance) {
      break
    }
    if 2 * count >= uo_most_samples {
      raise value_error(
        "the offset of an edge could not be followed to within the tolerance of \{@geometry.py_repr(tolerance)}; it turns too sharply, as it does round a pole of the surface",
      )
    }
    count *= 2
    samples = finer
  }
  let samples = finer
  // the other side of the edge, a fraction of the way, short enough that
  // these do not cross
  let mut fraction = 0.25
  let crosses = (f : Double) => {
    for i in 0..<(samples.length() - 1) {
      let here = samples[i]
      let there = samples[i + 1]
      if crossing(
          here.on_edge,
          here.on_edge - (here.offset - here.on_edge).multiply(f),
          there.on_edge,
          there.on_edge - (there.offset - there.on_edge).multiply(f),
        ) {
        return true
      }
    }
    false
  }
  while fraction > 1.0e-3 && crosses(fraction) {
    fraction /= 2.0
  }
  let behind = samples.map(s => {
    s.on_edge - (s.offset - s.on_edge).multiply(fraction)
  })
  let faces = []
  let last_index = samples.length() - 1
  let closed = (samples[0].on_edge - samples[last_index].on_edge).length() <=
    uo_at_start
  let runs = sample_runs(samples)
  if closed && runs.length() == 1 && runs[0].0 {
    // a ring: all the way round a loop that its offset never crosses
    let loops = [
      flat_region(
        Wire::new([through(samples[:last_index].to_owned().map(s => s.offset))]),
      ),
      flat_polygon(behind[:last_index].to_owned()),
    ]
    loops.sort_by((a, b) => a.area().compare(b.area()))
    return loops[1].cut([loops[0]]).faces().to_array()
  }
  // each end of the edge is closed by way of a point past it
  let tips : Map[Int32, Array[@geometry.Vector]] = Map([])
  if !closed {
    for item in [(0, -1.0), (last_index, 1.0)] {
      let (index, way) = item
      tips.set(index, [
        samples[index].on_edge +
        samples[index].tangent.multiply(way * distance / 2.0),
      ])
    }
  }
  let tips_at = (i : Int32) => tips.get(i).unwrap_or([])
  for run in runs {
    let (regular, start, end) = run
    if regular {
      let outline = [offset_curve(samples[start:end + 1].to_owned())]
      let behind_run = behind[start:end + 1].to_owned()
      behind_run.rev_in_place()
      let corners = [
        samples[end].offset,
        ..tips_at(end),
        ..behind_run,
        ..tips_at(start),
        samples[start].offset,
      ]
      for i in 0..<(corners.length() - 1) {
        outline.push(Edge::make_line(corners[i], corners[i + 1]))
      }
      faces.push(flat_region(Wire::new(outline)))
    } else {
      // a fan to each offset from the far side of the edge
      let mut here = start
      while here < end {
        let mut there = here + 1
        while there < end &&
              samples[here].tangent.dot(samples[there + 1].tangent) >=
              @math.cos(uo_fan) {
          there += 1
        }
        let far_side = behind[here:there + 1].to_owned()
        faces.append(
          flat_polygons([samples[here].offset, ..tips_at(here), ..far_side]),
        )
        faces.append(
          flat_polygons([samples[there].offset, ..far_side, ..tips_at(there)]),
        )
        here = there
      }
    }
  }
  faces
}

///|
/// Whether an edge sampled twice as finely says the same as it did
/// (uv_offset._settled).
fn settled(
  coarse : Array[Sample],
  fine : Array[Sample],
  tolerance : Double,
) -> Bool raise {
  for run in sample_runs(coarse) {
    let (regular, start, end) = run
    if regular {
      let curve = offset_curve(coarse[start:end + 1].to_owned())
      for i in start..<end {
        if curve.distance_to_point(fine[2 * i + 1].offset) > tolerance {
          return false
        }
      }
    } else {
      for i in start..<end {
        if coarse[i].tangent.dot(coarse[i + 1].tangent) < @math.cos(uo_fan) {
          return false
        }
      }
    }
  }
  true
}

///|
/// The samples of an edge in runs (regular, first, last)
/// (uv_offset._runs).
fn sample_runs(samples : Array[Sample]) -> Array[(Bool, Int32, Int32)] {
  let runs : Array[(Bool, Int32, Int32)] = []
  for i in 0..<(samples.length() - 1) {
    let here = samples[i]
    let there = samples[i + 1]
    let regular = (there.offset - here.offset).dot(here.tangent + there.tangent) >
      1.0e-9 &&
      !crossing(here.on_edge, here.offset, there.on_edge, there.offset)
    if !runs.is_empty() && runs[runs.length() - 1].0 == regular {
      runs[runs.length() - 1] = (regular, runs[runs.length() - 1].1, i + 1)
    } else {
      runs.push((regular, i, i + 1))
    }
  }
  runs
}

///|
/// Whether the flat segment from the first point to the second crosses the
/// one from the third to the fourth (uv_offset._crossing).
fn crossing(
  first : @geometry.Vector,
  second : @geometry.Vector,
  third : @geometry.Vector,
  fourth : @geometry.Vector,
) -> Bool {
  let side = (
    start : @geometry.Vector,
    end : @geometry.Vector,
    point : @geometry.Vector,
  ) => (end - start).cross(point - start).z
  side(first, second, third) * side(first, second, fourth) < 0.0 &&
  side(third, fourth, first) * side(third, fourth, second) < 0.0
}

///|
/// The flat curve through the offsets of a run of samples
/// (uv_offset._offset_curve).
fn offset_curve(samples : Array[Sample]) -> Edge raise {
  if samples.length() == 2 {
    return Edge::make_line(samples[0].offset, samples[1].offset)
  }
  Edge::make_spline(
    samples.map(s => s.offset),
    parameters=samples.map(s => s.parameter),
  )
}

///|
/// A closed flat spline through points (uv_offset._through).
fn through(points : Array[@geometry.Vector]) -> Edge raise {
  Edge::make_spline(points, periodic=true)
}

///|
/// The flat face inside a polygon (uv_offset._polygon).
fn flat_polygon(points : Array[@geometry.Vector]) -> Face raise {
  flat_region(Wire::make_polygon(points))
}

///|
/// The flat face inside a polygon, none when it has no area.
fn flat_polygons(points : Array[@geometry.Vector]) -> Array[Face] raise {
  let mut twice_area = 0.0
  for i, here in points {
    twice_area += here.cross(points[(i + 1) % points.length()]).z
  }
  if twice_area.abs() > 2.0 * uo_no_area {
    [flat_polygon(points)]
  } else {
    []
  }
}

///|
/// The work-plane face of the geodesic disc of radius `distance` about a
/// point of the surface (uv_offset._disc).
fn disc(
  chart : Chart,
  parameters : (Double, Double),
  distance : Double,
  tolerance : Double,
) -> Face raise {
  let d = chart.derivatives(parameters.0, parameters.1)
  let x_dir = d[0].normalized()
  let y_dir = d[0].cross(d[1]).normalized().cross(x_dir)
  let known : Map[Double, @geometry.Vector] = Map([])
  let rim = (count : Int32) => {
    let points = []
    for i in 0..<count {
      let turn = i.to_double() / count.to_double()
      let point = match known.get(turn) {
        Some(p) => p
        None => {
          let heading = x_dir.multiply(@math.cos(2.0 * @math.PI * turn)) +
            y_dir.multiply(@math.sin(2.0 * @math.PI * turn))
          let p = chart.walk(
            parameters.0,
            parameters.1,
            heading,
            distance,
            tolerance,
          )
          known.set(turn, p)
          p
        }
      }
      points.push(point)
    }
    points
  }
  let mut count = 16
  let mut points = rim(count)
  let mut finer = []
  while true {
    finer = rim(2 * count)
    let curve = through(points)
    let mut fits = true
    let mut i = 1
    while i < finer.length() {
      if curve.distance_to_point(finer[i]) > tolerance {
        fits = false
        break
      }
      i += 2
    }
    if fits {
      break
    }
    if 2 * count >= uo_most_samples {
      raise value_error(
        "the rim of a disc about a corner could not be followed to within the tolerance of \{@geometry.py_repr(tolerance)}",
      )
    }
    count *= 2
    points = finer
  }
  flat_region(Wire::new([through(finer)]))
}

// ---------------------------------------------------------------------------
// on the plane

///|
/// A face on Plane.XY grown or shrunk within the plane: every part of what
/// is left (uv_offset._offset_flat).
fn offset_flat(
  flat : Face,
  amount : Double,
  kind : @enums.Kind,
) -> Array[Face] raise {
  let up = @geometry.Vector::new(0, 0, 1)
  let regions = enclosed_faces(
    flat_offset_wire(flat.outer_wire(), amount, kind),
    up,
  )
  let holes : Array[&AnyShape] = []
  for inner in flat.inner_wires() {
    for hole in enclosed_faces(flat_offset_wire(inner, -amount, kind), up) {
      holes.push(hole)
    }
  }
  if holes.is_empty() {
    return regions
  }
  let out = []
  for region in regions {
    out.append(region.cut(holes).faces().to_array())
  }
  out
}

///|
/// The closed wires a closed wire on Plane.XY becomes when what it encloses
/// grows by `distance` (uv_offset._offset_wire).
fn flat_offset_wire(
  wire : Wire,
  distance : Double,
  kind : @enums.Kind,
) -> Array[Wire] raise {
  let edges = wire.order_edges().to_array()
  let wire = if edges.length() == 1 {
    // the kernel's offset goes wrong on a wire of a single edge
    Wire::new([edges[0].trim(0.0, 0.5), edges[0].trim(0.5, 1.0)])
  } else {
    wire
  }
  match kernel_offset(wire, distance, kind) {
    None =>
      if distance > 0.0 || flat_region(wire).area() > -distance * wire.length() {
        raise OcctError("2D offset failed with distance \{distance}")
      } else {
        []
      }
    Some(wires) => {
      if distance > 0.0 && kind != Arc {
        match kernel_offset(wire, distance, Arc) {
          Some(rounded) if rounded.length() != wires.length() =>
            raise OcctError(
              "2D offset with \{kind} closes the outline on itself and loses the gap inside; Kind.ARC keeps it",
            )
          _ => ()
        }
      }
      wires
    }
  }
}

///|
/// The kernel's planar offset of a closed wire, tried again with its arcs
/// made from three points and scaled to an ordinary size
/// (uv_offset._kernel_offset).
fn kernel_offset(
  wire : Wire,
  distance : Double,
  kind : @enums.Kind,
) -> Array[Wire]? raise {
  let attempts = [wire]
  let edges = wire.order_edges().to_array()
  if edges.iter().any(e => e.geom_type() is Circle) {
    attempts.push(
      Wire::new(
        edges.map(e => {
          if e.geom_type() is Circle {
            Edge::make_three_point_arc(
              e.position_at(0.0),
              e.position_at(0.5),
              e.position_at(1.0),
            )
          } else {
            e
          }
        }),
      ),
    )
  }
  for attempt in attempts {
    match kernel_try(attempt, distance, kind) {
      Some(wires) => return Some(wires)
      None => ()
    }
  }
  let ordinary = 10.0 / wire.bounding_box().diagonal()
  let origin = @geometry.Vector::zero()
  for attempt in attempts {
    match
      kernel_try(
        attempt.scale(ordinary, about=origin),
        distance * ordinary,
        kind,
      ) {
      Some(wires) =>
        return Some(wires.map(w => w.scale(1.0 / ordinary, about=origin)))
      None => ()
    }
  }
  None
}

///|
/// One call of the kernel's planar offset (uv_offset._kernel_try).
fn kernel_try(
  wire : Wire,
  distance : Double,
  kind : @enums.Kind,
) -> Array[Wire]? {
  let code = match kind {
    Arc => 0
    Intersection => 1
    Tangent => 2
  }
  let raw = raw_offset_wire_2d(wire.data.raw, distance, code)
  if raw_is_null(raw) {
    return None
  }
  let wires = []
  for r in raw_children(raw) {
    let w : Wire = ShapeLike::from_data(ShapeData::new(r))
    // the kernel can report success and hand back a wire in pieces
    match (Some(offset_curves_to_bsplines(w)) catch { _ => None }) {
      Some(fitted) => wires.push(fitted)
      None => return None
    }
  }
  Some(wires)
}

///|
/// The flat face a closed wire on Plane.XY encloses, facing up
/// (uv_offset._region).
fn flat_region(wire : Wire) -> Face raise {
  upward(Face::new(wire))
}

///|
/// A face on Plane.XY turned to face up (uv_offset._upward).
fn upward(flat : Face) -> Face raise {
  if flat.normal_at(surface_point=flat.center()).z > 0.0 {
    flat
  } else {
    flat.negate()
  }
}

///|
/// Flat faces joined where they meet or overlap (uv_offset._joined).
fn joined(flats : Array[Face]) -> Array[Face] raise {
  if flats.length() < 2 {
    return flats
  }
  flats[0]
  .fuse(flats[1:].to_owned().map(f => (f : &AnyShape)))
  .faces()
  .to_array()
}
