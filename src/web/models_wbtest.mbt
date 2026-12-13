///|
/// Each model's default parameters, as web/app.js gives them.
let defaults : Array[Array[Double]] = [
  [60, 40, 10, 5, 1.5, 8, 10],
  [8, 6, 15, 1.6],
  [24, 2, 12, 20, 6, 1],
  [6, 25, 120, 90, 0.35, 0.2, 2],
  [120, 30, 45, 16, 22, 2],
  [3, 7, 30, 12, 4],
  [12, 2, 40, 90, 30, 6],
]

///|
fn check_model(index : Int, p : Array[Double]) -> Unit raise {
  let t0 = @env.now()
  let part = build_model(index, p)
  let ms = @env.now() - t0
  println(
    "model \{index} \{p}: \{ms} ms, valid \{part.is_valid()}, solids \{part.solids().length()}, faces \{part.faces().length()}, volume \{part.volume()}",
  )
  assert_true(part.is_valid())
  let (_, tris) = part.tessellate(
    @cmp.maximum(part.bounding_box().diagonal() * 1.5e-3, 1.0e-3),
    angular_tolerance=0.3,
  )
  println("  meshed in \{@env.now() - t0 - ms} ms, \{tris.length()} triangles")
  // the knot is two half-tubes
  assert_eq(part.solids().length(), if index == 5 { 2 } else { 1 })
}

///|
test "every model builds a valid solid" {
  for i, p in defaults {
    check_model(i, p)
  }
}

///|
test "knot volume is the tube's: pi r^2 times the curve's length" {
  // the (2, 3) and (3, 7) knots of radii 30 and 12 are 443.3 and 781.4 long
  let pi = @math.PI
  assert_true((build_model(5, [2, 3, 30, 12, 4]).volume() - pi * 16.0 * 443.3).abs() < 30.0)
  assert_true((build_model(5, [3, 7, 30, 12, 4]).volume() - pi * 16.0 * 781.4).abs() < 30.0)
}

///|
test "model variants" {
  check_model(2, [24, 2, 12, 20, 6, 0]) // spur
  check_model(2, [24, 2, 12, 30, 6, 2]) // herringbone
  check_model(2, [9, 3, 10, 15, 3, 1]) // few teeth: root below base
  check_model(2, [60, 1, 8, 20, 10, 1]) // many teeth
  check_model(3, [3, 25, 90, 360, 0.5, -0.2, 0]) // solid triangle
  check_model(3, [12, 25, 90, 0, 0, 0.4, 3])
  check_model(4, [120, 30, 45, 16, 22, 0])
  check_model(5, [2, 3, 30, 12, 4]) // trefoil
  check_model(5, [5, 8, 30, 10, 2.5])
  check_model(5, [7, 9, 40, 15, 2])
  check_model(6, [12, 2, 40, 0, 30, 4])
  check_model(6, [12, 2, 40, 180, 30, 8])
  check_model(1, [3, 10, 10, 2])
  check_model(2, [24, 2, 12, 20, 0, 1]) // no bore
}
