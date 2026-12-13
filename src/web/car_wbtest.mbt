///|
test "the car builds in every style, every part valid" {
  for
    c in [
      [470.0, 185, 144, 0.16, 0, 34, 0, 0],
      [470.0, 185, 144, 0.16, 0, 34, 1, 1],
      [475.0, 192, 162, 0.2, 0, 35, 2, 0],
      [540.0, 210, 175, 0.24, 0, 40, 0, 1],
      [380.0, 160, 135, 0.1, 0, 28, 1, 0],
    ] {
    let t0 = @env.now()
    let parts = car(c) catch { e => fail(message_of(e)) }
    let ms = @env.now() - t0
    for q in parts {
      assert_true(q.0.is_valid())
      // nothing overshoots below the ground
      // nothing overshoots below the ground
      assert_true(q.0.bounding_box().min.z > -0.5)
    }
    let count = (f : Finish) => parts.filter(q => q.1 == f).length()
    assert_eq(count(Rubber), 4)
    assert_eq(count(Alloy), 4)
    assert_eq(count(Lamp), 2)
    assert_eq(count(TailLamp), 2)
    // 4 wheel caps, 4 well liners, 4 door handles and the intake
    assert_eq(count(Trim), 13)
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
    message([380.0, 185, 200, 0.16, 0, 50, 0, 0]),
    content=(
      #|wheels of radius 50 mm don't fit a car 380 mm long; the largest that fit are about 46.66 mm
    ),
  )
  assert_true(
    message([470.0, 185, 125, 0.16, 0, 40, 0, 0]).has_prefix("the roof needs"),
  )
  assert_true(
    message([470.0, 185, 144, 0.5, 0.12, 34, 0, 0]).has_prefix(
      "the cabin doesn't fit",
    ),
  )
}
