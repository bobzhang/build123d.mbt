// build123d's Edge, Wire and Face constructors and the extrude, revolve,
// loft and sweep operations (one_d, two_d, three_d, utils).
#include "occt_util.hpp"
#include "topo_api.h"

using namespace shim;

extern "C" {

// --- edges and wires (build123d one_d) --------------------------------------


void *tp_make_line(double *points) {
  return guard("make_line", (void *)nullptr, [&] {
    return wrap(BRepBuilderAPI_MakeEdge(pnt_at(points), pnt_at(points + 3)).Edge());
  });
}

void *tp_make_circle(double *ax2, double radius, double start, double end, int ccw) {
  return guard("make_circle", (void *)nullptr, [&]() -> void * {
    gp_Circ circle(ax2_from(ax2), radius);
    if (start == end) return wrap(BRepBuilderAPI_MakeEdge(circle).Edge());
    double a1 = ccw ? start * k_deg : end * k_deg;
    double a2 = ccw ? end * k_deg : start * k_deg;
    return edge_of(GC_MakeArcOfCircle(circle, a1, a2, ccw != 0).Value());
  });
}

void *tp_make_ellipse(double *ax2, double x_radius, double y_radius, double start, double end,
                      int ccw) {
  return guard("make_ellipse", (void *)nullptr, [&]() -> void * {
    gp_Ax2 plane = ax2_from(ax2);
    gp_Ax1 normal(plane.Location(), plane.Direction());
    double correction = 0.0;
    gp_Elips ellipse;
    if (y_radius > x_radius) {
      // OCCT needs major >= minor: build it along y, then turn it back
      correction = 90.0 * k_deg;
      ellipse = gp_Elips(plane, y_radius, x_radius).Rotated(normal, correction);
    } else {
      ellipse = gp_Elips(plane, x_radius, y_radius);
    }
    if (start == end) return wrap(BRepBuilderAPI_MakeEdge(ellipse).Edge());
    double a1 = start * k_deg - correction;
    double a2 = end * k_deg - correction;
    double alpha1, alpha2;
    if (ccw) {
      if (a2 <= a1) a2 += 2 * M_PI;
      alpha1 = a1;
      alpha2 = a2;
    } else {
      if (a2 >= a1) a2 -= 2 * M_PI;
      alpha1 = a2;
      alpha2 = a1;
    }
    return edge_of(GC_MakeArcOfEllipse(ellipse, alpha1, alpha2, ccw != 0).Value());
  });
}

void *tp_make_three_point_arc(double *points) {
  return guard("make_three_point_arc", (void *)nullptr, [&] {
    return edge_of(
        GC_MakeArcOfCircle(pnt_at(points), pnt_at(points + 3), pnt_at(points + 6)).Value());
  });
}

void *tp_make_tangent_arc(double *points) {
  return guard("make_tangent_arc", (void *)nullptr, [&] {
    gp_Vec tangent(points[3], points[4], points[5]);
    return edge_of(GC_MakeArcOfCircle(pnt_at(points), tangent, pnt_at(points + 6)).Value());
  });
}

void *tp_make_spline(double *points, int count, double *tangents, int tangent_count,
                     int periodic, double *parameters, int parameter_count, int scale,
                     double tol) {
  return guard("make_spline", (void *)nullptr, [&]() -> void * {
    Handle(TColgp_HArray1OfPnt) pnts = new TColgp_HArray1OfPnt(1, count);
    for (int i = 0; i < count; ++i) pnts->SetValue(i + 1, pnt_at(points + 3 * i));
    std::unique_ptr<GeomAPI_Interpolate> builder;
    if (parameter_count == 0) {
      builder.reset(new GeomAPI_Interpolate(pnts, periodic != 0, tol));
    } else {
      Handle(TColStd_HArray1OfReal) params = new TColStd_HArray1OfReal(1, parameter_count);
      for (int i = 0; i < parameter_count; ++i) params->SetValue(i + 1, parameters[i]);
      builder.reset(new GeomAPI_Interpolate(pnts, params, periodic != 0, tol));
    }
    auto vec_at = [&](int i) {
      return gp_Vec(tangents[3 * i], tangents[3 * i + 1], tangents[3 * i + 2]);
    };
    if (tangent_count == 2 && count != 2) {
      builder->Load(vec_at(0), vec_at(1), scale != 0);
    } else if (tangent_count > 0) {
      TColgp_Array1OfVec vecs(1, tangent_count);
      Handle(TColStd_HArray1OfBoolean) enabled = new TColStd_HArray1OfBoolean(1, tangent_count);
      for (int i = 0; i < tangent_count; ++i) {
        vecs.SetValue(i + 1, vec_at(i));
        enabled->SetValue(i + 1, Standard_True);
      }
      builder->Load(vecs, enabled, scale != 0);
    }
    builder->Perform();
    if (!builder->IsDone()) {
      g_error = "B-spline interpolation failed";
      return nullptr;
    }
    return edge_of(builder->Curve());
  });
}

void *tp_make_bezier(double *points, int count, double *weights, int weight_count) {
  return guard("make_bezier", (void *)nullptr, [&]() -> void * {
    TColgp_Array1OfPnt poles(1, count);
    for (int i = 0; i < count; ++i) poles.SetValue(i + 1, pnt_at(points + 3 * i));
    Handle(Geom_BezierCurve) curve;
    if (weight_count > 0) {
      TColStd_Array1OfReal w(1, weight_count);
      for (int i = 0; i < weight_count; ++i) w.SetValue(i + 1, weights[i]);
      curve = new Geom_BezierCurve(poles, w);
    } else {
      curve = new Geom_BezierCurve(poles);
    }
    return edge_of(curve);
  });
}

void *tp_make_helix(double pitch, double height, double radius, double *axis, double angle,
                    int lefthand) {
  return guard("make_helix", (void *)nullptr, [&]() -> void * {
    if (pitch == 0.0) {  // build123d divides the height by it
      g_error = "float division by zero";
      return nullptr;
    }
    gp_Ax3 frame(pnt_at(axis), gp_Dir(axis[3], axis[4], axis[5]));
    Handle(Geom_Surface) surface;
    if (angle == 0.0)
      surface = new Geom_CylindricalSurface(frame, radius);
    else
      surface = new Geom_ConicalSurface(frame, angle * k_deg, radius);
    // a line in the surface's (u, v) space, wrapped around it
    double sign = lefthand ? -1.0 : 1.0;
    gp_Vec2d dir(sign * 2 * M_PI, pitch);
    dir.Normalize();
    double length = (height / dir.Y()) / std::cos(angle * k_deg);
    Handle(Geom2d_Line) line = new Geom2d_Line(gp_Pnt2d(0, 0), gp_Dir2d(dir.X(), dir.Y()));
    Handle(Geom2d_TrimmedCurve) curve = new Geom2d_TrimmedCurve(line, 0, length, true, true);
    TopoDS_Edge edge = BRepBuilderAPI_MakeEdge(curve, surface).Edge();
    BRepLib::BuildCurves3d(edge, 1e-9, GeomAbs_C1, 14, 2000);
    return wrap(edge);
  });
}

int tp_edge_arc_center(const void *e, double *out) {
  return guard("arc_center", 0, [&] {
    BRepAdaptor_Curve curve(TopoDS::Edge(S(e)));
    switch (curve.GetType()) {
      case GeomAbs_Circle: put_xyz(out, curve.Circle().Position().Location().XYZ()); return 1;
      case GeomAbs_Ellipse: put_xyz(out, curve.Ellipse().Position().Location().XYZ()); return 1;
      default: return 0;
    }
  });
}

int tp_is_closed(const void *s) {
  return guard("is_closed", 0, [&] { return BRep_Tool::IsClosed(S(s)) ? 1 : 0; });
}

// build123d's Wire._make_wire: end vertices that coincide within the
// tolerance of the first one are replaced by it, so the result repeats.
void *tp_make_wire(const void *const *edges, int edges_count) {
  return guard("make_wire", (void *)nullptr, [&]() -> void * {
    std::vector<TopoDS_Shape> kept_edges;
    std::vector<TopoDS_Vertex> vertices;
    for (int i = 0; i < edges_count; ++i) {
      const TopoDS_Shape &e = S(edges[i]);
      if (e.IsNull()) continue;
      kept_edges.push_back(e);
      vertices.push_back(TopExp::FirstVertex(TopoDS::Edge(e)));
      vertices.push_back(TopExp::LastVertex(TopoDS::Edge(e)));
    }
    size_t n = vertices.size();
    std::vector<gp_Pnt> points(n);
    std::vector<double> tolerances(n);
    double max_tol = 0.0;
    for (size_t k = 0; k < n; ++k) {
      points[k] = BRep_Tool::Pnt(vertices[k]);
      tolerances[k] = BRep_Tool::Tolerance(vertices[k]);
      max_tol = std::max(max_tol, tolerances[k]);
    }
    std::vector<size_t> first(n);
    for (size_t k = 0; k < n; ++k) first[k] = k;
    // pairs (i, j), i < j, within max_tol, visited in order of (j, i)
    for (size_t j = 0; j < n; ++j) {
      for (size_t i = 0; i < j; ++i) {
        if (points[i].Distance(points[j]) > max_tol) continue;
        size_t kept = first[i];
        size_t other_end = j ^ 1;
        if (first[j] == j && points[kept].Distance(points[j]) <= tolerances[kept] &&
            (first[other_end] != kept || vertices[j].IsSame(vertices[other_end])))
          first[j] = kept;
      }
    }
    BRepTools_ReShape reshaper;
    for (size_t k = 0; k < n; ++k) {
      if (!vertices[k].IsSame(vertices[first[k]]))
        reshaper.Replace(vertices[k].Oriented(TopAbs_FORWARD),
                         vertices[first[k]].Oriented(TopAbs_FORWARD));
    }
    BRepBuilderAPI_MakeWire builder;
    TopTools_ListOfShape combined;
    for (const auto &e : kept_edges) combined.Append(reshaper.Apply(e));
    builder.Add(combined);
    builder.Build();
    if (!builder.IsDone()) {
      switch (builder.Error()) {
        case BRepBuilderAPI_EmptyWire: g_error = "Wire is empty"; break;
        case BRepBuilderAPI_DisconnectedWire: g_error = "Edges are disconnected"; break;
        case BRepBuilderAPI_NonManifoldWire:
          g_error = "Wire is non manifold (e.g. branching, self intersecting)";
          break;
        default: g_error = "Wire could not be built"; break;
      }
      return nullptr;
    }
    return wrap(builder.Wire());
  });
}

void *tp_make_polygon(double *points, int count) {
  return guard("make_polygon", (void *)nullptr, [&] {
    BRepBuilderAPI_MakePolygon builder;
    for (int i = 0; i < count; ++i) builder.Add(pnt_at(points + 3 * i));
    return wrap(builder.Wire());
  });
}

// --- faces (build123d two_d) -------------------------------------------------


// build123d's Face(outer_wire, inner_wires): a planar face with holes.
void *tp_make_face(const void *outer, const void *const *inners, int inners_count) {
  return guard("make_face", (void *)nullptr, [&]() -> void * {
    std::vector<TopoDS_Shape> wires{S(outer)};
    for (int i = 0; i < inners_count; ++i) wires.push_back(S(inners[i]));
    for (const auto &w : wires) {
      if (!BRep_Tool::IsClosed(w)) {
        g_error = "Face can only be created with closed wires";
        return nullptr;
      }
    }
    if (!BRepLib_FindSurface(compound_of(wires), -1, true).Found()) {
      g_error = "Cannot build face(s): wires not planar";
      return nullptr;
    }
    BRepBuilderAPI_MakeFace builder(fixed_wire(S(outer)), true);
    for (int i = 0; i < inners_count; ++i) builder.Add(fixed_wire(S(inners[i])));
    builder.Build();
    if (!builder.IsDone()) {
      g_error = "Cannot build face(s): " + std::to_string((int)builder.Error());
      return nullptr;
    }
    ShapeFix_Face fix(builder.Face());
    fix.FixOrientation();
    fix.Perform();
    return wrap(TopoDS::Face(fix.Result()));
  });
}

void *tp_make_plane_face(double *ax2, double width, double height) {
  return guard("make_rect", (void *)nullptr, [&] {
    gp_Pln plane(gp_Ax3(ax2_from(ax2)));
    return wrap(BRepBuilderAPI_MakeFace(plane, -width * 0.5, width * 0.5, -height * 0.5,
                                        height * 0.5)
                    .Face());
  });
}

void *tp_outer_wire(const void *face) {
  return guard("outer_wire", (void *)nullptr,
               [&] { return wrap(BRepTools::OuterWire(TopoDS::Face(S(face)))); });
}

// --- sweeps (build123d utils, three_d) ----------------------------------------

// build123d's _extrude_topods_shape: vertex -> edge -> face, wire -> shell,
// face -> solid, shell -> compound of solids.
void *tp_extrude(const void *s, double x, double y, double z) {
  return guard("extrude", (void *)nullptr, [&]() -> void * {
    switch (S(s).ShapeType()) {
      case TopAbs_VERTEX: case TopAbs_EDGE: case TopAbs_WIRE: case TopAbs_FACE:
      case TopAbs_SHELL: break;
      default: g_error = "extrude not supported for this shape type"; return nullptr;
    }
    TopoDS_Shape result = BRepPrimAPI_MakePrism(S(s), gp_Vec(x, y, z)).Shape();
    if (result.ShapeType() == TopAbs_COMPSOLID) {
      std::vector<TopoDS_Shape> solids;
      for (TopExp_Explorer ex(result, TopAbs_SOLID); ex.More(); ex.Next())
        solids.push_back(ex.Current());
      result = compound_of(solids);
    }
    return wrap(result);
  });
}

void *tp_revolve(const void *s, double *axis, double angle) {
  return guard("revolve", (void *)nullptr, [&] {
    gp_Ax1 ax(pnt_at(axis), gp_Dir(axis[3], axis[4], axis[5]));
    return wrap(BRepPrimAPI_MakeRevol(S(s), ax, angle * k_deg, true).Shape());
  });
}

void *tp_loft(const void *const *sections, int sections_count, int filled, int ruled) {
  return guard("loft", (void *)nullptr, [&] {
    BRepOffsetAPI_ThruSections builder(filled != 0, ruled != 0);
    for (int i = 0; i < sections_count; ++i) {
      const TopoDS_Shape &s = S(sections[i]);
      if (s.ShapeType() == TopAbs_VERTEX)
        builder.AddVertex(TopoDS::Vertex(s));
      else
        builder.AddWire(TopoDS::Wire(s));
    }
    builder.Build();
    return wrap(builder.Shape());
  });
}

// One wire of build123d's Solid.sweep. frame: 0 corrected, 1 fixed,
// 2 frenet, 3 facing normal (direction = path start, normal),
// 4 binormal (direction[3..5]).
void *tp_sweep(const void *profile, const void *path, int make_solid, int transition, int frame,
               double *direction, double tolerance) {
  return guard("sweep", (void *)nullptr, [&]() -> void * {
    for (TopExp_Explorer ex(S(profile), TopAbs_EDGE); ex.More(); ex.Next()) {
      if (BRep_Tool::Degenerated(TopoDS::Edge(ex.Current()))) {
        g_error =
            "A sweep profile can't have a degenerate edge, as the boundary of a sphere or "
            "cone face has at its pole or apex. Sweep a planar profile.";
        return nullptr;
      }
    }
    BRepOffsetAPI_MakePipeShell builder(TopoDS::Wire(S(path)));
    bool rotate = false;
    switch (frame) {
      case 1: builder.SetMode(gp_Ax2()); break;
      case 2: builder.SetMode(true); break;
      case 3: {
        gp_Ax2 cs;
        cs.SetLocation(pnt_at(direction));
        cs.SetDirection(gp_Dir(direction[3], direction[4], direction[5]));
        builder.SetMode(cs);
        rotate = true;
        break;
      }
      case 4: builder.SetMode(gp_Dir(direction[3], direction[4], direction[5])); break;
      default: builder.SetMode(false); break;
    }
    static const BRepBuilderAPI_TransitionMode modes[] = {
        BRepBuilderAPI_Transformed, BRepBuilderAPI_RoundCorner, BRepBuilderAPI_RightCorner};
    builder.SetTransitionMode(modes[transition]);
    builder.SetTolerance(tolerance, tolerance, 1e-2);
    builder.Add(S(profile), false, rotate);
    builder.Build();
    if (make_solid) builder.MakeSolid();
    return wrap(builder.Shape());
  });
}

}  // extern "C"
