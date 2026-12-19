// Python-compatible number formatting and rounding, so that repr()/str() and
// equality keys behave like build123d's.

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
/// The exact decimal expansion of `x` (finite). Python rounds this value,
/// not the shortest repr, in format(x, ".Nf"/".Ng") and round(x, n): 2.675
/// is really 2.67499999999999982236431605997495353221893310546875.
fn exact_decimal_of(x : Double) -> Decimal {
  let negative = x < 0.0 || is_negative_zero(x)
  let bits = x.reinterpret_as_uint64()
  let biased = ((bits >> 52) & 0x7ffUL).to_int()
  let mut m = bits & 0xfffffffffffffUL
  let mut e = if biased == 0 { -1074 } else { biased - 1075 }
  if biased != 0 {
    m = m | 0x10000000000000UL
  }
  if m == 0UL {
    return { negative, digits: "", point: 0, }
  }
  while m % 2UL == 0UL {
    m = m >> 1
    e += 1
  }
  // x = m * 2^e; for e < 0 that is m * 5^-e / 10^-e
  let mm = @bigint.BigInt::from_uint64(m)
  let (n, k) = if e >= 0 {
    (mm << e, 0)
  } else {
    (mm * @bigint.BigInt::from_int(5).pow(@bigint.BigInt::from_int(-e)), -e)
  }
  let s = n.to_string()
  { negative, digits: strip_trailing_zeros(s), point: s.length() - k, }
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
/// Round to `n` digits after the decimal point.
fn Decimal::round_frac(self : Decimal, n : Int32) -> Decimal {
  let sig = self.point + n
  if sig <= 0 {
    // everything is below the rounding position: 0, or a single unit if > half
    if sig == 0 && self.digits != "" {
      let first = self.digits[0]
      let rest_nonzero = self.digits.length() > 1
      if first > '5' || (first == '5' && rest_nonzero) {
        return { ..self, digits: "1", point: self.point + 1, }
      }
    }
    return { ..self, digits: "", point: 0, }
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
pub fn py_format_g(x : Double, precision : Int32) -> String {
  if special(x) is Some(s) {
    return s
  }
  let p = precision.max(1)
  let d = exact_decimal_of(x).round_sig(p)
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
pub fn py_format_f(x : Double, precision : Int32) -> String {
  if special(x) is Some(s) {
    return s
  }
  let precision = precision.max(0)
  exact_decimal_of(x).round_frac(precision).fixed(precision)
}

///|
/// 10^n for 0 <= n <= 22, all exact doubles.
let exact_powers_of_ten : FixedArray[Double] = {
  let p = FixedArray::make(23, 1.0)
  for i in 1..<23 {
    p[i] = p[i - 1] * 10.0
  }
  p
}

///|
/// Python's round(x, digits) for a float: the exact value of `x` rounded to
/// the nearest multiple of 10^-digits (ties to even), read back as a double.
pub fn py_round(x : Double, digits : Int32) -> Double {
  if x.is_nan() || x.is_inf() || x == 0.0 {
    return x
  }
  // CPython's NDIGITS_MAX / NDIGITS_MIN
  if digits > 323 {
    return x
  }
  if digits < -308 {
    return 0.0 * x
  }
  // Fast path: y = x * 10^digits is within half an ulp of the exact product,
  // so unless that is close to a tie its rounding is the exact one, and
  // r / 10^digits is then the correctly rounded quotient Python returns.
  if digits >= 0 && digits <= 22 {
    let scale = exact_powers_of_ten[digits]
    let y = x * scale
    if y.abs() < 4503599627370496.0 {
      let f = y.floor()
      let diff = y - f
      if (diff - 0.5).abs() > y.abs() * 2.3e-16 {
        let r = if diff > 0.5 { f + 1.0 } else { f }
        let result = r / scale
        // keep the sign of x for results that round to zero, like Python
        return if result == 0.0 && x < 0.0 { -0.0 } else { result }
      }
    }
  }
  let d = exact_decimal_of(x).round_frac(digits)
  if d.digits == "" {
    return if x < 0.0 { -0.0 } else { 0.0 }
  }
  let sign = if d.negative { "-" } else { "" }
  @string.parse_double("\{sign}0.\{d.digits}e\{d.point}") catch {
    _ => abort("unreachable: malformed decimal")
  }
}

///|
/// Python's str() of a tuple of floats: "(1.0, 2.5, -3.0)".
fn py_tuple(values : Array[Double]) -> String {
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
