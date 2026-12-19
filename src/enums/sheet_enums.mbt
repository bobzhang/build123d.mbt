// Enumerations from build123d/build_enums.py used by sheet metal
// (build_sheet.py, sheet_utils.py, operations_sheet.py).

///|
/// Which surface of the material a sheet's reference shell represents (build123d `SheetSurface`).
#derive(Eq, Hash, Debug)
pub(all) enum SheetSurface {
  Inside
  Outside
  Mid
  Neutral
}

///|
/// Python's repr, `<SheetSurface.MEMBER>`.
pub impl Show for SheetSurface with fn output(self, logger) {
  logger.write_string(
    match self {
      Inside => "<SheetSurface.INSIDE>"
      Outside => "<SheetSurface.OUTSIDE>"
      Mid => "<SheetSurface.MID>"
      Neutral => "<SheetSurface.NEUTRAL>"
    },
  )
}

///|
/// Python's str, `SheetSurface.MEMBER`.
pub fn SheetSurface::name(self : SheetSurface) -> String {
  match self {
    Inside => "SheetSurface.INSIDE"
    Outside => "SheetSurface.OUTSIDE"
    Mid => "SheetSurface.MID"
    Neutral => "SheetSurface.NEUTRAL"
  }
}

///|
/// Where a bend sits relative to its bend line (build123d `BendPosition`): the
/// bend straddles it (CENTER), the inside or outside mould line falls on it
/// (MATERIAL_INSIDE, MATERIAL_OUTSIDE), or the whole bend lies past it
/// (BEND_OUTSIDE).
#derive(Eq, Hash, Debug)
pub(all) enum BendPosition {
  Center
  MaterialInside
  MaterialOutside
  BendOutside
}

///|
/// Python's repr, `<BendPosition.MEMBER>`.
pub impl Show for BendPosition with fn output(self, logger) {
  logger.write_string(
    match self {
      Center => "<BendPosition.CENTER>"
      MaterialInside => "<BendPosition.MATERIAL_INSIDE>"
      MaterialOutside => "<BendPosition.MATERIAL_OUTSIDE>"
      BendOutside => "<BendPosition.BEND_OUTSIDE>"
    },
  )
}

///|
/// Python's str, `BendPosition.MEMBER`.
pub fn BendPosition::name(self : BendPosition) -> String {
  match self {
    Center => "BendPosition.CENTER"
    MaterialInside => "BendPosition.MATERIAL_INSIDE"
    MaterialOutside => "BendPosition.MATERIAL_OUTSIDE"
    BendOutside => "BendPosition.BEND_OUTSIDE"
  }
}

///|
/// The profile of a hem (build123d `HemType`).
#derive(Eq, Hash, Debug)
pub(all) enum HemType {
  Flat
  Open
  Teardrop
  Rolled
}

///|
/// Python's repr, `<HemType.MEMBER>`.
pub impl Show for HemType with fn output(self, logger) {
  logger.write_string(
    match self {
      Flat => "<HemType.FLAT>"
      Open => "<HemType.OPEN>"
      Teardrop => "<HemType.TEARDROP>"
      Rolled => "<HemType.ROLLED>"
    },
  )
}

///|
/// Python's str, `HemType.MEMBER`.
pub fn HemType::name(self : HemType) -> String {
  match self {
    Flat => "HemType.FLAT"
    Open => "HemType.OPEN"
    Teardrop => "HemType.TEARDROP"
    Rolled => "HemType.ROLLED"
  }
}

///|
/// The shape of a corner or bend relief (build123d `ReliefType`).
#derive(Eq, Hash, Debug)
pub(all) enum ReliefType {
  Round
  Square
  Obround
  ConstantWidth
}

///|
/// Python's repr, `<ReliefType.MEMBER>`.
pub impl Show for ReliefType with fn output(self, logger) {
  logger.write_string(
    match self {
      Round => "<ReliefType.ROUND>"
      Square => "<ReliefType.SQUARE>"
      Obround => "<ReliefType.OBROUND>"
      ConstantWidth => "<ReliefType.CONSTANT_WIDTH>"
    },
  )
}

///|
/// Python's str, `ReliefType.MEMBER`.
pub fn ReliefType::name(self : ReliefType) -> String {
  match self {
    Round => "ReliefType.ROUND"
    Square => "ReliefType.SQUARE"
    Obround => "ReliefType.OBROUND"
    ConstantWidth => "ReliefType.CONSTANT_WIDTH"
  }
}

///|
/// Where a flange's length is measured from (build123d `LengthFrom`): the
/// bend's tangent line, or the inner or outer virtual sharp.
#derive(Eq, Hash, Debug)
pub(all) enum LengthFrom {
  Tangent
  InnerSharp
  OuterSharp
}

///|
/// Python's repr, `<LengthFrom.MEMBER>`.
pub impl Show for LengthFrom with fn output(self, logger) {
  logger.write_string(
    match self {
      Tangent => "<LengthFrom.TANGENT>"
      InnerSharp => "<LengthFrom.INNER_SHARP>"
      OuterSharp => "<LengthFrom.OUTER_SHARP>"
    },
  )
}

///|
/// Python's str, `LengthFrom.MEMBER`.
pub fn LengthFrom::name(self : LengthFrom) -> String {
  match self {
    Tangent => "LengthFrom.TANGENT"
    InnerSharp => "LengthFrom.INNER_SHARP"
    OuterSharp => "LengthFrom.OUTER_SHARP"
  }
}
