# build123d two_d: the rest of Face, Shell and Mixin2D (shim/two_d_shim.cpp).
# --- surface queries (u, v are the surface's own parameters)
void tp_face_uv_bounds(shape f, doubles out)                 # out[4]: u min, u max, v min, v max (BRepTools::UVBounds)
bool tp_face_project_uv(shape f, doubles point, doubles out) # GeomAPI_ProjectPointOnSurf: out[2] u, v
void tp_face_normal_raw(shape f, double u, double v, doubles out)   # BRepGProp_Face::Normal: out[6] point, normal
void tp_face_d1(shape f, double u, double v, doubles out)    # surface D1: out[9] point, du, dv
void tp_face_dn(shape f, double u, double v, int nu, int nv, doubles out)   # BRepAdaptor_Surface::DN: out[3]
void tp_face_value_of_uv(shape f, doubles point, double tolerance, doubles out)   # ShapeAnalysis_Surface: out[5] u, v, gap, u period, v period (0: none)
bool tp_face_plane(shape f, double tolerance, doubles out)   # GeomLib_IsPlanarSurface: out[9] origin, z, x
void tp_face_plane_dirs(shape f, doubles out)                # Plane(face) directions: out[6] x, z
bool tp_face_classify_uv(shape f, double u, double v, double tolerance)   # BRepClass_FaceClassifier IN or ON
bool tp_face_point_on(shape f, doubles point, double tolerance)   # BRepClass3d_SolidClassifier IsOnAFace
void tp_face_surface_info(shape f, doubles out)              # out[8]: radius, torus radii, cone semi-angle, extrusion dir, has extrusion
void tp_face_pcurve_bounds(shape f, doubles out)             # uv bounds of the face's boundary pcurves: out[4]
bool tp_is_seam(shape edge, shape face)                      # ShapeAnalysis_Edge::IsSeam
# --- faces
shape tp_plane_face(doubles ax2)                             # Face(Plane): an unbounded planar face
shape tp_face_add_holes(shape f, shapes wires)               # BRepBuilderAPI_MakeFace(f) + Add(wire)
shape tp_remove_subshapes(shape s, shapes subs)              # BRepTools_ReShape Remove + Apply
shape tp_complemented(shape s)                               # TopoDS_Shape::Complemented
shape tp_face_on_surface(shape surface_face, shape outer, shapes inners)   # build123d _make_topods_face_on_surface
shape tp_filling(shapes support_edges, shapes supports, doubles orders, shapes edges, shapes interior, doubles points, int point_count, bool staged)   # BRepOffsetAPI_MakeFilling
shape tp_make_bezier_surface(doubles points, int rows, int cols, doubles weights, int weight_count)
shape tp_make_points_surface(doubles points, int rows, int cols, double tol, bool smooth, doubles smoothing, int min_deg, int max_deg)   # GeomAPI_PointsToBSplineSurface
shape tp_ruled_surface(shape a, shape b)                     # BRepFill::Face (edges) or BRepFill::Shell (wires)
# --- sewing and shells
shape tp_sew_faces(shapes faces, double tolerance)           # BRepBuilderAPI_Sewing SewedShape
shape tp_make_shell(shapes faces, double tolerance)          # build123d _make_topods_shell
bool tp_is_manifold(shape s)                                 # Shape.is_manifold
double tp_shell_volume(shape s)                              # ShapeFix_Solid::SolidFromShell volume
# --- offsets, fillets, chamfers
shape tp_surface_offset(shape s, double amount, double tolerance)   # BRepOffset_MakeOffset, skin mode
shape tp_offset_wire_2d(shape w, double distance, int kind)  # BRepOffsetAPI_MakeOffset of a closed wire; compound of wires
shape tp_wire_fillet_2d(shape w, shapes vertices, double radius)    # BRepFilletAPI_MakeFillet2d on the wire's face; outer wire
shape tp_wire_chamfer_2d(shape w, shapes vertices, double d1, double d2, shape reference, bool has_reference)
# --- split, intersect, project
shape tp_split_by_perimeter(shape s, shapes edges, double tolerance)   # compound of (lefts, rights)
int tp_axis_intersections(shape s, doubles axis, double tolerance)     # BRepIntCurveSurface_Inter; buffer: point, normal per hit
shape tp_section(shape a, shape b)                           # BRepAlgoAPI_Section
int tp_contact_points(shape a, shape b, double tolerance)    # BRepExtrema solutions within tolerance; buffer: xyz each
shape tp_project_faces(shape profile, shape target, doubles direction)   # target faces inside the profile's extrusion
# --- sweeps of 1D profiles (frame: 0 corrected, 1 fixed, 2 frenet, 3 normal, 4 binormal, 5 support, 6 guide)
shape tp_sweep_profiles(shapes profiles, shape path, int transition, int frame, doubles direction, shape aux, double tolerance)
shape tp_revolve_wire(shape s, doubles axis, double angle)   # BRepPrimAPI_MakeRevol of a wire of s's edges
