// build123d/topology/one_d.py beyond the constructors in make.mbt: the rest
// of Mixin1D (derivatives, tangents, frames, parameters, offsets, common
// planes, curvature combs), the Edge operations (trimming, intersections,
// analytic recognition, subsets and merging) and the Wire operations
// (2D fillets and chamfers, ordering, combining, convex hulls, projection).
//
// Where build123d takes `float | VectorLike` for a position, the point
// forms are separate methods (`tangent_at_point`, `derivative_at_point`);
// `trim` takes parameters only (`param_at_point` converts a point).

///|
let tolerance : Double = @geometry.tolerance

///|
fn[T : Compare] fmin(a : T, b : T) -> T {
  if b < a {
    b
  } else {
    a
  }
}

///|
fn[T : Compare] fmax(a : T, b : T) -> T {
  if b > a {
    b
  } else {
    a
  }
}

///|
fn vec3(out : FixedArray[Double], at~ : Int32 = 0) -> @geometry.Vector {
  @geometry.Vector::new(out[at], out[at + 1], out[at + 2])
}

///|
fn pnt(p : @geometry.Vector) -> FixedArray[Double] {
  xyz([p])
}

///|
/// Python's floored `%`.
fn py_mod(a : Double, b : Double) -> Double {
  let r = a - b * (a / b).floor()
  r
}

///|
/// The edge or wire as the `Shape` enum, sharing its data.
fn[S : Mixin1D] as_1d(self : S) -> Shape {
  Shape::of_data(AnyShape::class_type(self), data_of(self))
}

///|
fn[S : AnyShape] edge_of(self : S) -> Edge {
  { data: self.shape_data(), }
}

///|
fn edge_raw(raw : RawShape, what : String) -> Edge raise {
  typed(raw, Edge, what)
}

///|
fn wire_raw(raw : RawShape, what : String) -> Wire raise {
  typed(raw, Wire, what)
}

///|
/// A raw result that is null with no error: "nothing", not a failure.
fn optional_raw(raw : RawShape) -> RawShape? raise OcctError {
  if raw_is_null(raw) {
    check_ok()
    None
  } else {
    Some(raw)
  }
}

///|
fn take_doubles(length : Int32) -> Array[Double] raise OcctError {
  let b = take_buffer(length)
  Array::makei(b.length(), i => b[i])
}

// ---------------------------------------------------------------------------
// Positions to curve parameters

///|
/// Wire._occt_param_at: the edge holding a position along the wire, the
/// curve parameter there and whether the edge is forward.
fn Wire::occt_param_at(
  self : Wire,
  position : Double,
  position_mode : @enums.PositionMode,
) -> (Edge, Double, Bool) raise {
  let length = self.length()
  let forward = self.is_forward()
  let distance = match position_mode {
    Parameter => (if forward { position } else { 1.0 - position }) * length
    Length => if forward { position } else { length - position }
  }
  let edges = self.edges().to_array()
  let lengths = edges.map(e => e.length())
  let cumulative = []
  let mut total = 0.0
  for l in lengths {
    total += l
    cumulative.push(total)
  }
  let (index, local_dist) = if distance <= 0.0 {
    (0, 0.0)
  } else if distance >= total {
    (edges.length() - 1, lengths[edges.length() - 1])
  } else {
    let mut i = 0
    while i < cumulative.length() && cumulative[i] <= distance {
      i += 1
    }
    (i, distance - (if i > 0 { cumulative[i - 1] } else { 0.0 }))
  }
  let target = edges[index]
  let fraction = if lengths[index] == 0.0 {
    0.0
  } else {
    local_dist / lengths[index]
  }
  (target, target.param_at(fraction), target.is_forward())
}

///|
fn occt_param_at_1d(
  self : Shape,
  position : Double,
  position_mode : @enums.PositionMode,
) -> (Edge, Double, Bool) raise {
  match self {
    Wire(w) => w.occt_param_at(position, position_mode)
    Edge(e) => (e, e.occt_param_at(position, position_mode), e.is_forward())
    _ => raise value_error("Only Edges or Wires are valid")
  }
}

///|
/// The curve parameter at a position along the edge, 0 its start and 1
/// its end as the edge runs (build123d `Edge.param_at`).
pub impl Mixin1D for Edge with fn param_at(self, position) {
  needs_geometry(self, "parameter")
  self.occt_param_at(position, Parameter)
}

///|
/// The parameter of the wire's BRepAdaptor_CompCurve at a position along
/// it (build123d `Wire.param_at`).
pub impl Mixin1D for Wire with fn param_at(self, position) {
  needs_geometry(self, "parameter")
  let target = self.position_at(position)
  let out = FixedArray::make(2, 0.0)
  if !raw_wire_param_at(self.data.raw, pnt(target), out) {
    raise OcctError("Failed to find point on curve")
  }
  if out[1] > tolerance {
    raise OcctError("Failed to find point on curve")
  }
  out[0]
}

///|
/// scipy's bounded scalar minimisation (Brent's method), as build123d's
/// fallback search in Edge.param_at_point.
fn minimize_bounded(
  func : (Double) -> Double raise,
  low : Double,
  high : Double,
  xatol : Double,
) -> (Double, Double) raise {
  let sqrt_eps = 2.220446049250313e-16.sqrt()
  let golden_mean = 0.5 * (3.0 - 5.0.sqrt())
  let mut a = low
  let mut b = high
  let mut fulc = a + golden_mean * (b - a)
  let mut nfc = fulc
  let mut xf = fulc
  let mut rat = 0.0
  let mut e = 0.0
  let mut x = xf
  let mut fx = func(x)
  let mut num = 1
  let mut ffulc = fx
  let mut fnfc = fx
  let mut xm = 0.5 * (a + b)
  let mut tol1 = sqrt_eps * xf.abs() + xatol / 3.0
  let mut tol2 = 2.0 * tol1
  let sign = (v : Double) => {
    if v > 0.0 {
      1.0
    } else if v < 0.0 {
      -1.0
    } else {
      0.0
    }
  }
  while (xf - xm).abs() > tol2 - 0.5 * (b - a) {
    let mut golden = true
    if e.abs() > tol1 {
      golden = false
      let mut r = (xf - nfc) * (fx - ffulc)
      let mut q = (xf - fulc) * (fx - fnfc)
      let mut p = (xf - fulc) * q - (xf - nfc) * r
      q = 2.0 * (q - r)
      if q > 0.0 {
        p = -p
      }
      q = q.abs()
      r = e
      e = rat
      if p.abs() < (0.5 * q * r).abs() && p > q * (a - xf) && p < q * (b - xf) {
        rat = p / q
        x = xf + rat
        if x - a < tol2 || b - x < tol2 {
          let si = sign(xm - xf) + (if xm - xf == 0.0 { 1.0 } else { 0.0 })
          rat = tol1 * si
        }
      } else {
        golden = true
      }
    }
    if golden {
      e = if xf >= xm { a - xf } else { b - xf }
      rat = golden_mean * e
    }
    let si = sign(rat) + (if rat == 0.0 { 1.0 } else { 0.0 })
    x = xf + si * (if rat.abs() > tol1 { rat.abs() } else { tol1 })
    let fu = func(x)
    num += 1
    if fu <= fx {
      if x >= xf {
        a = xf
      } else {
        b = xf
      }
      fulc = nfc
      ffulc = fnfc
      nfc = xf
      fnfc = fx
      xf = x
      fx = fu
    } else {
      if x < xf {
        a = x
      } else {
        b = x
      }
      if fu <= fnfc || nfc == xf {
        fulc = nfc
        ffulc = fnfc
        nfc = x
        fnfc = fu
      } else if fu <= ffulc || fulc == xf || fulc == nfc {
        fulc = x
        ffulc = fu
      }
    }
    xm = 0.5 * (a + b)
    tol1 = sqrt_eps * xf.abs() + xatol / 3.0
    tol2 = 2.0 * tol1
    if num >= 500 {
      break
    }
  }
  (xf, fx)
}

///|
/// The parameter of the point on the edge nearest `point`: the fraction of
/// its length `position_at` uses, or with `normalize=false` the curve's own
/// parameter (build123d `Edge.param_at_point`).
pub impl Mixin1D for Edge with fn param_at_point(self, point, normalize~ = true) {
  if self.is_empty() {
    raise value_error("Can't find param on empty edge")
  }
  let raw = self.data.raw
  let range = FixedArray::make(2, 0.0)
  raw_edge_range(raw, range)
  let param_min = range[0]
  let total = raw_edge_curve_length(raw)
  // Method 1: the point is a vertex of the edge
  let vertices = self.vertices().to_array()
  if vertices.length() > 0 {
    let mut nearest = vertices[0]
    for v in vertices {
      if (v.to_vector() - point).length() <
        (nearest.to_vector() - point).length() {
        nearest = v
      }
    }
    if (nearest.to_vector() - point).length() <= tolerance {
      let param = raw_vertex_param(nearest.data.raw, raw)
      let u = raw_edge_length_between(raw, param_min, param) / total
      let normalized = if self.is_forward() { u } else { 1.0 - u }
      return if normalize { normalized } else { param }
    }
  }
  let separation = self.distance_to_point(point)
  if separation.abs() > tolerance {
    raise value_error(
      "point (\{point}) is \{@geometry.py_repr(separation)} from edge",
    )
  }
  // Method 2: project the point onto the curve
  let out = FixedArray::make(1, 0.0)
  if !raw_edge_project_param(raw, pnt(point), out) {
    raise OcctError(last_error())
  }
  let param = out[0]
  let u = raw_edge_length_between(raw, param_min, param) / total
  let u = if self.is_forward() { u } else { 1.0 - u }
  if (self.position_at(u) - point).length() < tolerance {
    return if normalize { u } else { param }
  }
  // Method 3: search the edge for the point
  for division in 0..<10 {
    let intervals = 1 << division
    let step = 1.0 / intervals.to_double()
    for i in 0..<intervals {
      let (x, fun) = minimize_bounded(
        u => (self.position_at(u) - point).length(),
        i.to_double() * step,
        (i + 1).to_double() * step,
        tolerance / 2.0,
      )
      let resolution = (self.position_at(x + tolerance) -
      self.position_at(x - tolerance)).length()
      if fun < resolution {
        let normalized = @geometry.py_round(x, @geometry.tol_digits)
        return if normalize {
          normalized
        } else {
          self.occt_param_at(normalized, Parameter)
        }
      }
    }
  }
  raise OcctError("Unable to find parameter, Edge is too complex")
}

///|
/// The parameter of the point on the wire nearest `point`: the fraction of
/// its length, or with `normalize=false` the parameter of its
/// BRepAdaptor_CompCurve (build123d `Wire.param_at_point`).
pub impl Mixin1D for Wire with fn param_at_point(self, point, normalize~ = true) {
  if self.is_empty() {
    raise value_error("Can't find point on empty wire")
  }
  let separation = self.distance_to_point(point)
  if separation.abs() > tolerance {
    raise value_error(
      "point (\{point}) is \{@geometry.py_repr(separation)} from wire",
    )
  }
  let out = FixedArray::make(1, 0.0)
  if !raw_wire_distance_along(self.data.raw, pnt(point), out) {
    raise value_error(last_error())
  }
  let u = out[0] / self.length()
  let normalized = if self.is_forward() { u } else { 1.0 - u }
  if normalize {
    normalized
  } else {
    self.param_at(normalized)
  }
}

// ---------------------------------------------------------------------------
// Derivatives, tangents, normals

///|
fn derivative_of(
  self : Shape,
  edge : Edge,
  param : Double,
  edge_forward : Bool,
  order : Int32,
) -> @geometry.Vector raise {
  let out = FixedArray::make(3, 0.0)
  raw_curve_dn(edge.data.raw, param, order, out)
  check_ok()
  let derivative = vec3(out)
  if derivative.length() == 0.0 {
    return @geometry.Vector::zero()
  }
  if order % 2 == 1 {
    let flip = match self {
      Wire(w) => edge_forward != w.is_forward()
      Edge(e) => !e.is_forward()
      _ => false
    }
    if flip {
      return -derivative
    }
  }
  derivative
}

///|
/// The `order`-th derivative of the curve at a position along it (build123d
/// `derivative_at`; default order 2).
impl Mixin1D with fn derivative_at(
  self,
  position,
  order~ = 2,
  position_mode~ = Parameter,
) {
  needs_geometry(self, "derivative")
  let shape = as_1d(self)
  let (edge, param, forward) = occt_param_at_1d(shape, position, position_mode)
  derivative_of(shape, edge, param, forward, order)
}

///|
/// The `order`-th derivative of the curve at a point on it (build123d
/// `derivative_at` given a point).
impl Mixin1D with fn derivative_at_point(self, point, order~ = 2) {
  needs_geometry(self, "derivative")
  let shape = as_1d(self)
  let closest = match shape {
    Wire(w) => {
      let edges = w.edges().to_array()
      let mut best = edges[0]
      let mut best_distance = best.distance_to_point(point)
      for e in edges {
        let d = e.distance_to_point(point)
        if d < best_distance {
          best = e
          best_distance = d
        }
      }
      best
    }
    _ => edge_of(self)
  }
  let u = closest.param_at_point(point)
  let param = closest.occt_param_at(u, Parameter)
  derivative_of(shape, closest, param, closest.is_forward(), order)
}

///|
/// The unit tangent at a position along the curve (build123d `tangent_at`;
/// default the middle).
impl Mixin1D with fn tangent_at(
  self,
  position~ = 0.5,
  position_mode~ = Parameter,
) {
  self.derivative_at(position, order=1, position_mode~).normalized()
}

///|
/// The unit tangent at a point on the curve.
impl Mixin1D with fn tangent_at_point(self, point) {
  self.derivative_at_point(point, order=1).normalized()
}

///|
/// The angle of the tangent from the plane's x direction about its normal,
/// in degrees from 0 to 360 (build123d `tangent_angle_at`).
impl Mixin1D with fn tangent_angle_at(
  self,
  location_param~ = 0.5,
  position_mode~ = Parameter,
  plane~ = @geometry.Plane::xy(),
) {
  let tangent = self.tangent_at(position=location_param, position_mode~)
  py_mod(
    plane.x_dir.get_signed_angle(tangent, normal=plane.z_dir) + 360.0,
    360.0,
  )
}

///|
/// The normal of a planar curve: a circle's or ellipse's axis, else the
/// normal of the plane it lies in (build123d `normal`).
impl Mixin1D with fn normal(self) {
  if ShapeLike::is_empty(self) {
    raise value_error("Can't find normal of empty edge/wire")
  }
  let out = FixedArray::make(3, 0.0)
  if !raw_curve_normal(raw_of(self), out) {
    let msg = last_error()
    raise value_error(
      if msg.has_suffix("Normal not defined") {
        "Normal not defined"
      } else {
        msg
      },
    )
  }
  vec3(out)
}

///|
/// The radius of a circular edge; of the first edge of a wire (build123d
/// `radius`).
impl Mixin1D with fn radius(self) {
  let edge = match as_1d(self) {
    Wire(w) => w.edges().first()
    _ => edge_of(self)
  }
  if edge.is_empty() {
    raise value_error("Can't find adaptor for empty edge")
  }
  let out = FixedArray::make(1, 0.0)
  if !raw_edge_radius(edge.data.raw, out) {
    raise value_error("Shape could not be reduced to a circle")
  }
  out[0]
}

// ---------------------------------------------------------------------------
// Frames along the curve

///|
/// Mixin1D._frame_location: the frame of a trihedron law on `curve` (an
/// edge or wire) at a curve parameter.
fn frame_location(
  curve : RawShape,
  param : Double,
  corrected : Bool,
  x_dir : @geometry.Vector?,
  forward : Bool,
) -> @geometry.Location raise {
  let out = FixedArray::make(13, 0.0)
  let given = x_dir.unwrap_or(@geometry.Vector::zero())
  let code = raw_frame_location(
    curve,
    param,
    corrected,
    x_dir is Some(_),
    pnt(given),
    out,
  )
  if code == 0 {
    raise OcctError(last_error())
  }
  if code == 2 {
    let t = vec3(out)
    raise value_error(
      "Unable to create location with given x_dir \{given}. x_dir must be perpendicular to shape's tangent (\{@geometry.py_repr(t.x)}, \{@geometry.py_repr(t.y)}, \{@geometry.py_repr(t.z)}).",
    )
  }
  let loc = @geometry.Location::from_trsf_parts(out[:])
  if forward {
    loc
  } else {
    -loc
  }
}

///|
/// The location at a position along the curve: at the point, z along the
/// tangent and x along the normal of the frame (build123d `location_at`;
/// default frame Frenet).
impl Mixin1D with fn location_at(
  self,
  distance,
  position_mode~ = Parameter,
  frame_method~ = Frenet,
  x_dir?,
) {
  needs_geometry(self, "location")
  let shape = as_1d(self)
  let mut frame_method : @enums.FrameMethod = frame_method
  if frame_method == Continuous {
    if shape is Wire(w) && x_dir is None {
      return w.continuous_location(distance, position_mode)
    }
    frame_method = Corrected
  }
  let corrected = frame_method == Corrected
  let length = self.length()
  let forward = self.is_forward()
  match shape {
    Wire(w) =>
      if corrected {
        let param = match position_mode {
          Parameter => w.param_at(distance)
          Length => w.param_at(distance / length)
        }
        frame_location(w.data.raw, param, true, x_dir, forward)
      } else {
        let along = match position_mode {
          Parameter => distance * length
          Length => distance
        }
        let (edge, param, _) = w.occt_param_at(along, Length)
        frame_location(edge.data.raw, param, false, x_dir, forward)
      }
    _ => {
      let edge = edge_of(self)
      let param = match position_mode {
        Parameter => edge.param_at(distance)
        Length => edge.param_at(distance / length)
      }
      frame_location(edge.data.raw, param, corrected, x_dir, forward)
    }
  }
}

///|
/// Wire._continuous_frames: each edge in order with the corrected frame
/// carried to its start.
fn Wire::continuous_frames(
  self : Wire,
) -> Array[(Edge, @geometry.Location)] raise {
  let out = []
  let mut frame : @geometry.Location? = None
  for edge in self.order_edges() {
    let start = edge.location_at(0.0, frame_method=Corrected)
    let carried = frame.unwrap_or(start)
    out.push((edge, carried))
    let end = edge.location_at(1.0, frame_method=Corrected)
    frame = Some(end * start.inverse() * carried)
  }
  out
}

///|
/// Wire._continuous_location: the corrected frame carried along the wire.
fn Wire::continuous_location(
  self : Wire,
  distance : Double,
  position_mode : @enums.PositionMode,
) -> @geometry.Location raise {
  let length = self.length()
  let mut remaining = match position_mode {
    Parameter => distance * length
    Length => distance
  }
  remaining = fmin(fmax(remaining, 0.0), length)
  let frames = self.continuous_frames()
  let mut index = 0
  while index + 1 < frames.length() {
    let edge_length = frames[index].0.length()
    if remaining <= edge_length {
      break
    }
    remaining -= edge_length
    index += 1
  }
  let (edge, frame) = frames[index]
  let start = edge.location_at(0.0, frame_method=Corrected)
  let here = edge.location_at(
    fmin(remaining, edge.length()),
    position_mode=Length,
    frame_method=Corrected,
  )
  here * start.inverse() * frame
}

///|
/// The parameters along the curve keeping a polygon through them within
/// `deflection` of it (Mixin1D._deflection_parameters).
fn deflection_parameters(
  curve : RawShape,
  deflection : Double,
) -> Array[Double] raise {
  let n = raw_deflection_params(curve, deflection)
  if n < 0 {
    raise OcctError("Deflection calculation failed")
  }
  take_doubles(n)
}

///|
fn curve_value(curve : RawShape, param : Double) -> @geometry.Vector raise {
  let out = FixedArray::make(3, 0.0)
  raw_curve_value(curve, param, out)
  check_ok()
  vec3(out)
}

///|
/// Locations along the curve at `distances`, or with `deflection` wherever
/// the curve needs one (build123d `locations`).
impl Mixin1D with fn locations(
  self,
  distances?,
  position_mode~ = Parameter,
  frame_method~ = Frenet,
  x_dir?,
  deflection?,
) {
  match (deflection, distances) {
    (Some(d), _) => {
      needs_geometry(self, "locations")
      let raw = raw_of(self)
      let params = deflection_parameters(raw, d)
      let corrected = frame_method != @enums.FrameMethod::Frenet
      let forward = self.is_forward()
      params.map(p => frame_location(raw, p, corrected, x_dir, forward))
    }
    (None, Some(ds)) =>
      ds.map(d => self.location_at(d, position_mode~, frame_method~, x_dir?))
    (None, None) =>
      raise value_error("Either distances or deflection must be provided")
  }
}

///|
/// Points along the curve at `distances`, or with `deflection` wherever
/// the curve needs one (build123d `positions`).
impl Mixin1D with fn positions(
  self,
  distances?,
  position_mode~ = Parameter,
  deflection?,
) {
  match (deflection, distances) {
    (Some(d), _) => {
      needs_geometry(self, "positions")
      let raw = raw_of(self)
      deflection_parameters(raw, d).map(p => curve_value(raw, p))
    }
    (None, Some(ds)) => ds.map(d => self.position_at(d, position_mode~))
    (None, None) =>
      raise value_error("Either distances or deflection must be provided")
  }
}

///|
/// `count` locations evenly spread from `start` to `stop` (build123d
/// `distribute_locations`); orientation dropped with `positions_only`.
impl Mixin1D with fn distribute_locations(
  self,
  count,
  start~ = 0.0,
  stop~ = 1.0,
  positions_only~ = false,
) {
  if count < 2 {
    raise value_error("count must be two or greater")
  }
  let t_values = Array::makei(count, i => {
    start + i.to_double() * (stop - start) / (count - 1).to_double()
  })
  let locations = self.locations(distances=t_values)
  if positions_only {
    locations.map(l => l.with_orientation(@geometry.Vector::zero()))
  } else {
    locations
  }
}

///|
/// A line of `length` on the plane, centred on and perpendicular to the
/// curve at `u_value` (build123d `perpendicular_line`).
impl Mixin1D with fn perpendicular_line(
  self,
  length,
  u_value,
  plane~ = @geometry.Plane::xy(),
) {
  let start = self.position_at(u_value)
  let local_plane = @geometry.Plane::new(
    origin=start,
    x_dir=self.tangent_at(position=u_value),
    z_dir=plane.z_dir,
  )
  Edge::make_line(
    start + local_plane.y_dir.multiply(length / 2.0),
    start - local_plane.y_dir.multiply(length / 2.0),
  )
}

// ---------------------------------------------------------------------------
// Common plane

///|
fn[S : Mixin1D] line_axis(e : S) -> @geometry.Axis raise {
  @geometry.Axis::new(e.position_at(0.0), e.tangent_at(position=0.0))
}

///|
/// The plane holding this curve and `lines` (edges or wires), centred on
/// them, or None if there is none (build123d `common_plane`).
impl Mixin1D with fn common_plane(self, lines~ = [], tolerance~ = tolerance) {
  let mut all_lines : Array[Shape] = [as_1d(self)]
  for l in lines {
    let t = AnyShape::class_type(l)
    if t != Edge && t != Wire {
      raise value_error("Only Edges or Wires are valid")
    }
    all_lines.push(Shape::of_data(t, l.shape_data()))
  }
  if all_lines.iter().any(l => l.is_empty()) {
    return None
  }
  let mut result : @geometry.Plane? = None
  let all_edges = []
  for l in all_lines {
    all_edges.append(l.edges().to_array())
  }
  if all_edges.iter().all(e => (e.geom_type() catch { _ => Other }) == Line) {
    let as_axis = all_edges.map(line_axis)
    let mut coaxial = true
    for i in 0..<as_axis.length() {
      for j in (i + 1)..<as_axis.length() {
        if !as_axis[i].is_coaxial(as_axis[j]) {
          coaxial = false
        }
      }
    }
    if coaxial {
      let origin = as_axis[0].position
      let z_dir = @geometry.Plane::from_axis(as_axis[0]).x_dir
      result = Some(@geometry.Plane::new(origin~, z_dir~))
    }
  }
  if result is None {
    // shorten any infinite lines
    let normal_lines = []
    let shortened = []
    for l in all_lines {
      if l.length_1d() <= 1.0e50 {
        normal_lines.push(l)
      } else {
        match l {
          Edge(e) => shortened.push(Shape::Edge(e.trim_to_length(0.5, 10.0)))
          other => shortened.push(other)
        }
      }
    }
    all_lines = [..normal_lines, ..shortened]
    let points : Array[@geometry.Vector] = []
    for line in all_lines {
      let num_points = if line.geom_type() == Line { 2 } else { 8 }
      for i in 0..<num_points {
        let p = line.position_at_1d(
          i.to_double() / (num_points - 1).to_double(),
        )
        if !points.contains(p) {
          points.push(p)
        }
      }
    }
    let n = points.length()
    let mut best_area = -1.0
    let mut extremes = (points[0], points[0], points[0])
    for i in 0..<n {
      for j in (i + 1)..<n {
        for k in (j + 1)..<n {
          let v1 = points[j] - points[i]
          let v2 = points[k] - points[i]
          let area = 0.5 * v1.cross(v2).length()
          if area >= best_area {
            best_area = area
            extremes = (points[i], points[j], points[k])
          }
        }
      }
    }
    let (e0, e1, e2) = extremes
    result = try {
      let x_dir = (e1 - e0).normalized()
      let z_dir = (e2 - e0).cross(x_dir)
      let origin = (e0 + e1 + e2).divide(3.0)
      @geometry.Plane::new(origin~, z_dir~)
    } catch {
      _ => None
    } noraise {
      c_plane =>
        if points.iter().all(p => c_plane.contains(p, tolerance~)) {
          Some(c_plane)
        } else {
          None
        }
    }
  }
  match result {
    None => None
    Some(plane) => {
      let mut sum = @geometry.Vector::zero()
      for l in all_lines {
        sum = sum + l.position_at_1d(0.5)
      }
      let global_center = sum.divide(all_lines.length().to_double())
      let center_axis = @geometry.Axis::new(global_center, plane.z_dir)
      match plane.intersect(Ax(center_axis)) {
        Some(Vec(origin)) => Some(plane.shift_origin(origin))
        _ => Some(plane)
      }
    }
  }
}

///|
fn Shape::length_1d(self : Shape) -> Double {
  match self {
    Edge(e) => e.length()
    Wire(w) => w.length()
    _ => 0.0
  }
}

///|
fn Shape::position_at_1d(self : Shape, u : Double) -> @geometry.Vector raise {
  match self {
    Edge(e) => e.position_at(u)
    Wire(w) => w.position_at(u)
    _ => raise value_error("Only Edges or Wires are valid")
  }
}

// ---------------------------------------------------------------------------
// Offsets

///|
/// _offset_curves_to_bsplines: the offset curves of a wire as B-splines.
fn offset_curves_to_bsplines(wire : Wire) -> Wire raise {
  let edges = wire.edges().to_array()
  if edges.iter().all(e => e.geom_type() != Offset) {
    return wire
  }
  let fitted = edges.map(e => {
    if e.geom_type() != Offset {
      e
    } else {
      edge_raw(raw_offset_to_bspline(e.data.raw), "offset_2d")
    }
  })
  Wire::new(fitted)
}

///|
/// The curve offset by `distance` within its plane (build123d
/// `offset_2d`): on both sides joined round the ends, or only on the left
/// or right (closed back to the curve unless `closed` is false). Left and
/// right are as seen travelling along the curve with the plane's normal
/// up. Gives an Edge where the result is one edge, else a Wire.
impl Mixin1D with fn offset_2d(
  self,
  distance,
  kind~ = Arc,
  side~ = Both,
  closed~ = true,
  plane?,
  as_bspline~ = true,
) {
  let line = match as_1d(self) {
    Wire(w) => w
    _ => Wire::new([edge_of(self)])
  }
  let line_edges = line.edges().to_array()
  let start = line.position_at(0.0)
  let tangent = line.tangent_at(position=0.0)
  let start_axis = @geometry.Axis::new(start, tangent)
  let mut is_straight = true
  for edge in line_edges {
    if edge.geom_type() != Line || !line_axis(edge).is_coaxial(start_axis) {
      is_straight = false
    }
  }
  let references = [
    ShapeLike::location(self).z_axis().direction,
    line_edges[0].location().z_axis().direction,
    @geometry.Vector::new(0, 0, 1),
  ]
  let mut normal : @geometry.Vector? = None
  match plane {
    Some(p) => normal = Some(p.z_dir)
    None =>
      if is_straight {
        for reference in references {
          if reference.dot(tangent).abs() < tolerance {
            normal = Some(reference)
            break
          }
        }
      } else {
        match line.common_plane() {
          Some(own) => {
            normal = Some(own.z_dir)
            for reference in references {
              if own.z_dir.dot(reference).abs() > 1.0 - tolerance {
                normal = Some(reference)
                break
              }
            }
          }
          None => ()
        }
      }
  }
  let mut signed_distance = distance
  if side != @enums.Side::Both && line.is_closed() && normal is Some(n) {
    let steps = fmax(16, 8 * line_edges.length())
    let points = Array::makei(steps, i => {
      line.position_at(i.to_double() / steps.to_double())
    })
    let mut twice_area = 0.0
    for i in 1..<(steps - 1) {
      twice_area += (points[i] - points[0])
        .cross(points[i + 1] - points[0])
        .dot(n)
    }
    let left_is_outside = twice_area < 0.0
    let outwards = left_is_outside == (side == @enums.Side::Left)
    signed_distance = if outwards { distance.abs() } else { -distance.abs() }
  }
  // avoid a kernel bug with a single edge
  let topods_wire = if line_edges.length() == 1 {
    let edge = line_edges[0]
    Wire::new([edge.trim(0.0, 0.5), edge.trim(0.5, 1.0)])
  } else {
    line
  }
  let kind_code = match kind {
    Arc => 0
    Intersection => 1
    Tangent => 2
  }
  let on_plane = is_straight && normal is Some(_)
  let spine = match normal {
    Some(n) if on_plane => ax2_of(@geometry.Plane::new(origin=start, z_dir=n))
    _ => FixedArray::make(9, 0.0)
  }
  let raw = raw_offset_2d(
    topods_wire.data.raw,
    kind_code,
    signed_distance,
    on_plane,
    spine,
  )
  if raw_is_null(raw) {
    raise OcctError(
      "2D offset failed with distance \{@geometry.py_repr(distance)}",
    )
  }
  let obj = if raw_shape_type(raw) == 0 {
    unwrap_compound(raw, true)
  } else {
    raw
  }
  if raw_type(obj) != Wire {
    raise OcctError("Unexpected result type")
  }
  let mut offset_wire : Wire = { data: ShapeData::new(obj), }
  if as_bspline {
    offset_wire = offset_curves_to_bsplines(offset_wire)
  }
  if side != @enums.Side::Both && !line.is_closed() {
    let endpoints = [line.position_at(0.0), line.position_at(1.0)]
    let offset_edges = offset_wire
      .edges()
      .to_array()
      .filter(e => {
        !(e.geom_type() == Circle &&
        endpoints.iter().any(pt => (e.arc_center() - pt).length() < tolerance))
      })
    let wires = edges_to_wires(offset_edges).to_array()
    match normal {
      None => {
        let t0 = line.tangent_at(position=0.0)
        let p0 = line.position_at(0.0)
        let angles = wires.map(w => t0.get_signed_angle(w.position_at(0.5) - p0))
        let pick = if side == @enums.Side::Left {
          angles[0] > angles[1]
        } else {
          angles[0] <= angles[1]
        }
        offset_wire = wires[if pick { 1 } else { 0 }]
      }
      Some(n) => {
        let to_the_left = n.cross(tangent)
        let on_side = []
        for wire in wires {
          let a = wire.position_at(0.0)
          let b = wire.position_at(1.0)
          let beside_start = if (b - start).length() < (a - start).length() {
            b
          } else {
            a
          }
          let is_left = (beside_start - start).dot(to_the_left) > 0.0
          if is_left == (side == @enums.Side::Left) {
            on_side.push(wire)
          }
        }
        if on_side.is_empty() {
          let name = if side == @enums.Side::Left { "LEFT" } else { "RIGHT" }
          raise value_error(
            "Nothing is left of an offset of \{@geometry.py_repr(distance)} on the \{name} side - reduce the distance or use the other side",
          )
        }
        offset_wire = on_side[0]
      }
    }
    if closed {
      let self0 = line.position_at(0.0)
      let self1 = line.position_at(1.0)
      let end0 = offset_wire.position_at(0.0)
      let end1 = offset_wire.position_at(1.0)
      let (edge0, edge1) = if (self0 - end0).length() - distance.abs() <=
        tolerance {
        (Edge::make_line(self0, end0), Edge::make_line(self1, end1))
      } else {
        (Edge::make_line(self0, end1), Edge::make_line(self1, end0))
      }
      offset_wire = Wire::new(
        [
          ..line.edges().to_array(),
          ..offset_wire.edges().to_array(),
          edge0,
          edge1,
        ],
      )
    }
  }
  let offset_edges = offset_wire.edges()
  if offset_edges.length() == 1 {
    Shape::Edge(offset_edges[0])
  } else {
    Shape::Wire(offset_wire)
  }
}

// ---------------------------------------------------------------------------
// Curvature

///|
/// Short lines across a planar curve on Plane.XY, as long as the curvature
/// there, on the outside of the bend (along tangent x +Z where it bends
/// left, the other way where it bends right; build123d `curvature_comb`).
impl Mixin1D with fn curvature_comb(self, count~ = 100, max_tooth_size?) {
  if ShapeLike::is_empty(self) {
    raise value_error("Can't create curvature_comb for empty curve")
  }
  match self.common_plane() {
    Some(pln) if (pln.z_dir.z.abs() - 1.0).abs() <= tolerance => ()
    _ => raise value_error("curvature_comb only works for curves on Plane.XY")
  }
  let closed = self.is_closed()
  let u_values = Array::makei(count, i => {
    if closed {
      i.to_double() / count.to_double()
    } else if count == 1 {
      0.0
    } else {
      i.to_double() / (count - 1).to_double()
    }
  })
  let kappas = []
  let tangents = []
  for u in u_values {
    let tangent = self.derivative_at(u, order=1)
    let curvature = self.derivative_at(u, order=2)
    tangents.push(tangent)
    let cross = tangent.cross(curvature)
    let l = tangent.length()
    let kappa = cross.length() / (l * l * l + tolerance)
    let sign = if cross.z >= 0.0 { 1.0 } else { -1.0 }
    kappas.push(sign * kappa)
  }
  let mut max_kappa = tolerance
  for k in kappas {
    if k.abs() > max_kappa {
      max_kappa = k.abs()
    }
  }
  let size = ShapeLike::bounding_box(self).size
  let curve_size = fmax(size.x, fmax(size.y, size.z))
  let max_tooth = max_tooth_size.unwrap_or(curve_size / 10.0)
  let scale = max_tooth / max_kappa
  let comb = []
  for i, u in u_values {
    let length = scale * kappas[i]
    if length.abs() < tolerance {
      continue
    }
    let on_curve = self.position_at(u)
    let kappa_dir = tangents[i]
      .normalized()
      .cross(@geometry.Vector::new(0, 0, 1))
    comb.push(Edge::make_line(on_curve, on_curve + kappa_dir.multiply(length)))
  }
  ShapeList::new(comb)
}

// ---------------------------------------------------------------------------
// Convexity

///|
/// How the shape this edge was selected from sits around it: Convex,
/// Concave, Smooth or Saddle (build123d `convexity`).
impl Mixin1D with fn convexity(self) {
  if ShapeLike::is_empty(self) {
    raise value_error("Can't explore from an empty edge")
  }
  let parent = match ShapeLike::topo_parent(self) {
    Some(p) if !p.is_empty() => p
    _ => raise value_error("edge has no valid parent")
  }
  match raw_convexity(raw_of(self), raw_of(parent)) {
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
/// Is this a concave edge of the shape it was selected from?
impl Mixin1D with fn is_interior(self) {
  self.convexity() == Concave
}

// ---------------------------------------------------------------------------
// Edge

///|
/// An unbounded straight edge along the axis (build123d `Edge(axis)`).
pub fn Edge::from_axis(axis : @geometry.Axis) -> Edge raise {
  edge_raw(raw_edge_from_axis(axis_parts(axis)), "Edge")
}

///|
/// An empty edge (build123d `Edge()`).
pub fn Edge::empty() -> Edge {
  { data: ShapeData::empty(), }
}

///|
/// The edge running the other way: its orientation flipped, or with
/// `reconstruct` a new edge on the reversed curve (build123d `reversed`).
pub fn Edge::reversed(self : Edge, reconstruct~ : Bool = false) -> Edge raise {
  if self.is_empty() {
    raise value_error("An empty edge can't be reversed")
  }
  let raw = if reconstruct {
    check(raw_edge_reversed_rebuilt(self.data.raw))
  } else {
    let o = raw_orientation(self.data.raw)
    check(raw_oriented(self.data.raw, if o < 2 { 1 - o } else { o }))
  }
  { data: self.data.with_raw(raw), }
}

///|
/// The part of the edge between two positions (build123d `trim`), running
/// the way the edge does.
pub impl Mixin1D for Edge with fn trim(self, start, end) {
  needs_geometry(self, "trim")
  let start_point = self.position_at(start)
  let p1 = self.occt_param_at(start, Parameter)
  let p2 = self.occt_param_at(end, Parameter)
  let trimmed = edge_raw(raw_edge_trim(self.data.raw, p1, p2), "trim")
  let same_start = (trimmed.position_at(0.0) - start_point).length() < tolerance
  let same_direction = self
    .tangent_at(position=start)
    .dot(trimmed.tangent_at(position=0.0)) >
    1.0 - tolerance
  if same_start && same_direction {
    trimmed
  } else {
    trimmed.reversed(reconstruct=true)
  }
}

///|
/// The part of the edge of the given length from a position along it
/// (build123d `trim_to_length`).
pub fn Edge::trim_to_length(
  self : Edge,
  start : Double,
  length : Double,
) -> Edge raise {
  if self.is_empty() {
    raise value_error("Can't trim empty edge")
  }
  let parm_start = self.param_at(start)
  let forward = self.is_forward()
  let edge = edge_raw(
    raw_edge_trim_to_length(
      self.data.raw,
      parm_start,
      if forward {
        length
      } else {
        -length
      },
    ),
    "trim_to_length",
  )
  if forward {
    edge
  } else {
    edge.reversed(reconstruct=true)
  }
}

///|
/// The shortest piece of the edge from its start to where `other` meets
/// it, or an empty edge if they don't meet (build123d `trim_to_other`).
pub fn Edge::trim_to_other(self : Edge, other : &AnyShape) -> Edge raise {
  shortest_trim(self, self.intersect(other))
}

///|
pub fn Edge::trim_to_axis(self : Edge, axis : @geometry.Axis) -> Edge raise {
  shortest_trim(self, self.intersect_axis(axis))
}

///|
pub fn Edge::trim_to_plane(self : Edge, plane : @geometry.Plane) -> Edge raise {
  shortest_trim(self, self.intersect_plane(plane))
}

///|
fn shortest_trim(self : Edge, intersections : ShapeList[Shape]) -> Edge raise {
  if intersections.is_empty() {
    return Edge::empty()
  }
  let mut best : Edge? = None
  for p in intersections.vertices() {
    let t = self.trim(0.0, self.param_at_point(p.to_vector()))
    match best {
      Some(b) if b.length() <= t.length() => ()
      _ => best = Some(t)
    }
  }
  match best {
    Some(b) => b
    None => Edge::empty()
  }
}

///|
/// Is this an unbounded line (made from an Axis)?
pub fn Edge::is_infinite(self : Edge) -> Bool raise {
  !self.is_empty() && self.geom_type() == Line && self.length() > 1.0e100
}

///|
/// An unbounded line cut to `2 * half_length` about its centre; any other
/// edge as it is (build123d `trim_infinite`).
pub fn Edge::trim_infinite(self : Edge, half_length : Double) -> Edge raise {
  if !self.is_infinite() {
    return self
  }
  let origin = self.center()
  let direction = (self.end_point() - self.start_point()).normalized()
  Edge::make_line(
    origin - direction.multiply(half_length),
    origin + direction.multiply(half_length),
  )
}

///|
/// A line between two edges, `middle` of the way from the first (build123d
/// `make_mid_way`); edges running opposite ways are paired end to end.
pub fn Edge::make_mid_way(
  first : Edge,
  second : Edge,
  middle~ : Double = 0.5,
) -> Edge raise {
  let first_run = first.position_at(1.0) - first.position_at(0.0)
  let second_run = second.position_at(1.0) - second.position_at(0.0)
  let flip = first_run.dot(second_run) < 0.0
  let pnts = [0.0, 1.0].map(i => {
    Edge::make_line(
      first.position_at(i),
      second.position_at(if flip { 1.0 - i } else { i }),
    ).position_at(middle)
  })
  Edge::make_line(pnts[0], pnts[1])
}

///|
/// A parabola with its vertex at the plane's origin opening along x,
/// between two angles (build123d `make_parabola`).
pub fn Edge::make_parabola(
  focal_length : Double,
  plane~ : @geometry.Plane = @geometry.Plane::xy(),
  start_angle~ : Double = 0.0,
  end_angle~ : Double = 90.0,
  angular_direction~ : @enums.AngularDirection = CounterClockwise,
) -> Edge raise {
  edge_raw(
    raw_make_parabola(
      ax2_of(plane),
      focal_length,
      start_angle,
      end_angle,
      angular_direction == CounterClockwise,
    ),
    "make_parabola",
  )
}

///|
/// A hyperbola centred on the plane's origin (build123d `make_hyperbola`).
pub fn Edge::make_hyperbola(
  x_radius : Double,
  y_radius : Double,
  plane~ : @geometry.Plane = @geometry.Plane::xy(),
  start_angle~ : Double = 360.0,
  end_angle~ : Double = 360.0,
  angular_direction~ : @enums.AngularDirection = CounterClockwise,
) -> Edge raise {
  edge_raw(
    raw_make_hyperbola(
      ax2_of(plane),
      x_radius,
      y_radius,
      start_angle,
      end_angle,
      angular_direction == CounterClockwise,
    ),
    "make_hyperbola",
  )
}

///|
/// An exact B-spline from control points, a knot sequence (repeated knots
/// give multiplicities) and a degree (build123d `make_bspline`).
pub fn Edge::make_bspline(
  control_points : Array[@geometry.Vector],
  knots : Array[Double],
  degree : Int32,
  weights~ : Array[Double] = [],
  periodic~ : Bool = false,
) -> Edge raise {
  if knots.is_empty() {
    raise value_error("B-spline requires at least one knot")
  }
  let unique = [knots[0]]
  let mults = [1.0]
  for knot in knots[1:] {
    if (knot - unique[unique.length() - 1]).abs() <= tolerance {
      mults[mults.length() - 1] += 1.0
    } else {
      unique.push(knot)
      mults.push(1.0)
    }
  }
  edge_raw(
    raw_make_bspline(
      xyz(control_points),
      control_points.length(),
      FixedArray::from_array(weights),
      weights.length(),
      FixedArray::from_array(unique),
      FixedArray::from_array(mults),
      unique.length(),
      degree,
      periodic,
    ),
    "make_bspline",
  )
}

///|
/// A B-spline approximating the points within `tol`, optionally smoothed
/// with three weights (build123d `make_spline_approx`).
pub fn Edge::make_spline_approx(
  points : Array[@geometry.Vector],
  tol~ : Double = 1.0e-3,
  smoothing? : (Double, Double, Double),
  min_deg~ : Int32 = 1,
  max_deg~ : Int32 = 6,
) -> Edge raise {
  let weights = match smoothing {
    Some((a, b, c)) => [a, b, c]
    None => [0.0, 0.0, 0.0]
  }
  let raw = raw_make_spline_approx(
    xyz(points),
    points.length(),
    tol,
    smoothing is Some(_),
    FixedArray::from_array(weights),
    min_deg,
    max_deg,
  )
  if raw_is_null(raw) {
    raise value_error("B-spline approximation failed")
  }
  edge_raw(raw, "make_spline_approx")
}

///|
/// Points where this planar edge crosses itself, or crosses `other`
/// (build123d `find_intersection_points`).
pub fn Edge::find_intersection_points(
  self : Edge,
  other? : Edge,
  tolerance~ : Double = tolerance,
) -> ShapeList[@geometry.Vector] raise {
  if self.is_empty() {
    raise value_error("Can't find intersections of empty edge")
  }
  let lines : Array[&AnyShape] = match other {
    Some(o) => [o]
    None => []
  }
  let plane = match self.common_plane(lines~) {
    Some(p) => p
    None => raise value_error("All objects must be on the same plane")
  }
  let (other_raw, has_other) = match other {
    Some(o) if !o.is_empty() => (o.data.raw, true)
    _ => (self.data.raw, false)
  }
  let n = raw_intersect_2d(
    self.data.raw,
    other_raw,
    has_other,
    ax2_of(plane),
    tolerance,
  )
  let flat = take_doubles(n)
  let valid = []
  for i in 0..<(flat.length() / 2) {
    let p = plane.from_local_coords(
      @geometry.Vector::new(flat[2 * i], flat[2 * i + 1], 0),
    )
    let ok = try
      self.distance_to_point(p) <= @geometry.tolerance &&
      (match other {
        Some(o) => o.distance_to_point(p) <= @geometry.tolerance
        None => true
      })
    catch {
      _ => false
    }
    if ok {
      valid.push(p)
    }
  }
  ShapeList::new(valid)
}

///|
/// Points where this planar edge crosses an axis.
pub fn Edge::find_intersection_points_axis(
  self : Edge,
  axis : @geometry.Axis,
  tolerance~ : Double = tolerance,
) -> ShapeList[@geometry.Vector] raise {
  let pos = axis.position
  let bbox = self.bounding_box().add_point(pos)
  let d = bbox.diagonal()
  let other = Edge::make_line(
    pos + axis.direction.multiply(-d),
    pos + axis.direction.multiply(d),
  )
  self.find_intersection_points(other~, tolerance~)
}

///|
/// The parameters (0 to 1) where the tangent of the planar edge is at
/// `angle` degrees to the x axis (build123d `find_tangent`).
pub fn Edge::find_tangent(self : Edge, angle : Double) -> Array[Double] raise {
  let angle = py_mod(angle, 360.0)
  if self.geom_type() == Line {
    return if self.tangent_angle_at(location_param=0.0) == angle {
      [0.0]
    } else {
      []
    }
  }
  let periodic = if self.is_closed() { 1 } else { 0 }
  let tan_pnts = []
  let mut previous : Double? = None
  let mut discontinuities = 0.0
  for i in 0..<(101 - periodic) {
    let mut tangent = self.tangent_angle_at(
        location_param=i.to_double() / 100.0,
      ) +
      discontinuities * 360.0
    match previous {
      Some(p) if (p - tangent).abs() > 300.0 => {
        discontinuities = if p - tangent < 0.0 { -1.0 } else { 1.0 }
        tangent += 360.0 * discontinuities
      }
      _ => ()
    }
    previous = Some(tangent)
    tan_pnts.push(@geometry.Vector::new(i.to_double() / 100.0, tangent, 0))
  }
  let tan_curve = Edge::make_spline(tan_pnts)
  let bbox = tan_curve.bounding_box()
  let min_range = 360 * (bbox.min.y / 360.0).floor().to_int()
  let max_range = 360 * (bbox.max.y / 360.0).ceil().to_int()
  let u_values = []
  let mut i = min_range
  while i <= max_range {
    let y = angle + i.to_double()
    let line = Edge::make_line(
      @geometry.Vector::new(0, y, 0),
      @geometry.Vector::new(100, y, 0),
    )
    for p in tan_curve.find_intersection_points(other=line) {
      u_values.push(p.x)
    }
    i += 360
  }
  u_values
}

///|
fn curve_data(e : Edge) -> Array[Double] raise {
  take_doubles(raw_curve_data(e.data.raw))
}

///|
/// Do the two edges have the same geometry within `tol` (build123d
/// `Edge.geom_equal`)?
pub impl Mixin1D for Edge with fn geom_equal(
  self,
  other,
  tol~ = 1.0e-6,
  num_interpolation_points~ = 5,
) {
  if self.geom_type() != other.geom_type() {
    return false
  }
  if self.position_at(0.0) != other.position_at(0.0) ||
    self.position_at(1.0) != other.position_at(1.0) {
    return false
  }
  let close = (a : Double, b : Double) => (a - b).abs() < tol
  let vec_at = (d : Array[Double], i : Int32) => {
    @geometry.Vector::new(d[i], d[i + 1], d[i + 2])
  }
  match self.geom_type() {
    Line => true
    Circle => {
      let a = curve_data(self)
      let b = curve_data(other)
      close(a[0], b[0]) &&
      vec_at(a, 1) == vec_at(b, 1) &&
      vec_at(a, 4) == vec_at(b, 4)
    }
    Ellipse | Hyperbola => {
      let a = curve_data(self)
      let b = curve_data(other)
      close(a[0], b[0]) &&
      close(a[1], b[1]) &&
      vec_at(a, 2) == vec_at(b, 2) &&
      vec_at(a, 5) == vec_at(b, 5)
    }
    Parabola => {
      let a = curve_data(self)
      let b = curve_data(other)
      close(a[0], b[0]) &&
      vec_at(a, 1) == vec_at(b, 1) &&
      vec_at(a, 4) == vec_at(b, 4)
    }
    Bezier => {
      let a = curve_data(self)
      let b = curve_data(other)
      if a[0] != b[0] || a[1] != b[1] {
        return false
      }
      let n = a[1].to_int()
      for i in 0..<n {
        if vec_at(a, 3 + 3 * i) != vec_at(b, 3 + 3 * i) {
          return false
        }
        if a[2] == 1.0 && !close(a[3 + 3 * n + i], b[3 + 3 * n + i]) {
          return false
        }
      }
      true
    }
    BSpline => {
      let a = curve_data(self)
      let b = curve_data(other)
      if a[0] != b[0] || a[1] != b[1] || a[2] != b[2] || a[3] != b[3] {
        return false
      }
      let n = a[2].to_int()
      let k = a[3].to_int()
      for i in 0..<n {
        if vec_at(a, 5 + 3 * i) != vec_at(b, 5 + 3 * i) {
          return false
        }
        if a[4] == 1.0 && !close(a[5 + 3 * n + i], b[5 + 3 * n + i]) {
          return false
        }
      }
      let knots = 5 + 4 * n
      for i in 0..<k {
        if !close(a[knots + i], b[knots + i]) ||
          a[knots + k + i] != b[knots + k + i] {
          return false
        }
      }
      true
    }
    Offset => {
      let a = curve_data(self)
      let b = curve_data(other)
      if !close(a[0], b[0]) || vec_at(a, 1) != vec_at(b, 1) {
        return false
      }
      let basis1 = edge_raw(raw_offset_basis(self.data.raw), "geom_equal")
      let basis2 = edge_raw(raw_offset_basis(other.data.raw), "geom_equal")
      basis1.geom_equal(basis2, tol~)
    }
    _ => {
      for i in 1..<=num_interpolation_points {
        let t = i.to_double() / (num_interpolation_points + 1).to_double()
        if self.position_at(t) != other.position_at(t) {
          return false
        }
      }
      true
    }
  }
}

///|
/// This edge as a line, circular arc or elliptical arc where it is one
/// within `tolerance`, else unchanged (build123d `to_analytic`).
pub fn Edge::to_analytic(
  self : Edge,
  tolerance~ : Double = tolerance,
) -> Edge raise {
  if self.is_empty() {
    raise value_error("Can't find the analytic form of an empty edge")
  }
  match self.geom_type() {
    Line | Circle | Ellipse | Hyperbola | Parabola => return self
    _ => ()
  }
  let start = self.position_at(0.0)
  let middle = self.position_at(0.5)
  let end = self.position_at(1.0)
  let out = FixedArray::make(11, 0.0)
  let code = raw_canonical_curve(self.data.raw, tolerance, out)
  check_ok()
  if code == 1 {
    let line = Edge::make_line(start, end)
    return { data: self.data.with_raw(line.data.raw), }
  }
  let (ellipse, r1, r2) = if code == 2 {
    (false, out[9], 0.0)
  } else {
    let plane = match self.common_plane(tolerance~) {
      Some(p) => p
      None => return self
    }
    if !raw_ellipse_through(self.data.raw, ax2_of(plane), tolerance, out) {
      check_ok()
      return self
    }
    (true, out[9], out[10])
  }
  let quarter = self.position_at(0.25)
  let raw = check(
    raw_conic_edge(
      ellipse,
      FixedArray::from_array([
        out[0],
        out[1],
        out[2],
        out[3],
        out[4],
        out[5],
        out[6],
        out[7],
        out[8],
      ]),
      r1,
      r2,
      xyz([start, middle, end, quarter]),
      self.is_closed(),
    ),
  )
  { data: self.data.with_raw(raw), }
}

///|
/// Does this edge lie entirely on `other` (build123d `is_subset_of`)?
pub fn Edge::is_subset_of(
  self : Edge,
  other : Edge,
  tolerance~ : Double = tolerance,
  deflection? : Double,
) -> Bool raise {
  if self.is_empty() || other.is_empty() {
    raise value_error("Can't compare empty edges")
  }
  if raw_is_same(self.data.raw, other.data.raw) {
    return true
  }
  for u in [0.0, 1.0] {
    if other.distance_to_point(self.position_at(u)) > tolerance {
      return false
    }
  }
  let inner = self.to_analytic(tolerance~)
  let outer = other.to_analytic(tolerance~)
  let it = inner.geom_type()
  let ot = outer.geom_type()
  let conic = (t : @enums.GeomType) => t == Circle || t == Ellipse
  if (it == Line && ot == Line) || (conic(it) && conic(ot)) {
    let points = Array::makei(5, i => inner.position_at(i.to_double() / 4.0))
    let result = raw_analytic_subset(
      outer.data.raw,
      xyz(points),
      inner.is_closed(),
      tolerance,
    )
    check_ok()
    return result
  }
  let deflection = deflection.unwrap_or(inner.length() / 1000.0)
  let params = deflection_parameters(inner.data.raw, deflection)
  let between = Array::makei(params.length() - 1, i => {
    (params[i] + params[i + 1]) / 2.0
  })
  let checks = [..between, ..params[1:params.length() - 1]]
  for p in checks {
    if outer.distance_to_point(curve_value(inner.data.raw, p)) > tolerance {
      return false
    }
  }
  let ends = [0.0, 0.5, 1.0].map(u => {
    let (_, on_outer, _) = outer.distance_to_with_closest_points(
      Vertex::at(inner.position_at(u)),
    )
    outer.param_at_point(on_outer, normalize=false)
  })
  let low = fmin(ends[0], ends[2])
  let high = fmax(ends[0], ends[2])
  let direct = low <= ends[1] && ends[1] <= high
  let params = deflection_parameters(outer.data.raw, deflection)
  let between = Array::makei(params.length() - 1, i => {
    (params[i] + params[i + 1]) / 2.0
  })
  for p in [..between, ..params] {
    if (low < p && p < high) == direct &&
      inner.distance_to_point(curve_value(outer.data.raw, p)) > tolerance {
      return false
    }
  }
  true
}

///|
/// One edge in place of two on the same curve that touch or overlap,
/// running the way this one does, or None (build123d `merge`).
pub fn Edge::merge(
  self : Edge,
  other : Edge,
  tolerance~ : Double = tolerance,
  deflection? : Double,
) -> Edge? raise {
  if self.is_empty() || other.is_empty() {
    raise value_error("Can't merge empty edges")
  }
  if self.distance_to(other) > tolerance {
    return None
  }
  if other.is_subset_of(self, tolerance~, deflection?) {
    return Some(self)
  }
  let mut merged : Edge? = None
  if self.is_subset_of(other, tolerance~, deflection?) {
    merged = Some(other)
  } else {
    let first = self.to_analytic(tolerance~)
    let second = other.to_analytic(tolerance~)
    for pair in [(first, second), (second, first)] {
      let (base, extra) = pair
      match extended_to(base, extra, tolerance, deflection) {
        Some(raw) => {
          merged = Some({ data: self.data.with_raw(raw), })
          break
        }
        None => ()
      }
    }
  }
  match merged {
    None => None
    Some(m) => {
      let (_, on_merged, _) = m.distance_to_with_closest_points(
        Vertex::at(self.position_at(0.5)),
      )
      let along = m.tangent_at_point(on_merged)
      if along.dot(self.tangent_at(position=0.5)) < 0.0 {
        Some(m.reversed())
      } else {
        Some(m)
      }
    }
  }
}

///|
/// _extended_to: base extended along its curve to take in extra.
fn extended_to(
  base : Edge,
  extra : Edge,
  tolerance : Double,
  deflection : Double?,
) -> RawShape? raise {
  let points = [0.0, 0.5, 1.0].map(u => extra.position_at(u))
  match
    optional_raw(
      raw_extended_to(base.data.raw, xyz(points), tolerance, base.length()),
    ) {
    None => None
    Some(raw) => {
      let candidate : Edge = { data: ShapeData::new(raw), }
      if extra.is_subset_of(candidate, tolerance~, deflection?) {
        Some(raw)
      } else {
        None
      }
    }
  }
}

// ---------------------------------------------------------------------------
// Intersections of edges and wires

///|
/// The shapes of a boolean result (build123d `_bool_op_list` followed by
/// `expand`): compounds dissolved, wires into their edges.
fn expanded_result(raw : RawShape) -> Array[Shape] {
  let cleaned = raw_clean(raw)
  let raw = if raw_is_null(cleaned) { raw } else { cleaned }
  let raw = if raw_shape_type(raw) == 0 {
    unwrap_compound(raw, true)
  } else {
    raw
  }
  let out = []
  let pieces = if raw_shape_type(raw) == 0 { top_level_raw(raw) } else { [raw] }
  for piece in pieces {
    if raw_is_empty(piece) {
      continue
    }
    match raw_type(piece) {
      Wire | Shell => {
        let kind : ShapeType = if raw_type(piece) == Wire { Edge } else { Face }
        let children = if kind == Edge {
          raw_children(raw_wire_edges(piece))
        } else {
          raw_children(raw_entities(piece, kind.to_int()))
        }
        for c in children {
          out.push(Shape::cast_raw(c))
        }
      }
      _ => out.push(Shape::cast_raw(piece))
    }
  }
  out
}

///|
/// Mixin1D._intersect for one other shape.
fn intersect_1d(
  self : RawShape,
  other : Shape,
  tolerance : Double,
) -> Array[Shape] raise {
  let other = match other {
    Edge(e) if e.is_infinite() => {
      let self_shape = Shape::cast_raw(self)
      let bb = self_shape.bounding_box(optimal=false)
      Shape::Edge(
        e.trim_infinite(bb.diagonal() + (e.center() - bb.center()).length()),
      )
    }
    o => o
  }
  match other {
    Edge(_) | Wire(_) => {
      let common = check(
        raw_boolean(
          2,
          FixedArray::from_array([self]),
          FixedArray::from_array([raw_of(other)]),
          0.0,
          false,
        ),
      )
      let results = expanded_result(common)
      let section = check(raw_section(self, raw_of(other)))
      for s in expanded_section(section) {
        if s is Vertex(_) {
          results.push(s)
        }
      }
      results
    }
    Vertex(v) =>
      if v.distance_to(Shape::cast_raw(self)) <= tolerance {
        [other]
      } else {
        []
      }
    // faces, shells, solids and compounds: their own _intersect
    _ => intersect_one(other, Of(Shape::cast_raw(self)), tolerance, false)
  }
}

///|
/// The children of a section result as build123d iterates it.
fn expanded_section(raw : RawShape) -> Array[Shape] {
  let cleaned = raw_clean(raw)
  let raw = if raw_is_null(cleaned) { raw } else { cleaned }
  let raw = if raw_shape_type(raw) == 0 {
    unwrap_compound(raw, true)
  } else {
    raw
  }
  if raw_is_empty(raw) {
    []
  } else if raw_shape_type(raw) == 0 {
    top_level_raw(raw).map(Shape::cast_raw)
  } else {
    [Shape::cast_raw(raw)]
  }
}

///|
fn unique_shapes(items : Array[Shape]) -> ShapeList[Shape] {
  let out = []
  for s in items {
    if !out.iter().any(o => o == s) {
      out.push(s)
    }
  }
  ShapeList::new(out)
}

///|
fn intersect_shape(
  self : RawShape,
  other : &AnyShape,
  tolerance : Double,
) -> ShapeList[Shape] raise {
  if raw_is_empty(self) || any_is_empty(other) {
    return ShapeList::new([])
  }
  let o = Shape::of_data(any_class_type(other), other.shape_data())
  unique_shapes(intersect_1d(self, o, tolerance))
}

///|
fn intersect_plane_raw(
  self : RawShape,
  plane : @geometry.Plane,
) -> ShapeList[Shape] raise {
  if raw_is_empty(self) {
    return ShapeList::new([])
  }
  let face = check(raw_plane_face(ax2_of(plane)))
  let section = check(raw_section(self, face))
  unique_shapes(expanded_result(section))
}

///|
/// Where the edge meets another shape: overlapping edges and crossing
/// vertices, or the parts in or on a face, shell, solid or compound
/// (build123d `intersect` with one shape).
pub fn Edge::intersect(
  self : Edge,
  other : &AnyShape,
  tolerance~ : Double = 1.0e-6,
) -> ShapeList[Shape] raise {
  intersect_shape(self.data.raw, other, tolerance)
}

///|
pub fn Edge::intersect_axis(
  self : Edge,
  axis : @geometry.Axis,
  tolerance~ : Double = 1.0e-6,
) -> ShapeList[Shape] raise {
  self.intersect(Edge::from_axis(axis), tolerance~)
}

///|
pub fn Edge::intersect_plane(
  self : Edge,
  plane : @geometry.Plane,
) -> ShapeList[Shape] raise {
  intersect_plane_raw(self.data.raw, plane)
}

///|
pub fn Edge::intersect_point(
  self : Edge,
  point : @geometry.Vector,
  tolerance~ : Double = 1.0e-6,
) -> ShapeList[Shape] raise {
  self.intersect(Vertex::at(point), tolerance~)
}

///|
/// Where the wire meets another shape (build123d `intersect` with one
/// Edge, Wire or Vertex).
pub fn Wire::intersect(
  self : Wire,
  other : &AnyShape,
  tolerance~ : Double = 1.0e-6,
) -> ShapeList[Shape] raise {
  intersect_shape(self.data.raw, other, tolerance)
}

///|
pub fn Wire::intersect_axis(
  self : Wire,
  axis : @geometry.Axis,
  tolerance~ : Double = 1.0e-6,
) -> ShapeList[Shape] raise {
  self.intersect(Edge::from_axis(axis), tolerance~)
}

///|
pub fn Wire::intersect_plane(
  self : Wire,
  plane : @geometry.Plane,
) -> ShapeList[Shape] raise {
  intersect_plane_raw(self.data.raw, plane)
}

// ---------------------------------------------------------------------------
// Projection

///|
/// Project the wire onto a shape along `direction` or from `center`
/// (exactly one), nearest first; `hit` keeps all, the nearest or the
/// farthest, or what a viewer looking along `direction` sees (Hit.VISIBLE,
/// silhouette.mbt) (build123d `Wire.project_to_shape`).
pub fn Wire::project_to_shape(
  self : Wire,
  target_object : &AnyShape,
  direction? : @geometry.Vector,
  center? : @geometry.Vector,
  hit~ : @enums.Hit = All,
) -> ShapeList[Wire] raise {
  if self.is_empty() || any_is_empty(target_object) {
    raise value_error("Can't project empty Wires or to empty Shapes")
  }
  let (parallel, v) = match (direction, center) {
    (Some(d), None) => (true, d.normalized())
    (None, Some(c)) => (false, c)
    _ => raise value_error("Provide exactly one of direction or center")
  }
  if hit == Visible {
    if !parallel {
      raise value_error("Hit.VISIBLE needs a direction, not a center")
    }
    return visible_curves(self, target_object, v)
  }
  let compound = check(
    raw_project_wire(self.data.raw, any_raw(target_object), parallel, pnt(v)),
  )
  let mut wires : Array[Wire] = raw_children(compound).map(r => {
    data: ShapeData::new(r),
  })
  if wires.length() > 1 {
    let own_center = self.center()
    let keyed = []
    for w in wires {
      let c = w.center()
      if parallel {
        if (c - own_center).normalized().dot(v) >= 0.0 {
          keyed.push((w, (c - own_center).length()))
        }
      } else {
        keyed.push((w, (c - v).length()))
      }
    }
    wires = sorted_by_key(keyed, k => k.1, false).map(k => k.0)
  }
  let kept = match hit {
    Nearest => if wires.is_empty() { [] } else { [wires[0]] }
    Farthest => if wires.is_empty() { [] } else { [wires[wires.length() - 1]] }
    _ => wires
  }
  ShapeList::new(kept.map(w => w.clean()))
}

///|
/// Project the edge onto a shape (build123d `Edge.project_to_shape`): the
/// edges of the projected wires.
pub fn Edge::project_to_shape(
  self : Edge,
  target_object : &AnyShape,
  direction? : @geometry.Vector,
  center? : @geometry.Vector,
  hit~ : @enums.Hit = All,
) -> ShapeList[Edge] raise {
  Wire::new([self])
  .project_to_shape(target_object, direction?, center?, hit~)
  .edges()
}

// ---------------------------------------------------------------------------
// Wire

///|
/// Sorted by where the centres are nearest the curve, along it (build123d
/// `sort_by` given an Edge or Wire).
pub fn[T : ShapeLike, C : Mixin1D] ShapeList::sort_along(
  self : ShapeList[T],
  curve : C,
  reverse~ : Bool = false,
) -> ShapeList[T] raise {
  if ShapeLike::is_empty(curve) {
    raise value_error("Cannot sort by an empty object")
  }
  self.sort_by_key(
    o => {
      let (p, _) = ShapeLike::closest_points(curve, Vertex::at(o.center()))
      curve.param_at_point(p)
    },
    reverse~,
  )
}

///|
/// The edges in the order and direction the wire runs (build123d
/// `order_edges`).
pub fn Wire::order_edges(self : Wire) -> ShapeList[Edge] raise {
  let sorted = self.edges().sort_along(self, reverse=!self.is_forward())
  let ordered = [sorted[0]]
  for edge in sorted.to_array()[1:] {
    let last = ordered[ordered.length() - 1]
    if (last.position_at(1.0) - edge.position_at(0.0)).length() < tolerance {
      ordered.push(edge)
    } else {
      ordered.push(edge.reversed())
    }
  }
  ShapeList::new(ordered)
}

///|
/// Do the two wires have the same geometry, edge by edge (build123d
/// `Wire.geom_equal`)?
pub impl Mixin1D for Wire with fn geom_equal(
  self,
  other,
  tol~ = 1.0e-6,
  num_interpolation_points~ = 5,
) {
  let a = self.order_edges().to_array()
  let b = other.order_edges().to_array()
  if a.length() != b.length() {
    return false
  }
  for i in 0..<a.length() {
    if !a[i].geom_equal(b[i], tol~, num_interpolation_points~) {
      return false
    }
  }
  true
}

///|
/// The part of the wire between two positions (build123d `Wire.trim`).
pub impl Mixin1D for Wire with fn trim(self, start, end) {
  needs_geometry(self, "trim")
  let start_u = fmin(start, end)
  let end_u = fmax(start, end)
  let mut ordered = self.edges().sort_along(self).to_array()
  if !self.is_forward() {
    ordered = ordered.map(e => e.reversed())
  }
  if ordered.length() == 1 {
    return Wire::new([ordered[0].trim(start_u, end_u)])
  }
  let total = self.length()
  let start_len = start_u * total
  let end_len = end_u * total
  let trimmed = []
  let mut cur = 0.0
  for edge in ordered {
    let edge_len = edge.length()
    let edge_start = cur
    let edge_end = cur + edge_len
    cur = edge_end
    if edge_end <= start_len || edge_start >= end_len {
      continue
    }
    if edge_start >= start_len && edge_end <= end_len {
      trimmed.push(edge)
    } else {
      let u0 = (fmax(start_len, edge_start) - edge_start) / edge_len
      let u1 = (fmin(end_len, edge_end) - edge_start) / edge_len
      if (u1 - u0).abs() > tolerance {
        trimmed.push(edge.trim(u0, u1))
      }
    }
  }
  Wire::new(trimmed)
}

///|
/// Wires from the edges, connecting those whose ends meet within `tol`
/// (build123d `edges_to_wires`).
pub fn edges_to_wires(
  edges : Array[Edge],
  tol~ : Double = 1.0e-6,
) -> ShapeList[Wire] raise {
  let raws = edges.filter(e => !e.is_empty()).map(e => e.data.raw)
  let compound = check(raw_connect_edges(FixedArray::from_array(raws), tol))
  ShapeList::new(raw_children(compound).map(r => { data: ShapeData::new(r), }))
}

///|
/// The edges of the wires and edges joined into wires (build123d
/// `Wire.combine`).
pub fn Wire::combine(
  wires : Array[&AnyShape],
  tol~ : Double = 1.0e-9,
) -> ShapeList[Wire] raise {
  let edges = []
  for w in wires {
    let s = Shape::of_data(any_class_type(w), w.shape_data())
    edges.append(s.edges().to_array())
  }
  edges_to_wires(edges, tol~)
}

///|
/// The two wires joined into one (build123d `stitch`).
pub fn Wire::stitch(self : Wire, other : Wire) -> Wire raise {
  if self.is_empty() || other.is_empty() {
    raise value_error("Can't stitch empty wires")
  }
  wire_raw(raw_stitch(self.data.raw, other.data.raw), "stitch")
}

///|
/// The wire with edges shorter than `precision` removed (build123d
/// `fix_degenerate_edges`).
pub fn Wire::fix_degenerate_edges(
  self : Wire,
  precision : Double,
) -> Wire raise {
  if self.is_empty() {
    raise value_error("Can't fix an empty edge")
  }
  wire_raw(
    raw_fix_degenerate_edges(self.data.raw, precision),
    "fix_degenerate_edges",
  )
}

///|
/// The wire as one B-spline edge (build123d `Wire._to_bspline`).
pub fn Wire::to_bspline(self : Wire) -> Edge raise {
  if self.is_empty() {
    raise value_error("Can't convert an empty wire")
  }
  let raw = raw_wire_to_bspline(self.data.raw)
  if raw_is_null(raw) {
    raise OcctError("Failed to build bspline.")
  }
  edge_raw(raw, "to_bspline")
}

///|
/// Bevel the corners at `vertices` by `distance` and `distance2`, the
/// first measured along `edge` where given (build123d `chamfer_2d`).
pub fn Wire::chamfer_2d(
  self : Wire,
  distance : Double,
  distance2 : Double,
  vertices : Array[Vertex],
  edge? : Edge,
) -> Wire raise {
  if self.is_empty() {
    raise value_error("Can't chamfer empty wire")
  }
  let (reference, has_reference) = match edge {
    Some(e) => (e.data.raw, true)
    None => (self.data.raw, false)
  }
  let raw = raw_chamfer_2d(
    self.data.raw,
    FixedArray::from_array(
      vertices.filter(v => !v.is_empty()).map(v => v.data.raw),
    ),
    distance,
    distance2,
    reference,
    has_reference,
  )
  if raw_is_null(raw) {
    let msg = last_error()
    let msg = if msg.has_prefix("chamfer_2d: ") {
      msg.unsafe_substring(start=12, end=msg.length())
    } else {
      msg
    }
    raise value_error(msg)
  }
  let result = wire_raw(raw, "chamfer_2d")
  // ShapeHistory.from_algorithm of BRepFilletAPI_MakeFillet2d
  result.data.made_by(taken_history([self.data.raw], []))
  result
}

///|
/// Round the corners at `vertices` with arcs of `radius` (build123d
/// `fillet_2d`).
pub fn Wire::fillet_2d(
  self : Wire,
  radius : Double,
  vertices : Array[Vertex],
) -> Wire raise {
  if self.is_empty() {
    raise value_error("Can't fillet an empty wire")
  }
  let wire_pln = match self.common_plane() {
    Some(p) => p
    None => raise value_error("Wire is not planar \{self}")
  }
  let to_local = loc_parts(wire_pln.location().inverse())
  let mut filleted = wire_raw(
    raw_transform(self.data.raw, to_local, false),
    "fillet_2d",
  )
  for vertex in vertices {
    let vertex_local : Vertex = typed(
      raw_transform(vertex.data.raw, to_local, false),
      Vertex,
      "fillet_2d",
    )
    let candidates = filleted.vertices().to_array()
    let mut current = candidates[0]
    let mut best = current.distance_to(vertex_local)
    for c in candidates {
      let d = c.distance_to(vertex_local)
      if d < best {
        current = c
        best = d
      }
    }
    if (current.to_vector() - vertex_local.to_vector()).length() > tolerance {
      raise value_error("Could not find fillet vertex on wire: \{vertex}")
    }
    filleted = fillet_wire_corner(filleted, current, radius, vertex)
  }
  let global = check(
    raw_transform(filleted.data.raw, loc_parts(wire_pln.location()), false),
  )
  let old_loc = location_of_raw(global)
  let new_loc = location_of_raw(self.data.raw)
  let adjust = new_loc.inverse() * old_loc
  let base = check(
    raw_located(global, loc_parts(@geometry.Location::identity())),
  )
  let transformed = check(raw_transform(base, loc_parts(adjust), true))
  let final_raw = check(raw_located(transformed, loc_parts(new_loc)))
  let final_raw = if self.is_forward() != (raw_orientation(final_raw) == 0) {
    let o = raw_orientation(final_raw)
    check(raw_oriented(final_raw, if o < 2 { 1 - o } else { o }))
  } else {
    final_raw
  }
  { data: ShapeData::new(final_raw), }
}

///|
/// _fillet_wire_corner: one corner of a wire on Plane.XY filleted.
fn fillet_wire_corner(
  wire : Wire,
  vertex : Vertex,
  radius : Double,
  original : Vertex,
) -> Wire raise {
  let all_edges = wire.edges().to_array()
  let connected = all_edges.filter(e => {
    e.vertices().iter().any(v => raw_is_same(v.data.raw, vertex.data.raw))
  })
  if connected.is_empty() {
    raise value_error("Could not find shared vertex on wire: \{original}")
  }
  if connected.length() != 2 {
    raise value_error("Vertex must connect exactly two edges: \{original}")
  }
  let indices = connected.map(c => {
    let mut found = 0
    for i, e in all_edges {
      if raw_is_same(e.data.raw, c.data.raw) {
        found = i
        break
      }
    }
    found
  })
  if corner_is_tangent_continuous(connected, vertex) {
    return wire
  }
  let arcs = raw_children(
    check(
      raw_2tan_rad_arcs(connected[0].data.raw, connected[1].data.raw, radius),
    ),
  ).map(r => ({ data: ShapeData::new(r), } : Edge))
  if arcs.is_empty() {
    raise value_error(
      "Fillet algorithm failed for \{original} with radius \{@geometry.py_repr(radius)}",
    )
  }
  let mut arc = arcs[0]
  let mut arc_distance = arc.distance_to(vertex)
  for a in arcs {
    let d = a.distance_to(vertex)
    if d < arc_distance {
      arc = a
      arc_distance = d
    }
  }
  let corner_point = vertex.to_vector()
  let near_point = (e : RawShape, p : @geometry.Vector) => {
    let ends = (ShapeLike::from_data(ShapeData::new(e)) : Edge).vertices()
    ends.iter().any(v => (v.to_vector() - p).length() < tolerance)
  }
  let trimmed : Array[RawShape?] = []
  for connected_edge in connected {
    let other_vertex = connected_edge
      .vertices()
      .to_array()
      .filter(v => !raw_is_same(v.data.raw, vertex.data.raw))[0]
    let arc_vertices = arc.vertices().to_array()
    let mut fillet_vertex = arc_vertices[0]
    let mut best = fillet_vertex.distance_to(connected_edge)
    for v in arc_vertices {
      let d = v.distance_to(connected_edge)
      if d < best {
        fillet_vertex = v
        best = d
      }
    }
    let pieces = raw_children(
      check(
        raw_split_edge_at(
          connected_edge.data.raw,
          pnt(fillet_vertex.to_vector()),
        ),
      ),
    )
    let mut result : RawShape? = None
    for piece in pieces {
      if near_point(piece, other_vertex.to_vector()) &&
        !near_point(piece, corner_point) {
        result = Some(piece)
        break
      }
    }
    trimmed.push(result)
  }
  // splice the arc in place of the corner
  let all = all_edges.map(e => Some(e.data.raw))
  for i, t in trimmed {
    let idx = indices[i]
    match t {
      None => all[idx] = None
      Some(piece) => {
        let wanted = raw_orientation(connected[i].data.raw)
        all[idx] = Some(
          if raw_orientation(piece) != wanted {
            check(raw_oriented(piece, wanted))
          } else {
            piece
          },
        )
      }
    }
  }
  let n = all.length()
  let mut insert_index = if indices[1] == (indices[0] + 1) % n {
    indices[0] + 1
  } else {
    indices[1] + 1
  }
  let removed = []
  for i, t in trimmed {
    if t is None {
      removed.push(indices[i])
    }
  }
  removed.sort()
  removed.rev_in_place()
  let kept : Array[RawShape?] = all.copy()
  for idx in removed {
    ignore(kept.remove(idx))
    if idx < insert_index {
      insert_index -= 1
    }
  }
  kept.insert(insert_index, Some(arc.data.raw))
  let raws = kept.filter_map(x => x)
  let new_wire = wire_raw(
    raw_make_wire_in_turn(FixedArray::from_array(raws)),
    "fillet_2d",
  )
  if !wire.is_closed() || new_wire.is_closed() {
    return new_wire
  }
  raise value_error("Filleting failed to create a closed wire.")
}

///|
/// _wire_fillet_corner_is_tangent_continuous.
fn corner_is_tangent_continuous(
  connected : Array[Edge],
  vertex : Vertex,
) -> Bool raise {
  let corner = vertex.to_vector()
  let t0 = connected[0].tangent_at_point(corner)
  let t1 = connected[1].tangent_at_point(corner)
  if t0.cross(t1).length() > tolerance {
    return false
  }
  let lengths = connected.map(e => e.length())
  let mut sample_length = fmin(lengths[0], lengths[1]) * 1.0e-3
  for l in lengths {
    sample_length = fmin(sample_length, l * 0.25)
  }
  sample_length = fmax(sample_length, tolerance * 100.0)
  let reflected = []
  for i, edge in connected {
    let first = check(raw_first_vertex(edge.data.raw))
    let sample = if raw_is_same(first, vertex.data.raw) {
      edge.position_at(sample_length, position_mode=Length)
    } else {
      edge.position_at(lengths[i] - sample_length, position_mode=Length)
    }
    reflected.push(corner.multiply(2.0) - sample)
  }
  let d = fmin(
    connected[1].distance_to_point(reflected[0]),
    connected[0].distance_to_point(reflected[1]),
  )
  d <= fmax(tolerance * 10.0, sample_length * 0.25)
}

///|
/// The shortest wire round the edges and vertices, sharp at the vertices
/// (build123d `make_convex_hull`; points are given as vertices).
pub fn Wire::make_convex_hull(
  limits : Array[&AnyShape],
  tolerance~ : Double = 1.0e-3,
) -> Wire raise {
  let fragments = (2.0 / tolerance).to_int()
  let lookup : Array[(Int32, Double)] = []
  let points : Array[@geometry.Vector] = []
  let edges : Array[Edge?] = []
  for index, limit in limits {
    match any_class_type(limit) {
      Edge => {
        let edge = edge_of(limit)
        edges.push(Some(edge))
        for i in 0..<fragments {
          let param = i.to_double() / (fragments - 1).to_double()
          lookup.push((index, param))
          points.push(edge.position_at(param))
        }
      }
      Vertex => {
        edges.push(None)
        lookup.push((index, 0.0))
        let v : Vertex = { data: limit.shape_data(), }
        points.push(v.to_vector())
      }
      t =>
        raise value_error(
          "A convex hull limit must be an Edge or a Vertex, not \{t}",
        )
    }
  }
  let simplices = convex_hull_2d(points)
  let connecting = []
  let trim_points : Map[Int32, Array[Int32]] = Map([])
  let add_trim = (edge : Int32, items : Array[Int32]) => {
    match trim_points.get(edge) {
      Some(list) => list.append(items)
      None => trim_points.set(edge, items)
    }
  }
  for s in simplices {
    let (s0, s1) = s
    let edge0 = lookup[s0].0
    let edge1 = lookup[s1].0
    if edge0 != edge1 {
      add_trim(edge0, [s0])
      add_trim(edge1, [s1])
      connecting.push((s0, s1))
    } else if (s0 - s1).abs() != 1 {
      let lo = fmin(s0, s1)
      let hi = fmax(s0, s1)
      add_trim(edge0, [lo, hi])
      connecting.push((lo, hi))
    }
  }
  let all_edges = connecting.map(c => Edge::make_line(points[c.0], points[c.1]))
  for edge_index, pts in trim_points {
    let sorted = pts.copy()
    sorted.sort()
    let mut i = 0
    while i + 1 < sorted.length() {
      if sorted[i] != sorted[i + 1] {
        match edges[edge_index] {
          Some(e) =>
            all_edges.push(e.trim(lookup[sorted[i]].1, lookup[sorted[i + 1]].1))
          None => ()
        }
      }
      i += 2
    }
  }
  Wire::new(all_edges, sequenced=true)
}

///|
/// The edges (pairs of point indices) of the 2D convex hull of the points'
/// x and y, collinear points left out (as Qhull's simplices).
fn convex_hull_2d(points : Array[@geometry.Vector]) -> Array[(Int32, Int32)] {
  let sorted = Array::makei(points.length(), i => i)
  sorted.sort_by((a, b) => {
    let c = points[a].x.compare(points[b].x)
    if c != 0 {
      c
    } else {
      let c = points[a].y.compare(points[b].y)
      if c != 0 {
        c
      } else {
        a.compare(b)
      }
    }
  })
  // coincident points (where edges meet) are one point of the hull, as
  // Qhull merges them
  let order : Array[Int32] = []
  for i in sorted {
    match order.last() {
      Some(j) if (points[j].x - points[i].x).abs() < tolerance &&
        (points[j].y - points[i].y).abs() < tolerance => ()
      _ => order.push(i)
    }
  }
  let cross = (o : Int32, a : Int32, b : Int32) => {
    (points[a].x - points[o].x) * (points[b].y - points[o].y) -
    (points[a].y - points[o].y) * (points[b].x - points[o].x)
  }
  let lower : Array[Int32] = []
  for p in order {
    while lower.length() >= 2 &&
          cross(lower[lower.length() - 2], lower[lower.length() - 1], p) <= 0.0 {
      ignore(lower.pop())
    }
    lower.push(p)
  }
  let upper : Array[Int32] = []
  for k in 0..<order.length() {
    let p = order[order.length() - 1 - k]
    while upper.length() >= 2 &&
          cross(upper[upper.length() - 2], upper[upper.length() - 1], p) <= 0.0 {
      ignore(upper.pop())
    }
    upper.push(p)
  }
  ignore(lower.pop())
  ignore(upper.pop())
  let hull = [..lower, ..upper]
  Array::makei(hull.length(), i => (hull[i], hull[(i + 1) % hull.length()]))
}

///|
/// An empty wire (build123d `Wire()`).
pub fn Wire::empty() -> Wire {
  { data: ShapeData::empty(), }
}
