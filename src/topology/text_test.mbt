// Tests of text.mbt, from build123d's tests/test_text.py, test_compound.py
// (test_make_text) and test_build_sketch.py (the Text tests).
//
// Fonts come from the system: the tests ask for "Arial" (on macOS
// /System/Library/Fonts/Supplemental/Arial.ttf). Sizes are checked only when
// Arial was found; face counts hold for any font with closed glyphs. The
// bundled "singleline" font (Relief SingleLine Clean, shim/fonts) is always
// there.

///|
let bundled_font_path : String = "shim/fonts/ReliefSingleLineClean-Regular.otf"

///|
fn arial_found() -> Bool raise {
  let (name, _, _) = @topology.Compound::resolve_font()
  name == "Arial"
}

///|
test "make_text: glyph faces and size (Arial)" {
  let text = @topology.Compound::make_text("test", 10.0)
  assert_eq(text.faces().length(), 4)
  for f in text.faces() {
    assert_true(near(f.normal_at().z, 1.0))
  }
  if arial_found() {
    // Arial "test" at 10 units, centred both ways
    let bbox = text.bounding_box()
    assert_true(near(bbox.size.x, 15.869, tol=0.01))
    assert_true(near(bbox.size.y, 7.114, tol=0.01))
    assert_true(near(bbox.center().x, 0.051, tol=0.01))
    assert_true(near(text.area(), 39.277, tol=0.01))
  }
  // align places the bounding box
  let aligned = @topology.Compound::make_text("test", 10.0, align=(Min, Min))
  assert_true(vec_near(aligned.bounding_box().min, 0, 0, 0))
  let top = @topology.Compound::make_text("test", 10.0, align=(Max, Max))
  assert_true(near(top.bounding_box().max.x, 0.0))
  assert_true(near(top.bounding_box().max.y, 0.0))
  // text_align places the text against the origin
  let left = @topology.Compound::make_text(
    "test",
    10.0,
    text_align=(Left, Bottom),
  )
  assert_true(left.bounding_box().min.x >= 0.0)
  assert_true(left.bounding_box().min.x < 1.0)
  assert_true(near(left.bounding_box().min.y, 0.0, tol=0.5))
  // a blank string draws nothing
  assert_true(@topology.Compound::make_text("", 10.0).faces().is_empty())
}

///|
test "make_text: on a path (test_compound.test_make_text)" {
  let arc = @topology.Edge::make_three_point_arc(
    v(-50, 0, 0),
    v(0, 20, 0),
    v(50, 0, 0),
  )
  let text = @topology.Compound::make_text("test", 10.0, text_path=arc)
  assert_eq(text.faces().length(), 4)
  let text = @topology.Compound::make_text(
    "test",
    10.0,
    align=(Max, Max),
    text_path=arc,
  )
  assert_eq(text.faces().length(), 4)
  // glyphs follow the path: further along, higher up the arc
  let on_path = @topology.Compound::make_text(
    "test",
    10.0,
    text_path=arc,
    position_on_path=0.5,
  )
  assert_true(on_path.bounding_box().max.y > 18.0)
  let singleline = @topology.Compound::make_text(
    "test",
    10.0,
    font="singleline",
    text_path=arc,
  )
  let outline = @topology.Compound::make_text(
    "test",
    10.0,
    font="singleline",
    text_path=arc,
    single_line_width=0.2,
  )
  assert_eq(singleline.faces().length(), 0)
  assert_true(singleline.wires().length() >= 4)
  assert_eq(outline.faces().length(), 4)
}

///|
test "make_text: single-line outlines (test_build_sketch.test_text_singleline)" {
  // Issue #1238: the outlines of the strokes merge into one face per glyph
  for width in [0.4, 1.0, 1.2] {
    let digits = @topology.Compound::make_text(
      "123",
      10.0,
      font="singleline",
      single_line_width=width,
    )
    assert_eq(digits.faces().length(), 3)
    assert_true(digits.is_valid())
  }
  // strokes wide enough to run into each other fuse into one outline
  let wide = @topology.Compound::make_text(
    "the quick brown fox",
    10.0,
    font="singleline",
    single_line_width=6.0,
  )
  assert_eq(wide.faces().length(), 1)
  assert_true(wide.is_valid())
}

///|
test "make_text: text_align errors" {
  assert_eq(
    failure(() => {
      @topology.Compound::make_text("test", 2.0, text_align=(Bottom, Bottom))
    }),
    "Horizontal TextAlign must be LEFT, CENTER, or RIGHT. Got TextAlign.BOTTOM",
  )
  assert_eq(
    failure(() => {
      @topology.Compound::make_text("test", 2.0, text_align=(Left, Left))
    }),
    "Vertical TextAlign must be BOTTOM, CENTER, TOP, or TOPFIRSTLINE. Got TextAlign.LEFT",
  )
  assert_eq(
    failure(() => {
      @topology.Compound::make_text(
        "test",
        2.0,
        text_path=@topology.Face::make_rect(1, 1),
      )
    }),
    "text_path must be an Edge or a Wire",
  )
}

///|
test "resolve_font" {
  let manager = @topology.FontManager::new()
  // a missing font resolves to OpenCascade's fallback
  let missing = "__missing_build123d_font__"
  let resolved = manager.find_font(missing, Regular).unwrap()
  let (name, path, _) = @topology.Compound::resolve_font(font=missing)
  assert_eq(name, resolved.name)
  assert_eq(path, resolved.font_path(Regular))
  // the alias
  let (name, path, font) = @topology.Compound::resolve_font(font="singleline")
  assert_eq(name, "Relief SingleLine Clean")
  assert_true(path.has_suffix("ReliefSingleLineClean-Regular.otf"))
  assert_true(font.single_stroke)
  // a font file is registered and its face used
  let (name, path, _) = @topology.Compound::resolve_font(
    font="Whatever",
    font_path=bundled_font_path,
  )
  assert_eq(name, "Relief SingleLine Clean")
  assert_eq(path, bundled_font_path)
  // put the bundled font back as build123d registers it
  ignore(
    manager.register_font(bundled_font_path, override_=true, single_stroke=true),
  )
  if arial_found() {
    let (_, path, font) = @topology.Compound::resolve_font(font_style=Bold)
    assert_true(path.has_suffix(".ttf"))
    assert_true(font.has_font_aspect(Bold))
    assert_false(font.single_stroke)
  }
}

///|
test "FontManager: find_font and check_font (test_text)" {
  let manager = @topology.FontManager::new()
  let good_name = "Relief SingleLine Clean"
  let good_font = manager.find_font(good_name, Regular).unwrap()
  assert_eq(good_font.name, good_name)
  assert_true(good_font.has_font_aspect(Regular))
  let bad_font = manager.find_font("build123d", Regular).unwrap()
  assert_not_eq(bad_font.name, "build123d")
  let checked = manager.check_font(bundled_font_path).unwrap()
  assert_eq(checked.font_path(Regular), bundled_font_path)
  assert_eq(checked.name, good_name)
  assert_true(manager.check_font("ReliefSingleLineClean-Regular.otf") is None)
}

///|
test "FontManager: register_font and register_folder (test_text)" {
  let manager = @topology.FontManager::new()
  let names = manager.register_font(bundled_font_path, single_stroke=true)
  assert_eq(names, ["Relief SingleLine Clean"])
  let found = manager.find_font(names[0], Regular).unwrap()
  assert_eq(found.name, names[0])
  let folder = manager.register_folder("shim/fonts", single_stroke=true)
  assert_eq(folder, ["Relief SingleLine Clean"])
  // a file that is not a font registers nothing; a missing one is an error
  assert_eq(manager.register_font("shim/fonts/OFL.txt"), [])
  assert_true(
    failure(() => manager.register_font("shim/fonts/missing.ttf")).contains(
      "No such file",
    ),
  )
}

///|
test "available_fonts and FontInfo (test_text)" {
  let fonts = @topology.available_fonts()
  assert_true(fonts.length() > 0)
  let names = fonts.map(f => f.name)
  // sorted as Python sorts strings
  let sorted = names.copy()
  sorted.sort_by((a, b) => {
    let n = if a.length() < b.length() { a.length() } else { b.length() }
    for j in 0..<n {
      let c = a.code_unit_at(j).to_int() - b.code_unit_at(j).to_int()
      if c != 0 {
        return c
      }
    }
    a.length() - b.length()
  })
  assert_eq(names, sorted)
  let bundled = fonts.filter(f => f.name == "Relief SingleLine Clean")
  assert_eq(bundled.length(), 1)
  assert_true(bundled[0].styles == [Regular])
  assert_eq(
    "\{bundled[0]}",
    "Font(name='Relief SingleLine Clean', styles=('REGULAR',))",
  )
  let info : @topology.FontInfo = {
    name: "Arial",
    styles: [Regular, Bold, Italic, BoldItalic],
  }
  assert_eq(
    "\{info}",
    "Font(name='Arial', styles=('REGULAR', 'BOLD', 'ITALIC', 'BOLDITALIC'))",
  )
}

///|
test "make_triad" {
  let triad = @topology.Compound::make_triad(10.0)
  // three axes, three two-edge arrow heads, and the X, Y, Z strokes
  assert_eq(triad.edges().length(), 17)
  let bbox = triad.bounding_box()
  assert_true(near(bbox.min.x, -0.85, tol=1.0e-3))
  assert_true(bbox.max.x > 10.0)
  assert_true(bbox.max.y > 10.0)
  assert_true(bbox.max.z > 10.0)
  // the labels sit beyond the axis ends
  let labels = triad.edges().filter_by(e => e.center().x > 10.0)
  assert_true(labels.length() >= 2)
}
