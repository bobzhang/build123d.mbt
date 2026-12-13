# build123d sheet metal: unfolding and bend rolling (shim/sheet_shim.cpp).
shape tp_sheet_connected_faces(shape edge, shape parent)    # topo_explore_connected_faces: compound of the parent's faces at the edge
bool tp_sheet_material_side(shape face, shape edge, doubles out)   # _topods_material_side: out[3]; false: not an edge of the face
bool tp_sheet_is_partner(shape a, shape b)                  # TopoDS_Shape::IsPartner: same TShape, any location
double tp_sheet_precise_area(shape s, double eps)            # BRepGProp::SurfaceProperties to precision eps
bool tp_sheet_is_positive_bend(shape face)                   # sheet_utils.is_positive_bend
shape tp_sheet_unfold(shape shell, bool has_parameters, double thickness, double k_factor, int surface)   # _unfold_shell: compound (flat shell, then flat face, source face per face); buffer: 11 per face
shape tp_sheet_wrap_strip(shape strip, doubles frame, double angle, double radius, double allowance)   # _wrap_strip: frame[9] near, across, normal
shape tp_sheet_uv_face_with_map(shape face)              # _uv_topods_face_with_map: compound (uv face, then source edge, uv edge per source edge)
