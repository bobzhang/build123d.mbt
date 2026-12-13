// Ported from build123d tests/test_mesher.py.

///|
fn meshes_round_trip(
  exporter : @exporters.Mesher,
  name : String,
) -> (@exporters.Mesher, Array[@topology.Shape]) raise {
  let file = tmp(name)
  exporter.write(file)
  let importer = @exporters.Mesher::new()
  let shapes = importer.read(file)
  (importer, shapes)
}

///|
test "Mesher: units" {
  for unit in [@enums.MeasureUnit::MC, MM, CM, M, IN, FT] {
    let exporter = @exporters.Mesher::new(unit~)
    exporter.add_shape(@topology.Solid::make_box(1, 1, 1))
    let (importer, _) = meshes_round_trip(exporter, "units.3mf")
    assert_true(importer.model_unit() == unit)
  }
  assert_true(@exporters.Mesher::new().library_version() >= "2.3.1")
}

///|
test "Mesher: vertex, triangle and mesh counts" {
  let exporter = @exporters.Mesher::new()
  exporter.add_shape(@topology.Solid::make_box(1, 1, 1))
  inspect(exporter.vertex_counts(), content="[8]")
  inspect(exporter.triangle_counts(), content="[12]")
  exporter.add_shape(@topology.Solid::make_cone(1, 0, 2))
  inspect(exporter.mesh_count(), content="2")
}

///|
test "Mesher: metadata" {
  let exporter = @exporters.Mesher::new()
  exporter.add_shape(@topology.Solid::make_box(1, 1, 1))
  exporter.add_meta_data("test_space", "test0", "some data", "str", true)
  exporter.add_meta_data(
    "test_space", "test1", "more <data> & \"quotes\"", "str", true,
  )
  exporter.add_code_to_metadata(
    "src/exporters/mesher_test.mbt", "let x = 1 < 2\n",
  )
  let (importer, _) = meshes_round_trip(exporter, "meta.3mf")
  let meta = importer.get_meta_data()
  inspect(
    meta[0].get("name_space"),
    content=(
      #|Some(test_space)
    ),
  )
  inspect(
    meta[0].get("name"),
    content=(
      #|Some(test0)
    ),
  )
  inspect(
    meta[0].get("value"),
    content=(
      #|Some(some data)
    ),
  )
  inspect(
    meta[0].get("type"),
    content=(
      #|Some(str)
    ),
  )
  inspect(
    meta[1].get("name"),
    content=(
      #|Some(test1)
    ),
  )
  inspect(
    meta[1].get("value"),
    content=(
      #|Some(more <data> & "quotes")
    ),
  )
  let code = importer.get_meta_data_by_key("build123d", "mesher_test.mbt")
  inspect(code.length(), content="2")
  inspect(
    code.get("type"),
    content=(
      #|Some(python)
    ),
  )
  inspect(
    code.get("value"),
    content=(
      #|Some(let x = 1 < 2
      #|)
    ),
  )
}

///|
test "Mesher: mesh properties" {
  for mesh_type in [@enums.MeshType::Model, Support, SolidSupport] {
    let exporter = @exporters.Mesher::new()
    let name = "test" + mesh_type.name()
    let shape = @topology.Solid::make_box(1, 1, 1)
    shape.set_label(name)
    let uuid = "c2e7a1f0-1234-11ee-8000-0123456789ab"
    if mesh_type is Support {
      exporter.add_shape(shape, mesh_type~, part_number="1")
    } else {
      exporter.add_shape(shape, mesh_type~, part_number="1", uuid_value=uuid)
    }
    let (importer, shapes) = meshes_round_trip(exporter, "props.3mf")
    inspect(shapes[0].label() == name, content="true")
    inspect(importer.mesh_count(), content="1")
    let properties = importer.get_mesh_properties()
    assert_true(properties[0].get("name") == Some(name))
    inspect(
      properties[0].get("part_number"),
      content=(
        #|Some(1)
      ),
    )
    assert_true(properties[0].get("type") == Some(mesh_type.name()))
    if !(mesh_type is Support) {
      assert_true(properties[0].get("uuid") == Some(uuid))
    } else {
      inspect(properties[0].get("uuid").unwrap().length(), content="36")
    }
  }
}

///|
test "Mesher: add shapes with colours" {
  let exporter = @exporters.Mesher::new()
  let blue = @topology.Solid::make_box(1, 1, 1)
  blue.set_color(Some(@geometry.Color::from_name("blue")))
  blue.set_label("blue")
  let red = @topology.Solid::make_cone(1, 0, 2).locate(
    @geometry.Location::pos(y=-1),
  )
  red.set_color(Some(@geometry.Color::from_name("red")))
  red.set_label("red")
  exporter.add_shapes([blue, red])
  let (_, shapes) = meshes_round_trip(exporter, "colors.3mf")
  let box = shapes[0]
  let cone = shapes[1]
  let size = box.bounding_box().size
  assert_true(
    near(size.x, 1, tol=0.01) &&
    near(size.y, 1, tol=0.01) &&
    near(size.z, 1, tol=0.01),
  )
  inspect(box.clean().faces().length(), content="6")
  inspect(box.label(), content="blue")
  inspect(cone.label(), content="red")
  assert_true(box is Solid(_))
  inspect(box.color().unwrap().to_array(), content="[0, 0, 1, 1]")
  inspect(cone.color().unwrap().to_array(), content="[1, 0, 0, 1]")
  // test_add_colored_base_part_objects: alpha too
  let exporter = @exporters.Mesher::new()
  let a = @topology.Solid::make_box(1, 1, 1)
  a.set_color(Some(@geometry.Color::from_name("red")))
  let b = @topology.Solid::make_box(1, 1, 1).locate(
    @geometry.Location::pos(x=2),
  )
  b.set_color(Some(@geometry.Color::new(0, 0, 1, alpha=0.25)))
  exporter.add_shapes([a, b])
  let (importer, shapes) = meshes_round_trip(exporter, "alpha.3mf")
  inspect(importer.mesh_count(), content="2")
  let alpha = shapes[1].color().unwrap().to_array()[3]
  assert_true(near(alpha, 0.25, tol=0.01))
}

///|
test "Mesher: compounds and assemblies" {
  // test_add_compound
  let exporter = @exporters.Mesher::new()
  let box = @topology.Solid::make_box(1, 1, 1)
  let cone = @topology.Solid::make_cone(1, 0, 2).locate(
    @geometry.Location::pos(y=-1),
  )
  exporter.add_shape(@topology.Compound::new([box, cone]))
  let (importer, _) = meshes_round_trip(exporter, "compound.3mf")
  inspect(importer.mesh_count(), content="2")
  // test_add_labeled_part: a labelled compound is one mesh
  let part = @topology.Compound::new([
    @topology.Solid::make_box(1, 1, 1),
    @topology.Solid::make_box(1, 1, 1).locate(@geometry.Location::pos(x=2)),
  ])
  part.set_label("assembly")
  let exporter = @exporters.Mesher::new()
  exporter.add_shape(part)
  let (importer, _) = meshes_round_trip(exporter, "part.3mf")
  inspect(importer.mesh_count(), content="1")
  inspect(
    importer.get_mesh_properties()[0].get("name"),
    content=(
      #|Some(assembly)
    ),
  )
  // test_add_labeled_compounds
  let parts = ["A", "B", "C"].mapi((i, label) => {
    let p = @topology.Solid::make_box(1, 1, 1).locate(
      @geometry.Location::pos(x=i.to_double() * 2),
    )
    p.set_label(label)
    p
  })
  let exporter = @exporters.Mesher::new()
  exporter.add_assembly(
    @topology.Assembly::new(parts.map(p => @topology.Assembly::leaf(p))),
  )
  let (importer, _) = meshes_round_trip(exporter, "labels.3mf")
  inspect(
    importer.get_mesh_properties().map(p => p.get("name").unwrap()),
    content=(
      #|[A, B, C]
    ),
  )
  // test_add_moved_assembly: children placed by the assembly's location
  let sub = @topology.Assembly::new(
    [@topology.Assembly::leaf(@topology.Solid::make_box(1, 1, 1))],
    location=@geometry.Location::new(
      position=v(5, 0, 0),
      orientation=v(0, 0, 30),
    ),
  )
  let assembly = @topology.Assembly::new(
    [sub, @topology.Assembly::leaf(@topology.Solid::make_box(1, 1, 1))],
    location=@geometry.Location::new(
      position=v(10, 0, 0),
      orientation=v(0, 0, 90),
    ),
  )
  let exporter = @exporters.Mesher::new()
  exporter.add_assembly(assembly)
  let points = exporter.mesh_vertices().fold(init=[], (acc, m) => acc + m)
  let bb = assembly.shape.bounding_box()
  let lo = points.fold(init=points[0], (a, p) => {
    v(a.x.min(p.x), a.y.min(p.y), a.z.min(p.z))
  })
  let hi = points.fold(init=points[0], (a, p) => {
    v(a.x.max(p.x), a.y.max(p.y), a.z.max(p.z))
  })
  assert_true(
    near(lo.x, bb.min.x) && near(lo.y, bb.min.y) && near(lo.z, bb.min.z),
  )
  assert_true(
    near(hi.x, bb.max.x) && near(hi.y, bb.max.y) && near(hi.z, bb.max.z),
  )
}

///|
test "Mesher: STL and errors" {
  let exporter = @exporters.Mesher::new()
  exporter.add_shape(@topology.Solid::make_box(1, 2, 3))
  let file = tmp("box.stl")
  exporter.write(file)
  inspect(@topology.read_file(file).length(), content="684")
  let importer = @exporters.Mesher::new()
  let shapes = importer.read(file)
  inspect(importer.vertex_counts(), content="[8]")
  assert_true(shapes[0] is Solid(_))
  assert_true(near(shapes[0].volume(), 6))
  // an ASCII STL written by export_stl
  let ascii = tmp("ascii.stl")
  assert_true(
    @exporters.export_stl(
      @topology.Solid::make_box(1, 1, 1),
      ascii,
      ascii_format=true,
    ),
  )
  let shapes = @exporters.Mesher::new().read(ascii)
  assert_true(near(shapes[0].volume(), 1))
  inspect(
    failure(() => @exporters.Mesher::new().read("unknown_file.type")),
    content="Unknown file format .type",
  )
  inspect(
    failure(() => exporter.write("unknown_file.type")),
    content="Unknown file format .type",
  )
  inspect(
    failure(() => exporter.add_shape(@topology.Compound::new([]))),
    content="There is nothing to export: the Compound is empty",
  )
}

///|
test "Mesher: hollow import" {
  // test_hollow_import: a box with a void is one solid with two shells
  let outer = @topology.Solid::make_box(4, 4, 4)
  let inner = @topology.Solid::make_box(2, 2, 2).locate(
    @geometry.Location::pos(x=1, y=1, z=1),
  )
  let hollow = outer.cut([inner])
  let exporter = @exporters.Mesher::new()
  exporter.add_shape(hollow)
  let (_, shapes) = meshes_round_trip(exporter, "hollow.3mf")
  assert_true(shapes[0] is Solid(_))
  inspect(shapes[0].shells().length(), content="2")
  assert_true(near(shapes[0].volume(), 56, tol=1.0e-3))
}

///|
test "Mesher: degenerate triangles" {
  // test_degenerate_import
  let importer = @exporters.Mesher::new()
  let stl = importer.read("src/importers/testdata/cyl_w_rect_hole.stl")[0]
  assert_true(stl is Solid(_))
  assert_true(stl.is_valid())
}
