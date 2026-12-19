// build123d's algebra layer: the Part, Sketch and Curve types
// (topology/composite.py), placement with Pos and Rot (geometry.py), and
// the helpers the objects share (objects_part.py BasePartObject, ...).
//
// Objects are their own types with build123d's names and arguments:
//   let plate = Box(60, 40, 10).sub(Cylinder(5, 20).at(Pos(x=15)))
// Booleans on an object return the algebra type (Box.sub(...) is a Part);
// `+`, `-` and `&` work between two values of the same algebra type.

///|
/// Something that gives a location: a Location, Pos, Rot or Plane
/// (build123d accepts any of them where a location is expected).
pub(open) trait Placement {
  fn location(Self) -> @geometry.Location
}

///|
pub impl Placement for @geometry.Location with fn location(self) {
  self
}

///|
pub impl Placement for @geometry.Plane with fn location(self) {
  @geometry.Location::from_plane(self)
}

///|
/// A translation (build123d `Pos`).
struct Pos {
  loc : @geometry.Location
}

///|
/// `Pos(x=1, y=2, z=3)`.
pub fn Pos::Pos(x~ : Double = 0.0, y~ : Double = 0.0, z~ : Double = 0.0) -> Pos {
  { loc: @geometry.Location::pos(x~, y~, z~), }
}

///|
/// A translation by a vector.
pub fn Pos::of(v : @geometry.Vector) -> Pos {
  { loc: @geometry.Location::new(position=v), }
}

///|
pub impl Placement for Pos with fn location(self) {
  self.loc
}

///|
pub impl Mul for Pos with fn mul(self, other) {
  { loc: self.loc * other.loc, }
}

///|
pub impl Show for Pos with fn output(self, logger) {
  logger.write_string("Pos(\{self.loc})")
}

///|
/// A rotation by Euler angles in degrees, intrinsic XYZ by default
/// (build123d `Rot` / `Rotation`).
struct Rot {
  loc : @geometry.Location
}

///|
/// `Rot(z=45)`.
pub fn Rot::Rot(
  x~ : Double = 0.0,
  y~ : Double = 0.0,
  z~ : Double = 0.0,
  ordering~ : @enums.RotationOrder = IntrinsicXYZ,
) -> Rot {
  { loc: @geometry.Location::rotation(x~, y~, z~, ordering~), }
}

///|
pub impl Placement for Rot with fn location(self) {
  self.loc
}

///|
pub impl Mul for Rot with fn mul(self, other) {
  { loc: self.loc * other.loc, }
}

///|
pub impl Show for Rot with fn output(self, logger) {
  logger.write_string("Rot(\{self.loc})")
}

///|
/// The product of two placements (build123d's `Pos(...) * Rot(...)`).
pub fn[A : Placement, B : Placement] times(a : A, b : B) -> @geometry.Location {
  a.location() * b.location()
}

///|
/// `Pos(...).then(Rot(...))`: this placement followed by `other`, as
/// build123d's `Pos(...) * Rot(...)`.
pub fn Pos::then(self : Pos, other : &Placement) -> @geometry.Location {
  self.loc * other.location()
}

///|
/// `Rot(...).then(Pos(...))`.
pub fn Rot::then(self : Rot, other : &Placement) -> @geometry.Location {
  self.loc * other.location()
}

// ---------------------------------------------------------------------------
// Part, Sketch, Curve

///|
/// The algebra type of a shape: a compound of it, or the compound itself.
fn compound_of(s : @topology.Shape) -> @topology.Compound raise {
  match s {
    Compound(c) => c
    other => {
      // the wrapper carries the record of the operation that made the shape
      let c = @topology.Compound::new([other])
      @topology.made_by(c, other.history())
      c
    }
  }
}

///|
/// A Part holding the shape (build123d `Part(shape)`).
pub fn Part::from_shape(s : @topology.Shape) -> Part raise {
  { base: compound_of(s), }
}

///|
/// A Sketch holding the shape.
pub fn Sketch::from_shape(s : @topology.Shape) -> Sketch raise {
  { base: compound_of(s), }
}

///|
/// A Curve holding the shape.
pub fn Curve::from_shape(s : @topology.Shape) -> Curve raise {
  { base: compound_of(s), }
}

///|
/// A Part of the given shapes (build123d `Part([...])`).
pub fn Part::Part(children : Array[&@topology.AnyShape]) -> Part raise {
  { base: @topology.Compound::new(children), }
}

///|
/// A Sketch of the given shapes.
pub fn Sketch::Sketch(children : Array[&@topology.AnyShape]) -> Sketch raise {
  { base: @topology.Compound::new(children), }
}

///|
/// A Curve of the given shapes.
pub fn Curve::Curve(children : Array[&@topology.AnyShape]) -> Curve raise {
  { base: @topology.Compound::new(children), }
}

///|
/// The curve's edges joined into one wire (build123d `Curve.wire()`).
pub fn Curve::wire(self : Curve) -> @topology.Wire raise {
  @topology.Wire::new(self.edges().to_array())
}

///|
fn[T] or_abort(f : () -> T raise) -> T {
  f() catch {
    e => abort("\{e}")
  }
}

///|
/// `a + b`: the fuse (aborts on a kernel failure; use `add` to handle it).
pub impl Add for Part with fn add(self, other) {
  or_abort(() => self.fuse([other]))
}

///|
/// `a - b`: the cut (aborts on a kernel failure; use `sub` to handle it).
pub impl Sub for Part with fn sub(self, other) {
  or_abort(() => self.cut([other]))
}

///|
pub impl Add for Sketch with fn add(self, other) {
  or_abort(() => self.fuse([other]))
}

///|
pub impl Sub for Sketch with fn sub(self, other) {
  or_abort(() => self.cut([other]))
}

///|
/// `a & b`: the common part (aborts on a kernel failure; use `intersect`).
pub impl BitAnd for Part with fn land(self, other) {
  or_abort(() => self.intersect(other))
}

///|
pub impl BitAnd for Sketch with fn land(self, other) {
  or_abort(() => self.intersect(other))
}

///|
pub impl Add for Curve with fn add(self, other) {
  or_abort(() => self.fuse([other]))
}

///|
fn[S : @topology.AnyShape] describe(name : String, _self : S) -> String {
  name
}

// ---------------------------------------------------------------------------
// Shared by the objects

///|
/// build123d's `tuplify(align, 3)` default: centred on every axis.
let center3 : (@enums.Align, @enums.Align, @enums.Align) = (
  Center,
  Center,
  Center,
)

///|
/// BasePartObject: align the solid's bounding box, then rotate it.
fn[S : @topology.ShapeLike] part_object(
  solid : S,
  rotation : (Double, Double, Double),
  align : (@enums.Align, @enums.Align, @enums.Align)?,
) -> Part raise {
  let mut s = solid
  if align is Some((a, b, c)) {
    let offset = s.bounding_box().to_align_offset([a, b, c])
    s = s.moved(@geometry.Location::new(position=offset))
  }
  let (x, y, z) = rotation
  if x != 0.0 || y != 0.0 || z != 0.0 {
    s = s.moved(@geometry.Location::rotation(x~, y~, z~))
  }
  Part::from_shape(s.as_shape())
}

///|
/// BaseSketchObject: align the bounding box in x and y, then turn about z.
fn[S : @topology.ShapeLike] sketch_object(
  obj : S,
  rotation : Double,
  align : (@enums.Align, @enums.Align)?,
) -> Sketch raise {
  let mut s = obj
  if align is Some((a, b)) {
    let offset = s.bounding_box().to_align_offset([a, b])
    s = s.moved(@geometry.Location::new(position=offset))
  }
  if rotation != 0.0 {
    s = s.moved(@geometry.Location::rotation(z=rotation))
  }
  let faces = s.faces().to_array().map(f => (f : &@topology.AnyShape))
  { base: @topology.Compound::new(faces), }
}

///|
fn v3(x : Double, y : Double, z : Double) -> @geometry.Vector {
  @geometry.Vector::new(x, y, z)
}

///|
/// The total length of the curve's edges.
pub fn Curve::length(self : Curve) -> Double raise {
  self.edges().to_array().fold(init=0.0, (sum, e) => sum + e.length())
}
