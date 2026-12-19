// build123d's export_gltf post-processing: inject the PBR material of
// every node that has one (its own or its nearest ancestor's) into the
// written glTF / GLB, as threejs_materials' `inject_materials` does.
//
// Ported: the scalar material (baseColorFactor in linear space with opacity
// as alpha, metallic / roughness factors, alpha mode, double-sidedness,
// emissive factor) and the KHR material extensions (ior, transmission,
// volume, clearcoat, sheen, iridescence, anisotropy, specular, emissive
// strength, dispersion). Not ported: texture maps (the bundled images are
// not shipped) and the UV normalization that goes with them.

///|
fn num(x : Double) -> Json {
  Json::number(x)
}

///|
fn nums(xs : Array[Double]) -> Json {
  Json::array(xs.map(num))
}

///|
fn first3(xs : Array[Double]) -> Json {
  nums(xs.iter().take(3).collect())
}

///|
/// The glTF material for a PBR look (threejs_materials' `_GltfBuilder.
/// add_material` without textures) and the extensions it uses.
fn gltf_material(
  name : String,
  pbr : @bd_materials.PbrProperties,
) -> (Json, Array[String]) {
  let v = pbr.values
  let alpha = v.opacity.unwrap_or(1.0)
  let base_color = match v.color {
    Some(c) =>
      [
        @bd_materials.srgb_to_linear(c[0]),
        @bd_materials.srgb_to_linear(c[1]),
        @bd_materials.srgb_to_linear(c[2]),
        alpha,
      ]
    None => [1.0, 1.0, 1.0, alpha]
  }
  let pbr_mr : Map[String, Json] = Map([
    ("baseColorFactor", nums(base_color)),
    ("metallicFactor", num(v.metalness.unwrap_or(1.0))),
    ("roughnessFactor", num(v.roughness.unwrap_or(1.0))),
  ])
  let ext : Map[String, Json] = Map([])
  match v.ior {
    Some(ior) =>
      ext.set("KHR_materials_ior", Json::object(Map([("ior", num(ior))])))
    None => ()
  }
  match v.transmission {
    Some(t) if t > 0.0 =>
      ext.set(
        "KHR_materials_transmission",
        Json::object(Map([("transmissionFactor", num(t))])),
      )
    _ => ()
  }
  let volume : Map[String, Json] = Map([])
  match v.thickness {
    Some(t) if t > 0.0 => volume.set("thicknessFactor", num(t))
    _ => ()
  }
  match v.attenuation_color {
    Some(c) => volume.set("attenuationColor", first3(c))
    None => ()
  }
  match v.attenuation_distance {
    Some(d) => volume.set("attenuationDistance", num(d))
    None => ()
  }
  if volume.length() > 0 {
    ext.set("KHR_materials_volume", Json::object(volume))
  }
  match v.clearcoat {
    Some(c) if c > 0.0 => {
      let e : Map[String, Json] = Map([("clearcoatFactor", num(c))])
      match v.clearcoat_roughness {
        Some(r) => e.set("clearcoatRoughnessFactor", num(r))
        None => ()
      }
      ext.set("KHR_materials_clearcoat", Json::object(e))
    }
    _ => ()
  }
  match v.sheen {
    Some(s) if s > 0.0 => {
      let e : Map[String, Json] = Map([])
      match v.sheen_color {
        Some(c) => e.set("sheenColorFactor", first3(c))
        None => ()
      }
      match v.sheen_roughness {
        Some(r) => e.set("sheenRoughnessFactor", num(r))
        None => ()
      }
      ext.set("KHR_materials_sheen", Json::object(e))
    }
    _ => ()
  }
  match v.iridescence {
    Some(i) if i > 0.0 => {
      let e : Map[String, Json] = Map([("iridescenceFactor", num(i))])
      match v.iridescence_ior {
        Some(r) => e.set("iridescenceIor", num(r))
        None => ()
      }
      match v.iridescence_thickness_range {
        Some([lo, hi]) => {
          e.set("iridescenceThicknessMinimum", num(lo))
          e.set("iridescenceThicknessMaximum", num(hi))
        }
        _ => ()
      }
      ext.set("KHR_materials_iridescence", Json::object(e))
    }
    _ => ()
  }
  match v.anisotropy {
    Some(a) if a > 0.0 => {
      let e : Map[String, Json] = Map([("anisotropyStrength", num(a))])
      match v.anisotropy_rotation {
        Some(r) => e.set("anisotropyRotation", num(r))
        None => ()
      }
      ext.set("KHR_materials_anisotropy", Json::object(e))
    }
    _ => ()
  }
  if v.specular_intensity is Some(_) || v.specular_color is Some(_) {
    let e : Map[String, Json] = Map([])
    match v.specular_intensity {
      Some(s) => e.set("specularFactor", num(s))
      None => ()
    }
    match v.specular_color {
      Some(c) => e.set("specularColorFactor", first3(c))
      None => ()
    }
    ext.set("KHR_materials_specular", Json::object(e))
  }
  match v.emissive_intensity {
    Some(s) if s != 1.0 =>
      ext.set(
        "KHR_materials_emissive_strength",
        Json::object(Map([("emissiveStrength", num(s))])),
      )
    _ => ()
  }
  match v.dispersion {
    Some(d) if d > 0.0 => {
      ext.set(
        "KHR_materials_dispersion",
        Json::object(Map([("dispersion", num(d))])),
      )
      if !ext.contains("KHR_materials_volume") {
        ext.set(
          "KHR_materials_volume",
          Json::object(Map([("thicknessFactor", num(0.0))])),
        )
      }
    }
    _ => ()
  }
  let m : Map[String, Json] = Map([
    ("name", Json::string(name)),
    ("pbrMetallicRoughness", Json::object(pbr_mr)),
  ])
  let emissive = match v.emissive {
    Some(c) => first3(c)
    None => nums([0.0, 0.0, 0.0])
  }
  m.set("emissiveFactor", emissive)
  match v.alpha_test {
    Some(cutoff) => {
      m.set("alphaMode", Json::string("MASK"))
      m.set("alphaCutoff", num(cutoff))
    }
    None =>
      m.set(
        "alphaMode",
        Json::string(
          if v.transparent == Some(true) {
            "BLEND"
          } else {
            "OPAQUE"
          },
        ),
      )
  }
  m.set("doubleSided", Json::boolean(v.side == Some(2)))
  if ext.length() > 0 {
    m.set("extensions", Json::object(ext))
  }
  (Json::object(m), ext.keys().collect())
}

///|
/// Put the PBR materials of `node_materials` (glTF node index -> material)
/// into a glTF document (`inject_materials`): one glTF material per distinct
/// FinishedMaterial, and the mesh primitives of each node pointed at its
/// material. The new materials take the lowest material indices that no
/// other primitive still uses (OCCT's materials of nodes without a PBR
/// material are kept), and a mesh shared with a node that wants another
/// material is copied for the node first.
fn inject_into_document(
  gltf : Json,
  node_materials : Map[Int32, @bd_materials.FinishedMaterial],
) -> Unit raise {
  guard gltf is Object(doc) else { return }
  guard doc.get("nodes") is Some(Array(nodes)) else { return }
  let meshes = match doc.get("meshes") {
    Some(Array(m)) => m
    _ => []
  }
  let mesh_of = fn(node : Json) -> Int32? {
    guard node is Object(n) && n.get("mesh") is Some(Number(m, ..)) else {
      return None
    }
    let m = m.to_int()
    if m >= 0 && m < meshes.length() {
      Some(m)
    } else {
      None
    }
  }
  // each node's distinct-material index (-1: none)
  let distinct : Array[@bd_materials.FinishedMaterial] = []
  let wanted = Array::make(nodes.length(), -1)
  for i, node in nodes {
    guard node_materials.get(i) is Some(fm) && mesh_of(node) is Some(_) else {
      continue
    }
    let mut index = distinct.length()
    for k, seen in distinct {
      if physical_equal(seen, fm) {
        index = k
        break
      }
    }
    if index == distinct.length() {
      distinct.push(fm)
    }
    wanted[i] = index
  }
  if distinct.is_empty() {
    return
  }
  // the material each mesh's users want, -2 when they disagree
  let mesh_wants : Map[Int32, Int32] = Map([])
  for i, node in nodes {
    guard mesh_of(node) is Some(m) else { continue }
    match mesh_wants.get(m) {
      None => mesh_wants.set(m, wanted[i])
      Some(w) if w != wanted[i] => mesh_wants.set(m, -2)
      _ => ()
    }
  }
  // mesh index -> distinct material, copying shared meshes as needed
  let retarget : Map[Int32, Int32] = Map([])
  let copies : Map[String, Int32] = Map([])
  for i, node in nodes {
    guard wanted[i] >= 0 && mesh_of(node) is Some(m) && node is Object(n) else {
      continue
    }
    if mesh_wants.get(m) == Some(wanted[i]) {
      retarget.set(m, wanted[i])
      continue
    }
    let key = "\{m}:\{wanted[i]}"
    let copy = match copies.get(key) {
      Some(c) => c
      None => {
        meshes.push(@json.parse(meshes[m].stringify()))
        let c = meshes.length() - 1
        copies.set(key, c)
        retarget.set(c, wanted[i])
        c
      }
    }
    n.set("mesh", num(copy.to_double()))
  }
  // material indices still used by the primitives left alone
  let in_use : Map[Int32, Bool] = Map([])
  for m, mesh in meshes {
    guard !retarget.contains(m) &&
      mesh is Object(mesh) &&
      mesh.get("primitives") is Some(Array(prims)) else {
      continue
    }
    for prim in prims {
      if prim is Object(p) && p.get("material") is Some(Number(x, ..)) {
        in_use.set(x.to_int(), true)
      }
    }
  }
  let slots = []
  let mut next = 0
  for _ in distinct {
    while in_use.contains(next) {
      next += 1
    }
    slots.push(next)
    next += 1
  }
  for m, k in retarget {
    guard meshes[m] is Object(mesh) &&
      mesh.get("primitives") is Some(Array(prims)) else {
      continue
    }
    for prim in prims {
      if prim is Object(p) {
        p.set("material", num(slots[k].to_double()))
      }
    }
  }
  let materials = match doc.get("materials") {
    Some(Array(m)) => m
    _ => {
      let m : Array[Json] = []
      doc.set("materials", Json::array(m))
      m
    }
  }
  let used : Map[String, Bool] = Map([])
  match doc.get("extensionsUsed") {
    Some(Array(names)) =>
      for name in names {
        match name {
          String(s) => used.set(s, true)
          _ => ()
        }
      }
    _ => ()
  }
  let names : Map[String, Bool] = Map([])
  for k, fm in distinct {
    let pbr = fm.pbr()
    let mut name = if pbr.name != "" { pbr.name } else { "mat_\{k}" }
    if names.contains(name) {
      name = "\{name}_\{k}"
    }
    names.set(name, true)
    let (material, extensions) = gltf_material(name, pbr)
    let slot = slots[k]
    while materials.length() <= slot {
      materials.push(Json::object(Map([])))
    }
    materials[slot] = material
    for e in extensions {
      used.set(e, true)
    }
  }
  if used.length() > 0 {
    let sorted = used.keys().collect()
    sorted.sort()
    doc.set("extensionsUsed", Json::array(sorted.map(Json::string)))
  }
}

///|
fn le32(b : Bytes, at : Int32) -> Int32 {
  b[at].to_int() |
  (b[at + 1].to_int() << 8) |
  (b[at + 2].to_int() << 16) |
  (b[at + 3].to_int() << 24)
}

///|
fn push_le32(buf : @buffer.Buffer, x : Int32) -> Unit {
  buf.write_byte((x & 0xff).to_byte())
  buf.write_byte(((x >> 8) & 0xff).to_byte())
  buf.write_byte(((x >> 16) & 0xff).to_byte())
  buf.write_byte(((x >> 24) & 0xff).to_byte())
}

///|
/// Rewrite the material data of an exported glTF (.gltf JSON) or GLB file
/// for the nodes of `root` that have a material (build123d's export_gltf
/// post-processing). glTF node `i` is pre-order node `i`, as in build123d.
fn inject_node_materials(
  root : @topology.Assembly,
  file_path : String,
  binary : Bool,
) -> Unit raise {
  let node_materials : Map[Int32, @bd_materials.FinishedMaterial] = Map([])
  for i, m in root.node_materials() {
    match m {
      Some(fm) => node_materials.set(i, fm)
      None => ()
    }
  }
  if node_materials.is_empty() {
    return
  }
  let raw = @topology.read_file(file_path)
  if !binary {
    let gltf = @json.parse(@utf8.decode_lossy(raw))
    inject_into_document(gltf, node_materials)
    @topology.write_file(file_path, @utf8.encode(gltf.stringify()))
    return
  }
  // GLB: 12-byte header, the JSON chunk, then the binary chunk(s) unchanged
  if raw.length() < 20 || le32(raw, 16) != 0x4E4F534A {
    return
  }
  let json_len = le32(raw, 12)
  if json_len < 0 || json_len > raw.length() - 20 {
    return
  }
  let gltf = @json.parse(@utf8.decode_lossy(raw[20:20 + json_len]))
  inject_into_document(gltf, node_materials)
  let text = @utf8.encode(gltf.stringify())
  let padded = (text.length() + 3) / 4 * 4
  let rest = raw[20 + json_len:]
  let total = 12 + 8 + padded + rest.length()
  let buf = @buffer.Buffer(capacity=total)
  for i in 0..<8 {
    buf.write_byte(raw[i])
  }
  push_le32(buf, total)
  push_le32(buf, padded)
  push_le32(buf, 0x4E4F534A)
  buf.write_bytesview(text)
  for _ in text.length()..<padded {
    buf.write_byte(b' ')
  }
  buf.write_bytesview(rest)
  @topology.write_file(file_path, buf.to_bytes())
}
