// The OpenCascade side of build123d's Face.make_gordon_surface: the curve
// of an edge as B-spline data (build123d's to_geom_curve followed by
// ocp_gordon's BSplineAlgorithms.to_bsplines), and a face on B-spline
// surface data. The interpolation itself is the MoonBit ocp_gordon module.
#include "occt_util.hpp"
#include "topo_api.h"

#include <BRepAdaptor_Curve.hxx>
#include <BRepBuilderAPI_MakeFace.hxx>
#include <BRep_Tool.hxx>
#include <GeomAbs_CurveType.hxx>
#include <GeomAbs_Shape.hxx>
#include <GeomConvert.hxx>
#include <GeomConvert_ApproxCurve.hxx>
#include <Geom_BSplineCurve.hxx>
#include <Geom_BSplineSurface.hxx>
#include <Geom_Conic.hxx>
#include <Geom_TrimmedCurve.hxx>
#include <Precision.hxx>
#include <Standard_Failure.hxx>
#include <TColStd_Array1OfInteger.hxx>
#include <TColStd_Array1OfReal.hxx>
#include <TColgp_Array2OfPnt.hxx>
#include <TopoDS.hxx>
#include <TopoDS_Edge.hxx>

#include <algorithm>
#include <vector>

using namespace shim;

namespace {

// build123d's to_geom_curve: the edge's curve, trimmed to the edge unless
// it is closed and periodic or already a B-spline or Bezier curve.
Handle(Geom_Curve) gordon_geom_curve(const TopoDS_Edge &edge) {
  BRepAdaptor_Curve adaptor(edge);
  double first, last;
  Handle(Geom_Curve) curve = BRep_Tool::Curve(edge, first, last);
  if (curve.IsNull()) throw Standard_Failure("the edge has no 3D curve");
  GeomAbs_CurveType type = adaptor.GetType();
  if (!((adaptor.IsPeriodic() && adaptor.IsClosed()) || type == GeomAbs_BSplineCurve ||
        type == GeomAbs_BezierCurve))
    curve = new Geom_TrimmedCurve(curve, adaptor.FirstParameter(), adaptor.LastParameter());
  return curve;
}

bool is_conic(const Handle(Geom_Curve) &curve) {
  if (curve->IsKind(STANDARD_TYPE(Geom_Conic))) return true;
  Handle(Geom_TrimmedCurve) trimmed = Handle(Geom_TrimmedCurve)::DownCast(curve);
  return !trimmed.IsNull() && trimmed->BasisCurve()->IsKind(STANDARD_TYPE(Geom_Conic));
}

// ocp_gordon's BSplineAlgorithms.to_bsplines for one curve: B-splines as
// they are, conics approximated (C2, degree <= 5) when that is accurate,
// everything else through GeomConvert.
Handle(Geom_BSplineCurve) gordon_to_bspline(const Handle(Geom_Curve) &curve) {
  Handle(Geom_BSplineCurve) spline = Handle(Geom_BSplineCurve)::DownCast(curve);
  if (!spline.IsNull()) return spline;
  if (is_conic(curve)) {
    double size = 0.0;
    gp_Pnt start = curve->Value(curve->FirstParameter());
    for (int i = 1; i < 3; ++i) {
      double u = (1.0 - i / 4.0) * curve->FirstParameter() + (i / 4.0) * curve->LastParameter();
      size = std::max(size, start.Distance(curve->Value(u)));
    }
    double tol = Precision::Approximation() * size / 200.0;
    GeomConvert_ApproxCurve approx(curve, tol, GeomAbs_C2, 64, 5);
    if (approx.HasResult() && approx.MaxError() < tol) return approx.Curve();
  }
  return GeomConvert::CurveToBSplineCurve(curve);
}

}  // namespace

extern "C" {

int tp_edge_gordon_bspline(const void *e) {
  return guard("edge_gordon_bspline", -1, [&]() -> int {
    Handle(Geom_BSplineCurve) c = gordon_to_bspline(gordon_geom_curve(TopoDS::Edge(S(e))));
    std::vector<double> out;
    out.push_back(c->Degree());
    out.push_back(c->IsPeriodic() ? 1 : 0);
    out.push_back(c->NbKnots());
    out.push_back(c->NbPoles());
    out.push_back(c->IsRational() ? 1 : 0);
    for (int i = 1; i <= c->NbKnots(); ++i) out.push_back(c->Knot(i));
    for (int i = 1; i <= c->NbKnots(); ++i) out.push_back(c->Multiplicity(i));
    for (int i = 1; i <= c->NbPoles(); ++i) {
      gp_Pnt p = c->Pole(i);
      out.insert(out.end(), {p.X(), p.Y(), p.Z()});
    }
    if (c->IsRational())
      for (int i = 1; i <= c->NbPoles(); ++i) out.push_back(c->Weight(i));
    g_buffer = out;
    return int(g_buffer.size());
  });
}

void *tp_make_bspline_face(double *d) {
  return guard("make_bspline_face", (void *)nullptr, [&]() -> void * {
    int udeg = int(d[0]), vdeg = int(d[1]);
    int nuk = int(d[2]), nvk = int(d[3]), nup = int(d[4]), nvp = int(d[5]);
    const double *p = d + 6;
    TColStd_Array1OfReal uk(1, nuk), vk(1, nvk);
    TColStd_Array1OfInteger um(1, nuk), vm(1, nvk);
    for (int i = 1; i <= nuk; ++i) uk(i) = *p++;
    for (int i = 1; i <= nvk; ++i) vk(i) = *p++;
    for (int i = 1; i <= nuk; ++i) um(i) = int(*p++);
    for (int i = 1; i <= nvk; ++i) vm(i) = int(*p++);
    TColgp_Array2OfPnt poles(1, nup, 1, nvp);
    for (int i = 1; i <= nup; ++i)
      for (int j = 1; j <= nvp; ++j) {
        poles(i, j) = gp_Pnt(p[0], p[1], p[2]);
        p += 3;
      }
    Handle(Geom_BSplineSurface) surface =
        new Geom_BSplineSurface(poles, uk, vk, um, vm, udeg, vdeg);
    BRepBuilderAPI_MakeFace maker(surface, Precision::Confusion());
    if (!maker.IsDone()) throw Standard_Failure("BRepBuilderAPI_MakeFace failed");
    return wrap(maker.Face());
  });
}

}  // extern "C"
