// Ported from build123d tests/test_importers.py (ImportSVG) and from
// ocpsvg's tests/test_svg.py (the document importer import_svg is built
// on), with their expected values.

///|
fn svg_doc(body : String, attrs~ : String = "") -> String {
  "<svg xmlns=\"http://www.w3.org/2000/svg\" \{attrs}>\{body}</svg>"
}

///|
/// The shapes of a document with one <path d=...> (filled unless `fill`).
fn svg_path(
  d : String,
  fill~ : String = "black",
) -> @topology.ShapeList[@topology.Shape] raise {
  @importers.import_svg_text(
    svg_doc("<path d=\"\{d}\" fill=\"\{fill}\"/>"),
    flip_y=false,
    align=None,
  )
}

///|
fn faces_of(
  shapes : @topology.ShapeList[@topology.Shape],
) -> Array[@topology.Face] {
  shapes
  .to_array()
  .filter_map(s => {
    match s {
      Face(f) => Some(f)
      _ => None
    }
  })
}

///|
fn wires_of(
  shapes : @topology.ShapeList[@topology.Shape],
) -> Array[@topology.Wire] {
  shapes
  .to_array()
  .filter_map(s => {
    match s {
      Wire(w) => Some(w)
      _ => None
    }
  })
}

///|
fn hole_counts(
  shapes : @topology.ShapeList[@topology.Shape],
) -> Array[Int32] raise {
  let out = []
  for f in faces_of(shapes) {
    out.push(f.inner_wires().length())
  }
  out.sort()
  out
}

///|
fn center2(s : @topology.Shape) -> (Double, Double) raise {
  let c = s.bounding_box().center()
  (c.x, c.y)
}

///|
fn near2(
  a : (Double, Double),
  b : (Double, Double),
  tol~ : Double = 1.0e-6,
) -> Bool {
  near(a.0, b.0, tol~) && near(a.1, b.1, tol~)
}

// --- build123d ImportSVG ----------------------------------------------------

///|
test "import_svg: labels by id and inkscape:label" {
  for tag in ["id", "inkscape:label"] {
    let svg = @importers.import_svg(
      "src/importers/testdata/svg_import_test.svg",
      label_by=tag,
    )
    let base = svg.filter_by(fn(s) { s.label().contains("base") })
    let holes = svg.filter_by(fn(s) { s.label().contains("hole") })
    let wires = svg.filter_by(fn(s) { s.label().contains("wire") })
    assert_eq(base.length(), 1)
    assert_eq(holes.length(), 2)
    assert_eq(wires.length(), 1)
    assert_true(base.at(0) is Face(_))
    assert_true(wires.at(0) is Wire(_))
  }
  let svg = @importers.import_svg(
    "src/importers/testdata/svg_import_test.svg",
    label_by="inkscape:label",
  )
  assert_eq(svg.to_array().map(s => s.label()), [
    "label_base", "label_wire", "label_red_hole", "label_blue_hole",
  ])
  // the circles' colours: fill:#800000 and fill:#000080
  assert_eq(
    svg.at(2).color().map(c => c.to_array()),
    Some([0.5019608, 0, 0, 1]),
  )
  assert_eq(
    svg.at(3).color().map(c => c.to_array()),
    Some([0, 0, 0.5019608, 1]),
  )
  // the rounded rectangle of the base: 4 lines and 4 quarter ellipses
  assert_eq(svg.at(0).edges().length(), 8)
  assert_eq(
    failure(() => @importers.import_svg("no_such.svg")),
    "FileNotFoundError: no_such.svg",
  )
}

///|
test "import_svg: colours" {
  let svg = @importers.import_svg_text(
    svg_doc(
      "<rect width=\"5\" height=\"10\" class=\"blue\" fill=\"none\" stroke=\"#0000ff\"/>" +
      "<rect width=\"8\" height=\"4\" class=\"red\" fill=\"#ff0000\"/>" +
      "<rect width=\"12\" height=\"3\"/>",
    ),
  )
  assert_eq(svg.length(), 3)
  let colors = svg.to_array().map(s => s.color().map(c => c.repr()))
  assert_eq(colors, [
    Some(@geometry.Color::new(0, 0, 1, alpha=1).repr()),
    Some(@geometry.Color::new(1, 0, 0, alpha=1).repr()),
    Some(@geometry.Color::new(0, 0, 0, alpha=1).repr()),
  ])
  assert_true(svg.at(0) is Wire(_))
  assert_true(svg.at(1) is Face(_))
  // ocpsvg test_svg_doc_metadata: labels by class
  let svg = @importers.import_svg_text(
    svg_doc(
      "<rect width=\"5\" height=\"10\" class=\"blue\" fill=\"none\" stroke=\"#0000ff\"/>" +
      "<rect width=\"8\" height=\"4\" class=\"red\" fill=\"#ff0000\"/>" +
      "<rect width=\"12\" height=\"3\"/>",
    ),
    label_by="class",
  )
  assert_eq(svg.to_array().map(s => s.label()), ["blue", "red", ""])
}

///|
test "import_svg: origin" {
  let src = svg_doc(
    "<circle r=\"1\" cx=\"2\" cy=\"3\"/>",
    attrs="viewBox=\"1 1 6 8\" width=\"6\" height=\"8\"",
  )
  let svg = @importers.import_svg_text(src, align=None, flip_y=false)
  assert_true(near2(center2(svg.at(0)), (2.0, 3.0)))
  let svg = @importers.import_svg_text(src, align=None, flip_y=true)
  assert_true(near2(center2(svg.at(0)), (2.0, -3.0)))
}

///|
test "import_svg: align" {
  let src = svg_doc(
    "<rect x=\"1\" y=\"1\" width=\"6\" height=\"8\"/>",
    attrs="viewBox=\"1 1 6 8\" width=\"6\" height=\"8\"",
  )
  for flip_y in [false, true] {
    let svg = @importers.import_svg_text(src, align=Some((Min, Min)), flip_y~)
    let b = svg.at(0).bounding_box()
    assert_true(near2((b.min.x, b.min.y), (0, 0)))
    let svg = @importers.import_svg_text(src, align=Some((Max, Max)), flip_y~)
    let b = svg.at(0).bounding_box()
    assert_true(near2((b.max.x, b.max.y), (0, 0)))
  }
}

///|
/// The SVG of a wire written by ExportSVG.
fn exported_wire_svg(name : String, closing_line : Bool) -> String raise {
  let l1 = @build123d.Bezier([
    (0.0, 0.0),
    (0.25, -0.1),
    (0.5, -0.15),
    (1.0, 0.0),
  ])
  let l2 = @build123d.Line((1.0, 0.0), (1.0, 1.0))
  let l3 = @build123d.RadiusArc((1.0, 1.0), (0.0, 1.0), 2.0)
  let edges = [l1.as_edge(), l2.as_edge(), l3.as_edge()]
  if closing_line {
    edges.push(@build123d.Line((0.0, 1.0), (0.0, 0.0)).as_edge())
  } else {
    // build123d's test ends with EllipticalStartArc(l3 @ 1, (-1, 0), 0.5, 1,
    // 180, start_angle=0); this port has the centre form of that arc
    edges.push(
      @build123d.EllipticalCenterArc(
        (-0.5, 1.0),
        0.5,
        1.0,
        start_angle=0,
        arc_size=180,
      ).as_edge(),
    )
  }
  let wire = @topology.Wire::new(edges)
  let svg = @exporters.ExportSVG::new()
  svg.add_shape(wire, layer="")
  let file = tmp(name)
  svg.write(file)
  file
}

///|
test "import_svg_as_buildline_code" {
  // build123d writes test.svg; `test` is a MoonBit keyword
  let file = exported_wire_svg("test_obj.svg", false)
  let (code, name) = @importers.import_svg_as_buildline_code(file)
  assert_eq(name, "test_obj")
  let lines = code.split("\n").map(l => l.to_owned()).to_array()
  assert_eq(lines[0], "let test_obj = @build123d.BuildLine(l => {")
  assert_eq(lines[lines.length() - 1], "})")
  let count = fn(prefix : String) {
    lines
    .filter(l => l.has_prefix("  l.add(@build123d." + prefix + "("))
    .length()
  }
  assert_eq(count("Bezier"), 1)
  assert_eq(count("Line"), 1)
  assert_eq(count("RadiusArc"), 1) // a circle
  assert_eq(count("EllipticalCenterArc"), 1) // an ellipse
}

///|
test "import_svg_as_buildline_code: invalid name" {
  let file = exported_wire_svg("test!.svg", true)
  let (_, name) = @importers.import_svg_as_buildline_code(file)
  assert_eq(name, "builder")
  for bad in ["test.svg", "Upper.svg", "1st.svg"] {
    let (_, name) = @importers.import_svg_as_buildline_code(
      exported_wire_svg(bad, true),
    )
    assert_eq(name, "builder")
  }
}

///|
test "import_svg_as_buildline_code: circular arc sweep" {
  // SVG's large-arc and sweep flags select one of four circular arcs
  let pi = @math.PI
  let radius_component = 10.0 / 2.0.sqrt()
  for
    case in [
      (0, 0, 10.0 - radius_component),
      (0, 1, radius_component),
      (1, 0, -radius_component),
      (1, 1, 10.0 + radius_component),
    ] {
    let (large, sweep, middle) = case
    let file = tmp("arc.svg")
    @topology.write_file(
      file,
      @utf8.encode(
        svg_doc("<path d=\"M 10 0 A 10 10 0 \{large} \{sweep} 0 10\"/>"),
      ),
    )
    let (code, name) = @importers.import_svg_as_buildline_code(file)
    assert_eq(name, "arc")
    let radius = if large == sweep { "10.0" } else { "-10.0" }
    let short = large == 0
    assert_eq(
      code,
      "let arc = @build123d.BuildLine(l => {\n" +
      "  l.add(@build123d.RadiusArc((10.0, 0.0), (0.0, 10.0), \{radius}, short_sagitta=\{short}))\n" +
      "})",
    )
    // what that code builds
    let arc = @build123d.BuildLine(l => {
      l.add(
        @build123d.RadiusArc(
          (10.0, 0.0),
          (0.0, 10.0),
          if large == sweep {
            10.0
          } else {
            -10.0
          },
          short_sagitta=short,
        ),
      )
    })
    let edges = arc.edges()
    assert_eq(edges.length(), 1)
    let e = edges.at(0)
    assert_true(near(e.length(), (1.0 + 2.0 * large.to_double()) * 5.0 * pi))
    assert_true((e.position_at(0.5) - v(middle, middle, 0)).length() < 1.0e-7)
  }
}

///|
test "import_svg_as_buildline_code: lines, Béziers, ellipses and shapes" {
  let file = tmp("shapes.svg")
  @topology.write_file(
    file,
    @utf8.encode(
      svg_doc(
        "<g transform=\"scale(3)\"><path d=\"M0,0 l1,1 Q 2,0 3,1 T 5,1 C 6,0 7,0 8,1 S 9,2 10,1 H 0 Z\"/></g>" +
        "<path d=\"M 0 0 A 2 1 30 0 1 3 1\"/>" +
        "<polygon points=\"0,0 1,0 1,1\"/><line x1=\"0\" y1=\"0\" x2=\"1e-7\" y2=\"2\"/>" +
        "<circle cx=\"1\" cy=\"1\" r=\"0.5\"/><rect x=\"1\" y=\"2\" width=\"3\" height=\"4\"/>",
      ),
    ),
  )
  let (code, name) = @importers.import_svg_as_buildline_code(file, precision=4)
  assert_eq(name, "shapes")
  inspect(
    code,
    content=(
      #|let shapes = @build123d.BuildLine(l => {
      #|  l.add(@build123d.Line((0.0, 0.0), (1.0, 1.0)))
      #|  l.add(@build123d.Bezier([(1.0, 1.0), (2.0, 0.0), (3.0, 1.0)]))
      #|  l.add(@build123d.Bezier([(3.0, 1.0), (4.0, 2.0), (5.0, 1.0)]))
      #|  l.add(@build123d.Bezier([(5.0, 1.0), (6.0, 0.0), (7.0, 0.0), (8.0, 1.0)]))
      #|  l.add(@build123d.Bezier([(8.0, 1.0), (9.0, 2.0), (9.0, 2.0), (10.0, 1.0)]))
      #|  l.add(@build123d.Line((10.0, 1.0), (0.0, 1.0)))
      #|  l.add(@build123d.Line((0.0, 1.0), (0.0, 0.0)))
      #|  l.add(@build123d.EllipticalCenterArc((1.606, 1.146), 2.0, 1.0, start_angle=-169.1, arc_size=113.6, rotation=30.0))
      #|  l.add(@build123d.Line((0.0, 0.0), (1.0, 0.0)))
      #|  l.add(@build123d.Line((1.0, 0.0), (1.0, 1.0)))
      #|  l.add(@build123d.Line((1.0, 1.0), (0.0, 0.0)))
      #|  l.add(@build123d.Line((0.0, 0.0), (1.0e-7, 2.0)))
      #|  l.add(@build123d.RadiusArc((0.5, 1.0), (1.5, 1.0), -0.5, short_sagitta=false))
      #|  l.add(@build123d.RadiusArc((1.5, 1.0), (0.5, 1.0), -0.5, short_sagitta=false))
      #|  l.add(@build123d.Line((1.0, 2.0), (4.0, 2.0)))
      #|  l.add(@build123d.Line((4.0, 2.0), (4.0, 6.0)))
      #|  l.add(@build123d.Line((4.0, 6.0), (1.0, 6.0)))
      #|  l.add(@build123d.Line((1.0, 6.0), (1.0, 2.0)))
      #|})
    ),
  )
  // bad path data raises
  @topology.write_file(file, @utf8.encode(svg_doc("<path d=\"M 0,1,2\"/>")))
  assert_true(
    failure(() => @importers.import_svg_as_buildline_code(file)).has_prefix(
      "could not make svg path from: 'M 0,1,2'",
    ),
  )
}

// --- ocpsvg: paths -----------------------------------------------------------

///|
test "svg paths: arc flags" {
  let c = @math.PI * 45.0 * 45.0
  let s = 45.0 * 2.0 * (45.0 * 2.0)
  for
    case in [
      ("M  80  80 A 45 45, 0, 0, 0, 125 125 L 125  80 Z", 1.0 / 4.0 * c),
      (
        "M 230  80 A 45 45, 0, 1, 0, 275 125 L 275  80 Z",
        3.0 / 4.0 * c + 1.0 / 4.0 * s,
      ),
      ("M  80 230 A 45 45, 0, 0, 1, 125 275 L 125 230 Z", 1.0 / 4.0 * (s - c)),
      ("M 230 230 A 45 45, 0, 1, 1, 275 275 L 275 230 Z", 3.0 / 4.0 * c),
    ] {
    let (d, area) = case
    let res = svg_path(d)
    assert_eq(res.length(), 1)
    assert_true(res.at(0) is Face(_))
    assert_true(near(res.at(0).area(), area, tol=area * 1.0e-6))
  }
}

///|
test "svg paths: regressions" {
  // closing a path of arcs used to make segments below tolerance
  let w = wires_of(
    svg_path(
      "M 33.5373470102,42.5176389595 A 4.09636,4.09636 0.0 0,1 29.4409888981,46.6139970715 " +
      "A 4.09636,4.09636 0.0 0,1 25.3446307861,42.5176389595 " +
      "A 4.09636,4.09636 0.0 0,1 29.4409888981,38.4212808475 " +
      "A 4.09636,4.09636 0.0 0,1 33.5373470102,42.5176389595 Z",
      fill="none",
    ),
  )
  assert_eq(w.length(), 1)
  assert_true(w[0].is_valid())
  assert_true(w[0].is_closed())
  // a face with 3 holes when the wires are re-oriented correctly
  let faces = faces_of(
    svg_path(
      "M 62.86,35.92 C 78.51,36.69 76.47,63.17 59.62,59.32 42.78,55.47 47.20,35.16 62.86,35.92 Z " +
      "m -3.99,12.40 c -6.56,-15.20 -10.92,10.45 0.01,0.04 M 67.41,55 c -1.93,-16.98 -16.51,6.21 0,0 z " +
      "m 0.35,-8.49 c 1.41,-17.03 -17.77,3.09 0.03,0.05",
    ),
  )
  assert_eq(faces.length(), 1)
  assert_true(faces[0].is_valid())
  assert_eq(faces[0].inner_wires().length(), 3)
  // accumulated error of relative commands: no tiny closing line
  let w = wires_of(
    svg_path(
      "M 104.11876,56.934021 C 63.736597,56.737648 25.41552,85.182615 13.677255,126.80417 " +
      "c -16.0876352,57.04356 23.474457,116.30107 80.550639,120.65207 " +
      "5.762765,0.4393 20.717906,0.12691 23.944796,-0.50023 " +
      "29.53134,-5.73943 50.78323,-20.45287 66.04713,-45.72692 " +
      "4.31274,-7.14105 7.72319,-15.32478 10.39678,-24.94783 " +
      "13.17482,-47.42016 -14.87779,-98.88564 -62.53934,-114.734601 " +
      "-3.61363,-1.201644 -4.26535,-1.369129 -10.59728,-2.729549 " +
      "-5.78154,-1.242168 -11.59234,-1.855036 -17.36122,-1.883089 z",
      fill="none",
    ),
  )
  assert_eq(w.length(), 1)
  assert_true(w[0].is_valid())
  assert_eq(w[0].edges().length(), 8)
  // small discontinuities between arcs and lines still make one wire
  let w = wires_of(
    svg_path(
      "M 10 315 L 110 215A 30 50 0 0 1 162.55 162.45L 172.55 152.45A 30 50 -45 0 1 215.1 109.9L 315 10",
      fill="none",
    ),
  )
  assert_eq(w.length(), 1)
  // svgpathtools' very short closing line is left out
  let d = "m 7.87394425193,0.171449092582 c -0.0222250120015,0 " +
    "-0.0412750222885,-0.00793700428598 -0.057150030861,-0.0238120128585 c " +
    "-0.0158750085725,-0.0158747085723 -0.023813012859,-0.0354540191452 " +
    "-0.023813012859,-0.0587380317185 c 0,-0.0232840125734 " +
    "0.0079400042876,-0.0423340228604 0.023813012859,-0.057150030861 c " +
    "0.0158750085725,-0.0158746785723 0.0349250188595,-0.0238120128585 " +
    "0.057150030861,-0.0238120128585 c 0.0222250120015,0 " +
    "0.0412750222885,0.00793733428616 0.057150030861,0.0238120128585 c " +
    "0.0158750085725,0.014816678001 0.023813012859,0.033866688288 " +
    "0.023813012859,0.057150030861 c 0,0.023283342573 " +
    "-0.0079400042876,0.0428626931458 -0.023813012859,0.0587380317185 c " +
    "-0.0158750085725,0.0158753085727 -0.0349250188595,0.0238127128589 " +
    "-0.057150030861,0.0238120128585 z"
  for wire in wires_of(svg_path(d, fill="none")) {
    for e in wire.edges() {
      assert_true(e.geom_type() != @enums.GeomType::Line)
    }
  }
}

///|
test "svg paths: empty segments and paths" {
  for d in ["M 10 5 L 15 5 L 15 5 L 15 10", "M 0,0 L 1,1 Q 1,1 1,1 L 2,3"] {
    let res = svg_path(d, fill="none")
    assert_eq(res.length(), 1)
    assert_true(res.at(0) is Wire(_))
  }
  assert_eq(svg_path("").length(), 0)
  assert_eq(svg_path("", fill="none").length(), 0)
  assert_eq(svg_path("M 0,0").length(), 0)
}

///|
test "svg paths: faces, wires and edges" {
  for
    case in [
      ("M 0,0 v 1 h 1 z", 1),
      ("M 0,0 v 1 h 1", 1),
      ("M 10 80 Q 95 10 180 80", 1),
      ("M 10 80 C 40 10, 65 10, 95 80 S 150 150, 60 80", 1),
    ] {
    let (d, count) = case
    let faces = faces_of(svg_path(d))
    assert_eq(faces.length(), count)
    for f in faces {
      assert_true(f.is_valid())
    }
  }
  for
    case in [
      ("M 0,0 v 1 h 1", 1, 2),
      ("M 0,0 v 1 M 1,0 v 2", 2, 1 + 1),
      ("M 0,0 v 1 h 1 z M 2,0 v 1 h 1", 2, 3 + 2),
    ] {
    let (d, wire_count, edge_count) = case
    let wires = wires_of(svg_path(d, fill="none"))
    assert_eq(wires.length(), wire_count)
    let mut edges = 0
    for w in wires {
      assert_true(w.is_valid())
      edges += w.edges().length()
    }
    assert_eq(edges, edge_count)
  }
}

///|
test "svg paths: face orientation" {
  for
    d in [
      "M 0,0 v +10 h +10 v -10 z", "M 0,0 v -10 h +10 v +10 z", "M 0,0 v +10 h +10 v -10 z  M 2,2 v +6 h +6 v -6 z",
      "M 0,0 v -10 h +10 v +10 z  M 2,2 v +6 h +6 v -6 z", "M 0,0 v +10 h +10 v -10 z  M 2,2 v -6 h +6 v +6 z",
      "M 0,0 v -10 h +10 v +10 z  M 2,2 v -6 h +6 v +6 z",
    ] {
    for flip_y in [false, true] {
      let res = @importers.import_svg_text(
        svg_doc("<path d=\"\{d}\"/>"),
        flip_y~,
      )
      for f in faces_of(res) {
        assert_true(f.normal_at().z > 0.0)
      }
    }
  }
}

///|
test "svg paths: nesting" {
  for count in 3..<10 {
    let n = count / 2
    let expected = Array::make(n, 1)
    if count % 2 == 1 {
      expected.insert(0, 0)
    }
    let d = []
    for s in 1..<=count {
      let s = s.to_double()
      d.push("M\{-s},\{-s} H\{s} V\{s} H\{-s} Z")
    }
    let res = svg_path(d.join(" "))
    assert_eq(hole_counts(res), expected)
    for f in faces_of(res) {
      assert_true(f.is_valid())
    }
  }
  let res = svg_path(
    "M 1,4 L 16,4 L 16,13 L 1,13 L 1,4 Z" +
    "M 2,5 L 15,5 L 15,12 L 2,12 L 2,5 Z" +
    "M 11,8 L 14,8 L 14,11 L 11,11 L 11,8 Z" +
    "M 11,6 L 14,6 L 14,7 L 11,7 L 11,6 Z" +
    "M 3,6 L 10,6 L 10,11 L 3,11 L 3,6 Z" +
    "M 7,8 L 9,8 L 9,10 L 7,10 L 7,8 Z" +
    "M 4,7 L 6,7 L 6,10 L 4,10 L 4,7 Z",
  )
  assert_eq(hole_counts(res), [0, 0, 1, 2])
}

// --- ocpsvg: documents -------------------------------------------------------

///|
test "svg documents: shapes and file" {
  let src = svg_doc(
    "<rect width=\"300\" height=\"100\" fill=\"none\"/>" +
    "<ellipse cx=\"200\" cy=\"80\" rx=\"100\" ry=\"50\" fill=\"red\"/>" +
    "<circle cx=\"50\" cy=\"100\" r=\"64\" fill=\"red\"/>",
  )
  let res = @importers.import_svg_text(src)
  assert_eq(res.length(), 3)
  for s in res {
    assert_true(s.is_valid())
  }
  assert_true(near(res.at(1).area(), @math.PI * 100.0 * 50.0, tol=1.0e-6))
  assert_true(near(res.at(2).area(), @math.PI * 64.0 * 64.0, tol=1.0e-6))
  let file = tmp("doc.svg")
  @topology.write_file(
    file,
    @utf8.encode(
      "<?xml version=\"1.0\"?>\n<!-- a comment -->\n<!DOCTYPE svg [<!ENTITY x \"y\">]>\n" +
      svg_doc("<path d = \"M 1,4 L 16,4 L 16,13 L 1,13 L 1,4 Z\"/>"),
    ),
  )
  assert_eq(@importers.import_svg(file).length(), 1)
}

///|
test "svg documents: orientation and origin" {
  for flip_y in [false, true] {
    let res = @importers.import_svg_text(
      svg_doc("<rect width=\"200\" height=\"100\"/>"),
      flip_y~,
    )
    assert_eq(res.length(), 1)
    match res.at(0) {
      Face(f) => {
        let n = f.normal_at()
        assert_true(near(n.z, 1.0))
      }
      _ => fail("not a face")
    }
  }
  for
    case in [
      (false, "width=\"200\" height=\"200\" viewBox=\"-50 -25 200 200\"", 10.0),
      (true, "width=\"200\" height=\"200\" viewBox=\"-50 -25 200 200\"", -10.0),
      (false, "width=\"200\" height=\"200\"", 10.0),
      (true, "width=\"200\" height=\"200\"", -10.0),
      (false, "viewBox=\"-50 -25 200 200\"", 10.0),
      (true, "viewBox=\"-50 -25 200 200\"", -10.0),
      (false, "height=\"200\" viewBox=\"-50 -25 200 200\"", 10.0),
      (true, "width=\"200\" viewBox=\"-50 -25 200 200\"", -10.0),
    ] {
    let (flip_y, attrs, y) = case
    let res = @importers.import_svg_text(
      svg_doc(
        "<circle r=\"2\" cx=\"0\" cy=\"0\" fill=\"white\"/>" +
        "<circle r=\"6\" cx=\"10\" cy=\"0\" fill=\"red\"/>" +
        "<circle r=\"3\" cx=\"0\" cy=\"10\" fill=\"blue\"/>",
        attrs~,
      ),
      flip_y~,
      align=None,
    )
    assert_eq(res.length(), 3)
    assert_true(near2(center2(res.at(0)), (0, 0)))
    assert_true(near2(center2(res.at(1)), (10, 0)))
    assert_true(near2(center2(res.at(2)), (0, y)))
  }
}

///|
test "svg documents: transforms" {
  for flip_y in [false, true] {
    let res = @importers.import_svg_text(
      svg_doc(
        "<rect width=\"30\" height=\"20\" x=\"5\" y =\"15\"/>" +
        "<rect width=\"30\" height=\"20\" transform=\"translate(5 15)\"/>" +
        "<g transform=\"translate(5 15)\"><rect width=\"30\" height=\"20\"/></g>" +
        // nested groups and a rotation about a point
        "<g transform=\"translate(10)\"><g transform=\"rotate(90 10 20)\">" +
        "<rect x=\"5\" y=\"5\" width=\"20\" height=\"30\"/></g></g>",
      ),
      flip_y~,
      align=None,
    )
    assert_eq(res.length(), 4)
    let b0 = res.at(0).bounding_box()
    for i in 1..<4 {
      let b = res.at(i).bounding_box()
      assert_true(near2((b.min.x, b.min.y), (b0.min.x, b0.min.y), tol=1.0e-6))
      assert_true(near2((b.max.x, b.max.y), (b0.max.x, b0.max.y), tol=1.0e-6))
    }
    assert_true(
      near2((b0.min.x, b0.max.x), (5, 35)) &&
      near2((b0.min.y, b0.max.y), if flip_y { (-35, -15) } else { (15, 35) }),
    )
  }
}

///|
test "svg documents: visibility" {
  let src = svg_doc(
    "<g visibility=\"hidden\"><rect width=\"300\" height=\"100\"/></g>" +
    "<rect width=\"300\" height=\"100\" display=\"none\"/>" +
    "<g style=\"display:none\"><rect width=\"3\" height=\"1\"/></g>",
  )
  assert_eq(@importers.import_svg_text(src).length(), 0)
  let res = @importers.import_svg_text(src, ignore_visibility=true)
  assert_eq(res.length(), 3)
  for s in res {
    assert_true(s.is_valid())
  }
  // a visible element in a hidden group
  let res = @importers.import_svg_text(
    svg_doc(
      "<g visibility=\"hidden\"><rect width=\"3\" height=\"1\" visibility=\"visible\"/></g>",
    ),
  )
  assert_eq(res.length(), 1)
}

///|
test "svg documents: dimensions" {
  for flip_y in [false, true] {
    let res = @importers.import_svg_text(
      svg_doc(
        "<rect width=\"200\" height=\"100\"/>",
        attrs="width=\"20cm\" height=\"10cm\" viewBox=\"-100 -100 800 400\"",
      ),
      flip_y~,
    )
    assert_eq(res.length(), 1)
    let size = res.at(0).bounding_box().size
    // svgelements' 1 cm = 25.4 * 0.393701 units
    assert_true(near(size.x, 50.0, tol=1.0e-4))
    assert_true(near(size.y, 25.0, tol=1.0e-4))
  }
}

///|
test "svg documents: use, style sheets and inherited labels" {
  let src =
    #|<svg id="svg1" viewBox="-10 -10 35 30" xmlns='http://www.w3.org/2000/svg'
    #|     xmlns:xlink="http://www.w3.org/1999/xlink">
    #|<defs>
    #|<style>/* comment */ .thin { fill: none; stroke: #00ff00 } #c2, rect { fill: blue }</style>
    #|<circle id="circle" cx="0" cy="0" r="5" style="opacity:1" />
    #|<g id="two-circles">
    #|    <use href="#circle" id="blue_fill" transform="translate(-6 0)" fill="blue"/>
    #|    <use xlink:href="#circle" id="red_fill" transform="translate(+6 0)" fill="red"/>
    #|</g>
    #|</defs>
    #|<g id="main">
    #|<use href="#two-circles" id="white_stroke" transform="translate(5,0)" stroke="white"/>
    #|<use href="#two-circles" id="black_stroke" x="11" y="10" stroke="black"/>
    #|</g>
    #|<circle class="thin" cx="1" cy="1" r="1"/>
    #|<circle id="c2" cx="1" cy="1" r="1"/>
    #|<rect width="1" height="1" fill="red"/>
    #|</svg>
  let res = @importers.import_svg_text(src, flip_y=false, align=None)
  assert_eq(res.length(), 7)
  assert_eq(res.to_array().map(s => s.label()), [
    "circle", "circle", "circle", "circle", "", "c2", "",
  ])
  let centers = []
  for i in 0..<4 {
    centers.push(center2(res.at(i)))
  }
  assert_true(near2(centers[0], (-1, 0)))
  assert_true(near2(centers[1], (11, 0)))
  assert_true(near2(centers[2], (5, 10)))
  assert_true(near2(centers[3], (17, 10)))
  // fills: blue and red from the <use>s
  assert_eq(
    res.at(0).color().map(c => c.repr()),
    Some(@geometry.Color::new(0, 0, 1).repr()),
  )
  assert_eq(
    res.at(1).color().map(c => c.repr()),
    Some(@geometry.Color::new(1, 0, 0).repr()),
  )
  // .thin: a green wire; #c2 and rect (sheet below the attribute): blue faces
  assert_true(res.at(4) is Wire(_))
  assert_eq(
    res.at(4).color().map(c => c.repr()),
    Some(@geometry.Color::new(0, 1, 0).repr()),
  )
  assert_eq(
    res.at(5).color().map(c => c.repr()),
    Some(@geometry.Color::new(0, 0, 1).repr()),
  )
  assert_eq(
    res.at(6).color().map(c => c.repr()),
    Some(@geometry.Color::new(0, 0, 1).repr()),
  )
  // svgelements passes attributes other than id and class on to children
  let res = @importers.import_svg_text(
    "<svg xmlns=\"http://www.w3.org/2000/svg\" xmlns:inkscape=\"http://www.inkscape.org/namespaces/inkscape\">" +
    "<g inkscape:label=\"Layer\" id=\"g\"><rect width=\"1\" height=\"1\"/></g></svg>",
    label_by="inkscape:label",
  )
  assert_eq(res.at(0).label(), "Layer")
}

///|
test "svg documents: filled but not a face" {
  let res = @importers.import_svg_text(
    svg_doc(
      "<path d=\"M 24.281485,56.183336 H 177.76774\" style=\"fill:#800000;stroke-width:0.264583\"/>",
    ),
  )
  assert_eq(res.length(), 1)
  assert_true(res.at(0) is Wire(_))
  let res = @importers.import_svg_text(
    svg_doc("<path d=\"M 1,2 H 3\" style=\"fill:red;stroke:blue\"/>"),
  )
  assert_eq(res.length(), 1)
  assert_true(res.at(0) is Wire(_))
  assert_eq(
    res.at(0).color().map(c => c.repr()),
    Some(@geometry.Color::new(0, 0, 1).repr()),
  )
  for d in ["M 0,0 L 10,0 M 0,10 L 10,10", "M 0,0 L 10,0 M 20,0 L 30,10"] {
    let res = @importers.import_svg_text(
      svg_doc("<path d=\"\{d}\" style=\"fill:#800000;stroke-width:0.264583\"/>"),
    )
    assert_eq(res.length(), 2)
    assert_true(res.at(0) is Wire(_) && res.at(1) is Wire(_))
  }
}

///|
test "svg documents: circles and ellipses" {
  for
    case in [
      (
        "circle r=\"40\" cx=\"10\" cy=\"5\" transform=\"translate(10 0)\"",
        @enums.GeomType::Circle,
        (20.0, 5.0),
      ),
      (
        "circle r=\"40\" transform=\"translate(10 0) scale(2 1)\"",
        Ellipse,
        (10.0, 0.0),
      ),
      (
        "ellipse rx=\"40\" ry=\"80\" transform=\"scale(1 .5)\"",
        Circle,
        (0.0, 0.0),
      ),
      (
        "circle r=\"40\" transform=\"rotate(90) translate(10 0)\"",
        Circle,
        (0.0, 10.0),
      ),
    ] {
    let (element, geom_type, center) = case
    let res = @importers.import_svg_text(
      svg_doc("<\{element} stroke=\"red\" fill=\"none\"/>"),
      flip_y=false,
      align=None,
    )
    assert_eq(res.length(), 1)
    assert_true(res.at(0) is Wire(_))
    let edges = res.at(0).edges()
    assert_eq(edges.length(), 1)
    assert_true(edges.at(0).geom_type() == geom_type)
    assert_true(near2(center2(res.at(0)), center))
  }
  // a skewed circle is the ellipse an equivalent arc path describes
  let res = @importers.import_svg_text(
    svg_doc(
      "<circle r=\"40\" cx=\"1\" cy=\"5\" transform=\"skewX(25)\" fill=\"none\"/>" +
      "<path d=\"M -15.320313,-35 A 50.39898,31.746674 38.437866 0 0 -36.667969,5 " +
      "50.39898,31.746674 38.437866 0 0 21.984375,45 50.39898,31.746674 " +
      "38.437866 0 0 43.332031,5 50.39898,31.746674 38.437866 0 0 -15.320313,-35 Z\" fill=\"none\"/>",
    ),
    flip_y=false,
    align=None,
  )
  assert_eq(res.length(), 2)
  let b0 = res.at(0).bounding_box()
  let b1 = res.at(1).bounding_box()
  assert_true(near2((b0.min.x, b0.min.y), (b1.min.x, b1.min.y), tol=1.0e-3))
  assert_true(near2((b0.max.x, b0.max.y), (b1.max.x, b1.max.y), tol=1.0e-3))
}

///|
test "svg documents: rounded rectangles" {
  let rects = [
    (20.0, 10.0, 2.0, 2.0),
    (20.0, 10.0, 8.0, 2.0),
    (20.0, 10.0, 3.0, 4.0),
    (20.0, 10.0, 10.0, 4.0),
    (20.0, 10.0, 12.0, 4.0),
    (20.0, 10.0, 3.0, 5.0),
    (20.0, 10.0, 3.0, 6.0),
  ]
  let angles = [10.0, -17.0, 32.0, -45.0, 90.0]
  let cases = rects.map(r => (r, 0.0))
  for i, r in rects {
    cases.push((r, angles[i % 5]))
  }
  for case in cases {
    let ((w, h, rx, ry), angle) = case
    let res = @importers.import_svg_text(
      svg_doc(
        "<rect width=\"\{w}\" height=\"\{h}\" rx=\"\{rx}\" ry=\"\{ry}\" transform=\"rotate(\{angle})\"/>",
      ),
    )
    assert_eq(res.length(), 1)
    assert_true(res.at(0) is Face(_))
    let rx = if rx < w / 2.0 { rx } else { w / 2.0 }
    let ry = if ry < h / 2.0 { ry } else { h / 2.0 }
    let area = w * h - (2.0 * rx * 2.0 * ry - @math.PI * rx * ry)
    assert_true(near(res.at(0).area(), area, tol=1.0e-6))
  }
}

///|
test "svg documents: polylines, polygons, lines, units and colours" {
  let res = @importers.import_svg_text(
    svg_doc(
      "<polyline points=\"0,0 10,0 10,10\" fill=\"none\" stroke=\"rgb(255, 0, 0)\"/>" +
      "<polygon points=\"0 0 10 0 10 10\" fill=\"#f008\"/>" +
      "<line x1=\"0\" y1=\"0\" x2=\"1in\" y2=\"0\" stroke=\"green\" fill-opacity=\"0.5\"/>" +
      "<rect width=\"10mm\" height=\"1cm\" fill=\"rgb(0%, 100%, 0%)\" fill-opacity=\"0.5\"/>" +
      "<rect width=\"10\" height=\"10\" fill=\"currentColor\" color=\"lime\"/>",
    ),
    flip_y=false,
    align=None,
  )
  assert_eq(res.length(), 5)
  assert_true(res.at(0) is Wire(_))
  assert_eq(res.at(0).edges().length(), 2)
  assert_eq(
    res.at(0).color().map(c => c.repr()),
    Some(@geometry.Color::new(1, 0, 0).repr()),
  )
  assert_true(res.at(1) is Face(_))
  assert_true(near(res.at(1).area(), 50.0))
  assert_eq(
    res.at(1).color().map(c => c.repr()),
    Some(@geometry.Color::new(1, 0, 0, alpha=136.0 / 255.0).repr()),
  )
  // a line is filled by default but makes no face
  assert_true(res.at(2) is Wire(_))
  assert_true(near(res.at(2).edges().at(0).length(), 25.4))
  assert_true(res.at(3) is Face(_))
  assert_true(near(res.at(3).area(), 100.0, tol=1.0e-3))
  assert_eq(
    res.at(3).color().map(c => c.repr()),
    Some(@geometry.Color::new(0, 1, 0, alpha=128.0 / 255.0).repr()),
  )
  assert_eq(
    res.at(4).color().map(c => c.repr()),
    Some(@geometry.Color::new(0, 1, 0).repr()),
  )
  // path commands, relative and absolute, with implicit repetitions
  let res = svg_path(
    "m0,0 10,0 0,10 -10,0z M20,0 h10 v10 H20 V0 Z",
    fill="none",
  )
  assert_eq(res.length(), 2)
  for s in res {
    assert_true(s.is_valid())
    assert_eq(s.edges().length(), 4)
  }
  assert_true(near(res.at(1).bounding_box().min.x, 20.0))
}
