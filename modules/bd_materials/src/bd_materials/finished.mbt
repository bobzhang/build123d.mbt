// bd_materials/finished.py: the material as applied to a part.
//
// A FinishedMaterial bundles a range Material (the shared, immutable
// typical-values table: physics) with the per-part choices: `color`,
// `thickness_mm`, `opacity` and `roughness` (the last three meaningful only
// for a transparent material), `finish` (one or several AppliedFinish),
// `scale` / `rotation` of a substrate texture, and `process` (`finish` and
// `process` are mutually exclusive). `.material` is the physics, `.pbr()` the
// three.js look.
//
// Colour precedence (resolved in pbr.mbt): a covering finish colour > the
// selected `color` > the material's intrinsic look (from its `family`).

///|
/// A range Material plus the per-part colour / thickness / finish(es) /
/// process. Mutable like Python's (assign `fm.color = Some(...)`); each
/// family-function call or `resolve` builds a new one, so a per-part change
/// never leaks into another part.
#derive(Debug)
pub(all) struct FinishedMaterial {
  /// the physics: the shared catalog table (or a per-part density copy)
  material : Material
  mut finish : FinishSpec?
  mut color : ColorInput?
  mut thickness_mm : Double?
  mut opacity : Double?
  mut roughness : Double?
  mut scale : (Double, Double)
  mut rotation : Double
  mut process : AppliedProcess?
  priv mut pbr_override : PbrProperties?
}

///|
/// Bundle a material with the per-part choices (Python's
/// `FinishedMaterial(material, finish, *, color=..., ...)`). `pbr` supplies a
/// ready-made look and cannot be combined with any other look input; `finish`
/// and `process` are mutually exclusive. A bare `Process` reads as that
/// route's defaults.
pub fn FinishedMaterial::new(
  material : Material,
  finish? : &IntoFinish,
  color? : &IntoColor,
  thickness_mm? : Double,
  opacity? : Double,
  roughness? : Double,
  scale~ : (Double, Double) = (1.0, 1.0),
  rotation~ : Double = 0.0,
  process? : &IntoProcess,
  pbr? : PbrProperties,
) -> FinishedMaterial raise MaterialError {
  FinishedMaterial::make(
    material,
    finish?=into_finish(finish),
    color?=into_color(color),
    thickness_mm?,
    opacity?,
    roughness?,
    scale~,
    rotation~,
    process?=into_process(process),
    pbr?,
  )
}

///|
fn FinishedMaterial::make(
  material : Material,
  finish? : FinishSpec,
  color? : ColorInput,
  thickness_mm? : Double,
  opacity? : Double,
  roughness? : Double,
  scale~ : (Double, Double) = (1.0, 1.0),
  rotation~ : Double = 0.0,
  process? : AppliedProcess,
  pbr? : PbrProperties,
) -> FinishedMaterial raise MaterialError {
  if pbr is Some(_) &&
    (
      finish is Some(_) ||
      process is Some(_) ||
      color is Some(_) ||
      thickness_mm is Some(_) ||
      opacity is Some(_) ||
      roughness is Some(_) ||
      scale != (1.0, 1.0) ||
      rotation != 0.0
    ) {
    raise ValueError(
      "pbr=... is a full override; do not combine it with finish, process, color, thickness_mm, opacity, roughness, scale, or rotation",
    )
  }
  if finish is Some(_) && process is Some(_) {
    raise ValueError(
      "finish and process are mutually exclusive: a finish defines the surface, so a process (the raw as-made surface) is ignored -- pass one or the other",
    )
  }
  {
    material,
    finish,
    color,
    thickness_mm,
    opacity,
    roughness,
    scale,
    rotation,
    process,
    pbr_override: pbr,
  }
}

///|
/// The underlying material's catalog name (e.g. "Alu_G6061_T6").
pub fn FinishedMaterial::name(self : FinishedMaterial) -> String {
  self.material.name
}

///|
/// The resolved three.js look: the pinned look if one was set, else derived
/// from the material's identity, the selected colour / thickness, the
/// finish(es) and the process. Raises for a colour name no colour table
/// knows.
pub fn FinishedMaterial::pbr(
  self : FinishedMaterial,
) -> PbrProperties raise MaterialError {
  match self.pbr_override {
    Some(p) => p
    None =>
      get_pbr_properties(
        self.material,
        finish?=self.finish,
        process?=self.process,
        color?=self.color,
        thickness_mm?=self.thickness_mm,
        opacity?=self.opacity,
        roughness?=self.roughness,
        scale=self.scale,
        rotation=self.rotation,
      )
  }
}

///|
/// Pin a ready-made look, from now on returned unchanged by `pbr()` (Python's
/// `.pbr = value`); the per-part fields stay as provenance.
pub fn FinishedMaterial::set_pbr(
  self : FinishedMaterial,
  value : PbrProperties,
) -> Unit {
  self.pbr_override = Some(value)
}

///|
/// Whether a look is pinned (`pbr=` given or `set_pbr` called).
pub fn FinishedMaterial::has_pbr_override(self : FinishedMaterial) -> Bool {
  self.pbr_override is Some(_)
}

///|
/// The underlying material's typical-value dump (Python's `str`).
pub fn FinishedMaterial::to_string(self : FinishedMaterial) -> String {
  self.material.to_string()
}

///|
/// Compact repr: the material name plus any per-part choices set.
pub fn FinishedMaterial::repr(self : FinishedMaterial) -> String {
  let parts = [self.material.name]
  if self.color is Some(c) {
    parts.push("color=\{c.repr()}")
  }
  if self.thickness_mm is Some(t) {
    parts.push("thickness_mm=\{py_repr(t)}")
  }
  if self.opacity is Some(o) {
    parts.push("opacity=\{py_repr(o)}")
  }
  if self.roughness is Some(r) {
    parts.push("roughness=\{py_repr(r)}")
  }
  if self.scale != (1.0, 1.0) {
    parts.push("scale=\{py_tuple([self.scale.0, self.scale.1])}")
  }
  if self.rotation != 0.0 {
    parts.push("rotation=\{py_repr(self.rotation)}")
  }
  if self.finish is Some(f) {
    parts.push("finish=\{f.repr()}")
  }
  if self.process is Some(p) {
    parts.push("process=\{p.repr()}")
  }
  if self.pbr_override is Some(_) {
    parts.push("pbr=<override>")
  }
  "FinishedMaterial(\{parts.join(", ")})"
}

///|
pub impl Show for FinishedMaterial with fn output(self, logger) {
  logger.write_string(self.repr())
}
