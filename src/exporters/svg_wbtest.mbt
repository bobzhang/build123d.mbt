///|
test "ExportSVG: small arcs are skipped" {
  // test_svg_small_arc / test_svg_small_ellipse
  let svg = ExportSVG::new()
  let arc = @topology.Edge::make_circle(1.0e-7, start_angle=0, end_angle=90)
  let d = edge_data(arc, 0)
  assert_true(d.length < 1.0e-6)
  inspect(svg.conic_segments(d, false).length(), content="0")
  let ellipse = @topology.Edge::make_ellipse(2.0e-7, 1.0e-7)
  inspect(svg.conic_segments(edge_data(ellipse, 0), true).length(), content="0")
  // a regular arc is one Arc segment, a closed one two
  let arc = @topology.Edge::make_circle(1, start_angle=0, end_angle=270)
  inspect(
    path_d(svg.conic_segments(edge_data(arc, 0), false)),
    content="M 1.0,0.0 A 1.0,1.0 0.0 1,1 -0.0,-1.0",
  )
  inspect(
    path_d(svg.conic_segments(edge_data(arc, 0), true)),
    content="M -0.0,-1.0 A 1.0,1.0 0.0 1,0 1.0,0.0",
  )
}

///|
test "ExportSVG: B-spline segments" {
  let svg = ExportSVG::new()
  let spline = @topology.Edge::make_spline([
    @geometry.Vector::new(0, 0, 0),
    @geometry.Vector::new(5, 6, 0),
    @geometry.Vector::new(10, 1, 0),
  ])
  let segments = svg.bspline_segments(edge_data(spline, 0), false)
  assert_true(segments.length() >= 1)
  // reduced to degree 3 (or less) Béziers
  assert_true(
    segments.iter().all(s => s is (Cubic(_) | Quadratic(_) | Line(_))),
  )
  inspect(segments[0].start(), content="(0, 0)")
  inspect(segments[segments.length() - 1].end(), content="(10, 1)")
  let reversed = svg.bspline_segments(edge_data(spline, 0), true)
  inspect(reversed[0].start(), content="(10, 1)")
  // svgpathtools scales radii too small to join the ends
  match make_arc((0, 0), (1, 1), 0, false, true, (4, 0)) {
    Arc(_, _, rx, ry, _, _, _, _, _) => {
      assert_true((rx - 2.0).abs() < 1.0e-12)
      assert_true((ry - 2.0).abs() < 1.0e-12)
    }
    _ => fail("not an arc")
  }
  // ElementTree escapes attributes
  let e = XmlElement::new("g", [("id", "a<b & \"c\"")])
  let out = StringBuilder()
  e.write_to(out, 0)
  inspect(out.to_string(), content="<g id=\"a&lt;b &amp; &quot;c&quot;\" />")
}
