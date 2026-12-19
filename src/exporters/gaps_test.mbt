// build123d tests/test_exporters3d.py (TestTessellateWithUVs, TestExportObj,
// TestExportGltfUVs), tests/test_exporters.py (DXF versions and the binary
// format) and the hidden-line view of a box with a hole
// (tests/test_direct_api/test_shape.py test_view).

///|
fn uv_in_unit_square(uvs : Array[(Double, Double)]) -> Bool {
  uvs
  .iter()
  .all(uv => {
    uv.0 >= -1.0e-9 &&
    uv.0 <= 1.0 + 1.0e-9 &&
    uv.1 >= -1.0e-9 &&
    uv.1 <= 1.0 + 1.0e-9
  })
}

///|
fn obj_lines(text : String) -> Array[String] {
  text.split("\n").map(l => l.to_owned()).to_array()
}

///|
test "tessellate_with_uvs: empty shape" {
  inspect(
    failure(() => {
      @topology.Compound::new(([] : Array[&@topology.AnyShape])).tessellate_with_uvs(
        0.1,
      )
    }),
    content="Cannot tessellate an empty shape",
  )
}

///|
test "tessellate_with_uvs: box" {
  // test_box_basic
  let box = @topology.Solid::make_box(10, 20, 30)
  let (verts, tris, normals, uvs) = box.tessellate_with_uvs(0.1)
  assert_eq(verts.length(), normals.length())
  assert_eq(verts.length(), uvs.length())
  assert_true(tris.length() > 0)
  // a box is 6 quads: 4 vertices and 2 triangles each
  assert_eq(verts.length(), 24)
  assert_eq(tris.length(), 12)
  // the normals point out of the faces
  for i, p in verts {
    let n = normals[i]
    assert_true(near(n.length(), 1.0))
    let out = p - box.center()
    assert_true(n.dot(out) > 0.0)
  }
  // test_atlas_packed_uvs_in_range / test_no_atlas_uvs_in_range
  assert_true(uv_in_unit_square(uvs))
  let (_, _, _, per_face) = box.tessellate_with_uvs(0.1, atlas_packing=false)
  assert_true(uv_in_unit_square(per_face))
  // without packing each face spans [0, 1] on its own: every corner of the
  // unit square appears once per face
  inspect(per_face.filter(uv => uv == (0.0, 0.0)).length(), content="6")
  inspect(per_face.filter(uv => uv == (1.0, 1.0)).length(), content="6")
  // test_triangle_indices_valid
  let (verts, tris, _, _) = @topology.Solid::make_box(5, 5, 5).tessellate_with_uvs(
    0.1,
  )
  for t in tris {
    assert_true(t.0 >= 0 && t.1 >= 0 && t.2 >= 0)
    assert_true(
      t.0 < verts.length() && t.1 < verts.length() && t.2 < verts.length(),
    )
  }
}

///|
test "tessellate_with_uvs: atlas keeps aspect ratios" {
  // each box face's island is its arc lengths scaled into the atlas: the
  // 20 x 30 faces are 2/3 as wide as tall (or 3/2)
  let box = @topology.Solid::make_box(10, 20, 30)
  let (verts, tris, _, uvs) = box.tessellate_with_uvs(0.1)
  let (_, _, _, per_face) = box.tessellate_with_uvs(0.1, atlas_packing=false)
  // the packed extent is normalized by its larger side: 1 on one axis
  let max_u = uvs.fold(init=0.0, (m, uv) => m.max(uv.0))
  let max_v = uvs.fold(init=0.0, (m, uv) => m.max(uv.1))
  assert_true(near(max_u.max(max_v), 1.0))
  // the faces are 4 vertices each, in order
  for f in 0..<6 {
    let mut u0 = 1.0e9
    let mut u1 = -1.0e9
    let mut v0 = 1.0e9
    let mut v1 = -1.0e9
    for k in (4 * f)..<(4 * f + 4) {
      u0 = u0.min(uvs[k].0)
      u1 = u1.max(uvs[k].0)
      v0 = v0.min(uvs[k].1)
      v1 = v1.max(uvs[k].1)
      // packing is an affine map of the per-face uvs
      assert_true(per_face[k].0 >= -1.0e-9 && per_face[k].0 <= 1.0 + 1.0e-9)
    }
    let corners = verts[4 * f:4 * f + 4].to_owned()
    let extent = fn(get : (@geometry.Vector) -> Double) {
      corners.fold(init=-1.0e9, (m, p) => m.max(get(p))) -
      corners.fold(init=1.0e9, (m, p) => m.min(get(p)))
    }
    let sides = [extent(p => p.x), extent(p => p.y), extent(p => p.z)].filter(s => {
      s > 1.0e-9
    })
    let ratio = (u1 - u0) / (v1 - v0)
    assert_true(
      near(ratio, sides[0] / sides[1], tol=1.0e-6) ||
      near(ratio, sides[1] / sides[0], tol=1.0e-6),
    )
  }
  ignore(tris)
}

///|
test "tessellate_with_uvs: atlas gutter" {
  // test_atlas_gutter
  let gutter = 0.05
  let (_, _, _, uvs) = @topology.Solid::make_box(10, 20, 30).tessellate_with_uvs(
    0.1,
    atlas_packing=true,
    atlas_gutter=gutter,
  )
  let min_u = uvs.fold(init=1.0, (m, uv) => m.min(uv.0))
  let min_v = uvs.fold(init=1.0, (m, uv) => m.min(uv.1))
  assert_true(min_u >= gutter - 1.0e-9)
  assert_true(min_v >= gutter - 1.0e-9)
  assert_true(uv_in_unit_square(uvs))
}

///|
test "tessellate_with_uvs: curved surfaces" {
  // test_cylinder
  let (verts, tris, _, uvs) = @topology.Solid::make_cylinder(10, 20).tessellate_with_uvs(
    0.1,
  )
  assert_eq(verts.length(), uvs.length())
  assert_true(tris.length() > 0)
  // test_sphere
  let (verts, _, normals, uvs) = @topology.Solid::make_sphere(15).tessellate_with_uvs(
    0.1,
  )
  assert_eq(verts.length(), uvs.length())
  assert_eq(verts.length(), normals.length())
  // test_cone_with_atlas
  let (verts, tris, _, uvs) = @topology.Solid::make_cone(10, 3, 15).tessellate_with_uvs(
    0.1,
  )
  assert_eq(verts.length(), uvs.length())
  assert_true(tris.length() > 0)
  assert_true(uv_in_unit_square(uvs))
}

///|
test "export_obj: box with texture coordinates" {
  // test_export_obj_box
  let file = tmp("test_box.obj")
  assert_true(
    @exporters.export_obj(@topology.Solid::make_box(10, 20, 30), file),
  )
  let lines = obj_lines(text_of(file))
  let v = lines.filter(l => l.has_prefix("v ")).length()
  let vt = lines.filter(l => l.has_prefix("vt ")).length()
  let vn = lines.filter(l => l.has_prefix("vn ")).length()
  let faces = lines.filter(l => l.has_prefix("f ")).length()
  assert_eq(v, vt)
  assert_eq(v, vn)
  assert_true(faces > 0)
  assert_true(lines.contains("f 1/1/1 2/2/2 3/3/3") || faces == 12)
}

///|
test "export_obj: indices valid" {
  // test_export_obj_indices_valid
  let file = tmp("test_cyl.obj")
  assert_true(
    @exporters.export_obj(@topology.Solid::make_cylinder(5, 15), file),
  )
  let lines = obj_lines(text_of(file))
  let nv = lines.filter(l => l.has_prefix("v ")).length()
  for line in lines {
    if !line.has_prefix("f ") {
      continue
    }
    let parts = line.trim().split(" ").map(p => p.to_owned()).to_array()
    for part in parts[1:] {
      let ids = []
      for x in part.split("/") {
        ids.push(@string.parse_int(x.to_owned()))
      }
      assert_eq(ids.length(), 3)
      assert_true(ids[0] >= 1 && ids[0] <= nv)
      assert_true(ids[1] >= 1 && ids[1] <= nv)
    }
  }
}

///|
test "export_obj: options" {
  // test_export_obj_no_atlas
  let file = tmp("test_no_atlas.obj")
  assert_true(
    @exporters.export_obj(
      @topology.Solid::make_box(5, 5, 5),
      file,
      atlas_packing=false,
    ),
  )
  assert_true(text_of(file).length() > 0)
  // test_export_obj_without_uvs
  let text = @exporters.obj_text(
    @topology.Solid::make_box(5, 5, 5),
    include_uvs=false,
  )
  let lines = obj_lines(text)
  assert_eq(lines.filter(l => l.has_prefix("vt ")).length(), 0)
  assert_eq(lines.filter(l => l.has_prefix("vn ")).length(), 0)
  let face_lines = lines.filter(l => l.has_prefix("f "))
  assert_true(face_lines.length() > 0)
  assert_true(face_lines.iter().all(l => !l.contains("/")))
  // test_export_obj_to_bytesio
  let lines = obj_lines(
    @exporters.obj_text(@topology.Solid::make_box(10, 20, 30)),
  )
  let v_count = lines.filter(l => l.has_prefix("v ")).length()
  assert_true(v_count > 0)
  assert_eq(v_count, lines.filter(l => l.has_prefix("vt ")).length())
  // test_export_obj_atlas_gutter
  let gutter = 0.05
  let lines = obj_lines(
    @exporters.obj_text(
      @topology.Solid::make_box(10, 20, 30),
      atlas_gutter=gutter,
    ),
  )
  let uvs = []
  for l in lines.filter(l => l.has_prefix("vt ")) {
    let p = l.split(" ").map(x => x.to_owned()).to_array()
    uvs.push((@string.parse_double(p[1]), @string.parse_double(p[2])))
  }
  assert_true(uvs.iter().all(uv => uv.0 >= gutter - 1.0e-9))
  assert_true(uvs.iter().all(uv => uv.1 >= gutter - 1.0e-9))
}

///|
test "export_gltf: texture coordinates" {
  // test_gltf_with_uvs_has_texcoord
  let file = tmp("test_uvs.gltf")
  assert_true(
    @exporters.export_gltf(@topology.Solid::make_box(10, 20, 30), file),
  )
  assert_true(text_of(file).contains("TEXCOORD_0"))
}

///|
test "ExportDXF: versions" {
  let sketch = @topology.Face::make_rect(10, 5)
  let header = fn(version : @exporters.DxfVersion) -> String raise {
    let dxf = @exporters.ExportDXF::new(version~)
    dxf.add_shape(sketch) |> ignore
    dxf.to_dxf()
  }
  // build123d's default, ezdxf's DXF2013, as in tests/dxf/test-sketch.dxf
  let r2013 = header(R2013)
  assert_true(
    r2013.has_prefix("  0\nSECTION\n  2\nHEADER\n  9\n$ACADVER\n  1\nAC1027\n"),
  )
  assert_true(r2013.contains("  9\n$REQUIREDVERSIONS\n160\n0\n"))
  // the block records of test-sketch.dxf
  assert_true(
    r2013.contains(
      "100\nAcDbBlockTableRecord\n  2\n*Model_Space\n 70\n0\n280\n1\n281\n0\n",
    ),
  )
  for
    case in [
      (@exporters.DxfVersion::R2000, "AC1015"),
      (R2004, "AC1018"),
      (R2007, "AC1021"),
      (R2010, "AC1024"),
      (R2018, "AC1032"),
    ] {
    let text = header(case.0)
    assert_true(text.contains("$ACADVER\n  1\n" + case.1 + "\n"))
    assert_eq(text.contains("$REQUIREDVERSIONS"), case.0 >= R2013)
    assert_eq(text.contains("*Model_Space\n 70\n0\n280\n1\n"), case.0 >= R2007)
    inspect(count(text, "  0\nLINE\n"), content="4")
  }
  inspect(
    failure(() => @exporters.ExportDXF::new(version=R12)),
    content="DXF R12 (AC1009) isn't supported: use R2000 or later",
  )
}

///|
test "ExportDXF: colour before R2004 is the nearest colour index" {
  // test_dxf_color_like_before_r2004_uses_nearest_aci
  let dxf = @exporters.ExportDXF::new(version=R2000, color=red())
  dxf.add_layer("blue", color=@geometry.Color::from_code(0x0000FF)) |> ignore
  dxf.add_layer("black", color=@geometry.Color::new(0, 0, 0)) |> ignore
  inspect(dxf.layer_color_index("0"), content="1")
  inspect(dxf.layer_color_index("blue"), content="5")
  inspect(dxf.layer_color_index("black"), content="250")
  // no true colour
  inspect(dxf.layer_color("0"), content="(None, None)")
  assert_false(dxf.to_dxf().contains("\n420\n"))
  assert_true(dxf.to_dxf().contains("  2\nblack\n 70\n0\n 62\n250\n"))
  // from R2004 the colour is true colour and the index stays 7
  let dxf = @exporters.ExportDXF::new(version=R2004, color=red())
  inspect(dxf.layer_color_index("0"), content="7")
  inspect(dxf.layer_color("0"), content="(Some(16711680), None)")
}

///|
test "ExportDXF: text encoding" {
  let dxf = @exporters.ExportDXF::new(version=R2004)
  dxf.add_layer("é→") |> ignore
  // cp1252 holds é (0xE9); the arrow is escaped
  let bytes = dxf.to_bytes()
  let text = @utf8.decode_lossy(bytes)
  assert_true(text.contains("\\U+2192"))
  let mut found = false
  for i in 0..<(bytes.length() - 1) {
    if bytes[i] == b'\xe9' && bytes[i + 1] == b'\\' {
      found = true
    }
  }
  assert_true(found)
  // from R2007 the file is UTF-8
  let dxf = @exporters.ExportDXF::new(version=R2007)
  dxf.add_layer("é→") |> ignore
  assert_true(@utf8.decode_lossy(dxf.to_bytes()).contains("  2\né→\n"))
}

///|
test "ExportDXF: binary" {
  // test_dxf_in_memory_defaults_to_ascii / test_dxf_in_memory_can_write_binary
  let dxf = @exporters.ExportDXF::new()
  dxf.add_shape(@topology.Face::make_rect(10, 5)) |> ignore
  let ascii = dxf.to_bytes()
  assert_true(@utf8.decode_lossy(ascii).contains("SECTION"))
  assert_false(@utf8.decode_lossy(ascii).has_prefix("AutoCAD Binary DXF"))
  let file = tmp("binary.dxf")
  dxf.write(file, ascii_format=false)
  let binary = @topology.read_file(file)
  let sentinel = b"AutoCAD Binary DXF\r\n\x1a\x00"
  assert_eq(binary[0:sentinel.length()].to_owned(), sentinel)
  // the first tag: group code 0 (two bytes), "SECTION\0"
  let first = sentinel.length()
  assert_eq(binary[first:first + 10].to_owned(), b"\x00\x00SECTION\x00")
  // and the last, group code 0 then "EOF\0"
  let n = binary.length()
  assert_eq(binary[n - 6:n].to_owned(), b"\x00\x00EOF\x00")
  // an int16 group (70: 2 bytes) after $INSUNITS, a double (8 bytes) after
  // $LTSCALE
  let find = fn(needle : Bytes) -> Int32 {
    for i in 0..<(n - needle.length()) {
      if binary[i:i + needle.length()].to_owned() == needle {
        return i + needle.length()
      }
    }
    -1
  }
  let at = find(b"$INSUNITS\x00")
  assert_eq(binary[at:at + 4].to_owned(), b"\x46\x00\x04\x00")
  let at = find(b"$LTSCALE\x00")
  assert_eq(
    binary[at:at + 10].to_owned(),
    b"\x28\x00\x00\x00\x00\x00\x00\x00\xf0\x3f",
  )
}

///|
test "drawing_view: hidden contour edges" {
  // test_view: a box with a hole through it
  let box = @topology.Solid::make_box(10, 10, 10)
  let cyl = @topology.Solid::make_cylinder(2, 10)
  let hole = box.cut([cyl])
  let view = hole.drawing_view(v(-20, 20, 20))
  inspect(view.visible.length(), content="12")
  inspect(view.hidden.length(), content="5")
}
