// The rest of build123d's topology package: the constrained arc and line
// solvers (topology/constrained_lines.py) and the silhouette of a face
// (topology/silhouette.py), and OrientedBoundBox.corners (geometry.py).
#include "occt_util.hpp"
#include "history.hpp"
#include "topo_api.h"

#include <array>
#include <vector>

#include <BRepAlgoAPI_Splitter.hxx>
#include <BRepClass_FaceClassifier.hxx>
#include <BRepBndLib.hxx>
#include <Bnd_OBB.hxx>
#include <BRep_Builder.hxx>
#include <BRepTopAdaptor_TopolTool.hxx>
#include <Contap_Contour.hxx>
#include <Contap_Line.hxx>
#include <GCPnts_AbscissaPoint.hxx>
#include <Geom2dAPI_InterCurveCurve.hxx>
#include <Geom2dAPI_Interpolate.hxx>
#include <Geom2d_BSplineCurve.hxx>
#include <Geom2dAPI_ProjectPointOnCurve.hxx>
#include <Geom2dAdaptor_Curve.hxx>
#include <Geom2dGcc_Circ2d2TanOn.hxx>
#include <Geom2dGcc_Circ2d2TanRad.hxx>
#include <Geom2dGcc_Circ2d3Tan.hxx>
#include <Geom2dGcc_Circ2dTanCen.hxx>
#include <Geom2dGcc_Circ2dTanOnRad.hxx>
#include <Geom2dGcc_Lin2d2Tan.hxx>
#include <Geom2dGcc_Lin2dTanObl.hxx>
#include <Geom2dGcc_QualifiedCurve.hxx>
#include <Geom2d_CartesianPoint.hxx>
#include <Geom2d_Circle.hxx>
#include <Geom2d_Line.hxx>
#include <Geom2d_TrimmedCurve.hxx>
#include <GeomAPI.hxx>
#include <GeomProjLib.hxx>
#include <Geom_Plane.hxx>
#include <IntAna2d_AnaIntersection.hxx>
#include <IntAna2d_IntPoint.hxx>
#include <TColgp_HArray1OfPnt2d.hxx>
#include <gp_Lin2d.hxx>

using namespace shim;

namespace {

constexpr double k_tol = 1e-6;  // build123d's TOLERANCE

double py_fmod(double a, double b) {
  double r = std::fmod(a, b);
  if (r != 0.0 && ((r < 0.0) != (b < 0.0))) r += b;
  return r;
}

// _norm_on_period: u mapped into [first, first + period).
double norm_on_period(double u, double first, double period) {
  if (std::abs(u - first) < k_tol) return first;
  return py_fmod(u - first, period) + first;
}

// _forward_delta: the forward (positive) step from u1 to u2.
double forward_delta(double u1, double u2, double first, double period) {
  double d = norm_on_period(u2, first, period) - norm_on_period(u1, first, period);
  if (d < 0.0) d += period;
  return d;
}

const gp_Pln &pln_xy() {
  static gp_Pln pln(gp_Ax3(gp_Pnt(0, 0, 0), gp_Dir(0, 0, 1)));
  return pln;
}

const Handle(Geom_Plane) & surf_xy() {
  static Handle(Geom_Plane) surf = new Geom_Plane(pln_xy());
  return surf;
}

// One tangency input (_as_gcc_arg): an edge on Plane.XY as a qualified 2D
// curve, or a point.
struct Arg {
  bool is_edge = false;
  int qualifier = 0;
  gp_Pnt2d point;
  TopoDS_Edge edge;
  Handle(Geom2d_Curve) h2d;
  double first = 0.0, last = 0.0;
  std::unique_ptr<Geom2dAdaptor_Curve> adaptor;
  std::unique_ptr<Geom2dGcc_QualifiedCurve> qualified;
  Handle(Geom2d_CartesianPoint) cpoint;

  // _param_in_trim
  bool ok(double u) const {
    if (!is_edge) return true;
    if (h2d->IsPeriodic()) u = norm_on_period(u, first, h2d->Period());
    return first - k_tol <= u && u <= last + k_tol;
  }
};

// _edge_to_qualified_2d
void edge_arg(Arg &a, const TopoDS_Shape &shape, int qualifier) {
  a.is_edge = true;
  a.qualifier = qualifier;
  a.edge = TopoDS::Edge(shape);
  Handle(Geom_Curve) c3 = BRep_Tool::Curve(a.edge, a.first, a.last);
  if (c3.IsNull()) throw Standard_Failure("Can't create a qualified curve from empty edge");
  a.h2d = GeomAPI::To2d(c3, pln_xy());
  a.adaptor.reset(new Geom2dAdaptor_Curve(a.h2d, a.first, a.last));
  a.qualified.reset(new Geom2dGcc_QualifiedCurve(*a.adaptor, GccEnt_Position(qualifier)));
}

void point_arg(Arg &a, double x, double y) {
  a.is_edge = false;
  a.point = gp_Pnt2d(x, y);
  a.cpoint = new Geom2d_CartesianPoint(a.point);
}

// Arguments: per tangency (is_edge, qualifier, x, y) from `data`, edges in
// order from `edges`; returns the index of the next unused edge.
int read_args(std::vector<std::unique_ptr<Arg>> &args, int n, const double *data,
              const void *const *edges, int edge_count) {
  int next = 0;
  for (int i = 0; i < n; ++i) {
    std::unique_ptr<Arg> a(new Arg);
    const double *d = data + 4 * i;
    if (d[0] != 0.0) {
      if (next >= edge_count) throw Standard_Failure("missing edge argument");
      edge_arg(*a, S(edges[next++]), int(d[1]));
    } else {
      point_arg(*a, d[2], d[3]);
    }
    args.push_back(std::move(a));
  }
  return next;
}

// The solvers take the edges first and the points after them (the MoonBit
// side orders them so); a point before an edge would leave a null curve.
void check_args(const std::vector<std::unique_ptr<Arg>> &args, int count, int n, int e0,
                int e1) {
  if (n < 1 || count < 8 + 4 * n) throw Standard_Failure("too few solver arguments");
  if (e0 < 0 || e0 >= n || e1 < 0 || e1 >= n) throw Standard_Failure("bad arc ends");
  for (size_t i = 1; i < args.size(); ++i)
    if (args[i]->is_edge && !args[i - 1]->is_edge)
      throw Standard_Failure("the edges must come before the points");
}

// _edge_from_circle
TopoDS_Edge edge_from_circle(const Handle(Geom2d_Circle) & circle, double u1, double u2,
                             bool reverse = false) {
  Handle(Geom2d_TrimmedCurve) arc = new Geom2d_TrimmedCurve(circle, u1, u2, true);
  if (reverse) arc->Reverse();
  TopoDS_Edge edge = BRepBuilderAPI_MakeEdge(arc, surf_xy()).Edge();
  BRepLib::BuildCurves3d(edge);
  return edge;
}

// _two_arc_edges_from_params: the minor and major arcs from u1 to u2.
std::vector<TopoDS_Edge> two_arcs(const gp_Circ2d &circ, double u1, double u2) {
  Handle(Geom2d_Circle) circle = new Geom2d_Circle(circ);
  double period = circle->Period();
  double d = forward_delta(u1, u2, 0.0, period);
  double u1n = norm_on_period(u1, 0.0, period);
  double u2n = norm_on_period(u2, 0.0, period);
  if (d <= k_tol || std::abs(period - d) <= k_tol) return {};
  return {edge_from_circle(circle, u1n, u1n + d),
          edge_from_circle(circle, u2n, u2n + (period - d), true)};
}

double edge_length(const TopoDS_Edge &e) {
  BRepAdaptor_Curve c(e);
  return GCPnts_AbscissaPoint::Length(c);
}

// The arcs of one solution per the Sagitta (0 short, 1 long, 2 both).
void add_arcs(std::vector<TopoDS_Shape> &out, const gp_Circ2d &circ, double u1, double u2,
              int sagitta) {
  std::vector<TopoDS_Edge> arcs = two_arcs(circ, u1, u2);
  if (arcs.empty()) return;
  if (sagitta == 2) {
    for (auto &a : arcs) out.push_back(a);
    return;
  }
  std::stable_sort(arcs.begin(), arcs.end(), [](const TopoDS_Edge &a, const TopoDS_Edge &b) {
    return edge_length(a) < edge_length(b);
  });
  out.push_back(sagitta == 0 ? arcs.front() : arcs.back());
}

// _circ_params_on_curves
void params_on_curves(const gp_Circ2d &circ, std::vector<double> &params,
                      const std::vector<std::unique_ptr<Arg>> &args) {
  Handle(Geom2d_Circle) circle = new Geom2d_Circle(circ);
  for (size_t i = 0; i < params.size(); ++i) {
    if (!args[i]->is_edge) continue;
    Geom2dAPI_ProjectPointOnCurve proj(circle->Value(params[i]), args[i]->h2d);
    if (proj.NbPoints() == 0 || proj.LowerDistance() > k_tol) params[i] += M_PI;
  }
}

// _enclosed_circ_param_offset (all inputs edges)
void enclosed_offset(const gp_Circ2d &circ, std::vector<double> &params,
                     const std::vector<std::unique_ptr<Arg>> &args) {
  std::vector<bool> is_circ;
  bool all = true;
  for (auto &a : args) {
    bool c = a->is_edge && BRepAdaptor_Curve(a->edge).GetType() == GeomAbs_Circle;
    is_circ.push_back(c);
    all = all && c;
  }
  if (all) return;
  gp_Pnt center(circ.Location().X(), circ.Location().Y(), 0.0);
  for (size_t i = 0; i < params.size(); ++i) {
    if (!args[i]->is_edge || !is_circ[i]) continue;
    gp_Circ c = BRepAdaptor_Curve(args[i]->edge).Circle();
    if (center.Distance(c.Location()) < c.Radius()) params[i] += M_PI;
  }
}

void *solver_failed(const char *msg) {
  g_error = msg;
  return nullptr;
}

template <class G>
void tangency(const G &gcc, int which, int i, double &u_circ, double &u_arg) {
  gp_Pnt2d p;
  if (which == 0)
    gcc.Tangency1(i, u_circ, u_arg, p);
  else if (which == 1)
    gcc.Tangency2(i, u_circ, u_arg, p);
}

// _make_2tan_rad_arcs
void *tan2_rad(std::vector<std::unique_ptr<Arg>> &args, double radius, int sagitta, int e0,
               int e1) {
  const char *msg = "Unable to find a tangent arc";
  std::unique_ptr<Geom2dGcc_Circ2d2TanRad> gcc;
  try {
    if (args[0]->is_edge && args[1]->is_edge)
      gcc.reset(new Geom2dGcc_Circ2d2TanRad(*args[0]->qualified, *args[1]->qualified, radius, k_tol));
    else if (args[0]->is_edge)
      gcc.reset(new Geom2dGcc_Circ2d2TanRad(*args[0]->qualified, args[1]->cpoint, radius, k_tol));
    else
      gcc.reset(new Geom2dGcc_Circ2d2TanRad(args[0]->cpoint, args[1]->cpoint, radius, k_tol));
  } catch (const Standard_Failure &) {
    return solver_failed(msg);
  }
  if (!gcc->IsDone() || gcc->NbSolutions() == 0) return solver_failed(msg);
  std::vector<TopoDS_Shape> out;
  for (int i = 1; i <= gcc->NbSolutions(); ++i) {
    gp_Circ2d circ = gcc->ThisSolution(i);
    gp_Pnt2d center = circ.Location();
    double sol_radius = circ.Radius();
    std::vector<double> u_circ(2);
    bool valid = true;
    for (int j = 0; j < 2 && valid; ++j) {
      double u_circ_s = 0, u_arg_s = 0;
      tangency(*gcc, j, i, u_circ_s, u_arg_s);
      const Arg &a = *args[j];
      if (!a.is_edge) {
        double dist = a.point.Distance(center);
        if (std::abs(dist - sol_radius) < k_tol)
          u_circ[j] = std::atan2(a.point.Y() - center.Y(), a.point.X() - center.X());
        else
          valid = false;
        continue;
      }
      gp_Pnt2d p_s = a.h2d->Value(u_arg_s);
      if (std::abs(p_s.Distance(center) - sol_radius) < k_tol && a.ok(u_arg_s)) {
        u_circ[j] = u_circ_s;
        continue;
      }
      Geom2dAPI_ProjectPointOnCurve proj(center, a.h2d);
      if (proj.NbPoints() == 0) {
        valid = false;
        break;
      }
      double u_arg_act = proj.LowerDistanceParameter();
      gp_Pnt2d p_act = a.h2d->Value(u_arg_act);
      if (std::abs(p_act.Distance(center) - sol_radius) > k_tol || !a.ok(u_arg_act)) {
        valid = false;
        break;
      }
      u_circ[j] = std::atan2(p_act.Y() - center.Y(), p_act.X() - center.X());
    }
    if (!valid) continue;
    add_arcs(out, circ, u_circ[e0], u_circ[e1], sagitta);
  }
  return wrap(compound_of(out));
}

// _make_2tan_on_arcs; args[2] is the center locus
void *tan2_on(std::vector<std::unique_ptr<Arg>> &args, int sagitta, int e0, int e1) {
  const char *msg = "Unable to find a tangent arc with center_on constraint";
  Arg &on = *args[2];
  Geom2dAdaptor_Curve adapt_on(on.h2d, on.first, on.last);
  std::vector<double> guesses;
  int edges = 0;
  for (auto &a : args)
    if (a->is_edge) {
      guesses.push_back((a->last - a->first) / 2 + a->first);
      ++edges;
    }
  std::unique_ptr<Geom2dGcc_Circ2d2TanOn> gcc;
  try {
    if (edges > 1) {
      if (args[0]->is_edge && args[1]->is_edge)
        gcc.reset(new Geom2dGcc_Circ2d2TanOn(*args[0]->qualified, *args[1]->qualified, adapt_on,
                                             k_tol, guesses[0], guesses[1], guesses[2]));
      else
        gcc.reset(new Geom2dGcc_Circ2d2TanOn(*args[0]->qualified, args[1]->cpoint, adapt_on, k_tol,
                                             guesses[0], guesses[1]));
    } else {
      gcc.reset(new Geom2dGcc_Circ2d2TanOn(args[0]->cpoint, args[1]->cpoint, adapt_on, k_tol));
    }
  } catch (const Standard_Failure &) {
    return solver_failed(msg);
  }
  if (!gcc->IsDone() || gcc->NbSolutions() == 0) return solver_failed(msg);
  std::vector<TopoDS_Shape> out;
  for (int i = 1; i <= gcc->NbSolutions(); ++i) {
    gp_Circ2d circ = gcc->ThisSolution(i);
    gp_Pnt2d center = circ.Location();
    bool misses = false;
    for (int j = 0; j < 2; ++j)
      if (!args[j]->is_edge && std::abs(center.Distance(args[j]->point) - circ.Radius()) > k_tol)
        misses = true;
    if (misses) continue;
    double u_circ1, u_arg1, u_circ2, u_arg2;
    tangency(*gcc, 0, i, u_circ1, u_arg1);
    if (!args[0]->ok(u_arg1)) continue;
    tangency(*gcc, 1, i, u_circ2, u_arg2);
    if (!args[1]->ok(u_arg2)) continue;
    std::vector<double> u{u_circ1, u_circ2};
    params_on_curves(circ, u, args);
    add_arcs(out, circ, u[e0], u[e1], sagitta);
  }
  return wrap(compound_of(out));
}

// _make_3tan_arcs; points come after the edges
void *tan3(std::vector<std::unique_ptr<Arg>> &args, int sagitta, int e0, int e1) {
  const char *msg = "Unable to find a circle tangent to all three objects";
  std::vector<double> g;
  int edges = 0;
  for (auto &a : args)
    if (a->is_edge) {
      g.push_back((a->last - a->first) / 2 + a->first);
      ++edges;
    }
  std::unique_ptr<Geom2dGcc_Circ2d3Tan> gcc;
  try {
    switch (edges) {
      case 3:
        gcc.reset(new Geom2dGcc_Circ2d3Tan(*args[0]->qualified, *args[1]->qualified,
                                           *args[2]->qualified, k_tol, g[0], g[1], g[2]));
        break;
      case 2:
        gcc.reset(new Geom2dGcc_Circ2d3Tan(*args[0]->qualified, *args[1]->qualified,
                                           args[2]->cpoint, k_tol, g[0], g[1]));
        break;
      case 1:
        gcc.reset(new Geom2dGcc_Circ2d3Tan(*args[0]->qualified, args[1]->cpoint, args[2]->cpoint,
                                           k_tol, g[0]));
        break;
      default:
        gcc.reset(
            new Geom2dGcc_Circ2d3Tan(args[0]->cpoint, args[1]->cpoint, args[2]->cpoint, k_tol));
    }
  } catch (const Standard_Failure &) {
    return solver_failed(msg);
  }
  if (!gcc->IsDone() || gcc->NbSolutions() == 0) return solver_failed(msg);
  std::vector<TopoDS_Shape> out;
  for (int i = 1; i <= gcc->NbSolutions(); ++i) {
    gp_Circ2d circ = gcc->ThisSolution(i);
    double uc[3], ua[3];
    gp_Pnt2d p;
    gcc->Tangency1(i, uc[0], ua[0], p);
    if (!args[0]->ok(ua[0])) continue;
    gcc->Tangency2(i, uc[1], ua[1], p);
    if (!args[1]->ok(ua[1])) continue;
    gcc->Tangency3(i, uc[2], ua[2], p);
    if (!args[2]->ok(ua[2])) continue;
    std::vector<double> u{uc[0], uc[1], uc[2]};
    if (edges == 3)
      enclosed_offset(circ, u, args);
    else
      params_on_curves(circ, u, args);
    add_arcs(out, circ, u[e0], u[e1], sagitta);
  }
  return wrap(compound_of(out));
}

// _make_tan_cen_arcs
void *tan_cen(std::vector<std::unique_ptr<Arg>> &args, double cx, double cy) {
  gp_Pnt2d c2d(cx, cy);
  std::vector<TopoDS_Shape> out;
  Arg &a = *args[0];
  if (!a.is_edge) {
    double dx = a.point.X() - cx, dy = a.point.Y() - cy;
    double r = std::sqrt(dx * dx + dy * dy);
    if (r <= k_tol) return wrap(compound_of(out));
    Handle(Geom2d_Circle) h2d = new Geom2d_Circle(gp_Circ2d(gp_Ax2d(c2d, gp_Dir2d(1, 0)), r));
    out.push_back(edge_from_circle(h2d, 0.0, h2d->Period()));
    return wrap(compound_of(out));
  }
  Geom2dGcc_Circ2dTanCen gcc(*a.qualified, new Geom2d_CartesianPoint(c2d), k_tol);
  if (!gcc.IsDone() || gcc.NbSolutions() == 0)
    return solver_failed("Unexpected: GCC failed to return a tangent circle");
  for (int i = 1; i <= gcc.NbSolutions(); ++i) {
    double u_circ, u_arg;
    gp_Pnt2d p;
    gcc.Tangency1(i, u_circ, u_arg, p);
    if (!a.ok(u_arg)) continue;
    Handle(Geom2d_Circle) h2d = new Geom2d_Circle(gcc.ThisSolution(i));
    out.push_back(edge_from_circle(h2d, 0.0, h2d->Period()));
  }
  return wrap(compound_of(out));
}

// _make_tan_on_rad_arcs; args[1] is the center locus
void *tan_on_rad(std::vector<std::unique_ptr<Arg>> &args, double radius) {
  Arg &a = *args[0];
  Arg &on = *args[1];
  std::unique_ptr<Geom2dGcc_Circ2dTanOnRad> gcc;
  if (a.is_edge)
    gcc.reset(new Geom2dGcc_Circ2dTanOnRad(*a.qualified, *on.adaptor, radius, k_tol));
  else
    gcc.reset(new Geom2dGcc_Circ2dTanOnRad(a.cpoint, *on.adaptor, radius, k_tol));
  if (!gcc->IsDone() || gcc->NbSolutions() == 0)
    return solver_failed("Unable to find circle(s) for TanOnRad constraints");
  std::vector<TopoDS_Shape> out;
  for (int i = 1; i <= gcc->NbSolutions(); ++i) {
    gp_Circ2d circ = gcc->ThisSolution(i);
    if (a.is_edge) {
      double u_circ, u_arg;
      gp_Pnt2d p;
      gcc->Tangency1(i, u_circ, u_arg, p);
      if (!a.ok(u_arg)) continue;
    }
    Geom2dAPI_ProjectPointOnCurve proj(circ.Location(), on.h2d);
    if (proj.NbPoints() == 0) continue;
    if (!on.ok(proj.Parameter(1))) continue;
    Handle(Geom2d_Circle) h2d = new Geom2d_Circle(circ);
    out.push_back(edge_from_circle(h2d, 0.0, h2d->Period()));
  }
  return wrap(compound_of(out));
}

// _edge_from_line
TopoDS_Edge edge_from_line(const gp_Pnt2d &p1, const gp_Pnt2d &p2) {
  TopoDS_Vertex v1 = BRepBuilderAPI_MakeVertex(gp_Pnt(p1.X(), p1.Y(), 0)).Vertex();
  TopoDS_Vertex v2 = BRepBuilderAPI_MakeVertex(gp_Pnt(p2.X(), p2.Y(), 0)).Vertex();
  BRepBuilderAPI_MakeEdge mk(v1, v2);
  if (!mk.IsDone()) throw Standard_Failure("Failed to build edge from line contacts");
  return mk.Edge();
}

// _make_2tan_lines
void *lines_2tan(std::vector<std::unique_ptr<Arg>> &args) {
  Arg &a = *args[0];
  Arg &b = *args[1];
  std::unique_ptr<Geom2dGcc_Lin2d2Tan> gcc;
  if (b.is_edge)
    gcc.reset(new Geom2dGcc_Lin2d2Tan(*a.qualified, *b.qualified, k_tol));
  else
    gcc.reset(new Geom2dGcc_Lin2d2Tan(*a.qualified, b.point, k_tol));
  if (!gcc->IsDone() || gcc->NbSolutions() == 0)
    return solver_failed("Unable to find common tangent line(s)");
  std::vector<TopoDS_Shape> out;
  for (int i = 1; i <= gcc->NbSolutions(); ++i) {
    Handle(Geom2d_Line) lin = new Geom2d_Line(gcc->ThisSolution(i));
    gp_Pnt2d pt1 = Geom2dAPI_InterCurveCurve(lin, a.h2d).Point(1);
    gp_Pnt2d pt2 = b.is_edge ? Geom2dAPI_InterCurveCurve(lin, b.h2d).Point(1) : b.point;
    double separation = pt1.Distance(pt2);
    if (std::isnan(separation) || separation < k_tol) continue;
    out.push_back(edge_from_line(pt1, pt2));
  }
  return wrap(compound_of(out));
}

// _make_tan_oriented_lines; angle in radians from the reference axis
void *lines_oriented(std::vector<std::unique_ptr<Arg>> &args, const double *axis,
                     double angle) {
  Arg &a = *args[0];
  double theta = std::atan2(axis[4], axis[3]) + angle;
  gp_Dir2d dir2d(std::cos(theta), std::sin(theta));
  gp_Lin2d ref(gp_Ax2d(gp_Pnt2d(axis[0], axis[1]), gp_Dir2d(axis[3], axis[4])));
  Geom2dGcc_Lin2dTanObl gcc(*a.qualified, ref, k_tol, angle);
  std::vector<TopoDS_Shape> out;
  for (int i = 1; i <= gcc.NbSolutions(); ++i) {
    double u_sol, u_arg;
    gp_Pnt2d p_tan;
    gcc.Tangency1(i, u_sol, u_arg, p_tan);
    gp_Lin2d tan_line(p_tan, dir2d);
    IntAna2d_AnaIntersection inter(tan_line, ref);
    if (!inter.IsDone() || inter.NbPoints() == 0) continue;
    gp_Pnt2d p_isect = inter.Point(1).Value();
    double separation = p_tan.Distance(p_isect);
    if (std::isnan(separation) || separation < k_tol) continue;
    out.push_back(edge_from_line(p_tan, p_isect));
  }
  return wrap(compound_of(out));
}


// ---------------------------------------------------------------------------
// Silhouettes (topology/silhouette.py)

constexpr double k_grazing = 1e-3;  // silhouette.py _GRAZING
constexpr double k_on_line = 1e-7;  // uv_write.py _ON_LINE

// The viewing direction through a point, toward the shape.
struct Viewer {
  bool eye = false;
  gp_XYZ v;
  gp_Vec direction_at(const gp_Pnt &p) const {
    if (!eye) return gp_Vec(v).Normalized();
    gp_Vec d(gp_Pnt(v), p);
    return d.Magnitude() > 0.0 ? d.Normalized() : d;
  }
};

Viewer viewer_of(int eye, const double *view) {
  Viewer w;
  w.eye = eye != 0;
  w.v = gp_XYZ(view[0], view[1], view[2]);
  return w;
}

// The face's normal at (u, v), the face's orientation applied.
gp_Vec face_normal(const TopoDS_Face &face, double u, double v) {
  BRepGProp_Face prop(face);
  gp_Pnt p;
  gp_Vec n;
  prop.Normal(u, v, p, n);
  return n.Magnitude() > 0.0 ? n.Normalized() : n;
}

struct FaceUV {
  TopoDS_Face face;
  double u0, u1, v0, v1;
  explicit FaceUV(const TopoDS_Face &f) : face(f) { BRepTools::UVBounds(f, u0, u1, v0, v1); }
  gp_Pnt2d at(double nu, double nv) const {
    return gp_Pnt2d(u0 + nu * (u1 - u0), v0 + nv * (v1 - v0));
  }
  // Face.is_inside(u, v): normalized parameters on the material
  bool inside(const gp_Pnt2d &uv) const {
    BRepClass_FaceClassifier c(face, uv, 1e-6);
    TopAbs_State st = c.State();
    return st == TopAbs_IN || st == TopAbs_ON;
  }
  gp_Pnt point(const gp_Pnt2d &uv) const {
    BRepAdaptor_Surface s(face);
    return s.Value(uv.X(), uv.Y());
  }
  // Face.interior_point as (u, v): the parametric centre when it is on the
  // face, else the inside point of a grid nearest it
  bool interior(gp_Pnt2d &out) const {
    gp_Pnt2d centre = at(0.5, 0.5);
    if (inside(centre)) {
      out = centre;
      return true;
    }
    double best = 1e300;
    bool found = false;
    const int n = 24;
    for (int i = 1; i < n; ++i)
      for (int j = 1; j < n; ++j) {
        gp_Pnt2d uv = at(double(i) / n, double(j) / n);
        double d = (double(i) / n - 0.5) * (double(i) / n - 0.5) +
                   (double(j) / n - 0.5) * (double(j) / n - 0.5);
        if (d < best && inside(uv)) {
          BRepClass_FaceClassifier c(face, uv, 1e-6);
          if (c.State() != TopAbs_IN) continue;
          best = d;
          out = uv;
          found = true;
        }
      }
    return found;
  }
};

bool is_planar_face(const TopoDS_Face &face) {
  TopLoc_Location loc;
  Handle(Geom_Surface) surface = BRep_Tool::Surface(face, loc);
  if (surface.IsNull()) return false;
  return GeomLib_IsPlanarSurface(surface, k_tol).IsPlanar();
}

// UVFrame(face, Matrix()).write_edge of a uv-plane curve: the curve moved
// by whole periods into the surface's range and written onto the surface,
// exactly along an iso-line, else with a fitted 3D curve.
TopoDS_Edge write_uv_curve(const TopoDS_Face &face, Handle(Geom2d_Curve) pcurve,
                           const std::vector<gp_Pnt2d> &samples) {
  TopLoc_Location loc;
  Handle(Geom_Surface) surface = BRep_Tool::Surface(face, loc);
  // _in_range
  double us, ue, vs, ve;
  surface->Bounds(us, ue, vs, ve);
  double cu = 0, cv = 0;
  for (auto &p : samples) {
    cu += p.X();
    cv += p.Y();
  }
  cu /= samples.size();
  cv /= samples.size();
  double du = 0, dv = 0;
  if (surface->IsUPeriodic())
    du = std::floor((cu - us) / surface->UPeriod()) * surface->UPeriod();
  if (surface->IsVPeriodic())
    dv = std::floor((cv - vs) / surface->VPeriod()) * surface->VPeriod();
  if (du != 0.0 || dv != 0.0) {
    pcurve = Handle(Geom2d_Curve)::DownCast(pcurve->Translated(gp_Vec2d(-du, -dv)));
  }
  double first = pcurve->FirstParameter(), last = pcurve->LastParameter();
  gp_Pnt2d pts[5];
  for (int i = 0; i < 5; ++i) pts[i] = pcurve->Value(first + (last - first) * i / 4);
  bool along_v = true, along_u = true;
  for (int i = 1; i < 5; ++i) {
    if (std::abs(pts[i].X() - pts[0].X()) >= 1e-9) along_v = false;
    if (std::abs(pts[i].Y() - pts[0].Y()) >= 1e-9) along_u = false;
  }
  TopoDS_Edge edge;
  if (along_v || along_u) {
    double u = pts[0].X(), v = pts[0].Y();
    Handle(Geom_Curve) iso;
    double start, end;
    if (along_v) {
      iso = surface->UIso(u);
      start = pts[0].Y();
      end = pts[4].Y();
    } else {
      iso = surface->VIso(v);
      start = pts[0].X();
      end = pts[4].X();
    }
    double low = std::min(start, end), high = std::max(start, end);
    if (iso->IsPeriodic() && 0 < high - low - iso->Period() && high - low - iso->Period() <= k_on_line)
      high = low + iso->Period();
    edge = BRepBuilderAPI_MakeEdge(iso, low, high).Edge();
    double f, l;
    BRep_Tool::Range(edge, f, l);
    double shift = f - low;
    Handle(Geom2d_Line) line =
        along_v ? new Geom2d_Line(gp_Pnt2d(u, -shift), gp_Dir2d(0.0, 1.0))
                : new Geom2d_Line(gp_Pnt2d(-shift, v), gp_Dir2d(1.0, 0.0));
    BRep_Builder().UpdateEdge(edge, line, surface, TopLoc_Location(), k_tol);
    if (start > end) edge = TopoDS::Edge(edge.Reversed());
  } else {
    edge = BRepBuilderAPI_MakeEdge(pcurve, surface, first, last).Edge();
    if (!BRepLib::BuildCurves3d(edge, 1e-5, GeomAbs_C1, 14, 0))
      throw Standard_Failure("could not build the 3D curve of a written edge");
  }
  return TopoDS::Edge(edge.Moved(loc));
}

// contour_edges: the contour of the face for the view as edges on it.
std::vector<TopoDS_Shape> contour_edges(const TopoDS_Face &face, const Viewer &w) {
  Handle(BRepAdaptor_Surface) adaptor = new BRepAdaptor_Surface(face);
  Contap_Contour finder = w.eye ? Contap_Contour(gp_Pnt(w.v)) : Contap_Contour(gp_Vec(w.v));
  finder.Perform(adaptor, new BRepTopAdaptor_TopolTool(adaptor));
  std::vector<TopoDS_Shape> edges;
  if (!finder.IsDone() || finder.IsEmpty()) return edges;
  for (int index = 1; index <= finder.NbLines(); ++index) {
    const Contap_Line &line = finder.Line(index);
    Contap_IType kind = line.TypeContour();
    if (kind == Contap_Walking) {
      std::vector<gp_Pnt2d> uv;
      for (int i = 1; i <= line.NbPnts(); ++i) {
        double u1, v1, u2, v2;
        line.Point(i).Parameters(u1, v1, u2, v2);
        gp_Pnt2d p(u2, v2);
        if (uv.empty() || p.Distance(uv.back()) > k_tol) uv.push_back(p);
      }
      if (uv.size() < 2) continue;
      bool closed = uv.front().Distance(uv.back()) < k_tol;
      if (closed) uv.pop_back();
      if (uv.size() < 2) continue;
      Handle(TColgp_HArray1OfPnt2d) pts = new TColgp_HArray1OfPnt2d(1, int(uv.size()));
      for (size_t i = 0; i < uv.size(); ++i) pts->SetValue(int(i) + 1, uv[i]);
      Geom2dAPI_Interpolate interp(pts, closed, k_tol);
      interp.Perform();
      if (!interp.IsDone()) continue;
      edges.push_back(write_uv_curve(face, interp.Curve(), uv));
    } else if (kind == Contap_Lin || kind == Contap_Circle) {
      std::vector<double> params;
      for (int i = 1; i <= line.NbVertex(); ++i) params.push_back(line.Vertex(i).ParameterOnLine());
      std::sort(params.begin(), params.end());
      double span = params.size() >= 2 ? params.back() - params.front() : 0.0;
      if (kind == Contap_Lin) {
        if (span < k_tol) continue;
        edges.push_back(BRepBuilderAPI_MakeEdge(line.Line(), params.front(), params.back()).Edge());
        continue;
      }
      gp_Circ circle = line.Circle();
      double start = params.empty() ? 0.0 : py_fmod(params.front(), 2 * M_PI);
      if (span < k_tol || span >= 2 * M_PI - k_tol) {
        edges.push_back(BRepBuilderAPI_MakeEdge(circle, start, start + M_PI).Edge());
        edges.push_back(BRepBuilderAPI_MakeEdge(circle, start + M_PI, start + 2 * M_PI).Edge());
      } else {
        edges.push_back(BRepBuilderAPI_MakeEdge(circle, start, start + span).Edge());
      }
    }
  }
  return edges;
}

// _normal_turns_through: does the normal change sign against the view?
bool normal_turns_through(const TopoDS_Face &face, const Viewer &w) {
  if (is_planar_face(face)) return false;
  FaceUV f(face);
  bool pos = false, neg = false;
  std::vector<gp_Pnt> poles;
  for (TopExp_Explorer ex(face, TopAbs_EDGE); ex.More(); ex.Next()) {
    const TopoDS_Edge &e = TopoDS::Edge(ex.Current());
    if (BRep_Tool::Degenerated(e))
      for (TopExp_Explorer vx(e, TopAbs_VERTEX); vx.More(); vx.Next())
        poles.push_back(BRep_Tool::Pnt(TopoDS::Vertex(vx.Current())));
  }
  auto on_a_pole = [&](const gp_Pnt &p) {
    for (auto &q : poles)
      if (p.Distance(q) < k_tol) return true;
    return false;
  };
  auto note = [&](const gp_Pnt2d &uv) {
    gp_Pnt p = f.point(uv);
    if (on_a_pole(p)) return;
    double along = face_normal(face, uv.X(), uv.Y()).Dot(w.direction_at(p));
    if (std::abs(along) > k_grazing) (along > 0 ? pos : neg) = true;
  };
  gp_Pnt2d interior;
  if (f.interior(interior)) note(interior);
  for (TopExp_Explorer ex(face, TopAbs_EDGE); ex.More(); ex.Next()) {
    const TopoDS_Edge &e = TopoDS::Edge(ex.Current());
    if (BRep_Tool::Degenerated(e)) continue;
    double first, last;
    Handle(Geom2d_Curve) pc = BRep_Tool::CurveOnSurface(e, face, first, last);
    if (pc.IsNull()) continue;
    for (double t : {0.0, 0.5, 1.0}) note(pc->Value(first + t * (last - first)));
  }
  Handle(BRepAdaptor_Surface) adaptor = new BRepAdaptor_Surface(face);
  BRepTopAdaptor_TopolTool sampler(adaptor);
  sampler.ComputeSamplePoints();
  for (int i = 1; i <= sampler.NbSamples(); ++i) {
    gp_Pnt2d uv;
    gp_Pnt p;
    sampler.SamplePoint(i, uv, p);
    if (f.inside(uv)) note(uv);
  }
  return pos && neg;
}

// front_facing for one face: the normal has a component against the view.
bool front_facing(const TopoDS_Face &face, const Viewer &w) {
  FaceUV f(face);
  gp_Pnt2d interior;
  if (!f.interior(interior)) throw Standard_Failure("the face has no interior");
  double most = face_normal(face, interior.X(), interior.Y()).Dot(w.direction_at(f.point(interior)));
  if (!is_planar_face(face)) {
    for (double u : {0.2, 0.5, 0.8})
      for (double v : {0.2, 0.5, 0.8}) {
        gp_Pnt2d uv = f.at(u, v);
        if (!f.inside(uv)) continue;
        double along = face_normal(face, uv.X(), uv.Y()).Dot(w.direction_at(f.point(uv)));
        if (std::abs(along) > std::abs(most)) most = along;
      }
  }
  return most < -k_grazing;
}

}  // namespace

extern "C" {

void *tp_constrained_arcs(const void *const *edges, int edges_count, double *args, int count) {
  return guard("make_constrained_arcs", (void *)nullptr, [&]() -> void * {
    int kind = int(args[0]);
    int n = int(args[1]);
    int sagitta = int(args[2]);
    int e0 = int(args[3]), e1 = int(args[4]);
    double radius = args[5];
    std::vector<std::unique_ptr<Arg>> in;
    if (n < 1 || n > 3 || count < 8 + 4 * n) throw Standard_Failure("bad solver arguments");
    int next = read_args(in, n, args + 8, edges, edges_count);
    check_args(in, count, n, n > 1 ? e0 : 0, n > 1 ? e1 : 0);
    if (kind == 1 || kind == 4) {  // the center locus follows the tangencies
      std::unique_ptr<Arg> on(new Arg);
      if (next >= edges_count) throw Standard_Failure("missing center_on edge");
      edge_arg(*on, S(edges[next]), 0);
      in.push_back(std::move(on));
    }
    switch (kind) {
      case 0: return tan2_rad(in, radius, sagitta, e0, e1);
      case 1: return tan2_on(in, sagitta, e0, e1);
      case 2: return tan3(in, sagitta, e0, e1);
      case 3: return tan_cen(in, args[6], args[7]);
      case 4: return tan_on_rad(in, radius);
      default: return solver_failed("unknown constrained arc kind");
    }
  });
}

void *tp_constrained_lines(const void *const *edges, int edges_count, double *args, int count) {
  return guard("make_constrained_lines", (void *)nullptr, [&]() -> void * {
    int kind = int(args[0]);
    int n = kind == 0 ? 2 : 1;
    if (count < 8 + 4 * n) throw Standard_Failure("bad solver arguments");
    std::vector<std::unique_ptr<Arg>> in;
    read_args(in, n, args + 8, edges, edges_count);
    check_args(in, count, n, 0, 0);
    if (!in[0]->is_edge) throw Standard_Failure("the first tangency must be an edge");
    if (kind == 0) return lines_2tan(in);
    return lines_oriented(in, args + 1, args[7]);
  });
}


void *tp_contour_edges(const void *face, int eye, double *view) {
  return guard("contour_edges", (void *)nullptr, [&]() -> void * {
    return wrap(compound_of(contour_edges(surfaced(face), viewer_of(eye, view))));
  });
}

int tp_normal_turns_through(const void *face, int eye, double *view) {
  return guard("normal_turns_through", -1, [&]() -> int {
    return normal_turns_through(surfaced(face), viewer_of(eye, view)) ? 1 : 0;
  });
}

int tp_front_facing(const void *face, int eye, double *view) {
  return guard("front_facing", -1, [&]() -> int {
    return front_facing(surfaced(face), viewer_of(eye, view)) ? 1 : 0;
  });
}

void *tp_split_by_edges(const void *shape, const void *const *tools, int tools_count) {
  return guard("split_by_silhouette", (void *)nullptr, [&]() -> void * {
    TopTools_ListOfShape arguments, tool_list;
    arguments.Append(S(shape));
    for (int i = 0; i < tools_count; ++i) tool_list.Append(S(tools[i]));
    BRepAlgoAPI_Splitter splitter;
    splitter.SetArguments(arguments);
    splitter.SetTools(tool_list);
    splitter.SetRunParallel(k_parallel);
    splitter.Build();
    if (!splitter.IsDone()) {
      g_error = "split_by_silhouette: the splitter failed";
      return nullptr;
    }
    record_history(splitter.History());  // ShapeHistory.from_boolean
    return wrap(splitter.Shape());
  });
}


void *tp_curve_shadow(const void *e, double *plane, double *dir) {
  return guard("curve_shadow", (void *)nullptr, [&]() -> void * {
    const TopoDS_Edge &edge = TopoDS::Edge(S(e));
    double first, last;
    Handle(Geom_Curve) curve = BRep_Tool::Curve(edge, first, last);
    if (curve.IsNull()) throw Standard_Failure("the edge has no curve");
    Handle(Geom_TrimmedCurve) trimmed = new Geom_TrimmedCurve(curve, first, last);
    Handle(Geom_Plane) geom_plane = new Geom_Plane(gp_Ax3(ax2_from(plane)));
    Handle(Geom_Curve) shadow =
        GeomProjLib::ProjectOnPlane(trimmed, geom_plane, gp_Dir(dir[0], dir[1], dir[2]), true);
    if (shadow.IsNull()) return nullptr;  // as a curve that collapsed to a point
    try {
      BRepBuilderAPI_MakeEdge mk(shadow, first, last);
      if (!mk.IsDone()) return nullptr;  // the curve collapsed to a point
      return wrap(mk.Edge());
    } catch (const Standard_Failure &) {
      return nullptr;
    }
  });
}


void *tp_obb_corners(const void *s) {
  return guard("obb_corners", (void *)nullptr, [&]() -> void * {
    Bnd_OBB obb;
    BRepBndLib::AddOBB(S(s), obb, true);
    TopoDS_Compound out;
    BRep_Builder builder;
    builder.MakeCompound(out);
    if (obb.IsVoid()) return wrap(out);
    const double tol = 1e-6;  // build123d TOLERANCE
    double hx = obb.XHSize(), hy = obb.YHSize(), hz = obb.ZHSize();
    bool dx = hx < tol, dy = hy < tol, dz = hz < tol;
    std::vector<std::array<int, 3>> order;
    if (dx && dy && !dz) order = {{1, 1, 1}, {1, 1, -1}};
    else if (dx && !dy && dz) order = {{1, 1, 1}, {1, -1, 1}};
    else if (!dx && dy && dz) order = {{1, 1, 1}, {-1, 1, 1}};
    else if (dx && !dy && !dz) order = {{1, 1, 1}, {1, 1, -1}, {1, -1, -1}, {1, -1, 1}};
    else if (!dx && dy && !dz) order = {{1, 1, 1}, {1, 1, -1}, {-1, 1, -1}, {-1, 1, 1}};
    else if (!dx && !dy && dz) order = {{1, 1, 1}, {1, -1, 1}, {-1, -1, 1}, {-1, 1, 1}};
    else if (!dx && !dy && !dz) {
      for (int a : {-1, 1})
        for (int b : {-1, 1})
          for (int c : {-1, 1}) order.push_back({a, b, c});
    } else
      throw Standard_Failure("the oriented bounding box is a point");
    // Plane(origin=center, x_dir=XDirection, z_dir=ZDirection): y = z x x
    gp_Vec x(obb.XDirection()), z(obb.ZDirection());
    gp_Vec y = z.Crossed(x);
    gp_XYZ c = obb.Center();
    for (auto &o : order) {
      gp_XYZ p = c + x.XYZ() * (o[0] * hx) + y.XYZ() * (o[1] * hy) + z.XYZ() * (o[2] * hz);
      builder.Add(out, BRepBuilderAPI_MakeVertex(gp_Pnt(p)).Vertex());
    }
    return wrap(out);
  });
}

}  // extern "C"
