# build123d's importers and exporters (shim/io_shim.cpp).
# --- files (results of variable size go to the buffer read with tp_buffer)
int tp_read_file(string path)                               # buffer: the bytes; returns the length, -1 if unreadable
bool tp_write_file(string path, string data, int length)    # write length bytes of data
int tp_temp_dir()                                           # mkdtemp; buffer: the path's bytes
int tp_path_kind(string path)                               # 0 missing, 1 file, 2 directory
# --- BREP and STL
shape tp_import_brep(string path, bool binary)              # BRepTools::Read / BinTools::Read
bool tp_export_brep(shape s, string path, bool binary, int version, bool triangulation)   # version 0: current
shape tp_import_stl(string path, double scale)              # RWStl::ReadFile as one triangulated face
# --- STEP (XDE): import builds a node table read one node at a time
int tp_step_read(string path)                               # STEPCAFControl_Reader; returns the node count (pre-order)
shape tp_step_node_shape(int index)
int tp_step_node_info(int index)                            # buffer: parent, has colour, sRGBA, identity, 13 location parts, name length, name bytes
void tp_step_clear()
bool tp_export_step_xde(shapes nodes, doubles meta, string names, string path, double length_unit, int write_pcurves, int precision_mode, string header_name, string timestamp)   # meta[7 per node]; names '\x1f'-terminated
bool tp_export_gltf_xde(shapes nodes, doubles meta, string names, string path, double length_unit, bool binary, double linear_deflection, double angular_deflection)
# --- drawings
shape tp_hlr(shape s, doubles params, int mode)             # HLRBRep_Algo; compound of (visible, hidden) compounds
bool tp_edge_is_subset(shape inner, shape outer, double tolerance, int samples)
shape tp_merge_edges(shape a, shape b, double tolerance)    # null unless on one curve and touching
int tp_edge_export_data(shape e, int mode)                  # buffer: curve data for SVG (mode 0) or DXF (mode 1)
shape tp_export_parts(shape s, int mode)                    # 1 wires not in faces, 2 edges not in wires, 3 wire edges (WireExplorer)
# --- meshes
int tp_mesh_shape(shape s, doubles parts, double linear_deflection, double angular_deflection)   # buffer: nv, nt, skipped, xyz, ijk
shape tp_shape_from_mesh(doubles xyz, int vertex_count, doubles ijk, int triangle_count)   # Mesher._get_shape
shape tp_io_make_bspline(doubles poles, int count, doubles knots, int knot_count, doubles weights, int weight_count, int degree, bool periodic)
shape tp_affine_transform(shape s, doubles m)    # 3x4 affine map, non-uniform scale allowed
bool tp_face_has_surface(shape f)                         # false for a mesh face (import_stl)
