// build123d's joints (joints.py, with the Joint base class and JointDict of
// topology/shape_core.py): RigidJoint, RevoluteJoint, LinearJoint,
// CylindricalJoint and BallJoint, which position one part relative to
// another.
//
// build123d keeps a part's joints in a `joints` attribute on the shape and
// each joint keeps a reference to its part (`parent`). MoonBit shapes have
// no dynamic attributes, and a part holding its joints while they hold the
// part would be a reference cycle, which reference counting never frees.
// So here only the joint points at its part:
//
//   let base = Box(1, 1, 1)
//   let top = RigidJoint(label="top", to_part=base, joint_location=Pos(z=0.5))
//   let lid = Box(1, 1, 0.2)
//   let under = RigidJoint(label="under", to_part=lid, joint_location=Pos(z=-0.1))
//   top.attach(under)        // moves `lid` (in place) so the joints meet
//
// A joint holds its location relative to its part (`relative_location` or
// `relative_axis`) and the part itself, which shares its geometry with the
// value the caller holds: moving the part in place (`locate`, `move_by`, or
// `attach` on another joint) moves the joint with it. A copy of a part
// (`moved`, a boolean, ...) does not carry the joints; `JointDict::copy_to`
// binds copies of them to it. `JointDict` is the collection build123d's
// `part.joints` is, held beside the part rather than in it.
//
// Typed methods take the joint types build123d accepts, so its TypeError
// for a wrong type is a compile error; where several types are accepted
// they take any joint (the `IsJoint` trait) and raise `TypeError` as
// build123d does for the ones it refuses. `Joint` is the enum of the five
// for code that handles any joint.
//
// Joints are carried to a copy of their part explicitly: `copy_to` for a
// relocated copy, `rebind_to` for a boolean or other rebuilt result (where
// they stay in the world), `transform_to` / `mirror_to` / `scale_to` for a
// copy whose geometry was transformed.
//
// Not ported: joints made inside a builder or a Locations context (the
// builders here have no implicit context: bind a joint to `b.part()` or
// place free joints with `at_each`), and joints carried implicitly through
// booleans and transforms of their part.

///|
/// build123d's TypeError: an argument of a type the function refuses.
pub suberror TypeError {
  TypeError(String)
}

///|
pub impl Show for TypeError with fn output(self, logger) {
  match self {
    TypeError(msg) => logger.write_string("TypeError: " + msg)
  }
}

///|
/// A number as Python prints the int or float build123d was given.
fn num_repr(x : Double) -> String {
  if x.is_inf() || x.is_nan() {
    @geometry.py_repr(x)
  } else if x == x.floor() && x.abs() < 1.0e15 {
    x.to_int64().to_string()
  } else {
    @geometry.py_repr(x)
  }
}

///|
fn range_repr(r : (Double, Double)) -> String {
  "(\{num_repr(r.0)}, \{num_repr(r.1)})"
}

// ---------------------------------------------------------------------------
// Rigid

///|
/// A rigid joint fixes two components to one another.
pub struct RigidJoint {
  /// user assigned label ("" for a free joint made without one)
  mut label : String
  /// the part the joint is bound to; None for a free joint
  mut parent : @topology.Shape?
  /// the joint last attached to this one
  mut connected_to : Joint?
  /// location relative to the bound part
  mut relative_location : @geometry.Location
}

///|
/// A joint rotating about an axis like a hinge.
pub struct RevoluteJoint {
  mut label : String
  mut parent : @topology.Shape?
  mut connected_to : Joint?
  /// axis of rotation relative to the bound part
  mut relative_axis : @geometry.Axis
  /// direction normal to the axis angles are measured from
  mut angle_reference : @geometry.Vector
  priv angle_reference_provided : Bool
  /// (min, max) angle in degrees
  angular_range : (Double, Double)
  /// the angle last connected at
  mut angle : Double?
}

///|
/// A joint sliding along an axis.
pub struct LinearJoint {
  mut label : String
  mut parent : @topology.Shape?
  mut connected_to : Joint?
  /// the axis the joint was made with
  axis : @geometry.Axis
  /// axis of motion relative to the bound part
  mut relative_axis : @geometry.Axis
  /// (min, max) position
  linear_range : (Double, Double)
  /// the position and angle last connected at
  mut position : Double?
  mut angle : Double?
}

///|
/// A joint rotating about and sliding along an axis like a screw.
pub struct CylindricalJoint {
  mut label : String
  mut parent : @topology.Shape?
  mut connected_to : Joint?
  axis : @geometry.Axis
  mut relative_axis : @geometry.Axis
  mut angle_reference : @geometry.Vector
  angular_range : (Double, Double)
  linear_range : (Double, Double)
  mut position : Double?
  mut angle : Double?
}

///|
/// A joint rotating about all three axes (three nested rotations).
pub struct BallJoint {
  mut label : String
  mut parent : @topology.Shape?
  mut connected_to : Joint?
  mut relative_location : @geometry.Location
  /// X, Y and Z (min, max) angle pairs
  angular_range : ((Double, Double), (Double, Double), (Double, Double))
  /// plane, in the joint's frame, of zero rotation
  angle_reference : @geometry.Plane
}

///|
/// Any joint (build123d's abstract `Joint`).
pub(all) enum Joint {
  Rigid(RigidJoint)
  Revolute(RevoluteJoint)
  Linear(LinearJoint)
  Cylindrical(CylindricalJoint)
  Ball(BallJoint)
}

///|
/// The joint types, for methods that take any of them.
pub(open) trait IsJoint {
  fn as_joint(Self) -> Joint
}

///|
pub impl IsJoint for Joint with fn as_joint(self) {
  self
}

///|
pub impl IsJoint for RigidJoint with fn as_joint(self) {
  Rigid(self)
}

///|
pub impl IsJoint for RevoluteJoint with fn as_joint(self) {
  Revolute(self)
}

///|
pub impl IsJoint for LinearJoint with fn as_joint(self) {
  Linear(self)
}

///|
pub impl IsJoint for CylindricalJoint with fn as_joint(self) {
  Cylindrical(self)
}

///|
pub impl IsJoint for BallJoint with fn as_joint(self) {
  Ball(self)
}

///|
/// This joint as a `Joint`.
pub fn RigidJoint::as_joint(self : RigidJoint) -> Joint {
  Rigid(self)
}

///|
/// This joint as a `Joint`.
pub fn RevoluteJoint::as_joint(self : RevoluteJoint) -> Joint {
  Revolute(self)
}

///|
/// This joint as a `Joint`.
pub fn LinearJoint::as_joint(self : LinearJoint) -> Joint {
  Linear(self)
}

///|
/// This joint as a `Joint`.
pub fn CylindricalJoint::as_joint(self : CylindricalJoint) -> Joint {
  Cylindrical(self)
}

///|
/// This joint as a `Joint`.
pub fn BallJoint::as_joint(self : BallJoint) -> Joint {
  Ball(self)
}

///|
pub impl Show for Joint with fn output(self, logger) {
  let kind = match self {
    Rigid(_) => "RigidJoint"
    Revolute(_) => "RevoluteJoint"
    Linear(_) => "LinearJoint"
    Cylindrical(_) => "CylindricalJoint"
    Ball(_) => "BallJoint"
  }
  logger.write_string("\{kind}('\{self.label()}')")
}

///|
/// Joints are the same object (Python's `is`).
pub impl Eq for Joint with fn equal(self, other) {
  match (self, other) {
    (Rigid(a), Rigid(b)) => physical_equal(a, b)
    (Revolute(a), Revolute(b)) => physical_equal(a, b)
    (Linear(a), Linear(b)) => physical_equal(a, b)
    (Cylindrical(a), Cylindrical(b)) => physical_equal(a, b)
    (Ball(a), Ball(b)) => physical_equal(a, b)
    _ => false
  }
}

///|
fn type_name(j : Joint) -> String {
  match j {
    Rigid(_) => "RigidJoint"
    Revolute(_) => "RevoluteJoint"
    Linear(_) => "LinearJoint"
    Cylindrical(_) => "CylindricalJoint"
    Ball(_) => "BallJoint"
  }
}

// ---------------------------------------------------------------------------
// Shared behaviour (build123d's Joint base class)

///|
/// The frame a joint on `owner` is stored relative to: the part's
/// location, or the identity for a free joint or an empty part.
fn frame_of(owner : @topology.Shape?) -> @geometry.Location {
  match owner {
    Some(s) if !s.is_empty() =>
      s.location() catch {
        _ => @geometry.Location::identity()
      }
    _ => @geometry.Location::identity()
  }
}

///|
/// `direction` turned by the rotation of `location`.
fn rotated_direction(
  direction : @geometry.Vector,
  location : @geometry.Location,
) -> @geometry.Vector {
  (location * @geometry.Location::new(position=direction)).position() -
  location.position()
}

///|
pub fn Joint::label(self : Joint) -> String {
  match self {
    Rigid(j) => j.label
    Revolute(j) => j.label
    Linear(j) => j.label
    Cylindrical(j) => j.label
    Ball(j) => j.label
  }
}

///|
fn Joint::set_label(self : Joint, label : String) -> Unit {
  match self {
    Rigid(j) => j.label = label
    Revolute(j) => j.label = label
    Linear(j) => j.label = label
    Cylindrical(j) => j.label = label
    Ball(j) => j.label = label
  }
}

///|
/// The part the joint is bound to, None for a free joint.
pub fn Joint::parent(self : Joint) -> @topology.Shape? {
  match self {
    Rigid(j) => j.parent
    Revolute(j) => j.parent
    Linear(j) => j.parent
    Cylindrical(j) => j.parent
    Ball(j) => j.parent
  }
}

///|
fn Joint::set_parent(self : Joint, parent : @topology.Shape?) -> Unit {
  match self {
    Rigid(j) => j.parent = parent
    Revolute(j) => j.parent = parent
    Linear(j) => j.parent = parent
    Cylindrical(j) => j.parent = parent
    Ball(j) => j.parent = parent
  }
}

///|
/// The joint last attached to this one.
pub fn Joint::connected_to(self : Joint) -> Joint? {
  match self {
    Rigid(j) => j.connected_to
    Revolute(j) => j.connected_to
    Linear(j) => j.connected_to
    Cylindrical(j) => j.connected_to
    Ball(j) => j.connected_to
  }
}

///|
fn Joint::set_connected_to(self : Joint, other : Joint) -> Unit {
  match self {
    Rigid(j) => j.connected_to = Some(other)
    Revolute(j) => j.connected_to = Some(other)
    Linear(j) => j.connected_to = Some(other)
    Cylindrical(j) => j.connected_to = Some(other)
    Ball(j) => j.connected_to = Some(other)
  }
}

///|
/// Move the joint by `location` within its frame; axis joints turn their
/// angle reference with the axis.
fn Joint::move_in_frame(self : Joint, location : @geometry.Location) -> Unit {
  match self {
    Rigid(j) => j.relative_location = location * j.relative_location
    Ball(j) => j.relative_location = location * j.relative_location
    Revolute(j) => {
      j.relative_axis = j.relative_axis.located(location)
      j.angle_reference = rotated_direction(j.angle_reference, location)
    }
    Linear(j) => j.relative_axis = j.relative_axis.located(location)
    Cylindrical(j) => {
      j.relative_axis = j.relative_axis.located(location)
      j.angle_reference = rotated_direction(j.angle_reference, location)
    }
  }
}

///|
/// Bind the joint to another part, or free it with None, without changing
/// its location in the world.
fn Joint::reparent(self : Joint, parent : @topology.Shape?) -> Unit {
  self.move_in_frame(frame_of(parent).inverse() * frame_of(self.parent()))
  self.set_parent(parent)
}

///|
/// A copy of the joint's own state; parent and connected_to are shared.
fn Joint::copy(self : Joint) -> Joint {
  match self {
    Rigid(j) => Rigid({ ..j, label: j.label, })
    Revolute(j) => Revolute({ ..j, label: j.label, })
    Linear(j) => Linear({ ..j, label: j.label, })
    Cylindrical(j) => Cylindrical({ ..j, label: j.label, })
    Ball(j) => Ball({ ..j, label: j.label, })
  }
}

///|
/// The joint's location in the world.
pub fn Joint::location(self : Joint) -> @geometry.Location {
  let frame = frame_of(self.parent())
  match self {
    Rigid(j) => frame * j.relative_location
    Ball(j) => frame * j.relative_location
    Revolute(j) => frame * j.relative_axis.location()
    Linear(j) => frame * j.relative_axis.location()
    Cylindrical(j) => frame * j.relative_axis.location()
  }
}

///|
/// A size to draw the symbol at: the diagonal of the part's bounding box,
/// or 10 for a free joint.
fn Joint::reference_size(self : Joint) -> Double {
  match self.parent() {
    Some(s) if !s.is_empty() =>
      s.bounding_box(optimal=false).diagonal() catch {
        _ => 10.0
      }
    _ => 10.0
  }
}

///|
/// build123d's `Compound.make_triad` without the X/Y/Z text labels: the
/// three axes with an arrow head on each.
fn triad(axes_scale : Double) -> @topology.Compound raise {
  let s = axes_scale
  let x_axis = @topology.Edge::make_line(v3(0, 0, 0), v3(s, 0, 0))
  let y_axis = @topology.Edge::make_line(v3(0, 0, 0), v3(0, s, 0))
  let z_axis = @topology.Edge::make_line(v3(0, 0, 0), v3(0, 0, s))
  let arrow_arc = @topology.Edge::make_spline(
    [v3(0, 0, 0), v3(-s / 20.0, s / 30.0, 0)],
    tangents=[v3(-1, 0, 0), v3(-1, 1.5, 0)],
  )
  let arrow = @topology.Wire::new([
    arrow_arc,
    arrow_arc.mirror(mirror_plane=@geometry.Plane::xz()),
  ])
  let at = (e : @topology.Edge) => {
    @geometry.Location::new(position=e.position_at(1.0))
  }
  @topology.Compound::new([
    x_axis,
    y_axis,
    z_axis,
    arrow.moved(at(x_axis)),
    arrow.rotate(@geometry.Axis::z(), 90).moved(at(y_axis)),
    arrow.rotate(@geometry.Axis::y(), -90).moved(at(z_axis)),
  ])
}

///|
/// A CAD object at the joint's location illustrating it. build123d's
/// symbols also carry X/Y/Z text labels (Rigid and Ball joints); text isn't
/// ported, so they are left out.
pub fn Joint::symbol(self : Joint) -> @topology.Compound raise {
  let location = self.location()
  match self {
    Rigid(_) => triad(self.reference_size() / 12.0).locate(location)
    Revolute(_) => {
      let radius = self.reference_size() / 30.0
      @topology.Compound::new([
        @topology.Edge::make_line(v3(0, 0, 0), v3(0, 0, radius * 10.0)),
        @topology.Edge::make_circle(radius),
        @topology.Edge::make_line(v3(0, 0, 0), v3(radius, 0, 0)),
      ]).move_by(location)
    }
    Linear(j) => {
      let (lo, hi) = j.linear_range
      let radius = (hi - lo) / 15.0
      @topology.Compound::new([
        @topology.Edge::make_line(v3(0, 0, lo), v3(0, 0, hi)),
        @topology.Edge::make_circle(radius),
      ]).move_by(location)
    }
    Cylindrical(j) => {
      let (lo, hi) = j.linear_range
      let radius = (hi - lo) / 15.0
      @topology.Compound::new([
        @topology.Edge::make_line(v3(0, 0, lo), v3(0, 0, hi)),
        @topology.Edge::make_circle(radius),
        @topology.Edge::make_line(v3(0, 0, 0), v3(radius, 0, 0)),
      ]).move_by(location)
    }
    Ball(j) => {
      let radius = self.reference_size() / 30.0
      let plane = j.angle_reference
      @topology.Compound::new([
        @topology.Edge::make_circle(radius, plane~),
        @topology.Edge::make_circle(
          radius,
          plane=plane.rotated(rotation=v3(90, 0, 0)),
        ),
        @topology.Edge::make_circle(
          radius,
          plane=plane.rotated(rotation=v3(0, 90, 0)),
        ),
      ]).move_by(location)
    }
  }
}

///|
/// A copy of this free joint moved by `loc` (build123d's `joint.moved(loc)`
/// and `loc * joint`).
pub fn[P : Placement] Joint::moved(self : Joint, loc : P) -> Joint raise {
  if self.parent() is Some(_) {
    raise @geometry.ValueError(
      "Joint '\{self.label()}' is bound to a part and cannot be moved; make a free joint at its location instead",
    )
  }
  let result = self.copy()
  result.move_in_frame(loc.location())
  result
}

///|
/// `places * joint`: a moved copy of this free joint at each location,
/// labelled `label0`, `label1`, ... when there are several.
pub fn[L : Places] Joint::at_each(
  self : Joint,
  places : L,
) -> Array[Joint] raise {
  let locs = places.locations()
  let placed = []
  for loc in locs {
    placed.push(self.moved(loc))
  }
  if placed.length() > 1 && self.label() != "" {
    for i, j in placed {
      j.set_label("\{self.label()}\{i}")
    }
  }
  placed
}

///|
/// Bind a newly made joint to `to_part`, where its location (given in world
/// coordinates) is; with no part the joint is free.
fn bind(
  joint : Joint,
  label : String?,
  to_part : &@topology.AnyShape?,
) -> Unit raise {
  match to_part {
    None => joint.set_label(label.unwrap_or(""))
    Some(part) => {
      guard label is Some(name) else {
        raise @geometry.ValueError("A joint bound to a part needs a label")
      }
      joint.set_label(name)
      joint.reparent(Some(@topology.Shape::of_any(part)))
    }
  }
}

///|
/// Attach `other`'s part to this joint's part: this part stays where it is
/// and `other`'s part is moved (in place) so the two joints line up.
fn attach_joint(
  self : Joint,
  other : Joint,
  relative : @geometry.Location,
) -> Unit raise {
  guard (self.parent(), other.parent()) is (Some(_), Some(other_part)) else {
    raise @geometry.ValueError(
      "A free joint cannot be connected; bind it to a part first",
    )
  }
  other_part.locate(frame_of(self.parent()) * relative) |> ignore
  self.set_connected_to(other)
}

///|
fn require_bound(self : Joint, other : Joint) -> Unit raise {
  if self.parent() is None || other.parent() is None {
    raise @geometry.ValueError(
      "A free joint cannot be connected; bind it to a part first",
    )
  }
}

///|
/// The location of `other`'s part relative to this joint's part that lines
/// the two joints up. `angle` is for revolute and cylindrical joints,
/// `position` for linear and cylindrical ones, and `angles` (or a
/// `rotation`) for ball joints; each defaults as build123d's does.
pub fn[J : IsJoint] Joint::relative_to(
  self : Joint,
  other : J,
  angle? : Double,
  position? : Double,
  angles? : (Double, Double, Double),
  rotation? : @geometry.Location,
) -> @geometry.Location raise {
  let other = other.as_joint()
  match self {
    Rigid(j) => j.relative_to(other, angle?, position?, angles?, rotation?)
    Linear(j) => j.relative_to(other, position?, angle?)
    Revolute(j) =>
      match other {
        Rigid(o) => j.relative_to(o, angle?)
        o =>
          raise TypeError("other must of type RigidJoint not \{type_name(o)}")
      }
    Cylindrical(j) =>
      match other {
        Rigid(o) => j.relative_to(o, position?, angle?)
        o =>
          raise TypeError("other must of type RigidJoint not \{type_name(o)}")
      }
    Ball(j) =>
      match other {
        Rigid(o) => j.relative_to(o, angles?, rotation?)
        o =>
          raise TypeError("other must of type RigidJoint not \{type_name(o)}")
      }
  }
}

///|
/// Attach `other`'s part to this joint: this joint's part stays where it is
/// and `other`'s part is moved so the two joints line up (build123d's
/// `attach`, formerly `connect_to`).
pub fn[J : IsJoint] Joint::attach(
  self : Joint,
  other : J,
  angle? : Double,
  position? : Double,
  angles? : (Double, Double, Double),
  rotation? : @geometry.Location,
) -> Unit raise {
  let other = other.as_joint()
  require_bound(self, other)
  let relative = self.relative_to(other, angle?, position?, angles?, rotation?)
  attach_joint(self, other, relative)
}

///|
/// Deprecated alias of `attach`.
#deprecated("Joint.connect_to is deprecated; use attach instead.")
pub fn[J : IsJoint] Joint::connect_to(
  self : Joint,
  other : J,
  angle? : Double,
  position? : Double,
  angles? : (Double, Double, Double),
  rotation? : @geometry.Location,
) -> Unit raise {
  self.attach(other, angle?, position?, angles?, rotation?)
}

// ---------------------------------------------------------------------------
// RigidJoint

///|
/// `RigidJoint(label, to_part, joint_location)`: a rigid joint at
/// `joint_location` (in world coordinates), bound to `to_part`, or free.
///
/// Raises ValueError if bound to a part without a label.
pub fn RigidJoint::RigidJoint(
  label? : String,
  to_part? : &@topology.AnyShape,
  joint_location? : &Placement,
) -> RigidJoint raise {
  let joint : RigidJoint = {
    label: "",
    parent: None,
    connected_to: None,
    relative_location: match joint_location {
      Some(p) => p.location()
      None => @geometry.Location::identity()
    },
  }
  bind(Rigid(joint), label, to_part)
  joint
}

///|
pub fn RigidJoint::location(self : RigidJoint) -> @geometry.Location {
  Rigid(self).location()
}

///|
pub fn RigidJoint::symbol(self : RigidJoint) -> @topology.Compound raise {
  Rigid(self).symbol()
}

///|
/// Relative location of another joint's part to this joint's part.
pub fn[J : IsJoint] RigidJoint::relative_to(
  self : RigidJoint,
  other : J,
  angle? : Double,
  position? : Double,
  angles? : (Double, Double, Double),
  rotation? : @geometry.Location,
) -> @geometry.Location raise {
  match other.as_joint() {
    Rigid(o) => self.relative_location * o.relative_location.inverse()
    Revolute(o) => o.relative_to(self, angle?).inverse()
    Linear(o) => o.relative_to(Rigid(self), position?).inverse()
    Cylindrical(o) => o.relative_to(self, position?, angle?).inverse()
    Ball(o) => o.relative_to(self, angles?, rotation?).inverse()
  }
}

///|
/// Attach another joint's part to this joint (which stays where it is).
pub fn[J : IsJoint] RigidJoint::attach(
  self : RigidJoint,
  other : J,
  angle? : Double,
  position? : Double,
  angles? : (Double, Double, Double),
  rotation? : @geometry.Location,
) -> Unit raise {
  Rigid(self).attach(other, angle?, position?, angles?, rotation?)
}

///|
#deprecated("Joint.connect_to is deprecated; use attach instead.")
pub fn[J : IsJoint] RigidJoint::connect_to(
  self : RigidJoint,
  other : J,
  angle? : Double,
  position? : Double,
  angles? : (Double, Double, Double),
  rotation? : @geometry.Location,
) -> Unit raise {
  self.attach(other, angle?, position?, angles?, rotation?)
}

// ---------------------------------------------------------------------------
// RevoluteJoint

///|
fn check_reference(
  axis : @geometry.Axis,
  reference : @geometry.Vector?,
) -> @geometry.Vector raise {
  match reference {
    Some(r) => {
      if !axis.is_normal(@geometry.Axis::new(v3(0, 0, 0), r)) {
        raise @geometry.ValueError("angle_reference must be normal to axis")
      }
      r
    }
    None => @geometry.Plane::new(z_dir=axis.direction).x_dir
  }
}

///|
/// `RevoluteJoint(label, to_part, axis, angle_reference, angular_range)`:
/// rotation about `axis` (world coordinates), angles measured from
/// `angle_reference` (normal to the axis; by default the x direction of a
/// plane normal to it).
///
/// Raises ValueError if angle_reference isn't normal to the axis.
pub fn RevoluteJoint::RevoluteJoint(
  label? : String,
  to_part? : &@topology.AnyShape,
  axis~ : @geometry.Axis = @geometry.Axis::z(),
  angle_reference? : @geometry.Vector,
  angular_range~ : (Double, Double) = (0, 360),
) -> RevoluteJoint raise {
  let joint : RevoluteJoint = {
    label: "",
    parent: None,
    connected_to: None,
    relative_axis: axis,
    angle_reference: check_reference(axis, angle_reference),
    angle_reference_provided: angle_reference is Some(_),
    angular_range,
    angle: None,
  }
  bind(Revolute(joint), label, to_part)
  joint
}

///|
pub fn RevoluteJoint::location(self : RevoluteJoint) -> @geometry.Location {
  Revolute(self).location()
}

///|
pub fn RevoluteJoint::symbol(self : RevoluteJoint) -> @topology.Compound raise {
  Revolute(self).symbol()
}

///|
/// Relative location of a RigidJoint's part at `angle` (default: the range
/// minimum).
///
/// Raises ValueError if the angle is out of range.
pub fn RevoluteJoint::relative_to(
  self : RevoluteJoint,
  other : RigidJoint,
  angle? : Double,
) -> @geometry.Location raise {
  let angle_degrees = angle.unwrap_or(self.angular_range.0)
  if angle_degrees < self.angular_range.0 ||
    angle_degrees > self.angular_range.1 {
    raise @geometry.ValueError(
      "angle (\{num_repr(angle_degrees)}) must in range of \{range_repr(self.angular_range)}",
    )
  }
  self.angle = Some(angle_degrees)
  // Avoid strange rotations when angle is zero by using 360 instead
  let angle_degrees = if angle_degrees == 0.0 { 360.0 } else { angle_degrees }
  let rotation = if self.angle_reference_provided {
    @geometry.Location::from_plane(
      @geometry.Plane::new(
        x_dir=self.angle_reference.rotate(self.relative_axis, angle_degrees),
        z_dir=self.relative_axis.direction,
      ),
    )
  } else {
    @geometry.Location::rotation(z=angle_degrees)
  }
  self.relative_axis.location() * rotation * other.relative_location.inverse()
}

///|
/// Attach a RigidJoint's part to this joint at `angle`.
pub fn RevoluteJoint::attach(
  self : RevoluteJoint,
  other : RigidJoint,
  angle? : Double,
) -> Unit raise {
  require_bound(Revolute(self), Rigid(other))
  attach_joint(Revolute(self), Rigid(other), self.relative_to(other, angle?))
}

///|
#deprecated("Joint.connect_to is deprecated; use attach instead.")
pub fn RevoluteJoint::connect_to(
  self : RevoluteJoint,
  other : RigidJoint,
  angle? : Double,
) -> Unit raise {
  self.attach(other, angle?)
}

// ---------------------------------------------------------------------------
// LinearJoint

///|
/// `LinearJoint(label, to_part, axis, linear_range)`: motion along `axis`
/// (world coordinates) within `linear_range`.
pub fn LinearJoint::LinearJoint(
  label? : String,
  to_part? : &@topology.AnyShape,
  axis~ : @geometry.Axis = @geometry.Axis::z(),
  linear_range~ : (Double, Double) = (0, @double.infinity),
) -> LinearJoint raise {
  let joint : LinearJoint = {
    label: "",
    parent: None,
    connected_to: None,
    axis,
    relative_axis: axis,
    linear_range,
    position: None,
    angle: None,
  }
  bind(Linear(joint), label, to_part)
  joint
}

///|
pub fn LinearJoint::location(self : LinearJoint) -> @geometry.Location {
  Linear(self).location()
}

///|
pub fn LinearJoint::symbol(self : LinearJoint) -> @topology.Compound raise {
  Linear(self).symbol()
}

///|
/// Relative location of a RigidJoint's or RevoluteJoint's part at
/// `position` (default: the middle of the range) and, for a RevoluteJoint,
/// `angle` (default: its range minimum).
///
/// Raises TypeError for other joint types, ValueError for a position or
/// angle out of range.
pub fn[J : IsJoint] LinearJoint::relative_to(
  self : LinearJoint,
  other : J,
  position? : Double,
  angle? : Double,
) -> @geometry.Location raise {
  let other = other.as_joint()
  match other {
    Rigid(_) | Revolute(_) => ()
    o =>
      raise TypeError(
        "other must of type RigidJoint or RevoluteJoint not \{type_name(o)}",
      )
  }
  let position = position.unwrap_or(
    (self.linear_range.0 + self.linear_range.1) / 2.0,
  )
  if !(self.linear_range.0 <= position && position <= self.linear_range.1) {
    raise @geometry.ValueError(
      "position (\{num_repr(position)}) must in range of \{range_repr(self.linear_range)}",
    )
  }
  self.position = Some(position)
  let (angle, rotation, other_relative_location) = match other {
    Revolute(o) => {
      let angle = angle.unwrap_or(o.angular_range.0)
      if !(o.angular_range.0 <= angle && angle <= o.angular_range.1) {
        raise @geometry.ValueError(
          "angle (\{num_repr(angle)}) must in range of \{range_repr(o.angular_range)}",
        )
      }
      let rotation = @geometry.Location::from_plane(
        @geometry.Plane::new(
          x_dir=o.angle_reference.rotate(o.relative_axis, angle),
          z_dir=o.relative_axis.direction,
        ),
      )
      (
        angle,
        rotation,
        @geometry.Location::new(position=o.relative_axis.position),
      )
    }
    Rigid(o) => (0.0, @geometry.Location::identity(), o.relative_location)
    _ => panic()
  }
  self.angle = Some(angle)
  let joint_relative_position = @geometry.Location::new(
      position=self.relative_axis.position +
        self.relative_axis.direction.multiply(position),
    ) *
    rotation
  joint_relative_position * other_relative_location.inverse()
}

///|
/// Attach a RigidJoint's or RevoluteJoint's part to this joint.
pub fn[J : IsJoint] LinearJoint::attach(
  self : LinearJoint,
  other : J,
  position? : Double,
  angle? : Double,
) -> Unit raise {
  let other = other.as_joint()
  require_bound(Linear(self), other)
  let relative = self.relative_to(other, position?, angle?)
  attach_joint(Linear(self), other, relative)
}

///|
#deprecated("Joint.connect_to is deprecated; use attach instead.")
pub fn[J : IsJoint] LinearJoint::connect_to(
  self : LinearJoint,
  other : J,
  position? : Double,
  angle? : Double,
) -> Unit raise {
  self.attach(other, position?, angle?)
}

// ---------------------------------------------------------------------------
// CylindricalJoint

///|
/// `CylindricalJoint(label, to_part, axis, angle_reference, linear_range,
/// angular_range)`: rotation about and motion along `axis`.
///
/// Raises ValueError if angle_reference isn't normal to the axis.
pub fn CylindricalJoint::CylindricalJoint(
  label? : String,
  to_part? : &@topology.AnyShape,
  axis~ : @geometry.Axis = @geometry.Axis::z(),
  angle_reference? : @geometry.Vector,
  linear_range~ : (Double, Double) = (0, @double.infinity),
  angular_range~ : (Double, Double) = (0, 360),
) -> CylindricalJoint raise {
  let joint : CylindricalJoint = {
    label: "",
    parent: None,
    connected_to: None,
    axis,
    relative_axis: axis,
    angle_reference: check_reference(axis, angle_reference),
    angular_range,
    linear_range,
    position: None,
    angle: None,
  }
  bind(Cylindrical(joint), label, to_part)
  joint
}

///|
pub fn CylindricalJoint::location(
  self : CylindricalJoint,
) -> @geometry.Location {
  Cylindrical(self).location()
}

///|
pub fn CylindricalJoint::symbol(
  self : CylindricalJoint,
) -> @topology.Compound raise {
  Cylindrical(self).symbol()
}

///|
/// Relative location of a RigidJoint's part at `position` and `angle`
/// (defaults: the middles of the ranges).
///
/// Raises ValueError for a position or angle out of range.
pub fn CylindricalJoint::relative_to(
  self : CylindricalJoint,
  other : RigidJoint,
  position? : Double,
  angle? : Double,
) -> @geometry.Location raise {
  let position_value = position.unwrap_or(
    (self.linear_range.0 + self.linear_range.1) / 2.0,
  )
  if !(self.linear_range.0 <= position_value &&
    position_value <= self.linear_range.1) {
    raise @geometry.ValueError(
      "position (\{num_repr(position_value)}) must in range of \{range_repr(self.linear_range)}",
    )
  }
  self.position = Some(position_value)
  let angle = angle.unwrap_or(
    (self.angular_range.0 + self.angular_range.1) / 2.0,
  )
  if !(self.angular_range.0 <= angle && angle <= self.angular_range.1) {
    raise @geometry.ValueError(
      "angle (\{num_repr(angle)}) must in range of \{range_repr(self.angular_range)}",
    )
  }
  self.angle = Some(angle)
  let joint_relative_position = @geometry.Location::new(
    position=self.relative_axis.position +
      self.relative_axis.direction.multiply(position_value),
  )
  let joint_rotation = @geometry.Location::from_plane(
    @geometry.Plane::new(
      x_dir=self.angle_reference.rotate(self.relative_axis, angle),
      z_dir=self.relative_axis.direction,
    ),
  )
  joint_relative_position * joint_rotation * other.relative_location.inverse()
}

///|
/// Attach a RigidJoint's part to this joint at `position` and `angle`.
pub fn CylindricalJoint::attach(
  self : CylindricalJoint,
  other : RigidJoint,
  position? : Double,
  angle? : Double,
) -> Unit raise {
  require_bound(Cylindrical(self), Rigid(other))
  attach_joint(
    Cylindrical(self),
    Rigid(other),
    self.relative_to(other, position?, angle?),
  )
}

///|
#deprecated("Joint.connect_to is deprecated; use attach instead.")
pub fn CylindricalJoint::connect_to(
  self : CylindricalJoint,
  other : RigidJoint,
  position? : Double,
  angle? : Double,
) -> Unit raise {
  self.attach(other, position?, angle?)
}

// ---------------------------------------------------------------------------
// BallJoint

///|
/// `BallJoint(label, to_part, joint_location, angular_range,
/// angle_reference)`: rotation about X, Y and Z of the joint's
/// `angle_reference` plane (in the joint's frame) within the (min, max)
/// pairs of `angular_range`.
pub fn BallJoint::BallJoint(
  label? : String,
  to_part? : &@topology.AnyShape,
  joint_location? : &Placement,
  angular_range~ : ((Double, Double), (Double, Double), (Double, Double)) = (
    (0, 360),
    (0, 360),
    (0, 360),
  ),
  angle_reference~ : @geometry.Plane = @geometry.Plane::xy(),
) -> BallJoint raise {
  let joint : BallJoint = {
    label: "",
    parent: None,
    connected_to: None,
    relative_location: match joint_location {
      Some(p) => p.location()
      None => @geometry.Location::identity()
    },
    angular_range,
    angle_reference,
  }
  bind(Ball(joint), label, to_part)
  joint
}

///|
pub fn BallJoint::location(self : BallJoint) -> @geometry.Location {
  Ball(self).location()
}

///|
pub fn BallJoint::symbol(self : BallJoint) -> @topology.Compound raise {
  Ball(self).symbol()
}

///|
/// Relative location of a RigidJoint's part at the X, Y, Z `angles`
/// (degrees; default: the range minimums), or at a `rotation`. Angles given
/// as numbers are compared with the ranges as given; a rotation is compared
/// by the angles it reads back as.
///
/// Raises ValueError for angles out of range.
pub fn BallJoint::relative_to(
  self : BallJoint,
  other : RigidJoint,
  angles? : (Double, Double, Double),
  rotation? : @geometry.Location,
) -> @geometry.Location raise {
  let ranges = self.angular_range
  let angle_rotation = match (angles, rotation) {
    (Some(_), Some(_)) => raise TypeError("give angles or a rotation, not both")
    (Some((x, y, z)), None) => @geometry.Location::rotation(x~, y~, z~)
    (None, Some(r)) => r
    (None, None) =>
      @geometry.Location::rotation(x=ranges.0.0, y=ranges.1.0, z=ranges.2.0)
  }
  let rotation = angle_rotation * self.angle_reference.location()
  fn in_range(values : (Double, Double, Double)) -> Bool {
    let ok = (value : Double, range : (Double, Double)) => {
      range.0 - 1.0e-6 <= value && value <= range.1 + 1.0e-6
    }
    ok(values.0, ranges.0) && ok(values.1, ranges.1) && ok(values.2, ranges.2)
  }

  let as_given = match angles {
    Some(a) => in_range(a)
    None => false
  }
  let o = rotation.orientation()
  if !as_given && !in_range((o.x, o.y, o.z)) {
    let given = match (angles, rotation) {
      (Some((x, y, z)), _) => "(\{num_repr(x)}, \{num_repr(y)}, \{num_repr(z)})"
      (None, _) => "None"
    }
    raise @geometry.ValueError(
      "angles (\{given}) must in range of (\{range_repr(ranges.0)}, \{range_repr(ranges.1)}, \{range_repr(ranges.2)})",
    )
  }
  self.relative_location * rotation * other.relative_location.inverse()
}

///|
/// Attach a RigidJoint's part to this joint at `angles` (or `rotation`).
pub fn BallJoint::attach(
  self : BallJoint,
  other : RigidJoint,
  angles? : (Double, Double, Double),
  rotation? : @geometry.Location,
) -> Unit raise {
  require_bound(Ball(self), Rigid(other))
  attach_joint(
    Ball(self),
    Rigid(other),
    self.relative_to(other, angles?, rotation?),
  )
}

///|
#deprecated("Joint.connect_to is deprecated; use attach instead.")
pub fn BallJoint::connect_to(
  self : BallJoint,
  other : RigidJoint,
  angles? : (Double, Double, Double),
  rotation? : @geometry.Location,
) -> Unit raise {
  self.attach(other, angles?, rotation?)
}

// ---------------------------------------------------------------------------
// JointDict

///|
/// The joints bound to a part, by label (build123d's `part.joints`), held
/// beside the part. Setting a joint binds it to the part where it is (a
/// free joint, or one moving across from another part, keeps its location
/// in the world) under the label; removing it, or setting another joint
/// under its label, frees it where it is. A joint bound to another part
/// since it was added is no longer listed.
pub struct JointDict {
  /// the part the joints are bound to
  owner : @topology.Shape
  priv labels : Array[String]
  priv map : Map[String, Joint]
}

///|
/// The (initially empty) joints of `owner`.
#alias(new, pending_deprecated="Use `JointDict(...)` instead")
pub fn JointDict::JointDict(owner : &@topology.AnyShape) -> JointDict {
  { owner: @topology.Shape::of_any(owner), labels: [], map: {}, }
}

///|
/// The joints of `owner` bound to it already, each under its label.
pub fn[J : IsJoint] JointDict::of(
  owner : &@topology.AnyShape,
  joints : Array[J],
) -> JointDict raise {
  let d = JointDict::new(owner)
  d.update(joints)
  d
}

///|
fn JointDict::holds(self : JointDict, j : Joint) -> Bool {
  match j.parent() {
    Some(p) => physical_equal(p.shape_data(), self.owner.shape_data())
    None => false
  }
}

///|
/// Drop the joints that have been bound elsewhere since they were added.
fn JointDict::prune(self : JointDict) -> Unit {
  let keep = []
  for label in self.labels {
    match self.map.get(label) {
      Some(j) if self.holds(j) && j.label() == label => keep.push(label)
      _ => self.map.remove(label)
    }
  }
  self.labels.clear()
  self.labels.append(keep)
}

///|
/// Bind `joint` to the part under `label`, where it is in the world.
pub fn[J : IsJoint] JointDict::set(
  self : JointDict,
  label : String,
  joint : J,
) -> Unit {
  let joint = joint.as_joint()
  self.prune()
  joint.set_label(label)
  if !self.holds(joint) {
    joint.reparent(Some(self.owner))
  }
  match self.map.get(label) {
    Some(displaced) if displaced != joint => displaced.reparent(None)
    Some(_) => ()
    None => self.labels.push(label)
  }
  self.map.set(label, joint)
}

///|
/// `joints[label] = joint`: `set` for a `Joint`.
#alias("_[_]=_")
pub fn JointDict::set_joint(
  self : JointDict,
  label : String,
  joint : Joint,
) -> Unit {
  self.set(label, joint)
}

///|
/// The joint under `label`, if any.
pub fn JointDict::get(self : JointDict, label : String) -> Joint? {
  self.prune()
  self.map.get(label)
}

///|
/// `joints[label]`; aborts if there is none.
#alias("_[_]")
pub fn JointDict::at(self : JointDict, label : String) -> Joint {
  match self.get(label) {
    Some(j) => j
    None => abort("no joint labelled '\{label}'")
  }
}

///|
pub fn JointDict::contains(self : JointDict, label : String) -> Bool {
  self.get(label) is Some(_)
}

///|
/// The labels, in the order the joints were added.
pub fn JointDict::labels(self : JointDict) -> Array[String] {
  self.prune()
  self.labels.copy()
}

///|
pub fn JointDict::length(self : JointDict) -> Int32 {
  self.prune()
  self.labels.length()
}

///|
/// The joints, in the order they were added.
pub fn JointDict::joints(self : JointDict) -> Array[Joint] {
  self.prune()
  self.labels.map(l => self.map.get(l).unwrap())
}

///|
/// Remove the joint under `label`, freeing it where it is (build123d's
/// `del joints[label]` / `pop`).
pub fn JointDict::remove(self : JointDict, label : String) -> Joint? {
  self.prune()
  match self.map.get(label) {
    Some(j) => {
      self.map.remove(label)
      self.labels.retain(l => l != label)
      j.reparent(None)
      Some(j)
    }
    None => None
  }
}

///|
/// Free all the joints where they are.
pub fn JointDict::clear(self : JointDict) -> Unit {
  for j in self.joints() {
    j.reparent(None)
  }
  self.labels.clear()
  self.map.clear()
}

///|
/// Bind each of `joints` under its own label (build123d's
/// `joints |= locations * joint`).
///
/// Raises ValueError if a joint has no label or two share one.
pub fn[J : IsJoint] JointDict::update(
  self : JointDict,
  joints : Array[J],
) -> Unit raise {
  let joints = joints.map(j => j.as_joint())
  let labels = joints.map(j => j.label())
  if labels.iter().any(l => l == "") {
    raise @geometry.ValueError("A joint added to a part needs a label")
  }
  let seen : Map[String, Unit] = Map([])
  for l in labels {
    if seen.contains(l) {
      let shown = labels.map(l => "'\{l}'").join(", ")
      raise @geometry.ValueError("Joint labels must be unique, got [\{shown}]")
    }
    seen.set(l, ())
  }
  for j in joints {
    self.set(j.label(), j)
  }
}

///|
/// Copies of these joints bound to `owner` at the same locations relative
/// to it, as build123d's copies of a part carry its joints: give it the
/// part's copy (`part.moved(...)`, ...) and the joints follow.
pub fn JointDict::copy_to(
  self : JointDict,
  owner : &@topology.AnyShape,
) -> JointDict {
  let result = JointDict::new(owner)
  for j in self.joints() {
    let c = j.copy()
    c.set_parent(Some(result.owner))
    result.labels.push(c.label())
    result.map.set(c.label(), c)
  }
  result
}

///|
/// Copies of these joints bound to `owner` where they are in the world, as
/// build123d's booleans carry the joints of their left operand to the
/// result.
pub fn JointDict::rebind_to(
  self : JointDict,
  owner : &@topology.AnyShape,
) -> JointDict {
  let result = JointDict::new(owner)
  for j in self.joints() {
    let c = j.copy()
    c.reparent(Some(result.owner))
    result.labels.push(c.label())
    result.map.set(c.label(), c)
  }
  result
}

// ---------------------------------------------------------------------------
// Joints through transforms of their part's geometry (build123d's
// Joint._transform, applied by Shape._apply_transform: mirror, scale,
// transformed, rotate/translate with transform=True)

///|
/// A point under an affine transformation.
fn transformed_point(
  m : @geometry.Matrix,
  p : @geometry.Vector,
) -> @geometry.Vector {
  m.multiply_vector(p)
}

///|
/// A direction under an affine transformation, as gp_Dir.Transformed: the
/// linear part applied and the result normalized.
fn transformed_dir(
  m : @geometry.Matrix,
  d : @geometry.Vector,
) -> @geometry.Vector raise {
  (m.multiply_vector(d) - m.multiply_vector(@geometry.Vector::zero())).normalized()
}

///|
/// `location` under a transformation (build123d
/// `Joint._transformed_location`): the origin transformed as a point, the X
/// and Z directions as directions, Y recomputed to keep the frame
/// right-handed, as `Location.mirror` does for a reflection.
fn transformed_location(
  location : @geometry.Location,
  m : @geometry.Matrix,
) -> @geometry.Location raise {
  let plane = @geometry.Plane::from_location(location)
  @geometry.Location::from_plane(
    @geometry.Plane::new(
      origin=transformed_point(m, plane.origin),
      x_dir=transformed_dir(m, plane.x_dir),
      z_dir=transformed_dir(m, plane.z_dir),
    ),
  )
}

///|
/// Move the joint, bound to `owner` now, to where the transformation takes
/// it from where it was in the world under `frame` (build123d
/// `Joint._transform`, which reads the frame of the part's copy; here the
/// copy may sit anywhere). Axis joints transform their angle reference as a
/// direction; a ball joint's reference plane is in its own frame and stays.
fn Joint::transform_into(
  self : Joint,
  frame : @geometry.Location,
  m : @geometry.Matrix,
  owner : @topology.Shape,
) -> Unit raise {
  let new_frame = frame_of(Some(owner))
  let back = new_frame.inverse()
  let axis_in = fn(a : @geometry.Axis) raise {
    let world = a.located(frame)
    @geometry.Axis::new(
      transformed_point(m, world.position),
      transformed_dir(m, world.direction),
    ).located(back)
  }
  let reference_in = fn(d : @geometry.Vector) raise {
    rotated_direction(transformed_dir(m, rotated_direction(d, frame)), back)
  }
  match self {
    Rigid(j) =>
      j.relative_location = back *
        transformed_location(frame * j.relative_location, m)
    Ball(j) =>
      j.relative_location = back *
        transformed_location(frame * j.relative_location, m)
    Revolute(j) => {
      j.relative_axis = axis_in(j.relative_axis)
      j.angle_reference = reference_in(j.angle_reference)
    }
    Linear(j) => j.relative_axis = axis_in(j.relative_axis)
    Cylindrical(j) => {
      j.relative_axis = axis_in(j.relative_axis)
      j.angle_reference = reference_in(j.angle_reference)
    }
  }
  self.set_parent(Some(owner))
}

///|
/// Copies of these joints bound to `owner`, the part's geometry under the
/// affine transformation `transformation` (a similarity: rotation,
/// translation, reflection, uniform scale), each transformed with it, as
/// build123d's transformed copies of a part carry its joints.
pub fn JointDict::transform_to(
  self : JointDict,
  owner : &@topology.AnyShape,
  transformation : @geometry.Matrix,
) -> JointDict raise {
  let result = JointDict::new(owner)
  for j in self.joints() {
    let c = j.copy()
    c.transform_into(frame_of(j.parent()), transformation, result.owner)
    result.labels.push(c.label())
    result.map.set(c.label(), c)
  }
  result
}

///|
/// The matrix of the reflection in `plane` (build123d's
/// `gp_Trsf.SetMirror(gp_Ax2(origin, z_dir))`).
pub fn mirror_matrix(plane : @geometry.Plane) -> @geometry.Matrix raise {
  let n = plane.z_dir.normalized()
  let o = plane.origin
  let k = 2.0 * o.dot(n)
  let c = [n.x, n.y, n.z]
  let rows = []
  for i in 0..<3 {
    let row = []
    for j in 0..<3 {
      row.push((if i == j { 1.0 } else { 0.0 }) - 2.0 * c[i] * c[j])
    }
    row.push(k * c[i])
    rows.push(row)
  }
  @geometry.Matrix::from_rows(rows)
}

///|
/// The joints of a part copied to its mirror image `owner`
/// (`part.mirror(mirror_plane)`), mirrored with it.
pub fn JointDict::mirror_to(
  self : JointDict,
  owner : &@topology.AnyShape,
  mirror_plane~ : @geometry.Plane = @geometry.Plane::xy(),
) -> JointDict raise {
  self.transform_to(owner, mirror_matrix(mirror_plane))
}

///|
/// The joints of a part copied to it scaled, `owner`
/// (`part.scale(factor, about)`), scaled with it: about `about`, by
/// default the part's location as build123d's `scale` does.
pub fn JointDict::scale_to(
  self : JointDict,
  owner : &@topology.AnyShape,
  factor : Double,
  about? : @geometry.Vector,
) -> JointDict raise {
  let p = match about {
    Some(p) => p
    None => frame_of(Some(self.owner)).position()
  }
  let t = p.multiply(1.0 - factor)
  self.transform_to(
    owner,
    @geometry.Matrix::from_rows([
      [factor, 0.0, 0.0, t.x],
      [0.0, factor, 0.0, t.y],
      [0.0, 0.0, factor, t.z],
    ]),
  )
}
