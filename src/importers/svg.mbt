// build123d's import_svg and import_svg_as_buildline_code (importers.py).
//
// build123d reads SVG documents with ocpsvg, which parses them with
// svgelements; import_svg_as_buildline_code reads paths with svgpathtools.
// Here a small XML reader and an SVG interpreter take their place, following
// svgelements' rules (inherited presentation attributes, <style> sheets with
// tag/#id/.class selectors, transforms of nested groups and <use>, viewport
// transforms of <svg> with units at 25.4 ppi, display/visibility), and the
// geometry is made as ocpsvg makes it (shim/svg_shim.cpp): lines, Béziers
// and arcs of ellipses as edges, one wire per subpath, faces of filled
// shapes with holes by even-odd nesting, then the document transform.
//
// API differences:
// - `import_svg` takes a file name; `import_svg_text` takes the document
//   itself (build123d also accepts a text stream). Both return
//   `ShapeList[@topology.Shape]` of Wires and Faces.
// - `align` is a pair of `Align` (or None); build123d also takes one Align.
// - Transforms are applied once, exactly (svgelements cannot "reify" rotated
//   rectangles and ocpsvg then applies their transform a second time; skewed
//   circles become exact ellipses rather than B-splines).
// - `import_svg_as_buildline_code` writes MoonBit code for this port's
//   BuildLine (`let name = @build123d.BuildLine(l => { l.add(...) })`)
//   instead of Python; the builder name must be a MoonBit identifier.

// ---------------------------------------------------------------------------
// XML

///|
priv struct XmlElem {
  qname : String // the name as written ("svg:path")
  tag : String // svgelements' tag: SVG namespace removed, others "{uri}local"
  attrs : Map[String, String] // names resolved as ElementTree does ("{uri}local")
  children : Array[XmlElem]
  text : String // the element's own character data
}

///|
priv struct XmlParser {
  src : Array[Char]
  mut pos : Int32
}

///|
fn svg_error(msg : String) -> Error {
  @geometry.ValueError(msg)
}

///|
fn chars_text(src : Array[Char], start : Int32, end : Int32) -> String {
  let sb = StringBuilder()
  for i in start..<end {
    sb.write_char(src[i])
  }
  sb.to_string()
}

///|
fn tail(s : String, i : Int32) -> String {
  s.clamped_view(start=i, end=s.length()).to_owned()
}

///|
fn head(s : String, i : Int32) -> String {
  s.clamped_view(start=0, end=i).to_owned()
}

///|
fn XmlParser::starts(self : XmlParser, s : String) -> Bool {
  let mut i = self.pos
  for c in s {
    if i >= self.src.length() || self.src[i] != c {
      return false
    }
    i += 1
  }
  true
}

///|
fn XmlParser::skip_past(self : XmlParser, s : String) -> Unit raise {
  while self.pos < self.src.length() {
    if self.starts(s) {
      self.pos += s.length()
      return
    }
    self.pos += 1
  }
  raise svg_error("XML: unclosed \{s}")
}

///|
fn is_xml_space(c : Char) -> Bool {
  c == ' ' || c == '\t' || c == '\n' || c == '\r'
}

///|
fn XmlParser::skip_space(self : XmlParser) -> Unit {
  while self.pos < self.src.length() && is_xml_space(self.src[self.pos]) {
    self.pos += 1
  }
}

///|
fn XmlParser::name(self : XmlParser) -> String raise {
  let start = self.pos
  while self.pos < self.src.length() {
    let c = self.src[self.pos]
    if is_xml_space(c) || c == '/' || c == '>' || c == '=' {
      break
    }
    self.pos += 1
  }
  if self.pos == start {
    raise svg_error("XML: name expected at \{start}")
  }
  chars_text(self.src, start, self.pos)
}

///|
/// A Unicode scalar value: a code point that is not a surrogate.
fn is_scalar_value(v : Int32) -> Bool {
  v >= 0 && v <= 0x10FFFF && !(v >= 0xD800 && v <= 0xDFFF)
}

///|
/// Character data with its entity references replaced.
fn xml_unescape(
  src : Array[Char],
  start : Int32,
  end : Int32,
  attr : Bool,
) -> String {
  let sb = StringBuilder()
  let mut i = start
  while i < end {
    let c = src[i]
    if c == '&' {
      let mut j = i + 1
      while j < end && src[j] != ';' && j - i < 12 {
        j += 1
      }
      if j < end && src[j] == ';' {
        let name = chars_text(src, i + 1, j)
        let decoded : Char? = match name {
          "lt" => Some('<')
          "gt" => Some('>')
          "amp" => Some('&')
          "quot" => Some('"')
          "apos" => Some('\'')
          _ =>
            if name.has_prefix("#x") || name.has_prefix("#X") {
              let mut v = 0
              let mut ok = name.length() > 2
              for k, ch in name {
                if k < 2 {
                  continue
                }
                match hex_value(ch) {
                  // no overflow: stop growing past the last code point
                  Some(d) => v = if v > 0x10FFFF { v } else { v * 16 + d }
                  None => ok = false
                }
              }
              if ok && is_scalar_value(v) {
                Some(Int32::unsafe_to_char(v))
              } else {
                None
              }
            } else if name.has_prefix("#") {
              let mut v = 0
              let mut ok = name.length() > 1
              for k, ch in name {
                if k < 1 {
                  continue
                }
                if ch >= '0' && ch <= '9' {
                  v = if v > 0x10FFFF {
                    v
                  } else {
                    v * 10 + (ch.to_int() - '0'.to_int())
                  }
                } else {
                  ok = false
                }
              }
              if ok && is_scalar_value(v) {
                Some(Int32::unsafe_to_char(v))
              } else {
                None
              }
            } else {
              None
            }
        }
        match decoded {
          Some(d) => {
            sb.write_char(d)
            i = j + 1
            continue
          }
          None => ()
        }
      }
    }
    // attribute values have their white space normalised (XML 3.3.3)
    sb.write_char(
      if attr && (c == '\t' || c == '\n' || c == '\r') {
        ' '
      } else {
        c
      },
    )
    i += 1
  }
  sb.to_string()
}

///|
fn hex_value(c : Char) -> Int32? {
  match c {
    '0'..<='9' => Some(c.to_int() - '0'.to_int())
    'a'..<='f' => Some(c.to_int() - 'a'.to_int() + 10)
    'A'..<='F' => Some(c.to_int() - 'A'.to_int() + 10)
    _ => None
  }
}

///|
/// "{uri}local" for a prefixed name whose prefix is declared.
fn resolve_name(
  name : String,
  ns : Map[String, String],
  use_default : Bool,
) -> String {
  match name.find(":") {
    Some(i) => {
      let prefix = head(name, i)
      let loc = tail(name, i + 1)
      if prefix == "xml" {
        "{http://www.w3.org/XML/1998/namespace}" + loc
      } else {
        match ns.get(prefix) {
          Some(uri) => "{" + uri + "}" + loc
          None => name
        }
      }
    }
    None =>
      if use_default {
        match ns.get("") {
          Some(uri) if uri != "" => "{" + uri + "}" + name
          _ => name
        }
      } else {
        name
      }
  }
}

///|
fn XmlParser::element(
  self : XmlParser,
  parent_ns : Map[String, String],
) -> XmlElem raise {
  self.pos += 1 // '<'
  let qname = self.name()
  let raw : Array[(String, String)] = []
  let mut empty = false
  while true {
    self.skip_space()
    if self.pos >= self.src.length() {
      raise svg_error("XML: unclosed element <\{qname}>")
    }
    let c = self.src[self.pos]
    if c == '/' && self.starts("/>") {
      self.pos += 2
      empty = true
      break
    }
    if c == '>' {
      self.pos += 1
      break
    }
    let attr = self.name()
    self.skip_space()
    if !self.starts("=") {
      raise svg_error("XML: '=' expected after \{attr}")
    }
    self.pos += 1
    self.skip_space()
    if self.pos >= self.src.length() {
      raise svg_error("XML: unclosed element <\{qname}>")
    }
    let quote = self.src[self.pos]
    if quote != '"' && quote != '\'' {
      raise svg_error("XML: quoted value expected for \{attr}")
    }
    let start = self.pos + 1
    let mut end = start
    while end < self.src.length() && self.src[end] != quote {
      end += 1
    }
    if end >= self.src.length() {
      raise svg_error("XML: unclosed attribute \{attr}")
    }
    raw.push((attr, xml_unescape(self.src, start, end, true)))
    self.pos = end + 1
  }
  // namespace declarations
  let mut ns = parent_ns
  let mut copied = false
  for kv in raw {
    let (k, v) = kv
    if k == "xmlns" || k.has_prefix("xmlns:") {
      if !copied {
        ns = Map::from_iter(parent_ns.iter())
        copied = true
      }
      ns[if k == "xmlns" { "" } else { tail(k, 6) }] = v
    }
  }
  let attrs : Map[String, String] = Map([])
  for kv in raw {
    let (k, v) = kv
    if k == "xmlns" || k.has_prefix("xmlns:") {
      continue
    }
    attrs[resolve_name(k, ns, false)] = v
  }
  let mut tag = resolve_name(qname, ns, true)
  let svg_ns = "{http://www.w3.org/2000/svg}"
  if tag.has_prefix(svg_ns) {
    tag = tail(tag, svg_ns.length())
  }
  let children = []
  let text = StringBuilder()
  if !empty {
    while true {
      if self.pos >= self.src.length() {
        raise svg_error("XML: unclosed element <\{qname}>")
      }
      if self.starts("</") {
        self.skip_past(">")
        break
      } else if self.starts("<!--") {
        self.skip_past("-->")
      } else if self.starts("<![CDATA[") {
        let start = self.pos + 9
        self.skip_past("]]>")
        text.write_string(chars_text(self.src, start, self.pos - 3))
      } else if self.starts("<?") {
        self.skip_past("?>")
      } else if self.starts("<!") {
        self.skip_past(">")
      } else if self.src[self.pos] == '<' {
        children.push(self.element(ns))
      } else {
        let start = self.pos
        while self.pos < self.src.length() && self.src[self.pos] != '<' {
          self.pos += 1
        }
        text.write_string(xml_unescape(self.src, start, self.pos, false))
      }
    }
  }
  { qname, tag, attrs, children, text: text.to_string(), }
}

///|
/// The root element of an XML document.
fn parse_xml(text : String) -> XmlElem raise {
  let src = []
  for c in text {
    src.push(c)
  }
  let p : XmlParser = { src, pos: 0, }
  if src.length() > 0 && src[0] == '\u{feff}' {
    p.pos = 1
  }
  while true {
    p.skip_space()
    if p.pos >= src.length() {
      raise svg_error("XML: no root element")
    }
    if p.starts("<?") {
      p.skip_past("?>")
    } else if p.starts("<!--") {
      p.skip_past("-->")
    } else if p.starts("<!") {
      // DOCTYPE, possibly with an internal subset
      let mut depth = 0
      while p.pos < src.length() {
        let c = src[p.pos]
        p.pos += 1
        if c == '[' {
          depth += 1
        } else if c == ']' {
          depth -= 1
        } else if c == '>' && depth <= 0 {
          break
        }
      }
    } else if src[p.pos] == '<' {
      return p.element(Map([]))
    } else {
      raise svg_error("XML: unexpected text before the root element")
    }
  }
  panic()
}

// ---------------------------------------------------------------------------
// Numbers, lengths, transforms

///|
#derive(Eq)
priv struct Pt {
  x : Double
  y : Double
}

///|
/// svgelements' Point equality (to within 1e-12).
fn same_point(a : Pt, b : Pt) -> Bool {
  (a.x - b.x).abs() <= 1.0e-12 && (a.y - b.y).abs() <= 1.0e-12
}

///|
fn pt(x : Double, y : Double) -> Pt {
  { x, y, }
}

///|
fn Pt::add(self : Pt, o : Pt) -> Pt {
  { x: self.x + o.x, y: self.y + o.y, }
}

///|
fn Pt::sub(self : Pt, o : Pt) -> Pt {
  { x: self.x - o.x, y: self.y - o.y, }
}

///|
fn Pt::scale(self : Pt, s : Double) -> Pt {
  { x: self.x * s, y: self.y * s, }
}

///|
fn Pt::dot(self : Pt, o : Pt) -> Double {
  self.x * o.x + self.y * o.y
}

///|
fn Pt::len(self : Pt) -> Double {
  (self.x * self.x + self.y * self.y).sqrt()
}

///|
/// A scanner of the numbers of path data, points, transforms and lengths.
priv struct NumScan {
  src : Array[Char]
  mut pos : Int32
}

///|
fn NumScan::new(s : String) -> NumScan {
  let src = []
  for c in s {
    src.push(c)
  }
  { src, pos: 0, }
}

///|
fn NumScan::at_end(self : NumScan) -> Bool {
  self.pos >= self.src.length()
}

///|
fn NumScan::peek(self : NumScan) -> Char {
  if self.pos < self.src.length() {
    self.src[self.pos]
  } else {
    '\u{0}'
  }
}

///|
fn is_wsp(c : Char) -> Bool {
  c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\u{c}'
}

///|
fn NumScan::skip_sep(self : NumScan) -> Unit {
  while !self.at_end() && (is_wsp(self.peek()) || self.peek() == ',') {
    self.pos += 1
  }
}

///|
fn is_digit(c : Char) -> Bool {
  c >= '0' && c <= '9'
}

///|
/// A number ([-+]?digits[.digits][e[-+]digits]) at the scan position, or
/// None (position unchanged).
fn NumScan::number(self : NumScan) -> Double? {
  let src = self.src
  let n = src.length()
  let mut i = self.pos
  let sb = StringBuilder()
  if i < n && (src[i] == '-' || src[i] == '+') {
    if src[i] == '-' {
      sb.write_char('-')
    }
    i += 1
  }
  let mut digits = 0
  while i < n && is_digit(src[i]) {
    sb.write_char(src[i])
    i += 1
    digits += 1
  }
  if digits == 0 {
    sb.write_char('0')
  }
  if i < n && src[i] == '.' && i + 1 < n && is_digit(src[i + 1]) {
    sb.write_char('.')
    i += 1
    while i < n && is_digit(src[i]) {
      sb.write_char(src[i])
      i += 1
      digits += 1
    }
  } else if i < n && src[i] == '.' && digits > 0 {
    i += 1 // "5." is 5
  }
  if digits == 0 {
    return None
  }
  if i < n && (src[i] == 'e' || src[i] == 'E') {
    let mut j = i + 1
    let exp = StringBuilder()
    if j < n && (src[j] == '-' || src[j] == '+') {
      if src[j] == '-' {
        exp.write_char('-')
      }
      j += 1
    }
    if j < n && is_digit(src[j]) {
      while j < n && is_digit(src[j]) {
        exp.write_char(src[j])
        j += 1
      }
      sb.write_char('e')
      sb.write_string(exp.to_string())
      i = j
    }
  }
  self.pos = i
  Some(@string.parse_double(sb.to_string())) catch {
    _ => None
  }
}

///|
/// Every number in `s`, in order (other characters skipped).
fn numbers_in(s : String) -> Array[Double] {
  let scan = NumScan::new(s)
  let out = []
  while !scan.at_end() {
    match scan.number() {
      Some(v) => out.push(v)
      None => scan.pos += 1
    }
  }
  out
}

///|
/// The value of an SVG length in user units: svgelements' Length.value at
/// 25.4 pixels per inch (so millimetres are units); percentages are of
/// `relative`.
fn svg_length(s : String, relative : Double) -> Double? {
  let scan = NumScan::new(s.trim(chars=" \t\n\r").to_owned())
  match scan.number() {
    None => None
    Some(v) => {
      let unit = chars_text(scan.src, scan.pos, scan.src.length()).trim(
        chars=" \t\n\r",
      )
      let ppi = 25.4
      Some(
        match unit.to_owned() {
          "mm" => v * ppi * 0.0393701
          "cm" => v * ppi * 0.393701
          "in" => v * ppi
          "pt" => v * 4.0 / 3.0
          "pc" => v * 16.0
          "%" => v / 100.0 * relative
          _ => v
        },
      )
    }
  }
}

///|
/// An affine map: (x, y) -> (a x + c y + e, b x + d y + f).
priv struct Mat {
  a : Double
  b : Double
  c : Double
  d : Double
  e : Double
  f : Double
}

///|
fn Mat::identity() -> Mat {
  { a: 1, b: 0, c: 0, d: 1, e: 0, f: 0, }
}

///|
/// `self * n`: n applied first.
fn Mat::mul(self : Mat, n : Mat) -> Mat {
  {
    a: self.a * n.a + self.c * n.b,
    b: self.b * n.a + self.d * n.b,
    c: self.a * n.c + self.c * n.d,
    d: self.b * n.c + self.d * n.d,
    e: self.a * n.e + self.c * n.f + self.e,
    f: self.b * n.e + self.d * n.f + self.f,
  }
}

///|
fn Mat::apply(self : Mat, p : Pt) -> Pt {
  {
    x: self.a * p.x + self.c * p.y + self.e,
    y: self.b * p.x + self.d * p.y + self.f,
  }
}

///|
fn Mat::apply_vec(self : Mat, p : Pt) -> Pt {
  { x: self.a * p.x + self.c * p.y, y: self.b * p.x + self.d * p.y, }
}

///|
fn deg(v : Double) -> Double {
  v * @math.PI / 180.0
}

///|
/// An SVG transform list ("translate(5 15) rotate(30)"): the first one is
/// applied last.
fn parse_transform(s : String) -> Mat {
  let src = []
  for c in s {
    src.push(c)
  }
  let mut m = Mat::identity()
  let mut i = 0
  let n = src.length()
  while i < n {
    // a name followed by "(" ... ")"
    if !src[i].is_ascii_alphabetic() {
      i += 1
      continue
    }
    let start = i
    while i < n && src[i].is_ascii_alphabetic() {
      i += 1
    }
    let name = chars_text(src, start, i).to_lower()
    while i < n && is_wsp(src[i]) {
      i += 1
    }
    if i >= n || src[i] != '(' {
      continue
    }
    let open = i + 1
    while i < n && src[i] != ')' {
      i += 1
    }
    let args = numbers_in(chars_text(src, open, i))
    i += 1
    let arg = fn(k : Int32, default : Double) {
      if k < args.length() {
        args[k]
      } else {
        default
      }
    }
    let t : Mat? = match name {
      "matrix" =>
        if args.length() >= 6 {
          Some({
            a: args[0],
            b: args[1],
            c: args[2],
            d: args[3],
            e: args[4],
            f: args[5],
          })
        } else {
          None
        }
      "translate" => Some({ ..Mat::identity(), e: arg(0, 0), f: arg(1, 0), })
      "scale" => {
        let sx = arg(0, 1)
        Some({ ..Mat::identity(), a: sx, d: arg(1, sx), })
      }
      "rotate" => {
        let r = deg(arg(0, 0))
        let (cx, cy) = (arg(1, 0), arg(2, 0))
        let rot : Mat = {
          a: @math.cos(r),
          b: @math.sin(r),
          c: -@math.sin(r),
          d: @math.cos(r),
          e: 0,
          f: 0,
        }
        let to : Mat = { ..Mat::identity(), e: cx, f: cy, }
        let back : Mat = { ..Mat::identity(), e: -cx, f: -cy, }
        Some(to.mul(rot).mul(back))
      }
      "skewx" => Some({ ..Mat::identity(), c: @math.tan(deg(arg(0, 0))), })
      "skewy" => Some({ ..Mat::identity(), b: @math.tan(deg(arg(0, 0))), })
      _ => None
    }
    match t {
      Some(t) => m = m.mul(t)
      None => ()
    }
  }
  m
}

// ---------------------------------------------------------------------------
// Path data

///|
/// A segment of path data in absolute coordinates.
priv enum PSeg {
  PMove(Pt)
  PLine(Pt, Pt)
  PQuad(Pt, Pt, Pt)
  PCubic(Pt, Pt, Pt, Pt)
  PArc(Pt, Pt, Double, Double, Double, Bool, Bool) // start, end, rx, ry, rotation (deg), large, sweep
  PClose(Pt, Pt)
}

///|
/// The segments of SVG path data, and the error that stopped the parse (the
/// segments before it are kept, as svgelements keeps them).
fn parse_path_data(d : String) -> (Array[PSeg], String?) {
  let s = NumScan::new(d)
  let segs : Array[PSeg] = []
  let mut cur = pt(0, 0)
  let mut start = pt(0, 0)
  let mut cmd = '\u{0}'
  let mut last_cubic : Pt? = None // second control point of the last C/S
  let mut last_quad : Pt? = None // control point of the last Q/T
  let fail = fn(msg : String) -> (Array[PSeg], String?) {
    (segs, Some("could not make svg path from: '\{d}' (\{msg})"))
  }
  while true {
    s.skip_sep()
    if s.at_end() {
      break
    }
    let c = s.peek()
    if c.is_ascii_alphabetic() && c != 'e' && c != 'E' {
      if !"MmLlHhVvCcSsQqTtAaZz".contains_char(c) {
        return fail("unknown command \{c}")
      }
      s.pos += 1
      cmd = c
      if c == 'Z' || c == 'z' {
        segs.push(PClose(cur, start))
        cur = start
        last_cubic = None
        last_quad = None
        continue
      }
    } else if cmd == '\u{0}' || cmd == 'Z' || cmd == 'z' {
      return fail("command expected")
    } else if cmd == 'M' {
      cmd = 'L'
    } else if cmd == 'm' {
      cmd = 'l'
    }
    let rel = cmd.is_ascii_lowercase()
    let num = fn() -> Double? {
      s.skip_sep()
      s.number()
    }
    let point = fn() -> Pt? {
      match (num(), num()) {
        (Some(x), Some(y)) =>
          Some(if rel { pt(cur.x + x, cur.y + y) } else { pt(x, y) })
        _ => None
      }
    }
    let flag = fn() -> Bool? {
      s.skip_sep()
      match s.peek() {
        '0' => {
          s.pos += 1
          Some(false)
        }
        '1' => {
          s.pos += 1
          Some(true)
        }
        _ => None
      }
    }
    let mut cubic : Pt? = None
    let mut quad : Pt? = None
    match cmd {
      'M' | 'm' =>
        match point() {
          Some(p) => {
            segs.push(PMove(p))
            cur = p
            start = p
          }
          None => return fail("M needs 2 numbers")
        }
      'L' | 'l' =>
        match point() {
          Some(p) => {
            segs.push(PLine(cur, p))
            cur = p
          }
          None => return fail("L needs 2 numbers")
        }
      'H' | 'h' =>
        match num() {
          Some(x) => {
            let p = pt(if rel { cur.x + x } else { x }, cur.y)
            segs.push(PLine(cur, p))
            cur = p
          }
          None => return fail("H needs a number")
        }
      'V' | 'v' =>
        match num() {
          Some(y) => {
            let p = pt(cur.x, if rel { cur.y + y } else { y })
            segs.push(PLine(cur, p))
            cur = p
          }
          None => return fail("V needs a number")
        }
      'C' | 'c' =>
        match (point(), point(), point()) {
          (Some(c1), Some(c2), Some(p)) => {
            segs.push(PCubic(cur, c1, c2, p))
            cubic = Some(c2)
            cur = p
          }
          _ => return fail("C needs 6 numbers")
        }
      'S' | 's' =>
        match (point(), point()) {
          (Some(c2), Some(p)) => {
            let c1 = match last_cubic {
              Some(prev) => cur.add(cur.sub(prev))
              None => cur
            }
            segs.push(PCubic(cur, c1, c2, p))
            cubic = Some(c2)
            cur = p
          }
          _ => return fail("S needs 4 numbers")
        }
      'Q' | 'q' =>
        match (point(), point()) {
          (Some(c1), Some(p)) => {
            segs.push(PQuad(cur, c1, p))
            quad = Some(c1)
            cur = p
          }
          _ => return fail("Q needs 4 numbers")
        }
      'T' | 't' =>
        match point() {
          Some(p) => {
            let c1 = match last_quad {
              Some(prev) => cur.add(cur.sub(prev))
              None => cur
            }
            segs.push(PQuad(cur, c1, p))
            quad = Some(c1)
            cur = p
          }
          None => return fail("T needs 2 numbers")
        }
      'A' | 'a' =>
        match (num(), num(), num()) {
          (Some(rx), Some(ry), Some(rot)) =>
            match (flag(), flag(), point()) {
              (Some(large), Some(sweep), Some(p)) => {
                segs.push(PArc(cur, p, rx, ry, rot, large, sweep))
                cur = p
              }
              _ => return fail("A needs flags and an end point")
            }
          _ => return fail("A needs 7 numbers")
        }
      _ => return fail("unexpected \{cmd}")
    }
    last_cubic = cubic
    last_quad = quad
  }
  (segs, None)
}

///|
/// The centre parametrisation of an SVG arc (SVG 1.1 F.6.5): centre, radii
/// (scaled up when too small), start angle and sweep, in radians.
fn arc_center(
  s : Pt,
  e : Pt,
  rx : Double,
  ry : Double,
  rotation : Double,
  large : Bool,
  sweep : Bool,
) -> (Pt, Double, Double, Double, Double) {
  let mut rx = rx.abs()
  let mut ry = ry.abs()
  let phi = deg(rotation)
  let (cp, sp) = (@math.cos(phi), @math.sin(phi))
  let dx2 = (s.x - e.x) / 2.0
  let dy2 = (s.y - e.y) / 2.0
  let x1p = cp * dx2 + sp * dy2
  let y1p = -sp * dx2 + cp * dy2
  let lam = x1p * x1p / (rx * rx) + y1p * y1p / (ry * ry)
  if lam > 1.0 {
    rx = rx * lam.sqrt()
    ry = ry * lam.sqrt()
  }
  let rx2 = rx * rx
  let ry2 = ry * ry
  let num = rx2 * ry2 - rx2 * y1p * y1p - ry2 * x1p * x1p
  let den = rx2 * y1p * y1p + ry2 * x1p * x1p
  let mut coef = if den == 0.0 || num <= 0.0 { 0.0 } else { (num / den).sqrt() }
  if large == sweep {
    coef = -coef
  }
  let cxp = coef * rx * y1p / ry
  let cyp = -coef * ry * x1p / rx
  let cx = cp * cxp - sp * cyp + (s.x + e.x) / 2.0
  let cy = sp * cxp + cp * cyp + (s.y + e.y) / 2.0
  let u1 = pt((x1p - cxp) / rx, (y1p - cyp) / ry)
  let u2 = pt((-x1p - cxp) / rx, (-y1p - cyp) / ry)
  let theta = @math.atan2(u1.y, u1.x)
  let mut delta = @math.atan2(u1.x * u2.y - u1.y * u2.x, u1.dot(u2))
  if !sweep && delta > 0.0 {
    delta -= 2.0 * @math.PI
  } else if sweep && delta < 0.0 {
    delta += 2.0 * @math.PI
  }
  (pt(cx, cy), rx, ry, theta, delta)
}

// ---------------------------------------------------------------------------
// Geometry (as ocpsvg makes it)

///|
/// A segment in document coordinates. An arc or ellipse is
/// P(t) = centre + U cos t + V sin t.
priv enum Seg {
  SLine(Pt, Pt)
  SQuad(Pt, Pt, Pt)
  SCubic(Pt, Pt, Pt, Pt)
  SArc(Pt, Pt, Pt, Double, Double) // centre, U, V, t0, t1
  SFull(Pt, Pt, Pt) // centre, U, V: a whole circle or ellipse
}

///|
priv struct Subpath {
  segs : Array[Seg]
  closed : Bool
}

///|
/// ocpsvg continuous subpaths (svgelements `as_subpaths`): split at every
/// move and after every close, `closed` if the last segment closes it; empty lines (and arcs) left out.
fn subpaths_of(psegs : Array[PSeg], m : Mat) -> Array[Subpath] {
  let out : Array[Subpath] = []
  let mut segs : Array[Seg] = []
  let mut closed = false
  let mut started = false
  let flush = fn() { if started { out.push({ segs, closed, }) } }
  for p in psegs {
    match p {
      PMove(_) => {
        flush()
        segs = []
        closed = false
        started = true
        continue
      }
      _ => ()
    }
    started = true
    closed = p is PClose(_, _)
    match p {
      PLine(a, b) | PClose(a, b) =>
        if !same_point(a, b) {
          segs.push(SLine(m.apply(a), m.apply(b)))
        }
      PQuad(a, b, c) => segs.push(SQuad(m.apply(a), m.apply(b), m.apply(c)))
      PCubic(a, b, c, d) =>
        segs.push(SCubic(m.apply(a), m.apply(b), m.apply(c), m.apply(d)))
      PArc(s, e, rx, ry, rot, large, sweep) =>
        if same_point(s, e) {
          ()
        } else if rx == 0.0 || ry == 0.0 {
          segs.push(SLine(m.apply(s), m.apply(e)))
        } else {
          let (c, rx, ry, theta, delta) = arc_center(
            s, e, rx, ry, rot, large, sweep,
          )
          let phi = deg(rot)
          let u = pt(@math.cos(phi), @math.sin(phi)).scale(rx)
          let v = pt(-@math.sin(phi), @math.cos(phi)).scale(ry)
          segs.push(
            SArc(
              m.apply(c),
              m.apply_vec(u),
              m.apply_vec(v),
              theta,
              theta + delta,
            ),
          )
        }
      PMove(_) => ()
    }
    // svgelements' as_subpaths also ends a subpath at each close: what
    // follows a Z without an M is the next subpath
    if closed {
      flush()
      segs = []
      closed = false
      started = false
    }
  }
  flush()
  out
}

///|
/// The principal axes of the ellipse c + U cos t + V sin t: major axis
/// direction, major and minor radii, and the map t -> u = sigma (t - t0) to
/// the parameter of that ellipse.
fn principal_axes(u : Pt, v : Pt) -> (Pt, Double, Double, Double, Double) {
  let mut ts = 0.5 * @math.atan2(2.0 * u.dot(v), u.dot(u) - v.dot(v))
  let mut a = u.scale(@math.cos(ts)).add(v.scale(@math.sin(ts)))
  let mut b = v.scale(@math.cos(ts)).sub(u.scale(@math.sin(ts)))
  if a.len() < b.len() {
    ts += @math.PI / 2.0
    let a0 = a
    a = b
    b = a0.scale(-1.0)
  }
  let big = a.len()
  let small = b.len()
  let xdir = a.scale(1.0 / big)
  let ydir = pt(-xdir.y, xdir.x)
  let sigma = if b.dot(ydir) >= 0.0 { 1.0 } else { -1.0 }
  (xdir, big, small, ts, sigma)
}

///|
/// The 9 doubles of a segment for the shim (see shim/svg.spec).
fn encode_seg(seg : Seg, out : Array[Double]) -> Unit {
  let row = match seg {
    SLine(a, b) => [0.0, a.x, a.y, b.x, b.y]
    SQuad(a, b, c) => [1.0, a.x, a.y, b.x, b.y, c.x, c.y]
    SCubic(a, b, c, d) => [2.0, a.x, a.y, b.x, b.y, c.x, c.y, d.x, d.y]
    SArc(c, u, v, t0, t1) => {
      let (xdir, big, small, ts, sigma) = principal_axes(u, v)
      [
        3.0,
        c.x,
        c.y,
        xdir.x,
        xdir.y,
        big,
        small,
        sigma * (t0 - ts),
        sigma * (t1 - ts),
      ]
    }
    SFull(c, u, v) => {
      let (xdir, big, small, _, _) = principal_axes(u, v)
      if (big - small).abs() <= 1.0e-9 * big {
        // a circle starts where its unit circle did
        let x = u.scale(1.0 / u.len())
        [4.0, c.x, c.y, x.x, x.y, u.len()]
      } else {
        [5.0, c.x, c.y, xdir.x, xdir.y, big, small]
      }
    }
  }
  for i in 0..<9 {
    out.push(if i < row.length() { row[i] } else { 0.0 })
  }
}

// ---------------------------------------------------------------------------
// The document (as svgelements reads it)

///|
/// One shape of the document, with its (inherited) attribute values.
priv struct SvgShape {
  subpaths : Array[Subpath]
  values : Map[String, String]
}

///|
priv struct SvgDoc {
  ids : Map[String, XmlElem]
  styles : Map[String, String]
  parse_display_none : Bool
  shapes : Array[SvgShape]
  mut width : Double // current viewport, for percentages
  mut height : Double
  mut root : Bool
  mut stop : Bool
  mut use_depth : Int32
  // ocpsvg ViewBox of the root <svg>: width, height, x, y
  mut viewbox : (Double, Double, Double, Double)
}

///|
fn collect_ids(e : XmlElem, ids : Map[String, XmlElem]) -> Unit {
  match e.attrs.get("id") {
    Some(id) => ids[id] = e
    None => ()
  }
  for c in e.children {
    collect_ids(c, ids)
  }
}

///|
fn display_none(values : Map[String, String]) -> Bool {
  match values.get("display") {
    Some(d) => d.to_lower() == "none"
    None => false
  }
}

///|
/// A `<style>` sheet: selector -> declarations.
fn add_styles(doc : SvgDoc, css : String) -> Unit {
  // comments out
  let src = []
  for c in css {
    src.push(c)
  }
  let clean = StringBuilder()
  let mut i = 0
  while i < src.length() {
    if src[i] == '/' && i + 1 < src.length() && src[i + 1] == '*' {
      i += 2
      while i + 1 < src.length() && !(src[i] == '*' && src[i + 1] == '/') {
        i += 1
      }
      i += 2
    } else if src[i] == '/' && i + 1 < src.length() && src[i + 1] == '/' {
      while i < src.length() && src[i] != '\n' {
        i += 1
      }
    } else {
      clean.write_char(src[i])
      i += 1
    }
  }
  let text = clean.to_string()
  for rule in text.split("}") {
    match rule.find("{") {
      Some(k) => {
        let rule = rule.to_owned()
        let key = head(rule, k).trim(chars=" \t\n\r").to_owned()
        let value = tail(rule, k + 1).trim(chars=" \t\n\r").to_owned()
        if value == "" {
          continue
        }
        for selector in key.split(",") {
          let sel = selector.trim(chars=" \t\n\r").to_owned()
          match doc.styles.get(sel) {
            None => doc.styles[sel] = value
            Some(old) =>
              doc.styles[sel] = if old.has_suffix(";") {
                old + value
              } else {
                old + ";" + value
              }
          }
        }
      }
      None => ()
    }
  }
}

///|
fn values_get_length(
  values : Map[String, String],
  key : String,
  relative : Double,
  default : Double,
) -> Double {
  match values.get(key) {
    Some(s) =>
      match svg_length(s, relative) {
        Some(v) => v
        None => default
      }
    None => default
  }
}

///|
/// svgelements' viewport transform of an <svg> element (SVG 2 8.2).
fn viewbox_transform(
  ex : Double,
  ey : Double,
  ew : Double,
  eh : Double,
  vb : Array[Double],
  aspect : String?,
) -> Mat {
  let (align, meet_or_slice) = match aspect {
    Some(a) => {
      let parts = a.split(" ").map(p => p.to_owned()).to_array()
      (parts[0], if parts.length() > 1 { parts[1] } else { "meet" })
    }
    None => ("xMidyMid", "meet")
  }
  let mut sx = ew / vb[2]
  let mut sy = eh / vb[3]
  if align != "none" && meet_or_slice == "meet" {
    let s = if sx < sy { sx } else { sy }
    sx = s
    sy = s
  } else if align != "none" && meet_or_slice == "slice" {
    let s = if sx > sy { sx } else { sy }
    sx = s
    sy = s
  }
  let mut tx = ex - vb[0] * sx
  let mut ty = ey - vb[1] * sy
  let align = align.to_lower()
  if align.contains("xmid") {
    tx += (ew - vb[2] * sx) / 2.0
  }
  if align.contains("xmax") {
    tx += ew - vb[2] * sx
  }
  if align.contains("ymid") {
    ty += (eh - vb[3] * sy) / 2.0
  }
  if align.contains("ymax") {
    ty += eh - vb[3] * sy
  }
  { a: sx, b: 0, c: 0, d: sy, e: tx, f: ty, }
}

///|
fn mat_string(m : Mat) -> String {
  "matrix(\{m.a} \{m.b} \{m.c} \{m.d} \{m.e} \{m.f})"
}

///|
fn walk_children(
  doc : SvgDoc,
  e : XmlElem,
  values : Map[String, String],
  render : Bool,
) -> Unit {
  for c in e.children {
    if doc.stop {
      return
    }
    walk(doc, c, values, render)
  }
}

///|
/// svgelements' SVG.parse, one element (and its subtree) at a time.
/// `render` is false inside <defs>, <clipPath> and <pattern>, where only
/// style sheets are read.
fn walk(
  doc : SvgDoc,
  e : XmlElem,
  parent : Map[String, String],
  render : Bool,
) -> Unit {
  if !doc.parse_display_none && display_none(parent) {
    return
  }
  let tag = e.tag
  if tag == "style" {
    add_styles(doc, e.text)
    return
  }
  let values : Map[String, String] = Map([])
  for k, v in parent {
    match k {
      "preserveAspectRatio" | "viewBox" | "id" | "class" | "clip-path" => ()
      _ => values[k] = v
    }
  }
  let attributes = Map::from_iter(e.attrs.iter())
  // style sheet rules, then the style attribute
  let style = StringBuilder()
  let add = fn(s : String) {
    if style.to_string() != "" {
      style.write_char(';')
    }
    style.write_string(s)
  }
  match doc.styles.get("*") {
    Some(s) => style.write_string(s)
    None => ()
  }
  match doc.styles.get(tag) {
    Some(s) => style.write_string(s)
    None => ()
  }
  match attributes.get("id") {
    Some(id) =>
      match doc.styles.get("#" + id) {
        Some(s) => add(s)
        None => ()
      }
    None => ()
  }
  match attributes.get("class") {
    Some(classes) =>
      for cls in classes.split(" ") {
        match doc.styles.get("." + cls.to_owned()) {
          Some(s) => add(s)
          None => ()
        }
        match doc.styles.get(tag + "." + cls.to_owned()) {
          Some(s) => add(s)
          None => ()
        }
      }
    None => ()
  }
  match attributes.get("style") {
    Some(s) => add(s)
    None => ()
  }
  for equate in style.to_string().split(";") {
    let parts = equate.split(":").to_array()
    if parts.length() == 2 {
      attributes[parts[0].trim(chars=" \t\n\r").to_owned()] = parts[1]
        .trim(chars=" \t\n\r")
        .to_owned()
    }
  }
  for key in ["fill", "stroke"] {
    if attributes.get(key) == Some("currentColor") {
      attributes[key] = match attributes.get("color") {
        Some(c) => c
        None => values.get("color").unwrap_or("black")
      }
    }
  }
  match (attributes.get("transform"), values.get("transform")) {
    (Some(t), Some(pt)) => attributes["transform"] = pt + " " + t
    _ => ()
  }
  for k, v in attributes {
    values[k] = v
  }
  if !doc.parse_display_none && display_none(values) {
    return
  }
  match tag {
    "svg" => {
      let (outer_w, outer_h) = (doc.width, doc.height)
      let vb = match values.get("viewBox") {
        Some(s) => {
          let n = numbers_in(s)
          if n.length() >= 4 {
            Some([n[0], n[1], n[2], n[3]])
          } else {
            None
          }
        }
        None => None
      }
      if doc.root {
        let (w, h) = match vb {
          Some(b) => (b[2], b[3])
          None => (1000.0, 1000.0)
        }
        doc.width = w
        doc.height = h
      }
      let w = values_get_length(values, "width", doc.width, doc.width)
      let h = values_get_length(values, "height", doc.height, doc.height)
      let x = values_get_length(values, "x", doc.width, 0)
      let y = values_get_length(values, "y", doc.height, 0)
      if doc.root {
        doc.root = false
        // ocpsvg _svg_dimensions and ViewBox
        let has_w = e.attrs.contains("width") || attributes.contains("width")
        let has_h = e.attrs.contains("height") || attributes.contains("height")
        let (dw, dh) = match vb {
          _ if has_w && has_h => (w, h)
          Some(b) if has_w => (w, b[3] * w / b[2])
          Some(b) if has_h => (b[2] * h / b[3], h)
          Some(b) => (b[2], b[3])
          None => (0.0, 0.0)
        }
        let (vx, vy) = match vb {
          Some(b) => (b[0] * dw / b[2], b[1] * dh / b[3])
          None => (0.0, 0.0)
        }
        doc.viewbox = (dw, dh, vx, vy)
      }
      match vb {
        Some(b) => {
          if w == 0.0 || h == 0.0 || b[2] == 0.0 || b[3] == 0.0 {
            doc.stop = true
            return
          }
          let vt = mat_string(
            viewbox_transform(x, y, w, h, b, values.get("preserveAspectRatio")),
          )
          values["transform"] = match values.get("transform") {
            Some(t) => t + " " + vt
            None => vt
          }
          doc.width = b[2]
          doc.height = b[3]
        }
        None => {
          doc.width = w
          doc.height = h
        }
      }
      walk_children(doc, e, values, render)
      doc.width = outer_w
      doc.height = outer_h
    }
    "g" => walk_children(doc, e, values, render)
    "defs" | "clipPath" | "pattern" => walk_children(doc, e, values, false)
    "use" => {
      let x = values_get_length(values, "x", doc.width, 0)
      let y = values_get_length(values, "y", doc.height, 0)
      if x != 0.0 || y != 0.0 {
        let t = "translate(\{x}, \{y})"
        values["transform"] = match values.get("transform") {
          Some(old) => old + " " + t
          None => t
        }
      }
      values.remove("x")
      values.remove("y")
      values.remove("width")
      values.remove("height")
      walk_children(doc, e, values, render)
      let href = match e.attrs.get("href") {
        Some(h) => Some(h)
        None => e.attrs.get("{http://www.w3.org/1999/xlink}href")
      }
      match href {
        Some(h) if h.has_prefix("#") && doc.use_depth < 32 =>
          match doc.ids.get(tail(h, 1)) {
            Some(target) => {
              doc.use_depth += 1
              walk(doc, target, values, render)
              doc.use_depth -= 1
            }
            None => ()
          }
        _ => ()
      }
    }
    "path" | "circle" | "ellipse" | "line" | "polyline" | "polygon" | "rect" =>
      if render {
        match shape_subpaths(doc, tag, values) {
          Some(subpaths) => doc.shapes.push({ subpaths, values, })
          None => ()
        }
      }
    "image" | "text" | "tspan" | "desc" | "title" => ()
    _ => walk_children(doc, e, values, render) // unknown elements are transparent
  }
}

///|
/// The subpaths of a shape element in document coordinates, or None if it is
/// degenerate (svgelements' is_degenerate, or no segment at all).
fn shape_subpaths(
  doc : SvgDoc,
  tag : String,
  values : Map[String, String],
) -> Array[Subpath]? {
  let m = match values.get("transform") {
    Some(t) => parse_transform(t)
    None => Mat::identity()
  }
  let (w, h) = (doc.width, doc.height)
  let diag = ((w * w + h * h) / 2.0).sqrt()
  let len = fn(key : String, relative : Double, default : Double) {
    values_get_length(values, key, relative, default)
  }
  let psegs : Array[PSeg] = []
  match tag {
    "path" => {
      let (segs, _error) = parse_path_data(values.get("d").unwrap_or(""))
      psegs.append(segs)
    }
    "circle" | "ellipse" => {
      let c = pt(len("cx", w, 0), len("cy", h, 0))
      let (rx, ry) = if tag == "circle" {
        let r = len("r", diag, 0)
        (r, r)
      } else {
        match (values.get("rx"), values.get("ry")) {
          (Some(_), Some(_)) => (len("rx", w, 0), len("ry", h, 0))
          (Some(_), None) => (len("rx", w, 0), len("rx", w, 0))
          (None, Some(_)) => (len("ry", h, 0), len("ry", h, 0))
          (None, None) => (0.0, 0.0)
        }
      }
      let u = m.apply_vec(pt(rx, 0))
      let v = m.apply_vec(pt(0, ry))
      if u.len() == 0.0 || v.len() == 0.0 {
        return None
      }
      return Some([{ segs: [SFull(m.apply(c), u, v)], closed: false, }])
    }
    "line" => {
      let a = pt(len("x1", w, 0), len("y1", h, 0))
      let b = pt(len("x2", w, 0), len("y2", h, 0))
      psegs.push(PMove(a))
      psegs.push(PLine(a, b))
    }
    "polyline" | "polygon" => {
      let n = numbers_in(values.get("points").unwrap_or(""))
      let points = []
      for i = 0; i + 1 < n.length(); i = i + 2 {
        points.push(pt(n[i], n[i + 1]))
      }
      if points.is_empty() {
        return None
      }
      psegs.push(PMove(points[0]))
      for i in 1..<points.length() {
        psegs.push(PLine(points[i - 1], points[i]))
      }
      if tag == "polygon" {
        psegs.push(PClose(points[points.length() - 1], points[0]))
      }
    }
    _ => {
      // rect
      let x = len("x", w, 0)
      let y = len("y", h, 0)
      let width = len("width", w, 1)
      let height = len("height", h, 1)
      if width == 0.0 || height == 0.0 {
        return None
      }
      let (rx0, ry0) = match (values.get("rx"), values.get("ry")) {
        (None, None) => (0.0, 0.0)
        (Some(_), None) => {
          let r = len("rx", width, 0)
          (r, r)
        }
        (None, Some(_)) => {
          let r = len("ry", height, 0)
          (r, r)
        }
        (Some(_), Some(_)) => (len("rx", width, 0), len("ry", height, 0))
      }
      let (rx, ry) = if rx0 <= 0.0 || ry0 <= 0.0 {
        (0.0, 0.0)
      } else {
        (
          if rx0 < width / 2.0 {
            rx0
          } else {
            width / 2.0
          },
          if ry0 < height / 2.0 {
            ry0
          } else {
            height / 2.0
          },
        )
      }
      if rx == 0.0 {
        psegs.append([
          PMove(pt(x, y)),
          PLine(pt(x, y), pt(x + width, y)),
          PLine(pt(x + width, y), pt(x + width, y + height)),
          PLine(pt(x + width, y + height), pt(x, y + height)),
          PClose(pt(x, y + height), pt(x, y)),
        ])
      } else {
        let arc = fn(s : Pt, e : Pt) { PArc(s, e, rx, ry, 0, false, true) }
        psegs.append([
          PMove(pt(x + rx, y)),
          PLine(pt(x + rx, y), pt(x + width - rx, y)),
          arc(pt(x + width - rx, y), pt(x + width, y + ry)),
          PLine(pt(x + width, y + ry), pt(x + width, y + height - ry)),
          arc(pt(x + width, y + height - ry), pt(x + width - rx, y + height)),
          PLine(pt(x + width - rx, y + height), pt(x + rx, y + height)),
          arc(pt(x + rx, y + height), pt(x, y + height - ry)),
          PLine(pt(x, y + height - ry), pt(x, y + ry)),
          arc(pt(x, y + ry), pt(x + rx, y)),
          PClose(pt(x + rx, y), pt(x + rx, y)),
        ])
      }
    }
  }
  if psegs.is_empty() {
    return None
  }
  Some(subpaths_of(psegs, m))
}

// ---------------------------------------------------------------------------
// Colours (svgelements' Color, ocpsvg's ColorAndLabel)

///|
/// svgelements' colour of a fill or stroke value: None for "none",
/// otherwise RGBA in 0..255.
fn svg_color(s : String) -> (Int32, Int32, Int32, Int32)? {
  let s = s.trim(chars=" \t\n\r").to_owned()
  if s == "none" {
    return None
  }
  let hex = if s.has_prefix("#") { tail(s, 1) } else { s }
  let digits = []
  let mut all_hex = hex.length() >= 3 && hex.length() <= 8
  for c in hex {
    match hex_value(c) {
      Some(d) => digits.push(d)
      None => all_hex = false
    }
  }
  if all_hex {
    return match digits.length() {
      3 => Some((digits[0] * 17, digits[1] * 17, digits[2] * 17, 255))
      4 =>
        Some((digits[0] * 17, digits[1] * 17, digits[2] * 17, digits[3] * 17))
      6 =>
        Some(
          (
            digits[0] * 16 + digits[1],
            digits[2] * 16 + digits[3],
            digits[4] * 16 + digits[5],
            255,
          ),
        )
      8 =>
        Some(
          (
            digits[0] * 16 + digits[1],
            digits[2] * 16 + digits[3],
            digits[4] * 16 + digits[5],
            digits[6] * 16 + digits[7],
          ),
        )
      _ => None
    }
  }
  let crimp = fn(v : Int32) {
    if v < 0 {
      0
    } else if v > 255 {
      255
    } else {
      v
    }
  }
  let lower = s.to_lower()
  if lower.has_prefix("rgb") {
    let n = numbers_in(lower)
    if n.length() >= 3 {
      let percent = lower.contains("%")
      let ch = fn(v : Double) {
        crimp(
          if percent {
            (v * 255.0 / 100.0).round().to_int()
          } else {
            v.to_int()
          },
        )
      }
      let alpha = if n.length() >= 4 { n[3] } else { 1.0 }
      let alpha = if alpha > 1.0 {
        1.0
      } else if alpha < 0.0 {
        0.0
      } else {
        alpha
      }
      return Some(
        (ch(n[0]), ch(n[1]), ch(n[2]), crimp((alpha * 255.0).round().to_int())),
      )
    }
  }
  let name = lower.replace_all(old=" ", new="")
  if name == "transparent" {
    return Some((0, 0, 0, 0))
  }
  let c = @geometry.Color::from_name(name) catch {
    _ => return Some((0, 0, 0, 255))
  }
  let rgba = c.to_array()
  Some(
    (
      (rgba[0] * 255.0).round().to_int(),
      (rgba[1] * 255.0).round().to_int(),
      (rgba[2] * 255.0).round().to_int(),
      255,
    ),
  )
}

///|
/// The colour of a fill or stroke with its opacity applied.
fn paint(
  values : Map[String, String],
  key : String,
) -> (Int32, Int32, Int32, Int32)? {
  let color = match values.get(key) {
    Some(s) => svg_color(s)
    None => None
  }
  match (color, values.get(key + "-opacity")) {
    // svgelements takes float(opacity): "50%" is not a number and is ignored
    (Some(_), Some(op)) if op.contains("%") => color
    (Some((r, g, b, _)), Some(op)) =>
      match numbers_in(op) {
        [o, ..] => {
          let a = (o * 255.0).round().to_int()
          Some((r, g, b, if a < 0 { 0 } else if a > 255 { 255 } else { a }))
        }
        _ => color
      }
    _ => color
  }
}

///|
fn to_color(c : (Int32, Int32, Int32, Int32)) -> @geometry.Color {
  let (r, g, b, a) = c
  @geometry.Color::new(
    r.to_double() / 255.0,
    g.to_double() / 255.0,
    b.to_double() / 255.0,
    alpha=a.to_double() / 255.0,
  )
}

// ---------------------------------------------------------------------------
// import_svg

///|
fn read_svg_document(
  text : String,
  ignore_visibility : Bool,
) -> (Array[SvgShape], (Double, Double, Double, Double)) raise {
  let root = parse_xml(text)
  let ids : Map[String, XmlElem] = Map([])
  collect_ids(root, ids)
  let doc : SvgDoc = {
    ids,
    styles: Map([]),
    parse_display_none: ignore_visibility,
    shapes: [],
    width: 1000,
    height: 1000,
    root: true,
    stop: false,
    use_depth: 0,
    viewbox: (0, 0, 0, 0),
  }
  let initial : Map[String, String] = {
    "color": "black",
    "fill": "black",
    "stroke": "none",
  }
  walk(doc, root, initial, true)
  (doc.shapes, doc.viewbox)
}

///|
/// Import an SVG document (its text) as Wires and Faces (build123d
/// `import_svg` with a text stream). Filled shapes become faces (holes by
/// even-odd nesting), the others wires; each shape gets the fill (faces) or
/// stroke (wires) colour and the `label_by` attribute of its element as
/// label ("inkscape:label" reads Inkscape's labels). `flip_y` mirrors the
/// document to compensate for SVG's downward Y axis; `align` aligns the
/// document's view box (None: its origin at (0, 0)).
pub fn import_svg_text(
  svg : String,
  flip_y~ : Bool = true,
  align~ : (@enums.Align, @enums.Align)? = Some((Min, Min)),
  ignore_visibility~ : Bool = false,
  label_by~ : String = "id",
) -> @topology.ShapeList[@topology.Shape] raise {
  let label_by = if label_by.has_prefix("inkscape:") && label_by.length() > 9 {
    "{http://www.inkscape.org/namespaces/inkscape}" + tail(label_by, 9)
  } else {
    label_by
  }
  let (shapes, viewbox) = read_svg_document(svg, ignore_visibility)
  let (vw, vh, vx, vy) = viewbox
  // ocpsvg's transformed view box, then build123d's alignment offset
  let doc_y = if flip_y { -vy - vh } else { vy }
  let doc_xy = @geometry.Vector::new(vx, doc_y, 0)
  let doc_wh = @geometry.Vector::new(vw, vh, 0)
  let offset = match align {
    Some((ax, ay)) =>
      @geometry.to_align_offset(doc_xy, doc_xy + doc_wh, [ax, ay])
    None => @geometry.Vector::new(0, 0, 0)
  }
  let out : Array[@topology.Shape] = []
  for shape in shapes {
    let values = shape.values
    if !ignore_visibility {
      match values.get("visibility") {
        Some("hidden") | Some("collapse") => continue
        _ => ()
      }
    }
    let wires = []
    for sub in shape.subpaths {
      let row = []
      for s in sub.segs {
        encode_seg(s, row)
      }
      if row.is_empty() {
        continue
      }
      match @topology.io_svg_wire(row, sub.closed) {
        Some(w) => wires.push(w)
        None => ()
      }
    }
    let fill = paint(values, "fill")
    let items : Array[@topology.Shape] = if fill is Some(_) {
      match @topology.io_svg_faces(wires) {
        Some(faces) => faces.map(f => @topology.Shape::Face(f))
        None => wires.map(w => @topology.Shape::Wire(w))
      }
    } else {
      wires.map(w => @topology.Shape::Wire(w))
    }
    // ColorAndLabel
    let fill_color = match fill {
      Some((0, 0, 0, 0)) => None // svgelements' value 0 counts as no colour
      c => c
    }
    let stroke_color = match paint(values, "stroke") {
      Some((0, 0, 0, 0)) | None => (0, 0, 0, 255)
      Some(c) => c
    }
    let label = values.get(label_by).unwrap_or("")
    for item in items {
      let mut placed = @topology.io_svg_place(item, vx, vy, flip_y)
      if offset.x != 0.0 || offset.y != 0.0 {
        placed = placed.translate(offset)
      }
      let color = match (placed, fill_color) {
        (Face(_), Some(c)) => c
        _ => stroke_color
      }
      placed.set_color(Some(to_color(color)))
      placed.set_label(label)
      out.push(placed)
    }
  }
  @topology.ShapeList::new(out)
}

///|
/// Import an SVG file as Wires and Faces (build123d `import_svg`); see
/// `import_svg_text`.
pub fn import_svg(
  svg_file : String,
  flip_y~ : Bool = true,
  align~ : (@enums.Align, @enums.Align)? = Some((Min, Min)),
  ignore_visibility~ : Bool = false,
  label_by~ : String = "id",
) -> @topology.ShapeList[@topology.Shape] raise {
  if !@topology.path_exists(svg_file) {
    raise @topology.FileNotFoundError(svg_file)
  }
  let text = @utf8.decode_lossy(@topology.read_file(svg_file))
  import_svg_text(text, flip_y~, align~, ignore_visibility~, label_by~)
}

// ---------------------------------------------------------------------------
// import_svg_as_buildline_code (svgpathtools' svg2paths)

///|
fn elements_named(e : XmlElem, name : String, out : Array[XmlElem]) -> Unit {
  if e.qname == name {
    out.push(e)
  }
  for c in e.children {
    elements_named(c, name, out)
  }
}

///|
fn attr_num(e : XmlElem, key : String, default : Double) -> Double {
  match e.attrs.get(key) {
    Some(s) =>
      match numbers_in(s) {
        [v, ..] => v
        _ => default
      }
    None => default
  }
}

///|
/// svgpathtools' paths of a document: <path>, <polyline>, <polygon>,
/// <line>, <ellipse>, <circle> and <rect> elements (in that order), without
/// their transforms.
fn svgpathtools_paths(root : XmlElem) -> Array[Array[PSeg]] raise {
  let out = []
  let found = fn(name : String) {
    let es = []
    elements_named(root, name, es)
    es
  }
  for e in found("path") {
    let (segs, error) = parse_path_data(e.attrs.get("d").unwrap_or(""))
    match error {
      Some(msg) => raise svg_error(msg)
      None => out.push(segs)
    }
  }
  for polygon in [false, true] {
    for e in found(if polygon { "polygon" } else { "polyline" }) {
      let n = numbers_in(e.attrs.get("points").unwrap_or(""))
      let points = []
      for i = 0; i + 1 < n.length(); i = i + 2 {
        points.push(pt(n[i], n[i + 1]))
      }
      if points.is_empty() {
        continue
      }
      let closed = points[0] == points[points.length() - 1]
      if polygon && closed {
        points.push(points[0])
      }
      let segs = [PMove(points[0])]
      for i in 1..<points.length() {
        segs.push(PLine(points[i - 1], points[i]))
      }
      if polygon || closed {
        segs.push(PClose(points[points.length() - 1], points[0]))
      }
      out.push(segs)
    }
  }
  for e in found("line") {
    let a = pt(attr_num(e, "x1", 0), attr_num(e, "y1", 0))
    let b = pt(attr_num(e, "x2", 0), attr_num(e, "y2", 0))
    out.push([PMove(a), PLine(a, b)])
  }
  for circle in [false, true] {
    for e in found(if circle { "circle" } else { "ellipse" }) {
      let cx = attr_num(e, "cx", 0)
      let cy = attr_num(e, "cy", 0)
      let (rx, ry) = if circle {
        let r = attr_num(e, "r", 0)
        (r, r)
      } else {
        (attr_num(e, "rx", 0), attr_num(e, "ry", 0))
      }
      let s = pt(cx - rx, cy)
      let m = pt(cx + rx, cy)
      out.push([
        PMove(s),
        PArc(s, m, rx, ry, 0, true, false),
        PArc(m, s, rx, ry, 0, true, false),
        PClose(s, s),
      ])
    }
  }
  for e in found("rect") {
    let x = attr_num(e, "x", 0)
    let y = attr_num(e, "y", 0)
    let w = attr_num(e, "width", 0)
    let h = attr_num(e, "height", 0)
    if e.attrs.contains("rx") || e.attrs.contains("ry") {
      let rx = attr_num(e, "rx", attr_num(e, "ry", 0))
      let ry = attr_num(e, "ry", rx)
      let arc = fn(s : Pt, end : Pt) { PArc(s, end, rx, ry, 0, false, true) }
      out.push([
        PMove(pt(x + rx, y)),
        PLine(pt(x + rx, y), pt(x + w - rx, y)),
        arc(pt(x + w - rx, y), pt(x + w, y + ry)),
        PLine(pt(x + w, y + ry), pt(x + w, y + h - ry)),
        arc(pt(x + w, y + h - ry), pt(x + w - rx, y + h)),
        PLine(pt(x + w - rx, y + h), pt(x + rx, y + h)),
        arc(pt(x + rx, y + h), pt(x, y + h - ry)),
        PLine(pt(x, y + h - ry), pt(x, y + ry)),
        arc(pt(x, y + ry), pt(x + rx, y)),
        PClose(pt(x + rx, y), pt(x + rx, y)),
      ])
    } else {
      out.push([
        PMove(pt(x, y)),
        PLine(pt(x, y), pt(x + w, y)),
        PLine(pt(x + w, y), pt(x + w, y + h)),
        PLine(pt(x + w, y + h), pt(x, y + h)),
        PClose(pt(x, y + h), pt(x, y)),
      ])
    }
  }
  out
}

///|
/// A MoonBit Double literal of Python's `format(v, ".{precision}g")`.
fn code_num(v : Double, precision : Int32) -> String {
  let s = @geometry.py_format_g(v, precision)
  match s.find("e") {
    Some(i) => {
      let mut mantissa = head(s, i)
      if !mantissa.contains(".") {
        mantissa = mantissa + ".0"
      }
      let exp = tail(s, i + 1)
      let negative = exp.has_prefix("-")
      let digits = exp.trim_start(chars="+-").trim_start(chars="0").to_owned()
      mantissa +
      "e" +
      (if negative { "-" } else { "" }) +
      (if digits == "" { "0" } else { digits })
    }
    None => if s.contains(".") { s } else { s + ".0" }
  }
}

///|
fn code_pt(p : Pt, precision : Int32) -> String {
  "(\{code_num(p.x, precision)}, \{code_num(p.y, precision)})"
}

///|
let moonbit_keywords : Array[String] = [
  "as", "async", "break", "catch", "const", "continue", "derive", "else", "enum",
  "extern", "false", "fn", "for", "guard", "if", "impl", "import", "in", "is", "let",
  "loop", "match", "mut", "noraise", "priv", "pub", "raise", "readonly", "return",
  "struct", "test", "trait", "true", "try", "type", "typealias", "while", "with",
  "suberror", "letrec", "using", "lexmatch", "defer", "declare", "move", "local",
]

///|
fn is_moonbit_identifier(s : String) -> Bool {
  if s == "" || moonbit_keywords.contains(s) {
    return false
  }
  for i, c in s {
    let ok = c == '_' ||
      c.is_ascii_lowercase() ||
      (i > 0 && (c.is_ascii_uppercase() || is_digit(c)))
    if !ok {
      return false
    }
  }
  true
}

///|
/// The code of one segment: a build123d curve object.
fn segment_code(seg : PSeg, precision : Int32) -> String? {
  let p = fn(q : Pt) { code_pt(q, precision) }
  let n = fn(v : Double) { code_num(v, precision) }
  match seg {
    PMove(_) => None
    PLine(a, b) => Some("@build123d.Line(\{p(a)}, \{p(b)})")
    PClose(a, b) =>
      if a != b {
        Some("@build123d.Line(\{p(a)}, \{p(b)})")
      } else {
        None
      }
    PQuad(a, b, c) => Some("@build123d.Bezier([\{p(a)}, \{p(b)}, \{p(c)}])")
    PCubic(a, b, c, d) =>
      Some("@build123d.Bezier([\{p(a)}, \{p(b)}, \{p(c)}, \{p(d)}])")
    PArc(s, e, rx, ry, rot, large, sweep) =>
      if rx == 0.0 || ry == 0.0 {
        Some("@build123d.Line(\{p(s)}, \{p(e)})")
      } else if s == e {
        None
      } else {
        let (c, x_radius, y_radius, theta, delta) = arc_center(
          s, e, rx, ry, rot, large, sweep,
        )
        if (x_radius - y_radius).abs() <= 1.0e-6 {
          let radius = if large == sweep { x_radius } else { -x_radius }
          Some(
            "@build123d.RadiusArc(\{p(s)}, \{p(e)}, \{n(radius)}, short_sagitta=\{!large})",
          )
        } else {
          let to_deg = 180.0 / @math.PI
          Some(
            "@build123d.EllipticalCenterArc(\{p(c)}, \{n(x_radius)}, \{n(y_radius)}, start_angle=\{n(theta * to_deg)}, arc_size=\{n(delta * to_deg)}, rotation=\{n(rot)})",
          )
        }
      }
  }
}

///|
/// Translate the paths of an SVG file into BuildLine code (build123d
/// `import_svg_as_buildline_code`): returns the code and the builder's name
/// (the file's base name when it is an identifier, else "builder"). Values
/// are rounded to `precision` significant digits (default 6, build123d's
/// TOL_DIGITS). The code is MoonBit for this port:
/// `let name = @build123d.BuildLine(l => { l.add(@build123d.Line(...)) ... })`
/// with Line, Bezier, RadiusArc and EllipticalCenterArc objects.
pub fn import_svg_as_buildline_code(
  file_name : String,
  precision~ : Int32 = 6,
) -> (String, String) raise {
  if !@topology.path_exists(file_name) {
    raise @topology.FileNotFoundError(file_name)
  }
  let root = parse_xml(@utf8.decode_lossy(@topology.read_file(file_name)))
  let paths = svgpathtools_paths(root)
  let base = match file_name.rev_find("/") {
    Some(i) => tail(file_name, i + 1)
    None => file_name
  }
  let stem = match base.find(".") {
    Some(i) => head(base, i)
    None => base
  }
  let builder_name = if is_moonbit_identifier(stem) { stem } else { "builder" }
  let lines = ["let \{builder_name} = @build123d.BuildLine(l => {"]
  for path in paths {
    for seg in path {
      match segment_code(seg, precision) {
        Some(code) => lines.push("  l.add(\{code})")
        None => ()
      }
    }
  }
  lines.push("})")
  (lines.join("\n"), builder_name)
}
