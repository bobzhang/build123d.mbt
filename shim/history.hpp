// build123d's ShapeHistory on the C++ side (topology/history.py): the hooks
// through which an operation hands over the record of what it did to its
// inputs' sub-shapes. Implemented in history_shim.cpp.
//
// An operation that records calls one of these after building; the record
// waits in a per-thread slot until MoonBit takes it with tp_history_take.
#pragma once

#include <BRepBuilderAPI_MakeShape.hxx>
#include <BRepTools_History.hxx>
#include <TopTools_ListOfShape.hxx>
#include <TopoDS_Shape.hxx>

namespace shim {

// A record an algorithm kept itself (booleans, splitters, UnifySameDomain).
void record_history(const Handle(BRepTools_History) &history);

// build123d's ShapeHistory.from_algorithm: the per-sub-shape answers of a
// BRepBuilderAPI_MakeShape (build123d's MakeShapeLike protocol: Modified and
// Generated) for the sub-shapes of `inputs`, with those neither still in
// `result` nor modified recorded as removed.
Handle(BRepTools_History) history_from_algorithm(BRepBuilderAPI_MakeShape &algorithm,
                                                 const TopTools_ListOfShape &inputs,
                                                 const TopoDS_Shape &result);

// history_from_algorithm, put in the slot.
void record_algorithm(BRepBuilderAPI_MakeShape &algorithm, const TopTools_ListOfShape &inputs,
                      const TopoDS_Shape &result);

inline TopTools_ListOfShape one_shape_list(const TopoDS_Shape &shape) {
  TopTools_ListOfShape list;
  list.Append(shape);
  return list;
}

}  // namespace shim
