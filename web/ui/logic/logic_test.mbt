///|
test "numbers print the shortest way" {
  assert_eq(@logic.fmt_value(60.0), "60")
  assert_eq(@logic.fmt_value(1.5), "1.5")
  assert_eq(@logic.fmt_value(0.35000000000000003), "0.35")
  assert_eq(@logic.fmt_value(-0.125), "-0.125")
  assert_eq(@logic.fmt_value(0.05), "0.05")
  assert_eq(@logic.fmt_value(-0.0001), "0")
  assert_eq(@logic.fmt_value(1234.0005), "1234.001")
  assert_eq(@logic.parse_number(" 12.5 "), Some(12.5))
  assert_eq(@logic.parse_number("abc"), None)
  assert_eq(@logic.parse_number(""), None)
}

///|
test "links round-trip and clamp" {
  let gear = @logic.format_hash(2, [24.0, 2, 12, 20, 6, 1])
  assert_eq(gear, "#gear/24,2,12,20,6,1")
  assert_eq(@logic.parse_hash(gear), (2, [24.0, 2, 12, 20, 6, 1]))
  // out of range and off the step: snapped
  assert_eq(
    @logic.parse_hash("#gear/999,2.1,12,20,6,9"),
    (2, [60.0, 2, 12, 20, 6, 2]),
  )
  // too few, none, unknown model, nothing
  assert_eq(@logic.parse_hash("#gear/24,2"), (2, [24.0, 2, 12, 20, 6, 1]))
  assert_eq(@logic.parse_hash("#vase"), (4, [120.0, 30, 45, 16, 22, 2]))
  assert_eq(@logic.parse_hash("#nope/1,2"), (0, [60.0, 40, 10, 5, 1.5, 8, 10]))
  assert_eq(@logic.parse_hash(""), (0, [60.0, 40, 10, 5, 1.5, 8, 10]))
  // every model's defaults survive the trip
  for i, m in @spec.models {
    let d = m.defaults()
    assert_eq(@logic.parse_hash(@logic.format_hash(i, d)), (i, d))
  }
}

///|
fn snap(model : Int32, values : Array[Double]) -> @logic.Snapshot {
  { model, values, }
}

///|
test "a drag is one step of undo" {
  let a = snap(0, [1.0, 2])
  let mut e = @logic.Edits::new(a)
  assert_false(e.can_undo())
  // a drag through three values, then let go
  for x in [3.0, 4, 5] {
    e = e.preview(snap(0, [1.0, x]))
  }
  assert_true(e.can_undo())
  assert_false(e.can_redo())
  e = e.settle()
  assert_eq(e.past.length(), 1)
  e = e.commit(snap(1, [7.0]))
  e = e.undo()
  assert_eq(e.current, snap(0, [1.0, 5]))
  e = e.undo()
  assert_eq(e.current, a)
  assert_false(e.can_undo())
  e = e.redo()
  assert_eq(e.current, snap(0, [1.0, 5]))
  // a new edit forgets what could be redone
  e = e.commit(snap(0, [9.0, 9]))
  assert_false(e.can_redo())
  // undo during a drag takes the drag back
  e = e.preview(snap(0, [9.0, 1]))
  e = e.undo()
  assert_eq(e.current, snap(0, [9.0, 9]))
  // unchanged commits add nothing
  let before = e.past.length()
  e = e.commit(e.current)
  assert_eq(e.past.length(), before)
}

///|
test "undo remembers a hundred steps" {
  let mut e = @logic.Edits::new(snap(0, [0.0]))
  for i in 1..<=150 {
    e = e.commit(snap(0, [i.to_double()]))
  }
  assert_eq(e.past.length(), @logic.history_limit)
  assert_eq(e.past[0], snap(0, [50.0]))
}

///|
test "highlighting keeps the source and colours its pieces" {
  let src = "fn f(p : Array[Double]) -> @topology.Shape raise {\n  let x = 1.5e-3 // a \"comment\"\n  \"str \\\" ing\" + 0x1F + @math.PI + a2\n}"
  let pieces = @logic.highlight(src)
  assert_eq(pieces.map(p => p.1).join(""), src)
  let kinds = (t : @logic.Token) => pieces.filter(p => p.0 == t).map(p => p.1)
  assert_eq(kinds(Keyword), ["fn", "raise", "let"])
  assert_eq(kinds(TypeName), ["Array", "Double"])
  assert_eq(kinds(Package), ["@topology.Shape", "@math.PI"])
  assert_eq(kinds(Number), ["1.5e-3"])
  assert_eq(kinds(Comment), ["// a \"comment\""])
  assert_eq(kinds(Str), ["\"str \\\" ing\""])
  // an unclosed quote is plain
  assert_eq(@logic.highlight("\"abc"), [(Plain, "\"abc")])
}

///|
/// Points on the screen of a camera at `eye` with `frame`, in a view
/// `w` × `h` with vertical field of view `fov`.
fn projector(
  eye : @logic.V3,
  frame : @logic.Frame,
  w : Double,
  h : Double,
  fov : Double,
) -> (@logic.V3) -> @logic.P2? {
  let t = @math.tan(fov * 3.141592653589793 / 360.0)
  p => {
    let d = p - eye
    let depth = -d.dot(frame.back)
    if depth <= 0.0 {
      None
    } else {
      let x = d.dot(frame.right) / (depth * t * w / h)
      let y = d.dot(frame.up) / (depth * t)
      Some(@logic.P2::new((x + 1.0) * w / 2.0, (1.0 - y) * h / 2.0))
    }
  }
}

///|
fn box_corners(lo : @logic.V3, hi : @logic.V3) -> Array[@logic.V3] {
  let out = []
  for x in [lo.x, hi.x] {
    for y in [lo.y, hi.y] {
      for z in [lo.z, hi.z] {
        out.push(@logic.V3::new(x, y, z))
      }
    }
  }
  out
}

///|
test "framing fills the free window and keeps every point in it" {
  // a long thin bar in a narrow, tall view: the old framing by the 3D
  // diagonal and vertical field of view cut its ends off
  let (w, h, fov) = (420.0, 900.0, 35.0)
  let margins = (24.0, 24.0, 60.0, 110.0) // left, right, top, bottom
  let window = @logic.Window::new(
    w,
    h,
    fov,
    left=margins.0,
    right=margins.1,
    top=margins.2,
    bottom=margins.3,
  ).unwrap()
  let lo = @logic.V3::new(-60, -5, 0)
  let hi = @logic.V3::new(60, 5, 10)
  for view in @logic.views {
    let frame = @logic.Frame::looking(view.1)
    let fitter = @logic.Fitter::new((lo + hi).scale(0.5), frame, window)
    let corners = box_corners(lo, hi)
    for p in corners {
      fitter.add(p)
    }
    let fit = fitter.fit().unwrap()
    let eye = fit.target + frame.back.scale(fit.distance)
    let project = projector(eye, frame, w, h, fov)
    let mut x0 = 1.0e9
    let mut x1 = -1.0e9
    let mut y0 = 1.0e9
    let mut y1 = -1.0e9
    for p in corners {
      let s = project(p).unwrap()
      x0 = x0.min(s.x)
      x1 = x1.max(s.x)
      y0 = y0.min(s.y)
      y1 = y1.max(s.y)
    }
    // inside the window, to within a pixel
    assert_true(x0 >= margins.0 - 1.0 && x1 <= w - margins.1 + 1.0)
    assert_true(y0 >= margins.2 - 1.0 && y1 <= h - margins.3 + 1.0)
    // and touching it on two opposite sides: as large as it can be
    let touches_x = (x0 - margins.0).abs() < 1.0 &&
      (x1 - (w - margins.1)).abs() < 1.0
    let touches_y = (y0 - margins.2).abs() < 1.0 &&
      (y1 - (h - margins.3)).abs() < 1.0
    if !(touches_x || touches_y) {
      fail("\{view.0}: \{x0} \{x1} \{y0} \{y1}")
    }
  }
}

///|
test "standard views are recognised" {
  for v in @logic.views {
    assert_eq(@logic.view_name(v.1.scale(3.0)), Some(v.0))
  }
  assert_eq(@logic.view_name(@logic.V3::new(1, 1, 1)), None)
  // top view: the screen's up is +y
  let top = @logic.Frame::looking(@logic.V3::new(0, 0, 1))
  assert_true(top.up.y > 0.99)
}

///|
test "dimensions sit below the part, outside it" {
  let (w, h, fov) = (800.0, 600.0, 35.0)
  let frame = @logic.Frame::looking(@logic.views[0].1)
  let lo = @logic.V3::new(-30, -20, -5)
  let hi = @logic.V3::new(30, 20, 5)
  let eye = frame.back.scale(250.0)
  let project = projector(eye, frame, w, h, fov)
  let centre = project(@logic.V3::new(0, 0, 0)).unwrap()
  let length = @logic.place_dimension(lo, hi, 0, lo.x, hi.x, project).unwrap()
  // below the centre on screen, and spanning the length
  assert_true(length.label.y > centre.y)
  let height = @logic.place_dimension(
    lo,
    hi,
    2,
    lo.z,
    hi.z,
    project,
    shortest=10.0,
  ).unwrap()
  assert_true(height.label.x < centre.x)
  // the label sits on the line, between its ends
  let mid = @logic.P2::new(
    0.5 * (length.start.x + length.end.x),
    0.5 * (length.start.y + length.end.y),
  )
  assert_true((mid.x - length.label.x).abs() < 1.0e-6)
  // too short on screen: not drawn
  assert_eq(
    @logic.place_dimension(lo, hi, 2, lo.z, hi.z, project, shortest=500.0),
    None,
  )
}

///|
test "the sheet comes to rest at the nearest height, a flick carries it on" {
  let stops = @logic.sheet_stops(800.0)
  assert_eq(stops, [132.0, 400.0, 744.0])
  // let go without moving: the nearest height
  inspect(@logic.settle_sheet(300.0, 0.0, stops).name(), content="half")
  inspect(@logic.settle_sheet(200.0, 0.0, stops).name(), content="peek")
  inspect(@logic.settle_sheet(700.0, 0.0, stops).name(), content="full")
  // a flick up from just above the peek reaches half; one down drops to it
  inspect(@logic.settle_sheet(180.0, 1.2, stops).name(), content="half")
  inspect(@logic.settle_sheet(380.0, -1.5, stops).name(), content="peek")
  // taps go up a height at a time, and round
  inspect(@logic.Sheet::Peek.next().next().next().name(), content="peek")
  inspect(@logic.Sheet::Full.name(), content="full")
}

///|
test "the panel's width stays within its bounds, in whole pixels" {
  assert_eq(@logic.panel_width(420.4), 420.0)
  assert_eq(@logic.panel_width(100.0), @logic.panel_min)
  assert_eq(@logic.panel_width(5000.0), @logic.panel_max)
  assert_eq(@logic.panel_width(0.0 / 0.0), @logic.panel_default)
}

///|
test "the palette finds commands by their letters, word starts first" {
  let texts = [
    "Set Length", "Download STL", "Download STEP", "Plate", "Spring", "Turn edges off",
    "View: Top",
  ]
  let ranked = (q : String) => @logic.rank(q, texts).map(i => texts[i])
  // everything, in order, for no query
  assert_eq(ranked("").length(), texts.length())
  // the letters of a word's start win over scattered ones
  assert_eq(ranked("stl")[0], "Download STL")
  assert_eq(ranked("step"), ["Download STEP"])
  assert_eq(ranked("spr")[0], "Spring")
  assert_eq(ranked("PLATE"), ["Plate"])
  assert_eq(ranked("vt")[0], "View: Top")
  assert_eq(ranked("edges")[0], "Turn edges off")
  // letters out of order don't match
  assert_eq(ranked("etalp"), [])
  assert_eq(@logic.fuzzy_score("zz", "Plate"), None)
}

///|
test "other words find a command too, but its own words come first" {
  let texts = ["Set length", "Download STL"]
  let also = ["parameter", "export save file"]
  assert_eq(@logic.rank("export", texts, also~), [1])
  // letters aren't picked from the label and the other words together
  assert_eq(@logic.rank("spr", texts, also~), [])
  assert_eq(@logic.rank("len", texts, also~), [0])
}

///|
test "a word start ahead is passed over when the rest wouldn't fit after it" {
  // "s" could start "spring", but then "et" has nowhere to go
  assert_true(@logic.fuzzy_score("set", "Reset spring") is Some(_))
  assert_true(@logic.fuzzy_score("eset", "Reset elbow") is Some(_))
  assert_true(@logic.fuzzy_score("rn", "Turn X-ray off") is Some(_))
  // and it is still taken when it fits
  assert_eq(@logic.rank("spr", ["Reset spring", "Spring"]).length(), 2)
}

///|
test "links naming an unknown model or holding words get the defaults" {
  let plate = [60.0, 40, 10, 5, 1.5, 8, 10]
  assert_eq(@logic.parse_hash("#unknown/10,20,30,40,50,60,70"), (0, plate))
  // nothing shifts into the wrong slot
  assert_eq(
    @logic.parse_hash("#gear/24,bad,2,12,20,6,1"),
    (2, [24.0, 2, 12, 20, 6, 1]),
  )
  assert_eq(
    @logic.parse_hash("#gear/30,bad,2,12,20,6"),
    (2, [24.0, 2, 12, 20, 6, 1]),
  )
  assert_eq(@logic.parse_hash("#plate/100%"), (0, plate))
}

///|
test "huge numbers are written without overflowing" {
  assert_eq(@logic.parse_number(@logic.fmt_value(-1.0e20)), Some(-1.0e20))
  assert_eq(@logic.parse_number(@logic.fmt_value(9.0e15)), Some(9.0e15))
  assert_eq(@logic.fmt_value(123456789012.5), "123456789012.5")
}

///|
test "colours for the worker" {
  assert_eq(@logic.hex_rgb("#2f5fd0"), Some(0x2f5fd0))
  assert_eq(@logic.hex_rgb("#D4AF37"), Some(0xd4af37))
  assert_eq(@logic.hex_rgb("model"), None)
  assert_eq(@logic.hex_rgb("#12345g"), None)
}
