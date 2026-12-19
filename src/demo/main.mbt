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
fn centred_cylinder(
  radius : Double,
  height : Double,
  x : Double,
  y : Double,
  z : Double,
) -> @topology.Solid raise {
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
    .sub([
      centred_cylinder(5.0, 20.0, 15.0, 0.0, 0.0),
      centred_cylinder(5.0, 20.0, -15.0, 0.0, 0.0),
    ])
    .to_solid()
    .unwrap()
  let expected = 60.0 * 40.0 * 10.0 - 2.0 * pi * 25.0 * 10.0
  println("plate with two holes")
  println("  volume = \{plate.volume()} (expected \{expected})")
  report(
    "volume matches analytic value",
    approx(plate.volume(), expected, 1.0e-6),
  )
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
  println(
    "  faces = \{part.faces().length()}, edges = \{part.edges().length()}",
  )
  println("  \{bb}")
  report(
    "bbox height = 20 (plate -5..5 + boss up to 15)",
    approx(bb.size.z, 20.0, 1.0e-6),
  )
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

  // 6. From sketches: a profile extruded, a pipe swept, a transition lofted
  let v = @geometry.Vector::new
  let outline = @topology.Wire::make_polygon([
    v(0, 0, 0),
    v(30, 0, 0),
    v(30, 10, 0),
    v(10, 10, 0),
    v(10, 30, 0),
    v(0, 30, 0),
  ])
  let bracket = @topology.Solid::extrude(
    @topology.Face::new(outline),
    v(0, 0, 5),
  )
  println("L bracket from a polygon: volume = \{bracket.volume()}")
  report(
    "extruded volume = 500 mm2 x 5",
    approx(bracket.volume(), 2500.0, 1.0e-6),
  )
  let path = @topology.Wire::new([
    @topology.Edge::make_line(v(0, 0, 0), v(0, 0, 20)),
    @topology.Edge::make_three_point_arc(
      v(0, 0, 20),
      v(2.93, 0, 27.07),
      v(10, 0, 30),
    ),
  ])
  let ring = @topology.Face::new(@topology.Wire::make_circle(3.0), inner_wires=[
    @topology.Wire::make_circle(2.0),
  ])
  let pipe = @topology.Solid::sweep(ring, path)
  let pipe_expected = pi * (9.0 - 4.0) * path.length()
  println("bent pipe: volume = \{pipe.volume()} (expected \{pipe_expected})")
  report(
    "swept volume = ring area x path length",
    approx(pipe.volume(), pipe_expected, 1.0e-2),
  )
  report("pipe valid", pipe.is_valid())
  let adapter = @topology.Solid::loft([
    @topology.Wire::make_rect(20.0, 20.0),
    @topology.Wire::make_circle(6.0, plane=@geometry.Plane::xy().offset(15.0)),
  ])
  println("square-to-round adapter: volume = \{adapter.volume()}")
  report("loft valid", adapter.is_valid())
  algebra_and_builders()
  text()
}

///|
/// Text in build123d's bundled single-line font, outlined and extruded.
/// This works natively and in the WebAssembly build (where the font is
/// compiled in and there are no system fonts).
fn text() -> Unit raise {
  println("8. text")
  let font = @topology.FontManager::new().find_font("singleline", Regular)
  report(
    "bundled single-line font found",
    font is Some(f) && f.single_stroke && f.name == "Relief SingleLine Clean",
  )
  // each digit's strokes, 1 mm wide, merge into one face per glyph
  let label = @build123d.Text(
    "123",
    10,
    font="singleline",
    single_line_width=1.0,
  )
  let raised = label.extrude(amount=2)
  let bb = raised.bounding_box()
  println(
    "  \"123\" extruded 2: \{raised.solids().length()} solids, \{raised.faces().length()} faces, volume = \{raised.volume()}",
  )
  report("one face per glyph", label.faces().length() == 3)
  report(
    "three solids, 2 high",
    raised.solids().length() == 3 && approx(bb.size.z, 2.0, 1.0e-6),
  )
  report("text solids valid", raised.is_valid())
  // a named system font: OpenCascade's natively; the web build has none,
  // and its error says so
  let system = try
    @topology.FontManager::new().find_font("Arial", Regular)
  catch {
    e => Err("\{e}")
  } noraise {
    f => Ok(f)
  }
  match system {
    Ok(_) => report("a system font is found (native build)", true)
    Err(msg) => {
      println("    -> \{msg}")
      report(
        "no system fonts in the web build, and the error says so",
        msg.contains("browsers have no system fonts"),
      )
    }
  }
}

///|
/// The same flanged bracket twice: in build123d's algebra mode and in its
/// builder mode.
fn algebra_and_builders() -> Unit raise {
  println("7. algebra and builder modes")
  let base = @build123d.Box(40, 30, 6, align=Some((Center, Center, Min)))
  let holes = @build123d.Cylinder(2.5, 20).at_each(
    @build123d.GridLocations(30, 20, 2, 2),
  )
  let boss = @build123d.Cylinder(8, 14, align=Some((Center, Center, Min)))
  let algebra = base.cut(holes).add(boss).sub(@build123d.Cylinder(4, 40))
  let built = @build123d.BuildPart(b => {
    b.add(@build123d.Box(40, 30, 6, align=Some((Center, Center, Min))))
    b.locate(@build123d.GridLocations(30, 20, 2, 2), () => {
      b.sub(@build123d.Cylinder(2.5, 20))
    })
    let top = b.faces().sort_by(@geometry.Axis::z())[-1]
    ignore(b.sketch(s => s.add(@build123d.Circle(8)), on=[top.to_plane()]))
    ignore(b.extrude(amount=8))
    b.sub(@build123d.Cylinder(4, 40))
  })
  let part = built.part()
  println(
    "bracket: algebra volume = \{algebra.volume()}, builder volume = \{part.volume()}",
  )
  report(
    "algebra and builder agree",
    approx(algebra.volume(), part.volume(), 1.0e-6),
  )
  report("bracket valid", part.is_valid())
  let plate = @build123d.BuildSketch(s => {
    s.add(@build123d.RectangleRounded(30, 20, 4))
    s.locate(@build123d.PolarLocations(6, 6), () => {
      s.sub(@build123d.RegularPolygon(1.5, 6))
    })
  })
  let tray = plate.sketch().extrude(amount=3)
  println("hex-pocket plate: \{tray.faces().length()} faces")
  // 4 flat and 4 rounded sides, top and bottom, and 6 walls in each hole
  report("six hexagonal holes", tray.faces().length() == 8 + 2 + 6 * 6)
}

///|
fn churn(n : Int32) -> Unit raise {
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
