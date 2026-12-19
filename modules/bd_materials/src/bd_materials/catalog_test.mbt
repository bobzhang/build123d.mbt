// Ported from bd_materials tests/test_catalog.py (catalog + PBR smoke
// tests) and the README's printed tables.

///|
fn close(a : Double, b : Double) -> Bool {
  (a - b).abs() <= 1.0e-9 * (1.0 + b.abs())
}

///|
fn pair_close(p : (Double, Double)?, u : Double, v : Double) -> Bool {
  match p {
    Some((a, b)) => close(a, u) && close(b, v)
    None => false
  }
}

///|
test "catalog size and unique names" {
  let all = @bd_materials.all_materials()
  assert_eq(all.length(), 95)
  let names = all.map(m => m.name)
  let seen : Map[String, Bool] = Map([])
  for n in names {
    seen.set(n, true)
  }
  assert_eq(seen.length(), 95)
  assert_eq(names[0], "Alu_G6061_T6")
  assert_eq(names[94], "Leather_GENERIC")
}

///|
test "category in taxonomy" {
  for m in @bd_materials.all_materials() {
    assert_true(@bd_materials.Category::all().contains(m.category))
    assert_true(m.category != Generic)
  }
}

///|
test "mass scales linearly with volume" {
  for m in @bd_materials.all_materials() {
    assert_true(m.mass(1000) > 0.0)
    assert_true(close(m.mass(2000), 2.0 * m.mass(1000)))
  }
  // README: aluminum 6061 at 8000 mm³
  assert_true(close(@bd_materials.aluminum().material.mass(8000), 21.6))
}

///|
test "family function returns finished material" {
  let fm = @bd_materials.aluminum()
  assert_true(fm.material.category == Metal)
  assert_eq(fm.material.family, Some("aluminum"))
  assert_eq(fm.name(), "Alu_G6061_T6")
}

///|
test "density override is per part" {
  let default = @bd_materials.aluminum().material.density
  let overridden = @bd_materials.aluminum(density=1234).material
  assert_eq(overridden.density, 1234.0)
  assert_eq(@bd_materials.aluminum().material.density, default)
  // the catalog entry is shared, the override a copy
  assert_true(
    physical_equal(
      @bd_materials.aluminum().material,
      @bd_materials.Alu::G6061_T6.material(),
    ),
  )
  assert_true(
    !physical_equal(overridden, @bd_materials.Alu::G6061_T6.material()),
  )
}

///|
test "finish and process are mutually exclusive" {
  let r = raises(() => {
    @bd_materials.aluminum(
      finish=@bd_materials.anodize("black"),
      process=@bd_materials.machined(),
    )
  })
  assert_true(r is Some(ValueError(_)))
}

///|
test "pbr override excludes other look inputs" {
  let look = @bd_materials.aluminum().pbr()
  let r = raises(() => {
    @bd_materials.FinishedMaterial::new(
      @bd_materials.aluminum().material,
      color="red",
      pbr=look,
    )
  })
  assert_true(r is Some(ValueError(_)))
  let r2 = raises(() => {
    @bd_materials.FinishedMaterial::new(
      @bd_materials.brass().material,
      pbr=look,
      scale=(2, 2),
    )
  })
  assert_true(r2 is Some(ValueError(_)))
}

///|
test "README tables: str of a material" {
  assert_eq(
    @bd_materials.aluminum().material.to_string(),
    (
      #|Alu_G6061_T6
      #|  # mechanical properties
      #|  density                 2700 kg/m³
      #|  hardness                85 to 100 HB
      #|  modulus_of_elasticity   66 to 70 GPa
      #|  poisson_ratio           0.32 to 0.35
      #|  shear_modulus           25 to 28 GPa
      #|  shear_strength          200 to 210 MPa
      #|  tensile_strength        290 to 320 MPa
      #|  yield_strength          240 to 280 MPa
      #|  # thermal properties
      #|  max_service_temp        80 to 120 °C
      #|  melting_temperature     570 to 660 °C
      #|  specific_heat_capacity  875 to 950 J/(kg·K)
      #|  thermal_conductivity    130 to 180 W/(m·K)
      #|  thermal_expansion       2.2e-05 to 2.4e-05 1/K
    ),
  )
  assert_eq(
    @bd_materials.pla(grade=CARBON_FILLED).material.to_string(),
    (
      #|PLA_CARBON_FILLED
      #|  # mechanical properties
      #|  density                       1250 kg/m³
      #|  elongation_at_break           1 to 3 %
      #|  hardness                      80 to 88 Shore D
      #|  modulus_of_elasticity         4 to 7 GPa
      #|  poisson_ratio                 0.35 to 0.4
      #|  shear_modulus                 2 to 3.5 GPa
      #|  shear_strength                30 to 50 MPa
      #|  tensile_strength              40 to 65 MPa
      #|  yield_strength                40 to 55 MPa
      #|  # thermal properties
      #|  glass_transition_temperature  55 to 65 °C
      #|  heat_deflection_temperature   55 to 70 °C
      #|  max_service_temp              55 to 65 °C
      #|  specific_heat_capacity        1500 to 1700 J/(kg·K)
      #|  thermal_conductivity          0.15 to 0.3 W/(m·K)
      #|  thermal_expansion             2.5e-05 to 5e-05 1/K
    ),
  )
  assert_eq(
    @bd_materials.maple().material.to_string(),
    (
      #|Hardwood_MAPLE
      #|  # mechanical properties
      #|  compressive_strength_parallel  48 to 60 MPa
      #|  density                        705 kg/m³
      #|  janka_hardness                 5500 to 7000 N
      #|  modulus_of_elasticity          11 to 14 GPa
      #|  modulus_of_rupture             95 to 120 MPa
      #|  # thermal properties
      #|  specific_heat_capacity         1200 to 1700 J/(kg·K)
      #|  thermal_conductivity           0.12 to 0.18 W/(m·K)
    ),
  )
  assert_eq(
    @bd_materials.paper().material.to_string(),
    (
      #|Paper_OFFICE
      #|  # mechanical properties
      #|  areal_density           70 to 90 g/m²
      #|  density                 800 kg/m³
      #|  tensile_strength        20 to 60 MPa
      #|  thickness               0.09 to 0.12 mm
      #|  # thermal properties
      #|  specific_heat_capacity  1300 to 1400 J/(kg·K)
      #|  thermal_conductivity    0.05 to 0.1 W/(m·K)
    ),
  )
}

///|
test "str shows n/a and missing" {
  assert_eq(
    @bd_materials.tpu().material.to_string(),
    (
      #|TPU_SHORE_95A
      #|  # mechanical properties
      #|  density                       1200 kg/m³
      #|  elongation_at_break           300 to 700 %
      #|  hardness                      93 to 97 Shore A
      #|  modulus_of_elasticity         0.007 to 0.1 GPa
      #|  poisson_ratio                 0.45 to 0.49
      #|  shear_modulus                 0.002 to 0.035 GPa
      #|  shear_strength                10 to 30 MPa
      #|  tensile_strength              25 to 55 MPa
      #|  yield_strength                n/a
      #|  # thermal properties
      #|  glass_transition_temperature  -40 to -20 °C
      #|  heat_deflection_temperature   n/a
      #|  max_service_temp              70 to 90 °C
      #|  specific_heat_capacity        1700 to 1900 J/(kg·K)
      #|  thermal_conductivity          0.15 to 0.25 W/(m·K)
      #|  thermal_expansion             0.00012 to 0.0002 1/K
    ),
  )
  let x = @bd_materials.custom_metal(
      "X",
      100,
      hardness=@bd_materials.not_suitable(),
    ).material
  assert_eq(
    x.to_string(),
    (
      #|X
      #|  # mechanical properties
      #|  density                 100 kg/m³
      #|  hardness                n/a
      #|  modulus_of_elasticity   missing
      #|  poisson_ratio           missing
      #|  shear_modulus           missing
      #|  shear_strength          missing
      #|  tensile_strength        missing
      #|  yield_strength          missing
      #|  # thermal properties
      #|  max_service_temp        missing
      #|  melting_temperature     missing
      #|  specific_heat_capacity  missing
      #|  thermal_conductivity    missing
      #|  thermal_expansion       missing
    ),
  )
}

///|
test "repr of finished materials" {
  assert_eq(
    @bd_materials.aluminum(finish=@bd_materials.anodize("blue")).repr(),
    "FinishedMaterial(Alu_G6061_T6, finish=AppliedFinish(finish=Finish(name='Anodized', notes='typical colors: natural, black, gray, gold, rose gold, red, blue, champagne, brown, purple, green, orange'), color='blue', sheen=None, scale=(1.0, 1.0), rotation=0.0))",
  )
  assert_eq(
    @bd_materials.pla(color="red", process=@bd_materials.fdm()).repr(),
    "FinishedMaterial(PLA_GENERIC, color='red', process=AppliedProcess(process=<Process.FDM: 'fdm'>, scale=(1.0, 1.0), rotation=0.0, pitch_mm=0.2, skin=False, mm_per_uv=1.0))",
  )
  assert_eq(
    @bd_materials.pmma(color="clear", thickness_mm=3.0).repr(),
    "FinishedMaterial(PMMA_GENERIC, color='clear', thickness_mm=3.0)",
  )
  assert_eq(
    @bd_materials.paper().repr(),
    "FinishedMaterial(Paper_OFFICE, color='white')",
  )
  assert_eq(
    @bd_materials.aluminum(finish=[
      @bd_materials.brushed(),
      @bd_materials.anodize("black"),
    ]).repr(),
    "FinishedMaterial(Alu_G6061_T6, finish=[AppliedFinish(finish=Finish(name='Brushed', notes=None), color=None, sheen=None, scale=(1.0, 1.0), rotation=0.0), AppliedFinish(finish=Finish(name='Anodized', notes='typical colors: natural, black, gray, gold, rose gold, red, blue, champagne, brown, purple, green, orange'), color='black', sheen=None, scale=(1.0, 1.0), rotation=0.0)])",
  )
  assert_eq(
    @bd_materials.hardwood(grade=OAK, scale=(2.0, 2.0), rotation=30.0).repr(),
    "FinishedMaterial(Hardwood_OAK, scale=(2.0, 2.0), rotation=30.0)",
  )
  // the bare Process spelling reads as that route's defaults
  assert_eq(
    @bd_materials.pla(process=@bd_materials.Process::FDM).repr(),
    "FinishedMaterial(PLA_GENERIC, process=AppliedProcess(process=<Process.FDM: 'fdm'>, scale=(1.0, 1.0), rotation=0.0, pitch_mm=None, skin=False, mm_per_uv=1.0))",
  )
  assert_eq(
    @bd_materials.felt().material.repr(),
    "TextileMaterial(name='Felt_GENERIC', density=120, family='felt', transparent=False, areal_density=Range(min=200, max=400), thickness=Range(min=2, max=4), tensile_strength=Range(min=2, max=10), thermal_conductivity=Range(min=0.04, max=0.08), specific_heat_capacity=Range(min=1300, max=1700))",
  )
}

///|
test "range basics" {
  let r = @bd_materials.Range::new(10, 20)
  assert_eq(r.value_at(0.5), 15.0)
  assert_eq(r.value_at(0), 10.0)
  assert_eq(r.value_at(1.5), 25.0)
  let bad = raises(() => @bd_materials.Range::new(3, 2))
  assert_true(bad is Some(ValueError(_)))
  assert_true(@bd_materials.not_suitable().is_not_suitable())
  assert_eq(r.repr(), "Range(min=10, max=20)")
}

// --- custom_<category> user-defined materials ---

///|
test "custom material builds" {
  let built : Array[(@bd_materials.Category, @bd_materials.FinishedMaterial)] = [
    (Metal, @bd_materials.custom_metal("X", 4500, tensile_strength=900)),
    (Plastic, @bd_materials.custom_plastic("X", 1100, color="red")),
    (
      Resin,
      @bd_materials.custom_resin(
        "X",
        1150,
        hardness=80,
        hardness_scale="Shore A",
      ),
    ),
    (Glass, @bd_materials.custom_glass("X", 2500, thickness_mm=6)),
    (
      Wood,
      @bd_materials.custom_wood("X", 650, janka_hardness=4000, scale=(2, 2)),
    ),
    (Paper, @bd_materials.custom_paper("X", 700, areal_density=250)),
    (Textile, @bd_materials.custom_textile("X", 400, color="blue")),
  ]
  for entry in built {
    let (category, fm) = entry
    assert_true(fm.material.category == category)
    assert_true(fm.material.mass(1_000_000) > 0.0)
    // each resolves a three.js look through its category branch
    ignore(fm.pbr())
  }
}

///|
test "custom scalar becomes exact range" {
  let m = @bd_materials.custom_metal(
      "C",
      8000,
      tensile_strength=500,
      yield_strength=@bd_materials.Range::new(300, 420),
      hardness=@bd_materials.not_suitable(),
    ).material
  assert_eq(m.tensile_strength, Some(@bd_materials.Range::exact(500)))
  assert_eq(m.yield_strength, Some(@bd_materials.Range::new(300, 420)))
  assert_eq(m.shear_strength, None)
  match m.hardness {
    Some(h) => assert_true(physical_equal(h, @bd_materials.not_suitable()))
    None => fail("hardness should be NOT_SUITABLE")
  }
}

///|
test "custom matches direct construction" {
  let built = @bd_materials.custom_metal(
      "C",
      8000,
      tensile_strength=500,
      yield_strength=@bd_materials.Range::new(300, 420),
    ).material
  let direct = @bd_materials.Material::new(
    Metal,
    "C",
    8000,
    family="stainless",
    tensile_strength=@bd_materials.Range::new(500, 500),
    yield_strength=@bd_materials.Range::new(300, 420),
    hardness_scale="HB",
  )
  assert_eq(built.repr(), direct.repr())
  assert_eq(
    built.repr(),
    "MetalMaterial(name='C', density=8000, family='stainless', transparent=False, tensile_strength=Range(min=500, max=500), modulus_of_elasticity=None, shear_modulus=None, poisson_ratio=None, specific_heat_capacity=None, max_service_temp=None, thermal_expansion=None, thermal_conductivity=None, yield_strength=Range(min=300, max=420), shear_strength=None, hardness=None, hardness_scale='HB', melting_temperature=None)",
  )
  // a field the category does not have is refused
  let bad = raises(() => {
    @bd_materials.Material::new(
      Wood,
      "W",
      600,
      tensile_strength=@bd_materials.Range::exact(1),
    )
  })
  assert_true(bad is Some(TypeError(_)))
}

///|
test "custom material accepts pbr override" {
  let look = @bd_materials.aluminum().pbr()
  let fm = @bd_materials.custom_wood("W", 650, pbr=look)
  assert_true(physical_equal(fm.pbr(), look))
  assert_true(fm.repr().contains("pbr=<override>"))
}

// --- applicability (README section 8) ---

///|
test "typical finishes and materials" {
  assert_eq(
    @bd_materials.typical_finishes(@bd_materials.aluminum().material).map(f => {
      f.name
    }),
    [
      "Bead Blast", "Brushed", "Fine Sanding", "Smooth machining (Ra1.6µm)", "Anodized",
      "Chemical conversion coat (Chem film)", "Electrically conductive oxidation",
      "Dyeing", "Chrome plating", "Gold plating", "Nickel plating", "Silver plating",
      "Tin plating", "PVD (Physical Vapor Deposition)", "Vacuum plating", "Powder coat",
      "Electrophoresis", "Spray painting", "Laser engraving", "Etching", "Silkscreen",
    ],
  )
  assert_eq(
    @bd_materials.typical_finishes(@bd_materials.oak()).map(f => f.name),
    [
      "Fine Sanding", "Smooth machining (Ra1.6µm)", "Spray painting", "Laser engraving",
    ],
  )
  assert_eq(
    @bd_materials.typical_materials(@bd_materials.Chemical::ANODIZED).map(m => {
      m.name
    }),
    [
      "Alu_G6061_T6", "Alu_G7075_T6", "Alu_G5052_H32", "Alu_G2A12_T4", "Alu_ALSI10MG_AS_BUILT",
      "Alu_G2024_AEROSPACE", "Titanium_GR5_ANNEALED", "Titanium_TC4_AS_BUILT",
    ],
  )
  // a Finish or an AppliedFinish names the same table entry
  assert_eq(
    @bd_materials.typical_materials(@bd_materials.anodize("blue")).length(),
    8,
  )
  assert_eq(
    @bd_materials.typical_materials(@bd_materials.Marking::LASER_ENGRAVING).length(),
    95,
  )
  assert_eq(
    @bd_materials.typical_materials(@bd_materials.MetalPlating::ZINC_PLATING).length(),
    16,
  )
}

///|
/// The error a call raises, if any (Python's pytest.raises).
fn[T] raises(
  f : () -> T raise @bd_materials.MaterialError,
) -> @bd_materials.MaterialError? {
  try {
    ignore(f())
    None
  } catch {
    e => Some(e)
  }
}
