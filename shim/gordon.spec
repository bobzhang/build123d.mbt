# Face.make_gordon_surface: B-spline data in and out of the ocp_gordon
# module, which does the interpolation (shim/gordon_shim.cpp).
int tp_edge_gordon_bspline(shape edge)                      # buffer: degree, periodic, nb knots, nb poles, rational, knots, mults, poles xyz, weights if rational
shape tp_make_bspline_face(doubles data)                    # data: u degree, v degree, nb u knots, nb v knots, nb u poles, nb v poles, u knots, v knots, u mults, v mults, poles xyz (u major)
