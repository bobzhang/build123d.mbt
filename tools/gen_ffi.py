#!/usr/bin/env python3
"""Generate the MoonBit <-> C glue for the topology package from one spec.

Writes:
  shim/topo_api.h            C declarations implemented by shim/topo_shim.cpp
  src/topology/stub.c        wrappers that turn shim pointers into MoonBit objects
  src/topology/ffi.mbt       MoonBit `extern "C"` declarations

Spec line:  <return> <name>(<type> <arg>, ...)  # optional comment
Types:
  shape    one shape (MoonBit RawShape)           -> const void*
  shapes   FixedArray[RawShape]                   -> const void* const*, int n
  doubles  FixedArray[Double] (in or out)         -> double*
  double, int, bool, int64, void, string (Bytes, NUL-terminated for C)
A `shape` return is a new shape (NULL on failure: check `raw_is_null`).

Usage: python3 tools/gen_ffi.py   (from the repository root)
"""

import pathlib
import re

SPEC = r"""
# --- structure
shape tp_empty_compound()                                   # TopoDS_Compound with no children
shape tp_make_compound(shapes items)                        # TopoDS_Builder compound of items
int tp_nb_children(shape s)                                 # TopoDS_Iterator count
shape tp_child(shape s, int index)                          # index-th child (TopoDS_Iterator order)
shape tp_entities(shape s, int kind)                        # compound of unique sub-shapes (build123d's _topods_entities)
shape tp_wire_edges(shape s)                                # compound of a wire's edges in Wire.edges() order
int tp_shape_type(shape s)                                  # TopAbs_ShapeEnum
bool tp_is_same(shape a, shape b)
bool tp_is_equal(shape a, shape b)
int64 tp_hash(shape s)                                      # std::hash<TopoDS_Shape> (OCP's __hash__)
int tp_orientation(shape s)                                 # TopAbs_Orientation
shape tp_oriented(shape s, int orientation)
# --- placement (a location travels as 13 gp_Trsf parts: scale, matrix 3x3, translation)
void tp_location(shape s, doubles parts)                    # parts := s.Location()
shape tp_located(shape s, doubles parts)                    # s.Located(loc)
shape tp_moved(shape s, doubles parts)                      # s.Moved(loc)
void tp_set_location(shape s, doubles parts)                # s.Location(loc), in place
void tp_move(shape s, doubles parts)                        # s.Move(loc), in place
shape tp_transform(shape s, doubles parts, bool copy)       # BRepBuilderAPI_Transform
shape tp_mirror(shape s, doubles ax2)                       # BRepBuilderAPI_Transform with gp_Trsf::SetMirror(gp_Ax2)
shape tp_scale(shape s, double x, double y, double z, double factor)   # BRepBuilderAPI_Transform with SetScale
# --- properties
bool tp_gprops(shape s, int kind, doubles out)              # kind 0 linear, 1 surface, 2 volume; out[16]: mass, centre, inertia 3x3, static moments
bool tp_principal(shape s, int kind, doubles out)           # out[12]: moments, axes 1..3
double tp_radius_of_gyration(shape s, int kind, doubles axis)
int tp_bbox(shape s, bool optimal, doubles out)             # 1 box, 2 empty, 0 error; out[7]: Get() extents, gap
bool tp_is_valid(shape s)
shape tp_fix(shape s)                                       # ShapeFix_Shape
shape tp_clean(shape s)                                     # ShapeUpgrade_UnifySameDomain(s, true, true, true), no internal edges
bool tp_is_degenerated(shape edge)
int tp_geom_type(shape s)                                   # BRepAdaptor curve/surface GetType(), -1 for other shapes
# --- booleans
shape tp_boolean(int op, shapes args, shapes tools, double fuzzy, bool glue)   # op 0 fuse, 1 cut, 2 common
bool tp_distance(shape a, shape b, doubles out)            # out[7]: value, point on a, point on b
# --- vertex
shape tp_make_vertex(double x, double y, double z)
void tp_vertex_point(shape s, doubles out)
# --- edge curves (BRepAdaptor_Curve)
void tp_edge_range(shape e, doubles out)                    # first and last parameter
double tp_edge_curve_length(shape e)                        # GCPnts_AbscissaPoint::Length
double tp_edge_param_at_length(shape e, double length)      # GCPnts_AbscissaPoint(c, length, c.FirstParameter())
void tp_edge_d1(shape e, double u, doubles out)             # out[6]: point, first derivative
# --- faces
bool tp_face_is_planar(shape f, double tolerance)           # GeomLib_IsPlanarSurface(BRep_Tool::Surface(f), tol)
void tp_face_normal_uv_min(shape f, doubles out)            # out[6]: BRepGProp_Face normal at (u_min, v_min): point, normal
void tp_face_position(shape f, double u, double v, doubles out)   # surface point at normalised (u, v) of the UV bounds
bool tp_face_axis_of_rotation(shape f, doubles out)         # Face.axis_of_rotation: out[6] position, direction; false if none
# --- solids (a plane travels as gp_Ax2: origin, z direction, x direction)
shape tp_make_box(doubles ax2, double length, double width, double height)
shape tp_make_cone(doubles ax2, double r1, double r2, double height, double angle)
shape tp_make_cylinder(doubles ax2, double radius, double height, double angle)
shape tp_make_sphere(doubles ax2, double radius, double angle1, double angle2, double angle3)
shape tp_make_torus(doubles ax2, double major, double minor, double angle1, double angle2, double angle3)
shape tp_make_wedge(doubles ax2, double dx, double dy, double dz, double xmin, double zmin, double xmax, double zmax)
shape tp_fillet(shape s, shapes edges, double radius)       # BRepFilletAPI_MakeFillet
shape tp_chamfer(shape s, shapes edges, shapes faces, double d1, double d2)   # BRepFilletAPI_MakeChamfer, one face per edge
shape tp_edge_first_face(shape s, shape edge)               # first face of `edge` in s's edge->face map
# --- edges and wires (angles in degrees; a plane travels as gp_Ax2)
shape tp_make_line(doubles points)                          # points[6]: start, end
shape tp_make_circle(doubles ax2, double radius, double start, double end, bool ccw)   # start == end: full circle
shape tp_make_ellipse(doubles ax2, double x_radius, double y_radius, double start, double end, bool ccw)
shape tp_make_three_point_arc(doubles points)               # points[9]
shape tp_make_tangent_arc(doubles points)                   # points[9]: start, tangent, end
shape tp_make_spline(doubles points, int count, doubles tangents, int tangent_count, bool periodic, doubles parameters, int parameter_count, bool scale, double tol)
shape tp_make_bezier(doubles points, int count, doubles weights, int weight_count)
shape tp_make_helix(double pitch, double height, double radius, doubles axis, double angle, bool lefthand)   # axis[6]: centre, normal
bool tp_edge_arc_center(shape e, doubles out)               # false unless a circle or ellipse
bool tp_is_closed(shape s)                                  # BRep_Tool::IsClosed
shape tp_make_wire(shapes edges)                            # build123d Wire._make_wire
shape tp_make_polygon(doubles points, int count)            # BRepBuilderAPI_MakePolygon
# --- faces
shape tp_make_face(shape outer, shapes inners)              # Face(outer_wire, inner_wires), planar
shape tp_make_plane_face(doubles ax2, double width, double height)   # Face.make_rect
shape tp_outer_wire(shape face)                             # BRepTools::OuterWire
# --- sweeps
shape tp_extrude(shape s, double x, double y, double z)     # build123d _extrude_topods_shape
shape tp_revolve(shape s, doubles axis, double angle)       # BRepPrimAPI_MakeRevol; axis[6], angle in degrees
shape tp_loft(shapes sections, bool filled, bool ruled)     # BRepOffsetAPI_ThruSections of vertices and wires
shape tp_sweep(shape profile, shape path, bool make_solid, int transition, int frame, doubles direction, double tolerance)   # one wire of Solid.sweep
# --- export
# --- meshing: results go to a buffer read with tp_buffer
int tp_tessellate(shape s, double tolerance, double angular_tolerance)   # Shape.tessellate; buffer: nv, nt, xyz * nv, ijk * nt; returns its length
int tp_edge_polylines(shape s, double tolerance, double angular_tolerance) # buffer: count, then per edge: n, xyz * n
void tp_buffer(doubles out)                                  # copy the last buffer out
bool tp_export_step(shape s, string path)
bool tp_export_stl(shape s, string path, double tolerance, double angular_tolerance, bool ascii)
"""

C_ARG = {
    "shape": "const void *{n}",
    "shapes": "const void *const *{n}, int {n}_count",
    "doubles": "double *{n}",
    "double": "double {n}",
    "int": "int {n}",
    "bool": "int {n}",
    "string": "const char *{n}",
}
C_RET = {
    "shape": "void *",
    "int": "int ",
    "bool": "int ",
    "double": "double ",
    "int64": "long long ",
    "void": "void ",
}
STUB_ARG = {
    "shape": "raw_shape *{n}",
    "shapes": "raw_shape **{n}",
    "doubles": "double *{n}",
    "double": "double {n}",
    "int": "int32_t {n}",
    "bool": "int32_t {n}",
    "string": "moonbit_bytes_t {n}",
}
STUB_RET = {
    "shape": "raw_shape *",
    "int": "int32_t ",
    "bool": "int32_t ",
    "double": "double ",
    "int64": "int64_t ",
    "void": "void ",
}
MBT_ARG = {
    "shape": "RawShape",
    "shapes": "FixedArray[RawShape]",
    "doubles": "FixedArray[Double]",
    "double": "Double",
    "int": "Int",
    "bool": "Bool",
    "string": "Bytes",
}
MBT_RET = {
    "shape": "RawShape",
    "int": "Int",
    "bool": "Bool",
    "double": "Double",
    "int64": "Int64",
    "void": "Unit",
}
BORROWED = {"shape", "shapes", "doubles", "string"}


def parse():
    funcs = []
    for line in SPEC.splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        comment = ""
        if "#" in line:
            line, comment = line.split("#", 1)
            line, comment = line.strip(), comment.strip()
        m = re.fullmatch(r"(\w+) (\w+)\((.*)\)", line)
        assert m, line
        ret, name, args = m.groups()
        params = []
        for a in filter(None, (x.strip() for x in args.split(","))):
            ty, n = a.split()
            params.append((ty, n))
        funcs.append((ret, name, params, comment))
    return funcs


def mbt_name(name):
    return "raw_" + name[len("tp_"):]


def main():
    root = pathlib.Path(__file__).resolve().parent.parent
    funcs = parse()

    h = [
        "// Generated by tools/gen_ffi.py. Do not edit; edit the spec there.",
        "// Implemented in shim/topo_shim.cpp. Shapes are heap TopoDS_Shape*.",
        "#pragma once",
        "#ifdef __cplusplus",
        'extern "C" {',
        "#endif",
        "",
    ]
    for ret, name, params, comment in funcs:
        args = ", ".join(C_ARG[t].format(n=n) for t, n in params) or "void"
        if comment:
            h.append(f"// {comment}")
        h.append(f"{C_RET[ret]}{name}({args});")
    h += ["", "#ifdef __cplusplus", "}", "#endif", ""]
    (root / "shim/topo_api.h").write_text("\n".join(h))

    c = [
        "// Generated by tools/gen_ffi.py. Do not edit; edit the spec there.",
        "//",
        "// A MoonBit RawShape is an external object holding one pointer to a heap",
        "// TopoDS_Shape owned by libocc_shim; its finalizer frees the C++ shape.",
        "",
        "#include <moonbit.h>",
        "#include <stdint.h>",
        "#include <stdlib.h>",
        "#include <string.h>",
        "",
        "const char *tp_last_error(void);",
        "long tp_live_shapes(void);",
        "void tp_shape_free(void *s);",
        "",
    ]
    for ret, name, params, _ in funcs:
        args = ", ".join(C_ARG[t].format(n=n) for t, n in params) or "void"
        c.append(f"{C_RET[ret]}{name}({args});")
    c += [
        "",
        "typedef struct {",
        "  void *shape; // TopoDS_Shape*, or NULL when the operation failed",
        "} raw_shape;",
        "",
        "static void finalize_shape(void *self) {",
        "  raw_shape *r = (raw_shape *)self;",
        "  if (r->shape) {",
        "    tp_shape_free(r->shape);",
        "    r->shape = NULL;",
        "  }",
        "}",
        "",
        "static raw_shape *wrap(void *shape) {",
        "  raw_shape *r = (raw_shape *)moonbit_make_external_object(finalize_shape,",
        "                                                           sizeof(raw_shape));",
        "  r->shape = shape;",
        "  return r;",
        "}",
        "",
        "static char *to_cstr(moonbit_bytes_t b) {",
        "  int32_t n = Moonbit_array_length(b);",
        "  char *s = (char *)malloc((size_t)n + 1);",
        "  memcpy(s, b, (size_t)n);",
        "  s[n] = '\\0';",
        "  return s;",
        "}",
        "",
        "static const void **unwrap_all(raw_shape **items) {",
        "  int32_t n = Moonbit_array_length(items);",
        "  const void **out = (const void **)malloc(sizeof(void *) * (n > 0 ? n : 1));",
        "  for (int32_t i = 0; i < n; ++i) out[i] = items[i]->shape;",
        "  return out;",
        "}",
        "",
        "MOONBIT_FFI_EXPORT int32_t mbt_tp_is_null(raw_shape *r) { return r->shape == NULL; }",
        "",
        "MOONBIT_FFI_EXPORT moonbit_bytes_t mbt_tp_last_error(void) {",
        "  const char *msg = tp_last_error();",
        "  int32_t n = (int32_t)strlen(msg);",
        "  moonbit_bytes_t b = moonbit_make_bytes(n, 0);",
        "  memcpy(b, msg, (size_t)n);",
        "  return b;",
        "}",
        "",
        "MOONBIT_FFI_EXPORT int64_t mbt_tp_live_shapes(void) { return tp_live_shapes(); }",
        "",
    ]
    for ret, name, params, _ in funcs:
        sargs = ", ".join(STUB_ARG[t].format(n=n) for t, n in params) or "void"
        pre, post, call = [], [], []
        for t, n in params:
            if t == "shape":
                call.append(f"{n}->shape")
            elif t == "shapes":
                pre.append(f"  const void **{n}_c = unwrap_all({n});")
                post.append(f"  free((void *){n}_c);")
                call.append(f"{n}_c, Moonbit_array_length({n})")
            elif t == "string":
                pre.append(f"  char *{n}_c = to_cstr({n});")
                post.append(f"  free({n}_c);")
                call.append(f"{n}_c")
            else:
                call.append(n)
        expr = f"{name}({', '.join(call)})"
        c.append(f"MOONBIT_FFI_EXPORT {STUB_RET[ret]}mbt_{name}({sargs}) {{")
        c.extend(pre)
        if ret == "void":
            c.append(f"  {expr};")
            c.extend(post)
        else:
            ctype = {"shape": "void *", "int": "int32_t ", "bool": "int32_t ",
                     "double": "double ", "int64": "int64_t "}[ret]
            c.append(f"  {ctype}result = {expr};")
            c.extend(post)
            c.append("  return wrap(result);" if ret == "shape" else "  return result;")
        c.append("}")
        c.append("")
    (root / "src/topology/stub.c").write_text("\n".join(c))

    m = [
        "// Generated by tools/gen_ffi.py. Do not edit; edit the spec there.",
        "",
        "///|",
        "/// A handle to one OpenCascade TopoDS_Shape; freed when unreachable.",
        "type RawShape",
        "",
        "///|",
        "#borrow(s)",
        'extern "C" fn raw_is_null(s : RawShape) -> Bool = "mbt_tp_is_null"',
        "",
        "///|",
        'extern "C" fn raw_last_error() -> Bytes = "mbt_tp_last_error"',
        "",
        "///|",
        'extern "C" fn raw_live_shapes() -> Int64 = "mbt_tp_live_shapes"',
        "",
    ]
    for ret, name, params, comment in funcs:
        borrowed = [n for t, n in params if t in BORROWED]
        margs = ", ".join(f"{n} : {MBT_ARG[t]}" for t, n in params)
        m.append("///|")
        if comment:
            m.append(f"/// {comment}")
        if borrowed:
            m.append(f"#borrow({', '.join(borrowed)})")
        m.append(f'extern "C" fn {mbt_name(name)}({margs}) -> {MBT_RET[ret]} = "mbt_{name}"')
        m.append("")
    (root / "src/topology/ffi.mbt").write_text("\n".join(m))
    print(f"generated {len(funcs)} functions")


if __name__ == "__main__":
    main()
