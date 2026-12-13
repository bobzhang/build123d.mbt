# build123d one_d: Edge and Wire operations (shim/one_d_shim.cpp).
# --- evaluation (s: an edge, BRepAdaptor_Curve, or a wire, BRepAdaptor_CompCurve)
void tp_curve_dn(shape e, double u, int order, doubles out)  # out[3]: an edge curve's DN(u, order)
void tp_curve_value(shape s, double u, doubles out)          # out[3]
void tp_curve_range(shape s, doubles out)                    # out[2]: first, last parameter
int tp_frame_location(shape s, double u, bool corrected, bool has_x_dir, doubles x_dir, doubles out)   # out[13] trsf parts; 0 error, 1 done, 2 bad x_dir (out[0..2] tangent)
int tp_deflection_params(shape s, double deflection)          # buffer: parameters; returns count, -1 on error
double tp_edge_length_between(shape e, double u1, double u2)  # GCPnts_AbscissaPoint::Length(c, u1, u2)
double tp_vertex_param(shape v, shape e)                      # BRep_Tool::Parameter
bool tp_edge_project_param(shape e, doubles point, doubles out)   # out[1]: projected parameter folded into the range
bool tp_wire_param_at(shape w, doubles point, doubles out)    # out[2]: comp-curve parameter, distance
bool tp_wire_distance_along(shape w, doubles point, doubles out)  # out[1]: distance along the wire to the nearest point
bool tp_curve_normal(shape s, doubles out)                    # out[3]
bool tp_edge_radius(shape e, doubles out)                     # out[1]
# --- edges (angles in degrees; a plane travels as gp_Ax2)
shape tp_edge_reversed_rebuilt(shape e)                       # the reversed curve between the reversed parameters
shape tp_edge_trim(shape e, double u1, double u2)             # MakeEdge(BRep_Tool::Curve(e), u1, u2)
shape tp_edge_trim_to_length(shape e, double u, double length)   # signed length from parameter u
shape tp_edge_from_axis(doubles axis)                         # axis[6]: an unbounded Geom_Line edge
shape tp_make_parabola(doubles ax2, double focal, double start, double end, bool ccw)
shape tp_make_hyperbola(doubles ax2, double x_radius, double y_radius, double start, double end, bool ccw)
shape tp_make_bspline(doubles poles, int count, doubles weights, int weight_count, doubles knots, doubles mults, int knot_count, int degree, bool periodic)
shape tp_make_spline_approx(doubles points, int count, double tol, bool smoothing, doubles weights, int min_deg, int max_deg)
int tp_intersect_2d(shape a, shape b, bool has_b, doubles ax2, double tol)   # buffer: x, y on the plane per crossing; returns length
shape tp_section(shape a, shape b)                            # BRepAlgoAPI_Section
shape tp_plane_face(doubles ax2)                              # unbounded planar face
# --- analytic recognition
int tp_canonical_curve(shape e, double tol, doubles out)      # 1 line, 2 circle (out[10]: ax2, radius), 0 neither
shape tp_conic_edge(bool ellipse, doubles ax2, double r1, double r2, doubles points, bool closed)   # points[12]: start, middle, end, quarter
bool tp_ellipse_through(shape e, doubles plane, double tol, doubles out)   # out[11]: ax2, major, minor
bool tp_analytic_subset(shape outer, doubles points, bool inner_closed, double tol)   # points[15]
shape tp_extended_to(shape base, doubles points, double tol, double base_length)   # null without error when not mergeable
int tp_curve_data(shape e)                                    # buffer: the curve's defining values; returns length
shape tp_offset_basis(shape e)                                # edge of an offset curve's basis curve
# --- offsets and wires
shape tp_offset_2d(shape wire, int kind, double distance, bool on_plane, doubles ax2)   # kind 0 arc, 1 intersection, 2 tangent
shape tp_offset_to_bspline(shape e)                           # GeomConvert_ApproxCurve of an offset edge
shape tp_connect_edges(shapes edges, double tol)              # compound of ShapeAnalysis_FreeBounds wires
shape tp_stitch(shape a, shape b)
shape tp_make_wire_in_turn(shapes edges)                      # BRepBuilderAPI_MakeWire adding each edge in turn
shape tp_fix_degenerate_edges(shape w, double precision)      # ShapeFix_Wireframe
shape tp_wire_to_bspline(shape w)                             # GeomConvert_CompCurveToBSplineCurve
shape tp_chamfer_2d(shape wire, shapes vertices, double d1, double d2, shape reference, bool has_reference)
shape tp_2tan_rad_arcs(shape e1, shape e2, double radius)     # compound: both arcs of each tangent circle on XY
shape tp_split_edge_at(shape e, doubles point)                # compound of the pieces (BOPAlgo_Splitter)
shape tp_project_wire(shape w, shape target, bool parallel, doubles v)   # compound of wires oriented as w
int tp_convexity(shape e, shape parent)                       # 0 convex, 1 concave, 2 smooth, 3 saddle, -1 error
shape tp_first_vertex(shape e)                                # TopExp::FirstVertex (the curve's first, ignoring orientation)
