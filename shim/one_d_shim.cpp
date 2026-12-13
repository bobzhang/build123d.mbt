// build123d's Edge and Wire operations (topology/one_d.py): evaluation along
// curves, trimming, intersections, offsets, 2D fillets and chamfers,
// projections and the analytic recognition of curves.
#include "occt_util.hpp"
#include "history.hpp"
#include "topo_api.h"

#include <BOPAlgo_Splitter.hxx>
#include <BRepAdaptor_CompCurve.hxx>
#include <BRepAlgoAPI_Section.hxx>
#include <BRepBuilderAPI_Copy.hxx>
#include <BRepFilletAPI_MakeFillet2d.hxx>
#include <BRepOffsetAPI_MakeOffset.hxx>
#include <BRepProj_Projection.hxx>
#include <ElCLib.hxx>
#include <Extrema_ExtPC.hxx>
#include <GC_MakeArcOfHyperbola.hxx>
#include <GC_MakeArcOfParabola.hxx>
#include <GCPnts_QuasiUniformDeflection.hxx>
#include <GCPnts_UniformDeflection.hxx>
#include <Geom2dAPI_InterCurveCurve.hxx>
#include <Geom2dAPI_ProjectPointOnCurve.hxx>
#include <Geom2dAdaptor_Curve.hxx>
#include <Geom2dGcc_Circ2d2TanRad.hxx>
#include <Geom2dGcc_QualifiedCurve.hxx>
#include <Geom2d_Circle.hxx>
#include <GeomAPI.hxx>
#include <GeomAPI_PointsToBSpline.hxx>
#include <GeomAPI_ProjectPointOnCurve.hxx>
#include <GeomAdaptor_Curve.hxx>
#include <GeomConvert_ApproxCurve.hxx>
#include <GeomConvert_CompCurveToBSplineCurve.hxx>
#include <GeomFill_CorrectedFrenet.hxx>
#include <GeomFill_Frenet.hxx>
#include <Geom_BSplineCurve.hxx>
#include <Geom_Line.hxx>
#include <Geom_OffsetCurve.hxx>
#include <Geom_Plane.hxx>
#include <ShapeAnalysis_CanonicalRecognition.hxx>
#include <ShapeAnalysis_FreeBounds.hxx>
#include <ShapeFix_Wireframe.hxx>
#include <Standard_ConstructionError.hxx>
#include <TColStd_Array1OfInteger.hxx>
#include <TopTools_HSequenceOfShape.hxx>
#include <TopTools_IndexedMapOfShape.hxx>
#include <gp_Hypr.hxx>
#include <gp_Lin.hxx>
#include <gp_Parab.hxx>
#include <math_Jacobi.hxx>
#include <math_Matrix.hxx>

using namespace shim;

namespace {

constexpr double k_tolerance = 1e-6;  // build123d's TOLERANCE

// Python's floored modulo.
double py_mod(double a, double b) {
  double r = std::fmod(a, b);
  if (r != 0.0 && ((r < 0.0) != (b < 0.0))) r += b;
  return r;
}

// BRepAdaptor_Curve for an edge, BRepAdaptor_CompCurve for a wire (build123d
// geom_adaptor).
Handle(Adaptor3d_Curve) adaptor_of(const TopoDS_Shape &s) {
  if (s.ShapeType() == TopAbs_WIRE) return new BRepAdaptor_CompCurve(TopoDS::Wire(s));
  return new BRepAdaptor_Curve(TopoDS::Edge(s));
}

void put_ax2(double *out, const gp_Ax2 &ax) {
  put_xyz(out, ax.Location().XYZ());
  put_xyz(out + 3, ax.Direction().XYZ());
  put_xyz(out + 6, ax.XDirection().XYZ());
}

double vertex_edge_distance(const gp_Pnt &p, const TopoDS_Shape &s) {
  BRepExtrema_DistShapeShape calc(BRepBuilderAPI_MakeVertex(p).Vertex(), s);
  calc.Perform();
  return calc.Value();
}

// _norm_on_period of constrained_lines.py
double norm_on_period(double u, double first, double period) {
  if (std::abs(u - first) < k_tolerance) return first;
  return py_mod(u - first, period) + first;
}

// _periodic_range of one_d.py: start and span of an open edge on a
// periodic curve from the parameters of its start, middle and end.
std::pair<double, double> periodic_range(double start, double middle, double end,
                                         double period) {
  double span = py_mod(end - start, period);
  if (py_mod(middle - start, period) > span) return {end, period - span};
  return {start, span};
}

TopoDS_Edge edge_from_circle(const Handle(Geom2d_Circle) & circle, double u1, double u2,
                             bool reverse) {
  static const Handle(Geom_Plane) surf_xy = new Geom_Plane(gp_Pln());
  Handle(Geom2d_TrimmedCurve) arc = new Geom2d_TrimmedCurve(circle, u1, u2, true);
  if (reverse) arc->Reverse();
  TopoDS_Edge edge = BRepBuilderAPI_MakeEdge(arc, surf_xy).Edge();
  BRepLib::BuildCurves3d(edge);
  return edge;
}

template <class Conic>
TopoDS_Edge oriented_conic_edge(Conic conic, const double *pts, bool closed) {
  gp_Pnt start = pnt_at(pts), middle = pnt_at(pts + 3), end = pnt_at(pts + 6),
         quarter = pnt_at(pts + 9);
  double u_start = ElCLib::Parameter(conic, start);
  double span;
  bool clockwise;
  if (closed) {
    span = 2 * M_PI;
    double u_check = ElCLib::Parameter(conic, quarter);
    clockwise = py_mod(u_check - u_start, 2 * M_PI) > M_PI;
  } else {
    span = py_mod(ElCLib::Parameter(conic, end) - u_start, 2 * M_PI);
    double u_check = ElCLib::Parameter(conic, middle);
    clockwise = py_mod(u_check - u_start, 2 * M_PI) > span;
  }
  if (clockwise) {
    gp_Ax2 frame = conic.Position();
    conic.SetPosition(gp_Ax2(frame.Location(), frame.Direction().Reversed(), frame.XDirection()));
    u_start = ElCLib::Parameter(conic, start);
    if (!closed) span = 2 * M_PI - span;
  }
  return BRepBuilderAPI_MakeEdge(conic, u_start, u_start + span).Edge();
}

// _make_topods_face_from_wires for one outer wire.
TopoDS_Face face_from_wire(const TopoDS_Shape &wire) {
  if (!BRepLib_FindSurface(compound_of({wire}), -1, true).Found())
    throw Standard_ConstructionError("Cannot build face(s): wires not planar");
  BRepBuilderAPI_MakeFace builder(fixed_wire(wire), true);
  builder.Build();
  if (!builder.IsDone())
    throw Standard_ConstructionError(
        ("Cannot build face(s): " + std::to_string((int)builder.Error())).c_str());
  ShapeFix_Face fix(builder.Face());
  fix.FixOrientation();
  fix.Perform();
  return TopoDS::Face(fix.Result());
}

}  // namespace

extern "C" {

// --- evaluation along a curve -----------------------------------------------

void tp_curve_dn(const void *e, double u, int order, double *out) {
  guard("derivative_at", 0, [&] {
    gp_Vec v = BRepAdaptor_Curve(TopoDS::Edge(S(e))).DN(u, order);
    put_xyz(out, v.XYZ());
    return 0;
  });
}

void tp_curve_value(const void *s, double u, double *out) {
  guard("curve_value", 0, [&] {
    put_xyz(out, adaptor_of(S(s))->Value(u).XYZ());
    return 0;
  });
}

void tp_curve_range(const void *s, double *out) {
  guard("curve_range", 0, [&] {
    Handle(Adaptor3d_Curve) c = adaptor_of(S(s));
    out[0] = c->FirstParameter();
    out[1] = c->LastParameter();
    return 0;
  });
}

// Mixin1D._frame_location: 0 failed, 1 done, 2 bad x_dir (out[0..2] the
// tangent).
int tp_frame_location(const void *s, double u, int corrected, int has_x_dir, double *x_dir,
                      double *out) {
  return guard("location_at", 0, [&] {
    Handle(Adaptor3d_Curve) curve = adaptor_of(S(s));
    Handle(GeomFill_TrihedronLaw) law;
    if (corrected)
      law = new GeomFill_CorrectedFrenet();
    else
      law = new GeomFill_Frenet();
    law->SetCurve(curve);
    gp_Vec tangent, normal, binormal;
    law->D0(u, tangent, normal, binormal);
    gp_Pnt pnt = curve->Value(u);
    gp_Trsf trsf;
    if (has_x_dir) {
      try {
        trsf.SetTransformation(
            gp_Ax3(pnt, gp_Dir(tangent.XYZ()), gp_Dir(x_dir[0], x_dir[1], x_dir[2])), gp_Ax3());
      } catch (const Standard_ConstructionError &) {
        put_xyz(out, tangent.XYZ());
        return 2;
      }
    } else {
      trsf.SetTransformation(gp_Ax3(pnt, gp_Dir(tangent.XYZ()), gp_Dir(normal.XYZ())), gp_Ax3());
    }
    trsf_to(TopLoc_Location(trsf).Transformation(), out);
    return 1;
  });
}

// Mixin1D._deflection_parameters; buffer: the parameters.
int tp_deflection_params(const void *s, double deflection) {
  return guard("deflection", -1, [&]() -> int {
    Handle(Adaptor3d_Curve) curve = adaptor_of(S(s));
    GeomAbs_Shape c = curve->Continuity();
    g_buffer.clear();
    if (c == GeomAbs_C2 || c == GeomAbs_C3 || c == GeomAbs_CN) {
      GCPnts_UniformDeflection d;
      d.Initialize(*curve, deflection, curve->FirstParameter(), curve->LastParameter());
      if (!d.IsDone() || d.NbPoints() == 0) {
        g_error = "Deflection calculation failed";
        return -1;
      }
      for (int i = 1; i <= d.NbPoints(); ++i) g_buffer.push_back(d.Parameter(i));
    } else {
      GCPnts_QuasiUniformDeflection d;
      d.Initialize(*curve, deflection, curve->FirstParameter(), curve->LastParameter());
      if (!d.IsDone() || d.NbPoints() == 0) {
        g_error = "Deflection calculation failed";
        return -1;
      }
      for (int i = 1; i <= d.NbPoints(); ++i) g_buffer.push_back(d.Parameter(i));
    }
    return (int)g_buffer.size();
  });
}

double tp_edge_length_between(const void *e, double u1, double u2) {
  return guard("length", 0.0, [&] {
    BRepAdaptor_Curve c(TopoDS::Edge(S(e)));
    return GCPnts_AbscissaPoint::Length(c, u1, u2);
  });
}

double tp_vertex_param(const void *v, const void *e) {
  return guard("vertex_param", 0.0, [&] {
    return BRep_Tool::Parameter(TopoDS::Vertex(S(v)), TopoDS::Edge(S(e)));
  });
}

// GeomAPI_ProjectPointOnCurve's parameter, folded into the edge's range on a
// periodic curve.
int tp_edge_project_param(const void *e, double *point, double *out) {
  return guard("param_at_point", 0, [&] {
    const TopoDS_Edge &edge = TopoDS::Edge(S(e));
    double param_min, param_max;
    BRep_Tool::Range(edge, param_min, param_max);
    double f, l;
    Handle(Geom_Curve) curve = BRep_Tool::Curve(edge, f, l);
    GeomAPI_ProjectPointOnCurve projector(pnt_at(point), curve);
    double param = projector.LowerDistanceParameter();
    BRepAdaptor_Curve adaptor(edge);
    if (adaptor.IsPeriodic()) param = param_min + py_mod(param - param_min, adaptor.Period());
    out[0] = param;
    return 1;
  });
}

// Wire.param_at: the comp-curve parameter of the nearest extremum.
// out: parameter, distance.
int tp_wire_param_at(const void *w, double *point, double *out) {
  return guard("param_at", 0, [&] {
    BRepAdaptor_CompCurve curve(TopoDS::Wire(S(w)));
    Extrema_ExtPC extrema(pnt_at(point), curve);
    if (!extrema.IsDone() || extrema.NbExt() == 0) {
      g_error = "Failed to find point on curve";
      return 0;
    }
    double best = 1e300;
    for (int i = 1; i <= extrema.NbExt(); ++i) {
      double d = extrema.SquareDistance(i);
      if (d < best) {
        best = d;
        out[0] = extrema.Point(i).Parameter();
        out[1] = extrema.Point(i).Value().Distance(pnt_at(point));
      }
    }
    return 1;
  });
}

// The distance along a wire, in its explorer's order, to the point on it
// nearest `point` (the body of Wire.param_at_point).
int tp_wire_distance_along(const void *w, double *point, double *out) {
  return guard("param_at_point", 0, [&] {
    const TopoDS_Wire &wire = TopoDS::Wire(S(w));
    BRepExtrema_DistShapeShape extrema(BRepBuilderAPI_MakeVertex(pnt_at(point)).Vertex(), wire);
    extrema.Perform();
    if (!extrema.IsDone() || extrema.NbSolution() == 0) {
      g_error = "point is not on Wire";
      return 0;
    }
    TopoDS_Edge closest;
    double param = 0.0;
    switch (extrema.SupportTypeShape2(1)) {
      case BRepExtrema_IsOnEdge:
        closest = TopoDS::Edge(extrema.SupportOnShape2(1));
        extrema.ParOnEdgeS2(1, param);
        break;
      case BRepExtrema_IsVertex: {
        TopoDS_Vertex hit = TopoDS::Vertex(extrema.SupportOnShape2(1));
        TopTools_IndexedDataMapOfShapeListOfShape map;
        TopExp::MapShapesAndAncestors(wire, TopAbs_VERTEX, TopAbs_EDGE, map);
        closest = TopoDS::Edge(map.FindFromKey(hit).First());
        param = BRep_Tool::Parameter(hit, closest);
        break;
      }
      default: g_error = "point is not on Wire"; return 0;
    }
    BRepAdaptor_Curve adaptor(closest);
    double param_min, param_max;
    BRep_Tool::Range(closest, param_min, param_max);
    if (adaptor.IsPeriodic()) param = py_mod(param - param_min, adaptor.Period()) + param_min;
    double distance = closest.Orientation() == TopAbs_FORWARD
                          ? GCPnts_AbscissaPoint::Length(adaptor, param_min, param)
                          : GCPnts_AbscissaPoint::Length(adaptor, param, param_max);
    for (BRepTools_WireExplorer ex(wire); ex.More(); ex.Next()) {
      const TopoDS_Edge &edge = ex.Current();
      if (BRep_Tool::Degenerated(edge)) continue;
      if (edge.IsEqual(closest)) break;
      BRepAdaptor_Curve c(edge);
      distance += GCPnts_AbscissaPoint::Length(c);
    }
    out[0] = distance;
    return 1;
  });
}

// Mixin1D.normal: the axis of a circle or ellipse, else the normal of the
// plane the curve lies in.
int tp_curve_normal(const void *s, double *out) {
  return guard("normal", 0, [&] {
    if (S(s).ShapeType() == TopAbs_EDGE) {
      BRepAdaptor_Curve c(TopoDS::Edge(S(s)));
      if (c.GetType() == GeomAbs_Circle) {
        put_xyz(out, c.Circle().Axis().Direction().XYZ());
        return 1;
      }
      if (c.GetType() == GeomAbs_Ellipse) {
        put_xyz(out, c.Ellipse().Axis().Direction().XYZ());
        return 1;
      }
    }
    BRepLib_FindSurface finder(S(s), -1, true);
    Handle(Geom_Plane) plane =
        finder.Found() ? Handle(Geom_Plane)::DownCast(finder.Surface()) : Handle(Geom_Plane)();
    if (plane.IsNull()) {
      g_error = "Normal not defined";
      return 0;
    }
    put_xyz(out, plane->Pln().Axis().Direction().XYZ());
    return 1;
  });
}

int tp_edge_radius(const void *e, double *out) {
  return guard("radius", 0, [&] {
    BRepAdaptor_Curve c(TopoDS::Edge(S(e)));
    if (c.GetType() != GeomAbs_Circle) {
      g_error = "Shape could not be reduced to a circle";
      return 0;
    }
    out[0] = c.Circle().Radius();
    return 1;
  });
}

// --- edges --------------------------------------------------------------------

void *tp_edge_reversed_rebuilt(const void *e) {
  return guard("reversed", (void *)nullptr, [&] {
    double first, last;
    Handle(Geom_Curve) curve = BRep_Tool::Curve(TopoDS::Edge(S(e)), first, last);
    if (curve.IsNull()) throw Standard_Failure("the edge has no 3D curve");
    double f = curve->ReversedParameter(first);
    double l = curve->ReversedParameter(last);
    return wrap(BRepBuilderAPI_MakeEdge(curve->Reversed(), l, f).Edge());
  });
}

void *tp_edge_trim(const void *e, double u1, double u2) {
  return guard("trim", (void *)nullptr, [&] {
    double first, last;
    Handle(Geom_Curve) curve = BRep_Tool::Curve(TopoDS::Edge(S(e)), first, last);
    return wrap(BRepBuilderAPI_MakeEdge(curve, std::min(u1, u2), std::max(u1, u2)).Edge());
  });
}

void *tp_edge_trim_to_length(const void *e, double u, double length) {
  return guard("trim_to_length", (void *)nullptr, [&] {
    double first, last;
    Handle(Geom_Curve) curve = BRep_Tool::Curve(TopoDS::Edge(S(e)), first, last);
    GeomAdaptor_Curve adaptor(curve);
    GCPnts_AbscissaPoint abscissa(adaptor, length, u);
    double end = abscissa.Parameter();
    Handle(Geom_TrimmedCurve) trimmed =
        new Geom_TrimmedCurve(curve, std::min(u, end), std::max(u, end));
    return wrap(BRepBuilderAPI_MakeEdge(trimmed).Edge());
  });
}

void *tp_edge_from_axis(double *axis) {
  return guard("Edge", (void *)nullptr, [&] {
    Handle(Geom_Line) line = new Geom_Line(pnt_at(axis), gp_Dir(axis[3], axis[4], axis[5]));
    return wrap(BRepBuilderAPI_MakeEdge(line).Edge());
  });
}

void *tp_make_parabola(double *ax2, double focal, double start, double end, int ccw) {
  return guard("make_parabola", (void *)nullptr, [&] {
    gp_Parab parabola(ax2_from(ax2), focal);
    return edge_of(GC_MakeArcOfParabola(parabola, start * k_deg, end * k_deg, ccw != 0).Value());
  });
}

void *tp_make_hyperbola(double *ax2, double x_radius, double y_radius, double start, double end,
                        int ccw) {
  return guard("make_hyperbola", (void *)nullptr, [&]() -> void * {
    gp_Ax2 plane = ax2_from(ax2);
    gp_Ax1 normal(plane.Location(), plane.Direction());
    double correction = 0.0;
    gp_Hypr hyperbola;
    if (y_radius > x_radius) {
      correction = 90.0 * k_deg;
      hyperbola = gp_Hypr(plane, y_radius, x_radius).Rotated(normal, correction);
    } else {
      hyperbola = gp_Hypr(plane, x_radius, y_radius);
    }
    if (start == end) return wrap(BRepBuilderAPI_MakeEdge(hyperbola).Edge());
    return edge_of(GC_MakeArcOfHyperbola(hyperbola, start * k_deg - correction,
                                         end * k_deg - correction, ccw != 0)
                       .Value());
  });
}

void *tp_make_bspline(double *poles, int count, double *weights, int weight_count, double *knots,
                      double *mults, int knot_count, int degree, int periodic) {
  return guard("make_bspline", (void *)nullptr, [&]() -> void * {
    TColgp_Array1OfPnt p(1, count);
    for (int i = 0; i < count; ++i) p.SetValue(i + 1, pnt_at(poles + 3 * i));
    TColStd_Array1OfReal k(1, knot_count);
    TColStd_Array1OfInteger m(1, knot_count);
    for (int i = 0; i < knot_count; ++i) {
      k.SetValue(i + 1, knots[i]);
      m.SetValue(i + 1, (int)mults[i]);
    }
    Handle(Geom_BSplineCurve) curve;
    if (weight_count > 0) {
      TColStd_Array1OfReal w(1, weight_count);
      for (int i = 0; i < weight_count; ++i) w.SetValue(i + 1, weights[i]);
      curve = new Geom_BSplineCurve(p, w, k, m, degree, periodic != 0);
    } else {
      curve = new Geom_BSplineCurve(p, k, m, degree, periodic != 0);
    }
    return edge_of(curve);
  });
}

void *tp_make_spline_approx(double *points, int count, double tol, int smoothing,
                            double *weights, int min_deg, int max_deg) {
  return guard("make_spline_approx", (void *)nullptr, [&]() -> void * {
    TColgp_Array1OfPnt pnts(1, count);
    for (int i = 0; i < count; ++i) pnts.SetValue(i + 1, pnt_at(points + 3 * i));
    std::unique_ptr<GeomAPI_PointsToBSpline> builder;
    if (smoothing)
      builder.reset(new GeomAPI_PointsToBSpline(pnts, weights[0], weights[1], weights[2],
                                                std::max(max_deg, 6), GeomAbs_C2, tol));
    else
      builder.reset(new GeomAPI_PointsToBSpline(pnts, min_deg, max_deg, GeomAbs_C2, tol));
    if (!builder->IsDone()) {
      g_error = "B-spline approximation failed";
      return nullptr;
    }
    return edge_of(builder->Curve());
  });
}

// Edges where 2D curves on a plane cross (Edge.find_intersection_points);
// buffer: x, y in the plane per point.
int tp_intersect_2d(const void *a, const void *b, int has_b, double *ax2, double tol) {
  return guard("find_intersection_points", -1, [&] {
    gp_Pln pln(gp_Ax3(ax2_from(ax2)));
    TopoDS_Face face = BRepBuilderAPI_MakeFace(pln).Face();
    Handle(Geom_Surface) surface = BRep_Tool::Surface(face);
    double f, l;
    Handle(Geom2d_Curve) c1 =
        BRep_Tool::CurveOnPlane(TopoDS::Edge(S(a)), surface, TopLoc_Location(), f, l);
    if (c1.IsNull()) throw Standard_Failure("the edge has no curve on the plane");
    std::unique_ptr<Geom2dAPI_InterCurveCurve> inter;
    if (has_b) {
      Handle(Geom2d_Curve) c2 =
          BRep_Tool::CurveOnPlane(TopoDS::Edge(S(b)), surface, TopLoc_Location(), f, l);
      if (c2.IsNull()) throw Standard_Failure("the edge has no curve on the plane");
      inter.reset(new Geom2dAPI_InterCurveCurve(c1, c2, tol));
    } else {
      inter.reset(new Geom2dAPI_InterCurveCurve(c1, tol));
    }
    g_buffer.clear();
    for (int i = 1; i <= inter->NbPoints(); ++i) {
      g_buffer.push_back(inter->Point(i).X());
      g_buffer.push_back(inter->Point(i).Y());
    }
    return (int)g_buffer.size();
  });
}

// --- analytic recognition -------------------------------------------------------

// 1 line, 2 circle (out: ax2[9], radius), 0 neither.
int tp_canonical_curve(const void *e, double tol, double *out) {
  return guard("to_analytic", 0, [&] {
    gp_Lin line;
    if (ShapeAnalysis_CanonicalRecognition(S(e)).IsLine(tol, line)) return 1;
    gp_Circ circle;
    if (ShapeAnalysis_CanonicalRecognition(S(e)).IsCircle(tol, circle)) {
      put_ax2(out, circle.Position());
      out[9] = circle.Radius();
      return 2;
    }
    return 0;
  });
}

// A circle (ellipse false) or ellipse edge running the way the points
// (start, middle, end, quarter) do (the end of Edge.to_analytic).
void *tp_conic_edge(int ellipse, double *ax2, double r1, double r2, double *points, int closed) {
  return guard("to_analytic", (void *)nullptr, [&] {
    if (ellipse) return wrap(oriented_conic_edge(gp_Elips(ax2_from(ax2), r1, r2), points, closed));
    return wrap(oriented_conic_edge(gp_Circ(ax2_from(ax2), r1), points, closed));
  });
}

// _ellipse_through: the ellipse fitted through points of the edge in a
// plane. out: ax2[9], major, minor.
int tp_ellipse_through(const void *e, double *plane_ax2, double tol, double *out) {
  return guard("to_analytic", 0, [&] {
    gp_Ax2 plane = ax2_from(plane_ax2);
    gp_XYZ o = plane.Location().XYZ(), xd = plane.XDirection().XYZ(),
           yd = plane.YDirection().XYZ(), zd = plane.Direction().XYZ();
    BRepAdaptor_Curve adaptor(TopoDS::Edge(S(e)));
    double first = adaptor.FirstParameter(), last = adaptor.LastParameter();
    std::vector<gp_Pnt> points;
    for (int i = 0; i < 25; ++i) points.push_back(adaptor.Value(first + (last - first) * i / 24));
    std::vector<double> lu, lv;
    for (int i = 0; i < 25; i += 2) {
      gp_XYZ d = points[i].XYZ() - o;
      lu.push_back(d.Dot(xd));
      lv.push_back(d.Dot(yd));
    }
    int n = (int)lu.size();
    double mu = 0, mv = 0;
    for (int i = 0; i < n; ++i) {
      mu += lu[i];
      mv += lv[i];
    }
    mu /= n;
    mv /= n;
    double ptp_u = *std::max_element(lu.begin(), lu.end()) - *std::min_element(lu.begin(), lu.end());
    double ptp_v = *std::max_element(lv.begin(), lv.end()) - *std::min_element(lv.begin(), lv.end());
    double scale = std::max(ptp_u, ptp_v);
    if (!(scale > 0)) return 0;
    math_Matrix normal(1, 6, 1, 6, 0.0);
    for (int i = 0; i < n; ++i) {
      double u = (lu[i] - mu) / scale, v = (lv[i] - mv) / scale;
      double row[6] = {u * u, u * v, v * v, u, v, 1.0};
      for (int r = 0; r < 6; ++r)
        for (int c = 0; c < 6; ++c) normal(r + 1, c + 1) += row[r] * row[c];
    }
    math_Jacobi jacobi(normal);
    if (!jacobi.IsDone()) return 0;
    int smallest = 1;
    for (int i = 2; i <= 6; ++i)
      if (jacobi.Value(i) < jacobi.Value(smallest)) smallest = i;
    double a = jacobi.Vectors()(1, smallest), b = jacobi.Vectors()(2, smallest),
           c = jacobi.Vectors()(3, smallest), d = jacobi.Vectors()(4, smallest),
           ee = jacobi.Vectors()(5, smallest), f = jacobi.Vectors()(6, smallest);
    if (b * b - 4 * a * c >= 0) return 0;
    // centre: 2Q x = -(d, e)
    double q11 = a, q12 = b / 2, q22 = c;
    double det = 4 * (q11 * q22 - q12 * q12);
    double cu = (-d * 2 * q22 + ee * 2 * q12) / det;
    double cv = (-ee * 2 * q11 + d * 2 * q12) / det;
    double constant = cu * (q11 * cu + q12 * cv) + cv * (q12 * cu + q22 * cv) + d * cu + ee * cv + f;
    // eigen decomposition of the symmetric 2x2 Q, ascending as numpy's eigh
    double mean = (q11 + q22) / 2, diff = (q11 - q22) / 2;
    double root = std::sqrt(diff * diff + q12 * q12);
    double eig[2] = {mean - root, mean + root};
    double axes[2][2];  // axes[k] = eigenvector of eig[k]
    for (int k = 0; k < 2; ++k) {
      double vx, vy;
      // the better conditioned of the two rows of (Q - eig I)
      double ax = eig[k] - q22, ay = q12, bx = q12, by = eig[k] - q11;
      if (std::hypot(ax, ay) >= std::hypot(bx, by) && std::hypot(ax, ay) > 1e-300) {
        vx = ax;
        vy = ay;
      } else if (std::hypot(bx, by) > 1e-300) {
        vx = bx;
        vy = by;
      } else {
        bool first_axis = (q11 <= q22) == (k == 0);
        vx = first_axis ? 1 : 0;
        vy = first_axis ? 0 : 1;
      }
      double len = std::hypot(vx, vy);
      axes[k][0] = vx / len;
      axes[k][1] = vy / len;
    }
    double radii[2];
    for (int k = 0; k < 2; ++k) {
      radii[k] = std::sqrt(-constant / eig[k]) * scale;
      if (!std::isfinite(radii[k])) return 0;
    }
    if (std::min(radii[0], radii[1]) <= tol) return 0;
    int major = radii[1] > radii[0] ? 1 : 0;
    double center_u = cu * scale + mu, center_v = cv * scale + mv;
    gp_Pnt center(o + xd * center_u + yd * center_v);
    gp_Dir x_dir(xd * axes[major][0] + yd * axes[major][1]);
    gp_Ax2 frame(center, gp_Dir(zd), x_dir);
    gp_Elips ellipse(frame, radii[major], radii[1 - major]);
    TopoDS_Edge whole = BRepBuilderAPI_MakeEdge(ellipse).Edge();
    for (int i = 1; i < 25; i += 2)
      if (vertex_edge_distance(points[i], whole) > tol) return 0;
    put_ax2(out, ellipse.Position());
    out[9] = radii[major];
    out[10] = radii[1 - major];
    return 1;
  });
}

// _analytic_subset: do the points (five, along the inner edge) lie on the
// line, circle or ellipse of `outer` within the stretch it covers?
int tp_analytic_subset(const void *outer, double *points, int inner_closed, double tol) {
  return guard("is_subset_of", 0, [&]() -> int {
    BRepAdaptor_Curve adaptor(TopoDS::Edge(S(outer)));
    double first = adaptor.FirstParameter(), last = adaptor.LastParameter();
    std::vector<double> params;
    GeomAbs_CurveType type = adaptor.GetType();
    for (int i = 0; i < 5; ++i) {
      gp_Pnt p = pnt_at(points + 3 * i);
      double u;
      gp_Pnt on;
      if (type == GeomAbs_Line) {
        u = ElCLib::Parameter(adaptor.Line(), p);
        on = ElCLib::Value(u, adaptor.Line());
      } else if (type == GeomAbs_Circle) {
        u = ElCLib::Parameter(adaptor.Circle(), p);
        on = ElCLib::Value(u, adaptor.Circle());
      } else {
        u = ElCLib::Parameter(adaptor.Ellipse(), p);
        on = ElCLib::Value(u, adaptor.Ellipse());
      }
      if (p.Distance(on) > tol) return 0;
      params.push_back(u);
    }
    if (type == GeomAbs_Line) {
      double low = std::min(params[0], params[4]), high = std::max(params[0], params[4]);
      return first - tol <= low && high <= last + tol;
    }
    double slack =
        type == GeomAbs_Circle ? tol / adaptor.Circle().Radius() : tol / adaptor.Ellipse().MinorRadius();
    double outer_span = last - first;
    if (outer_span >= 2 * M_PI - slack) return 1;
    if (inner_closed) return 0;
    auto range = periodic_range(params[0], params[2], params[4], 2 * M_PI);
    double offset = py_mod(range.first - first, 2 * M_PI);
    if (offset > 2 * M_PI - slack) offset -= 2 * M_PI;
    return offset >= -slack && offset + range.second <= outer_span + slack;
  });
}

// _extended_to without its final subset check: base extended along its own
// curve over the points (start, middle, end of extra); null without an
// error where extra is not on that curve or apart from base.
void *tp_extended_to(const void *base, double *points, double tol, double base_length) {
  return guard("merge", (void *)nullptr, [&]() -> void * {
    double first, last;
    Handle(Geom_Curve) curve = BRep_Tool::Curve(TopoDS::Edge(S(base)), first, last);
    if (curve.IsNull() || !(base_length > 0)) return nullptr;
    Handle(Geom_TrimmedCurve) trimmed = Handle(Geom_TrimmedCurve)::DownCast(curve);
    if (!trimmed.IsNull()) curve = trimmed->BasisCurve();
    double params[3];
    for (int i = 0; i < 3; ++i) {
      GeomAPI_ProjectPointOnCurve projector(pnt_at(points + 3 * i), curve);
      if (projector.NbPoints() == 0 || projector.LowerDistance() > tol) return nullptr;
      params[i] = projector.LowerDistanceParameter();
    }
    double slack = tol * (last - first) / base_length;
    double low, high;
    if (curve->IsPeriodic()) {
      double period = curve->Period();
      auto range = periodic_range(params[0], params[1], params[2], period);
      double offset = py_mod(range.first - first, period);
      if (offset <= last - first + slack) {
        low = first;
        high = first + std::max(last - first, offset + range.second);
      } else if (offset + range.second >= period - slack) {
        low = range.first;
        high = range.first + std::max(range.second, period - offset + last - first);
      } else {
        return nullptr;
      }
      high = std::min(high, low + period);
    } else {
      low = std::min(params[0], params[2]);
      high = std::max(params[0], params[2]);
      if (low > last + slack || high < first - slack) return nullptr;
      low = std::min(low, first);
      high = std::max(high, last);
    }
    BRepBuilderAPI_MakeEdge builder(curve, low, high);
    if (!builder.IsDone()) return nullptr;
    return wrap(builder.Edge());
  });
}

// The geometry of an edge's curve for Edge.geom_equal; buffer layout by
// type: circle r, loc, dir; ellipse/hyperbola major, minor, loc, dir;
// parabola focal, loc, dir; bezier degree, n, rational, poles, weights;
// bspline degree, periodic, n, k, rational, poles, weights, knots,
// multiplicities; offset value, dir.
int tp_curve_data(const void *e) {
  return guard("geom_equal", -1, [&] {
    BRepAdaptor_Curve c(TopoDS::Edge(S(e)));
    g_buffer.clear();
    auto push = [&](const gp_XYZ &p) {
      g_buffer.push_back(p.X());
      g_buffer.push_back(p.Y());
      g_buffer.push_back(p.Z());
    };
    switch (c.GetType()) {
      case GeomAbs_Circle: {
        gp_Circ k = c.Circle();
        g_buffer.push_back(k.Radius());
        push(k.Location().XYZ());
        push(k.Axis().Direction().XYZ());
        break;
      }
      case GeomAbs_Ellipse: {
        gp_Elips k = c.Ellipse();
        g_buffer.push_back(k.MajorRadius());
        g_buffer.push_back(k.MinorRadius());
        push(k.Location().XYZ());
        push(k.Axis().Direction().XYZ());
        break;
      }
      case GeomAbs_Hyperbola: {
        gp_Hypr k = c.Hyperbola();
        g_buffer.push_back(k.MajorRadius());
        g_buffer.push_back(k.MinorRadius());
        push(k.Location().XYZ());
        push(k.Axis().Direction().XYZ());
        break;
      }
      case GeomAbs_Parabola: {
        gp_Parab k = c.Parabola();
        g_buffer.push_back(k.Focal());
        push(k.Location().XYZ());
        push(k.Axis().Direction().XYZ());
        break;
      }
      case GeomAbs_BezierCurve: {
        Handle(Geom_BezierCurve) k = c.Bezier();
        g_buffer.push_back(k->Degree());
        g_buffer.push_back(k->NbPoles());
        g_buffer.push_back(k->IsRational() ? 1 : 0);
        for (int i = 1; i <= k->NbPoles(); ++i) push(k->Pole(i).XYZ());
        for (int i = 1; i <= k->NbPoles(); ++i) g_buffer.push_back(k->Weight(i));
        break;
      }
      case GeomAbs_BSplineCurve: {
        Handle(Geom_BSplineCurve) k = c.BSpline();
        g_buffer.push_back(k->Degree());
        g_buffer.push_back(k->IsPeriodic() ? 1 : 0);
        g_buffer.push_back(k->NbPoles());
        g_buffer.push_back(k->NbKnots());
        g_buffer.push_back(k->IsRational() ? 1 : 0);
        for (int i = 1; i <= k->NbPoles(); ++i) push(k->Pole(i).XYZ());
        for (int i = 1; i <= k->NbPoles(); ++i) g_buffer.push_back(k->Weight(i));
        for (int i = 1; i <= k->NbKnots(); ++i) g_buffer.push_back(k->Knot(i));
        for (int i = 1; i <= k->NbKnots(); ++i) g_buffer.push_back(k->Multiplicity(i));
        break;
      }
      case GeomAbs_OffsetCurve: {
        Handle(Geom_OffsetCurve) k = c.OffsetCurve();
        g_buffer.push_back(k->Offset());
        push(k->Direction().XYZ());
        break;
      }
      default: break;
    }
    return (int)g_buffer.size();
  });
}

void *tp_offset_basis(const void *e) {
  return guard("geom_equal", (void *)nullptr, [&] {
    BRepAdaptor_Curve c(TopoDS::Edge(S(e)));
    return wrap(BRepBuilderAPI_MakeEdge(c.OffsetCurve()->BasisCurve()).Edge());
  });
}

// --- offsets ------------------------------------------------------------------------

// BRepOffsetAPI_MakeOffset of a wire; on_plane gives the spine face of a
// straight wire. kind: 0 arc, 1 intersection, 2 tangent.
void *tp_offset_2d(const void *wire, int kind, double distance, int on_plane, double *ax2) {
  return guard("offset_2d", (void *)nullptr, [&]() -> void * {
    static const GeomAbs_JoinType joins[] = {GeomAbs_Arc, GeomAbs_Intersection, GeomAbs_Tangent};
    BRepOffsetAPI_MakeOffset builder;
    if (on_plane) {
      TopoDS_Face spine = BRepBuilderAPI_MakeFace(gp_Pln(gp_Ax3(ax2_from(ax2)))).Face();
      builder.Init(spine, joins[kind]);
    } else {
      builder.Init(joins[kind]);
    }
    builder.AddWire(TopoDS::Wire(S(wire)));
    builder.Perform(distance);
    if (!builder.IsDone()) {
      g_error = "2D offset failed";
      return nullptr;
    }
    return wrap(builder.Shape());
  });
}

// _offset_curves_to_bsplines for one edge.
void *tp_offset_to_bspline(const void *e) {
  return guard("offset_2d", (void *)nullptr, [&]() -> void * {
    const TopoDS_Edge &edge = TopoDS::Edge(S(e));
    BRepAdaptor_Curve adaptor(edge);
    Handle(Geom_TrimmedCurve) piece = new Geom_TrimmedCurve(
        adaptor.Curve().Curve(), adaptor.FirstParameter(), adaptor.LastParameter());
    GeomConvert_ApproxCurve approximation(piece, k_tolerance / 10, GeomAbs_C2, 100, 9);
    if (!approximation.HasResult()) {
      g_error = "2D offset curve could not be converted to a spline";
      return nullptr;
    }
    TopoDS_Edge fitted = BRepBuilderAPI_MakeEdge(approximation.Curve()).Edge();
    fitted.Location(edge.Location());
    fitted.Orientation(edge.Orientation());
    return wrap(fitted);
  });
}

// --- wires ------------------------------------------------------------------------

// ShapeAnalysis_FreeBounds::ConnectEdgesToWires: a compound of the wires.
void *tp_connect_edges(const void *const *edges, int count, double tol) {
  return guard("edges_to_wires", (void *)nullptr, [&] {
    Handle(TopTools_HSequenceOfShape) in = new TopTools_HSequenceOfShape();
    for (int i = 0; i < count; ++i) in->Append(S(edges[i]));
    Handle(TopTools_HSequenceOfShape) out;
    ShapeAnalysis_FreeBounds::ConnectEdgesToWires(in, tol, false, out);
    std::vector<TopoDS_Shape> wires;
    for (int i = 1; i <= out->Length(); ++i) wires.push_back(out->Value(i));
    return wrap(compound_of(wires));
  });
}

void *tp_stitch(const void *a, const void *b) {
  return guard("stitch", (void *)nullptr, [&] {
    BRepBuilderAPI_MakeWire builder;
    builder.Add(TopoDS::Wire(S(a)));
    builder.Add(TopoDS::Wire(S(b)));
    builder.Build();
    return wrap(builder.Wire());
  });
}

// BRepBuilderAPI_MakeWire adding the edges one at a time.
void *tp_make_wire_in_turn(const void *const *edges, int count) {
  return guard("make_wire", (void *)nullptr, [&] {
    BRepBuilderAPI_MakeWire builder;
    for (int i = 0; i < count; ++i) builder.Add(TopoDS::Edge(S(edges[i])));
    builder.Build();
    return wrap(builder.Wire());
  });
}

void *tp_fix_degenerate_edges(const void *w, double precision) {
  return guard("fix_degenerate_edges", (void *)nullptr, [&] {
    ShapeFix_Wireframe fix(S(w));
    fix.SetPrecision(precision);
    fix.SetMaxTolerance(1e-6);
    fix.FixSmallEdges();
    fix.FixWireGaps();
    return wrap(fix.Shape());
  });
}

// Wire._to_bspline: the edges joined into one B-spline edge.
void *tp_wire_to_bspline(const void *w) {
  return guard("to_bspline", (void *)nullptr, [&]() -> void * {
    GeomConvert_CompCurveToBSplineCurve builder;
    for (BRepTools_WireExplorer ex(TopoDS::Wire(S(w))); ex.More(); ex.Next()) {
      const TopoDS_Edge &edge = ex.Current();
      if (BRep_Tool::Degenerated(edge)) continue;
      double first, last;
      Handle(Geom_Curve) curve = BRep_Tool::Curve(edge, first, last);
      if (curve.IsNull()) {
        g_error = "Failed to build bspline.";
        return nullptr;
      }
      Handle(Geom_TrimmedCurve) piece = new Geom_TrimmedCurve(curve, first, last);
      if (!builder.Add(piece, k_tolerance)) {
        g_error = "Failed to build bspline.";
        return nullptr;
      }
    }
    BRepBuilderAPI_MakeEdge edge(builder.BSplineCurve());
    if (!edge.IsDone()) {
      g_error = "Failed to build bspline.";
      return nullptr;
    }
    return wrap(edge.Edge());
  });
}

// Wire.chamfer_2d on the face the wire bounds.
void *tp_chamfer_2d(const void *wire, const void *const *vertices, int count, double d1,
                    double d2, const void *reference, int has_reference) {
  return guard("chamfer_2d", (void *)nullptr, [&]() -> void * {
    TopoDS_Face face = face_from_wire(S(wire));
    BRepFilletAPI_MakeFillet2d builder(face);
    TopTools_IndexedDataMapOfShapeListOfShape map;
    TopExp::MapShapesAndAncestors(face, TopAbs_VERTEX, TopAbs_EDGE, map);
    for (int i = 0; i < count; ++i) {
      const TopoDS_Shape &v = S(vertices[i]);
      if (v.IsNull()) continue;
      const TopTools_ListOfShape &edges = map.FindFromKey(v);
      TopoDS_Shape e1 = edges.First(), e2 = edges.Last();
      if (has_reference) {
        if (e1.IsSame(S(reference))) {
        } else if (e2.IsSame(S(reference))) {
          std::swap(e1, e2);
        } else {
          g_error = "reference edge not in edges";
          return nullptr;
        }
      }
      builder.AddChamfer(TopoDS::Edge(e1), TopoDS::Edge(e2), d1, d2);
    }
    builder.Build();
    ShapeFix_Shape fix(builder.Shape());
    fix.Perform();
    TopoDS_Shape result = fix.Shape();
    if (result.ShapeType() != TopAbs_FACE) {
      g_error = "An internal error occurred creating the chamfer";
      return nullptr;
    }
    TopoDS_Wire outer = BRepTools::OuterWire(TopoDS::Face(result));
    record_algorithm(builder, one_shape_list(S(wire)), outer);  // ShapeHistory.from_algorithm
    return wrap(outer);
  });
}

// _make_2tan_rad_arcs for two unqualified edges on Plane.XY with
// Sagitta.BOTH: both arcs of every circle of the radius tangent to them.
void *tp_2tan_rad_arcs(const void *e1, const void *e2, double radius) {
  return guard("fillet_2d", (void *)nullptr, [&]() -> void * {
    gp_Pln pln_xy;
    Handle(Geom2d_Curve) curves[2];
    double firsts[2], lasts[2];
    std::vector<Geom2dAdaptor_Curve> adaptors;
    const void *edges[2] = {e1, e2};
    for (int j = 0; j < 2; ++j) {
      Handle(Geom_Curve) c3 = BRep_Tool::Curve(TopoDS::Edge(S(edges[j])), firsts[j], lasts[j]);
      if (c3.IsNull()) throw Standard_Failure("the edge has no 3D curve");
      curves[j] = GeomAPI::To2d(c3, pln_xy);
      adaptors.emplace_back(curves[j], firsts[j], lasts[j]);
    }
    Geom2dGcc_QualifiedCurve q1(adaptors[0], GccEnt_unqualified);
    Geom2dGcc_QualifiedCurve q2(adaptors[1], GccEnt_unqualified);
    std::unique_ptr<Geom2dGcc_Circ2d2TanRad> gcc;
    try {
      gcc.reset(new Geom2dGcc_Circ2d2TanRad(q1, q2, radius, k_tolerance));
    } catch (const Standard_Failure &) {
      g_error = "Unable to find a tangent arc";
      return nullptr;
    }
    if (!gcc->IsDone() || gcc->NbSolutions() == 0) {
      g_error = "Unable to find a tangent arc";
      return nullptr;
    }
    auto ok = [&](int j, double u) {
      if (curves[j]->IsPeriodic()) u = norm_on_period(u, firsts[j], curves[j]->Period());
      return firsts[j] - k_tolerance <= u && u <= lasts[j] + k_tolerance;
    };
    std::vector<TopoDS_Shape> solutions;
    for (int i = 1; i <= gcc->NbSolutions(); ++i) {
      gp_Circ2d circ = gcc->ThisSolution(i);
      gp_Pnt2d center = circ.Location();
      double sol_radius = circ.Radius();
      double u_circ[2];
      bool valid = true;
      for (int j = 0; j < 2 && valid; ++j) {
        double u_circ_s, u_arg_s;
        gp_Pnt2d p_tmp;
        if (j == 0)
          gcc->Tangency1(i, u_circ_s, u_arg_s, p_tmp);
        else
          gcc->Tangency2(i, u_circ_s, u_arg_s, p_tmp);
        gp_Pnt2d p_s = curves[j]->Value(u_arg_s);
        if (std::abs(p_s.Distance(center) - sol_radius) < k_tolerance && ok(j, u_arg_s)) {
          u_circ[j] = u_circ_s;
          continue;
        }
        Geom2dAPI_ProjectPointOnCurve proj(center, curves[j]);
        if (proj.NbPoints() == 0) {
          valid = false;
          break;
        }
        double u_act = proj.LowerDistanceParameter();
        gp_Pnt2d p_act = curves[j]->Value(u_act);
        if (std::abs(p_act.Distance(center) - sol_radius) > k_tolerance || !ok(j, u_act)) {
          valid = false;
          break;
        }
        u_circ[j] = std::atan2(p_act.Y() - center.Y(), p_act.X() - center.X());
      }
      if (!valid) continue;
      Handle(Geom2d_Circle) h2d = new Geom2d_Circle(circ);
      double period = h2d->Period();
      double u1n = norm_on_period(u_circ[0], 0.0, period);
      double u2n = norm_on_period(u_circ[1], 0.0, period);
      double d = u2n - u1n;
      if (d < 0.0) d += period;
      if (d <= k_tolerance || std::abs(period - d) <= k_tolerance) continue;
      solutions.push_back(edge_from_circle(h2d, u1n, u1n + d, false));
      solutions.push_back(edge_from_circle(h2d, u2n, u2n + (period - d), true));
    }
    return wrap(compound_of(solutions));
  });
}

// _split_edge_at_vertex on a copy of the edge: a compound of the pieces.
void *tp_split_edge_at(const void *e, double *point) {
  return guard("fillet_2d", (void *)nullptr, [&] {
    TopoDS_Shape copy = BRepBuilderAPI_Copy(S(e)).Shape();
    BOPAlgo_Splitter splitter;
    splitter.AddArgument(copy);
    splitter.AddTool(BRepBuilderAPI_MakeVertex(pnt_at(point)).Vertex());
    splitter.Perform();
    std::vector<TopoDS_Shape> pieces;
    for (TopExp_Explorer ex(splitter.Shape(), TopAbs_EDGE); ex.More(); ex.Next())
      pieces.push_back(ex.Current());
    return wrap(compound_of(pieces));
  });
}

// --- projection ---------------------------------------------------------------------

// BRepProj_Projection of a wire, each result oriented as the wire; a
// compound of them. parallel: along direction, else from the centre.
void *tp_project_wire(const void *w, const void *target, int parallel, double *v) {
  return guard("project_to_shape", (void *)nullptr, [&] {
    std::unique_ptr<BRepProj_Projection> projection;
    if (parallel)
      projection.reset(new BRepProj_Projection(S(w), S(target), gp_Dir(v[0], v[1], v[2])));
    else
      projection.reset(new BRepProj_Projection(S(w), S(target), pnt_at(v)));
    std::vector<TopoDS_Shape> wires;
    TopAbs_Orientation orientation = S(w).Orientation();
    for (; projection->More(); projection->Next()) {
      TopoDS_Wire current = projection->Current();
      wires.push_back(current.Orientation() == orientation ? TopoDS_Shape(current)
                                                           : current.Reversed());
    }
    return wrap(compound_of(wires));
  });
}

void *tp_first_vertex(const void *e) {
  return guard("first_vertex", (void *)nullptr,
               [&] { return wrap(TopExp::FirstVertex(TopoDS::Edge(S(e)))); });
}

// --- convexity ----------------------------------------------------------------------

// Mixin1D.convexity: 0 convex, 1 concave, 2 smooth, 3 saddle, -1 error.
int tp_convexity(const void *e, const void *parent) {
  return guard("convexity", -1, [&]() -> int {
    const TopoDS_Edge &edge = TopoDS::Edge(S(e));
    TopTools_IndexedDataMapOfShapeListOfShape map;
    TopExp::MapShapesAndAncestors(S(parent), TopAbs_EDGE, TopAbs_FACE, map);
    int found = 0;
    for (int i = 1; i <= map.Extent() && !found; ++i)
      if (map.FindKey(i).IsSame(edge)) found = i;
    for (int i = 1; i <= map.Extent() && !found; ++i)
      if (map.FindKey(i).IsPartner(edge)) found = i;
    std::vector<TopoDS_Face> faces;
    if (found) {
      const TopoDS_Shape &parent_edge = map.FindKey(found);
      TopLoc_Location relocation = edge.Location().Multiplied(parent_edge.Location().Inverted());
      TopTools_IndexedMapOfShape unique;
      for (const auto &f : map.FindFromIndex(found)) unique.Add(f);
      for (int i = 1; i <= unique.Extent(); ++i) faces.push_back(TopoDS::Face(unique(i).Moved(relocation)));
    }
    if (faces.size() == 1) {
      int count = 0;
      for (TopExp_Explorer ex(faces[0], TopAbs_EDGE); ex.More(); ex.Next())
        if (ex.Current().IsSame(edge)) ++count;
      if (count > 1) return 2;
      g_error =
          "this edge lies on one face only, so there is no crease to classify - convexity needs "
          "an edge shared by two faces";
      return -1;
    }
    if (faces.size() != 2) {
      g_error = std::to_string(faces.size()) +
                " faces meet at this edge - convexity needs exactly two";
      return -1;
    }
    const TopoDS_Face &face1 = faces[0], &face2 = faces[1];
    BRepAdaptor_Curve curve(edge);
    double first = curve.FirstParameter(), last = curve.LastParameter();
    double f, l;
    Handle(Geom2d_Curve) pcurve1 = BRep_Tool::CurveOnSurface(edge, face1, f, l);
    Handle(Geom2d_Curve) pcurve2 = BRep_Tool::CurveOnSurface(edge, face2, f, l);
    if (pcurve1.IsNull() || pcurve2.IsNull()) {
      g_error = "convexity: the edge has no curve on one of its faces";
      return -1;
    }
    bool reversed_in_face2 = false;
    bool on_face2 = false;
    for (TopExp_Explorer ex(face2, TopAbs_EDGE); ex.More(); ex.Next()) {
      if (ex.Current().IsSame(edge)) {
        reversed_in_face2 = ex.Current().Orientation() == TopAbs_REVERSED;
        on_face2 = true;
        break;
      }
    }
    if (!on_face2) {
      g_error = "edge is not on the face";
      return -1;
    }
    BRepGProp_Face props1(face1), props2(face2);
    bool convex = false, concave = false, smooth = false;
    const int samples = 7;
    for (int i = 0; i < samples; ++i) {
      double param = first + (last - first) * (i + 0.5) / samples;
      gp_Pnt point;
      gp_Vec tangent;
      curve.D1(param, point, tangent);
      gp_Pnt2d uv1 = pcurve1->Value(param), uv2 = pcurve2->Value(param);
      gp_Vec normal1, normal2;
      props1.Normal(uv1.X(), uv1.Y(), point, normal1);
      props2.Normal(uv2.X(), uv2.Y(), point, normal2);
      if (std::min({tangent.Magnitude(), normal1.Magnitude(), normal2.Magnitude()}) < 1e-12)
        continue;
      tangent.Normalize();
      normal1.Normalize();
      normal2.Normalize();
      if (normal1.Crossed(normal2).Magnitude() < 1e-4) {
        smooth = true;
        continue;
      }
      if (reversed_in_face2) tangent.Reverse();
      gp_Vec into_face2 = normal2.Crossed(tangent);
      if (into_face2.Dot(normal1) < 0)
        convex = true;
      else
        concave = true;
    }
    if (!convex && !concave && !smooth) {
      g_error = "the faces are degenerate along this edge";
      return -1;
    }
    if (convex && concave) return 3;
    if (convex) return 0;
    if (concave) return 1;
    return 2;
  });
}

}  // extern "C"
