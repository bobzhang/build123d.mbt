// build123d's importers and exporters (importers.py, exporters3d.py,
// exporters.py, mesher.py, import_dxf.py): files, BREP, STL, STEP with labels
// and colours (XDE), glTF, hidden-line removal and the edge data the 2D
// exporters (SVG, DXF) and the 3MF writer need.
#include "occt_util.hpp"
#include "topo_api.h"

#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <iterator>
#include <sstream>
#include <string>
#include <sys/stat.h>
#include <unistd.h>

#include <APIHeaderSection_MakeHeader.hxx>
#include <gp_Mat.hxx>
#include <gp_GTrsf.hxx>
#include <BRepBuilderAPI_GTransform.hxx>
#include <BRepBuilderAPI_Transform.hxx>
#include <BRep_Tool.hxx>
#include <Geom_TrimmedCurve.hxx>
#include <GCPnts_AbscissaPoint.hxx>
#include <BRepAdaptor_Curve.hxx>
#include <BRepBuilderAPI_MakeEdge.hxx>
#include <BRepBuilderAPI_MakeVertex.hxx>
#include <BRepExtrema_DistShapeShape.hxx>
#include <BRepBuilderAPI_Copy.hxx>
#include <BRepBuilderAPI_MakeSolid.hxx>
#include <BRepBuilderAPI_Sewing.hxx>
#include <BRep_Builder.hxx>
#include <BinTools.hxx>
#include <GeomAdaptor_Curve.hxx>
#include <GeomAPI_ProjectPointOnCurve.hxx>
#include <GeomConvert.hxx>
#include <GeomConvert_BSplineCurveToBezierCurve.hxx>
#include <Geom_BSplineCurve.hxx>
#include <Geom_Line.hxx>
#include <HLRAlgo_Projector.hxx>
#include <HLRBRep_Algo.hxx>
#include <HLRBRep_HLRToShape.hxx>
#include <Interface_Static.hxx>
#include <Message_ProgressRange.hxx>
#include <Poly_Triangulation.hxx>
#include <Quantity_ColorRGBA.hxx>
#include <RWGltf_CafWriter.hxx>
#include <RWStl.hxx>
#include <STEPCAFControl_Controller.hxx>
#include <STEPCAFControl_Reader.hxx>
#include <STEPCAFControl_Writer.hxx>
#include <STEPControl_Controller.hxx>
#include <ShapeAnalysis_Shell.hxx>
#include <ShapeCustom.hxx>
#include <ShapeCustom_RestrictionParameters.hxx>
#include <StepData_StepModel.hxx>
#include <TCollection_AsciiString.hxx>
#include <TCollection_ExtendedString.hxx>
#include <TCollection_HAsciiString.hxx>
#include <TColStd_Array1OfInteger.hxx>
#include <TColStd_IndexedDataMapOfStringString.hxx>
#include <TDF_Label.hxx>
#include <TDF_LabelSequence.hxx>
#include <TDataStd_Name.hxx>
#include <TDocStd_Document.hxx>
#include <XCAFApp_Application.hxx>
#include <XCAFDoc_ColorTool.hxx>
#include <XCAFDoc_DocumentTool.hxx>
#include <XCAFDoc_ShapeTool.hxx>
#include <XSControl_WorkSession.hxx>

using namespace shim;

namespace {

// --- strings through the double buffer ---------------------------------------

void buffer_bytes(const std::string &s) {
  g_buffer.clear();
  g_buffer.reserve(s.size());
  for (unsigned char c : s) g_buffer.push_back(double(c));
}

void append_string(std::vector<double> &out, const std::string &s) {
  out.push_back(double(s.size()));
  for (unsigned char c : s) out.push_back(double(c));
}

std::string utf8_of(const TCollection_ExtendedString &s) {
  TCollection_AsciiString ascii(s);  // UTF-8 for non-ASCII characters
  return std::string(ascii.ToCString());
}

// --- colours: build123d's Color holds the linear RGB of Quantity_ColorRGBA;
// they cross the boundary as sRGB, as Color's components read --------------

Quantity_ColorRGBA rgba_of(const double *srgba) {
  return Quantity_ColorRGBA(
      Quantity_Color(srgba[0], srgba[1], srgba[2], Quantity_TOC_sRGB), float(srgba[3]));
}

void put_rgba(std::vector<double> &out, const Quantity_ColorRGBA &c) {
  double r, g, b;
  c.GetRGB().Values(r, g, b, Quantity_TOC_sRGB);
  out.insert(out.end(), {r, g, b, double(c.Alpha())});
}

// --- STEP import (build123d import_step) -------------------------------------

struct StepNode {
  TopoDS_Shape shape;
  int parent;
  bool has_color;
  Quantity_ColorRGBA color;
  std::string name;
  bool identity;  // the instance location is the identity
  double loc[13];
};

thread_local std::vector<StepNode> g_step;

struct StepImporter {
  Handle(XCAFDoc_ShapeTool) shape_tool;
  Handle(XCAFDoc_ColorTool) color_tool;
  std::unordered_map<const void *, std::pair<bool, Quantity_ColorRGBA>> cache;

  bool shape_color(const TopoDS_Shape &s, Quantity_ColorRGBA &col) {
    const void *key = s.TShape().get();
    auto found = cache.find(key);
    if (found != cache.end()) {
      col = found->second.second;
      return found->second.first;
    }
    bool has = color_tool->GetColor(s, XCAFDoc_ColorCurv, col) ||
               color_tool->GetColor(s, XCAFDoc_ColorGen, col) ||
               color_tool->GetColor(s, XCAFDoc_ColorSurf, col);
    cache[key] = {has, col};
    return has;
  }

  // The colour of the shape, else that of its largest coloured face.
  bool fallback_color(const TopoDS_Shape &s, Quantity_ColorRGBA &out) {
    if (shape_color(s, out)) return true;
    double max_extent = -1.0;
    bool found = false;
    for (TopExp_Explorer ex(s, TopAbs_FACE); ex.More(); ex.Next()) {
      Quantity_ColorRGBA col;
      if (!shape_color(ex.Current(), col)) continue;
      Bnd_Box box;
      BRepBndLib::Add(ex.Current(), box);
      double extent = box.SquareExtent();
      if (extent > max_extent) {
        max_extent = extent;
        out = col;
        found = true;
      }
    }
    return found;
  }

  static bool label_color(const TDF_Label &l, Quantity_ColorRGBA &col) {
    return XCAFDoc_ColorTool::GetColor(l, XCAFDoc_ColorCurv, col) ||
           XCAFDoc_ColorTool::GetColor(l, XCAFDoc_ColorGen, col) ||
           XCAFDoc_ColorTool::GetColor(l, XCAFDoc_ColorSurf, col);
  }

  static std::string label_name(const TDF_Label &l) {
    Handle(TDataStd_Name) name;
    if (l.FindAttribute(TDataStd_Name::GetID(), name)) return utf8_of(name->Get());
    return "";
  }

  // Add the nodes under `parent` (a null label: the free shapes) and return
  // their indices.
  std::vector<int> build(const TDF_Label &parent, int parent_index) {
    TDF_LabelSequence subs;
    if (parent.IsNull())
      shape_tool->GetFreeShapes(subs);
    else
      XCAFDoc_ShapeTool::GetComponents(parent, subs);
    std::vector<int> out;
    for (int i = 1; i <= subs.Length(); ++i) {
      TDF_Label sub = subs.Value(i);
      TDF_Label ref = sub;
      if (XCAFDoc_ShapeTool::IsReference(sub)) XCAFDoc_ShapeTool::GetReferredShape(sub, ref);
      TopoDS_Shape topo = XCAFDoc_ShapeTool::GetShape(ref);
      int index = int(g_step.size());
      g_step.push_back(StepNode{});
      g_step[index].parent = parent_index;
      TopoDS_Shape shape;
      if (XCAFDoc_ShapeTool::IsAssembly(ref)) {
        std::vector<TopoDS_Shape> kids;
        for (int k : build(ref, index)) kids.push_back(g_step[k].shape);
        shape = compound_of(kids);
      } else {
        shape = topo;
      }
      StepNode &node = g_step[index];
      Quantity_ColorRGBA col;
      node.has_color = label_color(sub, col) || label_color(ref, col) || fallback_color(topo, col);
      node.color = col;
      node.name = label_name(ref);
      TopLoc_Location loc = XCAFDoc_ShapeTool::GetLocation(sub);
      node.identity = loc.IsIdentity();
      trsf_to(loc.Transformation(), node.loc);
      node.shape = shape.Moved(loc);
      out.push_back(index);
    }
    return out;
  }
};

// --- XDE documents (build123d _create_xde) -----------------------------------

// The nodes of a shape or assembly in pre-order. meta per node (7 values):
// parent index (-1 for the root), has colour, sRGB r g b a, sub-shape colour
// kind (0 none, 1 solids, 2 faces, 3 edges: build123d's Part, Sketch, Curve).
// names: one per node, each ended by '\x1f'.
struct XdeNodes {
  const void *const *shapes;
  int count;
  const double *meta;
  std::vector<std::string> names;
};

std::vector<std::string> split_names(const char *names) {
  std::vector<std::string> out;
  std::string cur;
  for (const char *p = names; *p; ++p) {
    if (*p == '\x1f') {
      out.push_back(cur);
      cur.clear();
    } else {
      cur.push_back(*p);
    }
  }
  return out;
}

TDF_Label referred_or_self(const TDF_Label &label) {
  if (label.IsNull()) return label;
  if (XCAFDoc_ShapeTool::IsReference(label)) {
    TDF_Label referred;
    if (XCAFDoc_ShapeTool::GetReferredShape(label, referred) && !referred.IsNull())
      return referred;
  }
  return label;
}

Handle(TDocStd_Document) make_xde(const XdeNodes &nodes, double length_unit,
                                  bool auto_naming, const TopoDS_Shape *root_override) {
  Handle(TDocStd_Document) doc = new TDocStd_Document(TCollection_ExtendedString("XmlOcaf"));
  XCAFApp_Application::GetApplication()->InitDocument(doc);
  XCAFDoc_DocumentTool::SetLengthUnit(doc, length_unit);
  Handle(XCAFDoc_ShapeTool) shape_tool = XCAFDoc_DocumentTool::ShapeTool(doc->Main());
  Handle(XCAFDoc_ColorTool) color_tool = XCAFDoc_DocumentTool::ColorTool(doc->Main());
  XCAFDoc_ShapeTool::SetAutoNaming(auto_naming);

  std::vector<TDF_Label> labels(nodes.count);
  for (int i = 0; i < nodes.count; ++i) {
    const double *m = nodes.meta + 7 * i;
    const TopoDS_Shape &shape = (i == 0 && root_override) ? *root_override : S(nodes.shapes[i]);
    if (shape.IsNull()) continue;
    int parent = int(m[0]);
    TDF_Label label;
    if (parent < 0) {
      label = shape_tool->AddShape(shape, false);
    } else {
      TDF_Label parent_label = referred_or_self(labels[parent]);
      if (parent_label.IsNull()) continue;
      label = shape_tool->AddComponent(parent_label, shape);
    }
    if (label.IsNull()) continue;
    labels[i] = label;
    const std::string &name = i < int(nodes.names.size()) ? nodes.names[i] : std::string();
    bool has_color = m[1] != 0.0;
    if (!name.empty()) {
      TCollection_ExtendedString ext(name.c_str(), true);
      TDataStd_Name::Set(label, ext);
      if (XCAFDoc_ShapeTool::IsReference(label)) {
        TDF_Label referred = referred_or_self(label);
        if (referred != label) TDataStd_Name::Set(referred, ext);
      }
    }
    if (has_color) {
      Quantity_ColorRGBA color = rgba_of(m + 2);
      color_tool->SetColor(label, color, XCAFDoc_ColorGen);
      TDF_Label referred = referred_or_self(label);
      if (referred != label) color_tool->SetColor(referred, color, XCAFDoc_ColorGen);
      int kind = int(m[6]);
      if (kind != 0) {
        TopAbs_ShapeEnum what = kind == 1 ? TopAbs_SOLID : kind == 2 ? TopAbs_FACE : TopAbs_EDGE;
        XCAFDoc_ColorType type = kind == 3 ? XCAFDoc_ColorCurv : XCAFDoc_ColorSurf;
        for (TopExp_Explorer ex(shape, what); ex.More(); ex.Next()) {
          TDF_Label sub = shape_tool->AddSubShape(referred, ex.Current());
          if (!sub.IsNull()) color_tool->SetColor(sub, color, type);
        }
      }
    }
  }
  shape_tool->UpdateAssemblies();
  return doc;
}

// --- HLR (build123d Drawing / drawing_view) ----------------------------------

void add_edges(const TopoDS_Shape &s, TopoDS_Builder &b, TopoDS_Compound &into) {
  if (s.IsNull()) return;
  for (TopExp_Explorer ex(s, TopAbs_EDGE); ex.More(); ex.Next()) {
    BRepLib::BuildCurves3d(ex.Current(), 1e-6);
    b.Add(into, ex.Current());
  }
}

// --- 2D export data ----------------------------------------------------------

void put_pnt(std::vector<double> &out, const gp_Pnt &p) { out.insert(out.end(), {p.X(), p.Y(), p.Z()}); }
void put_dir(std::vector<double> &out, const gp_Dir &d) { out.insert(out.end(), {d.X(), d.Y(), d.Z()}); }

// build123d Edge.to_splines(): degree 3, tolerance 1e-3, polynomial.
TopoDS_Shape to_splines(const TopoDS_Shape &s) {
  Handle(ShapeCustom_RestrictionParameters) params = new ShapeCustom_RestrictionParameters();
  return ShapeCustom::BSplineRestriction(s, 1e-3, 1e-3, 3, 1, GeomAbs_C0, GeomAbs_C0, true,
                                         true, params);
}

// The B-spline of an edge converted with to_splines, placed by the edge's
// location: what ExportSVG._bspline_segments and ExportDXF._convert_bspline
// start from. Returns the curve and its parameter range.
Handle(Geom_BSplineCurve) placed_spline(const TopoDS_Edge &edge, double &u1, double &u2) {
  TopoDS_Edge e = TopoDS::Edge(to_splines(edge));
  BRepAdaptor_Curve adaptor(e);
  u1 = adaptor.FirstParameter();
  u2 = adaptor.LastParameter();
  Handle(Geom_Curve) curve = adaptor.Curve().Curve();
  if (curve.IsNull()) throw Standard_Failure("the edge has no 3D curve");
  Handle(Geom_BSplineCurve) spline = Handle(Geom_BSplineCurve)::DownCast(curve);
  if (spline.IsNull()) {
    // not reduced to a B-spline (e.g. an offset curve): convert it
    spline = GeomConvert::CurveToBSplineCurve(new Geom_TrimmedCurve(curve, u1, u2));
  } else {
    spline = Handle(Geom_BSplineCurve)::DownCast(spline->Copy());
  }
  spline->Transform(e.Location().Transformation());
  return spline;
}

}  // namespace

extern "C" {

// --- files -------------------------------------------------------------------

int tp_read_file(const char *path) {
  return guard("read_file", -1, [&] {
    struct stat st;
    if (stat(path, &st) == 0 && S_ISDIR(st.st_mode)) {
      g_error = std::string("Is a directory: '") + path + "'";
      return -1;
    }
    std::ifstream in(path, std::ios::binary);
    if (!in) {
      g_error = std::string("No such file or directory: '") + path + "'";
      return -1;
    }
    std::string data((std::istreambuf_iterator<char>(in)), std::istreambuf_iterator<char>());
    if (in.bad()) {
      g_error = std::string("cannot read ") + path;
      return -1;
    }
    buffer_bytes(data);
    return int(g_buffer.size());
  });
}

int tp_write_file(const char *path, const char *data, int length) {
  return guard("write_file", 0, [&] {
    std::ofstream out(path, std::ios::binary | std::ios::trunc);
    if (!out) {
      g_error = std::string("cannot write ") + path;
      return 0;
    }
    out.write(data, length);
    out.flush();
    if (!out.good()) {
      g_error = std::string("cannot write ") + path;
      return 0;
    }
    return 1;
  });
}

int tp_temp_dir() {
  return guard("temp_dir", -1, [&] {
    const char *base = std::getenv("TMPDIR");
    std::string tmpl = std::string(base && *base ? base : "/tmp");
    if (tmpl.back() != '/') tmpl += '/';
    tmpl += "build123d-XXXXXX";
    std::vector<char> buf(tmpl.begin(), tmpl.end());
    buf.push_back('\0');
    if (!mkdtemp(buf.data())) {
      g_error = "temp_dir: mkdtemp failed";
      return -1;
    }
    buffer_bytes(std::string(buf.data()));
    return int(g_buffer.size());
  });
}

int tp_path_kind(const char *path) {
  struct stat st;
  if (stat(path, &st) != 0) return 0;
  return S_ISDIR(st.st_mode) ? 2 : 1;
}

// --- BREP --------------------------------------------------------------------

void *tp_import_brep(const char *path, int binary) {
  return guard("import_brep", (void *)nullptr, [&]() -> void * {
    TopoDS_Shape shape;
    if (binary) {
      try {
        BinTools::Read(shape, path);
      } catch (...) {
        shape.Nullify();
      }
    } else {
      BRep_Builder builder;
      BRepTools::Read(shape, path, builder);
    }
    if (shape.IsNull()) {
      g_error = std::string("Could not import ") + path;
      return nullptr;
    }
    return wrap(shape);
  });
}

int tp_export_brep(const void *s, const char *path, int binary, int version, int triangulation) {
  return guard("export_brep", 0, [&]() -> int {
    if (binary) {
      auto v = version == 0 ? BinTools_FormatVersion_CURRENT : BinTools_FormatVersion(version);
      return BinTools::Write(S(s), path, triangulation != 0, false, v) ? 1 : 0;
    }
    auto v = version == 0 ? TopTools_FormatVersion_CURRENT : TopTools_FormatVersion(version);
    return BRepTools::Write(S(s), path, triangulation != 0, false, v) ? 1 : 0;
  });
}

// --- STL ---------------------------------------------------------------------

void *tp_import_stl(const char *path, double scale) {
  return guard("import_stl", (void *)nullptr, [&]() -> void * {
    Handle(Poly_Triangulation) mesh = RWStl::ReadFile(path);
    if (mesh.IsNull()) {
      g_error = std::string("Could not import ") + path;
      return nullptr;
    }
    if (scale != 1.0) {
      gp_Trsf t;
      t.SetScaleFactor(scale);
      for (int i = 1; i <= mesh->NbNodes(); ++i) mesh->SetNode(i, mesh->Node(i).Transformed(t));
    }
    TopoDS_Face face;
    BRep_Builder().MakeFace(face, mesh);
    return wrap(face);
  });
}

// --- STEP --------------------------------------------------------------------

int tp_step_read(const char *path) {
  return guard("import_step", -1, [&]() -> int {
    g_step.clear();
    Handle(TDocStd_Document) doc = new TDocStd_Document(TCollection_ExtendedString("XCAF"));
    StepImporter importer;
    importer.shape_tool = XCAFDoc_DocumentTool::ShapeTool(doc->Main());
    importer.color_tool = XCAFDoc_DocumentTool::ColorTool(doc->Main());
    STEPCAFControl_Reader reader;
    reader.SetNameMode(true);
    reader.SetColorMode(true);
    reader.SetLayerMode(true);
    if (reader.ReadFile(path) != IFSelect_RetDone) {
      g_error = std::string("Could not import ") + path;
      return -1;
    }
    reader.Transfer(doc);
    importer.build(TDF_Label(), -1);
    return int(g_step.size());
  });
}

void *tp_step_node_shape(int index) {
  return guard("import_step", (void *)nullptr, [&]() -> void * {
    if (index < 0 || index >= int(g_step.size())) {
      g_error = "import_step: no such node";
      return nullptr;
    }
    return wrap(g_step[index].shape);
  });
}

// buffer: parent, has colour, r g b a, identity location, 13 location parts,
// name length, name bytes.
int tp_step_node_info(int index) {
  return guard("import_step", -1, [&]() -> int {
    if (index < 0 || index >= int(g_step.size())) {
      g_error = "import_step: no such node";
      return -1;
    }
    const StepNode &n = g_step[index];
    std::vector<double> out;
    out.push_back(n.parent);
    out.push_back(n.has_color ? 1 : 0);
    if (n.has_color)
      put_rgba(out, n.color);
    else
      out.insert(out.end(), {0, 0, 0, 0});
    out.push_back(n.identity ? 1 : 0);
    out.insert(out.end(), n.loc, n.loc + 13);
    append_string(out, n.name);
    g_buffer = out;
    return int(g_buffer.size());
  });
}

void tp_step_clear() { g_step.clear(); }

int tp_export_step_xde(const void *const *shapes, int shapes_count, double *meta,
                       const char *names, const char *path, double length_unit,
                       int write_pcurves, int precision_mode, const char *header_name,
                       const char *timestamp) {
  return guard("export_step", 0, [&]() -> int {
    XdeNodes nodes{shapes, shapes_count, meta, split_names(names)};
    Handle(TDocStd_Document) doc = make_xde(nodes, length_unit, true, nullptr);
    Handle(XSControl_WorkSession) session = new XSControl_WorkSession();
    STEPCAFControl_Writer writer(session, false);
    writer.SetColorMode(true);
    writer.SetLayerMode(true);
    writer.SetNameMode(true);
    Handle(StepData_StepModel) model = writer.ChangeWriter().Model();
    APIHeaderSection_MakeHeader header(model);
    if (!header.IsDone()) {
      header = APIHeaderSection_MakeHeader(0);
      header.Apply(model);
    }
    if (*header_name) header.SetName(new TCollection_HAsciiString(header_name));
    if (*timestamp) header.SetTimeStamp(new TCollection_HAsciiString(timestamp));
    header.SetOriginatingSystem(new TCollection_HAsciiString("build123d"));
    STEPCAFControl_Controller::Init();
    STEPControl_Controller::Init();
    Interface_Static::SetIVal("write.surfacecurve.mode", write_pcurves);
    Interface_Static::SetIVal("write.precision.mode", precision_mode);
    writer.Transfer(doc, STEPControl_AsIs);
    if (writer.Write(path) != IFSelect_RetDone) {
      g_error = "Failed to write STEP file";
      return 0;
    }
    return 1;
  });
}

// --- glTF --------------------------------------------------------------------

int tp_export_gltf_xde(const void *const *shapes, int shapes_count, double *meta,
                       const char *names, const char *path, double length_unit, int binary,
                       double linear_deflection, double angular_deflection) {
  return guard("export_gltf", 0, [&]() -> int {
    if (shapes_count <= 0) {
      g_error = "export_gltf: nothing to export";
      return 0;
    }
    // OCCT's +Z up to glTF's +Y up: the root turns -90 degrees about X
    TopoDS_Shape root = S(shapes[0]);
    gp_Trsf turn;
    turn.SetRotation(gp_Ax1(gp_Pnt(0, 0, 0), gp_Dir(1, 0, 0)), -90.0 * k_deg);
    root.Location(TopLoc_Location(root.Location().Transformation() * turn));
    for (int i = 0; i < shapes_count; ++i) {
      const TopoDS_Shape &s = i == 0 ? root : S(shapes[i]);
      if (!s.IsNull()) mesh(s, linear_deflection, angular_deflection);
    }
    XdeNodes nodes{shapes, shapes_count, meta, split_names(names)};
    Handle(TDocStd_Document) doc = make_xde(nodes, length_unit, false, &root);
    RWGltf_CafWriter writer(TCollection_AsciiString(path), binary != 0);
    writer.SetParallel(k_parallel);
    writer.SetForcedUVExport(true);
    TColStd_IndexedDataMapOfStringString info;
    bool ok = writer.Perform(doc, info, Message_ProgressRange());
    BRepTools::Clean(root);
    return ok ? 1 : 0;
  });
}

// --- hidden line removal -----------------------------------------------------

// params[11]: eye (3), look-at (3), up (3), focus (0: orthographic),
// with_hidden (read in mode 0 only).
// Drawing (exporters.py): eye is the projection direction from look-at, up
// gives x = up ^ dir. mode 0: Drawing (with_hidden in params[10]); mode 1:
// drawing_view (camera at eye looking at look-at, y along up).
// Returns a compound of two compounds: visible edges, hidden edges.
void *tp_hlr(const void *s, double *params, int mode) {
  return guard("hlr", (void *)nullptr, [&]() -> void * {
    Handle(HLRBRep_Algo) hlr = new HLRBRep_Algo();
    hlr->Add(S(s));
    gp_Ax2 cs;
    if (mode == 0) {
      gp_Vec dir = gp_Vec(params[0], params[1], params[2]).Normalized();
      gp_Vec up = gp_Vec(params[6], params[7], params[8]).Normalized();
      gp_Vec x = up.Crossed(dir);
      cs = gp_Ax2(gp_Pnt(params[3], params[4], params[5]), gp_Dir(dir), gp_Dir(x));
    } else {
      gp_Pnt eye(params[0], params[1], params[2]);
      gp_Vec dir = gp_Vec(gp_Pnt(params[3], params[4], params[5]), eye).Normalized();
      cs.SetAxis(gp_Ax1(eye, gp_Dir(dir)));
      cs.SetYDirection(gp_Dir(params[6], params[7], params[8]));
    }
    HLRAlgo_Projector projector =
        params[9] != 0.0 ? HLRAlgo_Projector(cs, params[9]) : HLRAlgo_Projector(cs);
    hlr->Projector(projector);
    hlr->Update();
    hlr->Hide();
    HLRBRep_HLRToShape shapes(hlr);
    TopoDS_Builder b;
    TopoDS_Compound visible, hidden, both;
    b.MakeCompound(visible);
    b.MakeCompound(hidden);
    b.MakeCompound(both);
    add_edges(shapes.VCompound(), b, visible);
    add_edges(shapes.Rg1LineVCompound(), b, visible);
    add_edges(shapes.OutLineVCompound(), b, visible);
    bool with_hidden = mode != 0 || params[10] != 0.0;
    if (with_hidden) {
      add_edges(shapes.HCompound(), b, hidden);
      add_edges(shapes.OutLineHCompound(), b, hidden);
      if (mode != 0) add_edges(shapes.Rg1LineHCompound(), b, hidden);
    }
    b.Add(both, visible);
    b.Add(both, hidden);
    return wrap(both);
  });
}

// Does `inner` lie on `outer` within `tolerance`? Sampled: both ends, and
// `samples` points between (build123d Edge.is_subset_of, by sampling only).
int tp_edge_is_subset(const void *inner, const void *outer, double tolerance, int samples) {
  return guard("is_subset_of", 0, [&]() -> int {
    if (S(inner).IsSame(S(outer))) return 1;
    if (samples < 1) samples = 1;
    BRepAdaptor_Curve c(TopoDS::Edge(S(inner)));
    double u0 = c.FirstParameter(), u1 = c.LastParameter();
    for (int i = 0; i <= samples; ++i) {
      // ends first: they rule most edges out cheaply
      int k = i == 0 ? 0 : i == 1 ? samples : i - 1;
      gp_Pnt p = c.Value(u0 + (u1 - u0) * k / samples);
      BRepExtrema_DistShapeShape d(BRepBuilderAPI_MakeVertex(p).Vertex(), S(outer));
      if (!d.IsDone() || d.Value() > tolerance) return 0;
    }
    return 1;
  });
}

namespace {

double py_mod(double a, double b) { return a - b * std::floor(a / b); }

bool sampled_subset(const TopoDS_Edge &inner, const TopoDS_Shape &outer, double tolerance,
                    int samples) {
  if (inner.IsSame(outer)) return true;
  BRepAdaptor_Curve c(inner);
  double u0 = c.FirstParameter(), u1 = c.LastParameter();
  for (int i = 0; i <= samples; ++i) {
    int k = i == 0 ? 0 : i == 1 ? samples : i - 1;
    gp_Pnt p = c.Value(u0 + (u1 - u0) * k / samples);
    BRepExtrema_DistShapeShape d(BRepBuilderAPI_MakeVertex(p).Vertex(), outer);
    if (!d.IsDone() || d.Value() > tolerance) return false;
  }
  return true;
}

// build123d _extended_to: `base` extended along its own curve to take in
// `extra`, if `extra` lies on that curve and the two touch or overlap.
bool extended_to(const TopoDS_Edge &base, const TopoDS_Edge &extra, double tolerance,
                 TopoDS_Edge &result) {
  double first, last;
  Handle(Geom_Curve) curve = BRep_Tool::Curve(base, first, last);
  if (curve.IsNull()) return false;
  if (auto trimmed = Handle(Geom_TrimmedCurve)::DownCast(curve)) curve = trimmed->BasisCurve();
  BRepAdaptor_Curve ce(extra);
  double e0 = ce.FirstParameter(), e1 = ce.LastParameter();
  // build123d's position_at(u, PARAMETER) runs the way the edge does
  bool rev = extra.Orientation() == TopAbs_REVERSED;
  double params[3];
  const double us[3] = {0.0, 0.5, 1.0};
  for (int i = 0; i < 3; ++i) {
    double u = rev ? 1.0 - us[i] : us[i];
    GeomAPI_ProjectPointOnCurve projector(ce.Value(e0 + u * (e1 - e0)), curve);
    if (projector.NbPoints() == 0 || projector.LowerDistance() > tolerance) return false;
    params[i] = projector.LowerDistanceParameter();
  }
  double length = GCPnts_AbscissaPoint::Length(BRepAdaptor_Curve(base));
  if (!(length > 0)) return false;
  double slack = tolerance * (last - first) / length;
  double low, high;
  if (curve->IsPeriodic()) {
    double period = curve->Period();
    double start, span = py_mod(params[2] - params[0], period);
    if (py_mod(params[1] - params[0], period) > span) {
      start = params[2];
      span = period - span;
    } else {
      start = params[0];
    }
    double offset = py_mod(start - first, period);
    if (offset <= last - first + slack) {
      low = first;
      high = first + std::max(last - first, offset + span);
    } else if (offset + span >= period - slack) {
      low = start;
      high = start + std::max(span, period - offset + last - first);
    } else {
      return false;
    }
    high = std::min(high, low + period);
  } else {
    low = std::min(params[0], params[2]);
    high = std::max(params[0], params[2]);
    if (low > last + slack || high < first - slack) return false;
    low = std::min(low, first);
    high = std::max(high, last);
  }
  BRepBuilderAPI_MakeEdge builder(curve, low, high);
  if (!builder.IsDone()) return false;
  if (!sampled_subset(extra, builder.Edge(), tolerance, 16)) return false;
  result = builder.Edge();
  return true;
}

// The point at the middle of the edge's length, and the tangent there in the
// direction the edge runs.
void middle_of(const TopoDS_Edge &edge, gp_Pnt &point, gp_Vec &tangent) {
  BRepAdaptor_Curve c(edge);
  double u0 = c.FirstParameter(), u1 = c.LastParameter();
  double length = GCPnts_AbscissaPoint::Length(c);
  GCPnts_AbscissaPoint at(c, length / 2, u0);
  double u = at.IsDone() ? at.Parameter() : (u0 + u1) / 2;
  c.D1(u, point, tangent);
  if (edge.Orientation() == TopAbs_REVERSED) tangent.Reverse();
}

}  // namespace

// build123d Edge.merge: one edge in place of two that lie on the same curve
// and touch or overlap, running the way `a` does; null if there is none.
void *tp_merge_edges(const void *a, const void *b, double tolerance) {
  return guard("merge", (void *)nullptr, [&]() -> void * {
    const TopoDS_Edge &ea = TopoDS::Edge(S(a));
    const TopoDS_Edge &eb = TopoDS::Edge(S(b));
    BRepExtrema_DistShapeShape dist(ea, eb);
    if (!dist.IsDone() || dist.Value() > tolerance) return nullptr;
    if (sampled_subset(eb, ea, tolerance, 16)) return wrap(ea);
    TopoDS_Edge merged;
    if (sampled_subset(ea, eb, tolerance, 16)) {
      merged = eb;
    } else if (!extended_to(ea, eb, tolerance, merged) &&
               !extended_to(eb, ea, tolerance, merged)) {
      return nullptr;
    }
    gp_Pnt mid;
    gp_Vec along_a;
    middle_of(ea, mid, along_a);
    BRepAdaptor_Curve cm(merged);
    double u = (cm.FirstParameter() + cm.LastParameter()) / 2;
    double mf, ml;
    Handle(Geom_Curve) mc = BRep_Tool::Curve(merged, mf, ml);
    if (!mc.IsNull()) {  // an edge with only pcurves keeps the middle
      GeomAPI_ProjectPointOnCurve on(mid, mc);
      if (on.NbPoints() > 0) u = on.LowerDistanceParameter();
    }
    gp_Pnt p;
    gp_Vec along;
    cm.D1(u, p, along);
    if (merged.Orientation() == TopAbs_REVERSED) along.Reverse();
    if (along.Dot(along_a) < 0) merged.Reverse();
    return wrap(merged);
  });
}

// --- 2D export edge data -----------------------------------------------------

// The data ExportSVG and ExportDXF need about one edge. buffer:
//  0 kind (GeomAbs curve type: 0 line, 1 circle, 2 ellipse, 6 bspline, ...)
//  1 reversed (TopAbs_REVERSED)   2 length   3 closed (adaptor IsClosed)
//  4 first parameter  5 last parameter
//  6 Value(first) xyz  9 Value(last) xyz  12 Value(middle) xyz
// 15 conic centre xyz  18 conic x direction xyz  21 conic axis xyz
// 24 radius / major radius  25 minor radius
// 26.. for mode 0 (SVG) and non-conic, non-line edges: number of Bézier arcs,
//     then per arc: number of poles, poles xyz
//     for mode 1 (DXF) and non-conic, non-line edges: degree, rational,
//     periodic, pad, number of poles, poles xyz, weights (when rational),
//     number of knots of the flat sequence, the knots
int tp_edge_export_data(const void *s, int mode) {
  return guard("edge_export_data", -1, [&]() -> int {
    const TopoDS_Edge &edge = TopoDS::Edge(S(s));
    BRepAdaptor_Curve c(edge);
    std::vector<double> out;
    GeomAbs_CurveType type = c.GetType();
    out.push_back(double(int(type)));
    out.push_back(edge.Orientation() == TopAbs_REVERSED ? 1 : 0);
    GProp_GProps g;
    BRepGProp::LinearProperties(edge, g);
    out.push_back(g.Mass());
    out.push_back(c.IsClosed() ? 1 : 0);
    double u0 = c.FirstParameter(), u1 = c.LastParameter();
    out.push_back(u0);
    out.push_back(u1);
    put_pnt(out, c.Value(u0));
    put_pnt(out, c.Value(u1));
    put_pnt(out, c.Value((u0 + u1) / 2));
    if (type == GeomAbs_Circle) {
      gp_Circ circ = c.Circle();
      put_pnt(out, circ.Location());
      put_dir(out, circ.XAxis().Direction());
      put_dir(out, circ.Axis().Direction());
      out.push_back(circ.Radius());
      out.push_back(circ.Radius());
    } else if (type == GeomAbs_Ellipse) {
      gp_Elips el = c.Ellipse();
      put_pnt(out, el.Location());
      put_dir(out, el.XAxis().Direction());
      put_dir(out, el.Axis().Direction());
      out.push_back(el.MajorRadius());
      out.push_back(el.MinorRadius());
    } else {
      out.insert(out.end(), 11, 0.0);
    }
    if (type != GeomAbs_Line && type != GeomAbs_Circle && type != GeomAbs_Ellipse) {
      double s1, s2;
      Handle(Geom_BSplineCurve) spline = placed_spline(edge, s1, s2);
      if (mode == 0) {
        GeomConvert_BSplineCurveToBezierCurve conv(spline, s1, s2, 1e-9);
        out.push_back(conv.NbArcs());
        for (int i = 1; i <= conv.NbArcs(); ++i) {
          Handle(Geom_BezierCurve) bez = conv.Arc(i);
          out.push_back(bez->NbPoles());
          for (int k = 1; k <= bez->NbPoles(); ++k) put_pnt(out, bez->Pole(k));
        }
      } else {
        Handle(Geom_BSplineCurve) part = GeomConvert::SplitBSplineCurve(spline, s1, s2, 1e-9);
        out.push_back(part->Degree());
        out.push_back(part->IsRational() ? 1 : 0);
        out.push_back(part->IsPeriodic() ? 1 : 0);
        out.push_back(part->NbKnots() - part->LastUKnotIndex());
        out.push_back(part->NbPoles());
        for (int k = 1; k <= part->NbPoles(); ++k) put_pnt(out, part->Pole(k));
        if (part->IsRational())
          for (int k = 1; k <= part->NbPoles(); ++k) out.push_back(part->Weight(k));
        const TColStd_Array1OfReal &seq = part->KnotSequence();
        out.push_back(seq.Length());
        for (int k = seq.Lower(); k <= seq.Upper(); ++k) out.push_back(seq.Value(k));
      }
    }
    g_buffer = out;
    return int(g_buffer.size());
  });
}

// The edges of a shape in the order build123d's ExportSVG visits them:
// mode 1 wires not in faces, mode 2 edges not in wires,
// mode 3 the edges of a wire in BRepTools_WireExplorer order.
void *tp_export_parts(const void *s, int mode) {
  return guard("export_parts", (void *)nullptr, [&]() -> void * {
    std::vector<TopoDS_Shape> out;
    if (mode == 1) {
      for (TopExp_Explorer ex(S(s), TopAbs_WIRE, TopAbs_FACE); ex.More(); ex.Next())
        out.push_back(ex.Current());
    } else if (mode == 2) {
      for (TopExp_Explorer ex(S(s), TopAbs_EDGE, TopAbs_WIRE); ex.More(); ex.Next())
        out.push_back(ex.Current());
    } else if (mode == 3) {
      for (BRepTools_WireExplorer ex(TopoDS::Wire(S(s))); ex.More(); ex.Next())
        out.push_back(ex.Current());
    } else {
      g_error = "export_parts: unknown mode";
      return nullptr;
    }
    return wrap(compound_of(out));
  });
}

// --- meshes (Mesher) ---------------------------------------------------------

// Mesher._mesh_shape of a copy of s placed at `parts`: buffer nv, nt, skipped
// faces, xyz * nv, ijk * nt (0-based).
int tp_mesh_shape(const void *s, double *parts, double linear_deflection,
                  double angular_deflection) {
  return guard("mesh_shape", -1, [&]() -> int {
    TopoDS_Shape copied = BRepBuilderAPI_Copy(S(s)).Shape().Moved(loc_from(parts));
    BRepMesh_IncrementalMesh(copied, linear_deflection, true, angular_deflection, k_parallel);
    std::vector<double> xyz, ijk;
    int offset = 0, skipped = 0;
    for (const TopoDS_Shape &f : unique_entities(copied, TopAbs_FACE)) {
      TopLoc_Location loc;
      Handle(Poly_Triangulation) tri = BRep_Tool::Triangulation(TopoDS::Face(f), loc);
      if (tri.IsNull()) {
        ++skipped;
        continue;
      }
      gp_Trsf trsf = loc.Transformation();
      for (int i = 1; i <= tri->NbNodes(); ++i) {
        gp_Pnt p = tri->Node(i).Transformed(trsf);
        xyz.insert(xyz.end(), {p.X(), p.Y(), p.Z()});
      }
      bool reversed = f.Orientation() == TopAbs_REVERSED;
      for (int i = 1; i <= tri->NbTriangles(); ++i) {
        int a, b, c;
        tri->Triangle(i).Get(a, b, c);
        if (reversed) std::swap(b, c);
        ijk.insert(ijk.end(), {double(a + offset - 1), double(b + offset - 1),
                               double(c + offset - 1)});
      }
      offset += tri->NbNodes();
    }
    g_buffer.clear();
    g_buffer.push_back(double(xyz.size() / 3));
    g_buffer.push_back(double(ijk.size() / 3));
    g_buffer.push_back(skipped);
    g_buffer.insert(g_buffer.end(), xyz.begin(), xyz.end());
    g_buffer.insert(g_buffer.end(), ijk.begin(), ijk.end());
    return int(g_buffer.size());
  });
}

// Mesher._get_shape: sew the triangles; a solid when the largest shell is
// manifold, else that shell.
void *tp_shape_from_mesh(double *xyz, int vertex_count, double *ijk, int triangle_count) {
  return guard("shape_from_mesh", (void *)nullptr, [&]() -> void * {
    BRepBuilderAPI_Sewing sewing;
    for (int t = 0; t < triangle_count; ++t) {
      gp_Pnt p[3];
      for (int k = 0; k < 3; ++k) {
        int i = int(ijk[3 * t + k]);
        if (i < 0 || i >= vertex_count) {
          g_error = "shape_from_mesh: vertex index out of range";
          return nullptr;
        }
        p[k] = pnt_at(xyz + 3 * i);
      }
      BRepBuilderAPI_MakePolygon poly(p[0], p[1], p[2], true);
      if (!poly.IsDone()) continue;
      BRepBuilderAPI_MakeFace face(poly.Wire());
      if (!face.IsDone()) continue;
      GProp_GProps g;
      BRepGProp::SurfaceProperties(face.Face(), g);
      if (g.Mass() != 0) sewing.Add(face.Face());
    }
    sewing.Perform();
    TopoDS_Shape sewed = sewing.SewedShape();
    if (sewed.IsNull()) {
      g_error = "shape_from_mesh: the mesh has no triangle with an area";
      return nullptr;
    }
    std::vector<TopoDS_Shape> shells;
    if (sewed.ShapeType() == TopAbs_SHELL)
      shells.push_back(sewed);
    else
      for (TopExp_Explorer ex(sewed, TopAbs_SHELL); ex.More(); ex.Next())
        shells.push_back(ex.Current());
    if (shells.empty()) return wrap(sewed);
    size_t outer = 0;
    double best = -1;
    for (size_t i = 0; i < shells.size(); ++i) {
      Bnd_Box box;
      BRepBndLib::Add(shells[i], box);
      double x0, y0, z0, x1, y1, z1;
      box.Get(x0, y0, z0, x1, y1, z1);
      double size = (x1 - x0) * (y1 - y0) * (z1 - z0);
      if (size > best) {
        best = size;
        outer = i;
      }
    }
    // Shell.is_manifold
    TopTools_IndexedDataMapOfShapeListOfShape map;
    TopExp::MapShapesAndAncestors(shells[outer], TopAbs_EDGE, TopAbs_FACE, map);
    bool manifold = true;
    for (int i = 1; i <= map.Extent() && manifold; ++i) {
      if (BRep_Tool::Degenerated(TopoDS::Edge(map.FindKey(i)))) continue;
      if (map.FindFromIndex(i).Extent() != 2) manifold = false;
    }
    if (manifold) {
      ShapeAnalysis_Shell orientation;
      orientation.LoadShells(shells[outer]);
      orientation.CheckOrientedShells(shells[outer], true, true);
      if (orientation.HasBadEdges()) manifold = false;
    }
    if (!manifold) return wrap(shells[outer]);
    BRepBuilderAPI_MakeSolid solid(TopoDS::Shell(shells[outer]));
    for (size_t i = 0; i < shells.size(); ++i)
      if (i != outer) solid.Add(TopoDS::Shell(shells[i]));
    return wrap(solid.Solid());
  });
}

// --- curves for import_dxf ---------------------------------------------------

// build123d Edge.make_bspline: knots as a flat sequence (repeats within
// 1e-6 become multiplicities); no weights when weight_count is 0.
void *tp_io_make_bspline(double *poles, int count, double *knots, int knot_count, double *weights,
                      int weight_count, int degree, int periodic) {
  return guard("make_bspline", (void *)nullptr, [&]() -> void * {
    if (count < 2 || knot_count < 2) {
      g_error = "make_bspline: not enough poles or knots";
      return nullptr;
    }
    std::vector<double> unique{knots[0]};
    std::vector<int> mults{1};
    for (int i = 1; i < knot_count; ++i) {
      if (std::abs(knots[i] - unique.back()) <= 1e-6)
        ++mults.back();
      else {
        unique.push_back(knots[i]);
        mults.push_back(1);
      }
    }
    TColgp_Array1OfPnt p(1, count);
    for (int i = 0; i < count; ++i) p.SetValue(i + 1, pnt_at(poles + 3 * i));
    TColStd_Array1OfReal k(1, int(unique.size()));
    TColStd_Array1OfInteger m(1, int(unique.size()));
    for (size_t i = 0; i < unique.size(); ++i) {
      k.SetValue(int(i) + 1, unique[i]);
      m.SetValue(int(i) + 1, mults[i]);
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

// The shape transformed by the affine map m (3 rows of 4: rotation/scale
// then translation): a similarity is applied as gp_Trsf, keeping lines and
// circles, anything else (non-uniform scale) by BRepBuilderAPI_GTransform.
void *tp_affine_transform(const void *s, double *m) {
  return guard("affine_transform", (void *)nullptr, [&]() -> void * {
    gp_Mat mat(m[0], m[1], m[2], m[4], m[5], m[6], m[8], m[9], m[10]);
    gp_XYZ t(m[3], m[7], m[11]);
    gp_Mat mtm = mat.Transposed() * mat;
    double k = mtm.Value(1, 1);
    bool similar = k > 0;
    for (int i = 1; i <= 3 && similar; ++i)
      for (int j = 1; j <= 3; ++j)
        if (std::abs(mtm.Value(i, j) - (i == j ? k : 0.0)) > 1e-12 * k) {
          similar = false;
          break;
        }
    if (similar && mat.Determinant() > 0) {
      double scale = std::sqrt(k);
      gp_Trsf trsf;
      trsf.SetValues(m[0] / scale, m[1] / scale, m[2] / scale, 0, m[4] / scale, m[5] / scale,
                     m[6] / scale, 0, m[8] / scale, m[9] / scale, m[10] / scale, 0);
      gp_Trsf sc;
      sc.SetScale(gp_Pnt(0, 0, 0), scale);
      gp_Trsf tr;
      tr.SetTranslation(gp_Vec(t));
      gp_Trsf all = tr * trsf * sc;
      return wrap(BRepBuilderAPI_Transform(S(s), all, true).Shape());
    }
    gp_GTrsf g(mat, t);
    return wrap(BRepBuilderAPI_GTransform(S(s), g, true).Shape());
  });
}

int tp_face_has_surface(const void *f) {
  return guard("face_has_surface", 0, [&] {
    return (int)!BRep_Tool::Surface(TopoDS::Face(S(f))).IsNull();
  });
}

}  // extern "C"

