// build123d's ExportDXF (exporters.py). build123d writes through ezdxf; here
// a small DXF writer produces a DXF document, ASCII or binary, of the
// version asked for (R2013 by default, as ezdxf's) with the tables, blocks
// and objects a reader needs: line types, layers (colour as true colour, or
// the nearest AutoCAD Color Index before R2004; line weight, line type,
// transparency) and LINE, CIRCLE, ARC, ELLIPSE and SPLINE entities as
// build123d makes them. What differs between versions here is what ezdxf
// writes differently for these: $ACADVER, $REQUIREDVERSIONS (R2013 on),
// the block records' units/explode/scale (R2007 on), true colour (R2004 on)
// and the text encoding (cp1252 with \U+XXXX escapes before R2007, UTF-8
// from R2007).
//
// API differences: the version is a `DxfVersion`; R12, whose layout differs
// throughout (no subclass markers, no ELLIPSE or SPLINE), isn't written;
// colours are `@geometry.Color` (no deprecated ColorIndex); a duplicate
// layer raises ValueError("Duplicate layer name 'X'."); non-planar points are
// counted (`non_planar_point_count`) rather than warned about; `write` takes
// a path (`to_dxf` / `to_bytes` give the document for a stream).

///|
/// A DXF version (ezdxf's DXF2000 ... DXF2018; build123d's `version`).
#derive(Eq, Compare, Show)
pub(all) enum DxfVersion {
  R12
  R2000
  R2004
  R2007
  R2010
  R2013
  R2018
}

///|
/// The version's $ACADVER (ezdxf's version string, e.g. "AC1027").
pub fn DxfVersion::acad_version(self : DxfVersion) -> String {
  match self {
    R12 => "AC1009"
    R2000 => "AC1015"
    R2004 => "AC1018"
    R2007 => "AC1021"
    R2010 => "AC1024"
    R2013 => "AC1027"
    R2018 => "AC1032"
  }
}

///|
priv struct DxfLayer {
  name : String
  mut color : Int32 // the AutoCAD Color Index, 7 by default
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
  version : DxfVersion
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
  version~ : DxfVersion = R2013,
  unit~ : @enums.MeasureUnit = MM,
  color? : @geometry.Color,
  line_weight? : Double,
  line_type? : LineType,
) -> ExportDXF raise {
  if version == R12 {
    raise value_error("DXF R12 (AC1009) isn't supported: use R2000 or later")
  }
  if dxf_units(unit) is None {
    raise value_error("unit `\{unit.name()}` not supported.")
  }
  let dxf = {
    version,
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
    color: 7,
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
    let rgb = (byte(v[0]), byte(v[1]), byte(v[2]))
    // no true colour before R2004: the nearest colour index instead
    if self.version < R2004 {
      layer.color = nearest_aci(rgb)
    } else {
      layer.true_color = Some((rgb.0 << 16) | (rgb.1 << 8) | rgb.2)
    }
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
    if l.name.to_lower() == name.to_lower() {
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
/// The layer's AutoCAD Color Index (7, white/black, unless a colour was
/// given before R2004, which has no true colour).
pub fn ExportDXF::layer_color_index(
  self : ExportDXF,
  name : String,
) -> Int32 raise {
  for l in self.layers {
    if l.name.to_lower() == name.to_lower() {
      return l.color
    }
  }
  raise value_error("Undefined layer: \{name}.")
}

///|
/// ezdxf's DXF_DEFAULT_COLORS: the RGB of each AutoCAD Color Index.
let aci_colors : FixedArray[Int32] = [
  0x000000, 0xFF0000, 0xFFFF00, 0x00FF00, 0x00FFFF, 0x0000FF, 0xFF00FF, 0xFFFFFF,
  0x808080, 0xC0C0C0, 0xFF0000, 0xFF7F7F, 0xA50000, 0xA55252, 0x7F0000, 0x7F3F3F,
  0x4C0000, 0x4C2626, 0x260000, 0x261313, 0xFF3F00, 0xFF9F7F, 0xA52900, 0xA56752,
  0x7F1F00, 0x7F4F3F, 0x4C1300, 0x4C2F26, 0x260900, 0x261713, 0xFF7F00, 0xFFBF7F,
  0xA55200, 0xA57C52, 0x7F3F00, 0x7F5F3F, 0x4C2600, 0x4C3926, 0x261300, 0x261C13,
  0xFFBF00, 0xFFDF7F, 0xA57C00, 0xA59152, 0x7F5F00, 0x7F6F3F, 0x4C3900, 0x4C4226,
  0x261C00, 0x262113, 0xFFFF00, 0xFFFF7F, 0xA5A500, 0xA5A552, 0x7F7F00, 0x7F7F3F,
  0x4C4C00, 0x4C4C26, 0x262600, 0x262613, 0xBFFF00, 0xDFFF7F, 0x7CA500, 0x91A552,
  0x5F7F00, 0x6F7F3F, 0x394C00, 0x424C26, 0x1C2600, 0x212613, 0x7FFF00, 0xBFFF7F,
  0x52A500, 0x7CA552, 0x3F7F00, 0x5F7F3F, 0x264C00, 0x394C26, 0x132600, 0x1C2613,
  0x3FFF00, 0x9FFF7F, 0x29A500, 0x67A552, 0x1F7F00, 0x4F7F3F, 0x134C00, 0x2F4C26,
  0x092600, 0x172613, 0x00FF00, 0x7FFF7F, 0x00A500, 0x52A552, 0x007F00, 0x3F7F3F,
  0x004C00, 0x264C26, 0x002600, 0x132613, 0x00FF3F, 0x7FFF9F, 0x00A529, 0x52A567,
  0x007F1F, 0x3F7F4F, 0x004C13, 0x264C2F, 0x002609, 0x135817, 0x00FF7F, 0x7FFFBF,
  0x00A552, 0x52A57C, 0x007F3F, 0x3F7F5F, 0x004C26, 0x264C39, 0x002613, 0x13581C,
  0x00FFBF, 0x7FFFDF, 0x00A57C, 0x52A591, 0x007F5F, 0x3F7F6F, 0x004C39, 0x264C42,
  0x00261C, 0x135858, 0x00FFFF, 0x7FFFFF, 0x00A5A5, 0x52A5A5, 0x007F7F, 0x3F7F7F,
  0x004C4C, 0x264C4C, 0x002626, 0x135858, 0x00BFFF, 0x7FDFFF, 0x007CA5, 0x5291A5,
  0x005F7F, 0x3F6F7F, 0x00394C, 0x26427E, 0x001C26, 0x135858, 0x007FFF, 0x7FBFFF,
  0x0052A5, 0x527CA5, 0x003F7F, 0x3F5F7F, 0x00264C, 0x26397E, 0x001326, 0x131C58,
  0x003FFF, 0x7F9FFF, 0x0029A5, 0x5267A5, 0x001F7F, 0x3F4F7F, 0x00134C, 0x262F7E,
  0x000926, 0x131758, 0x0000FF, 0x7F7FFF, 0x0000A5, 0x5252A5, 0x00007F, 0x3F3F7F,
  0x00004C, 0x26267E, 0x000026, 0x131358, 0x3F00FF, 0x9F7FFF, 0x2900A5, 0x6752A5,
  0x1F007F, 0x4F3F7F, 0x13004C, 0x2F267E, 0x090026, 0x171358, 0x7F00FF, 0xBF7FFF,
  0x5200A5, 0x7C52A5, 0x3F007F, 0x5F3F7F, 0x26004C, 0x39267E, 0x130026, 0x1C1358,
  0xBF00FF, 0xDF7FFF, 0x7C00A5, 0x9152A5, 0x5F007F, 0x6F3F7F, 0x39004C, 0x42264C,
  0x1C0026, 0x581358, 0xFF00FF, 0xFF7FFF, 0xA500A5, 0xA552A5, 0x7F007F, 0x7F3F7F,
  0x4C004C, 0x4C264C, 0x260026, 0x581358, 0xFF00BF, 0xFF7FDF, 0xA5007C, 0xA55291,
  0x7F005F, 0x7F3F6F, 0x4C0039, 0x4C2642, 0x26001C, 0x581358, 0xFF007F, 0xFF7FBF,
  0xA50052, 0xA5527C, 0x7F003F, 0x7F3F5F, 0x4C0026, 0x4C2639, 0x260013, 0x58131C,
  0xFF003F, 0xFF7F9F, 0xA50029, 0xA55267, 0x7F001F, 0x7F3F4F, 0x4C0013, 0x4C262F,
  0x260009, 0x581317, 0x000000, 0x656565, 0x666666, 0x999999, 0xCCCCCC, 0xFFFFFF,
]

///|
/// The AutoCAD Color Index whose palette entry is closest to `rgb`
/// (build123d `_nearest_aci`): the first of the closest, from 1 to 255.
fn nearest_aci(rgb : (Int32, Int32, Int32)) -> Int32 {
  let mut best = 1
  let mut best_distance = -1
  for index in 1..<256 {
    let c = aci_colors[index]
    let dr = rgb.0 - ((c >> 16) & 0xFF)
    let dg = rgb.1 - ((c >> 8) & 0xFF)
    let db = rgb.2 - (c & 0xFF)
    let d = dr * dr + dg * dg + db * db
    if best_distance < 0 || d < best_distance {
      best = index
      best_distance = d
    }
  }
  best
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
          // one weight per pole (build123d pads only the poles)
          if rational {
            weights.push(weights[i])
          }
        }
      }
      self.entities.push(Spline(layer, degree, poles, knots, weights))
    }
  }
}

// ---------------------------------------------------------------------------
// Writing

///|
/// A tag's value: text, a float or an integer (written in the binary
/// format as the group code's type says).
priv enum DxfValue {
  Text(String)
  Real(Double)
  Integer(Int64)
}

///|
priv struct DxfOut {
  tags : Array[(Int32, DxfValue)]
  mut next_handle : Int32
}

///|
fn DxfOut::tag(self : DxfOut, code : Int32, value : String) -> Unit {
  self.tags.push((code, Text(value)))
}

///|
fn DxfOut::num(self : DxfOut, code : Int32, value : Double) -> Unit {
  self.tags.push((code, Real(value)))
}

///|
fn DxfOut::int(self : DxfOut, code : Int32, value : Int32) -> Unit {
  self.tags.push((code, Integer(value.to_int64())))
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
/// The tags of the DXF document.
fn ExportDXF::document(self : ExportDXF) -> Array[(Int32, DxfValue)] {
  let out = { tags: [], next_handle: 0x20, }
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
  out.tag(1, self.version.acad_version())
  out.tag(9, "$DWGCODEPAGE")
  out.tag(3, "ANSI_1252")
  if self.version >= R2013 {
    out.tag(9, "$REQUIREDVERSIONS")
    out.tags.push((160, Integer(0L)))
  }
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
  // ezdxf's new(): 0 for the imperial units (inches and feet here), else 1
  out.int(70, if self.unit is (IN | FT) { 0 } else { 1 })
  out.tag(9, "$HANDSEED")
  let handseed_at = out.tags.length()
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
  // 2D points (ezdxf's VPORT lower_left and upper_right)
  out.num(10, 0.0)
  out.num(20, 0.0)
  out.num(11, 1.0)
  out.num(21, 1.0)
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
    out.int(62, l.color)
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
    if self.version >= R2007 {
      // insert units, explodability and uniform scaling
      out.int(70, 0)
      out.int(280, 1)
      out.int(281, 0)
    }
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
  // the next free handle
  out.tags[handseed_at] = (5, Text(hex(out.next_handle)))
  out.tags
}

///|
/// The ASCII DXF document (what `write` writes), as text.
pub fn ExportDXF::to_dxf(self : ExportDXF) -> String {
  let buf = StringBuilder()
  for t in self.document() {
    let c = t.0.to_string()
    buf.write_string(" ".repeat(3 - c.length()) + c + "\n")
    match t.1 {
      Text(s) => buf.write_string(s)
      Real(x) => buf.write_string(@geometry.py_repr(x))
      Integer(i) => buf.write_string(i.to_string())
    }
    buf.write_string("\n")
  }
  buf.to_string()
}

///|
/// The DXF file's bytes, ASCII (the default) or binary (build123d's
/// `write(..., ascii_format=False)`): text in UTF-8 from R2007, before it in
/// cp1252 with other characters escaped as \U+XXXX, as ezdxf writes it.
pub fn ExportDXF::to_bytes(
  self : ExportDXF,
  ascii_format~ : Bool = true,
) -> Bytes {
  let utf8 = self.version >= R2007
  if ascii_format {
    return dxf_encode(self.to_dxf(), utf8)
  }
  let buf = @buffer.new()
  buf.write_bytesview(b"AutoCAD Binary DXF\r\n\x1a\x00")
  for t in self.document() {
    let (code, value) = t
    // group codes are 2 bytes from R2000
    buf.write_byte((code & 0xFF).to_byte())
    buf.write_byte(((code >> 8) & 0xFF).to_byte())
    match value {
      Text(s) => {
        buf.write_bytesview(dxf_encode(s, utf8))
        buf.write_byte(b'\x00')
      }
      Real(x) => buf.write_double_le(x)
      Integer(i) =>
        match binary_int_size(code) {
          1 => buf.write_byte((i.to_int() & 0xFF).to_byte())
          2 => {
            let v = i.to_int()
            buf.write_byte((v & 0xFF).to_byte())
            buf.write_byte(((v >> 8) & 0xFF).to_byte())
          }
          8 => buf.write_int64_le(i)
          _ => buf.write_int_le(i.to_int())
        }
    }
  }
  buf.to_bytes()
}

///|
/// The size in bytes of an integer group code's value in a binary DXF:
/// 1 for the booleans (290-299), 8 for 160-169, 4 for 90-99, 420-459 and
/// 1071, 2 for the others.
fn binary_int_size(code : Int32) -> Int32 {
  if code >= 290 && code <= 299 {
    1
  } else if code >= 160 && code <= 169 {
    8
  } else if (code >= 90 && code <= 99) ||
    (code >= 420 && code <= 459) ||
    code == 1071 {
    4
  } else {
    2
  }
}

///|
/// The cp1252 bytes 0x80-0x9F and the characters they stand for.
let cp1252_high : FixedArray[Int32] = [
  0x20AC, -1, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, 0x02C6, 0x2030, 0x0160,
  0x2039, 0x0152, -1, 0x017D, -1, -1, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013,
  0x2014, 0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, -1, 0x017E, 0x0178,
]

///|
/// Text as a DXF file holds it: UTF-8, or cp1252 with each character it
/// lacks written as \U+XXXX (ezdxf's "dxfreplace").
fn dxf_encode(text : String, utf8 : Bool) -> Bytes {
  if utf8 {
    return @utf8.encode(text)
  }
  let buf = @buffer.new()
  for ch in text {
    let c = ch.to_int()
    if c < 0x80 || (c >= 0xA0 && c <= 0xFF) {
      buf.write_byte(c.to_byte())
      continue
    }
    let mut high = -1
    for i, x in cp1252_high {
      if x == c {
        high = i
        break
      }
    }
    match high {
      i if i >= 0 => buf.write_byte((0x80 + i).to_byte())
      _ => {
        let digits = hex(c)
        let padded = "0".repeat((4 - digits.length()).max(0)) + digits
        for b in "\\U+" + padded {
          buf.write_byte(b.to_int().to_byte())
        }
      }
    }
  }
  buf.to_bytes()
}

///|
/// Write the DXF file (build123d `ExportDXF.write`), ASCII or binary.
pub fn ExportDXF::write(
  self : ExportDXF,
  path : String,
  ascii_format~ : Bool = true,
) -> Unit raise {
  @topology.write_file(path, self.to_bytes(ascii_format~))
}
