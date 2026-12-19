// build123d/topology/shape_core.py: the behaviour every shape shares.
//
// Python's class hierarchy (Shape -> Mixin1D -> Edge, ...) becomes traits:
// `ShapeLike` carries what every shape can do, with default methods, and
// each concrete type (Vertex, Edge, Wire, Face, Shell, Solid, Compound)
// implements it; extends.mbt promotes the trait methods so they are called
// as ordinary methods (`solid.edges()`). `Shape` is the enum of all of them,
// for results whose type is only known at run time. Any shape can be passed
// where `&AnyShape` is expected.
//
// A shape made by an operation that records carries its ShapeHistory
// (history.mbt), and the selectors take `select=Last`/`New` from it.
//
// Not ported: parent/child links (joints live in build123d's JointDict,
// assemblies in io.mbt's Assembly). Materials come from the separate
// bd_materials package.

///|
/// An OpenCascade operation failed; the payload is OpenCascade's message.
pub suberror OcctError {
  OcctError(String)
}

///|
pub impl Show for OcctError with fn output(self, logger) {
  match self {
    OcctError(msg) => logger.write_string("OcctError: " + msg)
  }
}

///|
fn last_error() -> String {
  @utf8.decode_lossy(raw_last_error())
}

///|
/// The shape an OpenCascade call returned, or its error.
fn check(raw : RawShape) -> RawShape raise OcctError {
  if raw_is_null(raw) {
    raise OcctError(last_error())
  }
  raw
}

///|
/// Raise the error of the last OpenCascade call, if it set one.
fn check_ok() -> Unit raise OcctError {
  let msg = last_error()
  if msg != "" {
    raise OcctError(msg)
  }
}

///|
/// Number of OpenCascade shapes currently alive (for leak checks).
pub fn live_shape_count() -> Int64 {
  raw_live_shapes()
}

///|
fn value_error(msg : String) -> Error {
  @geometry.ValueError(msg)
}

// ---------------------------------------------------------------------------
// Shape types

///|
/// The topological type of a shape (OpenCascade's TopAbs_ShapeEnum, in its
/// order); `Show` gives build123d's `shape_type` names.
#derive(Eq, Hash, Compare)
pub(all) enum ShapeType {
  Compound
  CompSolid
  Solid
  Shell
  Face
  Wire
  Edge
  Vertex
}

///|
fn ShapeType::of_int(i : Int32) -> ShapeType {
  match i {
    0 => Compound
    1 => CompSolid
    2 => Solid
    3 => Shell
    4 => Face
    5 => Wire
    6 => Edge
    _ => Vertex
  }
}

///|
fn ShapeType::to_int(self : ShapeType) -> Int32 {
  match self {
    Compound => 0
    CompSolid => 1
    Solid => 2
    Shell => 3
    Face => 4
    Wire => 5
    Edge => 6
    Vertex => 7
  }
}

///|
pub impl Show for ShapeType with fn output(self, logger) {
  logger.write_string(
    match self {
      Compound => "Compound"
      CompSolid => "CompSolid"
      Solid => "Solid"
      Shell => "Shell"
      Face => "Face"
      Wire => "Wire"
      Edge => "Edge"
      Vertex => "Vertex"
    },
  )
}

///|
fn raw_type(raw : RawShape) -> ShapeType {
  ShapeType::of_int(raw_shape_type(raw))
}

// ---------------------------------------------------------------------------
// Shape data

///|
/// What a shape object holds: the OpenCascade shape (build123d's `wrapped`)
/// and the attributes build123d keeps beside it. Shared, like a Python
/// object: two values holding the same `ShapeData` are the same shape.
struct ShapeData {
  mut raw : RawShape
  mut label : String
  mut color : @geometry.Color?
  mut topo_path : Array[Shape]
  mut material : @bd_materials.FinishedMaterial?
  /// the record of the operation that made the shape (build123d `_history`)
  mut history : ShapeHistory?
  /// a handle to the shape where it stood when recorded (`_history_at`)
  mut history_at : RawShape?
}

///|
fn ShapeData::new(raw : RawShape) -> ShapeData {
  {
    raw,
    label: "",
    color: None,
    topo_path: [],
    material: None,
    history: None,
    history_at: None,
  }
}

///|
/// A copy of the attributes around another OpenCascade shape (build123d's
/// `_placed`/`_copied` for a shape without children).
fn ShapeData::with_raw(self : ShapeData, raw : RawShape) -> ShapeData {
  {
    raw,
    label: self.label,
    color: self.color,
    topo_path: self.topo_path,
    material: self.material,
    history: None,
    history_at: None,
  }
}

///|
fn empty_compound_raw() -> RawShape {
  raw_empty_compound()
}

///|
fn ShapeData::empty() -> ShapeData {
  ShapeData::new(empty_compound_raw())
}

///|
fn raw_is_empty(raw : RawShape) -> Bool {
  raw_shape_type(raw) == 0 && raw_nb_children(raw) == 0
}

///|
/// The children of an OpenCascade shape, in TopoDS_Iterator order.
fn raw_children(raw : RawShape) -> Array[RawShape] {
  let n = raw_nb_children(raw)
  Array::makei(n, i => raw_child(raw, i))
}

///|
fn raw_compound(items : Array[RawShape]) -> RawShape {
  raw_make_compound(FixedArray::from_array(items))
}

///|
/// build123d's get_top_level_topods_shapes: the non-compound shapes,
/// looking through nested compounds.
fn top_level_raw(raw : RawShape) -> Array[RawShape] {
  let out = []
  let stack = [raw]
  while stack.pop() is Some(current) {
    if raw_shape_type(current) == 0 {
      for child in raw_children(current) {
        if raw_shape_type(child) == 0 {
          stack.push(child)
        } else {
          out.push(child)
        }
      }
    } else {
      out.push(current)
    }
  }
  out
}

///|
/// build123d's unwrap_topods_compound: a compound of one shape becomes that
/// shape (looking through nested single-child compounds when `fully`).
fn unwrap_compound(raw : RawShape, fully : Bool) -> RawShape {
  if raw_shape_type(raw) == 0 && raw_nb_children(raw) == 1 {
    let single = raw_child(raw, 0)
    if raw_shape_type(single) == 0 {
      return unwrap_compound(single, fully)
    }
    return if fully { single } else { raw }
  }
  raw
}

///|
/// build123d's topods_dim: 0..3, or None for mixed compounds.
fn raw_dim(raw : RawShape) -> Int32? {
  match raw_type(raw) {
    Vertex => Some(0)
    Edge | Wire => Some(1)
    Face | Shell => Some(2)
    Solid => Some(3)
    Compound => {
      let dims = top_level_raw(raw).map(raw_dim)
      if dims.length() > 0 && dims.iter().all(d => d == dims[0]) {
        dims[0]
      } else {
        None
      }
    }
    CompSolid => None
  }
}

// ---------------------------------------------------------------------------
// The traits

///|
/// Anything holding a shape; lets methods take a shape of any type.
pub(open) trait AnyShape {
  fn shape_data(Self) -> ShapeData
  /// The type this object is, even when empty (an empty `Solid` is a Solid).
  fn class_type(Self) -> ShapeType
}

///|
/// What every shape can do (build123d's `Shape`). The first six methods are
/// implemented by each type; the rest have defaults.
pub(open) trait ShapeLike: AnyShape {
  /// A new object of this type around `data`.
  fn from_data(ShapeData) -> Self
  /// Topological dimension, None when mixed.
  fn dim(Self) -> Int32?
  /// build123d's class `order`, used to type boolean results.
  fn order(Self) -> Double
  /// The shape's centre, as build123d's `center()` with default arguments.
  fn center(Self) -> @geometry.Vector raise
  fn volume(Self) -> Double = _
  fn is_empty(Self) -> Bool = _
  fn shape_type(Self) -> ShapeType = _
  fn as_shape(Self) -> Shape = _
  fn label(Self) -> String = _
  fn set_label(Self, String) -> Unit = _
  fn color(Self) -> @geometry.Color? = _
  fn set_color(Self, @geometry.Color?) -> Unit = _
  fn material(Self) -> @bd_materials.FinishedMaterial? = _
  fn set_material(Self, @bd_materials.FinishedMaterial?) -> Unit raise = _
  fn set_material_name(Self, String) -> Unit raise = _
  fn mass(
    Self,
    mass_unit? : @enums.MeasureUnit,
    length_unit? : @enums.MeasureUnit,
  ) -> Double raise = _
  fn topo_parent(Self) -> Shape? = _
  fn topo_owner(Self) -> Shape? = _
  fn is_valid(Self) -> Bool = _
  fn area(Self) -> Double = _
  fn geom_type(Self) -> @enums.GeomType raise = _
  fn location(Self) -> @geometry.Location raise = _
  fn set_location(Self, @geometry.Location) -> Unit = _
  fn position(Self) -> @geometry.Vector raise = _
  fn set_position(Self, @geometry.Vector) -> Unit raise = _
  fn orientation(Self) -> @geometry.Vector raise = _
  fn set_orientation(Self, @geometry.Vector) -> Unit raise = _
  fn matrix_of_inertia(Self) -> Array[Array[Double]] raise = _
  fn static_moments(Self) -> (Double, Double, Double) raise = _
  fn principal_properties(Self) -> Array[(@geometry.Vector, Double)] raise = _
  fn radius_of_gyration(Self, @geometry.Axis) -> Double raise = _
  fn compute_volume(Self) -> Double raise = _
  fn bounding_box(Self, optimal? : Bool) -> @geometry.BoundBox raise = _
  fn clean(Self) -> Self = _
  fn fix(Self) -> Self raise = _
  fn is_same(Self, &AnyShape) -> Bool = _
  fn is_equal(Self, &AnyShape) -> Bool = _
  fn hash_code(Self) -> Int64 = _
  /// The record of the operation that made the shape (build123d `_history`).
  fn history(Self) -> ShapeHistory? = _
  fn vertices(Self, select? : @enums.Select) -> ShapeList[Vertex] raise = _
  fn vertex(Self) -> Vertex raise = _
  fn edges(Self, select? : @enums.Select) -> ShapeList[Edge] raise = _
  fn edge(Self) -> Edge raise = _
  fn wires(Self, select? : @enums.Select) -> ShapeList[Wire] raise = _
  fn wire(Self) -> Wire raise = _
  fn faces(Self, select? : @enums.Select) -> ShapeList[Face] raise = _
  fn face(Self) -> Face raise = _
  fn shells(Self, select? : @enums.Select) -> ShapeList[Shell] raise = _
  fn shell(Self) -> Shell raise = _
  fn solids(Self, select? : @enums.Select) -> ShapeList[Solid] raise = _
  fn solid(Self) -> Solid raise = _
  fn compounds(Self) -> ShapeList[Compound] raise = _
  fn compound(Self) -> Compound raise = _
  fn get_top_level_shapes(Self) -> ShapeList[Shape] raise = _
  fn moved(Self, @geometry.Location) -> Self raise = _
  fn located(Self, @geometry.Location) -> Self raise = _
  fn move_by(Self, @geometry.Location) -> Self = _
  fn locate(Self, @geometry.Location) -> Self = _
  fn rotate(Self, @geometry.Axis, Double, transform? : Bool) -> Self raise = _
  fn translate(Self, @geometry.Vector) -> Self raise = _
  fn scale(Self, Double, about? : @geometry.Vector) -> Self raise = _
  fn mirror(Self, mirror_plane? : @geometry.Plane) -> Self raise = _
  fn distance(Self, &AnyShape) -> Double raise = _
  fn distance_to(Self, &AnyShape) -> Double raise = _
  fn distance_to_point(Self, @geometry.Vector) -> Double raise = _
  fn distance_to_with_closest_points(Self, &AnyShape) -> (
    Double,
    @geometry.Vector,
    @geometry.Vector,
  ) raise = _
  fn closest_points(Self, &AnyShape) -> (@geometry.Vector, @geometry.Vector) raise = _
  fn fuse(Self, Array[&AnyShape], glue? : Bool, tol? : Double) -> Shape raise = _
  fn cut(Self, Array[&AnyShape]) -> Shape raise = _
  fn add(Self, Array[&AnyShape]) -> Shape raise = _
  fn sub(Self, Array[&AnyShape]) -> Shape raise = _
  fn tessellate(Self, Double, angular_tolerance? : Double) -> (
    Array[@geometry.Vector],
    Array[(Int32, Int32, Int32)],
  ) raise = _
  fn edge_polylines(Self, Double, angular_tolerance? : Double) -> Array[
    Array[@geometry.Vector],
  ] raise = _
  fn tessellate_with_uvs(
    Self,
    Double,
    angular_tolerance? : Double,
    atlas_packing? : Bool,
    atlas_gutter? : Double,
  ) -> (
    Array[@geometry.Vector],
    Array[(Int32, Int32, Int32)],
    Array[@geometry.Vector],
    Array[(Double, Double)],
  ) raise = _
}

///|
fn[S : AnyShape] data_of(s : S) -> ShapeData {
  AnyShape::shape_data(s)
}

///|
fn[S : AnyShape] raw_of(s : S) -> RawShape {
  AnyShape::shape_data(s).raw
}

///|
fn any_raw(s : &AnyShape) -> RawShape {
  s.shape_data().raw
}

///|
fn any_is_empty(s : &AnyShape) -> Bool {
  raw_is_empty(any_raw(s))
}

///|
impl ShapeLike with fn volume(_self) {
  0.0
}

///|
impl ShapeLike with fn is_empty(self) {
  raw_is_empty(raw_of(self))
}

///|
impl ShapeLike with fn shape_type(self) {
  if self.is_empty() {
    AnyShape::class_type(self)
  } else {
    raw_type(raw_of(self))
  }
}

///|
impl ShapeLike with fn as_shape(self) {
  Shape::of_data(AnyShape::class_type(self), data_of(self))
}

///|
impl ShapeLike with fn label(self) {
  data_of(self).label
}

///|
impl ShapeLike with fn set_label(self, label) {
  data_of(self).label = label
}

///|
impl ShapeLike with fn color(self) {
  data_of(self).color
}

///|
impl ShapeLike with fn set_color(self, color) {
  data_of(self).color = color
}

///|
impl ShapeLike with fn topo_parent(self) {
  let path = data_of(self).topo_path
  if path.length() > 0 {
    Some(path[0])
  } else {
    None
  }
}

///|
impl ShapeLike with fn topo_owner(self) {
  data_of(self).topo_path.last()
}

///|
fn[S : ShapeLike] needs_geometry(self : S, asked_for : String) -> Unit raise {
  if self.is_empty() {
    raise value_error(
      "An empty \{AnyShape::class_type(self)} has no \{asked_for}",
    )
  }
}

///|
impl ShapeLike with fn is_valid(self) {
  if self.is_empty() {
    true
  } else {
    raw_is_valid(raw_of(self))
  }
}

///|
/// GProp results: mass, centre of mass, inertia matrix, static moments.
priv struct GProps {
  mass : Double
  center : @geometry.Vector
  inertia : Array[Array[Double]]
  moments : (Double, Double, Double)
}

///|
/// kind: 0 linear, 1 surface, 2 volume.
fn gprops(raw : RawShape, kind : Int32) -> GProps raise OcctError {
  let out = FixedArray::make(16, 0.0)
  if !raw_gprops(raw, kind, out) {
    raise OcctError(last_error())
  }
  {
    mass: out[0],
    center: @geometry.Vector::new(out[1], out[2], out[3]),
    inertia: [
      [out[4], out[5], out[6]],
      [out[7], out[8], out[9]],
      [out[10], out[11], out[12]],
    ],
    moments: (out[13], out[14], out[15]),
  }
}

///|
/// build123d's shape_properties_LUT: which properties measure a shape type.
fn properties_kind(t : ShapeType) -> Int32? {
  match t {
    Vertex => None
    Edge | Wire => Some(0)
    Face | Shell => Some(1)
    Solid | Compound | CompSolid => Some(2)
  }
}

///|
impl ShapeLike with fn area(self) {
  if self.is_empty() {
    return 0.0
  }
  (gprops(raw_of(self), 1) catch { _ => return 0.0 }).mass
}

///|
impl ShapeLike with fn geom_type(self) {
  if self.is_empty() {
    raise value_error("Cannot determine geometry type of an empty shape")
  }
  let raw = raw_of(self)
  let code = raw_geom_type(raw)
  match raw_type(raw) {
    Edge =>
      match code {
        0 => Line
        1 => Circle
        2 => Ellipse
        3 => Hyperbola
        4 => Parabola
        5 => Bezier
        6 => BSpline
        7 => Offset
        _ => Other
      }
    Face =>
      match code {
        0 => Plane
        1 => Cylinder
        2 => Cone
        3 => Sphere
        4 => Torus
        5 => Bezier
        6 => BSpline
        7 => Revolution
        8 => Extrusion
        9 => Offset
        _ => Other
      }
    _ => Other
  }
}

///|
fn location_of_raw(raw : RawShape) -> @geometry.Location {
  let parts = FixedArray::make(13, 0.0)
  raw_location(raw, parts)
  @geometry.Location::from_trsf_parts(parts[:])
}

///|
fn loc_parts(loc : @geometry.Location) -> FixedArray[Double] {
  loc.to_trsf_parts()
}

///|
impl ShapeLike with fn location(self) {
  needs_geometry(self, "location")
  location_of_raw(raw_of(self))
}

///|
impl ShapeLike with fn set_location(self, value) {
  if !self.is_empty() {
    raw_set_location(raw_of(self), loc_parts(value))
  }
}

///|
impl ShapeLike with fn position(self) {
  needs_geometry(self, "position")
  self.location().position()
}

///|
impl ShapeLike with fn set_position(self, value) {
  if self.is_empty() {
    return
  }
  self.set_location(self.location().with_position(value))
}

///|
impl ShapeLike with fn orientation(self) {
  needs_geometry(self, "orientation")
  self.location().orientation()
}

///|
impl ShapeLike with fn set_orientation(self, rotations) {
  if self.is_empty() {
    return
  }
  self.set_location(self.location().with_orientation(rotations))
}

///|
impl ShapeLike with fn matrix_of_inertia(self) {
  if self.is_empty() {
    return [[0.0, 0.0, 0.0], [0.0, 0.0, 0.0], [0.0, 0.0, 0.0]]
  }
  gprops(raw_of(self), 2).inertia
}

///|
impl ShapeLike with fn static_moments(self) {
  if self.is_empty() {
    return (0.0, 0.0, 0.0)
  }
  gprops(raw_of(self), 2).moments
}

///|
impl ShapeLike with fn principal_properties(self) {
  needs_geometry(self, "principal axes")
  let out = FixedArray::make(12, 0.0)
  if !raw_principal(raw_of(self), 2, out) {
    raise OcctError(last_error())
  }
  [
    (@geometry.Vector::new(out[3], out[4], out[5]), out[0]),
    (@geometry.Vector::new(out[6], out[7], out[8]), out[1]),
    (@geometry.Vector::new(out[9], out[10], out[11]), out[2]),
  ]
}

///|
impl ShapeLike with fn radius_of_gyration(self, axis) {
  needs_geometry(self, "radius of gyration")
  let p = axis.position
  let d = axis.direction
  let r = raw_radius_of_gyration(
    raw_of(self),
    2,
    FixedArray::from_array([p.x, p.y, p.z, d.x, d.y, d.z]),
  )
  check_ok()
  r
}

///|
impl ShapeLike with fn compute_volume(self) {
  if self.is_empty() || self.shape_type() == Vertex {
    return 0.0
  }
  match properties_kind(raw_type(raw_of(self))) {
    Some(kind) => gprops(raw_of(self), kind).mass
    None => raise value_error("No volume properties for this shape type")
  }
}

///|
impl ShapeLike with fn bounding_box(self, optimal~ = true) {
  if self.is_empty() {
    return @geometry.BoundBox::empty()
  }
  let out = FixedArray::make(7, 0.0)
  match raw_bbox(raw_of(self), optimal, out) {
    1 => {
      // OCCT reports extents with its gap included; rebuild the same Bnd_Box
      let g = out[6]
      @geometry.BoundBox::from_extents(
        @geometry.Vector::new(out[0] + g, out[1] + g, out[2] + g),
        @geometry.Vector::new(out[3] - g, out[4] - g, out[5] - g),
        gap=g,
      )
    }
    2 => @geometry.BoundBox::empty()
    _ => raise OcctError(last_error())
  }
}

///|
/// Merge faces and edges that lie on the same surface or curve, in place
/// (ShapeUpgrade_UnifySameDomain). Kept as is if OpenCascade fails, as
/// build123d does (which also warns).
impl ShapeLike with fn clean(self) {
  if self.is_empty() {
    return self
  }
  let data = data_of(self)
  let cleaned = raw_clean_recorded(data.raw)
  if !raw_is_null(cleaned) {
    let record = data.history_here()
    data.raw = cleaned
    let unified = taken_history([], [])
    data.made_by(
      match record {
        None => unified
        Some(r) => Some(r.merge(unified))
      },
    )
  }
  self
}

///|
impl ShapeLike with fn fix(self) {
  if self.is_empty() || self.is_valid() {
    return self
  }
  ShapeLike::from_data(data_of(self).with_raw(check(raw_fix(raw_of(self)))))
}

///|
impl ShapeLike with fn is_same(self, other) {
  if self.is_empty() || any_is_empty(other) {
    return false
  }
  raw_is_same(raw_of(self), any_raw(other))
}

///|
impl ShapeLike with fn is_equal(self, other) {
  if self.is_empty() || any_is_empty(other) {
    return false
  }
  raw_is_equal(raw_of(self), any_raw(other))
}

///|
impl ShapeLike with fn hash_code(self) {
  if self.is_empty() {
    AnyShape::class_type(self).to_int().to_int64()
  } else {
    raw_hash(raw_of(self))
  }
}

///|
/// build123d's `__eq__`: the same OpenCascade shape (IsSame), or both empty
/// and of the same type.
fn[A : ShapeLike, B : ShapeLike] shapes_equal(a : A, b : B) -> Bool {
  if a.is_empty() || b.is_empty() {
    a.is_empty() &&
    b.is_empty() &&
    AnyShape::class_type(a) == AnyShape::class_type(b)
  } else {
    raw_is_same(raw_of(a), raw_of(b))
  }
}

///|
/// Sub-shapes of one type, unique, as build123d's get_shape_list; each
/// remembers where it was taken from (`topo_parent`).
fn[S : ShapeLike, T : ShapeLike] shape_list_of(
  self : S,
  kind : ShapeType,
) -> ShapeList[T] {
  if self.is_empty() {
    return ShapeList::new([])
  }
  let source = self.as_shape()
  let path = data_of(self).topo_path.copy()
  path.push(source)
  let items = raw_children(raw_entities(raw_of(self), kind.to_int())).map(raw => {
    let data = ShapeData::new(raw)
    data.topo_path = path
    (ShapeLike::from_data(data) : T)
  })
  ShapeList::new(items)
}

///|
fn[T] single_of(list : ShapeList[T], name : String) -> T raise {
  if list.length() != 1 {
    raise value_error("Expected exactly one \{name}, found \{list.length()}")
  }
  list[0]
}

///|
impl ShapeLike with fn history(self) {
  data_of(self).history
}

///|
impl ShapeLike with fn vertices(self, select~ = All) {
  select_recorded(data_of(self), shape_list_of(self, Vertex), select)
}

///|
impl ShapeLike with fn vertex(self) {
  single_of(self.vertices(), "vertex")
}

///|
impl ShapeLike with fn edges(self, select~ = All) {
  let all : ShapeList[Edge] = shape_list_of(self, Edge)
  select_recorded(
    data_of(self),
    all.filter_by(e => !raw_is_degenerated(raw_of(e))),
    select,
  )
}

///|
impl ShapeLike with fn edge(self) {
  single_of(self.edges(), "edge")
}

///|
impl ShapeLike with fn wires(self, select~ = All) {
  // a wire is no kind a record tracks: every one is last and new
  select_recorded(data_of(self), shape_list_of(self, Wire), select)
}

///|
impl ShapeLike with fn wire(self) {
  single_of(self.wires(), "wire")
}

///|
impl ShapeLike with fn faces(self, select~ = All) {
  select_recorded(data_of(self), shape_list_of(self, Face), select)
}

///|
impl ShapeLike with fn face(self) {
  single_of(self.faces(), "face")
}

///|
impl ShapeLike with fn shells(self, select~ = All) {
  select_recorded(data_of(self), shape_list_of(self, Shell), select)
}

///|
impl ShapeLike with fn shell(self) {
  single_of(self.shells(), "shell")
}

///|
impl ShapeLike with fn solids(self, select~ = All) {
  select_recorded(data_of(self), shape_list_of(self, Solid), select)
}

///|
impl ShapeLike with fn solid(self) {
  single_of(self.solids(), "solid")
}

///|
impl ShapeLike with fn compounds(_self) {
  ShapeList::new([])
}

///|
impl ShapeLike with fn compound(self) {
  single_of(self.compounds(), "compound")
}

///|
impl ShapeLike with fn get_top_level_shapes(self) {
  if self.is_empty() {
    return ShapeList::new([])
  }
  ShapeList::new(top_level_raw(raw_of(self)).map(Shape::cast_raw))
}

///|
fn[S : ShapeLike] placed(self : S, raw : RawShape) -> S {
  ShapeLike::from_data(data_of(self).with_raw(raw))
}

///|
impl ShapeLike with fn moved(self, loc) {
  if self.is_empty() {
    return placed(self, empty_compound_raw())
  }
  relocated(self, check(raw_moved(raw_of(self), loc_parts(loc))))
}

///|
impl ShapeLike with fn located(self, loc) {
  if self.is_empty() {
    return placed(self, empty_compound_raw())
  }
  relocated(self, check(raw_located(raw_of(self), loc_parts(loc))))
}

///|
/// A moved copy that keeps the shape's record (build123d `_placed`).
fn[S : ShapeLike] relocated(self : S, raw : RawShape) -> S {
  ShapeLike::from_data(data_of(self).relocated(raw))
}

///|
impl ShapeLike with fn move_by(self, loc) {
  if !self.is_empty() {
    raw_move(raw_of(self), loc_parts(loc))
  }
  self
}

///|
impl ShapeLike with fn locate(self, loc) {
  if !self.is_empty() {
    raw_set_location(raw_of(self), loc_parts(loc))
  }
  self
}

///|
/// build123d's `_apply_transform`: a transformed copy of the geometry.
fn[S : ShapeLike] apply_transform(self : S, raw : RawShape) -> S raise {
  let data = data_of(self)
  let copy = placed(self, check(raw))
  // the record follows the transform (build123d `_transformed`)
  if data.history is Some(_) {
    data_of(copy).made_by(data.transformed_history(raw_of(copy)))
  }
  copy
}

///|
impl ShapeLike with fn rotate(self, axis, angle, transform~ = false) {
  if self.is_empty() {
    return self
  }
  let loc = @geometry.Location::rotation_about(axis, angle)
  if transform {
    apply_transform(self, raw_transform(raw_of(self), loc_parts(loc), true))
  } else {
    self.moved(loc)
  }
}

///|
impl ShapeLike with fn translate(self, vector) {
  if self.is_empty() {
    return self
  }
  self.moved(@geometry.Location::pos(x=vector.x, y=vector.y, z=vector.z))
}

///|
impl ShapeLike with fn scale(self, factor, about?) {
  if self.is_empty() {
    return self
  }
  let p = match about {
    Some(p) => p
    None => self.location().position()
  }
  apply_transform(self, raw_scale(raw_of(self), p.x, p.y, p.z, factor))
}

///|
impl ShapeLike with fn mirror(self, mirror_plane?) {
  let plane = match mirror_plane {
    Some(p) => p
    None => @geometry.Plane::xy()
  }
  if self.is_empty() {
    return self
  }
  let o = plane.origin
  let z = plane.z_dir
  apply_transform(
    self,
    raw_mirror(
      raw_of(self),
      FixedArray::from_array([o.x, o.y, o.z, z.x, z.y, z.z]),
    ),
  )
}

///|
fn distance_raw(
  a : RawShape,
  b : RawShape,
) -> (Double, @geometry.Vector, @geometry.Vector) raise OcctError {
  let out = FixedArray::make(7, 0.0)
  if !raw_distance(a, b, out) {
    raise OcctError(last_error())
  }
  (
    out[0],
    @geometry.Vector::new(out[1], out[2], out[3]),
    @geometry.Vector::new(out[4], out[5], out[6]),
  )
}

///|
impl ShapeLike with fn distance(self, other) {
  if self.is_empty() || any_is_empty(other) {
    raise value_error("Cannot calculate distance to or from an empty shape")
  }
  distance_raw(raw_of(self), any_raw(other)).0
}

///|
impl ShapeLike with fn distance_to(self, other) {
  self.distance_to_with_closest_points(other).0
}

///|
impl ShapeLike with fn distance_to_point(self, point) {
  if self.is_empty() {
    raise value_error("Cannot calculate distance to or from an empty shape")
  }
  let v = check(raw_make_vertex(point.x, point.y, point.z))
  distance_raw(raw_of(self), v).0
}

///|
impl ShapeLike with fn distance_to_with_closest_points(self, other) {
  if self.is_empty() || any_is_empty(other) {
    raise value_error("Cannot calculate distance to or from an empty shape")
  }
  distance_raw(raw_of(self), any_raw(other))
}

///|
impl ShapeLike with fn closest_points(self, other) {
  let (_, a, b) = self.distance_to_with_closest_points(other)
  (a, b)
}

// ---------------------------------------------------------------------------
// Booleans

///|
/// build123d's class `order` of a shape's own class.
fn order_of_type(t : ShapeType) -> Double {
  match t {
    Vertex => 0.0
    Edge => 1.0
    Wire => 1.5
    Face => 2.0
    Shell => 2.5
    Solid => 3.0
    Compound | CompSolid => 4.0
  }
}

///|
fn any_class_type(s : &AnyShape) -> ShapeType {
  s.class_type()
}

///|
/// build123d's `_operands`: the top-level shapes of every non-empty operand.
fn operands(others : Array[&AnyShape]) -> Array[RawShape] {
  let out = []
  for o in others {
    if !any_is_empty(o) {
      out.append(top_level_raw(any_raw(o)))
    }
  }
  out
}

///|
/// The empty shape of the highest-order class among `shapes`
/// (build123d's `_zero_of`).
fn zero_of(types : Array[ShapeType]) -> Shape {
  let mut best = types[0]
  for t in types {
    if order_of_type(t) > order_of_type(best) {
      best = t
    }
  }
  Shape::of_data(best, ShapeData::empty())
}

///|
/// build123d's `_bool_op`, for the fuse, cut and common operations.
fn bool_op(
  base : &AnyShape,
  args : Array[&AnyShape],
  tools : Array[&AnyShape],
  op : Int32,
  fuzzy~ : Double = 0.0,
  glue~ : Bool = false,
) -> Shape raise {
  // the class of the result: the highest-order class among the inputs
  let sources = [base, ..args]
  if op != 1 {
    sources.append(tools)
  }
  let classes = sources.map(any_class_type)
  let mut highest = classes[0]
  for c in classes {
    if order_of_type(c) >= order_of_type(highest) {
      highest = c
    }
  }
  let arg = args.filter(a => !any_is_empty(a)).map(any_raw)
  let tool = tools.filter(t => !any_is_empty(t)).map(any_raw)
  let zero = () => zero_of(classes)
  let mut topo_result : RawShape? = None
  match op {
    1 => {
      if arg.is_empty() {
        return zero()
      }
      if tool.is_empty() {
        topo_result = Some(
          if arg.length() == 1 {
            arg[0]
          } else {
            raw_compound(arg)
          },
        )
      }
    }
    0 =>
      if tool.is_empty() {
        topo_result = Some(
          if arg.length() == 1 {
            arg[0]
          } else {
            raw_compound(arg)
          },
        )
      } else if arg.is_empty() {
        topo_result = Some(
          if tool.length() == 1 {
            tool[0]
          } else {
            raw_compound(tool)
          },
        )
      }
    _ => if tool.is_empty() || arg.is_empty() { return zero() }
  }
  // the arguments were there before and the tools are brought in; an empty
  // record says every input sub-shape came through untouched, which is
  // what the shortcuts above produce
  let mut history = ShapeHistory::empty_raw(arg, tool)
  let mut result = match topo_result {
    Some(r) => r
    None => {
      let r = check(
        raw_boolean_recorded(
          op,
          FixedArray::from_array(arg),
          FixedArray::from_array(tool),
          fuzzy,
          glue,
        ),
      )
      if taken_history(arg, tool) is Some(h) {
        history = h
      }
      r
    }
  }
  // SkipClean.clean is on by default: unify faces and edges
  let cleaned = raw_clean_recorded(result)
  if !raw_is_null(cleaned) {
    result = cleaned
    ignore(history.merge(taken_history([], [])))
  }
  if raw_shape_type(result) == 0 {
    result = unwrap_compound(result, true)
  }
  let base_data = base.shape_data()
  if raw_shape_type(result) == 0 && highest != Compound {
    let pieces = top_level_raw(result).map(r => {
      Shape::of_data(highest, base_data.with_raw(r))
    })
    for piece in pieces {
      piece.shape_data().made_by(Some(history))
    }
    let composite = make_composite(pieces, Some(order_dim(highest)))
    copy_attributes(base_data, composite.shape_data())
    composite.shape_data().made_by(Some(history))
    return composite
  }
  let out = Shape::cast_raw(result)
  copy_attributes(base_data, out.shape_data())
  out.shape_data().made_by(Some(history))
  out
}

///|
fn order_dim(t : ShapeType) -> Int32 {
  match t {
    Vertex => 0
    Edge | Wire => 1
    Face | Shell => 2
    _ => 3
  }
}

///|
/// build123d's copy_attributes_to: fill the target's unset attributes.
fn copy_attributes(source : ShapeData, target : ShapeData) -> Unit {
  if target.label == "" {
    target.label = source.label
  }
  if target.color is None {
    target.color = source.color
  }
  if target.material is None {
    target.material = source.material
  }
}

///|
/// build123d's Shape.make_composite: a Compound of `shapes`. (build123d
/// makes Curve, Sketch or Part by dimension; those are Compounds here.)
fn make_composite(shapes : Array[Shape], _dimension : Int32?) -> Shape {
  let raw = raw_compound(shapes.map(s => s.shape_data().raw))
  let composite = Shape::Compound({ data: ShapeData::new(raw), })
  // pieces of one operation share its record; wrapping them keeps it
  let records : Array[ShapeHistory] = []
  for s in shapes {
    if s.shape_data().history is Some(h) &&
      !records.iter().any(r => physical_equal(r, h)) {
      records.push(h)
    }
  }
  if records.length() == 1 {
    composite.shape_data().made_by(Some(records[0]))
  }
  composite
}

///|
impl ShapeLike with fn fuse(self, others, glue~ = false, tol~ = 0.0) {
  bool_op(self, [self], others, 0, fuzzy=tol, glue~)
}

///|
impl ShapeLike with fn cut(self, others) {
  bool_op(self, [self], others, 1)
}

///|
/// build123d's `__add__` (the `+` of algebra mode): fuse with shapes of the
/// same dimension.
impl ShapeLike with fn add(self, others) {
  let summands = operands(others)
  if summands.is_empty() {
    return self.as_shape()
  }
  let addend_dim = if self.is_empty() {
    raw_dim(summands[0])
  } else {
    raw_dim(raw_of(self))
  }
  guard addend_dim is Some(_) else {
    raise value_error("Dimensions of objects to add to are inconsistent")
  }
  if !summands.iter().all(s => raw_dim(s) == addend_dim) {
    raise value_error("Only shapes with the same dimension can be added")
  }
  let summand_shapes : Array[&AnyShape] = summands.map(r => {
    Shape::cast_raw(r) as &AnyShape
  })
  if self.is_empty() {
    if summand_shapes.length() == 1 {
      Shape::cast_raw(summands[0])
    } else {
      let first = Shape::cast_raw(summands[0])
      first.fuse(summand_shapes[1:].to_owned())
    }
  } else {
    self.fuse(summand_shapes)
  }
}

///|
/// build123d's `__sub__` (the `-` of algebra mode): cut away shapes of the
/// same or a higher dimension.
impl ShapeLike with fn sub(self, others) {
  let subtrahends = operands(others)
  if subtrahends.is_empty() {
    return self.as_shape()
  }
  if self.is_empty() {
    return zero_of([AnyShape::class_type(self), ..subtrahends.map(raw_type)])
  }
  let minuend_dim = raw_dim(raw_of(self))
  let dims = subtrahends.map(raw_dim)
  guard minuend_dim is Some(md) && dims.iter().all(d => d is Some(_)) else {
    raise value_error("Dimensions of objects to subtract from are inconsistent")
  }
  let lowest = dims.fold(init=3, (m, d) => {
    if d.unwrap() < m {
      d.unwrap()
    } else {
      m
    }
  })
  if lowest < md {
    raise value_error(
      "Only shapes with equal or greater dimension can be subtracted: not \{AnyShape::class_type(self)} (\{md}D) and (\{lowest}D)",
    )
  }
  self.cut(subtrahends.map(r => Shape::cast_raw(r) as &AnyShape))
}

// ---------------------------------------------------------------------------
// Meshing

///|
/// The shim's result buffer after a call that filled `length` values.
fn take_buffer(length : Int32) -> FixedArray[Double] raise OcctError {
  if length < 0 {
    raise OcctError(last_error())
  }
  let out = FixedArray::make(length, 0.0)
  raw_buffer(out, length)
  out
}

///|
/// Triangulate the faces (build123d `tessellate`): the vertices, and the
/// triangles as vertex indices, wound outwards. `tolerance` is the largest
/// distance from the surface, `angular_tolerance` the largest angle (in
/// radians) between neighbouring triangles.
impl ShapeLike with fn tessellate(self, tolerance, angular_tolerance~ = 0.1) {
  if self.is_empty() {
    raise value_error("Cannot tessellate an empty shape")
  }
  let buf = take_buffer(
    raw_tessellate(raw_of(self), tolerance, angular_tolerance),
  )
  let nv = buf[0].to_int()
  let nt = buf[1].to_int()
  let vertices = Array::makei(nv, i => {
    @geometry.Vector::new(buf[2 + 3 * i], buf[3 + 3 * i], buf[4 + 3 * i])
  })
  let base = 2 + 3 * nv
  let triangles = Array::makei(nt, i => {
    (
      buf[base + 3 * i].to_int(),
      buf[base + 3 * i + 1].to_int(),
      buf[base + 3 * i + 2].to_int(),
    )
  })
  (vertices, triangles)
}

///|
/// Each edge as a polyline, within the same tolerances as `tessellate`
/// (not in build123d; for drawing outlines).
impl ShapeLike with fn edge_polylines(self, tolerance, angular_tolerance~ = 0.1) {
  if self.is_empty() {
    return []
  }
  let buf = take_buffer(
    raw_edge_polylines(raw_of(self), tolerance, angular_tolerance),
  )
  let out = []
  let mut p = 1
  for _ in 0..<buf[0].to_int() {
    let n = buf[p].to_int()
    out.push(
      Array::makei(n, i => {
        @geometry.Vector::new(
          buf[p + 1 + 3 * i],
          buf[p + 2 + 3 * i],
          buf[p + 3 + 3 * i],
        )
      }),
    )
    p += 1 + 3 * n
  }
  out
}
