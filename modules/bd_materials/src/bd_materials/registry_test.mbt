// Ported from bd_materials tests/test_registry.py.

///|
test "names cover families and grades" {
  let names = @bd_materials.material_names()
  assert_eq(names.length(), 61 + @bd_materials.all_materials().length())
  assert_eq(names.length(), 156)
  let seen : Map[String, Bool] = Map([])
  for n in names {
    seen.set(n, true)
  }
  assert_eq(seen.length(), names.length())
  assert_eq(names[0:5].to_owned(), [
    "abs", "abs_flame_retardant", "abs_generic", "alloy_steel", "alloysteel.g52100_hardened_low_tempered",
  ])
  assert_eq(names[names.length() - 3:].to_owned(), [
    "walnut", "woven", "woven_generic",
  ])
}

///|
test "every name resolves" {
  for name in @bd_materials.material_names() {
    let fm = @bd_materials.resolve(name)
    assert_true(fm.material.density > 0.0)
  }
}

///|
test "every material reachable by grade name and canonical name" {
  for m in @bd_materials.all_materials() {
    assert_true(physical_equal(@bd_materials.resolve(m.name).material, m))
    let canonical = @bd_materials.canonical_name(m)
    assert_true(physical_equal(@bd_materials.resolve(canonical).material, m))
  }
}

///|
test "resolve matches the family call" {
  let cases : Array[(String, @bd_materials.FinishedMaterial)] = [
    ("aluminum", @bd_materials.aluminum()),
    ("oak", @bd_materials.oak()),
    ("Alu_G7075_T6", @bd_materials.aluminum(grade=G7075_T6)),
    ("hardwood_oak", @bd_materials.hardwood(grade=OAK)),
  ]
  for case in cases {
    let (name, expected) = case
    assert_eq(@bd_materials.resolve(name).repr(), expected.repr())
    assert_true(
      physical_equal(@bd_materials.resolve(name).material, expected.material),
    )
  }
}

///|
test "lookup is case, space and separator insensitive" {
  for name in ["ALUMINUM", "  Aluminum  ", "aluminum"] {
    assert_eq(@bd_materials.resolve(name).material.name, "Alu_G6061_T6")
  }
  for name in ["mild_steel", "mild steel", "Mild-Steel"] {
    assert_eq(@bd_materials.resolve(name).material.family, Some("mild_steel"))
  }
}

///|
test "trailing underscore stripped from family name" {
  assert_eq(@bd_materials.resolve("abs").material.name, "ABS_GENERIC")
  assert_true(!@bd_materials.material_names().contains("abs_"))
  assert_eq(@bd_materials.factory("abs").name, "abs_")
}

///|
test "each lookup is a fresh instance" {
  let first = @bd_materials.resolve("aluminum")
  let second = @bd_materials.resolve("aluminum")
  assert_true(!physical_equal(first, second))
  first.color = Some(Named("red"))
  assert_eq(second.color, None)
}

///|
test "factory returns the uncalled family function" {
  let fm = @bd_materials.factory("aluminum").call(
    finish=@bd_materials.anodize("blue"),
  )
  assert_eq(
    fm.repr(),
    @bd_materials.aluminum(finish=@bd_materials.anodize("blue")).repr(),
  )
  // an argument the family function does not take is a TypeError
  let bad = raises(() => @bd_materials.factory("aluminum").call(color="red"))
  match bad {
    Some(TypeError(msg)) =>
      assert_eq(msg, "aluminum() got an unexpected keyword argument 'color'")
    _ => fail("expected a TypeError")
  }
}

///|
test "factory grade name takes the same arguments" {
  let fm = @bd_materials.factory("Alu_G7075_T6").call(density=2790)
  assert_eq(fm.material.name, "Alu_G7075_T6")
  assert_eq(fm.material.density, 2790.0)
  assert_eq(@bd_materials.resolve("Alu_G7075_T6").material.density, 2810.0)
}

///|
test "objects pass through resolve" {
  let fm = @bd_materials.aluminum(finish=@bd_materials.brushed())
  assert_true(physical_equal(@bd_materials.resolve(fm), fm))
  let wrapped = @bd_materials.resolve(fm.material)
  assert_true(physical_equal(wrapped.material, fm.material))
  assert_eq(wrapped.finish, None)
}

///|
test "unknown names suggest the closest and point at the listing" {
  let cases = [
    (
      "alumnium",
      "unknown material 'alumnium' -- did you mean aluminum / titanium? (bd_materials.material_names() lists all 156)",
    ),
    (
      "zzzzzz",
      "unknown material 'zzzzzz' (bd_materials.material_names() lists all 156)",
    ),
    (
      "MyAlloy",
      "unknown material 'MyAlloy' (bd_materials.material_names() lists all 156)",
    ),
    (
      "stainles",
      "unknown material 'stainles' -- did you mean stainless / castable? (bd_materials.material_names() lists all 156)",
    ),
    (
      "oak_",
      "unknown material 'oak_' -- did you mean oak? (bd_materials.material_names() lists all 156)",
    ),
    (
      "pla_cf",
      "unknown material 'pla_cf' -- did you mean pps_cf / pla / petg_cf? (bd_materials.material_names() lists all 156)",
    ),
  ]
  for case in cases {
    let (name, message) = case
    match (raises(() => @bd_materials.resolve(name))) {
      Some(ValueError(msg)) => assert_eq(msg, message)
      _ => fail("expected a ValueError for \{name}")
    }
  }
}

///|
test "finished material exposes the material name" {
  let fm = @bd_materials.aluminum(finish=@bd_materials.brushed())
  assert_eq(fm.name(), "Alu_G6061_T6")
  assert_eq(fm.material.name, "Alu_G6061_T6")
}

///|
test "canonical name of a finished material names the grade" {
  assert_eq(
    @bd_materials.canonical_name(@bd_materials.resolve("aluminum")),
    "Alu_G6061_T6",
  )
  assert_eq(
    @bd_materials.canonical_name(
      @bd_materials.aluminum(finish=@bd_materials.brushed()),
    ),
    "Alu_G6061_T6",
  )
}

///|
test "canonical name rejects a custom material" {
  let custom = @bd_materials.custom_metal("MyAlloy", 4200)
  match (raises(() => @bd_materials.canonical_name(custom))) {
    Some(ValueError(msg)) =>
      assert_eq(
        msg, "'MyAlloy' is not a catalog material (user-defined materials have no registry entry), so it has no name resolve() would accept",
      )
    _ => fail("expected a ValueError")
  }
}
