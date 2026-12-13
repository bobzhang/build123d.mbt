// build123d's Face.convexity and the corner case of Vertex.convexity
// (two_d.py, zero_d.py).

#include "occt_util.hpp"
#include "topo_api.h"

#include <BRepAdaptor_Curve2d.hxx>
#include <BRepAdaptor_Surface.hxx>
#include <BRepGProp_Face.hxx>
#include <BRepLProp_SLProps.hxx>
#include <BRepTools.hxx>
#include <BRep_Tool.hxx>
#include <IntTools_FClass2d.hxx>
#include <TopExp_Explorer.hxx>
#include <TopoDS.hxx>
#include <cmath>
#include <set>
#include <vector>

using namespace shim;

namespace {
enum Kind { CONVEX = 0, CONCAVE = 1, SMOOTH = 2, SADDLE = 3 };
const double kTolerance = 1e-6;
}  // namespace

extern "C" {

int tp_face_convexity(const void *f) {
  return guard("convexity", -1, [&]() -> int {
    const TopoDS_Face &face = surfaced(f);
    BRepAdaptor_Surface surface(face);
    BRepGProp_Face outward(face);
    double u0, u1, v0, v1;
    BRepTools::UVBounds(face, u0, u1, v0, v1);
    const double fractions[] = {0.15, 0.5, 0.85};
    std::set<int> kinds;
    for (double fu : fractions) {
      for (double fv : fractions) {
        double u = u0 + (u1 - u0) * fu, v = v0 + (v1 - v0) * fv;
        BRepLProp_SLProps props(surface, u, v, 2, kTolerance);
        if (!props.IsCurvatureDefined()) continue;
        gp_Pnt point;
        gp_Vec normal;
        outward.Normal(u, v, point, normal);
        if (normal.Magnitude() < 1e-12) continue;
        // curvatures signed toward the outward normal: negative bends away
        double sign = props.Normal().Dot(gp_Dir(normal)) > 0 ? 1.0 : -1.0;
        double low = sign * props.MinCurvature(), high = sign * props.MaxCurvature();
        if (low > high) std::swap(low, high);
        bool away = low < -kTolerance, into = high > kTolerance;
        if (away && into) return SADDLE;
        kinds.insert(away ? CONVEX : into ? CONCAVE : SMOOTH);
      }
    }
    if (kinds.empty()) {
      g_error = "convexity: the surface is degenerate everywhere it was sampled";
      return -1;
    }
    kinds.erase(SMOOTH);
    if (kinds.empty()) return SMOOTH;
    return kinds.size() == 1 ? *kinds.begin() : SADDLE;
  });
}

int tp_vertex_corner_convexity(const void *v, const void *f) {
  return guard("convexity", -1, [&]() -> int {
    const TopoDS_Vertex &vertex = TopoDS::Vertex(S(v));
    const TopoDS_Face &face = surfaced(f);
    gp_Pnt2d here = BRep_Tool::Parameters(vertex, face);
    // unit directions leading away from the vertex in the face's uv
    std::vector<gp_Vec2d> directions;
    std::vector<TopoDS_Edge> seen;
    for (TopExp_Explorer ex(face, TopAbs_EDGE); ex.More(); ex.Next()) {
      TopoDS_Edge edge = TopoDS::Edge(ex.Current());
      bool again = false;
      for (const auto &other : seen) again = again || edge.IsSame(other);
      if (again) continue;  // a seam edge is met once per side
      seen.push_back(edge);
      BRepAdaptor_Curve2d curve(edge, face);
      const double params[] = {curve.FirstParameter(), curve.LastParameter()};
      const double signs[] = {1.0, -1.0};
      for (int i = 0; i < 2; ++i) {
        gp_Pnt2d end = curve.Value(params[i]);
        if (end.SquareDistance(here) > kTolerance) continue;
        gp_Pnt2d point;
        gp_Vec2d tangent;
        curve.D1(params[i], point, tangent);
        double length = tangent.Magnitude();
        if (length > 0) directions.push_back(tangent * (signs[i] / length));
      }
    }
    if (directions.size() != 2) {
      g_error = "convexity: " + std::to_string(directions.size()) +
                " edge end(s) meet this vertex on the face, expected 2 - a corner is where "
                "exactly two of them do";
      return -1;
    }
    gp_Vec2d bisector = directions[0] + directions[1];
    double span = bisector.Magnitude();
    if (span < kTolerance) return SMOOTH;  // the boundary runs straight through
    double u0, u1, v0, v1;
    BRepTools::UVBounds(face, u0, u1, v0, v1);
    double step = 1e-4 * std::sqrt((u1 - u0) * (u1 - u0) + (v1 - v0) * (v1 - v0)) / span;
    gp_Pnt2d probe(here.X() + bisector.X() * step, here.Y() + bisector.Y() * step);
    bool inside = IntTools_FClass2d(face, kTolerance).Perform(probe) == TopAbs_IN;
    return inside ? CONVEX : CONCAVE;
  });
}

}  // extern "C"
