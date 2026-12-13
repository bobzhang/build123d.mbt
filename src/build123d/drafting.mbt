// build123d's drafting.py: Drafting (dimension settings), ArrowHead, Arrow,
// DimensionLine, ExtensionLine and TechnicalDrawing, built from curves,
// arrows and text. Their labels need fonts, so they are not available in
// the WebAssembly build.
//
// Differences from build123d:
// - Paths (build123d's PathDescriptor: an Edge, a Wire or a list of points)
//   are anything implementing `PathDescriptor`: Edge, Wire, Array of
//   VectorLike points or of Vertex, ShapeList[Vertex].
// - A tolerance (float or (plus, minus)) is a `DimensionTolerance`.
// - ExtensionLine's offset (float or VectorLike) is anything implementing
//   `OffsetLike`: a Double, a tuple or a Vector.
// - DimensionLine and ExtensionLine take the sketch to avoid as `sketch?`
//   (there is no builder context to take it from).
// - TechnicalDrawing's `design_date` is an ISO date string (default today,
//   in UTC).

///|
const MM : Double = 1.0

///|
const IN : Double = 25.4

///|
/// The tolerance shown after a measurement: `Symmetric(t)` is "±t",
/// `Asymmetric(plus, minus)` is "+plus -minus" (build123d's float or
/// (float, float) tolerance).
#derive(Eq, Debug)
pub(all) enum DimensionTolerance {
  Symmetric(Double)
  Asymmetric(Double, Double)
}

///|
/// Settings for dimension lines, extension lines and callouts (build123d
/// `Drafting`).
pub struct Drafting {
  /// size of the text in dimension lines and callouts
  font_size : Double
  font : String
  font_style : @enums.FontStyle
  /// arrow head shape
  head_type : @enums.HeadType
  /// arrow head length
  arrow_length : Double
  /// thickness of all lines
  line_width : Double
  /// padding around text
  pad_around_text : Double
  /// measurement unit
  unit : @enums.Units
  /// numbers as decimals or fractions
  number_display : @enums.NumberDisplay
  /// show the units after numbers
  display_units : Bool
  /// decimal places of numbers
  decimal_precision : Int
  /// largest fraction denominator, a power of 2
  fractional_precision : Int
  /// gap between the point measured and the start of an extension line
  extension_gap : Double
}

///|
/// Dimension settings (build123d `Drafting(...)`); `fractional_precision`
/// must be a power of 2.
pub fn Drafting::Drafting(
  font_size? : Double = 5.0,
  font? : String = "Arial",
  font_style? : @enums.FontStyle = Regular,
  head_type? : @enums.HeadType = Curved,
  arrow_length? : Double = 3.0,
  line_width? : Double = 0.5,
  pad_around_text? : Double = 2.0,
  unit? : @enums.Units = MM,
  number_display? : @enums.NumberDisplay = Decimal,
  display_units? : Bool = true,
  decimal_precision? : Int = 2,
  fractional_precision? : Int = 64,
  extension_gap? : Double = 2.0,
) -> Drafting raise {
  if fractional_precision <= 0 ||
    (fractional_precision & (fractional_precision - 1)) != 0 {
    raise @geometry.ValueError(
      "fractional_precision values must be a factor of 2 not \{fractional_precision}",
    )
  }
  {
    font_size,
    font,
    font_style,
    head_type,
    arrow_length,
    line_width,
    pad_around_text,
    unit,
    number_display,
    display_units,
    decimal_precision,
    fractional_precision,
    extension_gap,
  }
}

///|
/// build123d's deprecated name for `Drafting`.
#deprecated("Draft is deprecated; use Drafting instead.")
pub fn draft(
  font_size? : Double = 5.0,
  font? : String = "Arial",
  font_style? : @enums.FontStyle = Regular,
  head_type? : @enums.HeadType = Curved,
  arrow_length? : Double = 3.0,
  line_width? : Double = 0.5,
  pad_around_text? : Double = 2.0,
  unit? : @enums.Units = MM,
  number_display? : @enums.NumberDisplay = Decimal,
  display_units? : Bool = true,
  decimal_precision? : Int = 2,
  fractional_precision? : Int = 64,
  extension_gap? : Double = 2.0,
) -> Drafting raise {
  Drafting(
    font_size~,
    font~,
    font_style~,
    head_type~,
    arrow_length~,
    line_width~,
    pad_around_text~,
    unit~,
    number_display~,
    display_units~,
    decimal_precision~,
    fractional_precision~,
    extension_gap~,
  )
}

///|
/// Are metric units being used?
pub fn Drafting::is_metric(self : Drafting) -> Bool {
  self.unit is (MM | CM | M | MC)
}

///|
/// Round to `decimal_precision` places, without a decimal point when that
/// is 0 or less.
fn Drafting::round_to_str(self : Drafting, number : Double) -> String {
  let p = self.decimal_precision
  if p > 0 {
    @geometry.py_format_f(@geometry.py_round(number, p), p)
  } else {
    @geometry.py_round(number, p).round().to_int64().to_string()
  }
}

///|
fn gcd(a : Int, b : Int) -> Int {
  if b == 0 {
    a.abs()
  } else {
    gcd(b, a % b)
  }
}

///|
/// A measurement as text in the drawing's units, with an optional
/// tolerance (build123d `Drafting._number_with_units`). `display_units`
/// overrides the setting; by default units are shown unless there is a
/// tolerance (which then carries them).
pub fn Drafting::number_with_units(
  self : Drafting,
  number : Double,
  tolerance? : DimensionTolerance,
  display_units? : Bool,
) -> String {
  let qualified_display_units = match (display_units, tolerance) {
    (Some(d), _) => d
    (None, None) => self.display_units
    (None, Some(_)) => false
  }
  let unit_str = if qualified_display_units {
    if self.is_metric() {
      "mm"
    } else {
      "\""
    }
  } else {
    ""
  }
  let tolerance_str = match tolerance {
    None => ""
    Some(Symmetric(t)) => " ±\{self.number_with_units(t)}"
    Some(Asymmetric(plus, minus)) =>
      " +\{self.number_with_units(plus, display_units=false)} -\{self.number_with_units(minus)}"
  }
  if self.is_metric() || self.number_display == Decimal {
    let unit = if self.is_metric() { MM } else { IN }
    let measurement = self.round_to_str(number / unit)
    return "\{measurement}\{unit_str}\{tolerance_str}"
  }
  let precision = self.fractional_precision
  let mut whole_part = (number / IN).floor()
  let mut numerator = @geometry.py_round(
      (number / IN - whole_part) * precision.to_double(),
      0,
    ).to_int()
  if numerator == precision {
    // the fraction rounded up to a whole inch: carry it over
    whole_part += 1.0
    numerator = 0
  }
  let divisor = gcd(numerator, precision)
  let denominator = precision / divisor
  numerator = numerator / divisor
  let whole = whole_part.to_int64()
  if numerator == 0 {
    "\{whole}\{unit_str}\{tolerance_str}"
  } else if whole == 0L {
    "\{numerator}/\{denominator}\{unit_str}\{tolerance_str}"
  } else {
    "\{whole} \{numerator}/\{denominator}\{unit_str}\{tolerance_str}"
  }
}

// ---------------------------------------------------------------------------
// Paths

///|
/// What a path was given as: a curve (Edge or Wire) or points.
pub(all) enum PathInput {
  PathCurve(@topology.Shape)
  PathPoints(Array[@geometry.Vector])
}

///|
/// build123d's PathDescriptor: a path given as an Edge, a Wire or a list
/// of points.
pub(open) trait PathDescriptor {
  path_input(Self) -> PathInput raise
}

///|
pub impl PathDescriptor for @topology.Edge with path_input(self) {
  PathCurve(Edge(self))
}

///|
pub impl PathDescriptor for @topology.Wire with path_input(self) {
  PathCurve(Wire(self))
}

///|
pub impl PathDescriptor for @topology.Shape with path_input(self) {
  PathCurve(self)
}

///|
pub impl[P : VectorLike] PathDescriptor for Array[P] with path_input(self) {
  PathPoints(vectors(self))
}

///|
pub impl PathDescriptor for @topology.ShapeList[@topology.Vertex] with path_input(
  self,
) {
  PathPoints(self.to_array().map(p => p.center()))
}

///|
/// An Edge or a Wire.
priv enum Path1 {
  PE(@topology.Edge)
  PW(@topology.Wire)
}

///|
fn Path1::of_shape(s : @topology.Shape) -> Path1 raise {
  match s {
    Edge(e) => PE(e)
    Wire(w) => PW(w)
    _ => raise @geometry.ValueError("Unsupported patch descriptor")
  }
}

///|
/// build123d `Drafting._process_path`.
fn process_path(input : PathInput) -> Path1 raise {
  match input {
    PathCurve(s) => Path1::of_shape(s)
    PathPoints(pts) =>
      if pts.length() == 2 {
        PE(@topology.Edge::make_line(pts[0], pts[1]))
      } else {
        PW(@topology.Wire::make_polygon(pts, close=false))
      }
  }
}

///|
fn Path1::as_any(self : Path1) -> &@topology.AnyShape {
  match self {
    PE(e) => (e : &@topology.AnyShape)
    PW(w) => (w : &@topology.AnyShape)
  }
}

///|
fn Path1::length(self : Path1) -> Double {
  match self {
    PE(e) => e.length()
    PW(w) => w.length()
  }
}

///|
fn Path1::position_at(self : Path1, u : Double) -> @geometry.Vector raise {
  match self {
    PE(e) => e.position_at(u)
    PW(w) => w.position_at(u)
  }
}

///|
fn Path1::tangent_at(self : Path1, u : Double) -> @geometry.Vector raise {
  match self {
    PE(e) => e.tangent_at(position=u)
    PW(w) => w.tangent_at(position=u)
  }
}

///|
fn Path1::tangent_angle_at(self : Path1, u : Double) -> Double raise {
  match self {
    PE(e) => e.tangent_angle_at(location_param=u)
    PW(w) => w.tangent_angle_at(location_param=u)
  }
}

///|
fn Path1::trim(self : Path1, start : Double, end : Double) -> Path1 raise {
  match self {
    PE(e) => PE(e.trim(start, end))
    PW(w) => PW(w.trim(start, end))
  }
}

///|
fn Path1::perpendicular_line(
  self : Path1,
  length : Double,
  u : Double,
) -> @topology.Edge raise {
  match self {
    PE(e) => e.perpendicular_line(length, u)
    PW(w) => w.perpendicular_line(length, u)
  }
}

///|
fn Path1::offset_2d(
  self : Path1,
  distance : Double,
  side : @enums.Side,
) -> Path1 raise {
  let result = match self {
    PE(e) => e.offset_2d(distance, side~, closed=false)
    PW(w) => w.offset_2d(distance, side~, closed=false)
  }
  Path1::of_shape(result)
}

///|
fn Path1::edges(self : Path1) -> Array[@topology.Edge] raise {
  match self {
    PE(e) => [e]
    PW(w) => w.edges().to_array()
  }
}

///|
/// The label text: `label`, the arc's angle when `label_angle`, or the
/// length (build123d `Drafting._label_to_str`).
fn Drafting::label_to_str_path(
  self : Drafting,
  label : String?,
  line_wire : Path1,
  label_angle : Bool,
  tolerance : DimensionTolerance?,
) -> String raise {
  let line_length = line_wire.length()
  match label {
    Some(l) => l
    None =>
      if label_angle {
        let arc_edges = line_wire
          .edges()
          .filter(e => e.geom_type() == @enums.GeomType::Circle)
        if arc_edges.is_empty() {
          raise @geometry.ValueError(
            "label_angle requested but the path is not part of a circle",
          )
        }
        let arc_size = 360.0 * line_length /
          (2.0 * @math.PI * arc_edges[0].radius())
        "\{self.round_to_str(arc_size)}°"
      } else {
        self.number_with_units(line_length, tolerance?)
      }
  }
}

///|
/// The text labelling a path: `label` if given, else the size of the arc in
/// degrees when `label_angle`, else the path's length in the drawing's
/// units (build123d `Drafting._label_to_str`).
pub fn[P : PathDescriptor] Drafting::label_to_str(
  self : Drafting,
  label : String?,
  line_wire : P,
  label_angle : Bool,
  tolerance : DimensionTolerance?,
) -> String raise {
  self.label_to_str_path(
    label,
    process_path(line_wire.path_input()),
    label_angle,
    tolerance,
  )
}

///|
/// Where to place an object on a path in the XY plane (build123d
/// `Drafting._sketch_location`).
fn sketch_location(
  path : Path1,
  u_value : Double,
  flip? : Bool = false,
) -> @geometry.Location raise {
  let angle = path.tangent_angle_at(u_value) + (if flip { 180.0 } else { 0.0 })
  @geometry.Location::from_axis_angle(path.position_at(u_value), angle)
}

// ---------------------------------------------------------------------------
// Arrows

///|
fn arrow_head_sketch(size : Double, head_type : @enums.HeadType) -> Sketch raise {
  match head_type {
    Curved => {
      let side = TangentArc((0.0, 0.0), (-size, size / 3.0), tangent=(
          -size,
          size / 6.0,
        )).as_edge()
      let line = @topology.Edge::make_line(
        side.position_at(1.0),
        v3(-7.0 * size / 8.0, 0, 0),
      )
      let xz = @geometry.Plane::xz()
      make_face([side, line, side.mirror(mirror_plane=xz), line.mirror(mirror_plane=xz)])
    }
    Straight =>
      Polygon([(-size, size / 3.0), (-size, -size / 3.0), (0.0, 0.0)], align=None).sketch()
    Filleted => {
      let curved = arrow_head_sketch(size, Curved)
      let corners = curved
        .vertices()
        .filter_by_position(@geometry.Axis::x(), -2.0 * size, -size / 5.0)
      fillet_vertices(curved, size / 20.0, corners.to_array())
    }
  }
}

///|
/// An arrow head `size` long from tip to tail, its tip at the origin
/// pointing along +x before `rotation` (degrees about z).
pub fn ArrowHead::ArrowHead(
  size : Double,
  head_type? : @enums.HeadType = Curved,
  rotation? : Double = 0.0,
) -> ArrowHead raise {
  { base: sketch_object(arrow_head_sketch(size, head_type), rotation, None) }
}

///|
/// An arrow along `shaft_path` (an Edge or Wire): a shaft `shaft_width`
/// wide with a head `arrow_size` long at its start (or end, when
/// `head_at_start` is false).
pub fn[P : PathDescriptor] Arrow::Arrow(
  arrow_size : Double,
  shaft_path : P,
  shaft_width : Double,
  head_at_start? : Bool = true,
  head_type? : @enums.HeadType = Curved,
) -> Arrow raise {
  let path = process_path(shaft_path.path_input())
  let arrow = make_arrow(arrow_size, path, shaft_width, head_at_start, head_type)
  { base: sketch_object(arrow, 0.0, None) }
}

///|
fn make_arrow(
  arrow_size : Double,
  path : Path1,
  shaft_width : Double,
  head_at_start : Bool,
  head_type : @enums.HeadType,
) -> Sketch raise {
  let angle = if head_at_start {
    path.tangent_angle_at(0.0) + 180.0
  } else {
    path.tangent_angle_at(1.0)
  }
  // Create the arrow head
  let tip = path.position_at(if head_at_start { 0.0 } else { 1.0 })
  let arrow_head = ArrowHead(arrow_size, rotation=angle, head_type~).moved(
    @geometry.Location::new(position=tip),
  )
  // Trim the path so the tip of the arrow isn't lost
  let trim_amount = arrow_size / 2.0 / path.length()
  let shaft_path = if head_at_start {
    path.trim(trim_amount, 1.0)
  } else {
    path.trim(0.0, 1.0 - trim_amount)
  }
  // A perpendicular line swept along the path makes the shaft
  let shaft_pen = shaft_path.perpendicular_line(shaft_width, 0.0)
  let shaft = sweep([shaft_pen], shaft_path.as_any()).sketch()
  // fused as free faces: with the shaft still in its shell the kernel's
  // clean leaves the head and shaft as two faces
  let shaft_faces = shaft.faces().to_array().map(f => (f : &@topology.AnyShape))
  let fused = arrow_head.fuse(shaft_faces)
  Sketch::from_shape(fused.clean().as_shape())
}

// ---------------------------------------------------------------------------
// Dimension lines

///|
/// The faces of a sketch's intersection with `other`, by total area.
fn common_area(a : Sketch, other : &@topology.AnyShape) -> Double raise {
  let common = a.intersect(other) catch { _ => return 0.0 }
  common.faces().to_array().fold(init=0.0, (sum, f) => sum + f.area())
}

///|
/// The dimension line along `path`, its label and its length.
fn make_dimension_line(
  path : Path1,
  draft : Drafting,
  sketch : Sketch?,
  label : String?,
  arrows : (Bool, Bool),
  tolerance : DimensionTolerance?,
  label_angle : Bool,
) -> (Sketch, Double, String) raise {
  let path_length = path.length()
  // Generate the label
  let label_str = draft.label_to_str_path(label, path, label_angle, tolerance)
  let label_shape = Text(
    label_str,
    draft.font_size,
    font=draft.font,
    font_style=draft.font_style,
    align=(Center, Center),
  )
  let label_length = label_shape.bounding_box().size.x
  // Calculate the arrow shaft length for up to three types
  let arrow_count = (if arrows.0 { 1 } else { 0 }) + (if arrows.1 { 1 } else { 0 })
  if arrow_count == 0 {
    raise @geometry.ValueError("No output - no arrows selected")
  }
  let mut shaft_length = (path_length - label_length) / 2.0 -
    draft.pad_around_text
  let shaft_pair = if label_length + arrow_count.to_double() * draft.arrow_length <
    path_length &&
    shaft_length > draft.arrow_length / 2.0 {
    [
      path.trim(0.0, shaft_length / path_length),
      path.trim(1.0 - shaft_length / path_length, 1.0),
    ]
  } else {
    shaft_length = 2.0 * draft.arrow_length
    let start = path.position_at(0.0)
    let end = path.position_at(1.0)
    [
      PE(
        @topology.Edge::make_line(
          start,
          start - path.tangent_at(0.0).multiply(2.0 * draft.arrow_length),
        ),
      ),
      PE(
        @topology.Edge::make_line(
          end + path.tangent_at(1.0).multiply(2.0 * draft.arrow_length),
          end,
        ),
      ),
    ]
  }
  let arrow_shapes = []
  for i, shaft in shaft_pair {
    let u = i.to_double()
    let flip_head = (shaft.position_at(u) != path.position_at(u)) == (i == 1)
    arrow_shapes.push(
      make_arrow(draft.arrow_length, shaft, draft.line_width, flip_head, draft.head_type),
    )
  }
  // The possible places for the label
  let overage = shaft_length + draft.pad_around_text + label_length / 2.0
  let label_u_values = [
    0.5,
    -overage / path_length,
    1.0 + overage / path_length,
  ]
  let mut best : (Sketch, Double)? = None
  for u_value in label_u_values {
    let selected : Array[&@topology.AnyShape] = []
    if arrows.0 {
      selected.push(arrow_shapes[0])
    }
    if arrows.1 {
      selected.push(arrow_shapes[1])
    }
    let mut d_line = Sketch(selected)
    let flip_label = path
      .tangent_at(u_value)
      .get_angle(@geometry.Vector::new(1, 0, 0)) >=
      180.0
    let loc = sketch_location(path, u_value, flip=flip_label)
    let placed_label = label_shape.located(loc)
    let self_intersection_area = common_area(d_line, placed_label)
    d_line = d_line.add(placed_label)
    let bbox_size = d_line.bounding_box().diagonal()
    // Minimize size while avoiding intersections
    let sketch_overlap = match sketch {
      None => 0.0
      Some(s) => common_area(d_line, s)
    }
    let overlap = sketch_overlap + self_intersection_area
    let score = (d_line.area() - 10.0 * overlap) / bbox_size
    // the last of equally good options wins, as with Python's stable sort
    match best {
      Some((_, best_score)) if score < best_score => ()
      _ => best = Some((d_line, score))
    }
  }
  guard best is Some((d_line, _)) else {
    raise @geometry.ValueError("No dimension line")
  }
  (d_line, path_length, label_str)
}

///|
/// A dimension line along `path` with arrows at its ends and its length (or
/// `label`) as text (build123d `DimensionLine`): typically used for inside
/// dimensions. The arrows and label go inside the path when they fit, else
/// outside. `path` is an Edge, a Wire or two points. The label is placed to
/// avoid overlapping `sketch`. `tolerance` is shown after the length;
/// `label_angle` shows the size of the circular arc in degrees instead.
pub fn[P : PathDescriptor] DimensionLine::DimensionLine(
  path : P,
  draft : Drafting,
  sketch? : Sketch,
  label? : String,
  arrows? : (Bool, Bool) = (true, true),
  tolerance? : DimensionTolerance,
  label_angle? : Bool = false,
) -> DimensionLine raise {
  let input = path.path_input()
  if input is PathPoints(pts) && pts.length() > 2 {
    raise @geometry.ValueError("Only two points are allowed for dimension lines")
  }
  let (d_line, dimension, label_str) = make_dimension_line(
    process_path(input),
    draft,
    sketch,
    label,
    arrows,
    tolerance,
    label_angle,
  )
  { base: sketch_object(d_line, 0.0, None), dimension, label_str }
}

///|
/// An extension line's offset: a signed distance (positive to the right of
/// the border's direction) or a displacement in the XY plane.
pub(all) enum DimensionOffset {
  Distance(Double)
  Displacement(@geometry.Vector)
}

///|
/// Values usable as an ExtensionLine offset: Double, (x, y), (x, y, z),
/// Vector.
pub(open) trait OffsetLike {
  to_offset(Self) -> DimensionOffset
}

///|
pub impl OffsetLike for Double with to_offset(self) {
  Distance(self)
}

///|
pub impl OffsetLike for DimensionOffset with to_offset(self) {
  self
}

///|
pub impl OffsetLike for @geometry.Vector with to_offset(self) {
  Displacement(self)
}

///|
pub impl OffsetLike for (Double, Double) with to_offset(self) {
  Displacement(VectorLike::to_vector(self))
}

///|
pub impl OffsetLike for (Double, Double, Double) with to_offset(self) {
  Displacement(VectorLike::to_vector(self))
}

///|
/// Angular tolerance for an offset vector perpendicular to the dimension
/// line: sin(1°) as a dot product of unit vectors.
let offset_angular_dot_tol : Double = @math.sin(1.0 * @math.PI / 180.0)

///|
/// A dimension line set off from `border` with extension lines back to it
/// (build123d `ExtensionLine`): typically used for outside dimensions.
/// `offset` is a signed distance (its sign picks the side) or a displacement
/// vector in the XY plane, perpendicular to the dimension line. With
/// `measurement_direction` the extent of the border along it is measured;
/// with a vector offset and no direction, the extent perpendicular to the
/// offset.
pub fn[P : PathDescriptor, O : OffsetLike] ExtensionLine::ExtensionLine(
  border : P,
  offset : O,
  draft : Drafting,
  sketch? : Sketch,
  label? : String,
  arrows? : (Bool, Bool) = (true, true),
  tolerance? : DimensionTolerance,
  label_angle? : Bool = false,
  measurement_direction? : @geometry.Vector,
) -> ExtensionLine raise {
  let tol = @geometry.tolerance
  let v = @geometry.Vector::new
  let offset_vector = match offset.to_offset() {
    Distance(d) => {
      if d == 0.0 {
        raise @geometry.ValueError(
          "A dimension line should be used if offset is 0",
        )
      }
      None
    }
    Displacement(o) => {
      if o.length() < tol {
        raise @geometry.ValueError("offset vector must be non-zero")
      }
      if o.z.abs() > tol {
        raise @geometry.ValueError(
          "offset vector must lie in the drawing (XY) plane",
        )
      }
      Some(v(o.x, o.y, 0))
    }
  }
  let object_to_measure = process_path(border.path_input())
  if object_to_measure.position_at(0.0) == object_to_measure.position_at(1.0) {
    raise @geometry.ValueError(
      "Start and end points of border must be different.",
    )
  }
  let measurement_direction = match measurement_direction {
    Some(d) => {
      if d.length() < tol {
        raise @geometry.ValueError("measurement_direction must be non-zero")
      }
      if d.z.abs() > tol {
        raise @geometry.ValueError(
          "measurement_direction must lie in the drawing (XY) plane",
        )
      }
      Some(v(d.x, d.y, 0))
    }
    // the dimension line runs perpendicular to the offset: offset × Z
    None => offset_vector.map(o => o.cross(v(0, 0, 1)))
  }
  let object_to_dimension = match measurement_direction {
    Some(direction) => {
      let start = object_to_measure.position_at(0.0)
      let span = object_to_measure.position_at(1.0) - start
      let extent_along_wire = span.project_to_line(direction)
      if extent_along_wire.length() < tol {
        raise @geometry.ValueError(
          "border has no extent along the measurement direction; the dimension would be degenerate",
        )
      }
      PE(@topology.Edge::make_line(start, start + extent_along_wire))
    }
    None => object_to_measure
  }
  let signed_offset = match (offset.to_offset(), offset_vector) {
    (Distance(d), _) => d
    (_, Some(o)) => {
      // reduce the vector to a signed distance: its sign against the
      // in-plane right normal (path direction × Z) picks the side
      let path_direction = (
        object_to_dimension.position_at(1.0) -
        object_to_dimension.position_at(0.0)
      ).normalized()
      let along_line = o.normalized().dot(path_direction)
      if along_line.abs() > offset_angular_dot_tol {
        raise @geometry.ValueError(
          "offset vector must be perpendicular to the dimension line (when measurement_direction is given, perpendicular to it)",
        )
      }
      let right_normal = path_direction.cross(v(0, 0, 1))
      let side_dot = o.dot(right_normal)
      if side_dot < 0.0 || (side_dot == 0.0 && (1.0 / side_dot) < 0.0) {
        -o.length()
      } else {
        o.length()
      }
    }
    _ => abort("unreachable")
  }
  let dimension_side : @enums.Side = if signed_offset < 0.0 { Left } else { Right }
  let dimension_path = object_to_dimension.offset_2d(
    signed_offset,
    dimension_side,
  )
  let dimension_label_str = match label {
    Some(l) => l
    None =>
      draft.label_to_str_path(
        None,
        object_to_dimension,
        label_angle,
        tolerance,
      )
  }
  let mut extension_lines = [0.0, 1.0].map(e => @topology.Edge::make_line(
    object_to_measure.position_at(e),
    dimension_path.position_at(e),
  ))
  // If the dimension path was created backwards, flip the extension lines
  if (extension_lines[0].length() - signed_offset.abs()).abs() > 1.0e-4 {
    extension_lines = [0.0, 1.0].map(e => @topology.Edge::make_line(
      object_to_measure.position_at(e),
      dimension_path.position_at(1.0 - e),
    ))
  }
  // Move the extension lines away from the object
  extension_lines = extension_lines.map(line => line.moved(
    @geometry.Location::new(
      position=line.tangent_at(position=0.0).multiply(draft.extension_gap),
    ),
  ))
  // Build the extension line sketch
  let e_lines : Array[&@topology.AnyShape] = []
  for extension_line in extension_lines {
    let line_pen = extension_line.perpendicular_line(draft.line_width, 0.0)
    let e_line_shape = sweep([line_pen], extension_line).sketch()
    e_lines.push(e_line_shape)
  }
  let (d_line, dimension, label_str) = make_dimension_line(
    dimension_path,
    draft,
    sketch,
    Some(dimension_label_str),
    arrows,
    tolerance,
    label_angle,
  )
  for f in d_line.faces() {
    e_lines.push(f)
  }
  let e_line_sketch = Sketch(e_lines)
  { base: sketch_object(e_line_sketch, 0.0, None), dimension, label_str }
}

// ---------------------------------------------------------------------------
// Technical drawing

///|
/// The page's width and height (build123d `TechnicalDrawing.page_sizes`).
pub fn page_dimensions(page_size : @enums.PageSize) -> (Double, Double) {
  match page_size {
    A0 => (1189.0 * MM, 841.0 * MM)
    A1 => (841.0 * MM, 594.0 * MM)
    A2 => (594.0 * MM, 420.0 * MM)
    A3 => (420.0 * MM, 297.0 * MM)
    A4 => (297.0 * MM, 210.0 * MM)
    A5 => (210.0 * MM, 148.5 * MM)
    A6 => (148.5 * MM, 105.0 * MM)
    A7 => (105.0 * MM, 74.0 * MM)
    A8 => (74.0 * MM, 52.0 * MM)
    A9 => (52.0 * MM, 37.0 * MM)
    A10 => (37.0 * MM, 26.0 * MM)
    Letter => (11.0 * IN, 8.5 * IN)
    Legal => (14.0 * IN, 8.5 * IN)
    Ledger => (17.0 * IN, 11.0 * IN)
  }
}

///|
/// Today's date (UTC) as YYYY-MM-DD.
fn today_iso() -> String {
  let days = (@env.now() / 86400000UL).reinterpret_as_int64()
  // days since 1970-01-01 to a civil date (H. Hinnant's algorithm)
  let z = days + 719468L
  let era = (if z >= 0L { z } else { z - 146096L }) / 146097L
  let doe = z - era * 146097L
  let yoe = (doe - doe / 1460L + doe / 36524L - doe / 146096L) / 365L
  let doy = doe - (365L * yoe + yoe / 4L - yoe / 100L)
  let mp = (5L * doy + 2L) / 153L
  let d = doy - (153L * mp + 2L) / 5L + 1L
  let m = if mp < 10L { mp + 3L } else { mp - 9L }
  let y = yoe + era * 400L + (if m <= 2L { 1L } else { 0L })
  let pad = (n : Int64) => if n < 10L { "0\{n}" } else { "\{n}" }
  "\{y}-\{pad(m)}-\{pad(d)}"
}

///|
fn page_text(
  txt : String,
  size : Double,
  align? : (@enums.Align, @enums.Align),
) -> Sketch raise {
  Sketch::from_shape(
    @topology.Compound::make_text(txt, size, align?).as_shape(),
  )
}

///|
/// The border of a technical drawing: a frame with grid references and a
/// title block (build123d `TechnicalDrawing`). `design_date` is an ISO date
/// (default today, UTC); `drawing_scale` shows as 1:value.
pub fn TechnicalDrawing::TechnicalDrawing(
  designed_by? : String = "build123d",
  design_date? : String,
  page_size? : @enums.PageSize = A4,
  title? : String = "Title",
  sub_title? : String = "Sub Title",
  drawing_number? : String = "B3D-1",
  sheet_number? : Int,
  drawing_scale? : Double = 1.0,
  nominal_text_size? : Double = 10.0,
  line_width? : Double = 0.5,
) -> TechnicalDrawing raise {
  let design_date = match design_date {
    Some(d) => d
    None => today_iso()
  }
  let margin = 5.0 * MM
  let v = @geometry.Vector::new
  let page_dim = page_dimensions(page_size)
  // Frame
  let frame_width = page_dim.0 - 2.0 * margin - 2.0 * nominal_text_size
  let frame_height = 2.0 * frame_width / 3.0
  let frame_wire = @topology.Wire::make_polygon([
    v(-frame_width / 2.0, frame_height / 2.0, 0),
    v(frame_width / 2.0, frame_height / 2.0, 0),
    v(frame_width / 2.0, -frame_height / 2.0, 0),
    v(-frame_width / 2.0, -frame_height / 2.0, 0),
  ])
  let frame = trace([frame_wire], line_width~)
  // Ticks
  let tick_lines : Array[&@topology.AnyShape] = []
  for i in 0..<20 {
    if i is (0 | 6 | 10 | 16) {
      continue // corners
    }
    let u_value = i.to_double() / 20.0
    let pos = frame_wire.position_at(u_value)
    let direction = v(nominal_text_size, 0, 0).rotate(
      @geometry.Axis::z(),
      frame_wire.tangent_angle_at(location_param=u_value) + 90.0,
    )
    tick_lines.push(@topology.Edge::make_line(pos, pos + direction))
  }
  let ticks = trace(tick_lines, line_width~)
  // Numbers
  let mut grid_labels = Sketch([])
  let y_centers = [-3.0 / 8.0, -1.0 / 8.0, 1.0 / 8.0, 3.0 / 8.0]
  for label in 0..<4 {
    for x_index in [-0.5, 0.5] {
      let place = Pos(
        x=x_index * (frame_width + 1.5 * nominal_text_size),
        y=y_centers[label] * frame_height,
      )
      grid_labels = grid_labels.add(
        page_text("\{label + 1}", nominal_text_size).at(place),
      )
    }
  }
  // Letters
  let x_centers = [-5.0, -3.0, -1.0, 1.0, 3.0, 5.0].map(x => x / 12.0)
  for i, grid_label in ["F", "E", "D", "C", "B", "A"] {
    for y_index in [-0.5, 0.5] {
      let place = Pos(
        x=x_centers[i] * frame_width,
        y=y_index * (frame_height + 1.5 * nominal_text_size),
      )
      grid_labels = grid_labels.add(
        page_text(grid_label, nominal_text_size).at(place),
      )
    }
  }
  // Text box frame
  let frame_edges = frame_wire.edges()
  let bf_pnt1 = frame_edges.sort_by(@geometry.Axis::y())[0].position_at(0.5)
  let bf_pnt2 = frame_edges.sort_by(@geometry.Axis::x())[-1].position_at(0.75)
  let box_frame_wire = @topology.Wire::make_polygon(
    [bf_pnt1, v(bf_pnt1.x, bf_pnt2.y, 0), bf_pnt2],
    close=false,
  )
  let left = box_frame_wire.edges().sort_by(@geometry.Axis::x())[0]
  let bf_pnt3 = left.position_at(1.0 / 3.0)
  let bf_pnt4 = left.position_at(2.0 / 3.0)
  let mut box_frame_curve = Curve([box_frame_wire]).fuse([
    @topology.Edge::make_line(bf_pnt3, v(bf_pnt2.x, bf_pnt3.y, 0)),
  ])
  box_frame_curve = box_frame_curve.fuse([
    @topology.Edge::make_line(bf_pnt4, v(bf_pnt2.x, bf_pnt4.y, 0)),
  ])
  let top = box_frame_curve.edges().sort_by(@geometry.Axis::y())[-1]
  let bf_pnt5 = top.position_at(1.0 / 3.0)
  let bf_pnt6 = top.position_at(2.0 / 3.0)
  box_frame_curve = box_frame_curve.fuse([
    @topology.Edge::make_line(bf_pnt5, v(bf_pnt5.x, bf_pnt1.y, 0)),
  ])
  let start = v(bf_pnt6.x, bf_pnt1.y, 0)
  box_frame_curve = box_frame_curve.fuse([
    @topology.Edge::make_line(
      start,
      start + v(0, (bf_pnt2.y - bf_pnt1.y) / 3.0, 0),
    ),
  ])
  let box_frame = trace([box_frame_curve], line_width~)
  // Text
  let t_base_line1 = @topology.Edge::make_line(
    bf_pnt1,
    v(bf_pnt1.x, bf_pnt2.y, 0),
  ).moved(@geometry.Location::pos(x=nominal_text_size / 5.0))
  let t_base_line2 = t_base_line1.moved(
    @geometry.Location::pos(x=frame_width / 6.0),
  )
  let t_base_line3 = t_base_line1.moved(
    @geometry.Location::pos(x=2.0 * frame_width / 6.0),
  )
  let mut labels = Sketch([])
  let small = nominal_text_size / 3.0
  let medium = nominal_text_size / 2.0
  let entries : Array[(@topology.Edge, Double, String, Double)] = [
    (t_base_line1, 11.0 / 12.0, "DESIGNED BY:", small),
    (t_base_line1, 9.0 / 12.0, designed_by, medium),
    (t_base_line1, 7.0 / 12.0, "DATE:", small),
    (t_base_line1, 5.0 / 12.0, design_date, medium),
    (t_base_line1, 3.0 / 12.0, "SCALE:", small),
    (t_base_line1, 1.0 / 12.0, "1:" + @geometry.py_repr(drawing_scale), medium),
    (t_base_line2, 10.0 / 12.0, title, nominal_text_size),
    (t_base_line2, 6.0 / 12.0, sub_title, nominal_text_size),
    (t_base_line2, 3.0 / 12.0, "DRAWING NUMBER:", small),
    (t_base_line2, 1.0 / 12.0, drawing_number, medium),
    (t_base_line3, 3.0 / 12.0, "SHEET:", small),
  ]
  if sheet_number is Some(n) {
    entries.push((t_base_line3, 1.0 / 12.0, "\{n}", medium))
  }
  for entry in entries {
    let (base_line, u, txt, size) = entry
    let text = page_text(txt, size, align=(Min, Center))
    if !text.is_empty() {
      labels = labels.add(text.at(Pos::of(base_line.position_at(u))))
    }
  }
  let technical_drawing = Sketch([frame, ticks, grid_labels, box_frame, labels])
  { base: sketch_object(technical_drawing, 0.0, None) }
}
