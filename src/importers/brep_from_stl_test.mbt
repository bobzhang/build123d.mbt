// End-to-end tests ported from build123d tests/test_brep_from_stl.py:
// mesh a shape to STL, read it back and detect its primitives. build123d's
// `geom_equal` evaluates each generated line; here the generated MoonBit
// lines are checked as text and the same code, compiled, is compared with
// the primitive (area within 0.1, bounding box corners within 1e-2).

///|
/// build123d's `mesh_and_reload`: mesh a shape into an STL and read the
/// triangles back as faces.
fn mesh_and_reload(
  shape : &@topology.AnyShape,
  name : String,
) -> @topology.Shape raise {
  let path = tmp(name)
  let mesher = @exporters.Mesher::new()
  mesher.add_shape(shape, linear_deflection=0.01, angular_deflection=1.0)
  mesher.write(path)
  @exporters.Mesher::new().read(path)[0]
}

///|
fn count_type(
  faces : @topology.ShapeList[@topology.Face],
  t : @enums.GeomType,
) -> Int32 raise {
  faces.to_array().filter(f => f.geom_type() == t).length()
}

///|
/// build123d's `geom_equal`, with the code already evaluated.
fn geom_equal(reference : @topology.Face, shape : @topology.Face) -> Bool raise {
  let ref_bb = reference.bounding_box()
  let bb = shape.bounding_box()
  (shape.area() - reference.area()).abs() < 0.1 &&
  (ref_bb.min - bb.min).length() < 1.0e-2 &&
  (ref_bb.max - bb.max).length() < 1.0e-2
}

///|
test "detect primitives: cylinder" {
  let mesh = mesh_and_reload(
    @build123d.split(
      [
        @build123d.Cylinder(1, 2, align=None).part() +
        @build123d.Sphere(1).part(),
      ],
      bisect_by=ByPlane(
        @geometry.Plane::xy()
        .offset(1)
        .rotated(rotation=@geometry.Vector::new(0, 30, 0)),
      ),
      keep=Bottom,
    ).part(),
    "surface_detection_v3_cylinder.stl",
  )
  let (primitives, _, code) = @importers.detect_primitives(mesh)
  assert_true(count_type(primitives, Plane) >= 1)
  assert_eq(count_type(primitives, Cylinder), 1)
  assert_eq(count_type(primitives, Sphere), 1)
  assert_eq(code.length(), primitives.length())
  // planes placed by a Location sort first, then Plane.XY, then spheres
  let n = code.length()
  assert_true(code[0].has_prefix("let r0 = @build123d.Rectangle("))
  assert_true(
    code[n - 2].has_prefix("let c\{n - 2} = @topology.Face::extrude("),
  )
  assert_true(code[n - 1].has_prefix("let s\{n - 1} = @build123d.Sphere("))
  // the cut face, the cylinder and the sphere
  assert_eq(
    code[n - 3],
    "let r\{n - 3} = @build123d.Rectangle(1.99955, 2.30907, align=Some((@enums.Align::Min, @enums.Align::Min))).at(@geometry.Location::new(position=@geometry.Vector::new(1.0, -0.999994, 0.42265), orientation=@geometry.Vector::new(-1.01296e-5, 30.0, 90.0))).face()",
  )
  let cut = @build123d.Rectangle(
      1.99955,
      2.30907,
      align=Some((@enums.Align::Min, @enums.Align::Min)),
    )
    .at(
      @geometry.Location::new(
        position=@geometry.Vector::new(1.0, -0.999994, 0.42265),
        orientation=@geometry.Vector::new(-1.01296e-5, 30.0, 90.0),
      ),
    )
    .face()
  assert_true(geom_equal(primitives.at(n - 3), cut))
  assert_eq(
    code[n - 2],
    "let c\{n - 2} = @topology.Face::extrude(@build123d.Circle(0.999565).edge(), @geometry.Vector::new(0.0, 0.0, 1.58998)).moved(@geometry.Location::from_plane(@geometry.Plane::xy().offset(-0.002659)) * @geometry.Location::new(position=@geometry.Vector::new(0.001534, 0.001304, 0.0)))",
  )
  let cylinder = @topology.Face::extrude(
    @build123d.Circle(0.999565).edge(),
    @geometry.Vector::new(0.0, 0.0, 1.58998),
  ).moved(
    @geometry.Location::from_plane(@geometry.Plane::xy().offset(-0.002659)) *
    @geometry.Location::new(
      position=@geometry.Vector::new(0.001534, 0.001304, 0.0),
    ),
  )
  assert_true(geom_equal(primitives.at(n - 2), cylinder))
  let sphere = primitives.at(n - 1)
  assert_true((sphere.radius().unwrap() - 1.0).abs() < 2.0e-3)
}

///|
test "detect primitives: sphere" {
  let mesh = mesh_and_reload(
    @build123d.Sphere(1).part(),
    "surface_detection_v3_sphere.stl",
  )
  let (primitives, leftovers, code) = @importers.detect_primitives(mesh)
  assert_eq(count_type(primitives, Plane), 0)
  assert_eq(count_type(primitives, Cylinder), 0)
  assert_eq(count_type(primitives, Sphere), 1)
  assert_eq(leftovers.length(), 0)
  // y and z are rounding noise (~1e-17) that differs between platforms
  assert_eq(code.length(), 1)
  let head = "let s0 = @build123d.Sphere(1.0).at(@build123d.Pos(x=2.71312e-6, y="
  let tail = ")).faces().at(0)"
  assert_true(code[0].has_prefix(head) && code[0].has_suffix(tail))
  let yz = code[0][head.length():code[0].length() - tail.length()].to_owned()
  guard yz.split(", z=").collect() is [y, z] else {
    fail("unexpected: \{code[0]}")
  }
  assert_true(@string.parse_double(y).abs() < 1.0e-12)
  assert_true(@string.parse_double(z).abs() < 1.0e-12)
  let s0 = @build123d.Sphere(1.0)
    .at(@build123d.Pos(x=2.71312e-6, y=3.29389e-17, z=1.27364e-16))
    .faces()
    .at(0)
  assert_true(geom_equal(primitives.at(0), s0))
}

///|
test "detect primitives: filleted box" {
  let b = @build123d.Box(1, 1, 1).part()
  let mesh = mesh_and_reload(
    b.fillet(0.1, b.edges().to_array()),
    "surface_detection_v3_box.stl",
  )
  let (primitives, leftovers, code) = @importers.detect_primitives(mesh)
  assert_eq(count_type(primitives, Plane), 6)
  assert_eq(count_type(primitives, Cylinder), 12)
  assert_eq(count_type(primitives, Sphere), 8)
  assert_eq(leftovers.length(), 0)
  assert_eq(code.length(), 26)
  // Plane.XY first, then Plane.YZ and Plane.ZX, spheres last
  assert_eq(
    code[0],
    "let r00 = @build123d.Rectangle(0.8, 0.8, align=Some((@enums.Align::Min, @enums.Align::Min))).at(@build123d.Pos(x=-0.4, y=-0.4)).at(@geometry.Plane::xy().offset(-0.5)).face()",
  )
  let r00 = @build123d.Rectangle(
      0.8,
      0.8,
      align=Some((@enums.Align::Min, @enums.Align::Min)),
    )
    .at(@build123d.Pos(x=-0.4, y=-0.4))
    .at(@geometry.Plane::xy().offset(-0.5))
    .face()
  assert_true(geom_equal(primitives.at(0), r00))
  assert_eq(
    code[1],
    "let c01 = @topology.Face::extrude(@build123d.Circle(0.0999987).edge(), @geometry.Vector::new(0.0, 0.0, 0.8)).moved(@geometry.Location::from_plane(@geometry.Plane::xy().offset(-0.4)) * @geometry.Location::new(position=@geometry.Vector::new(0.400001, 0.400001, 0.0)))",
  )
  let c01 = @topology.Face::extrude(
    @build123d.Circle(0.0999987).edge(),
    @geometry.Vector::new(0.0, 0.0, 0.8),
  ).moved(
    @geometry.Location::from_plane(@geometry.Plane::xy().offset(-0.4)) *
    @geometry.Location::new(
      position=@geometry.Vector::new(0.400001, 0.400001, 0.0),
    ),
  )
  assert_true(geom_equal(primitives.at(1), c01))
  assert_eq(
    code[18],
    "let s18 = @build123d.Sphere(0.0999917).at(@build123d.Pos(x=-0.399857, y=0.400229, z=0.399857)).faces().at(0)",
  )
  let s18 = @build123d.Sphere(0.0999917)
    .at(@build123d.Pos(x=-0.399857, y=0.400229, z=0.399857))
    .faces()
    .at(0)
  assert_true(geom_equal(primitives.at(18), s18))
  assert_eq(code.filter(c => c.has_prefix("let r")).length(), 6)
  assert_eq(code.filter(c => c.has_prefix("let c")).length(), 12)
  assert_eq(code.filter(c => c.has_prefix("let s")).length(), 8)
}

///|
test "detect primitives: box with hole" {
  let mesh = mesh_and_reload(
    @build123d.Box(5, 5, 1).part() - @build123d.Cylinder(1, 1).part(),
    "surface_detection_v3_box_with_hole.stl",
  )
  let (primitives, leftovers, code) = @importers.detect_primitives(mesh)
  assert_eq(count_type(primitives, Plane), 6)
  assert_eq(count_type(primitives, Cylinder), 1)
  assert_eq(count_type(primitives, Sphere), 0)
  assert_eq(leftovers.length(), 0)
  let rect = (
    w : Double,
    h : Double,
    x : Double,
    y : Double,
    plane : @geometry.Plane,
  ) => {
    @build123d.Rectangle(
      w,
      h,
      align=Some((@enums.Align::Min, @enums.Align::Min)),
    )
    .at(@build123d.Pos(x~, y~))
    .at(plane)
    .face()
  }
  let a = "align=Some((@enums.Align::Min, @enums.Align::Min))"
  assert_eq(code, [
    "let r0 = @build123d.Rectangle(5.0, 5.0, \{a}).at(@build123d.Pos(x=-2.5, y=-2.5)).at(@geometry.Plane::xy().offset(-0.5)).face()",
    "let c1 = @topology.Face::extrude(@build123d.Circle(1.0).edge(), @geometry.Vector::new(0.0, 0.0, 1.0)).moved(@geometry.Location::from_plane(@geometry.Plane::xy().offset(-0.5)))",
    "let r2 = @build123d.Rectangle(5.0, 5.0, \{a}).at(@build123d.Pos(x=-2.5, y=-2.5)).at(@geometry.Plane::xy().offset(0.5)).face()",
    "let r3 = @build123d.Rectangle(5.0, 1.0, \{a}).at(@build123d.Pos(x=-2.5, y=-0.5)).at(@geometry.Plane::yz().offset(-2.5)).face()",
    "let r4 = @build123d.Rectangle(5.0, 1.0, \{a}).at(@build123d.Pos(x=-2.5, y=-0.5)).at(@geometry.Plane::yz().offset(2.5)).face()",
    "let r5 = @build123d.Rectangle(1.0, 5.0, \{a}).at(@build123d.Pos(x=-0.5, y=-2.5)).at(@geometry.Plane::zx().offset(-2.5)).face()",
    "let r6 = @build123d.Rectangle(1.0, 5.0, \{a}).at(@build123d.Pos(x=-0.5, y=-2.5)).at(@geometry.Plane::zx().offset(2.5)).face()",
  ])
  let expected = [
    rect(5.0, 5.0, -2.5, -2.5, @geometry.Plane::xy().offset(-0.5)),
    @topology.Face::extrude(
      @build123d.Circle(1.0).edge(),
      @geometry.Vector::new(0.0, 0.0, 1.0),
    ).moved(@geometry.Location::from_plane(@geometry.Plane::xy().offset(-0.5))),
    rect(5.0, 5.0, -2.5, -2.5, @geometry.Plane::xy().offset(0.5)),
    rect(5.0, 1.0, -2.5, -0.5, @geometry.Plane::yz().offset(-2.5)),
    rect(5.0, 1.0, -2.5, -0.5, @geometry.Plane::yz().offset(2.5)),
    rect(1.0, 5.0, -0.5, -2.5, @geometry.Plane::zx().offset(-2.5)),
    rect(1.0, 5.0, -0.5, -2.5, @geometry.Plane::zx().offset(2.5)),
  ]
  for i, e in expected {
    assert_true(geom_equal(primitives.at(i), e))
  }
}

///|
test "detect primitives: stl file" {
  // the importers' STL test file (a cylinder with a rectangular hole), read
  // as separate triangles
  let mesh = @exporters.Mesher::new().read(
      "src/importers/testdata/cyl_w_rect_hole.stl",
    )[0]
  let (primitives, leftovers, code) = @importers.detect_primitives(mesh)
  assert_eq(count_type(primitives, Plane), 6)
  assert_eq(count_type(primitives, Cylinder), 1)
  assert_eq(leftovers.length(), 0)
  assert_eq(
    code[1],
    "let c1 = @topology.Face::extrude(@build123d.Circle(20.0).edge(), @geometry.Vector::new(0.0, 0.0, 40.0001)).moved(@geometry.Location::from_plane(@geometry.Plane::xy()) * @geometry.Location::new(position=@geometry.Vector::new(0.010548, -0.020897, 0.0)))",
  )
  let c1 = @topology.Face::extrude(
    @build123d.Circle(20.0).edge(),
    @geometry.Vector::new(0.0, 0.0, 40.0001),
  ).moved(
    @geometry.Location::from_plane(@geometry.Plane::xy()) *
    @geometry.Location::new(
      position=@geometry.Vector::new(0.010548, -0.020897, 0.0),
    ),
  )
  assert_true(geom_equal(primitives.at(1), c1))
  assert_eq(
    code[3],
    "let r3 = @build123d.Rectangle(16.7368, 40.0, align=Some((@enums.Align::Min, @enums.Align::Min))).at(@build123d.Pos(x=-13.0716, y=0.0)).at(@geometry.Plane::yz().offset(-5.76755)).face()",
  )
  let r3 = @build123d.Rectangle(
      16.7368,
      40.0,
      align=Some((@enums.Align::Min, @enums.Align::Min)),
    )
    .at(@build123d.Pos(x=-13.0716, y=0.0))
    .at(@geometry.Plane::yz().offset(-5.76755))
    .face()
  assert_true(geom_equal(primitives.at(3), r3))
}
