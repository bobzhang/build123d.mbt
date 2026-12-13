// build123d's uv_write.py (the writing half of UVFrame: edges, wires and
// faces rebuilt on a surface from their image on the uv plane, with seams,
// seam edges and trimmed surfaces), Face.uv_face, and the surface helpers
// uv_offset.py uses (geodesics, carriers, boundaries, pcurves).
//
// Errors that build123d raises as ValueError travel as "ValueError: ..."
// in the error message; uv_write.mbt turns them back into ValueErrors.
#include "occt_util.hpp"
#include "topo_api.h"

#include <BRepAdaptor_Curve2d.hxx>
#include <GC_MakeArcOfCircle.hxx>
#include <GCPnts_AbscissaPoint.hxx>
#include <GeomConvert.hxx>
#include <Geom_BSplineCurve.hxx>
#include <BRep_Builder.hxx>
#include <GeomAPI.hxx>
#include <Geom2dConvert.hxx>
#include <Geom2d_BSplineCurve.hxx>
#include <Geom2d_Circle.hxx>
#include <Geom2d_Ellipse.hxx>
#include <Geom2d_Line.hxx>
#include <Geom2d_TrimmedCurve.hxx>
#include <GeomAbs_Shape.hxx>
#include <IntTools_FClass2d.hxx>
#include <ShapeExtend_WireData.hxx>
#include <ShapeFix_Face.hxx>
#include <ShapeFix_Shape.hxx>
#include <ShapeFix_Wire.hxx>
#include <TopoDS_Wire.hxx>
#include <gp_Ax22d.hxx>
#include <gp_Dir2d.hxx>
#include <gp_Pnt2d.hxx>

#include <array>
#include <optional>
#include <stdexcept>

using namespace shim;

namespace {

constexpr double kTolerance = 1e-6;  // build123d's TOLERANCE
constexpr double kOnLine = 1e-7;     // uv_write._ON_LINE
constexpr double kSamePoint = 1e-6;  // uv_write._SAME_POINT
const char *const kNotMeeting =
    "the shape goes once round the face but its two sides do not meet along their "
    "whole length";

[[noreturn]] void value_error(const std::string &message) {
  throw std::runtime_error("ValueError: " + message);
}

// A shape handed back by another shim function, taken over from its handle.
TopoDS_Shape take(void *raw) {
  if (raw == nullptr) throw std::runtime_error(g_error);
  auto *held = static_cast<TopoDS_Shape *>(raw);
  TopoDS_Shape shape = *held;
  delete held;
  --g_live;
  return shape;
}

// build123d Wire(edges)
TopoDS_Wire make_wire(const std::vector<TopoDS_Edge> &edges) {
  std::vector<const void *> raws;
  for (const auto &e : edges) raws.push_back(static_cast<const TopoDS_Shape *>(&e));
  return TopoDS::Wire(take(tp_make_wire(raws.data(), (int)raws.size())));
}

// _make_topods_face_from_wires: a planar face of a closed wire
TopoDS_Face planar_face(const TopoDS_Wire &wire) {
  return TopoDS::Face(take(tp_make_face(static_cast<const TopoDS_Shape *>(&wire), nullptr, 0)));
}

bool reversed(const TopoDS_Shape &s) { return s.Orientation() == TopAbs_REVERSED; }

// The point a fraction of the way along an edge, as the edge is oriented
// (by parameter, which is all the callers need).
gp_Pnt2d point_at(const TopoDS_Edge &edge, double fraction) {
  BRepAdaptor_Curve curve(edge);
  double first = curve.FirstParameter(), last = curve.LastParameter();
  double t = reversed(edge) ? last - (last - first) * fraction : first + (last - first) * fraction;
  gp_Pnt p = curve.Value(t);
  return gp_Pnt2d(p.X(), p.Y());
}

std::vector<TopoDS_Edge> wire_edges(const TopoDS_Wire &wire) {
  std::vector<TopoDS_Edge> out;
  for (BRepTools_WireExplorer ex(wire); ex.More(); ex.Next()) out.push_back(ex.Current());
  return out;
}

std::vector<TopoDS_Wire> inner_wires(const TopoDS_Face &face) {
  TopoDS_Wire outer = BRepTools::OuterWire(face);
  std::vector<TopoDS_Wire> out;
  for (const auto &w : unique_entities(face, TopAbs_WIRE))
    if (!w.IsSame(outer)) out.push_back(TopoDS::Wire(w));
  return out;
}

// _VertexPool: one vertex per point, however many edges end there
struct Pool {
  std::vector<TopoDS_Vertex> vertices;
  TopoDS_Vertex at(const gp_Pnt &point) {
    for (auto &vertex : vertices) {
      if (BRep_Tool::Pnt(vertex).Distance(point) < kSamePoint) {
        cover(vertex, point);
        return vertex;
      }
    }
    vertices.push_back(BRepBuilderAPI_MakeVertex(point).Vertex());
    return vertices.back();
  }
  static void cover(const TopoDS_Vertex &vertex, const gp_Pnt &point) {
    double distance = BRep_Tool::Pnt(vertex).Distance(point);
    if (distance > 0.0) BRep_Builder().UpdateVertex(vertex, distance + kTolerance);
  }
};

// The face written onto, its surface and placement.
struct Frame {
  TopoDS_Face face;
  TopLoc_Location location;
  Handle(Geom_Surface) surface;
  bool cone;
  double tolerance;
  Frame(const TopoDS_Shape &f, double tol) : face(TopoDS::Face(f)), tolerance(tol) {
    surface = BRep_Tool::Surface(face, location);
    cone = BRepAdaptor_Surface(face).GetType() == GeomAbs_Cone;
  }
  TopoDS_Shape placed(const TopoDS_Shape &s) const { return s.Moved(location); }
};

// UVFrame._write_edge: a uv-plane edge written onto the surface, its curve
// the pcurve; iso-curves exactly.
TopoDS_Edge write_edge(const Frame &frame, const TopoDS_Edge &lifted,
                       const Handle(Geom_Surface) & surface, Pool *pool) {
  double first, last;
  Handle(Geom_Curve) curve = BRep_Tool::Curve(lifted, first, last);
  if (curve.IsNull()) throw std::runtime_error("a uv-plane edge has no curve");
  Handle(Geom2d_Curve) pcurve = GeomAPI::To2d(curve, gp_Pln());
  std::array<gp_Pnt2d, 5> points;
  for (int i = 0; i < 5; ++i) points[i] = pcurve->Value(first + (last - first) * i / 4.0);
  bool along_v = true, along_u = true;
  for (const auto &p : points) {
    if (std::abs(p.X() - points[0].X()) >= 1e-9) along_v = false;
    if (std::abs(p.Y() - points[0].Y()) >= 1e-9) along_u = false;
  }
  if (along_v || along_u) {
    double u = points[0].X(), v = points[0].Y();
    Handle(Geom_Curve) iso;
    double start, end;
    if (along_v) {
      iso = surface->UIso(u);
      start = points[0].Y();
      end = points[4].Y();
    } else {
      iso = surface->VIso(v);
      start = points[0].X();
      end = points[4].X();
    }
    double low = std::min(start, end), high = std::max(start, end);
    // a span a hair over a whole turn is the whole turn
    if (iso->IsPeriodic() && high - low - iso->Period() > 0 &&
        high - low - iso->Period() <= kOnLine)
      high = low + iso->Period();
    TopoDS_Edge edge =
        pool == nullptr
            ? BRepBuilderAPI_MakeEdge(iso, low, high).Edge()
            : BRepBuilderAPI_MakeEdge(iso, pool->at(iso->Value(low)), pool->at(iso->Value(high)),
                                      low, high)
                  .Edge();
    double range_first, range_last;
    BRep_Tool::Range(edge, range_first, range_last);
    double shift = range_first - low;
    Handle(Geom2d_Line) line =
        along_v ? new Geom2d_Line(gp_Pnt2d(u, -shift), gp_Dir2d(0.0, 1.0))
                : new Geom2d_Line(gp_Pnt2d(-shift, v), gp_Dir2d(1.0, 0.0));
    BRep_Builder().UpdateEdge(edge, line, surface, TopLoc_Location(), kTolerance);
    return start > end ? TopoDS::Edge(edge.Reversed()) : edge;
  }
  TopoDS_Edge edge;
  TopoDS_Vertex ends[2];
  if (pool == nullptr) {
    edge = BRepBuilderAPI_MakeEdge(pcurve, surface, first, last).Edge();
  } else {
    ends[0] = pool->at(surface->Value(points[0].X(), points[0].Y()));
    ends[1] = pool->at(surface->Value(points[4].X(), points[4].Y()));
    edge = BRepBuilderAPI_MakeEdge(pcurve, surface, ends[0], ends[1], first, last).Edge();
  }
  if (!BRepLib::BuildCurves3d(edge, std::min(frame.tolerance, 1e-5), GeomAbs_C1, 14, 0))
    throw std::runtime_error("could not build the 3D curve of a written edge");
  if (pool != nullptr) {
    double f, l;
    Handle(Geom_Curve) fitted = BRep_Tool::Curve(edge, f, l);
    Pool::cover(ends[0], fitted->Value(f));
    Pool::cover(ends[1], fitted->Value(l));
  }
  return edge;
}

bool meets_itself(const TopoDS_Edge &edge) {
  double first, last;
  Handle(Geom_Curve) curve = BRep_Tool::Curve(edge, first, last);
  return curve->Value(first).Distance(curve->Value(last)) < 1e-9;
}

std::vector<TopoDS_Edge> halves(const TopoDS_Edge &edge) {
  double first, last;
  Handle(Geom_Curve) curve = BRep_Tool::Curve(edge, first, last);
  double middle = (first + last) / 2;
  return {BRepBuilderAPI_MakeEdge(curve, first, middle).Edge(),
          BRepBuilderAPI_MakeEdge(curve, middle, last).Edge()};
}

// UVFrame._write_wire for a face's wire, on `surface` (trimmed when not
// the frame's own); a closed edge of a face across a cone's seam is
// written as two.
TopoDS_Wire write_wire(const Frame &frame, const TopoDS_Wire &lifted,
                       const Handle(Geom_Surface) & surface) {
  bool in_two = surface != frame.surface && frame.cone;
  std::vector<TopoDS_Edge> edges;
  for (const auto &edge : wire_edges(lifted)) {
    bool backwards = reversed(edge);
    std::vector<TopoDS_Edge> pieces;
    if (in_two && meets_itself(edge))
      pieces = halves(edge);
    else
      pieces = {edge};
    if (backwards) std::reverse(pieces.begin(), pieces.end());
    for (const auto &piece : pieces) {
      TopoDS_Edge written = write_edge(frame, piece, surface, nullptr);
      edges.push_back(backwards ? TopoDS::Edge(written.Reversed()) : written);
    }
  }
  return make_wire(edges);
}

// _is_clockwise: whether a closed wire on Plane.XY runs clockwise about z
bool is_clockwise(const TopoDS_Wire &wire) {
  TopoDS_Face face = BRepBuilderAPI_MakeFace(gp_Pln(), wire, false).Face();
  IntTools_FClass2d classifier(face, kTolerance);
  return classifier.PerformInfinitePoint() == TopAbs_IN;
}

TopoDS_Wire oriented(const Frame &frame, const TopoDS_Wire &lifted, bool clockwise,
                     const Handle(Geom_Surface) & surface) {
  TopoDS_Wire written = write_wire(frame, lifted, surface);
  if (is_clockwise(lifted) != clockwise) written = TopoDS::Wire(written.Reversed());
  return written;
}

// UVFrame._write_face, placed with the target face
TopoDS_Face write_face(const Frame &frame, const TopoDS_Face &lifted,
                       const Handle(Geom_Surface) & surface) {
  TopoDS_Wire outer = oriented(frame, BRepTools::OuterWire(lifted), false, surface);
  BRepBuilderAPI_MakeFace maker(surface, outer, true);
  for (const auto &inner : inner_wires(lifted)) maker.Add(oriented(frame, inner, true, surface));
  if (!maker.IsDone()) throw std::runtime_error("could not build the written face");
  return TopoDS::Face(frame.placed(maker.Face().Oriented(frame.face.Orientation())));
}

// ---- all the way round ----

struct Run {
  TopoDS_Edge edge;
  bool backwards;
  gp_Pnt2d start, end;
};

double dot(const gp_Pnt2d &p, const gp_Dir2d &d) { return p.X() * d.X() + p.Y() * d.Y(); }

std::vector<Run> outline_runs(const TopoDS_Wire &outline) {
  std::vector<Run> runs;
  for (const auto &edge : wire_edges(outline))
    runs.push_back({edge, reversed(edge), point_at(edge, 0.0), point_at(edge, 1.0)});
  if (is_clockwise(outline)) {
    std::vector<Run> flipped;
    for (auto it = runs.rbegin(); it != runs.rend(); ++it)
      flipped.push_back({it->edge, !it->backwards, it->end, it->start});
    runs = flipped;
  }
  return runs;
}

bool on_line(const TopoDS_Edge &edge, const gp_Dir2d &axis, double value) {
  for (int i = 0; i < 5; ++i)
    if (std::abs(dot(point_at(edge, i / 4.0), axis) - value) >= kOnLine) return false;
  return true;
}

using Spans = std::vector<std::pair<double, double>>;

Spans merged(Spans spans) {
  std::sort(spans.begin(), spans.end());
  Spans out;
  for (const auto &[low, high] : spans) {
    if (!out.empty() && low - out.back().second <= kOnLine)
      out.back().second = std::max(out.back().second, high);
    else
      out.push_back({low, high});
  }
  return out;
}

bool same_spans(const Spans &a, const Spans &b) {
  Spans one = merged(a), other = merged(b);
  if (one.size() != other.size()) return false;
  for (size_t i = 0; i < one.size(); ++i)
    if (std::abs(one[i].first - other[i].first) > kSamePoint ||
        std::abs(one[i].second - other[i].second) > kSamePoint)
      return false;
  return true;
}

std::vector<std::vector<Run>> chained(std::vector<Run> remaining) {
  std::vector<std::vector<Run>> loops;
  while (!remaining.empty()) {
    std::vector<Run> loop{remaining.front()};
    remaining.erase(remaining.begin());
    while (loop.back().end.Distance(loop.front().start) > kSamePoint) {
      auto following = std::find_if(remaining.begin(), remaining.end(), [&](const Run &run) {
        return run.start.Distance(loop.back().end) <= kSamePoint;
      });
      if (following == remaining.end()) value_error(kNotMeeting);
      loop.push_back(*following);
      remaining.erase(following);
    }
    loops.push_back(loop);
  }
  return loops;
}

double signed_area(const std::vector<Run> &loop) {
  std::vector<gp_Pnt2d> points;
  for (const auto &run : loop) {
    bool against = point_at(run.edge, 0.0).Distance(run.start) > kSamePoint;
    for (int i = 0; i < 8; ++i) points.push_back(point_at(run.edge, against ? 1 - i / 8.0 : i / 8.0));
  }
  double sum = 0.0;
  for (size_t i = 0; i < points.size(); ++i) {
    const gp_Pnt2d &a = points[i], &b = points[(i + 1) % points.size()];
    sum += a.X() * b.Y() - b.X() * a.Y();
  }
  return sum;
}

struct SeamEdge {
  double low, high;
  TopoDS_Edge edge;
};

// UVFrame._seam_edges
std::vector<SeamEdge> seam_edges(const Frame &frame, const std::vector<Run> &loop,
                                 const std::vector<std::optional<double>> &on_seam, bool along_u,
                                 double start, Pool &pool) {
  gp_Dir2d across = along_u ? gp_Dir2d(0, 1) : gp_Dir2d(1, 0);
  Spans spans[2];
  std::vector<double> side[2];
  for (size_t i = 0; i < loop.size(); ++i) {
    if (!on_seam[i]) continue;
    double a = dot(loop[i].start, across), b = dot(loop[i].end, across);
    int rising = b > a ? 1 : 0;
    spans[rising].push_back({std::min(a, b), std::max(a, b)});
    if (std::find(side[rising].begin(), side[rising].end(), *on_seam[i]) == side[rising].end())
      side[rising].push_back(*on_seam[i]);
  }
  if (!same_spans(spans[1], spans[0]) || side[1].size() != 1 || side[0].size() != 1)
    value_error(kNotMeeting);
  double forward_line = side[1][0], reversed_line = side[0][0];
  std::vector<double> values;
  for (const auto &s : spans[1]) values.insert(values.end(), {s.first, s.second});
  for (const auto &s : spans[0]) values.insert(values.end(), {s.first, s.second});
  std::sort(values.begin(), values.end());
  std::vector<double> breaks;
  for (double value : values)
    if (breaks.empty() || value - breaks.back() > kOnLine) breaks.push_back(value);
  Spans covered = merged(spans[1]);
  Handle(Geom_Curve) iso = along_u ? frame.surface->UIso(start) : frame.surface->VIso(start);
  std::vector<SeamEdge> edges;
  for (size_t i = 0; i + 1 < breaks.size(); ++i) {
    double low = breaks[i], high = breaks[i + 1];
    bool inside = false;
    for (const auto &[a, b] : covered)
      if (a - kOnLine <= low && high <= b + kOnLine) inside = true;
    if (!inside) continue;  // a gap in the sides, where the outline leaves the seam
    auto value = [&](double x) {
      return along_u ? frame.surface->Value(start, x) : frame.surface->Value(x, start);
    };
    TopoDS_Vertex v1 = pool.at(value(low)), v2 = pool.at(value(high));
    TopoDS_Edge edge = BRepBuilderAPI_MakeEdge(iso, v1, v2, low, high).Edge();
    double range_first, range_last;
    BRep_Tool::Range(edge, range_first, range_last);
    double moved = range_first - low;
    auto pcurve = [&](double line) -> Handle(Geom2d_Curve) {
      if (along_u) return new Geom2d_Line(gp_Pnt2d(line, -moved), gp_Dir2d(0.0, 1.0));
      return new Geom2d_Line(gp_Pnt2d(-moved, line), gp_Dir2d(1.0, 0.0));
    };
    BRep_Builder().UpdateEdge(edge, pcurve(forward_line), pcurve(reversed_line), frame.surface,
                              TopLoc_Location(), kTolerance);
    edges.push_back({low, high, edge});
  }
  return edges;
}

// UVFrame._write_loop
TopoDS_Wire write_loop(const Frame &frame, const std::vector<Run> &loop,
                       const std::vector<std::optional<double>> &on_seam,
                       const std::vector<SeamEdge> &seam, Pool &pool) {
  BRep_Builder builder;
  TopoDS_Wire wire;
  builder.MakeWire(wire);
  for (size_t i = 0; i < loop.size(); ++i) {
    const Run &run = loop[i];
    if (!on_seam[i]) {
      TopoDS_Edge written = write_edge(frame, run.edge, frame.surface, &pool);
      builder.Add(wire, run.backwards ? written.Reversed() : written);
      continue;
    }
    double first, last;
    if (std::abs(run.start.X() - run.end.X()) < std::abs(run.start.Y() - run.end.Y())) {
      first = run.start.Y();
      last = run.end.Y();
    } else {
      first = run.start.X();
      last = run.end.X();
    }
    bool rising = last > first;
    double low = std::min(first, last), high = std::max(first, last);
    std::vector<TopoDS_Edge> within;
    for (const auto &s : seam)
      if (s.low >= low - kOnLine && s.high <= high + kOnLine) within.push_back(s.edge);
    if (!rising) std::reverse(within.begin(), within.end());
    for (const auto &edge : within) builder.Add(wire, rising ? TopoDS_Shape(edge) : edge.Reversed());
  }
  wire.Closed(true);
  return wire;
}

// The part of UVFrame._write_around after the face is laid over the
// surface's range: its parts' outlines run together into wires, with a
// seam edge where its two sides meet.
TopoDS_Face write_around(const Frame &frame, const std::vector<TopoDS_Face> &parts,
                         std::optional<double> inner_line, bool along_u, double start,
                         double period) {
  gp_Dir2d axis = along_u ? gp_Dir2d(1, 0) : gp_Dir2d(0, 1);
  gp_Dir2d across = along_u ? gp_Dir2d(0, 1) : gp_Dir2d(1, 0);
  double seam_lines[2] = {start, start + period};
  std::vector<Run> runs;
  Spans dropped[2];
  for (const auto &part : parts) {
    for (const auto &run : outline_runs(BRepTools::OuterWire(part))) {
      if (inner_line && on_line(run.edge, axis, *inner_line)) {
        double a = dot(run.start, across), b = dot(run.end, across);
        dropped[b > a ? 1 : 0].push_back({std::min(a, b), std::max(a, b)});
      } else {
        runs.push_back(run);
      }
    }
  }
  if (!same_spans(dropped[1], dropped[0])) value_error(kNotMeeting);

  auto loops = chained(runs);
  std::vector<std::vector<std::optional<double>>> on_seam;
  std::vector<size_t> outer;
  for (size_t i = 0; i < loops.size(); ++i) {
    std::vector<std::optional<double>> lines;
    bool any = false;
    for (const auto &run : loops[i]) {
      std::optional<double> line;
      for (double l : seam_lines)
        if (!line && on_line(run.edge, axis, l)) line = l;
      any = any || line.has_value();
      lines.push_back(line);
    }
    if (any) outer.push_back(i);
    on_seam.push_back(lines);
  }
  if (outer.size() != 1) value_error(kNotMeeting);
  for (size_t i = 0; i < loops.size(); ++i)
    if (i != outer[0] && signed_area(loops[i]) > 0) value_error(kNotMeeting);

  Pool pool;
  auto seam = seam_edges(frame, loops[outer[0]], on_seam[outer[0]], along_u, start, pool);
  std::vector<size_t> order{outer[0]};
  for (size_t i = 0; i < loops.size(); ++i)
    if (i != outer[0]) order.push_back(i);
  std::unique_ptr<BRepBuilderAPI_MakeFace> maker;
  for (size_t index : order) {
    TopoDS_Wire wire = write_loop(frame, loops[index], on_seam[index], seam, pool);
    if (!maker)
      maker = std::make_unique<BRepBuilderAPI_MakeFace>(frame.surface, wire, true);
    else
      maker->Add(wire);
  }
  for (const auto &part : parts) {
    for (const auto &inner : inner_wires(part)) {
      // a hole runs clockwise; one that touches the outline or another
      // hole shares the vertex there, as the pool sees to
      auto outline = outline_runs(inner);
      std::vector<Run> hole;
      for (auto it = outline.rbegin(); it != outline.rend(); ++it)
        hole.push_back({it->edge, !it->backwards, it->end, it->start});
      std::vector<std::optional<double>> off_seam(hole.size());
      maker->Add(write_loop(frame, hole, off_seam, seam, pool));
    }
  }
  if (!maker->IsDone()) throw std::runtime_error("could not build the written face");
  return TopoDS::Face(frame.placed(maker->Face().Oriented(frame.face.Orientation())));
}

// ---- the uv plane ----

// _conic_image: a circle or ellipse under an affine map; m is the map's
// linear part (row-major 2x2) and t its translation.
Handle(Geom2d_Curve) conic_image(const gp_Ax22d &axes, double major, double minor,
                                 const double *m, const double *t, double &first,
                                 double &last) {
  auto apply = [&](double x, double y, double &ox, double &oy) {
    ox = m[0] * x + m[1] * y;
    oy = m[2] * x + m[3] * y;
  };
  double cx, cy;
  apply(axes.Location().X(), axes.Location().Y(), cx, cy);
  cx += t[0];
  cy += t[1];
  // L = linear part @ C, C's columns the conic's axes scaled by its radii
  double l00, l10, l01, l11;
  apply(axes.XDirection().X() * major, axes.XDirection().Y() * major, l00, l10);
  apply(axes.YDirection().X() * minor, axes.YDirection().Y() * minor, l01, l11);
  // SVD L = U diag(s) V^T with V a rotation by theta: the image is
  // centre + s1 cos(t - theta) u1 + s2 sin(t - theta) u2
  double a = l00 * l00 + l10 * l10, b = l00 * l01 + l10 * l11, c = l01 * l01 + l11 * l11;
  double theta = 0.5 * std::atan2(2 * b, a - c);
  double root = std::sqrt(std::max(0.0, (a - c) * (a - c) / 4 + b * b));
  double s1 = std::sqrt(std::max(0.0, (a + c) / 2 + root));
  double s2 = std::sqrt(std::max(0.0, (a + c) / 2 - root));
  double v1x = std::cos(theta), v1y = std::sin(theta), v2x = -v1y, v2y = v1x;
  gp_Vec2d u1((l00 * v1x + l01 * v1y) / s1, (l10 * v1x + l11 * v1y) / s1);
  gp_Vec2d u2((l00 * v2x + l01 * v2y) / s2, (l10 * v2x + l11 * v2y) / s2);
  bool mirrored = u1.Crossed(u2) < 0;
  if (mirrored) u2.Reverse();
  gp_Ax22d image_axes(gp_Pnt2d(cx, cy), gp_Dir2d(u1), gp_Dir2d(u2));
  Handle(Geom2d_Curve) image;
  if (std::abs(s1 - s2) < 1e-9 * s1)
    image = new Geom2d_Circle(image_axes, s1);
  else
    image = new Geom2d_Ellipse(image_axes, s1, s2);
  // the image's angle is t - theta, or theta - t when the map mirrors: the
  // reversed curve's point at p is the image's at -p
  if (mirrored) image = image->Reversed();
  first -= theta;
  last -= theta;
  return image;
}

// _affine_image: the exact image of a 2D curve span under an affine map
// (map[6]: u = m0 x + m1 y + m2, v = m3 x + m4 y + m5)
Handle(Geom2d_Curve) affine_image(const Handle(Geom2d_Curve) & flat, double &first, double &last,
                                  const double *map) {
  const double linear[4] = {map[0], map[1], map[3], map[4]};
  const double shift[2] = {map[2], map[5]};
  Handle(Geom2d_Curve) basis = flat;
  if (auto trimmed = Handle(Geom2d_TrimmedCurve)::DownCast(basis)) basis = trimmed->BasisCurve();
  if (auto line = Handle(Geom2d_Line)::DownCast(basis)) {
    gp_Pnt2d p = line->Location();
    gp_Dir2d d = line->Direction();
    double sx = linear[0] * p.X() + linear[1] * p.Y() + shift[0];
    double sy = linear[2] * p.X() + linear[3] * p.Y() + shift[1];
    gp_Vec2d direction(linear[0] * d.X() + linear[1] * d.Y(), linear[2] * d.X() + linear[3] * d.Y());
    double scale = direction.Magnitude();
    first *= scale;
    last *= scale;
    return new Geom2d_Line(gp_Pnt2d(sx, sy), gp_Dir2d(direction));
  }
  if (auto circle = Handle(Geom2d_Circle)::DownCast(basis))
    return conic_image(circle->Position(), circle->Radius(), circle->Radius(), linear, shift, first,
                       last);
  if (auto ellipse = Handle(Geom2d_Ellipse)::DownCast(basis))
    return conic_image(ellipse->Position(), ellipse->MajorRadius(), ellipse->MinorRadius(), linear,
                       shift, first, last);
  Handle(Geom2d_BSplineCurve) spline;
  if (auto bspline = Handle(Geom2d_BSplineCurve)::DownCast(flat)) {
    spline = Handle(Geom2d_BSplineCurve)::DownCast(bspline->Copy());
  } else {
    spline = Geom2dConvert::CurveToBSplineCurve(new Geom2d_TrimmedCurve(flat, first, last));
    first = spline->FirstParameter();
    last = spline->LastParameter();
  }
  for (int i = 1; i <= spline->NbPoles(); ++i) {
    gp_Pnt2d pole = spline->Pole(i);
    spline->SetPole(i, gp_Pnt2d(linear[0] * pole.X() + linear[1] * pole.Y() + shift[0],
                                linear[2] * pole.X() + linear[3] * pole.Y() + shift[1]));
  }
  return spline;
}

// ---- Face.uv_face (sheet_utils._uv_topods_face_with_map) ----

TopoDS_Wire uv_wire(const TopoDS_Face &source_face, const TopoDS_Wire &source_wire,
                    const Handle(Geom_Surface) & xy_surface) {
  Handle(ShapeExtend_WireData) boundary = new ShapeExtend_WireData();
  for (BRepTools_WireExplorer ex(source_wire); ex.More(); ex.Next()) {
    const TopoDS_Edge &source_edge = ex.Current();
    double first, last;
    Handle(Geom2d_Curve) pcurve = BRep_Tool::CurveOnSurface(source_edge, source_face, first, last);
    if (pcurve.IsNull()) throw std::runtime_error("Unable to convert pcurve to a planar edge");
    BRepBuilderAPI_MakeEdge maker(pcurve, xy_surface, first, last);
    if (!maker.IsDone()) throw std::runtime_error("Unable to convert pcurve to a planar edge");
    TopoDS_Edge uv_edge = maker.Edge();
    if (reversed(source_edge)) uv_edge = TopoDS::Edge(uv_edge.Reversed());
    boundary->Add(uv_edge);
  }
  ShapeFix_Wire fixer;
  fixer.Load(boundary);
  fixer.SetPrecision(kTolerance);
  fixer.SetMaxTolerance(kTolerance * 100);
  fixer.FixReorder();
  fixer.FixConnected();
  fixer.FixClosed();
  TopoDS_Wire wire = fixer.Wire();
  if (wire.IsNull()) value_error("Unable to assemble UV boundary edges");
  return wire;
}

TopoDS_Wire shape_fixed(const TopoDS_Wire &wire) {
  ShapeFix_Shape fixer(wire);
  fixer.Perform();
  return TopoDS::Wire(fixer.Shape());
}

// ---- geodesics ----

// _components: (a, b) with a s_u + b s_v the part of w in the tangent plane
std::array<double, 2> components(const gp_Vec &s_u, const gp_Vec &s_v, const gp_Vec &w) {
  double e = s_u.Dot(s_u), f = s_u.Dot(s_v), g = s_v.Dot(s_v);
  double det = e * g - f * f;
  if (det <= 1e-16 * std::pow(std::max(e, g), 2))
    value_error("the frame's origin or a geodesic from it is at a pole");
  double p = w.Dot(s_u), q = w.Dot(s_v);
  return {(g * p - f * q) / det, (e * q - f * p) / det};
}

using State = std::array<double, 4>;

State geodesic_rate(const Handle(Geom_Surface) & surface, const State &y) {
  gp_Pnt point;
  gp_Vec s_u, s_v, s_uu, s_vv, s_uv;
  surface->D2(y[0], y[1], point, s_u, s_v, s_uu, s_vv, s_uv);
  gp_Vec w = s_uu * (y[2] * y[2]) + s_uv * (2 * y[2] * y[3]) + s_vv * (y[3] * y[3]);
  auto acceleration = components(s_u, s_v, w);
  return {y[2], y[3], -acceleration[0], -acceleration[1]};
}

// _geodesic_end: scipy's RK45 (Dormand-Prince) with rtol 1e-9, atol
// `tolerance` and steps of at most a eighth of the length
std::array<double, 2> geodesic_end(const Handle(Geom_Surface) & surface, const State &start,
                                   double length, double tolerance) {
  const double rtol = 1e-9, atol = tolerance, max_step = length / 8;
  static const double A[5][5] = {
      {1.0 / 5},
      {3.0 / 40, 9.0 / 40},
      {44.0 / 45, -56.0 / 15, 32.0 / 9},
      {19372.0 / 6561, -25360.0 / 2187, 64448.0 / 6561, -212.0 / 729},
      {9017.0 / 3168, -355.0 / 33, 46732.0 / 5247, 49.0 / 176, -5103.0 / 18656}};
  static const double B[6] = {35.0 / 384, 0, 500.0 / 1113, 125.0 / 192, -2187.0 / 6784, 11.0 / 84};
  static const double E[7] = {-71.0 / 57600,      0, 71.0 / 16695, -71.0 / 1920,
                              17253.0 / 339200, -22.0 / 525, 1.0 / 40};
  auto norm = [](const State &v) {
    double s = 0;
    for (double x : v) s += x * x;
    return std::sqrt(s / 4);
  };
  State y = start;
  State f = geodesic_rate(surface, y);
  // scipy's select_initial_step
  State scale, scaled_y, scaled_f;
  for (int i = 0; i < 4; ++i) {
    scale[i] = atol + std::abs(y[i]) * rtol;
    scaled_y[i] = y[i] / scale[i];
    scaled_f[i] = f[i] / scale[i];
  }
  double d0 = norm(scaled_y), d1 = norm(scaled_f);
  double h0 = (d0 < 1e-5 || d1 < 1e-5) ? 1e-6 : 0.01 * d0 / d1;
  h0 = std::min(h0, length);
  State y1;
  for (int i = 0; i < 4; ++i) y1[i] = y[i] + h0 * f[i];
  State f1 = geodesic_rate(surface, y1), df;
  for (int i = 0; i < 4; ++i) df[i] = (f1[i] - f[i]) / scale[i];
  double d2 = norm(df) / h0;
  double h1 = (d1 <= 1e-15 && d2 <= 1e-15) ? std::max(1e-6, h0 * 1e-3)
                                            : std::pow(0.01 / std::max(d1, d2), 1.0 / 5);
  double h = std::min({100 * h0, h1, max_step});
  double t = 0.0;
  bool rejected = false;
  while (t < length) {
    double min_step = 10 * std::abs(std::nextafter(t, length) - t);
    if (h < min_step) value_error("a geodesic from the frame's origin runs into a pole");
    if (t + h > length) h = length - t;
    std::array<State, 7> k;
    k[0] = f;
    for (int s = 1; s < 6; ++s) {
      State ys = y;
      for (int j = 0; j < s; ++j)
        for (int i = 0; i < 4; ++i) ys[i] += h * A[s - 1][j] * k[j][i];
      k[s] = geodesic_rate(surface, ys);
    }
    State y_new = y;
    for (int j = 0; j < 6; ++j)
      for (int i = 0; i < 4; ++i) y_new[i] += h * B[j] * k[j][i];
    k[6] = geodesic_rate(surface, y_new);
    State error;
    for (int i = 0; i < 4; ++i) {
      double e = 0;
      for (int j = 0; j < 7; ++j) e += E[j] * k[j][i];
      error[i] = h * e / (atol + std::max(std::abs(y[i]), std::abs(y_new[i])) * rtol);
    }
    double error_norm = norm(error);
    if (error_norm < 1) {
      double factor = error_norm == 0 ? 10 : std::min(10.0, 0.9 * std::pow(error_norm, -0.2));
      if (rejected) factor = std::min(1.0, factor);
      t += h;
      y = y_new;
      f = k[6];
      h = std::min(h * factor, max_step);
      rejected = false;
    } else {
      h *= std::max(0.2, 0.9 * std::pow(error_norm, -0.2));
      rejected = true;
    }
  }
  return {y[0], y[1]};
}

Handle(Geom_Surface) bare_surface(const TopoDS_Shape &face) {
  TopLoc_Location location;
  return BRep_Tool::Surface(TopoDS::Face(face), location);
}

double nan_value() { return std::numeric_limits<double>::quiet_NaN(); }

}  // namespace

extern "C" {

int tp_uv_periods(const void *face, double *out) {
  return guard("uv_periods", 0, [&] {
    Handle(Geom_Surface) surface = bare_surface(S(face));
    double u1, u2, v1, v2;
    surface->Bounds(u1, u2, v1, v2);
    int count = 0;
    if (surface->IsUPeriodic()) {
      out[3 * count] = 1;
      out[3 * count + 1] = u1;
      out[3 * count + 2] = surface->UPeriod();
      ++count;
    }
    if (surface->IsVPeriodic()) {
      out[3 * count] = 0;
      out[3 * count + 1] = v1;
      out[3 * count + 2] = surface->VPeriod();
      ++count;
    }
    return count;
  });
}

void tp_uv_surface_bounds(const void *face, double *out) {
  guard("uv_surface_bounds", 0, [&] {
    bare_surface(S(face))->Bounds(out[0], out[1], out[2], out[3]);
    return 0;
  });
}

void *tp_uv_lift_affine(const void *edge, double *map) {
  return guard("uv_lift_affine", (void *)nullptr, [&]() -> void * {
    double first, last;
    Handle(Geom_Curve) curve = BRep_Tool::Curve(TopoDS::Edge(S(edge)), first, last);
    if (curve.IsNull()) throw std::runtime_error("the edge has no curve");
    Handle(Geom2d_Curve) image = affine_image(GeomAPI::To2d(curve, gp_Pln()), first, last, map);
    return wrap(BRepBuilderAPI_MakeEdge(GeomAPI::To3d(image, gp_Pln()), first, last).Edge());
  });
}

void tp_uv_edge_range(const void *edge, double *out) {
  guard("uv_edge_range", 0, [&] {
    BRep_Tool::Range(TopoDS::Edge(S(edge)), out[0], out[1]);
    double first, last;
    Handle(Geom_Curve) curve = BRep_Tool::Curve(TopoDS::Edge(S(edge)), first, last);
    if (!curve.IsNull()) {
      out[0] = first;
      out[1] = last;
    }
    return 0;
  });
}

void tp_uv_edge_values(const void *edge, double *params, int count, double *out) {
  guard("uv_edge_values", 0, [&] {
    double first, last;
    Handle(Geom_Curve) curve = BRep_Tool::Curve(TopoDS::Edge(S(edge)), first, last);
    if (curve.IsNull()) throw std::runtime_error("the edge has no curve");
    for (int i = 0; i < count; ++i) put_xyz(out + 3 * i, curve->Value(params[i]).XYZ());
    return 0;
  });
}

void tp_uv_surface_values(const void *face, double *uvs, int count, double *out) {
  guard("uv_surface_values", 0, [&] {
    Handle(Geom_Surface) surface = bare_surface(S(face));
    for (int i = 0; i < count; ++i)
      put_xyz(out + 3 * i, surface->Value(uvs[2 * i], uvs[2 * i + 1]).XYZ());
    return 0;
  });
}

void tp_uv_surface_d2(const void *face, double u, double v, double *out) {
  guard("uv_surface_d2", 0, [&] {
    gp_Pnt point;
    gp_Vec d[5];
    bare_surface(S(face))->D2(u, v, point, d[0], d[1], d[2], d[3], d[4]);
    for (int i = 0; i < 5; ++i) put_xyz(out + 3 * i, d[i].XYZ());
    return 0;
  });
}

void *tp_uv_write_edge(const void *face, const void *lifted, double tolerance) {
  return guard("uv_write_edge", (void *)nullptr, [&]() -> void * {
    Frame frame(S(face), tolerance);
    return wrap(frame.placed(write_edge(frame, TopoDS::Edge(S(lifted)), frame.surface, nullptr)));
  });
}

void *tp_uv_write_face(const void *face, const void *lifted, double *trim, double tolerance) {
  return guard("uv_write_face", (void *)nullptr, [&]() -> void * {
    Frame frame(S(face), tolerance);
    Handle(Geom_Surface) surface = frame.surface;
    bool along_u = !std::isnan(trim[0]), along_v = !std::isnan(trim[2]);
    if (along_u && along_v)
      surface = new Geom_RectangularTrimmedSurface(frame.surface, trim[0], trim[1], trim[2], trim[3]);
    else if (along_u)
      surface = new Geom_RectangularTrimmedSurface(frame.surface, trim[0], trim[1], true);
    else if (along_v)
      surface = new Geom_RectangularTrimmedSurface(frame.surface, trim[2], trim[3], false);
    return wrap(write_face(frame, TopoDS::Face(S(lifted)), surface));
  });
}

void *tp_uv_write_around(const void *face, const void *const *parts, int parts_count,
                         double inner_line, int along_u, double start, double period,
                         double tolerance) {
  return guard("uv_write_around", (void *)nullptr, [&]() -> void * {
    Frame frame(S(face), tolerance);
    std::vector<TopoDS_Face> faces;
    for (int i = 0; i < parts_count; ++i) faces.push_back(TopoDS::Face(S(parts[i])));
    std::optional<double> line;
    if (!std::isnan(inner_line)) line = inner_line;
    return wrap(write_around(frame, faces, line, along_u != 0, start, period));
  });
}

void *tp_uv_punch(const void *face, const void *lifted, double tolerance) {
  return guard("uv_punch", (void *)nullptr, [&]() -> void * {
    Frame frame(S(face), tolerance);
    const TopoDS_Face &flat = TopoDS::Face(S(lifted));
    TopoDS_Face local = TopoDS::Face(frame.face.Located(TopLoc_Location()));
    BRepBuilderAPI_MakeFace maker(local);
    // the outline becomes a hole: clockwise about the face normal
    maker.Add(oriented(frame, BRepTools::OuterWire(flat), true, frame.surface));
    if (!maker.IsDone()) throw std::runtime_error("could not build the punched face");
    std::vector<TopoDS_Shape> out{
        frame.placed(maker.Face().Oriented(frame.face.Orientation()))};
    for (const auto &island : inner_wires(flat))
      out.push_back(write_face(frame, planar_face(island), frame.surface));
    return wrap(compound_of(out));
  });
}

void *tp_uv_face(const void *face) {
  return guard("uv_face", (void *)nullptr, [&]() -> void * {
    const TopoDS_Face &source = TopoDS::Face(S(face));
    TopoDS_Face xy_face = BRepBuilderAPI_MakeFace(gp_Pln()).Face();
    Handle(Geom_Surface) xy_surface = BRep_Tool::Surface(xy_face);
    TopoDS_Wire source_outer = BRepTools::OuterWire(source);
    TopoDS_Wire outer = uv_wire(source, source_outer, xy_surface);
    std::vector<TopoDS_Wire> inners;
    for (const auto &w : unique_entities(source, TopAbs_WIRE))
      if (!w.IsSame(source_outer)) inners.push_back(uv_wire(source, TopoDS::Wire(w), xy_surface));
    BRepBuilderAPI_MakeFace builder(shape_fixed(outer), true);
    for (const auto &inner : inners) builder.Add(shape_fixed(inner));
    builder.Build();
    if (!builder.IsDone()) value_error("Unable to assemble UV face");
    ShapeFix_Face fixer(builder.Face());
    fixer.FixOrientation();
    fixer.Perform();
    return wrap(TopoDS::Face(fixer.Result()));
  });
}

void tp_uv_geodesic(const void *face, double *state, double length, double tolerance,
                    double *out) {
  guard("uv_geodesic", 0, [&] {
    auto end = geodesic_end(bare_surface(S(face)), {state[0], state[1], state[2], state[3]}, length,
                            tolerance);
    out[0] = end[0];
    out[1] = end[1];
    return 0;
  });
}

int tp_uv_surface_info(const void *face, double *out) {
  return guard("uv_surface_info", -1, [&] {
    BRepAdaptor_Surface adaptor(TopoDS::Face(S(face)));
    switch (adaptor.GetType()) {
      case GeomAbs_Cone: {
        gp_Cone cone = adaptor.Cone();
        out[0] = cone.SemiAngle();
        out[1] = cone.RefRadius();
        put_xyz(out + 2, cone.Apex().XYZ());
        return 1;
      }
      case GeomAbs_Sphere: {
        gp_Sphere sphere = adaptor.Sphere();
        out[0] = sphere.Radius();
        put_xyz(out + 1, sphere.Location().XYZ());
        put_xyz(out + 4, sphere.Position().XDirection().XYZ());
        put_xyz(out + 7, sphere.Position().YDirection().XYZ());
        put_xyz(out + 10, sphere.Position().Direction().XYZ());
        return 2;
      }
      default:
        return 0;
    }
  });
}

void *tp_uv_carrier(const void *face) {
  return guard("uv_carrier", (void *)nullptr, [&]() -> void * {
    const TopoDS_Face &f = TopoDS::Face(S(face));
    TopLoc_Location location;
    Handle(Geom_Surface) surface = BRep_Tool::Surface(f, location);
    while (auto trimmed = Handle(Geom_RectangularTrimmedSurface)::DownCast(surface))
      surface = trimmed->BasisSurface();
    TopoDS_Face whole = BRepBuilderAPI_MakeFace(surface, kTolerance).Face();
    return wrap(whole.Located(location).Oriented(f.Orientation()));
  });
}

void *tp_uv_boundary(const void *face, double *out) {
  return guard("uv_boundary", (void *)nullptr, [&]() -> void * {
    std::vector<TopoDS_Edge> found;
    out[0] = 0;
    for (TopExp_Explorer ex(S(face), TopAbs_EDGE); ex.More(); ex.Next()) {
      TopoDS_Edge edge = TopoDS::Edge(ex.Current());
      if (BRep_Tool::Degenerated(edge))
        out[0] = 1;
      else
        found.push_back(edge);
    }
    std::vector<TopoDS_Shape> edges;
    for (const auto &edge : found) {
      int same = 0;
      for (const auto &other : found) same += other.IsSame(edge) ? 1 : 0;
      if (same == 1) edges.push_back(edge);
    }
    return wrap(compound_of(edges));
  });
}

void tp_uv_pcurve(const void *edge, const void *face, double *params, int count, double *out) {
  guard("uv_pcurve", 0, [&] {
    BRepAdaptor_Curve2d curve(TopoDS::Edge(S(edge)), TopoDS::Face(S(face)));
    out[0] = curve.FirstParameter();
    out[1] = curve.LastParameter();
    for (int i = 0; i < count; ++i) {
      gp_Pnt2d point;
      gp_Vec2d tangent;
      curve.D1(params[i], point, tangent);
      out[2 + 4 * i] = point.X();
      out[3 + 4 * i] = point.Y();
      out[4 + 4 * i] = tangent.X();
      out[5 + 4 * i] = tangent.Y();
    }
    return 0;
  });
}

// uv_offset._closed_up: a closed flat wire whose edges meet end to start
// exactly and none of which is shorter than `too_short`, made again from
// its edges' curves when it is not so already; out[0] is 1 when it was.
void *tp_uv_closed_up(const void *wire, double too_short, double meeting, double *out) {
  return guard("uv_closed_up", (void *)nullptr, [&]() -> void * {
    out[0] = 0;
    std::vector<TopoDS_Edge> ordered;
    for (const auto &e : unique_entities(S(wire), TopAbs_EDGE)) ordered.push_back(TopoDS::Edge(e));
    struct Loose {
      GeomAbs_CurveType kind;
      Handle(Geom_BSplineCurve) spline;
    };
    std::vector<Loose> loose;
    for (const auto &edge : ordered) {
      BRepAdaptor_Curve adaptor(edge);
      if (GCPnts_AbscissaPoint::Length(adaptor) <= too_short) continue;
      double first, last;
      Handle(Geom_Curve) curve = BRep_Tool::Curve(edge, first, last);
      if (curve.IsNull()) continue;
      Handle(Geom_BSplineCurve) spline =
          GeomConvert::CurveToBSplineCurve(new Geom_TrimmedCurve(curve, first, last));
      loose.push_back({adaptor.GetType(), spline});
    }
    if (loose.size() < 2) return wrap(S(wire));
    size_t kept = loose.size();
    // run end to end by where the curves are
    std::vector<Loose> chain{loose.front()};
    loose.erase(loose.begin());
    while (!loose.empty()) {
      gp_Pnt here = chain.back().spline->EndPoint();
      size_t nearest = 0;
      double best = 1e308;
      for (size_t i = 0; i < loose.size(); ++i) {
        double d = std::min(loose[i].spline->StartPoint().Distance(here),
                            loose[i].spline->EndPoint().Distance(here));
        if (d < best) {
          best = d;
          nearest = i;
        }
      }
      Loose next = loose[nearest];
      loose.erase(loose.begin() + nearest);
      if (next.spline->EndPoint().Distance(here) < next.spline->StartPoint().Distance(here))
        next.spline->Reverse();
      chain.push_back(next);
    }
    size_t n = chain.size();
    std::vector<std::pair<gp_Pnt, gp_Pnt>> ends;
    bool meets = kept == ordered.size();
    for (size_t i = 0; i < n; ++i) {
      gp_Pnt end = chain[i].spline->EndPoint(), start = chain[(i + 1) % n].spline->StartPoint();
      ends.push_back({end, start});
      if (end.Distance(start) > meeting) meets = false;
    }
    if (meets) return wrap(S(wire));
    std::vector<gp_Pnt> joints;
    for (size_t i = 0; i < n; ++i) {
      GeomAbs_CurveType before = chain[i].kind, after = chain[(i + 1) % n].kind;
      const gp_Pnt &end = ends[i].first, &start = ends[i].second;
      if (before == GeomAbs_Line)
        joints.push_back(end);
      else if (after == GeomAbs_Line)
        joints.push_back(start);
      else
        joints.push_back(gp_Pnt((end.XYZ() + start.XYZ()) / 2));
    }
    std::vector<TopoDS_Edge> closed_up;
    for (size_t i = 0; i < n; ++i) {
      const gp_Pnt &start = joints[(i + n - 1) % n], &end = joints[i];
      const Handle(Geom_BSplineCurve) &spline = chain[i].spline;
      if (chain[i].kind == GeomAbs_Line) {
        closed_up.push_back(BRepBuilderAPI_MakeEdge(start, end).Edge());
      } else if (chain[i].kind == GeomAbs_Circle) {
        gp_Pnt middle = spline->Value((spline->FirstParameter() + spline->LastParameter()) / 2);
        closed_up.push_back(
            BRepBuilderAPI_MakeEdge(GC_MakeArcOfCircle(start, middle, end).Value()).Edge());
      } else {
        spline->SetPole(1, start);
        spline->SetPole(spline->NbPoles(), end);
        closed_up.push_back(BRepBuilderAPI_MakeEdge(spline).Edge());
      }
    }
    out[0] = 1;
    return wrap(make_wire(closed_up));
  });
}

}  // extern "C"
