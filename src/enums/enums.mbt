// Enumerations from build123d/build_enums.py that geometry.py needs. The rest
// of build_enums.py will join them when the modules that use them are ported.

///|
/// Align an object about an axis (build123d `Align`). Python's `Align.NONE`
/// is `NoAlign` here, to keep it distinct from `Option::None`.
#derive(Eq, Hash)
pub(all) enum Align {
  Min
  Center
  Max
  NoAlign
}

///|
pub impl Show for Align with fn output(self, logger) {
  logger.write_string(
    match self {
      Min => "<Align.MIN>"
      Center => "<Align.CENTER>"
      Max => "<Align.MAX>"
      NoAlign => "<Align.NONE>"
    },
  )
}

///|
/// Order of the three elementary rotations in an Euler-angle rotation.
/// build123d splits these into `Intrinsic.XYZ` ... and `Extrinsic.XYZ` ...;
/// here they are one enum, `IntrinsicXYZ` ... `ExtrinsicZYZ`. Intrinsic
/// rotations turn about the moving axes, extrinsic about the fixed ones.
#derive(Eq, Hash)
pub(all) enum RotationOrder {
  IntrinsicXYZ
  IntrinsicXZY
  IntrinsicYZX
  IntrinsicYXZ
  IntrinsicZXY
  IntrinsicZYX
  IntrinsicXYX
  IntrinsicXZX
  IntrinsicYZY
  IntrinsicYXY
  IntrinsicZXZ
  IntrinsicZYZ
  ExtrinsicXYZ
  ExtrinsicXZY
  ExtrinsicYZX
  ExtrinsicYXZ
  ExtrinsicZXY
  ExtrinsicZYX
  ExtrinsicXYX
  ExtrinsicXZX
  ExtrinsicYZY
  ExtrinsicYXY
  ExtrinsicZXZ
  ExtrinsicZYZ
}

///|
let rotation_orders : FixedArray[RotationOrder] = [
  IntrinsicXYZ,
  IntrinsicXZY,
  IntrinsicYZX,
  IntrinsicYXZ,
  IntrinsicZXY,
  IntrinsicZYX,
  IntrinsicXYX,
  IntrinsicXZX,
  IntrinsicYZY,
  IntrinsicYXY,
  IntrinsicZXZ,
  IntrinsicZYZ,
  ExtrinsicXYZ,
  ExtrinsicXZY,
  ExtrinsicYZX,
  ExtrinsicYXZ,
  ExtrinsicZXY,
  ExtrinsicZYX,
  ExtrinsicXYX,
  ExtrinsicXZX,
  ExtrinsicYZY,
  ExtrinsicYXY,
  ExtrinsicZXZ,
  ExtrinsicZYZ,
]

///|
/// Position of this order in declaration order (0 = IntrinsicXYZ).
pub fn RotationOrder::index(self : RotationOrder) -> Int32 {
  for i in 0..<rotation_orders.length() {
    if rotation_orders[i] == self {
      return i
    }
  }
  abort("unreachable")
}

///|
/// The order at position `i` (0..=23) of declaration order, the inverse of
/// `index`; aborts for any other `i`.
pub fn RotationOrder::from_index(i : Int32) -> RotationOrder {
  rotation_orders[i]
}

///|
pub fn RotationOrder::is_intrinsic(self : RotationOrder) -> Bool {
  self.index() < 12
}

///|
pub impl Show for RotationOrder with fn output(self, logger) {
  let names = [
    "XYZ", "XZY", "YZX", "YXZ", "ZXY", "ZYX", "XYX", "XZX", "YZY", "YXY", "ZXZ",
    "ZYZ",
  ]
  let i = self.index()
  let kind = if i < 12 { "Intrinsic" } else { "Extrinsic" }
  logger.write_string("<\{kind}.\{names[i % 12]}>")
}

///|
/// Which centre of a shape to compute (build123d `CenterOf`).
#derive(Eq, Hash)
pub(all) enum CenterOf {
  Geometry
  Mass
  BoundingBox
}

///|
pub impl Show for CenterOf with fn output(self, logger) {
  logger.write_string(
    match self {
      Geometry => "<CenterOf.GEOMETRY>"
      Mass => "<CenterOf.MASS>"
      BoundingBox => "<CenterOf.BOUNDING_BOX>"
    },
  )
}

///|
/// The kind of curve or surface under an edge or face (build123d
/// `GeomType`), in build123d's declaration order.
#derive(Eq, Hash, Compare)
pub(all) enum GeomType {
  Plane
  Cylinder
  Cone
  Sphere
  Torus
  Bezier
  BSpline
  Revolution
  Extrusion
  Offset
  Line
  Circle
  Ellipse
  Hyperbola
  Parabola
  Other
}

///|
pub impl Show for GeomType with fn output(self, logger) {
  let name = match self {
    Plane => "PLANE"
    Cylinder => "CYLINDER"
    Cone => "CONE"
    Sphere => "SPHERE"
    Torus => "TORUS"
    Bezier => "BEZIER"
    BSpline => "BSPLINE"
    Revolution => "REVOLUTION"
    Extrusion => "EXTRUSION"
    Offset => "OFFSET"
    Line => "LINE"
    Circle => "CIRCLE"
    Ellipse => "ELLIPSE"
    Hyperbola => "HYPERBOLA"
    Parabola => "PARABOLA"
    Other => "OTHER"
  }
  logger.write_string("<GeomType.\{name}>")
}

///|
/// How a position along a curve is given (build123d `PositionMode`):
/// as a fraction of its length (`Parameter`) or as a distance (`Length`).
#derive(Eq, Hash)
pub(all) enum PositionMode {
  Length
  Parameter
}

///|
pub impl Show for PositionMode with fn output(self, logger) {
  logger.write_string(
    match self {
      Length => "<PositionMode.LENGTH>"
      Parameter => "<PositionMode.PARAMETER>"
    },
  )
}

///|
/// The direction an arc runs (build123d `AngularDirection`).
#derive(Eq, Hash)
pub(all) enum AngularDirection {
  Clockwise
  CounterClockwise
}

///|
pub impl Show for AngularDirection with fn output(self, logger) {
  logger.write_string(
    match self {
      Clockwise => "<AngularDirection.CLOCKWISE>"
      CounterClockwise => "<AngularDirection.COUNTER_CLOCKWISE>"
    },
  )
}

///|
/// How a sweep carries its section along the path (build123d `SweepFrame`):
/// `Corrected` with the least twist, `Fixed` without turning it, `Frenet`
/// following the path's curvature.
#derive(Eq, Hash)
pub(all) enum SweepFrame {
  Corrected
  Fixed
  Frenet
}

///|
pub impl Show for SweepFrame with fn output(self, logger) {
  logger.write_string(
    match self {
      Corrected => "<SweepFrame.CORRECTED>"
      Fixed => "<SweepFrame.FIXED>"
      Frenet => "<SweepFrame.FRENET>"
    },
  )
}

///|
/// How a sweep turns a corner of its path (build123d `Transition`).
#derive(Eq, Hash)
pub(all) enum Transition {
  Right
  Round
  Transformed
}

///|
pub impl Show for Transition with fn output(self, logger) {
  logger.write_string(
    match self {
      Right => "<Transition.RIGHT>"
      Round => "<Transition.ROUND>"
      Transformed => "<Transition.TRANSFORMED>"
    },
  )
}

///|
/// Which parts of a split to keep (build123d `Keep`).
#derive(Eq, Hash)
pub(all) enum Keep {
  All
  Bottom
  Both
  Inside
  Outside
  Top
}

///|
pub impl Show for Keep with fn output(self, logger) {
  logger.write_string(
    match self {
      All => "<Keep.ALL>"
      Bottom => "<Keep.BOTTOM>"
      Both => "<Keep.BOTH>"
      Inside => "<Keep.INSIDE>"
      Outside => "<Keep.OUTSIDE>"
      Top => "<Keep.TOP>"
    },
  )
}

///|
/// The corners of an offset outline (build123d `Kind`).
#derive(Eq, Hash)
pub(all) enum Kind {
  Arc
  Intersection
  Tangent
}

///|
pub impl Show for Kind with fn output(self, logger) {
  logger.write_string(
    match self {
      Arc => "<Kind.ARC>"
      Intersection => "<Kind.INTERSECTION>"
      Tangent => "<Kind.TANGENT>"
    },
  )
}

///|
/// Which side of a curve to work on (build123d `Side`).
#derive(Eq, Hash)
pub(all) enum Side {
  Left
  Right
  Both
}

///|
pub impl Show for Side with fn output(self, logger) {
  logger.write_string(
    match self {
      Left => "<Side.LEFT>"
      Right => "<Side.RIGHT>"
      Both => "<Side.BOTH>"
    },
  )
}

///|
/// The moving frame used to place locations along a curve (build123d
/// `FrameMethod`).
#derive(Eq, Hash)
pub(all) enum FrameMethod {
  Frenet
  Corrected
  Continuous
}

///|
pub impl Show for FrameMethod with fn output(self, logger) {
  logger.write_string(
    match self {
      Frenet => "<FrameMethod.FRENET>"
      Corrected => "<FrameMethod.CORRECTED>"
      Continuous => "<FrameMethod.CONTINUOUS>"
    },
  )
}

///|
/// Which of the surfaces a projection meets to keep (build123d `Hit`).
#derive(Eq, Hash)
pub(all) enum Hit {
  All
  Nearest
  Farthest
  Visible
}

///|
pub impl Show for Hit with fn output(self, logger) {
  logger.write_string(
    match self {
      All => "<Hit.ALL>"
      Nearest => "<Hit.NEAREST>"
      Farthest => "<Hit.FARTHEST>"
      Visible => "<Hit.VISIBLE>"
    },
  )
}

///|
/// How smoothly geometry joins (build123d `ContinuityLevel`): C0 position,
/// C1 tangent, C2 curvature.
#derive(Eq, Hash)
pub(all) enum ContinuityLevel {
  C0
  C1
  C2
}

///|
pub impl Show for ContinuityLevel with fn output(self, logger) {
  logger.write_string(
    match self {
      C0 => "<ContinuityLevel.C0>"
      C1 => "<ContinuityLevel.C1>"
      C2 => "<ContinuityLevel.C2>"
    },
  )
}

///|
/// Where an extrusion stops on a target (build123d `Until`).
#derive(Eq, Hash)
pub(all) enum Until {
  Next
  Last
  Previous
  First
}

///|
pub impl Show for Until with fn output(self, logger) {
  logger.write_string(
    match self {
      Next => "<Until.NEXT>"
      Last => "<Until.LAST>"
      Previous => "<Until.PREVIOUS>"
      First => "<Until.FIRST>"
    },
  )
}

///|
/// How the shape an element was selected from sits around it (build123d
/// `Convexity`).
#derive(Eq, Hash, Debug)
pub(all) enum Convexity {
  Convex
  Concave
  Smooth
  Saddle
}

///|
pub impl Show for Convexity with fn output(self, logger) {
  logger.write_string(
    match self {
      Convex => "<Convexity.CONVEX>"
      Concave => "<Convexity.CONCAVE>"
      Smooth => "<Convexity.SMOOTH>"
      Saddle => "<Convexity.SADDLE>"
    },
  )
}
