// Regression tests for review findings (expected values from CPython).

///|
test "py_round rounds the exact binary value, as Python's round()" {
  let cases : Array[(Double, Int32, Double)] = [
    (2.675, 2, 2.67),
    (-2.675, 2, -2.67),
    (1.15, 1, 1.1),
    (2.5, 0, 2.0),
    (0.5, 0, 0.0),
    (1.5, 0, 2.0),
    (0.6, 0, 1.0),
    (1.0, -324, 0.0),
    (1.0e-310, 309, 0.0),
    (0.1234567, 4, 0.1235),
    (1234.5678, -2, 1200.0),
    (5.0, -1, 0.0),
    (15.0, -1, 20.0),
    (25.0, -1, 20.0),
    (0.28125, 4, 0.2812),
    (0.00005, 4, 0.0001),
    (0.00015, 4, 0.0001),
    (123.456, 309, 123.456),
  ]
  for c in cases {
    let (x, d, want) = c
    let got = py_round(x, d)
    if got != want {
      fail("py_round(\{x}, \{d}) = \{got}, want \{want}")
    }
  }
  assert_true(is_negative_zero(py_round(-0.4, 0)))
}

///|
test "py_format_g rounds the exact binary value, as Python's format()" {
  let cases : Array[(Double, Int32, String)] = [
    (0.145, 2, "0.14"),
    (2.675, 3, "2.67"),
    (1.15, 2, "1.1"),
    (1234565.0, 6, "1.23456e+06"),
    (0.1, 6, "0.1"),
    (2700.0, 6, "2700"),
    (1.0e-7, 6, "1e-07"),
    (123456789.0, 6, "1.23457e+08"),
    (9.9999995, 6, "10"),
    (0.5, 0, "0.5"),
    (0.5, -1, "0.5"),
  ]
  for c in cases {
    let (x, p, want) = c
    assert_eq(py_format_g(x, p), want)
  }
}

///|
test "py_tuple of one value has Python's trailing comma" {
  assert_eq(py_tuple([1.0]), "(1.0,)")
  assert_eq(py_tuple([1.0, 2.5]), "(1.0, 2.5)")
}

///|
test "CodeAlpha repr prints the alpha as a float" {
  assert_eq(CodeAlpha(0xff0000, 1.0).repr(), "(16711680, 1.0)")
}

///|
test "rebeccapurple is a known colour name" {
  assert_eq(getrgb("rebeccapurple"), (0x66, 0x33, 0x99))
  assert_eq(normalize_color(Some(Named("RebeccaPurple"))), Some(Str("#663399")))
}

///|
test "an invalid alpha in #rrggbbaa is a ValueError, as int(..., 16) is" {
  let msg = try pbr_color(Named("#ff0000zz"), false) catch {
    ValueError(m) => m
    e => fail("unexpected \{e}")
  } noraise {
    _ => fail("no error raised")
  }
  assert_eq(msg, "invalid literal for int() with base 16: 'zz'")
  let (rgb, alpha) = pbr_color(Named("#ff000080"), false)
  assert_eq(rgb, [1.0, 0.0, 0.0])
  assert_eq(alpha, Some(128.0 / 255.0))
}

///|
test "factory() returns a copy of the registry's argument list" {
  let f = factory("aluminum")
  let n = f.params.length()
  f.params.clear()
  assert_eq(factory("aluminum").params.length(), n)
}

///|
test "lex_compare orders by code point" {
  assert_true(lex_compare("\u{10000}", "\u{e000}") > 0)
  assert_true(lex_compare("abc", "abd") < 0)
  assert_true(lex_compare("ab", "abc") < 0)
  assert_eq(lex_compare("abc", "abc"), 0)
}
