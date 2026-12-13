// build123d's import_svg (importers.py), which reads SVG with ocpsvg: the
// OpenCascade side of ocpsvg's import_svg_document. The SVG itself is parsed
// in MoonBit (src/importers/svg.mbt); this file turns its path segments into
// edges and wires (ocpsvg continuous_edges_from_svg_path /
// wire_from_continuous_edges), makes faces of filled shapes
// (faces_from_wire_soup) and applies the document transform.
#include "occt_util.hpp"
#include "topo_api.h"

#include <cmath>
#include <map>
#include <set>
#include <vector>

#include <BRepAdaptor_Curve.hxx>
#include <BRepBuilderAPI_MakeEdge.hxx>
#include <BRepBuilderAPI_MakeFace.hxx>
#include <BRepBuilderAPI_Transform.hxx>
#include <BRepFeat.hxx>
#include <BRepGProp_Face.hxx>
#include <BRepLib_FindSurface.hxx>
#include <BRepTools.hxx>
#include <BRep_Builder.hxx>
#include <BRep_Tool.hxx>
#include <GC_MakeArcOfEllipse.hxx>
#include <GC_MakeSegment.hxx>
#include <Geom_BezierCurve.hxx>
#include <Geom_Circle.hxx>
#include <Geom_Ellipse.hxx>
#include <Geom_TrimmedCurve.hxx>
#include <ShapeExtend_WireData.hxx>
#include <ShapeFix_Face.hxx>
#include <TColgp_Array1OfPnt.hxx>
#include <TopoDS.hxx>
#include <TopoDS_Compound.hxx>
#include <TopoDS_Iterator.hxx>
#include <gp_Ax1.hxx>
#include <gp_Ax2.hxx>
#include <gp_Circ.hxx>
#include <gp_Elips.hxx>
#include <gp_Trsf.hxx>

using namespace shim;

namespace {

constexpr double k_svg_tolerance = 1e-8;  // ocpsvg's _TOLERANCE

// One segment: kind, then up to 8 parameters (see svg.spec).
constexpr int k_stride = 9;

gp_Pnt p2(const double *p) { return gp_Pnt(p[0], p[1], 0); }

// ocpsvg curves_from_segment: the curve of one segment (null if it can't
// be made, which ocpsvg logs and skips).
Handle(Geom_Curve) segment_curve(const double *s) {
  const double *a = s + 1;
  switch (static_cast<int>(s[0])) {
    case 0: {  // line
      GC_MakeSegment seg(p2(a), p2(a + 2));
      if (!seg.IsDone()) return nullptr;
      return seg.Value();
    }
    case 1:    // quadratic Bézier
    case 2: {  // cubic Bézier
      int n = static_cast<int>(s[0]) == 1 ? 3 : 4;
      TColgp_Array1OfPnt poles(1, n);
      for (int i = 0; i < n; ++i) poles.SetValue(i + 1, p2(a + 2 * i));
      return new Geom_BezierCurve(poles);
    }
    case 3: {  // arc of ellipse: centre, major axis direction, radii, angles
      gp_Dir xdir(a[2], a[3], 0);
      gp_Elips elips(gp_Ax2(p2(a), gp_Dir(0, 0, 1), xdir), a[4], a[5]);
      double u0 = a[6], u1 = a[7];
      GC_MakeArcOfEllipse arc(elips, std::min(u0, u1), std::max(u0, u1), u1 > u0);
      if (!arc.IsDone()) return nullptr;
      return arc.Value();
    }
    case 4: {  // full circle
      gp_Dir xdir(a[2], a[3], 0);
      return new Geom_Circle(gp_Circ(gp_Ax2(p2(a), gp_Dir(0, 0, 1), xdir), a[4]));
    }
    case 5: {  // full ellipse
      gp_Dir xdir(a[2], a[3], 0);
      return new Geom_Ellipse(gp_Elips(gp_Ax2(p2(a), gp_Dir(0, 0, 1), xdir), a[4], a[5]));
    }
  }
  return nullptr;
}

TopoDS_Edge edge_from_curve(const Handle(Geom_Curve) & c) {
  BRepBuilderAPI_MakeEdge make(c);
  if (!make.IsDone()) return TopoDS_Edge();
  return make.Edge();
}

// ocpsvg closed_wire: append a closing segment to an open wire.
TopoDS_Wire closed_wire(const TopoDS_Wire &wire) {
  if (BRep_Tool::IsClosed(wire)) return wire;
  TopoDS_Iterator it(wire);
  if (!it.More()) return wire;
  TopoDS_Edge first = TopoDS::Edge(it.Value()), last = first;
  for (; it.More(); it.Next()) last = TopoDS::Edge(it.Value());
  BRepAdaptor_Curve a(first);
  gp_Pnt start = a.Value(a.FirstParameter());
  BRepAdaptor_Curve b(last);
  gp_Pnt end = b.Value(b.LastParameter());
  if (start.IsEqual(end, k_svg_tolerance)) return wire;
  GC_MakeSegment seg(end, start);
  if (!seg.IsDone()) Standard_Failure::Raise("could not make segment curve");
  Handle(ShapeExtend_WireData) extend = new ShapeExtend_WireData();
  extend->AddOriented(wire, 0);
  extend->AddOriented(edge_from_curve(seg.Value()), 0);
  return extend->WireAPIMake();
}

TopoDS_Compound compound_of_shapes(const std::vector<TopoDS_Shape> &shapes) {
  TopoDS_Compound c;
  BRep_Builder b;
  b.MakeCompound(c);
  for (auto &s : shapes) b.Add(c, s);
  return c;
}

bool coplanar(const std::vector<TopoDS_Shape> &wires) {
  if (wires.empty()) return true;
  return BRepLib_FindSurface(compound_of_shapes(wires), -1, true).Found();
}

// ocpsvg face_from_wires
TopoDS_Face face_from_wires(const TopoDS_Wire &outer, const std::vector<TopoDS_Wire> &inners) {
  BRepBuilderAPI_MakeFace make(closed_wire(outer), true);
  for (auto &w : inners) make.Add(closed_wire(w));
  ShapeFix_Face fix(make.Face());
  fix.FixOrientation();
  return fix.Face();
}

TopoDS_Face ensure_face_normal_up(TopoDS_Face face) {
  double u0, u1, v0, v1;
  BRepTools::UVBounds(face, u0, u1, v0, v1);
  gp_Pnt p;
  gp_Vec normal;
  BRepGProp_Face(face).Normal((u0 + u1) / 2, (v0 + v1) / 2, p, normal);
  if (normal.Z() < 0) face.Reverse();
  return face;
}

}  // namespace

extern "C" {

void *tp_svg_wire(double *segs, int count, int closed) {
  return guard("svg_wire", (void *)nullptr, [&]() -> void * {
    Handle(ShapeExtend_WireData) extend = new ShapeExtend_WireData(TopoDS_Wire());
    int edges = 0;
    for (int i = 0; i < count; ++i) {
      try {
        Handle(Geom_Curve) c = segment_curve(segs + i * k_stride);
        if (c.IsNull()) continue;
        TopoDS_Edge e = edge_from_curve(c);
        if (e.IsNull()) continue;
        extend->AddOriented(e, 0);
        ++edges;
      } catch (const Standard_Failure &) {
        // ocpsvg logs the invalid segment and goes on
      }
    }
    if (edges == 0) {
      g_error = "no edges";
      return nullptr;
    }
    TopoDS_Wire wire = extend->WireAPIMake();
    return wrap(closed ? closed_wire(wire) : wire);
  });
}

void *tp_svg_faces(const void *const *wires, int wires_count) {
  return guard("svg_faces", (void *)nullptr, [&]() -> void * {
    std::vector<TopoDS_Shape> all;
    for (int i = 0; i < wires_count; ++i) {
      all.push_back(S(wires[i]));
      if (!coplanar({S(wires[i])})) {
        g_error = "InvalidWiresForFace: invalid wire";
        return nullptr;
      }
    }
    if (!coplanar(all)) {
      g_error = "InvalidWiresForFace: wires are not coplanar";
      return nullptr;
    }
    std::vector<TopoDS_Face> faces;
    for (auto &w : all) {
      TopoDS_Wire fixed = BRepTools::OuterWire(face_from_wires(TopoDS::Wire(w), {}));
      faces.push_back(BRepBuilderAPI_MakeFace(fixed, true).Face());
    }
    std::vector<TopoDS_Shape> out;
    if (faces.size() < 2) {
      for (auto &f : faces) out.push_back(ensure_face_normal_up(f));
      return wrap(compound_of_shapes(out));
    }
    int n = static_cast<int>(faces.size());
    std::vector<std::set<int>> included_in(n);
    for (int i = 0; i < n; ++i)
      for (int j = 0; j < n; ++j)
        if (i != j && BRepFeat::IsInside(faces[i], faces[j])) included_in[i].insert(j);
    // insertion-ordered map of outer index -> (outers, inners)
    std::vector<int> order;
    std::map<int, std::pair<std::vector<TopoDS_Wire>, std::vector<TopoDS_Wire>>> groups;
    auto group = [&](int k) -> auto & {
      if (!groups.count(k)) order.push_back(k);
      return groups[k];
    };
    for (int i = 0; i < n; ++i) {
      const auto &ancestors = included_in[i];
      if (ancestors.size() % 2) {  // odd depth: inner ring
        int parent = -1;
        size_t depth = 0;
        for (int a : ancestors)
          if (parent < 0 || included_in[a].size() > depth) {
            parent = a;
            depth = included_in[a].size();
          }
        group(parent).second.push_back(BRepTools::OuterWire(faces[i]));
      } else {
        group(i).first.push_back(BRepTools::OuterWire(faces[i]));
      }
    }
    for (int k : order) {
      auto &[outers, inners] = groups[k];
      if (outers.size() == 1) {
        out.push_back(ensure_face_normal_up(face_from_wires(outers[0], inners)));
      } else {
        for (auto &w : outers) out.push_back(ensure_face_normal_up(face_from_wires(w, {})));
        for (auto &w : inners) out.push_back(ensure_face_normal_up(face_from_wires(w, {})));
      }
    }
    return wrap(compound_of_shapes(out));
  });
}

void *tp_svg_place(const void *s, double x, double y, int flip) {
  return guard("svg_place", (void *)nullptr, [&]() -> void * {
    gp_Trsf transform;
    transform.SetTranslation(gp_Vec(x, y, 0));
    if (flip) {
      gp_Trsf mirror;
      mirror.SetMirror(gp_Ax1(gp_Pnt(0, 0, 0), gp_Dir(1, 0, 0)));
      transform.PreMultiply(mirror);
    }
    TopoDS_Shape moved = BRepBuilderAPI_Transform(S(s), transform, false, false).Shape();
    if (flip) moved.Reverse();
    return wrap(moved);
  });
}

}  // extern "C"
