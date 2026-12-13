// build123d's Mesher (mesher.py): 3MF and STL mesh files. build123d goes
// through the 3MF Consortium's lib3mf; here the 3MF package (a zip of XML
// parts) and binary STL are written and read directly.
//
// API differences: `add_shape` takes one shape, `add_shapes` several and
// `add_assembly` an Assembly (its children placed by its location); warnings
// are collected in `warnings()`; `library_version` is this writer's; UUIDs
// that are not given are generated (not random); `add_code_to_metadata` takes
// the file name and source text, there being no caller frame to read.

///|
priv struct MeshObject {
  name : String
  part_number : String
  mesh_type : @enums.MeshType
  uuid : String
  vertices : Array[(Float, Float, Float)]
  triangles : Array[(Int32, Int32, Int32)]
  color : @geometry.Color?
}

///|
priv struct MetaData {
  name_space : String
  name : String
  value : String
  type_ : String
  must_preserve : Bool
}

///|
/// 3MF and STL export and import (build123d `Mesher`).
pub struct Mesher {
  priv mut unit : @enums.MeasureUnit
  priv meshes : Array[MeshObject]
  priv metadata : Array[MetaData]
  priv warnings : Array[String]
}

///|
pub fn Mesher::new(unit~ : @enums.MeasureUnit = MM) -> Mesher {
  { unit, meshes: [], metadata: [], warnings: [], }
}

///|
/// Unit used in the model.
pub fn Mesher::model_unit(self : Mesher) -> @enums.MeasureUnit {
  self.unit
}

///|
/// Number of triangles in each of the model's meshes.
pub fn Mesher::triangle_counts(self : Mesher) -> Array[Int32] {
  self.meshes.map(m => m.triangles.length())
}

///|
/// Number of vertices in each of the model's meshes.
pub fn Mesher::vertex_counts(self : Mesher) -> Array[Int32] {
  self.meshes.map(m => m.vertices.length())
}

///|
/// Number of meshes in the model.
pub fn Mesher::mesh_count(self : Mesher) -> Int32 {
  self.meshes.length()
}

///|
/// Version of the 3MF writer (build123d gives lib3mf's).
pub fn Mesher::library_version(self : Mesher) -> String {
  ignore(self)
  "2.3.1"
}

///|
/// The warnings of `add_shape` and `read` so far.
pub fn Mesher::warnings(self : Mesher) -> Array[String] {
  self.warnings.copy()
}

///|
/// The vertices of each mesh (as the 3MF file stores them, single precision).
pub fn Mesher::mesh_vertices(self : Mesher) -> Array[Array[@geometry.Vector]] {
  self.meshes.map(m => {
    m.vertices.map(p => {
      @geometry.Vector::new(p.0.to_double(), p.1.to_double(), p.2.to_double())
    })
  })
}

///|
/// Add model metadata (build123d `Mesher.add_meta_data`).
pub fn Mesher::add_meta_data(
  self : Mesher,
  name_space : String,
  name : String,
  value : String,
  metadata_type : String,
  must_preserve : Bool,
) -> Unit {
  self.metadata.push({
    name_space,
    name,
    value,
    type_: metadata_type,
    must_preserve,
  })
}

///|
/// Add source code to the metadata with the name space `build123d`, named
/// after the file, of type `python` (build123d `add_code_to_metadata`).
pub fn Mesher::add_code_to_metadata(
  self : Mesher,
  file_name : String,
  source_code : String,
) -> Unit {
  let base = match file_name.rev_find("/") {
    Some(i) => file_name[i + 1:].to_string()
    None => file_name
  }
  self.add_meta_data("build123d", base, source_code, "python", false)
}

///|
/// All of the metadata: name space, name, type and value.
pub fn Mesher::get_meta_data(self : Mesher) -> Array[Map[String, String]] {
  self.metadata.map(m => {
    let d : Map[String, String] = Map([])
    d["name_space"] = m.name_space
    d["name"] = m.name
    d["type"] = m.type_
    d["value"] = m.value
    d
  })
}

///|
/// The type and value of one metadata entry.
pub fn Mesher::get_meta_data_by_key(
  self : Mesher,
  name_space : String,
  name : String,
) -> Map[String, String] raise {
  for m in self.metadata {
    if m.name_space == name_space && m.name == name {
      let d : Map[String, String] = Map([])
      d["type"] = m.type_
      d["value"] = m.value
      return d
    }
  }
  raise value_error("No metadata \{name_space}:\{name}")
}

///|
/// The properties of all the meshes: name, part_number, type and uuid.
pub fn Mesher::get_mesh_properties(self : Mesher) -> Array[Map[String, String]] {
  self.meshes.map(m => {
    let d : Map[String, String] = Map([])
    d["name"] = m.name
    d["part_number"] = m.part_number
    d["type"] = m.mesh_type.name()
    d["uuid"] = m.uuid
    d
  })
}

///|
/// The 3MF mesh of the vertices and triangles of a shape: vertices within
/// 1e-6 merged, degenerate triangles dropped (build123d `_create_3mf_mesh`).
fn create_3mf_mesh(
  vertices : Array[@geometry.Vector],
  triangles : Array[(Int32, Int32, Int32)],
) -> (Array[(Float, Float, Float)], Array[(Int32, Int32, Int32)]) {
  let index : Map[String, Int32] = Map([])
  let out_vertices = []
  let table = Array::make(vertices.length(), 0)
  for i, p in vertices {
    // + 0.0 turns -0.0 into 0.0: the same key, as in a Python dict
    let x = @geometry.py_round(p.x, 6) + 0.0
    let y = @geometry.py_round(p.y, 6) + 0.0
    let z = @geometry.py_round(p.z, 6) + 0.0
    let key = "\{x} \{y} \{z}"
    table[i] = match index.get(key) {
      Some(k) => k
      None => {
        let k = out_vertices.length()
        index[key] = k
        out_vertices.push(
          (Float::from_double(x), Float::from_double(y), Float::from_double(z)),
        )
        k
      }
    }
  }
  let out_triangles = []
  for t in triangles {
    let (a, b, c) = (table[t.0], table[t.1], table[t.2])
    if a != b && b != c && c != a {
      out_triangles.push((a, b, c))
    }
  }
  (out_vertices, out_triangles)
}

///|
/// Is every edge shared by exactly two triangles that run it in opposite
/// directions (lib3mf's IsManifoldAndOriented)?
fn is_manifold_and_oriented(triangles : Array[(Int32, Int32, Int32)]) -> Bool {
  let edges : Map[(Int32, Int32), Int32] = Map([])
  for t in triangles {
    for e in [(t.0, t.1), (t.1, t.2), (t.2, t.0)] {
      if edges.contains(e) {
        return false
      }
      edges[e] = 1
    }
  }
  for e in edges.keys() {
    if !edges.contains((e.1, e.0)) {
      return false
    }
  }
  true
}

///|
/// A UUID for a mesh without one: deterministic, in the version 4 layout.
fn make_uuid(seed : Int64) -> String {
  let digits = "0123456789abcdef"
  let mut state = seed.reinterpret_as_uint64() * 6364136223846793005UL +
    1442695040888963407UL
  let sb = StringBuilder()
  for i in 0..<32 {
    state = state * 6364136223846793005UL + 1442695040888963407UL
    let mut d = (state >> 59).to_int() & 15
    if i == 12 {
      d = 4
    } else if i == 16 {
      d = 8 | (d & 3)
    }
    if i == 8 || i == 12 || i == 16 || i == 20 {
      sb.write_char('-')
    }
    sb.write_char(digits[d].to_int().unsafe_to_char())
  }
  sb.to_string()
}

///|
/// Add a shape as a mesh (build123d `Mesher.add_shape`). A Compound without
/// a label or colour is added child by child.
pub fn Mesher::add_shape(
  self : Mesher,
  shape : &@topology.AnyShape,
  linear_deflection~ : Double = 0.001,
  angular_deflection~ : Double = 0.1,
  mesh_type~ : @enums.MeshType = Model,
  part_number? : String,
  uuid_value? : String,
) -> Unit raise {
  self.add_shapes(
    [shape],
    linear_deflection~,
    angular_deflection~,
    mesh_type~,
    part_number?,
    uuid_value?,
  )
}

///|
/// `add_shape` of several shapes.
pub fn Mesher::add_shapes(
  self : Mesher,
  shapes : Array[&@topology.AnyShape],
  linear_deflection~ : Double = 0.001,
  angular_deflection~ : Double = 0.1,
  mesh_type~ : @enums.MeshType = Model,
  part_number? : String,
  uuid_value? : String,
) -> Unit raise {
  let placed : Array[(@topology.Shape, @geometry.Location)] = []
  for input in shapes {
    let shape = @topology.Shape::from_any(input)
    if shape.is_empty() {
      raise value_error(
        "There is nothing to export: the \{shape.class_type()} is empty",
      )
    }
    match shape {
      Compound(c) if c.label() == "" && c.color() is None =>
        for child in c.children() {
          placed.push((child, @geometry.Location::identity()))
        }
      _ => placed.push((shape, @geometry.Location::identity()))
    }
  }
  self.add_placed(
    placed, linear_deflection, angular_deflection, mesh_type, part_number, uuid_value,
  )
}

///|
/// Add the children of an assembly, each placed by the assembly's location
/// (a child that is itself an assembly is meshed whole), or the assembly
/// itself if it has no children.
pub fn Mesher::add_assembly(
  self : Mesher,
  assembly : @topology.Assembly,
  linear_deflection~ : Double = 0.001,
  angular_deflection~ : Double = 0.1,
  mesh_type~ : @enums.MeshType = Model,
  part_number? : String,
  uuid_value? : String,
) -> Unit raise {
  let placed = if assembly.children.is_empty() {
    [(assembly.shape, @geometry.Location::identity())]
  } else {
    assembly.children.map(c => (c.shape, assembly.location()))
  }
  self.add_placed(
    placed, linear_deflection, angular_deflection, mesh_type, part_number, uuid_value,
  )
}

///|
fn Mesher::add_placed(
  self : Mesher,
  placed : Array[(@topology.Shape, @geometry.Location)],
  linear_deflection : Double,
  angular_deflection : Double,
  mesh_type : @enums.MeshType,
  part_number : String?,
  uuid_value : String?,
) -> Unit raise {
  for entry in placed {
    let (shape, placement) = entry
    let (vertices, triangles, skipped) = @topology.io_mesh_shape(
      shape, placement, linear_deflection, angular_deflection,
    )
    if skipped > 0 {
      self.warnings.push(
        "\{skipped} face(s) of \{shape.class_type()} produced no triangulation at linear_deflection=\{@geometry.py_repr(linear_deflection)}; the mesh may be open - try a smaller linear_deflection",
      )
    }
    if vertices.length() < 3 || triangles.is_empty() {
      self.warnings.push("Degenerate shape \{shape.class_type()} - skipped")
      continue
    }
    let (vertices, triangles) = create_3mf_mesh(vertices, triangles)
    let manifold = is_manifold_and_oriented(triangles)
    let valid = vertices.length() >= 3 &&
      !triangles.is_empty() &&
      (manifold || mesh_type is (Support | Other))
    if !valid {
      raise RuntimeError("3mf mesh is invalid")
    }
    if !manifold {
      self.warnings.push("3mf mesh is not manifold")
    }
    self.meshes.push({
      name: shape.label(),
      part_number: part_number.unwrap_or(""),
      mesh_type,
      uuid: match uuid_value {
        Some(u) => u
        // the mesh number in the high bits: distinct meshes, distinct seeds
        None =>
          make_uuid(
            (self.meshes.length().to_int64() << 32) | vertices.length().to_int64(),
          )
      },
      vertices,
      triangles,
      color: shape.color(),
    })
  }
}

// ---------------------------------------------------------------------------
// Writing

///|
fn unit_3mf(unit : @enums.MeasureUnit) -> String {
  match unit {
    MC => "micron"
    CM => "centimeter"
    M => "meter"
    IN => "inch"
    FT => "foot"
    _ => "millimeter"
  }
}

///|
fn unit_of_3mf(name : String) -> @enums.MeasureUnit {
  match name {
    "micron" => MC
    "centimeter" => CM
    "meter" => M
    "inch" => IN
    "foot" => FT
    _ => MM
  }
}

///|
fn xml_text(s : String) -> String {
  s
  .replace_all(old="&", new="&amp;")
  .replace_all(old="<", new="&lt;")
  .replace_all(old=">", new="&gt;")
}

///|
fn xml_attr(s : String) -> String {
  xml_text(s).replace_all(old="\"", new="&quot;")
}

///|
fn hex2(v : Int32) -> String {
  let digits = "0123456789ABCDEF"
  let v = v.clamp(min=0, max=255)
  let hi = digits[v / 16].to_int().unsafe_to_char()
  let lo = digits[v % 16].to_int().unsafe_to_char()
  "\{hi}\{lo}"
}

///|
fn mesh_type_3mf(t : @enums.MeshType) -> String {
  match t {
    Model => "model"
    Support => "support"
    SolidSupport => "solidsupport"
    Other => "other"
  }
}

///|
/// The 3D model part of the 3MF package.
fn Mesher::model_xml(self : Mesher) -> String {
  let out = StringBuilder()
  out.write_string("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n")
  out.write_string(
    "<model unit=\"\{unit_3mf(self.unit)}\" xml:lang=\"en-US\" xmlns=\"http://schemas.microsoft.com/3dmanufacturing/core/2015/02\" xmlns:p=\"http://schemas.microsoft.com/3dmanufacturing/production/2015/06\"",
  )
  let spaces : Array[String] = []
  for m in self.metadata {
    if m.name_space != "" && !spaces.contains(m.name_space) {
      spaces.push(m.name_space)
    }
  }
  for i, s in spaces {
    out.write_string(" xmlns:ns\{i}=\"\{xml_attr(s)}\"")
  }
  out.write_string(">\n")
  for m in self.metadata {
    let name = match spaces.search(m.name_space) {
      Some(i) => "ns\{i}:\{m.name}"
      None => m.name
    }
    let preserve = if m.must_preserve { "1" } else { "0" }
    out.write_string(
      " <metadata name=\"\{xml_attr(name)}\" preserve=\"\{preserve}\" type=\"\{xml_attr(m.type_)}\">\{xml_text(m.value)}</metadata>\n",
    )
  }
  out.write_string(" <resources>\n")
  let mut next_id = 1
  let build = []
  for m in self.meshes {
    let mut pid = ""
    if m.color is Some(c) {
      let v = c.to_array()
      let byte = fn(x : Double) { @geometry.py_round(x * 255.0, 0).to_int() }
      out.write_string(
        "  <basematerials id=\"\{next_id}\">\n   <base name=\"\{xml_attr(c.repr())}\" displaycolor=\"#\{hex2(byte(v[0]))}\{hex2(byte(v[1]))}\{hex2(byte(v[2]))}\{hex2(byte(v[3]))}\" />\n  </basematerials>\n",
      )
      pid = " pid=\"\{next_id}\" pindex=\"0\""
      next_id += 1
    }
    let id = next_id
    next_id += 1
    let name = if m.name == "" { "" } else { " name=\"\{xml_attr(m.name)}\"" }
    let part = if m.part_number == "" {
      ""
    } else {
      " partnumber=\"\{xml_attr(m.part_number)}\""
    }
    out.write_string(
      "  <object id=\"\{id}\"\{name}\{part} type=\"\{mesh_type_3mf(m.mesh_type)}\" p:UUID=\"\{xml_attr(m.uuid)}\"\{pid}>\n   <mesh>\n    <vertices>\n",
    )
    for p in m.vertices {
      out.write_string(
        "     <vertex x=\"\{p.0}\" y=\"\{p.1}\" z=\"\{p.2}\" />\n",
      )
    }
    out.write_string("    </vertices>\n    <triangles>\n")
    for t in m.triangles {
      out.write_string(
        "     <triangle v1=\"\{t.0}\" v2=\"\{t.1}\" v3=\"\{t.2}\" />\n",
      )
    }
    out.write_string("    </triangles>\n   </mesh>\n  </object>\n")
    build.push((id, m.uuid))
  }
  out.write_string(" </resources>\n <build>\n")
  for b in build {
    out.write_string("  <item objectid=\"\{b.0}\" />\n")
  }
  out.write_string(" </build>\n</model>\n")
  out.to_string()
}

///|
/// The 3MF package.
fn Mesher::to_3mf(self : Mesher) -> Bytes raise {
  let archive = @zip.Archive()
  archive.insert(
    "[Content_Types].xml",
    @utf8.encode(
      (
        #|<?xml version="1.0" encoding="UTF-8"?>
        #|<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml" /><Default Extension="model" ContentType="application/vnd.ms-package.3dmanufacturing-3dmodel+xml" /></Types>
        #|
      ),
    ),
  )
  archive.insert(
    "_rels/.rels",
    @utf8.encode(
      (
        #|<?xml version="1.0" encoding="UTF-8"?>
        #|<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Type="http://schemas.microsoft.com/3dmanufacturing/2013/01/3dmodel" Target="/3D/3dmodel.model" Id="rel0" /></Relationships>
        #|
      ),
    ),
  )
  archive.insert("3D/3dmodel.model", @utf8.encode(self.model_xml()))
  @zip.write(archive) catch {
    e => raise RuntimeError("Failed to write 3MF package: \{e}")
  }
}

///|
/// Binary STL of all the meshes.
fn Mesher::to_stl(self : Mesher) -> Bytes {
  let buf = @buffer.new()
  let header = "Binary STL exported by build123d"
  for i in 0..<80 {
    buf.write_byte(
      if i < header.length() {
        header[i].to_byte()
      } else {
        b'\x00'
      },
    )
  }
  let count = self.meshes.fold(init=0, (n, m) => n + m.triangles.length())
  buf.write_int_le(count)
  for m in self.meshes {
    for t in m.triangles {
      let p = [m.vertices[t.0], m.vertices[t.1], m.vertices[t.2]].map(q => {
        @geometry.Vector::new(q.0.to_double(), q.1.to_double(), q.2.to_double())
      })
      let n = p[1].sub(p[0]).cross(p[2].sub(p[0]))
      let n = if n.length() > 0.0 { n.multiply(1.0 / n.length()) } else { n }
      for q in [n, p[0], p[1], p[2]] {
        buf.write_float_le(Float::from_double(q.x))
        buf.write_float_le(Float::from_double(q.y))
        buf.write_float_le(Float::from_double(q.z))
      }
      buf.write_uint16_le(0)
    }
  }
  buf.to_bytes()
}

///|
fn file_extension(path : String) -> String {
  let base = match path.rev_find("/") {
    Some(i) => path[i + 1:].to_string()
    None => path
  }
  match base.rev_find(".") {
    Some(i) if i > 0 => base[i:].to_string()
    _ => ""
  }
}

///|
/// Write the model as 3MF or STL, by the file's extension (build123d
/// `Mesher.write`).
pub fn Mesher::write(self : Mesher, file_name : String) -> Unit raise {
  let ext = file_extension(file_name)
  let data = match ext {
    ".3mf" => self.to_3mf()
    ".stl" => self.to_stl()
    _ => raise value_error("Unknown file format \{ext}")
  }
  @topology.write_file(file_name, data)
}

// ---------------------------------------------------------------------------
// Reading

///|
priv struct XmlNode {
  tag : String
  attrs : Map[String, String]
  children : Array[XmlNode]
  text : StringBuilder
}

///|
fn xml_unescape(s : String) -> String {
  if !s.contains("&") {
    return s
  }
  let out = StringBuilder()
  let mut rest = s.view()
  while rest.find("&") is Some(i) {
    // text is copied as it is (whole surrogate pairs included)
    out.write_view(rest.view(end_offset=i))
    rest = rest.view(start_offset=i)
    guard rest.find(";") is Some(j) else { break }
    let entity = rest.view(start_offset=1, end_offset=j).to_string()
    match entity {
      "amp" => out.write_char('&')
      "lt" => out.write_char('<')
      "gt" => out.write_char('>')
      "quot" => out.write_char('"')
      "apos" => out.write_char('\'')
      _ => {
        let code = if entity.has_prefix("#x") {
          Some(@string.parse_int(entity[2:], radix=16) catch { _ => 63 })
        } else if entity.has_prefix("#") {
          Some(@string.parse_int(entity[1:]) catch { _ => 63 })
        } else {
          None
        }
        match code {
          // a Unicode scalar value, else U+FFFD
          Some(c) =>
            out.write_char(
              if c >= 0 && c <= 0x10FFFF && !(c >= 0xD800 && c <= 0xDFFF) {
                c.unsafe_to_char()
              } else {
                '\u{FFFD}'
              },
            )
          None => out.write_string("&\{entity};")
        }
      }
    }
    rest = rest.view(start_offset=j + 1)
  }
  out.write_view(rest)
  out.to_string()
}

///|
/// A minimal XML reader: elements, attributes and text; declarations,
/// comments and processing instructions are skipped.
fn parse_xml(text : String) -> XmlNode raise {
  let root = { tag: "", attrs: Map([]), children: [], text: StringBuilder(), }
  let stack = [root]
  let n = text.length()
  let mut i = 0
  let is_space = fn(c : UInt16) {
    c == ' ' || c == '\n' || c == '\r' || c == '\t'
  }
  while i < n {
    if text[i] != '<' {
      let start = i
      while i < n && text[i] != '<' {
        i += 1
      }
      stack[stack.length() - 1].text.write_string(
        xml_unescape(text[start:i].to_string()),
      )
      continue
    }
    if text[i:].has_prefix("<!--") {
      match text[i:].find("-->") {
        Some(j) => i += j + 3
        None => raise value_error("unterminated comment")
      }
      continue
    }
    if text[i:].has_prefix("<![CDATA[") {
      // character data, taken literally
      match text[i + 9:].find("]]>") {
        Some(j) => {
          stack[stack.length() - 1].text.write_view(text[i + 9:i + 9 + j])
          i += 9 + j + 3
        }
        None => raise value_error("unterminated CDATA section")
      }
      continue
    }
    if text[i:].has_prefix("<?") || text[i:].has_prefix("<!") {
      match text[i:].find(">") {
        Some(j) => i += j + 1
        None => raise value_error("unterminated declaration")
      }
      continue
    }
    if text[i:].has_prefix("</") {
      match text[i:].find(">") {
        Some(j) => i += j + 1
        None => raise value_error("unterminated end tag")
      }
      if stack.length() > 1 {
        stack.pop() |> ignore
      }
      continue
    }
    // start tag
    i += 1
    let start = i
    while i < n && !is_space(text[i]) && text[i] != '>' && text[i] != '/' {
      i += 1
    }
    let node = {
      tag: text[start:i].to_string(),
      attrs: Map([]),
      children: [],
      text: StringBuilder(),
    }
    let mut closed = false
    while i < n {
      while i < n && is_space(text[i]) {
        i += 1
      }
      if i >= n {
        raise value_error("unterminated tag")
      }
      if text[i] == '/' {
        closed = true
        i += 1
        continue
      }
      if text[i] == '>' {
        i += 1
        break
      }
      let name_start = i
      while i < n &&
            text[i] != '=' &&
            !is_space(text[i]) &&
            text[i] != '>' &&
            text[i] != '/' {
        i += 1
      }
      let name = text[name_start:i].to_string()
      while i < n && (is_space(text[i]) || text[i] == '=') {
        i += 1
      }
      if i < n && (text[i] == '"' || text[i] == '\'') {
        let quote = text[i]
        i += 1
        let value_start = i
        while i < n && text[i] != quote {
          i += 1
        }
        if i >= n {
          raise value_error("unterminated attribute value")
        }
        node.attrs[name] = xml_unescape(text[value_start:i].to_string())
        i += 1
      }
    }
    stack[stack.length() - 1].children.push(node)
    if !closed {
      stack.push(node)
    }
  }
  root
}

///|
/// The local name of a possibly prefixed tag or attribute.
fn local(name : String) -> String {
  match name.find(":") {
    Some(i) => name[i + 1:].to_string()
    None => name
  }
}

///|
fn find_child(node : XmlNode, tag : String) -> XmlNode? {
  for c in node.children {
    if local(c.tag) == tag {
      return Some(c)
    }
  }
  None
}

///|
fn attr_double(node : XmlNode, name : String) -> Double {
  match node.attrs.get(name) {
    Some(v) => @string.parse_double(v) catch { _ => 0.0 }
    None => 0.0
  }
}

///|
fn parse_display_color(s : String) -> @geometry.Color? {
  if !s.has_prefix("#") || (s.length() != 7 && s.length() != 9) {
    return None
  }
  let byte = fn(k : Int32) {
    (@string.parse_int(s[k:k + 2], radix=16) catch { _ => 0 }).to_double() /
    255.0
  }
  let alpha = if s.length() == 9 { byte(7) } else { 1.0 }
  Some(@geometry.Color::new(byte(1), byte(3), byte(5), alpha~))
}

///|
fn Mesher::read_3mf(self : Mesher, data : Bytes) -> Unit raise {
  let archive = @zip.read_all(data) catch {
    e => raise value_error("Not a 3MF file: \{e}")
  }
  // the model part named by the package relationships, else the usual one
  let mut model_path = "3D/3dmodel.model"
  if archive.get("_rels/.rels") is Some(rels) {
    let xml = parse_xml(@utf8.decode_lossy(rels))
    for r in xml.children {
      for rel in r.children {
        if rel.attrs.get("Type") is Some(t) &&
          t.has_suffix("/3dmodel") &&
          rel.attrs.get("Target") is Some(target) {
          model_path = if target.has_prefix("/") {
            target[1:].to_string()
          } else {
            target
          }
        }
      }
    }
  }
  let bytes = match archive.get(model_path) {
    Some(b) => b
    None => raise value_error("No 3D model in the 3MF file")
  }
  let xml = parse_xml(@utf8.decode_lossy(bytes))
  let model = match find_child(xml, "model") {
    Some(m) => m
    None => raise value_error("No 3D model in the 3MF file")
  }
  self.unit = unit_of_3mf(model.attrs.get("unit").unwrap_or("millimeter"))
  let prefixes : Map[String, String] = Map([])
  for k, v in model.attrs {
    if k.has_prefix("xmlns:") {
      prefixes[k[6:].to_string()] = v
    }
  }
  for m in model.children {
    if local(m.tag) == "metadata" {
      let full = m.attrs.get("name").unwrap_or("")
      let (name_space, name) = match full.find(":") {
        Some(i) =>
          (
            prefixes.get(full[:i].to_string()).unwrap_or(full[:i].to_string()),
            full[i + 1:].to_string(),
          )
        None => ("", full)
      }
      self.metadata.push({
        name_space,
        name,
        value: m.text.to_string(),
        type_: m.attrs.get("type").unwrap_or(""),
        must_preserve: m.attrs.get("preserve") is Some("1" | "true"),
      })
    }
  }
  let materials : Map[String, Array[@geometry.Color?]] = Map([])
  let resources = find_child(model, "resources")
  guard resources is Some(resources) else { return }
  for r in resources.children {
    match local(r.tag) {
      "basematerials" =>
        materials[r.attrs.get("id").unwrap_or("")] = r.children.map(b => {
          parse_display_color(b.attrs.get("displaycolor").unwrap_or(""))
        })
      "object" =>
        if find_child(r, "mesh") is Some(mesh) {
          let vertices = []
          let triangles = []
          if find_child(mesh, "vertices") is Some(vs) {
            for v in vs.children {
              vertices.push(
                (
                  Float::from_double(attr_double(v, "x")),
                  Float::from_double(attr_double(v, "y")),
                  Float::from_double(attr_double(v, "z")),
                ),
              )
            }
          }
          if find_child(mesh, "triangles") is Some(ts) {
            for t in ts.children {
              let corner = fn(name : String) raise {
                let k = match t.attrs.get(name) {
                  Some(s) => @string.parse_int(s) catch { _ => -1 }
                  None => -1
                }
                if k < 0 || k >= vertices.length() {
                  raise value_error("Invalid 3MF triangle vertex index \{name}")
                }
                k
              }
              triangles.push((corner("v1"), corner("v2"), corner("v3")))
            }
          }
          let color = match (r.attrs.get("pid"), r.attrs.get("pindex")) {
            (Some(pid), pindex) =>
              match materials.get(pid) {
                Some(colors) => {
                  let k = match pindex {
                    Some(p) => @string.parse_int(p) catch { _ => 0 }
                    None => 0
                  }
                  if k >= 0 && k < colors.length() {
                    colors[k]
                  } else {
                    None
                  }
                }
                None => None
              }
            _ => None
          }
          let uuid = r.attrs
            .iter()
            .find_first(a => local(a.0) == "UUID")
            .map(a => a.1)
            .unwrap_or("")
          self.meshes.push({
            name: r.attrs.get("name").unwrap_or(""),
            part_number: r.attrs.get("partnumber").unwrap_or(""),
            mesh_type: match r.attrs.get("type").unwrap_or("model") {
              "support" => Support
              "solidsupport" => SolidSupport
              "other" => Other
              _ => Model
            },
            uuid,
            vertices,
            triangles,
            color,
          })
        }
      _ => ()
    }
  }
}

///|
/// The triangles of a binary or ASCII STL file, as one mesh.
fn Mesher::read_stl(self : Mesher, data : Bytes) -> Unit raise {
  let vertices = []
  let triangles = []
  let index : Map[String, Int32] = Map([])
  let add = fn(x : Float, y : Float, z : Float) {
    // -0.0 and 0.0 are the same point
    let zero = fn(v : Float) { if v == 0.0F { 0.0F } else { v } }
    let (x, y, z) = (zero(x), zero(y), zero(z))
    let key = "\{x} \{y} \{z}"
    match index.get(key) {
      Some(k) => k
      None => {
        index[key] = vertices.length()
        vertices.push((x, y, z))
        vertices.length() - 1
      }
    }
  }
  let le32 = fn(k : Int32) {
    data[k].to_uint() |
    (data[k + 1].to_uint() << 8) |
    (data[k + 2].to_uint() << 16) |
    (data[k + 3].to_uint() << 24)
  }
  // the triangle count is unsigned: compare in 64 bits
  let binary = data.length() >= 84 &&
    84L + 50L * le32(80).to_uint64().reinterpret_as_int64() ==
    data.length().to_int64()
  if binary {
    let count = le32(80).reinterpret_as_int()
    for t in 0..<count {
      let base = 84 + 50 * t + 12
      let corner = fn(c : Int32) {
        let f = fn(k : Int32) {
          Float::reinterpret_from_uint(le32(base + 12 * c + 4 * k))
        }
        add(f(0), f(1), f(2))
      }
      triangles.push((corner(0), corner(1), corner(2)))
    }
  } else {
    let text = @utf8.decode_lossy(data)
    let corners = []
    for line in text.split("\n") {
      // words split at spaces and tabs
      let words = line
        .trim(chars=" \t\r")
        .replace_all(old="\t", new=" ")
        .split(" ")
        .filter(w => w != "")
        .collect()
      if words.length() == 4 && words[0] == "vertex" {
        let f = fn(w : StringView) raise {
          Float::from_double(
            @string.parse_double(w) catch {
              _ => raise value_error("Invalid STL vertex coordinate \{w}")
            },
          )
        }
        corners.push(add(f(words[1]), f(words[2]), f(words[3])))
        if corners.length() == 3 {
          triangles.push((corners[0], corners[1], corners[2]))
          corners.clear()
        }
      }
    }
  }
  self.meshes.push({
    name: "",
    part_number: "",
    mesh_type: Model,
    uuid: "",
    vertices,
    triangles,
    color: None,
  })
}

///|
/// Read a 3MF or STL file: its meshes as shapes, solids where they are
/// closed, with the meshes' names as labels and colours (build123d
/// `Mesher.read`).
pub fn Mesher::read(
  self : Mesher,
  file_name : String,
) -> Array[@topology.Shape] raise {
  let ext = file_extension(file_name)
  if ext != ".3mf" && ext != ".stl" {
    raise value_error("Unknown file format \{ext}")
  }
  if !@topology.path_exists(file_name) {
    raise @topology.FileNotFoundError(file_name)
  }
  let data = @topology.read_file(file_name)
  let first = self.meshes.length()
  if ext == ".3mf" {
    self.read_3mf(data)
  } else {
    self.read_stl(data)
  }
  let shapes = []
  for m in self.meshes[first:] {
    let vertices = m.vertices.map(p => {
      @geometry.Vector::new(p.0.to_double(), p.1.to_double(), p.2.to_double())
    })
    let shape = @topology.io_shape_from_mesh(vertices, m.triangles)
    shape.set_label(m.name)
    if m.color is Some(_) {
      shape.set_color(m.color)
    }
    shapes.push(shape)
  }
  shapes
}
