// Regression tests for findings of the external library review
// (exporters-2): the Mesher's vertex keys, XML reader and file readers.

///|
fn wb_failure(f : () -> Unit raise) -> String {
  try f() catch {
    @geometry.ValueError(m) => m
    e => "\{e}"
  } noraise {
    _ => ""
  }
}

///|
test "create_3mf_mesh: -0.0 and 0.0 are one vertex" {
  let (vertices, triangles) = create_3mf_mesh(
    [
      @geometry.Vector::new(0, 0, 0),
      @geometry.Vector::new(1, 0, 0),
      @geometry.Vector::new(0, 1, 0),
      @geometry.Vector::new(-1.0e-9, 0, 0),
    ],
    [(0, 1, 2), (3, 2, 1)],
  )
  inspect(vertices.length(), content="3")
  inspect(triangles, content="[(0, 1, 2), (0, 2, 1)]")
}

///|
test "xml_unescape: surrogate pairs and bad character references" {
  // a non-BMP character next to an entity survives whole
  inspect(
    xml_unescape("\u{1F600}&amp;\u{1F600}"),
    content="\u{1F600}&\u{1F600}",
  )
  inspect(xml_unescape("&#x41;&#66;"), content="AB")
  inspect(
    xml_unescape("&#xD800;&#x110000;&#-5;"),
    content="\u{FFFD}\u{FFFD}\u{FFFD}",
  )
  inspect(xml_unescape("a & b"), content="a & b")
}

///|
test "parse_xml: CDATA, value-less attributes before />, bad quotes" {
  let root = parse_xml("<a><m><![CDATA[x > 1 && <y>]]></m><b c/><d/></a>")
  let a = root.children[0]
  inspect(a.children.map(c => c.tag), content="[m, b, d]")
  inspect(a.children[0].text.to_string(), content="x > 1 && <y>")
  inspect(
    wb_failure(() => ignore(parse_xml("<a b=\"unterminated></a>"))),
    content="unterminated attribute value",
  )
}

///|
test "read_3mf: triangle indices are checked" {
  let m = Mesher::new()
  m.meshes.push({
    name: "bad",
    part_number: "",
    mesh_type: Model,
    uuid: "",
    vertices: [(0, 0, 0), (1, 0, 0), (0, 1, 0)],
    triangles: [(0, 1, 7)],
    color: None,
  })
  let data = m.to_3mf()
  inspect(
    wb_failure(() => Mesher::new().read_3mf(data)),
    content="Invalid 3MF triangle vertex index v3",
  )
}

///|
test "read_stl: tabs between the words, -0.0 and bad numbers" {
  let m = Mesher::new()
  m.read_stl(
    @utf8.encode(
      "solid t\nfacet normal 0 0 1\nouter loop\nvertex\t0\t0\t0\nvertex 1 0 0\nvertex 0 1 0\nendloop\nendfacet\nfacet normal 0 0 1\nouter loop\nvertex -0 0 0\nvertex 0 -1 0\nvertex 1 0 0\nendloop\nendfacet\nendsolid t\n",
    ),
  )
  inspect(m.meshes[0].triangles.length(), content="2")
  inspect(m.meshes[0].vertices.length(), content="4")
  inspect(
    wb_failure(() => {
      Mesher::new().read_stl(
        @utf8.encode("solid t\nvertex 1 x 0\nvertex 1 0 0\nvertex 0 1 0\n"),
      )
    }),
    content="Invalid STL vertex coordinate x",
  )
}
