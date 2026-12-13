# build123d constrained_lines and silhouette (shim/leftover_shim.cpp).
# --- constrained arcs and lines on Plane.XY
# args: kind, n, sagitta (0 short, 1 long, 2 both), arc start, arc end, radius, cx, cy, then (is_edge, tangency, x, y) per input; edges: the edge inputs in order, then the center locus
shape tp_constrained_arcs(shapes edges, doubles args, int count)   # kind 0 2tan+radius, 1 2tan+center_on, 2 3tan, 3 tan+center, 4 tan+radius+center_on; a compound of edges
shape tp_constrained_lines(shapes edges, doubles args, int count)  # kind 0 2tan; 1 tan+angle: args[1..6] axis, args[7] angle (radians); inputs from args[8]
# --- silhouettes (view: a direction, or with eye the eye point)
shape tp_contour_edges(shape face, bool eye, doubles view)     # Contap_Contour's contour as edges on the face (a compound)
int tp_normal_turns_through(shape face, bool eye, doubles view)   # 1 the normal turns through the view, 0 not, -1 error
int tp_front_facing(shape face, bool eye, doubles view)        # 1 the face looks toward the viewer, 0 not, -1 error
shape tp_split_by_edges(shape s, shapes tools)                 # BRepAlgoAPI_Splitter of s by the tools
shape tp_curve_shadow(shape e, doubles plane, doubles dir)     # GeomProjLib::ProjectOnPlane of the trimmed curve along dir (plane as gp_Ax2); null without error when it collapses
shape tp_obb_corners(shape s)     # OrientedBoundBox(s).corners as a compound of vertices, in build123d's order
