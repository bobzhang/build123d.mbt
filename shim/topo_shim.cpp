// OpenCascade operations for the MoonBit topology package. Each function
// wraps one OpenCascade call the way build123d (via OCP) makes it, so the
// logic around it can stay in MoonBit. Declarations: topo_api.h (generated
// by tools/gen_ffi.py, which also documents every function).

#include "shim_common.hpp"
#include "topo_api.h"

#include <cstring>
#include <functional>
#include <unordered_map>
#include <vector>

#include <BOPAlgo_GlueEnum.hxx>
#include <BRepBuilderAPI_MakeEdge.hxx>
#include <BRepBuilderAPI_MakeFace.hxx>
#include <BRepBuilderAPI_MakePolygon.hxx>
#include <BRepBuilderAPI_MakeWire.hxx>
#include <BRepLib.hxx>
#include <BRepLib_FindSurface.hxx>
#include <BRepOffsetAPI_MakePipeShell.hxx>
#include <BRepOffsetAPI_ThruSections.hxx>
#include <BRepPrimAPI_MakePrism.hxx>
#include <BRepPrimAPI_MakeRevol.hxx>
#include <BRepTools_ReShape.hxx>
#include <GC_MakeArcOfCircle.hxx>
#include <GC_MakeArcOfEllipse.hxx>
#include <GeomAPI_Interpolate.hxx>
#include <Geom2d_Line.hxx>
#include <Geom2d_TrimmedCurve.hxx>
#include <Geom_BezierCurve.hxx>
#include <Geom_TrimmedCurve.hxx>
#include <ShapeFix_Face.hxx>
#include <TColStd_Array1OfReal.hxx>
#include <TColStd_HArray1OfBoolean.hxx>
#include <TColStd_HArray1OfReal.hxx>
#include <TColgp_Array1OfPnt.hxx>
#include <TColgp_Array1OfVec.hxx>
#include <TColgp_HArray1OfPnt.hxx>
#include <gp_Ax3.hxx>
#include <gp_Circ.hxx>
#include <gp_Elips.hxx>
#include <gp_Pln.hxx>
#include <gp_Vec2d.hxx>
#include <cmath>
#include <memory>
#include <Message.hxx>
#include <Message_Messenger.hxx>
#include <Message_PrinterOStream.hxx>
#include <BRepAdaptor_Curve.hxx>
#include <BRepAdaptor_Surface.hxx>
#include <BRepAlgoAPI_BooleanOperation.hxx>
#include <BRepAlgoAPI_Common.hxx>
#include <BRepAlgoAPI_Cut.hxx>
#include <BRepAlgoAPI_Fuse.hxx>
#include <BRepBndLib.hxx>
#include <BRepBuilderAPI_MakeVertex.hxx>
#include <BRepBuilderAPI_Transform.hxx>
#include <BRepCheck_Analyzer.hxx>
#include <BRepExtrema_DistShapeShape.hxx>
#include <BRepFilletAPI_MakeChamfer.hxx>
#include <BRepFilletAPI_MakeFillet.hxx>
#include <BRepGProp.hxx>
#include <BRepGProp_Face.hxx>
#include <BRepMesh_IncrementalMesh.hxx>
#include <BRepPrimAPI_MakeBox.hxx>
#include <BRepPrimAPI_MakeCone.hxx>
#include <BRepPrimAPI_MakeCylinder.hxx>
#include <BRepPrimAPI_MakeSphere.hxx>
#include <BRepPrimAPI_MakeTorus.hxx>
#include <BRepPrimAPI_MakeWedge.hxx>
#include <BRepTools.hxx>
#include <BRepTools_WireExplorer.hxx>
#include <BRep_Tool.hxx>
#include <Bnd_Box.hxx>
#include <GCPnts_AbscissaPoint.hxx>
#include <GCPnts_TangentialDeflection.hxx>
#include <Poly_Triangulation.hxx>
#include <algorithm>
#include <GeomAdaptor_Surface.hxx>
#include <GeomLib_IsPlanarSurface.hxx>
#include <Geom_ConicalSurface.hxx>
#include <Geom_CylindricalSurface.hxx>
#include <Geom_OffsetSurface.hxx>
#include <Geom_RectangularTrimmedSurface.hxx>
#include <Geom_SphericalSurface.hxx>
#include <Geom_SurfaceOfRevolution.hxx>
#include <Geom_ToroidalSurface.hxx>
#include <GProp_GProps.hxx>
#include <GProp_PrincipalProps.hxx>
#include <IFSelect_ReturnStatus.hxx>
#include <Interface_Static.hxx>
#include <NCollection_Map.hxx>
#include <STEPControl_Writer.hxx>
#include <ShapeFix_Shape.hxx>
#include <ShapeUpgrade_UnifySameDomain.hxx>
#include <StlAPI_Writer.hxx>
#include <TopExp.hxx>
#include <TopExp_Explorer.hxx>
#include <TopLoc_Location.hxx>
#include <TopTools_IndexedDataMapOfShapeListOfShape.hxx>
#include <TopTools_ListOfShape.hxx>
#include <TopTools_ShapeMapHasher.hxx>
#include <TopoDS.hxx>
#include <TopoDS_Builder.hxx>
#include <TopoDS_Compound.hxx>
#include <TopoDS_Iterator.hxx>
#include <gp_Ax1.hxx>
#include <gp_Ax2.hxx>
#include <gp_Mat.hxx>
#include <gp_Trsf.hxx>
#include <gp_XYZ.hxx>

namespace shim {
thread_local std::string g_error;
std::atomic<long> g_live{0};

// OpenCascade prints progress (e.g. STEP transfer statistics) to stdout by
// default; a library should stay quiet, so drop the console printers.
struct QuietOcct {
  QuietOcct() {
    Message::DefaultMessenger()->RemovePrinters(STANDARD_TYPE(Message_PrinterOStream));
  }
} g_quiet;
}  // namespace shim

using namespace shim;

namespace {

// OpenCascade's parallel algorithms need threads, which a WebAssembly build
// for an ordinary web page (no cross-origin isolation) does not have.
#ifdef __EMSCRIPTEN__
constexpr bool k_parallel = false;
#else
constexpr bool k_parallel = true;
#endif

// ---------------------------------------------------------------------------
// Locations cross the boundary as the raw parts of a gp_Trsf (scale, the 3x3
// matrix without the scale, the translation) so nothing is renormalised on
// the way. gp_Trsf has no setter for its parts, so they are copied through a
// struct with the same members in the same order.

struct TrsfParts {
  Standard_Real scale;
  gp_TrsfForm shape;
  gp_Mat matrix;
  gp_XYZ loc;
};
static_assert(sizeof(TrsfParts) == sizeof(gp_Trsf), "gp_Trsf layout changed");

gp_Trsf trsf_from(const double *p) {
  TrsfParts t;
  t.scale = p[0];
  for (int r = 0; r < 3; ++r)
    for (int c = 0; c < 3; ++c) t.matrix.SetValue(r + 1, c + 1, p[1 + 3 * r + c]);
  t.loc.SetCoord(p[10], p[11], p[12]);
  bool unit_matrix = true;
  for (int r = 0; r < 3; ++r)
    for (int c = 0; c < 3; ++c)
      if (p[1 + 3 * r + c] != (r == c ? 1.0 : 0.0)) unit_matrix = false;
  bool no_move = p[10] == 0.0 && p[11] == 0.0 && p[12] == 0.0;
  // build123d's Location() is gp_Identity, which TopLoc_Location stores as no
  // location at all; any other value is a real transformation.
  if (p[0] == 1.0 && unit_matrix)
    t.shape = no_move ? gp_Identity : gp_Translation;
  else if (p[0] == 1.0)
    t.shape = gp_Rotation;
  else
    t.shape = gp_CompoundTrsf;
  gp_Trsf out;
  std::memcpy(static_cast<void *>(&out), &t, sizeof out);
  return out;
}

void trsf_to(const gp_Trsf &trsf, double *p) {
  TrsfParts t;
  std::memcpy(&t, static_cast<const void *>(&trsf), sizeof t);
  p[0] = t.scale;
  for (int r = 0; r < 3; ++r)
    for (int c = 0; c < 3; ++c) p[1 + 3 * r + c] = t.matrix.Value(r + 1, c + 1);
  p[10] = t.loc.X();
  p[11] = t.loc.Y();
  p[12] = t.loc.Z();
}

// The copy above relies on gp_Trsf's private layout: check it once at load.
struct TrsfLayoutCheck {
  TrsfLayoutCheck() {
    gp_Trsf a;
    a.SetRotation(gp_Ax1(gp_Pnt(1, 2, 3), gp_Dir(0.3, -0.4, 0.8)), 0.7);
    a.SetScaleFactor(1.5);
    double p[13];
    trsf_to(a, p);
    gp_Trsf b = trsf_from(p);
    for (int r = 1; r <= 3; ++r)
      for (int c = 1; c <= 4; ++c)
        if (a.Value(r, c) != b.Value(r, c)) std::abort();
  }
} g_trsf_layout_check;

TopLoc_Location loc_from(const double *p) { return TopLoc_Location(trsf_from(p)); }

// A plane as gp_Ax2: origin, z direction, x direction.
gp_Ax2 ax2_from(const double *p) {
  return gp_Ax2(gp_Pnt(p[0], p[1], p[2]), gp_Dir(p[3], p[4], p[5]), gp_Dir(p[6], p[7], p[8]));
}

TopoDS_Compound compound_of(const std::vector<TopoDS_Shape> &shapes) {
  TopoDS_Compound comp;
  TopoDS_Builder builder;
  builder.MakeCompound(comp);
  for (const auto &s : shapes) builder.Add(comp, s);
  return comp;
}

TopTools_ListOfShape list_of(const void *const *items, int n) {
  TopTools_ListOfShape out;
  for (int i = 0; i < n; ++i) out.Append(S(items[i]));
  return out;
}

void put_xyz(double *out, const gp_XYZ &p) {
  out[0] = p.X();
  out[1] = p.Y();
  out[2] = p.Z();
}

std::vector<TopoDS_Shape> unique_entities(const TopoDS_Shape &s, TopAbs_ShapeEnum kind) {
  std::vector<TopoDS_Shape> out;
  std::unordered_map<size_t, size_t> slot;
  for (TopExp_Explorer ex(s, kind); ex.More(); ex.Next()) {
    size_t h = std::hash<TopoDS_Shape>{}(ex.Current());
    auto found = slot.find(h);
    if (found == slot.end()) {
      slot.emplace(h, out.size());
      out.push_back(ex.Current());
    } else {
      out[found->second] = ex.Current();
    }
  }
  return out;
}

// Results of variable size wait here until tp_buffer copies them out.
thread_local std::vector<double> g_buffer;

// build123d's Shape.mesh: triangulate unless already triangulated finely
// enough.
void mesh(const TopoDS_Shape &s, double tolerance, double angular_tolerance) {
  if (!BRepTools::Triangulation(s, tolerance))
    BRepMesh_IncrementalMesh(s, tolerance, true, angular_tolerance, k_parallel);
}

bool props(const TopoDS_Shape &s, int kind, GProp_GProps &g) {
  switch (kind) {
    case 0: BRepGProp::LinearProperties(s, g); return true;
    case 1: BRepGProp::SurfaceProperties(s, g); return true;
    case 2: BRepGProp::VolumeProperties(s, g); return true;
    default: g_error = "unknown property kind"; return false;
  }
}

}  // namespace

extern "C" {

// --- runtime ----------------------------------------------------------------

const char *tp_last_error(void) { return g_error.c_str(); }

long tp_live_shapes(void) { return g_live.load(); }

void tp_shape_free(void *s) {
  if (!s) return;
  --g_live;
  delete static_cast<TopoDS_Shape *>(s);
}

// --- structure --------------------------------------------------------------

void *tp_empty_compound(void) {
  return guard("empty_compound", (void *)nullptr, [&] { return wrap(compound_of({})); });
}

void *tp_make_compound(const void *const *items, int items_count) {
  return guard("make_compound", (void *)nullptr, [&] {
    std::vector<TopoDS_Shape> shapes;
    for (int i = 0; i < items_count; ++i) shapes.push_back(S(items[i]));
    return wrap(compound_of(shapes));
  });
}

int tp_nb_children(const void *s) {
  return guard("nb_children", -1, [&] { return S(s).NbChildren(); });
}

void *tp_child(const void *s, int index) {
  return guard("child", (void *)nullptr, [&]() -> void * {
    int i = 0;
    for (TopoDS_Iterator it(S(s)); it.More(); it.Next(), ++i)
      if (i == index) return wrap(it.Value());
    g_error = "child: index out of range";
    return nullptr;
  });
}

// build123d's _topods_entities: explore, keyed by hash(shape) in a dict, so a
// shape met again keeps its first position but takes the later value.
void *tp_entities(const void *s, int kind) {
  return guard("entities", (void *)nullptr,
               [&] { return wrap(compound_of(unique_entities(S(s), (TopAbs_ShapeEnum)kind))); });
}

// Wire.edges(): BRepTools_WireExplorer order, then any edge it missed.
void *tp_wire_edges(const void *s) {
  return guard("wire_edges", (void *)nullptr, [&] {
    std::vector<TopoDS_Shape> out;
    NCollection_Map<TopoDS_Shape, TopTools_ShapeMapHasher> explored;
    for (BRepTools_WireExplorer ex(TopoDS::Wire(S(s))); ex.More(); ex.Next()) {
      explored.Add(ex.Current());
      out.push_back(ex.Current());
    }
    for (TopExp_Explorer ex(S(s), TopAbs_EDGE); ex.More(); ex.Next())
      if (explored.Add(ex.Current())) out.push_back(ex.Current());
    return wrap(compound_of(out));
  });
}

int tp_shape_type(const void *s) {
  return guard("shape_type", -1, [&] { return S(s).IsNull() ? -1 : (int)S(s).ShapeType(); });
}

int tp_is_same(const void *a, const void *b) {
  return guard("is_same", 0, [&] { return (int)S(a).IsSame(S(b)); });
}

int tp_is_equal(const void *a, const void *b) {
  return guard("is_equal", 0, [&] { return (int)S(a).IsEqual(S(b)); });
}

long long tp_hash(const void *s) {
  return guard("hash", 0LL, [&] { return (long long)std::hash<TopoDS_Shape>{}(S(s)); });
}

int tp_orientation(const void *s) {
  return guard("orientation", -1, [&] { return (int)S(s).Orientation(); });
}

void *tp_oriented(const void *s, int orientation) {
  return guard("oriented", (void *)nullptr,
               [&] { return wrap(S(s).Oriented((TopAbs_Orientation)orientation)); });
}

// --- placement --------------------------------------------------------------

void tp_location(const void *s, double *parts) {
  guard("location", 0, [&] {
    trsf_to(S(s).Location().Transformation(), parts);
    return 0;
  });
}

void *tp_located(const void *s, double *parts) {
  return guard("located", (void *)nullptr, [&] { return wrap(S(s).Located(loc_from(parts))); });
}

void *tp_moved(const void *s, double *parts) {
  return guard("moved", (void *)nullptr, [&] { return wrap(S(s).Moved(loc_from(parts))); });
}

void tp_set_location(const void *s, double *parts) {
  guard("set_location", 0, [&] {
    M(s).Location(loc_from(parts));
    return 0;
  });
}

void tp_move(const void *s, double *parts) {
  guard("move", 0, [&] {
    M(s).Move(loc_from(parts));
    return 0;
  });
}

void *tp_transform(const void *s, double *parts, int copy) {
  return guard("transform", (void *)nullptr, [&] {
    BRepBuilderAPI_Transform builder(S(s), trsf_from(parts), copy != 0);
    return wrap(builder.Shape());
  });
}

// build123d's mirror: gp_Trsf::SetMirror(gp_Ax2(origin, z_dir)).
void *tp_mirror(const void *s, double *ax2) {
  return guard("mirror", (void *)nullptr, [&] {
    gp_Trsf t;
    t.SetMirror(gp_Ax2(gp_Pnt(ax2[0], ax2[1], ax2[2]), gp_Dir(ax2[3], ax2[4], ax2[5])));
    BRepBuilderAPI_Transform builder(S(s), t, true);
    return wrap(builder.Shape());
  });
}

void *tp_scale(const void *s, double x, double y, double z, double factor) {
  return guard("scale", (void *)nullptr, [&] {
    gp_Trsf t;
    t.SetScale(gp_Pnt(x, y, z), factor);
    BRepBuilderAPI_Transform builder(S(s), t, true);
    return wrap(builder.Shape());
  });
}

// --- properties ---------------------------------------------------------------

int tp_gprops(const void *s, int kind, double *out) {
  return guard("gprops", 0, [&] {
    GProp_GProps g;
    if (!props(S(s), kind, g)) return 0;
    out[0] = g.Mass();
    put_xyz(out + 1, g.CentreOfMass().XYZ());
    gp_Mat m = g.MatrixOfInertia();
    for (int r = 0; r < 3; ++r)
      for (int c = 0; c < 3; ++c) out[4 + 3 * r + c] = m.Value(r + 1, c + 1);
    g.StaticMoments(out[13], out[14], out[15]);
    return 1;
  });
}

int tp_principal(const void *s, int kind, double *out) {
  return guard("principal", 0, [&] {
    GProp_GProps g;
    if (!props(S(s), kind, g)) return 0;
    GProp_PrincipalProps p = g.PrincipalProperties();
    p.Moments(out[0], out[1], out[2]);
    put_xyz(out + 3, p.FirstAxisOfInertia().XYZ());
    put_xyz(out + 6, p.SecondAxisOfInertia().XYZ());
    put_xyz(out + 9, p.ThirdAxisOfInertia().XYZ());
    return 1;
  });
}

double tp_radius_of_gyration(const void *s, int kind, double *axis) {
  return guard("radius_of_gyration", 0.0, [&] {
    GProp_GProps g;
    if (!props(S(s), kind, g)) return 0.0;
    return g.RadiusOfGyration(
        gp_Ax1(gp_Pnt(axis[0], axis[1], axis[2]), gp_Dir(axis[3], axis[4], axis[5])));
  });
}

// As build123d's BoundBox(shape): drop any mesh, then AddOptimal with its
// defaults, or Add with triangulation.
int tp_bbox(const void *s, int optimal, double *out) {
  return guard("bbox", 0, [&] {
    BRepTools::Clean(S(s));
    Bnd_Box b;
    if (optimal)
      BRepBndLib::AddOptimal(S(s), b);
    else
      BRepBndLib::Add(S(s), b, true);
    if (b.IsVoid()) return 2;
    b.Get(out[0], out[1], out[2], out[3], out[4], out[5]);
    out[6] = b.GetGap();
    return 1;
  });
}

int tp_is_valid(const void *s) {
  return guard("is_valid", 0, [&] {
    BRepCheck_Analyzer check(S(s));
    check.SetParallel(k_parallel);
    return (int)check.IsValid();
  });
}

void *tp_fix(const void *s) {
  return guard("fix", (void *)nullptr, [&] {
    ShapeFix_Shape fix(S(s));
    fix.Perform();
    return wrap(fix.Shape());
  });
}

void *tp_clean(const void *s) {
  return guard("clean", (void *)nullptr, [&] {
    ShapeUpgrade_UnifySameDomain upgrader(S(s), true, true, true);
    upgrader.AllowInternalEdges(false);
    upgrader.Build();
    return wrap(upgrader.Shape());
  });
}

int tp_is_degenerated(const void *edge) {
  return guard("is_degenerated", 0,
               [&] { return (int)BRep_Tool::Degenerated(TopoDS::Edge(S(edge))); });
}

int tp_geom_type(const void *s) {
  return guard("geom_type", -1, [&] {
    switch (S(s).ShapeType()) {
      case TopAbs_EDGE: return (int)BRepAdaptor_Curve(TopoDS::Edge(S(s))).GetType();
      case TopAbs_FACE: return (int)BRepAdaptor_Surface(TopoDS::Face(S(s))).GetType();
      default: return -1;
    }
  });
}

// --- booleans -----------------------------------------------------------------

void *tp_boolean(int op, const void *const *args, int args_count, const void *const *tools,
                 int tools_count, double fuzzy, int glue) {
  return guard("boolean", (void *)nullptr, [&]() -> void * {
    BRepAlgoAPI_Fuse fuse;
    BRepAlgoAPI_Cut cut;
    BRepAlgoAPI_Common common;
    BRepAlgoAPI_BooleanOperation *operation = nullptr;
    switch (op) {
      case 0: operation = &fuse; break;
      case 1: operation = &cut; break;
      case 2: operation = &common; break;
      default: g_error = "boolean: unknown operation"; return nullptr;
    }
    if (glue) operation->SetGlue(BOPAlgo_GlueShift);
    if (fuzzy != 0.0) operation->SetFuzzyValue(fuzzy);
    operation->SetArguments(list_of(args, args_count));
    operation->SetTools(list_of(tools, tools_count));
    operation->SetRunParallel(k_parallel);
    operation->Build();
    return wrap(operation->Shape());
  });
}

int tp_distance(const void *a, const void *b, double *out) {
  return guard("distance", 0, [&] {
    BRepExtrema_DistShapeShape calc;
    calc.LoadS1(S(a));
    calc.LoadS2(S(b));
    calc.Perform();
    out[0] = calc.Value();
    put_xyz(out + 1, calc.PointOnShape1(1).XYZ());
    put_xyz(out + 4, calc.PointOnShape2(1).XYZ());
    return 1;
  });
}

// --- vertex -------------------------------------------------------------------

void *tp_make_vertex(double x, double y, double z) {
  return guard("make_vertex", (void *)nullptr,
               [&] { return wrap(BRepBuilderAPI_MakeVertex(gp_Pnt(x, y, z)).Vertex()); });
}

void tp_vertex_point(const void *s, double *out) {
  guard("vertex_point", 0, [&] {
    put_xyz(out, BRep_Tool::Pnt(TopoDS::Vertex(S(s))).XYZ());
    return 0;
  });
}

// --- edge curves --------------------------------------------------------------

void tp_edge_range(const void *e, double *out) {
  guard("edge_range", 0, [&] {
    BRepAdaptor_Curve c(TopoDS::Edge(S(e)));
    out[0] = c.FirstParameter();
    out[1] = c.LastParameter();
    return 0;
  });
}

double tp_edge_curve_length(const void *e) {
  return guard("edge_curve_length", 0.0, [&] {
    BRepAdaptor_Curve c(TopoDS::Edge(S(e)));
    return GCPnts_AbscissaPoint::Length(c);
  });
}

double tp_edge_param_at_length(const void *e, double length) {
  return guard("edge_param_at_length", 0.0, [&] {
    BRepAdaptor_Curve c(TopoDS::Edge(S(e)));
    return GCPnts_AbscissaPoint(c, length, c.FirstParameter()).Parameter();
  });
}

void tp_edge_d1(const void *e, double u, double *out) {
  guard("edge_d1", 0, [&] {
    BRepAdaptor_Curve c(TopoDS::Edge(S(e)));
    gp_Pnt p;
    gp_Vec v;
    c.D1(u, p, v);
    put_xyz(out, p.XYZ());
    put_xyz(out + 3, v.XYZ());
    return 0;
  });
}

// --- faces --------------------------------------------------------------------

int tp_face_is_planar(const void *f, double tolerance) {
  return guard("face_is_planar", 0, [&] {
    return (int)GeomLib_IsPlanarSurface(BRep_Tool::Surface(TopoDS::Face(S(f))), tolerance)
        .IsPlanar();
  });
}

void tp_face_normal_uv_min(const void *f, double *out) {
  guard("face_normal_uv_min", 0, [&] {
    const TopoDS_Face &face = TopoDS::Face(S(f));
    double u0, u1, v0, v1;
    BRepTools::UVBounds(face, u0, u1, v0, v1);
    gp_Pnt p;
    gp_Vec n;
    BRepGProp_Face(face).Normal(u0, v0, p, n);
    put_xyz(out, p.XYZ());
    put_xyz(out + 3, n.XYZ());
    return 0;
  });
}

// build123d's _topods_face_position.
void tp_face_position(const void *f, double u, double v, double *out) {
  guard("face_position", 0, [&] {
    const TopoDS_Face &face = TopoDS::Face(S(f));
    double u0, u1, v0, v1;
    BRepTools::UVBounds(face, u0, u1, v0, v1);
    put_xyz(out, BRep_Tool::Surface(face)->Value(u0 + u * (u1 - u0), v0 + v * (v1 - v0)).XYZ());
    return 0;
  });
}

// Face.axis_of_rotation: the axis of a cone, cylinder, sphere, torus or
// surface of revolution, looking through trimmed and offset surfaces.
int tp_face_axis_of_rotation(const void *f, double *out) {
  return guard("face_axis_of_rotation", 0, [&] {
    Handle(Geom_Surface) surf = BRep_Tool::Surface(TopoDS::Face(S(f)));
    for (;;) {
      if (auto t = Handle(Geom_RectangularTrimmedSurface)::DownCast(surf))
        surf = t->BasisSurface();
      else if (auto o = Handle(Geom_OffsetSurface)::DownCast(surf))
        surf = o->BasisSurface();
      else
        break;
    }
    gp_Ax1 axis;
    switch (GeomAdaptor_Surface(surf).GetType()) {
      case GeomAbs_Cone: axis = Handle(Geom_ConicalSurface)::DownCast(surf)->Cone().Axis(); break;
      case GeomAbs_Cylinder:
        axis = Handle(Geom_CylindricalSurface)::DownCast(surf)->Cylinder().Axis();
        break;
      case GeomAbs_Sphere: {
        gp_Ax3 ax3 = Handle(Geom_SphericalSurface)::DownCast(surf)->Position();
        axis = gp_Ax1(ax3.Location(), ax3.Direction());
        break;
      }
      case GeomAbs_Torus: axis = Handle(Geom_ToroidalSurface)::DownCast(surf)->Torus().Axis(); break;
      case GeomAbs_SurfaceOfRevolution:
        axis = Handle(Geom_SurfaceOfRevolution)::DownCast(surf)->Axis();
        break;
      default: return 0;
    }
    put_xyz(out, axis.Location().XYZ());
    put_xyz(out + 3, axis.Direction().XYZ());
    return 1;
  });
}

// --- solids -------------------------------------------------------------------

void *tp_make_box(double *ax2, double length, double width, double height) {
  return guard("make_box", (void *)nullptr, [&] {
    return wrap(BRepPrimAPI_MakeBox(ax2_from(ax2), length, width, height).Shape());
  });
}

void *tp_make_cone(double *ax2, double r1, double r2, double height, double angle) {
  return guard("make_cone", (void *)nullptr, [&] {
    return wrap(BRepPrimAPI_MakeCone(ax2_from(ax2), r1, r2, height, angle).Shape());
  });
}

void *tp_make_cylinder(double *ax2, double radius, double height, double angle) {
  return guard("make_cylinder", (void *)nullptr, [&] {
    return wrap(BRepPrimAPI_MakeCylinder(ax2_from(ax2), radius, height, angle).Shape());
  });
}

void *tp_make_sphere(double *ax2, double radius, double angle1, double angle2, double angle3) {
  return guard("make_sphere", (void *)nullptr, [&] {
    return wrap(BRepPrimAPI_MakeSphere(ax2_from(ax2), radius, angle1, angle2, angle3).Shape());
  });
}

void *tp_make_torus(double *ax2, double major, double minor, double angle1, double angle2,
                    double angle3) {
  return guard("make_torus", (void *)nullptr, [&] {
    return wrap(
        BRepPrimAPI_MakeTorus(ax2_from(ax2), major, minor, angle1, angle2, angle3).Shape());
  });
}

void *tp_make_wedge(double *ax2, double dx, double dy, double dz, double xmin, double zmin,
                    double xmax, double zmax) {
  return guard("make_wedge", (void *)nullptr, [&] {
    return wrap(
        BRepPrimAPI_MakeWedge(ax2_from(ax2), dx, dy, dz, xmin, zmin, xmax, zmax).Solid());
  });
}

void *tp_fillet(const void *s, const void *const *edges, int edges_count, double radius) {
  return guard("fillet", (void *)nullptr, [&] {
    BRepFilletAPI_MakeFillet builder(S(s));
    for (int i = 0; i < edges_count; ++i) builder.Add(radius, TopoDS::Edge(S(edges[i])));
    return wrap(builder.Shape());
  });
}

void *tp_chamfer(const void *s, const void *const *edges, int edges_count,
                 const void *const *faces, int faces_count, double d1, double d2) {
  return guard("chamfer", (void *)nullptr, [&]() -> void * {
    if (faces_count != edges_count) {
      g_error = "chamfer: one face is needed per edge";
      return nullptr;
    }
    BRepFilletAPI_MakeChamfer builder(S(s));
    for (int i = 0; i < edges_count; ++i)
      builder.Add(d1, d2, TopoDS::Edge(S(edges[i])), TopoDS::Face(S(faces[i])));
    return wrap(builder.Shape());
  });
}

void *tp_edge_first_face(const void *s, const void *edge) {
  return guard("edge_first_face", (void *)nullptr, [&]() -> void * {
    TopTools_IndexedDataMapOfShapeListOfShape map;
    TopExp::MapShapesAndAncestors(S(s), TopAbs_EDGE, TopAbs_FACE, map);
    const TopTools_ListOfShape *faces = map.Seek(S(edge));
    if (!faces || faces->IsEmpty()) {
      g_error = "edge_first_face: the edge is not on a face of the shape";
      return nullptr;
    }
    return wrap(faces->First());
  });
}

// --- meshing ----------------------------------------------------------------

// build123d's Shape.tessellate: the triangulation of each face, in faces()
// order, placed by the face location; reversed faces flip their triangles.
int tp_tessellate(const void *s, double tolerance, double angular_tolerance) {
  return guard("tessellate", -1, [&] {
    mesh(S(s), tolerance, angular_tolerance);
    std::vector<double> xyz;
    std::vector<double> ijk;
    long offset = 0;
    for (const TopoDS_Shape &f : unique_entities(S(s), TopAbs_FACE)) {
      TopLoc_Location loc;
      const TopoDS_Face &face = TopoDS::Face(f);
      Handle(Poly_Triangulation) poly = BRep_Tool::Triangulation(face, loc);
      if (poly.IsNull()) continue;
      gp_Trsf trsf = loc.Transformation();
      bool reverse = face.Orientation() == TopAbs_REVERSED;
      for (int i = 1; i <= poly->NbNodes(); ++i) {
        gp_Pnt p = poly->Node(i).Transformed(trsf);
        xyz.insert(xyz.end(), {p.X(), p.Y(), p.Z()});
      }
      for (int i = 1; i <= poly->NbTriangles(); ++i) {
        int a, b, c;
        poly->Triangle(i).Get(a, b, c);
        if (reverse) std::swap(b, c);
        ijk.insert(ijk.end(), {double(a + offset - 1), double(b + offset - 1), double(c + offset - 1)});
      }
      offset += poly->NbNodes();
    }
    g_buffer.clear();
    g_buffer.push_back(double(xyz.size() / 3));
    g_buffer.push_back(double(ijk.size() / 3));
    g_buffer.insert(g_buffer.end(), xyz.begin(), xyz.end());
    g_buffer.insert(g_buffer.end(), ijk.begin(), ijk.end());
    return (int)g_buffer.size();
  });
}

// Each non-degenerate edge as a polyline within the given deflections.
int tp_edge_polylines(const void *s, double tolerance, double angular_tolerance) {
  return guard("edge_polylines", -1, [&] {
    g_buffer.assign(1, 0.0);
    for (const TopoDS_Shape &e : unique_entities(S(s), TopAbs_EDGE)) {
      const TopoDS_Edge &edge = TopoDS::Edge(e);
      if (BRep_Tool::Degenerated(edge)) continue;
      BRepAdaptor_Curve curve(edge);
      GCPnts_TangentialDeflection points(curve, angular_tolerance, tolerance);
      g_buffer[0] += 1;
      g_buffer.push_back(points.NbPoints());
      for (int i = 1; i <= points.NbPoints(); ++i) {
        gp_Pnt p = points.Value(i);
        g_buffer.insert(g_buffer.end(), {p.X(), p.Y(), p.Z()});
      }
    }
    return (int)g_buffer.size();
  });
}

void tp_buffer(double *out) {
  std::copy(g_buffer.begin(), g_buffer.end(), out);
}

// --- export -------------------------------------------------------------------

int tp_export_step(const void *s, const char *path) {
  return guard("export_step", 0, [&] {
    STEPControl_Writer writer;
    Interface_Static::SetCVal("write.step.unit", "MM");
    if (writer.Transfer(S(s), STEPControl_AsIs) != IFSelect_RetDone) {
      g_error = "export_step: transfer failed";
      return 0;
    }
    if (writer.Write(path) != IFSelect_RetDone) {
      g_error = std::string("export_step: cannot write ") + path;
      return 0;
    }
    return 1;
  });
}

int tp_export_stl(const void *s, const char *path, double tolerance, double angular_tolerance,
                  int ascii) {
  return guard("export_stl", 0, [&] {
    BRepMesh_IncrementalMesh mesh(S(s), tolerance, true, angular_tolerance, k_parallel);
    StlAPI_Writer writer;
    writer.ASCIIMode() = ascii != 0;
    if (!writer.Write(S(s), path)) {
      g_error = std::string("export_stl: cannot write ") + path;
      return 0;
    }
    return 1;
  });
}


// --- edges and wires (build123d one_d) --------------------------------------

}  // extern "C"

namespace {

constexpr double k_deg = M_PI / 180.0;

gp_Pnt pnt_at(const double *p) { return gp_Pnt(p[0], p[1], p[2]); }

void *edge_of(const Handle(Geom_Curve) & curve) {
  return wrap(BRepBuilderAPI_MakeEdge(curve).Edge());
}

}  // namespace

extern "C" {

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
  return guard("make_helix", (void *)nullptr, [&] {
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

}  // extern "C"

namespace {

TopoDS_Wire fixed_wire(const TopoDS_Shape &w) {
  ShapeFix_Shape fix(w);
  fix.Perform();
  return TopoDS::Wire(fix.Shape());
}

}  // namespace

extern "C" {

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
