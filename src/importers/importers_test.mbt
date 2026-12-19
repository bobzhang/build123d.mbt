// Ported from build123d tests/test_importers.py (ImportBREP, ImportSTEP and
// the STL tests), with exported files written to a temporary directory.

///|
fn v(x : Double, y : Double, z : Double) -> @geometry.Vector {
  @geometry.Vector::new(x, y, z)
}

///|
fn near(a : Double, b : Double, tol~ : Double = 1.0e-5) -> Bool {
  (a - b).abs() <= tol
}

///|
/// The message of the error `f` raises, or "" when it succeeds.
fn[T] failure(f : () -> T raise) -> String {
  try {
    ignore(f())
    ""
  } catch {
    @geometry.ValueError(m) => m
    @topology.OcctError(m) => m
    @topology.FileNotFoundError(m) => "FileNotFoundError: \{m}"
    e => "\{e}"
  }
}

///|
fn tmp(name : String) -> String raise {
  @topology.make_temp_dir() + "/" + name
}

///|
fn label_color(s : @topology.Shape) -> (String, Array[Double]?) {
  (s.label(), s.color().map(c => c.to_array()))
}

///|
test "import_brep: bad file name" {
  assert_eq(
    failure(() => @importers.import_brep("test.brep")),
    "Could not import test.brep",
  )
  assert_eq(
    failure(() => @importers.import_brep("test.brep", binary=true)),
    "Could not import test.brep",
  )
}

///|
test "import_brep: text and binary round trips of every version" {
  let file = tmp("box.brep")
  let box = @topology.Solid::make_box(1, 2, 3)
  for binary in [false, true] {
    let versions : Array[Int32?] = if binary {
      [None, Some(1), Some(2), Some(3), Some(4)]
    } else {
      [None, Some(1), Some(2), Some(3)]
    }
    for version in versions {
      assert_true(@exporters.export_brep(box, file, binary~, version?))
      let imported = @importers.import_brep(file, binary~)
      assert_true(imported is Solid(_))
      assert_true(near(imported.volume(), 6.0))
    }
  }
}

///|
test "export_brep: version headers, unsupported versions, triangulation" {
  let file = tmp("v1.brep")
  let box = @topology.Solid::make_box(1, 1, 1)
  for
    case in [
      (false, "\nCASCADE Topology V1,"),
      (true, "\nOpen CASCADE Topology V1 "),
    ] {
    let (binary, header) = case
    ignore(@exporters.export_brep(box, file, binary~, version=1))
    let data = @topology.read_file(file)
    let head = @utf8.decode_lossy(data[0:50])
    assert_true(head.contains(header))
  }
  for case in [(false, 4), (true, 5), (false, 0)] {
    let (binary, version) = case
    let kind = if binary { "binary" } else { "text" }
    assert_eq(
      failure(() => @exporters.export_brep(box, file, binary~, version~)),
      "Unsupported \{kind} BREP version \{version}",
    )
  }
  let sphere = @topology.Solid::make_sphere(1.0)
  ignore(sphere.tessellate(0.01))
  let sizes = [true, false].map(triangulation => {
    ignore(@exporters.export_brep(sphere, file, triangulation~))
    @topology.read_file(file).length()
  })
  assert_true(sizes[0] > 10 * sizes[1])
}

///|
test "import_step: single object, moved" {
  let file = tmp("test.step")
  ignore(@exporters.export_step(@topology.Solid::make_box(1, 1, 1), file))
  let box = @importers.import_step(file)
  assert_true(box is Solid(_))
  assert_true(near(box.volume(), 1.0))
  let moved = box.moved(@geometry.Location::pos(x=1))
  assert_eq(moved.location().position().to_array(), [1.0, 0.0, 0.0])
}

///|
test "import_step: missing file" {
  assert_eq(
    failure(() => @importers.import_step("no_such_file.step")),
    "FileNotFoundError: no_such_file.step",
  )
}

///|
test "import_step: label and colour of a single shape" {
  let file = tmp("test.step")
  let box = @topology.Solid::make_box(1, 1, 1)
  box.set_label("box")
  box.set_color(Some(@geometry.Color::from_name("blue")))
  ignore(@exporters.export_step(box, file))
  let imported = @importers.import_step(file)
  assert_true(imported is Solid(_))
  assert_eq(label_color(imported), ("box", Some([0.0, 0.0, 1.0, 1.0])))
}

///|
test "import_step: assembly labels and colours" {
  let file = tmp("test.step")
  let a = @topology.Solid::make_sphere(1.0)
  a.set_color(Some(@geometry.Color::from_name("red")))
  a.set_label("sphere")
  let b = @topology.Solid::make_box(1, 1, 1).locate(
    @geometry.Location::pos(x=-1, y=-2, z=-3),
  )
  b.set_color(Some(@geometry.Color::from_name("blue")))
  b.set_label("box")
  let assembly = @topology.Assembly::new(
    [@topology.Assembly::leaf(a), @topology.Assembly::leaf(b)],
    label="assembly",
    color=@geometry.Color::from_name("green"),
  )
  ignore(@exporters.export_step_assembly(assembly, file))
  let imported = @importers.import_step_assembly(file)
  assert_true(imported.shape is Compound(_))
  assert_eq(imported.label(), "assembly")
  assert_eq(imported.children.length(), 2)
  assert_true(imported.children[0].shape is Solid(_))
  assert_true(imported.children[1].shape is Solid(_))
  assert_eq(
    label_color(imported.children[0].shape),
    ("sphere", Some([1.0, 0.0, 0.0, 1.0])),
  )
  assert_eq(
    label_color(imported.children[1].shape),
    ("box", Some([0.0, 0.0, 1.0, 1.0])),
  )
  // the box keeps its location
  let p = imported.children[1].shape.location().position()
  assert_true(near(p.x, -1.0) && near(p.y, -2.0) && near(p.z, -3.0))
  assert_true(
    near(imported.shape.volume(), 1.0 + 4.0 / 3.0 * @math.PI, tol=1.0e-3),
  )
}

///|
test "import_step: nested labels and colours" {
  let file = tmp("test.step")
  let a = @topology.Solid::make_sphere(1.0)
  a.set_label("sphere")
  a.set_color(Some(@geometry.Color::new(1, 0, 0)))
  let b = @topology.Solid::make_box(1, 1, 1).locate(
    @geometry.Location::pos(x=-1, y=-2, z=-3),
  )
  b.set_label("box")
  b.set_color(Some(@geometry.Color::new(0, 0, 1)))
  let sub = @topology.Assembly::new(
    [@topology.Assembly::leaf(a), @topology.Assembly::leaf(b)],
    label="subasm",
  )
  let root = @topology.Assembly::new(
    [sub],
    label="assembly",
    color=@geometry.Color::new(0, 1, 0),
  )
  ignore(@exporters.export_step_assembly(root, file))
  let imported = @importers.import_step_assembly(file)
  assert_true(imported.shape is Compound(_))
  assert_eq(imported.label(), "assembly")
  assert_eq(imported.children.length(), 1)
  assert_eq(imported.children[0].label(), "subasm")
  let kids = imported.children[0].children
  assert_eq(kids.length(), 2)
  let by_label = Map::from_array(
    kids.map(k => (k.label(), k.color().map(c => c.to_array()))),
  )
  assert_eq(by_label.get("sphere"), Some(Some([1.0, 0.0, 0.0, 1.0])))
  assert_eq(by_label.get("box"), Some(Some([0.0, 0.0, 1.0, 1.0])))
}

///|
test "import_step: label punctuation kept, path separator replaced" {
  let file = tmp("test.step")
  let a = @topology.Solid::make_box(1, 1, 1)
  a.set_label("box.front (a)")
  let b = @topology.Solid::make_sphere(1.0)
  b.set_label("Hylle - test")
  ignore(
    @exporters.export_step_assembly(
      @topology.Assembly::new([
        @topology.Assembly::leaf(a),
        @topology.Assembly::leaf(b),
      ]),
      file,
    ),
  )
  let imported = @importers.import_step_assembly(file)
  let labels = imported.children.map(c => c.label())
  labels.sort()
  assert_eq(labels, ["Hylle - test", "box.front (a)"])
  let part = @topology.Solid::make_box(1, 1, 1)
  part.set_label("left/right (a)")
  ignore(
    @exporters.export_step_assembly(
      @topology.Assembly::new([@topology.Assembly::leaf(part)]),
      file,
    ),
  )
  let imported = @importers.import_step_assembly(file)
  assert_eq(imported.children.map(c => c.label()), ["left_right (a)"])
}

///|
test "import_step: component colour overrides parent, location kept" {
  let file = tmp("test.step")
  let c1 = @topology.Solid::make_sphere(1.0)
  c1.set_label("c1")
  c1.set_color(Some(@geometry.Color::new(1, 0, 0)))
  let c2 = @topology.Solid::make_box(1, 1, 1).locate(
    @geometry.Location::pos(x=4, y=5, z=6),
  )
  c2.set_label("c2")
  c2.set_color(Some(@geometry.Color::new(0, 0, 1)))
  let assy = @topology.Assembly::new(
    [@topology.Assembly::leaf(c1), @topology.Assembly::leaf(c2)],
    label="assy",
    color=@geometry.Color::new(0, 1, 0),
  )
  ignore(@exporters.export_step_assembly(assy, file))
  let imported = @importers.import_step_assembly(file)
  assert_eq(imported.children.length(), 2)
  for child in imported.children {
    let expected = if child.label() == "c1" {
      [1.0, 0.0, 0.0, 1.0]
    } else {
      [0.0, 0.0, 1.0, 1.0]
    }
    assert_eq(child.color().map(c => c.to_array()), Some(expected))
    if child.label() == "c2" {
      let p = child.shape.location().position()
      assert_true(near(p.x, 4.0) && near(p.y, 5.0) && near(p.z, 6.0))
    }
  }
}

///|
test "import_step: a located shape comes back as the shape" {
  let file = tmp("located.step")
  let box = @topology.Solid::make_box(1, 2, 3)
  box.set_label("box")
  box.set_color(Some(@geometry.Color::new(0, 0, 1)))
  let placement = @geometry.Location::new(
    position=v(-10, 0, 0),
    orientation=v(0, 0, 30),
  )
  for shape in [box, box.moved(placement)] {
    ignore(@exporters.export_step(shape, file))
    let imported = @importers.import_step(file)
    assert_true(imported is Solid(_))
    assert_eq(imported.label(), "box")
    assert_true(near(imported.volume(), 6.0))
    let got = imported.location()
    let want = shape.location()
    assert_true((got.position() - want.position()).length() < 1.0e-5)
    assert_true((got.orientation() - want.orientation()).length() < 1.0e-5)
    let c = imported.color().unwrap().to_array()
    assert_true(
      near(c[0], 0) && near(c[1], 0) && near(c[2], 1) && near(c[3], 1),
    )
  }
  // a shape without a label is unwrapped as well
  ignore(
    @exporters.export_step(
      @topology.Solid::make_box(1, 2, 3).moved(placement),
      file,
    ),
  )
  let imported = @importers.import_step(file)
  assert_true(imported is Solid(_))
  assert_true((imported.location().position() - v(-10, 0, 0)).length() < 1.0e-5)
  // while an unlabeled assembly of one part stays an assembly
  ignore(
    @exporters.export_step_assembly(
      @topology.Assembly::new([
        @topology.Assembly::leaf(@topology.Solid::make_box(1, 1, 1)),
      ]),
      file,
    ),
  )
  let imported = @importers.import_step_assembly(file)
  assert_true(imported.shape is Compound(_))
  assert_eq(imported.children.length(), 1)
  // an assembly with one part of another name is still an assembly
  let part = @topology.Solid::make_box(1, 1, 1).moved(
    @geometry.Location::pos(x=5),
  )
  part.set_label("part")
  ignore(
    @exporters.export_step_assembly(
      @topology.Assembly::new(
        [@topology.Assembly::leaf(part)],
        label="assembly",
      ),
      file,
    ),
  )
  let imported = @importers.import_step_assembly(file)
  assert_eq(imported.label(), "assembly")
  assert_eq(imported.children.map(c => c.label()), ["part"])
}

///|
test "import_step: an imported assembly exports again" {
  let file = tmp("test.step")
  let leaf = @topology.Solid::make_box(1, 1, 1)
  leaf.set_label("leaf")
  leaf.set_color(Some(@geometry.Color::new(0, 0, 1)))
  let sub = @topology.Assembly::new(
    [@topology.Assembly::leaf(leaf)],
    label="sub",
    location=@geometry.Location::pos(x=10),
  )
  let root = @topology.Assembly::new([sub], label="root")
  ignore(@exporters.export_step_assembly(root, file))
  let imported = @importers.import_step_assembly(file)
  ignore(@exporters.export_step_assembly(imported, file))
  let reimported = @importers.import_step_assembly(file)
  let bb = reimported.shape.bounding_box()
  assert_true(near(bb.min.x, 10.0) && near(bb.max.x, 11.0))
  let leaf2 = reimported.children[0].children[0]
  assert_eq(label_color(leaf2.shape), ("leaf", Some([0.0, 0.0, 1.0, 1.0])))
}

///|
test "import_stl: rescaled units" {
  let file = "src/importers/testdata/cyl_w_rect_hole.stl"
  let mm_diagonal = 69.28203925644141
  for
    unit in [
      @enums.MeasureUnit::MM,
      @enums.MeasureUnit::MC,
      @enums.MeasureUnit::CM,
      @enums.MeasureUnit::M,
      @enums.MeasureUnit::IN,
      @enums.MeasureUnit::FT,
    ] {
    let face = @importers.import_stl(file, model_unit=unit)
    let expected = mm_diagonal / unit.units_per_meter().unwrap() * 1000.0
    let got = face.bounding_box().size.length()
    assert_true((got - expected).abs() <= 1.0e-6 + 1.0e-6 * expected)
  }
  assert_eq(
    failure(() => @importers.import_stl(file, model_unit=@enums.MeasureUnit::G)),
    "model_scale must be one of: ['MC', 'MM', 'CM', 'M', 'IN', 'FT', 'G', 'KG', 'LB']",
  )
}

///|
test "import_stl: a mesh face has an area and centre but no surface" {
  let f = @importers.import_stl("src/importers/testdata/cyl_w_rect_hole.stl")
  assert_false(f.has_surface())
  assert_true(f.area() > 0.0)
  // used to crash: the centre comes from the triangles
  let c = f.center()
  assert_true((c.z - 20.0).abs() < 1.0e-3)
  let message = try f.normal_at() catch {
    e => "\{e}"
  } noraise {
    _ => ""
  }
  inspect(
    message,
    content="OcctError: face_uv_bounds: the face has no surface (it is a mesh, as from import_stl)",
  )
}
