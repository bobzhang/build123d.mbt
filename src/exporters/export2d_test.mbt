// Ported from build123d tests/test_exporters.py (2D exporters) and the
// drawing_view tests of tests/test_direct_api/test_shape.py.

///|
/// ExportersTestCase.create_test_sketch: the outline of a line, a Bézier and
/// an arc, with a square and a round hole.
fn test_sketch() -> @topology.Face raise {
  let outer = @topology.Wire::new([
    @topology.Edge::make_line(v(0, 0, 0), v(16, 0, 0)),
    @topology.Edge::make_bezier([
      v(16, 0, 0),
      v(16, 8, 0),
      v(16, 8, 0),
      v(8, 8, 0),
    ]),
    @topology.Edge::make_three_point_arc(
      v(8, 8, 0),
      v(8 - 8 * 0.5.sqrt(), 8 * 0.5.sqrt(), 0),
      v(0, 0, 0),
    ),
  ])
  let square = @topology.Wire::make_polygon([
    v(7, 4, 0),
    v(5, 6, 0),
    v(3, 4, 0),
    v(5, 2, 0),
  ])
  let circle = @topology.Wire::make_circle(
    2,
    plane=@geometry.Plane::new(origin=v(11, 4, 0)),
  )
  @topology.Face::new(outer, inner_wires=[square, circle])
}

///|
fn red(alpha~ : Double = 1.0) -> @geometry.Color raise {
  @geometry.Color::from_name("red", alpha~)
}

///|
test "line types and patterns" {
  inspect(@exporters.LineType::Hidden, content="<LineType.HIDDEN>")
  inspect(@exporters.LineType::IsoDashDot.value(), content="ACAD_ISO10W100")
  let (desc, pattern) = @exporters.LineType::Hidden.definition()
  inspect(desc, content="Hidden __ __ __ __ __ __ __ __ __ __ __ __ __ __")
  inspect(pattern, content="[3.75, 2.5, -1.25]")
  inspect(@exporters.LineType::Continuous.definition().1, content="[0]")
  inspect(
    @exporters.ansi_pattern([0.5, -0.25, 0, -0.25]),
    content="[10, 5, -2.5, 0, -2.5]",
  )
  assert_true(near(@exporters.iso_pattern([12, -3])[0], 15.0 / 2.54))
  inspect(@exporters.ColorIndex::Blue.value(), content="5")
  inspect(@exporters.DotLength::QcadImperial.value(), content="0.2")
  assert_true(near(@exporters.unit_conversion_scale(MM, IN), 1.0 / 25.4))
  assert_true(near(@exporters.unit_conversion_scale(FT, CM), 30.48))
}

///|
test "ExportSVG: sketch" {
  let svg = @exporters.ExportSVG::new()
  svg.add_shape(test_sketch())
  let file = tmp("test-sketch.svg")
  svg.write(file)
  let text = text_of(file)
  assert_true(text.has_prefix("<?xml version='1.0' encoding='utf-8'?>\n<svg "))
  assert_true(
    text.contains(
      "<svg width=\"16.09mm\" height=\"8.09mm\" viewBox=\"-0.045 -8.045 16.09 8.09\" version=\"1.1\" xmlns=\"http://www.w3.org/2000/svg\">",
    ),
  )
  assert_true(
    text.contains(
      "\n  <g transform=\"scale(1,-1)\" stroke-linecap=\"round\">\n    <g fill=\"none\" stroke=\"rgb(0,0,0)\" stroke-width=\"0.09\">\n      <path d=\"M 0.0,0.0 L 16.0,0.0 C 16.0,8.0 16.0,8.0 8.0,8.0 A ",
    ),
  )
  // the outline, then the holes as sub-paths
  let elements = svg.layer_elements("")
  inspect(elements.length(), content="1")
  let d = elements[0].1[0].1
  inspect(count(d, "M "), content="3")
  // the closing arc: radius 8, 90 degrees, ending at the origin; the last
  // bit of its numbers varies by platform (89.99999999999999 on Linux)
  guard d.find(" 8.0,8.0 A ") is Some(at) &&
    d[at + 11:].split(" ").collect() is [rx_ry, rot, "0,1", "0.0,0.0", "M", ..] &&
    rx_ry.split(",").collect() is [rx, ry] else {
    fail("the outline's closing arc is missing from:\n\{d}")
  }
  for v in [(rx, 8.0), (ry, 8.0), (rot, 90.0)] {
    assert_true((@string.parse_double(v.0) - v.1).abs() < 1.0e-9)
  }
  assert_true(
    d.contains("A 2.0,2.0 0.0 0,0 9.0,4.0 A 2.0,2.0 0.0 0,0 13.0,4.0"),
  )
  assert_true(text.has_suffix("    </g>\n  </g>\n</svg>"))
  // reversed wires
  let svg = @exporters.ExportSVG::new()
  svg.add_shape(test_sketch(), reverse_wires=true)
  let d = svg.layer_elements("")[0].1[0].1
  assert_true(d.has_prefix("M 0.0,0.0 A "))
  assert_true(d.contains("8.0,8.0 C 16.0,8.0 16.0,8.0 16.0,0.0 L 0.0,0.0 M "))
}

///|
test "ExportSVG: primitives" {
  let svg = @exporters.ExportSVG::new(precision=3)
  svg.add_shapes([
    @topology.Edge::make_line(v(0, 0, 0), v(1, 2, 0)),
    @topology.Edge::make_circle(1.5),
    @topology.Wire::make_circle(2),
    @topology.Edge::make_circle(1, start_angle=0, end_angle=90),
    @topology.Edge::make_ellipse(2, 1),
  ])
  let e = svg.layer_elements("")
  inspect(
    e,
    content=(
      #|[(line, [(x1, 0.0), (y1, 0.0), (x2, 1.0), (y2, 2.0)]), (circle, [(cx, 0.0), (cy, 0.0), (r, 1.5)]), (circle, [(cx, 0.0), (cy, 0.0), (r, 2.0)]), (path, [(d, M 1.0,0.0 A 1.0,1.0 0.0 0,1 0.0,1.0)]), (path, [(d, M 2.0,0.0 A 2.0,1.0 0.0 0,1 -2.0,0.0 A 2.0,1.0 0.0 0,1 2.0,-0.0)])]
    ),
  )
}

///|
test "ExportSVG: colours" {
  // test_svg_color_like
  let svg = @exporters.ExportSVG::new(
    fill_color=Some(@geometry.Color::from_code(0xff0000, alpha=0x80)),
    line_color=Some(@geometry.Color::from_code(0x0000FF)),
  )
  let (fill, line) = svg.layer_colors("")
  inspect(fill.unwrap().to_array(), content="[1, 0, 0, 0.5019608]")
  inspect(line.unwrap().to_array(), content="[0, 0, 1, 1]")
  // test_svg_shape_colors
  let face = @topology.Face::make_rect(2, 2)
  face.set_color(Some(red(alpha=0.5)))
  let wire = @topology.Wire::make_circle(1)
  wire.set_color(Some(@geometry.Color::from_name("green")))
  let edge = @topology.Edge::make_line(v(0, 0, 0), v(1, 1, 0))
  edge.set_color(Some(@geometry.Color::from_name("blue")))
  let svg = @exporters.ExportSVG::new()
  svg.add_shapes([face, wire, edge])
  let e = svg.layer_elements("")
  let get = fn(i : Int32, name : String) -> String? {
    for a in e[i].1 {
      if a.0 == name {
        return Some(a.1)
      }
    }
    None
  }
  inspect(
    get(0, "fill"),
    content=(
      #|Some(rgb(255,0,0))
    ),
  )
  inspect(
    get(0, "fill-opacity"),
    content=(
      #|Some(0.5)
    ),
  )
  inspect(
    get(1, "stroke"),
    content=(
      #|Some(rgb(0,128,0))
    ),
  )
  inspect(
    get(2, "stroke"),
    content=(
      #|Some(rgb(0,0,255))
    ),
  )
  // test_svg_layer_colors_override_shape_colors
  let face = @topology.Face::make_rect(2, 2)
  face.set_color(Some(red()))
  let svg = @exporters.ExportSVG::new(
    fill_color=Some(@geometry.Color::from_name("yellow")),
    line_color=None,
  )
  svg.add_shapes([face, edge])
  let e = svg.layer_elements("")
  assert_false(e[0].1.iter().any(a => a.0 == "fill"))
  assert_false(e[1].1.iter().any(a => a.0 == "stroke"))
  let text = svg.to_svg()
  assert_true(
    text.contains(
      "<g fill=\"rgb(255,255,0)\" stroke=\"none\" stroke-width=\"0.09\">",
    ),
  )
  // test_color: alpha transparency of the layer
  let svg = @exporters.ExportSVG::new(
    line_weight=0.13,
    fill_color=Some(@geometry.Color::from_name("blue", alpha=0.5)),
    line_color=Some(@geometry.Color::new(0, 0, 0, alpha=0.8)),
  )
  svg.add_shape(test_sketch())
  assert_true(
    svg
    .to_svg()
    .contains(
      "<g fill=\"rgb(0,0,255)\" fill-opacity=\"0.5\" stroke=\"rgb(0,0,0)\" stroke-opacity=\"0.8\" stroke-width=\"0.13\">",
    ),
  )
}

///|
test "ExportSVG: layers, units and scale" {
  // test_cam_section_svg
  let sketch = test_sketch()
  let svg = @exporters.ExportSVG::new(unit=IN, scale=2, margin=1)
  let black = @geometry.Color::from_name("black")
  let white = @geometry.Color::from_name("white")
  svg.add_layer("exterior", line_color=Some(black), fill_color=Some(black))
  |> ignore
  svg.add_layer("interior", line_color=Some(black), fill_color=Some(white))
  |> ignore
  svg.add_shape(sketch.outer_wire(), layer="exterior")
  for w in sketch.inner_wires() {
    svg.add_shape(w, layer="interior")
  }
  let text = svg.to_svg()
  // margin 1 + stroke 0.09 / 2, halved by the scale
  assert_true(
    text.contains(
      "<svg width=\"34.09in\" height=\"18.09in\" viewBox=\"-0.5225 -8.5225 17.045 9.045\"",
    ),
  )
  assert_true(
    text.contains("stroke-width=\"0.0017716535433070866\" id=\"exterior\""),
  )
  inspect(svg.layer_elements("interior").length(), content="2")
  // the default layer has nothing and is left out
  inspect(count(text, "<g "), content="3")
}

///|
test "ExportSVG: drawing with hidden lines" {
  // test_drawing / drawing_combo_export
  let drawing = @exporters.Drawing::new(@topology.Solid::make_box(1, 1, 1))
  inspect(drawing.visible_lines.edges().length(), content="9")
  inspect(drawing.hidden_lines.edges().length(), content="3")
  let svg = @exporters.ExportSVG::new(line_weight=0.13)
  svg.add_layer("hidden", line_weight=0.09, line_type=Hidden) |> ignore
  svg.add_shape(drawing.visible_lines)
  svg.add_shape(drawing.hidden_lines, layer="hidden")
  let text = svg.to_svg()
  assert_true(
    text.contains(
      "<g fill=\"none\" stroke=\"rgb(0,0,0)\" stroke-width=\"0.09\" id=\"hidden\" stroke-dasharray=\"0.5715 0.28575\">",
    ),
  )
  inspect(count(text, "<line "), content="12")
  // a dotted line type: dots get the dot length
  let svg = @exporters.ExportSVG::new(line_type=DashDot)
  svg.add_shape(drawing.visible_lines)
  assert_true(
    svg
    .to_svg()
    .contains("stroke-dasharray=\"1.143 0.572643 0.002286 0.572643\""),
  )
  // the drawing without hidden lines
  let drawing = @exporters.Drawing::new(
    @topology.Solid::make_box(1, 1, 1),
    with_hidden=false,
    look_from=v(0, 0, 1),
    look_up=v(0, 1, 0),
  )
  inspect(drawing.visible_lines.edges().length(), content="4")
  assert_true(drawing.hidden_lines.is_empty())
}

///|
test "ExportSVG: validation" {
  inspect(
    failure(() => @exporters.ExportSVG::new(unit=M)),
    content="Invalid unit.  Supported units are mm, cm, in.",
  )
  let svg = @exporters.ExportSVG::new()
  inspect(failure(() => svg.add_layer("")), content="Duplicate layer name ''.")
  inspect(
    failure(() => svg.add_shape(@topology.Wire::make_circle(1), layer="missing")),
    content="Undefined layer: missing.",
  )
  inspect(failure(() => svg.to_svg()), content="No shapes to export.")
  inspect(
    failure(() => svg.add_shape(@topology.Compound::new([]))),
    content="There is nothing to export: the Compound is empty",
  )
  // test_non_planar_shape_warns
  let tilted = @topology.Face::make_rect(
    10,
    10,
    plane=@geometry.Plane::new(origin=v(0, 0, 5), z_dir=v(0, -0.5, 0.75.sqrt())),
  )
  svg.add_shape(tilted)
  inspect(
    svg.non_planar_point_count(),
    content=(
      #|8
    ),
  )
  let dxf = @exporters.ExportDXF::new()
  dxf.add_shape(tilted) |> ignore
  inspect(dxf.non_planar_point_count(), content="8")
}

///|
test "ExportDXF: sketch" {
  let dxf = @exporters.ExportDXF::new()
  dxf.add_shape(test_sketch()) |> ignore
  let file = tmp("test-sketch.dxf")
  dxf.write(file)
  let text = text_of(file)
  assert_true(
    text.has_prefix("  0\nSECTION\n  2\nHEADER\n  9\n$ACADVER\n  1\nAC1027\n"),
  )
  assert_true(
    text.contains("  9\n$INSUNITS\n 70\n4\n  9\n$MEASUREMENT\n 70\n1\n"),
  )
  assert_true(text.has_suffix("  0\nENDSEC\n  0\nEOF\n"))
  inspect(count(text, "  0\nLINE\n"), content="5")
  inspect(count(text, "  0\nARC\n"), content="1")
  inspect(count(text, "  0\nCIRCLE\n"), content="1")
  inspect(count(text, "  0\nSPLINE\n"), content="1")
  // the values of build123d's tests/dxf/test-sketch.dxf
  assert_true(
    text.contains(
      "100\nAcDbLine\n 10\n0.0\n 20\n0.0\n 30\n0.0\n 11\n16.0\n 21\n0.0\n 31\n0.0\n",
    ),
  )
  assert_true(
    text.contains(
      "100\nAcDbSpline\n 70\n0\n 71\n3\n 72\n8\n 73\n4\n 74\n0\n 40\n0.0\n 40\n0.0\n 40\n0.0\n 40\n0.0\n 40\n1.0\n 40\n1.0\n 40\n1.0\n 40\n1.0\n 10\n16.0\n 20\n0.0\n 30\n0.0\n 10\n16.0\n 20\n8.0\n 30\n0.0\n 10\n16.0\n 20\n8.0\n 30\n0.0\n 10\n8.0\n 20\n8.0\n 30\n0.0\n",
    ),
  )
  assert_true(
    text.contains("100\nAcDbCircle\n 10\n11.0\n 20\n4.0\n 30\n0.0\n 40\n2.0\n"),
  )
  // start and end angles 90 and 180 (to the last bit, which varies by platform)
  let key = "100\nAcDbArc\n 50\n"
  guard text.find(key) is Some(at) &&
    text[at + key.length():].split("\n").collect() is [start, " 51", end, ..] else {
    fail("no arc in the DXF")
  }
  assert_true((@string.parse_double(start) - 90.0).abs() < 1.0e-9)
  assert_true((@string.parse_double(end) - 180.0).abs() < 1.0e-9)
}

///|
test "ExportDXF: layers, line types and colours" {
  let dxf = @exporters.ExportDXF::new(line_weight=0.13, color=red())
  dxf.add_layer("hidden", line_weight=0.09, line_type=Hidden) |> ignore
  dxf.add_layer("blue", color=@geometry.Color::from_code(0x0000FF)) |> ignore
  // test_dxf_color_like / test_dxf_color_like_alpha
  inspect(dxf.layer_color("0"), content="(Some(16711680), None)")
  inspect(dxf.layer_color("blue"), content="(Some(255), None)")
  let alpha = @exporters.ExportDXF::new(
    color=@geometry.Color::from_code(0xff0000, alpha=0x80),
  )
  alpha.add_layer("green", color=@geometry.Color::new(0, 1, 0, alpha=0.25))
  |> ignore
  assert_true(near(alpha.layer_color("0").1.unwrap(), 1.0 - 128.0 / 255.0))
  assert_true(
    near(alpha.layer_color("green").1.unwrap(), 0.75, tol=1.0 / 255.0),
  )
  let drawing = @exporters.Drawing::new(@topology.Solid::make_box(1, 1, 1))
  dxf.add_shape(drawing.visible_lines) |> ignore
  dxf.add_shape(drawing.hidden_lines, layer="hidden") |> ignore
  let text = dxf.to_dxf()
  // the HIDDEN line type of build123d's tests/dxf/test-drawing.dxf
  assert_true(
    text.contains(
      "  2\nHIDDEN\n 70\n0\n  3\nHidden __ __ __ __ __ __ __ __ __ __ __ __ __ __\n 72\n65\n 73\n2\n 40\n9.525\n 49\n6.35\n 74\n0\n 49\n-3.175\n 74\n0\n",
    ),
  )
  assert_true(
    text.contains(
      "  2\n0\n 70\n0\n 62\n7\n420\n16711680\n  6\nContinuous\n370\n13\n",
    ),
  )
  assert_true(
    text.contains("  2\nhidden\n 70\n0\n 62\n7\n  6\nHIDDEN\n370\n9\n"),
  )
  inspect(count(text, "  8\nhidden\n"), content="3")
  inspect(count(text, "  0\nLINE\n"), content="12")
  // inches: line types are not scaled
  let dxf = @exporters.ExportDXF::new(unit=IN, line_type=Hidden)
  let text = dxf.to_dxf()
  assert_true(text.contains(" 40\n3.75\n 49\n2.5\n"))
  assert_true(
    text.contains("  9\n$INSUNITS\n 70\n1\n  9\n$MEASUREMENT\n 70\n0\n"),
  )
}

///|
test "ExportDXF: arcs, ellipses and splines" {
  let dxf = @exporters.ExportDXF::new()
  dxf.add_shapes([
    @topology.Edge::make_circle(2, start_angle=0, end_angle=90),
    @topology.Edge::make_circle(
      2,
      start_angle=0,
      end_angle=90,
      angular_direction=Clockwise,
    ),
    @topology.Edge::make_ellipse(2, 1),
    @topology.Edge::make_spline([v(0, 0, 0), v(5, 6, 0), v(10, 1, 0)]),
  ])
  |> ignore
  let text = dxf.to_dxf()
  assert_true(text.contains(" 40\n2.0\n100\nAcDbArc\n 50\n0.0\n 51\n90.0\n"))
  inspect(count(text, "  0\nARC\n"), content="2")
  assert_true(
    text.contains(
      "100\nAcDbEllipse\n 10\n0.0\n 20\n0.0\n 30\n0.0\n 11\n2.0\n 21\n0.0\n 31\n0.0\n210\n0.0\n220\n0.0\n230\n1.0\n 40\n0.5\n 41\n0.0\n 42\n6.283185307179586\n",
    ),
  )
  inspect(count(text, "  0\nSPLINE\n"), content="1")
  inspect(
    failure(() => @exporters.ExportDXF::new(unit=G)),
    content="unit `G` not supported.",
  )
  inspect(
    failure(() => dxf.add_layer("0")),
    content="Duplicate layer name '0'.",
  )
}

///|
test "drawing_view" {
  // test_view
  let box = @topology.Solid::make_box(10, 10, 10)
  let view = box.drawing_view(v(-20, 20, 20))
  inspect(view.visible.length(), content="9")
  inspect(view.hidden.length(), content="3")
  let cyl = @topology.Solid::make_cylinder(2, 10)
  let view = cyl.drawing_view(v(-20, 20, 20))
  inspect(view.visible.length(), content="4")
  inspect(view.hidden.length(), content="1")
  let sphere = @topology.Solid::make_sphere(5)
  let view = sphere.drawing_view(v(-20, 20, 20))
  inspect(view.visible.length(), content="1")
  inspect(view.hidden.length(), content="0")
  // test_project_to_viewport_is_deprecated: the same as drawing_view
  let old = box.project_to_viewport(v(-20, 20, 20), viewport_up=v(0, 0, 1))
  inspect(old.visible.length(), content="9")
  inspect(old.hidden.length(), content="3")
  let shell = box.shells()[0]
  inspect(shell.drawing_view(v(-20, 20, 20)).visible.length(), content="9")
  let edge = box.edges()[0]
  inspect(edge.drawing_view(v(-20, 20, 20)).visible.length(), content="1")
  let compound = @topology.Compound::new([box])
  inspect(
    compound.project_to_viewport(v(-20, 20, 20)).hidden.length(),
    content="3",
  )
}
