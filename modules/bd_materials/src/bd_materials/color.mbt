// The per-part colour input (bd_materials/core.py `Color`) and its
// normalization to what the bundled three.js looks accept
// (pbr.py `_normalize_color`).

///|
/// A colour given to a material's `color=` or a finish verb (Python's
/// `Color = str | int | tuple[str, float] | Iterable[float]`, which mirrors
/// build123d's ColorLike without importing it). Alpha is ignored:
/// transparency is the dedicated `opacity` / `thickness_mm` axes.
#derive(Eq, Debug)
pub(all) enum ColorInput {
  /// a palette name, CSS name, or "#rrggbb" / "#rrggbbaa" hex
  Named(String)
  /// a packed 0xRRGGBB code
  Code(Int32)
  /// a (name, alpha) pair
  NamedAlpha(String, Double)
  /// an (r, g, b) tuple, sRGB 0..1
  Rgb(Double, Double, Double)
  /// an (r, g, b, a) tuple, sRGB 0..1
  Rgba(Double, Double, Double, Double)
  /// a (0xRRGGBB, alpha) pair
  CodeAlpha(Int32, Double)
}

///|
/// Python's repr of the colour as it was given: 'red', 16746496,
/// ('red', 0.5), (1.0, 0.5, 0.0).
pub fn ColorInput::repr(self : ColorInput) -> String {
  match self {
    Named(s) => py_str_repr(s)
    Code(i) => i.to_string()
    NamedAlpha(s, a) => "(\{py_str_repr(s)}, \{py_repr(a)})"
    Rgb(r, g, b) => py_tuple([r, g, b])
    Rgba(r, g, b, a) => py_tuple([r, g, b, a])
    CodeAlpha(i, a) => "(\{i}, \{py_repr(a)})"
  }
}

///|
pub impl Show for ColorInput with fn output(self, logger) {
  logger.write_string(self.repr())
}

///|
/// Anything accepted as a colour: a String, an Int code, a (String, Double)
/// pair, an RGB(A) tuple or a `ColorInput` (a (code, alpha) pair is
/// `CodeAlpha(...)`: MoonBit implements a trait for one pair type only).
pub(open) trait IntoColor {
  fn to_color_input(Self) -> ColorInput
}

///|
pub impl IntoColor for ColorInput with fn to_color_input(self) {
  self
}

///|
pub impl IntoColor for String with fn to_color_input(self) {
  Named(self)
}

///|
pub impl IntoColor for Int32 with fn to_color_input(self) {
  Code(self)
}

///|
pub impl IntoColor for (String, Double) with fn to_color_input(self) {
  NamedAlpha(self.0, self.1)
}

///|
pub impl IntoColor for (Double, Double, Double) with fn to_color_input(self) {
  Rgb(self.0, self.1, self.2)
}

///|
pub impl IntoColor for (Double, Double, Double, Double) with fn to_color_input(
  self,
) {
  Rgba(self.0, self.1, self.2, self.3)
}

///|
fn into_color(c : &IntoColor?) -> ColorInput? {
  match c {
    Some(c) => Some(c.to_color_input())
    None => None
  }
}

///|
/// The internal normalized colour (pbr.py `_Rgb`): a colour name / "#rrggbb"
/// hex string, or a 0..1 sRGB (r, g, b) tuple.
#derive(Eq, Debug)
pub(all) enum RgbSpec {
  Str(String)
  Tuple(Double, Double, Double)
}

///|
pub impl Show for RgbSpec with fn output(self, logger) {
  match self {
    Str(s) => logger.write_string(py_str_repr(s))
    Tuple(r, g, b) => logger.write_string(py_tuple([r, g, b]))
  }
}

///|
/// bd_materials-specific colour names (`_COLOR_HEX`): the no-tint
/// sentinels (None) and the material-appearance names with no CSS literal.
let color_hex : Array[(String, String?)] = [
  ("natural", None),
  ("clear", None),
  ("gunmetal", Some("#2a3439")),
  ("nickel", Some("#b8b8b0")),
  ("chrome", Some("#c8ccce")),
  ("rose gold", Some("#b76e79")),
  ("champagne", Some("#e6c99a")),
]

///|
/// "#rrggbb" of a packed colour code.
fn hex6(code : Int32) -> String {
  let v = code & 0xFFFFFF
  let digits = "0123456789abcdef"
  let b = StringBuilder()
  b.write_char('#')
  for shift in [20, 16, 12, 8, 4, 0] {
    b.write_char(digits[(v >> shift) & 15].unsafe_to_char())
  }
  b.to_string()
}

///|
/// Coerce any accepted colour to the internal `RgbSpec` (pbr.py
/// `_normalize_color`). A name resolves in order: a bd_materials-specific
/// name (the no-tint sentinels give None), a "#..." hex (passed through),
/// any CSS3 name (to its "#rrggbb" literal, as build123d's `Color(name)`);
/// an unrecognized name passes through unchanged. Alpha is dropped.
pub fn normalize_color(color : ColorInput?) -> RgbSpec? {
  match color {
    None => None
    Some(Named(s)) => {
      let key = s.trim(chars=" \t\n\r").to_owned().to_lower()
      for entry in color_hex {
        if entry.0 == key {
          return entry.1.map(h => Str(h))
        }
      }
      if key.has_prefix("#") {
        return Some(Str(s))
      }
      match css3_code_of(key) {
        Some(code) => Some(Str(hex6(code)))
        None => Some(Str(s))
      }
    }
    Some(Code(i)) => Some(Str(hex6(i)))
    Some(NamedAlpha(s, _)) => normalize_color(Some(Named(s)))
    Some(Rgb(r, g, b)) | Some(Rgba(r, g, b, _)) => Some(Tuple(r, g, b))
    Some(CodeAlpha(i, _)) => Some(Str(hex6(i)))
  }
}
