// build123d's sheet metal kernel work (sheet_utils.py, the UV writing of
// uv_write.py that rolling a strip onto a bend needs, and the edge/face
// queries of topology/utils.py the sheet operations use): developing a
// shell of flats and bends onto Plane.XY (`_unfold_shell`), writing a planar
// strip onto a bend's cylinder through an affine map (`_wrap_strip`), the
// faces beside an edge and the side of an edge a face's material is on.
#include "occt_util.hpp"
#include "topo_api.h"

#include <BRepAlgoAPI_Section.hxx>
#include <BRepBuilderAPI_GTransform.hxx>
#include <BRepBuilderAPI_Sewing.hxx>
#include <BRep_Builder.hxx>
#include <GCPnts_AbscissaPoint.hxx>
#include <GeomAPI.hxx>
#include <GeomAPI_ProjectPointOnSurf.hxx>
#include <Geom2dConvert.hxx>
#include <Geom2d_BSplineCurve.hxx>
#include <Geom2d_Line.hxx>
#include <Geom_Plane.hxx>
#include <ShapeExtend_WireData.hxx>
#include <ShapeFix_Wire.hxx>
#include <TopTools_IndexedMapOfShape.hxx>
#include <TopoDS_Shell.hxx>
#include <gp_GTrsf.hxx>
#include <gp_Pnt2d.hxx>

#include <cstdio>
#include <deque>
#include <map>
#include <stdexcept>
#include <string>

using namespace shim;

namespace {

constexpr double k_tolerance = 1e-6;  // build123d's TOLERANCE
constexpr double k_min_bend_radius = 1e-3;
constexpr double k_tangent_tolerance = 1e-4;

// A ValueError of build123d's: its message goes back to MoonBit as it is.
struct SheetError : std::runtime_error {
  explicit SheetError(const std::string &what) : std::runtime_error(what) {}
};

// --- sheet parameters (sheet_utils.SheetMetalParameters) ---------------------

struct Params {
  bool has = false;
  double thickness = 0, k_factor = 0.5;
  int surface = 0;  // 0 INSIDE, 1 OUTSIDE, 2 MID, 3 NEUTRAL
};

double surface_offset(const Params &p, bool positive) {
  double t = p.thickness;
  if (p.surface == 2) return t / 2;
  if (p.surface == 3) return (positive ? p.k_factor : 1 - p.k_factor) * t;
  if (p.surface == 0) return positive ? 0.0 : t;
  return positive ? t : 0.0;
}

double neutral_radius(double source_radius, const Params &p, bool positive) {
  double inside = source_radius - surface_offset(p, positive);
  double radius = inside + p.k_factor * p.thickness;
  if (radius <= 0) throw SheetError("Sheet parameters produce a non-positive neutral radius");
  return radius;
}

// --- small geometry helpers ----------------------------------------------------

gp_Vec face_normal_uv(const TopoDS_Face &face, double u, double v, gp_Pnt &p) {
  gp_Vec n;
  BRepGProp_Face(face).Normal(u, v, p, n);
  return n;
}

// _topods_face_normal: the unit normal at the middle of the face's uv bounds.
gp_Vec face_normal_mid(const TopoDS_Face &face) {
  double u0, u1, v0, v1;
  BRepTools::UVBounds(face, u0, u1, v0, v1);
  gp_Pnt p;
  gp_Vec n = face_normal_uv(face, (u0 + u1) / 2, (v0 + v1) / 2, p);
  return n.Magnitude() > 0 ? n.Normalized() : n;
}

// _topods_face_position(face, 0.5, 0.5)
gp_Pnt face_position_mid(const TopoDS_Face &face) {
  double u0, u1, v0, v1;
  BRepTools::UVBounds(face, u0, u1, v0, v1);
  return BRepAdaptor_Surface(face).Value((u0 + u1) / 2, (v0 + v1) / 2);
}

// _topods_face_normal_at: the normal where a point projects onto the face.
gp_Vec face_normal_at(const TopoDS_Face &face, const gp_Pnt &point) {
  GeomAPI_ProjectPointOnSurf projector(point, BRep_Tool::Surface(face));
  double u, v;
  projector.LowerDistanceParameters(u, v);
  gp_Pnt p;
  gp_Vec n = face_normal_uv(face, u, v, p);
  return n.Magnitude() > 0 ? n.Normalized() : n;
}

// Edge.position_at: a normalized arc-length position along the edge as it
// is oriented.
gp_Pnt position_at(const TopoDS_Edge &edge, double t) {
  BRepAdaptor_Curve curve(edge);
  double first = curve.FirstParameter(), last = curve.LastParameter();
  bool reversed = edge.Orientation() == TopAbs_REVERSED;
  double s = reversed ? 1.0 - t : t;
  if (s <= 0) return curve.Value(first);
  if (s >= 1) return curve.Value(last);
  double length = GCPnts_AbscissaPoint::Length(curve);
  GCPnts_AbscissaPoint at(curve, length * s, first);
  return curve.Value(at.IsDone() ? at.Parameter() : first + s * (last - first));
}

bool is_line(const TopoDS_Edge &edge) {
  return BRepAdaptor_Curve(edge).GetType() == GeomAbs_Line;
}

// _topods_material_side: the direction into a face's material across one of
// its edges, read from the face's own occurrence of the edge.
gp_Vec material_side(const TopoDS_Face &face, const TopoDS_Edge &edge) {
  TopoDS_Edge occurrence;
  bool found = false;
  for (TopExp_Explorer ex(face, TopAbs_EDGE); ex.More(); ex.Next()) {
    if (ex.Current().IsSame(edge)) {
      occurrence = TopoDS::Edge(ex.Current());
      found = true;
      break;
    }
    if (!found && occurrence.IsNull() && ex.Current().IsPartner(edge))
      occurrence = TopoDS::Edge(ex.Current());
  }
  if (occurrence.IsNull()) throw SheetError("the edge is not an edge of the face");
  BRepAdaptor_Curve curve(occurrence);
  gp_Pnt point;
  gp_Vec tangent;
  curve.D1((curve.FirstParameter() + curve.LastParameter()) / 2, point, tangent);
  if (occurrence.Orientation() == TopAbs_REVERSED) tangent.Reverse();
  return face_normal_at(face, point).Crossed(tangent.Normalized());
}

bool is_positive_bend(const TopoDS_Face &face) {
  gp_Cylinder cylinder = BRepAdaptor_Surface(face).Cylinder();
  gp_Ax1 axis = cylinder.Axis();
  gp_Pnt surface_point = face_position_mid(face);
  gp_Vec dir(axis.Direction());
  gp_Vec to_point(axis.Location(), surface_point);
  gp_Pnt axis_point = axis.Location().Translated(dir * to_point.Dot(dir));
  return face_normal_mid(face).Dot(gp_Vec(axis_point, surface_point)) < 0;
}

std::string format_g4(double value) {
  char buffer[64];
  std::snprintf(buffer, sizeof buffer, "%.4g", value);
  return buffer;
}

// Python's repr of round(value, 3).
std::string format_round3(double value) {
  double r = std::round(value * 1000.0) / 1000.0;
  if (r == 0) r = std::signbit(value) && value != 0 ? -0.0 : 0.0;
  char buffer[64];
  std::snprintf(buffer, sizeof buffer, "%.3f", r);
  std::string s = buffer;
  while (s.size() > 1 && s.back() == '0' && s[s.size() - 2] != '.') s.pop_back();
  return s;
}

// --- developing a face onto Plane.XY -------------------------------------------

struct EdgeRecord {
  TopoDS_Edge source, developed;
};

struct Developed {
  TopoDS_Face face;
  std::vector<int> keys;               // insertion order of the edge records
  std::map<int, EdgeRecord> edges;     // keyed by the shell's edge index
  gp_Trsf placement;                   // development frame -> flat pattern
};

TopoDS_Edge uv_edge(const TopoDS_Face &face, const TopoDS_Edge &edge,
                    const Handle(Geom_Surface) & xy) {
  double first, last;
  Handle(Geom2d_Curve) pcurve = BRep_Tool::CurveOnSurface(edge, face, first, last);
  if (pcurve.IsNull()) throw SheetError("Unable to convert pcurve to a planar edge");
  BRepBuilderAPI_MakeEdge builder(pcurve, xy, first, last);
  if (!builder.IsDone()) throw SheetError("Unable to convert pcurve to a planar edge");
  TopoDS_Edge result = builder.Edge();
  BRepLib::BuildCurves3d(result);
  if (edge.Orientation() == TopAbs_REVERSED) result = TopoDS::Edge(result.Reversed());
  return result;
}

TopoDS_Wire uv_wire(const TopoDS_Face &face, const TopoDS_Wire &wire,
                    const Handle(Geom_Surface) & xy, const TopTools_IndexedMapOfShape &edge_index,
                    std::vector<int> &keys, std::map<int, EdgeRecord> &records) {
  Handle(ShapeExtend_WireData) boundary = new ShapeExtend_WireData();
  for (BRepTools_WireExplorer ex(wire); ex.More(); ex.Next()) {
    TopoDS_Edge source = ex.Current();
    TopoDS_Edge developed = uv_edge(face, source, xy);
    int key = edge_index.FindIndex(source);
    if (records.find(key) == records.end()) keys.push_back(key);
    records[key] = {source, developed};
    boundary->Add(developed);
  }
  ShapeFix_Wire fixer;
  fixer.Load(boundary);
  fixer.SetPrecision(k_tolerance);
  fixer.SetMaxTolerance(k_tolerance * 100);
  fixer.FixReorder();
  fixer.FixConnected();
  fixer.FixClosed();
  TopoDS_Wire result = fixer.Wire();
  if (result.IsNull()) throw SheetError("Unable to assemble UV boundary edges");
  return result;
}

bool edges_match(const TopoDS_Edge &a, const TopoDS_Edge &b, bool reverse) {
  for (double t : {0.0, 0.25, 0.5, 0.75, 1.0})
    if (position_at(a, t).Distance(position_at(b, reverse ? 1.0 - t : t)) > k_tolerance)
      return false;
  return true;
}

std::vector<TopoDS_Edge> face_edges(const TopoDS_Shape &face) {
  std::vector<TopoDS_Edge> out;
  for (const auto &e : unique_entities(face, TopAbs_EDGE)) out.push_back(TopoDS::Edge(e));
  return out;
}

// _uv_topods_face_with_map
Developed uv_face_with_map(const TopoDS_Face &source, const TopTools_IndexedMapOfShape &edge_index) {
  Handle(Geom_Surface) xy = new Geom_Plane(gp::XOY());
  Developed out;
  std::map<int, EdgeRecord> preliminary;
  TopoDS_Wire source_outer = BRepTools::OuterWire(source);
  TopoDS_Wire outer = uv_wire(source, source_outer, xy, edge_index, out.keys, preliminary);
  std::vector<TopoDS_Wire> inners;
  for (const auto &w : unique_entities(source, TopAbs_WIRE)) {
    if (w.IsSame(source_outer)) continue;
    inners.push_back(uv_wire(source, TopoDS::Wire(w), xy, edge_index, out.keys, preliminary));
  }
  BRepBuilderAPI_MakeFace builder(fixed_wire(outer), true);
  for (const auto &inner : inners) builder.Add(fixed_wire(inner));
  builder.Build();
  if (!builder.IsDone()) throw SheetError("Unable to assemble UV face");
  ShapeFix_Face face_fixer(builder.Face());
  face_fixer.FixOrientation();
  face_fixer.Perform();
  out.face = TopoDS::Face(face_fixer.Result());

  std::vector<TopoDS_Edge> available = face_edges(out.face);
  for (int key : out.keys) {
    const EdgeRecord &record = preliminary[key];
    std::vector<std::pair<size_t, bool>> matches;
    for (size_t i = 0; i < available.size(); ++i) {
      if (edges_match(available[i], record.developed, false))
        matches.push_back({i, false});
      else if (edges_match(available[i], record.developed, true))
        matches.push_back({i, true});
    }
    if (matches.size() != 1)
      throw SheetError("Expected exactly one assembled UV edge for each source edge, found " +
                       std::to_string(matches.size()));
    TopoDS_Edge actual = available[matches[0].first];
    out.edges[key] = {record.source,
                      matches[0].second ? TopoDS::Edge(actual.Reversed()) : actual};
    available.erase(available.begin() + matches[0].first);
  }
  return out;
}

// _scale_developed_face: a cylinder's angle becomes arc length at `radius`.
Developed scale_developed(const Developed &developed, double radius) {
  gp_GTrsf scale;
  scale.SetValue(1, 1, radius);
  BRepBuilderAPI_GTransform transformer(developed.face, scale, true);
  Developed out;
  out.face = TopoDS::Face(transformer.Shape());
  out.keys = developed.keys;
  out.placement = developed.placement;
  for (const auto &item : developed.edges) {
    const TopTools_ListOfShape &modified = transformer.Modified(item.second.developed);
    if (modified.Size() != 1)
      throw SheetError("Expected exactly one scaled edge for each UV edge, found " +
                       std::to_string(modified.Size()));
    TopoDS_Edge scaled = TopoDS::Edge(modified.First());
    gp_Pnt uv_start = position_at(item.second.developed, 0);
    gp_Pnt expected(radius * uv_start.X(), uv_start.Y(), uv_start.Z());
    if (position_at(scaled, 0).Distance(expected) > k_tolerance)
      scaled = TopoDS::Edge(scaled.Reversed());
    out.edges[item.first] = {item.second.source, scaled};
  }
  return out;
}

Developed develop_face(const TopoDS_Face &source, const Params &params,
                       const TopTools_IndexedMapOfShape &edge_index) {
  Developed result = uv_face_with_map(source, edge_index);
  BRepAdaptor_Surface adaptor(source);
  if (adaptor.GetType() == GeomAbs_Cylinder) {
    double radius = adaptor.Cylinder().Radius();
    if (params.has) radius = neutral_radius(radius, params, is_positive_bend(source));
    result = scale_developed(result, radius);
  }
  return result;
}

// _ordered_developed_edge_points
std::pair<gp_Pnt, gp_Pnt> ordered_points(const EdgeRecord &record, const TopoDS_Edge &reference) {
  gp_Pnt reference_start = position_at(reference, 0);
  if (position_at(record.source, 0).Distance(reference_start) <= k_tolerance)
    return {position_at(record.developed, 0), position_at(record.developed, 1)};
  if (position_at(record.source, 1).Distance(reference_start) <= k_tolerance)
    return {position_at(record.developed, 1), position_at(record.developed, 0)};
  throw SheetError("Unable to associate shared-edge endpoints");
}

Developed move_developed(const Developed &developed, const gp_Trsf &placement) {
  TopLoc_Location location(placement);
  Developed out;
  out.face = TopoDS::Face(developed.face.Moved(location));
  out.keys = developed.keys;
  for (const auto &item : developed.edges)
    out.edges[item.first] = {item.second.source,
                             TopoDS::Edge(item.second.developed.Moved(location))};
  out.placement = placement * developed.placement;
  return out;
}

// The location of build123d's Plane(origin, x_dir, z_dir).
gp_Ax3 plane_frame(const gp_Pnt &origin, const gp_Vec &x_dir, const gp_Vec &z_dir) {
  return gp_Ax3(origin, gp_Dir(z_dir), gp_Dir(x_dir));
}

// _place_adjacent_developed_face
Developed place_adjacent(const Developed &parent, const Developed &child, int key,
                         const TopoDS_Edge &shared) {
  auto p = parent.edges.find(key);
  auto c = child.edges.find(key);
  if (p == parent.edges.end() || c == child.edges.end())
    throw SheetError("A shared source edge is missing from a developed-face map");
  auto [parent_start, parent_end] = ordered_points(p->second, shared);
  auto [child_start, child_end] = ordered_points(c->second, shared);
  gp_Ax3 child_frame =
      plane_frame(child_start, gp_Vec(child_start, child_end), face_normal_mid(child.face));
  auto candidate = [&](const gp_Vec &parent_normal) {
    gp_Ax3 parent_frame =
        plane_frame(parent_start, gp_Vec(parent_start, parent_end), parent_normal);
    gp_Trsf placement;
    placement.SetDisplacement(child_frame, parent_frame);
    return move_developed(child, placement);
  };
  gp_Vec parent_normal = face_normal_mid(parent.face);
  Developed placed = candidate(parent_normal);
  gp_Vec parent_side = material_side(parent.face, p->second.developed);
  gp_Vec child_side = material_side(placed.face, placed.edges[key].developed);
  if (parent_side.Dot(child_side) >= 0) placed = candidate(parent_normal.Reversed());
  auto [placed_start, placed_end] = ordered_points(placed.edges[key], shared);
  if (placed_start.Distance(parent_start) > k_tolerance ||
      placed_end.Distance(parent_end) > k_tolerance)
    throw SheetError("Unable to align adjacent developed faces");
  return placed;
}

// _require_tangent
void require_tangent(const TopoDS_Edge &edge, const TopoDS_Face &first, const TopoDS_Face &second) {
  gp_Pnt middle = position_at(edge, 0.5);
  bool planes = BRepAdaptor_Surface(first).GetType() == GeomAbs_Plane &&
                BRepAdaptor_Surface(second).GetType() == GeomAbs_Plane;
  gp_Vec n0 = face_normal_at(first, middle), n1 = face_normal_at(second, middle);
  if (n0.Crossed(n1).Magnitude() < k_tangent_tolerance) return;
  double angle = std::acos(std::min(1.0, std::abs(n0.Dot(n1)))) / k_deg;
  std::string at = "(" + format_round3(middle.X()) + ", " + format_round3(middle.Y()) + ", " +
                   format_round3(middle.Z()) + ")";
  std::string what = planes ? "joins two flats at " + format_g4(angle) +
                                  "° with no bend between them"
                            : "joins a flat to a bend " + format_g4(angle) +
                                  "° off its tangent";
  throw SheetError("unfold develops bends, and the edge at " + at + " " + what +
                   ": give the fold a bend radius");
}

// _folds_up
bool folds_up(const TopoDS_Face &sheet_face, const Developed &placed) {
  const EdgeRecord *record = &placed.edges.at(placed.keys[0]);
  for (int key : placed.keys) {
    if (is_line(placed.edges.at(key).source)) {
      record = &placed.edges.at(key);
      break;
    }
  }
  gp_Pnt source_start = position_at(record->source, 0);
  gp_Pnt source_end = position_at(record->source, 1);
  auto [developed_start, developed_end] = ordered_points(*record, record->source);
  gp_Vec source_hand =
      gp_Vec(source_start, source_end).Crossed(material_side(sheet_face, record->source));
  gp_Vec flat_hand = gp_Vec(developed_start, developed_end)
                         .Crossed(material_side(placed.face, record->developed));
  gp_Ax1 axis = BRepAdaptor_Surface(sheet_face).Cylinder().Axis();
  gp_Pnt middle((source_start.XYZ() + source_end.XYZ()) / 2);
  gp_Vec dir(axis.Direction());
  gp_Pnt axis_point =
      axis.Location().Translated(dir * gp_Vec(axis.Location(), middle).Dot(dir));
  return (source_hand.Dot(gp_Vec(middle, axis_point)) > 0) == (flat_hand.Z() > 0);
}

// _unfolded_face, as 11 numbers: is_bend, angle, inside radius, neutral
// radius, bend line start, end, up.
void unfolded_face(const TopoDS_Face &source, const Developed &placed, const Params &params,
                   std::vector<double> &out) {
  BRepAdaptor_Surface surface(source);
  if (surface.GetType() != GeomAbs_Cylinder) {
    for (int i = 0; i < 11; ++i) out.push_back(0.0);
    return;
  }
  double radius = surface.Cylinder().Radius();
  bool positive = is_positive_bend(source);
  double inside = radius, neutral = radius;
  if (params.has) {
    inside = radius - surface_offset(params, positive);
    neutral = neutral_radius(radius, params, positive);
  }
  double u0, u1, v0, v1;
  BRepTools::UVBounds(source, u0, u1, v0, v1);
  double x_middle = neutral * (u0 + u1) / 2;
  gp_Pnt start = gp_Pnt(x_middle, v0, 0).Transformed(placed.placement);
  gp_Pnt end = gp_Pnt(x_middle, v1, 0).Transformed(placed.placement);
  TopoDS_Edge line = BRepBuilderAPI_MakeEdge(start, end).Edge();
  BRepAlgoAPI_Section section(placed.face, line);
  section.Build();
  if (section.IsDone() && !section.Shape().IsNull()) {
    gp_Vec along(start, end);
    along.Normalize();
    double low = 1e300, high = -1e300;
    bool any = false;
    for (const auto &piece : unique_entities(section.Shape(), TopAbs_EDGE)) {
      for (double t : {0.0, 1.0}) {
        double reach = gp_Vec(start, position_at(TopoDS::Edge(piece), t)).Dot(along);
        low = std::min(low, reach);
        high = std::max(high, reach);
        any = true;
      }
    }
    if (any) {
      gp_Pnt s = start.Translated(along * low), e = start.Translated(along * high);
      start = s;
      end = e;
    }
  }
  out.push_back(1.0);
  out.push_back((u1 - u0) / k_deg);
  out.push_back(inside);
  out.push_back(neutral);
  out.insert(out.end(), {start.X(), start.Y(), start.Z(), end.X(), end.Y(), end.Z()});
  out.push_back(folds_up(source, placed) ? 1.0 : 0.0);
}

// _unfold_shell: the flat shell and, per face of it, (flat face, source face);
// g_buffer holds unfolded_face's numbers for each.
TopoDS_Shape unfold_shell(const TopoDS_Shape &shell, const Params &params) {
  std::vector<TopoDS_Face> sources;
  for (const auto &f : unique_entities(shell, TopAbs_FACE)) sources.push_back(TopoDS::Face(f));
  if (sources.empty()) throw SheetError("unfold requires a non-empty Shell");
  int planar = -1;
  double planar_area = -1;
  for (size_t i = 0; i < sources.size(); ++i) {
    GeomAbs_SurfaceType kind = BRepAdaptor_Surface(sources[i]).GetType();
    if (kind != GeomAbs_Plane && kind != GeomAbs_Cylinder)
      throw SheetError("unfold only supports planes and cylinders");
  }
  for (size_t i = 0; i < sources.size(); ++i) {
    if (BRepAdaptor_Surface(sources[i]).GetType() != GeomAbs_Plane) continue;
    GProp_GProps g;
    BRepGProp::SurfaceProperties(sources[i], g);
    if (g.Mass() > planar_area) {
      planar_area = g.Mass();
      planar = int(i);
    }
  }
  if (planar < 0) throw SheetError("unfold requires at least one planar face");

  TopTools_IndexedMapOfShape face_index, edge_index;
  for (const auto &f : sources) face_index.Add(f);
  TopExp::MapShapes(shell, TopAbs_EDGE, edge_index);
  std::vector<std::vector<std::pair<int, int>>> adjacency(sources.size());  // (face, edge key)
  TopTools_IndexedDataMapOfShapeListOfShape edge_faces;
  TopExp::MapShapesAndAncestors(shell, TopAbs_EDGE, TopAbs_FACE, edge_faces);
  for (int i = 1; i <= edge_index.Extent(); ++i) {
    TopoDS_Edge edge = TopoDS::Edge(edge_index(i));
    std::vector<int> connected;
    if (edge_faces.Contains(edge)) {
      for (const auto &f : edge_faces.FindFromKey(edge)) {
        int index = face_index.FindIndex(f) - 1;
        if (index >= 0 && std::find(connected.begin(), connected.end(), index) == connected.end())
          connected.push_back(index);
      }
    }
    if (connected.size() > 2) throw SheetError("unfold doesn't support non-manifold edges");
    if (connected.size() == 2) {
      require_tangent(edge, sources[connected[0]], sources[connected[1]]);
      adjacency[connected[0]].push_back({connected[1], i});
      adjacency[connected[1]].push_back({connected[0], i});
    }
  }

  std::vector<Developed> developments;
  for (const auto &f : sources) developments.push_back(develop_face(f, params, edge_index));

  std::map<int, Developed> placed;
  std::vector<int> order;
  placed[planar] = developments[planar];
  order.push_back(planar);
  std::deque<int> queue{planar};
  while (!queue.empty()) {
    int parent = queue.front();
    queue.pop_front();
    for (auto [child, key] : adjacency[parent]) {
      TopoDS_Edge shared = TopoDS::Edge(edge_index(key));
      if (placed.find(child) == placed.end()) {
        placed[child] = place_adjacent(placed[parent], developments[child], key, shared);
        order.push_back(child);
        queue.push_back(child);
        continue;
      }
      auto parent_points = ordered_points(placed[parent].edges.at(key), shared);
      auto child_points = ordered_points(placed[child].edges.at(key), shared);
      if (parent_points.first.Distance(child_points.first) > k_tolerance ||
          parent_points.second.Distance(child_points.second) > k_tolerance)
        throw SheetError(
            "The sheet contains a cycle that requires a cut before unfolding. Faces that "
            "meet along an edge are sewn together, so walls touching at a corner close one.");
    }
  }
  if (placed.size() != sources.size())
    throw SheetError("The Shell contains disconnected face groups");

  std::vector<TopoDS_Face> flat_faces;
  TopoDS_Shape result;
  if (order.size() == 1) {
    TopoDS_Shell one;
    BRep_Builder builder;
    builder.MakeShell(one);
    builder.Add(one, placed[order[0]].face);
    result = one;
    flat_faces.push_back(placed[order[0]].face);
  } else {
    BRepBuilderAPI_Sewing sewing(k_tolerance);
    for (int key : order) sewing.Add(placed[key].face);
    sewing.Perform();
    result = sewing.SewedShape();
    if (result.IsNull() || result.ShapeType() != TopAbs_SHELL)
      throw SheetError("the faces do not sew into one connected shell");
    for (int key : order) {
      const TopoDS_Face &face = placed[key].face;
      flat_faces.push_back(sewing.IsModified(face) ? TopoDS::Face(sewing.Modified(face)) : face);
    }
  }
  if (!BRepCheck_Analyzer(result).IsValid())
    throw SheetError("Unfolding produced an invalid flat Shell");

  g_buffer.clear();
  std::vector<TopoDS_Shape> parts{result};
  for (size_t i = 0; i < order.size(); ++i) {
    parts.push_back(flat_faces[i]);
    parts.push_back(sources[order[i]]);
    unfolded_face(sources[order[i]], placed[order[i]], params, g_buffer);
  }
  return compound_of(parts);
}

// --- writing a planar strip onto a bend (UVFrame.write_face, affine) ---------

struct Lifted {
  Handle(Geom2d_Curve) curve;
  double first, last;
  bool backwards;
};

// _affine_image of a 2D curve under (x, y) -> (turn * x, y)
Lifted affine_image(const Handle(Geom2d_Curve) & flat, double first, double last, double turn) {
  Handle(Geom2d_Curve) basis = flat;
  if (basis->IsKind(STANDARD_TYPE(Geom2d_TrimmedCurve)))
    basis = Handle(Geom2d_TrimmedCurve)::DownCast(basis)->BasisCurve();
  if (basis->IsKind(STANDARD_TYPE(Geom2d_Line))) {
    Handle(Geom2d_Line) line = Handle(Geom2d_Line)::DownCast(basis);
    gp_Pnt2d p = line->Location();
    gp_Dir2d d = line->Direction();
    gp_Vec2d image(turn * d.X(), d.Y());
    double scale = image.Magnitude();
    Handle(Geom2d_Line) result =
        new Geom2d_Line(gp_Pnt2d(turn * p.X(), p.Y()), gp_Dir2d(image.X(), image.Y()));
    return {result, first * scale, last * scale, false};
  }
  bool is_spline = flat->IsKind(STANDARD_TYPE(Geom2d_BSplineCurve));
  Handle(Geom2d_BSplineCurve) spline = Geom2dConvert::CurveToBSplineCurve(
      is_spline ? flat : new Geom2d_TrimmedCurve(flat, first, last));
  for (int i = 1; i <= spline->NbPoles(); ++i) {
    gp_Pnt2d pole = spline->Pole(i);
    spline->SetPole(i, gp_Pnt2d(turn * pole.X(), pole.Y()));
  }
  // a curve trimmed first is already the span, its range the trimmed one
  // (which a periodic curve shifts by whole periods)
  if (!is_spline) return {spline, spline->FirstParameter(), spline->LastParameter(), false};
  double f = std::max(first, spline->FirstParameter());
  double l = std::min(last, spline->LastParameter());
  return {spline, f, l, false};
}

// _write_edge: a uv-plane curve written onto the surface, an iso-curve built
// exactly; returned running the way the lifted curve runs.
TopoDS_Edge write_edge(const Lifted &lifted, const Handle(Geom_Surface) & surface) {
  std::vector<gp_Pnt2d> points;
  for (int i = 0; i <= 4; ++i)
    points.push_back(lifted.curve->Value(lifted.first + (lifted.last - lifted.first) * i / 4));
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
    TopoDS_Edge edge = BRepBuilderAPI_MakeEdge(iso, low, high).Edge();
    double range_first, range_last;
    BRep_Tool::Range(edge, range_first, range_last);
    double shift = range_first - low;
    Handle(Geom2d_Line) pcurve =
        along_v ? new Geom2d_Line(gp_Pnt2d(u, -shift), gp_Dir2d(0.0, 1.0))
                : new Geom2d_Line(gp_Pnt2d(-shift, v), gp_Dir2d(1.0, 0.0));
    BRep_Builder().UpdateEdge(edge, pcurve, surface, TopLoc_Location(), k_tolerance);
    return start > end ? TopoDS::Edge(edge.Reversed()) : edge;
  }
  TopoDS_Edge edge = BRepBuilderAPI_MakeEdge(lifted.curve, surface, lifted.first, lifted.last).Edge();
  if (!BRepLib::BuildCurves3d(edge, 1e-5, GeomAbs_C1, 14, 0))
    throw SheetError("could not build the 3D curve of a written edge");
  return edge;
}

// The signed area a closed uv-plane loop encloses, walked as given.
double signed_area(const std::vector<Lifted> &loop) {
  std::vector<gp_Pnt2d> points;
  for (const auto &run : loop) {
    for (int i = 0; i < 16; ++i) {
      double s = double(i) / 16;
      if (run.backwards) s = 1.0 - s;
      points.push_back(run.curve->Value(run.first + (run.last - run.first) * s));
    }
  }
  double area = 0;
  for (size_t i = 0; i < points.size(); ++i) {
    const gp_Pnt2d &a = points[i], &b = points[(i + 1) % points.size()];
    area += a.X() * b.Y() - b.X() * a.Y();
  }
  return area / 2;
}

std::vector<Lifted> lift_wire(const TopoDS_Wire &wire, const TopoDS_Face &face, double turn) {
  std::vector<Lifted> out;
  for (BRepTools_WireExplorer ex(wire, face); ex.More(); ex.Next()) {
    TopoDS_Edge edge = ex.Current();
    double first, last;
    Handle(Geom_Curve) curve = BRep_Tool::Curve(edge, first, last);
    if (curve.IsNull()) continue;
    Handle(Geom2d_Curve) flat = GeomAPI::To2d(curve, gp_Pln());
    Lifted lifted = affine_image(flat, first, last, turn);
    lifted.backwards = edge.Orientation() == TopAbs_REVERSED;
    out.push_back(lifted);
  }
  return out;
}

// _oriented(_write_wire(...)): the loop written, running counter-clockwise
// about the surface normal for an outline and clockwise for a hole.
TopoDS_Wire write_wire(const std::vector<Lifted> &loop, const Handle(Geom_Surface) & surface,
                       bool clockwise) {
  BRepBuilderAPI_MakeWire builder;
  for (const auto &run : loop) {
    TopoDS_Edge written = write_edge(run, surface);
    if (run.backwards) written = TopoDS::Edge(written.Reversed());
    builder.Add(written);
  }
  if (!builder.IsDone()) throw SheetError("could not join the written edges into a wire");
  TopoDS_Wire wire = builder.Wire();
  if ((signed_area(loop) < 0) != clockwise) wire = TopoDS::Wire(wire.Reversed());
  return wire;
}

}  // namespace

extern "C" {

// The faces of `parent` that hold `edge` (build123d's
// topo_explore_connected_faces), moved into the edge's frame when the edge is
// a moved copy; a compound, empty when the parent doesn't hold the edge.
void *tp_sheet_connected_faces(const void *edge, const void *parent) {
  return guard("sheet_connected_faces", (void *)nullptr, [&] {
    const TopoDS_Shape &query = S(edge);
    TopTools_IndexedDataMapOfShapeListOfShape map;
    TopExp::MapShapesAndAncestors(S(parent), TopAbs_EDGE, TopAbs_FACE, map);
    int found = 0;
    for (int i = 1; i <= map.Extent() && !found; ++i)
      if (map.FindKey(i).IsSame(query)) found = i;
    for (int i = 1; i <= map.Extent() && !found; ++i)
      if (map.FindKey(i).IsPartner(query)) found = i;
    std::vector<TopoDS_Shape> faces;
    if (found) {
      const TopoDS_Shape &own = map.FindKey(found);
      TopLoc_Location relocation = query.Location().Multiplied(own.Location().Inverted());
      TopTools_IndexedMapOfShape unique;
      for (const auto &f : map.FindFromIndex(found)) unique.Add(f);
      for (int i = 1; i <= unique.Extent(); ++i) faces.push_back(unique(i).Moved(relocation));
    }
    return wrap(compound_of(faces));
  });
}

// _topods_material_side: out[3], the direction into the face across the edge.
int tp_sheet_material_side(const void *face, const void *edge, double *out) {
  return guard("sheet_material_side", 0, [&]() -> int {
    try {
      gp_Vec side = material_side(TopoDS::Face(S(face)), TopoDS::Edge(S(edge)));
      put_xyz(out, side.XYZ());
      return 1;
    } catch (const SheetError &e) {
      g_error = e.what();
      return 0;
    }
  });
}

// TopoDS_Shape::IsPartner: the same kernel shape at any location.
int tp_sheet_is_partner(const void *a, const void *b) {
  return guard("sheet_is_partner", 0, [&] { return S(a).IsPartner(S(b)) ? 1 : 0; });
}

// Surface area integrated to a relative precision `eps` (the tests'
// precise_area): the default integrator loses ~1e-4 on faces bounded by
// B-splines, which rolled bends are.
double tp_sheet_precise_area(const void *s, double eps) {
  return guard("sheet_precise_area", 0.0, [&] {
    GProp_GProps g;
    BRepGProp::SurfaceProperties(S(s), g, eps);
    return g.Mass();
  });
}

// sheet_utils.is_positive_bend
int tp_sheet_is_positive_bend(const void *face) {
  return guard("sheet_is_positive_bend", 0,
               [&] { return is_positive_bend(TopoDS::Face(S(face))) ? 1 : 0; });
}

// _unfold_shell: a compound of the flat shell then (flat face, source face)
// per face; the buffer holds 11 numbers per face (see unfolded_face).
void *tp_sheet_unfold(const void *shell, int has_parameters, double thickness, double k_factor,
                      int surface) {
  return guard("sheet_unfold", (void *)nullptr, [&]() -> void * {
    try {
      Params params;
      params.has = has_parameters != 0;
      params.thickness = thickness;
      params.k_factor = k_factor;
      params.surface = surface;
      return wrap(unfold_shell(S(shell), params));
    } catch (const SheetError &e) {
      g_error = e.what();
      return nullptr;
    }
  });
}

// sheet_utils._uv_topods_face_with_map (Face.uv_face_with_map): a compound of
// the uv face then, per source edge (keyed as the shell's edge index keys
// them, so a seam's two occurrences are one), that edge and its uv edge.
void *tp_sheet_uv_face_with_map(const void *face) {
  return guard("sheet_uv_face_with_map", (void *)nullptr, [&]() -> void * {
    try {
      const TopoDS_Face &source = TopoDS::Face(S(face));
      TopTools_IndexedMapOfShape edge_index;
      TopExp::MapShapes(source, TopAbs_EDGE, edge_index);
      Developed developed = uv_face_with_map(source, edge_index);
      std::vector<TopoDS_Shape> parts{developed.face};
      for (int key : developed.keys) {
        parts.push_back(developed.edges.at(key).source);
        parts.push_back(developed.edges.at(key).developed);
      }
      return wrap(compound_of(parts));
    } catch (const SheetError &e) {
      g_error = e.what();
      return nullptr;
    }
  });
}

// operations_sheet._wrap_strip: a planar strip rolled onto a bend's cylinder.
// frame[9]: the near line's point, across (away from the fixed face), the
// fixed face's normal.
void *tp_sheet_wrap_strip(const void *strip, double *frame, double angle, double radius,
                          double allowance) {
  return guard("sheet_wrap_strip", (void *)nullptr, [&]() -> void * {
    try {
      gp_Pnt near(frame[0], frame[1], frame[2]);
      gp_Vec across(frame[3], frame[4], frame[5]), normal(frame[6], frame[7], frame[8]);
      normal.Normalize();  // the axis is a radius away along it
      double sign = angle > 0 ? 1.0 : -1.0;
      gp_Vec along = across.Crossed(normal) * sign;
      along.Normalize();
      gp_Vec spoke = normal * -sign;
      spoke.Normalize();
      gp_Pnt axis_point = near.Translated(normal * (radius * sign));
      Handle(Geom_Surface) surface =
          new Geom_CylindricalSurface(gp_Ax3(axis_point, gp_Dir(along), gp_Dir(spoke)), radius);
      gp_Ax3 roll(near, gp_Dir(across.Crossed(along)), gp_Dir(across));
      gp_Trsf to_local;
      to_local.SetTransformation(roll);
      TopoDS_Face flat =
          TopoDS::Face(BRepBuilderAPI_Transform(S(strip), to_local, true).Shape());
      double turn = std::abs(angle) * k_deg / allowance;
      TopoDS_Wire outer = BRepTools::OuterWire(flat);
      TopoDS_Wire written = write_wire(lift_wire(outer, flat, turn), surface, false);
      BRepBuilderAPI_MakeFace maker(surface, written, true);
      for (const auto &w : unique_entities(flat, TopAbs_WIRE)) {
        if (w.IsSame(outer)) continue;
        maker.Add(write_wire(lift_wire(TopoDS::Wire(w), flat, turn), surface, true));
      }
      if (!maker.IsDone()) throw SheetError("could not build the written face");
      return wrap(maker.Face());
    } catch (const SheetError &e) {
      g_error = e.what();
      return nullptr;
    }
  });
}

}  // extern "C"
