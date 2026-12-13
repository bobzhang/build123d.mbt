# build123d shape-level operations, Mixin3D, Solid, Compound and Vertex extras (shim/three_d_shim.cpp).
# --- booleans, sections and intersections
shape tp_section_op(shapes args, shapes tools)              # BRepAlgoAPI_Section as an operation of _bool_op
shape tp_ocp_section(shape a, shape b)                      # Shape._ocp_section: approximated, pcurves on both
shape tp_infinite_face(doubles ax2)                         # Face(Plane): unbounded planar face
shape tp_line_hits(shape s, doubles axis, double tol)       # faces hit by the line in hit order; buffer: per hit point, normal, distance along, squared distance
int tp_extrema(shape a, shape b, double deflection)         # BRepExtrema_DistShapeShape; buffer: value, n, (p1, p2) * n; returns its length
void tp_face_point_normal(shape f, double u, double v, doubles out)   # out[6]: point, normal at normalised (u, v)
bool tp_edge_geom_equal(shape a, shape b, double tol)       # Edge.geom_equal by type and sampled points
# --- split
shape tp_split(shape s, shapes tools, doubles planes, int plane_count, bool keep_all)   # planes: 14 values each; compound of pieces, or of (tops, bottoms)
# --- Mixin3D
bool tp_is_inside(shape s, doubles point, double tolerance) # BRepClass3d_SolidClassifier: IN or on a face
shape tp_offset_3d(shape s, shapes openings, double thickness, double tolerance, int kind)   # kind 0 arc, 1 intersection, 2 tangent
shape tp_hollow(shape s, shapes faces, double thickness, double tolerance, int kind)
shape tp_dprism(shape s, shape profile, shapes basis, double taper, bool additive, int mode, double depth, shapes until)   # mode 0 thru all, 1 depth, 2 up to face
# --- Solid
shape tp_thicken(shape s, double depth)                     # BRepOffset_MakeOffset skin, thickening
shape tp_draft(shape s, shapes faces, doubles plane, double angle)   # plane[6]: origin, normal; on failure buffer[0]: face index or -1
shape tp_taper_draft(shape profile, doubles direction, double taper, bool flip_inner)   # null, no error, when the draft doesn't apply
shape tp_taper_loft(shape profile, doubles direction, double taper, bool flip_inner)   # compound of the lofts, outer first
void tp_face_normal_at(shape f, doubles point, doubles out)   # normalised normal where the surface is nearest point
shape tp_twist_extrude(shape outer, shapes inners, doubles axis, double angle, double tolerance)   # axis[6]: center, normal
shape tp_sweep_multi(shapes profiles, shape path, bool make_solid, int frame, doubles direction, shapes guide, double tolerance)
bool tp_has_degenerate_edge(shape s)
shape tp_solid_from_shell(shape shell)                      # ShapeFix_Solid::SolidFromShell
bool tp_is_manifold(shape s)
shape tp_sew(shapes faces, double tolerance)                # BRepBuilderAPI_Sewing
shape tp_convex_hull(doubles points, int count)             # solid of the hull's triangles
# --- copies and transforms
shape tp_copy(shape s)                                      # BRepBuilderAPI_Copy
shape tp_transform_matrix(shape s, doubles m, bool geometry)   # m[12] rows of a 3x4 matrix; transform_geometry / transform_shape
