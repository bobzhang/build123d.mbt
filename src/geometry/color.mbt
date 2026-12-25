// build123d.geometry.Color, stored as OCCT's Quantity_ColorRGBA stores it:
// linear RGB and alpha in single precision.

///|
/// An RGBA colour. Components are sRGB in 0..1; `to_array` reads them back
/// rounded to 7 decimals, as build123d does.
struct Color {
  r : Float // linear RGB, as OCCT keeps it
  g : Float
  b : Float
  a : Float
}

///|
fn srgb_to_linear(v : Double) -> Double {
  if v <= 0.04045 {
    v / 12.92
  } else {
    @math.pow((v + 0.055) / 1.055, 2.4)
  }
}

///|
fn linear_to_srgb(v : Double) -> Double {
  if v <= 0.0031308 {
    v * 12.92
  } else {
    @math.pow(v, 1.0 / 2.4) * 1.055 - 0.055
  }
}

///|
/// `Color(red, green, blue, alpha)`, sRGB components in 0..1.
#alias(new, pending_deprecated="Use `Color(...)` instead")
pub fn Color::Color(
  red : Double,
  green : Double,
  blue : Double,
  alpha~ : Double = 1.0,
) -> Color {
  {
    r: Float::from_double(srgb_to_linear(red)),
    g: Float::from_double(srgb_to_linear(green)),
    b: Float::from_double(srgb_to_linear(blue)),
    a: Float::from_double(alpha),
  }
}

///|
/// `Color()`: opaque white.
pub fn Color::white() -> Color {
  Color::new(1, 1, 1)
}

///|
/// `Color((r,), (r, g), (r, g, b) or (r, g, b, a))`: missing values are 1.
pub fn Color::from_array(values : ArrayView[Double]) -> Color raise ValueError {
  if values.length() == 0 || values.length() > 4 {
    raise ValueError("Unsupported color definition: expected 1 to 4 values")
  }
  let get = fn(i) { if i < values.length() { values[i] } else { 1.0 } }
  Color::new(get(0), get(1), get(2), alpha=get(3))
}

///|
/// `Color(0xRRGGBB, alpha)`: `alpha` is 0..255; omitted (or 1) is opaque.
pub fn Color::from_code(color_code : Int32, alpha? : Int32) -> Color {
  let red = color_code / 65536
  let rem = color_code % 65536
  let green = rem / 256
  let blue = rem % 256
  let a = match alpha {
    None | Some(1) => 1.0
    Some(a) => a.to_double() / 255.0
  }
  Color::new(
    red.to_double() / 255.0,
    green.to_double() / 255.0,
    blue.to_double() / 255.0,
    alpha=a,
  )
}

///|
fn hex_digit(c : Char) -> Int32? {
  match c {
    '0'..<='9' => Some(c.to_int() - '0'.to_int())
    'a'..<='f' => Some(c.to_int() - 'a'.to_int() + 10)
    'A'..<='F' => Some(c.to_int() - 'A'.to_int() + 10)
    _ => None
  }
}

///|
fn parse_hex(s : String) -> Int32 raise ValueError {
  let mut v = 0
  for c in s {
    match hex_digit(c) {
      Some(d) => v = v * 16 + d
      None => raise ValueError("Invalid hexadecimal value: \{s}")
    }
  }
  v
}

///|
/// `Color(name, alpha)`: a CSS3 name ("steelblue"), an OCCT/X11 name
/// ("GRAY50"), or a hex string "#rgb", "#rgba", "#rrggbb", "#rrggbbaa".
/// An alpha inside a hex string wins over `alpha`.
pub fn Color::from_name(
  name : String,
  alpha~ : Double = 1.0,
) -> Color raise ValueError {
  let name = name.trim(chars=" \t\n\r").to_owned()
  if !name.contains("#") {
    let lower = name.to_lower()
    match css3_code_of(lower) {
      Some(code) => {
        let c = Color::from_code(code)
        return { ..c, a: Float::from_double(alpha), }
      }
      None => ()
    }
    // OCCT/X11 names; build123d passes OCCT's linear values on as sRGB
    let upper = name.to_upper()
    for entry in occt_color_table {
      if entry.0 == upper {
        return Color::new(
          entry.1.to_double(),
          entry.2.to_double(),
          entry.3.to_double(),
          alpha~,
        )
      }
    }
    raise ValueError(
      "'\{name}' is not defined as a named color in CSS3 or OCCT/X11",
    )
  }
  // lengths and slices count characters, as Python's do, not UTF-16 units
  let chars = name.to_array()
  let sub = fn(a : Int32, b : Int32) { String::from_array(chars[a:b]) }
  let mut hex = name
  let mut hex_a = format_hex_lower((alpha * 255.0).to_int())
  match chars.length() {
    5 => {
      let c = sub(4, 5)
      hex_a = c + c
      hex = sub(0, 4)
    }
    9 => {
      hex_a = sub(7, 9)
      hex = sub(0, 7)
    }
    4 | 7 => ()
    _ => raise ValueError("\"\{name}\" is not a valid hexadecimal color value.")
  }
  let a = if hex_a != "" { parse_hex(hex_a).to_double() / 255.0 } else { alpha }
  // webcolors.hex_to_rgb: "#rgb" or "#rrggbb"
  if !hex.has_prefix("#") {
    raise ValueError("\"\{name}\" is not a valid hexadecimal color value.")
  }
  let d = hex.to_array()[1:]
  let code = match d.length() {
    3 => parse_hex(String::from_array([d[0], d[0], d[1], d[1], d[2], d[2]]))
    6 => parse_hex(String::from_array(d))
    _ => raise ValueError("\"\{name}\" is not a valid hexadecimal color value.")
  }
  { ..Color::from_code(code), a: Float::from_double(a), }
}

///|
fn format_hex_lower(v : Int32) -> String {
  if v == 0 {
    return "0"
  }
  let digits = "0123456789abcdef"
  let b = []
  let mut n = v.abs()
  while n > 0 {
    b.push(digits[n % 16])
    n = n / 16
  }
  b.rev_in_place()
  let s = String::from_array(b.map(fn(c) { c.to_int().unsafe_to_char() }))
  if v < 0 {
    "-" + s
  } else {
    s
  }
}

///|
/// sRGB and alpha in full precision (OCCT's Values(Quantity_TOC_sRGB)).
fn Color::srgba(self : Color) -> (Double, Double, Double, Double) {
  (
    linear_to_srgb(self.r.to_double()),
    linear_to_srgb(self.g.to_double()),
    linear_to_srgb(self.b.to_double()),
    self.a.to_double(),
  )
}

///|
/// `(r, g, b, a)` rounded to 7 decimals (build123d's `tuple(color)`).
pub fn Color::to_array(self : Color) -> Array[Double] {
  let (r, g, b, a) = self.srgba()
  [py_round(r, 7), py_round(g, 7), py_round(b, 7), py_round(a, 7)]
}

///|
/// Equal when the rounded components agree.
pub impl Eq for Color with fn equal(self, other) {
  self.to_array() == other.to_array()
}

///|
pub impl Hash for Color with fn hash_combine(self, hasher) {
  for v in self.to_array() {
    hasher.combine(v + 0.0)
  }
}

///|
/// build123d's `repr(color)`: `Color(1.0, 0.0, 0.0, 1.0)`.
pub fn Color::repr(self : Color) -> String {
  "Color" + py_tuple(self.to_array())
}

///|
/// Nearest OCCT colour name (Quantity_Color::Name): squared distance in
/// sRGB, in single precision, first of equals winning.
fn Color::nearest_occt_name(self : Color) -> String {
  let to_srgb = fn(v : Float) {
    Float::from_double(linear_to_srgb(v.to_double()))
  }
  let r = to_srgb(self.r)
  let g = to_srgb(self.g)
  let b = to_srgb(self.b)
  let mut best = 0
  let mut best_d = @float.max_value
  for i in 0..<occt_color_table.length() {
    let (_, _, _, _, sr, sg, sb) = occt_color_table[i]
    let d = (r - sr) * (r - sr) + (g - sg) * (g - sg) + (b - sb) * (b - sb)
    if d < best_d {
      best_d = d
      best = i
    }
  }
  occt_color_table[best].0
}

///|
/// build123d's `str(color)`: `Color: (1.0, 0.0, 0.0, 1.0) is 'RED'`, or
/// `near '...'` with the closest OCCT name when no CSS3 name matches.
pub impl Show for Color with fn output(self, logger) {
  let (r, g, b, _) = self.srgba()
  let to255 = fn(v : Double) { py_round(v * 255.0, 0).to_int() }
  let code = to255(r) * 65536 + to255(g) * 256 + to255(b)
  let (qualifier, name) = match css3_name_of(code) {
    Some(n) => ("is", n)
    None => ("near", self.nearest_occt_name())
  }
  logger.write_string(
    "Color: \{py_tuple(self.to_array())} \{qualifier} '\{name.to_upper()}'",
  )
}

///|
/// Python's float `%` (result has the divisor's sign).
fn py_mod(x : Double, m : Double) -> Double {
  let r = x % m // C fmod
  if r != 0.0 && (m < 0.0) != (r < 0.0) {
    r + m
  } else if r == 0.0 {
    0.0 * m.signum()
  } else {
    r
  }
}

///|
/// colorsys.hls_to_rgb
pub fn hls_to_rgb(
  h : Double,
  l : Double,
  s : Double,
) -> (Double, Double, Double) {
  if s == 0.0 {
    return (l, l, l)
  }
  let m2 = if l <= 0.5 { l * (1.0 + s) } else { l + s - l * s }
  let m1 = 2.0 * l - m2
  let v = fn(hue : Double) {
    let hue = py_mod(hue, 1.0)
    if hue < 1.0 / 6.0 {
      m1 + (m2 - m1) * hue * 6.0
    } else if hue < 0.5 {
      m2
    } else if hue < 2.0 / 3.0 {
      m1 + (m2 - m1) * (2.0 / 3.0 - hue) * 6.0
    } else {
      m1
    }
  }
  (v(h + 1.0 / 3.0), v(h), v(h - 1.0 / 3.0))
}

///|
/// colorsys.rgb_to_hls
pub fn rgb_to_hls(
  r : Double,
  g : Double,
  b : Double,
) -> (Double, Double, Double) {
  let maxc = r.max(g).max(b)
  let minc = r.min(g).min(b)
  let sumc = maxc + minc
  let rangec = maxc - minc
  let l = sumc / 2.0
  if minc == maxc {
    return (0.0, l, 0.0)
  }
  let s = if l <= 0.5 { rangec / sumc } else { rangec / (2.0 - maxc - minc) }
  let rc = (maxc - r) / rangec
  let gc = (maxc - g) / rangec
  let bc = (maxc - b) / rangec
  let h = if r == maxc {
    bc - gc
  } else if g == maxc {
    2.0 + rc - bc
  } else {
    4.0 + gc - rc
  }
  (py_mod(h / 6.0, 1.0), l, s)
}

///|
/// Evenly spaced, perceptually balanced colours for categories, starting at
/// hue `starting_hue` (0..1). `alphas`, if given, needs one value per colour.
pub fn Color::categorical_set(
  color_count : Int32,
  starting_hue~ : Double = 0.0,
  alpha~ : Double = 1.0,
  alphas? : Array[Double],
) -> Array[Color] raise ValueError {
  if !(starting_hue >= 0.0 && starting_hue <= 1.0) {
    raise ValueError("Starting hue must be within range 0.0–1.0")
  }
  if color_count < 0 && alphas is None {
    // numpy.linspace's error
    raise ValueError("Number of samples, \{color_count}, must be non-negative.")
  }
  let alpha_list = match alphas {
    Some(list) => {
      if list.length() != color_count {
        raise ValueError("Number of alpha values must match color_count")
      }
      list
    }
    None => Array::make(color_count, alpha)
  }
  let step = 1.0 / color_count.to_double()
  let out = []
  for i in 0..<color_count {
    let h = i.to_double() * step + starting_hue
    let (r, g, b) = hls_to_rgb(py_mod(h, 1.0), 0.55, 0.9)
    out.push(Color::new(r, g, b, alpha=alpha_list[i]))
  }
  out
}

///|
/// `categorical_set` starting from the hue of a colour code (0xRRGGBB).
pub fn Color::categorical_set_from_code(
  color_count : Int32,
  starting_color : Int32,
  alpha~ : Double = 1.0,
  alphas? : Array[Double],
) -> Array[Color] raise ValueError {
  if starting_color < 0 {
    raise ValueError("Starting color integer must be non-negative")
  }
  let rgb = Color::from_code(starting_color).to_array()
  let (h, _, _) = rgb_to_hls(rgb[0], rgb[1], rgb[2])
  Color::categorical_set(color_count, starting_hue=h, alpha~, alphas?)
}
