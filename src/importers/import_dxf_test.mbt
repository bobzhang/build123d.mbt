// Ported from build123d tests/test_import_dxf.py.

///|
fn dxf(
  name : String,
  warnings~ : Array[String] = [],
) -> Array[@topology.Shape] raise {
  @importers.import_dxf("src/importers/testdata/dxf/" + name, warnings~)
}

///|
fn kinds(shapes : Array[@topology.Shape]) -> Array[String] {
  shapes.map(kind)
}

///|
fn kind(s : @topology.Shape) -> String {
  match s {
    Vertex(_) => "Vertex"
    Edge(_) => "Edge"
    Wire(_) => "Wire"
    Face(_) => "Face"
    Shell(_) => "Shell"
    Solid(_) => "Solid"
    Compound(_) => "Compound"
  }
}

///|
fn closed(s : @topology.Shape) -> Bool raise {
  match s {
    Edge(e) => e.is_closed()
    Wire(w) => w.is_closed()
    _ => false
  }
}

///|
fn len(s : @topology.Shape) -> Double raise {
  let mut total = 0.0
  for e in s.edges() {
    total += e.length()
  }
  total
}

///|
fn area(s : @topology.Shape) -> Double raise {
  match s {
    Face(f) => f.area()
    _ => 0.0
  }
}

///|
test "import_dxf: input contract" {
  inspect(dxf("empty.dxf").length(), content="0")
  inspect(
    failure(() => @importers.import_dxf_text("not a dxf")),
    content="Failed to read DXF text",
  )
  inspect(
    failure(() => dxf("missing.dxf")),
    content="FileNotFoundError: src/importers/testdata/dxf/missing.dxf",
  )
}

///|
test "import_dxf: lines and points" {
  let lines = dxf("lines.dxf")
  inspect(lines.length(), content="11")
  assert_true(lines.iter().all(s => kind(s) == "Edge"))
  let points = dxf("points.dxf")
  inspect(
    kinds(points),
    content=(
      #|[Vertex, Vertex]
    ),
  )
  let c = points.map(p => p.center())
  assert_true(c[0] == v(10, 20, 0))
  assert_true(c[1] == v(30, 10, 0))
}

///|
test "import_dxf: polylines" {
  let result = dxf("lwpolylines.dxf")
  inspect(
    kinds(result),
    content=(
      #|[Wire, Wire]
    ),
  )
  assert_true(closed(result[0]))
  inspect(result[0].edges().length(), content="4")
  assert_false(closed(result[1]))
  inspect(result[1].edges().length(), content="6")
  let result = dxf("polylines.dxf")
  inspect(
    kinds(result),
    content=(
      #|[Wire, Wire]
    ),
  )
  assert_true(result.iter().all(w => closed(w)))
  inspect(result.map(w => w.edges().length()), content="[8, 8]")
  let result = dxf("rectangle.dxf")
  inspect(
    kinds(result),
    content=(
      #|[Wire]
    ),
  )
  assert_true(closed(result[0]))
  inspect(result[0].edges().length(), content="4")
  let result = dxf("squareandcircle.dxf")
  inspect(result.length(), content="2")
  inspect(result.filter(s => kind(s) == "Edge").length(), content="1")
  inspect(result.filter(s => kind(s) == "Wire").length(), content="1")
}

///|
test "import_dxf: circles, ellipses and arcs" {
  let result = dxf("circlesellipsesarcs.dxf")
  inspect(result.length(), content="5")
  let types = result.map(s => s.edges()[0].geom_type())
  inspect(types.filter(t => t == Ellipse).length(), content="2")
  inspect(types.filter(t => t == Circle).length(), content="3")
  inspect(
    result.filter(s => closed(s)).length(),
    content=(
      #|2
    ),
  )
}

///|
test "import_dxf: splines" {
  let result = dxf("splineA.dxf")
  inspect(result.length(), content="1")
  inspect(
    result[0].edges()[0].geom_type(),
    content=(
      #|<GeomType.BSPLINE>
    ),
  )
  let result = dxf("splines.dxf")
  inspect(result.length(), content="2")
  assert_true(result.iter().all(s => s.edges()[0].geom_type() == BSpline))
}

///|
test "import_dxf: hatches and blocks" {
  let result = dxf("hatches.dxf")
  inspect(result.filter(s => kind(s) == "Wire").length(), content="1")
  let result = dxf("blocks1.dxf")
  inspect(result.length(), content="10")
  let result = dxf("closedlwpolylinebug.dxf")
  inspect(result.length(), content="1")
  let bb = result[0].bounding_box()
  inspect(
    [bb.min.x, bb.min.y, bb.max.x, bb.max.y].map(x => @geometry.py_round(x, 5)),
    content="[30, 40, 50, 70]",
  )
  // a TEXT and two MTEXTs (one in a block) become Texts
  let warnings = []
  let result = dxf("blocks2.dxf", warnings~)
  inspect(result.length(), content="14")
  assert_false(warnings.iter().any(w => w.contains("TEXT")))
  let texts = dxf("texts.dxf")
  inspect(texts.length(), content="2")
  assert_true(texts.iter().all(t => t.faces().length() > 0))
}

///|
test "import_dxf: integration fixtures" {
  for
    name in [
      "test-conic-section.dxf", "test-circle-rotation.dxf", "test-sketch.dxf", "test-drawing.dxf",
      "test-angled-section.dxf", "test-ellipse-rotation.dxf", "diamond.dxf", "test_export.dxf",
      "accumulatortest.dxf", "shaft_simple.dxf", "layers.dxf", "bridge.dxf", "output.dxf",
      "ellipticalarcs.dxf", "ellipticalarcs2.dxf", "cube.dxf",
    ] {
    let result = dxf(name)
    assert_true(result.length() > 0, msg=name)
  }
  // test-sketch.dxf as build123d wrote it: 5 lines, an arc, a spline, a circle
  let sketch = dxf("test-sketch.dxf")
  inspect(sketch.length(), content="8")
  let total = sketch.fold(init=0.0, (s, e) => s + len(e))
  assert_true(
    near(
      total,
      16.0 +
      8.0 * @math.PI / 4.0 * 2.0 / 2.0 * 2.0 +
      4.0 * 8.0.sqrt() +
      4.0 * @math.PI +
      bezier_length(),
      tol=1.0e-3,
    ),
  )
}

///|
/// Length of the Bézier (16,0) (16,8) (16,8) (8,8) of the test sketch.
fn bezier_length() -> Double raise {
  @topology.Edge::make_bezier([
    v(16, 0, 0),
    v(16, 8, 0),
    v(16, 8, 0),
    v(8, 8, 0),
  ]).length()
}

///|
test "import_dxf: round trip of ExportDXF" {
  let file = tmp("round.dxf")
  let exporter = @exporters.ExportDXF::new()
  exporter.add_layer("hidden", line_type=Hidden) |> ignore
  exporter.add_shapes([
    @topology.Edge::make_line(v(0, 0, 0), v(4, 0, 0)),
    @topology.Edge::make_circle(2, start_angle=0, end_angle=90),
    @topology.Edge::make_circle(3),
    @topology.Edge::make_ellipse(3, 1, start_angle=0, end_angle=180),
    @topology.Edge::make_spline([v(0, 0, 0), v(5, 6, 0), v(10, 1, 0)]),
  ])
  |> ignore
  exporter.add_shape(
    @topology.Edge::make_line(v(0, 1, 0), v(4, 1, 0)),
    layer="hidden",
  )
  |> ignore
  exporter.write(file)
  let result = @importers.import_dxf(file)
  inspect(
    result.map(s => s.edges()[0].geom_type()),
    content=(
      #|[<GeomType.LINE>, <GeomType.CIRCLE>, <GeomType.CIRCLE>, <GeomType.ELLIPSE>, <GeomType.BSPLINE>, <GeomType.LINE>]
    ),
  )
  let lengths = result.map(len)
  assert_true(near(lengths[0], 4))
  assert_true(near(lengths[1], @math.PI))
  assert_true(near(lengths[2], 6.0 * @math.PI))
  let spline = @topology.Edge::make_spline([v(0, 0, 0), v(5, 6, 0), v(10, 1, 0)])
  assert_true(near(lengths[4], spline.length(), tol=1.0e-6))
  assert_true(
    near(
      lengths[3],
      @topology.Edge::make_ellipse(3, 1, start_angle=0, end_angle=180).length(),
    ),
  )
}

///|
test "import_dxf: entities" {
  let doc =
    #|  0
    #|SECTION
    #|  2
    #|ENTITIES
    #|  0
    #|SOLID
    #|  8
    #|0
    #| 10
    #|0.0
    #| 20
    #|0.0
    #| 30
    #|0.0
    #| 11
    #|10.0
    #| 21
    #|0.0
    #| 31
    #|0.0
    #| 12
    #|0.0
    #| 22
    #|5.0
    #| 32
    #|0.0
    #| 13
    #|10.0
    #| 23
    #|5.0
    #| 33
    #|0.0
    #|  0
    #|SOLID
    #| 10
    #|1.0
    #| 20
    #|2.0
    #| 11
    #|3.0
    #| 21
    #|2.0
    #| 12
    #|1.0
    #| 22
    #|4.0
    #| 13
    #|1.0
    #| 23
    #|4.0
    #|210
    #|0.0
    #|220
    #|0.0
    #|230
    #|-1.0
    #|  0
    #|3DFACE
    #| 10
    #|0.0
    #| 20
    #|0.0
    #| 30
    #|2.0
    #| 11
    #|10.0
    #| 21
    #|0.0
    #| 31
    #|2.0
    #| 12
    #|10.0
    #| 22
    #|5.0
    #| 32
    #|2.0
    #| 13
    #|0.0
    #| 23
    #|5.0
    #| 33
    #|2.0
    #|  0
    #|LWPOLYLINE
    #| 90
    #|2
    #| 70
    #|0
    #| 10
    #|0.0
    #| 20
    #|0.0
    #| 42
    #|1.0
    #| 10
    #|2.0
    #| 20
    #|0.0
    #|  0
    #|LINE
    #| 10
    #|1.0
    #| 20
    #|1.0
    #| 11
    #|1.0
    #| 21
    #|1.0
    #|  0
    #|TEXT
    #|  1
    #|hello
    #|  0
    #|ENDSEC
    #|  0
    #|EOF
    #|
  let warnings = []
  let result = @importers.import_dxf_text(doc, warnings~)
  inspect(
    kinds(result),
    content=(
      #|[Face, Face, Face, Edge, Compound]
    ),
  )
  // SOLID corners 0, 1, 3, 2
  assert_true(near(area(result[0]), 50))
  let bb = result[0].bounding_box()
  assert_true(bb.min == v(0, 0, 0) && bb.max == v(10, 5, 0))
  // OCS mirrored in x
  assert_true(near(area(result[1]), 2))
  let bb = result[1].bounding_box()
  assert_true(near(bb.min.x, -3) && near(bb.max.x, -1) && near(bb.min.y, 2))
  let bb = result[2].bounding_box()
  assert_true(near(bb.min.z, 2) && near(area(result[2]), 50))
  // a bulge of 1 is a half circle to the right of the chord
  let mid = result[3].edges()[0].position_at(0.5)
  assert_true(near(mid.x, 1) && near(mid.y, -1))
  inspect(
    warnings,
    content=(
      #|[Skipping degenerate LINE]
    ),
  )
}
