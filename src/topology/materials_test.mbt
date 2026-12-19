// Ported from build123d tests/test_materials.py: mass and volume with
// materials, material properties, assignment by name, assemblies and
// material inheritance.

///|
let box_volume : Double = 10.0 * 20.0 * 30.0

///|
let sphere_volume : Double = 4.0 / 3.0 * @math.PI * 1000.0

///|
/// The expected mass by an independent route: density (kg/m³) converted to
/// mass_unit / length_unit³ through metres per length unit and kilograms per
/// mass unit.
fn expected_mass(
  volume : Double,
  density_kg_m3 : Double,
  length_unit : String,
  mass_unit : String,
) -> Double {
  let m_per_unit = match length_unit {
    "mm" => 0.001
    "m" => 1.0
    _ => 0.0254
  }
  let kg_per_unit = match mass_unit {
    "g" => 0.001
    "kg" => 1.0
    _ => 453.59237 / 1000.0
  }
  volume *
  (density_kg_m3 * (m_per_unit * m_per_unit * m_per_unit) / kg_per_unit)
}

///|
fn approx(a : Double, b : Double, places~ : Int32 = 6) -> Bool {
  (a - b).abs() < 0.5 * @math.pow(10.0, -places.to_double())
}

///|
fn brass_box() -> @topology.Solid raise {
  let box = @topology.Solid::make_box(10, 20, 30)
  box.set_material(Some(@bd_materials.brass()))
  box
}

///|
fn walnut_sphere() -> @topology.Solid raise {
  let sphere = @topology.Solid::make_sphere(10)
  sphere.set_material(Some(@bd_materials.walnut()))
  sphere
}

///|
let brass_density : Double = 8500.0

///|
let walnut_density : Double = 640.0

///|
test "densities are the catalog's" {
  assert_eq(@bd_materials.brass().material.density, brass_density)
  assert_eq(@bd_materials.walnut().material.density, walnut_density)
}

///|
test "mass without a material raises" {
  let box = @topology.Solid::make_box(10, 20, 30)
  let message = try {
    ignore(box.mass())
    ""
  } catch {
    @geometry.ValueError(m) => m
    _ => "other"
  }
  assert_eq(message, "Shape's density is missing")
}

///|
test "volume and mass in g, kg and lb" {
  let box = brass_box()
  let sphere = walnut_sphere()
  assert_true(approx(box.volume(), box_volume))
  assert_true(approx(sphere.volume(), sphere_volume))
  assert_true(
    approx(box.mass(), expected_mass(box_volume, brass_density, "mm", "g")),
  )
  assert_true(approx(box.mass(), 51.0))
  assert_true(
    approx(
      sphere.mass(),
      expected_mass(sphere_volume, walnut_density, "mm", "g"),
    ),
  )
  assert_true(
    approx(
      box.mass(mass_unit=KG, length_unit=M),
      expected_mass(box_volume, brass_density, "m", "kg"),
    ),
  )
  assert_true(
    approx(
      sphere.mass(mass_unit=KG, length_unit=M),
      expected_mass(sphere_volume, walnut_density, "m", "kg"),
    ),
  )
  assert_true(
    approx(
      box.mass(mass_unit=LB, length_unit=IN),
      expected_mass(box_volume, brass_density, "in", "lb"),
    ),
  )
  assert_true(
    approx(
      sphere.mass(mass_unit=LB, length_unit=IN),
      expected_mass(sphere_volume, walnut_density, "in", "lb"),
    ),
  )
}

///|
test "a closed shell masses as the solid it bounds" {
  let shell = brass_box().shell()
  shell.set_material(Some(@bd_materials.brass()))
  assert_true(
    approx(shell.mass(), expected_mass(box_volume, brass_density, "mm", "g")),
  )
  // a face has no volume, so no mass, material or not
  assert_eq(brass_box().faces()[0].mass(), 0.0)
}

///|
test "finish does not change mass; custom density scales it" {
  let box = @topology.Solid::make_box(10, 20, 30)
  box.set_material(Some(@bd_materials.brass(finish=@bd_materials.brushed())))
  assert_true(
    approx(box.mass(), expected_mass(box_volume, brass_density, "mm", "g")),
  )
  box.set_material(Some(@bd_materials.custom_metal("myalloy", 1234.0)))
  assert_true(approx(box.mass(), expected_mass(box_volume, 1234.0, "mm", "g")))
  assert_eq(box.material().unwrap().material.density, 1234.0)
  assert_eq(box.material().unwrap().material.name, "myalloy")
}

///|
test "density zero gives zero mass" {
  let box = @topology.Solid::make_box(1, 1, 1)
  box.set_material(Some(@bd_materials.brass(density=0.0)))
  assert_eq(box.mass(), 0.0)
}

///|
test "material properties" {
  let box = brass_box()
  let mat = box.material().unwrap().material
  assert_eq(mat.density, brass_density)
  let ts = mat.tensile_strength.unwrap()
  assert_true(ts.min <= ts.max)
  let e = mat.modulus_of_elasticity.unwrap()
  assert_true(e.min <= e.max)
  let melt = mat.melting_temperature.unwrap()
  assert_true(melt.min <= melt.max)
  assert_eq(
    walnut_sphere().material().unwrap().material.density,
    walnut_density,
  )
  let pc = @topology.Solid::make_box(1, 1, 1)
  pc.set_material(Some(@bd_materials.pc()))
  assert_eq(pc.material().unwrap().material.density, 1200.0)
  assert_true(
    pc.material().unwrap().material.glass_transition_temperature is Some(_),
  )
  // the brass look
  let pbr = box.material().unwrap().pbr()
  assert_eq(pbr.values.color.unwrap().length(), 3)
  assert_eq(pbr.values.metalness, Some(1.0))
  assert_eq(pbr.values.roughness, Some(0.0))
}

///|
test "material by name" {
  let box = @topology.Solid::make_box(10, 20, 30)
  box.set_material_name("brass")
  assert_eq(
    @bd_materials.canonical_name(box.material().unwrap()),
    "Brass_C360_HALF_HARD",
  )
  let by_factory = brass_box()
  assert_true(approx(box.mass(), by_factory.mass()))
  for
    name in [
      "brass", "Brass", "BRASS", "brass_c360_half_hard", "Brass-C360-half hard",
    ] {
    let b = @topology.Solid::make_box(1, 1, 1)
    b.set_material_name(name)
    assert_eq(
      @bd_materials.canonical_name(b.material().unwrap()),
      "Brass_C360_HALF_HARD",
    )
  }
  let family = @topology.Solid::make_box(1, 1, 1)
  family.set_material_name("walnut")
  assert_eq(
    @bd_materials.canonical_name(family.material().unwrap()),
    "Hardwood_WALNUT",
  )
  let grade = @topology.Solid::make_box(1, 1, 1)
  grade.set_material_name("alu_g6061_t6")
  assert_eq(
    @bd_materials.canonical_name(grade.material().unwrap()),
    "Alu_G6061_T6",
  )
  // an unknown name raises and leaves the material unset
  let unknown = try {
    family.set_material_name("unobtainium")
    false
  } catch {
    @bd_materials.ValueError(_) => true
    _ => false
  }
  assert_true(unknown)
}

///|
test "each assignment by name is a fresh instance" {
  let first = @topology.Solid::make_box(1, 1, 1)
  first.set_material_name("brass")
  let second = @topology.Solid::make_box(1, 1, 1)
  second.set_material_name("brass")
  assert_true(
    !physical_equal(first.material().unwrap(), second.material().unwrap()),
  )
  first.material().unwrap().scale = (2.0, 2.0)
  assert_eq(second.material().unwrap().scale, (1.0, 1.0))
}

///|
test "assigning a material sets the shape's colour" {
  let box = @topology.Solid::make_box(1, 1, 1)
  box.set_material_name("brass")
  let (r, g, b, a) = box.material().unwrap().pbr().interpolate_color()
  let c = box.color().unwrap().to_array()
  assert_true(approx(c[0], r, places=5))
  assert_true(approx(c[1], g, places=5))
  assert_true(approx(c[2], b, places=5))
  assert_true(approx(c[3], a, places=5))
  // clearing the material keeps the colour it brought
  box.set_material(None)
  assert_true(box.material() is None)
  assert_true(box.color() is Some(_))
}

///|
test "copies carry the material" {
  let box = brass_box()
  let moved = box.moved(@geometry.Location::pos(x=5))
  assert_true(
    physical_equal(moved.material().unwrap(), box.material().unwrap()),
  )
  assert_true(approx(moved.mass(), box.mass()))
}

///|
test "texture transforms and the pbr override guard" {
  let fm = @bd_materials.brass()
  assert_eq(fm.scale, (1.0, 1.0))
  assert_eq(fm.rotation, 0.0)
  let scaled = @bd_materials.FinishedMaterial::new(
    @bd_materials.brass().material,
    scale=(2.0, 3.0),
    rotation=45.0,
  )
  assert_eq(scaled.scale, (2.0, 3.0))
  assert_eq(scaled.rotation, 45.0)
  let r = @bd_materials.FinishedMaterial::new(
    @bd_materials.brass().material,
    scale=(2.0, 2.0),
    rotation=30.0,
  ).repr()
  assert_true(r.contains("scale=(2.0, 2.0)"))
  assert_true(r.contains("rotation=30.0"))
  let guarded = try {
    ignore(
      @bd_materials.FinishedMaterial::new(
        @bd_materials.brass().material,
        pbr=@bd_materials.brass().pbr(),
        scale=(2.0, 2.0),
      ),
    )
    false
  } catch {
    @bd_materials.ValueError(_) => true
    _ => false
  }
  assert_true(guarded)
}

// --- assemblies (build123d's Compound with children) ---

///|
fn blocks() -> (@topology.Solid, @topology.Solid, Double) raise {
  let brass_block = @topology.Solid::make_box(10, 10, 10)
  brass_block.set_material(Some(@bd_materials.brass()))
  let walnut_block = @topology.Solid::make_box(10, 10, 10)
  walnut_block.set_material(Some(@bd_materials.walnut()))
  (brass_block, walnut_block, brass_block.mass() + walnut_block.mass())
}

///|
test "assembly children keep their own materials" {
  let (brass_block, walnut_block, expected) = blocks()
  let assembly = @topology.Assembly::new(
    [
      @topology.Assembly::leaf(brass_block),
      @topology.Assembly::leaf(walnut_block),
    ],
    label="assembly",
  )
  assert_true(approx(assembly.mass(), expected))
  assert_true(approx(expected, 8.5 + 0.64))
}

///|
test "a child without a material inherits" {
  let (brass_block, _, expected) = blocks()
  let plain = @topology.Solid::make_box(10, 10, 10)
  let assembly = @topology.Assembly::new(
    [@topology.Assembly::leaf(brass_block), @topology.Assembly::leaf(plain)],
    label="assembly",
  )
  assembly.set_material(Some(@bd_materials.walnut()))
  assert_true(approx(assembly.mass(), expected))
}

///|
test "nested assemblies" {
  let (brass_block, walnut_block, expected) = blocks()
  let inner = @topology.Assembly::new(
    [@topology.Assembly::leaf(walnut_block)],
    label="inner",
  )
  let outer = @topology.Assembly::new(
    [@topology.Assembly::leaf(brass_block), inner],
    label="outer",
  )
  assert_true(approx(outer.mass(), expected))
}

///|
test "a compound without children uses its own material" {
  let (brass_block, _, _) = blocks()
  let compound = @topology.Compound::new([
    @topology.Solid::make_box(10, 10, 10),
    @topology.Solid::make_box(10, 10, 10),
  ])
  compound.set_material(Some(@bd_materials.brass()))
  assert_true(approx(compound.mass(), 2.0 * brass_block.mass()))
  assert_true(
    approx(@topology.Assembly::leaf(compound).mass(), 2.0 * brass_block.mass()),
  )
}

///|
test "material inherited from an ancestor" {
  let part = @topology.Solid::make_box(1, 1, 1)
  let assembly = @topology.Assembly::new(
    [@topology.Assembly::leaf(part)],
    label="assembly",
  )
  assembly.set_material(Some(@bd_materials.brass()))
  assert_true(part.material() is None)
  let inherited = assembly.material_of(part)
  assert_true(physical_equal(inherited.unwrap(), assembly.material().unwrap()))
  // the walk caches the result so the next lookup is a straight read
  assert_true(
    physical_equal(part.material().unwrap(), assembly.material().unwrap()),
  )
}

///|
test "own material wins over the ancestor's" {
  let walnut = @bd_materials.walnut()
  let part = @topology.Solid::make_box(1, 1, 1)
  part.set_material(Some(walnut))
  let assembly = @topology.Assembly::new(
    [@topology.Assembly::leaf(part)],
    label="assembly",
  )
  assembly.set_material(Some(@bd_materials.brass()))
  assert_true(physical_equal(assembly.material_of(part).unwrap(), walnut))
  let materials = assembly.node_materials()
  assert_eq(materials.length(), 2)
  assert_true(physical_equal(materials[1].unwrap(), walnut))
}

///|
test "no material anywhere in the tree" {
  let part = @topology.Solid::make_box(1, 1, 1)
  let assembly = @topology.Assembly::new(
    [@topology.Assembly::leaf(part)],
    label="assembly",
  )
  assert_true(assembly.material_of(part) is None)
  assert_true(part.material() is None)
}
