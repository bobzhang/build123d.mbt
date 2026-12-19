///|
/// `x` rounded to 3 decimals, written the shortest way: 60, 1.5, -0.125.
/// Links and the number boxes use it.
pub fn fmt_value(x : Double) -> String {
  if x.is_nan() || x.is_inf() {
    return "0"
  }
  // too large for thousandths in 64 bits (and for any slider): as it is
  if x.abs() >= 1.0e15 {
    return x.to_string()
  }
  let n = (x * 1000.0).round().to_int64()
  let negative = n < 0L
  let n = n.abs()
  let whole = n / 1000L
  let frac = n % 1000L
  let sign = if negative { "-" } else { "" }
  if frac == 0L {
    return sign + whole.to_string()
  }
  let digits = (frac + 1000L).to_string() // "1xyz": keeps leading zeros
  let mut end = 4
  while digits.code_unit_at(end - 1) == '0' {
    end = end - 1
  }
  sign + whole.to_string() + "." + digits.exact_view(start=1, end~).to_owned()
}

///|
/// A number typed by hand, or None when it isn't one.
pub fn parse_number(text : StringView) -> Double? {
  let t = text.trim()
  if t.is_empty() {
    return None
  }
  let x = @string.parse_double(t) catch { _ => return None }
  if x.is_nan() || x.is_inf() {
    None
  } else {
    Some(x)
  }
}

///|
/// A colour written #rrggbb as 0xRRGGBB, or None when it isn't one.
pub fn hex_rgb(colour : String) -> Int32? {
  guard colour.length() == 7 && colour.has_prefix("#") else { return None }
  let mut rgb = 0
  for c in colour.exact_view(start=1) {
    let d = match c {
      '0'..<='9' => c.to_int() - '0'.to_int()
      'a'..<='f' => c.to_int() - 'a'.to_int() + 10
      'A'..<='F' => c.to_int() - 'A'.to_int() + 10
      _ => return None
    }
    rgb = rgb * 16 + d
  }
  Some(rgb)
}
