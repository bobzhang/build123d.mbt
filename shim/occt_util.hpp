// OpenCascade helpers shared by the shim's translation units.
#pragma once

#include "shim_common.hpp"

#include <cstring>
#include <functional>
#include <unordered_map>
#include <vector>
#include <stdexcept>
#include <BRep_Tool.hxx>
#include <TopoDS.hxx>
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

// A face read from a mesh (import_stl) holds triangles but no surface; the
// surface queries below would dereference a null handle, so refuse it.
inline const TopoDS_Face &surfaced(const void *f) {
  const TopoDS_Face &face = TopoDS::Face(S(f));
  if (BRep_Tool::Surface(face).IsNull())
    throw std::runtime_error("the face has no surface (it is a mesh, as from import_stl)");
  return face;
}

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

inline gp_Trsf trsf_from(const double *p) {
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

inline void trsf_to(const gp_Trsf &trsf, double *p) {
  TrsfParts t;
  std::memcpy(&t, static_cast<const void *>(&trsf), sizeof t);
  p[0] = t.scale;
  for (int r = 0; r < 3; ++r)
    for (int c = 0; c < 3; ++c) p[1 + 3 * r + c] = t.matrix.Value(r + 1, c + 1);
  p[10] = t.loc.X();
  p[11] = t.loc.Y();
  p[12] = t.loc.Z();
}


inline TopLoc_Location loc_from(const double *p) { return TopLoc_Location(trsf_from(p)); }

// A plane as gp_Ax2: origin, z direction, x direction.
inline gp_Ax2 ax2_from(const double *p) {
  return gp_Ax2(gp_Pnt(p[0], p[1], p[2]), gp_Dir(p[3], p[4], p[5]), gp_Dir(p[6], p[7], p[8]));
}

inline TopoDS_Compound compound_of(const std::vector<TopoDS_Shape> &shapes) {
  TopoDS_Compound comp;
  TopoDS_Builder builder;
  builder.MakeCompound(comp);
  for (const auto &s : shapes) builder.Add(comp, s);
  return comp;
}

inline TopTools_ListOfShape list_of(const void *const *items, int n) {
  TopTools_ListOfShape out;
  for (int i = 0; i < n; ++i) out.Append(S(items[i]));
  return out;
}

inline void put_xyz(double *out, const gp_XYZ &p) {
  out[0] = p.X();
  out[1] = p.Y();
  out[2] = p.Z();
}

inline std::vector<TopoDS_Shape> unique_entities(const TopoDS_Shape &s, TopAbs_ShapeEnum kind) {
  std::vector<TopoDS_Shape> out;
  // keyed by the shape itself, so that two shapes whose hashes collide stay
  // apart (TopTools_ShapeMapHasher compares with IsSame)
  std::unordered_map<TopoDS_Shape, size_t, TopTools_ShapeMapHasher, TopTools_ShapeMapHasher> slot;
  for (TopExp_Explorer ex(s, kind); ex.More(); ex.Next()) {
    auto found = slot.find(ex.Current());
    if (found == slot.end()) {
      slot.emplace(ex.Current(), out.size());
      out.push_back(ex.Current());
    } else {
      out[found->second] = ex.Current();
    }
  }
  return out;
}

// Results of variable size wait here until tp_buffer copies them out.
extern thread_local std::vector<double> g_buffer;

// build123d's Shape.mesh: triangulate unless already triangulated finely
// enough.
inline void mesh(const TopoDS_Shape &s, double tolerance, double angular_tolerance) {
  if (!BRepTools::Triangulation(s, tolerance))
    BRepMesh_IncrementalMesh(s, tolerance, true, angular_tolerance, k_parallel);
}

inline bool props(const TopoDS_Shape &s, int kind, GProp_GProps &g) {
  switch (kind) {
    case 0: BRepGProp::LinearProperties(s, g); return true;
    case 1: BRepGProp::SurfaceProperties(s, g); return true;
    case 2: BRepGProp::VolumeProperties(s, g); return true;
    default: g_error = "unknown property kind"; return false;
  }
}


constexpr double k_deg = M_PI / 180.0;

inline gp_Pnt pnt_at(const double *p) { return gp_Pnt(p[0], p[1], p[2]); }

inline void *edge_of(const Handle(Geom_Curve) & curve) {
  return wrap(BRepBuilderAPI_MakeEdge(curve).Edge());
}

inline TopoDS_Wire fixed_wire(const TopoDS_Shape &w) {
  ShapeFix_Shape fix(w);
  fix.Perform();
  return TopoDS::Wire(fix.Shape());
}

}  // namespace shim
