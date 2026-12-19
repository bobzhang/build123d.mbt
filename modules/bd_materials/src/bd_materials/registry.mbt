// bd_materials/registry.py: name -> material lookup, the string entry point
// to the catalog.
//
// Two disjoint key sets, both derived from the catalog (the entries are
// generated into catalog.mbt): family names, every family / species function
// (`aluminum`, `mild_steel`, `oak`, `pla`, ...; `abs_` is keyed `abs`), at
// its default grade; and grade names, every material's own name
// (`alu_g7075_t6`, `hardwood_oak`, ...). Names match case-insensitively,
// with spaces and hyphens read as underscores. The registry stores
// factories, not instances: each `resolve` builds a new FinishedMaterial.
//
// Python's `factory(name)` returns the family function itself; here it is a
// `Factory` whose `call` takes the family function's per-part arguments
// (a grade cannot be passed: a grade name binds it).

///|
/// The per-part arguments a factory call passes on.
priv struct FactoryArgs {
  finish : FinishSpec?
  process : AppliedProcess?
  density : Double?
  color : ColorInput?
  thickness_mm : Double?
  opacity : Double?
  roughness : Double?
  scale : (Double, Double)?
  rotation : Double?
}

///|
/// One catalog entry: a family function, with its grade bound when the key
/// names a grade.
pub struct Factory {
  /// the family function's name ("aluminum", "abs_")
  name : String
  /// the per-part arguments it accepts
  params : Array[String]
  priv run : (FactoryArgs) -> FinishedMaterial raise MaterialError
}

///|
/// Call the family function with these per-part arguments; one it does not
/// take is a TypeError, as in Python.
pub fn Factory::call(
  self : Factory,
  finish? : &IntoFinish,
  process? : &IntoProcess,
  density? : Double,
  color? : &IntoColor,
  thickness_mm? : Double,
  opacity? : Double,
  roughness? : Double,
  scale? : (Double, Double),
  rotation? : Double,
) -> FinishedMaterial raise MaterialError {
  let given = [
    ("finish", finish is Some(_)),
    ("process", process is Some(_)),
    ("density", density is Some(_)),
    ("color", color is Some(_)),
    ("thickness_mm", thickness_mm is Some(_)),
    ("opacity", opacity is Some(_)),
    ("roughness", roughness is Some(_)),
    ("scale", scale is Some(_)),
    ("rotation", rotation is Some(_)),
  ]
  for entry in given {
    if entry.1 && !self.params.contains(entry.0) {
      raise TypeError(
        "\{self.name}() got an unexpected keyword argument '\{entry.0}'",
      )
    }
  }
  (self.run)({
    finish: into_finish(finish),
    process: into_process(process),
    density,
    color: into_color(color),
    thickness_mm,
    opacity,
    roughness,
    scale,
    rotation,
  })
}

///|
/// Fold a user-supplied name to its registry key.
fn normalize_name(name : String) -> String {
  name
  .trim(chars=" \t\n\r\u{0b}\u{0c}")
  .to_owned()
  .to_lower()
  .replace_all(old=" ", new="_")
  .replace_all(old="-", new="_")
}

///|
/// Built once on first use: it stores functions and constructs no material.
let registry : Map[String, Factory] = {
  let m : Map[String, Factory] = Map([])
  for entry in registry_entries() {
    let (key, name, params, run) = entry
    m.set(key, { name, params, run, })
  }
  m
}

///|
/// Every name `resolve` accepts, sorted.
pub fn material_names() -> Array[String] {
  let names = registry.keys().collect()
  names.sort_by(lex_compare)
  names
}

///|
/// The family function a material name stands for, un-called; a grade name
/// gives the family function with its grade bound. An unknown name is a
/// ValueError naming the closest known names.
pub fn factory(name : String) -> Factory raise MaterialError {
  let key = normalize_name(name)
  match registry.get(key) {
    // (a copy of the argument list, so a caller cannot change the registry's)
    Some(f) => { ..f, params: f.params.copy(), }
    None => {
      let suggestions = get_close_matches(key, material_names(), 3, 0.6)
      let hint = if suggestions.length() > 0 {
        " -- did you mean \{suggestions.join(" / ")}?"
      } else {
        ""
      }
      raise ValueError(
        "unknown material \{py_str_repr(name)}\{hint} (bd_materials.material_names() lists all \{registry.length()})",
      )
    }
  }
}

///|
/// Anything `resolve` normalizes to a FinishedMaterial: a material name, a
/// FinishedMaterial (passed through) or a bare Material (wrapped).
pub(open) trait IntoFinishedMaterial {
  fn to_finished_material(Self) -> FinishedMaterial raise MaterialError
}

///|
pub impl IntoFinishedMaterial for String with fn to_finished_material(self) {
  factory(self).call()
}

///|
pub impl IntoFinishedMaterial for FinishedMaterial with fn to_finished_material(
  self,
) {
  self
}

///|
pub impl IntoFinishedMaterial for Material with fn to_finished_material(self) {
  FinishedMaterial::make(self)
}

///|
/// Resolve a material name to a fresh FinishedMaterial (`resolve("aluminum")`
/// is `aluminum()`, `resolve("Alu_G7075_T6")` that grade); a FinishedMaterial
/// passes through unchanged and a bare Material is wrapped.
pub fn resolve(
  material : &IntoFinishedMaterial,
) -> FinishedMaterial raise MaterialError {
  material.to_finished_material()
}

///|
/// The catalog name of a material, as accepted back by `resolve`: always the
/// grade name. A material that is not in the catalog (a `custom_*` one) is a
/// ValueError.
pub fn canonical_name(material : &MaterialLike) -> String raise MaterialError {
  let name = material.to_material().name
  if !registry.contains(normalize_name(name)) {
    raise ValueError(
      "\{py_str_repr(name)} is not a catalog material (user-defined materials have no registry entry), so it has no name resolve() would accept",
    )
  }
  name
}

///|
/// A Material or a FinishedMaterial (whose material is meant).
pub(open) trait MaterialLike {
  fn to_material(Self) -> Material
}

///|
pub impl MaterialLike for Material with fn to_material(self) {
  self
}

///|
pub impl MaterialLike for FinishedMaterial with fn to_material(self) {
  self.material
}

///|
/// Python's string ordering: lexicographic by code point.
fn lex_compare(a : String, b : String) -> Int32 {
  let ca = a.to_array()
  let cb = b.to_array()
  let n = if ca.length() < cb.length() { ca.length() } else { cb.length() }
  for i in 0..<n {
    let c = ca[i].compare(cb[i])
    if c != 0 {
      return c
    }
  }
  ca.length().compare(cb.length())
}

// ---------------------------------------------------------------------------
// difflib.get_close_matches

///|
/// The total size of the matching blocks of SequenceMatcher(None, a, b)
/// (no junk: the names are far shorter than the 200 items of autojunk).
fn matching_size(a : Array[Char], b : Array[Char]) -> Int32 {
  let b2j : Map[Char, Array[Int32]] = Map([])
  for j, c in b {
    match b2j.get(c) {
      Some(js) => js.push(j)
      None => b2j.set(c, [j])
    }
  }
  fn longest(
    alo : Int32,
    ahi : Int32,
    blo : Int32,
    bhi : Int32,
  ) -> (Int32, Int32, Int32) {
    let mut besti = alo
    let mut bestj = blo
    let mut bestsize = 0
    let mut j2len : Map[Int32, Int32] = Map([])
    for i in alo..<ahi {
      let newj2len : Map[Int32, Int32] = Map([])
      match b2j.get(a[i]) {
        Some(js) =>
          for j in js {
            if j < blo {
              continue
            }
            if j >= bhi {
              break
            }
            let k = j2len.get(j - 1).unwrap_or(0) + 1
            newj2len.set(j, k)
            if k > bestsize {
              besti = i - k + 1
              bestj = j - k + 1
              bestsize = k
            }
          }
        None => ()
      }
      j2len = newj2len
    }
    (besti, bestj, bestsize)
  }

  fn blocks(alo : Int32, ahi : Int32, blo : Int32, bhi : Int32) -> Int32 {
    let (i, j, k) = longest(alo, ahi, blo, bhi)
    if k == 0 {
      return 0
    }
    let mut total = k
    if alo < i && blo < j {
      total += blocks(alo, i, blo, j)
    }
    if i + k < ahi && j + k < bhi {
      total += blocks(i + k, ahi, j + k, bhi)
    }
    total
  }

  blocks(0, a.length(), 0, b.length())
}

///|
/// Python's difflib.get_close_matches(word, possibilities, n, cutoff): the
/// best `n` candidates scoring at least `cutoff`, best first (ties: the
/// larger string first).
fn get_close_matches(
  word : String,
  possibilities : Array[String],
  n : Int32,
  cutoff : Double,
) -> Array[String] {
  let b = word.to_array()
  let scored : Array[(Double, String)] = []
  for x in possibilities {
    let a = x.to_array()
    let total = a.length() + b.length()
    let ratio = if total == 0 {
      1.0
    } else {
      2.0 * matching_size(a, b).to_double() / total.to_double()
    }
    if ratio >= cutoff {
      scored.push((ratio, x))
    }
  }
  scored.sort_by((p, q) => {
    let c = q.0.compare(p.0)
    if c != 0 {
      c
    } else {
      lex_compare(q.1, p.1)
    }
  })
  scored.iter().take(n).map(p => p.1).collect()
}
