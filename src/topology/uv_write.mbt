// build123d's topology/uv_write.py: writing flat shapes into a face's
// parameter space (UVFrame), with Face.uv_frame, Face.wrap,
// Face.wrap_faces and Face.uv_face (two_d.py).
//
// A planar Edge, Wire or Face drawn on Plane.XY is mapped into the (u, v)
// domain of a target face and rebuilt there as edges carrying a pcurve on
// the face's own surface; the 3D curves are derived from them. The map is
// an affine Matrix (planes and cylinders) or a function (the exact
// unrolling of a cone, an azimuthal equidistant projection of a sphere,
// the exponential map along geodesics elsewhere, or a map of one's own).
//
// The mapped shape is laid out on the uv plane here, where seams are
// found and shapes cut along them; shim/uv_shim.cpp writes the uv-plane
// edges and faces onto the surface (iso-curves exactly, seam edges with
// their two pcurves, surfaces trimmed for faces across a seam).
//
// API differences: Python's `UVFrame(face, mapping)` takes a Matrix or a
// callable; here `mapping` is `UVMap::Affine(matrix)` or
// `UVMap::Mapping(fn)`. `Face.wrap` is `Face::wrap(&AnyShape, ...)`
// returning the `Shape` enum (Edge, Wire, Face or Shell), with typed
// `wrap_edge` and `wrap_wire` beside it; `uv_face` is a method; the
// TypeError for an unsupported shape is a ValueError.

///|
/// How close, in parameter, a mapped edge lies to a parameter line to be
/// on it (uv_write._ON_LINE).
let uv_on_line : Double = 1.0e-7

///|
/// How close two ends of written edges are to share a vertex
/// (uv_write._SAME_POINT).
let uv_same_point : Double = 1.0e-6

///|
/// How narrow a strip of a mapped face is to be too thin to cut off
/// (uv_write._TOO_THIN).
let uv_too_thin : Double = 2.0e-6

///|
/// Not a number, for a bound or line that is absent.
let uv_nan : Double = 0.0 / 0.0

///|
/// A map from flat (x, y) to the (u, v) parameters of a surface
/// (uv_write.PointMap).
pub type PointMap = (Double, Double) -> (Double, Double) raise

///|
/// A map from flat (x, y) to the (u, v) parameters of a surface: an affine
/// Matrix applied to `Vector(x, y, 0)` and read back as (u, v), or any
/// function.
pub(all) enum UVMap {
  Affine(@geometry.Matrix)
  Mapping(PointMap)
}

///|
/// A periodic direction of a surface on the uv plane: its unit vector
/// there, where the surface's own range starts along it, and the period.
priv struct Period {
  axis : @geometry.Vector
  along_u : Bool
  start : Double
  period : Double
}

///|
/// A flat coordinate system laid onto a face (build123d `UVFrame`): writes
/// planar shapes drawn on Plane.XY into the face's parameter space, so that
/// they lie on its surface exactly.
pub struct UVFrame {
  /// the face written onto
  face : Face
  /// flat (x, y) to (u, v)
  mapping : UVMap
  /// largest 3D error allowed where a curve's image is interpolated
  tolerance : Double
  priv periods : Array[Period]
}

// ---------------------------------------------------------------------------
// errors from the shim

///|
fn uv_error_of(msg : String) -> Error {
  match msg.find("ValueError: ") {
    Some(i) => value_error(msg.clamped_view(start=i + 12).to_owned())
    None => OcctError(msg)
  }
}

///|
fn uv_check(raw : RawShape) -> RawShape raise {
  if raw_is_null(raw) {
    raise uv_error_of(last_error())
  }
  raw
}

///|
fn uv_ok() -> Unit raise {
  let msg = last_error()
  if msg != "" {
    raise uv_error_of(msg)
  }
}

///|
fn uv_edge(raw : RawShape) -> Edge raise {
  typed(uv_check(raw), Edge, "a written edge")
}

///|
fn uv_face_of(raw : RawShape) -> Face raise {
  typed(uv_check(raw), Face, "a written face")
}

// ---------------------------------------------------------------------------
// small helpers

///|
fn uv_vec(x : Double, y : Double) -> @geometry.Vector {
  @geometry.Vector::new(x, y, 0.0)
}

///|
fn uv_shift(shift : @geometry.Vector) -> @geometry.Location {
  @geometry.Location::new(position=shift)
}

///|
/// Python's round(): to the nearest integer.
fn uv_round(x : Double) -> Double {
  @math.floor(x + 0.5)
}

///|
fn surface_periods(face : Face) -> Array[Period] raise {
  let out = FixedArray::make(6, 0.0)
  let count = raw_uv_periods(face.data.raw, out)
  uv_ok()
  Array::makei(count, i => {
    let along_u = out[3 * i] > 0.5
    {
      axis: if along_u {
        uv_vec(1.0, 0.0)
      } else {
        uv_vec(0.0, 1.0)
      },
      along_u,
      start: out[3 * i + 1],
      period: out[3 * i + 2],
    }
  })
}

///|
/// The points of a face's own surface (without its placement) at uv-plane
/// points.
fn surface_points(
  face : Face,
  uvs : Array[@geometry.Vector],
) -> Array[@geometry.Vector] raise {
  let flat = FixedArray::make(uvs.length() * 2, 0.0)
  for i, uv in uvs {
    flat[2 * i] = uv.x
    flat[2 * i + 1] = uv.y
  }
  let out = FixedArray::make(uvs.length() * 3, 0.0)
  raw_uv_surface_values(face.data.raw, flat, uvs.length(), out)
  uv_ok()
  Array::makei(uvs.length(), i => vec_at(out, 3 * i))
}

///|
/// The parameter range of an edge's curve.
fn curve_range(edge : Edge) -> (Double, Double) raise {
  let out = FixedArray::make(2, 0.0)
  raw_uv_edge_range(edge.data.raw, out)
  uv_ok()
  (out[0], out[1])
}

///|
/// Points of an edge's curve at its own parameters.
fn curve_points(
  edge : Edge,
  params : Array[Double],
) -> Array[@geometry.Vector] raise {
  let out = FixedArray::make(params.length() * 3, 0.0)
  raw_uv_edge_values(
    edge.data.raw,
    FixedArray::from_array(params),
    params.length(),
    out,
  )
  uv_ok()
  Array::makei(params.length(), i => vec_at(out, 3 * i))
}

///|
/// Every piece of a face either side of a plane, the face itself when the
/// plane misses it (uv_write._split_all).
fn split_faces(face : Face, cutter : @geometry.Plane) -> Array[Face] raise {
  let pieces = []
  for piece in face.split(ByPlane(cutter), keep=All) {
    pieces.append(piece.faces().to_array())
  }
  if pieces.is_empty() {
    [face]
  } else {
    pieces
  }
}

///|
fn split_edges(edge : Edge, cutter : @geometry.Plane) -> Array[Edge] raise {
  let pieces = []
  for piece in edge.split(ByPlane(cutter), keep=All) {
    pieces.append(piece.edges().to_array())
  }
  if pieces.is_empty() {
    [edge]
  } else {
    pieces
  }
}

///|
/// An edge cut by the given planes, pieces in the edge's own direction
/// (uv_write._edge_pieces).
fn edge_pieces(
  edge : Edge,
  cutters : Array[@geometry.Plane],
) -> Array[Edge] raise {
  let mut pieces = [edge]
  for cutter in cutters {
    let next = []
    for piece in pieces {
      next.append(split_edges(piece, cutter))
    }
    pieces = next
  }
  if pieces.length() > 1 {
    let keyed = pieces.map(piece => {
      (edge.param_at_point(piece.position_at(0.5)), piece)
    })
    keyed.sort_by((a, b) => a.0.compare(b.0))
    pieces = keyed.map(k => k.1)
  }
  pieces
}

///|
/// The multiples of the period between two parameter values; touching a
/// seam is not crossing it (uv_write._periods_crossed).
fn periods_crossed(
  low : Double,
  high : Double,
  period : Double,
) -> Array[Int32] {
  let out = []
  let first = @math.ceil(low / period).to_int()
  let last = @math.floor(high / period).to_int()
  for k in first..<=last {
    let at = k.to_double() * period
    if low + 1.0e-9 < at && at < high - 1.0e-9 {
      out.push(k)
    }
  }
  out
}

///|
/// Whether a uv-plane shape spanning `extent` along a periodic axis would
/// overlap itself once wrapped (uv_write._overlaps_wrapped).
fn[S : ShapeOps] overlaps_wrapped(
  shape : S,
  axis : @geometry.Vector,
  period : Double,
  extent : Double,
) -> Bool raise {
  let turns = @math.ceil(extent / period).to_int()
  for k in 1..<=turns {
    let moved = ShapeLike::moved(
      shape,
      uv_shift(axis.multiply(k.to_double() * period)),
    )
    let common = shape.common([moved])
    for edge in common.edges() {
      if edge.length() > @geometry.tolerance {
        return true
      }
    }
  }
  false
}

///|
/// Whether a uv-plane edge lies along the line where the parameter along
/// `axis` is `value` (uv_write._on_line).
fn on_line(edge : Edge, axis : @geometry.Vector, value : Double) -> Bool raise {
  for i in 0..<=4 {
    if (edge.position_at(i.to_double() / 4.0).dot(axis) - value).abs() >=
      uv_on_line {
      return false
    }
  }
  true
}

///|
/// The spans of the other parameter covered by a uv-plane face's edges
/// along the line where the parameter along `axis` is `value`.
fn spans_on_line(
  shape : Face,
  axis : @geometry.Vector,
  value : Double,
) -> Array[(Double, Double)] raise {
  let across = uv_vec(axis.y, axis.x)
  let spans = []
  for edge in shape.edges() {
    if on_line(edge, axis, value) {
      let a = edge.position_at(0.0).dot(across)
      let b = edge.position_at(1.0).dot(across)
      spans.push((a.min(b), a.max(b)))
    }
  }
  spans
}

// ---------------------------------------------------------------------------
// construction

///|
/// A frame writing onto `face` through `mapping` (build123d
/// `UVFrame(face, mapping, tolerance)`), for a map of one's own; `at` and
/// `Face::uv_frame` choose the map from the face's geometry.
pub fn UVFrame::new(
  face : Face,
  mapping : UVMap,
  tolerance~ : Double = 1.0e-4,
) -> UVFrame raise {
  if tolerance <= 0.0 {
    raise value_error("tolerance must be positive")
  }
  needs_geometry(face, "surface")
  { face, mapping, tolerance, periods: surface_periods(face), }
}

///|
/// The frame of a face whose flat origin sits at `location` and whose flat
/// x axis runs along its x direction (build123d `UVFrame.at`): exact for
/// planes and cylinders, the exact unrolling for cones, an azimuthal
/// equidistant projection for spheres, and the exponential map, along
/// geodesics, for any other surface.
pub fn UVFrame::at(
  face : Face,
  location : @geometry.Location,
  tolerance~ : Double = 1.0e-4,
) -> UVFrame raise {
  needs_geometry(face, "surface")
  let mapping = match face.geom_type() {
    Plane | Cylinder => Affine(affine_map(face, location))
    Cone => Mapping(cone_map(face, location))
    Sphere => Mapping(sphere_map(face, location))
    _ => Mapping(geodesic_map(face, location, tolerance))
  }
  UVFrame::new(face, mapping, tolerance~)
}

///|
/// A flat coordinate system laid onto this face at `location`, for writing
/// planar shapes into its parameter space (build123d `Face.uv_frame`).
pub fn Face::uv_frame(
  self : Face,
  location : @geometry.Location,
  tolerance~ : Double = 1.0e-4,
) -> UVFrame raise {
  UVFrame::at(self, location, tolerance~)
}

// ---------------------------------------------------------------------------
// points and the uv plane

///|
/// The parameters a flat point lands on, as a point of the uv plane.
pub fn UVFrame::to_uv(
  self : UVFrame,
  x : Double,
  y : Double,
) -> @geometry.Vector raise {
  match self.mapping {
    Affine(m) => m.multiply_vector(uv_vec(x, y))
    Mapping(f) => {
      let (u, v) = f(x, y)
      uv_vec(u, v)
    }
  }
}

///|
/// A planar face's image on the uv plane (Plane.XY with x as u and y as
/// v), before anything is written (build123d `UVFrame.lift`).
pub fn UVFrame::lift(self : UVFrame, planar : Face) -> Face raise {
  self.lift_face(planar)
}

///|
fn affine_coefficients(m : @geometry.Matrix) -> FixedArray[Double] raise {
  [m.get(0, 0), m.get(0, 1), m.get(0, 3), m.get(1, 0), m.get(1, 1), m.get(1, 3)]
}

///|
/// The planar edge's image laid on the uv plane (UVFrame._lift_edge): exact
/// under a Matrix, otherwise interpolated through mapped samples and
/// refined until it is within the tolerance in 3D.
fn UVFrame::lift_edge(self : UVFrame, edge : Edge) -> Edge raise {
  match self.mapping {
    Affine(m) =>
      uv_edge(raw_uv_lift_affine(edge.data.raw, affine_coefficients(m)))
    Mapping(f) => {
      let (first, last) = curve_range(edge)
      let uv_at = (params : Array[Double]) => {
        curve_points(edge, params).map(p => {
          let (u, v) = f(p.x, p.y)
          uv_vec(u, v)
        })
      }
      let mut segments = 8
      let mut error = 0.0
      let mut jumps = false
      for _ in 0..<8 {
        let params = Array::makei(segments + 1, i => {
          first + (last - first) * i.to_double() / segments.to_double()
        })
        let uvs = uv_at(params)
        jumps = false
        for i in 0..<(uvs.length() - 1) {
          for p in self.periods {
            if (uvs[i + 1] - uvs[i]).dot(p.axis).abs() > p.period / 2.0 {
              jumps = true
            }
          }
        }
        let lifted = Edge::make_spline(uvs, parameters=params, tol=1.0e-9)
        let mids = Array::makei(segments, i => (params[i] + params[i + 1]) / 2.0)
        let mapped = surface_points(self.face, uv_at(mids))
        let on_spline = surface_points(
          self.face,
          curve_points(lifted, mids).map(p => uv_vec(p.x, p.y)),
        )
        error = 0.0
        for i in 0..<mids.length() {
          error = error.max((mapped[i] - on_spline[i]).length())
        }
        if error <= self.tolerance && !jumps {
          return lifted
        }
        segments *= 2
      }
      if jumps {
        raise value_error(
          "the map jumps along an edge of the shape: it surrounds a pole of the face, or reaches the far side of the surface",
        )
      }
      raise value_error(
        "the image of an edge is still \{@geometry.py_format_g(error, 3)} from the mapped curve, over the tolerance of \{@geometry.py_repr(self.tolerance)}",
      )
    }
  }
}

///|
/// The planar wire's image on the uv plane, traversed the same way.
fn UVFrame::lift_wire(self : UVFrame, wire : Wire) -> Wire raise {
  let edges = []
  for edge in wire.order_edges() {
    let lifted = self.lift_edge(edge)
    edges.push(if edge.is_forward() { lifted } else { lifted.reversed() })
  }
  Wire::new(edges)
}

///|
/// The planar face's image on the uv plane, holes included.
fn UVFrame::lift_face(self : UVFrame, planar : Face) -> Face raise {
  Face::new(
    self.lift_wire(planar.outer_wire()),
    inner_wires=planar.inner_wires().to_array().map(w => self.lift_wire(w)),
  )
}

///|
/// Planes across the uv plane along the seam lines a mapped shape
/// crosses; raises for a shape that would overlap itself wrapped.
fn[S : ShapeOps] UVFrame::seam_cutters(
  self : UVFrame,
  lifted : S,
) -> Array[@geometry.Plane] raise {
  let box = ShapeLike::bounding_box(lifted)
  let cutters = []
  for p in self.periods {
    let low = box.min.dot(p.axis) - p.start
    let high = box.max.dot(p.axis) - p.start
    if high - low >= p.period - 1.0e-9 &&
      overlaps_wrapped(lifted, p.axis, p.period, high - low) {
      raise value_error(
        "the shape would overlap itself wrapped around the face: it spans a whole turn or more where it is not sheared",
      )
    }
    for k in periods_crossed(low, high, p.period) {
      cutters.push(
        @geometry.Plane::new(
          origin=p.axis.multiply(p.start + k.to_double() * p.period),
          z_dir=p.axis,
        ),
      )
    }
  }
  cutters
}

///|
/// The mapped face split along every seam line that crosses it.
fn UVFrame::pieces(self : UVFrame, lifted : Face) -> Array[Face] raise {
  let mut pieces = [lifted]
  for cutter in self.seam_cutters(lifted) {
    let next = []
    for piece in pieces {
      next.append(split_faces(piece, cutter))
    }
    pieces = next
  }
  pieces
}

///|
/// A mapped piece moved by whole periods into the surface's own parameter
/// range (UVFrame._in_range).
fn[S : ShapeLike] UVFrame::in_range(self : UVFrame, piece : S) -> S raise {
  let centre = piece.center()
  let mut shift = @geometry.Vector::zero()
  for p in self.periods {
    shift = shift +
      p.axis.multiply(
        @math.floor((centre.dot(p.axis) - p.start) / p.period) * p.period,
      )
  }
  if shift.length() > 0.0 {
    piece.moved(uv_shift(-shift))
  } else {
    piece
  }
}

///|
/// A mapped face moved by whole periods so that it starts inside the
/// surface's own parameter range (UVFrame._from_range_start).
fn UVFrame::from_range_start(self : UVFrame, lifted : Face) -> Face raise {
  let low = lifted.bounding_box().min
  let mut shift = @geometry.Vector::zero()
  for p in self.periods {
    let turns = @math.floor(
      (low.dot(p.axis) - p.start + uv_same_point) / p.period,
    )
    shift = shift + p.axis.multiply(turns * p.period)
  }
  if shift.length() > 0.0 {
    lifted.moved(uv_shift(-shift))
  } else {
    lifted
  }
}

///|
/// The bounds the surface is trimmed to for a mapped face, NaN where it is
/// left untouched (UVFrame._trimmed_to).
fn UVFrame::trimmed_to(
  self : UVFrame,
  lifted : Face,
) -> FixedArray[Double] raise {
  let box = lifted.bounding_box()
  let nan = uv_nan
  let trim : FixedArray[Double] = [nan, nan, nan, nan]
  for p in self.periods {
    if box.max.dot(p.axis) > p.start + p.period + 1.0e-9 {
      let at = if p.along_u { 0 } else { 2 }
      trim[at] = box.min.dot(p.axis)
      trim[at + 1] = box.max.dot(p.axis)
    }
  }
  trim
}

// ---------------------------------------------------------------------------
// all the way round

///|
/// How far on the surface a move of `distance` along `axis` takes the
/// vertices of a mapped face on the line where that parameter is `line`.
fn UVFrame::moved_on_surface(
  self : UVFrame,
  lifted : Face,
  axis : @geometry.Vector,
  line : Double,
  distance : Double,
) -> Double raise {
  let uvs = lifted
    .vertices()
    .to_array()
    .map(v => v.to_vector())
    .filter(uv => (uv.dot(axis) - line).abs() <= uv_on_line)
  let here = surface_points(self.face, uvs)
  let there = surface_points(
    self.face,
    uvs.map(uv => uv - axis.multiply(distance)),
  )
  let mut furthest = 0.0
  for i in 0..<uvs.length() {
    furthest = furthest.max((here[i] - there[i]).length())
  }
  furthest
}

///|
/// The periods a mapped face spans exactly: where it goes once round the
/// surface and its two sides, a period apart, are the same curve
/// (UVFrame._whole_turns).
fn UVFrame::whole_turns(self : UVFrame, lifted : Face) -> Array[Period] raise {
  let box = lifted.bounding_box()
  let around = []
  let vertices = lifted.vertices().to_array().map(v => v.to_vector())
  for p in self.periods {
    let along = vertices.map(v => v.dot(p.axis))
    let mut low = along[0]
    let mut high = along[0]
    for a in along {
      low = low.min(a)
      high = high.max(a)
    }
    let width = high - low
    if (width - p.period).abs() < p.period / 2.0 &&
      (box.max - box.min).dot(p.axis) <= width + uv_same_point &&
      self.moved_on_surface(lifted, p.axis, high, width - p.period) <
      uv_same_point {
      let mut shared = false
      for one in spans_on_line(lifted, p.axis, low) {
        for other in spans_on_line(lifted, p.axis, high) {
          if one.1.min(other.1) - one.0.max(other.0) > @geometry.tolerance {
            shared = true
          }
        }
      }
      if shared {
        around.push(p)
      }
    }
  }
  around
}

///|
/// A mapped face that goes once round the surface, with its sides a
/// period apart exactly: lifted again through the map scaled along the
/// turn (UVFrame._fitted).
fn UVFrame::fitted(
  self : UVFrame,
  planar : Face,
  lifted : Face,
  turn : Period,
) -> Face raise {
  let along = lifted
    .vertices()
    .to_array()
    .map(v => v.to_vector().dot(turn.axis))
  let mut low = along[0]
  let mut high = along[0]
  for a in along {
    low = low.min(a)
    high = high.max(a)
  }
  let width = high - low
  if (width - turn.period).abs() <= uv_on_line {
    return lifted
  }
  let scale = turn.period / width
  let scales = uv_vec(1.0, 1.0) + turn.axis.multiply(scale - 1.0)
  let offset = turn.axis.multiply(low * (1.0 - scale))
  let fit = @geometry.Matrix::from_rows([
    [scales.x, 0.0, 0.0, offset.x],
    [0.0, scales.y, 0.0, offset.y],
    [0.0, 0.0, 1.0, 0.0],
  ])
  let fitted = match self.mapping {
    Affine(m) => Affine(fit.multiply(m))
    Mapping(unfitted) =>
      Mapping((x, y) => {
        let (u, v) = unfitted(x, y)
        let uv = fit.multiply_vector(uv_vec(u, v))
        (uv.x, uv.y)
      })
  }
  UVFrame::new(self.face, fitted, tolerance=self.tolerance).lift_face(planar)
}

///|
/// Whether the sides of a face that goes once round, `past` a seam line,
/// are as good as on it (UVFrame._as_good_as_on_seam).
fn UVFrame::as_good_as_on_seam(
  self : UVFrame,
  lifted : Face,
  axis : @geometry.Vector,
  sides : Double,
  past : Double,
) -> Bool raise {
  past.abs() <= uv_too_thin ||
  self.moved_on_surface(lifted, axis, sides, past) <= uv_too_thin
}

///|
/// A mapped face that goes once round the surface, written as one face
/// with a seam edge where its two sides meet (UVFrame._write_around): laid
/// over the surface's own range here, its outline written in the shim.
fn UVFrame::write_around(
  self : UVFrame,
  lifted : Face,
  around : Array[Period],
) -> Face raise {
  if around.length() > 1 {
    raise value_error(
      "a shape going all the way round the face both ways cannot be written",
    )
  }
  let turn = around[0]
  let axis = turn.axis
  let mut sides = 1.0e308
  for v in lifted.vertices() {
    sides = sides.min(v.to_vector().dot(axis))
  }
  // how far the sides are past the seam line nearest them
  let past = sides -
    turn.start -
    uv_round((sides - turn.start) / turn.period) * turn.period
  let sides_on_seam = self.as_good_as_on_seam(lifted, axis, sides, past)
  let mut shift = if sides_on_seam {
    axis.multiply(sides - turn.start)
  } else {
    axis.multiply(@math.floor((sides - turn.start) / turn.period) * turn.period)
  }
  let box = lifted.bounding_box()
  for other in self.periods {
    if other.along_u == turn.along_u {
      continue
    }
    let low = box.min.dot(other.axis)
    let turns = @math.floor((low - other.start + uv_same_point) / other.period)
    shift = shift + other.axis.multiply(turns * other.period)
    if box.max.dot(other.axis) - turns * other.period >
      other.start + other.period + uv_same_point {
      raise value_error(
        "a shape going all the way round the face one way and lying across its seam the other cannot be written",
      )
    }
  }
  let mut lifted = lifted
  if shift.length() > 0.0 {
    lifted = lifted.moved(uv_shift(-shift))
    sides = sides - shift.dot(axis)
  }
  let mut parts = [lifted]
  let mut inner_line = uv_nan
  if !sides_on_seam {
    inner_line = sides
    let seam = turn.start + turn.period
    let cutter = @geometry.Plane::new(origin=axis.multiply(seam), z_dir=axis)
    parts = split_faces(lifted, cutter).map(part => {
      if part.center().dot(axis) > seam {
        part.moved(uv_shift(-axis.multiply(turn.period)))
      } else {
        part
      }
    })
  }
  uv_face_of(
    raw_uv_write_around(
      self.face.data.raw,
      raws_of(parts),
      inner_line,
      turn.along_u,
      turn.start,
      turn.period,
      self.tolerance,
    ),
  )
}

// ---------------------------------------------------------------------------
// writing

///|
/// A uv-plane edge written onto the surface and placed with the face.
fn UVFrame::write_lifted_edge(self : UVFrame, lifted : Edge) -> Edge raise {
  uv_edge(
    raw_uv_write_edge(self.face.data.raw, lifted.data.raw, self.tolerance),
  )
}

///|
/// A uv-plane face written onto the surface (trimmed to `trim` where not
/// NaN), placed and oriented as the face.
fn UVFrame::write_lifted_face(
  self : UVFrame,
  lifted : Face,
  trim? : FixedArray[Double],
) -> Face raise {
  let nan = uv_nan
  let trim = match trim {
    Some(t) => t
    None => [nan, nan, nan, nan]
  }
  uv_face_of(
    raw_uv_write_face(self.face.data.raw, lifted.data.raw, trim, self.tolerance),
  )
}

///|
/// The planar edge written onto the face whole, moved by whole periods so
/// that its middle lies in the surface's own range (build123d
/// `UVFrame.write_edge`).
pub fn UVFrame::write_edge(self : UVFrame, edge : Edge) -> Edge raise {
  self.write_lifted_edge(self.in_range(self.lift_edge(edge)))
}

///|
/// The planar wire written onto the face, its edges cut where they cross
/// the surface's seam (build123d `UVFrame.write_wire`).
pub fn UVFrame::write_wire(self : UVFrame, wire : Wire) -> Wire raise {
  let lifted = self.lift_wire(wire)
  let cutters = self.seam_cutters(lifted)
  let edges = []
  for edge in lifted.order_edges() {
    let backwards = !edge.is_forward()
    let pieces = edge_pieces(edge, cutters)
    if backwards {
      pieces.rev_in_place()
    }
    for piece in pieces {
      let written = self.write_lifted_edge(self.in_range(piece))
      edges.push(if backwards { written.reversed() } else { written })
    }
  }
  Wire::new(edges)
}

///|
/// The planar face written onto the face, holes included, with the
/// target's normal (build123d `UVFrame.write_face`): one face, across the
/// seam or all the way round, unless the shape spans more than a whole
/// turn, when it is cut into one face per period.
pub fn UVFrame::write_face(
  self : UVFrame,
  planar : Face,
) -> ShapeList[Face] raise {
  let lifted = self.lift_face(planar)
  let around = self.whole_turns(lifted)
  if !around.is_empty() {
    let lifted = self.fitted(planar, lifted, around[0])
    return ShapeList::new([self.write_around(lifted, around)])
  }
  let cutters = self.seam_cutters(lifted) // refuses a shape that overlaps
  let box = lifted.bounding_box()
  if self.periods
    .iter()
    .any(p => (box.max - box.min).dot(p.axis) >= p.period - 1.0e-9) {
    let mut pieces = [lifted]
    for cutter in cutters {
      let next = []
      for piece in pieces {
        next.append(split_faces(piece, cutter))
      }
      pieces = next
    }
    let written = []
    for piece in pieces {
      written.push(self.write_lifted_face(self.in_range(piece)))
    }
    return ShapeList::new(written)
  }
  let lifted = self.from_range_start(lifted)
  ShapeList::new([self.write_lifted_face(lifted, trim=self.trimmed_to(lifted))])
}

///|
/// The frame's face with a planar face's outline cut out of it, then the
/// planar face's holes as island faces (build123d `UVFrame.punch`).
pub fn UVFrame::punch(self : UVFrame, planar : Face) -> ShapeList[Face] raise {
  let lifted = self.lift_face(planar)
  if self.pieces(lifted).length() > 1 {
    raise value_error("an outline crossing the face's seam cannot be punched")
  }
  let lifted = self.in_range(lifted)
  let raw = uv_check(
    raw_uv_punch(self.face.data.raw, lifted.data.raw, self.tolerance),
  )
  ShapeList::new(
    raw_children(raw).map(r => (ShapeLike::from_data(ShapeData::new(r)) : Face)),
  )
}

// ---------------------------------------------------------------------------
// maps for each kind of surface

///|
/// Origin, flat x direction and flat y direction in 3D, on the face.
fn frame_directions(
  face : Face,
  location : @geometry.Location,
) -> (@geometry.Vector, @geometry.Vector, @geometry.Vector) raise {
  let origin = location.position()
  let normal = face.normal_at(surface_point=origin)
  let x_dir = location.x_axis().direction
  let x_dir = (x_dir - normal.multiply(x_dir.dot(normal))).normalized()
  (origin, x_dir, normal.cross(x_dir))
}

///|
fn first_derivatives(
  face : Face,
  u : Double,
  v : Double,
) -> (@geometry.Vector, @geometry.Vector) raise {
  (
    face.derivative_at(u, v, 1, 0, normalize=false),
    face.derivative_at(u, v, 0, 1, normalize=false),
  )
}

///|
/// The flat-to-uv map of a plane or cylinder as a Matrix (uv_write._affine_map).
fn affine_map(
  face : Face,
  location : @geometry.Location,
) -> @geometry.Matrix raise {
  let (origin, x_dir, y_dir) = frame_directions(face, location)
  let (u0, v0) = face.param_at_point(origin, normalize=false)
  let (d_u, d_v) = first_derivatives(face, u0, v0)
  let d_u = d_u.multiply(1.0 / d_u.dot(d_u))
  let d_v = d_v.multiply(1.0 / d_v.dot(d_v))
  @geometry.Matrix::from_rows([
    [x_dir.dot(d_u), y_dir.dot(d_u), 0.0, u0],
    [x_dir.dot(d_v), y_dir.dot(d_v), 0.0, v0],
    [0.0, 0.0, 1.0, 0.0],
  ])
}

///|
/// A cone unrolled into a sector about its apex, with a frame's flat axes
/// laid in the sector's plane (uv_write._ConeSector).
priv struct ConeSector {
  scale : Double
  sign : Double
  v_apex : Double
  phi0 : Double
  base : @geometry.Vector
  sector_x : @geometry.Vector
  sector_y : @geometry.Vector
}

///|
/// A cone's semi angle (radians), reference radius and apex.
fn cone_info(face : Face) -> (Double, Double, @geometry.Vector) raise {
  let out = FixedArray::make(13, 0.0)
  let kind = raw_uv_surface_info(face.data.raw, out)
  uv_ok()
  if kind != 1 {
    raise value_error("the face is not on a cone")
  }
  (out[0], out[1], vec_at(out, 2))
}

///|
fn cone_sector(face : Face, location : @geometry.Location) -> ConeSector raise {
  let (semi_angle, ref_radius, _) = cone_info(face)
  let s = @math.sin(semi_angle)
  let sign = if s > 0.0 { 1.0 } else { -1.0 }
  let v_apex = -ref_radius / s
  let scale = s.abs()
  let (origin, x_dir, y_dir) = frame_directions(face, location)
  let (u0, v0) = face.param_at_point(origin, normalize=false)
  let rho0 = (v0 - v_apex) * sign
  let phi0 = u0 * scale
  let (d_u, d_v) = first_derivatives(face, u0, v0)
  let e_u = d_u.normalized()
  let e_v = d_v.normalized()
  let around = uv_vec(-@math.sin(phi0), @math.cos(phi0))
  let radial = uv_vec(@math.cos(phi0), @math.sin(phi0)).multiply(sign)
  {
    scale,
    sign,
    v_apex,
    phi0,
    base: uv_vec(@math.cos(phi0), @math.sin(phi0)).multiply(rho0),
    sector_x: around.multiply(x_dir.dot(e_u)) + radial.multiply(x_dir.dot(e_v)),
    sector_y: around.multiply(y_dir.dot(e_u)) + radial.multiply(y_dir.dot(e_v)),
  }
}

///|
/// The exact unrolling of a cone: a sector about the apex (uv_write._cone_map).
fn cone_map(face : Face, location : @geometry.Location) -> PointMap raise {
  let sector = cone_sector(face, location)
  (x, y) => {
    let q = sector.base +
      sector.sector_x.multiply(x) +
      sector.sector_y.multiply(y)
    let phi = @math.atan2(q.y, q.x)
    let phi = phi +
      2.0 * @math.PI * uv_round((sector.phi0 - phi) / (2.0 * @math.PI))
    (phi / sector.scale, sector.v_apex + sector.sign * q.length())
  }
}

///|
/// `cone_map` run backwards: (u, v) to the flat (x, y) of the frame at a
/// location (uv_write._cone_inverse_map).
fn cone_inverse_map(
  face : Face,
  location : @geometry.Location,
) -> PointMap raise {
  let sector = cone_sector(face, location)
  (u, v) => {
    let rho = (v - sector.v_apex) * sector.sign
    let phi = u * sector.scale
    let q = uv_vec(@math.cos(phi), @math.sin(phi)).multiply(rho) - sector.base
    (q.dot(sector.sector_x), q.dot(sector.sector_y))
  }
}

///|
/// Azimuthal equidistant projection about the location (uv_write._sphere_map).
fn sphere_map(face : Face, location : @geometry.Location) -> PointMap raise {
  let out = FixedArray::make(13, 0.0)
  let kind = raw_uv_surface_info(face.data.raw, out)
  uv_ok()
  if kind != 2 {
    raise value_error("the face is not on a sphere")
  }
  let radius = out[0]
  let centre = vec_at(out, 1)
  let sphere_x = vec_at(out, 4)
  let sphere_y = vec_at(out, 7)
  let sphere_z = vec_at(out, 10)
  let (origin, x_dir, y_dir) = frame_directions(face, location)
  let n0 = (origin - centre).multiply(1.0 / radius)
  let (u0, _) = face.param_at_point(origin, normalize=false)
  (x, y) => {
    let d = @math.hypot(x, y)
    let point = if d < 1.0e-15 {
      n0
    } else {
      let heading = (x_dir.multiply(x) + y_dir.multiply(y)).multiply(1.0 / d)
      n0.multiply(@math.cos(d / radius)) +
      heading.multiply(@math.sin(d / radius))
    }
    let u = @math.atan2(point.dot(sphere_y), point.dot(sphere_x))
    let u = u + 2.0 * @math.PI * uv_round((u0 - u) / (2.0 * @math.PI))
    let z = point.dot(sphere_z).max(-1.0).min(1.0)
    (u, @math.asin(z))
  }
}

///|
/// (a, b) such that a S_u + b S_v is the part of `vector` in the tangent
/// plane (uv_write._components).
fn tangent_components(
  s_u : @geometry.Vector,
  s_v : @geometry.Vector,
  vector : @geometry.Vector,
) -> (Double, Double) raise {
  let e = s_u.dot(s_u)
  let f = s_u.dot(s_v)
  let g = s_v.dot(s_v)
  let det = e * g - f * f
  let biggest = e.max(g)
  if det <= 1.0e-16 * biggest * biggest {
    raise value_error("the frame's origin or a geodesic from it is at a pole")
  }
  let p = vector.dot(s_u)
  let q = vector.dot(s_v)
  ((g * p - f * q) / det, (e * q - f * p) / det)
}

///|
/// The parameters a geodesic reaches after `length` along the face's
/// surface, leaving `start` with the parameter velocity of a unit tangent
/// (uv_write._geodesic_end); `tolerance` is in parameters.
fn geodesic_end(
  face : Face,
  start : (Double, Double),
  velocity : (Double, Double),
  length : Double,
  tolerance : Double,
) -> (Double, Double) raise {
  let out = FixedArray::make(2, 0.0)
  raw_uv_geodesic(
    face.data.raw,
    [start.0, start.1, velocity.0, velocity.1],
    length,
    tolerance,
    out,
  )
  uv_ok()
  (out[0], out[1])
}

///|
/// The exponential map of a surface about the frame's origin
/// (uv_write._geodesic_map), cached by flat point.
fn geodesic_map(
  face : Face,
  location : @geometry.Location,
  tolerance : Double,
) -> PointMap raise {
  let (origin, x_dir, y_dir) = frame_directions(face, location)
  let (u0, v0) = face.param_at_point(origin, normalize=false)
  let (s_u0, s_v0) = first_derivatives(face, u0, v0)
  let parameter_tolerance = tolerance / 10.0 / s_u0.length().max(s_v0.length())
  let cache : Map[(Double, Double), (Double, Double)] = Map([])
  (x, y) => {
    match cache.get((x, y)) {
      Some(uv) => uv
      None => {
        let length = @math.hypot(x, y)
        let uv = if length < 1.0e-15 {
          (u0, v0)
        } else {
          let heading = (x_dir.multiply(x) + y_dir.multiply(y)).multiply(
            1.0 / length,
          )
          geodesic_end(
            face,
            (u0, v0),
            tangent_components(s_u0, s_v0, heading),
            length,
            parameter_tolerance,
          )
        }
        cache.set((x, y), uv)
        uv
      }
    }
  }
}

// ---------------------------------------------------------------------------
// Face methods

///|
/// Wrap a planar Edge, Wire or Face drawn on Plane.XY onto this face, its
/// flat origin at `surface_loc` and flat x along its x direction
/// (build123d `Face.wrap`): an Edge, a Wire, a Face, or a Shell of one face
/// per period for a face spanning more than a whole turn.
pub fn Face::wrap(
  self : Face,
  planar_shape : &AnyShape,
  surface_loc : @geometry.Location,
  tolerance~ : Double = 1.0e-4,
) -> Shape raise {
  if self.is_empty() {
    raise value_error("Can't wrap around an empty face")
  }
  let shape = Shape::of_any(planar_shape)
  match shape {
    Edge(_) | Wire(_) | Face(_) => ()
    other =>
      raise value_error(
        "planar_shape must be of type Edge, Wire, Face not \{other.class_type()}",
      )
  }
  let frame = self.uv_frame(surface_loc, tolerance~)
  match shape {
    Edge(e) => Edge(frame.write_edge(e))
    Wire(w) => Wire(frame.write_wire(w))
    Face(f) => {
      let pieces = frame.write_face(f).to_array()
      if pieces.length() == 1 {
        Face(pieces[0])
      } else {
        Shell(Shell::new(pieces))
      }
    }
    _ => abort("unreachable")
  }
}

///|
/// `wrap` of an Edge.
pub fn Face::wrap_edge(
  self : Face,
  planar_edge : Edge,
  surface_loc : @geometry.Location,
  tolerance~ : Double = 1.0e-4,
) -> Edge raise {
  if self.is_empty() {
    raise value_error("Can't wrap around an empty face")
  }
  self.uv_frame(surface_loc, tolerance~).write_edge(planar_edge)
}

///|
/// `wrap` of a Wire.
pub fn Face::wrap_wire(
  self : Face,
  planar_wire : Wire,
  surface_loc : @geometry.Location,
  tolerance~ : Double = 1.0e-4,
) -> Wire raise {
  if self.is_empty() {
    raise value_error("Can't wrap around an empty face")
  }
  self.uv_frame(surface_loc, tolerance~).write_wire(planar_wire)
}

///|
/// Wrap a row of planar faces onto this face along `path`, a curve on it,
/// by their x positions: the leftmost point of the set lands `start` of the
/// way along the path and each face is wrapped about its own point with
/// flat x along the path's tangent (build123d `Face.wrap_faces`).
pub fn[P : Mixin1D] Face::wrap_faces(
  self : Face,
  faces : Array[Face],
  path : P,
  start~ : Double = 0.0,
  tolerance~ : Double = 1.0e-4,
) -> ShapeList[Face] raise {
  if faces.is_empty() {
    return ShapeList::new([])
  }
  let path_length = path.length()
  let mut leftmost = 1.0e308
  for face in faces {
    leftmost = leftmost.min(face.bounding_box().min.x)
  }
  let closed = path.is_closed()
  let wrapped = []
  for face in faces {
    let bbox = face.bounding_box()
    let centre_x = (bbox.min.x + bbox.max.x) / 2.0
    let mut along = start + (centre_x - leftmost) / path_length
    if closed {
      along = along - @math.floor(along) // past the end is round from the start
    }
    let path_position = path.position_at(along)
    let surface_location = @geometry.Location::from_plane(
      @geometry.Plane::new(
        origin=path_position,
        x_dir=path.tangent_at(position=along),
        z_dir=self.normal_at(surface_point=path_position),
      ),
    )
    let frame = self.uv_frame(surface_location, tolerance~)
    wrapped.append(
      frame.write_face(face.moved(uv_shift(uv_vec(-centre_x, 0.0)))).to_array(),
    )
  }
  ShapeList::new(wrapped)
}

///|
/// A planar face on Plane.XY of this face's parameter-space boundary, X
/// the surface's u and Y its v (build123d `Face.uv_face`).
pub fn Face::uv_face(self : Face) -> Face raise {
  needs_geometry(self, "surface")
  uv_face_of(raw_uv_face(self.data.raw))
}
