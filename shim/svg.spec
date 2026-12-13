# build123d's import_svg: the OpenCascade side of ocpsvg (shim/svg_shim.cpp).
# A segment is 9 doubles: kind, then its parameters (unused ones 0):
#   0 line x0 y0 x1 y1; 1 quadratic Bezier (3 points); 2 cubic Bezier (4 points);
#   3 arc of ellipse cx cy xdir_x xdir_y major minor u0 u1 (from u0 to u1);
#   4 circle cx cy xdir_x xdir_y r; 5 ellipse cx cy xdir_x xdir_y major minor
shape tp_svg_wire(doubles segs, int count, bool closed)    # edges that can be made, in order, as one wire (closed: closing segment added); null if none
shape tp_svg_faces(shapes wires)                           # faces_from_wire_soup: a compound of faces; error "InvalidWiresForFace: ..." if not coplanar
shape tp_svg_place(shape s, double x, double y, bool flip) # translate by (x, y), then mirror about the X axis (orientation kept) if flip
