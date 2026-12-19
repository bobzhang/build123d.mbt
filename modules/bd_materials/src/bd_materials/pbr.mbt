// bd_materials/pbr.py: the bridge from a finished material to a bundled
// three.js PBR look (the function behind `FinishedMaterial::pbr`).
//
// Finishes split on two axes: texture (brushed / bead-blast / fine-sanding
// -> metal relief variants) and surface/colour (anodize / PVD override,
// paint covers, plating replaces). A process nudges the default surface:
// FDM renders as printed layer lines, the powder-bed routes as an as-built
// matte, everything else smooth; it carries that surface's own texture
// geometry, the way a textured finish does.

///|
/// A bundled look, by module and factory name, with the colour / thickness
/// overrides its factory takes (threejs_materials' `metal.aluminum()`,
/// `glass.glass(color=..., thickness=...)`, ...). None for an unknown name.
pub fn bundled(
  group : String,
  name : String,
  color? : RgbSpec,
  thickness? : Double,
) -> PbrProperties? raise MaterialError {
  match bundled_base(group, name) {
    None => None
    Some((base, colorable, transmissive)) => {
      let mut m = base
      if colorable && color is Some(c) {
        m = m.overridden(color=c)
      }
      if transmissive && thickness is Some(t) {
        m = m.overridden(thickness=t)
      }
      Some(m)
    }
  }
}

///|
/// A bundled look that must exist.
fn look(
  group : String,
  name : String,
  color? : RgbSpec,
  thickness? : Double,
) -> PbrProperties raise MaterialError {
  match bundled(group, name, color?, thickness?) {
    Some(p) => p
    None => abort("no bundled look \{group}.\{name}")
  }
}

///|
/// The routes that leave an as-made relief, and the relief: FDM layer lines,
/// the powder-bed routes an isotropic matte. The others stay smooth.
fn process_texture(p : Process) -> String? {
  match p {
    FDM => Some("fdm")
    SLS | MJF | SLM => Some("matte")
    _ => None
  }
}

///|
/// The printed pitch each bundled FDM map is authored at: the wall's layer
/// height, the skin's extrusion width.
fn fdm_authored_pitch(texture : String) -> Double? {
  match texture {
    "fdm" => Some(authored_layer_height_mm)
    "fdm_skin" => Some(authored_line_width_mm)
    _ => None
  }
}

///|
/// Metal families with a dedicated bundled factory (else steel / stainless).
let bare_metals : Array[String] = [
  "aluminum", "brass", "bronze", "copper", "stainless", "titanium", "tin", "gold",
  "silver",
]

///|
/// The texture relief a mechanical finish gives (None: not a textured finish).
fn finish_texture(f : Finish) -> String? {
  if f == mechanical_finish(BRUSHED) {
    Some("brushed")
  } else if f == mechanical_finish(BEAD_BLAST) ||
    f == mechanical_finish(FINE_SANDING) {
    Some("matte")
  } else {
    None
  }
}

///|
/// The bundled metal-factory key for the material: its family when bundled,
/// else steel (ferrous) or stainless (last-resort fallback).
fn metal_name(material : Material) -> String {
  match material.family {
    Some(f) if bare_metals.contains(f) => f
    Some(f) if ferrous.contains(f) => "steel"
    _ => "stainless"
  }
}

///|
/// Bare metal, optionally with a brushed / matte relief variant. A filament
/// relief (fdm / fdm_skin) has no metal map: it falls back to the matte.
fn metal_tex_base(
  material : Material,
  texture : String?,
) -> PbrProperties raise MaterialError {
  let name = metal_name(material)
  let texture = match texture {
    Some(t) if fdm_authored_pitch(t) is Some(_) => Some("matte")
    t => t
  }
  match texture {
    Some(t) => look("metal", "\{name}_\{t}")
    None => look("metal", name)
  }
}

///|
/// Apply the per-part texture UV transform. A look that ships a baked,
/// millimetre-true transform (`normalize_uvs` false: plastic_fdm) keeps
/// normalization off, its scale being in the map's own authored units.
fn apply_uv(
  base : PbrProperties,
  scale : (Double, Double),
  rotation : Double,
) -> PbrProperties {
  let (u, v) = scale
  if !base.normalize_uvs {
    base.scale(u, v, rotation~, fixed=false)
  } else {
    base.scale(u, v, rotation~)
  }
}

///|
/// The FDM map's tile scale for a printed pitch, in the map's own units: the
/// authored tile (read off the look's baked repeat) scaled by pitch /
/// authored pitch, divided by `mm_per_uv` for a non-metric parameterization.
fn fdm_scale(
  base : PbrProperties,
  pitch_mm : Double?,
  texture : String,
  mm_per_uv~ : Double = 1.0,
) -> (Double, Double) {
  match base.texture_repeat {
    None => (1.0, 1.0)
    Some(repeat) => {
      let tile_u = 1.0 / repeat.0 / mm_per_uv
      let tile_v = 1.0 / repeat.1 / mm_per_uv
      match pitch_mm {
        None => (tile_u, tile_v)
        Some(p) => {
          let ratio = p / fdm_authored_pitch(texture).unwrap_or(1.0)
          (tile_u * ratio, tile_v * ratio)
        }
      }
    }
  }
}

///|
/// The per-part transmissive tweaks: transmission = 1 - opacity, and the
/// surface roughness.
fn apply_transmissive(
  base : PbrProperties,
  opacity : Double?,
  roughness : Double?,
) -> PbrProperties raise MaterialError {
  match (opacity, roughness) {
    (None, None) => base
    (Some(o), None) => base.overridden(transmission=1.0 - o)
    (None, Some(r)) => base.overridden(roughness=r)
    (Some(o), Some(r)) => base.overridden(transmission=1.0 - o, roughness=r)
  }
}

///|
/// The look of a material with no covering colour finish: substrate +
/// texture. Wood / paper / textile pick the bundled factory named by the
/// family, falling back to a generic one.
fn plain_base(
  material : Material,
  texture : String?,
  rgb : RgbSpec?,
  thickness : Double?,
  opacity? : Double,
  roughness? : Double,
) -> PbrProperties raise MaterialError {
  let fam = material.family.unwrap_or("")
  match material.category {
    Metal => metal_tex_base(material, texture)
    Wood =>
      match bundled("wood", fam, color?=rgb) {
        Some(p) => p
        None => look("wood", "oak", color?=rgb)
      }
    Glass =>
      apply_transmissive(
        look("glass", "glass", color?=rgb, thickness?),
        opacity,
        roughness,
      )
    Paper =>
      match bundled("paper", fam, color?=rgb) {
        Some(p) => p
        None => look("paper", "paper", color?=rgb)
      }
    Textile =>
      match bundled("textile", fam, color?=rgb) {
        Some(p) => p
        None => look("textile", "fabric_weave", color?=rgb)
      }
    _ =>
      // plastic / resin (composites stay in this branch)
      if material.transparent {
        apply_transmissive(
          look("plastic", "acrylic", color?=rgb, thickness?),
          opacity,
          roughness,
        )
      } else if material.family == Some("CFRP") {
        look("plastic", "carbon_fiber", color?=rgb)
      } else {
        match texture {
          Some("fdm_skin") => look("plastic", "plastic_fdm_skin", color?=rgb)
          Some("fdm") => look("plastic", "plastic_fdm", color?=rgb)
          Some(_) => look("plastic", "plastic_rough", color?=rgb)
          None => look("plastic", "plastic", color?=rgb)
        }
      }
  }
}

///|
/// Dark finishes render as a very dark neutral grey, not an optical-void
/// black, so surface geometry stays legible.
let black_oxide_grey : String = "#2a2a2a"

///|
let ecoat_charcoal : String = "#2e2e2e"

///|
/// The surface (colour) finishes, by kind.
priv enum Surface {
  Anodized
  BlackOxide
  Dyeing
  Pvd
  Chrome
  Gold
  Nickel
  Silver
  Tin
  Zinc
  Coat
  Ecoat
}

///|
fn surface_of(f : Finish) -> Surface? {
  let table : Array[(FinishKey, Surface)] = [
    (Chemical(ANODIZED), Anodized),
    (Chemical(BLACK_OXIDE), BlackOxide),
    (Chemical(DYEING), Dyeing),
    (MetalPlating(PVD), Pvd),
    (MetalPlating(CHROME_PLATING), Chrome),
    (MetalPlating(GOLD_PLATING), Gold),
    (MetalPlating(NICKEL_PLATING), Nickel),
    (MetalPlating(SILVER_PLATING), Silver),
    (MetalPlating(TIN_PLATING), Tin),
    (MetalPlating(ZINC_PLATING), Zinc),
    (MetalPlating(VACUUM_PLATING), Coat),
    (Coating(POWDER_COAT), Coat),
    (Coating(SPRAY_PAINT), Coat),
    (Coating(ELECTROPHORESIS), Ecoat),
  ]
  for entry in table {
    if entry.0.finish() == f {
      return Some(entry.1)
    }
  }
  None
}

///|
/// Anodized look: recolour, keeping any brushed / blasted relief.
fn anodized(
  m : Material,
  rgb : RgbSpec?,
  texture : String?,
) -> PbrProperties raise MaterialError {
  if m.family == Some("aluminum") && texture is None {
    return look("metal", "aluminum_anodized", color?=rgb)
  }
  let base = metal_tex_base(m, texture)
  match rgb {
    Some(c) => base.overridden(color=c, roughness=0.3)
    None => base
  }
}

///|
/// The look a surface finish gives (pbr.py's `_SURFACE` handlers).
fn surface_look(
  kind : Surface,
  m : Material,
  rgb : RgbSpec?,
  texture : String?,
  sheen : Sheen?,
) -> PbrProperties raise MaterialError {
  match kind {
    Anodized => anodized(m, rgb, texture)
    Pvd =>
      match (rgb, texture) {
        // clear PVD: bright substrate metal
        (None, _) => metal_tex_base(m, texture)
        // keep the brushed / blasted relief
        (Some(c), Some(_)) =>
          metal_tex_base(m, texture).overridden(color=c, roughness=0.15)
        (Some(c), None) => look("coats", "metallic_coat_gloss", color=c)
      }
    BlackOxide =>
      if texture is Some(_) {
        metal_tex_base(m, texture).overridden(
          color=Str(black_oxide_grey),
          roughness=0.5,
        )
      } else {
        look("coats", "metallic_coat_matte", color=Str(black_oxide_grey))
      }
    Dyeing =>
      if m.family == Some("aluminum") {
        anodized(m, rgb, texture)
      } else {
        plain_base(m, texture, rgb, None)
      }
    Chrome => look("coats", "chrome")
    Gold => look("metal", "gold")
    Silver => look("metal", "silver")
    Nickel => look("metal", "nickel")
    // matte tin is the solderability standard
    Tin => look("metal", "tin_matte")
    Zinc => {
      // zinc plating is satin, not the glossy plain zinc
      let base = look("metal", "zinc_matte")
      match rgb {
        Some(c) => base.overridden(color=c)
        None => base
      }
    }
    Coat =>
      if sheen == Some(MATTE) {
        look("coats", "coat_matte", color?=rgb)
      } else {
        look("coats", "coat_gloss", color?=rgb)
      }
    Ecoat => {
      // black (the default / common e-coat) -> deep charcoal
      let rgb = match rgb {
        None => Str(ecoat_charcoal)
        Some(c) if Some(c) == normalize_color(Some(Named("black"))) =>
          Str(ecoat_charcoal)
        Some(c) => c
      }
      if m.family == Some("aluminum") {
        // a thin semi-transparent lacquer over anodizing: tint the metal
        metal_tex_base(m, texture).overridden(color=rgb, roughness=0.3)
      } else {
        // an opaque epoxy e-coat: a covering satin film
        look("coats", "coat_gloss", color=rgb).overridden(roughness=0.4)
      }
    }
  }
}

///|
/// Resolve a bundled three.js look for a finished material
/// (pbr.py `get_pbr_properties`). `color` is the material's own base colour,
/// used only when no surface finish covers it; bare metals ignore it.
/// `scale` / `rotation` transform a substrate texture; a textured finish's
/// or the process's own transform wins. `pbr`, if given, is returned
/// unchanged.
pub fn get_pbr_properties(
  material : Material,
  finish? : FinishSpec,
  process? : AppliedProcess,
  color? : ColorInput,
  thickness_mm? : Double,
  opacity? : Double,
  roughness? : Double,
  scale~ : (Double, Double) = (1.0, 1.0),
  rotation~ : Double = 0.0,
  pbr? : PbrProperties,
) -> PbrProperties raise MaterialError {
  if pbr is Some(p) {
    return p
  }
  let mut texture : String? = None
  let mut finish_uv : ((Double, Double), Double)? = None
  let mut surface : Surface? = None
  let mut surface_color : ColorInput? = None
  let mut surface_sheen : Sheen? = None
  let finishes = match finish {
    Some(f) => f.to_array()
    None => []
  }
  for af in finishes {
    match finish_texture(af.finish) {
      Some(t) => {
        texture = Some(t)
        finish_uv = Some((af.scale, af.rotation))
      }
      None =>
        match surface_of(af.finish) {
          Some(kind) => {
            surface = Some(kind)
            surface_color = af.color
            surface_sheen = af.sheen
          }
          None => ()
        }
    }
  }
  if texture is None && process is Some(p) {
    texture = process_texture(p.process)
    if texture == Some("fdm") && p.skin {
      // same route, different face: the solid top/bottom skin
      texture = Some("fdm_skin")
    }
  }
  let mut result = match surface {
    None =>
      plain_base(
        material,
        texture,
        normalize_color(color),
        thickness_mm,
        opacity?,
        roughness?,
      )
    Some(kind) =>
      surface_look(
        kind,
        material,
        normalize_color(surface_color),
        texture,
        surface_sheen,
      )
  }
  // the transform of whatever created the texture (a textured finish or the
  // process) wins over the material's own
  let mut scale = scale
  let mut rotation = rotation
  match (finish_uv, process) {
    (Some(uv), _) if uv != ((1.0, 1.0), 0.0) => {
      scale = uv.0
      rotation = uv.1
    }
    (_, Some(p)) => {
      let (process_uv, as_authored) = match texture {
        Some(t) if fdm_authored_pitch(t) is Some(_) => {
          let baked_rotation = result.texture_rotation.unwrap_or(0.0)
          (
            (
              fdm_scale(result, p.pitch_mm, t, mm_per_uv=p.mm_per_uv),
              p.rotation,
            ),
            (fdm_scale(result, None, t), baked_rotation),
          )
        }
        _ => ((p.scale, p.rotation), ((1.0, 1.0), 0.0))
      }
      if process_uv != as_authored {
        scale = process_uv.0
        rotation = process_uv.1
      }
    }
    _ => ()
  }
  if scale != (1.0, 1.0) || rotation != 0.0 {
    result = apply_uv(result, scale, rotation)
  }
  result
}
