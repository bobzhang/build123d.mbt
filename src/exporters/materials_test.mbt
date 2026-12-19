// Ported from build123d tests/test_materials.py (TestMaterialGltfExport):
// the PBR material of a node is written into the exported glTF / GLB.

///|
/// The sRGB to linear transfer function, spelled out rather than imported
/// so the test cross-checks the exporter's conversion.
fn srgb_to_linear(c : Double) -> Double {
  if c <= 0.04045 {
    c / 12.92
  } else {
    @math.pow((c + 0.055) / 1.055, 2.4)
  }
}

///|
fn brass_box_labeled() -> @topology.Solid raise {
  let box = @topology.Solid::make_box(10, 20, 30)
  box.set_material(Some(@bd_materials.brass()))
  box.set_label("brass_box")
  box
}

///|
fn number(j : Json?) -> Double {
  match j {
    Some(Number(x, ..)) => x
    _ => -1.0e300
  }
}

///|
/// The JSON chunk of a GLB file.
fn glb_json(path : String) -> Json raise {
  let raw = @topology.read_file(path)
  let json_len = raw[12].to_int() |
    (raw[13].to_int() << 8) |
    (raw[14].to_int() << 16) |
    (raw[15].to_int() << 24)
  assert_eq(json_len % 4, 0)
  // the declared total length is the file length
  let total = raw[8].to_int() |
    (raw[9].to_int() << 8) |
    (raw[10].to_int() << 16) |
    (raw[11].to_int() << 24)
  assert_eq(total, raw.length())
  @json.parse(@utf8.decode_lossy(raw[20:20 + json_len]))
}

///|
fn check_brass_material(gltf : Json) -> Unit raise {
  guard gltf
    is {
      "nodes": [{ "name": String(node), "mesh": Number(mesh, ..), .. }, ..],
      "meshes": meshes,
      "materials": [{ "pbrMetallicRoughness": Object(pbr), .. } as first, ..],
      ..
    } else {
    fail("unexpected glTF: \{gltf.stringify()}")
  }
  assert_eq(node, "brass_box")
  let look = @bd_materials.brass().pbr()
  assert_true(
    (number(pbr.get("metallicFactor")) - look.values.metalness.unwrap()).abs() <
    1.0e-6,
  )
  assert_true(
    (number(pbr.get("roughnessFactor")) - look.values.roughness.unwrap()).abs() <
    1.0e-6,
  )
  guard pbr.get("baseColorFactor") is Some(Array(base)) else {
    fail("no baseColorFactor")
  }
  assert_eq(base.length(), 4)
  let color = look.values.color.unwrap()
  for i in 0..<3 {
    assert_true(
      (number(Some(base[i])) - srgb_to_linear(color[i])).abs() < 1.0e-12,
    )
  }
  assert_true((number(Some(base[3])) - 1.0).abs() < 1.0e-12)
  // the brass look's specular extension, and the node's primitives use it
  guard first is { "name": String(name), "extensions": Object(ext), .. } else {
    fail("no material name / extensions")
  }
  assert_eq(name, "brass")
  assert_true(ext.contains("KHR_materials_specular"))
  guard gltf is { "extensionsUsed": Array(used), .. } else {
    fail("no extensionsUsed")
  }
  assert_true(used.contains(Json::string("KHR_materials_specular")))
  guard meshes is Array(meshes) &&
    meshes[mesh.to_int()]
    is { "primitives": [{ "material": Number(m, ..), .. }, ..], .. } else {
    fail("no primitive material")
  }
  assert_eq(m, 0.0)
}

///|
test "export_gltf writes the node's PBR material into the JSON" {
  let dir = @topology.make_temp_dir()
  let file = dir + "/brass.gltf"
  assert_true(@exporters.export_gltf(brass_box_labeled(), file))
  assert_true(@topology.path_exists(dir + "/brass.bin"))
  check_brass_material(@json.parse(text_of(file)))
}

///|
test "export_gltf writes the node's PBR material into the GLB" {
  let file = tmp("brass.glb")
  assert_true(@exporters.export_gltf(brass_box_labeled(), file, binary=true))
  check_brass_material(glb_json(file))
}

///|
test "an assembly's children inherit its material in the glTF" {
  let plain = @topology.Solid::make_box(1, 1, 1)
  plain.set_label("plain")
  let pane = @topology.Solid::make_box(
    1,
    1,
    1,
    plane=@geometry.Plane::xy().offset(5),
  )
  pane.set_label("pane")
  pane.set_material(Some(@bd_materials.pc(thickness_mm=4)))
  let assembly = @topology.Assembly::new(
    [@topology.Assembly::leaf(plain), @topology.Assembly::leaf(pane)],
    label="assembly",
  )
  assembly.set_material(Some(@bd_materials.walnut()))
  let file = tmp("assembly.gltf")
  assert_true(@exporters.export_gltf_assembly(assembly, file))
  let gltf = @json.parse(text_of(file))
  guard gltf
    is {
      "nodes": Array(nodes),
      "meshes": Array(meshes),
      "materials": Array(materials),
      ..
    } else {
    fail("unexpected glTF")
  }
  // node -> name of the material its mesh uses
  let by_node : Map[String, String] = Map([])
  for node in nodes {
    guard node is { "name": String(name), "mesh": Number(mesh, ..), .. } else {
      continue
    }
    guard meshes[mesh.to_int()]
      is { "primitives": [{ "material": Number(m, ..), .. }, ..], .. } else {
      continue
    }
    guard materials[m.to_int()] is { "name": String(material), .. } else {
      continue
    }
    by_node.set(name, material)
  }
  assert_eq(by_node.get("plain"), Some("walnut"))
  assert_eq(by_node.get("pane"), Some("acrylic"))
  // the transmissive pane: transmission, ior and volume extensions
  let acrylic = materials
    .iter()
    .find_first(m => m is { "name": "acrylic", .. })
    .unwrap()
  guard acrylic is { "extensions": Object(ext), .. } else {
    fail("no extensions")
  }
  guard ext.get("KHR_materials_transmission")
    is Some({ "transmissionFactor": Number(t, ..), .. }) else {
    fail("no transmission")
  }
  assert_eq(t, 1.0)
  guard ext.get("KHR_materials_volume")
    is Some({ "thicknessFactor": Number(th, ..), .. }) else {
    fail("no volume")
  }
  assert_eq(th, 4.0)
  assert_true(ext.contains("KHR_materials_ior"))
  assert_true(ext.contains("KHR_materials_dispersion"))
}

///|
test "export_gltf without materials leaves the file as written" {
  let file = tmp("plain.gltf")
  let box = @topology.Solid::make_box(1, 1, 1)
  box.set_label("plain")
  assert_true(@exporters.export_gltf(box, file))
  let gltf = @json.parse(text_of(file))
  assert_true(gltf is { "nodes": [{ "name": "plain", .. }, ..], .. })
  guard gltf is { "materials": Array(materials), .. } else { return }
  for m in materials {
    assert_true(!(m is { "extensions": _, .. }))
  }
}
