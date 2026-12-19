// The concrete shape types (build123d's zero_d, one_d, two_d, three_d and
// composite modules), the `Shape` enum over them, and build123d's solid
// primitives, fillet, chamfer and exporters. Operations of each type beyond
// these will join as their modules are ported.

///|
struct Vertex {
  data : ShapeData
}

///|
struct Edge {
  data : ShapeData
}

///|
struct Wire {
  data : ShapeData
}

///|
struct Face {
  data : ShapeData
}

///|
struct Shell {
  data : ShapeData
}

///|
struct Solid {
  data : ShapeData
}

///|
struct Compound {
  data : ShapeData
}

///|
/// A shape of any type, for results whose type is known only at run time.
pub(all) enum Shape {
  Vertex(Vertex)
  Edge(Edge)
  Wire(Wire)
  Face(Face)
  Shell(Shell)
  Solid(Solid)
  Compound(Compound)
}

///|
fn Shape::of_data(t : ShapeType, data : ShapeData) -> Shape {
  match t {
    Vertex => Vertex({ data, })
    Edge => Edge({ data, })
    Wire => Wire({ data, })
    Face => Face({ data, })
    Shell => Shell({ data, })
    Solid | CompSolid => Solid({ data, })
    Compound => Compound({ data, })
  }
}

///|
/// build123d's `Shape.cast`: the type matching the OpenCascade shape.
fn Shape::cast_raw(raw : RawShape) -> Shape {
  Shape::of_data(raw_type(raw), ShapeData::new(raw))
}

///|
pub impl AnyShape for Shape with fn shape_data(self) {
  match self {
    Vertex(s) => s.data
    Edge(s) => s.data
    Wire(s) => s.data
    Face(s) => s.data
    Shell(s) => s.data
    Solid(s) => s.data
    Compound(s) => s.data
  }
}

///|
pub impl AnyShape for Shape with fn class_type(self) {
  match self {
    Vertex(_) => Vertex
    Edge(_) => Edge
    Wire(_) => Wire
    Face(_) => Face
    Shell(_) => Shell
    Solid(_) => Solid
    Compound(_) => Compound
  }
}

///|
pub impl ShapeLike for Shape with fn from_data(data) {
  Shape::cast_raw(data.raw) |> copy_data(data)
}

///|
fn copy_data(s : Shape, from : ShapeData) -> Shape {
  let d = s.shape_data()
  d.label = from.label
  d.color = from.color
  d.topo_path = from.topo_path
  d.material = from.material
  d.history = from.history
  d.history_at = from.history_at
  s
}

///|
pub impl ShapeLike for Shape with fn dim(self) {
  match self {
    Vertex(s) => s.dim()
    Edge(s) => s.dim()
    Wire(s) => s.dim()
    Face(s) => s.dim()
    Shell(s) => s.dim()
    Solid(s) => s.dim()
    Compound(s) => s.dim()
  }
}

///|
pub impl ShapeLike for Shape with fn order(self) {
  order_of_type(self.class_type())
}

///|
pub impl ShapeLike for Shape with fn center(self) {
  match self {
    Vertex(s) => s.center()
    Edge(s) => s.center()
    Wire(s) => s.center()
    Face(s) => s.center()
    Shell(s) => s.center()
    Solid(s) => s.center()
    Compound(s) => s.center()
  }
}

///|
pub impl ShapeLike for Shape with fn volume(self) {
  match self {
    Solid(s) => s.volume()
    Shell(s) => s.volume()
    Compound(s) => s.volume()
    _ => 0.0
  }
}

///|
pub impl ShapeLike for Shape with fn as_shape(self) {
  self
}

///|
/// A compound's own override (itself and the compounds inside it).
pub impl ShapeLike for Shape with fn compounds(self) {
  match self {
    Compound(s) => s.compounds()
    _ => ShapeList::new([])
  }
}

///|
/// A wire's own override (its edges in connection order); the rest as any
/// shape does.
pub impl ShapeLike for Shape with fn edges(self, select~ = All) {
  match self {
    Wire(s) => s.edges(select~)
    _ => {
      let all : ShapeList[Edge] = shape_list_of(self, Edge)
      select_recorded(
        data_of(self),
        all.filter_by(e => !raw_is_degenerated(raw_of(e))),
        select,
      )
    }
  }
}

///|
pub impl Show for Shape with fn output(self, logger) {
  match self {
    Vertex(s) => Show::output(s, logger)
    Edge(s) => Show::output(s, logger)
    Wire(s) => Show::output(s, logger)
    Face(s) => Show::output(s, logger)
    Shell(s) => Show::output(s, logger)
    Solid(s) => Show::output(s, logger)
    Compound(s) => Show::output(s, logger)
  }
}

///|
pub impl Eq for Shape with fn equal(self, other) {
  shapes_equal(self, other)
}

///|
pub impl Hash for Shape with fn hash_combine(self, hasher) {
  hasher.combine_int64(self.hash_code())
}

///|
/// The shape as a Vertex, if it is one; likewise `to_edge` ... `to_compound`.
pub fn Shape::to_vertex(self : Shape) -> Vertex? {
  match self {
    Vertex(s) => Some(s)
    _ => None
  }
}

///|
pub fn Shape::to_edge(self : Shape) -> Edge? {
  match self {
    Edge(s) => Some(s)
    _ => None
  }
}

///|
pub fn Shape::to_wire(self : Shape) -> Wire? {
  match self {
    Wire(s) => Some(s)
    _ => None
  }
}

///|
pub fn Shape::to_face(self : Shape) -> Face? {
  match self {
    Face(s) => Some(s)
    _ => None
  }
}

///|
pub fn Shape::to_shell(self : Shape) -> Shell? {
  match self {
    Shell(s) => Some(s)
    _ => None
  }
}

///|
pub fn Shape::to_solid(self : Shape) -> Solid? {
  match self {
    Solid(s) => Some(s)
    _ => None
  }
}

///|
pub fn Shape::to_compound(self : Shape) -> Compound? {
  match self {
    Compound(s) => Some(s)
    _ => None
  }
}

///|
/// The centre of a shape measured by its GProp properties (build123d's
/// `center(CenterOf.MASS)` for 2D, 3D and compound shapes).
fn[S : ShapeLike] mass_center(
  self : S,
  t : ShapeType,
) -> @geometry.Vector raise {
  needs_geometry(self, "center")
  match properties_kind(t) {
    Some(kind) => gprops(raw_of(self), kind).center
    None => raise value_error("No mass properties for \{t}")
  }
}

///|
/// `Solid`, or `Solid(label)` for a labelled shape; `Solid()` when empty.
fn[S : ShapeLike] describe(self : S) -> String {
  let name = "\{AnyShape::class_type(self)}"
  if ShapeLike::is_empty(self) {
    name + "()"
  } else if ShapeLike::label(self) != "" {
    name + "(" + ShapeLike::label(self) + ")"
  } else {
    name
  }
}

///|
fn[S : ShapeLike] bbox_center(self : S) -> @geometry.Vector raise {
  self.bounding_box().center()
}

// ---------------------------------------------------------------------------
// Vertex

///|
pub impl AnyShape for Vertex with fn shape_data(self) {
  self.data
}

///|
pub impl AnyShape for Vertex with fn class_type(_) {
  Vertex
}

///|
pub impl ShapeLike for Vertex with fn from_data(data) {
  { data, }
}

///|
pub impl ShapeLike for Vertex with fn dim(_) {
  Some(0)
}

///|
pub impl ShapeLike for Vertex with fn order(_) {
  0.0
}

///|
pub impl ShapeLike for Vertex with fn center(self) {
  self.to_vector()
}

///|
/// A vertex at a point (build123d `Vertex(x, y, z)`).
pub fn Vertex::new(
  x : Double,
  y : Double,
  z : Double,
) -> Vertex raise OcctError {
  { data: ShapeData::new(check(raw_make_vertex(x, y, z))), }
}

///|
pub fn Vertex::at(point : @geometry.Vector) -> Vertex raise OcctError {
  Vertex::new(point.x, point.y, point.z)
}

///|
/// The vertex's point; the origin for an empty vertex.
pub fn Vertex::to_vector(self : Vertex) -> @geometry.Vector {
  if self.is_empty() {
    return @geometry.Vector::zero()
  }
  let out = FixedArray::make(3, 0.0)
  raw_vertex_point(self.data.raw, out)
  @geometry.Vector::new(out[0], out[1], out[2])
}

///|
pub fn Vertex::x(self : Vertex) -> Double {
  self.to_vector().x
}

///|
pub fn Vertex::y(self : Vertex) -> Double {
  self.to_vector().y
}

///|
pub fn Vertex::z(self : Vertex) -> Double {
  self.to_vector().z
}

///|
pub fn Vertex::to_tuple(self : Vertex) -> (Double, Double, Double) {
  let v = self.to_vector()
  (v.x, v.y, v.z)
}

///|
/// build123d's `vertex + vector`: a vertex moved by `offset`.
pub fn Vertex::add(
  self : Vertex,
  offset : @geometry.Vector,
) -> Vertex raise OcctError {
  Vertex::at(self.to_vector() + offset)
}

///|
/// build123d's `vertex - vector`.
pub fn Vertex::sub(
  self : Vertex,
  offset : @geometry.Vector,
) -> Vertex raise OcctError {
  Vertex::at(self.to_vector() - offset)
}

///|
pub impl Show for Vertex with fn output(self, logger) {
  let v = self.to_vector()
  logger.write_string(
    "Vertex(\{@geometry.py_repr(v.x)}, \{@geometry.py_repr(v.y)}, \{@geometry.py_repr(v.z)})",
  )
}

// ---------------------------------------------------------------------------
// Edges and wires

///|
pub impl AnyShape for Edge with fn shape_data(self) {
  self.data
}

///|
pub impl AnyShape for Edge with fn class_type(_) {
  Edge
}

///|
pub impl ShapeLike for Edge with fn from_data(data) {
  { data, }
}

///|
pub impl ShapeLike for Edge with fn dim(_) {
  Some(1)
}

///|
pub impl ShapeLike for Edge with fn order(_) {
  1.0
}

///|
pub impl ShapeLike for Edge with fn center(self) {
  self.center_of(Geometry)
}

///|
pub impl AnyShape for Wire with fn shape_data(self) {
  self.data
}

///|
pub impl AnyShape for Wire with fn class_type(_) {
  Wire
}

///|
pub impl ShapeLike for Wire with fn from_data(data) {
  { data, }
}

///|
pub impl ShapeLike for Wire with fn dim(_) {
  Some(1)
}

///|
pub impl ShapeLike for Wire with fn order(_) {
  1.5
}

///|
pub impl ShapeLike for Wire with fn center(self) {
  self.center_of(Geometry)
}

///|
/// A wire's edges in connection order (BRepTools_WireExplorer), followed by
/// any it does not reach.
pub impl ShapeLike for Wire with fn edges(self, select~ = All) {
  if self.is_empty() {
    return ShapeList::new([])
  }
  let source = self.as_shape()
  let path = [..self.data.topo_path, source]
  let items = raw_children(raw_wire_edges(self.data.raw)).map(raw => {
    let data = ShapeData::new(raw)
    data.topo_path = path
    (ShapeLike::from_data(data) : Edge)
  })
  select_recorded(
    self.data,
    ShapeList::new(items).filter_by(e => !raw_is_degenerated(e.data.raw)),
    select,
  )
}

///|
/// Behaviour shared by edges and wires (build123d `Mixin1D`).
pub(open) trait Mixin1D: ShapeLike {
  fn length(Self) -> Double = _
  fn is_closed(Self) -> Bool raise = _
  fn is_forward(Self) -> Bool raise = _
  fn center_of(Self, @enums.CenterOf) -> @geometry.Vector raise = _
  fn position_at(Self, Double, position_mode? : @enums.PositionMode) -> @geometry.Vector raise
  fn start_point(Self) -> @geometry.Vector raise = _
  fn end_point(Self) -> @geometry.Vector raise = _
  // the rest of build123d's Mixin1D is in one_d.mbt
  fn param_at(Self, Double) -> Double raise
  fn param_at_point(Self, @geometry.Vector, normalize? : Bool) -> Double raise
  fn trim(Self, Double, Double) -> Self raise
  fn geom_equal(Self, Self, tol? : Double, num_interpolation_points? : Int32) -> Bool raise
  fn derivative_at(
    Self,
    Double,
    order? : Int32,
    position_mode? : @enums.PositionMode,
  ) -> @geometry.Vector raise = _
  fn derivative_at_point(Self, @geometry.Vector, order? : Int32) -> @geometry.Vector raise = _
  fn tangent_at(Self, position? : Double, position_mode? : @enums.PositionMode) -> @geometry.Vector raise = _
  fn tangent_at_point(Self, @geometry.Vector) -> @geometry.Vector raise = _
  fn tangent_angle_at(
    Self,
    location_param? : Double,
    position_mode? : @enums.PositionMode,
    plane? : @geometry.Plane,
  ) -> Double raise = _
  fn normal(Self) -> @geometry.Vector raise = _
  fn radius(Self) -> Double raise = _
  fn location_at(
    Self,
    Double,
    position_mode? : @enums.PositionMode,
    frame_method? : @enums.FrameMethod,
    x_dir? : @geometry.Vector,
  ) -> @geometry.Location raise = _
  fn locations(
    Self,
    distances? : Array[Double],
    position_mode? : @enums.PositionMode,
    frame_method? : @enums.FrameMethod,
    x_dir? : @geometry.Vector,
    deflection? : Double,
  ) -> Array[@geometry.Location] raise = _
  fn positions(
    Self,
    distances? : Array[Double],
    position_mode? : @enums.PositionMode,
    deflection? : Double,
  ) -> Array[@geometry.Vector] raise = _
  fn distribute_locations(
    Self,
    Int32,
    start? : Double,
    stop? : Double,
    positions_only? : Bool,
  ) -> Array[@geometry.Location] raise = _
  fn perpendicular_line(Self, Double, Double, plane? : @geometry.Plane) -> Edge raise = _
  fn common_plane(Self, lines? : Array[&AnyShape], tolerance? : Double) -> @geometry.Plane? raise = _
  fn offset_2d(
    Self,
    Double,
    kind? : @enums.Kind,
    side? : @enums.Side,
    closed? : Bool,
    plane? : @geometry.Plane,
    as_bspline? : Bool,
  ) -> Shape raise = _
  fn curvature_comb(Self, count? : Int32, max_tooth_size? : Double) -> ShapeList[
    Edge,
  ] raise = _
  fn convexity(Self) -> @enums.Convexity raise = _
  fn is_interior(Self) -> Bool raise = _
}

///|
impl Mixin1D with fn length(self) {
  if ShapeLike::is_empty(self) {
    return 0.0
  }
  (gprops(raw_of(self), 0) catch { _ => return 0.0 }).mass
}

///|
impl Mixin1D with fn is_closed(self) {
  if ShapeLike::is_empty(self) {
    raise value_error("Can't determine if empty Edge or Wire is closed")
  }
  raw_is_closed(raw_of(self))
}

///|
impl Mixin1D with fn is_forward(self) {
  if ShapeLike::is_empty(self) {
    raise value_error("Can't determine direction of empty Edge or Wire")
  }
  raw_orientation(raw_of(self)) == 0
}

///|
impl Mixin1D with fn center_of(self, center_of) {
  needs_geometry(self, "center")
  match center_of {
    Geometry => self.position_at(0.5)
    Mass => gprops(raw_of(self), 0).center
    BoundingBox => bbox_center(self)
  }
}

///|
impl Mixin1D with fn start_point(self) {
  self.position_at(0.0)
}

///|
impl Mixin1D with fn end_point(self) {
  self.position_at(1.0)
}

///|
/// Edge._occt_param_at: the curve parameter at a position along the edge.
fn Edge::occt_param_at(
  self : Edge,
  position : Double,
  position_mode : @enums.PositionMode,
) -> Double raise {
  let raw = self.data.raw
  let length = raw_edge_curve_length(raw)
  let forward = self.is_forward()
  let value = match position_mode {
    Parameter => if forward { position } else { 1.0 - position }
    Length => {
      let own = self.length()
      (if forward { position } else { own - position }) / own
    }
  }
  raw_edge_param_at_length(raw, length * value)
}

///|
pub impl Mixin1D for Edge with fn position_at(
  self,
  position,
  position_mode~ = Parameter,
) {
  needs_geometry(self, "position")
  let u = self.occt_param_at(position, position_mode)
  let out = FixedArray::make(6, 0.0)
  raw_edge_d1(self.data.raw, u, out)
  @geometry.Vector::new(out[0], out[1], out[2])
}

///|
/// Wire._occt_param_at: the edge holding a position along the wire, and
/// the distance along that edge.
pub impl Mixin1D for Wire with fn position_at(
  self,
  position,
  position_mode~ = Parameter,
) {
  needs_geometry(self, "position")
  let length = self.length()
  let forward = self.is_forward()
  let distance = match position_mode {
    Parameter => (if forward { position } else { 1.0 - position }) * length
    Length => if forward { position } else { length - position }
  }
  let edges = self.edges().to_array()
  let lengths = edges.map(e => e.length())
  let cumulative = []
  let mut total = 0.0
  for l in lengths {
    total += l
    cumulative.push(total)
  }
  let (index, on_edge) = if distance <= 0.0 {
    (0, 0.0)
  } else if distance >= total {
    (edges.length() - 1, lengths[edges.length() - 1])
  } else {
    // bisect_right
    let mut i = 0
    while i < cumulative.length() && cumulative[i] <= distance {
      i += 1
    }
    (i, distance - (if i > 0 { cumulative[i - 1] } else { 0.0 }))
  }
  edges[index].position_at(on_edge, position_mode=Length)
}

///|
pub impl Show for Edge with fn output(self, logger) {
  logger.write_string(describe(self))
}

///|
pub impl Show for Wire with fn output(self, logger) {
  logger.write_string(describe(self))
}

// ---------------------------------------------------------------------------
// Faces and shells

///|
pub impl AnyShape for Face with fn shape_data(self) {
  self.data
}

///|
pub impl AnyShape for Face with fn class_type(_) {
  Face
}

///|
pub impl ShapeLike for Face with fn from_data(data) {
  { data, }
}

///|
pub impl ShapeLike for Face with fn dim(_) {
  Some(2)
}

///|
pub impl ShapeLike for Face with fn order(_) {
  2.0
}

///|
pub impl ShapeLike for Face with fn center(self) {
  self.center_of(Geometry)
}

///|
/// False for a face that is only a triangle mesh, as `import_stl` makes:
/// it has an area, a centre and a bounding box, but no surface to
/// evaluate.
pub fn Face::has_surface(self : Face) -> Bool {
  !self.is_empty() && raw_face_has_surface(self.data.raw)
}

///|
/// True for a face on a plane (GeomLib_IsPlanarSurface).
pub fn Face::is_planar_face(self : Face) -> Bool {
  !self.is_empty() && raw_face_is_planar(self.data.raw, @geometry.tolerance)
}

///|
/// The face's centre: of mass, of its bounding box, or (`Geometry`) of
/// mass for a planar face, else the middle of its UV range.
pub fn Face::center_of(
  self : Face,
  center_of : @enums.CenterOf,
) -> @geometry.Vector raise {
  needs_geometry(self, "center")
  match center_of {
    Mass => gprops(self.data.raw, 1).center
    Geometry if self.is_planar_face() || !self.has_surface() =>
      gprops(self.data.raw, 1).center
    BoundingBox => bbox_center(self)
    Geometry => self.position_at(0.5, 0.5)
  }
}

///|
/// The point at normalised (u, v) of the face's parameter range.
pub fn Face::position_at(
  self : Face,
  u : Double,
  v : Double,
) -> @geometry.Vector raise {
  needs_geometry(self, "position")
  let out = FixedArray::make(3, 0.0)
  raw_face_position(self.data.raw, u, v, out)
  check_ok()
  @geometry.Vector::new(out[0], out[1], out[2])
}

///|
/// The axis of a conical, cylindrical, spherical, toroidal or revolved face.
pub fn Face::axis_of_rotation(self : Face) -> @geometry.Axis? raise {
  if self.is_empty() {
    return None
  }
  let out = FixedArray::make(6, 0.0)
  if raw_face_axis_of_rotation(self.data.raw, out) {
    Some(
      @geometry.Axis::new(
        @geometry.Vector::new(out[0], out[1], out[2]),
        @geometry.Vector::new(out[3], out[4], out[5]),
      ),
    )
  } else {
    None
  }
}

///|
pub impl Show for Face with fn output(self, logger) {
  logger.write_string(describe(self))
}

///|
pub impl AnyShape for Shell with fn shape_data(self) {
  self.data
}

///|
pub impl AnyShape for Shell with fn class_type(_) {
  Shell
}

///|
pub impl ShapeLike for Shell with fn from_data(data) {
  { data, }
}

///|
pub impl ShapeLike for Shell with fn dim(_) {
  Some(2)
}

///|
pub impl ShapeLike for Shell with fn order(_) {
  2.5
}

///|
/// As build123d's Shell.center: the centre of its edges' lengths.
pub impl ShapeLike for Shell with fn center(self) {
  needs_geometry(self, "center")
  gprops(self.data.raw, 0).center
}

///|
pub impl Show for Shell with fn output(self, logger) {
  logger.write_string(describe(self))
}

// ---------------------------------------------------------------------------
// Solids and compounds

///|
pub impl AnyShape for Solid with fn shape_data(self) {
  self.data
}

///|
pub impl AnyShape for Solid with fn class_type(_) {
  Solid
}

///|
pub impl ShapeLike for Solid with fn from_data(data) {
  { data, }
}

///|
pub impl ShapeLike for Solid with fn dim(_) {
  Some(3)
}

///|
pub impl ShapeLike for Solid with fn order(_) {
  3.0
}

///|
pub impl ShapeLike for Solid with fn center(self) {
  self.center_of(Mass)
}

///|
pub impl ShapeLike for Solid with fn volume(self) {
  self.compute_volume() catch {
    _ => 0.0
  }
}

///|
pub impl Show for Solid with fn output(self, logger) {
  logger.write_string(describe(self))
}

///|
pub impl AnyShape for Compound with fn shape_data(self) {
  self.data
}

///|
pub impl AnyShape for Compound with fn class_type(_) {
  Compound
}

///|
pub impl ShapeLike for Compound with fn from_data(data) {
  { data, }
}

///|
pub impl ShapeLike for Compound with fn dim(self) {
  if self.is_empty() {
    None
  } else {
    raw_dim(self.data.raw)
  }
}

///|
pub impl ShapeLike for Compound with fn order(_) {
  4.0
}

///|
pub impl ShapeLike for Compound with fn center(self) {
  self.center_of(Mass)
}

///|
pub impl ShapeLike for Compound with fn volume(self) {
  self.solids().iter().fold(init=0.0, (sum, s) => sum + s.volume()) catch {
    _ => 0.0
  }
}

///|
pub impl ShapeLike for Compound with fn compounds(self) {
  compounds_of(self)
}

///|
pub impl Show for Compound with fn output(self, logger) {
  logger.write_string(describe(self))
}

///|
/// A compound of shapes (build123d `Compound(children)`).
pub fn Compound::new(children : Array[&AnyShape]) -> Compound raise OcctError {
  let raws = children.filter(c => !any_is_empty(c)).map(any_raw)
  {
    data: ShapeData::new(check(raw_make_compound(FixedArray::from_array(raws)))),
  }
}

///|
/// An empty compound.
pub fn Compound::empty() -> Compound {
  { data: ShapeData::empty(), }
}

///|
/// The direct children (build123d's iteration over a compound).
pub fn Compound::children(self : Compound) -> Array[Shape] {
  raw_children(self.data.raw).map(Shape::cast_raw)
}

///|
/// build123d's unwrapped_shapetype: the one type of all the children of a
/// compound, else the shape's own type.
fn unwrapped_type(raw : RawShape) -> ShapeType {
  let t = raw_type(raw)
  if t != Compound {
    return t
  }
  let children = raw_children(raw).map(raw_type)
  if children.length() > 0 && children.iter().all(c => c == children[0]) {
    children[0]
  } else {
    t
  }
}

///|
/// Centres of 3D shapes and compounds (build123d `Mixin3D.center`,
/// `Compound.center`).
pub(open) trait Mixin3D: ShapeLike {
  fn center_of(Self, @enums.CenterOf) -> @geometry.Vector raise = _
  fn fillet(Self, Double, Array[Edge]) -> Self raise = _
  fn max_fillet(Self, Array[Edge], tolerance? : Double, max_iterations? : Int32) -> Double raise = _
  fn chamfer(Self, Double, Array[Edge], length2? : Double, face? : Face) -> Self raise = _
}

///|
impl Mixin3D with fn center_of(self, center_of) {
  needs_geometry(self, "center")
  match center_of {
    Geometry | Mass => mass_center(self, unwrapped_type(raw_of(self)))
    BoundingBox => bbox_center(self)
  }
}

///|
/// build123d's `_make_3d_result`-style check: an invalid result is an error.
fn[S : Mixin3D] checked_3d(
  self : S,
  raw : RawShape,
  message : String,
) -> S raise {
  let result = placed(self, check(raw))
  if !ShapeLike::is_valid(result) {
    raise value_error(message)
  }
  result
}

///|
/// The fillet of `edges` at `radius`, or None where OpenCascade can't make
/// a valid one.
fn[S : AnyShape] fillet_raw(
  self : S,
  edges : Array[Edge],
  radius : Double,
) -> RawShape? {
  let raws = FixedArray::from_array(edges.map(e => e.data.raw))
  let raw = raw_fillet(raw_of(self), raws, radius)
  if raw_is_null(raw) || !raw_is_valid(raw) {
    None
  } else {
    Some(raw)
  }
}

///|
/// Round the given edges to `radius` (build123d `fillet`).
impl Mixin3D with fn fillet(self, radius, edges) {
  needs_geometry(self, "edges to fillet")
  let raws = FixedArray::from_array(edges.map(e => e.data.raw))
  let raw = raw_fillet_recorded(raw_of(self), raws, radius)
  if raw_is_null(raw) || !raw_is_valid(raw) {
    raise value_error(
      "Failed creating a fillet with radius of \{radius}, try a smaller value or use max_fillet() to find the largest valid fillet radius",
    )
  }
  // ShapeHistory.from_algorithm of the fillet builder
  let result = placed(self, raw)
  data_of(result).made_by(taken_history([raw_of(self)], []))
  result
}

///|
/// The largest radius the edges can be filleted with, found by bisection
/// to within `tolerance` (build123d `max_fillet`; defaults 0.1 and 10).
impl Mixin3D with fn max_fillet(self, edges, tolerance?, max_iterations?) {
  let tolerance = tolerance.unwrap_or(0.1)
  let max_iterations = max_iterations.unwrap_or(10)
  if !ShapeLike::is_valid(self) {
    raise value_error("Invalid Shape")
  }
  let mut low = 0.0
  let mut high = 2.0 * ShapeLike::bounding_box(self).diagonal()
  for iteration in 0..<max_iterations {
    let middle = (low + high) / 2.0
    if fillet_raw(self, edges, middle) is Some(_) {
      if middle - low <= tolerance {
        return middle
      }
      low = middle
    } else {
      high = middle
    }
    ignore(iteration)
  }
  raise OcctError(
    "Failed to find the max value within \{tolerance} in \{max_iterations}",
  )
}

///|
/// Bevel the given edges (build123d `chamfer`): `length` on the face side,
/// `length2` (default `length`) on the other; `face` picks the face for
/// every edge, else each edge's first face.
impl Mixin3D with fn chamfer(self, length, edges, length2?, face?) {
  needs_geometry(self, "edges to chamfer")
  let d2 = length2.unwrap_or(length)
  let faces = []
  for e in edges {
    match face {
      Some(f) => faces.push(f.data.raw)
      None => faces.push(check(raw_edge_first_face(raw_of(self), e.data.raw)))
    }
  }
  let result = checked_3d(
    self,
    raw_chamfer_recorded(
      raw_of(self),
      FixedArray::from_array(edges.map(e => e.data.raw)),
      FixedArray::from_array(faces),
      length,
      d2,
    ),
    "Failed creating a chamfer, try a smaller length value(s)",
  )
  // ShapeHistory.from_algorithm of the chamfer builder
  data_of(result).made_by(taken_history([raw_of(self)], []))
  result
}

///|
pub impl Mixin3D for Solid

///|
pub impl Mixin3D for Compound

///|
pub impl Mixin1D for Edge

///|
pub impl Mixin1D for Wire

// ---------------------------------------------------------------------------
// Solid primitives (build123d Solid.make_*)

///|
fn ax2_of(plane : @geometry.Plane) -> FixedArray[Double] {
  let o = plane.origin
  let z = plane.z_dir
  let x = plane.x_dir
  FixedArray::from_array([o.x, o.y, o.z, z.x, z.y, z.z, x.x, x.y, x.z])
}

///|
fn radians(degrees : Double) -> Double {
  degrees * @math.PI / 180.0
}

///|
fn solid_of(raw : RawShape) -> Solid raise OcctError {
  { data: ShapeData::new(check(raw)), }
}

///|
/// A box with a corner at the plane's origin.
pub fn Solid::make_box(
  length : Double,
  width : Double,
  height : Double,
  plane~ : @geometry.Plane = @geometry.Plane::xy(),
) -> Solid raise OcctError {
  solid_of(raw_make_box(ax2_of(plane), length, width, height))
}

///|
/// A cone (or truncated cone) along the plane's normal.
pub fn Solid::make_cone(
  base_radius : Double,
  top_radius : Double,
  height : Double,
  plane~ : @geometry.Plane = @geometry.Plane::xy(),
  angle~ : Double = 360.0,
) -> Solid raise OcctError {
  solid_of(
    raw_make_cone(
      ax2_of(plane),
      base_radius,
      top_radius,
      height,
      radians(angle),
    ),
  )
}

///|
/// A cylinder along the plane's normal.
pub fn Solid::make_cylinder(
  radius : Double,
  height : Double,
  plane~ : @geometry.Plane = @geometry.Plane::xy(),
  angle~ : Double = 360.0,
) -> Solid raise OcctError {
  solid_of(raw_make_cylinder(ax2_of(plane), radius, height, radians(angle)))
}

///|
/// A sphere, or part of one, centred on the plane's origin.
pub fn Solid::make_sphere(
  radius : Double,
  plane~ : @geometry.Plane = @geometry.Plane::xy(),
  angle1~ : Double = -90.0,
  angle2~ : Double = 90.0,
  angle3~ : Double = 360.0,
) -> Solid raise OcctError {
  solid_of(
    raw_make_sphere(
      ax2_of(plane),
      radius,
      radians(angle1),
      radians(angle2),
      radians(angle3),
    ),
  )
}

///|
/// A torus, or part of one, around the plane's normal.
pub fn Solid::make_torus(
  major_radius : Double,
  minor_radius : Double,
  plane~ : @geometry.Plane = @geometry.Plane::xy(),
  start_angle~ : Double = 0.0,
  end_angle~ : Double = 360.0,
  major_angle~ : Double = 360.0,
) -> Solid raise OcctError {
  solid_of(
    raw_make_torus(
      ax2_of(plane),
      major_radius,
      minor_radius,
      radians(start_angle),
      radians(end_angle),
      radians(major_angle),
    ),
  )
}

///|
/// A wedge: a box whose top face spans [xmin, xmax] x [zmin, zmax].
pub fn Solid::make_wedge(
  delta_x : Double,
  delta_y : Double,
  delta_z : Double,
  min_x : Double,
  min_z : Double,
  max_x : Double,
  max_z : Double,
  plane~ : @geometry.Plane = @geometry.Plane::xy(),
) -> Solid raise OcctError {
  solid_of(
    raw_make_wedge(
      ax2_of(plane),
      delta_x,
      delta_y,
      delta_z,
      min_x,
      min_z,
      max_x,
      max_z,
    ),
  )
}

// ---------------------------------------------------------------------------
// Export

///|
fn c_path(path : String) -> Bytes {
  @utf8.encode(path)
}

///|
/// Write a shape to a STEP file (millimetres).
pub fn[S : AnyShape] export_step(
  shape : S,
  path : String,
) -> Unit raise OcctError {
  if !raw_export_step(raw_of(shape), c_path(path)) {
    raise OcctError(last_error())
  }
}

///|
/// Mesh a shape and write it to an STL file.
pub fn[S : AnyShape] export_stl(
  shape : S,
  path : String,
  tolerance~ : Double = 1.0e-3,
  angular_tolerance~ : Double = 0.1,
  ascii_format~ : Bool = false,
) -> Unit raise OcctError {
  if !raw_export_stl(
      raw_of(shape),
      c_path(path),
      tolerance,
      angular_tolerance,
      ascii_format,
    ) {
    raise OcctError(last_error())
  }
}
