// Enumerations of build123d/build_enums.py used by text.py and drafting.py.

///|
/// Text font styles (build123d `FontStyle`).
#derive(Eq, Hash)
pub(all) enum FontStyle {
  Regular
  Bold
  Italic
  BoldItalic
}

///|
/// build123d's repr, e.g. `<FontStyle.REGULAR>`.
pub impl Show for FontStyle with output(self, logger) {
  logger.write_string("<" + self.to_str() + ">")
}

///|
/// build123d's `str()`, e.g. `FontStyle.REGULAR`.
pub fn FontStyle::to_str(self : FontStyle) -> String {
  match self {
    Regular => "FontStyle.REGULAR"
    Bold => "FontStyle.BOLD"
    Italic => "FontStyle.ITALIC"
    BoldItalic => "FontStyle.BOLDITALIC"
  }
}

///|
/// Text alignment within its box (build123d `TextAlign`).
#derive(Eq, Hash)
pub(all) enum TextAlign {
  Bottom
  Center
  Left
  Right
  Top
  TopFirstLine
}

///|
/// build123d's repr, e.g. `<TextAlign.BOTTOM>`.
pub impl Show for TextAlign with output(self, logger) {
  logger.write_string("<" + self.to_str() + ">")
}

///|
/// build123d's `str()`, e.g. `TextAlign.BOTTOM`.
pub fn TextAlign::to_str(self : TextAlign) -> String {
  match self {
    Bottom => "TextAlign.BOTTOM"
    Center => "TextAlign.CENTER"
    Left => "TextAlign.LEFT"
    Right => "TextAlign.RIGHT"
    Top => "TextAlign.TOP"
    TopFirstLine => "TextAlign.TOPFIRSTLINE"
  }
}

///|
/// Arrow head shapes (build123d `HeadType`).
#derive(Eq, Hash)
pub(all) enum HeadType {
  Straight
  Curved
  Filleted
}

///|
/// build123d's repr, e.g. `<HeadType.STRAIGHT>`.
pub impl Show for HeadType with output(self, logger) {
  logger.write_string("<" + self.to_str() + ">")
}

///|
/// build123d's `str()`, e.g. `HeadType.STRAIGHT`.
pub fn HeadType::to_str(self : HeadType) -> String {
  match self {
    Straight => "HeadType.STRAIGHT"
    Curved => "HeadType.CURVED"
    Filleted => "HeadType.FILLETED"
  }
}

///|
/// How numbers are shown (build123d `NumberDisplay`).
#derive(Eq, Hash)
pub(all) enum NumberDisplay {
  Decimal
  Fraction
}

///|
/// build123d's repr, e.g. `<NumberDisplay.DECIMAL>`.
pub impl Show for NumberDisplay with output(self, logger) {
  logger.write_string("<" + self.to_str() + ">")
}

///|
/// build123d's `str()`, e.g. `NumberDisplay.DECIMAL`.
pub fn NumberDisplay::to_str(self : NumberDisplay) -> String {
  match self {
    Decimal => "NumberDisplay.DECIMAL"
    Fraction => "NumberDisplay.FRACTION"
  }
}

///|
/// Drawing page sizes (build123d `PageSize`).
#derive(Eq, Hash)
pub(all) enum PageSize {
  A0
  A1
  A2
  A3
  A4
  A5
  A6
  A7
  A8
  A9
  A10
  Letter
  Legal
  Ledger
}

///|
/// build123d's repr, e.g. `<PageSize.A0>`.
pub impl Show for PageSize with output(self, logger) {
  logger.write_string("<" + self.to_str() + ">")
}

///|
/// build123d's `str()`, e.g. `PageSize.A0`.
pub fn PageSize::to_str(self : PageSize) -> String {
  match self {
    A0 => "PageSize.A0"
    A1 => "PageSize.A1"
    A2 => "PageSize.A2"
    A3 => "PageSize.A3"
    A4 => "PageSize.A4"
    A5 => "PageSize.A5"
    A6 => "PageSize.A6"
    A7 => "PageSize.A7"
    A8 => "PageSize.A8"
    A9 => "PageSize.A9"
    A10 => "PageSize.A10"
    Letter => "PageSize.LETTER"
    Legal => "PageSize.LEGAL"
    Ledger => "PageSize.LEDGER"
  }
}

///|
/// Standard units (build123d `Unit`, a name MoonBit reserves); `value` gives
/// build123d's string value.
#derive(Eq, Hash)
pub(all) enum Units {
  MC
  MM
  CM
  M
  IN
  FT
  G
  KG
  LB
}

///|
/// build123d's repr, e.g. `<Unit.MC>`.
pub impl Show for Units with output(self, logger) {
  logger.write_string("<" + self.to_str() + ">")
}

///|
/// build123d's `str()`, e.g. `Unit.MC`.
pub fn Units::to_str(self : Units) -> String {
  match self {
    MC => "Unit.MC"
    MM => "Unit.MM"
    CM => "Unit.CM"
    M => "Unit.M"
    IN => "Unit.IN"
    FT => "Unit.FT"
    G => "Unit.G"
    KG => "Unit.KG"
    LB => "Unit.LB"
  }
}

///|
/// The unit's string value (build123d `Unit.MM.value` is "mm").
pub fn Units::value(self : Units) -> String {
  match self {
    MC => "µm"
    MM => "mm"
    CM => "cm"
    M => "m"
    IN => "in"
    FT => "ft"
    G => "g"
    KG => "kg"
    LB => "lb"
  }
}
