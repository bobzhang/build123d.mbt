// The OpenCascade side of build123d's importers and exporters
// (shim/io_shim.cpp): thin wrappers that the `importers` and `exporters`
// packages build on, plus `drawing_view`/`project_to_viewport`, the
// hidden-line drawing of a shape.
//
// The `io_` functions are plumbing for those packages; use
// `@importers` and `@exporters` instead.

// ---------------------------------------------------------------------------
// Files (MoonBit's core library has no file system access)

///|
fn buffer_bytes(length : Int32) -> Bytes raise OcctError {
  let buf = take_buffer(length)
  Bytes::makei(buf.length(), i => buf[i].to_int().to_byte())
}

///|
fn buffer_text(length : Int32) -> String raise OcctError {
  @utf8.decode_lossy(buffer_bytes(length))
}

///|
/// The bytes of a file.
pub fn read_file(path : String) -> Bytes raise OcctError {
  buffer_bytes(raw_read_file(c_path(path)))
}

///|
/// Write `data` to a file, replacing it.
pub fn write_file(path : String, data : Bytes) -> Unit raise OcctError {
  if !raw_write_file(c_path(path), data, data.length()) {
    raise OcctError(last_error())
  }
}

///|
/// A new, empty temporary directory.
pub fn make_temp_dir() -> String raise OcctError {
  buffer_text(raw_temp_dir())
}

///|
/// Does a file or directory exist at `path`?
pub fn path_exists(path : String) -> Bool {
  raw_path_kind(c_path(path)) != 0
}

///|
/// Is `path` a directory?
pub fn is_dir(path : String) -> Bool {
  raw_path_kind(c_path(path)) == 2
}

// ---------------------------------------------------------------------------
// BREP and STL

///|
/// `BRepTools::Read` (or `BinTools::Read`), as build123d's import_brep.
pub fn io_import_brep(path : String, binary : Bool) -> Shape raise OcctError {
  Shape::cast_raw(check(raw_import_brep(c_path(path), binary)))
}

///|
/// `BRepTools::Write` (or `BinTools::Write`); `version` 0 is the current
/// format version.
pub fn io_export_brep(
  shape : &AnyShape,
  path : String,
  binary : Bool,
  version : Int32,
  triangulation : Bool,
) -> Bool raise OcctError {
  let ok = raw_export_brep(
    any_raw(shape),
    c_path(path),
    binary,
    version,
    triangulation,
  )
  check_ok()
  ok
}

///|
/// `RWStl::ReadFile` as one triangulated face, scaled by `scale`.
pub fn io_import_stl(path : String, scale : Double) -> Face raise OcctError {
  { data: ShapeData::new(check(raw_import_stl(c_path(path), scale))), }
}

// ---------------------------------------------------------------------------
// STEP and glTF through XDE documents

///|
/// One shape read from a STEP file's XDE document (build123d import_step's
/// `build_assembly`), in pre-order: `parent` is the index of the assembly
/// holding it, -1 at the top. The shape is already placed at its instance
/// location; an assembly's shape is the compound of its children.
pub struct StepNode {
  shape : Shape
  parent : Int32
  color : @geometry.Color?
  name : String
  identity_location : Bool
  location : @geometry.Location
}

///|
/// Read a STEP file's shapes, names and colours.
pub fn io_read_step(path : String) -> Array[StepNode] raise OcctError {
  let n = raw_step_read(c_path(path))
  if n < 0 {
    raise OcctError(last_error())
  }
  let nodes = []
  for i in 0..<n {
    let shape = Shape::cast_raw(check(raw_step_node_shape(i)))
    let info = take_buffer(raw_step_node_info(i))
    let color = if info[1] != 0.0 {
      Some(@geometry.Color::new(info[2], info[3], info[4], alpha=info[5]))
    } else {
      None
    }
    let location = @geometry.Location::from_trsf_parts(
      FixedArray::makei(13, k => info[7 + k])[:],
    )
    let name_length = info[20].to_int()
    let name = @utf8.decode_lossy(
      Bytes::makei(name_length, k => info[21 + k].to_int().to_byte()),
    )
    nodes.push({
      shape,
      parent: info[0].to_int(),
      color,
      name,
      identity_location: info[6] != 0.0,
      location,
    })
  }
  raw_step_clear()
  nodes
}

///|
/// One node of a shape or assembly to write into an XDE document
/// (build123d `_create_xde`), in pre-order. `parent` is -1 for the exported
/// shape itself. `name` is the name to write ("" for none); `sub_shape_colors`
/// colours the solids (1), faces (2) or edges (3) of a leaf compound too, as
/// build123d does for its Part, Sketch and Curve.
pub struct XdeNode {
  shape : &AnyShape
  parent : Int32
  name : String
  color : @geometry.Color?
  sub_shape_colors : Int32
}

///|
pub fn XdeNode::new(
  shape : &AnyShape,
  parent : Int32,
  name : String,
  color : @geometry.Color?,
  sub_shape_colors : Int32,
) -> XdeNode {
  { shape, parent, name, color, sub_shape_colors, }
}

///|
fn xde_arrays(
  nodes : Array[XdeNode],
) -> (FixedArray[RawShape], FixedArray[Double], Bytes) {
  let raws = FixedArray::from_array(
    nodes.map(n => {
      if any_is_empty(n.shape) {
        empty_compound_raw()
      } else {
        any_raw(n.shape)
      }
    }),
  )
  let meta = FixedArray::make(7 * nodes.length(), 0.0)
  let names = StringBuilder()
  for i, n in nodes {
    meta[7 * i] = n.parent.to_double()
    match n.color {
      Some(c) => {
        let rgba = c.to_array()
        meta[7 * i + 1] = 1.0
        for k in 0..<4 {
          meta[7 * i + 2 + k] = rgba[k]
        }
      }
      None => ()
    }
    meta[7 * i + 6] = n.sub_shape_colors.to_double()
    names.write_string(n.name)
    names.write_char('\u{1f}')
  }
  (raws, meta, @utf8.encode(names.to_string()))
}

///|
/// Write the nodes to a STEP file with STEPCAFControl_Writer.
/// `length_unit` is the model unit in metres.
pub fn io_export_step_xde(
  nodes : Array[XdeNode],
  path : String,
  length_unit : Double,
  write_pcurves : Bool,
  precision_mode : Int32,
  header_name : String,
  timestamp : String,
) -> Bool raise OcctError {
  let (raws, meta, names) = xde_arrays(nodes)
  let ok = raw_export_step_xde(
    raws,
    meta,
    names,
    c_path(path),
    length_unit,
    if write_pcurves {
      1
    } else {
      0
    },
    precision_mode,
    @utf8.encode(header_name),
    @utf8.encode(timestamp),
  )
  check_ok()
  ok
}

///|
/// Mesh the nodes and write them to a glTF file with RWGltf_CafWriter.
pub fn io_export_gltf_xde(
  nodes : Array[XdeNode],
  path : String,
  length_unit : Double,
  binary : Bool,
  linear_deflection : Double,
  angular_deflection : Double,
) -> Bool raise OcctError {
  let (raws, meta, names) = xde_arrays(nodes)
  let ok = raw_export_gltf_xde(
    raws,
    meta,
    names,
    c_path(path),
    length_unit,
    binary,
    linear_deflection,
    angular_deflection,
  )
  check_ok()
  ok
}

// ---------------------------------------------------------------------------
// Edge data for the 2D exporters

///|
/// What the SVG (mode 0) or DXF (mode 1) exporter needs to know about an
/// edge; the layout is documented at tp_edge_export_data in io_shim.cpp.
pub fn Edge::io_export_data(self : Edge, mode : Int32) -> Array[Double] raise {
  needs_geometry(self, "export data")
  let buf = take_buffer(raw_edge_export_data(raw_of(self), mode))
  Array::makei(buf.length(), i => buf[i])
}

///|
/// The parts of a shape the SVG exporter visits: mode 1 the wires not in
/// faces, 2 the edges not in wires, 3 a wire's edges in
/// BRepTools_WireExplorer order.
pub fn io_export_parts(
  shape : &AnyShape,
  mode : Int32,
) -> Array[Shape] raise OcctError {
  raw_children(check(raw_export_parts(any_raw(shape), mode))).map(
    Shape::cast_raw,
  )
}

// ---------------------------------------------------------------------------
// Meshes (Mesher)

///|
/// Mesher._mesh_shape: the triangulation of a copy of `shape` placed at
/// `placement`: vertices, triangles (0-based) and the number of faces that
/// got no triangulation.
pub fn io_mesh_shape(
  shape : &AnyShape,
  placement : @geometry.Location,
  linear_deflection : Double,
  angular_deflection : Double,
) -> (Array[@geometry.Vector], Array[(Int32, Int32, Int32)], Int32) raise OcctError {
  let buf = take_buffer(
    raw_mesh_shape(
      any_raw(shape),
      loc_parts(placement),
      linear_deflection,
      angular_deflection,
    ),
  )
  let nv = buf[0].to_int()
  let nt = buf[1].to_int()
  let vertices = Array::makei(nv, i => {
    @geometry.Vector::new(buf[3 + 3 * i], buf[4 + 3 * i], buf[5 + 3 * i])
  })
  let base = 3 + 3 * nv
  let triangles = Array::makei(nt, i => {
    (
      buf[base + 3 * i].to_int(),
      buf[base + 3 * i + 1].to_int(),
      buf[base + 3 * i + 2].to_int(),
    )
  })
  (vertices, triangles, buf[2].to_int())
}

///|
/// Mesher._get_shape: sew triangles into a shell, and that into a solid
/// when it is manifold.
pub fn io_shape_from_mesh(
  vertices : Array[@geometry.Vector],
  triangles : Array[(Int32, Int32, Int32)],
) -> Shape raise OcctError {
  let ijk = FixedArray::make(3 * triangles.length(), 0.0)
  for i, t in triangles {
    ijk[3 * i] = t.0.to_double()
    ijk[3 * i + 1] = t.1.to_double()
    ijk[3 * i + 2] = t.2.to_double()
  }
  Shape::cast_raw(
    check(
      raw_shape_from_mesh(
        xyz(vertices),
        vertices.length(),
        ijk,
        triangles.length(),
      ),
    ),
  )
}

///|
/// build123d `Edge.make_bspline`: an exact B-spline from its poles, flat
/// knot sequence (repeated knots give multiplicities), degree and optional
/// weights.
pub fn io_make_bspline(
  control_points : Array[@geometry.Vector],
  knots : Array[Double],
  degree : Int32,
  weights~ : Array[Double] = [],
  periodic~ : Bool = false,
) -> Edge raise {
  typed(
    raw_make_bspline(
      xyz(control_points),
      control_points.length(),
      FixedArray::from_array(knots),
      knots.length(),
      FixedArray::from_array(weights),
      weights.length(),
      degree,
      periodic,
    ),
    Edge,
    "make_bspline",
  )
}

// ---------------------------------------------------------------------------
// Hidden-line drawings

///|
/// What `drawing_view` gives back: the edges of the shape in sight from the
/// viewpoint, and those behind the shape's own surface (build123d
/// `DrawingViewOutput`).
pub struct DrawingViewOutput {
  visible : ShapeList[Edge]
  hidden : ShapeList[Edge]
}

///|
/// The visible and hidden edges of a hidden-line removal (tp_hlr).
pub fn io_hlr(
  shape : &AnyShape,
  params : Array[Double],
  mode : Int32,
) -> (Array[Edge], Array[Edge]) raise OcctError {
  let both = raw_children(
    check(raw_hlr(any_raw(shape), FixedArray::from_array(params), mode)),
  )
  let edges = fn(raw : RawShape) -> Array[Edge] {
    raw_children(raw).map(r => { data: ShapeData::new(r), })
  }
  (edges(both[0]), edges(both[1]))
}

///|
/// Does `self` lie on `other`, within `tolerance`? (build123d
/// `Edge.is_subset_of`, by sampling both ends and points between.)
pub fn Edge::is_subset_of(
  self : Edge,
  other : Edge,
  tolerance~ : Double = @geometry.tolerance,
) -> Bool raise {
  if self.is_empty() || other.is_empty() {
    raise value_error("Can't compare empty edges")
  }
  let ok = raw_edge_is_subset(raw_of(self), raw_of(other), tolerance, 16)
  check_ok()
  ok
}

///|
/// Two edges on the same curve that touch or overlap, as one edge running
/// the way `a` does (build123d `Edge.merge`, without `to_analytic`); `None`
/// otherwise.
fn merge_two(a : Edge, b : Edge, tolerance : Double) -> Edge? {
  let raw = raw_merge_edges(raw_of(a), raw_of(b), tolerance)
  if raw_is_null(raw) {
    None
  } else {
    Some({ data: ShapeData::new(raw), })
  }
}

///|
/// build123d `_drop_subset_edges`: without `references`, drop each edge that
/// lies on a longer kept one; with them, drop each edge lying on one of them.
fn drop_subset_edges(
  edges : Array[Edge],
  references : Array[Edge]?,
  tolerance : Double,
) -> Array[Edge] raise {
  let boxes = edges.map(e => e.bounding_box(optimal=false))
  match references {
    None => {
      let order = Array::makei(edges.length(), i => i)
      let lengths = edges.map(e => e.length())
      order.sort_by((a, b) => lengths[b].compare(lengths[a]))
      let kept : Array[Int32] = []
      for i in order {
        let mut inside = false
        for k in kept {
          if boxes[i].intersects(boxes[k], tolerance~) &&
            edges[i].is_subset_of(edges[k], tolerance~) {
            inside = true
            break
          }
        }
        if !inside {
          kept.push(i)
        }
      }
      kept.sort()
      kept.map(i => edges[i])
    }
    Some(refs) => {
      let ref_boxes = refs.map(e => e.bounding_box(optimal=false))
      let out = []
      for i, e in edges {
        let mut inside = false
        for k, r in refs {
          if boxes[i].intersects(ref_boxes[k], tolerance~) &&
            e.is_subset_of(r, tolerance~) {
            inside = true
            break
          }
        }
        if !inside {
          out.push(e)
        }
      }
      out
    }
  }
}

///|
/// build123d `_merge_edges`, for straight edges: join every pair on the same
/// line that touch or overlap.
fn merge_edges(edges : Array[Edge], tolerance : Double) -> Array[Edge] raise {
  let merged = edges.copy()
  let boxes = merged.map(e => e.bounding_box(optimal=false))
  let mut i = 0
  while i < merged.length() {
    let mut j = i + 1
    while j < merged.length() {
      let both = if boxes[i].intersects(boxes[j], tolerance~) {
        merge_two(merged[i], merged[j], tolerance)
      } else {
        None
      }
      match both {
        None => j += 1
        Some(e) => {
          merged[i] = e
          boxes[i] = e.bounding_box(optimal=false)
          merged.remove(j) |> ignore
          boxes.remove(j) |> ignore
          j = i + 1
        }
      }
    }
    i += 1
  }
  merged
}

///|
fn drawing_view_of(
  shape : Shape,
  viewpoint : @geometry.Vector,
  up : @geometry.Vector,
  look_at : @geometry.Vector?,
  focus : Double?,
) -> DrawingViewOutput raise {
  if shape.is_empty() {
    raise value_error("Can't project empty edge/wire")
  }
  let target = match look_at {
    Some(p) => p
    None => shape.center()
  }
  let up = up.normalized()
  let params = [
    viewpoint.x,
    viewpoint.y,
    viewpoint.z,
    target.x,
    target.y,
    target.z,
    up.x,
    up.y,
    up.z,
    focus.unwrap_or(0.0),
    1.0,
  ]
  let (visible, hidden) = io_hlr(shape, params, 1)
  let tol = @geometry.tolerance
  let visible = merge_edges(drop_subset_edges(visible, None, tol), tol)
  let hidden = merge_edges(drop_subset_edges(hidden, Some(visible), tol), tol)
  { visible: ShapeList::new(visible), hidden: ShapeList::new(hidden), }
}

///|
/// The line drawing of this shape as seen from `viewpoint` (build123d
/// `drawing_view`): its edges, split into visible and hidden by hidden-line
/// removal. Edges lying on another visible edge are dropped, as are hidden
/// edges under a visible one, and straight edges on one line that touch or
/// overlap are merged. `look_at` defaults to the shape's centre; `focus`
/// gives a perspective view.
pub fn Shape::drawing_view(
  self : Shape,
  viewpoint : @geometry.Vector,
  up~ : @geometry.Vector = @geometry.Vector::new(0, 0, 1),
  look_at? : @geometry.Vector,
  focus? : Double,
) -> DrawingViewOutput raise {
  drawing_view_of(self, viewpoint, up, look_at, focus)
}

///|
/// Deprecated name of `drawing_view`.
pub fn Shape::project_to_viewport(
  self : Shape,
  viewport_origin : @geometry.Vector,
  viewport_up~ : @geometry.Vector = @geometry.Vector::new(0, 0, 1),
  look_at? : @geometry.Vector,
  focus? : Double,
) -> DrawingViewOutput raise {
  drawing_view_of(self, viewport_origin, viewport_up, look_at, focus)
}

///|
/// See `Shape::drawing_view`.
pub fn Solid::drawing_view(
  self : Solid,
  viewpoint : @geometry.Vector,
  up~ : @geometry.Vector = @geometry.Vector::new(0, 0, 1),
  look_at? : @geometry.Vector,
  focus? : Double,
) -> DrawingViewOutput raise {
  drawing_view_of(Solid(self), viewpoint, up, look_at, focus)
}

///|
/// Deprecated name of `drawing_view`.
pub fn Solid::project_to_viewport(
  self : Solid,
  viewport_origin : @geometry.Vector,
  viewport_up~ : @geometry.Vector = @geometry.Vector::new(0, 0, 1),
  look_at? : @geometry.Vector,
  focus? : Double,
) -> DrawingViewOutput raise {
  drawing_view_of(Solid(self), viewport_origin, viewport_up, look_at, focus)
}

///|
/// See `Shape::drawing_view`.
pub fn Compound::drawing_view(
  self : Compound,
  viewpoint : @geometry.Vector,
  up~ : @geometry.Vector = @geometry.Vector::new(0, 0, 1),
  look_at? : @geometry.Vector,
  focus? : Double,
) -> DrawingViewOutput raise {
  drawing_view_of(Compound(self), viewpoint, up, look_at, focus)
}

///|
/// Deprecated name of `drawing_view`.
pub fn Compound::project_to_viewport(
  self : Compound,
  viewport_origin : @geometry.Vector,
  viewport_up~ : @geometry.Vector = @geometry.Vector::new(0, 0, 1),
  look_at? : @geometry.Vector,
  focus? : Double,
) -> DrawingViewOutput raise {
  drawing_view_of(Compound(self), viewport_origin, viewport_up, look_at, focus)
}

///|
/// See `Shape::drawing_view`.
pub fn Face::drawing_view(
  self : Face,
  viewpoint : @geometry.Vector,
  up~ : @geometry.Vector = @geometry.Vector::new(0, 0, 1),
  look_at? : @geometry.Vector,
  focus? : Double,
) -> DrawingViewOutput raise {
  drawing_view_of(Face(self), viewpoint, up, look_at, focus)
}

///|
/// See `Shape::drawing_view`.
pub fn Shell::drawing_view(
  self : Shell,
  viewpoint : @geometry.Vector,
  up~ : @geometry.Vector = @geometry.Vector::new(0, 0, 1),
  look_at? : @geometry.Vector,
  focus? : Double,
) -> DrawingViewOutput raise {
  drawing_view_of(Shell(self), viewpoint, up, look_at, focus)
}

///|
/// See `Shape::drawing_view`.
pub fn Edge::drawing_view(
  self : Edge,
  viewpoint : @geometry.Vector,
  up~ : @geometry.Vector = @geometry.Vector::new(0, 0, 1),
  look_at? : @geometry.Vector,
  focus? : Double,
) -> DrawingViewOutput raise {
  drawing_view_of(Edge(self), viewpoint, up, look_at, focus)
}

///|
/// See `Shape::drawing_view`.
pub fn Wire::drawing_view(
  self : Wire,
  viewpoint : @geometry.Vector,
  up~ : @geometry.Vector = @geometry.Vector::new(0, 0, 1),
  look_at? : @geometry.Vector,
  focus? : Double,
) -> DrawingViewOutput raise {
  drawing_view_of(Wire(self), viewpoint, up, look_at, focus)
}

// ---------------------------------------------------------------------------
// Assemblies and file errors

///|
/// A file or the directory for it is missing (Python's FileNotFoundError);
/// the payload is the path.
pub(all) suberror FileNotFoundError {
  FileNotFoundError(String)
}

///|
pub impl Show for FileNotFoundError with fn output(self, logger) {
  match self {
    FileNotFoundError(path) => logger.write_string("FileNotFoundError: " + path)
  }
}

///|
/// A shape with assembly children: build123d's `Compound(children=[...])`,
/// which this port's Compound does not carry (it has no parent/children
/// tree). A leaf is a shape without children; a group's shape is the
/// compound of its children's shapes at the group's location. Labels and
/// colours are the shapes' own.
pub(all) struct Assembly {
  shape : Shape
  children : Array[Assembly]
}

///|
/// A leaf: one shape with no assembly children.
pub fn Assembly::leaf(shape : &AnyShape) -> Assembly {
  { shape: Shape::from_any(shape), children: [], }
}

///|
/// A group of assemblies (build123d `Compound(children=..., label=...,
/// color=...)`), placed at `location`.
pub fn Assembly::new(
  children : Array[Assembly],
  label~ : String = "",
  color? : @geometry.Color,
  location? : @geometry.Location,
) -> Assembly raise OcctError {
  let raw = raw_compound(
    children.filter(c => !c.shape.is_empty()).map(c => any_raw(c.shape)),
  )
  // no location at all unless one is given: an identity TopLoc_Location
  // would still make XDE write the group as an instance
  let raw = match location {
    Some(loc) => check(raw_located(raw, loc_parts(loc)))
    None => raw
  }
  let compound : Compound = { data: ShapeData::new(raw), }
  compound.set_label(label)
  compound.set_color(color)
  { shape: Compound(compound), children, }
}

///|
pub fn Assembly::label(self : Assembly) -> String {
  self.shape.label()
}

///|
pub fn Assembly::color(self : Assembly) -> @geometry.Color? {
  self.shape.color()
}

///|
pub fn Assembly::set_label(self : Assembly, label : String) -> Unit {
  self.shape.set_label(label)
}

///|
pub fn Assembly::set_color(self : Assembly, color : @geometry.Color?) -> Unit {
  self.shape.set_color(color)
}

///|
/// The shape's location (relative to the parent assembly).
pub fn Assembly::location(self : Assembly) -> @geometry.Location {
  location_of_raw(raw_of(self.shape))
}

///|
/// The nodes in pre-order with the index of each one's parent (-1 for the
/// first), as build123d's `PreOrderIter`.
pub fn Assembly::pre_order(self : Assembly) -> Array[(Assembly, Int32)] {
  let out = []
  fn walk(node : Assembly, parent : Int32) {
    let index = out.length()
    out.push((node, parent))
    for child in node.children {
      walk(child, index)
    }
  }

  walk(self, -1)
  out
}

///|
/// Any shape as the `Shape` enum, sharing its attributes (label, colour).
pub fn Shape::from_any(shape : &AnyShape) -> Shape {
  Shape::of_data(raw_type(any_raw(shape)), shape.shape_data())
}

///|
/// The shape mapped by the affine transformation `matrix` (three rows of
/// four: the linear part, then the translation). Similarities keep the
/// curve types; non-uniform scales go through BRepBuilderAPI_GTransform.
pub fn io_affine_transform(
  shape : &AnyShape,
  matrix : Array[Double],
) -> Shape raise {
  if matrix.length() != 12 {
    raise @geometry.ValueError("affine_transform: 12 values expected")
  }
  let raw = raw_affine_transform(any_raw(shape), FixedArray::from_array(matrix))
  if raw_is_null(raw) {
    raise OcctError(last_error())
  }
  Shape::of_data(raw_type(raw), ShapeData::new(raw))
}
