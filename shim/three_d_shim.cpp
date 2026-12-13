// build123d's shape-level operations (intersect, split, section, transform),
// Mixin3D and Solid operations (offset, hollow, draft, tapered and twisted
// extrusions, multi-section sweeps, ...), and Compound and Vertex extras
// (shape_core, three_d, composite, zero_d, utils).
#include "occt_util.hpp"
#include "history.hpp"
#include "topo_api.h"

#include <array>
#include <map>
#include <BRepAlgoAPI_Section.hxx>
#include <BRepAlgoAPI_Splitter.hxx>
#include <BRepBuilderAPI_Copy.hxx>
#include <BRepBuilderAPI_GTransform.hxx>
#include <BRepBuilderAPI_MakeSolid.hxx>
#include <BRepBuilderAPI_Sewing.hxx>
#include <BRepClass3d_SolidClassifier.hxx>
#include <BRepFeat_MakeDPrism.hxx>
#include <BRepIntCurveSurface_Inter.hxx>
#include <BRepOffsetAPI_DraftAngle.hxx>
#include <BRepOffsetAPI_MakeOffset.hxx>
#include <BRepOffsetAPI_MakeThickSolid.hxx>
#include <BRepOffset_MakeOffset.hxx>
#include <BRepPrimAPI_MakeHalfSpace.hxx>
#include <BRep_Builder.hxx>
#include <GeomAPI_ProjectPointOnSurf.hxx>
#include <GeomAbs_JoinType.hxx>
#include <ShapeAnalysis_FreeBounds.hxx>
#include <ShapeAnalysis_Shell.hxx>
#include <ShapeFix_Solid.hxx>
#include <TopTools_HSequenceOfShape.hxx>
#include <TopoDS_Shell.hxx>
#include <TopoDS_Solid.hxx>
#include <gce_MakeLin.hxx>
#include <gp_GTrsf.hxx>
#include <gp_Lin.hxx>

using namespace shim;

namespace {

constexpr double k_tolerance = 1e-6;  // build123d's TOLERANCE

// build123d's get_top_level_topods_shapes: the non-compound shapes, looking
// through nested compounds (in the same, stack, order).
std::vector<TopoDS_Shape> top_level(const TopoDS_Shape &shape) {
  std::vector<TopoDS_Shape> out;
  std::vector<TopoDS_Shape> stack{shape};
  while (!stack.empty()) {
    TopoDS_Shape current = stack.back();
    stack.pop_back();
    if (current.ShapeType() == TopAbs_COMPOUND) {
      for (TopoDS_Iterator it(current); it.More(); it.Next()) {
        if (it.Value().ShapeType() == TopAbs_COMPOUND)
          stack.push_back(it.Value());
        else
          out.push_back(it.Value());
      }
    } else {
      out.push_back(current);
    }
  }
  return out;
}

// build123d's unwrap_topods_compound.
TopoDS_Shape unwrap(const TopoDS_Shape &shape, bool fully) {
  if (shape.ShapeType() != TopAbs_COMPOUND || shape.NbChildren() != 1) return shape;
  TopoDS_Iterator it(shape);
  TopoDS_Shape single = it.Value();
  if (single.ShapeType() == TopAbs_COMPOUND) return unwrap(single, fully);
  return fully ? single : shape;
}

std::vector<TopoDS_Shape> shapes_of(const void *const *items, int n) {
  std::vector<TopoDS_Shape> out;
  for (int i = 0; i < n; ++i) out.push_back(S(items[i]));
  return out;
}

TopTools_ListOfShape list_from(const std::vector<TopoDS_Shape> &shapes) {
  TopTools_ListOfShape out;
  for (const auto &s : shapes) out.Append(s);
  return out;
}

// build123d's Shape.shape_properties_LUT centre of mass.
gp_Pnt mass_center(const TopoDS_Shape &s) {
  GProp_GProps g;
  switch (s.ShapeType()) {
    case TopAbs_EDGE: case TopAbs_WIRE: BRepGProp::LinearProperties(s, g); break;
    case TopAbs_FACE: case TopAbs_SHELL: BRepGProp::SurfaceProperties(s, g); break;
    default: BRepGProp::VolumeProperties(s, g); break;
  }
  return g.CentreOfMass();
}

// The point and (unnormalised) normal at the middle of a face's UV bounds.
void face_mid_normal(const TopoDS_Face &face, gp_Pnt &point, gp_Vec &normal) {
  double u0, u1, v0, v1;
  BRepTools::UVBounds(face, u0, u1, v0, v1);
  BRepGProp_Face(face).Normal((u0 + u1) / 2, (v0 + v1) / 2, point, normal);
}

GeomAbs_JoinType join_of(int kind) {
  switch (kind) {
    case 1: return GeomAbs_Intersection;
    case 2: return GeomAbs_Tangent;
    default: return GeomAbs_Arc;
  }
}

// build123d's _forward_solid: the same solid with FORWARD flags on itself and
// its shells.
TopoDS_Shape forward_solid(const TopoDS_Shape &solid) {
  bool all_forward = solid.Orientation() == TopAbs_FORWARD;
  for (TopoDS_Iterator shells(solid, true, true); shells.More(); shells.Next())
    if (shells.Value().Orientation() != TopAbs_FORWARD) all_forward = false;
  if (all_forward) return solid;
  BRep_Builder builder;
  TopoDS_Solid forward;
  builder.MakeSolid(forward);
  for (TopoDS_Iterator shells(solid, true, true); shells.More(); shells.Next()) {
    TopoDS_Shell shell;
    builder.MakeShell(shell);
    for (TopoDS_Iterator faces(shells.Value(), true, true); faces.More(); faces.Next())
      builder.Add(shell, faces.Value());
    builder.Add(forward, shell);
  }
  return forward;
}

bool has_degenerate_edge(const TopoDS_Shape &s) {
  for (TopExp_Explorer ex(s, TopAbs_EDGE); ex.More(); ex.Next())
    if (BRep_Tool::Degenerated(TopoDS::Edge(ex.Current()))) return true;
  return false;
}

double volume_of(const TopoDS_Shape &s) {
  GProp_GProps g;
  BRepGProp::VolumeProperties(s, g);
  return g.Mass();
}

bool valid(const TopoDS_Shape &s) {
  BRepCheck_Analyzer check(s);
  return check.IsValid();
}

// Edge.make_helix on a cylinder (as tp_make_helix with angle 0).
TopoDS_Edge helix(double pitch, double height, double radius, const gp_Pnt &center,
                  const gp_Dir &normal) {
  gp_Ax3 frame(center, normal);
  Handle(Geom_Surface) surface = new Geom_CylindricalSurface(frame, radius);
  gp_Vec2d dir(2 * M_PI, pitch);
  dir.Normalize();
  double length = height / dir.Y();
  Handle(Geom2d_Line) line = new Geom2d_Line(gp_Pnt2d(0, 0), gp_Dir2d(dir.X(), dir.Y()));
  Handle(Geom2d_TrimmedCurve) curve = new Geom2d_TrimmedCurve(line, 0, length, true, true);
  TopoDS_Edge edge = BRepBuilderAPI_MakeEdge(curve, surface).Edge();
  BRepLib::BuildCurves3d(edge, 1e-9, GeomAbs_C1, 14, 2000);
  return edge;
}

// Edges of a wire in connection order.
std::vector<TopoDS_Edge> wire_edges(const TopoDS_Wire &wire) {
  std::vector<TopoDS_Edge> out;
  for (BRepTools_WireExplorer ex(wire); ex.More(); ex.Next()) out.push_back(ex.Current());
  return out;
}

// The outer wire then the holes of a face.
std::vector<TopoDS_Wire> profile_wires(const TopoDS_Face &face) {
  TopoDS_Wire outer = BRepTools::OuterWire(face);
  std::vector<TopoDS_Wire> out{outer};
  for (TopExp_Explorer ex(face, TopAbs_WIRE); ex.More(); ex.Next())
    if (!ex.Current().IsSame(outer)) out.push_back(TopoDS::Wire(ex.Current()));
  return out;
}

// A sweep builder's mode, as tp_sweep and build123d's _set_sweep_mode: frame
// 0 corrected, 1 fixed, 2 frenet, 3 facing normal (direction = path start,
// normal), 4 binormal (direction[3..5]), 5 guide. Returns whether a section
// is to be turned to face the normal.
bool set_mode(BRepOffsetAPI_MakePipeShell &builder, int frame, const double *direction,
              const TopoDS_Shape *guide) {
  switch (frame) {
    case 1: builder.SetMode(gp_Ax2()); return false;
    case 2: builder.SetMode(true); return false;
    case 3: {
      gp_Ax2 cs;
      cs.SetLocation(pnt_at(direction));
      cs.SetDirection(gp_Dir(direction[3], direction[4], direction[5]));
      builder.SetMode(cs);
      return true;
    }
    case 4: builder.SetMode(gp_Dir(direction[3], direction[4], direction[5])); return false;
    case 5: {
      if (guide == nullptr) throw Standard_Failure("sweep: guide mode needs a guide");
      BRepBuilderAPI_MakeWire guide_wire;
      for (TopExp_Explorer ex(*guide, TopAbs_EDGE); ex.More(); ex.Next())
        guide_wire.Add(TopoDS::Edge(ex.Current()));
      builder.SetMode(guide_wire.Wire(), true);
      return false;
    }
    default: builder.SetMode(false); return false;
  }
}

// A wire offset within the plane of a face (build123d's Wire.offset_2d with
// Kind.INTERSECTION), working round the single edge bug as build123d does.
TopoDS_Wire offset_wire(const TopoDS_Wire &wire, double distance) {
  std::vector<TopoDS_Edge> edges = wire_edges(wire);
  TopoDS_Wire source = wire;
  if (edges.size() == 1) {
    BRepAdaptor_Curve curve(edges[0]);
    double u0 = curve.FirstParameter(), u1 = curve.LastParameter();
    double um = (u0 + u1) / 2;
    Handle(Geom_Curve) c = BRep_Tool::Curve(edges[0], u0, u1);
    BRepBuilderAPI_MakeWire halves;
    halves.Add(BRepBuilderAPI_MakeEdge(c, u0, um).Edge());
    halves.Add(BRepBuilderAPI_MakeEdge(c, um, u1).Edge());
    source = halves.Wire();
  }
  BRepOffsetAPI_MakeOffset builder;
  builder.Init(GeomAbs_Intersection);
  builder.AddWire(source);
  builder.Perform(distance);
  if (!builder.IsDone()) throw Standard_Failure("2D offset failed");
  TopoDS_Shape result = unwrap(builder.Shape(), true);
  if (result.ShapeType() != TopAbs_WIRE) throw Standard_Failure("Unexpected result type");
  return TopoDS::Wire(result);
}

// 3D convex hull of points (incremental): triangles as point indices, wound
// outwards.
std::vector<std::array<int, 3>> convex_hull(const std::vector<gp_Pnt> &p) {
  int n = (int)p.size();
  if (n < 4) throw Standard_Failure("a convex hull needs at least 4 points");
  double scale = 0.0;
  for (const auto &q : p) scale = std::max(scale, q.Distance(p[0]));
  double eps = 1e-9 * std::max(scale, 1.0);
  int i0 = 0, i1 = -1, i2 = -1, i3 = -1;
  double best = 0;
  for (int i = 0; i < n; ++i)
    if (p[i].Distance(p[i0]) > best) best = p[i].Distance(p[i0]), i1 = i;
  if (i1 < 0 || best < eps) throw Standard_Failure("the points are coincident");
  gp_Vec d01(p[i0], p[i1]);
  best = 0;
  for (int i = 0; i < n; ++i) {
    double dist = d01.Crossed(gp_Vec(p[i0], p[i])).Magnitude() / d01.Magnitude();
    if (dist > best) best = dist, i2 = i;
  }
  if (i2 < 0 || best < eps) throw Standard_Failure("the points are collinear");
  gp_Vec normal = d01.Crossed(gp_Vec(p[i0], p[i2]));
  normal.Normalize();
  best = 0;
  for (int i = 0; i < n; ++i) {
    double dist = std::abs(normal.Dot(gp_Vec(p[i0], p[i])));
    if (dist > best) best = dist, i3 = i;
  }
  if (i3 < 0 || best < eps) throw Standard_Failure("the points are coplanar");

  struct Tri {
    int v[3];
    gp_Vec n;
    bool alive;
  };
  gp_XYZ inside = (p[i0].XYZ() + p[i1].XYZ() + p[i2].XYZ() + p[i3].XYZ()) / 4.0;
  std::vector<Tri> tris;
  auto add = [&](int a, int b, int c) {
    gp_Vec nn = gp_Vec(p[a], p[b]).Crossed(gp_Vec(p[a], p[c]));
    if (nn.Dot(gp_Vec(gp_Pnt(inside), p[a])) < 0) {
      std::swap(b, c);
      nn.Reverse();
    }
    double mag = nn.Magnitude();
    if (mag > 0) nn /= mag;
    tris.push_back({{a, b, c}, nn, true});
  };
  add(i0, i1, i2);
  add(i0, i1, i3);
  add(i0, i2, i3);
  add(i1, i2, i3);
  for (int i = 0; i < n; ++i) {
    if (i == i0 || i == i1 || i == i2 || i == i3) continue;
    std::vector<size_t> visible;
    for (size_t t = 0; t < tris.size(); ++t)
      if (tris[t].alive && tris[t].n.Dot(gp_Vec(p[tris[t].v[0]], p[i])) > eps)
        visible.push_back(t);
    if (visible.empty()) continue;
    std::map<std::pair<int, int>, int> edges;
    for (size_t t : visible)
      for (int k = 0; k < 3; ++k) edges[{tris[t].v[k], tris[t].v[(k + 1) % 3]}] += 1;
    for (size_t t : visible) tris[t].alive = false;
    for (const auto &e : edges) {
      if (edges.count({e.first.second, e.first.first})) continue;  // interior edge
      int a = e.first.first, b = e.first.second;
      gp_Vec nn = gp_Vec(p[a], p[b]).Crossed(gp_Vec(p[a], p[i]));
      double mag = nn.Magnitude();
      if (mag > 0) nn /= mag;
      tris.push_back({{a, b, i}, nn, true});
    }
  }
  std::vector<std::array<int, 3>> out;
  for (const auto &t : tris)
    if (t.alive) out.push_back({t.v[0], t.v[1], t.v[2]});
  return out;
}

}  // namespace

extern "C" {

// --- booleans, sections and intersections ------------------------------------

// BRepAlgoAPI_Section given as the operation of build123d's _bool_op.
void *tp_section_op(const void *const *args, int args_count, const void *const *tools,
                    int tools_count) {
  return guard("section", (void *)nullptr, [&] {
    BRepAlgoAPI_Section section;
    section.SetArguments(list_of(args, args_count));
    section.SetTools(list_of(tools, tools_count));
    section.SetRunParallel(k_parallel);
    section.Build();
    return wrap(section.Shape());
  });
}

// build123d's Shape._ocp_section: approximated, with pcurves on both shapes.
void *tp_ocp_section(const void *a, const void *b) {
  return guard("section", (void *)nullptr, [&] {
    BRepAlgoAPI_Section section(S(a), S(b), false);
    section.SetRunParallel(k_parallel);
    section.Approximation(true);
    section.ComputePCurveOn1(true);
    section.ComputePCurveOn2(true);
    section.Build();
    return wrap(section.Shape());
  });
}

// build123d's Face(Plane): an unbounded planar face.
void *tp_infinite_face(double *ax2) {
  return guard("infinite_face", (void *)nullptr, [&] {
    return wrap(BRepBuilderAPI_MakeFace(gp_Pln(gp_Ax3(ax2_from(ax2)))).Face());
  });
}

// The faces of `s` a line along `axis` passes through (BRepIntCurveSurface_Inter),
// in the order met. buffer: per hit the point, the face normal there and the
// distance along the axis.
void *tp_line_hits(const void *s, double *axis, double tol) {
  return guard("line_hits", (void *)nullptr, [&] {
    gp_Ax1 ax(pnt_at(axis), gp_Dir(axis[3], axis[4], axis[5]));
    gp_Lin line = gce_MakeLin(ax).Value();
    BRepIntCurveSurface_Inter hits;
    hits.Init(S(s), line, tol);
    std::vector<TopoDS_Shape> faces;
    g_buffer.clear();
    for (; hits.More(); hits.Next()) {
      gp_Pnt p = hits.Pnt();
      TopoDS_Face face = hits.Face();
      faces.push_back(face);
      // build123d's _topods_face_normal_at
      Handle(Geom_Surface) surface = BRep_Tool::Surface(face);
      GeomAPI_ProjectPointOnSurf projector(p, surface);
      double u, v;
      projector.LowerDistanceParameters(u, v);
      gp_Pnt on;
      gp_Vec normal;
      BRepGProp_Face(face).Normal(u, v, on, normal);
      if (normal.Magnitude() > 0) normal.Normalize();
      double along = gp_Vec(ax.Location(), p).Dot(gp_Vec(ax.Direction()));
      g_buffer.insert(g_buffer.end(), {p.X(), p.Y(), p.Z(), normal.X(), normal.Y(),
                                       normal.Z(), along, ax.Location().SquareDistance(p)});
    }
    return wrap(compound_of(faces));
  });
}

// BRepExtrema_DistShapeShape solutions. buffer: value, count, then per
// solution the point on a and the point on b. Returns the buffer length.
int tp_extrema(const void *a, const void *b, double deflection) {
  return guard("extrema", -1, [&] {
    BRepExtrema_DistShapeShape extrema;
    if (deflection > 0) extrema.SetDeflection(deflection);
    extrema.LoadS1(S(a));
    extrema.LoadS2(S(b));
    extrema.Perform();
    g_buffer.clear();
    if (!extrema.IsDone()) {
      g_buffer.insert(g_buffer.end(), {-1.0, 0.0});
      return (int)g_buffer.size();
    }
    g_buffer.insert(g_buffer.end(), {extrema.Value(), (double)extrema.NbSolution()});
    for (int i = 1; i <= extrema.NbSolution(); ++i) {
      gp_Pnt p1 = extrema.PointOnShape1(i), p2 = extrema.PointOnShape2(i);
      g_buffer.insert(g_buffer.end(), {p1.X(), p1.Y(), p1.Z(), p2.X(), p2.Y(), p2.Z()});
    }
    return (int)g_buffer.size();
  });
}

// The point and normal (BRepGProp_Face, not normalised) at normalised (u, v).
void tp_face_point_normal(const void *f, double u, double v, double *out) {
  guard("face_point_normal", 0, [&] {
    const TopoDS_Face &face = TopoDS::Face(S(f));
    double u0, u1, v0, v1;
    BRepTools::UVBounds(face, u0, u1, v0, v1);
    gp_Pnt p;
    gp_Vec n;
    BRepGProp_Face(face).Normal(u0 + u * (u1 - u0), v0 + v * (v1 - v0), p, n);
    put_xyz(out, p.XYZ());
    put_xyz(out + 3, n.XYZ());
    return 0;
  });
}

// Edge.geom_equal, by curve type, ends and points sampled along the edges.
int tp_edge_geom_equal(const void *a, const void *b, double tol) {
  return guard("geom_equal", 0, [&] {
    BRepAdaptor_Curve c1(TopoDS::Edge(S(a))), c2(TopoDS::Edge(S(b)));
    if (c1.GetType() != c2.GetType()) return 0;
    auto at = [](const BRepAdaptor_Curve &c, const TopoDS_Shape &e, double t) {
      double u0 = c.FirstParameter(), u1 = c.LastParameter();
      if (e.Orientation() == TopAbs_REVERSED) t = 1.0 - t;
      return c.Value(u0 + t * (u1 - u0));
    };
    for (double t : {0.0, 0.25, 0.5, 0.75, 1.0})
      if (at(c1, S(a), t).Distance(at(c2, S(b), t)) > tol) return 0;
    return 1;
  });
}

// --- split ---------------------------------------------------------------------

// build123d's Shape.split. Each plane is 14 values: gp_Ax2 (9), bounded flag,
// u_min, u_max, v_min, v_max. keep_all: a compound of the pieces; otherwise a
// compound of two compounds, the pieces above the (single) tool and those
// below, a wire's edges and a shell's faces reassembled per side.
void *tp_split(const void *s, const void *const *tools, int tools_count, double *planes,
               int plane_count, int keep_all) {
  return guard("split", (void *)nullptr, [&]() -> void * {
    const TopoDS_Shape &shape = S(s);
    std::vector<TopoDS_Shape> tool_shapes;
    for (int i = 0; i < plane_count; ++i) {
      const double *p = planes + 14 * i;
      gp_Pln pln(gp_Ax3(ax2_from(p)));
      if (p[9] != 0.0)
        tool_shapes.push_back(BRepBuilderAPI_MakeFace(pln, p[10], p[11], p[12], p[13]).Face());
      else
        tool_shapes.push_back(BRepBuilderAPI_MakeFace(pln).Face());
    }
    for (int i = 0; i < tools_count; ++i) tool_shapes.push_back(S(tools[i]));
    BRepAlgoAPI_Splitter splitter;
    TopTools_ListOfShape arguments;
    arguments.Append(shape);
    splitter.SetArguments(arguments);
    splitter.SetTools(list_from(tool_shapes));
    splitter.Build();
    record_history(splitter.History());  // ShapeHistory.from_boolean
    TopoDS_Shape result = splitter.Shape();
    if (result.ShapeType() == TopAbs_COMPOUND) result = unwrap(result, true);
    if (keep_all) return wrap(compound_of(top_level(result)));

    // the pieces to classify: a wire's edges, a shell's faces, else top level
    std::vector<TopoDS_Shape> parts;
    switch (shape.ShapeType()) {
      case TopAbs_WIRE: parts = unique_entities(result, TopAbs_EDGE); break;
      case TopAbs_SHELL: parts = unique_entities(result, TopAbs_FACE); break;
      default: parts = top_level(result); break;
    }
    bool by_plane = plane_count == 1;
    gp_Ax3 frame;
    TopoDS_Shape tool_solid;
    if (by_plane) {
      frame = gp_Ax3(ax2_from(planes));
    } else {
      if (tool_shapes.empty()) throw Standard_Failure("Can't split without a tool");
      const TopoDS_Shape &trim_tool = tool_shapes[0];
      TopoDS_Face tool_face;
      if (trim_tool.ShapeType() == TopAbs_SHELL) {
        TopExp_Explorer faces(trim_tool, TopAbs_FACE);
        if (!faces.More()) throw Standard_Failure("the splitting shell has no face");
        tool_face = TopoDS::Face(faces.Current());
      } else {
        tool_face = TopoDS::Face(trim_tool);
      }
      gp_Pnt surface_point;
      gp_Vec normal;
      face_mid_normal(tool_face, surface_point, normal);
      normal.Normalize();
      gp_Pnt ref = surface_point.Translated(normal);
      if (trim_tool.ShapeType() == TopAbs_SHELL)
        tool_solid = BRepPrimAPI_MakeHalfSpace(TopoDS::Shell(trim_tool), ref).Solid();
      else
        tool_solid = BRepPrimAPI_MakeHalfSpace(TopoDS::Face(trim_tool), ref).Solid();
    }
    std::vector<TopoDS_Shape> tops, bottoms;
    for (const auto &part : parts) {
      bool is_up;
      if (by_plane) {
        gp_Vec from_origin(frame.Location(), mass_center(part));
        is_up = from_origin.Dot(gp_Vec(frame.Direction())) >= 0;
      } else {
        BRepAlgoAPI_Common common;
        TopTools_ListOfShape a, t;
        a.Append(part);
        t.Append(tool_solid);
        common.SetArguments(a);
        common.SetTools(t);
        common.SetRunParallel(k_parallel);
        common.Build();
        GProp_GProps g;
        BRepGProp::LinearProperties(unwrap(common.Shape(), true), g);
        is_up = g.Mass() >= k_tolerance;
      }
      (is_up ? tops : bottoms).push_back(part);
    }
    // build123d's _split_side
    auto side = [&](const std::vector<TopoDS_Shape> &pieces) -> std::vector<TopoDS_Shape> {
      if (pieces.empty()) return pieces;
      if (shape.ShapeType() == TopAbs_WIRE) {
        Handle(TopTools_HSequenceOfShape) edges = new TopTools_HSequenceOfShape;
        for (const auto &e : pieces) edges->Append(e);
        Handle(TopTools_HSequenceOfShape) wires;
        ShapeAnalysis_FreeBounds::ConnectEdgesToWires(edges, 1e-9, false, wires);
        std::vector<TopoDS_Shape> out;
        for (int i = 1; i <= wires->Length(); ++i) out.push_back(wires->Value(i));
        return out;
      }
      if (shape.ShapeType() == TopAbs_SHELL) {
        TopoDS_Shape sewn;
        if (pieces.size() == 1) {
          sewn = pieces[0];
        } else {
          BRepBuilderAPI_Sewing sewing(k_tolerance);
          for (const auto &f : pieces) sewing.Add(f);
          sewing.Perform();
          sewn = sewing.SewedShape();
        }
        std::vector<TopoDS_Shape> out;
        BRep_Builder builder;
        for (const auto &group : top_level(sewn)) {
          if (group.ShapeType() == TopAbs_FACE) {
            TopoDS_Shell shell;
            builder.MakeShell(shell);
            builder.Add(shell, group);
            out.push_back(shell);
          } else {
            out.push_back(group);
          }
        }
        return out;
      }
      return pieces;
    };
    return wrap(compound_of({compound_of(side(tops)), compound_of(side(bottoms))}));
  });
}

// --- Mixin3D -------------------------------------------------------------------

// Mixin3D.is_inside: in the solid, or on one of its faces.
int tp_is_inside(const void *s, double *point, double tolerance) {
  return guard("is_inside", 0, [&] {
    BRepClass3d_SolidClassifier classifier(S(s));
    classifier.Perform(pnt_at(point), tolerance);
    return (classifier.State() == TopAbs_IN || classifier.IsOnAFace()) ? 1 : 0;
  });
}

// Mixin3D.offset_3d. kind: 0 arc, 1 intersection, 2 tangent.
void *tp_offset_3d(const void *s, const void *const *openings, int openings_count,
                   double thickness, double tolerance, int kind) {
  return guard("offset_3d", (void *)nullptr, [&]() -> void * {
    BRepOffsetAPI_MakeThickSolid builder;
    builder.MakeThickSolidByJoin(S(s), list_of(openings, openings_count), thickness, tolerance,
                                 BRepOffset_Skin, true, false, join_of(kind), true);
    builder.Build();
    TopoDS_Shape result;
    try {
      result = builder.Shape();
    } catch (...) {
      result.Nullify();
    }
    if (result.IsNull()) {
      g_error = "offset Error, an alternative kind may resolve this error";
      return nullptr;
    }
    if (result.ShapeType() == TopAbs_SOLID) result = forward_solid(result);
    if (volume_of(result) < 0) result.Reverse();
    return wrap(result);
  });
}

// Mixin3D.hollow: with no faces removed, the solid between the offset shell
// and the original one.
void *tp_hollow(const void *s, const void *const *faces, int faces_count, double thickness,
                double tolerance, int kind) {
  return guard("hollow", (void *)nullptr, [&]() -> void * {
    BRepOffsetAPI_MakeThickSolid builder;
    builder.MakeThickSolidByJoin(S(s), list_of(faces, faces_count), thickness, tolerance,
                                 BRepOffset_Skin, true, false, join_of(kind));
    builder.Build();
    TopoDS_Shape result;
    try {
      result = builder.Shape();
    } catch (...) {
      result.Nullify();
    }
    if (result.IsNull()) {
      g_error = "hollow Error, an alternative kind may resolve this error";
      return nullptr;
    }
    if (faces_count > 0) return wrap(result);
    auto first_shell = [](const TopoDS_Shape &shape) {
      std::vector<TopoDS_Shape> shells = unique_entities(shape, TopAbs_SHELL);
      if (shells.empty()) throw Standard_Failure("hollow: no shell");
      return TopoDS::Shell(shells[0]);
    };
    TopoDS_Shell shell1 = first_shell(result), shell2 = first_shell(S(s));
    BRepBuilderAPI_MakeSolid solid =
        thickness > 0 ? BRepBuilderAPI_MakeSolid(shell1, shell2)
                      : BRepBuilderAPI_MakeSolid(shell2, shell1);
    return wrap(solid.Shape());
  });
}

// Mixin3D.dprism with one profile face. mode: 0 through all, 1 depth,
// 2 up to `until`; `basis` holds the sketch face or nothing.
void *tp_dprism(const void *s, const void *profile, const void *const *basis, int basis_count,
                double taper, int additive, int mode, double depth, const void *const *until,
                int until_count) {
  return guard("dprism", (void *)nullptr, [&] {
    TopoDS_Face sketch = basis_count > 0 ? TopoDS::Face(S(basis[0])) : TopoDS_Face();
    BRepFeat_MakeDPrism feat(S(s), TopoDS::Face(S(profile)), sketch, taper * k_deg, additive,
                             false);
    if (mode == 2 && until_count > 0)
      feat.Perform(S(until[0]));
    else if (mode == 1)
      feat.Perform(depth);
    else
      feat.PerformThruAll();
    return wrap(feat.Shape());
  });
}

// --- Solid -----------------------------------------------------------------------

// Solid.thicken of a face or shell.
void *tp_thicken(const void *s, double depth) {
  return guard("thicken", (void *)nullptr, [&]() -> void * {
    BRepOffset_MakeOffset builder;
    builder.Initialize(S(s), depth, 1.0e-5, BRepOffset_Skin, true, false, GeomAbs_Intersection,
                       true, true);
    builder.MakeOffsetShape();
    TopoDS_Shape result;
    try {
      result = builder.Shape();
    } catch (...) {
      result.Nullify();
    }
    if (result.IsNull()) {
      g_error = "Error applying thicken to given surface";
      return nullptr;
    }
    return wrap(result);
  });
}

// Solid.draft. plane[6]: neutral plane origin and normal. On failure the
// buffer holds the index of the face that could not be added, or -1.
void *tp_draft(const void *s, const void *const *faces, int faces_count, double *plane,
               double angle) {
  return guard("draft", (void *)nullptr, [&]() -> void * {
    g_buffer.assign(1, -1.0);  // read back on any failure, even one that throws
    gp_Dir dir(plane[3], plane[4], plane[5]);
    gp_Pln neutral(pnt_at(plane), dir);
    BRepOffsetAPI_DraftAngle builder(S(s));
    for (int i = 0; i < faces_count; ++i) {
      builder.Add(TopoDS::Face(S(faces[i])), dir, angle * k_deg, neutral, true);
      if (!builder.AddDone()) {
        g_buffer.assign(1, (double)i);
        g_error = "Draft could not be added to a face.";
        return nullptr;
      }
    }
    try {
      builder.Build();
      if (!builder.IsDone()) throw Standard_Failure("not done");
      return wrap(builder.Shape());
    } catch (...) {
      g_buffer.assign(1, -1.0);
      g_error = "Draft build failed on the given solid.";
      return nullptr;
    }
  });
}

// The draft path of Solid.extrude_taper: the profile extruded and its sides
// drafted. Null with no error when the draft does not apply or fails.
void *tp_taper_draft(const void *profile, double *direction, double taper, int flip_inner) {
  return guard("extrude_taper", (void *)nullptr, [&]() -> void * {
    const TopoDS_Face &face = TopoDS::Face(S(profile));
    gp_Vec dir_vec(direction[0], direction[1], direction[2]);
    gp_Dir pull(dir_vec);
    BRepPrimAPI_MakePrism prism_builder(face, dir_vec);
    TopoDS_Shape prism = prism_builder.Shape();
    std::vector<std::pair<TopoDS_Face, double>> sides;
    std::vector<TopoDS_Wire> wires = profile_wires(face);
    for (size_t i = 0; i < wires.size(); ++i) {
      double angle = (i > 0 && !flip_inner) ? -taper : taper;
      for (TopExp_Explorer ex(wires[i], TopAbs_EDGE); ex.More(); ex.Next())
        for (TopTools_ListIteratorOfListOfShape it(prism_builder.Generated(ex.Current()));
             it.More(); it.Next())
          sides.push_back({TopoDS::Face(it.Value()), angle});
    }
    gp_Pnt mid;
    gp_Vec normal;
    face_mid_normal(face, mid, normal);
    normal.Normalize();
    bool along_normal = std::abs(gp_Vec(pull).Dot(normal)) > 1 - k_tolerance;
    for (const auto &side : sides) {
      GeomAbs_SurfaceType t = BRepAdaptor_Surface(side.first).GetType();
      if (t != GeomAbs_Plane && t != GeomAbs_Cylinder && t != GeomAbs_Cone) along_normal = false;
    }
    if (!along_normal) return nullptr;
    GProp_GProps g;
    BRepGProp::SurfaceProperties(face, g);
    gp_Pln neutral(g.CentreOfMass(), pull);
    try {
      BRepOffsetAPI_DraftAngle draft(prism);
      for (const auto &side : sides) {
        draft.Add(side.first, pull, side.second * k_deg, neutral, true);
        if (!draft.AddDone()) return nullptr;
      }
      draft.Build();
      if (!draft.IsDone()) return nullptr;
      TopoDS_Shape result = draft.Shape();
      if (result.ShapeType() != TopAbs_SOLID || !valid(result)) return nullptr;
      return wrap(result);
    } catch (...) {
      g_error.clear();
      return nullptr;
    }
  });
}

// The loft path of Solid.extrude_taper: each wire lofted to its offset moved
// along the direction; a compound of the lofts, the outer one first.
void *tp_taper_loft(const void *profile, double *direction, double taper, int flip_inner) {
  return guard("extrude_taper", (void *)nullptr, [&]() -> void * {
    const TopoDS_Face &face = TopoDS::Face(S(profile));
    gp_Vec dir_vec(direction[0], direction[1], direction[2]);
    double offset_amount = -dir_vec.Magnitude() * std::tan(taper * k_deg);
    std::vector<TopoDS_Wire> wires = profile_wires(face);
    gp_Trsf shift;
    shift.SetTranslation(dir_vec);
    std::vector<TopoDS_Shape> solids;
    for (size_t i = 0; i < wires.size(); ++i) {
      double flip = (i > 0 && flip_inner) ? -1.0 : 1.0;
      TopoDS_Wire tapered = offset_wire(wires[i], flip * offset_amount);
      tapered.Move(TopLoc_Location(shift));
      BRepOffsetAPI_ThruSections loft(true, false);
      loft.AddWire(wires[i]);
      loft.AddWire(tapered);
      loft.Build();
      if (!loft.IsDone()) throw Standard_Failure("loft failed");
      solids.push_back(loft.Shape());
    }
    return wrap(compound_of(solids));
  });
}

// The normal of a face at the point of its surface nearest `point`
// (build123d's _topods_face_normal_at), normalised.
void tp_face_normal_at(const void *f, double *point, double *out) {
  guard("normal_at", 0, [&] {
    const TopoDS_Face &face = TopoDS::Face(S(f));
    GeomAPI_ProjectPointOnSurf projector(pnt_at(point), BRep_Tool::Surface(face));
    double u, v;
    projector.LowerDistanceParameters(u, v);
    gp_Pnt on;
    gp_Vec normal;
    BRepGProp_Face(face).Normal(u, v, on, normal);
    if (normal.Magnitude() > 0) normal.Normalize();
    put_xyz(out, normal.XYZ());
    return 0;
  });
}

// Solid.extrude_linear_with_rotation: each wire swept along a straight spine
// with a helix as the auxiliary spine; the holes cut from the outer sweep.
// axis[6]: center, normal.
void *tp_twist_extrude(const void *outer, const void *const *inners, int inners_count,
                       double *axis, double angle, double tolerance) {
  return guard("extrude_linear_with_rotation", (void *)nullptr, [&]() -> void * {
    if (angle == 0.0) {  // build123d divides by it for the helix's pitch
      g_error = "float division by zero";
      return nullptr;
    }
    gp_Pnt center = pnt_at(axis);
    gp_Vec normal(axis[3], axis[4], axis[5]);
    TopoDS_Wire spine =
        BRepBuilderAPI_MakeWire(
            BRepBuilderAPI_MakeEdge(center, center.Translated(normal)).Edge())
            .Wire();
    double pitch = 360.0 / angle * normal.Magnitude();
    TopoDS_Wire aux =
        BRepBuilderAPI_MakeWire(helix(pitch, normal.Magnitude(), 1, center, gp_Dir(normal)))
            .Wire();
    auto sweep = [&](const TopoDS_Shape &wire) {
      BRepOffsetAPI_MakePipeShell builder(spine);
      builder.SetMode(aux, false);
      builder.SetTolerance(tolerance, tolerance, 1e-2);
      builder.Add(wire);
      builder.Build();
      builder.MakeSolid();
      return builder.Shape();
    };
    TopoDS_Shape outer_solid = sweep(S(outer));
    std::vector<TopoDS_Shape> inner_solids;
    for (int i = 0; i < inners_count; ++i) inner_solids.push_back(sweep(S(inners[i])));
    TopoDS_Shape difference = BRepAlgoAPI_Cut(outer_solid, compound_of(inner_solids)).Shape();
    return wrap(unwrap(difference, true));
  });
}

// Solid.sweep_multi: the wires swept as sections along the path (frame as
// tp_sweep, 5 for a guide).
void *tp_sweep_multi(const void *const *profiles, int profiles_count, const void *path,
                     int make_solid, int frame, double *direction, const void *const *guide,
                     int guide_count, double tolerance) {
  return guard("sweep_multi", (void *)nullptr, [&] {
    BRepOffsetAPI_MakePipeShell builder(TopoDS::Wire(S(path)));
    builder.SetTolerance(tolerance, tolerance, 1e-2);
    const TopoDS_Shape *guide_shape = guide_count > 0 ? &S(guide[0]) : nullptr;
    bool rotate = set_mode(builder, frame, direction, guide_shape);
    for (int i = 0; i < profiles_count; ++i) builder.Add(S(profiles[i]), false, rotate);
    builder.Build();
    if (make_solid) builder.MakeSolid();
    return wrap(builder.Shape());
  });
}

int tp_has_degenerate_edge(const void *s) {
  return guard("has_degenerate_edge", 0, [&] { return has_degenerate_edge(S(s)) ? 1 : 0; });
}

// Solid._make_solid: ShapeFix_Solid::SolidFromShell.
void *tp_solid_from_shell(const void *shell) {
  return guard("make_solid", (void *)nullptr, [&] {
    ShapeFix_Solid fix;
    return wrap(fix.SolidFromShell(TopoDS::Shell(S(shell))));
  });
}

// Shape.is_manifold: every non-degenerate edge of each top-level shape in
// exactly two faces, consistently oriented.
int tp_is_manifold(const void *s) {
  return guard("is_manifold", 0, [&] {
    for (const TopoDS_Shape &shape : top_level(S(s))) {
      TopTools_IndexedDataMapOfShapeListOfShape map;
      TopExp::MapShapesAndAncestors(shape, TopAbs_EDGE, TopAbs_FACE, map);
      for (int i = 1; i <= map.Extent(); ++i) {
        if (BRep_Tool::Degenerated(TopoDS::Edge(map.FindKey(i)))) continue;
        if (map.FindFromIndex(i).Extent() != 2) return 0;
      }
      ShapeAnalysis_Shell orientation;
      orientation.LoadShells(shape);
      orientation.CheckOrientedShells(shape, true, true);
      if (orientation.HasBadEdges()) return 0;
    }
    return 1;
  });
}

// Faces sewn into a shell (build123d's _sew_topods_faces).
void *tp_sew(const void *const *faces, int faces_count, double tolerance) {
  return guard("sew", (void *)nullptr, [&] {
    BRepBuilderAPI_Sewing sewing(tolerance);
    for (int i = 0; i < faces_count; ++i) sewing.Add(S(faces[i]));
    sewing.Perform();
    return wrap(sewing.SewedShape());
  });
}

// The convex hull of points as a solid of triangles (ConvexPolyhedron).
void *tp_convex_hull(double *points, int count) {
  return guard("convex_hull", (void *)nullptr, [&]() -> void * {
    std::vector<gp_Pnt> p;
    for (int i = 0; i < count; ++i) p.push_back(pnt_at(points + 3 * i));
    BRepBuilderAPI_Sewing sewing(k_tolerance);
    for (const auto &t : convex_hull(p)) {
      BRepBuilderAPI_MakePolygon polygon(p[t[0]], p[t[1]], p[t[2]], true);
      sewing.Add(BRepBuilderAPI_MakeFace(polygon.Wire(), true).Face());
    }
    sewing.Perform();
    TopoDS_Shape shell = sewing.SewedShape();
    if (shell.ShapeType() != TopAbs_SHELL) {
      g_error = "the hull faces do not sew into one shell";
      return nullptr;
    }
    ShapeFix_Solid fix;
    return wrap(fix.SolidFromShell(TopoDS::Shell(shell)));
  });
}

// --- copies and transforms ------------------------------------------------------

// Shape.__deepcopy__'s kernel copy (BRepBuilderAPI_Copy); a vertex is copied
// without its location, which is then put back.
void *tp_copy(const void *s) {
  return guard("copy", (void *)nullptr, [&] {
    const TopoDS_Shape &shape = S(s);
    if (shape.ShapeType() == TopAbs_VERTEX) {
      TopoDS_Shape unplaced = shape.Located(TopLoc_Location());
      return wrap(BRepBuilderAPI_Copy(unplaced).Shape().Located(shape.Location()));
    }
    return wrap(BRepBuilderAPI_Copy(shape).Shape());
  });
}

// transform_geometry (geometry true) and transform_shape with the 3x4 matrix
// m[12] (rows). A matrix that is not a similarity needs GTransform, which
// transform_shape can't do.
void *tp_transform_matrix(const void *s, double *m, int geometry) {
  return guard("transform", (void *)nullptr, [&]() -> void * {
    gp_Mat mat(m[0], m[1], m[2], m[4], m[5], m[6], m[8], m[9], m[10]);
    gp_XYZ loc(m[3], m[7], m[11]);
    double det = mat.Determinant();
    double scale = (det < 0 ? -1.0 : 1.0) * std::cbrt(std::abs(det));
    // gp_GTrsf::SetForm's test: only a singular matrix is no similarity by
    // its determinant (a uniform scale s has det s^3, tiny for small s)
    bool similarity = std::abs(det) > gp::Resolution();
    if (similarity) {
      gp_Mat rot = mat.Divided(scale);
      gp_Mat check = rot.Transposed().Multiplied(rot);
      for (int r = 1; r <= 3; ++r)
        for (int c = 1; c <= 3; ++c)
          if (std::abs(check.Value(r, c) - (r == c ? 1.0 : 0.0)) > 1e-9) similarity = false;
    }
    if (!similarity) {
      if (!geometry) {
        g_error = "transform_shape: the matrix is not a rotation, translation, mirror or "
                  "uniform scale; use transform_geometry";
        return nullptr;
      }
      gp_GTrsf gtrsf(mat, loc);
      return wrap(BRepBuilderAPI_GTransform(S(s), gtrsf, true).Shape());
    }
    double parts[13];
    gp_Mat rot = mat.Divided(scale);
    parts[0] = scale;
    for (int r = 0; r < 3; ++r)
      for (int c = 0; c < 3; ++c) parts[1 + 3 * r + c] = rot.Value(r + 1, c + 1);
    parts[10] = loc.X();
    parts[11] = loc.Y();
    parts[12] = loc.Z();
    gp_Trsf trsf = trsf_from(parts);
    return wrap(BRepBuilderAPI_Transform(S(s), trsf, geometry != 0).Shape());
  });
}

}  // extern "C"
