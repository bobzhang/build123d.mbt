// bd_materials/applicability.py: which finishes are typically used on which
// materials, in one central table (advisory, never a constraint: any finish
// may be applied to any material). A finish's substrate set holds category
// names ("metal") and/or family names ("stainless"); a material matches when
// its category or family is listed.

///|
/// The substrate keys (categories and/or families) a finish is typical on
/// (Python's TYPICAL_SUBSTRATES), in table order.
pub fn typical_substrates() -> Array[(FinishKey, Array[String])] {
  [
    (Mechanical(BEAD_BLAST), ["metal", "plastic"]),
    (Mechanical(BRUSHED), metal_group),
    (Mechanical(FINE_SANDING), ["metal", "plastic", "wood"]),
    (Mechanical(SMOOTH_MACHINING), ["metal", "plastic", "wood"]),
    (Mechanical(ELECTROPOLISHED), ["stainless", "titanium"]),
    (Chemical(ANODIZED), ["aluminum", "titanium"]),
    (Chemical(CHEM_FILM), ["aluminum"]),
    (Chemical(CONDUCTIVE_OXIDATION), ["aluminum"]),
    (Chemical(BLACK_OXIDE), ferrous + ["stainless", "copper", "brass"]),
    (Chemical(PASSIVATION), ["stainless", "titanium"]),
    (Chemical(PICKLING), ferrous + ["stainless"]),
    (Chemical(DYEING), ["plastic", "resin", "aluminum"]),
    (MetalPlating(CHROME_PLATING), metal_group),
    (MetalPlating(GOLD_PLATING), metal_group),
    (MetalPlating(NICKEL_PLATING), metal_group),
    (MetalPlating(SILVER_PLATING), metal_group),
    (MetalPlating(TIN_PLATING), metal_group),
    (MetalPlating(PVD), metal_group),
    (MetalPlating(ZINC_PLATING), ferrous),
    (MetalPlating(VACUUM_PLATING), coatable_poly),
    (Coating(POWDER_COAT), metal_group),
    (Coating(ELECTROPHORESIS), metal_group),
    (Coating(SPRAY_PAINT), paintable),
    (Marking(LASER_ENGRAVING), everything),
    (Marking(ETCHING), ["metal", "glass"]),
    (Marking(SILKSCREEN), ["metal", "plastic", "resin", "glass"]),
  ]
}

///|
/// What names a finish for the applicability queries: a group member
/// (`Chemical::ANODIZED`), a FinishKey, a Finish or an AppliedFinish.
pub(open) trait FinishRef {
  fn finish_key(Self) -> FinishKey
}

///|
pub impl FinishRef for FinishKey with fn finish_key(self) {
  self
}

///|
pub impl FinishRef for Mechanical with fn finish_key(self) {
  Mechanical(self)
}

///|
pub impl FinishRef for Chemical with fn finish_key(self) {
  Chemical(self)
}

///|
pub impl FinishRef for MetalPlating with fn finish_key(self) {
  MetalPlating(self)
}

///|
pub impl FinishRef for Coating with fn finish_key(self) {
  Coating(self)
}

///|
pub impl FinishRef for Marking with fn finish_key(self) {
  Marking(self)
}

///|
pub impl FinishRef for Finish with fn finish_key(self) {
  for key in FinishKey::all() {
    if key.finish() == self {
      return key
    }
  }
  abort("not a catalog finish: \{self.name}")
}

///|
pub impl FinishRef for AppliedFinish with fn finish_key(self) {
  FinishRef::finish_key(self.finish)
}

///|
fn matches_substrates(material : Material, substrates : Array[String]) -> Bool {
  substrates.contains(material.category.name()) ||
  (match material.family {
    Some(f) => substrates.contains(f)
    None => false
  })
}

///|
/// The finishes typically used on a material (advisory), matched by its
/// category or family.
pub fn typical_finishes(material : &MaterialLike) -> Array[Finish] {
  let m = material.to_material()
  typical_substrates()
  .filter(entry => matches_substrates(m, entry.1))
  .map(entry => entry.0.finish())
}

///|
/// The catalog materials a finish is typically used on (advisory).
pub fn typical_materials(finish : &FinishRef) -> Array[Material] {
  let key = finish.finish_key()
  let mut subs : Array[String] = []
  for entry in typical_substrates() {
    if entry.0 == key {
      subs = entry.1
    }
  }
  all_materials().filter(m => matches_substrates(m, subs))
}
