// build123d's material integration (bd_materials.FinishedMaterial):
// Shape.material, its setter (which also sets the shape's colour from the
// material's PBR look), Shape.mass, and the assembly side (build123d's
// Compound children inheriting their nearest ancestor's material, and an
// assembly's mass summed over its children).

///|
impl ShapeLike with fn material(self) {
  data_of(self).material
}

///|
/// build123d's `material` setter: assign a FinishedMaterial (or None), and
/// colour the shape with the material's PBR colour (`pbr.interpolate_color()`).
impl ShapeLike with fn set_material(self, material) {
  data_of(self).material = material
  match material {
    Some(m) => {
      let (r, g, b, a) = m.pbr().interpolate_color()
      self.set_color(Some(@geometry.Color::new(r, g, b, alpha=a)))
    }
    None => ()
  }
}

///|
/// build123d's `material` setter given a name: resolved through
/// `bd_materials.resolve` (each assignment builds a fresh FinishedMaterial).
impl ShapeLike with fn set_material_name(self, name) {
  self.set_material(Some(@bd_materials.resolve(name)))
}

///|
/// build123d's `UNITS_PER_KILOGRAM`.
fn units_per_kilogram(unit : @enums.MeasureUnit) -> Double raise {
  match unit {
    G => 1000.0
    KG => 1.0
    LB => 1000.0 / 453.59237
    _ => raise value_error("\{unit.value()} is not a mass unit")
  }
}

///|
/// build123d's `compute_mass` once the volume is known: density (kg/m³)
/// converted into mass_unit / length_unit³, times the volume. A zero volume
/// is massless whatever the material; no material is a ValueError. (A zero
/// density, which build123d also warns about, gives 0.)
fn mass_of_volume(
  volume : Double,
  material : @bd_materials.FinishedMaterial?,
  mass_unit : @enums.MeasureUnit,
  length_unit : @enums.MeasureUnit,
) -> Double raise {
  if volume == 0.0 {
    return 0.0
  }
  let density_kg_m3 = match material {
    Some(m) => m.material.density
    None => raise value_error("Shape's density is missing")
  }
  if density_kg_m3 == 0.0 {
    return 0.0
  }
  let per_meter = match length_unit.units_per_meter() {
    Some(u) => u
    None => raise value_error("\{length_unit.value()} is not a length unit")
  }
  let density = density_kg_m3 *
    units_per_kilogram(mass_unit) /
    (per_meter * per_meter * per_meter)
  volume * density
}

///|
/// The volume a mass is taken over: build123d's `volume` property, which for
/// a closed (manifold) Shell is the volume it encloses.
fn mass_volume(shape : Shape) -> Double raise {
  match shape {
    Shell(s) =>
      if s.is_manifold() {
        Solid::from_shell(s).volume()
      } else {
        0.0
      }
    _ => shape.volume()
  }
}

///|
/// build123d's `mass(mass_unit=G, length_unit=MM)`: the shape's volume
/// times its material's density, in `mass_unit` with the model read in
/// `length_unit`. An empty or volumeless shape (Vertex, Edge, Face, open
/// Shell) has no mass; a solid without a material raises ValueError.
impl ShapeLike with fn mass(
  self,
  mass_unit? : @enums.MeasureUnit,
  length_unit? : @enums.MeasureUnit,
) {
  if self.is_empty() {
    return 0.0
  }
  mass_of_volume(
    mass_volume(self.as_shape()),
    self.material(),
    mass_unit.unwrap_or(G),
    length_unit.unwrap_or(MM),
  )
}

// ---------------------------------------------------------------------------
// Assemblies (build123d's Compound with children)

///|
/// The assembly's own material (its shape's).
pub fn Assembly::material(self : Assembly) -> @bd_materials.FinishedMaterial? {
  self.shape.material()
}

///|
/// Assign the assembly's material; children without one of their own take
/// it (see `material_of`).
pub fn Assembly::set_material(
  self : Assembly,
  material : @bd_materials.FinishedMaterial?,
) -> Unit raise {
  self.shape.set_material(material)
}

///|
/// Assign the assembly's material by name (`bd_materials.resolve`).
pub fn Assembly::set_material_name(
  self : Assembly,
  name : String,
) -> Unit raise {
  self.shape.set_material_name(name)
}

///|
/// The material every node uses, in pre-order (as `pre_order`): its own, or
/// that of its nearest ancestor with one (build123d's `Shape.material`
/// walking up the parent chain).
pub fn Assembly::node_materials(
  self : Assembly,
) -> Array[@bd_materials.FinishedMaterial?] {
  let nodes = self.pre_order()
  let out : Array[@bd_materials.FinishedMaterial?] = []
  for entry in nodes {
    let (node, parent) = entry
    out.push(
      match node.shape.material() {
        Some(m) => Some(m)
        None => if parent >= 0 { out[parent] } else { None }
      },
    )
  }
  out
}

///|
/// The material of a shape in this assembly: its own, else its nearest
/// ancestor's. As build123d's getter, an inherited material is cached on the
/// shape, so later lookups are a straight read. None when the shape is not in
/// the assembly or nothing above it has a material.
pub fn Assembly::material_of(
  self : Assembly,
  shape : &AnyShape,
) -> @bd_materials.FinishedMaterial? {
  let data = shape.shape_data()
  let materials = self.node_materials()
  for i, entry in self.pre_order() {
    let (node, _) = entry
    if physical_equal(node.shape.shape_data(), data) {
      if data.material is None {
        data.material = materials[i]
      }
      return materials[i]
    }
  }
  None
}

///|
/// build123d's `Compound.mass` of an assembly: the sum over its children,
/// each with its own material or, without one, its nearest ancestor's. A
/// node without children is massed over its own shape.
pub fn Assembly::mass(
  self : Assembly,
  mass_unit~ : @enums.MeasureUnit = G,
  length_unit~ : @enums.MeasureUnit = MM,
) -> Double raise {
  fn walk(
    node : Assembly,
    inherited : @bd_materials.FinishedMaterial?,
  ) -> Double raise {
    let material = match node.shape.material() {
      Some(m) => Some(m)
      None => inherited
    }
    if node.children.is_empty() {
      if node.shape.is_empty() {
        return 0.0
      }
      return mass_of_volume(
        mass_volume(node.shape),
        material,
        mass_unit,
        length_unit,
      )
    }
    let mut total = 0.0
    for child in node.children {
      total += walk(child, material)
    }
    total
  }

  walk(self, None)
}
