// Tests of html.mbt, from build123d's tests/test_direct_api/test_jupyter.py
// and test_vtk_poly_data.py.

///|
test "to_vtk_poly_data (test_vtk_poly_data.test_to_vtk_poly_data)" {
  let cylinder = @topology.Solid::make_cylinder(1.0, 2.0)
  let data = @exporters.to_vtk_poly_data(
    cylinder,
    tolerance=0.1,
    angular_tolerance=0.2,
    normals=true,
  )
  assert_true(data.points.length() > 0)
  assert_true(data.triangles.length() > 0)
  // already triangles: three points each, a normal per point and per cell
  assert_eq(data.points.length(), 3 * data.triangles.length())
  assert_eq(data.point_normals.length(), data.points.length())
  assert_eq(data.cell_normals.length(), data.triangles.length())
  // unit normals pointing out of the cylinder
  let mut area = 0.0
  for i, t in data.triangles {
    let (a, b, c) = (data.points[t.0], data.points[t.1], data.points[t.2])
    let n = data.cell_normals[i]
    assert_true(near(n.length(), 1.0) || n.length() == 0.0)
    let centre = (a + b + c).divide(3.0)
    let outward = @geometry.Vector::new(centre.x, centre.y, 0.0)
    let outward = if centre.z < 1.0e-9 {
      @geometry.Vector::new(0, 0, -1)
    } else if centre.z > 2.0 - 1.0e-9 {
      @geometry.Vector::new(0, 0, 1)
    } else {
      outward
    }
    assert_true(n.dot(outward) > 0.0)
    area += (b - a).cross(c - a).length() / 2.0
  }
  // close to the cylinder's area (2 pi r h + 2 pi r^2), a bit under it
  let exact = 2.0 * @math.PI * 2.0 + 2.0 * @math.PI
  assert_true(area < exact && area > 0.95 * exact)
  // without normals: the mesher's points, shared within each face
  let plain = @exporters.to_vtk_poly_data(
    cylinder,
    tolerance=0.1,
    angular_tolerance=0.2,
  )
  assert_eq(plain.triangles.length(), data.triangles.length())
  assert_true(plain.points.length() < data.points.length())
  assert_true(plain.point_normals.is_empty() && plain.cell_normals.is_empty())
}

///|
test "to_vtk_poly_data: empty shape (test_vtk_poly_data.test_empty_shape)" {
  assert_eq(
    failure(() => @exporters.to_vtk_poly_data(@topology.Compound::empty())),
    "Cannot convert an empty shape",
  )
}

///|
test "to_vtkpoly_string: VTK XML PolyData" {
  let box = @topology.Solid::make_box(1.0, 2.0, 3.0)
  let xml = @exporters.to_vtkpoly_string(box)
  assert_true(
    xml.has_prefix("<?xml version=\"1.0\"?>\n<VTKFile type=\"PolyData\""),
  )
  // a box: 6 faces of 2 triangles, 3 points each
  assert_true(xml.contains("NumberOfPoints=\"36\""))
  assert_true(xml.contains("NumberOfPolys=\"12\""))
  assert_true(xml.contains("<PointData Normals=\"Normals\">"))
  assert_true(xml.contains("<CellData Normals=\"Normals\">"))
  assert_true(xml.contains("Name=\"connectivity\""))
  // the last offset is 3 x 12
  assert_true(xml.contains("33 36\n"))
  assert_true(xml.has_suffix("</VTKFile>\n"))
}

///|
test "shape_to_html (test_jupyter.test_repr_html)" {
  let box = @topology.Solid::make_box(1.0, 1.0, 1.0)
  let html = @exporters.shape_to_html(box, div_id="shape-0123abcd")
  assert_true(html.contains("function render"))
  assert_true(html.has_prefix("<div id=shape-0123abcd></div><script>"))
  assert_true(html.has_suffix("</script>"))
  // the template's placeholders are filled in
  assert_true(html.contains("const div_id = \"shape-0123abcd\";"))
  assert_true(html.contains("const ratio = 0.5;"))
  assert_true(!html.contains("$data") && !html.contains("$div_id"))
  // the data: one actor, the mesh inline as an escaped JSON string
  assert_true(
    html.contains(
      "const data = [{\"shape\": \"<?xml version=\\\"1.0\\\"?>\\n<VTKFile",
    ),
  )
  assert_true(
    html.contains(
      "</VTKFile>\\n\", \"color\": [1, 0.8, 0, 1], \"position\": [0, 0, 0], \"orientation\": [0, 0, 0]}];",
    ),
  )
  assert_true(html.contains("NumberOfPolys=\\\"12\\\""))
  // a generated div id: "shape-" and 8 hex digits, new on each call
  let a = @exporters.shape_to_html(box)
  let b = @exporters.shape_to_html(box)
  let id_of = (h : String) => h.split(">").collect()[0]
  assert_eq(id_of(a).length(), "<div id=shape-01234567".length())
  assert_true(id_of(a) != id_of(b))
}

///|
test "to_html and export_html: a whole page" {
  let ball = @topology.Solid::make_sphere(1.0)
  let page = @exporters.to_html(ball, title="a <ball>", div_id="shape-ball")
  assert_true(page.has_prefix("<!DOCTYPE html>\n<html>"))
  assert_true(page.contains("<title>a &lt;ball&gt;</title>"))
  assert_true(page.contains("<body>\n<div id=shape-ball></div><script>"))
  assert_true(page.contains("https://unpkg.com/vtk.js"))
  let path = tmp("ball.html")
  @exporters.export_html(ball, path)
  let written = @utf8.decode_lossy(@topology.read_file(path))
  assert_true(
    written.contains("function render") &&
    written.contains("<title>build123d</title>"),
  )
}
