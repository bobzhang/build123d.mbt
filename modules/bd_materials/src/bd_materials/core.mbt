// bd_materials/core.py: the shared range primitives, the property-unit
// table and the material record.
//
// A material property is a min-max `Range`, or None (value missing / not yet
// filled) or `not_suitable()` (`Range(nan, nan)`: the property does not apply
// to this material). `density` is the one single-valued property.
//
// Python has one dataclass per category (MetalMaterial, PlasticMaterial, ...)
// over shared bases (SolidMaterial, PolymerMaterial, ArealMaterial). Here one
// `Material` record carries every property field; the fields a category has
// are listed by `Category::fields` (in the dataclass's field order), and the
// others are always None. `Material::repr` and `Material::to_string` print
// only the category's own fields, as the dataclasses do.

///|
/// The errors bd_materials raises: Python's ValueError and TypeError.
#derive(Debug)
pub(all) suberror MaterialError {
  ValueError(String)
  TypeError(String)
}

///|
pub impl Show for MaterialError with fn output(self, logger) {
  match self {
    ValueError(msg) => logger.write_string("ValueError: " + msg)
    TypeError(msg) => logger.write_string("TypeError: " + msg)
  }
}

///|
/// A closed [min, max] band of typical values for one property.
#derive(Debug)
pub(all) struct Range {
  min : Double
  max : Double
}

///|
/// `Range(min, max)`; an inverted band (`min` greater than `max`) is refused.
pub fn Range::new(min : Double, max : Double) -> Range raise MaterialError {
  if min > max {
    raise ValueError("Range min \{py_num(min)} > max \{py_num(max)}")
  }
  { min, max, }
}

///|
/// `Range(v, v)`: an exact value.
pub fn Range::exact(v : Double) -> Range {
  { min: v, max: v, }
}

///|
/// Sample the band at a fractional position: 0 -> `min`, 1 -> `max` (values
/// outside [0, 1] extrapolate).
pub fn Range::value_at(self : Range, r : Double) -> Double {
  self.min + r * (self.max - self.min)
}

///|
/// Whether this is the NOT_SUITABLE sentinel (`Range(nan, nan)`).
pub fn Range::is_not_suitable(self : Range) -> Bool {
  self.min.is_nan()
}

///|
/// Python's repr: `Range(min=540, max=600)`.
pub fn Range::repr(self : Range) -> String {
  "Range(min=\{py_num(self.min)}, max=\{py_num(self.max)})"
}

///|
pub impl Show for Range with fn output(self, logger) {
  logger.write_string(self.repr())
}

///|
/// Equal bands (NOT_SUITABLE equals itself, unlike nan).
pub impl Eq for Range with fn equal(self, other) {
  (self.min == other.min || (self.min.is_nan() && other.min.is_nan())) &&
  (self.max == other.max || (self.max.is_nan() && other.max.is_nan()))
}

///|
let not_suitable_range : Range = {
  min: @double.not_a_number,
  max: @double.not_a_number,
}

///|
/// The sentinel for a property that does not apply to this material
/// (Python's `NOT_SUITABLE = Range(nan, nan)`); always the same object.
pub fn not_suitable() -> Range {
  not_suitable_range
}

///|
/// A number as Python prints it: an integral value as an int (the catalog
/// writes those as ints), anything else as a float repr.
fn py_num(x : Double) -> String {
  if x.is_nan() || x.is_inf() {
    return py_repr(x)
  }
  if x == x.floor() && x.abs() < 1.0e16 {
    return x.to_int64().to_string()
  }
  py_repr(x)
}

// ---------------------------------------------------------------------------
// Property units

///|
/// The mechanical property units, in display order (Python's
/// MECHANICAL_PROPERTY_UNITS). `hardness`'s unit is per material (its
/// `hardness_scale`).
pub let mechanical_property_units : Array[(String, String)] = [
  ("areal_density", "g/m²"),
  ("compressive_strength_parallel", "MPa"),
  ("density", "kg/m³"),
  ("elongation_at_break", "%"),
  ("hardness", "per hardness_scale"),
  ("janka_hardness", "N"),
  ("modulus_of_elasticity", "GPa"),
  ("modulus_of_rupture", "MPa"),
  ("poisson_ratio", ""),
  ("shear_modulus", "GPa"),
  ("shear_strength", "MPa"),
  ("tensile_strength", "MPa"),
  ("thickness", "mm"),
  ("yield_strength", "MPa"),
]

///|
/// The thermal property units, in display order (THERMAL_PROPERTY_UNITS).
pub let thermal_property_units : Array[(String, String)] = [
  ("glass_transition_temperature", "°C"),
  ("heat_deflection_temperature", "°C"),
  ("max_service_temp", "°C"),
  ("melting_temperature", "°C"),
  ("specific_heat_capacity", "J/(kg·K)"),
  ("thermal_conductivity", "W/(m·K)"),
  ("thermal_expansion", "1/K"),
]

///|
/// The unit of a property (Python's flat PROPERTY_UNITS lookup).
pub fn property_unit(name : String) -> String? {
  for entry in mechanical_property_units {
    if entry.0 == name {
      return Some(entry.1)
    }
  }
  for entry in thermal_property_units {
    if entry.0 == name {
      return Some(entry.1)
    }
  }
  None
}

// ---------------------------------------------------------------------------
// The category taxonomy

///|
/// The material class (Python's `Category` literal / each dataclass's
/// `category` ClassVar). `Generic` is the abstract-base default.
#derive(Eq, Hash, Debug)
pub(all) enum Category {
  Generic
  Metal
  Plastic
  Resin
  Wood
  Glass
  Paper
  Textile
}

///|
/// The category's name, as Python spells it ("metal").
pub fn Category::name(self : Category) -> String {
  match self {
    Generic => "generic"
    Metal => "metal"
    Plastic => "plastic"
    Resin => "resin"
    Wood => "wood"
    Glass => "glass"
    Paper => "paper"
    Textile => "textile"
  }
}

///|
pub impl Show for Category with fn output(self, logger) {
  logger.write_string(self.name())
}

///|
/// Every category (Python's ALLOWED_CATEGORIES).
pub fn Category::all() -> Array[Category] {
  [Generic, Metal, Plastic, Resin, Wood, Glass, Paper, Textile]
}

///|
/// The dataclass name of the category's material class.
pub fn Category::class_name(self : Category) -> String {
  match self {
    Generic => "RangeMaterial"
    Metal => "MetalMaterial"
    Plastic => "PlasticMaterial"
    Resin => "ResinMaterial"
    Wood => "WoodMaterial"
    Glass => "GlassMaterial"
    Paper => "PaperMaterial"
    Textile => "TextileMaterial"
  }
}

///|
/// The fields of the category's dataclass, in declaration order (identity
/// fields `name`, `density`, `family`, `transparent` first).
pub fn Category::fields(self : Category) -> Array[String] {
  let identity = ["name", "density", "family", "transparent"]
  let solid = [
    "tensile_strength", "modulus_of_elasticity", "shear_modulus", "poisson_ratio",
    "specific_heat_capacity", "max_service_temp", "thermal_expansion", "thermal_conductivity",
  ]
  let polymer = [
    "yield_strength", "shear_strength", "elongation_at_break", "glass_transition_temperature",
    "heat_deflection_temperature",
  ]
  let areal = [
    "areal_density", "thickness", "tensile_strength", "thermal_conductivity", "specific_heat_capacity",
  ]
  match self {
    Generic => identity
    Metal =>
      identity +
      solid +
      [
        "yield_strength", "shear_strength", "hardness", "hardness_scale", "melting_temperature",
      ]
    Plastic | Resin =>
      identity + solid + polymer + ["hardness", "hardness_scale"]
    Glass =>
      identity +
      solid +
      [
        "hardness", "hardness_scale", "glass_transition_temperature", "melting_temperature",
      ]
    Wood =>
      identity +
      [
        "modulus_of_elasticity", "modulus_of_rupture", "compressive_strength_parallel",
        "janka_hardness", "specific_heat_capacity", "thermal_conductivity",
      ]
    Paper | Textile => identity + areal
  }
}

///|
/// Informal substrate groupings used by the PBR bridge and finish
/// applicability. FERROUS is a family grouping, the rest category groupings.
pub let ferrous : Array[String] = [
  "mild_steel", "alloy_steel", "tool_steel", "spring_steel",
]

///|
let metal_group : Array[String] = ["metal"]

///|
let paintable : Array[String] = ["metal", "plastic", "resin", "wood"]

///|
let coatable_poly : Array[String] = ["metal", "plastic", "resin"]

///|
let everything : Array[String] = [
  "metal", "plastic", "resin", "wood", "glass", "paper", "textile",
]

// ---------------------------------------------------------------------------
// The material record

///|
/// A range table: a single representative `density` (kg/m³) plus min-max
/// bands for the properties of its category (Python's RangeMaterial and its
/// category dataclasses). Immutable and shared: the catalog holds one object
/// per grade.
#derive(Debug)
pub struct Material {
  /// identifier, e.g. "Alu_G6061_T6"
  name : String
  /// kg/m³: the one universal single-value property
  density : Double
  /// material class (fixed per Python subclass)
  category : Category
  /// PBR / identity key, e.g. "aluminum"
  family : String?
  /// intrinsic optical: see-through (needs a part thickness)
  transparent : Bool
  /// the unit of `hardness` ("HB", "HRC", "Shore D", ...); "" where the
  /// category has no hardness
  hardness_scale : String
  // mechanical
  areal_density : Range?
  compressive_strength_parallel : Range?
  elongation_at_break : Range?
  hardness : Range?
  janka_hardness : Range?
  modulus_of_elasticity : Range?
  modulus_of_rupture : Range?
  poisson_ratio : Range?
  shear_modulus : Range?
  shear_strength : Range?
  tensile_strength : Range?
  thickness : Range?
  yield_strength : Range?
  // thermal
  glass_transition_temperature : Range?
  heat_deflection_temperature : Range?
  max_service_temp : Range?
  melting_temperature : Range?
  specific_heat_capacity : Range?
  thermal_conductivity : Range?
  thermal_expansion : Range?
}

///|
/// Build a material of `category` (constructing Python's MetalMaterial(...),
/// WoodMaterial(...), ...). A property the category does not have is a
/// TypeError, as an unexpected dataclass keyword is; `hardness_scale`
/// defaults to the category's usual scale.
pub fn Material::new(
  category : Category,
  name : String,
  density : Double,
  family? : String,
  transparent~ : Bool = false,
  hardness_scale? : String,
  areal_density? : Range,
  compressive_strength_parallel? : Range,
  elongation_at_break? : Range,
  hardness? : Range,
  janka_hardness? : Range,
  modulus_of_elasticity? : Range,
  modulus_of_rupture? : Range,
  poisson_ratio? : Range,
  shear_modulus? : Range,
  shear_strength? : Range,
  tensile_strength? : Range,
  thickness? : Range,
  yield_strength? : Range,
  glass_transition_temperature? : Range,
  heat_deflection_temperature? : Range,
  max_service_temp? : Range,
  melting_temperature? : Range,
  specific_heat_capacity? : Range,
  thermal_conductivity? : Range,
  thermal_expansion? : Range,
) -> Material raise MaterialError {
  let have = category.fields()
  let given = [
    ("hardness_scale", hardness_scale is Some(_)),
    ("areal_density", areal_density is Some(_)),
    ("compressive_strength_parallel", compressive_strength_parallel is Some(_)),
    ("elongation_at_break", elongation_at_break is Some(_)),
    ("hardness", hardness is Some(_)),
    ("janka_hardness", janka_hardness is Some(_)),
    ("modulus_of_elasticity", modulus_of_elasticity is Some(_)),
    ("modulus_of_rupture", modulus_of_rupture is Some(_)),
    ("poisson_ratio", poisson_ratio is Some(_)),
    ("shear_modulus", shear_modulus is Some(_)),
    ("shear_strength", shear_strength is Some(_)),
    ("tensile_strength", tensile_strength is Some(_)),
    ("thickness", thickness is Some(_)),
    ("yield_strength", yield_strength is Some(_)),
    ("glass_transition_temperature", glass_transition_temperature is Some(_)),
    ("heat_deflection_temperature", heat_deflection_temperature is Some(_)),
    ("max_service_temp", max_service_temp is Some(_)),
    ("melting_temperature", melting_temperature is Some(_)),
    ("specific_heat_capacity", specific_heat_capacity is Some(_)),
    ("thermal_conductivity", thermal_conductivity is Some(_)),
    ("thermal_expansion", thermal_expansion is Some(_)),
  ]
  for entry in given {
    if entry.1 && !have.contains(entry.0) {
      raise TypeError(
        "\{category.class_name()}.__init__() got an unexpected keyword argument '\{entry.0}'",
      )
    }
  }
  Material::make(
    category,
    name,
    density,
    family?,
    transparent~,
    hardness_scale?,
    areal_density?,
    compressive_strength_parallel?,
    elongation_at_break?,
    hardness?,
    janka_hardness?,
    modulus_of_elasticity?,
    modulus_of_rupture?,
    poisson_ratio?,
    shear_modulus?,
    shear_strength?,
    tensile_strength?,
    thickness?,
    yield_strength?,
    glass_transition_temperature?,
    heat_deflection_temperature?,
    max_service_temp?,
    melting_temperature?,
    specific_heat_capacity?,
    thermal_conductivity?,
    thermal_expansion?,
  )
}

///|
/// `Material::new` without the field check (the generated catalog and the
/// custom functions only pass the category's own fields).
fn Material::make(
  category : Category,
  name : String,
  density : Double,
  family? : String,
  transparent~ : Bool = false,
  hardness_scale? : String,
  areal_density? : Range,
  compressive_strength_parallel? : Range,
  elongation_at_break? : Range,
  hardness? : Range,
  janka_hardness? : Range,
  modulus_of_elasticity? : Range,
  modulus_of_rupture? : Range,
  poisson_ratio? : Range,
  shear_modulus? : Range,
  shear_strength? : Range,
  tensile_strength? : Range,
  thickness? : Range,
  yield_strength? : Range,
  glass_transition_temperature? : Range,
  heat_deflection_temperature? : Range,
  max_service_temp? : Range,
  melting_temperature? : Range,
  specific_heat_capacity? : Range,
  thermal_conductivity? : Range,
  thermal_expansion? : Range,
) -> Material {
  let scale = match hardness_scale {
    Some(s) => s
    None => category.default_hardness_scale()
  }
  {
    name,
    density,
    category,
    family,
    transparent,
    hardness_scale: scale,
    areal_density,
    compressive_strength_parallel,
    elongation_at_break,
    hardness,
    janka_hardness,
    modulus_of_elasticity,
    modulus_of_rupture,
    poisson_ratio,
    shear_modulus,
    shear_strength,
    tensile_strength,
    thickness,
    yield_strength,
    glass_transition_temperature,
    heat_deflection_temperature,
    max_service_temp,
    melting_temperature,
    specific_heat_capacity,
    thermal_conductivity,
    thermal_expansion,
  }
}

///|
/// The hardness scale a category's custom function defaults to ("" for the
/// categories without hardness).
fn Category::default_hardness_scale(self : Category) -> String {
  match self {
    Metal => "HB"
    Plastic | Resin => "Shore D"
    Glass => "HV"
    _ => ""
  }
}

///|
/// A property value by name: `Some(Some(range))`, `Some(None)` when the
/// category has the field but no value, `None` when it has no such field.
pub fn Material::get(self : Material, name : String) -> Range?? {
  if !self.category.fields().contains(name) {
    return None
  }
  let v = match name {
    "areal_density" => self.areal_density
    "compressive_strength_parallel" => self.compressive_strength_parallel
    "elongation_at_break" => self.elongation_at_break
    "hardness" => self.hardness
    "janka_hardness" => self.janka_hardness
    "modulus_of_elasticity" => self.modulus_of_elasticity
    "modulus_of_rupture" => self.modulus_of_rupture
    "poisson_ratio" => self.poisson_ratio
    "shear_modulus" => self.shear_modulus
    "shear_strength" => self.shear_strength
    "tensile_strength" => self.tensile_strength
    "thickness" => self.thickness
    "yield_strength" => self.yield_strength
    "glass_transition_temperature" => self.glass_transition_temperature
    "heat_deflection_temperature" => self.heat_deflection_temperature
    "max_service_temp" => self.max_service_temp
    "melting_temperature" => self.melting_temperature
    "specific_heat_capacity" => self.specific_heat_capacity
    "thermal_conductivity" => self.thermal_conductivity
    "thermal_expansion" => self.thermal_expansion
    _ => return None
  }
  Some(v)
}

///|
/// Part mass in grams from a build123d volume in mm³ (m = rho * V; density
/// kg/m³, so x 1e-6).
pub fn Material::mass(self : Material, volume_mm3 : Double) -> Double {
  self.density * volume_mm3 * 1.0e-6
}

///|
/// The aligned range-table dump, grouped mechanical then thermal (Python's
/// `str(material)`): the name, then a header per non-empty group and a row
/// "property  value unit" per property; "missing" / "n/a" for None and
/// NOT_SUITABLE.
pub fn Material::to_string(self : Material) -> String {
  let have = self.category.fields()
  let mut width = 0
  for group in [mechanical_property_units, thermal_property_units] {
    for entry in group {
      if have.contains(entry.0) && entry.0.length() > width {
        width = entry.0.length()
      }
    }
  }
  let lines = [self.name]
  for
    group in [
      ("mechanical", mechanical_property_units),
      ("thermal", thermal_property_units),
    ] {
    let names = group.1.filter(entry => have.contains(entry.0))
    if names.is_empty() {
      continue
    }
    lines.push("  # \{group.0} properties")
    for entry in names {
      let (name, unit0) = entry
      let mut unit = if name == "hardness" {
        self.hardness_scale
      } else {
        unit0
      }
      let body = if name == "density" {
        py_format_g(self.density, 6)
      } else {
        match self.get(name) {
          Some(Some(r)) if r.is_not_suitable() => {
            unit = ""
            "n/a"
          }
          Some(Some(r)) =>
            "\{py_format_g(r.min, 6)} to \{py_format_g(r.max, 6)}"
          _ => {
            unit = ""
            "missing"
          }
        }
      }
      let padded = name + " ".repeat(width - name.length())
      lines.push("  \{padded}  \{body} \{unit}".trim_end(chars=" ").to_owned())
    }
  }
  lines.join("\n")
}

///|
/// Python's dataclass repr: `MetalMaterial(name='C', density=8000, ...)`,
/// the category's own fields in declaration order.
pub fn Material::repr(self : Material) -> String {
  let parts = self.category
    .fields()
    .map(f => {
      let v = match f {
        "name" => py_str_repr(self.name)
        "density" => py_num(self.density)
        "family" =>
          match self.family {
            Some(s) => py_str_repr(s)
            None => "None"
          }
        "transparent" => if self.transparent { "True" } else { "False" }
        "hardness_scale" => py_str_repr(self.hardness_scale)
        _ =>
          match self.get(f) {
            Some(Some(r)) if r.is_not_suitable() => "Range(min=nan, max=nan)"
            Some(Some(r)) => r.repr()
            _ => "None"
          }
      }
      "\{f}=\{v}"
    })
  "\{self.category.class_name()}(\{parts.join(", ")})"
}

///|
pub impl Show for Material with fn output(self, logger) {
  logger.write_string(self.repr())
}

///|
/// `material`, or a per-part copy with `density` overridden (Python's
/// `with_density`); the shared catalog entry is never changed.
pub fn with_density(material : Material, density : Double?) -> Material {
  match density {
    None => material
    Some(d) => { ..material, density: d, }
  }
}

///|
/// Python's repr of a str: single quotes unless the text has one and no
/// double quote.
fn py_str_repr(s : String) -> String {
  let quote = if s.contains("'") && !s.contains("\"") { '"' } else { '\'' }
  let b = StringBuilder()
  b.write_char(quote)
  for c in s {
    match c {
      '\\' => b.write_string("\\\\")
      '\n' => b.write_string("\\n")
      '\t' => b.write_string("\\t")
      _ =>
        if c == quote {
          b.write_char('\\')
          b.write_char(c)
        } else {
          b.write_char(c)
        }
    }
  }
  b.write_char(quote)
  b.to_string()
}

// ---------------------------------------------------------------------------
// RangeInput: what the custom_<category> functions accept per property

///|
/// A property value given to a `custom_<category>` function: a `Range`
/// (incl. NOT_SUITABLE) or a bare number, read as an exact value (Python's
/// `RangeInput = Range | float | None`).
pub(open) trait RangeInput {
  fn as_range(Self) -> Range
}

///|
pub impl RangeInput for Range with fn as_range(self) {
  self
}

///|
pub impl RangeInput for Double with fn as_range(self) {
  Range::exact(self)
}

///|
pub impl RangeInput for Int32 with fn as_range(self) {
  Range::exact(self.to_double())
}

///|
/// Python's `as_range`: a scalar becomes `Range(v, v)`; a Range or None
/// passes through.
pub fn as_range(value : &RangeInput?) -> Range? {
  match value {
    None => None
    Some(v) => Some(v.as_range())
  }
}
