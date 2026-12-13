// Enumerations from build123d/build_enums.py used by the importers and
// exporters (and the unit constants of build_constants.py).

///|
/// Standard units (build123d `Unit`; `Unit` is a MoonBit built-in type):
/// lengths and masses.
#derive(Eq, Hash)
pub(all) enum MeasureUnit {
  MC // micrometre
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
pub impl Show for MeasureUnit with fn output(self, logger) {
  logger.write_string("<Unit.\{self.name()}>")
}

///|
/// The member name, as Python's `Unit.MM.name`.
pub fn MeasureUnit::name(self : MeasureUnit) -> String {
  match self {
    MC => "MC"
    MM => "MM"
    CM => "CM"
    M => "M"
    IN => "IN"
    FT => "FT"
    G => "G"
    KG => "KG"
    LB => "LB"
  }
}

///|
/// build123d's `str()`, e.g. `Unit.MC`.
pub fn MeasureUnit::to_str(self : MeasureUnit) -> String {
  "Unit.\{self.name()}"
}

///|
/// The member value, as Python's `Unit.MM.value` ("mm").
pub fn MeasureUnit::value(self : MeasureUnit) -> String {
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

///|
/// All members in definition order.
pub fn MeasureUnit::all() -> Array[MeasureUnit] {
  [MC, MM, CM, M, IN, FT, G, KG, LB]
}

///|
/// build123d's `UNITS_PER_METER`: how many of this length unit make a metre
/// (`None` for mass units).
pub fn MeasureUnit::units_per_meter(self : MeasureUnit) -> Double? {
  match self {
    IN => Some(1000.0 / 25.4)
    FT => Some(1000.0 / (12.0 * 25.4))
    MC => Some(1000.0 / 0.001)
    MM => Some(1000.0)
    CM => Some(1000.0 / 10.0)
    M => Some(1.0)
    _ => None
  }
}

///|
/// The size of this length unit in millimetres (build123d's constants `MC`,
/// `MM`, `CM`, `M`, `IN`, `FT`); `None` for mass units.
pub fn MeasureUnit::in_mm(self : MeasureUnit) -> Double? {
  match self {
    MC => Some(0.001)
    MM => Some(1.0)
    CM => Some(10.0)
    M => Some(1000.0)
    IN => Some(25.4)
    FT => Some(12.0 * 25.4)
    _ => None
  }
}

///|
/// Geometric precision written to a STEP file (build123d `PrecisionMode`).
#derive(Eq, Hash)
pub(all) enum PrecisionMode {
  Least
  Average
  Greatest
  Session
}

///|
/// OpenCascade's `write.precision.mode` value.
pub fn PrecisionMode::value(self : PrecisionMode) -> Int32 {
  match self {
    Least => -1
    Average => 0
    Greatest => 1
    Session => 2
  }
}

///|
pub impl Show for PrecisionMode with fn output(self, logger) {
  logger.write_string(
    match self {
      Least => "<PrecisionMode.LEAST>"
      Average => "<PrecisionMode.AVERAGE>"
      Greatest => "<PrecisionMode.GREATEST>"
      Session => "<PrecisionMode.SESSION>"
    },
  )
}

///|
/// 3MF mesh types, typically for 3D printing (build123d `MeshType`).
#derive(Eq, Hash)
pub(all) enum MeshType {
  Other
  Model
  Support
  SolidSupport
}

///|
pub impl Show for MeshType with fn output(self, logger) {
  logger.write_string("<MeshType.\{self.name()}>")
}

///|
/// The member name, as Python's `MeshType.MODEL.name`.
pub fn MeshType::name(self : MeshType) -> String {
  match self {
    Other => "OTHER"
    Model => "MODEL"
    Support => "SUPPORT"
    SolidSupport => "SOLIDSUPPORT"
  }
}
