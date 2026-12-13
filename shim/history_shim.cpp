// build123d's ShapeHistory (topology/history.py): the record OpenCascade
// keeps of what an operation did to the sub-shapes of its inputs - which it
// left alone, rebuilt (modified), made something else from (generated) or
// removed - as a BRepTools_History, and the operations that hand one over.
//
// A record crosses to MoonBit as an opaque shape handle: an empty compound
// whose TShape also holds the Handle(BRepTools_History). It is released by
// the same finaliser as every shape, when the last handle to it goes. A
// Trace (the record read from the result's side for a set of inputs) travels
// the same way.
//
// build123d's MakeShapeLike protocol is BRepBuilderAPI_MakeShape's virtual
// Modified/Generated here (history_from_algorithm); booleans, splitters and
// UnifySameDomain hand over the record they kept (record_history).
#include "history.hpp"
#include "occt_util.hpp"
#include "topo_api.h"

#include <vector>

#include <BRepBuilderAPI_Sewing.hxx>
#include <ShapeUpgrade_UnifySameDomain.hxx>
#include <TopExp.hxx>
#include <TopTools_DataMapOfShapeShape.hxx>
#include <TopTools_IndexedMapOfShape.hxx>
#include <TopTools_MapOfShape.hxx>
#include <TopoDS_TCompound.hxx>

using namespace shim;

namespace {

// The opaque handle of a record: a compound TShape carrying the history.
class HistoryTShape : public TopoDS_TCompound {
 public:
  explicit HistoryTShape(const Handle(BRepTools_History) &h) : history(h) {}
  Handle(BRepTools_History) history;
};

// The opaque handle of a Trace: which result sub-shapes were input
// sub-shapes left untouched, modified from one or generated from one.
class TraceTShape : public TopoDS_TCompound {
 public:
  TopTools_MapOfShape untouched, modified, generated;
};

thread_local Handle(BRepTools_History) g_last;

TopoDS_Shape handle_of(const Handle(TopoDS_TShape) &tshape) {
  TopoDS_Shape s;
  s.TShape(tshape);
  return s;
}

void *wrap_history(const Handle(BRepTools_History) &h) {
  return wrap(handle_of(new HistoryTShape(h.IsNull() ? new BRepTools_History : h)));
}

BRepTools_History &H(const void *s) {
  auto *t = dynamic_cast<HistoryTShape *>(S(s).TShape().get());
  if (t == nullptr) throw Standard_Failure("not a ShapeHistory handle");
  return *t->history;
}

TraceTShape &T(const void *s) {
  auto *t = dynamic_cast<TraceTShape *>(S(s).TShape().get());
  if (t == nullptr) throw Standard_Failure("not a Trace handle");
  return *t;
}

// The sub-shape kinds BRepTools_History records; wires, shells and
// compounds are containers and are not tracked.
const TopAbs_ShapeEnum k_tracked[] = {TopAbs_VERTEX, TopAbs_EDGE, TopAbs_FACE, TopAbs_SOLID};

// build123d's tracked_subshapes: every distinct vertex, edge, face and solid.
std::vector<TopoDS_Shape> tracked(const std::vector<TopoDS_Shape> &shapes) {
  TopTools_IndexedMapOfShape found;
  for (const auto &shape : shapes) {
    if (shape.IsNull()) continue;
    for (TopAbs_ShapeEnum kind : k_tracked) TopExp::MapShapes(shape, kind, found);
  }
  std::vector<TopoDS_Shape> out;
  for (int i = 1; i <= found.Extent(); ++i) out.push_back(found(i));
  return out;
}

std::vector<TopoDS_Shape> vec_of(const void *const *items, int n) {
  std::vector<TopoDS_Shape> out;
  for (int i = 0; i < n; ++i) out.push_back(S(items[i]));
  return out;
}

std::vector<TopoDS_Shape> vec_of(const TopTools_ListOfShape &list) {
  return std::vector<TopoDS_Shape>(list.cbegin(), list.cend());
}

std::vector<TopoDS_Shape> vec_of(const TopoDS_Shape &shape) { return {shape}; }

// What an algorithm says about one sub-shape, or nothing if it will not
// say: BRepFilletAPI_MakeFillet2d raises when asked about a vertex or face.
template <class Query>
std::vector<TopoDS_Shape> answers(Query query) {
  try {
    return vec_of(query());
  } catch (...) {
    return {};
  }
}

TopTools_MapOfShape present_in(const TopoDS_Shape &result) {
  TopTools_MapOfShape present;
  for (const auto &sub : tracked(vec_of(result))) present.Add(sub);
  return present;
}

void *compound_result(const std::vector<TopoDS_Shape> &shapes) {
  return wrap(compound_of(shapes));
}

}  // namespace

namespace shim {

void record_history(const Handle(BRepTools_History) &history) {
  g_last = history.IsNull() ? new BRepTools_History : history;
}

Handle(BRepTools_History) history_from_algorithm(BRepBuilderAPI_MakeShape &algorithm,
                                                 const TopTools_ListOfShape &inputs,
                                                 const TopoDS_Shape &result) {
  Handle(BRepTools_History) history = new BRepTools_History;
  TopTools_MapOfShape present = present_in(result);
  for (const auto &sub : tracked(vec_of(inputs))) {
    std::vector<TopoDS_Shape> modified = answers([&] { return algorithm.Modified(sub); });
    for (const auto &shape : modified) history->AddModified(sub, shape);
    for (const auto &shape : answers([&] { return algorithm.Generated(sub); }))
      if (BRepTools_History::IsSupportedType(shape)) history->AddGenerated(sub, shape);
    if (modified.empty() && !present.Contains(sub)) history->Remove(sub);
  }
  return history;
}

void record_algorithm(BRepBuilderAPI_MakeShape &algorithm, const TopTools_ListOfShape &inputs,
                      const TopoDS_Shape &result) {
  try {
    record_history(history_from_algorithm(algorithm, inputs, result));
  } catch (...) {
    g_last.Nullify();
  }
}

}  // namespace shim

extern "C" {

// --- records ------------------------------------------------------------------

void *tp_history_new(void) {
  return guard("ShapeHistory", (void *)nullptr, [&] { return wrap_history(Handle(BRepTools_History)()); });
}

void *tp_history_take(void) {
  return guard("ShapeHistory", (void *)nullptr, [&]() -> void * {
    if (g_last.IsNull()) {
      g_error = "the operation kept no record";
      return nullptr;
    }
    Handle(BRepTools_History) h = g_last;
    g_last.Nullify();
    return wrap_history(h);
  });
}

int tp_history_merge(const void *h, const void *later) {
  return guard("ShapeHistory.merge", 0, [&] {
    H(h).Merge(H(later));
    return 1;
  });
}

int tp_history_add_modified(const void *h, const void *before, const void *after) {
  return guard("ShapeHistory.add_modified", 0, [&] {
    if (BRepTools_History::IsSupportedType(S(before))) H(h).AddModified(S(before), S(after));
    return 1;
  });
}

void *tp_history_modified(const void *h, const void *s) {
  return guard("ShapeHistory.modified", (void *)nullptr, [&] {
    if (!BRepTools_History::IsSupportedType(S(s))) return compound_result({});
    return compound_result(vec_of(H(h).Modified(S(s))));
  });
}

void *tp_history_generated(const void *h, const void *s) {
  return guard("ShapeHistory.generated", (void *)nullptr, [&] {
    if (!BRepTools_History::IsSupportedType(S(s))) return compound_result({});
    return compound_result(vec_of(H(h).Generated(S(s))));
  });
}

int tp_history_is_removed(const void *h, const void *s) {
  return guard("ShapeHistory.is_removed", 0, [&] {
    return (int)(BRepTools_History::IsSupportedType(S(s)) && H(h).IsRemoved(S(s)));
  });
}

int tp_history_has(const void *h) {
  return guard("ShapeHistory", -1, [&] {
    const BRepTools_History &history = H(h);
    return (history.HasModified() ? 1 : 0) | (history.HasGenerated() ? 2 : 0) |
           (history.HasRemoved() ? 4 : 0);
  });
}

void *tp_tracked_subshapes(const void *const *shapes, int shapes_count) {
  return guard("tracked_subshapes", (void *)nullptr,
               [&] { return compound_result(tracked(vec_of(shapes, shapes_count))); });
}

// ShapeHistory.from_relocation: each sub-shape of `before` modified into its
// moved self in `after`, matched with the root Locations taken off so that
// repeated instances keep their relative placements.
void *tp_history_from_relocation(const void *before, const void *after) {
  return guard("ShapeHistory.from_relocation", (void *)nullptr, [&] {
    Handle(BRepTools_History) history = new BRepTools_History;
    TopLoc_Location before_to_local = S(before).Location().Inverted();
    TopLoc_Location after_to_local = S(after).Location().Inverted();
    TopTools_DataMapOfShapeShape placed;
    for (const auto &sub : tracked(vec_of(S(after)))) placed.Bind(sub.Moved(after_to_local), sub);
    for (const auto &sub : tracked(vec_of(S(before)))) {
      const TopoDS_Shape *moved = placed.Seek(sub.Moved(before_to_local));
      if (moved != nullptr && !moved->IsSame(sub)) history->AddModified(sub, *moved);
    }
    return wrap_history(history);
  });
}

// The record of a transformed copy (BRepBuilderAPI_Transform with copy,
// mirror, scale): the copy has the original's structure, so the n-th tracked
// sub-shape of one is the n-th of the other, which is what the transform's
// Modified answers.
void *tp_history_from_copy(const void *before, const void *after) {
  return guard("ShapeHistory.from_copy", (void *)nullptr, [&]() -> void * {
    std::vector<TopoDS_Shape> originals = tracked(vec_of(S(before)));
    std::vector<TopoDS_Shape> copies = tracked(vec_of(S(after)));
    if (originals.size() != copies.size()) {
      g_error = "the copy does not have the original's structure";
      return nullptr;
    }
    Handle(BRepTools_History) history = new BRepTools_History;
    for (size_t i = 0; i < originals.size(); ++i) {
      if (originals[i].ShapeType() != copies[i].ShapeType()) {
        g_error = "the copy does not have the original's structure";
        return nullptr;
      }
      if (!originals[i].IsSame(copies[i])) history->AddModified(originals[i], copies[i]);
    }
    return wrap_history(history);
  });
}

// --- traces -------------------------------------------------------------------

void *tp_history_trace(const void *h, const void *const *inputs, int inputs_count) {
  return guard("ShapeHistory.trace", (void *)nullptr, [&] {
    const BRepTools_History &history = H(h);
    Handle(TraceTShape) trace = new TraceTShape;
    for (const auto &sub : tracked(vec_of(inputs, inputs_count))) {
      trace->untouched.Add(sub);
      for (const auto &s : history.Modified(sub)) trace->modified.Add(s);
      for (const auto &s : history.Generated(sub)) trace->generated.Add(s);
    }
    return wrap(handle_of(trace));
  });
}

int tp_trace_query(const void *t, const void *s) {
  return guard("Trace", 0, [&] {
    const TraceTShape &trace = T(t);
    return (trace.untouched.Contains(S(s)) ? 1 : 0) | (trace.modified.Contains(S(s)) ? 2 : 0) |
           (trace.generated.Contains(S(s)) ? 4 : 0);
  });
}

// --- where a record was made --------------------------------------------------

void *tp_history_anchor(const void *s) {
  return guard("ShapeHistory", (void *)nullptr, [&] { return wrap(TopoDS_Shape(S(s))); });
}

int tp_history_same_location(const void *a, const void *b) {
  return guard("ShapeHistory", 0, [&] { return (int)S(a).Location().IsEqual(S(b).Location()); });
}

// A sub-shape of `here` placed where it was when the shape stood at
// `anchor`, to look it up in a record made there.
void *tp_history_key(const void *anchor, const void *here, const void *sub) {
  return guard("ShapeHistory", (void *)nullptr, [&] {
    TopLoc_Location back = S(anchor).Location().Multiplied(S(here).Location().Inverted());
    return wrap(S(sub).Moved(back));
  });
}

// --- operations that record -----------------------------------------------------

// tp_boolean, recording the operation's history.
void *tp_boolean_recorded(int op, const void *const *args, int args_count,
                          const void *const *tools, int tools_count, double fuzzy, int glue) {
  return guard("boolean", (void *)nullptr, [&]() -> void * {
    g_last.Nullify();
    BRepAlgoAPI_Fuse fuse;
    BRepAlgoAPI_Cut cut;
    BRepAlgoAPI_Common common;
    BRepAlgoAPI_BooleanOperation *operation = nullptr;
    switch (op) {
      case 0: operation = &fuse; break;
      case 1: operation = &cut; break;
      case 2: operation = &common; break;
      default: g_error = "boolean: unknown operation"; return nullptr;
    }
    if (glue) operation->SetGlue(BOPAlgo_GlueShift);
    if (fuzzy != 0.0) operation->SetFuzzyValue(fuzzy);
    operation->SetArguments(list_of(args, args_count));
    operation->SetTools(list_of(tools, tools_count));
    operation->SetRunParallel(k_parallel);
    operation->Build();
    TopoDS_Shape shape = operation->Shape();
    if (!shape.IsNull()) record_history(operation->History());
    return wrap(shape);  // last: nothing after it can throw and leak the handle
  });
}

// tp_clean, recording UnifySameDomain's history (ShapeHistory.from_unify).
void *tp_clean_recorded(const void *s) {
  return guard("clean", (void *)nullptr, [&] {
    g_last.Nullify();
    ShapeUpgrade_UnifySameDomain upgrader(S(s), true, true, true);
    upgrader.AllowInternalEdges(false);
    upgrader.Build();
    TopoDS_Shape shape = upgrader.Shape();
    if (!shape.IsNull()) record_history(upgrader.History());
    return wrap(shape);
  });
}

// tp_fillet, recording ShapeHistory.from_algorithm.
void *tp_fillet_recorded(const void *s, const void *const *edges, int edges_count, double radius) {
  return guard("fillet", (void *)nullptr, [&] {
    g_last.Nullify();
    BRepFilletAPI_MakeFillet builder(S(s));
    for (int i = 0; i < edges_count; ++i) builder.Add(radius, TopoDS::Edge(S(edges[i])));
    void *result = wrap(builder.Shape());
    if (result != nullptr) {
      TopTools_ListOfShape inputs;
      inputs.Append(S(s));
      record_algorithm(builder, inputs, S(result));
    }
    return result;
  });
}

// tp_chamfer, recording ShapeHistory.from_algorithm.
void *tp_chamfer_recorded(const void *s, const void *const *edges, int edges_count,
                          const void *const *faces, int faces_count, double d1, double d2) {
  return guard("chamfer", (void *)nullptr, [&]() -> void * {
    g_last.Nullify();
    if (faces_count != edges_count) {
      g_error = "chamfer: one face is needed per edge";
      return nullptr;
    }
    BRepFilletAPI_MakeChamfer builder(S(s));
    for (int i = 0; i < edges_count; ++i)
      builder.Add(d1, d2, TopoDS::Edge(S(edges[i])), TopoDS::Face(S(faces[i])));
    void *result = wrap(builder.Shape());
    if (result != nullptr) {
      TopTools_ListOfShape inputs;
      inputs.Append(S(s));
      record_algorithm(builder, inputs, S(result));
    }
    return result;
  });
}

// tp_sew_faces, recording ShapeHistory.from_sewing: sewing reports the faces
// it rebuilt through Modified and the edges and vertices it merged through
// ModifiedSubShape; a face it dropped as a duplicate is recorded as removed.
void *tp_sew_recorded(const void *const *faces, int faces_count, double tolerance) {
  return guard("sew_faces", (void *)nullptr, [&] {
    g_last.Nullify();
    BRepBuilderAPI_Sewing sewing(tolerance);
    std::vector<TopoDS_Shape> inputs = vec_of(faces, faces_count);
    for (const auto &f : inputs) sewing.Add(f);
    sewing.Perform();
    TopoDS_Shape sewn = sewing.SewedShape();
    if (sewn.IsNull()) return wrap(sewn);
    Handle(BRepTools_History) history = new BRepTools_History;
    TopTools_MapOfShape present = present_in(sewn);
    for (const auto &sub : tracked(inputs)) {
      if (sub.ShapeType() == TopAbs_FACE) {
        if (sewing.IsModified(sub))
          history->AddModified(sub, sewing.Modified(sub));
        else if (!present.Contains(sub))
          history->Remove(sub);
      } else if (sewing.IsModifiedSubShape(sub)) {
        history->AddModified(sub, sewing.ModifiedSubShape(sub));
      } else if (!present.Contains(sub)) {
        history->Remove(sub);
      }
    }
    record_history(history);
    return wrap(sewn);
  });
}

}  // extern "C"
