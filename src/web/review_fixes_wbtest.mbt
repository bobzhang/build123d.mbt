// Regression tests for review findings on the gallery models.

///|
fn error_message(f : () -> @topology.Shape raise) -> String {
  let _ = f() catch { e => return message_of(e) }
  "built"
}

///|
test "tower: the inside never dips below its floor" {
  // a short tower whose wall is thicker than height / 8: just under the
  // floor's top the hollow tower is as solid as the solid one
  let p = [6.0, 25, 30, 90, 0.35, 0.2, 4]
  let hollow = tower(p)
  assert_true(hollow.is_valid())
  let solid = tower(p.mapi((i, x) => if i == 6 { 0.0 } else { x }))
  let slab = @topology.Solid::make_box(100, 100, 0.2).translate(
    v(-50, -50, 3.7),
  )
  let volume = (part : @topology.Shape) => {
    let mut sum = 0.0
    for q in part.intersect(shapes([slab])) {
      sum += q.volume()
    }
    sum
  }
  let (a, b) = (volume(hollow), volume(solid))
  assert_true((a - b).abs() < 1.0e-6 * b)
}

///|
test "knot: loops that reach the axis are refused" {
  assert_true(
    error_message(() => knot([3, 7, 15, 15, 4])).has_prefix(
      "the loops would cross the axis",
    ),
  )
  // the three passes near the axis are 2 * 2 * sin(60) = 3.46 apart
  inspect(
    error_message(() => knot([2, 3, 20, 18, 3])),
    content="the tube would run into itself where the loops pass the axis: keep it below 1.73 mm",
  )
}

///|
test "knot: the suggested p and q have no common factor" {
  inspect(
    error_message(() => knot([6, 2, 30, 12, 4])),
    content="p and q must have no common factor, or the curve closes early: try 6 and 5",
  )
}

///|
test "spring: the gap between coils is measured square to the wire" {
  // pitch 12.5 > 12 = the wire's thickness, but the coil leans
  inspect(
    error_message(() => spring([4, 12.5, 6.5, 6])),
    content="the coils would touch: the wire (12 mm thick) needs a pitch above 12.55 mm",
  )
  assert_true(spring([4, 13, 6.5, 6]).is_valid())
}

///|
test "gear: helical and herringbone gears keep the spur gear's volume" {
  let spur = gear([24, 2, 12, 30, 0, 0]).volume()
  let helical = gear([24, 2, 12, 30, 0, 1]).volume()
  let herringbone = gear([24, 2, 12, 30, 0, 2]).volume()
  assert_true((helical - spur).abs() < 1.0e-4 * spur)
  // the herringbone's ruled sections shave a little off the flanks
  assert_true((herringbone - spur).abs() < 1.5e-3 * spur)
}

///|
test "car: the door handles sit at the same height on both sides" {
  let p = [470.0, 185, 144, 0.16, 0, 34, 0, 0]
  let (length, height) = (p[0], p[2])
  let handles = car(p).filter(q => {
    let size = q.0.bounding_box().size
    q.1 == Trim &&
    (size.x - 0.04 * length).abs() < 1.0 &&
    size.z < 0.012 * height + 1.0
  })
  assert_eq(handles.length(), 4)
  let z = handles.map(q => q.0.bounding_box().center().z)
  for c in z {
    assert_true((c - z[0]).abs() < 0.1)
  }
}

///|
test "car: the suggested roof height is enough" {
  let message = (p : Array[Double]) => {
    let _ = car(p) catch { e => return message_of(e) }
    "built"
  }
  inspect(
    message([470.0, 185, 125, 0.16, 0, 40, 0, 0]),
    content="the roof needs to sit higher above the wheels: raise the height to 136.87 mm or use smaller wheels",
  )
  assert_false(
    message([470.0, 185, 136.87, 0.16, 0, 40, 0, 0]).has_prefix(
      "the roof needs",
    ),
  )
}
