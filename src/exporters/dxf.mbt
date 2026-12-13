// build123d's ExportDXF (exporters.py). build123d writes through ezdxf; here
// a small DXF writer produces an ASCII DXF R2004 (AC1018) document with the
// tables, blocks and objects a reader needs: line types, layers (colour as
// true colour, line weight, line type, transparency) and LINE, CIRCLE, ARC,
// ELLIPSE and SPLINE entities as build123d makes them.
//
// API differences: one DXF version (R2004, true colour) and ASCII only;
// colours are `@geometry.Color` (no deprecated ColorIndex); a duplicate
// layer raises ValueError("Duplicate layer name 'X'."); non-planar points are
// counted (`non_planar_point_count`) rather than warned about.

///|
priv struct DxfLayer {
  name : String
  mut true_color : Int32?
  mut transparency : Int32? // the raw AcCmTransparency value
  mut line_weight : Int32 // 1/100 mm, -3 is the default
  mut line_type : String
}

///|
priv enum DxfEntity {
  Line(String, Double, Double, Double, Double)
  Circle(String, Double, Double, Double)
  Arc(String, Double, Double, Double, Double, Double)
  Ellipse(String, Double, Double, Double, Double, Double, Double, Double)
  Spline(String, Int32, Array[(Double, Double)], Array[Double], Array[Double])
}

///|
/// DXF export (build123d `ExportDXF`): add shapes to layers, then `write`.
pub struct ExportDXF {
  unit : @enums.MeasureUnit
  priv linetype_scale : Double
  priv layers : Array[DxfLayer]
  priv linetypes : Array[(String, String, Array[Double])]
  priv entities : Array[DxfEntity]
  priv mut non_planar_point_count : Int32
  priv mut bounds : @geometry.BoundBox?
}

///|
/// `$INSUNITS` of a unit (ezdxf's units; µm is 13).
fn dxf_units(unit : @enums.MeasureUnit) -> Int32? {
  match unit {
    MC => Some(13)
    MM => Some(4)
    CM => Some(5)
    M => Some(6)
    IN => Some(1)
    FT => Some(2)
    _ => None
  }
}

///|
fn is_metric(unit : @enums.MeasureUnit) -> Bool {
  unit is (MM | CM | M)
}

///|
/// `ExportDXF(unit, color, line_weight, line_type)`: the defaults of the
/// layer "0". `line_weight` is in millimetres.
pub fn ExportDXF::new(
  unit~ : @enums.MeasureUnit = MM,
  color? : @geometry.Color,
  line_weight? : Double,
  line_type? : LineType,
) -> ExportDXF raise {
  if dxf_units(unit) is None {
    raise value_error("unit `\{unit.name()}` not supported.")
  }
  let dxf = {
    unit,
    linetype_scale: if is_metric(unit) {
      2.54
    } else {
      1.0
    },
    layers: [],
    linetypes: [],
    entities: [],
    non_planar_point_count: 0,
    bounds: None,
  }
  dxf.add_layer("0", color?, line_weight?, line_type?)
}

///|
/// Points found off the XY plane since the exporter was made.
pub fn ExportDXF::non_planar_point_count(self : ExportDXF) -> Int32 {
  self.non_planar_point_count
}

///|
/// Add a layer (build123d `ExportDXF.add_layer`); `line_weight` in
/// millimetres.
pub fn ExportDXF::add_layer(
  self : ExportDXF,
  name : String,
  color? : @geometry.Color,
  line_weight? : Double,
  line_type? : LineType,
) -> ExportDXF raise {
  if self.layers.iter().any(l => l.name.to_lower() == name.to_lower()) {
    raise value_error("Duplicate layer name '\{name}'.")
  }
  let layer = {
    name,
    true_color: None,
    transparency: None,
    line_weight: -3,
    line_type: "Continuous",
  }
  if line_type is Some(t) {
    layer.line_type = self.linetype(t)
  }
  if line_weight is Some(w) {
    layer.line_weight = @geometry.py_round(w * 100.0, 0).to_int()
  }
  if color is Some(c) {
    let v = c.to_array()
    let byte = fn(x : Double) { @geometry.py_round(x * 255.0, 0).to_int() }
    layer.true_color = Some((byte(v[0]) << 16) | (byte(v[1]) << 8) | byte(v[2]))
    if v[3] < 1.0 {
      // ezdxf's float2transparency of 1 - alpha
      layer.transparency = Some(((v[3] * 255.0).to_int() & 0xFF) | 0x02000000)
    }
  }
  self.layers.push(layer)
  self
}

///|
/// The layer's true colour (0xRRGGBB) and transparency (0 opaque .. 1).
pub fn ExportDXF::layer_color(
  self : ExportDXF,
  name : String,
) -> (Int32?, Double?) raise {
  for l in self.layers {
    if l.name == name {
      let t = match l.transparency {
        Some(raw) => Some(1.0 - (raw & 0xFF).to_double() / 255.0)
        None => None
      }
      return (l.true_color, t)
    }
  }
  raise value_error("Undefined layer: \{name}.")
}

///|
/// Define the line type in the document (once) and give its name.
fn ExportDXF::linetype(self : ExportDXF, line_type : LineType) -> String {
  let name = line_type.value()
  if name == "CONTINUOUS" {
    return "Continuous"
  }
  if !self.linetypes.iter().any(t => t.0 == name) {
    let (desc, pattern) = line_type.definition()
    self.linetypes.push((name, desc, pattern.map(v => self.linetype_scale * v)))
  }
  name
}

///|
/// Add a shape's edges to a layer (build123d `ExportDXF.add_shape`).
pub fn ExportDXF::add_shape(
  self : ExportDXF,
  shape : &@topology.AnyShape,
  layer~ : String = "",
) -> ExportDXF raise {
  self.add_single_shape(@topology.Shape::from_any(shape), layer)
  self
}

///|
/// `add_shape` of several shapes.
pub fn ExportDXF::add_shapes(
  self : ExportDXF,
  shapes : Array[&@topology.AnyShape],
  layer~ : String = "",
) -> ExportDXF raise {
  for s in shapes {
    self.add_single_shape(@topology.Shape::from_any(s), layer)
  }
  self
}

///|
fn ExportDXF::add_single_shape(
  self : ExportDXF,
  shape : @topology.Shape,
  layer : String,
) -> Unit raise {
  if shape.is_empty() {
    raise value_error(
      "There is nothing to export: the \{shape.class_type()} is empty",
    )
  }
  let layer = if layer == "" { "0" } else { layer }
  let bb = shape.bounding_box()
  self.bounds = match self.bounds {
    Some(b) => Some(b.add_box(bb))
    None => Some(bb)
  }
  for edge in shape.edges() {
    self.convert_edge(edge, layer)
  }
}

///|
fn ExportDXF::point(self : ExportDXF, p : @geometry.Vector) -> (Double, Double) {
  if p.z.abs() > 1.0e-6 {
    self.non_planar_point_count += 1
  }
  (p.x, p.y)
}

///|
fn ExportDXF::convert_edge(
  self : ExportDXF,
  edge : @topology.Edge,
  layer : String,
) -> Unit raise {
  if edge.is_empty() {
    raise value_error("Edge is empty \{edge}.")
  }
  let d = edge_data(edge, 1)
  match d.kind {
    0 => {
      let (x1, y1) = self.point(d.start)
      let (x2, y2) = self.point(d.end)
      self.entities.push(Line(layer, x1, y1, x2, y2))
    }
    1 => {
      let (cx, cy) = self.point(d.center)
      if d.closed {
        self.entities.push(Circle(layer, cx, cy, d.major))
      } else {
        let phi = angle_from_x(d.x_dir)
        // ezdxf's add_arc swaps the angles of a clockwise arc
        let (a1, a2) = if d.z_dir.z > 0.0 {
          (degrees(phi + d.first), degrees(phi + d.last))
        } else {
          (degrees(phi - d.last), degrees(phi - d.first))
        }
        self.entities.push(Arc(layer, cx, cy, d.major, a1, a2))
      }
    }
    2 => {
      let (cx, cy) = self.point(d.center)
      let (mx, my) = self.point(d.x_dir.multiply(d.major))
      let (start, end) = if d.z_dir.z > 0.0 {
        (d.first, d.last)
      } else {
        (-d.last, -d.first)
      }
      self.entities.push(
        Ellipse(layer, cx, cy, mx, my, d.minor / d.major, start, end),
      )
    }
    _ => {
      let x = d.extra
      let degree = x[0].to_int()
      let rational = x[1] != 0.0
      let periodic = x[2] != 0.0
      let pad = x[3].to_int()
      let n = x[4].to_int()
      let mut k = 5
      let poles = []
      for i in 0..<n {
        poles.push(
          self.point(
            @geometry.Vector::new(
              x[k + 3 * i],
              x[k + 3 * i + 1],
              x[k + 3 * i + 2],
            ),
          ),
        )
      }
      k += 3 * n
      let weights = if rational {
        let w = x[k:k + n].to_owned()
        k += n
        w
      } else {
        []
      }
      let nk = x[k].to_int()
      let knots = x[k + 1:k + 1 + nk].to_owned()
      if periodic {
        for i in 0..<pad {
          poles.push(poles[i])
        }
      }
      self.entities.push(Spline(layer, degree, poles, knots, weights))
    }
  }
}

// ---------------------------------------------------------------------------
// Writing

///|
priv struct DxfOut {
  buf : StringBuilder
  mut next_handle : Int32
}

///|
fn DxfOut::tag(self : DxfOut, code : Int32, value : String) -> Unit {
  let c = code.to_string()
  self.buf.write_string(" ".repeat(3 - c.length()) + c + "\n" + value + "\n")
}

///|
fn DxfOut::num(self : DxfOut, code : Int32, value : Double) -> Unit {
  self.tag(code, @geometry.py_repr(value))
}

///|
fn DxfOut::int(self : DxfOut, code : Int32, value : Int32) -> Unit {
  self.tag(code, value.to_string())
}

///|
fn hex(n : Int32) -> String {
  let digits = "0123456789ABCDEF"
  if n == 0 {
    return "0"
  }
  let out = []
  let mut v = n
  while v > 0 {
    out.push(digits[v % 16].to_int().unsafe_to_char())
    v = v / 16
  }
  out.rev_in_place()
  String::from_array(out)
}

///|
fn DxfOut::handle(self : DxfOut) -> String {
  let h = hex(self.next_handle)
  self.next_handle += 1
  h
}

///|
/// Start a symbol table; gives its handle.
fn DxfOut::table(self : DxfOut, name : String, count : Int32) -> String {
  let h = self.handle()
  self.tag(0, "TABLE")
  self.tag(2, name)
  self.tag(5, h)
  self.tag(330, "0")
  self.tag(100, "AcDbSymbolTable")
  self.int(70, count)
  h
}

///|
fn DxfOut::record(
  self : DxfOut,
  kind : String,
  owner : String,
  subclass : String,
  name : String,
) -> String {
  let h = self.handle()
  self.tag(0, kind)
  self.tag(if kind == "DIMSTYLE" { 105 } else { 5 }, h)
  self.tag(330, owner)
  self.tag(100, "AcDbSymbolTableRecord")
  self.tag(100, subclass)
  self.tag(2, name)
  self.int(70, 0)
  h
}

///|
fn DxfOut::point(
  self : DxfOut,
  code : Int32,
  x : Double,
  y : Double,
  z~ : Double = 0.0,
) -> Unit {
  self.num(code, x)
  self.num(code + 10, y)
  self.num(code + 20, z)
}

///|
/// The DXF document (what `write` writes).
pub fn ExportDXF::to_dxf(self : ExportDXF) -> String raise {
  let out = { buf: StringBuilder(), next_handle: 0x20, }
  let (min, max) = match self.bounds {
    Some(b) => ((b.min.x, b.min.y), (b.max.x, b.max.y))
    None => ((1.0e20, 1.0e20), (-1.0e20, -1.0e20))
  }
  // handles fixed ahead of their records
  let model_record = "1F"
  let paper_record = "1E"
  let root_dict = "C"
  let group_dict = "D"
  // HEADER
  out.tag(0, "SECTION")
  out.tag(2, "HEADER")
  out.tag(9, "$ACADVER")
  out.tag(1, "AC1018")
  out.tag(9, "$DWGCODEPAGE")
  out.tag(3, "ANSI_1252")
  out.tag(9, "$INSBASE")
  out.point(10, 0, 0)
  out.tag(9, "$EXTMIN")
  out.point(10, min.0, min.1)
  out.tag(9, "$EXTMAX")
  out.point(10, max.0, max.1)
  out.tag(9, "$LTSCALE")
  out.num(40, 1.0)
  out.tag(9, "$CLAYER")
  out.tag(8, "0")
  out.tag(9, "$CELTYPE")
  out.tag(6, "ByLayer")
  out.tag(9, "$INSUNITS")
  out.int(70, dxf_units(self.unit).unwrap_or(0))
  out.tag(9, "$MEASUREMENT")
  out.int(70, if is_metric(self.unit) { 1 } else { 0 })
  out.tag(9, "$HANDSEED")
  let handseed_at = out.buf.to_string().length()
  out.tag(5, "FFFFFFFF")
  out.tag(0, "ENDSEC")
  out.tag(0, "SECTION")
  out.tag(2, "CLASSES")
  out.tag(0, "ENDSEC")
  // TABLES
  out.tag(0, "SECTION")
  out.tag(2, "TABLES")
  let t = out.table("VPORT", 1)
  let _ = out.record("VPORT", t, "AcDbViewportTableRecord", "*Active")
  out.point(10, 0, 0, z=0)
  out.point(11, 1, 1, z=0)
  let width = (max.0 - min.0).max(1.0e-6)
  let height = (max.1 - min.1).max(1.0e-6)
  out.num(12, (min.0 + max.0) / 2.0)
  out.num(22, (min.1 + max.1) / 2.0)
  out.num(40, if self.bounds is Some(_) { height.max(width) } else { 1.0 })
  out.num(41, 1.0)
  out.tag(0, "ENDTAB")
  let t = out.table("LTYPE", 3 + self.linetypes.length())
  for name in ["ByBlock", "ByLayer", "Continuous"] {
    let _ = out.record("LTYPE", t, "AcDbLinetypeTableRecord", name)
    out.tag(3, if name == "Continuous" { "Solid line" } else { "" })
    out.int(72, 65)
    out.int(73, 0)
    out.num(40, 0.0)
  }
  for lt in self.linetypes {
    let (name, desc, pattern) = lt
    let _ = out.record("LTYPE", t, "AcDbLinetypeTableRecord", name)
    out.tag(3, desc)
    out.int(72, 65)
    out.int(73, pattern.length() - 1)
    out.num(40, pattern[0])
    for e in pattern[1:] {
      out.num(49, e)
      out.int(74, 0)
    }
  }
  out.tag(0, "ENDTAB")
  let t = out.table("LAYER", self.layers.length())
  for l in self.layers {
    let _ = out.record("LAYER", t, "AcDbLayerTableRecord", l.name)
    out.int(62, 7)
    if l.true_color is Some(c) {
      out.int(420, c)
    }
    out.tag(6, l.line_type)
    out.int(370, l.line_weight)
    if l.transparency is Some(raw) {
      out.tag(1001, "AcCmTransparency")
      out.int(1071, raw)
    }
  }
  out.tag(0, "ENDTAB")
  let t = out.table("STYLE", 1)
  let _ = out.record("STYLE", t, "AcDbTextStyleTableRecord", "Standard")
  out.num(40, 0.0)
  out.num(41, 1.0)
  out.num(50, 0.0)
  out.int(71, 0)
  out.num(42, 2.5)
  out.tag(3, "txt")
  out.tag(4, "")
  out.tag(0, "ENDTAB")
  let _ = out.table("VIEW", 0)
  out.tag(0, "ENDTAB")
  let _ = out.table("UCS", 0)
  out.tag(0, "ENDTAB")
  let t = out.table("APPID", 2)
  for name in ["ACAD", "AcCmTransparency"] {
    let _ = out.record("APPID", t, "AcDbRegAppTableRecord", name)
  }
  out.tag(0, "ENDTAB")
  let t = out.table("DIMSTYLE", 1)
  out.tag(100, "AcDbDimStyleTable")
  let _ = out.record("DIMSTYLE", t, "AcDbDimStyleTableRecord", "Standard")
  out.tag(0, "ENDTAB")
  // BLOCK_RECORD with fixed handles
  out.tag(0, "TABLE")
  out.tag(2, "BLOCK_RECORD")
  out.tag(5, "1D")
  out.tag(330, "0")
  out.tag(100, "AcDbSymbolTable")
  out.int(70, 2)
  for r in [(model_record, "*Model_Space"), (paper_record, "*Paper_Space")] {
    out.tag(0, "BLOCK_RECORD")
    out.tag(5, r.0)
    out.tag(330, "1D")
    out.tag(100, "AcDbSymbolTableRecord")
    out.tag(100, "AcDbBlockTableRecord")
    out.tag(2, r.1)
  }
  out.tag(0, "ENDTAB")
  out.tag(0, "ENDSEC")
  // BLOCKS
  out.tag(0, "SECTION")
  out.tag(2, "BLOCKS")
  for r in [(model_record, "*Model_Space"), (paper_record, "*Paper_Space")] {
    out.tag(0, "BLOCK")
    out.tag(5, out.handle())
    out.tag(330, r.0)
    out.tag(100, "AcDbEntity")
    out.tag(8, "0")
    out.tag(100, "AcDbBlockBegin")
    out.tag(2, r.1)
    out.int(70, 0)
    out.point(10, 0, 0)
    out.tag(3, r.1)
    out.tag(1, "")
    out.tag(0, "ENDBLK")
    out.tag(5, out.handle())
    out.tag(330, r.0)
    out.tag(100, "AcDbEntity")
    out.tag(8, "0")
    out.tag(100, "AcDbBlockEnd")
  }
  out.tag(0, "ENDSEC")
  // ENTITIES
  out.tag(0, "SECTION")
  out.tag(2, "ENTITIES")
  let start = fn(kind : String, layer : String, subclass : String) {
    out.tag(0, kind)
    out.tag(5, out.handle())
    out.tag(330, model_record)
    out.tag(100, "AcDbEntity")
    out.tag(8, layer)
    out.tag(100, subclass)
  }
  for e in self.entities {
    match e {
      Line(layer, x1, y1, x2, y2) => {
        start("LINE", layer, "AcDbLine")
        out.point(10, x1, y1)
        out.point(11, x2, y2)
      }
      Circle(layer, cx, cy, r) => {
        start("CIRCLE", layer, "AcDbCircle")
        out.point(10, cx, cy)
        out.num(40, r)
      }
      Arc(layer, cx, cy, r, a1, a2) => {
        start("ARC", layer, "AcDbCircle")
        out.point(10, cx, cy)
        out.num(40, r)
        out.tag(100, "AcDbArc")
        out.num(50, a1)
        out.num(51, a2)
      }
      Ellipse(layer, cx, cy, mx, my, ratio, s, e) => {
        start("ELLIPSE", layer, "AcDbEllipse")
        out.point(10, cx, cy)
        out.point(11, mx, my)
        out.point(210, 0, 0, z=1)
        out.num(40, ratio)
        out.num(41, s)
        out.num(42, e)
      }
      Spline(layer, degree, poles, knots, weights) => {
        start("SPLINE", layer, "AcDbSpline")
        out.int(70, if weights.is_empty() { 0 } else { 4 })
        out.int(71, degree)
        out.int(72, knots.length())
        out.int(73, poles.length())
        out.int(74, 0)
        for k in knots {
          out.num(40, k)
        }
        for w in weights {
          out.num(41, w)
        }
        for p in poles {
          out.point(10, p.0, p.1)
        }
      }
    }
  }
  out.tag(0, "ENDSEC")
  // OBJECTS
  out.tag(0, "SECTION")
  out.tag(2, "OBJECTS")
  out.tag(0, "DICTIONARY")
  out.tag(5, root_dict)
  out.tag(330, "0")
  out.tag(100, "AcDbDictionary")
  out.int(281, 1)
  out.tag(3, "ACAD_GROUP")
  out.tag(350, group_dict)
  out.tag(0, "DICTIONARY")
  out.tag(5, group_dict)
  out.tag(330, root_dict)
  out.tag(100, "AcDbDictionary")
  out.int(281, 1)
  out.tag(0, "ENDSEC")
  out.tag(0, "EOF")
  let text = out.buf.to_string()
  // the next free handle
  let seed = hex(out.next_handle)
  let marker = "FFFFFFFF"
  text[:handseed_at].to_string() +
  text[handseed_at:].to_string().replace(old=marker, new=seed)
}

///|
/// Write the DXF file (build123d `ExportDXF.write`).
pub fn ExportDXF::write(self : ExportDXF, path : String) -> Unit raise {
  @topology.write_file(path, @utf8.encode(self.to_dxf()))
}
