# build123d constructors and sweeps (shim/make_shim.cpp).
# --- edges and wires (angles in degrees; a plane travels as gp_Ax2)
shape tp_make_line(doubles points)                          # points[6]: start, end
shape tp_make_circle(doubles ax2, double radius, double start, double end, bool ccw)   # start == end: full circle
shape tp_make_ellipse(doubles ax2, double x_radius, double y_radius, double start, double end, bool ccw)
shape tp_make_three_point_arc(doubles points)               # points[9]
shape tp_make_tangent_arc(doubles points)                   # points[9]: start, tangent, end
shape tp_make_spline(doubles points, int count, doubles tangents, int tangent_count, bool periodic, doubles parameters, int parameter_count, bool scale, double tol)
shape tp_make_bezier(doubles points, int count, doubles weights, int weight_count)
shape tp_make_helix(double pitch, double height, double radius, doubles axis, double angle, bool lefthand)   # axis[6]: centre, normal
bool tp_edge_arc_center(shape e, doubles out)               # false unless a circle or ellipse
bool tp_is_closed(shape s)                                  # BRep_Tool::IsClosed
shape tp_make_wire(shapes edges)                            # build123d Wire._make_wire
shape tp_make_polygon(doubles points, int count)            # BRepBuilderAPI_MakePolygon
# --- faces
shape tp_make_face(shape outer, shapes inners)              # Face(outer_wire, inner_wires), planar
shape tp_make_plane_face(doubles ax2, double width, double height)   # Face.make_rect
shape tp_outer_wire(shape face)                             # BRepTools::OuterWire
# --- sweeps
shape tp_extrude(shape s, double x, double y, double z)     # build123d _extrude_topods_shape
shape tp_revolve(shape s, doubles axis, double angle)       # BRepPrimAPI_MakeRevol; axis[6], angle in degrees
shape tp_loft(shapes sections, bool filled, bool ruled)     # BRepOffsetAPI_ThruSections of vertices and wires
shape tp_sweep(shape profile, shape path, bool make_solid, int transition, int frame, doubles direction, double tolerance)   # one wire of Solid.sweep
