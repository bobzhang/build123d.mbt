// build123d's ExportSVG (exporters.py): 2D shapes as an SVG document, with
// the path data svgpathtools would write and the layout of Python's
// ElementTree.
//
// API differences: colours are `Color?` given as optional arguments, so an
// omitted colour inherits (build123d's INHERIT_COLOR) and `None` is no
// colour; ColorIndex/RGB legacy colours are not taken. `add_shape` takes one
// shape and `add_shapes` several. Non-planar points are counted
// (`non_planar_point_count`) rather than warned about.

// ---------------------------------------------------------------------------
// A small ElementTree

///|
priv struct XmlElement {
  tag : String
  attrs : Array[(String, String)]
  children : Array[XmlElement]
}

///|
fn XmlElement::new(tag : String, attrs : Array[(String, String)]) -> XmlElement {
  { tag, attrs, children: [], }
}

///|
fn XmlElement::get(self : XmlElement, name : String) -> String? {
  for a in self.attrs {
    if a.0 == name {
      return Some(a.1)
    }
  }
  None
}

///|
/// ElementTree's Element.set: replace in place, else append.
fn XmlElement::set(self : XmlElement, name : String, value : String) -> Unit {
  for i, a in self.attrs {
    if a.0 == name {
      self.attrs[i] = (name, value)
      return
    }
  }
  self.attrs.push((name, value))
}

///|
fn escape_attrib(s : String) -> String {
  let out = StringBuilder()
  for ch in s {
    match ch {
      '&' => out.write_string("&amp;")
      '<' => out.write_string("&lt;")
      '>' => out.write_string("&gt;")
      '"' => out.write_string("&quot;")
      '\r' => out.write_string("&#13;")
      '\n' => out.write_string("&#10;")
      '\t' => out.write_string("&#09;")
      c => out.write_char(c)
    }
  }
  out.to_string()
}

///|
/// Serialised as ElementTree writes it after `ET.indent(tree, "  ")`.
fn XmlElement::write_to(
  self : XmlElement,
  out : StringBuilder,
  level : Int32,
) -> Unit {
  out.write_string("<" + self.tag)
  for a in self.attrs {
    out.write_string(" \{a.0}=\"\{escape_attrib(a.1)}\"")
  }
  if self.children.is_empty() {
    out.write_string(" />")
    return
  }
  out.write_string(">")
  for child in self.children {
    out.write_string("\n" + "  ".repeat(level + 1))
    child.write_to(out, level + 1)
  }
  out.write_string("\n" + "  ".repeat(level) + "</\{self.tag}>")
}

// ---------------------------------------------------------------------------
// svgpathtools path segments

///|
priv enum PathSegment {
  Line(Double, Double, Double, Double)
  Quadratic(Array[Double]) // start, control, end (x, y each)
  Cubic(Array[Double]) // start, control1, control2, end
  Arc(Double, Double, Double, Double, Double, Bool, Bool, Double, Double) // start, rx, ry, rotation, large, sweep, end
}

///|
fn PathSegment::start(self : PathSegment) -> (Double, Double) {
  match self {
    Line(x, y, _, _) => (x, y)
    Quadratic(p) | Cubic(p) => (p[0], p[1])
    Arc(x, y, _, _, _, _, _, _, _) => (x, y)
  }
}

///|
fn PathSegment::end(self : PathSegment) -> (Double, Double) {
  match self {
    Line(_, _, x, y) => (x, y)
    Quadratic(p) | Cubic(p) => (p[p.length() - 2], p[p.length() - 1])
    Arc(_, _, _, _, _, _, _, x, y) => (x, y)
  }
}

///|
/// svgpathtools' Arc: radii too small to join the ends are scaled up
/// (autoscale_radius, from Arc._parameterize).
fn make_arc(
  start : (Double, Double),
  radius : (Double, Double),
  rotation : Double,
  large_arc : Bool,
  sweep : Bool,
  end : (Double, Double),
) -> PathSegment {
  let (rx, ry) = radius
  let phi = rotation * @math.PI / 180.0
  let (c, s) = (@math.cos(phi), @math.sin(phi))
  // (1 / rot) * (start - end) / 2
  let dx = (start.0 - end.0) / 2.0
  let dy = (start.1 - end.1) / 2.0
  let x1p = c * dx + s * dy
  let y1p = -s * dx + c * dy
  let check = x1p * x1p / (rx * rx) + y1p * y1p / (ry * ry)
  let (rx, ry) = if check > 1.0 {
    (rx * check.sqrt(), ry * check.sqrt())
  } else {
    (rx, ry)
  }
  Arc(start.0, start.1, rx, ry, rotation, large_arc, sweep, end.0, end.1)
}

///|
fn r(x : Double) -> String {
  @geometry.py_repr(x)
}

///|
/// svgpathtools' Path.d(): "M x,y" wherever a segment does not start where
/// the last one ended.
fn path_d(segments : Array[PathSegment]) -> String {
  let parts = []
  let mut current : (Double, Double)? = None
  for seg in segments {
    let start = seg.start()
    let moved = match current {
      Some(p) => p.0 != start.0 || p.1 != start.1
      None => true
    }
    if moved {
      parts.push("M \{r(start.0)},\{r(start.1)}")
    }
    match seg {
      Line(_, _, x, y) => parts.push("L \{r(x)},\{r(y)}")
      Quadratic(p) =>
        parts.push("Q \{r(p[2])},\{r(p[3])} \{r(p[4])},\{r(p[5])}")
      Cubic(p) =>
        parts.push(
          "C \{r(p[2])},\{r(p[3])} \{r(p[4])},\{r(p[5])} \{r(p[6])},\{r(p[7])}",
        )
      Arc(_, _, rx, ry, rot, large, sweep, x, y) => {
        let l = if large { 1 } else { 0 }
        let w = if sweep { 1 } else { 0 }
        parts.push("A \{r(rx)},\{r(ry)} \{r(rot)} \{l},\{w} \{r(x)},\{r(y)}")
      }
    }
    current = Some(seg.end())
  }
  parts.join(" ")
}

// ---------------------------------------------------------------------------
// ExportSVG

///|
priv struct SvgLayer {
  name : String
  fill_color_override : Bool
  line_color_override : Bool
  fill_color : @geometry.Color?
  line_color : @geometry.Color?
  line_weight : Double
  line_type : LineType
  elements : Array[XmlElement]
}

///|
/// SVG export (build123d `ExportSVG`): add shapes to layers, then `write`.
/// Shapes are drawn in their XY plane.
pub struct ExportSVG {
  unit : @enums.MeasureUnit
  scale : Double
  margin : Double
  fit_to_stroke : Bool
  precision : Int32
  dot_length : Double
  priv mut non_planar_point_count : Int32
  priv layers : Array[SvgLayer]
  priv mut bounds : @geometry.BoundBox?
}

///|
/// `ExportSVG(unit, scale, margin, fit_to_stroke, precision, fill_color,
/// line_color, line_weight, line_type, dot_length)`. `unit` must be MM, CM
/// or IN; `dot_length` is in tenths of an inch (see DotLength).
pub fn ExportSVG::new(
  unit~ : @enums.MeasureUnit = MM,
  scale~ : Double = 1.0,
  margin~ : Double = 0.0,
  fit_to_stroke~ : Bool = true,
  precision~ : Int32 = 6,
  fill_color? : @geometry.Color?,
  line_color? : @geometry.Color?,
  line_weight~ : Double = default_line_weight,
  line_type~ : LineType = Continuous,
  dot_length~ : Double = DotLength::InkscapeCompat.value(),
) -> ExportSVG raise {
  if unit_string(unit) is None {
    raise value_error("Invalid unit.  Supported units are mm, cm, in.")
  }
  let svg = {
    unit,
    scale,
    margin,
    fit_to_stroke,
    precision,
    dot_length,
    non_planar_point_count: 0,
    layers: [],
    bounds: None,
  }
  svg.add_layer("", fill_color?, line_color?, line_weight~, line_type~)
}

///|
fn unit_string(unit : @enums.MeasureUnit) -> String? {
  match unit {
    MM => Some("mm")
    CM => Some("cm")
    IN => Some("in")
    _ => None
  }
}

///|
/// Points found off the XY plane by the last `add_shape`.
pub fn ExportSVG::non_planar_point_count(self : ExportSVG) -> Int32 {
  self.non_planar_point_count
}

///|
/// Add a layer (build123d `ExportSVG.add_layer`). An omitted colour
/// inherits: faces are filled with their own colour (else not at all), and
/// lines take their shape's colour (else black); `None` is no colour.
pub fn ExportSVG::add_layer(
  self : ExportSVG,
  name : String,
  fill_color? : @geometry.Color?,
  line_color? : @geometry.Color?,
  line_weight~ : Double = default_line_weight,
  line_type~ : LineType = Continuous,
) -> ExportSVG raise {
  if self.layers.iter().any(l => l.name == name) {
    raise value_error("Duplicate layer name '\{name}'.")
  }
  self.layers.push({
    name,
    fill_color_override: fill_color is Some(_),
    line_color_override: line_color is Some(_),
    fill_color: fill_color.unwrap_or(None),
    line_color: match line_color {
      Some(c) => c
      None => Some(@geometry.Color::from_name("black"))
    },
    line_weight,
    line_type,
    elements: [],
  })
  self
}

///|
fn ExportSVG::layer(self : ExportSVG, name : String) -> SvgLayer raise {
  for l in self.layers {
    if l.name == name {
      return l
    }
  }
  raise value_error("Undefined layer: \{name}.")
}

///|
/// Add a shape to a layer (build123d `ExportSVG.add_shape`): faces as
/// paths (with their holes), loose wires and edges as lines, circles and
/// paths. `reverse_wires` reverses the direction of the wires.
pub fn ExportSVG::add_shape(
  self : ExportSVG,
  shape : &@topology.AnyShape,
  layer~ : String = "",
  reverse_wires~ : Bool = false,
) -> Unit raise {
  let l = self.layer(layer)
  self.add_single_shape(@topology.Shape::from_any(shape), l, reverse_wires)
}

///|
/// `add_shape` of several shapes.
pub fn ExportSVG::add_shapes(
  self : ExportSVG,
  shapes : Array[&@topology.AnyShape],
  layer~ : String = "",
  reverse_wires~ : Bool = false,
) -> Unit raise {
  let l = self.layer(layer)
  for s in shapes {
    self.add_single_shape(@topology.Shape::from_any(s), l, reverse_wires)
  }
}

///|
fn ExportSVG::add_single_shape(
  self : ExportSVG,
  shape : @topology.Shape,
  layer : SvgLayer,
  reverse_wires : Bool,
) -> Unit raise {
  if shape.is_empty() {
    raise value_error(
      "There is nothing to export: the \{shape.class_type()} is empty",
    )
  }
  self.non_planar_point_count = 0
  let bb = shape.bounding_box()
  self.bounds = match self.bounds {
    Some(b) => Some(b.add_box(bb))
    None => Some(bb)
  }
  let elements = []
  let shape_color = shape.color()
  for face in shape.faces() {
    let outer = face.outer_wire()
    let inner = face.inner_wires()
    let element = if inner.length() == 0 {
      self.wire_element(outer, reverse_wires)
    } else {
      let segments = self.wire_segments(outer, reverse_wires)
      for i in inner {
        segments.append(self.wire_segments(i, reverse_wires))
      }
      XmlElement::new("path", [("d", path_d(segments))])
    }
    match shape_color {
      Some(c) if !layer.fill_color_override =>
        set_element_color(element, "fill", c)
      _ => ()
    }
    elements.push(element)
  }
  for w in @topology.io_export_parts(shape, 1) {
    guard w is Wire(wire) else { continue }
    let element = self.wire_element(wire, reverse_wires)
    match shape_color {
      Some(c) if !layer.line_color_override =>
        set_element_color(element, "stroke", c)
      _ => ()
    }
    elements.push(element)
  }
  for e in @topology.io_export_parts(shape, 2) {
    guard e is Edge(edge) else { continue }
    let element = self.edge_element(edge)
    match shape_color {
      Some(c) if !layer.line_color_override =>
        set_element_color(element, "stroke", c)
      _ => ()
    }
    elements.push(element)
  }
  layer.elements.append(elements)
}

///|
/// A wire's edges in BRepTools_WireExplorer order, reversed if asked.
fn wire_edges(
  wire : @topology.Wire,
  reverse : Bool,
) -> Array[@topology.Edge] raise {
  let edges = []
  for s in @topology.io_export_parts(wire, 3) {
    if s is Edge(e) {
      edges.push(e)
    }
  }
  if reverse {
    edges.rev_in_place()
  }
  edges
}

///|
fn ExportSVG::wire_segments(
  self : ExportSVG,
  wire : @topology.Wire,
  reverse : Bool,
) -> Array[PathSegment] raise {
  let out = []
  for edge in wire_edges(wire, reverse) {
    out.append(self.edge_segments(edge, reverse))
  }
  out
}

///|
fn ExportSVG::wire_element(
  self : ExportSVG,
  wire : @topology.Wire,
  reverse : Bool,
) -> XmlElement raise {
  let edges = wire_edges(wire, reverse)
  if edges.length() == 1 {
    return self.edge_element(edges[0])
  }
  let segments = []
  for edge in edges {
    segments.append(self.edge_segments(edge, reverse))
  }
  XmlElement::new("path", [("d", path_d(segments))])
}

///|
/// build123d `_path_point`: x and y rounded to `precision` digits.
fn ExportSVG::path_point(
  self : ExportSVG,
  p : @geometry.Vector,
) -> (Double, Double) {
  let x = @geometry.py_round(p.x, self.precision)
  let y = @geometry.py_round(p.y, self.precision)
  let z = @geometry.py_round(p.z, self.precision)
  if z != 0.0 {
    self.non_planar_point_count += 1
  }
  (x, y)
}

///|
fn ExportSVG::line_segment(
  self : ExportSVG,
  d : EdgeData,
  reverse : Bool,
) -> PathSegment {
  let (a, b) = if reverse { (d.end, d.start) } else { (d.start, d.end) }
  let p0 = self.path_point(a)
  let p1 = self.path_point(b)
  PathSegment::Line(p0.0, p0.1, p1.0, p1.1)
}

///|
/// The arcs of a circle or ellipse (build123d `_circle_segments`,
/// `_ellipse_segments`); none for an edge too small to export.
fn ExportSVG::conic_segments(
  self : ExportSVG,
  d : EdgeData,
  reverse : Bool,
) -> Array[PathSegment] {
  if d.length < 1.0e-6 {
    return []
  }
  let du = d.last - d.first
  let large_arc = du < -@math.PI || du > @math.PI
  let sweep = (d.z_dir.z > 0.0) != reverse
  let (a, b) = if reverse { (d.end, d.start) } else { (d.start, d.end) }
  let start = self.path_point(a)
  let end = self.path_point(b)
  let radius = (d.major, d.minor)
  let rotation = degrees(angle_from_x(d.x_dir))
  if d.closed {
    let midway = self.path_point(d.middle)
    [
      make_arc(start, radius, rotation, false, sweep, midway),
      make_arc(midway, radius, rotation, false, sweep, end),
    ]
  } else {
    [make_arc(start, radius, rotation, large_arc, sweep, end)]
  }
}

///|
/// build123d `_bspline_segments`: the edge as Bézier curves (any curve that
/// is not a line, circle or ellipse is first made a B-spline of degree 3).
fn ExportSVG::bspline_segments(
  self : ExportSVG,
  d : EdgeData,
  reverse : Bool,
) -> Array[PathSegment] raise {
  let x = d.extra
  let arcs = x[0].to_int()
  let out = []
  let mut k = 1
  for _ in 0..<arcs {
    let n = x[k].to_int()
    k += 1
    let p = []
    for i in 0..<n {
      let (px, py) = self.path_point(
        @geometry.Vector::new(x[k + 3 * i], x[k + 3 * i + 1], x[k + 3 * i + 2]),
      )
      p.push(px)
      p.push(py)
    }
    k += 3 * n
    let pts = if reverse {
      Array::makei(n, i => (p[2 * (n - 1 - i)], p[2 * (n - 1 - i) + 1]))
    } else {
      Array::makei(n, i => (p[2 * i], p[2 * i + 1]))
    }
    let flat = []
    for q in pts {
      flat.push(q.0)
      flat.push(q.1)
    }
    out.push(
      match n {
        2 => PathSegment::Line(flat[0], flat[1], flat[2], flat[3])
        3 => Quadratic(flat)
        4 => Cubic(flat)
        _ => raise value_error("Surprising Bézier of degree \{n - 1}!")
      },
    )
  }
  if reverse {
    out.rev_in_place()
  }
  out
}

///|
fn ExportSVG::edge_segments(
  self : ExportSVG,
  edge : @topology.Edge,
  reverse : Bool,
) -> Array[PathSegment] raise {
  if edge.is_empty() {
    raise value_error("Edge is empty \{edge}.")
  }
  let d = edge_data(edge, 0)
  let reverse = reverse != d.reversed
  match d.kind {
    0 => [self.line_segment(d, reverse)]
    1 | 2 => self.conic_segments(d, reverse)
    _ => self.bspline_segments(d, reverse)
  }
}

///|
fn ExportSVG::edge_element(
  self : ExportSVG,
  edge : @topology.Edge,
) -> XmlElement raise {
  let d = edge_data(edge, 0)
  match d.kind {
    0 =>
      match self.line_segment(d, false) {
        Line(x1, y1, x2, y2) =>
          XmlElement::new("line", [
            ("x1", r(x1)),
            ("y1", r(y1)),
            ("x2", r(x2)),
            ("y2", r(y2)),
          ])
        _ => panic()
      }
    1 =>
      if edge.is_closed() {
        let c = self.path_point(d.center)
        XmlElement::new("circle", [
          ("cx", r(c.0)),
          ("cy", r(c.1)),
          ("r", r(d.major)),
        ])
      } else {
        XmlElement::new("path", [("d", path_d(self.conic_segments(d, false)))])
      }
    2 => XmlElement::new("path", [("d", path_d(self.conic_segments(d, false)))])
    _ =>
      XmlElement::new("path", [("d", path_d(self.bspline_segments(d, false)))])
  }
}

///|
/// The dash pattern of a layer's line type, in the document's units.
fn ExportSVG::stroke_dasharray(
  self : ExportSVG,
  layer : SvgLayer,
) -> Array[String] {
  let (_, pattern) = layer.line_type.definition()
  let d = self.dot_length
  let pattern = pattern.copy()
  let n = pattern.length()
  for i in 0..<n {
    if pattern[i] == 0.0 {
      pattern[i] = d
      pattern[(i - 1 + n) % n] -= d / 2.0
      pattern[(i + 1) % n] -= d / 2.0
    }
  }
  let ltscale = ltype_scale(self.unit).unwrap_or(1.0) *
    layer.line_weight /
    self.scale
  pattern[1:]
  .to_owned()
  .map(e => r(@geometry.py_round(ltscale * e.abs(), self.precision)))
}

///|
/// SVG colour and opacity of a colour (build123d `_color_attribs`).
fn color_attribs(color : @geometry.Color?) -> (String, String?) {
  match color {
    None => ("none", None)
    Some(c) => {
      let v = c.to_array()
      let byte = fn(x : Double) { (x * 255.0).to_int() }
      let rgb = "rgb(\{byte(v[0])},\{byte(v[1])},\{byte(v[2])})"
      let opacity = if v[3] < 1.0 {
        Some(r(@geometry.py_round(v[3], 3)))
      } else {
        None
      }
      (rgb, opacity)
    }
  }
}

///|
fn set_element_color(
  element : XmlElement,
  attribute : String,
  color : @geometry.Color,
) -> Unit {
  let (value, opacity) = color_attribs(Some(color))
  element.set(attribute, value)
  if opacity is Some(o) {
    element.set("\{attribute}-opacity", o)
  }
}

///|
fn ExportSVG::group_for_layer(
  self : ExportSVG,
  layer : SvgLayer,
) -> XmlElement raise {
  let attrs = []
  let (fill, fill_opacity) = color_attribs(layer.fill_color)
  attrs.push(("fill", fill))
  if fill_opacity is Some(o) {
    attrs.push(("fill-opacity", o))
  }
  let (stroke, stroke_opacity) = color_attribs(layer.line_color)
  attrs.push(("stroke", stroke))
  if stroke_opacity is Some(o) {
    attrs.push(("stroke-opacity", o))
  }
  let lwscale = unit_conversion_scale(MM, self.unit) / self.scale
  attrs.push(("stroke-width", r(layer.line_weight * lwscale)))
  let group = XmlElement::new("g", attrs)
  if layer.name != "" {
    group.set("id", layer.name)
  }
  if layer.line_type != Continuous {
    group.set("stroke-dasharray", self.stroke_dasharray(layer).join(" "))
  }
  group.children.append(layer.elements)
  group
}

///|
/// The SVG document (what `write` writes).
pub fn ExportSVG::to_svg(self : ExportSVG) -> String raise {
  let bb = match self.bounds {
    Some(b) => b
    None => raise value_error("No shapes to export.")
  }
  let mut doc_margin = self.margin
  if self.fit_to_stroke {
    let mut max_weight = self.layers[0].line_weight
    for l in self.layers {
      if l.line_weight > max_weight {
        max_weight = l.line_weight
      }
    }
    doc_margin += max_weight / 2.0
  }
  let p = self.precision
  let view_margin = doc_margin / self.scale
  let view_left = @geometry.py_round(bb.min.x - view_margin, p)
  let view_top = @geometry.py_round(-bb.max.y - view_margin, p)
  let view_width = @geometry.py_round(bb.size.x + 2.0 * view_margin, p)
  let view_height = @geometry.py_round(bb.size.y + 2.0 * view_margin, p)
  let doc_width = @geometry.py_round(view_width * self.scale, p)
  let doc_height = @geometry.py_round(view_height * self.scale, p)
  let unit = unit_string(self.unit).unwrap_or("")
  let svg = XmlElement::new("svg", [
    ("width", "\{r(doc_width)}\{unit}"),
    ("height", "\{r(doc_height)}\{unit}"),
    ("viewBox", [view_left, view_top, view_width, view_height].map(r).join(" ")),
    ("version", "1.1"),
    ("xmlns", "http://www.w3.org/2000/svg"),
  ])
  let container = XmlElement::new("g", [
    ("transform", "scale(1,-1)"),
    ("stroke-linecap", "round"),
  ])
  svg.children.push(container)
  for layer in self.layers {
    if !layer.elements.is_empty() {
      container.children.push(self.group_for_layer(layer))
    }
  }
  let out = StringBuilder()
  out.write_string("<?xml version='1.0' encoding='utf-8'?>\n")
  svg.write_to(out, 0)
  out.to_string()
}

///|
/// Write the SVG file (build123d `ExportSVG.write`).
pub fn ExportSVG::write(self : ExportSVG, path : String) -> Unit raise {
  @topology.write_file(path, @utf8.encode(self.to_svg()))
}

///|
/// The attributes of the elements of a layer, in order (for inspection).
pub fn ExportSVG::layer_elements(
  self : ExportSVG,
  layer : String,
) -> Array[(String, Array[(String, String)])] raise {
  self.layer(layer).elements.map(e => (e.tag, e.attrs.copy()))
}

///|
/// The fill and line colours of a layer.
pub fn ExportSVG::layer_colors(
  self : ExportSVG,
  layer : String,
) -> (@geometry.Color?, @geometry.Color?) raise {
  let l = self.layer(layer)
  (l.fill_color, l.line_color)
}
