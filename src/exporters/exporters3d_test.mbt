// Ported from build123d tests/test_exporters3d.py: files are written to a
// temporary directory and read back.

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
    @exporters.RuntimeError(m) => "RuntimeError: \{m}"
    e => "\{e}"
  }
}

///|
fn tmp(name : String) -> String raise {
  @topology.make_temp_dir() + "/" + name
}

///|
fn text_of(path : String) -> String raise {
  @utf8.decode_lossy(@topology.read_file(path))
}

///|
/// Number of non-overlapping occurrences of `part` in `s`.
fn count(s : String, part : String) -> Int32 {
  let mut n = 0
  let mut rest = s.view()
  while rest.find(part) is Some(i) {
    n += 1
    rest = rest.view(start_offset=i + part.length())
  }
  n
}

///|
fn box_at(x : Double, y : Double, z : Double) -> @topology.Solid raise {
  @topology.Solid::make_box(1, 1, 1).locate(@geometry.Location::pos(x~, y~, z~))
}

///|
test "export_step: solid" {
  let file = tmp("box.step")
  let b = box_at(-1, -2, -3)
  assert_true(@exporters.export_step(b, file))
  assert_eq(count(text_of(file), "VERTEX_POINT"), b.vertices().length())
}

///|
test "export_step: assembly with colours, labels and inches" {
  let file = tmp("assembly.step")
  let a = @topology.Solid::make_sphere(1.0)
  a.set_label("sphere")
  let b = box_at(-1, -2, -3)
  b.set_color(Some(@geometry.Color::new(0, 0, 1)))
  b.set_label("box")
  let assembly = @topology.Assembly::new(
    [@topology.Assembly::leaf(a), @topology.Assembly::leaf(b)],
    label="assembly",
    color=@geometry.Color::new(1, 0, 0),
  )
  assert_true(@exporters.export_step_assembly(assembly, file))
  let data = text_of(file)
  // the sphere takes the assembly's colour
  assert_true(data.contains("DRAUGHTING_PRE_DEFINED_COLOUR('red')"))
  assert_true(data.contains("DRAUGHTING_PRE_DEFINED_COLOUR('blue')"))
  assert_true(data.contains("PRODUCT('sphere',"))
  assert_true(data.contains("PRODUCT('box',"))
  assert_true(data.contains("PRODUCT('assembly',"))
  // in inches (OCCT 7.9.3 then writes no colours)
  assert_true(@exporters.export_step_assembly(assembly, file, unit=IN))
  let data = text_of(file)
  assert_true(data.contains(",25.4)") || data.contains("(25.4,"))
  assert_true(data.contains("PRODUCT('assembly',"))
}

///|
test "export_step: faces with colour, curves" {
  let file = tmp("sketch.step")
  let sketch = @topology.Compound::new([
    @topology.Face::make_rect(1, 1),
    @topology.Face::make_rect(1, 1, plane=@geometry.Plane::xy().offset(1.0)),
  ])
  sketch.set_label("sketch")
  sketch.set_color(Some(@geometry.Color::from_name("red")))
  assert_true(@exporters.export_step(sketch, file))
  let data = text_of(file)
  assert_eq(count(data, "VERTEX_POINT"), sketch.vertices().length())
  assert_true(data.contains("DRAUGHTING_PRE_DEFINED_COLOUR('red')"))
  assert_true(data.contains("PRODUCT('sketch',"))
  let line = @topology.Wire::new([
    @topology.Edge::make_line(v(0, 0, 0), v(1, 0, 0)),
    @topology.Edge::make_line(v(1, 0, 0), v(1, 1, 0)),
  ])
  line.set_label("curve")
  line.set_color(Some(@geometry.Color::from_name("red")))
  assert_true(@exporters.export_step(line, file))
  let data = text_of(file)
  assert_eq(count(data, "LINE("), 2)
  assert_true(data.contains("DRAUGHTING_PRE_DEFINED_COLOUR('red')"))
  assert_true(data.contains("PRODUCT('curve',"))
}

///|
test "export_step: timestamp, unwritable file, empty shape" {
  let file = tmp("box.step")
  let b = @topology.Solid::make_box(1, 1, 1)
  assert_true(@exporters.export_step(b, file, timestamp="0000-00-00T00:00:00"))
  assert_true(
    text_of(file).contains("FILE_NAME('','0000-00-00T00:00:00'") ||
    text_of(file).contains(
      "FILE_NAME('Open CASCADE Shape Model','0000-00-00T00:00:00'",
    ),
  )
  assert_eq(
    failure(() => @exporters.export_step(b, "/no/such/dir/box.step")),
    "RuntimeError: Failed to write STEP file",
  )
  assert_eq(
    failure(() => @exporters.export_step(@topology.Compound::empty(), file)),
    "There is nothing to export: the Compound is empty",
  )
}

///|
test "export_step: nested assembly labels and colours" {
  let file = tmp("nested.step")
  let root = @topology.Solid::make_box(0.5, 0.5, 0.5)
  root.set_label("level1")
  root.set_color(Some(@geometry.Color::new(0, 1, 0)))
  let a = @topology.Solid::make_sphere(1.0)
  a.set_label("sphere_a")
  a.set_color(Some(@geometry.Color::from_name("red")))
  let b = @topology.Solid::make_box(1, 2, 3).locate(
    @geometry.Location::pos(x=10),
  )
  b.set_label("box_b")
  b.set_color(Some(@geometry.Color::from_name("blue")))
  let sub = @topology.Assembly::new(
    [@topology.Assembly::leaf(a), @topology.Assembly::leaf(b)],
    label="subasm",
  )
  let assy = @topology.Assembly::new(
    [@topology.Assembly::leaf(root), sub],
    label="assy",
  )
  assert_true(@exporters.export_step_assembly(assy, file))
  let data = text_of(file)
  for name in ["assy", "level1", "subasm", "sphere_a", "box_b"] {
    assert_true(data.contains("PRODUCT('\{name}',"))
  }
  for colour in ["red", "green", "blue"] {
    assert_true(data.contains("DRAUGHTING_PRE_DEFINED_COLOUR('\{colour}')"))
  }
}

///|
test "export_step: unlabeled nodes inherit numbered names" {
  let file = tmp("named.step")
  let box = @topology.Assembly::new(
    [@topology.Assembly::leaf(@topology.Solid::make_box(1, 1, 1))],
    label="box",
  )
  let sphere = @topology.Assembly::new(
    [@topology.Assembly::leaf(@topology.Solid::make_sphere(1.0))],
    label="sphere",
  )
  let part = @topology.Solid::make_box(1, 1, 1)
  part.set_label("part")
  let assembly = @topology.Assembly::new(
    [box, sphere, @topology.Assembly::leaf(part)],
    label="assembly",
  )
  assert_true(@exporters.export_step_assembly(assembly, file))
  let data = text_of(file)
  assert_false(data.contains("PRODUCT('SOLID'"))
  assert_false(data.contains("PRODUCT('COMPOUND'"))
  for name in ["box-0", "box-1", "sphere-0", "sphere-1"] {
    assert_eq(count(data, "PRODUCT('\{name}',"), 1)
  }
  assert_false(data.contains("PRODUCT('box',"))
  assert_eq(count(data, "PRODUCT('part',"), 1)
  assert_true(data.contains("PRODUCT('assembly',"))
}

///|
test "export_gltf: names of the node and mesh" {
  let file = tmp("box.gltf")
  let box = box_at(-1, -2, -3)
  box.set_color(Some(@geometry.Color::new(0, 0, 1)))
  box.set_label("box")
  assert_true(@exporters.export_gltf(box, file, binary=false))
  let json = @json.parse(text_of(file))
  guard json
    is {
      "meshes": [{ "name": String(mesh), .. }, ..],
      "nodes": [{ "name": String(node), .. }, ..],
      ..
    } else {
    fail("unexpected glTF: \{json}")
  }
  assert_eq(mesh, "box")
  assert_eq(node, "box")
  // the triangulation made for the export is removed again
  assert_true(@topology.path_exists(file))
}

///|
test "export_gltf and export_step: unicode labels" {
  let text = "测试浮筒"
  let box = @topology.Solid::make_box(1, 1, 1)
  box.set_label(text)
  let glb = tmp("unicode.glb")
  assert_true(@exporters.export_gltf(box, glb, binary=true))
  let raw = @topology.read_file(glb)
  let json_len = raw[12].to_int() |
    (raw[13].to_int() << 8) |
    (raw[14].to_int() << 16) |
    (raw[15].to_int() << 24)
  let json = @json.parse(@utf8.decode_lossy(raw[20:20 + json_len]))
  guard json
    is {
      "meshes": [{ "name": String(mesh), .. }, ..],
      "nodes": [{ "name": String(node), .. }, ..],
      ..
    } else {
    fail("unexpected glTF: \{json}")
  }
  assert_eq(mesh, text)
  assert_eq(node, text)
  let step = tmp("unicode.step")
  assert_true(@exporters.export_step(box, step))
  assert_true(text_of(step).contains(text))
}

///|
test "export_stl: written, and a missing directory" {
  let file = tmp("box.stl")
  let box = box_at(-1, -2, -3)
  assert_true(@exporters.export_stl(box, file))
  let data = @topology.read_file(file)
  // binary STL: 80-byte header, triangle count, 50 bytes per triangle
  let n = data[80].to_int() | (data[81].to_int() << 8)
  assert_eq(n, 12)
  assert_eq(data.length(), 84 + 50 * 12)
  let dir = @topology.make_temp_dir()
  assert_eq(
    failure(() => @exporters.export_stl(box, dir + "/missing/box.stl")),
    "FileNotFoundError: \{dir}/missing",
  )
  @topology.write_file(dir + "/not-a-directory", b"")
  assert_eq(
    failure(() => @exporters.export_stl(box, dir + "/not-a-directory/box.stl")),
    "FileNotFoundError: \{dir}/not-a-directory",
  )
  assert_true(@exporters.export_stl(box, file, ascii_format=true))
  assert_eq(count(text_of(file), "facet normal"), 12)
}

///|
test "export_obj: a box without texture coordinates (include_uvs=false)" {
  let file = tmp("box.obj")
  assert_true(
    @exporters.export_obj(
      @topology.Solid::make_box(1, 1, 1),
      file,
      include_uvs=false,
    ),
  )
  let lines = text_of(file).split("\n").map(l => l.to_string()).to_array()
  assert_eq(lines[0], "# Wavefront OBJ exported by build123d")
  let vs = lines.filter(l => l.has_prefix("v "))
  let fs = lines.filter(l => l.has_prefix("f "))
  assert_eq(vs.length(), 24)
  assert_eq(fs.length(), 12)
  assert_true(vs.contains("v 1 1 1"))
}
