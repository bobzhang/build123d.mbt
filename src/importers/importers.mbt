// build123d/importers.py: shapes from BREP, STEP and STL files (SVG and
// DXF are in svg.mbt and dxf.mbt).
//
// API differences: files are given by path only (no streams). import_step
// returns the shape; its assembly structure (build123d's Compound children,
// which this port's Compound does not carry) comes from
// import_step_assembly.

///|
fn value_error(msg : String) -> Error {
  @geometry.ValueError(msg)
}

///|
/// Import a shape from a BREP file (build123d `import_brep`); `binary` reads
/// the binary format.
pub fn import_brep(
  file_name : String,
  binary? : Bool = false,
) -> @topology.Shape raise {
  @topology.io_import_brep(file_name, binary) catch {
    @topology.OcctError(_) => raise value_error("Could not import \{file_name}")
  }
}

///|
/// build123d's get_name: control characters dropped, and "/" (the
/// separator of the levels of a label path) replaced with "_".
fn clean_label(name : String) -> String {
  let out = StringBuilder()
  for ch in name {
    let c = ch.to_int()
    let control = c < 0x20 ||
      (c >= 0x7f && c <= 0x9f) ||
      c == 0xad ||
      (c >= 0x200b && c <= 0x200f) ||
      (c >= 0x202a && c <= 0x202e) ||
      (c >= 0x2060 && c <= 0x2064) ||
      c == 0xfeff ||
      (c >= 0xe000 && c <= 0xf8ff)
    if control {
      continue
    }
    out.write_char(if ch == '/' { '_' } else { ch })
  }
  out.to_string()
}

///|
priv struct StepTree {
  node : @topology.Assembly
  identity : Bool
}

///|
/// Import a STEP file as an assembly tree, with the names and colours of
/// its parts (build123d `import_step`, before its result is unwrapped to a
/// `Compound`). The tree's root is the one free shape of the file, or a
/// group of them.
pub fn import_step_assembly(filename : String) -> @topology.Assembly raise {
  if !@topology.path_exists(filename) {
    raise @topology.FileNotFoundError(filename)
  }
  let nodes = @topology.io_read_step(filename)
  let kids : Array[Array[Int]] = Array::makei(nodes.length(), _ => [])
  let top = []
  for i, n in nodes {
    if n.parent < 0 {
      top.push(i)
    } else {
      kids[n.parent].push(i)
    }
  }
  fn make(i : Int) -> StepTree {
    let n = nodes[i]
    n.shape.set_label(clean_label(n.name))
    n.shape.set_color(n.color)
    {
      node: { shape: n.shape, children: kids[i].map(k => make(k).node) },
      identity: n.identity_location,
    }
  }

  let roots = top.map(make)
  let mut root = if roots.length() == 1 {
    roots[0]
  } else {
    {
      node: @topology.Assembly::new(roots.map(r => r.node)),
      identity: true,
    }
  }
  // A shape exported with a location is written as an assembly holding one
  // instance of it, both with the shape's name (or OCCT's "=>[...]" for the
  // assembly): return the shape itself, as one exported without a location.
  if root.node.shape is Compound(_) && root.node.children.length() == 1 {
    let placed = root.node.children[0]
    if placed.children.is_empty() &&
      (placed.label() == root.node.label() ||
      root.node.label().has_prefix("=>[")) &&
      root.identity {
      if placed.color() is None {
        placed.set_color(root.node.color())
      }
      root = { node: placed, identity: true }
    }
  }
  root.node
}

///|
/// Import the shapes of a STEP file with their names (`label`) and colours
/// (build123d `import_step`): one shape, or a compound of the file's
/// assembly. Raises FileNotFoundError if there is no such file.
pub fn import_step(filename : String) -> @topology.Shape raise {
  import_step_assembly(filename).shape
}

///|
/// Import an STL file as one triangulated face (build123d `import_stl`), a
/// fast reference object. `model_unit` is the file's unit; the model is
/// scaled to millimetres.
pub fn import_stl(
  file_name : String,
  model_unit? : @enums.MeasureUnit = MM,
) -> @topology.Face raise {
  let scale = match model_unit.in_mm() {
    Some(s) => s
    None => {
      let names = @enums.MeasureUnit::all().map(u => "'\{u.name()}'")
      raise value_error(
        "model_scale must be one of: [\{names.join(", ")}]",
      )
    }
  }
  @topology.io_import_stl(file_name, scale)
}
