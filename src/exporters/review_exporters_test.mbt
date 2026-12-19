// Regression tests for findings of the external library review
// (exporters-1 / exporters-2).

///|
/// The ASCII DXF as (group code, value) pairs.
fn dxf_pairs(text : String) -> Array[(String, String)] {
  let lines = text
    .split("\n")
    .map(l => l.trim(chars=" \r").to_owned())
    .collect()
  let out = []
  let mut i = 0
  while i + 1 < lines.length() {
    out.push((lines[i], lines[i + 1]))
    i += 2
  }
  out
}

///|
test "ExportDXF: a periodic rational spline: as many weights as poles" {
  let poles = [v(0, 0, 0), v(10, 0, 0), v(10, 10, 0), v(0, 10, 0)]
  let edge = @topology.Edge::make_bspline(
    poles,
    [0.0, 1.0, 2.0, 3.0, 4.0],
    2,
    weights=[1.0, 2.0, 1.0, 2.0],
    periodic=true,
  )
  let dxf = @exporters.ExportDXF::new()
  dxf.add_shape(edge) |> ignore
  let pairs = dxf_pairs(dxf.to_dxf())
  let at = pairs.search_by(p => p == ("0", "SPLINE")).unwrap()
  let mut n_poles = -1
  let mut n_weights = 0
  let mut rational = false
  for p in pairs[at + 1:] {
    match p {
      ("0", _) => break
      ("70", f) => rational = (@string.parse_int(f) & 4) != 0
      ("73", n) => n_poles = @string.parse_int(n)
      ("41", _) => n_weights += 1
      _ => ()
    }
  }
  // to_splines approximates it by a non-rational cubic, so the padded
  // weights path is not reached; the counts must agree either way
  assert_true(n_poles > 0)
  if rational {
    assert_eq(n_weights, n_poles)
  } else {
    assert_eq(n_weights, 0)
  }
}

///|
test "ExportDXF: micrometres are metric in $MEASUREMENT; VPORT corners are 2D" {
  let check = fn(unit : @enums.MeasureUnit, expected : String) raise {
    let dxf = @exporters.ExportDXF::new(unit~)
    dxf.add_shape(@topology.Edge::make_line(v(0, 0, 0), v(1, 0, 0))) |> ignore
    let pairs = dxf_pairs(dxf.to_dxf())
    let at = pairs.search_by(p => p == ("9", "$MEASUREMENT")).unwrap()
    assert_eq(pairs[at + 1], ("70", expected))
    // VPORT *Active: 10/20 and 11/21 without 30/31
    let vp = pairs.search_by(p => p == ("2", "*Active")).unwrap()
    let rec = []
    for p in pairs[vp + 1:] {
      if p.0 == "0" {
        break
      }
      rec.push(p.0)
    }
    assert_true(rec.contains("10") && rec.contains("21"))
    assert_false(rec.contains("30") || rec.contains("31"))
  }
  check(MC, "1")
  check(MM, "1")
  check(IN, "0")
  check(FT, "0")
}

///|
test "ExportDXF: layer lookups ignore case, as add_layer does" {
  let dxf = @exporters.ExportDXF::new()
  dxf.add_layer("Walls", color=@geometry.Color::new(1, 0, 0)) |> ignore
  assert_eq(dxf.layer_color("walls").0, Some(0xFF0000))
  assert_eq(dxf.layer_color_index("WALLS"), 7)
}

///|
test "shape_to_html: a div_id holding $data is not expanded" {
  let html = @exporters.shape_to_html(
    @topology.Solid::make_box(1, 1, 1),
    div_id="x$data",
  )
  assert_true(html.has_prefix("<div id=x$data></div>"))
  assert_true(html.contains("const div_id = \"x$data\";"))
}

///|
test "export_step_assembly: a unit that is not a length is a ValueError" {
  let msg = failure(() => {
    @exporters.export_step(
      @topology.Solid::make_box(1, 1, 1),
      tmp("unit.step"),
      unit=@enums.MeasureUnit::KG,
    )
  })
  assert_false(msg.has_prefix("RuntimeError"))
  assert_true(msg.contains("is not a length"))
}

///|
test "export_gltf: a coloured node keeps its own material next to a PBR one" {
  let red = @topology.Solid::make_box(1, 1, 1)
  red.set_label("red")
  red.set_color(Some(@geometry.Color::new(1, 0, 0)))
  let brass = @topology.Solid::make_box(
    1,
    1,
    1,
    plane=@geometry.Plane::xy().offset(5),
  )
  brass.set_label("brass")
  brass.set_material(Some(@bd_materials.brass()))
  let assembly = @topology.Assembly::new(
    [@topology.Assembly::leaf(red), @topology.Assembly::leaf(brass)],
    label="assembly",
  )
  let file = tmp("mixed.gltf")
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
  let by_node : Map[String, Json] = Map([])
  for node in nodes {
    guard node is { "name": String(name), "mesh": Number(mesh, ..), .. } else {
      continue
    }
    guard meshes[mesh.to_int()]
      is { "primitives": [{ "material": Number(m, ..), .. }, ..], .. } else {
      continue
    }
    by_node.set(name, materials[m.to_int()])
  }
  assert_true(by_node.get("brass") is Some({ "name": "brass", .. }))
  guard by_node.get("red")
    is Some(
      {
        "pbrMetallicRoughness": {
          "baseColorFactor": [Number(r, ..), Number(g, ..), ..],
          ..
        },
        ..
      } as red_material,
    ) else {
    fail("no material for red: \{by_node.get("red")}")
  }
  assert_false(red_material is { "name": "brass", .. })
  assert_true(r > 0.9 && g < 0.1)
}

///|
test "export_gltf: instances of one shape keep their own materials" {
  let base = @topology.Solid::make_box(1, 1, 1)
  let a = base.located(@geometry.Location::pos(x=0))
  a.set_label("a")
  a.set_material(Some(@bd_materials.brass()))
  let b = base.located(@geometry.Location::pos(x=5))
  b.set_label("b")
  let assembly = @topology.Assembly::new(
    [@topology.Assembly::leaf(a), @topology.Assembly::leaf(b)],
    label="assembly",
  )
  let file = tmp("instances.gltf")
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
  let names : Map[String, String] = Map([])
  for node in nodes {
    guard node is { "name": String(name), "mesh": Number(mesh, ..), .. } else {
      continue
    }
    guard meshes[mesh.to_int()]
      is { "primitives": [{ "material": Number(m, ..), .. }, ..], .. } else {
      continue
    }
    let material = match materials[m.to_int()] {
      { "name": String(s), .. } => s
      _ => ""
    }
    names.set(name, material)
  }
  assert_eq(names.get("a"), Some("brass"))
  assert_true(names.get("b") is Some(n) && n != "brass")
}
