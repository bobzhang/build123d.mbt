// The parameter-space work build123d's miter and relief operations need
// (operations_sheet.py `_remodel_bend`, `_trim_face`, `_onto_surface`): a
// face's boundary laid out on its own (u, v) plane (`Face.uv_face`), a planar
// face's image under an affine flat-to-(u, v) map (`UVFrame.lift`), and a
// uv-plane face written back onto a face's surface (`UVFrame.write_face`).
//
// Only affine maps are handled - those of planes and cylinders, the surfaces
// a sheet is made of - and only shapes that span less than a whole turn of a
// periodic surface: what a sheet's faces are.
#include "occt_util.hpp"
#include "topo_api.h"

#include <BRepBndLib.hxx>
#include <BRepBuilderAPI_Transform.hxx>
#include <BRep_Builder.hxx>
#include <Bnd_Box.hxx>
#include <GeomAPI.hxx>
#include <Geom2dConvert.hxx>
#include <Geom2d_BSplineCurve.hxx>
#include <Geom2d_Circle.hxx>
#include <Geom2d_Ellipse.hxx>
#include <Geom2d_Line.hxx>
#include <Geom2d_TrimmedCurve.hxx>
#include <Geom_Plane.hxx>
#include <Geom_RectangularTrimmedSurface.hxx>
#include <IntTools_FClass2d.hxx>
#include <ShapeExtend_WireData.hxx>
#include <ShapeFix_Wire.hxx>
#include <gp_Ax22d.hxx>
#include <gp_Pnt2d.hxx>

#include <cmath>
#include <stdexcept>
#include <string>

using namespace shim;

namespace {

constexpr double k_tol = 1e-6;  // build123d's TOLERANCE
constexpr double k_same_point = 1e-6;

struct UVError : std::runtime_error {
  explicit UVError(const std::string &what) : std::runtime_error(what) {}
};

// --- Face.uv_face ------------------------------------------------------------

TopoDS_Edge pcurve_edge(const TopoDS_Face &face, const TopoDS_Edge &edge,
                        const Handle(Geom_Surface) & xy) {
  double first, last;
  Handle(Geom2d_Curve) pcurve = BRep_Tool::CurveOnSurface(edge, face, first, last);
  if (pcurve.IsNull()) throw UVError("Unable to convert pcurve to a planar edge");
  BRepBuilderAPI_MakeEdge builder(pcurve, xy, first, last);
  if (!builder.IsDone()) throw UVError("Unable to convert pcurve to a planar edge");
  TopoDS_Edge result = builder.Edge();
  BRepLib::BuildCurves3d(result);
  if (edge.Orientation() == TopAbs_REVERSED) result = TopoDS::Edge(result.Reversed());
  return result;
}

TopoDS_Wire pcurve_wire(const TopoDS_Face &face, const TopoDS_Wire &wire,
                        const Handle(Geom_Surface) & xy) {
  Handle(ShapeExtend_WireData) boundary = new ShapeExtend_WireData();
  for (BRepTools_WireExplorer ex(wire); ex.More(); ex.Next())
    boundary->Add(pcurve_edge(face, ex.Current(), xy));
  // the curves either side of an earlier cut can stop a hair apart
  ShapeFix_Wire fixer;
  fixer.Load(boundary);
  fixer.SetPrecision(k_tol);
  fixer.SetMaxTolerance(k_tol * 100);
  fixer.FixReorder();
  fixer.FixConnected();
  fixer.FixClosed();
  TopoDS_Wire result = fixer.Wire();
  if (result.IsNull()) throw UVError("Unable to assemble UV boundary edges");
  return result;
}

// sheet_utils._uv_topods_face_with_map, without the map
TopoDS_Face uv_face(const TopoDS_Face &source) {
  Handle(Geom_Surface) xy = new Geom_Plane(gp::XOY());
  TopoDS_Wire source_outer = BRepTools::OuterWire(source);
  BRepBuilderAPI_MakeFace builder(fixed_wire(pcurve_wire(source, source_outer, xy)), true);
  for (const auto &w : unique_entities(source, TopAbs_WIRE)) {
    if (w.IsSame(source_outer)) continue;
    builder.Add(fixed_wire(pcurve_wire(source, TopoDS::Wire(w), xy)));
  }
  builder.Build();
  if (!builder.IsDone()) throw UVError("Unable to assemble UV face");
  ShapeFix_Face fixer(builder.Face());
  fixer.FixOrientation();
  fixer.Perform();
  return TopoDS::Face(fixer.Result());
}

// --- UVFrame.lift (uv_write._affine_image) -----------------------------------

// (x, y) -> (a x + b y + u0, c x + d y + v0)
struct Affine {
  double a, b, u0, c, d, v0;
  gp_Pnt2d point(double x, double y) const { return {a * x + b * y + u0, c * x + d * y + v0}; }
  gp_Vec2d linear(double x, double y) const { return {a * x + b * y, c * x + d * y}; }
};

struct Image {
  Handle(Geom2d_Curve) curve;
  double first, last;
};

// _conic_image: L = map @ C, read through its singular value decomposition
Image conic_image(const gp_Ax22d &axes, double major, double minor, double first, double last,
                  const Affine &m) {
  gp_Pnt2d centre = m.point(axes.Location().X(), axes.Location().Y());
  gp_Vec2d cx = m.linear(axes.XDirection().X() * major, axes.XDirection().Y() * major);
  gp_Vec2d cy = m.linear(axes.YDirection().X() * minor, axes.YDirection().Y() * minor);
  // L = [cx cy]; L^T L = [[p, q], [q, r]]
  double p = cx.Dot(cx), q = cx.Dot(cy), r = cy.Dot(cy);
  double mean = (p + r) / 2, spread = std::sqrt(((p - r) / 2) * ((p - r) / 2) + q * q);
  double l1 = mean + spread, l2 = std::max(mean - spread, 0.0);
  gp_Vec2d v1(1, 0);
  if (spread > 1e-15 * std::max(1.0, mean)) {
    // the eigenvector of the larger eigenvalue
    if (std::abs(q) > 1e-300)
      v1 = gp_Vec2d(q, l1 - p);
    else
      v1 = p >= r ? gp_Vec2d(1, 0) : gp_Vec2d(0, 1);
    v1.Normalize();
  }
  gp_Vec2d v2(-v1.Y(), v1.X());
  double s1 = std::sqrt(l1), s2 = std::sqrt(l2);
  if (s2 <= 0) throw UVError("the map flattens a curve of the shape");
  // u_i = L v_i / s_i
  gp_Vec2d u1 = (cx * v1.X() + cy * v1.Y()) / s1;
  gp_Vec2d u2 = (cx * v2.X() + cy * v2.Y()) / s2;
  if (u1.Crossed(u2) < 0) {  // keep the image's axes right-handed
    u2 = -u2;
    v2 = -v2;
  }
  gp_Ax22d image_axes(centre, gp_Dir2d(u1.X(), u1.Y()), gp_Dir2d(u2.X(), u2.Y()));
  Handle(Geom2d_Curve) image;
  if (std::abs(s1 - s2) < 1e-9 * s1)
    image = new Geom2d_Circle(image_axes, s1);
  else
    image = new Geom2d_Ellipse(image_axes, s1, s2);
  // right = V^T: rows v1, v2
  double r00 = v1.X(), r01 = v1.Y(), r10 = v2.X(), r11 = v2.Y();
  double rotation = std::atan2(r10, r00);
  if (r00 * r11 - r01 * r10 > 0) return {image, first + rotation, last + rotation};
  return {image->Reversed(), first - rotation, last - rotation};
}

Image affine_image(const Handle(Geom2d_Curve) & flat, double first, double last,
                   const Affine &m) {
  Handle(Geom2d_Curve) basis = flat;
  if (basis->IsKind(STANDARD_TYPE(Geom2d_TrimmedCurve)))
    basis = Handle(Geom2d_TrimmedCurve)::DownCast(basis)->BasisCurve();
  if (basis->IsKind(STANDARD_TYPE(Geom2d_Line))) {
    Handle(Geom2d_Line) line = Handle(Geom2d_Line)::DownCast(basis);
    gp_Pnt2d start = m.point(line->Location().X(), line->Location().Y());
    gp_Vec2d direction = m.linear(line->Direction().X(), line->Direction().Y());
    double scale = direction.Magnitude();
    Handle(Geom2d_Line) image = new Geom2d_Line(start, gp_Dir2d(direction));
    return {image, first * scale, last * scale};
  }
  if (basis->IsKind(STANDARD_TYPE(Geom2d_Circle))) {
    Handle(Geom2d_Circle) circle = Handle(Geom2d_Circle)::DownCast(basis);
    return conic_image(circle->Position(), circle->Radius(), circle->Radius(), first, last, m);
  }
  if (basis->IsKind(STANDARD_TYPE(Geom2d_Ellipse))) {
    Handle(Geom2d_Ellipse) ellipse = Handle(Geom2d_Ellipse)::DownCast(basis);
    return conic_image(ellipse->Position(), ellipse->MajorRadius(), ellipse->MinorRadius(), first,
                       last, m);
  }
  Handle(Geom2d_BSplineCurve) spline = Geom2dConvert::CurveToBSplineCurve(
      flat->IsKind(STANDARD_TYPE(Geom2d_BSplineCurve)) ? flat
                                                       : new Geom2d_TrimmedCurve(flat, first, last));
  for (int i = 1; i <= spline->NbPoles(); ++i) {
    gp_Pnt2d pole = spline->Pole(i);
    spline->SetPole(i, m.point(pole.X(), pole.Y()));
  }
  return {spline, std::max(first, spline->FirstParameter()),
          std::min(last, spline->LastParameter())};
}

TopoDS_Edge lift_edge(const TopoDS_Edge &edge, const Affine &m) {
  double first, last;
  Handle(Geom_Curve) curve = BRep_Tool::Curve(edge, first, last);
  if (curve.IsNull()) throw UVError("an edge of the shape has no curve");
  Image image = affine_image(GeomAPI::To2d(curve, gp_Pln()), first, last, m);
  Handle(Geom_Curve) exact = GeomAPI::To3d(image.curve, gp_Pln());
  return BRepBuilderAPI_MakeEdge(exact, image.first, image.last).Edge();
}

TopoDS_Wire wire_of(const std::vector<TopoDS_Edge> &edges) {
  BRepBuilderAPI_MakeWire builder;
  for (const auto &e : edges) builder.Add(e);
  if (!builder.IsDone()) throw UVError("could not join the edges into a wire");
  return builder.Wire();
}

TopoDS_Wire lift_wire(const TopoDS_Wire &wire, const Affine &m) {
  std::vector<TopoDS_Edge> edges;
  for (BRepTools_WireExplorer ex(wire); ex.More(); ex.Next()) {
    TopoDS_Edge lifted = lift_edge(ex.Current(), m);
    if (ex.Current().Orientation() == TopAbs_REVERSED) lifted = TopoDS::Edge(lifted.Reversed());
    edges.push_back(lifted);
  }
  return wire_of(edges);
}

// _make_topods_face_from_wires
TopoDS_Face face_from_wires(const TopoDS_Wire &outer, const std::vector<TopoDS_Wire> &inners) {
  BRepBuilderAPI_MakeFace builder(fixed_wire(outer), true);
  for (const auto &inner : inners) builder.Add(fixed_wire(inner));
  builder.Build();
  if (!builder.IsDone()) throw UVError("Cannot build face(s)");
  ShapeFix_Face fixer(builder.Face());
  fixer.FixOrientation();
  fixer.Perform();
  return TopoDS::Face(fixer.Result());
}

TopoDS_Face lift_face(const TopoDS_Face &planar, const Affine &m) {
  TopoDS_Wire outer = BRepTools::OuterWire(planar);
  std::vector<TopoDS_Wire> inners;
  for (const auto &w : unique_entities(planar, TopAbs_WIRE))
    if (!w.IsSame(outer)) inners.push_back(lift_wire(TopoDS::Wire(w), m));
  return face_from_wires(lift_wire(outer, m), inners);
}

// --- UVFrame.write_face ------------------------------------------------------

// _write_edge: a uv-plane edge written onto the surface, its curve the
// pcurve; an iso-curve is built exactly.
TopoDS_Edge write_edge(const TopoDS_Edge &lifted, const Handle(Geom_Surface) & surface) {
  double first, last;
  Handle(Geom_Curve) curve = BRep_Tool::Curve(lifted, first, last);
  if (curve.IsNull()) throw UVError("an edge of the shape has no curve");
  Handle(Geom2d_Curve) pcurve = GeomAPI::To2d(curve, gp_Pln());
  gp_Pnt2d points[5];
  for (int i = 0; i <= 4; ++i) points[i] = pcurve->Value(first + (last - first) * i / 4);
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
    if (iso->IsPeriodic() && 0 < high - low - iso->Period() && high - low - iso->Period() <= 1e-7)
      high = low + iso->Period();
    TopoDS_Edge edge = BRepBuilderAPI_MakeEdge(iso, low, high).Edge();
    double range_first, range_last;
    BRep_Tool::Range(edge, range_first, range_last);
    double shift = range_first - low;
    Handle(Geom2d_Line) line =
        along_v ? new Geom2d_Line(gp_Pnt2d(u, -shift), gp_Dir2d(0.0, 1.0))
                : new Geom2d_Line(gp_Pnt2d(-shift, v), gp_Dir2d(1.0, 0.0));
    BRep_Builder().UpdateEdge(edge, line, surface, TopLoc_Location(), k_tol);
    return start > end ? TopoDS::Edge(edge.Reversed()) : edge;
  }
  TopoDS_Edge edge = BRepBuilderAPI_MakeEdge(pcurve, surface, first, last).Edge();
  if (!BRepLib::BuildCurves3d(edge, 1e-5, GeomAbs_C1, 14, 0))
    throw UVError("could not build the 3D curve of a written edge");
  return edge;
}

// _is_clockwise: a closed wire on Plane.XY running clockwise about z
bool is_clockwise(const TopoDS_Wire &wire) {
  TopoDS_Face face = BRepBuilderAPI_MakeFace(gp_Pln(), wire, false).Face();
  IntTools_FClass2d classifier(face, k_tol);
  return classifier.PerformInfinitePoint() == TopAbs_IN;
}

// _oriented(_write_wire(...))
TopoDS_Wire write_wire(const TopoDS_Wire &lifted, const Handle(Geom_Surface) & surface,
                       bool clockwise) {
  std::vector<TopoDS_Edge> edges;
  for (BRepTools_WireExplorer ex(lifted); ex.More(); ex.Next()) {
    TopoDS_Edge written = write_edge(ex.Current(), surface);
    if (ex.Current().Orientation() == TopAbs_REVERSED)
      written = TopoDS::Edge(written.Reversed());
    edges.push_back(written);
  }
  TopoDS_Wire wire = wire_of(edges);
  if (is_clockwise(lifted) != clockwise) wire = TopoDS::Wire(wire.Reversed());
  return wire;
}

TopoDS_Shape translated(const TopoDS_Shape &shape, double du, double dv) {
  gp_Trsf shift;
  shift.SetTranslation(gp_Vec(du, dv, 0));
  return BRepBuilderAPI_Transform(shape, shift, true).Shape();
}

// UVFrame(target, Matrix()).write_face(lifted) for a face spanning less than
// a whole turn: moved to start inside the surface's range (_from_range_start),
// on the surface trimmed where it runs past the end of a period
// (_trimmed_to), then placed and oriented as the target (_write_face).
TopoDS_Face write_face(const TopoDS_Face &target, TopoDS_Face lifted) {
  TopLoc_Location location;
  Handle(Geom_Surface) surface = BRep_Tool::Surface(target, location);
  double u_start, u_end, v_start, v_end;
  surface->Bounds(u_start, u_end, v_start, v_end);
  Bnd_Box box;
  BRepBndLib::Add(lifted, box);
  double xmin, ymin, zmin, xmax, ymax, zmax;
  box.Get(xmin, ymin, zmin, xmax, ymax, zmax);
  bool u_periodic = surface->IsUPeriodic(), v_periodic = surface->IsVPeriodic();
  double du = 0, dv = 0;
  if (u_periodic) {
    double period = surface->UPeriod();
    if (xmax - xmin >= period - 1e-9) throw UVError("the shape spans a whole turn of the face");
    du = std::floor((xmin - u_start + k_same_point) / period) * period;
  }
  if (v_periodic) {
    double period = surface->VPeriod();
    if (ymax - ymin >= period - 1e-9) throw UVError("the shape spans a whole turn of the face");
    dv = std::floor((ymin - v_start + k_same_point) / period) * period;
  }
  if (du != 0 || dv != 0) {
    lifted = TopoDS::Face(translated(lifted, -du, -dv));
    xmin -= du;
    xmax -= du;
    ymin -= dv;
    ymax -= dv;
  }
  bool past_u = u_periodic && xmax > u_start + surface->UPeriod() + 1e-9;
  bool past_v = v_periodic && ymax > v_start + surface->VPeriod() + 1e-9;
  Handle(Geom_Surface) on = surface;
  if (past_u && past_v)
    on = new Geom_RectangularTrimmedSurface(surface, xmin, xmax, ymin, ymax);
  else if (past_u)
    on = new Geom_RectangularTrimmedSurface(surface, xmin, xmax, true);
  else if (past_v)
    on = new Geom_RectangularTrimmedSurface(surface, ymin, ymax, false);

  TopoDS_Wire outer = BRepTools::OuterWire(lifted);
  BRepBuilderAPI_MakeFace maker(on, write_wire(outer, on, false), true);
  for (const auto &w : unique_entities(lifted, TopAbs_WIRE)) {
    if (w.IsSame(outer)) continue;
    maker.Add(write_wire(TopoDS::Wire(w), on, true));
  }
  if (!maker.IsDone()) throw UVError("could not build the written face");
  TopoDS_Face face = TopoDS::Face(maker.Face().Oriented(target.Orientation()));
  return TopoDS::Face(face.Moved(location));
}

Affine affine_from(const double *m) { return {m[0], m[1], m[2], m[3], m[4], m[5]}; }

template <class F>
void *uv_guard(const char *where, F f) {
  return guard(where, (void *)nullptr, [&]() -> void * {
    try {
      return wrap(f());
    } catch (const UVError &e) {
      g_error = e.what();
      return nullptr;
    }
  });
}

}  // namespace

extern "C" {

// Face.uv_face: the face's boundary pcurves as a planar face on Plane.XY,
// x being u and y being v.
void *tp_sheet2_uv_face(const void *face) {
  return uv_guard("sheet2_uv_face", [&] { return uv_face(TopoDS::Face(S(face))); });
}

// UVFrame.lift: a planar face on Plane.XY mapped onto the uv plane by
// (x, y) -> (m0 x + m1 y + m2, m3 x + m4 y + m5).
void *tp_sheet2_lift(const void *planar, double *map) {
  return uv_guard("sheet2_lift",
                  [&] { return lift_face(TopoDS::Face(S(planar)), affine_from(map)); });
}

// UVFrame(target, map).write_face(planar): a planar face on Plane.XY mapped
// into the target's parameters and written onto its surface, as one face
// with the target's orientation and placement.
void *tp_sheet2_write_face(const void *target, const void *planar, double *map) {
  return uv_guard("sheet2_write_face", [&] {
    TopoDS_Face lifted = lift_face(TopoDS::Face(S(planar)), affine_from(map));
    return write_face(TopoDS::Face(S(target)), lifted);
  });
}

}  // extern "C"
