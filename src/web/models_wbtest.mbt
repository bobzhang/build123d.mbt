///|
/// Each solid model's default parameters (spec/spec.mbt; the car, an
/// assembly, has its own tests).
let defaults : Array[Array[Double]] = @spec.models
  .filter(m => m.id != "car")
  .map(m => m.defaults())

///|
fn check_model(index : Int32, p : Array[Double]) -> Unit raise {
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
  assert_true(
    (build_model(5, [2, 3, 30, 12, 4]).volume() - pi * 16.0 * 443.3).abs() <
    30.0,
  )
  assert_true(
    (build_model(5, [3, 7, 30, 12, 4]).volume() - pi * 16.0 * 781.4).abs() <
    30.0,
  )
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

///|
test "the glTF export is a well-formed .glb with a material per finish" {
  let parts = model_parts(7, @spec.models[7].defaults())
  let mesh = show(parts, 0.35)
  let file = glb(mesh, "#a3111c")
  let u32 = (at : Int32) => {
    file[at].to_int() |
    (file[at + 1].to_int() << 8) |
    (file[at + 2].to_int() << 16) |
    (file[at + 3].to_int() << 24)
  }
  assert_eq(u32(0), 0x46546C67)
  assert_eq(u32(4), 2)
  assert_eq(u32(8), file.length())
  let json_length = u32(12)
  assert_eq(u32(16), 0x4E4F534A)
  let json = @utf8.decode(file[20:20 + json_length])
  let doc = @json.parse(json)
  guard doc is Object(top) else { fail("not an object") }
  guard top.get("materials") is Some(Array(materials)) else {
    fail("no materials")
  }
  // a material per finish the car uses
  let finishes : Array[Int32] = []
  for q in parts {
    if !finishes.contains(q.1) {
      finishes.push(q.1)
    }
  }
  assert_true(finishes.length() > 4)
  assert_eq(materials.length(), finishes.length())
  guard top.get("meshes") is Some(Array([Object(m)])) else { fail("no mesh") }
  guard m.get("primitives") is Some(Array(primitives)) else {
    fail("no primitives")
  }
  assert_eq(primitives.length(), parts.length())
  // the binary chunk holds what the buffer says
  let bin_at = 20 + json_length
  assert_eq(u32(bin_at + 4), 0x004E4942)
  guard top.get("buffers") is Some(Array([Object(b)])) else {
    fail("no buffer")
  }
  guard b.get("byteLength") is Some(Number(n, ..)) else { fail("no length") }
  assert_true(u32(bin_at) >= n.to_int())
  assert_eq(bin_at + 8 + u32(bin_at), file.length())
}

///|
test "a draft (a slider being dragged) is meshed coarser" {
  // the spring and the knot are the slowest to mesh: most of their build
  for i in [1, 5] {
    let parts = model_parts(i, @spec.models[i].defaults())
    let full = show(parts, 0.35)
    let draft = show(
      model_parts(i, @spec.models[i].defaults()),
      0.35,
      draft=true,
    )
    assert_true(draft.triangles.length() * 2 < full.triangles.length())
    assert_true(draft.groups.length() == full.groups.length())
  }
}

///|
test "the glTF positions' bounds are those of the 32-bit floats written" {
  // the spring's coordinates are rarely exact as 32-bit floats
  let mesh = show(model_parts(1, @spec.models[1].defaults()), 0.35)
  let file = glb(mesh, "#c9a227")
  let u32 = (at : Int32) => {
    file[at].to_int() |
    (file[at + 1].to_int() << 8) |
    (file[at + 2].to_int() << 16) |
    (file[at + 3].to_int() << 24)
  }
  let json_length = u32(12)
  let doc = @json.parse(@utf8.decode(file[20:20 + json_length]))
  guard doc is Object(top) &&
    top.get("accessors") is Some(Array(accessors)) &&
    accessors[0] is Object(position) &&
    position.get("min") is Some(Array(min)) &&
    position.get("max") is Some(Array(max)) else {
    fail("no position bounds")
  }
  // the floats in the binary chunk, as the reader sees them
  let bin = 20 + json_length + 8
  let lo = [1.0e300, 1.0e300, 1.0e300]
  let hi = [-1.0e300, -1.0e300, -1.0e300]
  for i in 0..<mesh.vertices.length() {
    let bits = u32(bin + 4 * i).reinterpret_as_uint()
    let x = Float::reinterpret_from_uint(bits).to_double()
    lo[i % 3] = lo[i % 3].min(x)
    hi[i % 3] = hi[i % 3].max(x)
  }
  for k in 0..<3 {
    guard min[k] is Number(a, ..) && max[k] is Number(b, ..) else {
      fail("not numbers")
    }
    assert_eq(a, lo[k])
    assert_eq(b, hi[k])
  }
}

///|
test "a glTF export takes the swatch picked, or the model's colour" {
  assert_eq(paint_of(@spec.models[0], -1), @spec.models[0].color)
  assert_eq(paint_of(@spec.models[0], 0x2f5fd0), "#2f5fd0")
  assert_eq(paint_of(@spec.models[0], 0x00000a), "#00000a")
}

///|
test "a draft left on show is meshed again in full for glTF" {
  let params = @spec.models[1].defaults()
  rebuild(1, params, draft=true)
  guard current.val is Some(last) else { fail("nothing built") }
  assert_true(last.draft)
  let full = show(model_parts(1, params), 0.35, send=false)
  let exported = export_mesh(last)
  assert_eq(exported.triangles.length(), full.triangles.length())
  assert_true(last.mesh.triangles.length() < full.triangles.length())
  // a full build is exported as it is
  rebuild(1, params)
  guard current.val is Some(last) else { fail("nothing built") }
  assert_true(!last.draft)
  assert_true(physical_equal(export_mesh(last), last.mesh))
}
