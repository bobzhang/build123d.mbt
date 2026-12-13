# build123d's ShapeHistory (shim/history_shim.cpp). A record or a Trace is an opaque shape handle (an empty compound carrying it).
shape tp_history_new()                                      # an empty BRepTools_History
shape tp_history_take()                                     # the record of the last operation that kept one (null if none)
bool tp_history_merge(shape h, shape later)                 # BRepTools_History::Merge, in place
bool tp_history_add_modified(shape h, shape before, shape after)   # AddModified when `before` is a tracked kind
shape tp_history_modified(shape h, shape s)                 # compound of what `s` was rebuilt into
shape tp_history_generated(shape h, shape s)                # compound of what was made from `s`
bool tp_history_is_removed(shape h, shape s)
int tp_history_has(shape h)                                 # bits: 1 modified, 2 generated, 4 removed; -1 on error
shape tp_tracked_subshapes(shapes shapes)                   # compound of every distinct vertex, edge, face and solid
shape tp_history_from_relocation(shape before, shape after) # ShapeHistory.from_relocation
shape tp_history_from_copy(shape before, shape after)       # the record of a transformed copy: n-th sub-shape to n-th
shape tp_history_trace(shape h, shapes inputs)              # a Trace of the record for the inputs
int tp_trace_query(shape t, shape s)                        # bits: 1 untouched, 2 modified, 4 generated
shape tp_history_anchor(shape s)                            # a separate handle to the same shape (keeps its Location)
bool tp_history_same_location(shape a, shape b)             # TopLoc_Location::IsEqual
shape tp_history_key(shape anchor, shape here, shape sub)   # sub moved by anchor.Location * here.Location^-1
shape tp_boolean_recorded(int op, shapes args, shapes tools, double fuzzy, bool glue)   # tp_boolean, keeping the record
shape tp_clean_recorded(shape s)                            # tp_clean, keeping UnifySameDomain's record
shape tp_fillet_recorded(shape s, shapes edges, double radius)   # tp_fillet, keeping the record
shape tp_chamfer_recorded(shape s, shapes edges, shapes faces, double d1, double d2)   # tp_chamfer, keeping the record
shape tp_sew_recorded(shapes faces, double tolerance)       # tp_sew_faces, keeping the sewing's record
