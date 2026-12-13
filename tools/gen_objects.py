#!/usr/bin/env python3
"""Generate src/build123d/objects_gen.mbt: the trait plumbing of the
algebra types and objects.

In build123d, Box is a Part, Circle a Sketch, Line an Edge and Polyline a
Wire, by inheritance. Here each object is its own struct holding its base
(`priv base : Part` etc.); this script writes, for every one of them, the
AnyShape / ShapeLike / Mixin1D / Mixin3D implementations that delegate to
the base, the `pub extend` lines that make the trait methods callable with
dot syntax, booleans that return the base algebra type (Box.sub(...) is a
Part, as in build123d), and Show.

Edit OBJECTS below when adding an object, then run
    python3 tools/gen_objects.py
"""
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parent.parent
TOPO = ROOT / "src/topology"

# name -> kind. Kinds: part, sketch, curve (the algebra types, holding a
# Compound), and objects whose base is one of them or an Edge or Wire.
ALGEBRA = {"Part": "part", "Sketch": "sketch", "Curve": "curve"}
OBJECTS = {
    # objects_part.py
    "Box": "Part", "Cone": "Part", "Cylinder": "Part", "Sphere": "Part",
    "Torus": "Part", "Wedge": "Part", "Hole": "Part",
    "CounterBoreHole": "Part", "CounterSinkHole": "Part", "ConvexPolyhedron": "Part",
    # objects_sketch.py
    "Circle": "Sketch", "Ellipse": "Sketch", "Polygon": "Sketch",
    "Rectangle": "Sketch", "RectangleRounded": "Sketch", "RegularPolygon": "Sketch", "Trapezoid": "Sketch",
    "Triangle": "Sketch", "SlotCenterToCenter": "Sketch",
    "SlotOverall": "Sketch", "SlotCenterPoint": "Sketch",
    "SlotCurve": "Sketch", "SlotArc": "Sketch", "Superellipse": "Sketch",
    # objects_curve.py: edges
    "Line": "Edge", "Spline": "Edge", "Bezier": "Edge",
    "ThreePointArc": "Edge", "CenterArc": "Edge", "RadiusArc": "Edge",
    "SagittaArc": "Edge", "TangentArc": "Edge", "JernArc": "Edge",
    "PolarLine": "Edge", "Helix": "Edge", "EllipticalCenterArc": "Edge",
    "BSpline": "Edge", "ParabolicCenterArc": "Edge", "HyperbolicCenterArc": "Edge",
    # objects_curve.py: wires
    "Polyline": "Wire", "FilletPolyline": "Wire",
    # objects_sketch.py: text; drafting.py
    "Text": "Sketch", "ArrowHead": "Sketch", "Arrow": "Sketch",
    "DimensionLine": "Sketch", "ExtensionLine": "Sketch", "TechnicalDrawing": "Sketch",
    # objects_curve.py, the rest (objects_curve2.mbt)
    "ConstrainedArcs": "Curve", "ConstrainedLines": "Curve",
    "DoubleTangentArc": "Edge", "EllipticalStartArc": "Edge",
    "BlendCurve": "Edge", "IntersectingLine": "Edge", "Airfoil": "Wire",
}

# Read-only attributes some objects keep (build123d's `self.x = ...` in
# __init__): name -> [(field, type, default)]. The constructor sets them;
# a copy made from shape data alone (moved, located, ...) gets the default.
EXTRA = {
    "Text": [
        ("txt", "String", '""'), ("font_size", "Double", "0.0"), ("font", "String", '""'),
        ("font_path", "String", '""'), ("font_style", "@enums.FontStyle", "Regular"),
        ("text_align", "(@enums.TextAlign, @enums.TextAlign)", "(Center, Center)"),
        ("position_on_path", "Double", "0.0"), ("single_line_width", "Double", "0.0"),
        ("rotation", "Double", "0.0"),
    ],
    "DimensionLine": [("dimension", "Double", "0.0"), ("label_str", "String", '""')],
    "ExtensionLine": [("dimension", "Double", "0.0"), ("label_str", "String", '""')],
}

# What each base contributes.
BASE = {
    "part": dict(cls="Compound", dim="Some(3)", order="4.0", mixins=["Mixin3D"], booleans="Part", inner="@topology.Compound"),
    "sketch": dict(cls="Compound", dim="Some(2)", order="4.0", mixins=[], booleans="Sketch", inner="@topology.Compound"),
    "curve": dict(cls="Compound", dim="Some(1)", order="4.0", mixins=[], booleans="Curve", inner="@topology.Compound"),
    "Part": dict(cls="Compound", dim="Some(3)", order="4.0", mixins=["Mixin3D"], booleans="Part", inner="Part"),
    "Sketch": dict(cls="Compound", dim="Some(2)", order="4.0", mixins=[], booleans="Sketch", inner="Sketch"),
    "Curve": dict(cls="Compound", dim="Some(1)", order="4.0", mixins=[], booleans="Curve", inner="Curve"),
    "Edge": dict(cls="Edge", dim="Some(1)", order="1.0", mixins=["Mixin1D"], booleans=None, inner="@topology.Edge"),
    "Wire": dict(cls="Wire", dim="Some(1)", order="1.5", mixins=["Mixin1D"], booleans=None, inner="@topology.Wire"),
}

src = "".join(p.read_text() for p in sorted(TOPO.glob("*.mbt")) if not p.name.endswith("_test.mbt"))


def methods(trait):
    body = re.search(r"pub\(open\) trait %s(?::[^{]*)? \{(.*?)\n\}" % trait, src, re.S).group(1)
    return re.findall(r"^\s+([a-z_0-9]+)\(", body, re.M)


SHAPELIKE = methods("ShapeLike")
ANYSHAPE = methods("AnyShape")
MIXIN = {"Mixin1D": methods("Mixin1D"), "Mixin3D": methods("Mixin3D")}
# booleans redefined to return the algebra type; trait plumbing not exposed
REDEFINED = {"add", "sub", "fuse", "cut", "intersect"}
HIDDEN = {"from_data"}


PKG = "".join(
    q.read_text() for q in sorted((ROOT / "src/build123d").glob("*.mbt"))
    if q.name != "objects_gen.mbt" and not q.name.endswith("_test.mbt")
)


def inherent(name):
    return set(re.findall(r"pub fn(?:\[[^\]]*\])? %s::([a-z_0-9]+)" % name, PKG))


def gen(name, base):
    b = BASE[base]
    out = []
    w = out.append
    w(f"// --- {name}\n")
    extra = EXTRA.get(name, [])
    fields = "".join(f"  {f} : {t}\n" for f, t, _ in extra)
    defaults = "".join(f", {f}: {d}" for f, _, d in extra)
    # moving keeps the attributes, as build123d's moved copy does
    if extra:
        moved_at = "{ ..self, base: self.moved(place.location()).base }"
        moved_each = "places.locations().map(loc => { ..self, base: self.moved(loc).base })"
    else:
        moved_at = "self.moved(place.location())"
        moved_each = "places.locations().map(loc => self.moved(loc))"
    w(f"///|\npub struct {name} {{\n  priv base : {b['inner']}\n{fields}}}\n")
    w(f"///|\npub impl @topology.AnyShape for {name} with shape_data(self) {{\n  self.base.shape_data()\n}}\n")
    w(f"///|\npub impl @topology.AnyShape for {name} with class_type(_) {{\n  {b['cls']}\n}}\n")
    w(f"///|\npub impl @topology.ShapeLike for {name} with from_data(data) {{\n  {{ base: @topology.ShapeLike::from_data(data){defaults} }}\n}}\n")
    w(f"///|\npub impl @topology.ShapeLike for {name} with dim(_) {{\n  {b['dim']}\n}}\n")
    w(f"///|\npub impl @topology.ShapeLike for {name} with order(_) {{\n  {b['order']}\n}}\n")
    w(f"///|\npub impl @topology.ShapeLike for {name} with center(self) {{\n  self.base.center()\n}}\n")
    w(f"///|\npub impl @topology.ShapeLike for {name} with volume(self) {{\n  self.base.volume()\n}}\n")
    if base in ("Wire",):
        w(f"///|\npub impl @topology.ShapeLike for {name} with edges(self, select? = All) {{\n  self.base.edges(select~)\n}}\n")
    for mixin in b["mixins"]:
        if mixin == "Mixin1D":
            w(f"///|\npub impl @topology.Mixin1D for {name} with position_at(\n  self,\n  position,\n  position_mode? = Parameter,\n) {{\n  self.base.position_at(position, position_mode~)\n}}\n")
            w(f"///|\npub impl @topology.Mixin1D for {name} with param_at(self, position) {{\n  self.base.param_at(position)\n}}\n")
            w(f"///|\npub impl @topology.Mixin1D for {name} with param_at_point(self, point, normalize? = true) {{\n  self.base.param_at_point(point, normalize~)\n}}\n")
            w(f"///|\npub impl @topology.Mixin1D for {name} with trim(self, start, end) {{\n  {{ base: self.base.trim(start, end) }}\n}}\n")
            w(f"///|\npub impl @topology.Mixin1D for {name} with geom_equal(\n  self,\n  other,\n  tol? = 1.0e-6,\n  num_interpolation_points? = 5,\n) {{\n  self.base.geom_equal(other.base, tol~, num_interpolation_points~)\n}}\n")
        else:
            w(f"///|\npub impl @topology.{mixin} for {name}\n")
    own = inherent(name) | {f"as_{base.lower()}"}
    shape_like = [m for m in SHAPELIKE if m not in HIDDEN and m not in own and (b["booleans"] is None or m not in REDEFINED)]
    w(f"///|\npub extend {name} with @topology.AnyShape::{{{', '.join(ANYSHAPE)}}}\n")
    w(f"///|\npub extend {name} with @topology.ShapeLike::{{{', '.join(shape_like)}}}\n")
    for mixin in b["mixins"]:
        w(f"///|\npub extend {name} with @topology.{mixin}::{{{', '.join(MIXIN[mixin])}}}\n")
    result = b["booleans"]
    if result is not None:
        conv = {"Part": "part", "Sketch": "sketch", "Curve": "curve"}[result]
        w(f"""///|
/// Fuse with `other` (build123d `+`).
pub fn {name}::add(self : {name}, other : &@topology.AnyShape) -> {result} raise {{
  {result}::from_shape(@topology.ShapeLike::add(self, [other]))
}}
""")
        w(f"""///|
/// Cut `other` away (build123d `-`).
pub fn {name}::sub(self : {name}, other : &@topology.AnyShape) -> {result} raise {{
  {result}::from_shape(@topology.ShapeLike::sub(self, [other]))
}}
""")
        w(f"""///|
/// Keep what is common with `other` (build123d `&`).
pub fn {name}::intersect(self : {name}, other : &@topology.AnyShape) -> {result} raise {{
  {result}::from_shape(self.as_shape().common([other]))
}}
""")
        w(f"""///|
/// Fuse with all of `others` at once (build123d `fuse`).
pub fn[T : @topology.AnyShape] {name}::fuse(
  self : {name},
  others : Array[T],
  glue? : Bool = false,
  tol? : Double,
) -> {result} raise {{
  let others = others.map(o => (o : &@topology.AnyShape))
  {result}::from_shape(@topology.ShapeLike::fuse(self, others, glue~, tol?=tol))
}}
""")
        w(f"""///|
/// Cut all of `others` away at once (build123d `cut`).
pub fn[T : @topology.AnyShape] {name}::cut(self : {name}, others : Array[T]) -> {result} raise {{
  let others = others.map(o => (o : &@topology.AnyShape))
  {result}::from_shape(@topology.ShapeLike::cut(self, others))
}}
""")
        if result == "Sketch":
            w(f"""///|
/// Extrude into a Part (build123d `extrude(sketch, amount)`).
pub fn {name}::extrude(
  self : {name},
  amount? : Double,
  dir? : @geometry.Vector,
  until? : @enums.Until,
  target? : &@topology.AnyShape,
  both? : Bool = false,
  taper? : Double = 0.0,
) -> Part raise {{
  extrude(self, amount?, dir?, until?, target?, both~, taper~)
}}
""")
            w(f"""///|
/// Revolve into a Part (build123d `revolve(sketch, axis, revolution_arc)`).
pub fn {name}::revolve(
  self : {name},
  axis? : @geometry.Axis = @geometry.Axis::z(),
  revolution_arc? : Double = 360.0,
) -> Part raise {{
  revolve(self, axis~, revolution_arc~)
}}
""")
            w(f"""///|
/// Round the given corners (build123d's 2D `fillet`).
pub fn {name}::fillet(
  self : {name},
  radius : Double,
  vertices : Array[@topology.Vertex],
) -> Sketch raise {{
  fillet_vertices(self, radius, vertices)
}}
""")
            w(f"""///|
/// Chamfer the given corners (build123d's 2D `chamfer`).
pub fn {name}::chamfer(
  self : {name},
  length : Double,
  vertices : Array[@topology.Vertex],
  length2? : Double,
  angle? : Double,
) -> Sketch raise {{
  chamfer_vertices(self, length, vertices, length2?, angle?)
}}
""")
            w(f"""///|
/// Offset in its plane (build123d `offset(sketch, amount)`).
pub fn {name}::offset(
  self : {name},
  amount : Double,
  kind? : @enums.Kind = Arc,
) -> Sketch raise {{
  offset([self], amount, kind~).sketch()
}}
""")
        if name != result:
            w(f"""///|
/// The object as a plain {result}.
pub fn {name}::{conv}(self : {name}) -> {result} {{
  (@topology.ShapeLike::from_data(self.shape_data()) : {result})
}}
""")
    else:
        acc = base.lower()
        w(f"""///|
/// The object as a plain {base}.
pub fn {name}::as_{acc}(self : {name}) -> @topology.{base} {{
  self.base
}}
""")
    w(f"""///|
/// The object moved to `place` (build123d `Pos(...) * obj`).
pub fn {name}::at(self : {name}, place : &Placement) -> {name} raise {{
  {moved_at}
}}
""")
    w(f"""///|
/// A copy at each of `places` (build123d `Locations(...) * obj`).
pub fn[L : Places] {name}::at_each(self : {name}, places : L) -> Array[{name}] raise {{
  {moved_each}
}}
""")
    w(f"""///|
pub impl Show for {name} with output(self, logger) {{
  logger.write_string(describe("{name}", self))
}}
""")
    return "\n".join(out)


def main():
    parts = ["// Generated by tools/gen_objects.py: do not edit.\n"]
    for name, kind in ALGEBRA.items():
        parts.append(gen(name, kind))
    for name, base in OBJECTS.items():
        parts.append(gen(name, base))
    (ROOT / "src/build123d/objects_gen.mbt").write_text("\n".join(parts))
    print(f"objects_gen.mbt: {len(ALGEBRA) + len(OBJECTS)} types")


main()
