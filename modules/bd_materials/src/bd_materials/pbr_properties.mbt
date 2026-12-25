// The three.js PBR material record bd_materials resolves a look to: a port
// of the parts of the `threejs_materials` package (models.py PbrValues /
// PbrMaps, library.py PbrProperties, utils.py colour helpers) that
// bd_materials and build123d use. The bundled factories' data is in
// pbr_bundled.mbt.
//
// Differences from Python:
// - texture maps are references only (file names under `maps_dir`); the
//   image assets are not shipped, so `interpolate_color` of a textured look
//   uses its colour tint alone, not the tint times the texture average;
// - the variant id after `overridden` (Python `override`) / `scale` is "<name>_<8 hex>" from a
//   32-bit FNV-1a hash, not BLAKE2b, so the hex differs from Python's.

///|
/// Scalar PBR values (three.js MeshPhysicalMaterial). `color` is sRGB
/// 0..1; `emissive`, `sheen_color`, `specular_color` and `attenuation_color`
/// are linear RGB.
#derive(Default, Eq, Debug)
pub(all) struct PbrValues {
  color : Array[Double]?
  metalness : Double?
  roughness : Double?
  ior : Double?
  normal_scale : Array[Double]?
  emissive : Array[Double]?
  emissive_intensity : Double?
  transmission : Double?
  opacity : Double?
  transparent : Bool?
  alpha_test : Double?
  clearcoat : Double?
  clearcoat_roughness : Double?
  sheen : Double?
  sheen_color : Array[Double]?
  sheen_roughness : Double?
  anisotropy : Double?
  anisotropy_rotation : Double?
  specular_intensity : Double?
  specular_color : Array[Double]?
  attenuation_color : Array[Double]?
  attenuation_distance : Double?
  thickness : Double?
  iridescence : Double?
  iridescence_ior : Double?
  iridescence_thickness_range : Array[Double]?
  dispersion : Double?
  displacement_scale : Double?
  side : Int32?
}

///|
/// Texture map references (file names, relative to `maps_dir`).
#derive(Default, Eq, Debug)
pub(all) struct PbrMaps {
  color : String?
  metalness : String?
  roughness : String?
  normal : String?
  emissive : String?
  ao : String?
  opacity : String?
  clearcoat : String?
  clearcoat_roughness : String?
  clearcoat_normal : String?
  transmission : String?
  sheen_color : String?
  sheen_roughness : String?
  anisotropy : String?
  iridescence : String?
  specular_intensity : String?
  specular_color : String?
  thickness : String?
  displacement : String?
  metallic_roughness : String?
}

///|
/// No values set.
pub fn PbrValues::empty() -> PbrValues {
  Default::default()
}

///|
/// No maps set.
pub fn PbrMaps::empty() -> PbrMaps {
  Default::default()
}

///|
/// A PBR material with metadata, scalar values and texture maps
/// (threejs_materials' PbrProperties).
#derive(Debug)
pub struct PbrProperties {
  id : String
  name : String
  source : String
  url : String
  license : String
  values : PbrValues
  maps : PbrMaps
  /// the texture UV repeat (three.js textureRepeat); None: no transform
  texture_repeat : (Double, Double)?
  /// texture rotation in degrees, counterclockwise; None: no rotation
  texture_rotation : Double?
  /// whether the UVs are normalized to the part's size on export
  normalize_uvs : Bool
  /// where the texture maps live
  maps_dir : String?
}

///|
/// A PBR material from its parts (threejs_materials' `PbrProperties(...)` /
/// `from_dict`, without normalization).
#alias(new, pending_deprecated="Use `PbrProperties(...)` instead")
pub fn PbrProperties::PbrProperties(
  id : String,
  name~ : String = id,
  source~ : String = "custom",
  url~ : String = "",
  license~ : String = "",
  values~ : PbrValues = PbrValues::empty(),
  maps~ : PbrMaps = PbrMaps::empty(),
  texture_repeat? : (Double, Double),
  texture_rotation? : Double,
  normalize_uvs~ : Bool = true,
  maps_dir? : String,
) -> PbrProperties {
  {
    id,
    name,
    source,
    url,
    license,
    values,
    maps,
    texture_repeat,
    texture_rotation,
    normalize_uvs,
    maps_dir,
  }
}

///|
pub impl Show for PbrProperties with fn output(self, logger) {
  logger.write_string(
    "PbrProperties(id=\{py_str_repr(self.id)}, name=\{py_str_repr(self.name)})",
  )
}

// ---------------------------------------------------------------------------
// Colour-space helpers (utils.py)

///|
/// One linear RGB component to sRGB (0..1).
pub fn linear_to_srgb(c : Double) -> Double {
  let c = if c < 0.0 { 0.0 } else if c > 1.0 { 1.0 } else { c }
  if c <= 0.0031308 {
    c * 12.92
  } else {
    1.055 * @math.pow(c, 1.0 / 2.4) - 0.055
  }
}

///|
/// One sRGB component to linear RGB (0..1).
pub fn srgb_to_linear(c : Double) -> Double {
  if c <= 0.04045 {
    c / 12.92
  } else {
    @math.pow((c + 0.055) / 1.055, 2.4)
  }
}

///|
fn hex_value(s : String) -> Int32? {
  let mut v = 0
  for c in s {
    let d = match c {
      '0'..<='9' => c.to_int() - '0'.to_int()
      'a'..<='f' => c.to_int() - 'a'.to_int() + 10
      'A'..<='F' => c.to_int() - 'A'.to_int() + 10
      _ => return None
    }
    v = v * 16 + d
  }
  Some(v)
}

///|
/// PIL's ImageColor.getrgb for the forms bd_materials passes: "#rgb",
/// "#rgba", "#rrggbb", "#rrggbbaa" and CSS names (case-insensitive).
/// Returns bytes (r, g, b).
fn getrgb(color : String) -> (Int32, Int32, Int32) raise MaterialError {
  let s = color.to_lower()
  if s.has_prefix("#") {
    let h = s[1:].to_owned()
    match (h.length(), hex_value(h)) {
      (3, Some(_)) | (4, Some(_)) => {
        let d = fn(i : Int32) {
          let v = hex_value(h[i:i + 1].to_owned()).unwrap_or(0)
          v * 17
        }
        return (d(0), d(1), d(2))
      }
      (6, Some(v)) => return ((v >> 16) & 255, (v >> 8) & 255, v & 255)
      (8, Some(_)) => {
        let v = hex_value(h[0:6].to_owned()).unwrap_or(0)
        return ((v >> 16) & 255, (v >> 8) & 255, v & 255)
      }
      _ => ()
    }
  } else {
    match css3_code_of(s) {
      Some(v) => return ((v >> 16) & 255, (v >> 8) & 255, v & 255)
      None => ()
    }
  }
  raise ValueError("unknown color specifier: \{py_str_repr(color)}")
}

///|
/// A colour value for a PBR colour field, after the per-field decoding:
/// (r, g, b) and the alpha it carried, if any.
fn pbr_color(
  c : ColorInput,
  linear : Bool,
) -> (Array[Double], Double?) raise MaterialError {
  let decode = fn(v : Int32) {
    let x = v.to_double() / 255.0
    if linear {
      srgb_to_linear(x)
    } else {
      x
    }
  }
  match c {
    Named(s) => {
      let s = s.trim(chars=" \t\n\r").to_owned()
      if s.has_prefix("#") && s.length() == 9 {
        let (r, g, b) = getrgb(s[:7].to_owned())
        let a = match hex_value(s[7:9].to_owned()) {
          Some(a) => a.to_double() / 255.0
          None =>
            raise ValueError(
              "invalid literal for int() with base 16: \{py_str_repr(s[7:9].to_owned())}",
            )
        }
        ([decode(r), decode(g), decode(b)], Some(a))
      } else {
        let (r, g, b) = getrgb(s)
        ([decode(r), decode(g), decode(b)], None)
      }
    }
    Code(i) => pbr_color(Named(hex6(i)), linear)
    Rgb(r, g, b) => ([r, g, b], None)
    Rgba(r, g, b, a) => ([r, g, b], Some(a))
    NamedAlpha(_, _) | CodeAlpha(_, _) =>
      raise ValueError("Color tuple/list must have 3 or 4 elements, got 2")
  }
}

///|
pub impl IntoColor for RgbSpec with fn to_color_input(self) {
  match self {
    Str(s) => Named(s)
    Tuple(r, g, b) => Rgb(r, g, b)
  }
}

// ---------------------------------------------------------------------------
// Transforms

///|
/// A stable 8-hex-digit fingerprint of an override call (FNV-1a over the
/// parent id and the sorted overrides).
fn hash_override(
  parent_id : String,
  overrides : Array[(String, String)],
) -> String {
  let items = overrides.copy()
  items.sort_by((a, b) => a.0.compare(b.0))
  let text = parent_id + "|" + items.map(kv => kv.0 + "=" + kv.1).join(";")
  let mut h : UInt32 = 2166136261
  for c in text {
    h = h ^ c.to_int().reinterpret_as_uint()
    h = h * 16777619
  }
  let digits = "0123456789abcdef"
  let b = StringBuilder()
  for shift in [28, 24, 20, 16, 12, 8, 4, 0] {
    b.write_char(
      digits[((h >> shift) & 15).reinterpret_as_int()].unsafe_to_char(),
    )
  }
  b.to_string()
}

///|
fn opt_str(x : Double?) -> String {
  match x {
    Some(v) => py_repr(v)
    None => "None"
  }
}

///|
/// A new PbrProperties with value overrides (threejs_materials'
/// `override`). `color` is stored sRGB (an alpha it carries lifts into
/// `opacity` unless `opacity` is given); `emissive`, `sheen_color`,
/// `specular_color` and `attenuation_color` are stored linear (strings are
/// sRGB-decoded, tuples taken as linear).
pub fn PbrProperties::overridden(
  self : PbrProperties,
  color? : &IntoColor,
  roughness? : Double,
  metalness? : Double,
  ior? : Double,
  transmission? : Double,
  opacity? : Double,
  transparent? : Bool,
  alpha_test? : Double,
  clearcoat? : Double,
  clearcoat_roughness? : Double,
  sheen? : Double,
  sheen_color? : &IntoColor,
  sheen_roughness? : Double,
  anisotropy? : Double,
  anisotropy_rotation? : Double,
  specular_intensity? : Double,
  specular_color? : &IntoColor,
  emissive? : &IntoColor,
  emissive_intensity? : Double,
  attenuation_color? : &IntoColor,
  attenuation_distance? : Double,
  thickness? : Double,
  iridescence? : Double,
  iridescence_ior? : Double,
  dispersion? : Double,
  displacement_scale? : Double,
  side? : Int32,
) -> PbrProperties raise MaterialError {
  let keys : Array[(String, String)] = []
  let v = self.values
  let mut opacity = opacity
  let new_color = match color {
    Some(c) => {
      let (rgb, alpha) = pbr_color(c.to_color_input(), false)
      if opacity is None {
        opacity = alpha
      }
      keys.push(("color", py_tuple(rgb)))
      Some(rgb)
    }
    None => v.color
  }
  let linear = fn(
    name : String,
    c : &IntoColor?,
    old : Array[Double]?,
  ) raise MaterialError {
    match c {
      Some(c) => {
        let (rgb, _) = pbr_color(c.to_color_input(), true)
        keys.push((name, py_tuple(rgb)))
        Some(rgb)
      }
      None => old
    }
  }
  let scalar = fn(name : String, x : Double?, old : Double?) {
    match x {
      Some(_) => {
        keys.push((name, opt_str(x)))
        x
      }
      None => old
    }
  }
  let values : PbrValues = {
    color: new_color,
    metalness: scalar("metalness", metalness, v.metalness),
    roughness: scalar("roughness", roughness, v.roughness),
    ior: scalar("ior", ior, v.ior),
    normal_scale: v.normal_scale,
    emissive: linear("emissive", emissive, v.emissive),
    emissive_intensity: scalar(
      "emissive_intensity",
      emissive_intensity,
      v.emissive_intensity,
    ),
    transmission: scalar("transmission", transmission, v.transmission),
    opacity: scalar("opacity", opacity, v.opacity),
    transparent: match transparent {
      Some(t) => {
        keys.push(("transparent", t.to_string()))
        Some(t)
      }
      None => v.transparent
    },
    alpha_test: scalar("alpha_test", alpha_test, v.alpha_test),
    clearcoat: scalar("clearcoat", clearcoat, v.clearcoat),
    clearcoat_roughness: scalar(
      "clearcoat_roughness",
      clearcoat_roughness,
      v.clearcoat_roughness,
    ),
    sheen: scalar("sheen", sheen, v.sheen),
    sheen_color: linear("sheen_color", sheen_color, v.sheen_color),
    sheen_roughness: scalar(
      "sheen_roughness",
      sheen_roughness,
      v.sheen_roughness,
    ),
    anisotropy: scalar("anisotropy", anisotropy, v.anisotropy),
    anisotropy_rotation: scalar(
      "anisotropy_rotation",
      anisotropy_rotation,
      v.anisotropy_rotation,
    ),
    specular_intensity: scalar(
      "specular_intensity",
      specular_intensity,
      v.specular_intensity,
    ),
    specular_color: linear("specular_color", specular_color, v.specular_color),
    attenuation_color: linear(
      "attenuation_color",
      attenuation_color,
      v.attenuation_color,
    ),
    attenuation_distance: scalar(
      "attenuation_distance",
      attenuation_distance,
      v.attenuation_distance,
    ),
    thickness: scalar("thickness", thickness, v.thickness),
    iridescence: scalar("iridescence", iridescence, v.iridescence),
    iridescence_ior: scalar(
      "iridescence_ior",
      iridescence_ior,
      v.iridescence_ior,
    ),
    iridescence_thickness_range: v.iridescence_thickness_range,
    dispersion: scalar("dispersion", dispersion, v.dispersion),
    displacement_scale: scalar(
      "displacement_scale",
      displacement_scale,
      v.displacement_scale,
    ),
    side: match side {
      Some(s) => {
        keys.push(("side", s.to_string()))
        Some(s)
      }
      None => v.side
    },
  }
  let id = if keys.is_empty() {
    self.id
  } else {
    self.name + "_" + hash_override(self.id, keys)
  }
  { ..self, id, values, }
}

///|
/// A new PbrProperties with the texture UV transform replaced
/// (threejs_materials' `scale`): `scale(2, 2)` makes the texture appear 2x
/// larger (textureRepeat (0.5, 0.5)); `rotation` is in degrees,
/// counterclockwise; `fixed=false` keeps the raw (non-normalized) UVs.
pub fn PbrProperties::scale(
  self : PbrProperties,
  u : Double,
  v : Double,
  fixed~ : Bool = true,
  rotation~ : Double = 0.0,
) -> PbrProperties {
  let id = self.name +
    "_" +
    hash_override(self.id, [
      ("u", py_repr(u)),
      ("v", py_repr(v)),
      ("fixed", fixed.to_string()),
      ("rotation", py_repr(rotation)),
    ])
  {
    ..self,
    id,
    texture_repeat: Some((1.0 / u, 1.0 / v)),
    texture_rotation: if rotation != 0.0 {
      Some(rotation)
    } else {
      None
    },
    normalize_uvs: fixed,
  }
}

///|
/// A representative sRGB colour and alpha for CAD display
/// (threejs_materials' `interpolate_color`), rounded to 4 decimals. The
/// tint is `override_color` or the look's colour (mid-grey without one);
/// alpha is the opacity if below 1, else max(0.15, 1 - 0.7 * transmission)
/// for a transmissive look. (Python multiplies the tint by the colour
/// texture's average; the texture assets are not available here.)
pub fn PbrProperties::interpolate_color(
  self : PbrProperties,
  override_color? : &IntoColor,
) -> (Double, Double, Double, Double) raise MaterialError {
  let tint = match override_color {
    Some(c) => Some(pbr_color(c.to_color_input(), false).0)
    None => self.values.color
  }
  let (sr, sg, sb) = match tint {
    Some(t) if t.length() >= 3 => (t[0], t[1], t[2])
    _ => (0.5, 0.5, 0.5)
  }
  let mut alpha = 1.0
  match (self.values.opacity, self.values.transmission) {
    (Some(o), _) if o < 1.0 => alpha = o
    (_, Some(t)) if t > 0.0 => {
      let a = 1.0 - t * 0.7
      alpha = if a > 0.15 { a } else { 0.15 }
    }
    _ => ()
  }
  (py_round(sr, 4), py_round(sg, 4), py_round(sb, 4), py_round(alpha, 4))
}
