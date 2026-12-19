// build123d's notebook display (jupyter_tools.py shape_to_html,
// vtk_tools.py to_vtk_poly_data / to_vtkpoly_string, template_render.js):
// a shape tessellated and rendered in the browser with vtk.js.
//
// The page is template_render.js with the data inline: a JSON list of one
// actor whose "shape" is the mesh as a VTK XML PolyData document, its
// colour (build123d's DEFAULT_COLOR), position and orientation. vtk.js is
// loaded from unpkg.com by the script, as in build123d.
//
// Differences from build123d (which builds the mesh with VTK):
// - There is no MoonBit VTK. `to_vtk_poly_data` returns the same data as
//   plain arrays (`VtkPolyData`: points, triangles, point and cell normals),
//   computed as vtkTriangleFilter + vtkPolyDataNormals (feature angle 360,
//   which splits every edge, so each triangle gets its own three points with
//   its normal) would. VTK keeps a point that only one triangle uses and
//   appends the copies; here every triangle has fresh points, the same
//   geometry and shading in another point order. vtkPolyDataNormals'
//   consistency reordering is not done (OpenCascade's face triangulations
//   are already consistently oriented). There are no lines or vertices, as
//   in build123d (edges and wires show nothing). The "LineWidth" field data
//   (never written by build123d, whose width is always 1) is left out.
// - The XML is written in VTK's ascii format (vtkXMLPolyDataWriter writes
//   compressed base64 appended data); vtk.js reads both.
// - `shape_to_html` returns the HTML text (build123d an IPython HTML
//   object); its div id is derived from the data and a call counter rather
//   than a random UUID, or given as `div_id`. `to_html` wraps it in a whole
//   page and `export_html` writes that page to a file.

///|
/// build123d's DEFAULT_COLOR, as json.dumps writes it.
let default_color_json : String = "[1, 0.8, 0, 1]"

///|
/// template_render.js, verbatim; `$div_id`, `$data` and `$ratio` are
/// substituted.
let template_js : String =
  #|function render(data, div_id, ratio){
  #|
  #|    // Initial setup
  #|    const renderWindow = vtk.Rendering.Core.vtkRenderWindow.newInstance();
  #|    const renderer = vtk.Rendering.Core.vtkRenderer.newInstance({ background: [1, 1, 1 ] });
  #|    renderWindow.addRenderer(renderer);
  #|
  #|    // iterate over all children children
  #|    for (var el of data){
  #|        var trans = el.position;
  #|        var rot = el.orientation;
  #|        var rgba = el.color;
  #|        var shape = el.shape;
  #|
  #|        // load the inline data
  #|        var reader = vtk.IO.XML.vtkXMLPolyDataReader.newInstance();
  #|        const textEncoder = new TextEncoder();
  #|        reader.parseAsArrayBuffer(textEncoder.encode(shape));
  #|
  #|        // setup actor,mapper and add
  #|        const mapper = vtk.Rendering.Core.vtkMapper.newInstance();
  #|        mapper.setInputConnection(reader.getOutputPort());
  #|        mapper.setResolveCoincidentTopologyToPolygonOffset();
  #|        mapper.setResolveCoincidentTopologyPolygonOffsetParameters(0.5,100);
  #|
  #|        const actor = vtk.Rendering.Core.vtkActor.newInstance();
  #|        actor.setMapper(mapper);
  #|
  #|        // set color and position
  #|        actor.getProperty().setColor(rgba.slice(0,3));
  #|        actor.getProperty().setOpacity(rgba[3]);
  #|
  #|        actor.rotateZ(rot[2]*180/Math.PI);
  #|        actor.rotateY(rot[1]*180/Math.PI);
  #|        actor.rotateX(rot[0]*180/Math.PI);
  #|
  #|        actor.setPosition(trans);
  #|
  #|        renderer.addActor(actor);
  #|
  #|    };
  #|
  #|    renderer.resetCamera();
  #|
  #|    const openglRenderWindow = vtk.Rendering.OpenGL.vtkRenderWindow.newInstance();
  #|    renderWindow.addView(openglRenderWindow);
  #|
  #|    // Get the div container    
  #|    const container = document.getElementById(div_id);
  #|    const dims = container.parentElement.getBoundingClientRect();
  #|
  #|    openglRenderWindow.setContainer(container);
  #|
  #|    // handle size
  #|    if (ratio){
  #|        openglRenderWindow.setSize(dims.width, dims.width*ratio);
  #|    }else{
  #|        openglRenderWindow.setSize(dims.width, dims.height);
  #|    };
  #|
  #|    // Interaction setup
  #|    const interact_style = vtk.Interaction.Style.vtkInteractorStyleManipulator.newInstance();
  #|
  #|    const manips = {
  #|        rot: vtk.Interaction.Manipulators.vtkMouseCameraTrackballRotateManipulator.newInstance(),
  #|        pan: vtk.Interaction.Manipulators.vtkMouseCameraTrackballPanManipulator.newInstance(),
  #|        zoom1: vtk.Interaction.Manipulators.vtkMouseCameraTrackballZoomManipulator.newInstance(),
  #|        zoom2: vtk.Interaction.Manipulators.vtkMouseCameraTrackballZoomManipulator.newInstance(),
  #|        roll: vtk.Interaction.Manipulators.vtkMouseCameraTrackballRollManipulator.newInstance(),
  #|    };
  #|
  #|    manips.zoom1.setControl(true);
  #|    manips.zoom2.setScrollEnabled(true);
  #|    manips.roll.setShift(true);
  #|    manips.pan.setButton(2);
  #|
  #|    for (var k in manips){
  #|        interact_style.addMouseManipulator(manips[k]);
  #|    };
  #|
  #|    const interactor = vtk.Rendering.Core.vtkRenderWindowInteractor.newInstance();
  #|    interactor.setView(openglRenderWindow);
  #|    interactor.initialize();
  #|    interactor.bindEvents(container);
  #|    interactor.setInteractorStyle(interact_style);
  #|
  #|    // Orientation marker
  #|
  #|    const axes = vtk.Rendering.Core.vtkAnnotatedCubeActor.newInstance();
  #|    axes.setXPlusFaceProperty({text: '+X'});
  #|    axes.setXMinusFaceProperty({text: '-X'});
  #|    axes.setYPlusFaceProperty({text: '+Y'});
  #|    axes.setYMinusFaceProperty({text: '-Y'});
  #|    axes.setZPlusFaceProperty({text: '+Z'});
  #|    axes.setZMinusFaceProperty({text: '-Z'});
  #|
  #|    const orientationWidget = vtk.Interaction.Widgets.vtkOrientationMarkerWidget.newInstance({
  #|        actor: axes,
  #|        interactor: interactor });
  #|    orientationWidget.setEnabled(true);
  #|    orientationWidget.setViewportCorner(vtk.Interaction.Widgets.vtkOrientationMarkerWidget.Corners.BOTTOM_LEFT);
  #|    orientationWidget.setViewportSize(0.2);
  #|
  #|};
  #|
  #|
  #|new Promise(
  #|  function(resolve, reject)
  #|  {
  #|    if (typeof(require) !== "undefined" ){
  #|        require.config({
  #|         "paths": {"vtk": "https://unpkg.com/vtk"},
  #|        });
  #|        require(["vtk"], resolve, reject);
  #|    } else if ( typeof(vtk) === "undefined" ){
  #|        var script = document.createElement("script");
  #|    	script.onload = resolve;
  #|    	script.onerror = reject;
  #|    	script.src = "https://unpkg.com/vtk.js";
  #|    	document.head.appendChild(script);
  #|    } else { resolve() };
  #| }
  #|).then(() => {
  #|    // data, div_id and ratio are templated by python
  #|    const div_id = "$div_id";
  #|    const data = $data;
  #|    const ratio = $ratio;
  #|
  #|    render(data, div_id, ratio);
  #|});

///|
/// A triangle mesh in VTK's terms (build123d `to_vtk_poly_data`, which
/// returns a vtkPolyData): points, triangles of point indices, and with
/// `normals` the normal of each point and of each triangle.
pub struct VtkPolyData {
  points : Array[@geometry.Vector]
  triangles : Array[(Int32, Int32, Int32)]
  /// one per point; empty without normals
  point_normals : Array[@geometry.Vector]
  /// one per triangle; empty without normals
  cell_normals : Array[@geometry.Vector]
}

///|
/// The unit normal of a triangle (vtkPolygon::ComputeNormal); zero when it
/// is degenerate.
fn triangle_normal(
  a : @geometry.Vector,
  b : @geometry.Vector,
  c : @geometry.Vector,
) -> @geometry.Vector {
  let n = (b - a).cross(c - a)
  let length = n.length()
  if length == 0.0 {
    n
  } else {
    n.divide(length)
  }
}

///|
/// The shape as a triangle mesh (build123d `to_vtk_poly_data`): faces
/// triangulated with relative deflection `tolerance` (default 1e-3) and
/// `angular_tolerance` (default 0.1 radians); a face without a
/// triangulation is left out. With `normals` each triangle gets its own
/// points, all with the triangle's normal (vtkPolyDataNormals with a
/// feature angle of 360).
pub fn to_vtk_poly_data(
  shape : &@topology.AnyShape,
  tolerance? : Double,
  angular_tolerance? : Double,
  normals~ : Bool = false,
) -> VtkPolyData raise {
  if @topology.Shape::of_any(shape).is_empty() {
    raise @geometry.ValueError("Cannot convert an empty shape")
  }
  let (vertices, triangles, _) = @topology.io_mesh_shape(
    shape,
    @geometry.Location::identity(),
    tolerance.unwrap_or(1.0e-3),
    angular_tolerance.unwrap_or(0.1),
  )
  if !normals {
    return { points: vertices, triangles, point_normals: [], cell_normals: [], }
  }
  let points = []
  let flat = []
  let point_normals = []
  let cell_normals = []
  for t in triangles {
    let (a, b, c) = (vertices[t.0], vertices[t.1], vertices[t.2])
    let n = triangle_normal(a, b, c)
    let first = points.length()
    points.push(a)
    points.push(b)
    points.push(c)
    flat.push((first, first + 1, first + 2))
    point_normals.push(n)
    point_normals.push(n)
    point_normals.push(n)
    cell_normals.push(n)
  }
  { points, triangles: flat, point_normals, cell_normals, }
}

///|
/// A single-precision value as VTK's ascii writer gives it.
fn f32(v : Double) -> String {
  Float::from_double(v).to_string()
}

///|
fn vector_array(
  out : StringBuilder,
  name : String,
  values : Array[@geometry.Vector],
) -> Unit {
  out.write_string(
    "        <DataArray type=\"Float32\" Name=\"\{name}\" NumberOfComponents=\"3\" format=\"ascii\">\n",
  )
  for v in values {
    out.write_string("          \{f32(v.x)} \{f32(v.y)} \{f32(v.z)}\n")
  }
  out.write_string("        </DataArray>\n")
}

///|
fn cell_array(
  out : StringBuilder,
  tag : String,
  connectivity : Array[Int32],
  offsets : Array[Int32],
) -> Unit {
  out.write_string("      <\{tag}>\n")
  for item in [("connectivity", connectivity), ("offsets", offsets)] {
    let (name, values) = item
    out.write_string(
      "        <DataArray type=\"Int64\" Name=\"\{name}\" format=\"ascii\">\n",
    )
    if !values.is_empty() {
      out.write_string("          ")
      out.write_string(values.map(v => v.to_string()).join(" "))
      out.write_string("\n")
    }
    out.write_string("        </DataArray>\n")
  }
  out.write_string("      </\{tag}>\n")
}

///|
/// The mesh as a VTK XML PolyData document (vtkXMLPolyDataWriter's
/// output, in its ascii format).
pub fn VtkPolyData::to_xml(self : VtkPolyData) -> String {
  let out = StringBuilder()
  out.write_string("<?xml version=\"1.0\"?>\n")
  out.write_string(
    "<VTKFile type=\"PolyData\" version=\"1.0\" byte_order=\"LittleEndian\" header_type=\"UInt64\">\n",
  )
  out.write_string("  <PolyData>\n")
  out.write_string(
    "    <Piece NumberOfPoints=\"\{self.points.length()}\" NumberOfVerts=\"0\" NumberOfLines=\"0\" NumberOfStrips=\"0\" NumberOfPolys=\"\{self.triangles.length()}\">\n",
  )
  if self.point_normals.is_empty() {
    out.write_string("      <PointData>\n      </PointData>\n")
  } else {
    out.write_string("      <PointData Normals=\"Normals\">\n")
    vector_array(out, "Normals", self.point_normals)
    out.write_string("      </PointData>\n")
  }
  if self.cell_normals.is_empty() {
    out.write_string("      <CellData>\n      </CellData>\n")
  } else {
    out.write_string("      <CellData Normals=\"Normals\">\n")
    vector_array(out, "Normals", self.cell_normals)
    out.write_string("      </CellData>\n")
  }
  out.write_string("      <Points>\n")
  vector_array(out, "Points", self.points)
  out.write_string("      </Points>\n")
  for tag in ["Verts", "Lines", "Strips"] {
    cell_array(out, tag, [], [])
  }
  let connectivity = []
  let offsets = []
  for t in self.triangles {
    connectivity.push(t.0)
    connectivity.push(t.1)
    connectivity.push(t.2)
    offsets.push(connectivity.length())
  }
  cell_array(out, "Polys", connectivity, offsets)
  out.write_string("    </Piece>\n")
  out.write_string("  </PolyData>\n")
  out.write_string("</VTKFile>\n")
  out.to_string()
}

///|
/// The shape's mesh, with normals, as a VTK XML PolyData document (build123d
/// `to_vtkpoly_string`).
pub fn to_vtkpoly_string(
  shape : &@topology.AnyShape,
  tolerance~ : Double = 1.0e-3,
  angular_tolerance~ : Double = 0.1,
) -> String raise {
  to_vtk_poly_data(shape, tolerance~, angular_tolerance~, normals=true).to_xml()
}

///|
/// A JSON string literal as Python's json.dumps writes it (non-ASCII
/// escaped).
fn json_string(s : String) -> String {
  let out = StringBuilder()
  out.write_char('"')
  for c in s {
    match c {
      '"' => out.write_string("\\\"")
      '\\' => out.write_string("\\\\")
      '\n' => out.write_string("\\n")
      '\r' => out.write_string("\\r")
      '\t' => out.write_string("\\t")
      _ => {
        let code = c.to_int()
        if code < 0x20 || code > 0x7e {
          let hex = (code + 0x10000).to_string(radix=16)
          out.write_string(
            "\\u" + hex.exact_view(start=hex.length() - 4).to_owned(),
          )
        } else {
          out.write_char(c)
        }
      }
    }
  }
  out.write_char('"')
  out.to_string()
}

///|
let html_counter : Ref[Int32] = Ref(0)

///|
/// "shape-" and eight hex digits, from the data and a call counter (FNV-1a).
fn make_div_id(data : String) -> String {
  html_counter.val += 1
  let mut h = 0x811c9dc5U
  for c in data + html_counter.val.to_string() {
    h = (h ^ c.to_int().reinterpret_as_uint()) * 0x01000193U
  }
  let hex = (h.to_uint64() + 0x100000000UL).to_string(radix=16)
  "shape-" + hex.exact_view(start=1).to_owned()
}

///|
/// The HTML that displays the shape with vtk.js (build123d
/// `shape_to_html`): a div and template_render.js with the tessellated
/// shape inline, in build123d's DEFAULT_COLOR, 0.5 as high as it is wide.
pub fn shape_to_html(
  shape : &@topology.AnyShape,
  div_id? : String,
) -> String raise {
  let payload = "[{\"shape\": \{json_string(to_vtkpoly_string(shape))}, \"color\": \{default_color_json}, \"position\": [0, 0, 0], \"orientation\": [0, 0, 0]}]"
  let div_id = match div_id {
    Some(id) => id
    None => make_div_id(payload)
  }
  let code = substitute(template_js, [
    ("div_id", div_id),
    ("ratio", "0.5"),
    ("data", payload),
  ])
  "<div id=\{div_id}></div><script>\{code}</script>"
}

///|
/// string.Template.substitute: each `$name` replaced in one pass, so a
/// value holding `$data` etc. is not expanded again.
fn substitute(template : String, values : Array[(String, String)]) -> String {
  let out = StringBuilder()
  let mut rest = template.view()
  while rest.find("$") is Some(i) {
    out.write_view(rest.view(end_offset=i))
    rest = rest.view(start_offset=i + 1)
    match values.iter().find_first(kv => rest.has_prefix(kv.0)) {
      Some((name, value)) => {
        out.write_string(value)
        rest = rest.view(start_offset=name.length())
      }
      None => out.write_char('$')
    }
  }
  out.write_view(rest)
  out.to_string()
}

///|
/// A whole HTML page showing the shape: `shape_to_html` in a page's body.
pub fn to_html(
  shape : &@topology.AnyShape,
  title~ : String = "build123d",
  div_id? : String,
) -> String raise {
  let title = title
    .replace_all(old="&", new="&amp;")
    .replace_all(old="<", new="&lt;")
    .replace_all(old=">", new="&gt;")
  let body = shape_to_html(shape, div_id?)
  "<!DOCTYPE html>\n<html>\n<head>\n<meta charset=\"utf-8\">\n<title>\{title}</title>\n</head>\n<body>\n\{body}\n</body>\n</html>\n"
}

///|
/// Write `to_html`'s page to `file_path`.
pub fn export_html(
  shape : &@topology.AnyShape,
  file_path : String,
  title~ : String = "build123d",
) -> Unit raise {
  @topology.write_file(file_path, @utf8.encode(to_html(shape, title~)))
}
