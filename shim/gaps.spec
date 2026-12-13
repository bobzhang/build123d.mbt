# Gaps of earlier ports (shim/gaps_shim.cpp): tessellate_with_uvs, the bend cylinder of _wrap_strip.
int tp_gaps_tessellate_uvs(shape s, double tolerance, double angular_tolerance)   # buffer: nfaces, then per face n, nt, has_uv, arc_w, arc_h, xyz*n, normal*n, uv*n if has_uv, ijk*nt; returns its length
shape tp_gaps_roll_cylinder(doubles frame, double radius)   # frame[9]: axis point, axis, spoke; the cylinder face over its whole u range
