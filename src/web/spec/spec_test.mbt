///|
test "every model is well formed" {
  let ids = []
  for m in @spec.models {
    assert_false(ids.contains(m.id))
    ids.push(m.id)
    assert_true(m.params.length() <= @spec.max_params)
    for p in m.params {
      // the default is a value the page can show
      assert_eq(p.snap(p.default), p.default)
      match p.kind {
        Range(min~, max~, step~) => {
          assert_true(min < max && step > 0.0)
          assert_true(p.default >= min && p.default <= max)
        }
        Choice(options) => assert_true(options.length() >= 2)
      }
    }
    for d in m.dimensions {
      assert_true(d.axis >= 0 && d.axis < 3)
      assert_true(m.params[d.param].kind is Range(_))
    }
  }
  assert_eq(ids, [
    "plate", "spring", "gear", "tower", "vase", "knot", "elbow", "car",
  ])
}

///|
test "snap keeps values in range and on the step" {
  guard @spec.find("spring") is Some((1, spring)) else { fail("no spring") }
  let wire = spring.params[3]
  assert_eq(wire.snap(100.0), 6.0)
  assert_eq(wire.snap(-1.0), 0.5)
  assert_eq(wire.snap(1.63), 1.6)
  assert_eq(wire.snap(0.0 / 0.0), 1.6)
  guard @spec.find("gear") is Some((_, gear)) else { fail("no gear") }
  assert_eq(gear.params[5].snap(7.0), 2.0)
  assert_eq(gear.params[5].snap(-3.0), 0.0)
  assert_eq(gear.accept([24.0, 2, 12, 20, 6]), None)
  assert_eq(
    gear.accept([24.4, 2.1, 12, 20, 6, 1]),
    Some([24.0, 2, 12, 20, 6, 1]),
  )
}
