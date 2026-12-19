// Regression tests for review findings in builders.mbt, build_sheet.mbt,
// operations.mbt, operations2.mbt and objects_sketch.mbt.

///|
test "review: BuildPart takes the faces of a sketch of sketches as pending" {
  // Sketch([...]) is a compound of the objects' compounds; build123d's
  // get_type reaches faces however deeply the compounds nest
  let built = @build123d.BuildPart(b => {
    b.add(@build123d.Sketch([@build123d.Rectangle(10, 10)]))
    assert_eq(b.pending_faces().length(), 1)
    ignore(b.extrude(amount=5))
  })
  assert_true(close(built.part().volume(), 500.0))
}

///|
test "review: BuildPart and BuildSketch take the edges of a curve of curves" {
  let curve = @build123d.Curve([
    @build123d.Curve([
      @build123d.Line((0.0, 0.0), (10.0, 0.0)),
      @build123d.Line((10.0, 0.0), (10.0, 10.0)),
    ]),
  ])
  ignore(
    @build123d.BuildPart(b => {
      b.add(curve)
      assert_eq(b.pending_edges().length(), 2)
    }),
  )
  ignore(
    @build123d.BuildSketch(s => {
      s.add(curve)
      assert_eq(s.pending_edges().length(), 2)
    }),
  )
}

///|
test "review: BuildPart::sheet places the sheet at the current locations" {
  // build123d publishes a nested builder at each location of the enclosing
  // Locations context times each of its own placements
  ignore(
    @build123d.BuildPart(p => {
      p.locate(
        @build123d.Locations::points([(0.0, 0.0, 20.0), (0.0, 30.0, 20.0)]),
        () => {
          ignore(
            p.sheet(thickness=1, b => {
              ignore(b.sketch(s => s.add(@build123d.Rectangle(10, 10))))
            }),
          )
        },
      )
      let pending = p.pending_sheets()
      assert_eq(pending.length(), 2)
      assert_true(close(pending[0].0.center().z, 20.0))
      assert_true(close(pending[1].0.center().y, 30.0))
    }),
  )
}

///|
test "review: project onto a workplane off the origin" {
  // the direction is chosen by which side of the workplane the shape is on;
  // reading the direction as a point put a shape below a raised plane on
  // the wrong side
  let up = @geometry.Plane::new(origin=@geometry.Vector::new(0, 0, 10))
  let shadow = @build123d.project([@topology.Face::make_rect(2, 2)], up).sketch()
  assert_eq(shadow.faces().length(), 1)
  assert_true(close(shadow.center().z, 10.0))
  // a shape centred on the workplane origin, tilted through it
  let tilted = @topology.Edge::make_line(
    @geometry.Vector::new(-1, 0, -1),
    @geometry.Vector::new(1, 0, 1),
  )
  let flat = @build123d.project([tilted], @geometry.Plane::xy()).curve()
  assert_true(close(flat.length(), 2.0))
}

///|
test "review: full_round on long rectangles" {
  let pi = @math.PI
  for h in [30.0, 60.0, 200.0] {
    let r = @build123d.Rectangle(10, h)
    let top = r.edges().sort_by(@geometry.Axis::y())[-1]
    let rounded = @build123d.full_round(r, top)
    assert_true(
      close(rounded.area(), 10.0 * h - 50.0 + pi * 25.0 / 2.0, tol=1.0e-4),
    )
    let arc = rounded.edges().to_array().filter(e => e.geom_type() == Circle)
    assert_eq(arc.length(), 1)
    assert_true(close(arc[0].radius(), 5.0, tol=1.0e-5))
  }
  // the wide way round no circle touches all three edges inside the face:
  // a ValueError, not a crash
  let r = @build123d.Rectangle(30, 10)
  let top = r.edges().sort_by(@geometry.Axis::y())[-1]
  let message = try {
    ignore(@build123d.full_round(r, top))
    ""
  } catch {
    e => "\{e}"
  }
  assert_true(message.has_prefix("ValueError"))
}

///|
test "review: offset reaches faces in nested compounds" {
  let pi = @math.PI
  let grown = @build123d.offset(
    [@build123d.Sketch([@build123d.Rectangle(10, 10)])],
    1,
  ).sketch()
  assert_true(close(grown.area(), 140.0 + pi, tol=1.0e-5))
}

///|
fn review_message(f : () -> Unit raise) -> String {
  try f() catch {
    e => "\{e}"
  } noraise {
    _ => ""
  }
}

///|
test "review: Triangle refuses sides and angles that make no triangle" {
  assert_eq(
    review_message(() => ignore(@build123d.Triangle(a=0, b=5, c_angle=60))),
    "ValueError: Triangle sides must be positive",
  )
  assert_eq(
    review_message(() => {
      ignore(@build123d.Triangle(a=10, a_angle=-30, b_angle=60))
    }),
    "ValueError: Triangle angles must be between 0 and 180 degrees",
  )
  assert_eq(
    review_message(() => ignore(@build123d.Triangle(a=5, b=5, c_angle=-60))),
    "ValueError: Triangle angles must be between 0 and 180 degrees",
  )
  // still solved: SAS
  let t = @build123d.Triangle(a=5, b=5, c_angle=60)
  assert_true(close(t.area(), 25.0 * 3.0.sqrt() / 4.0, tol=1.0e-6))
}

///|
test "review: SlotCurve round a straight line" {
  let pi = @math.PI
  let slot = @build123d.SlotCurve(@build123d.Line((0.0, 0.0), (10.0, 0.0)), 2)
  assert_true(close(slot.area(), 20.0 + pi, tol=1.0e-5))
}

///|
test "review: sweep of no sections" {
  let path = @build123d.Line((0.0, 0.0, 0.0), (0.0, 0.0, 10.0))
  for multisection in [false, true] {
    assert_eq(
      review_message(() => ignore(@build123d.sweep([], path, multisection~))),
      "ValueError: No sections provided",
    )
  }
}
