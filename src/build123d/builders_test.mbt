///|
test "BuildPart: plate with holes, filleted" {
  let built = @build123d.BuildPart(b => {
    b.add(@build123d.Box(60, 40, 10))
    b.locate(@build123d.Locations::points([(15.0, 0.0), (-15.0, 0.0)]), () => {
      b.sub(@build123d.Cylinder(5, 10))
    })
    ignore(
      b.fillet(b.edges().group_by(axis=@geometry.Axis::z())[-1].to_array(), 1.5),
    )
  })
  // the same in algebra form
  let plate = @build123d.Box(60, 40, 10)
    .sub(@build123d.Cylinder(5, 10).at(@build123d.Pos(x=15)))
    .sub(@build123d.Cylinder(5, 10).at(@build123d.Pos(x=-15)))
  let algebra = plate.fillet(
    1.5,
    plate.edges().group_by(axis=@geometry.Axis::z())[-1].to_array(),
  )
  assert_true(close(built.part().volume(), algebra.volume(), tol=1.0e-6))
  assert_true(built.part().is_valid())
}

///|
test "BuildPart: sketch, extrude, and a sketch on a face" {
  let pi = @math.PI
  let built = @build123d.BuildPart(b => {
    ignore(
      b.sketch(s => {
        s.add(@build123d.Rectangle(20, 10))
        s.sub(@build123d.Circle(2))
      }),
    )
    ignore(b.extrude(amount=5))
    let top = b.faces().sort_by(@geometry.Axis::z())[-1]
    ignore(b.sketch(s => s.add(@build123d.Circle(3)), on=[top.to_plane()]))
    ignore(b.extrude(amount=2))
  })
  // the boss is a solid disc on the top face, over the hole
  let expected = (200.0 - 4.0 * pi) * 5.0 + 9.0 * pi * 2.0
  assert_true(close(built.part().volume(), expected, tol=1.0e-6))
  // a pocket: extrude into the part, subtracting
  let pocketed = @build123d.BuildPart(b => {
    b.add(@build123d.Box(10, 10, 10))
    let top = b.faces().sort_by(@geometry.Axis::z())[-1]
    ignore(
      b.sketch(s => s.add(@build123d.Rectangle(4, 4)), on=[top.to_plane()]),
    )
    ignore(b.extrude(amount=-3, mode=Subtract))
  })
  assert_true(close(pocketed.part().volume(), 1000.0 - 48.0, tol=1.0e-6))
}

///|
test "selectors: what the last operation changed" {
  let built = @build123d.BuildPart(b => {
    b.add(@build123d.Box(10, 10, 10))
    b.sub(@build123d.Cylinder(2, 10))
    let new_edges = b.edges(select=Last)
    let circles = new_edges.to_array().filter(e => e.geom_type() == Circle)
    assert_eq(circles.length(), 2)
    ignore(b.chamfer(circles, 0.5))
  })
  assert_true(built.part().is_valid())
  assert_eq(built.solids().length(), 1)
}

///|
test "BuildSketch and BuildLine" {
  let pi = @math.PI
  let tri = @build123d.BuildSketch(s => {
    ignore(
      s.line(l => {
        l.add(
          @build123d.Polyline([(0.0, 0.0), (4.0, 0.0), (0.0, 3.0)], close=true),
        )
      }),
    )
    ignore(s.make_face())
  })
  assert_true(close(tri.sketch().area(), 6.0))
  let dots = @build123d.BuildSketch(s => {
    s.locate(@build123d.GridLocations(10, 10, 2, 2), () => {
      s.add(@build123d.Circle(1))
    })
  })
  assert_true(close(dots.sketch().area(), 4.0 * pi))
  assert_eq(dots.faces().length(), 4)
  let raised = @build123d.BuildSketch(s => s.add(@build123d.Rectangle(2, 2)), workplanes=[
    @geometry.Plane::new(origin=@geometry.Vector::new(0, 0, 5)),
  ])
  assert_true(close(raised.sketch().center().z, 5.0))
  assert_true(close(raised.sketch_local().center().z, 0.0))
  let rounded = @build123d.BuildSketch(s => {
    s.add(@build123d.Rectangle(2, 2))
    ignore(s.fillet(s.vertices().to_array(), 0.5))
  })
  assert_true(close(rounded.sketch().area(), 4.0 - (4.0 - pi) * 0.25))
  let v = @build123d.BuildLine(l => {
    l.add(@build123d.Line((0.0, 0.0), (1.0, 1.0)))
    ignore(l.mirror())
  })
  assert_eq(v.edges().length(), 2)
  assert_true(close(v.line().length(), 2.0 * 2.0.sqrt()))
}

///|
test "BuildPart: sweep, loft and mirror" {
  let pi = @math.PI
  let rod = @build123d.BuildPart(b => {
    ignore(
      b.line(l => l.add(@build123d.Line((0.0, 0.0, 0.0), (0.0, 0.0, 10.0)))),
    )
    ignore(b.sketch(s => s.add(@build123d.Circle(1))))
    ignore(b.sweep())
  })
  assert_true(close(rod.part().volume(), 10.0 * pi, tol=1.0e-6))
  let prism = @build123d.BuildPart(b => {
    ignore(b.sketch(s => s.add(@build123d.Rectangle(2, 2))))
    ignore(
      b.sketch(s => s.add(@build123d.Rectangle(2, 2)), on=[
        @geometry.Plane::new(origin=@geometry.Vector::new(0, 0, 3)),
      ]),
    )
    ignore(b.loft())
  })
  assert_true(close(prism.part().volume(), 12.0, tol=1.0e-6))
  let pair = @build123d.BuildPart(b => {
    b.locate([@build123d.Pos(y=2)], () => b.add(@build123d.Box(1, 1, 1)))
    ignore(b.mirror())
  })
  assert_eq(pair.solids().length(), 2)
  assert_true(close(pair.part().volume(), 2.0))
}

///|
test "builders refuse what build123d refuses" {
  let message = (f : () -> Unit raise) => {
    try f() catch {
      e => "\{e}"
    } noraise {
      _ => ""
    }
  }
  inspect(
    message(() => {
      ignore(@build123d.BuildPart(b => b.sub(@build123d.Box(1, 1, 1))))
    }),
    content="ValueError: Nothing to subtract from",
  )
  inspect(
    message(() => ignore(@build123d.BuildPart(b => ignore(b.extrude(amount=1))))),
    content="ValueError: A face or sketch must be provided to extrude",
  )
}
