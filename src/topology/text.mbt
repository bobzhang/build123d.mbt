// build123d's text.py (FontManager, FontInfo, available_fonts) and
// Compound.resolve_font / make_text / make_triad (topology/composite.py).
//
// Fonts are OpenCascade's (Font_FontMgr, which finds the system fonts) plus
// build123d's bundled single-line font "Relief SingleLine Clean", aliased
// "singleline" (shim/fonts). The WebAssembly build has text too (OpenCascade
// built with Emscripten's FreeType port) but no system fonts: the
// single-line font is compiled into it, a font file can be registered, and
// asking for any other font by name (find_font, make_text, resolve_font)
// raises OcctError saying that browsers have no system fonts.
//
// Differences from build123d: a font file is read by OpenCascade (FreeType)
// rather than fontTools, so faces are named by their FreeType family and
// style; OpenCascade's Font_SystemFont is `SystemFont` here, a value holding
// the font's name, its paths per FontStyle and its single-stroke flag.

///|
/// A font known to OpenCascade's font manager (OCCT `Font_SystemFont`).
pub struct SystemFont {
  /// the font (family) name
  name : String
  /// the font file of each FontStyle (REGULAR, BOLD, ITALIC, BOLDITALIC);
  /// "" where the font lacks that style
  paths : Array[String]
  /// a single-stroke (engraving) font: glyphs are open curves, not faces
  single_stroke : Bool
}

///|
fn style_index(style : @enums.FontStyle) -> Int32 {
  match style {
    Regular => 0
    Bold => 1
    Italic => 2
    BoldItalic => 3
  }
}

///|
let all_font_styles : Array[@enums.FontStyle] = [
  Regular,
  Bold,
  BoldItalic,
  Italic,
]

///|
/// The font's file for `style` ("" if it has none; OCCT `FontPath`).
pub fn SystemFont::font_path(
  self : SystemFont,
  style : @enums.FontStyle,
) -> String {
  self.paths[style_index(style)]
}

///|
/// Has the font a file for `style` (OCCT `HasFontAspect`)?
pub fn SystemFont::has_font_aspect(
  self : SystemFont,
  style : @enums.FontStyle,
) -> Bool {
  self.font_path(style) != ""
}

///|
pub impl Show for SystemFont with fn output(self, logger) {
  logger.write_string("SystemFont(\{repr_str(self.name)})")
}

///|
/// A registered font by name and the styles it has (build123d `FontInfo`).
#derive(Eq)
pub(all) struct FontInfo {
  name : String
  styles : Array[@enums.FontStyle]
}

///|
fn repr_str(s : String) -> String {
  "'" +
  s.replace_all(old="\\", new="\\\\").replace_all(old="'", new="\\'") +
  "'"
}

///|
/// build123d's repr: `Font(name='Arial', styles=('REGULAR', 'BOLD'))`.
pub impl Show for FontInfo with fn output(self, logger) {
  let names = self.styles.map(s => {
    let full = s.to_str()
    repr_str(full.split(".").collect()[1].to_owned())
  })
  let tuple = match names.length() {
    0 => "()"
    1 => "(" + names[0] + ",)"
    _ => "(" + names.join(", ") + ")"
  }
  logger.write_string("Font(name=\{repr_str(self.name)}, styles=\{tuple})")
}

// ---------------------------------------------------------------------------
// Reading the shim's buffer

///|
priv struct Reader {
  data : FixedArray[Double]
  mut at : Int32
}

///|
fn Reader::number(self : Reader) -> Int32 {
  let n = self.data[self.at].to_int()
  self.at += 1
  n
}

///|
fn Reader::string(self : Reader) -> String {
  let n = self.number()
  let bytes = FixedArray::make(n, b'\x00')
  for i in 0..<n {
    bytes[i] = self.data[self.at + i].to_int().to_byte()
  }
  self.at += n
  @utf8.decode_lossy(Bytes::from_array(bytes))
}

///|
fn Reader::font(self : Reader) -> SystemFont {
  let single_stroke = self.number() != 0
  let name = self.string()
  let paths = Array::makei(4, _ => self.string())
  { name, paths, single_stroke, }
}

///|
fn Reader::strings(self : Reader) -> Array[String] {
  let n = self.number()
  Array::makei(n, _ => self.string())
}

///|
fn read_buffer(length : Int32) -> Reader raise OcctError {
  { data: take_buffer(length), at: 0, }
}

///|
fn font_or_none(length : Int32) -> SystemFont? raise OcctError {
  if length == 0 {
    None
  } else {
    Some(read_buffer(length).font())
  }
}

// ---------------------------------------------------------------------------
// FontManager

///|
/// build123d's FontManager, a view of OpenCascade's process-wide font
/// manager with the bundled "singleline" font added.
pub struct FontManager {}

///|
#alias(new, pending_deprecated="Use `FontManager(...)` instead")
pub fn FontManager::FontManager() -> FontManager {
  FontManager::{ }
}

///|
/// The registered fonts by name, with their styles, sorted by name.
pub fn FontManager::available_fonts(
  self : FontManager,
) -> Array[FontInfo] raise OcctError {
  ignore(self)
  let reader = read_buffer(raw_font_list())
  let count = reader.number()
  let fonts = Array::makei(count, _ => reader.font())
  let infos = fonts.map(f => {
    name: f.name,
    styles: all_font_styles.filter(s => f.has_font_aspect(s)),
  })
  infos.sort_by((a, b) => lexical_compare(a.name, b.name))
  infos
}

///|
/// Python's string order: by code point, a prefix first.
fn lexical_compare(a : String, b : String) -> Int32 {
  let n = if a.length() < b.length() { a.length() } else { b.length() }
  for i in 0..<n {
    let c = a[i].to_int() - b[i].to_int()
    if c != 0 {
      return c
    }
  }
  a.length() - b.length()
}

///|
/// The font in the file at `path`, or None if it is not a font.
pub fn FontManager::check_font(
  self : FontManager,
  path : String,
) -> SystemFont? raise OcctError {
  ignore(self)
  font_or_none(raw_font_check(@utf8.encode(path)))
}

///|
/// The registered font called `name` (a name or alias) in `style`; if there
/// is none, OpenCascade falls back to another font (None only when there are
/// no fonts at all).
pub fn FontManager::find_font(
  self : FontManager,
  name : String,
  style : @enums.FontStyle,
) -> SystemFont? raise OcctError {
  ignore(self)
  font_or_none(raw_font_find(@utf8.encode(name), style_index(style)))
}

///|
/// Register every face of the font file at `path`; returns their names
/// (empty if the file is not a font).
pub fn FontManager::register_font(
  self : FontManager,
  path : String,
  override_~ : Bool = false,
  single_stroke~ : Bool = false,
) -> Array[String] raise OcctError {
  ignore(self)
  read_buffer(raw_font_register(@utf8.encode(path), override_, single_stroke)).strings()
}

///|
/// Register every .ttf, .otf and .ttc font of the folder `path`; returns
/// the names of their faces.
pub fn FontManager::register_folder(
  self : FontManager,
  path : String,
  override_~ : Bool = false,
  single_stroke~ : Bool = false,
) -> Array[String] raise OcctError {
  ignore(self)
  read_buffer(
    raw_font_register_folder(@utf8.encode(path), override_, single_stroke),
  ).strings()
}

///|
/// The available fonts by name and style (build123d `available_fonts()`).
pub fn available_fonts() -> Array[FontInfo] raise OcctError {
  FontManager::new().available_fonts()
}

// ---------------------------------------------------------------------------
// Text

///|
/// Resolve a requested font to its name, its file for `font_style`, and the
/// system font (build123d `Compound.resolve_font`). A `font_path` that holds
/// a font is registered first (replacing a font of the same name), and the
/// face named `font` in it, or its first face, is used.
pub fn Compound::resolve_font(
  font~ : String = "Arial",
  font_path? : String,
  font_style~ : @enums.FontStyle = Regular,
) -> (String, String, SystemFont) raise {
  let manager = FontManager::new()
  let mut selected = font
  if font_path is Some(path) &&
    path != "" &&
    manager.check_font(path) is Some(_) {
    let names = manager.register_font(path, override_=true)
    if !names.is_empty() {
      selected = if names.contains(font) { font } else { names[0] }
    }
  }
  match manager.find_font(selected, font_style) {
    Some(system_font) =>
      (system_font.name, system_font.font_path(font_style), system_font)
    None => raise OcctError("No fonts are available")
  }
}

///|
fn horizontal_code(align : @enums.TextAlign) -> Int32? {
  match align {
    Left => Some(0)
    Center => Some(1)
    Right => Some(2)
    _ => None
  }
}

///|
fn vertical_code(align : @enums.TextAlign) -> Int32? {
  match align {
    Bottom => Some(0)
    Center => Some(1)
    Top => Some(2)
    TopFirstLine => Some(3)
    _ => None
  }
}

///|
/// A glyph moved onto `path` at relative `position` (its bottom centre on
/// the path, turned to follow it).
fn position_glyph(
  glyph : Shape,
  path : Shape,
  position : Double,
) -> Shape raise {
  let bbox = glyph.bounding_box()
  let face_bottom_center = @geometry.Vector::new(
    (bbox.min.x + bbox.max.x) / 2.0,
    0,
    0,
  )
  let relative = position + face_bottom_center.x / path.length_1d()
  let (tangent, wire_position) = match path {
    Edge(e) => (e.tangent_at(position=relative), e.position_at(relative))
    Wire(w) => (w.tangent_at(position=relative), w.position_at(relative))
    _ => raise value_error("text_path must be an Edge or a Wire")
  }
  let wire_angle = @geometry.Vector::new(1, 0, 0).get_signed_angle(tangent)
  glyph
  .translate(wire_position - face_bottom_center)
  .rotate(
    @geometry.Axis::new(wire_position, @geometry.Vector::new(0, 0, 1)),
    -wire_angle,
  )
}

///|
/// A face of the combined edges, flipped to face +z.
fn up_facing_face(edges : Array[Edge]) -> Face raise {
  let face = Face::new(Wire::combine(edges.map(e => (e : &AnyShape)))[0])
  if face.normal_at().z < 0.0 {
    face.negate()
  } else {
    face
  }
}

///|
/// Text in the XY plane, optionally following a path (build123d
/// `Compound.make_text`).
///
/// `font` names an installed font (or "singleline", build123d's bundled
/// single-line font); `font_path` a font file to use instead. `text_align`
/// places the text against its origin (horizontal LEFT, CENTER or RIGHT;
/// vertical BOTTOM, CENTER, TOP or TOPFIRSTLINE); `align` then aligns its
/// bounding box. With `text_path` (an Edge or Wire) each glyph is placed on
/// the path, starting at `position_on_path` (0 to 1). Single-line fonts give
/// edges; with `single_line_width` > 0 they are outlined into faces that
/// wide.
pub fn Compound::make_text(
  txt : String,
  font_size : Double,
  font~ : String = "Arial",
  font_path? : String,
  font_style~ : @enums.FontStyle = Regular,
  text_align~ : (@enums.TextAlign, @enums.TextAlign) = (Center, Center),
  align? : (@enums.Align, @enums.Align),
  position_on_path~ : Double = 0.0,
  text_path? : &AnyShape,
  single_line_width~ : Double = 0.0,
) -> Compound raise {
  let (resolved_font, _, system_font) = Compound::resolve_font(
    font~,
    font_path?,
    font_style~,
  )
  let horiz_align = match horizontal_code(text_align.0) {
    Some(code) => code
    None =>
      raise value_error(
        "Horizontal TextAlign must be LEFT, CENTER, or RIGHT. Got \{text_align.0.to_str()}",
      )
  }
  let vert_align = match vertical_code(text_align.1) {
    Some(code) => code
    None =>
      raise value_error(
        "Vertical TextAlign must be BOTTOM, CENTER, TOP, or TOPFIRSTLINE. Got \{text_align.1.to_str()}",
      )
  }
  let raw = raw_make_text(
    @utf8.encode(txt),
    font_size,
    @utf8.encode(resolved_font),
    style_index(font_style),
    horiz_align,
    vert_align,
  )
  let mut text_flat : Compound = typed(raw, ShapeType::Compound, "text")
  // Align the text from the bounding box
  if align is Some((ax, ay)) && !text_flat.is_empty() {
    text_flat = text_flat.translate(
      text_flat.bounding_box().to_align_offset([ax, ay]),
    )
  }
  // Place text on path
  if text_path is Some(path) {
    let path = Shape::of_any(path)
    // checked here, so it is checked even with no glyphs to place
    if !(path is Edge(_) || path is Wire(_)) {
      raise value_error("text_path must be an Edge or a Wire")
    }
    let glyphs = text_flat.get_top_level_shapes().to_array()
    let placed = glyphs.map(g => position_glyph(g, path, position_on_path))
    text_flat = Compound::new(placed.map(g => g.as_any()))
  }
  // Outline single line text: offset_2d's distance is a radius, the width a
  // diameter
  if system_font.single_stroke && single_line_width > 0.0 {
    let outline = text_flat
      .edges()
      .to_array()
      .map(e => {
        up_facing_face(e.offset_2d(single_line_width / 2.0).edges().to_array())
      })
    // The outlines of neighbouring strokes overlap. They are fused without
    // a fuzzy tolerance, which leaves some of them overlapping.
    text_flat = if outline.length() > 1 {
      let merged = outline[0].fuse(
        outline[1:].to_owned().map(f => (f : &AnyShape)),
      )
      Compound::new(
        merged.get_top_level_shapes().to_array().map(s => s.as_any()),
      )
    } else {
      Compound::new(outline.map(f => (f : &AnyShape)))
    }
    if text_flat.get_top_level_shapes().iter().any(s => !s.is_valid()) {
      raise value_error(
        "single_line_width (\{single_line_width}) is too large for the text and produces invalid faces. Try a smaller width",
      )
    }
  }
  text_flat
}

///|
/// The coordinate system triad: X, Y and Z axes `axes_scale` long with
/// arrow heads and single-line labels (build123d `Compound.make_triad`,
/// which returns a Curve).
pub fn Compound::make_triad(axes_scale : Double) -> Compound raise {
  let v = @geometry.Vector::new
  let x_axis = Edge::make_line(v(0, 0, 0), v(axes_scale, 0, 0))
  let y_axis = Edge::make_line(v(0, 0, 0), v(0, axes_scale, 0))
  let z_axis = Edge::make_line(v(0, 0, 0), v(0, 0, axes_scale))
  let arrow_arc = Edge::make_spline(
    [v(0, 0, 0), v(-axes_scale / 20.0, axes_scale / 30.0, 0)],
    tangents=[v(-1, 0, 0), v(-1, 1.5, 0)],
  )
  let arrow = Wire::new([
    arrow_arc,
    arrow_arc.mirror(mirror_plane=@geometry.Plane::xz()),
  ])
  let at_end = (e : Edge) => {
    @geometry.Location::new(position=e.position_at(1.0))
  }
  let x_label = Compound::make_text(
      "X",
      axes_scale / 4.0,
      font="singleline",
      align=(Min, Center),
    )
    .moved(at_end(x_axis))
    .edges()
  let y_label = Compound::make_text(
      "Y",
      axes_scale / 4.0,
      font="singleline",
      align=(Min, Center),
    )
    .rotate(@geometry.Axis::z(), 90.0)
    .moved(at_end(y_axis))
    .edges()
  let z_label = Compound::make_text(
      "Z",
      axes_scale / 4.0,
      font="singleline",
      align=(Center, Min),
    )
    .rotate(@geometry.Axis::y(), 90.0)
    .rotate(@geometry.Axis::x(), 90.0)
    .moved(at_end(z_axis))
    .edges()
  let parts : Array[&AnyShape] = [
    x_axis,
    y_axis,
    z_axis,
    arrow.moved(at_end(x_axis)),
    arrow.rotate(@geometry.Axis::z(), 90.0).moved(at_end(y_axis)),
    arrow.rotate(@geometry.Axis::y(), -90.0).moved(at_end(z_axis)),
  ]
  for labels in [x_label, y_label, z_label] {
    for e in labels {
      parts.push(e)
    }
  }
  Compound::new(parts)
}
