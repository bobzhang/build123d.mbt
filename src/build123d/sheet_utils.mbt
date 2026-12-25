// build123d's sheet_utils.py: the parameters relating a sheet's reference
// shell to its material, the bend calculations every sheet operation shares,
// and the flat pattern's record (FaceMap, UnfoldedFace, UnfoldOutput).
// Developing the shell onto Plane.XY (`_unfold_shell`) is kernel work, in
// @topology.unfold_shell (shim/sheet_shim.cpp).

///|
/// The smallest inside radius a bend is modelled with: a fold with no gap,
/// such as a flat hem, would otherwise have legs lying on one another.
pub let min_bend_radius : Double = 1.0e-3

///|
/// How far from parallel the normals of two faces may be at their shared
/// edge before the fold between them is a kink (the sine of the angle).
pub let tangent_tolerance : Double = 1.0e-4

///|
/// Parameters relating a reference shell to its physical material (build123d
/// `SheetMetalParameters`).
#derive(Eq, Debug)
pub struct SheetMetalParameters {
  /// Sheet material thickness
  thickness : Double
  /// Default physical inside bend radius; None means the thickness
  bend_radius : Double?
  /// Neutral-axis position from the locally concave surface, from 0 to 1
  k_factor : Double
  /// The reference surface the shell represents
  sheet_surface : @enums.SheetSurface
}

///|
/// Validated sheet-metal parameters. `bend_radius` defaults to the
/// thickness, `k_factor` to 0.5, `sheet_surface` to `Inside`.
pub fn SheetMetalParameters::SheetMetalParameters(
  thickness~ : Double,
  bend_radius? : Double,
  k_factor~ : Double = 0.5,
  sheet_surface~ : @enums.SheetSurface = Inside,
) -> SheetMetalParameters raise {
  if thickness <= 0.0 {
    raise @geometry.ValueError("thickness must be positive")
  }
  match bend_radius {
    Some(r) if r < 0.0 =>
      raise @geometry.ValueError("bend_radius can't be negative")
    _ => ()
  }
  if !(k_factor >= 0.0 && k_factor <= 1.0) {
    raise @geometry.ValueError("k_factor must be between 0 and 1")
  }
  { thickness, bend_radius, k_factor, sheet_surface, }
}

///|
/// The default inside bend radius, the thickness when none was given.
pub fn SheetMetalParameters::resolved_bend_radius(
  self : SheetMetalParameters,
) -> Double {
  match self.bend_radius {
    Some(r) => r
    None => self.thickness
  }
}

///|
/// The parameters as @topology.unfold_shell takes them.
fn SheetMetalParameters::kernel(
  self : SheetMetalParameters,
) -> (Double, Double, @enums.SheetSurface) {
  (self.thickness, self.k_factor, self.sheet_surface)
}

///|
/// The signed inside and outside offsets of the material from the reference
/// shell.
pub fn material_offsets(parameters : SheetMetalParameters) -> (Double, Double) {
  let t = parameters.thickness
  match parameters.sheet_surface {
    Inside => (0.0, -t)
    Outside => (t, 0.0)
    Mid => (t / 2.0, -t / 2.0)
    Neutral => (parameters.k_factor * t, -(1.0 - parameters.k_factor) * t)
  }
}

///|
/// How far the reference surface sits from the inside face of a bend, which
/// is one face of the sheet for a positive bend and the other for a negative
/// one.
pub fn surface_offset(
  parameters : SheetMetalParameters,
  positive_bend : Bool,
) -> Double {
  let t = parameters.thickness
  match parameters.sheet_surface {
    Mid => t / 2.0
    Neutral =>
      (if positive_bend {
        parameters.k_factor
      } else {
        1.0 - parameters.k_factor
      }) *
      t
    Inside => if positive_bend { 0.0 } else { t }
    Outside => if positive_bend { t } else { 0.0 }
  }
}

///|
/// A physical inside radius as a reference-surface radius.
pub fn reference_radius(
  inside_radius : Double,
  parameters : SheetMetalParameters,
  bend_angle : Double,
) -> Double {
  let offset = surface_offset(parameters, bend_angle > 0.0)
  @cmp.maximum(inside_radius + offset, min_bend_radius)
}

///|
/// The neutral radius of a bend, from the radius of its reference face.
pub fn neutral_radius(
  source_radius : Double,
  parameters : SheetMetalParameters,
  positive_bend : Bool,
) -> Double raise {
  let inside_radius = source_radius - surface_offset(parameters, positive_bend)
  let radius = inside_radius + parameters.k_factor * parameters.thickness
  if radius <= 0.0 {
    raise @geometry.ValueError(
      "Sheet parameters produce a non-positive neutral radius",
    )
  }
  radius
}

///|
/// The length of flat sheet a bend consumes: the arc of its neutral fibre.
pub fn bend_allowance(
  inside_radius : Double,
  bend_angle : Double,
  parameters : SheetMetalParameters,
) -> Double {
  let neutral = inside_radius + parameters.k_factor * parameters.thickness
  radians(bend_angle.abs()) * neutral
}

///|
fn radians(degrees : Double) -> Double {
  degrees * @math.PI / 180.0
}

///|
fn degrees(radians : Double) -> Double {
  radians * 180.0 / @math.PI
}

///|
/// A map looked up by Face (build123d `FaceMap`): the key is the face's
/// kernel shape, so a face found again with `faces()` matches its entry
/// wherever the shell has been moved to.
struct FaceMap[T] {
  entries : Array[(@topology.Face, T)]
}

///|
#alias(new, pending_deprecated="Use `FaceMap(...)` instead")
pub fn[T] FaceMap::FaceMap() -> FaceMap[T] {
  { entries: [], }
}

///|
/// The entry for a face, or None.
pub fn[T] FaceMap::get(self : FaceMap[T], face : @topology.Face) -> T? {
  for entry in self.entries {
    if entry.0.is_partner(face) {
      return Some(entry.1)
    }
  }
  None
}

///|
/// The entry for a face (build123d `face_map[face]`).
pub fn[T] FaceMap::at(self : FaceMap[T], face : @topology.Face) -> T raise {
  match self.get(face) {
    Some(v) => v
    None => raise @geometry.ValueError("face is not in the map")
  }
}

///|
pub fn[T] FaceMap::set(
  self : FaceMap[T],
  face : @topology.Face,
  value : T,
) -> Unit {
  for i, entry in self.entries {
    if entry.0.is_partner(face) {
      self.entries[i] = (entry.0, value)
      return
    }
  }
  self.entries.push((face, value))
}

///|
pub fn[T] FaceMap::contains(self : FaceMap[T], face : @topology.Face) -> Bool {
  self.get(face) is Some(_)
}

///|
pub fn[T] FaceMap::length(self : FaceMap[T]) -> Int32 {
  self.entries.length()
}

///|
/// The entries, in the order they were made.
pub fn[T] FaceMap::values(self : FaceMap[T]) -> Array[T] {
  self.entries.map(e => e.1)
}

///|
/// The faces the entries were made for.
pub fn[T] FaceMap::faces(self : FaceMap[T]) -> Array[@topology.Face] {
  self.entries.map(e => e.0)
}

///|
/// What unfolding a sheet gives back: the flat pattern on Plane.XY and, for
/// each of its faces, what it developed from (build123d `UnfoldOutput`).
pub struct UnfoldOutput {
  flat : @topology.Shell
  face_map : FaceMap[@topology.UnfoldedFace]
}

///|
/// Develop a planar/cylindrical shell onto Plane.XY, each bend at its
/// neutral radius (build123d `Shell.unfold`).
pub fn unfold_sheet(
  sheet : @topology.Shell,
  sheet_parameters : SheetMetalParameters,
) -> UnfoldOutput raise {
  if sheet.is_empty() {
    raise @geometry.ValueError("unfold requires a non-empty Shell")
  }
  let (flat, developments) = @topology.unfold_shell(
    sheet,
    parameters=sheet_parameters.kernel(),
  )
  let face_map = FaceMap::new()
  for item in developments {
    face_map.set(item.0, item.1)
  }
  { flat, face_map, }
}
