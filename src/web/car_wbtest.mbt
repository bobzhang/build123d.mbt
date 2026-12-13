///|
test "the car builds in every style, every part valid" {
  for c in [
    [420.0, 180, 125, 0.36, 0, 34, 0, 1],
    [420.0, 180, 125, 0.36, 0, 34, 1, 0],
    [400.0, 175, 135, 0.4, -0.04, 32, 2, 0],
    [520.0, 220, 170, 0.3, 0.1, 40, 1, 1],
    [320.0, 150, 115, 0.3, 0, 26, 0, 0],
  ] {
    let t0 = @env.now()
    let parts = car(c) catch { e => fail(message_of(e)) }
    let ms = @env.now() - t0
    for q in parts {
      assert_true(q.0.is_valid())
    }
    let count = (f : Finish) => parts.filter(q => q.1 == f).length()
    // 4 tyres; 4 rims and hubs plus 2 lamp rings and 2 exhausts
    assert_eq(count(Rubber), 4)
    assert_eq(count(Chrome), 12)
    assert_eq(count(Lamp), 2)
    assert_eq(count(TailLamp), 2)
    assert_true(count(Glass) >= 1)
    println("car \{c}: \{ms} ms, \{parts.length()} parts")
  }
}

///|
test "the car explains what doesn't fit" {
  let message = (p : Array[Double]) => {
    let _ = car(p) catch { e => return message_of(e) }
    "built"
  }
  inspect(
    message([320.0, 180, 125, 0.36, 0, 40, 0, 1]),
    content="wheels of radius 40 mm don't fit a car 320 mm long; the largest that fit are about 28.63 mm",
  )
  assert_true(message([420.0, 180, 110, 0.36, 0, 40, 0, 1]).has_prefix("the roof needs"))
  assert_true(message([420.0, 180, 125, 0.5, 0.12, 34, 0, 1]).has_prefix("the cabin doesn't fit"))
}
