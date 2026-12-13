# build123d convexity of faces and of a vertex's corner (shim/convexity_shim.cpp).
int tp_face_convexity(shape f)                          # 0 convex, 1 concave, 2 smooth, 3 saddle; -1 error
int tp_vertex_corner_convexity(shape v, shape f)        # the corner of face f at v; same codes
