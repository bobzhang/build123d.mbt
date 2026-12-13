// build123d's two_d module: the rest of Mixin2D, Face and Shell (surface
// queries, surfaces from curves and points, sewing, offsets, 2D fillets and
// chamfers, splitting, projecting, sweeping 1D profiles).
#include "occt_util.hpp"
#include "topo_api.h"

#include <BOPAlgo_Splitter.hxx>
#include <BRepAlgoAPI_Section.hxx>
#include <BRepBuilderAPI_Copy.hxx>
#include <BRepBuilderAPI_Sewing.hxx>
#include <BRepClass3d_SolidClassifier.hxx>
#include <BRepClass_FaceClassifier.hxx>
#include <BRepFeat_SplitShape.hxx>
#include <BRepFill.hxx>
#include <BRepFilletAPI_MakeFillet2d.hxx>
#include <BRepIntCurveSurface_Inter.hxx>
#include <BRepOffsetAPI_MakeFilling.hxx>
#include <BRepOffsetAPI_MakeOffset.hxx>
#include <BRepOffset_MakeOffset.hxx>
#include <BRep_Builder.hxx>
#include <Bnd_Box2d.hxx>
#include <BndLib_Add2dCurve.hxx>
#include <GeomAPI_PointsToBSplineSurface.hxx>
#include <GeomAPI_ProjectPointOnSurf.hxx>
#include <Geom_BezierSurface.hxx>
#include <Geom_BoundedSurface.hxx>
#include <Geom_ElementarySurface.hxx>
#include <Geom_SurfaceOfLinearExtrusion.hxx>
#include <Precision.hxx>
#include <ShapeAnalysis_Edge.hxx>
#include <ShapeFix_Edge.hxx>
#include <ShapeAnalysis_Shell.hxx>
#include <ShapeAnalysis_Surface.hxx>
#include <ShapeFix_Solid.hxx>
#include <TColStd_Array2OfReal.hxx>
#include <TColgp_Array2OfPnt.hxx>
#include <TopTools_IndexedMapOfShape.hxx>
#include <TopoDS_Shell.hxx>
#include <gce_MakeLin.hxx>

using namespace shim;

namespace {

void uv_bounds(const TopoDS_Face &face, double &u0, double &u1, double &v0, double &v1) {
  BRepTools::UVBounds(face, u0, u1, v0, v1);
}

// The unit normal of a face (its orientation included) at surface parameters.
gp_Vec face_normal(const TopoDS_Face &face, double u, double v, gp_Pnt &p) {
  gp_Vec n;
  BRepGProp_Face(face).Normal(u, v, p, n);
  return n;
}

// build123d's _topods_face_normal_at: the normal where a point projects.
gp_Vec normal_at_point(const TopoDS_Face &face, const gp_Pnt &point) {
  GeomAPI_ProjectPointOnSurf projector(point, BRep_Tool::Surface(face));
  double u, v;
  projector.LowerDistanceParameters(u, v);
  gp_Pnt p;
  return face_normal(face, u, v, p);
}

// A wire of a shape's edges: the shape itself when it is a wire.
TopoDS_Wire wire_of(const TopoDS_Shape &s) {
  if (s.ShapeType() == TopAbs_WIRE) return TopoDS::Wire(s);
  BRepBuilderAPI_MakeWire builder;
  for (TopExp_Explorer ex(s, TopAbs_EDGE); ex.More(); ex.Next())
    builder.Add(TopoDS::Edge(ex.Current()));
  return builder.Wire();
}

// build123d's _sew_topods_faces.
TopoDS_Shape sew(const std::vector<TopoDS_Shape> &faces, double tolerance) {
  BRepBuilderAPI_Sewing sewing(tolerance);
  for (const auto &f : faces) sewing.Add(f);
  sewing.Perform();
  return sewing.SewedShape();
}

// The surface of a face with the trimming and offset wrappers removed.
Handle(Geom_Surface) basis_surface(const TopoDS_Face &face) {
  Handle(Geom_Surface) surf = BRep_Tool::Surface(face);
  for (;;) {
    if (auto t = Handle(Geom_RectangularTrimmedSurface)::DownCast(surf))
      surf = t->BasisSurface();
    else if (auto o = Handle(Geom_OffsetSurface)::DownCast(surf))
      surf = o->BasisSurface();
    else
      return surf;
  }
}

// A face with the given vertex (the same one, or failing that one at the
// same place) of `face`.
bool find_vertex(const TopoDS_Shape &face, const TopoDS_Shape &vertex, TopoDS_Vertex &found) {
  gp_Pnt target = BRep_Tool::Pnt(TopoDS::Vertex(vertex));
  double best = 1e100;
  for (TopExp_Explorer ex(face, TopAbs_VERTEX); ex.More(); ex.Next()) {
    if (ex.Current().IsSame(vertex)) {
      found = TopoDS::Vertex(ex.Current());
      return true;
    }
    double d = BRep_Tool::Pnt(TopoDS::Vertex(ex.Current())).Distance(target);
    if (d < best) {
      best = d;
      found = TopoDS::Vertex(ex.Current());
    }
  }
  return best <= 1e-6;
}

// The planar face a closed wire bounds (build123d's _make_topods_face_from_wires).
TopoDS_Face face_of_wire(const TopoDS_Wire &wire) {
  BRepBuilderAPI_MakeFace builder(fixed_wire(wire), true);
  if (!builder.IsDone()) throw Standard_Failure("the wire does not bound a planar face");
  ShapeFix_Face fix(builder.Face());
  fix.FixOrientation();
  fix.Perform();
  return TopoDS::Face(fix.Result());
}

// Two edges that are the same edge, or lie on top of each other.
bool same_edge(const TopoDS_Shape &a, const TopoDS_Shape &b) {
  if (a.IsSame(b)) return true;
  BRepAdaptor_Curve ca(TopoDS::Edge(a)), cb(TopoDS::Edge(b));
  gp_Pnt a0 = ca.Value(ca.FirstParameter()), a1 = ca.Value(ca.LastParameter());
  gp_Pnt b0 = cb.Value(cb.FirstParameter()), b1 = cb.Value(cb.LastParameter());
  bool ends = (a0.Distance(b0) < 1e-6 && a1.Distance(b1) < 1e-6) ||
              (a0.Distance(b1) < 1e-6 && a1.Distance(b0) < 1e-6);
  if (!ends) return false;
  gp_Pnt mid = ca.Value((ca.FirstParameter() + ca.LastParameter()) / 2);
  BRepExtrema_DistShapeShape dist(BRepBuilderAPI_MakeVertex(mid).Vertex(), b);
  return dist.IsDone() && dist.Value() < 1e-6;
}

// build123d's _set_sweep_mode. frame: 0 corrected, 1 fixed, 2 frenet,
// 3 facing normal (direction: path start, normal), 4 binormal
// (direction[3..5]), 5 support (aux), 6 guide (aux).
bool set_sweep_mode(BRepOffsetAPI_MakePipeShell &builder, int frame, const double *direction,
                    const TopoDS_Shape &aux) {
  switch (frame) {
    case 1: builder.SetMode(gp_Ax2()); break;
    case 2: builder.SetMode(true); break;
    case 3: {
      gp_Ax2 cs;
      cs.SetLocation(pnt_at(direction));
      cs.SetDirection(gp_Dir(direction[3], direction[4], direction[5]));
      builder.SetMode(cs);
      break;
    }
    case 4: builder.SetMode(gp_Dir(direction[3], direction[4], direction[5])); break;
    case 5:
      if (!builder.SetMode(aux)) {
        g_error =
            "The path doesn't lie on support: every Edge of the path must be an Edge of the "
            "support, as one selected from it is";
        return false;
      }
      break;
    case 6: builder.SetMode(wire_of(aux), true); break;
    default: builder.SetMode(false); break;
  }
  return true;
}

GeomAbs_Shape continuity(double order) {
  switch ((int)order) {
    case 1: return GeomAbs_G1;
    case 2: return GeomAbs_G2;
    default: return GeomAbs_C0;
  }
}

}  // namespace

extern "C" {

// --- surface queries ----------------------------------------------------------

void tp_face_uv_bounds(const void *f, double *out) {
  guard("face_uv_bounds", 0, [&] {
    uv_bounds(TopoDS::Face(S(f)), out[0], out[1], out[2], out[3]);
    return 0;
  });
}

int tp_face_project_uv(const void *f, double *point, double *out) {
  return guard("face_project_uv", 0, [&] {
    GeomAPI_ProjectPointOnSurf projector(pnt_at(point), BRep_Tool::Surface(TopoDS::Face(S(f))));
    if (projector.NbPoints() == 0) {
      g_error = "the point does not project onto the surface";
      return 0;
    }
    projector.LowerDistanceParameters(out[0], out[1]);
    return 1;
  });
}

void tp_face_normal_raw(const void *f, double u, double v, double *out) {
  guard("face_normal", 0, [&] {
    gp_Pnt p;
    gp_Vec n = face_normal(TopoDS::Face(S(f)), u, v, p);
    put_xyz(out, p.XYZ());
    put_xyz(out + 3, n.XYZ());
    return 0;
  });
}

void tp_face_d1(const void *f, double u, double v, double *out) {
  guard("face_d1", 0, [&] {
    gp_Pnt p;
    gp_Vec du, dv;
    BRep_Tool::Surface(TopoDS::Face(S(f)))->D1(u, v, p, du, dv);
    put_xyz(out, p.XYZ());
    put_xyz(out + 3, du.XYZ());
    put_xyz(out + 6, dv.XYZ());
    return 0;
  });
}

void tp_face_dn(const void *f, double u, double v, int nu, int nv, double *out) {
  guard("face_dn", 0, [&] {
    put_xyz(out, BRepAdaptor_Surface(TopoDS::Face(S(f))).DN(u, v, nu, nv).XYZ());
    return 0;
  });
}

// Face.param_at_point: out[5] = u, v, gap, u period (0: none), v period.
void tp_face_value_of_uv(const void *f, double *point, double tolerance, double *out) {
  guard("face_value_of_uv", 0, [&] {
    TopLoc_Location location;
    Handle(Geom_Surface) surface = BRep_Tool::Surface(TopoDS::Face(S(f)), location);
    gp_Pnt local = pnt_at(point).Transformed(location.Transformation().Inverted());
    ShapeAnalysis_Surface analysis(surface);
    gp_Pnt2d uv = analysis.ValueOfUV(local, tolerance);
    out[0] = uv.X();
    out[1] = uv.Y();
    out[2] = analysis.Gap();
    out[3] = surface->IsUPeriodic() ? surface->UPeriod() : 0.0;
    out[4] = surface->IsVPeriodic() ? surface->VPeriod() : 0.0;
    return 0;
  });
}

// Face.is_planar: out[9] = origin, z direction, x direction, right-handed.
int tp_face_plane(const void *f, double tolerance, double *out) {
  return guard("face_plane", 0, [&] {
    GeomLib_IsPlanarSurface searcher(BRep_Tool::Surface(TopoDS::Face(S(f))), tolerance);
    if (!searcher.IsPlanar()) return 0;
    gp_Pln pln = searcher.Plan();
    if (!pln.Position().Direct()) pln = gp_Pln(gp_Ax3(pln.Position().Ax2()));
    const gp_Ax3 &pos = pln.Position();
    put_xyz(out, pos.Location().XYZ());
    put_xyz(out + 3, pos.Direction().XYZ());
    put_xyz(out + 6, pos.XDirection().XYZ());
    return 1;
  });
}

// The directions build123d's Plane(face) takes: out[6] = x direction (the u
// derivative at (0.5, 0.5) of a bounded surface, else the surface's own x
// direction), normal where the global origin projects onto the surface.
void tp_face_plane_dirs(const void *f, double *out) {
  guard("face_plane_dirs", 0, [&] {
    const TopoDS_Face &face = TopoDS::Face(S(f));
    Handle(Geom_Surface) surface = BRep_Tool::Surface(face);
    gp_Vec x_dir;
    if (surface->IsKind(STANDARD_TYPE(Geom_BoundedSurface))) {
      gp_Pnt p;
      gp_Vec dv;
      surface->D1(0.5, 0.5, p, x_dir, dv);
    } else if (auto elementary = Handle(Geom_ElementarySurface)::DownCast(surface)) {
      x_dir = gp_Vec(elementary->Position().XDirection());
    } else {
      g_error = "Planes can only be created from planar faces";
      return 0;
    }
    put_xyz(out, x_dir.XYZ());
    put_xyz(out + 3, normal_at_point(face, gp_Pnt()).XYZ());
    return 0;
  });
}

// Is the point at surface parameters (u, v) on the face (boundary included)?
int tp_face_classify_uv(const void *f, double u, double v, double tolerance) {
  return guard("face_classify", 0, [&] {
    BRepClass_FaceClassifier classifier(TopoDS::Face(S(f)), gp_Pnt2d(u, v), tolerance);
    TopAbs_State state = classifier.State();
    return (state == TopAbs_IN || state == TopAbs_ON) ? 1 : 0;
  });
}

// build123d's _topods_point_on_face.
int tp_face_point_on(const void *f, double *point, double tolerance) {
  return guard("face_point_on", 0, [&] {
    BRepClass3d_SolidClassifier classifier(S(f));
    classifier.Perform(pnt_at(point), tolerance);
    return classifier.IsOnAFace() ? 1 : 0;
  });
}

// Surface measures. out[8]: cylinder or sphere radius, torus major and minor
// radii, cone semi-angle (radians), extrusion direction (3), has extrusion.
void tp_face_surface_info(const void *f, double *out) {
  guard("face_surface_info", 0, [&] {
    const TopoDS_Face &face = TopoDS::Face(S(f));
    for (int i = 0; i < 8; ++i) out[i] = 0.0;
    BRepAdaptor_Surface adaptor(face);
    switch (adaptor.GetType()) {
      case GeomAbs_Cylinder: out[0] = adaptor.Cylinder().Radius(); break;
      case GeomAbs_Sphere: out[0] = adaptor.Sphere().Radius(); break;
      case GeomAbs_Torus:
        out[1] = adaptor.Torus().MajorRadius();
        out[2] = adaptor.Torus().MinorRadius();
        break;
      case GeomAbs_Cone: out[3] = adaptor.Cone().SemiAngle(); break;
      default: break;
    }
    Handle(Geom_Surface) basis = basis_surface(face);
    if (auto ext = Handle(Geom_SurfaceOfLinearExtrusion)::DownCast(basis)) {
      put_xyz(out + 4, ext->Direction().XYZ());
      out[7] = 1.0;
    }
    return 0;
  });
}

// The bounds of a face's boundary in its parameter space (its uv_face's
// bounding box): out[4] = u min, u max, v min, v max.
void tp_face_pcurve_bounds(const void *f, double *out) {
  guard("face_pcurve_bounds", 0, [&] {
    const TopoDS_Face &face = TopoDS::Face(S(f));
    Bnd_Box2d box;
    for (TopExp_Explorer ex(face, TopAbs_EDGE); ex.More(); ex.Next()) {
      double first, last;
      Handle(Geom2d_Curve) pcurve =
          BRep_Tool::CurveOnSurface(TopoDS::Edge(ex.Current()), face, first, last);
      if (pcurve.IsNull()) continue;
      BndLib_Add2dCurve::AddOptimal(pcurve, first, last, 0.0, box);
    }
    box.Get(out[0], out[2], out[1], out[3]);
    return 0;
  });
}

int tp_is_seam(const void *edge, const void *face) {
  return guard("is_seam", 0, [&] {
    return ShapeAnalysis_Edge().IsSeam(TopoDS::Edge(S(edge)), TopoDS::Face(S(face))) ? 1 : 0;
  });
}

// --- face construction ----------------------------------------------------------

void *tp_plane_face(double *ax2) {
  return guard("plane_face", (void *)nullptr, [&] {
    return wrap(BRepBuilderAPI_MakeFace(gp_Pln(gp_Ax3(ax2_from(ax2)))).Face());
  });
}

// Face.make_holes / _add_surface_holes: the face with the wires added.
void *tp_face_add_holes(const void *f, const void *const *wires, int wires_count) {
  return guard("add_holes", (void *)nullptr, [&]() -> void * {
    // MakeFace(face) adds the wires to the face's own TShape: work on a copy
    TopoDS_Face face = TopoDS::Face(BRepBuilderAPI_Copy(S(f)).Shape());
    BRepBuilderAPI_MakeFace builder(face);
    for (int i = 0; i < wires_count; ++i) builder.Add(TopoDS::Wire(S(wires[i])));
    if (!builder.IsDone()) {
      g_error = "Error adding interior hole in non-planar face with provided interior_wires";
      return nullptr;
    }
    // hole edges built off the surface have no curve in its parameters yet
    TopoDS_Face holed = builder.Face();
    for (TopExp_Explorer ex(holed, TopAbs_EDGE); ex.More(); ex.Next()) {
      double first, last;
      TopoDS_Edge edge = TopoDS::Edge(ex.Current());
      if (BRep_Tool::CurveOnSurface(edge, holed, first, last).IsNull())
        ShapeFix_Edge().FixAddPCurve(edge, holed, false);
    }
    return wrap(holed);
  });
}

// The shape with the sub-shapes removed (BRepTools_ReShape).
void *tp_remove_subshapes(const void *s, const void *const *subs, int subs_count) {
  return guard("remove_subshapes", (void *)nullptr, [&] {
    BRepTools_ReShape reshaper;
    for (int i = 0; i < subs_count; ++i) reshaper.Remove(S(subs[i]));
    return wrap(reshaper.Apply(S(s)));
  });
}

void *tp_complemented(const void *s) {
  return guard("complemented", (void *)nullptr, [&] { return wrap(S(s).Complemented()); });
}

// build123d's _make_topods_face_on_surface.
void *tp_face_on_surface(const void *surface_face, const void *outer, const void *const *inners,
                         int inners_count) {
  return guard("face_on_surface", (void *)nullptr, [&]() -> void * {
    Handle(Geom_Surface) surface = BRep_Tool::Surface(TopoDS::Face(S(surface_face)));
    BRepBuilderAPI_MakeFace builder(surface, TopoDS::Wire(S(outer)), true);
    for (int i = 0; i < inners_count; ++i) builder.Add(TopoDS::Wire(S(inners[i])));
    if (!builder.IsDone()) {
      g_error = "Cannot build face(s): " + std::to_string((int)builder.Error());
      return nullptr;
    }
    ShapeFix_Shape fix(builder.Face());
    fix.Perform();
    TopoDS_Shape fixed = fix.Shape();
    if (fixed.ShapeType() != TopAbs_FACE) {
      g_error = "Cannot build face(s): the wires do not bound one face";
      return nullptr;
    }
    if (!BRepCheck_Analyzer(fixed).IsValid()) {
      g_error = "Cannot build face(s): the wires do not lie on the surface";
      return nullptr;
    }
    return wrap(fixed);
  });
}

// BRepOffsetAPI_MakeFilling: edges with support faces (orders 0 C0, 1 G1,
// 2 G2), free boundary edges (C0), interior edges and points. With
// `staged`, build123d's make_surface: built once from the edges, then again
// with the points.
void *tp_filling(const void *const *support_edges, int support_edges_count,
                 const void *const *supports, int supports_count, double *orders,
                 const void *const *edges, int edges_count, const void *const *interior,
                 int interior_count, double *points, int point_count, int staged) {
  return guard("filling", (void *)nullptr, [&]() -> void * {
    (void)supports_count;
    auto constrained = [&](BRepOffsetAPI_MakeFilling &filling, bool with_points) {
      for (int i = 0; i < support_edges_count; ++i)
        filling.Add(TopoDS::Edge(S(support_edges[i])), TopoDS::Face(S(supports[i])),
                    continuity(orders[i]));
      for (int i = 0; i < edges_count; ++i) filling.Add(TopoDS::Edge(S(edges[i])), GeomAbs_C0);
      for (int i = 0; i < interior_count; ++i)
        filling.Add(TopoDS::Edge(S(interior[i])), GeomAbs_C0, false);
      if (with_points)
        for (int i = 0; i < point_count; ++i) filling.Add(pnt_at(points + 3 * i));
    };
    auto built = [&](BRepOffsetAPI_MakeFilling &filling, const char *message) -> TopoDS_Shape {
      try {
        filling.Build();
        TopoDS_Shape result = filling.Shape();
        if (!result.IsNull() && result.ShapeType() == TopAbs_FACE) return result;
      } catch (const Standard_Failure &) {
      }
      g_error = message;
      return TopoDS_Shape();
    };
    if (!staged) {
      BRepOffsetAPI_MakeFilling filling;
      constrained(filling, true);
      TopoDS_Shape result = built(filling, "Error building non-planar face with provided constraints");
      return result.IsNull() ? nullptr : wrap(result);
    }
    // build123d's make_surface builds from the exterior, then again with
    // the points added; OCCT 7.9 loses edges building one builder twice, so
    // the second build is a fresh one.
    BRepOffsetAPI_MakeFilling exterior;
    constrained(exterior, false);
    TopoDS_Shape result = built(exterior, "Error building non-planar face with provided exterior");
    if (result.IsNull()) return nullptr;
    if (point_count == 0) return wrap(result);
    BRepOffsetAPI_MakeFilling refined;
    constrained(refined, true);
    result = built(refined, "Error building non-planar face with provided surface_points");
    return result.IsNull() ? nullptr : wrap(result);
  });
}

void *tp_make_bezier_surface(double *points, int rows, int cols, double *weights,
                             int weight_count) {
  return guard("make_bezier_surface", (void *)nullptr, [&] {
    TColgp_Array2OfPnt poles(1, rows, 1, cols);
    for (int i = 0; i < rows; ++i)
      for (int j = 0; j < cols; ++j) poles.SetValue(i + 1, j + 1, pnt_at(points + 3 * (i * cols + j)));
    Handle(Geom_BezierSurface) bezier;
    if (weight_count > 0) {
      TColStd_Array2OfReal w(1, rows, 1, cols);
      for (int i = 0; i < rows; ++i)
        for (int j = 0; j < cols; ++j) w.SetValue(i + 1, j + 1, weights[i * cols + j]);
      bezier = new Geom_BezierSurface(poles, w);
    } else {
      bezier = new Geom_BezierSurface(poles);
    }
    return wrap(BRepBuilderAPI_MakeFace(bezier, Precision::Confusion()).Face());
  });
}

// Face.make_surface_from_array_of_points; smoothing[3] used when `smooth`.
void *tp_make_points_surface(double *points, int rows, int cols, double tol, int smooth,
                             double *smoothing, int min_deg, int max_deg) {
  return guard("make_surface_from_array_of_points", (void *)nullptr, [&]() -> void * {
    TColgp_Array2OfPnt pnts(1, rows, 1, cols);
    for (int i = 0; i < rows; ++i)
      for (int j = 0; j < cols; ++j) pnts.SetValue(i + 1, j + 1, pnt_at(points + 3 * (i * cols + j)));
    std::unique_ptr<GeomAPI_PointsToBSplineSurface> builder;
    if (smooth)
      builder.reset(new GeomAPI_PointsToBSplineSurface(pnts, smoothing[0], smoothing[1],
                                                       smoothing[2], std::max(max_deg, 6),
                                                       GeomAbs_C2, tol));
    else
      builder.reset(new GeomAPI_PointsToBSplineSurface(pnts, min_deg, max_deg, GeomAbs_C2, tol));
    if (!builder->IsDone()) {
      g_error = "B-spline approximation failed";
      return nullptr;
    }
    return wrap(BRepBuilderAPI_MakeFace(builder->Surface(), Precision::Confusion()).Face());
  });
}

// Face.make_surface_from_curves: BRepFill::Face of two edges, BRepFill::Shell
// of two wires.
void *tp_ruled_surface(const void *a, const void *b) {
  return guard("make_surface_from_curves", (void *)nullptr, [&] {
    if (S(a).ShapeType() == TopAbs_WIRE)
      return wrap(BRepFill::Shell(TopoDS::Wire(S(a)), TopoDS::Wire(S(b))));
    return wrap(BRepFill::Face(TopoDS::Edge(S(a)), TopoDS::Edge(S(b))));
  });
}

// --- sewing and shells ------------------------------------------------------------

void *tp_sew_faces(const void *const *faces, int faces_count, double tolerance) {
  return guard("sew_faces", (void *)nullptr, [&] {
    std::vector<TopoDS_Shape> list;
    for (int i = 0; i < faces_count; ++i) list.push_back(S(faces[i]));
    return wrap(sew(list, tolerance));
  });
}

// build123d's _make_topods_shell.
void *tp_make_shell(const void *const *faces, int faces_count, double tolerance) {
  return guard("make_shell", (void *)nullptr, [&]() -> void * {
    if (faces_count == 0) {
      g_error = "a shell needs at least one face";
      return nullptr;
    }
    if (faces_count == 1) {
      TopoDS_Shell shell;
      BRep_Builder builder;
      builder.MakeShell(shell);
      builder.Add(shell, S(faces[0]));
      return wrap(shell);
    }
    std::vector<TopoDS_Shape> list;
    for (int i = 0; i < faces_count; ++i) list.push_back(S(faces[i]));
    TopoDS_Shape sewn = sew(list, tolerance);
    if (sewn.ShapeType() != TopAbs_SHELL) {
      g_error = "the faces do not sew into one connected shell";
      return nullptr;
    }
    return wrap(sewn);
  });
}

// Shape.is_manifold.
int tp_is_manifold(const void *s) {
  return guard("is_manifold", 0, [&] {
    std::vector<TopoDS_Shape> stack;
    if (S(s).ShapeType() == TopAbs_COMPOUND) {
      for (TopoDS_Iterator it(S(s)); it.More(); it.Next()) stack.push_back(it.Value());
    } else {
      stack.push_back(S(s));
    }
    for (const auto &shape : stack) {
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

// Shell.volume of a manifold shell.
double tp_shell_volume(const void *s) {
  return guard("shell_volume", 0.0, [&] {
    TopoDS_Solid solid = ShapeFix_Solid().SolidFromShell(TopoDS::Shell(S(s)));
    GProp_GProps props;
    BRepGProp::VolumeProperties(solid, props);
    return props.Mass();
  });
}

// --- offsets, fillets, chamfers ------------------------------------------------------

// Mixin2D.offset: the face or shell moved along its normals.
void *tp_surface_offset(const void *s, double amount, double tolerance) {
  return guard("offset", (void *)nullptr, [&]() -> void * {
    BRepOffset_MakeOffset builder;
    builder.Initialize(S(s), amount, tolerance, BRepOffset_Skin, true, false,
                       GeomAbs_Intersection, false, true);
    builder.MakeOffsetShape();
    TopoDS_Shape result = builder.Shape();
    if (result.IsNull()) {
      g_error = "offset produced nothing";
      return nullptr;
    }
    return wrap(result);
  });
}

// One call of the planar offset of a closed wire (kind 0 arc, 1
// intersection, 2 tangent): a compound of the wires it returns.
void *tp_offset_wire_2d(const void *w, double distance, int kind) {
  return guard("offset_wire_2d", (void *)nullptr, [&]() -> void * {
    static const GeomAbs_JoinType joins[] = {GeomAbs_Arc, GeomAbs_Intersection, GeomAbs_Tangent};
    TopoDS_Wire wire = TopoDS::Wire(S(w));
    std::vector<TopoDS_Shape> edges;
    for (BRepTools_WireExplorer ex(wire); ex.More(); ex.Next()) edges.push_back(ex.Current());
    if (edges.size() == 1) {
      // the kernel's offset goes wrong on a wire of a single edge
      BRepAdaptor_Curve c(TopoDS::Edge(edges[0]));
      double first = c.FirstParameter(), last = c.LastParameter();
      double mid = (first + last) / 2;
      double loc_first, loc_last;
      Handle(Geom_Curve) curve = BRep_Tool::Curve(TopoDS::Edge(edges[0]), loc_first, loc_last);
      TopoDS_Edge e1 = BRepBuilderAPI_MakeEdge(curve, loc_first, (loc_first + loc_last) / 2);
      TopoDS_Edge e2 = BRepBuilderAPI_MakeEdge(curve, (loc_first + loc_last) / 2, loc_last);
      (void)mid;
      TopLoc_Location loc = edges[0].Location();
      BRepBuilderAPI_MakeWire mw(TopoDS::Edge(e1.Moved(loc)), TopoDS::Edge(e2.Moved(loc)));
      wire = mw.Wire();
    }
    BRepOffsetAPI_MakeOffset builder;
    builder.Init(joins[kind]);
    builder.AddWire(wire);
    try {
      builder.Perform(distance);
    } catch (const Standard_Failure &) {
      g_error = "2D offset failed";
      return nullptr;
    }
    if (!builder.IsDone() || builder.Shape().IsNull()) {
      g_error = "2D offset failed";
      return nullptr;
    }
    std::vector<TopoDS_Shape> wires;
    for (TopExp_Explorer ex(builder.Shape(), TopAbs_WIRE); ex.More(); ex.Next())
      wires.push_back(ex.Current());
    return wrap(compound_of(wires));
  });
}

// Wire.fillet_2d by BRepFilletAPI_MakeFillet2d on the planar face of the
// wire: the filleted face's outer wire.
void *tp_wire_fillet_2d(const void *w, const void *const *vertices, int vertices_count,
                        double radius) {
  return guard("fillet_2d", (void *)nullptr, [&]() -> void * {
    TopoDS_Face face = face_of_wire(TopoDS::Wire(S(w)));
    BRepFilletAPI_MakeFillet2d builder(face);
    for (int i = 0; i < vertices_count; ++i) {
      TopoDS_Vertex v;
      if (!find_vertex(face, S(vertices[i]), v)) {
        g_error = "Could not find fillet vertex on wire";
        return nullptr;
      }
      builder.AddFillet(v, radius);
    }
    builder.Build();
    if (!builder.IsDone()) {
      g_error = "Cannot fillet at this location";
      return nullptr;
    }
    ShapeFix_Shape fix(builder.Shape());
    fix.Perform();
    TopoDS_Shape filleted = fix.Shape();
    if (filleted.ShapeType() != TopAbs_FACE) {
      g_error = "An internal error occurred creating the fillet";
      return nullptr;
    }
    return wrap(BRepTools::OuterWire(TopoDS::Face(filleted)));
  });
}

// Wire.chamfer_2d: `reference` (when has_reference) is the edge the first
// distance is measured along.
void *tp_wire_chamfer_2d(const void *w, const void *const *vertices, int vertices_count,
                         double d1, double d2, const void *reference, int has_reference) {
  return guard("chamfer_2d", (void *)nullptr, [&]() -> void * {
    TopoDS_Face face = face_of_wire(TopoDS::Wire(S(w)));
    BRepFilletAPI_MakeFillet2d builder(face);
    TopTools_IndexedDataMapOfShapeListOfShape map;
    TopExp::MapShapesAndAncestors(face, TopAbs_VERTEX, TopAbs_EDGE, map);
    for (int i = 0; i < vertices_count; ++i) {
      TopoDS_Vertex v;
      if (!find_vertex(face, S(vertices[i]), v)) {
        g_error = "Could not find chamfer vertex on wire";
        return nullptr;
      }
      const TopTools_ListOfShape &edges = map.FindFromKey(v);
      TopoDS_Edge e1 = TopoDS::Edge(edges.First()), e2 = TopoDS::Edge(edges.Last());
      if (has_reference) {
        if (same_edge(e1, S(reference))) {
        } else if (same_edge(e2, S(reference))) {
          std::swap(e1, e2);
        } else {
          g_error = "reference edge not in edges";
          return nullptr;
        }
      }
      builder.AddChamfer(e1, e2, d1, d2);
    }
    builder.Build();
    if (!builder.IsDone()) {
      g_error = "Cannot chamfer at this location";
      return nullptr;
    }
    ShapeFix_Shape fix(builder.Shape());
    fix.Perform();
    TopoDS_Shape chamfered = fix.Shape();
    if (chamfered.ShapeType() != TopAbs_FACE) {
      g_error = "An internal error occurred creating the chamfer";
      return nullptr;
    }
    return wrap(BRepTools::OuterWire(TopoDS::Face(chamfered)));
  });
}

// --- split, intersect, project ------------------------------------------------------

// Mixin2D.split_by_perimeter: the perimeter's edges are split where they
// cross a seam of the shape, then BRepFeat_SplitShape divides the shape.
// A compound of two compounds: the left faces and the right faces.
void *tp_split_by_perimeter(const void *s, const void *const *edges, int edges_count,
                            double tolerance) {
  return guard("split_by_perimeter", (void *)nullptr, [&] {
    const TopoDS_Shape &shape = S(s);
    std::vector<TopoDS_Edge> seams;
    for (TopExp_Explorer fx(shape, TopAbs_FACE); fx.More(); fx.Next()) {
      TopoDS_Face face = TopoDS::Face(fx.Current());
      for (TopExp_Explorer ex(face, TopAbs_EDGE); ex.More(); ex.Next())
        if (ShapeAnalysis_Edge().IsSeam(TopoDS::Edge(ex.Current()), face))
          seams.push_back(TopoDS::Edge(ex.Current()));
    }
    TopTools_SequenceOfShape perimeter;
    for (int i = 0; i < edges_count; ++i) {
      TopoDS_Edge edge = TopoDS::Edge(S(edges[i]));
      gp_Pnt ends[2] = {BRep_Tool::Pnt(TopExp::FirstVertex(edge)),
                        BRep_Tool::Pnt(TopExp::LastVertex(edge))};
      std::vector<gp_Pnt> cuts;
      for (const auto &seam : seams) {
        BRepAlgoAPI_Section section(edge, seam);
        section.Build();
        if (!section.IsDone()) continue;
        for (TopExp_Explorer vx(section.Shape(), TopAbs_VERTEX); vx.More(); vx.Next()) {
          gp_Pnt p = BRep_Tool::Pnt(TopoDS::Vertex(vx.Current()));
          if (p.Distance(ends[0]) <= tolerance || p.Distance(ends[1]) <= tolerance) continue;
          bool known = false;
          for (const auto &q : cuts) known = known || q.Distance(p) <= tolerance;
          if (!known) cuts.push_back(p);
        }
      }
      if (cuts.empty()) {
        perimeter.Append(edge);
        continue;
      }
      BOPAlgo_Splitter splitter;
      splitter.AddArgument(edge);
      for (const auto &p : cuts) splitter.AddTool(BRepBuilderAPI_MakeVertex(p).Vertex());
      splitter.Perform();
      for (TopExp_Explorer ex(splitter.Shape(), TopAbs_EDGE); ex.More(); ex.Next())
        perimeter.Append(ex.Current());
    }
    BRepFeat_SplitShape splitter(shape);
    splitter.Add(perimeter);
    splitter.Build();
    std::vector<TopoDS_Shape> left, right;
    for (const auto &f : splitter.Left())
      if (!f.IsNull()) left.push_back(f);
    for (const auto &f : splitter.Right())
      if (!f.IsNull()) right.push_back(f);
    return wrap(compound_of({compound_of(left), compound_of(right)}));
  });
}

// Mixin2D.find_intersection_points: buffer of (point, normal) per hit,
// ordered along the axis; returns the number of hits.
int tp_axis_intersections(const void *s, double *axis, double tolerance) {
  return guard("find_intersection_points", -1, [&] {
    gp_Ax1 ax(pnt_at(axis), gp_Dir(axis[3], axis[4], axis[5]));
    gp_Lin line = gce_MakeLin(ax).Value();
    BRepIntCurveSurface_Inter inter;
    inter.Init(S(s), line, tolerance);
    struct Hit {
      double along;
      gp_Pnt p;
      gp_Vec n;
    };
    std::vector<Hit> hits;
    for (; inter.More(); inter.Next()) {
      gp_Pnt p = inter.Pnt();
      double along = gp_Vec(ax.Location(), p).Dot(gp_Vec(ax.Direction()));
      gp_Vec n = normal_at_point(inter.Face(), p);
      if (n.Magnitude() > 0) n.Normalize();
      hits.push_back({along, p, n});
    }
    std::stable_sort(hits.begin(), hits.end(),
                     [](const Hit &a, const Hit &b) { return a.along < b.along; });
    g_buffer.clear();
    for (const auto &h : hits) {
      g_buffer.push_back(h.p.X());
      g_buffer.push_back(h.p.Y());
      g_buffer.push_back(h.p.Z());
      g_buffer.push_back(h.n.X());
      g_buffer.push_back(h.n.Y());
      g_buffer.push_back(h.n.Z());
    }
    return (int)hits.size();
  });
}

// BRepAlgoAPI_Section of two shapes.
void *tp_section(const void *a, const void *b) {
  return guard("section", (void *)nullptr, [&]() -> void * {
    BRepAlgoAPI_Section section(S(a), S(b));
    section.Build();
    if (!section.IsDone()) {
      g_error = "section failed";
      return nullptr;
    }
    return wrap(section.Shape());
  });
}

// The contact points of two shapes within a tolerance (BRepExtrema), as a
// buffer of xyz; returns their number.
int tp_contact_points(const void *a, const void *b, double tolerance) {
  return guard("contact_points", -1, [&] {
    BRepExtrema_DistShapeShape extrema;
    extrema.SetDeflection(tolerance * 1e-3);
    extrema.LoadS1(S(a));
    extrema.LoadS2(S(b));
    extrema.Perform();
    g_buffer.clear();
    int count = 0;
    if (extrema.IsDone() && extrema.Value() <= tolerance) {
      for (int i = 1; i <= extrema.NbSolution(); ++i) {
        gp_Pnt p1 = extrema.PointOnShape1(i), p2 = extrema.PointOnShape2(i);
        if (p1.Distance(p2) > tolerance) continue;
        g_buffer.push_back(p1.X());
        g_buffer.push_back(p1.Y());
        g_buffer.push_back(p1.Z());
        ++count;
      }
    }
    return count;
  });
}

// The faces of `target` met by the profile swept along `direction` (the
// core of build123d's _project_profile_by_extrusion before sewing): the
// target's faces in the common of the target and the extrusion, untouched
// or rebuilt, within the extrusion's box.
void *tp_project_faces(const void *profile, const void *target, double *direction) {
  return guard("project_to_shape", (void *)nullptr, [&]() -> void * {
    TopoDS_Shape extrusion =
        BRepPrimAPI_MakePrism(S(profile), gp_Vec(direction[0], direction[1], direction[2]))
            .Shape();
    TopTools_ListOfShape args, tools;
    args.Append(S(target));
    tools.Append(extrusion);
    BRepAlgoAPI_Common op;
    op.SetArguments(args);
    op.SetTools(tools);
    op.SetRunParallel(k_parallel);
    op.Build();
    std::vector<TopoDS_Shape> found;
    if (!op.IsDone() || op.Shape().IsNull()) return wrap(compound_of(found));
    TopTools_IndexedMapOfShape result_faces, from_target;
    TopExp::MapShapes(op.Shape(), TopAbs_FACE, result_faces);
    for (TopExp_Explorer ex(S(target), TopAbs_FACE); ex.More(); ex.Next()) {
      const TopoDS_Shape &f = ex.Current();
      if (op.IsDeleted(f)) continue;
      const TopTools_ListOfShape &modified = op.Modified(f);
      if (modified.IsEmpty())
        from_target.Add(f);
      else
        for (const auto &m : modified) from_target.Add(m);
    }
    Bnd_Box column;
    BRepBndLib::Add(extrusion, column);
    double cx0, cy0, cz0, cx1, cy1, cz1;
    column.Get(cx0, cy0, cz0, cx1, cy1, cz1);
    for (int i = 1; i <= result_faces.Extent(); ++i) {
      const TopoDS_Shape &f = result_faces(i);
      if (!from_target.Contains(f)) continue;
      Bnd_Box box;
      BRepBndLib::AddOptimal(f, box);
      double x0, y0, z0, x1, y1, z1;
      box.Get(x0, y0, z0, x1, y1, z1);
      double t = 1e-6;
      if (x0 < cx0 - t || y0 < cy0 - t || z0 < cz0 - t || x1 > cx1 + t || y1 > cy1 + t ||
          z1 > cz1 + t)
        continue;
      found.push_back(f);
    }
    return wrap(compound_of(found));
  });
}

// --- sweeps of 1D profiles ------------------------------------------------------

// Face.sweep / Shell.sweep / sweep_multi: the profiles (as wires) along the
// path; transition -1 leaves the builder's default.
void *tp_sweep_profiles(const void *const *profiles, int profiles_count, const void *path,
                        int transition, int frame, double *direction, const void *aux,
                        double tolerance) {
  return guard("sweep", (void *)nullptr, [&]() -> void * {
    BRepOffsetAPI_MakePipeShell builder(wire_of(S(path)));
    if (!set_sweep_mode(builder, frame, direction, S(aux))) return nullptr;
    builder.SetTolerance(tolerance, tolerance, 1e-2);
    for (int i = 0; i < profiles_count; ++i) builder.Add(wire_of(S(profiles[i])), false, false);
    if (transition >= 0) {
      static const BRepBuilderAPI_TransitionMode modes[] = {
          BRepBuilderAPI_Transformed, BRepBuilderAPI_RoundCorner, BRepBuilderAPI_RightCorner};
      builder.SetTransitionMode(modes[transition]);
    }
    builder.Build();
    return wrap(builder.Shape());
  });
}

void *tp_revolve_wire(const void *s, double *axis, double angle) {
  return guard("revolve", (void *)nullptr, [&] {
    gp_Ax1 ax(pnt_at(axis), gp_Dir(axis[3], axis[4], axis[5]));
    return wrap(BRepPrimAPI_MakeRevol(wire_of(S(s)), ax, angle * k_deg, true).Shape());
  });
}

}  // extern "C"
