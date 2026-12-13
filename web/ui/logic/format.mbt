///|
/// `x` rounded to 3 decimals, written the shortest way: 60, 1.5, -0.125.
/// Links and the number boxes use it.
pub fn fmt_value(x : Double) -> String {
  if x.is_nan() || x.is_inf() {
    return "0"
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
