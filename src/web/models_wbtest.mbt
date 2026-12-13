///|
/// Each solid model's default parameters (spec/spec.mbt; the car, an
/// assembly, has its own tests).
let defaults : Array[Array[Double]] = @spec.models
  .filter(m => m.id != "car")
  .map(m => m.defaults())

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

///|
/// The part's bounding box, for every model (the car's parts together).
fn model_box(index : Int32, p : Array[Double]) -> @geometry.BoundBox raise {
  let parts = model_parts(index, p)
  let whole : @topology.Shape = if parts.length() == 1 {
    parts[0].0
  } else {
    Compound(
      @topology.Compound::new(parts.map(q => q.0 as &@topology.AnyShape)),
    )
  }
  whole.bounding_box(optimal=true)
}

///|
test "dimension labels measure what they say" {
  // the page draws each dimension along the part's bounding box and shows
  // its parameter there, so at the defaults the two must agree
  for i, m in @spec.models {
    let p = m.defaults()
    let box = model_box(i, p)
    let size = [box.size.x, box.size.y, box.size.z]
    for d in m.dimensions {
      let value = p[d.param]
      match d.span {
        Whole =>
          if (size[d.axis] - value).abs() > 1.0e-3 * value + 0.05 {
            fail(
              "\{m.id}: \{m.params[d.param].name} is \{value}, the box \{size[d.axis]}",
            )
          }
        FromMin =>
          if value > size[d.axis] + 0.05 {
            fail("\{m.id}: \{m.params[d.param].name} is longer than the box")
          }
      }
    }
  }
}

///|
test "the worker snaps parameters to the spec's ranges" {
  // a boss taller than the slider allows is snapped down to 40, and a
  // hole radius between steps to the nearest step
  guard @spec.models[0].accept([60, 40, 10, 5.2, 1.5, 8, 99]) is Some(p) else {
    fail("not accepted")
  }
  assert_eq(p[6], 40.0)
  assert_eq(p[3], 5.0)
  assert_true(build_model(0, p).is_valid())
}
