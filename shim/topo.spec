# Core: structure, placement, properties, booleans, primitives, meshing, export.
# --- structure
shape tp_empty_compound()                                   # TopoDS_Compound with no children
shape tp_make_compound(shapes items)                        # TopoDS_Builder compound of items
int tp_nb_children(shape s)                                 # TopoDS_Iterator count
shape tp_child(shape s, int index)                          # index-th child (TopoDS_Iterator order)
shape tp_entities(shape s, int kind)                        # compound of unique sub-shapes (build123d's _topods_entities)
shape tp_wire_edges(shape s)                                # compound of a wire's edges in Wire.edges() order
int tp_shape_type(shape s)                                  # TopAbs_ShapeEnum
bool tp_is_same(shape a, shape b)
bool tp_is_equal(shape a, shape b)
int64 tp_hash(shape s)                                      # std::hash<TopoDS_Shape> (OCP's __hash__)
int tp_orientation(shape s)                                 # TopAbs_Orientation
shape tp_oriented(shape s, int orientation)
# --- placement (a location travels as 13 gp_Trsf parts: scale, matrix 3x3, translation)
void tp_location(shape s, doubles parts)                    # parts := s.Location()
shape tp_located(shape s, doubles parts)                    # s.Located(loc)
shape tp_moved(shape s, doubles parts)                      # s.Moved(loc)
void tp_set_location(shape s, doubles parts)                # s.Location(loc), in place
void tp_move(shape s, doubles parts)                        # s.Move(loc), in place
shape tp_transform(shape s, doubles parts, bool copy)       # BRepBuilderAPI_Transform
shape tp_mirror(shape s, doubles ax2)                       # BRepBuilderAPI_Transform with gp_Trsf::SetMirror(gp_Ax2)
shape tp_scale(shape s, double x, double y, double z, double factor)   # BRepBuilderAPI_Transform with SetScale
# --- properties
bool tp_gprops(shape s, int kind, doubles out)              # kind 0 linear, 1 surface, 2 volume; out[16]: mass, centre, inertia 3x3, static moments
bool tp_principal(shape s, int kind, doubles out)           # out[12]: moments, axes 1..3
double tp_radius_of_gyration(shape s, int kind, doubles axis)
int tp_bbox(shape s, bool optimal, doubles out)             # 1 box, 2 empty, 0 error; out[7]: Get() extents, gap
bool tp_is_valid(shape s)
shape tp_fix(shape s)                                       # ShapeFix_Shape
shape tp_clean(shape s)                                     # ShapeUpgrade_UnifySameDomain(s, true, true, true), no internal edges
bool tp_is_degenerated(shape edge)
int tp_geom_type(shape s)                                   # BRepAdaptor curve/surface GetType(), -1 for other shapes
# --- booleans
shape tp_boolean(int op, shapes args, shapes tools, double fuzzy, bool glue)   # op 0 fuse, 1 cut, 2 common
bool tp_distance(shape a, shape b, doubles out)            # out[7]: value, point on a, point on b
# --- vertex
shape tp_make_vertex(double x, double y, double z)
void tp_vertex_point(shape s, doubles out)
# --- edge curves (BRepAdaptor_Curve)
void tp_edge_range(shape e, doubles out)                    # first and last parameter
double tp_edge_curve_length(shape e)                        # GCPnts_AbscissaPoint::Length
double tp_edge_param_at_length(shape e, double length)      # GCPnts_AbscissaPoint(c, length, c.FirstParameter())
void tp_edge_d1(shape e, double u, doubles out)             # out[6]: point, first derivative
# --- faces
bool tp_face_is_planar(shape f, double tolerance)           # GeomLib_IsPlanarSurface(BRep_Tool::Surface(f), tol)
void tp_face_normal_uv_min(shape f, doubles out)            # out[6]: BRepGProp_Face normal at (u_min, v_min): point, normal
void tp_face_position(shape f, double u, double v, doubles out)   # surface point at normalised (u, v) of the UV bounds
bool tp_face_axis_of_rotation(shape f, doubles out)         # Face.axis_of_rotation: out[6] position, direction; false if none
# --- solids (a plane travels as gp_Ax2: origin, z direction, x direction)
shape tp_make_box(doubles ax2, double length, double width, double height)
shape tp_make_cone(doubles ax2, double r1, double r2, double height, double angle)
shape tp_make_cylinder(doubles ax2, double radius, double height, double angle)
shape tp_make_sphere(doubles ax2, double radius, double angle1, double angle2, double angle3)
shape tp_make_torus(doubles ax2, double major, double minor, double angle1, double angle2, double angle3)
shape tp_make_wedge(doubles ax2, double dx, double dy, double dz, double xmin, double zmin, double xmax, double zmax)
shape tp_fillet(shape s, shapes edges, double radius)       # BRepFilletAPI_MakeFillet
shape tp_chamfer(shape s, shapes edges, shapes faces, double d1, double d2)   # BRepFilletAPI_MakeChamfer, one face per edge
shape tp_edge_first_face(shape s, shape edge)               # first face of `edge` in s's edge->face map
# --- export
# --- meshing: results go to a buffer read with tp_buffer
int tp_tessellate(shape s, double tolerance, double angular_tolerance)   # Shape.tessellate; buffer: nv, nt, xyz * nv, ijk * nt; returns its length
int tp_edge_polylines(shape s, double tolerance, double angular_tolerance) # buffer: count, then per edge: n, xyz * n
void tp_buffer(doubles out, int length)                      # copy (at most length of) the last buffer out
bool tp_export_step(shape s, string path)
bool tp_export_stl(shape s, string path, double tolerance, double angular_tolerance, bool ascii)
