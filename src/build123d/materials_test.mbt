// Ported from build123d tests/test_build_common.py (TestBuilder's material
// cases) and tests/test_materials.py (objects with a material).

///|
test "builder material reaches the output, with or without a workplane" {
  let flat = @build123d.BuildPart(b => {
    b.set_material_name("stainless")
    b.add(@build123d.Box(1, 1, 1))
  })
  let placed = @build123d.BuildPart(
    b => {
      b.set_material_name("stainless")
      b.add(@build123d.Box(1, 1, 1))
    },
    workplanes=[@geometry.Plane::xz()],
  )
  let outer = @build123d.BuildPart(b => {
    ignore(@build123d.BuildPart(n => n.add(@build123d.Box(1, 1, 1))))
    b.add(@build123d.Box(1, 1, 1))
  })
  for builder in [flat, placed] {
    assert_true(
      physical_equal(
        builder.material().unwrap(),
        builder.part().material().unwrap(),
      ),
    )
    assert_eq(
      builder.part().material().unwrap().name(),
      "Stainless_G304_ANNEALED",
    )
    // the material's colour comes with it
    assert_true(builder.part().color() is Some(_))
  }
  assert_true(outer.material() is None)
  assert_true(outer.part().material() is None)
  assert_true(outer.part().color() is None)
}

///|
test "material set on the output as the last step is kept" {
  let flat = @build123d.BuildPart(b => {
    b.add(@build123d.Box(1, 1, 1))
    b.part().set_material_name("stainless")
  })
  assert_eq(flat.part().material().unwrap().name(), "Stainless_G304_ANNEALED")
  assert_true(flat.material() is None)
}

///|
test "builder material wins over one set on the output" {
  let builder = @build123d.BuildPart(
    b => {
      b.set_material_name("stainless")
      b.add(@build123d.Box(1, 1, 1))
      b.part().set_material_name("aluminum")
    },
    workplanes=[@geometry.Plane::xz()],
  )
  assert_eq(
    builder.part().material().unwrap().name(),
    "Stainless_G304_ANNEALED",
  )
}

///|
test "builder material validation" {
  let builder = @build123d.BuildPart(b => {
    b.set_material(Some(@bd_materials.brass()))
    b.set_material(None)
    b.add(@build123d.Box(1, 1, 1))
  })
  assert_true(builder.material() is None)
  assert_true(builder.part().material() is None)
  let unknown = try {
    ignore(@build123d.BuildPart(b => b.set_material_name("unobtainium")))
    false
  } catch {
    @bd_materials.ValueError(_) => true
    _ => false
  }
  assert_true(unknown)
}

///|
test "sketch and line builders carry the material" {
  let sketch = @build123d.BuildSketch(s => {
    s.set_material_name("walnut")
    s.add(@build123d.Rectangle(1, 1))
  })
  assert_eq(sketch.material().unwrap().name(), "Hardwood_WALNUT")
  assert_eq(sketch.sketch_local().material().unwrap().name(), "Hardwood_WALNUT")
  // a sketch has no volume, so no mass
  assert_eq(sketch.sketch_local().mass(), 0.0)
  let line = @build123d.BuildLine(l => {
    l.set_material(Some(@bd_materials.copper()))
    l.add(@build123d.Line((0.0, 0.0), (1.0, 0.0)))
  })
  assert_eq(line.line().material().unwrap().name(), "Copper_C110_ANNEALED")
}

///|
test "objects take a material and mass" {
  let box = @build123d.Box(10, 20, 30)
  box.set_material(Some(@bd_materials.brass()))
  assert_true((box.mass() - 51.0).abs() < 1.0e-6)
  let sphere = @build123d.Sphere(10)
  sphere.set_material_name("walnut")
  let expected = 4.0 / 3.0 * @math.PI * 1000.0 * 640.0 * 1.0e-6
  assert_true((sphere.mass() - expected).abs() < 1.0e-6)
  // a builder's part, by the builder's material
  let built = @build123d.BuildPart(b => {
    b.set_material(Some(@bd_materials.brass()))
    b.add(@build123d.Box(10, 20, 30))
  })
  assert_true((built.part().mass() - 51.0).abs() < 1.0e-6)
}
