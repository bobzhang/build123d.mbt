// Model a small part with the ported build123d API, check the numbers,
// export STEP/STL, and confirm OpenCascade memory is released by MoonBit's
// reference counting.
//
// The same part in build123d (algebra mode):
//   plate = Box(60, 40, 10) - Pos(15, 0, 0) * Cylinder(5, 20) - Pos(-15, 0, 0) * Cylinder(5, 20)
//   part = fillet(plate.edges().group_by(Axis.Z)[-1], radius=1.5)
//   part += Pos(0, 0, 10) * Cylinder(8, 10)
// (Box and Cylinder are centred; Solid.make_box / make_cylinder start at the
// origin, so they are placed explicitly here.)

///|
fn approx(a : Double, b : Double, tol : Double) -> Bool {
  (a - b).abs() <= tol
}

///|
fn report(label : String, ok : Bool) -> Unit {
  println("  [\{if ok { "ok" } else { "FAIL" }}] \{label}")
}

///|
fn centred_cylinder(radius : Double, height : Double, x : Double, y : Double, z : Double) -> @topology.Solid raise {
  @topology.Solid::make_cylinder(radius, height).translate(
    @geometry.Vector::new(x, y, z - height / 2.0),
  )
}

///|
fn run() -> Unit raise {
  let pi = @math.PI

  // 1. Primitives and booleans
  let block = @topology.Solid::make_box(60.0, 40.0, 10.0).translate(
    @geometry.Vector::new(-30.0, -20.0, -5.0),
  )
  let plate = block
    .sub([centred_cylinder(5.0, 20.0, 15.0, 0.0, 0.0), centred_cylinder(5.0, 20.0, -15.0, 0.0, 0.0)])
    .to_solid()
    .unwrap()
  let expected = 60.0 * 40.0 * 10.0 - 2.0 * pi * 25.0 * 10.0
  println("plate with two holes")
  println("  volume = \{plate.volume()} (expected \{expected})")
  report("volume matches analytic value", approx(plate.volume(), expected, 1.0e-6))
  report("faces = 8 (6 box + 2 hole walls)", plate.faces().length() == 8)
  report("valid solid", plate.is_valid())

  // 2. Selection + fillet, build123d style
  let top = plate.edges().group_by(axis=@geometry.Axis::z())[-1]
  println("fillet the \{top.length()} top edges (4 outline + 2 hole rims)")
  let filleted = plate.fillet(1.5, top.to_array())
  report("fillet removed material", filleted.volume() < plate.volume())
  report("fillet result valid", filleted.is_valid())

  // 3. Fuse a boss on top
  let part = filleted.add([centred_cylinder(8.0, 10.0, 0.0, 0.0, 10.0)])
  let bb = part.bounding_box()
  println("final part")
  println("  volume = \{part.volume()}")
  println("  faces = \{part.faces().length()}, edges = \{part.edges().length()}")
  println("  \{bb}")
  report("bbox height = 20 (plate -5..5 + boss up to 15)", approx(bb.size.z, 20.0, 1.0e-6))
  report("single solid", part.solids().length() == 1)
  report("final part valid", part.is_valid())

  // 4. Errors from OpenCascade surface as MoonBit errors
  let too_big = try plate.fillet(50.0, top.to_array()) catch {
    e => Err(e)
  } noraise {
    s => Ok(s)
  }
  report("oversized fillet raises an error", too_big is Err(_))
  if too_big is Err(e) {
    println("    -> \{e}")
  }

  // 5. Export
  @topology.export_step(part, "out/part.step")
  @topology.export_stl(part, "out/part.stl")
  println("wrote out/part.step and out/part.stl")
}

///|
fn churn(n : Int) -> Unit raise {
  for i in 0..<n {
    let a = @topology.Solid::make_box(10.0, 10.0, 10.0)
    let b = @topology.Solid::make_sphere(6.0).translate(
      @geometry.Vector::new(i.to_double() * 0.001, 0.0, 0.0),
    )
    ignore(a.sub([b]).faces().length())
  }
}

///|
fn main {
  let before = @topology.live_shape_count()
  run() catch {
    e => {
      println("error: \{e}")
      panic()
    }
  }
  let after_model = @topology.live_shape_count()
  churn(500) catch {
    e => {
      println("error: \{e}")
      panic()
    }
  }
  let after_churn = @topology.live_shape_count()
  println("memory")
  println(
    "  live C++ shapes: start \{before}, after model \{after_model}, after 500-iteration churn \{after_churn}",
  )
  report("no shapes leaked", after_model == before && after_churn == before)
}
