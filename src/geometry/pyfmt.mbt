// Python-compatible number formatting and rounding, so that repr()/str() and
// equality keys behave like build123d's.

///|
/// A finite double as decimal digits: value = 0.d1d2d3... * 10^point.
priv struct Decimal {
  negative : Bool
  digits : String // no leading or trailing zeros; "" for zero
  point : Int
}

///|
fn is_negative_zero(x : Double) -> Bool {
  x == 0.0 && 1.0 / x < 0.0
}

///|
/// Shortest round-trip digits of `x` (finite), from MoonBit's formatter.
fn decimal_of(x : Double) -> Decimal {
  let negative = x < 0.0 || is_negative_zero(x)
  let s = x.abs().to_string()
  let (mantissa, exp) = match s.find("e") {
    Some(i) => {
      let e = parse_small_int(s[i + 1:].to_owned())
      (s[:i].to_owned(), e)
    }
    None => (s, 0)
  }
  let (int_part, frac_part) = match mantissa.find(".") {
    Some(i) => (mantissa[:i].to_owned(), mantissa[i + 1:].to_owned())
    None => (mantissa, "")
  }
  let all = int_part + frac_part
  let mut point = int_part.length() + exp
  // strip leading zeros
  let mut start = 0
  while start < all.length() && all[start] == '0' {
    start += 1
    point -= 1
  }
  let mut stop = all.length()
  while stop > start && all[stop - 1] == '0' {
    stop -= 1
  }
  if start == stop {
    return { negative, digits: "", point: 0 }
  }
  { negative, digits: all[start:stop].to_owned(), point }
}

///|
/// Round to `n` significant digits (n >= 1), half-to-even on the digits.
fn Decimal::round_sig(self : Decimal, n : Int) -> Decimal {
  if self.digits.length() <= n {
    return self
  }
  let ds = self.digits
  let keep = ds[:n].to_owned()
  let next = ds[n]
  let rest_nonzero = ds[n + 1:].iter().any(fn(c) { c != '0' })
  let last_odd = (keep[n - 1].to_int() - '0'.to_int()) % 2 == 1
  let round_up = next > '5' || (next == '5' && (rest_nonzero || last_odd))
  if !(round_up) {
    return { ..self, digits: strip_trailing_zeros(keep) }
  }
  // add one ulp in the last kept digit
  let arr = keep.to_array()
  let mut i = n - 1
  while i >= 0 {
    if arr[i] == '9' {
      arr[i] = '0'
      i -= 1
    } else {
      arr[i] = Int::unsafe_to_char(arr[i].to_int() + 1)
      break
    }
  }
  if i < 0 {
    { ..self, digits: "1", point: self.point + 1 }
  } else {
    { ..self, digits: strip_trailing_zeros(String::from_array(arr)) }
  }
}

///|
/// Round to `n` digits after the decimal point.
fn Decimal::round_frac(self : Decimal, n : Int) -> Decimal {
  let sig = self.point + n
  if sig <= 0 {
    // everything is below the rounding position: 0, or a single unit if > half
    if sig == 0 && self.digits != "" {
      let first = self.digits[0]
      let rest_nonzero = self.digits.length() > 1
      if first > '5' || (first == '5' && rest_nonzero) {
        return { ..self, digits: "1", point: self.point + 1 }
      }
    }
    return { ..self, digits: "", point: 0 }
  }
  self.round_sig(sig)
}

///|
fn strip_trailing_zeros(s : String) -> String {
  let mut stop = s.length()
  while stop > 0 && s[stop - 1] == '0' {
    stop -= 1
  }
  s[:stop].to_owned()
}

///|
fn repeat_zero(n : Int) -> String {
  let b = StringBuilder()
  for _ in 0..<n {
    b.write_char('0')
  }
  b.to_string()
}

///|
fn exp_string(e : Int) -> String {
  let sign = if e < 0 { "-" } else { "+" }
  let a = e.abs()
  sign + (if a < 10 { "0" } else { "" }) + a.to_string()
}

///|
/// Fixed notation with exactly `frac` digits after the point (frac >= 0).
fn Decimal::fixed(self : Decimal, frac : Int) -> String {
  let ds = self.digits
  let int_digits = if self.point <= 0 {
    "0"
  } else if self.point >= ds.length() {
    ds + repeat_zero(self.point - ds.length())
  } else {
    ds[:self.point].to_owned()
  }
  let frac_all = if self.point >= ds.length() {
    ""
  } else if self.point <= 0 {
    repeat_zero(-self.point) + ds
  } else {
    ds[self.point:].to_owned()
  }
  let frac_str = if frac_all.length() >= frac {
    frac_all[:frac].to_owned()
  } else {
    frac_all + repeat_zero(frac - frac_all.length())
  }
  let sign = if self.negative { "-" } else { "" }
  if frac == 0 {
    sign + int_digits
  } else {
    sign + int_digits + "." + frac_str
  }
}

///|
fn special(x : Double) -> String? {
  if x.is_nan() {
    Some("nan")
  } else if x.is_inf() {
    Some(if x > 0.0 { "inf" } else { "-inf" })
  } else {
    None
  }
}

///|
/// Python's repr(float): shortest round-trip digits, e.g. "1.0", "1e-07".
pub fn py_repr(x : Double) -> String {
  if special(x) is Some(s) {
    return s
  }
  let d = decimal_of(x)
  let sign = if d.negative { "-" } else { "" }
  if d.digits == "" {
    return sign + "0.0"
  }
  let e = d.point - 1
  if e >= -4 && e < 16 {
    let frac = (d.digits.length() - d.point).max(1)
    d.fixed(frac)
  } else {
    let m = if d.digits.length() > 1 {
      d.digits[:1].to_owned() + "." + d.digits[1:].to_owned()
    } else {
      d.digits
    }
    sign + m + "e" + exp_string(e)
  }
}

///|
/// Python's format(x, ".{precision}g").
pub fn py_format_g(x : Double, precision : Int) -> String {
  if special(x) is Some(s) {
    return s
  }
  let p = if precision == 0 { 1 } else { precision }
  let d = decimal_of(x).round_sig(p)
  let sign = if d.negative { "-" } else { "" }
  if d.digits == "" {
    return sign + "0"
  }
  let e = d.point - 1
  if e >= -4 && e < p {
    let s = d.fixed((p - 1 - e).max(0))
    if s.contains(".") {
      let t = strip_trailing_zeros(s)
      if t.has_suffix(".") {
        t[:t.length() - 1].to_owned()
      } else {
        t
      }
    } else {
      s
    }
  } else {
    let m = if d.digits.length() > 1 {
      d.digits[:1].to_owned() + "." + d.digits[1:].to_owned()
    } else {
      d.digits
    }
    sign + m + "e" + exp_string(e)
  }
}

///|
/// Python's format(x, ".{precision}f").
pub fn py_format_f(x : Double, precision : Int) -> String {
  if special(x) is Some(s) {
    return s
  }
  decimal_of(x).round_frac(precision).fixed(precision)
}

///|
/// Python's round(x, digits) for a float: nearest, ties to even.
pub fn py_round(x : Double, digits : Int) -> Double {
  if x.is_nan() || x.is_inf() || x == 0.0 {
    return x
  }
  let scale = @math.pow(10.0, digits.to_double())
  let y = x * scale
  if y.abs() >= 4503599627370496.0 {
    return x // no fractional part left at this precision
  }
  let f = y.floor()
  let diff = y - f
  let r = if diff > 0.5 {
    f + 1.0
  } else if diff < 0.5 {
    f
  } else if f % 2.0 == 0.0 {
    f
  } else {
    f + 1.0
  }
  let result = r / scale
  // keep the sign of x for results that round to zero, like Python
  if result == 0.0 && x < 0.0 {
    -0.0
  } else {
    result
  }
}

///|
/// Python's str() of a tuple of floats: "(1.0, 2.5, -3.0)".
fn py_tuple(values : Array[Double]) -> String {
  "(" + values.map(py_repr).join(", ") + ")"
}

///|
/// Parse an optionally signed decimal integer; 0 if malformed.
fn parse_small_int(s : String) -> Int {
  let mut v = 0
  let mut sign = 1
  for i, c in s {
    match c {
      '-' if i == 0 => sign = -1
      '+' if i == 0 => ()
      '0'..='9' => v = v * 10 + (c.to_int() - '0'.to_int())
      _ => return 0
    }
  }
  sign * v
}
