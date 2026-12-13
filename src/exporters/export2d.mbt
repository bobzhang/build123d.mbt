// build123d/exporters.py, the parts the SVG and DXF exporters share: line
// types and their patterns (Export2D), colour indices, the hidden-line
// Drawing, and the edge data both exporters read.

///|
/// Line types (build123d `LineType`): the ANSI types by name and the ISO
/// types by their AutoCAD name.
#derive(Eq, Hash)
pub(all) enum LineType {
  Continuous
  Border
  Border2
  BorderX2
  Center
  Center2
  CenterX2
  DashDot
  DashDot2
  DashDotX2
  Dashed
  Dashed2
  DashedX2
  Divide
  Divide2
  DivideX2
  Dot
  Dot2
  DotX2
  Hidden
  Hidden2
  HiddenX2
  Phantom
  Phantom2
  PhantomX2
  IsoDash
  IsoDashSpace
  IsoLongDashDot
  IsoLongDashDoubleDot
  IsoLongDashTripleDot
  IsoDot
  IsoLongDashShortDash
  IsoLongDashDoubleShortDash
  IsoDashDot
  IsoDoubleDashDot
  IsoDashDoubleDot
  IsoDoubleDashDoubleDot
  IsoDashTripleDot
  IsoDoubleDashTripleDot
}

///|
/// The line type's value: its DXF name ("HIDDEN", "ACAD_ISO02W100").
pub fn LineType::value(self : LineType) -> String {
  match self {
    Continuous => "CONTINUOUS"
    Border => "BORDER"
    Border2 => "BORDER2"
    BorderX2 => "BORDERX2"
    Center => "CENTER"
    Center2 => "CENTER2"
    CenterX2 => "CENTERX2"
    DashDot => "DASHDOT"
    DashDot2 => "DASHDOT2"
    DashDotX2 => "DASHDOTX2"
    Dashed => "DASHED"
    Dashed2 => "DASHED2"
    DashedX2 => "DASHEDX2"
    Divide => "DIVIDE"
    Divide2 => "DIVIDE2"
    DivideX2 => "DIVIDEX2"
    Dot => "DOT"
    Dot2 => "DOT2"
    DotX2 => "DOTX2"
    Hidden => "HIDDEN"
    Hidden2 => "HIDDEN2"
    HiddenX2 => "HIDDENX2"
    Phantom => "PHANTOM"
    Phantom2 => "PHANTOM2"
    PhantomX2 => "PHANTOMX2"
    IsoDash => "ACAD_ISO02W100"
    IsoDashSpace => "ACAD_ISO03W100"
    IsoLongDashDot => "ACAD_ISO04W100"
    IsoLongDashDoubleDot => "ACAD_ISO05W100"
    IsoLongDashTripleDot => "ACAD_ISO06W100"
    IsoDot => "ACAD_ISO07W100"
    IsoLongDashShortDash => "ACAD_ISO08W100"
    IsoLongDashDoubleShortDash => "ACAD_ISO09W100"
    IsoDashDot => "ACAD_ISO10W100"
    IsoDoubleDashDot => "ACAD_ISO11W100"
    IsoDashDoubleDot => "ACAD_ISO12W100"
    IsoDoubleDashDoubleDot => "ACAD_ISO13W100"
    IsoDashTripleDot => "ACAD_ISO14W100"
    IsoDoubleDashTripleDot => "ACAD_ISO15W100"
  }
}

///|
pub impl Show for LineType with output(self, logger) {
  logger.write_string("<LineType.\{self.value()}>")
}

///|
/// The legacy AutoCAD colour indices (build123d `ColorIndex`).
#derive(Eq, Hash, Show)
pub(all) enum ColorIndex {
  Red
  Yellow
  Green
  Cyan
  Blue
  Magenta
  Black
  Gray
  LightGray
}

///|
pub fn ColorIndex::value(self : ColorIndex) -> Int {
  match self {
    Red => 1
    Yellow => 2
    Green => 3
    Cyan => 4
    Blue => 5
    Magenta => 6
    Black => 7
    Gray => 8
    LightGray => 9
  }
}

///|
/// Dot widths of line type patterns, in tenths of an inch (build123d
/// `DotLength`).
pub(all) enum DotLength {
  TrueDot
  InkscapeCompat
  QcadImperial
}

///|
pub fn DotLength::value(self : DotLength) -> Double {
  match self {
    TrueDot => 0.0
    InkscapeCompat => 0.01
    QcadImperial => 0.2
  }
}

///|
/// Python's sum() of floats, left to right from 0.
fn py_sum(values : Array[Double]) -> Double {
  let mut s = 0.0
  for x in values {
    s = s + x
  }
  s
}

///|
/// An ANSI line pattern (inches) for DXF: tenths of an inch, total length
/// first (build123d `ansi_pattern`).
pub fn ansi_pattern(args : Array[Double]) -> Array[Double] {
  let total = py_sum(args.map(x => x.abs()))
  [total, ..args].map(l => l * 10.0)
}

///|
/// An ISO line pattern (millimetres) for DXF: tenths of an inch, total length
/// first (build123d `iso_pattern`).
pub fn iso_pattern(args : Array[Double]) -> Array[Double] {
  let total = py_sum(args.map(x => x.abs()))
  [total, ..args].map(l => l / 2.54)
}

///|
/// build123d `Export2D.LINETYPE_DEFS`: description and pattern.
pub fn LineType::definition(self : LineType) -> (String, Array[Double]) {
  match self {
    Continuous => ("Solid", [0.0])
    Border =>
      (
        "Border __ __ . __ __ . __ __ . __ __ . __ __ .",
        ansi_pattern([0.5, -0.25, 0.5, -0.25, 0, -0.25]),
      )
    Border2 =>
      (
        "Border (.5x) __.__.__.__.__.__.__.__.__.__.__.",
        ansi_pattern([0.25, -0.125, 0.25, -0.125, 0, -0.125]),
      )
    BorderX2 =>
      (
        "Border (2x) ____  ____  .  ____  ____  .  ___",
        ansi_pattern([1.0, -0.5, 1.0, -0.5, 0, -0.5]),
      )
    Center =>
      (
        "Center ____ _ ____ _ ____ _ ____ _ ____ _ ____",
        ansi_pattern([1.25, -0.25, 0.25, -0.25]),
      )
    Center2 =>
      (
        "Center (.5x) ___ _ ___ _ ___ _ ___ _ ___ _ ___",
        ansi_pattern([0.75, -0.125, 0.125, -0.125]),
      )
    CenterX2 =>
      (
        "Center (2x) ________  __  ________  __  _____",
        ansi_pattern([2.5, -0.5, 0.5, -0.5]),
      )
    DashDot =>
      (
        "Dash dot __ . __ . __ . __ . __ . __ . __ . __",
        ansi_pattern([0.5, -0.25, 0, -0.25]),
      )
    DashDot2 =>
      (
        "Dash dot (.5x) _._._._._._._._._._._._._._._.",
        ansi_pattern([0.25, -0.125, 0, -0.125]),
      )
    DashDotX2 =>
      (
        "Dash dot (2x) ____  .  ____  .  ____  .  ___",
        ansi_pattern([1.0, -0.5, 0, -0.5]),
      )
    Dashed =>
      (
        "Dashed __ __ __ __ __ __ __ __ __ __ __ __ __ _",
        ansi_pattern([0.5, -0.25]),
      )
    Dashed2 =>
      (
        "Dashed (.5x) _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ ",
        ansi_pattern([0.25, -0.125]),
      )
    DashedX2 =>
      (
        "Dashed (2x) ____  ____  ____  ____  ____  ___",
        ansi_pattern([1.0, -0.5]),
      )
    Divide =>
      (
        "Divide ____ . . ____ . . ____ . . ____ . . ____",
        ansi_pattern([0.5, -0.25, 0, -0.25, 0, -0.25]),
      )
    Divide2 =>
      (
        "Divide (.5x) __..__..__..__..__..__..__..__.._",
        ansi_pattern([0.25, -0.125, 0, -0.125, 0, -0.125]),
      )
    DivideX2 =>
      (
        "Divide (2x) ________  .  .  ________  .  .  _",
        ansi_pattern([1.0, -0.5, 0, -0.5, 0, -0.5]),
      )
    Dot =>
      (
        "Dot . . . . . . . . . . . . . . . . . . . . . . . .",
        ansi_pattern([0, -0.25]),
      )
    Dot2 =>
      (
        "Dot (.5x) ........................................",
        ansi_pattern([0, -0.125]),
      )
    DotX2 =>
      (
        "Dot (2x) .  .  .  .  .  .  .  .  .  .  .  .  .  .",
        ansi_pattern([0, -0.5]),
      )
    Hidden =>
      (
        "Hidden __ __ __ __ __ __ __ __ __ __ __ __ __ __",
        ansi_pattern([0.25, -0.125]),
      )
    Hidden2 =>
      (
        "Hidden (.5x) _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ ",
        ansi_pattern([0.125, -0.0625]),
      )
    HiddenX2 =>
      (
        "Hidden (2x) ____ ____ ____ ____ ____ ____ ____ ",
        ansi_pattern([0.5, -0.25]),
      )
    Phantom =>
      (
        "Phantom ______  __  __  ______  __  __  ______ ",
        ansi_pattern([1.25, -0.25, 0.25, -0.25, 0.25, -0.25]),
      )
    Phantom2 =>
      (
        "Phantom (.5x) ___ _ _ ___ _ _ ___ _ _ ___ _ _",
        ansi_pattern([0.625, -0.125, 0.125, -0.125, 0.125, -0.125]),
      )
    PhantomX2 =>
      (
        "Phantom (2x) ____________    ____    ____   _",
        ansi_pattern([2.5, -0.5, 0.5, -0.5, 0.5, -0.5]),
      )
    IsoDash =>
      (
        "ISO dash __ __ __ __ __ __ __ __ __ __ __ __ __",
        iso_pattern([12, -3]),
      )
    IsoDashSpace =>
      (
        "ISO dash space __    __    __    __    __    __",
        iso_pattern([12, -18]),
      )
    IsoLongDashDot =>
      (
        "ISO long-dash dot ____ . ____ . ____ . ____ . _",
        iso_pattern([24, -3, 0, -3]),
      )
    IsoLongDashDoubleDot =>
      (
        "ISO long-dash double-dot ____ .. ____ .. ____ . ",
        iso_pattern([24, -3, 0, -3, 0, -3]),
      )
    IsoLongDashTripleDot =>
      (
        "ISO long-dash triple-dot ____ ... ____ ... ____",
        iso_pattern([24, -3, 0, -3, 0, -3, 0, -3]),
      )
    IsoDot =>
      (
        "ISO dot . . . . . . . . . . . . . . . . . . . . ",
        iso_pattern([0, -3]),
      )
    IsoLongDashShortDash =>
      (
        "ISO long-dash short-dash ____ __ ____ __ ____ _",
        iso_pattern([24, -3, 6, -3]),
      )
    IsoLongDashDoubleShortDash =>
      (
        "ISO long-dash double-short-dash ____ __ __ ____",
        iso_pattern([24, -3, 6, -3, 6, -3]),
      )
    IsoDashDot =>
      (
        "ISO dash dot __ . __ . __ . __ . __ . __ . __ . ",
        iso_pattern([12, -3, 0, -3]),
      )
    IsoDoubleDashDot =>
      (
        "ISO double-dash dot __ __ . __ __ . __ __ . __ _",
        iso_pattern([12, -3, 12, -3, 0, -3]),
      )
    IsoDashDoubleDot =>
      (
        "ISO dash double-dot __ . . __ . . __ . . __ . . ",
        iso_pattern([12, -3, 0, -3, 0, -3]),
      )
    IsoDoubleDashDoubleDot =>
      (
        "ISO double-dash double-dot __ __ . . __ __ . . _",
        iso_pattern([12, -3, 12, -3, 0, -3, 0, -3]),
      )
    IsoDashTripleDot =>
      (
        "ISO dash triple-dot __ . . . __ . . . __ . . . _",
        iso_pattern([12, -3, 0, -3, 0, -3, 0, -3]),
      )
    IsoDoubleDashTripleDot =>
      (
        "ISO double-dash triple-dot __ __ . . . __ __ . .",
        iso_pattern([12, -3, 12, -3, 0, -3, 0, -3, 0, -3]),
      )
  }
}

///|
/// build123d `Export2D.LTYPE_SCALE`: line type units (1/10 inch) per unit.
fn ltype_scale(unit : @enums.MeasureUnit) -> Double? {
  match unit {
    IN => Some(0.1)
    FT => Some(0.1 / 12.0)
    MM => Some(2.54)
    CM => Some(0.254)
    M => Some(0.00254)
    _ => None
  }
}

///|
/// The multiplicative factor from one length unit to another (build123d
/// `unit_conversion_scale`).
pub fn unit_conversion_scale(
  from_unit : @enums.MeasureUnit,
  to_unit : @enums.MeasureUnit,
) -> Double raise {
  match (to_unit.units_per_meter(), from_unit.units_per_meter()) {
    (Some(t), Some(f)) => t / f
    _ => raise value_error("not a length unit")
  }
}

///|
/// The default line weight of the 2D exporters, in millimetres.
pub let default_line_weight : Double = 0.09

// ---------------------------------------------------------------------------
// Edge data (tp_edge_export_data)

///|
priv struct EdgeData {
  kind : Int // GeomAbs_CurveType: 0 line, 1 circle, 2 ellipse, else spline
  reversed : Bool
  length : Double
  closed : Bool // the curve's IsClosed
  first : Double
  last : Double
  start : @geometry.Vector // Value(first)
  end : @geometry.Vector // Value(last)
  middle : @geometry.Vector
  center : @geometry.Vector
  x_dir : @geometry.Vector
  z_dir : @geometry.Vector
  major : Double
  minor : Double
  extra : Array[Double]
}

///|
fn edge_data(edge : @topology.Edge, mode : Int) -> EdgeData raise {
  let d = edge.io_export_data(mode)
  let vec = fn(i : Int) { @geometry.Vector::new(d[i], d[i + 1], d[i + 2]) }
  {
    kind: d[0].to_int(),
    reversed: d[1] != 0.0,
    length: d[2],
    closed: d[3] != 0.0,
    first: d[4],
    last: d[5],
    start: vec(6),
    end: vec(9),
    middle: vec(12),
    center: vec(15),
    x_dir: vec(18),
    z_dir: vec(21),
    major: d[24],
    minor: d[25],
    extra: d[26:].to_owned(),
  }
}

///|
/// gp_Dir(1, 0, 0).AngleWithRef(dir, gp_Dir(0, 0, 1)), as OCCT computes it.
fn angle_from_x(dir : @geometry.Vector) -> Double {
  let x = @geometry.Vector::new(1, 0, 0)
  let cross = x.cross(dir)
  let cosine = x.dot(dir)
  let sine = cross.length()
  let angle = if cosine > -0.70710678118655 && cosine < 0.70710678118655 {
    @math.acos(cosine)
  } else if cosine < 0.0 {
    @math.PI - @math.asin(sine)
  } else {
    @math.asin(sine)
  }
  if cross.z >= 0.0 {
    angle
  } else {
    -angle
  }
}

///|
/// Python's math.degrees.
fn degrees(x : Double) -> Double {
  x * (180.0 / @math.PI)
}

// ---------------------------------------------------------------------------
// Drawing

///|
/// A hidden-line drawing of a shape (build123d `Drawing`): its visible and
/// hidden edges as seen from `look_from` (a direction), centred on
/// `look_at` (default: the shape's centre), `look_up` towards the top.
pub struct Drawing {
  visible_lines : @topology.Compound
  hidden_lines : @topology.Compound
}

///|
pub fn Drawing::new(
  shape : &@topology.AnyShape,
  look_at? : @geometry.Vector,
  look_from? : @geometry.Vector = @geometry.Vector::new(1, -1, 1),
  look_up? : @geometry.Vector = @geometry.Vector::new(0, 0, 1),
  with_hidden? : Bool = true,
  focus? : Double,
) -> Drawing raise {
  let shape = @topology.Shape::from_any(shape)
  let origin = match look_at {
    Some(p) => p
    None => shape.center()
  }
  let params = [
    look_from.x,
    look_from.y,
    look_from.z,
    origin.x,
    origin.y,
    origin.z,
    look_up.x,
    look_up.y,
    look_up.z,
    focus.unwrap_or(0.0),
    if with_hidden {
      1.0
    } else {
      0.0
    },
  ]
  let (visible, hidden) = @topology.io_hlr(shape, params, 0)
  {
    visible_lines: @topology.Compound::new(visible.map(e => (e : &@topology.AnyShape))),
    hidden_lines: @topology.Compound::new(hidden.map(e => (e : &@topology.AnyShape))),
  }
}
