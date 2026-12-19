// bd_materials/finishes.py: the finish catalog and the finish verbs.
//
// Finishes are grouped by process into enums (Mechanical, Chemical,
// MetalPlating, Coating, Marking), each backed by a table keyed by that
// enum. The public API is the flat verb functions (`anodize("blue")`,
// `powder_coat(...)`), which bind a colour (and, for paints/coatings, a
// Sheen) to a finish and return an AppliedFinish. Finishes are advisory: any
// finish may be specified on any material.

///|
/// Surface sheen of a paint/coating: a per-application choice like colour.
#derive(Eq, Debug)
pub(all) enum Sheen {
  GLOSS
  MATTE
}

///|
pub impl Show for Sheen with fn output(self, logger) {
  match self {
    GLOSS => logger.write_string("<Sheen.GLOSS: 1>")
    MATTE => logger.write_string("<Sheen.MATTE: 2>")
  }
}

///|
/// A surface finish's intrinsic spec: name and optional notes.
#derive(Eq, Debug)
pub(all) struct Finish {
  name : String
  notes : String?
}

///|
/// Python's repr: `Finish(name='Anodized', notes=None)`.
pub fn Finish::repr(self : Finish) -> String {
  let notes = match self.notes {
    Some(n) => py_str_repr(n)
    None => "None"
  }
  "Finish(name=\{py_str_repr(self.name)}, notes=\{notes})"
}

///|
pub impl Show for Finish with fn output(self, logger) {
  logger.write_string(self.repr())
}

///|
fn finish(name : String, notes? : String) -> Finish {
  { name, notes, }
}

// ---------------------------------------------------------------------------
// The finish catalog: one group enum + one table per process family

///|
#derive(Eq, Debug)
pub(all) enum Mechanical {
  BEAD_BLAST
  BRUSHED
  FINE_SANDING
  SMOOTH_MACHINING
  ELECTROPOLISHED
}

///|
let mechanical_finishes : Array[(Mechanical, Finish)] = [
  (BEAD_BLAST, finish("Bead Blast")),
  (BRUSHED, finish("Brushed")),
  (FINE_SANDING, finish("Fine Sanding")),
  (
    SMOOTH_MACHINING,
    finish("Smooth machining (Ra1.6µm)", notes="as-machined roughness spec"),
  ),
  (ELECTROPOLISHED, finish("Electropolished")),
]

///|
#derive(Eq, Debug)
pub(all) enum Chemical {
  ANODIZED
  CHEM_FILM
  CONDUCTIVE_OXIDATION
  BLACK_OXIDE
  PASSIVATION
  PICKLING
  DYEING
}

///|
let chemical_finishes : Array[(Chemical, Finish)] = [
  (
    ANODIZED,
    finish(
      "Anodized",
      notes="typical colors: natural, black, gray, gold, rose gold, red, blue, champagne, brown, purple, green, orange",
    ),
  ),
  (
    CHEM_FILM,
    finish(
      "Chemical conversion coat (Chem film)",
      notes="typical colors: clear, gold",
    ),
  ),
  (
    CONDUCTIVE_OXIDATION,
    finish("Electrically conductive oxidation", notes="color: clear"),
  ),
  (BLACK_OXIDE, finish("Black oxide", notes="color: black")),
  (PASSIVATION, finish("Passivation")),
  (PICKLING, finish("Pickling")),
  (
    DYEING,
    finish(
      "Dyeing",
      notes="anodized aluminum, or dyeable polymers (esp. nylon)",
    ),
  ),
]

///|
#derive(Eq, Debug)
pub(all) enum MetalPlating {
  CHROME_PLATING
  GOLD_PLATING
  NICKEL_PLATING
  SILVER_PLATING
  TIN_PLATING
  PVD
  ZINC_PLATING
  VACUUM_PLATING
}

///|
let metal_plating_finishes : Array[(MetalPlating, Finish)] = [
  (CHROME_PLATING, finish("Chrome plating", notes="color: chrome")),
  (GOLD_PLATING, finish("Gold plating", notes="color: gold")),
  (NICKEL_PLATING, finish("Nickel plating", notes="color: nickel")),
  (SILVER_PLATING, finish("Silver plating", notes="color: silver")),
  (TIN_PLATING, finish("Tin plating", notes="color: silver")),
  (
    PVD,
    finish(
      "PVD (Physical Vapor Deposition)",
      notes="typical colors: gold, rose gold, black, gunmetal, blue",
    ),
  ),
  (
    ZINC_PLATING,
    finish(
      "Zinc plating",
      notes="corrosion protection for ferrous steels; typical colors: clear, blue, yellow, black",
    ),
  ),
  (VACUUM_PLATING, finish("Vacuum plating")),
]

///|
#derive(Eq, Debug)
pub(all) enum Coating {
  POWDER_COAT
  ELECTROPHORESIS
  SPRAY_PAINT
}

///|
let coating_finishes : Array[(Coating, Finish)] = [
  (POWDER_COAT, finish("Powder coat")),
  (ELECTROPHORESIS, finish("Electrophoresis")),
  (SPRAY_PAINT, finish("Spray painting")),
]

///|
#derive(Eq, Debug)
pub(all) enum Marking {
  LASER_ENGRAVING
  ETCHING
  SILKSCREEN
}

///|
let marking_finishes : Array[(Marking, Finish)] = [
  (LASER_ENGRAVING, finish("Laser engraving")),
  (ETCHING, finish("Etching")),
  (SILKSCREEN, finish("Silkscreen")),
]

///|
/// Any member of the five finish groups: the key of the catalog tables and
/// of the applicability table.
#derive(Eq, Debug)
pub(all) enum FinishKey {
  Mechanical(Mechanical)
  Chemical(Chemical)
  MetalPlating(MetalPlating)
  Coating(Coating)
  Marking(Marking)
}

///|
fn[K : Eq] lookup(table : Array[(K, Finish)], key : K) -> Finish {
  for entry in table {
    if entry.0 == key {
      return entry.1
    }
  }
  abort("finish table is complete")
}

///|
/// The finish a group member stands for (the `<GROUP>_FINISHES` lookup).
pub fn FinishKey::finish(self : FinishKey) -> Finish {
  match self {
    Mechanical(k) => lookup(mechanical_finishes, k)
    Chemical(k) => lookup(chemical_finishes, k)
    MetalPlating(k) => lookup(metal_plating_finishes, k)
    Coating(k) => lookup(coating_finishes, k)
    Marking(k) => lookup(marking_finishes, k)
  }
}

///|
/// Every finish key, group by group in declaration order.
pub fn FinishKey::all() -> Array[FinishKey] {
  let out : Array[FinishKey] = []
  for e in mechanical_finishes {
    out.push(Mechanical(e.0))
  }
  for e in chemical_finishes {
    out.push(Chemical(e.0))
  }
  for e in metal_plating_finishes {
    out.push(MetalPlating(e.0))
  }
  for e in coating_finishes {
    out.push(Coating(e.0))
  }
  for e in marking_finishes {
    out.push(Marking(e.0))
  }
  out
}

///|
/// All finishes flattened (Python's ALL_FINISHES).
pub fn all_finishes() -> Array[Finish] {
  FinishKey::all().map(k => k.finish())
}

///|
/// The finishes of one group (Python's `MECHANICAL_FINISHES` and friends).
pub fn mechanical_finish(key : Mechanical) -> Finish {
  lookup(mechanical_finishes, key)
}

///|
pub fn chemical_finish(key : Chemical) -> Finish {
  lookup(chemical_finishes, key)
}

///|
pub fn metal_plating_finish(key : MetalPlating) -> Finish {
  lookup(metal_plating_finishes, key)
}

///|
pub fn coating_finish(key : Coating) -> Finish {
  lookup(coating_finishes, key)
}

///|
pub fn marking_finish(key : Marking) -> Finish {
  lookup(marking_finishes, key)
}

// ---------------------------------------------------------------------------
// Applied finishes

///|
/// A finish plus its per-application appearance choices (colour, sheen)
/// and, for textured finishes, the texture UV transform (scale, rotation).
#derive(Eq, Debug)
pub(all) struct AppliedFinish {
  finish : Finish
  color : ColorInput?
  /// None: the finish has no sheen choice
  sheen : Sheen?
  /// texture UV scale (u, v); 1 = as-authored
  scale : (Double, Double)
  /// texture rotation in degrees (counterclockwise)
  rotation : Double
}

///|
fn applied(
  f : Finish,
  color? : ColorInput,
  sheen? : Sheen,
  scale~ : (Double, Double) = (1.0, 1.0),
  rotation~ : Double = 0.0,
) -> AppliedFinish {
  { finish: f, color, sheen, scale, rotation, }
}

///|
/// Python's dataclass repr.
pub fn AppliedFinish::repr(self : AppliedFinish) -> String {
  let color = match self.color {
    Some(c) => c.repr()
    None => "None"
  }
  let sheen = match self.sheen {
    Some(s) => "\{s}"
    None => "None"
  }
  "AppliedFinish(finish=\{self.finish.repr()}, color=\{color}, sheen=\{sheen}, scale=\{py_tuple([self.scale.0, self.scale.1])}, rotation=\{py_repr(self.rotation)})"
}

///|
pub impl Show for AppliedFinish with fn output(self, logger) {
  logger.write_string(self.repr())
}

///|
/// What `finish=` holds: one applied finish or a list of them (Python's
/// `FinishSpec = AppliedFinish | list[AppliedFinish] | None`).
#derive(Eq, Debug)
pub(all) enum FinishSpec {
  One(AppliedFinish)
  Many(Array[AppliedFinish])
}

///|
/// The applied finishes as a list.
pub fn FinishSpec::to_array(self : FinishSpec) -> Array[AppliedFinish] {
  match self {
    One(f) => [f]
    Many(fs) => fs.copy()
  }
}

///|
/// Python's repr of the value given: an AppliedFinish or a list of them.
pub fn FinishSpec::repr(self : FinishSpec) -> String {
  match self {
    One(f) => f.repr()
    Many(fs) => "[" + fs.map(f => f.repr()).join(", ") + "]"
  }
}

///|
pub impl Show for FinishSpec with fn output(self, logger) {
  logger.write_string(self.repr())
}

///|
/// Anything accepted as `finish=`: an AppliedFinish, an array of them, or a
/// FinishSpec.
pub(open) trait IntoFinish {
  fn to_finish_spec(Self) -> FinishSpec
}

///|
pub impl IntoFinish for AppliedFinish with fn to_finish_spec(self) {
  One(self)
}

///|
pub impl IntoFinish for Array[AppliedFinish] with fn to_finish_spec(self) {
  Many(self)
}

///|
pub impl IntoFinish for FinishSpec with fn to_finish_spec(self) {
  self
}

///|
fn into_finish(f : &IntoFinish?) -> FinishSpec? {
  match f {
    Some(f) => Some(f.to_finish_spec())
    None => None
  }
}

// --- mechanical (no colour) ------------------------------------------------

///|
/// Bead-blasted matte finish; `scale` tiles the blast grain (isotropic, so
/// no rotation).
pub fn bead_blast(scale~ : (Double, Double) = (1.0, 1.0)) -> AppliedFinish {
  applied(mechanical_finish(BEAD_BLAST), scale~)
}

///|
/// Brushed directional-satin finish; `scale` tiles the brush grain,
/// `rotation` (degrees, counterclockwise) turns the brush lines.
pub fn brushed(
  scale~ : (Double, Double) = (1.0, 1.0),
  rotation~ : Double = 0.0,
) -> AppliedFinish {
  applied(mechanical_finish(BRUSHED), scale~, rotation~)
}

///|
/// Fine-sanded smooth-matte finish; `scale` tiles the grain.
pub fn fine_sanding(scale~ : (Double, Double) = (1.0, 1.0)) -> AppliedFinish {
  applied(mechanical_finish(FINE_SANDING), scale~)
}

///|
/// Smooth as-machined finish (Ra 1.6 µm).
pub fn smooth_machining() -> AppliedFinish {
  applied(mechanical_finish(SMOOTH_MACHINING))
}

///|
/// Electropolished bright finish.
pub fn electropolish() -> AppliedFinish {
  applied(mechanical_finish(ELECTROPOLISHED))
}

// --- chemical ----------------------------------------------------------------

///|
/// Anodized finish in `color` (mandatory: "natural" is still an explicit
/// choice).
pub fn anodize(color : &IntoColor) -> AppliedFinish {
  applied(chemical_finish(ANODIZED), color=color.to_color_input())
}

///|
/// Chromate conversion coating (chem film).
pub fn chem_film() -> AppliedFinish {
  applied(chemical_finish(CHEM_FILM))
}

///|
/// Electrically-conductive oxidation coating.
pub fn conductive_oxidation() -> AppliedFinish {
  applied(chemical_finish(CONDUCTIVE_OXIDATION))
}

///|
/// Black-oxide conversion finish.
pub fn black_oxide() -> AppliedFinish {
  applied(chemical_finish(BLACK_OXIDE))
}

///|
/// Passivation finish (stainless corrosion resistance).
pub fn passivate() -> AppliedFinish {
  applied(chemical_finish(PASSIVATION))
}

///|
/// Pickling finish (oxide / scale removal).
pub fn pickle() -> AppliedFinish {
  applied(chemical_finish(PICKLING))
}

///|
/// Dyed finish in `color` (anodized aluminum or dyeable polymers).
pub fn dye(color : &IntoColor) -> AppliedFinish {
  applied(chemical_finish(DYEING), color=color.to_color_input())
}

// --- metal plating -----------------------------------------------------------

///|
/// Chrome plating.
pub fn chrome() -> AppliedFinish {
  applied(metal_plating_finish(CHROME_PLATING))
}

///|
/// Gold plating.
pub fn gold_plate() -> AppliedFinish {
  applied(metal_plating_finish(GOLD_PLATING))
}

///|
/// Nickel plating.
pub fn nickel_plate() -> AppliedFinish {
  applied(metal_plating_finish(NICKEL_PLATING))
}

///|
/// Silver plating.
pub fn silver_plate() -> AppliedFinish {
  applied(metal_plating_finish(SILVER_PLATING))
}

///|
/// Tin plating (matte, solderable).
pub fn tin_plate() -> AppliedFinish {
  applied(metal_plating_finish(TIN_PLATING))
}

///|
/// PVD coating in `color`; "clear" (the default) is bright natural PVD with
/// the substrate showing through.
pub fn pvd(color? : &IntoColor) -> AppliedFinish {
  let c = match color {
    Some(c) => c.to_color_input()
    None => Named("clear")
  }
  applied(metal_plating_finish(PVD), color=c)
}

///|
/// Zinc plating in `color`; "clear" (the default) is the clear/bright
/// chromate, other colours are chromate tints.
pub fn zinc_plate(color? : &IntoColor) -> AppliedFinish {
  let c = match color {
    Some(c) => c.to_color_input()
    None => Named("clear")
  }
  applied(metal_plating_finish(ZINC_PLATING), color=c)
}

///|
/// Vacuum-metallised plating in `color`, gloss (default) or matte.
pub fn vacuum_plating(
  color : &IntoColor,
  sheen~ : Sheen = GLOSS,
) -> AppliedFinish {
  applied(
    metal_plating_finish(VACUUM_PLATING),
    color=color.to_color_input(),
    sheen~,
  )
}

// --- coating / paint -----------------------------------------------------------

///|
/// Powder coat in `color`, gloss (default) or matte.
pub fn powder_coat(color : &IntoColor, sheen~ : Sheen = GLOSS) -> AppliedFinish {
  applied(coating_finish(POWDER_COAT), color=color.to_color_input(), sheen~)
}

///|
/// Spray paint in `color`, gloss (default) or matte.
pub fn spray_paint(color : &IntoColor, sheen~ : Sheen = GLOSS) -> AppliedFinish {
  applied(coating_finish(SPRAY_PAINT), color=color.to_color_input(), sheen~)
}

///|
/// Electrophoretic e-coat in `color` (default black, the common automotive
/// primer).
pub fn electrophoresis(color? : &IntoColor) -> AppliedFinish {
  let c = match color {
    Some(c) => c.to_color_input()
    None => Named("black")
  }
  applied(coating_finish(ELECTROPHORESIS), color=c)
}

// --- marking -----------------------------------------------------------------

///|
/// Laser-engraved marking.
pub fn laser_engrave() -> AppliedFinish {
  applied(marking_finish(LASER_ENGRAVING))
}

///|
/// Etched marking.
pub fn etch() -> AppliedFinish {
  applied(marking_finish(ETCHING))
}

///|
/// Silkscreen marking in `color` (default black; PBR ignores markings, so
/// this is metadata).
pub fn silkscreen(color? : &IntoColor) -> AppliedFinish {
  let c = match color {
    Some(c) => c.to_color_input()
    None => Named("black")
  }
  applied(marking_finish(SILKSCREEN), color=c)
}
