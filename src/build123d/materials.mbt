// build123d's Builder.material (build_common.py): a material assigned to a
// builder reaches its output when the builder's body has run, after
// anything assigned to the output itself, so the builder's own material
// wins. (This port's builders carry no label or colour of their own; the
// material's colour is set on the output by Shape.set_material.)

///|
/// Give the builder's output its material (build123d's Builder exit).
fn Core::publish_material(self : Core) -> Unit raise {
  if self.material is Some(_) {
    self.obj.set_material(self.material)
  }
}

///|
/// build123d's `Builder.material` setter given a name, resolved through
/// `bd_materials.resolve`.
fn Core::set_material_name(self : Core, name : String) -> Unit raise {
  self.material = Some(@bd_materials.resolve(name))
}

///|
/// The material assigned to the builder's output object.
pub fn BuildPart::material(self : BuildPart) -> @bd_materials.FinishedMaterial? {
  self.core.material
}

///|
/// Assign a material to the builder's output object (None clears it).
pub fn BuildPart::set_material(
  self : BuildPart,
  material : @bd_materials.FinishedMaterial?,
) -> Unit {
  self.core.material = material
}

///|
/// Assign a material to the builder's output object by name.
pub fn BuildPart::set_material_name(
  self : BuildPart,
  name : String,
) -> Unit raise {
  self.core.set_material_name(name)
}

///|
/// The material assigned to the builder's output object.
pub fn BuildSketch::material(
  self : BuildSketch,
) -> @bd_materials.FinishedMaterial? {
  self.core.material
}

///|
/// Assign a material to the builder's output object (None clears it). It
/// reaches `sketch_local`.
pub fn BuildSketch::set_material(
  self : BuildSketch,
  material : @bd_materials.FinishedMaterial?,
) -> Unit {
  self.core.material = material
}

///|
/// Assign a material to the builder's output object by name.
pub fn BuildSketch::set_material_name(
  self : BuildSketch,
  name : String,
) -> Unit raise {
  self.core.set_material_name(name)
}

///|
/// The material assigned to the builder's output object.
pub fn BuildLine::material(self : BuildLine) -> @bd_materials.FinishedMaterial? {
  self.core.material
}

///|
/// Assign a material to the builder's output object (None clears it).
pub fn BuildLine::set_material(
  self : BuildLine,
  material : @bd_materials.FinishedMaterial?,
) -> Unit {
  self.core.material = material
}

///|
/// Assign a material to the builder's output object by name.
pub fn BuildLine::set_material_name(
  self : BuildLine,
  name : String,
) -> Unit raise {
  self.core.set_material_name(name)
}
