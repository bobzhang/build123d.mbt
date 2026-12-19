// Python-compatible number formatting (repr, format 'g') and rounding, so the
// material tables print as bd_materials prints them. A copy of the helpers in
// build123d's geometry package: this module depends on no other package.

///|
/// A finite double as decimal digits: value = 0.d1d2d3... * 10^point.
priv struct Decimal {
  negative : Bool
  digits : String // no leading or trailing zeros; "" for zero
  point : Int32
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
    return { negative, digits: "", point: 0, }
  }
  { negative, digits: all[start:stop].to_owned(), point, }
}

///|
/// The exact decimal value of `x` (finite): a double is m * 2^e, which is
/// m * 5^-e / 10^-e when e < 0. Rounding these digits rounds the binary
/// value itself, as Python's round() and format() do.
fn exact_decimal(x : Double) -> Decimal {
  let negative = x < 0.0 || is_negative_zero(x)
  let bits = x.reinterpret_as_int64().reinterpret_as_uint64()
  let exp_bits = ((bits >> 52) & 0x7FFUL).to_int()
  let frac = bits & 0xFFFFFFFFFFFFFUL
  if exp_bits == 0 && frac == 0UL {
    return { negative, digits: "", point: 0, }
  }
  let (m, e) = if exp_bits == 0 {
    (frac, -1074)
  } else {
    (frac | 0x10000000000000UL, exp_bits - 1075)
  }
  let mb = @bigint.BigInt::from_uint64(m)
  let (all, point) = if e >= 0 {
    let s = (mb << e).to_string()
    (s, s.length())
  } else {
    let s = (mb * @bigint.BigInt::from_int(5).pow(@bigint.BigInt::from_int(-e))).to_string()
    (s, s.length() + e)
  }
  { negative, digits: strip_trailing_zeros(all), point, }
}

///|
/// Round to `n` significant digits (n >= 1), half-to-even on the digits.
fn Decimal::round_sig(self : Decimal, n : Int32) -> Decimal {
  if self.digits.length() <= n {
    return self
  }
  let ds = self.digits
  let keep = ds[:n].to_owned()
  let next = ds[n]
  let rest_nonzero = ds[n + 1:].iter().any(fn(c) { c != '0' })
  let last_odd = (keep[n - 1].to_int() - '0'.to_int()) % 2 == 1
  let round_up = next > '5' || (next == '5' && (rest_nonzero || last_odd))
  if !round_up {
    return { ..self, digits: strip_trailing_zeros(keep), }
  }
  // add one ulp in the last kept digit
  let arr = keep.to_array()
  let mut i = n - 1
  while i >= 0 {
    if arr[i] == '9' {
      arr[i] = '0'
      i -= 1
    } else {
      arr[i] = Int32::unsafe_to_char(arr[i].to_int() + 1)
      break
    }
  }
  if i < 0 {
    { ..self, digits: "1", point: self.point + 1, }
  } else {
    { ..self, digits: strip_trailing_zeros(String::from_array(arr)), }
  }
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
fn repeat_zero(n : Int32) -> String {
  let b = StringBuilder()
  for _ in 0..<n {
    b.write_char('0')
  }
  b.to_string()
}

///|
fn exp_string(e : Int32) -> String {
  let sign = if e < 0 { "-" } else { "+" }
  let a = e.abs()
  sign + (if a < 10 { "0" } else { "" }) + a.to_string()
}

///|
/// Fixed notation with exactly `frac` digits after the point (frac >= 0).
fn Decimal::fixed(self : Decimal, frac : Int32) -> String {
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
fn py_repr(x : Double) -> String {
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
/// Python's format(x, ".{precision}g") (rounding the exact binary value).
fn py_format_g(x : Double, precision : Int32) -> String {
  if special(x) is Some(s) {
    return s
  }
  let p = if precision <= 0 { 1 } else { precision }
  let d = exact_decimal(x).round_sig(p)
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
/// Python's round(x, digits) for a float: the exact binary value rounded to
/// `digits` decimals (nearest, ties to even), read back as a double.
fn py_round(x : Double, digits : Int32) -> Double {
  if x.is_nan() || x.is_inf() || x == 0.0 {
    return x
  }
  let d = exact_decimal(x)
  // the number of significant digits that `digits` decimals keep
  let n = d.point + digits
  if n >= d.digits.length() {
    return x // already exact at this precision
  }
  let r : Decimal = if n > 0 {
    d.round_sig(n)
  } else if n == 0 &&
    (d.digits[0] > '5' || (d.digits[0] == '5' && d.digits.length() > 1)) {
    // above half a unit of the last kept decimal: rounds up to it
    { ..d, digits: "1", point: d.point + 1, }
  } else {
    { ..d, digits: "", }
  }
  if r.digits == "" {
    // keep the sign of x for results that round to zero, like Python
    return if x < 0.0 { -0.0 } else { 0.0 }
  }
  let sign = if r.negative { "-" } else { "" }
  let text = "\{sign}0.\{r.digits}e\{r.point}"
  @string.parse_double(text) catch {
    _ => x
  }
}

///|
/// Python's str() of a tuple of floats: "(1.0, 2.5, -3.0)", "(1.0,)".
fn py_tuple(values : Array[Double]) -> String {
  if values.length() == 1 {
    return "(" + py_repr(values[0]) + ",)"
  }
  "(" + values.map(py_repr).join(", ") + ")"
}

///|
/// Parse an optionally signed decimal integer; 0 if malformed.
fn parse_small_int(s : String) -> Int32 {
  let mut v = 0
  let mut sign = 1
  for i, c in s {
    match c {
      '-' if i == 0 => sign = -1
      '+' if i == 0 => ()
      '0'..<='9' => v = v * 10 + (c.to_int() - '0'.to_int())
      _ => return 0
    }
  }
  sign * v
}
