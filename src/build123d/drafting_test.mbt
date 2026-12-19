// Tests of drafting.mbt and objects_text.mbt, from build123d's
// tests/test_drafting.py and the Text tests of tests/test_build_sketch.py.
// The labels use the system's "Arial" (on macOS
// /System/Library/Fonts/Supplemental/Arial.ttf); the face counts hold for
// any font with one face per glyph.

///|
fn metric() -> @build123d.Drafting raise {
  @build123d.Drafting(
    font_size=3.0,
    font="Arial",
    font_style=Regular,
    head_type=Curved,
    arrow_length=3.0,
    line_width=0.25,
    unit=MM,
    number_display=Decimal,
    display_units=true,
    decimal_precision=2,
    fractional_precision=64,
    extension_gap=2.0,
  )
}

///|
fn p3(x : Double, y : Double, z : Double) -> @geometry.Vector {
  @geometry.Vector::new(x, y, z)
}

///|
fn line(a : (Double, Double), b : (Double, Double)) -> @topology.Edge raise {
  @topology.Edge::make_line(p3(a.0, a.1, 0), p3(b.0, b.1, 0))
}

///|
fn dimension_failure(f : () -> Unit raise) -> String {
  try {
    f()
    ""
  } catch {
    @geometry.ValueError(m) => m
    e => "\{e}"
  }
}

///|
/// build123d's create_test_sketch: a D shape, its outline and the inside
/// of a 0.5 wall.
fn create_test_sketch() -> (
  @build123d.Sketch,
  @build123d.Sketch,
  @build123d.Sketch,
) raise {
  let l1 = @build123d.Polyline([
    (10.0, 20.0),
    (-20.0, 20.0),
    (-20.0, -20.0),
    (10.0, -20.0),
  ])
  let arc = @build123d.RadiusArc(l1.position_at(0.0), l1.position_at(1.0), 25.0)
  let outside = @build123d.make_face(l1.edges().to_array() + [arc.as_edge()])
  let inside = @build123d.offset([outside], -0.5).sketch()
  (outside.sub(inside), outside, inside)
}

///|
test "Drafting: instantiation" {
  assert_eq(
    dimension_failure(() => ignore(@build123d.Drafting(fractional_precision=37))),
    "fractional_precision values must be a factor of 2 not 37",
  )
}

///|
test "Drafting: number_with_units" {
  let metric_drawing = @build123d.Drafting(decimal_precision=2)
  assert_eq(metric_drawing.number_with_units(3.141), "3.14mm")
  assert_eq(metric_drawing.number_with_units(3.149), "3.15mm")
  assert_eq(metric_drawing.number_with_units(0), "0.00mm")
  assert_eq(
    metric_drawing.number_with_units(3.14, tolerance=Symmetric(0.01)),
    "3.14 ±0.01mm",
  )
  assert_eq(
    metric_drawing.number_with_units(3.14, tolerance=Asymmetric(0.01, 0)),
    "3.14 +0.01 -0.00mm",
  )
  let whole_number_drawing = @build123d.Drafting(decimal_precision=-1)
  assert_eq(whole_number_drawing.number_with_units(314.1), "310mm")
  let inch = 25.4
  let imperial_drawing = @build123d.Drafting(unit=IN)
  assert_eq(imperial_drawing.number_with_units(5.0 / 8.0 * inch), "0.62\"")
  let fractional = @build123d.Drafting(
    unit=IN,
    number_display=Fraction,
    fractional_precision=64,
  )
  assert_eq(fractional.number_with_units(5.0 / 8.0 * inch), "5/8\"")
  assert_eq(fractional.number_with_units(@math.PI * inch), "3 9/64\"")
  let sixteenths = @build123d.Drafting(
    unit=IN,
    number_display=Fraction,
    fractional_precision=16,
  )
  assert_eq(sixteenths.number_with_units(@math.PI * inch), "3 1/8\"")
  // test_number_with_units_whole_fraction
  assert_eq(fractional.number_with_units(18.0 * inch), "18\"")
  assert_eq(fractional.number_with_units(17.999 * inch), "18\"")
  assert_eq(fractional.number_with_units(0.999 * inch), "1\"")
  assert_eq(fractional.number_with_units(0.001 * inch), "0\"")
  assert_eq(fractional.number_with_units(0), "0\"")
  assert_true(metric_drawing.is_metric())
  assert_false(fractional.is_metric())
}

///|
test "Drafting: label_to_str" {
  let metric_drawing = @build123d.Drafting(decimal_precision=0)
  let straight = line((0, 0), (100, 0))
  assert_eq(
    dimension_failure(() => {
      ignore(metric_drawing.label_to_str(None, straight, true, None))
    }),
    "label_angle requested but the path is not part of a circle",
  )
  let arc1 = @topology.Edge::make_circle(100, start_angle=0, end_angle=30)
  assert_eq(metric_drawing.label_to_str(None, arc1, true, None), "30°")
  assert_eq(metric_drawing.label_to_str(Some("X"), arc1, true, None), "X")
  assert_eq(metric_drawing.label_to_str(None, straight, false, None), "100mm")
}

///|
test "ArrowHead: types" {
  let arrow = @build123d.ArrowHead(10, head_type=Curved)
  assert_eq(arrow.edges().filter_by_geom_type(Circle).length(), 2)
  assert_true(close(arrow.bounding_box().size.x, 10, tol=1.0e-5))
  let arrow = @build123d.ArrowHead(10, head_type=Filleted)
  assert_eq(arrow.edges().filter_by_geom_type(Circle).length(), 5)
  assert_true(arrow.bounding_box().size.x < 10.0)
  let arrow = @build123d.ArrowHead(10, head_type=Straight)
  assert_eq(arrow.edges().filter_by_geom_type(Circle).length(), 0)
  assert_true(close(arrow.bounding_box().size.x, 10, tol=1.0e-5))
  // the tip is at the origin, pointing along +x; rotation turns it
  assert_true(close(arrow.bounding_box().max.x, 0))
  let turned = @build123d.ArrowHead(10, head_type=Straight, rotation=90)
  assert_true(close(turned.bounding_box().max.y, 0))
  assert_true(close(turned.bounding_box().size.y, 10))
}

///|
test "Arrow: head and shaft in one face" {
  let path = line((0, 0), (30, 0))
  let arrow = @build123d.Arrow(3, path, 0.25)
  assert_eq(arrow.faces().length(), 1)
  let bbox = arrow.bounding_box()
  assert_true(close(bbox.min.x, 0))
  assert_true(close(bbox.max.x, 30))
  assert_true(close(bbox.size.y, 2.0, tol=1.0e-5))
  // head at the end: the tip at x=30
  let arrow = @build123d.Arrow(3, path, 0.25, head_at_start=false)
  assert_eq(arrow.faces().length(), 1)
  assert_true(close(arrow.bounding_box().max.x, 30))
  // the shaft (28.5 x 0.25) and the head outside it
  assert_true(close(arrow.area(), 8.9392, tol=1.0e-3))
}

///|
test "DimensionLine: two points, edge, vertices, label" {
  let d_line = @build123d.DimensionLine(
    [(0.0, 0.0, 0.0), (100.0, 0.0, 0.0)],
    metric(),
  )
  assert_true(close(d_line.bounding_box().max.x, 100, tol=1.0e-5))
  assert_true(close(d_line.dimension, 100, tol=1.0e-5))
  assert_eq(d_line.label_str, "100.00mm")
  assert_eq(d_line.faces().length(), 10)
  assert_eq(
    dimension_failure(() => {
      ignore(
        @build123d.DimensionLine(
          [(0.0, 0.0, 0.0), (50.0, 0.0, 0.0), (50.0, 50.0, 0.0)],
          metric(),
        ),
      )
    }),
    "Only two points are allowed for dimension lines",
  )
  let d_line = @build123d.DimensionLine(line((0, 0), (100, 0)), metric())
  assert_true(close(d_line.bounding_box().max.x, 100, tol=1.0e-5))
  assert_eq(d_line.faces().length(), 10)
  let d_line = @build123d.DimensionLine(
    line((0, 0), (100, 0)).vertices(),
    metric(),
  )
  assert_true(close(d_line.bounding_box().max.x, 100, tol=1.0e-5))
  assert_eq(d_line.faces().length(), 10)
  let d_line = @build123d.DimensionLine(
    [(0.0, 0.0, 0.0), (100.0, 0.0, 0.0)],
    metric(),
    label="Test",
  )
  assert_eq(d_line.label_str, "Test")
  assert_true(close(d_line.bounding_box().max.x, 100, tol=1.0e-5))
  assert_eq(d_line.faces().length(), 6)
  let d_line = @build123d.DimensionLine(
    [(0.0, 0.0), (30.0, 0.0)],
    metric(),
    tolerance=Asymmetric(0.1, 0.2),
  )
  assert_eq(d_line.label_str, "30.00 +0.10 -0.20mm")
  assert_true(close(d_line.dimension, 30))
  // a Face is no path: rejected when the shape is given as a Shape
  assert_eq(
    dimension_failure(() => {
      ignore(
        @build123d.DimensionLine(
          @topology.Shape::Face(@topology.Face::make_rect(100, 100)),
          metric(),
        ),
      )
    }),
    "Unsupported patch descriptor",
  )
}

///|
test "DimensionLine: avoids the sketch (test_builder_mode)" {
  let rect = @build123d.Rectangle(100, 100)
  let hole = @build123d.offset([rect], -5).sketch()
  let frame = rect.sub(hole)
  let top_right = hole.vertices().group_by(axis=@geometry.Axis::y())[-1].sort_by(
      @geometry.Axis::x(),
    )[-1]
  let bottom_left = hole.vertices().group_by(axis=@geometry.Axis::y())[0].sort_by(
      @geometry.Axis::x(),
    )[0]
  let d_line = @build123d.DimensionLine(
    @topology.ShapeList::new([top_right, bottom_left]),
    metric(),
    sketch=frame,
  )
  let area = hole
    .intersect(d_line)
    .faces()
    .to_array()
    .fold(init=0.0, (s, f) => s + f.area())
  assert_true(area > 0.0)
}

///|
test "DimensionLine: outside arrows and labels" {
  let m = metric()
  let d_line = @build123d.DimensionLine([(0.0, 0.0, 0.0), (15.0, 0.0, 0.0)], m)
  assert_true(
    close(d_line.bounding_box().size.x, 15.0 + 4.0 * m.arrow_length, tol=1.0e-5),
  )
  assert_true(close(d_line.dimension, 15, tol=1.0e-5))
  assert_eq(d_line.faces().length(), 9)
  let d_line = @build123d.DimensionLine([(0.0, 0.0, 0.0), (5.0, 0.0, 0.0)], m)
  assert_true(d_line.bounding_box().size.x > 5.0 + 4.0 * m.arrow_length)
  assert_true(close(d_line.dimension, 5, tol=1.0e-5))
  assert_eq(d_line.faces().length(), 8)
  let d_line = @build123d.DimensionLine(
    [(0.0, 0.0, 0.0), (5.0, 0.0, 0.0)],
    m,
    arrows=(false, true),
  )
  assert_true(close(d_line.bounding_box().min.x, 5, tol=1.0e-5))
  assert_true(close(d_line.dimension, 5, tol=1.0e-5))
  assert_eq(d_line.faces().length(), 7)
  assert_eq(
    dimension_failure(() => {
      ignore(
        @build123d.DimensionLine(
          [(0.0, 0.0, 0.0), (5.0, 0.0, 0.0)],
          m,
          arrows=(false, false),
        ),
      )
    }),
    "No output - no arrows selected",
  )
  let d_line = @build123d.DimensionLine(
    [(0.0, 0.0), (0.0, 100.0)],
    @build123d.Drafting(),
  )
  assert_true(close(d_line.bounding_box().size.y, 100, tol=1.0e-5))
}

///|
test "DimensionLine: tight shafts do not crash" {
  let m = metric()
  let label_length = @build123d.Text(
      "Test",
      m.font_size,
      font=m.font,
      font_style=m.font_style,
    ).bounding_box().size.x
  // padding consumes the available shaft
  let path_length = label_length + 2.0 * m.pad_around_text
  let d_line = @build123d.DimensionLine(
    line((0, 0), (path_length, 0)),
    m,
    label="Test",
    arrows=(false, true),
  )
  assert_true(d_line.edges().length() > 0)
  // the minimum internal shaft
  let path_length = label_length + 2.0 * m.pad_around_text + m.arrow_length
  let d_line = @build123d.DimensionLine(
    line((0, 0), (path_length, 0)),
    m,
    label="Test",
  )
  assert_true(d_line.edges().length() > 0)
}

///|
test "ExtensionLine: labels and the test sketch" {
  let m = metric()
  let e_line = @build123d.ExtensionLine(
    [(0.0, 0.0), (30.0, 0.0)],
    10.0,
    m,
    label="99",
  )
  assert_eq(e_line.label_str, "99")
  assert_true(close(e_line.dimension, 30))
  let border = @topology.Edge::make_circle(100, start_angle=0, end_angle=90)
  let e_line = @build123d.ExtensionLine(border, 10.0, m)
  assert_eq(e_line.label_str, "157.08mm")
  assert_true((e_line.dimension - border.length()).abs() > 1.0e-3)
  let (shape, outer, _) = create_test_sketch()
  let left = outer.edges().sort_by(@geometry.Axis::x())[0]
  let e_line = @build123d.ExtensionLine(left, 10.0, m)
  let bbox = e_line.bounding_box()
  assert_true(close(bbox.size.y, 40.0 + m.line_width, tol=1.0e-5))
  assert_true(close(bbox.size.x, 10, tol=1.0e-5))
  assert_eq(
    dimension_failure(() => ignore(@build123d.ExtensionLine(left, 0.0, m))),
    "A dimension line should be used if offset is 0",
  )
  // test_builder_mode
  let bottom = outer.edges().sort_by(@geometry.Axis::y())[0]
  let e_line = @build123d.ExtensionLine(bottom, 10.0, m, sketch=shape)
  let bbox = e_line.bounding_box()
  assert_true(close(bbox.size.x, 30.0 + m.line_width, tol=1.0e-5))
  assert_true(close(bbox.size.y, 10, tol=1.0e-5))
}

///|
test "ExtensionLine: measurement_direction" {
  let m = metric()
  let diagonal_line = line((100, 100), (200, 200))
  let diag_bbox = diagonal_line.bounding_box()
  // outside the shape
  let ext = @build123d.ExtensionLine(
    diagonal_line,
    -10.0,
    m,
    measurement_direction=p3(0, 1, 0),
  )
  let both = @topology.Compound::new([diagonal_line, ext])
  assert_true(both.bounding_box().size.x > diag_bbox.size.x)
  assert_true(close(ext.bounding_box().size.y, diag_bbox.size.y + 0.25))
  assert_true(close(ext.bounding_box().center().y, diag_bbox.center().y))
  assert_true(close(ext.dimension, 100))
  assert_eq(ext.label_str, "100.00mm")
  // inside the shape
  let ext = @build123d.ExtensionLine(
    diagonal_line,
    10.0,
    m,
    measurement_direction=p3(0, 1, 0),
  )
  let both = @topology.Compound::new([diagonal_line, ext])
  assert_true(close(both.bounding_box().size.y, diag_bbox.size.y + 0.25))
  assert_true(close(ext.bounding_box().center().y, diag_bbox.center().y))
  assert_true(close(ext.dimension, 100))
  // the other side
  let ext = @build123d.ExtensionLine(
    diagonal_line,
    diag_bbox.size.x + 10.0,
    m,
    measurement_direction=p3(0, 1, 0),
  )
  let both = @topology.Compound::new([diagonal_line, ext])
  assert_true(both.bounding_box().size.y > diag_bbox.size.y)
  assert_true(close(ext.bounding_box().center().y, diag_bbox.center().y))
  assert_true(close(ext.dimension, 100))
  // a vertical line
  let vertical_line = line((100, 100), (100, 200))
  let ext = @build123d.ExtensionLine(
    vertical_line,
    10.0,
    m,
    measurement_direction=p3(0, 1, 0),
  )
  assert_true(
    close(
      ext.bounding_box().center().y,
      vertical_line.bounding_box().center().y,
    ),
  )
  assert_true(close(ext.dimension, 100))
  // horizontal
  let ext = @build123d.ExtensionLine(
    diagonal_line,
    10.0,
    m,
    measurement_direction=p3(1, 0, 0),
  )
  let both = @topology.Compound::new([diagonal_line, ext])
  assert_true(both.bounding_box().size.y > diag_bbox.size.y)
  assert_true(close(ext.bounding_box().size.x, diag_bbox.size.x + 0.25))
  assert_true(close(ext.bounding_box().center().x, diag_bbox.center().x))
  assert_true(close(ext.dimension, 100))
  // angled
  let ext = @build123d.ExtensionLine(
    diagonal_line,
    10.0,
    m,
    measurement_direction=p3(1, 1, 0),
  )
  assert_true(close(ext.dimension, 141.421, tol=0.005))
}

///|
test "ExtensionLine: circles" {
  let m = metric()
  let half_circle = @topology.Edge::make_circle(
    50,
    start_angle=0,
    end_angle=180,
  )
  let ext = @build123d.ExtensionLine(
    half_circle,
    -10.0,
    m,
    measurement_direction=p3(1, 0, 0),
  )
  assert_true(close(ext.dimension, 100))
  let both = @topology.Compound::new([half_circle, ext])
  assert_true(both.bounding_box().size.y > half_circle.bounding_box().size.y)
  assert_eq(
    dimension_failure(() => {
      ignore(
        @build123d.ExtensionLine(
          @topology.Edge::make_circle(50),
          10.0,
          m,
          measurement_direction=p3(0, 1, 0),
        ),
      )
    }),
    "Start and end points of border must be different.",
  )
}

///|
test "ExtensionLine: vector offsets" {
  let m = metric()
  let edge = line((0, 0), (40, 0))
  let above = @build123d.ExtensionLine(edge, (0.0, 10.0), m)
  let below = @build123d.ExtensionLine(edge, (0.0, -10.0), m)
  assert_true(above.bounding_box().center().y > 0.0)
  assert_true(below.bounding_box().center().y < 0.0)
  let upright = line((0, 0), (0, 40))
  let right = @build123d.ExtensionLine(upright, (10.0, 0.0), m)
  let left = @build123d.ExtensionLine(upright, (-10.0, 0.0), m)
  assert_true(right.bounding_box().center().x > 0.0)
  assert_true(left.bounding_box().center().x < 0.0)
  // (0, 10) up from a horizontal edge is the scalar -10
  let by_vector = @build123d.ExtensionLine(edge, (0.0, 10.0), m)
  let by_scalar = @build123d.ExtensionLine(edge, -10.0, m)
  let (vbb, sbb) = (by_vector.bounding_box(), by_scalar.bounding_box())
  assert_true(close(vbb.min.y, sbb.min.y, tol=1.0e-4))
  assert_true(close(vbb.max.y, sbb.max.y, tol=1.0e-4))
  assert_true(close(by_vector.dimension, by_scalar.dimension, tol=1.0e-4))
  // the measurement direction is inferred perpendicular to the offset
  let diagonal = line((0, 0), (10, 10))
  let ext = @build123d.ExtensionLine(diagonal, (0.0, 5.0), m)
  assert_true(close(ext.dimension, 10, tol=1.0e-4))
  assert_true(ext.bounding_box().center().y > 0.0)
  let ext = @build123d.ExtensionLine(
    diagonal,
    (0.0, 5.0),
    m,
    measurement_direction=p3(1, 0, 0),
  )
  assert_true(close(ext.dimension, 10, tol=1.0e-4))
  assert_eq(
    dimension_failure(() => {
      ignore(
        @build123d.ExtensionLine(
          diagonal,
          (5.0, 0.0),
          m,
          measurement_direction=p3(1, 0, 0),
        ),
      )
    }),
    "offset vector must be perpendicular to the dimension line (when measurement_direction is given, perpendicular to it)",
  )
  assert_eq(
    dimension_failure(() => {
      ignore(@build123d.ExtensionLine(edge, (0.0, 0.0, 0.0), m))
    }),
    "offset vector must be non-zero",
  )
  assert_eq(
    dimension_failure(() => {
      ignore(@build123d.ExtensionLine(edge, (0.0, 10.0, 0.1), m))
    }),
    "offset vector must lie in the drawing (XY) plane",
  )
  assert_eq(
    dimension_failure(() => {
      ignore(
        @build123d.ExtensionLine(
          line((0, 0), (40, 40)),
          (0.0, 10.0),
          m,
          measurement_direction=p3(1, 0, 0.1),
        ),
      )
    }),
    "measurement_direction must lie in the drawing (XY) plane",
  )
  assert_eq(
    dimension_failure(() => {
      ignore(
        @build123d.ExtensionLine(
          edge,
          (0.0, 10.0),
          m,
          measurement_direction=p3(0, 0, 0),
        ),
      )
    }),
    "measurement_direction must be non-zero",
  )
  assert_eq(
    dimension_failure(() => {
      ignore(@build123d.ExtensionLine(upright, (0.0, 5.0), m))
    }),
    "border has no extent along the measurement direction; the dimension would be degenerate",
  )
}

///|
test "TechnicalDrawing" {
  for design_date in [Some("2023-09-17"), None] {
    let drawing = @build123d.TechnicalDrawing(design_date?, sheet_number=1)
    let bbox = drawing.bounding_box()
    assert_true(bbox.size.x > 280.0)
    assert_true(bbox.size.y > 195.0)
    assert_true(drawing.faces().length() > 110)
  }
  assert_eq(@build123d.page_dimensions(Letter), (11.0 * 25.4, 8.5 * 25.4))
}

///|
test "Text: attributes (test_build_sketch.test_text)" {
  let t = @build123d.Text("test", 2)
  assert_eq(t.txt, "test")
  assert_eq(t.font_size, 2.0)
  let resolved = @topology.FontManager::new()
    .find_font("Arial", Regular)
    .unwrap()
  assert_eq(t.font, resolved.name)
  assert_eq(t.font_path, resolved.font_path(Regular))
  assert_true(t.font_style == Regular)
  assert_true(t.text_align == (Center, Center))
  assert_eq(t.position_on_path, 0.0)
  assert_eq(t.rotation, 0.0)
  assert_eq(t.faces().length(), 4)
  assert_true(at(t.faces()[0].normal_at(), 0, 0, 1))
  // a missing font reports the font used instead
  let missing = "__missing_build123d_font__"
  let resolved = @topology.FontManager::new()
    .find_font(missing, Regular)
    .unwrap()
  let text = @build123d.Text("test", 2, font=missing)
  assert_eq(text.font, resolved.name)
  assert_eq(text.font_path, resolved.font_path(Regular))
  // rotation turns the text about z
  let flat = @build123d.Text("test", 2)
  let turned = @build123d.Text("test", 2, rotation=90)
  assert_true(
    close(turned.bounding_box().size.y, flat.bounding_box().size.x, tol=1.0e-5),
  )
}

///|
test "Text: single-line fonts (test_build_sketch.test_text_singleline)" {
  let font_size = 10.0
  let singleline = @build123d.Text("test", font_size, font="singleline")
  assert_true(
    singleline
    .get_top_level_shapes()
    .iter()
    .all(s => s is @topology.Shape::Face(_)),
  )
  assert_eq(singleline.single_line_width, font_size * 0.04)
  assert_eq(singleline.faces().length(), 4)
  let wider = @build123d.Text(
    "test",
    font_size,
    font="singleline",
    single_line_width=1,
  )
  assert_eq(wider.single_line_width, 1.0)
  for width in [0.4, 1.0, 1.2] {
    let digits = @build123d.Text(
      "123",
      font_size,
      font="singleline",
      single_line_width=width,
    )
    assert_eq(digits.faces().length(), 3)
    assert_true(digits.is_valid())
  }
  assert_eq(
    dimension_failure(() => {
      ignore(
        @build123d.Text(
          "test",
          font_size,
          font="singleline",
          single_line_width=0,
        ),
      )
    }),
    "single_line_width (0.0) must be greater than 0",
  )
}

///|
test "Text: exceptions (test_build_sketch.test_text_exceptions)" {
  assert_true(
    dimension_failure(() => {
      ignore(@build123d.Text("test", 2, text_align=(Bottom, Bottom)))
    }).has_prefix("Horizontal TextAlign"),
  )
  assert_true(
    dimension_failure(() => {
      ignore(@build123d.Text("test", 2, text_align=(Left, Left)))
    }).has_prefix("Vertical TextAlign"),
  )
}
