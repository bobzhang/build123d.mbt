// build123d/exporters3d.py: BREP, STEP (with labels and colours), STL,
// glTF and OBJ files.
//
// API differences: files are given by path only (no streams); an assembly
// (build123d's Compound with children) is an @topology.Assembly, exported
// with the *_assembly variants; a STEP timestamp is a string.

///|
/// An exporter could not write its file (Python's RuntimeError).
pub(all) suberror RuntimeError {
  RuntimeError(String)
}

///|
pub impl Show for RuntimeError with fn output(self, logger) {
  match self {
    RuntimeError(msg) => logger.write_string("RuntimeError: " + msg)
  }
}

///|
fn value_error(msg : String) -> Error {
  @geometry.ValueError(msg)
}

///|
/// build123d `_nothing_to_export`.
fn nothing_to_export(shape : &@topology.AnyShape) -> Unit raise {
  if @topology.Shape::from_any(shape).is_empty() {
    raise value_error(
      "There is nothing to export: the \{shape.class_type()} is empty",
    )
  }
}

///|
fn length_unit_m(unit : @enums.MeasureUnit) -> Double raise {
  match unit.units_per_meter() {
    Some(n) => 1.0 / n
    None => raise value_error("unit `\{unit.name()}` is not a length")
  }
}

///|
/// Export a shape to a BREP file (build123d `export_brep`). `binary` writes
/// the binary format; `version` is the format version, 1 to 3 for text and
/// 1 to 4 for binary (None: the latest); `triangulation` includes the
/// shape's triangulation.
pub fn export_brep(
  to_export : &@topology.AnyShape,
  file_path : String,
  binary~ : Bool = false,
  version? : Int32,
  triangulation~ : Bool = true,
) -> Bool raise {
  nothing_to_export(to_export)
  let v = match version {
    None => 0
    Some(v) => {
      let top = if binary { 4 } else { 3 }
      if v < 1 || v > top {
        let kind = if binary { "binary" } else { "text" }
        raise value_error("Unsupported \{kind} BREP version \{v}")
      }
      v
    }
  }
  @topology.io_export_brep(to_export, file_path, binary, v, triangulation)
}

///|
fn has_any(count : () -> Int32 raise) -> Bool {
  (count() > 0) catch {
    _ => false
  }
}

///|
/// What _create_xde does with a node: the nodes in pre-order with the names
/// and colours build123d gives them. With `auto_naming`, an unlabeled node inherits the
/// name of its nearest labeled ancestor, and that name and every node
/// inheriting it are numbered from 0 ("box-0", "box-1").
fn xde_nodes(
  root : @topology.Assembly,
  auto_naming : Bool,
) -> Array[@topology.XdeNode] {
  let nodes = root.pre_order()
  let n = nodes.length()
  // the labeled nodes whose names unlabeled descendants inherit
  let shared = Array::make(n, false)
  if auto_naming {
    let source : Array[Int32?] = Array::make(n, None)
    for i, entry in nodes {
      let (node, parent) = entry
      let above = if parent >= 0 { source[parent] } else { None }
      source[i] = if node.label() != "" { Some(i) } else { above }
      if node.label() == "" {
        match above {
          Some(a) => shared[a] = true
          None => ()
        }
      }
    }
  }
  // build123d's Shape.color: a node without a colour takes that of its
  // nearest coloured ancestor
  let colors : Array[@geometry.Color?] = Array::make(n, None)
  for i, entry in nodes {
    let (node, parent) = entry
    colors[i] = match node.shape.color() {
      Some(c) => Some(c)
      None => if parent >= 0 { colors[parent] } else { None }
    }
  }
  let name_map = Array::make(n, "")
  let numbered : Map[String, Int32] = Map([])
  let out = []
  for i, entry in nodes {
    let (node, parent) = entry
    let inherited = if parent >= 0 { name_map[parent] } else { "" }
    let label = node.label()
    name_map[i] = if label != "" { label } else { inherited }
    let mut name = label
    if auto_naming && (shared[i] || (label == "" && inherited != "")) {
      let index = numbered.get(name_map[i]).unwrap_or(0)
      name = "\{name_map[i]}-\{index}"
      numbered[name_map[i]] = index + 1
    }
    // build123d colours the solids of a Part, the faces of a Sketch and the
    // edges of a Curve; this port has plain compounds, so a leaf compound's
    // content decides.
    let kind = match node.shape {
      Compound(c) if node.children.is_empty() =>
        if has_any(() => c.solids().length()) {
          1
        } else if has_any(() => c.faces().length()) {
          2
        } else if has_any(() => c.edges().length()) {
          3
        } else {
          0
        }
      _ => 0
    }
    out.push(@topology.XdeNode::new(node.shape, parent, name, colors[i], kind))
  }
  out
}

///|
/// Export a shape to a STEP file with its label and colour (build123d
/// `export_step`). `unit` is the shape's unit; `write_pcurves` writes the
/// parametric curves; `timestamp` sets the header's time stamp.
pub fn export_step(
  to_export : &@topology.AnyShape,
  file_path : String,
  unit~ : @enums.MeasureUnit = MM,
  write_pcurves~ : Bool = true,
  precision_mode~ : @enums.PrecisionMode = Average,
  timestamp? : String,
) -> Bool raise {
  export_step_assembly(
    @topology.Assembly::leaf(to_export),
    file_path,
    unit~,
    write_pcurves~,
    precision_mode~,
    timestamp?,
  )
}

///|
/// Export an assembly to a STEP file with the labels and colours of its
/// nodes (build123d `export_step` of a Compound with children). A node
/// without a colour takes that of its nearest ancestor; a node without a
/// label is named after its nearest labeled ancestor, numbered.
pub fn export_step_assembly(
  to_export : @topology.Assembly,
  file_path : String,
  unit~ : @enums.MeasureUnit = MM,
  write_pcurves~ : Bool = true,
  precision_mode~ : @enums.PrecisionMode = Average,
  timestamp? : String,
) -> Bool raise {
  nothing_to_export(to_export.shape)
  // outside the catch, so a unit that is not a length stays a ValueError
  let unit_m = length_unit_m(unit)
  let nodes = xde_nodes(to_export, true)
  let ok = @topology.io_export_step_xde(
    nodes,
    file_path,
    unit_m,
    write_pcurves,
    precision_mode.value(),
    to_export.label(),
    timestamp.unwrap_or(""),
  ) catch {
    _ => false
  }
  if !ok {
    raise RuntimeError("Failed to write STEP file")
  }
  ok
}

///|
/// The directory part of a path ("." if none).
fn parent_dir(path : String) -> String {
  match path.rev_find("/") {
    Some(0) => "/"
    Some(i) => path.unsafe_substring(start=0, end=i)
    None => "."
  }
}

///|
/// Export a shape to an STL file (build123d `export_stl`). `tolerance` and
/// `angular_tolerance` control the mesh; `ascii_format` writes text STL.
/// Raises FileNotFoundError when the destination directory does not exist.
pub fn export_stl(
  to_export : &@topology.AnyShape,
  file_path : String,
  tolerance~ : Double = 1.0e-3,
  angular_tolerance~ : Double = 0.1,
  ascii_format~ : Bool = false,
) -> Bool raise {
  nothing_to_export(to_export)
  let parent = parent_dir(file_path)
  if !@topology.is_dir(parent) {
    raise @topology.FileNotFoundError(parent)
  }
  @topology.export_stl(
    @topology.Shape::from_any(to_export),
    file_path,
    tolerance~,
    angular_tolerance~,
    ascii_format~,
  )
  true
}

///|
/// Export a shape to a glTF file (build123d `export_gltf`), meshed with
/// `linear_deflection` and `angular_deflection`; `binary` writes .glb. The
/// model is turned from OCCT's +Z up to glTF's +Y up.
pub fn export_gltf(
  to_export : &@topology.AnyShape,
  file_path : String,
  unit~ : @enums.MeasureUnit = MM,
  binary~ : Bool = false,
  linear_deflection~ : Double = 0.001,
  angular_deflection~ : Double = 0.1,
) -> Bool raise {
  export_gltf_assembly(
    @topology.Assembly::leaf(to_export),
    file_path,
    unit~,
    binary~,
    linear_deflection~,
    angular_deflection~,
  )
}

///|
/// `export_gltf` of an assembly.
pub fn export_gltf_assembly(
  to_export : @topology.Assembly,
  file_path : String,
  unit~ : @enums.MeasureUnit = MM,
  binary~ : Bool = false,
  linear_deflection~ : Double = 0.001,
  angular_deflection~ : Double = 0.1,
) -> Bool raise {
  nothing_to_export(to_export.shape)
  let ok = @topology.io_export_gltf_xde(
    xde_nodes(to_export, false),
    file_path,
    length_unit_m(unit),
    binary,
    linear_deflection,
    angular_deflection,
  )
  if ok {
    // materials.mbt: the nodes' PBR materials
    inject_node_materials(to_export, file_path, binary)
  }
  ok
}

///|
/// Python's `f"{x:.9g}"`.
fn g9(x : Double) -> String {
  @geometry.py_format_g(x, 9)
}

///|
/// Export a shape to a Wavefront OBJ file (build123d `export_obj`). With
/// `include_uvs` (the default) each vertex gets the texture coordinates of
/// `tessellate_with_uvs` (`vt`, packed into one atlas with `atlas_packing`,
/// each island inset by `atlas_gutter`) and its normal (`vn`); without, only
/// vertices and faces are written.
pub fn export_obj(
  to_export : &@topology.AnyShape,
  file_path : String,
  linear_deflection~ : Double = 0.001,
  angular_deflection~ : Double = 0.1,
  include_uvs~ : Bool = true,
  atlas_packing~ : Bool = true,
  atlas_gutter~ : Double = 0.0,
) -> Bool raise {
  @topology.write_file(
    file_path,
    @utf8.encode(
      obj_text(
        to_export,
        linear_deflection~,
        angular_deflection~,
        include_uvs~,
        atlas_packing~,
        atlas_gutter~,
      ),
    ),
  )
  true
}

///|
/// The OBJ document `export_obj` writes (build123d's export to a stream).
pub fn obj_text(
  to_export : &@topology.AnyShape,
  linear_deflection~ : Double = 0.001,
  angular_deflection~ : Double = 0.1,
  include_uvs~ : Bool = true,
  atlas_packing~ : Bool = true,
  atlas_gutter~ : Double = 0.0,
) -> String raise {
  nothing_to_export(to_export)
  let shape = @topology.Shape::from_any(to_export)
  let (vertices, triangles, normals, uvs) = if include_uvs {
    shape.tessellate_with_uvs(
      linear_deflection,
      angular_tolerance=angular_deflection,
      atlas_packing~,
      atlas_gutter~,
    )
  } else {
    let (vertices, triangles) = shape.tessellate(
      linear_deflection,
      angular_tolerance=angular_deflection,
    )
    (vertices, triangles, [], [])
  }
  let out = StringBuilder()
  out.write_string("# Wavefront OBJ exported by build123d\n")
  for v in vertices {
    out.write_string("v \{g9(v.x)} \{g9(v.y)} \{g9(v.z)}\n")
  }
  if include_uvs {
    for uv in uvs {
      out.write_string("vt \{g9(uv.0)} \{g9(uv.1)}\n")
    }
    for n in normals {
      out.write_string("vn \{g9(n.x)} \{g9(n.y)} \{g9(n.z)}\n")
    }
    for t in triangles {
      let (a, b, c) = (t.0 + 1, t.1 + 1, t.2 + 1)
      out.write_string("f \{a}/\{a}/\{a} \{b}/\{b}/\{b} \{c}/\{c}/\{c}\n")
    }
  } else {
    for t in triangles {
      out.write_string("f \{t.0 + 1} \{t.1 + 1} \{t.2 + 1}\n")
    }
  }
  out.to_string()
}
