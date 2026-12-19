// Port of build123d tests/test_direct_api/test_color.py

///|
/// np.testing.assert_allclose(actual, desired, rtol) with atol = 0:
/// |actual - desired| <= rtol * |desired|, element-wise. Returns an error
/// message, or "" when the arrays agree.
fn col_allclose(
  actual : Array[Double],
  desired : Array[Double],
  rtol : Double,
) -> String {
  if actual.length() != desired.length() {
    return "shape mismatch: \{actual} vs \{desired}"
  }
  for i in 0..<actual.length() {
    if !((actual[i] - desired[i]).abs() <= rtol * desired[i].abs()) {
      return "not close at [\{i}]: actual \{actual} desired \{desired}"
    }
  }
  ""
}

///|
/// Run parametrized cases: every case is checked, failures are reported
/// together with their pytest ids.
fn col_check_cases(
  cases : Array[(String, () -> Array[Double] raise, Array[Double])],
  rtol : Double,
) -> Unit raise {
  let failures = []
  for case in cases {
    let (id, make, expected) = case
    let msg = col_allclose(make(), expected, rtol) catch { e => "raised \{e}" }
    if msg != "" {
      failures.push("[\{id}] \{msg}")
    }
  }
  if failures.length() > 0 {
    fail(failures.join("\n"))
  }
}

///|
/// math.isclose(a, b, rel_tol=rel_tol) (abs_tol = 0)
fn col_isclose(a : Double, b : Double, rel_tol : Double) -> Bool {
  (a - b).abs() <= rel_tol * a.abs().max(b.abs())
}

///|
/// Python float `x % 1.0`
fn col_mod1(x : Double) -> Double {
  let r = x % 1.0
  if r < 0.0 {
    r + 1.0
  } else {
    r
  }
}

///|
fn col_expect_error(id : String, f : () -> Unit raise) -> String {
  try {
    f()
    "[\{id}] expected an error"
  } catch {
    _ => ""
  }
}

///|
fn col_hues(colors : Array[@geometry.Color]) -> Array[Double] {
  colors.map(c => {
    let t = c.to_array()
    @geometry.rgb_to_hls(t[0], t[1], t[2]).0
  })
}

// Overloads

///|
test "test_overload_name" {
  col_check_cases(
    [
      (
        "name",
        () => @geometry.Color::from_name("blue").to_array(),
        [0, 0, 1, 1],
      ),
      (
        "name + kw alpha",
        () => @geometry.Color::from_name("blue", alpha=0.5).to_array(),
        [0, 0, 1, 0.5],
      ),
      (
        "name + alpha",
        () => @geometry.Color::from_name("blue", alpha=0.5).to_array(),
        [0, 0, 1, 0.5],
      ),
    ],
    1.0e-5,
  )
}

///|
test "test_overload_rgba" {
  col_check_cases(
    [
      (
        "rgb",
        () => @geometry.Color::new(0.0, 1.0, 0.0).to_array(),
        [0, 1, 0, 1],
      ),
      (
        "rgba",
        () => @geometry.Color::new(1.0, 1.0, 0.0, alpha=0.5).to_array(),
        [1, 1, 0, 0.5],
      ),
      (
        "rgb + kw alpha",
        () => @geometry.Color::new(1.0, 1.0, 0.0, alpha=0.5).to_array(),
        [1, 1, 0, 0.5],
      ),
      (
        "kw rgba",
        () => @geometry.Color::new(0.1, 0.2, 0.3, alpha=0.5).to_array(),
        [0.1, 0.2, 0.3, 0.5],
      ),
    ],
    1.0e-5,
  )
}

///|
test "test_overload_hex" {
  col_check_cases(
    [
      (
        "color_code",
        () => @geometry.Color::from_code(0x996692).to_array(),
        [0x99.0 / 0xFF.0, 0x66.0 / 0xFF.0, 0x92.0 / 0xFF.0, 1],
      ),
      (
        "color_code + alpha",
        () => @geometry.Color::from_code(0x006692, alpha=0x80).to_array(),
        [0, 0x66.0 / 0xFF.0, 0x92.0 / 0xFF.0, 0x80.0 / 0xFF.0],
      ),
      (
        "color_code + kw alpha",
        () => @geometry.Color::from_code(0x006692, alpha=0x80).to_array(),
        [0, 102.0 / 255.0, 146.0 / 255.0, 128.0 / 255.0],
      ),
      (
        "kw color_code + alpha",
        () => @geometry.Color::from_code(0x996692, alpha=0xCC).to_array(),
        [153.0 / 255.0, 102.0 / 255.0, 146.0 / 255.0, 204.0 / 255.0],
      ),
      (
        "black color_code",
        () => @geometry.Color::from_code(0x000000).to_array(),
        [0, 0, 0, 1],
      ),
      (
        "black color_code + alpha",
        () => @geometry.Color::from_code(0x000000, alpha=0x80).to_array(),
        [0, 0, 0, 0x80.0 / 0xFF.0],
      ),
      (
        "kw black color_code",
        () => @geometry.Color::from_code(0x000000).to_array(),
        [0, 0, 0, 1],
      ),
    ],
    1.0e-5,
  )
}

///|
test "test_overload_tuple" {
  col_check_cases(
    [
      (
        "tuple r",
        () => @geometry.Color::from_array([0.1]).to_array(),
        [0.1, 1.0, 1.0, 1.0],
      ),
      (
        "tuple rg",
        () => @geometry.Color::from_array([0.1, 0.2]).to_array(),
        [0.1, 0.2, 1.0, 1.0],
      ),
      (
        "tuple rgb",
        () => @geometry.Color::from_array([0.1, 0.2, 0.3]).to_array(),
        [0.1, 0.2, 0.3, 1.0],
      ),
      (
        "tuple rbga",
        () => @geometry.Color::from_array([0.1, 0.2, 0.3, 0.4]).to_array(),
        [0.1, 0.2, 0.3, 0.4],
      ),
      (
        "kw tuple",
        () => @geometry.Color::from_array([0.1, 0.2, 0.3, 0.4]).to_array(),
        [0.1, 0.2, 0.3, 0.4],
      ),
    ],
    1.0e-5,
  )
}

// ColorLikes

///|
test "test_color_likes" {
  // Color(color_like) and Color(color_like=color_like) are the same call here.
  let expected = [1.0, 0, 0, 1]
  let name = fn(s : String) -> () -> Array[Double] raise {
    () => @geometry.Color::from_name(s).to_array()
  }
  let name_alpha = fn(s : String, a : Double) -> () -> Array[Double] raise {
    () => @geometry.Color::from_name(s, alpha=a).to_array()
  }
  col_check_cases(
    [
      // skipped: Quantity_ColorRGBA - OCCT wrapped object
      ("name str", name("red"), expected),
      ("name str whitespace", name("red "), expected),
      ("tuple name str", name("red"), expected),
      ("tuple name str + alpha", name_alpha("red", 1), expected),
      ("hex str rgb 24bit", name("#ff0000"), expected),
      ("hex str rgb 24bit whitespace", name(" #ff0000 "), expected),
      ("tuple hex str rgb 24bit", name("#ff0000"), expected),
      ("tuple hex str rgb 24bit + alpha", name_alpha("#ff0000", 1), expected),
      ("hex str rgba 24bit", name("#ff0000ff"), expected),
      ("hex str rgba 24bit whitespace", name(" #ff0000ff "), expected),
      ("tuple hex str rgba 24bit", name("#ff0000ff"), expected),
      (
        "tuple hex str rgba 24bit + alpha (not used)",
        name_alpha("#ff0000ff", 0.6),
        expected,
      ),
      ("hex str rgb 12bit", name("#f00"), expected),
      ("hex str rgb 12bit whitespace", name(" #f00 "), expected),
      ("tuple hex str rgb 12bit", name("#f00"), expected),
      ("tuple hex str rgb 12bit + alpha", name_alpha("#f00", 1), expected),
      ("hex str rgba 12bit", name("#f00f"), expected),
      ("hex str rgba 12bit whitespace", name(" #f00f "), expected),
      ("tuple hex str rgba 12bit", name("#f00f"), expected),
      (
        "tuple hex str rgba 12bit + alpha (not used)",
        name_alpha("#f00f", 0.6),
        expected,
      ),
      (
        "hex int",
        () => @geometry.Color::from_code(0xFF0000).to_array(),
        expected,
      ),
      (
        "tuple hex int",
        () => @geometry.Color::from_code(0xFF0000).to_array(),
        expected,
      ),
      (
        "tuple hex int + alpha",
        () => @geometry.Color::from_code(0xFF0000, alpha=0xFF).to_array(),
        expected,
      ),
      (
        "tuple rgb int",
        () => @geometry.Color::from_array([1, 0, 0]).to_array(),
        expected,
      ),
      (
        "tuple rgba int",
        () => @geometry.Color::from_array([1, 0, 0, 1]).to_array(),
        expected,
      ),
      (
        "tuple rgb float",
        () => @geometry.Color::from_array([1.0, 0.0, 0.0]).to_array(),
        expected,
      ),
      (
        "tuple rgba float",
        () => @geometry.Color::from_array([1.0, 0.0, 0.0, 1.0]).to_array(),
        expected,
      ),
    ],
    1.0e-5,
  )
}

///|
test "test_color_likes_incomplete" {
  col_check_cases(
    [
      ("empty Color()", () => @geometry.Color::white().to_array(), [1, 1, 1, 1]),
      (
        "r float",
        () => @geometry.Color::from_array([1.0]).to_array(),
        [1, 1, 1, 1],
      ),
      (
        "tuple r float",
        () => @geometry.Color::from_array([1.0]).to_array(),
        [1, 1, 1, 1],
      ),
      (
        "tuple rg float",
        () => @geometry.Color::from_array([1.0, 0.0]).to_array(),
        [1, 0, 1, 1],
      ),
    ],
    1.0e-5,
  )
}

///|
test "test_color_likes_alpha" {
  let expected = [1.0, 0, 0, 0.6]
  col_check_cases(
    [
      // skipped: Quantity_ColorRGBA - OCCT wrapped object
      (
        "tuple name str + alpha",
        () => @geometry.Color::from_name("red", alpha=0.6).to_array(),
        expected,
      ),
      (
        "tuple hex str rgb 24bit + alpha",
        () => @geometry.Color::from_name("#ff0000", alpha=0.6).to_array(),
        expected,
      ),
      (
        "tuple hex str rgba 24bit",
        () => @geometry.Color::from_name("#ff000099").to_array(),
        expected,
      ),
      (
        "tuple hex str rgb 12bit + alpha",
        () => @geometry.Color::from_name("#f00", alpha=0.6).to_array(),
        expected,
      ),
      (
        "tuple hex str rgba 12bit",
        () => @geometry.Color::from_name("#f009").to_array(),
        expected,
      ),
      (
        "tuple hex int + alpha int",
        () => @geometry.Color::from_code(0xFF0000, alpha=153).to_array(),
        expected,
      ),
      (
        "tuple rbga float",
        () => @geometry.Color::from_array([1.0, 0.0, 0.0, 0.6]).to_array(),
        expected,
      ),
    ],
    1.0e-5,
  )
}

// Exceptions

///|
test "test_exceptions_color_name" {
  let cases = [
    ("invalid color name", "build123d"),
    ("invalid rgb 12bit", "#ffg"),
    ("invalid rgba 12bit", "#fffg"),
    ("invalid rgb 24bit", "#fffgg"),
    ("invalid rgba 24bit", "#fff00gg"),
    ("short rgb 12bit", "#ff"),
    ("short rgb 24bit", "#fffff"),
    ("short rgba 24bit", "#fffffff"),
    ("long rgba 24bit", "#fffffffff"),
  ]
  let failures = []
  for case in cases {
    let (id, name) = case
    let msg = col_expect_error(id, () => {
      @geometry.Color::from_name(name) |> ignore
    })
    if msg != "" {
      failures.push(msg)
    }
  }
  if failures.length() > 0 {
    fail(failures.join("\n"))
  }
}

// skipped: test_exceptions_color_type - Python type-dispatch errors (dict / str+str / float+str / int+str args)

// Methods

// skipped: test_rgba_wrapped - OCCT wrapped Quantity_ColorRGBA

// skipped: test_copy - copy.copy

///|
test "test_str_repr_is" {
  let c = @geometry.Color::new(1, 0, 0)
  inspect("\{c}", content="Color: (1.0, 0.0, 0.0, 1.0) is 'RED'")
  inspect(c.repr(), content="Color(1.0, 0.0, 0.0, 1.0)")
}

///|
test "test_str_repr_near" {
  let c = @geometry.Color::new(1, 0.5, 0)
  inspect("\{c}", content="Color: (1.0, 0.5, 0.0, 1.0) near 'DARKORANGE1'")
  inspect(c.repr(), content="Color(1.0, 0.5, 0.0, 1.0)")
}

///|
test "TestColorCategoricalSet: test_returns_expected_number_of_colors" {
  let colors = @geometry.Color::categorical_set(5)
  assert_eq(colors.length(), 5)
  // all(isinstance(c, Color) for c in colors): guaranteed by the type
}

///|
test "TestColorCategoricalSet: test_colors_are_evenly_spaced_in_hue" {
  let count = 8
  let colors = @geometry.Color::categorical_set(count)
  let hues = col_hues(colors)
  let diffs = Array::makei(count, i => col_mod1(hues[(i + 1) % count] - hues[i]))
  let mut sum = 0.0
  for d in diffs {
    sum += d
  }
  let avg_diff = sum / diffs.length().to_double()
  assert_true(
    diffs.iter().all(d => col_isclose(d, avg_diff, 1.0e-2)),
    msg="hue diffs \{diffs} not evenly spaced (avg \{avg_diff})",
  )
}

///|
test "TestColorCategoricalSet: test_starting_hue_as_float" {
  let t = @geometry.Color::categorical_set(1, starting_hue=0.25)[0].to_array()
  let h = @geometry.rgb_to_hls(t[0], t[1], t[2]).0
  assert_true(col_isclose(h, 0.25, 0.05), msg="hue \{h}")
}

///|
test "TestColorCategoricalSet: test_starting_hue_as_int_hex" {
  // Blue (0x0000FF) should be valid and return a Color
  let colors = @geometry.Color::categorical_set_from_code(1, 0x0000FF)
  assert_eq(colors.length(), 1)
}

// skipped: TestColorCategoricalSet.test_starting_hue_invalid_type - Python TypeError for a str argument

///|
test "TestColorCategoricalSet: test_starting_hue_out_of_range" {
  let msgs = [
    col_expect_error("1.5", () => {
      @geometry.Color::categorical_set(3, starting_hue=1.5) |> ignore
    }),
    col_expect_error("-0.1", () => {
      @geometry.Color::categorical_set(3, starting_hue=-0.1) |> ignore
    }),
  ].filter(m => m != "")
  if msgs.length() > 0 {
    fail(msgs.join("\n"))
  }
}

///|
test "TestColorCategoricalSet: test_starting_hue_negative_int" {
  let msg = col_expect_error("-1", () => {
    @geometry.Color::categorical_set_from_code(3, -1) |> ignore
  })
  if msg != "" {
    fail(msg)
  }
}

///|
test "TestColorCategoricalSet: test_constant_alpha_applied" {
  let colors = @geometry.Color::categorical_set(3, alpha=0.7)
  for c in colors {
    let a = c.to_array()[3]
    assert_true(col_isclose(a, 0.7, 1.0e-6), msg="alpha \{a}")
  }
}

///|
test "TestColorCategoricalSet: test_iterable_alpha_applied" {
  let alphas = [0.1, 0.5, 0.9]
  let colors = @geometry.Color::categorical_set(3, alphas~)
  for i in 0..<alphas.length() {
    let returned_alpha = colors[i].to_array()[3]
    assert_true(
      col_isclose(alphas[i], returned_alpha, 1.0e-6),
      msg="alpha \{alphas[i]} vs \{returned_alpha}",
    )
  }
}

///|
test "TestColorCategoricalSet: test_iterable_alpha_length_mismatch" {
  let msg = col_expect_error("length mismatch", () => {
    @geometry.Color::categorical_set(4, alphas=[0.5, 0.7]) |> ignore
  })
  if msg != "" {
    fail(msg)
  }
}

///|
test "TestColorCategoricalSet: test_hues_wrap_around" {
  let colors = @geometry.Color::categorical_set(10, starting_hue=0.95)
  let hues = col_hues(colors)
  assert_true(hues.iter().all(h => 0.0 <= h && h <= 1.0), msg="hues \{hues}")
}

///|
test "TestColorCategoricalSet: test_alpha_defaults_to_one" {
  let colors = @geometry.Color::categorical_set(4)
  for c in colors {
    let a = c.to_array()[3]
    assert_true(col_isclose(a, 1.0, 1.0e-6), msg="alpha \{a}")
  }
}

// skipped: test_unsupported_color_definition - Python TypeError for object() argument

///|
test "TestColorEquality: test_equal_by_value" {
  assert_true(
    @geometry.Color::from_name("red") == @geometry.Color::new(1, 0, 0),
  )
  assert_true(
    @geometry.Color::from_name("red") == @geometry.Color::from_code(0xFF0000),
  )
  assert_true(
    @geometry.Color::from_name("red", alpha=0.5) ==
    @geometry.Color::new(1, 0, 0, alpha=0.5),
  )
  // skipped: Color("steelblue") == copy.deepcopy(Color("steelblue")) - deepcopy
}

///|
test "TestColorEquality: test_not_equal" {
  assert_true(
    @geometry.Color::from_name("red") != @geometry.Color::from_name("blue"),
  )
  assert_true(
    @geometry.Color::from_name("red") !=
    @geometry.Color::from_name("red", alpha=0.5),
  )
  // skipped: Color("red") != (1.0, 0.0, 0.0, 1.0) and != "red" - cross-type comparison
}

///|
test "TestColorEquality: test_hash_matches_equality" {
  assert_eq(
    Hash::hash(@geometry.Color::from_name("red")),
    Hash::hash(@geometry.Color::new(1, 0, 0)),
  )
  let set : Map[@geometry.Color, Unit] = {}
  for
    c in [
      @geometry.Color::from_name("red"),
      @geometry.Color::new(1, 0, 0),
      @geometry.Color::from_name("blue"),
    ] {
    set[c] = ()
  }
  assert_eq(set.length(), 2)
  let d : Map[@geometry.Color, String] = Map::from_array([
    (@geometry.Color::from_name("blue"), "b"),
  ])
  assert_true(d.contains(@geometry.Color::new(0, 0, 1)))
}
