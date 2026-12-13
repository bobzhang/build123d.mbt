# build123d's uv_write.py and the surface helpers of uv_offset.py (shim/uv_shim.cpp).
# Errors build123d raises as ValueError come back as "...ValueError: <message>".
# "face" is the face written onto; the surface is its own, without its
# placement, and written shapes come back placed as the face is.
int tp_uv_periods(shape face, doubles out)                  # out[6]: (along_u, start, period) per periodic direction, u first; the count
void tp_uv_surface_bounds(shape face, doubles out)          # out[4]: the surface's u1 u2 v1 v2
shape tp_uv_lift_affine(shape edge, doubles map)            # _affine_image: map[6] u = m0 x + m1 y + m2, v = m3 x + m4 y + m5
void tp_uv_edge_range(shape edge, doubles out)              # out[2]: the parameter range of the edge's curve
void tp_uv_edge_values(shape edge, doubles params, int count, doubles out)   # out[3 count]: points of the edge's curve
void tp_uv_surface_values(shape face, doubles uvs, int count, doubles out)   # out[3 count]: surface points (unplaced)
void tp_uv_surface_d2(shape face, double u, double v, doubles out)           # out[15]: S_u S_v S_uu S_vv S_uv (unplaced)
shape tp_uv_write_edge(shape face, shape lifted, double tolerance)           # UVFrame._write_edge, placed
shape tp_uv_write_face(shape face, shape lifted, doubles trim, double tolerance)   # UVFrame._write_face; trim[4] u1 u2 v1 v2 (NaN: untrimmed)
shape tp_uv_write_around(shape face, shapes parts, double inner_line, bool along_u, double start, double period, double tolerance)   # end of UVFrame._write_around; inner_line NaN: none
shape tp_uv_punch(shape face, shape lifted, double tolerance)               # UVFrame.punch: compound of the punched face and the islands
shape tp_uv_face(shape face)                                # Face.uv_face
void tp_uv_geodesic(shape face, doubles state, double length, double tolerance, doubles out)   # _geodesic_end: state[4] u v u' v'; out[2]
int tp_uv_surface_info(shape face, doubles out)             # 1 cone: semi angle, ref radius, apex; 2 sphere: radius, centre, x y z dirs; 0 other
shape tp_uv_carrier(shape face)                             # uv_offset._carrier: the whole surface, placed and oriented as the face
shape tp_uv_boundary(shape face, doubles out)               # uv_offset._boundary: compound of the edges; out[0] 1 when at a pole
void tp_uv_pcurve(shape edge, shape face, doubles params, int count, doubles out)   # out[2 + 4 count]: range, then u v du dv per param
shape tp_uv_closed_up(shape wire, double too_short, double meeting, doubles out)   # uv_offset._closed_up; out[0] 1 when the wire was made again
