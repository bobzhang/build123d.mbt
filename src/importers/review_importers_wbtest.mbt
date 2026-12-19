// Regression tests for findings of the external library review
// (importers-2): DXF hatch arcs, block recursion, text encoding and error
// messages; SVG subpaths after a close, character references, opacity.

///|
fn review_tags(tags : Array[(Int32, String)]) -> Array[DxfTag] {
  tags.map(t => { code: t.0, value: t.1, })
}

///|
fn review_failure(f : () -> Unit raise) -> String {
  try f() catch {
    @geometry.ValueError(m) => m
    e => "\{e}"
  } noraise {
    _ => ""
  }
}

///|
test "process_hatch: a clockwise arc edge (73 = 0) joins its lines" {
  // the quarter circle from (0, 1) clockwise to (1, 0), stored as DXF stores
  // clockwise angles (360 - 90 = 270 to 360 - 0 = 360), then (1, 0) -> (0, 0)
  // -> (0, 1)
  let entity = {
    kind: "HATCH",
    tags: review_tags([
      (91, "1"),
      (92, "1"),
      (93, "3"),
      (72, "2"),
      (10, "0"),
      (20, "0"),
      (40, "1"),
      (50, "270"),
      (51, "360"),
      (73, "0"),
      (72, "1"),
      (10, "1"),
      (20, "0"),
      (11, "0"),
      (21, "0"),
      (72, "1"),
      (10, "0"),
      (20, "0"),
      (11, "0"),
      (21, "1"),
    ]),
    vertices: [],
  }
  let shapes = process_hatch(entity, [])
  inspect(shapes.length(), content="1")
  guard shapes[0] is Wire(w) else { fail("not a wire") }
  assert_true(w.is_closed())
  let arc = w.edges().to_array().filter(e => e.geom_type() == Circle)
  inspect(arc.length(), content="1")
  let mid = arc[0].position_at(0.5)
  let h = 0.5.sqrt()
  assert_true((mid.x - h).abs() < 1.0e-9 && (mid.y - h).abs() < 1.0e-9)
  // counter-clockwise edges are unchanged
  inspect(hatch_angles(10.0, 100.0, 1.0), content="(10, 90)")
  inspect(hatch_angles(270.0, 360.0, 0.0), content="(90, -90)")
}

///|
test "import_dxf_text: a block that inserts itself is an error, not a crash" {
  let text = [
    "0", "SECTION", "2", "BLOCKS", "0", "BLOCK", "2", "LOOP", "10", "0", "20", "0",
    "30", "0", "0", "LINE", "10", "0", "20", "0", "30", "0", "11", "1", "21", "0",
    "31", "0", "0", "INSERT", "2", "LOOP", "10", "1", "20", "0", "30", "0", "0",
    "ENDBLK", "0", "ENDSEC", "0", "SECTION", "2", "ENTITIES", "0", "INSERT", "2",
    "LOOP", "10", "0", "20", "0", "30", "0", "0", "ENDSEC", "0", "EOF", "",
  ].join("\n")
  inspect(
    review_failure(() => ignore(import_dxf_text(text))),
    content="Recursive block reference: LOOP",
  )
}

///|
test "import_dxf: R2007+ files are UTF-8; conversion errors keep their message" {
  let header = fn(version : String) {
    [
      "0", "SECTION", "2", "HEADER", "9", "$ACADVER", "1", version, "0", "ENDSEC",
    ].join("\n")
  }
  let utf8 = @utf8.encode(header("AC1032") + "\n999\n\u{00D8}\n")
  assert_true(dxf_decode(utf8).contains("\u{00D8}"))
  // before R2007 one byte per character, as before
  let old = @utf8.encode(header("AC1015") + "\n999\n\u{00D8}\n")
  assert_true(dxf_decode(old).contains("\u{00C3}\u{0098}"))
  let file = @topology.make_temp_dir() + "/undefined_block.dxf"
  @topology.write_file(
    file,
    @utf8.encode(
      [
        "0", "SECTION", "2", "ENTITIES", "0", "INSERT", "2", "NOPE", "10", "0", "20",
        "0", "30", "0", "0", "ENDSEC", "0", "EOF", "",
      ].join("\n"),
    ),
  )
  inspect(
    review_failure(() => ignore(import_dxf(file))),
    content="Undefined block: NOPE",
  )
  let bad = @topology.make_temp_dir() + "/not_dxf.dxf"
  @topology.write_file(bad, @utf8.encode("hello\nworld\n"))
  inspect(
    review_failure(() => ignore(import_dxf(bad))),
    content="Failed to read \{bad}",
  )
}

///|
test "import_svg_text: commands after Z without M start a new subpath" {
  let shapes = import_svg_text(
    "<svg xmlns=\"http://www.w3.org/2000/svg\"><path fill=\"none\" stroke=\"black\" d=\"M 0 0 L 10 0 L 10 10 Z L 0 20 L 20 20 Z\"/></svg>",
  )
  inspect(shapes.length(), content="2")
  for s in shapes {
    guard s is Wire(w) else { fail("not a wire") }
    assert_true(w.is_closed())
    inspect(w.edges().length(), content="3")
  }
}

///|
test "xml_unescape: references to non-characters are left as written" {
  let src = "&#xD800;&#x110000;&#xFFFFFFFFF;&#65;".to_array()
  inspect(
    xml_unescape(src, 0, src.length(), false),
    content="&#xD800;&#x110000;&#xFFFFFFFFF;A",
  )
}

///|
test "paint: an opacity in percent is ignored, as svgelements' float() does" {
  let values : Map[String, String] = Map([
    ("fill", "red"),
    ("fill-opacity", "50%"),
  ])
  inspect(paint(values, "fill"), content="Some((255, 0, 0, 255))")
  values["fill-opacity"] = "0.5"
  inspect(paint(values, "fill"), content="Some((255, 0, 0, 128))")
}
