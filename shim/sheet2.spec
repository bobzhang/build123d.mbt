# build123d sheet metal miter and reliefs: parameter-space reshaping (shim/sheet2_shim.cpp).
shape tp_sheet2_uv_face(shape face)                               # Face.uv_face: the boundary pcurves as a face on Plane.XY (x = u, y = v)
shape tp_sheet2_lift(shape planar, doubles map)                   # UVFrame.lift: map[6] (a, b, u0, c, d, v0): u = a x + b y + u0, v = c x + d y + v0
shape tp_sheet2_write_face(shape target, shape planar, doubles map)   # UVFrame(target, map).write_face: one face on the target's surface
