// Gaps left by earlier ports: the per-face mesh data of build123d's
// Shape.tessellate_with_uvs (topology/shape_core.py) and the bend cylinder
// operations_sheet._wrap_strip writes a strip onto when it goes a whole turn
// round (through UVFrame, which places the seam).
#include "occt_util.hpp"
#include "topo_api.h"

#include <GCPnts_AbscissaPoint.hxx>
#include <GeomAdaptor_Curve.hxx>
#include <Geom_CylindricalSurface.hxx>
#include <Poly_Triangulation.hxx>
#include <Standard_Failure.hxx>
#include <TopLoc_Location.hxx>
#include <gp_Ax3.hxx>

#include <algorithm>
#include <vector>

using namespace shim;

namespace {

constexpr double k_tolerance = 1e-6;  // build123d's TOLERANCE

// One face of tessellate_with_uvs: nodes, normals, per-face normalized uvs
// and the arc lengths of the iso-curves through the middle of its uv range.
void face_mesh(const TopoDS_Face &face, std::vector<double> &out) {
  TopLoc_Location loc;
  Handle(Poly_Triangulation) poly = BRep_Tool::Triangulation(face, loc);
  if (poly.IsNull()) return;
  gp_Trsf trsf = loc.Transformation();
  bool reversed = face.Orientation() == TopAbs_REVERSED;
  double reverse_factor = reversed ? -1.0 : 1.0;
  int n = poly->NbNodes();
  int nt = poly->NbTriangles();
  bool has_uv = poly->HasUVNodes();
  out.insert(out.end(), {double(n), double(nt), has_uv ? 1.0 : 0.0});
  size_t arcs_at = out.size();
  out.insert(out.end(), {1.0, 1.0});
  for (int i = 1; i <= n; ++i) {
    gp_Pnt p = poly->Node(i).Transformed(trsf);
    out.insert(out.end(), {p.X(), p.Y(), p.Z()});
  }
  if (!poly->HasNormals()) poly->ComputeNormals();
  gp_Mat rotation = trsf.VectorialPart();
  for (int i = 1; i <= n; ++i) {
    gp_XYZ d = poly->Normal(i).XYZ();
    d.Multiply(rotation);
    d.Multiply(reverse_factor);
    out.insert(out.end(), {d.X(), d.Y(), d.Z()});
  }
  if (has_uv && n > 0) {
    std::vector<gp_Pnt2d> uv(n);
    double u_min = 1e300, v_min = 1e300, u_max = -1e300, v_max = -1e300;
    for (int i = 1; i <= n; ++i) {
      uv[i - 1] = poly->UVNode(i);
      u_min = std::min(u_min, uv[i - 1].X());
      u_max = std::max(u_max, uv[i - 1].X());
      v_min = std::min(v_min, uv[i - 1].Y());
      v_max = std::max(v_max, uv[i - 1].Y());
    }
    double u_range = u_max - u_min, v_range = v_max - v_min;
    if (u_range < k_tolerance) u_range = 1.0;
    if (v_range < k_tolerance) v_range = 1.0;
    // arc lengths of the iso-curves for the face's aspect ratio
    double arc_w = u_range, arc_h = v_range;
    try {
      Handle(Geom_Surface) surface = BRep_Tool::Surface(face);
      // a mesh face (import_stl) has no surface: the uv extents stand
      if (surface.IsNull()) throw Standard_Failure("no surface");
      double u_center = (u_min + u_max) * 0.5, v_center = (v_min + v_max) * 0.5;
      GeomAdaptor_Curve u_adaptor(surface->VIso(v_center));
      GeomAdaptor_Curve v_adaptor(surface->UIso(u_center));
      double w = GCPnts_AbscissaPoint::Length(u_adaptor, u_min, u_max, k_tolerance);
      double h = GCPnts_AbscissaPoint::Length(v_adaptor, v_min, v_max, k_tolerance);
      arc_w = w;
      arc_h = h;
    } catch (const Standard_Failure &) {
      // a degenerate or unsupported parameterization: the uv extents stand
    }
    if (arc_w < k_tolerance) arc_w = 1.0;
    if (arc_h < k_tolerance) arc_h = 1.0;
    out[arcs_at] = arc_w;
    out[arcs_at + 1] = arc_h;
    for (const auto &p : uv) {
      double u = (p.X() - u_min) / u_range, v = (p.Y() - v_min) / v_range;
      if (reversed) u = 1.0 - u;
      out.insert(out.end(), {u, v});
    }
  }
  for (int i = 1; i <= nt; ++i) {
    int a, b, c;
    poly->Triangle(i).Get(a, b, c);
    if (reversed) std::swap(a, b);
    out.insert(out.end(), {double(a - 1), double(b - 1), double(c - 1)});
  }
}

}  // namespace

extern "C" {

// Shape.tessellate_with_uvs: the mesh of each triangulated face.
int tp_gaps_tessellate_uvs(const void *s, double tolerance, double angular_tolerance) {
  return guard("tessellate_with_uvs", -1, [&] {
    mesh(S(s), tolerance, angular_tolerance);
    std::vector<double> out{0.0};
    for (const TopoDS_Shape &f : unique_entities(S(s), TopAbs_FACE)) {
      size_t before = out.size();
      face_mesh(TopoDS::Face(f), out);
      if (out.size() > before) out[0] += 1;
    }
    g_buffer = std::move(out);
    return (int)g_buffer.size();
  });
}

// The bend cylinder of _wrap_strip, as a face over the surface's whole
// range: frame[9] is the axis point, the axis and the spoke from the axis
// to the near line (the surface's x direction).
void *tp_gaps_roll_cylinder(double *frame, double radius) {
  return guard("roll_cylinder", (void *)nullptr, [&] {
    gp_Ax3 ax3(gp_Pnt(frame[0], frame[1], frame[2]), gp_Dir(frame[3], frame[4], frame[5]),
               gp_Dir(frame[6], frame[7], frame[8]));
    Handle(Geom_Surface) surface = new Geom_CylindricalSurface(ax3, radius);
    return wrap(BRepBuilderAPI_MakeFace(surface, k_tolerance).Face());
  });
}

}  // extern "C"
