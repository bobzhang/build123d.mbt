// Select.LAST and Select.NEW answered from the ShapeHistory record, in the
// builders and on the result of an algebra operation. Ported from build123d
// tests/test_build_common.py, test_build_part.py, test_build_sketch.py,
// test_build_line.py, test_build_sheet.py and
// test_direct_api/test_history.py (TestAlgebraSelect).
//
// Not ported: the BuildLine fillet and chamfer cases (BuildLine has no
// fillet or chamfer here) and test_joined_lines (Curve joins edges without
// recording it, see src/topology/history.mbt).

///|
fn cmin3() -> (@enums.Align, @enums.Align, @enums.Align)? {
  Some((Center, Center, Min))
}

///|
fn h_failure(f : () -> Unit raise) -> String {
  try f() catch {
    e => "\{e}"
  } noraise {
    _ => ""
  }
}

// ---------------------------------------------------------------------------
// test_build_common.py

///|
test "builder: LAST excludes faces the operation only rebuilt" {
  ignore(
    @build123d.BuildPart(b => {
      b.add(@build123d.Box(10, 10, 10))
      b.locate(@build123d.Locations::points([(0.0, 0.0, 5.0)]), () => {
        b.add(@build123d.Cylinder(2, 5, align=cmin3()))
      })
      let last = b.faces(select=Last)
      assert_eq(last.length(), 2)
      assert_true(last.iter().any(f => f.geom_type() == Cylinder))
      assert_true(last.iter().any(f => f.geom_type() == Plane))
      for f in last {
        assert_true(f.center().z > 5.0)
      }
      // the edges of the new faces, including the circle shared with the top
      assert_eq(b.edges(select=Last).length(), 3)
    }),
  )
}

///|
test "builder: LAST and NEW after a cut" {
  ignore(
    @build123d.BuildPart(b => {
      b.add(@build123d.Box(10, 10, 10))
      b.sub(@build123d.Hole(1, depth=30))
      // the hole wall was brought in by the cutter; the circles are new
      let last = b.faces(select=Last)
      assert_eq(last.length(), 1)
      assert_true(last[0].geom_type() == Cylinder)
      assert_eq(b.faces(select=New).length(), 0)
      let fresh = b.edges(select=New)
      assert_eq(fresh.length(), 2)
      for e in fresh {
        assert_true(e.geom_type() == Circle)
      }
      // test_wires_last: the wire of the last edges
      assert_eq(b.wires(select=Last).length(), 1)
    }),
  )
}

///|
test "builder: LAST after a fillet is the fillet" {
  ignore(
    @build123d.BuildPart(b => {
      b.add(@build123d.Box(10, 10, 10))
      ignore(
        b.fillet(b.edges().filter_by_axis(@geometry.Axis::z()).to_array(), 1),
      )
      let last = b.faces(select=Last)
      assert_eq(last.length(), 4)
      for f in last {
        assert_true(f.geom_type() == Cylinder)
      }
      assert_eq(b.faces(select=New).length(), 4)
      // the fillets' seams and arcs, but not the trimmed box edges
      assert_eq(b.edges(select=New).length(), 16)
      assert_eq(b.edges(select=Last).length(), 16)
    }),
  )
}

///|
test "builder: LAST includes the shared vertices of new edges" {
  ignore(
    @build123d.BuildLine(l => {
      l.add(@build123d.Line((0.0, 0.0), (1.0, 0.0)))
      l.add(@build123d.Line((1.0, 0.0), (1.0, 1.0)))
      assert_eq(l.vertices(select=Last).length(), 2)
      // but neither vertex is new: both existed on the edge that was added
      assert_eq(l.vertices(select=New).length(), 0)
      // test_build_line test_basic_functions
      assert_eq(l.edges(select=Last).length(), 1)
      assert_eq(l.edges(select=All).length(), 2)
    }),
  )
}

///|
test "builder: a replacement without a record treats the unfamiliar as new" {
  ignore(
    @build123d.BuildPart(b => {
      b.add(@build123d.Box(10, 10, 10))
      b.add(@build123d.Box(20, 20, 20), mode=Replace)
      assert_eq(b.faces(select=Last).length(), 6)
      assert_eq(b.faces(select=New).length(), 6)
      assert_eq(b.solids(select=New).length(), 1)
    }),
  )
}

///|
test "builder: select after a sketch chamfer" {
  ignore(
    @build123d.BuildSketch(s => {
      s.add(@build123d.Rectangle(10, 10))
      ignore(s.chamfer(s.vertices().to_array(), 1))
      assert_eq(s.edges(select=New).length(), 4)
      assert_eq(s.edges(select=Last).length(), 4)
      assert_eq(s.faces(select=Last).length(), 0)
    }),
  )
}

///|
test "builder: select after a sketch fillet" {
  ignore(
    @build123d.BuildSketch(s => {
      s.add(@build123d.Rectangle(10, 10))
      ignore(s.fillet(s.vertices().to_array(), 1))
      assert_eq(s.edges().length(), 8)
      assert_eq(s.edges(select=New).length(), 4)
      assert_eq(s.edges(select=Last).length(), 4)
      assert_eq(s.faces(select=Last).length(), 0)
      assert_eq(s.vertices(select=New).length(), 8)
    }),
  )
}

///|
test "builder: NEW answers for every shape type" {
  ignore(
    @build123d.BuildPart(b => {
      b.add(@build123d.Box(1, 1, 1))
      assert_eq(b.vertices(select=New).length(), 0)
      assert_eq(b.edges(select=New).length(), 0)
      assert_eq(b.faces(select=New).length(), 0)
      assert_eq(b.solids(select=New).length(), 0)
      b.add(@build123d.Cylinder(0.25, 3))
      // the two circles where the cylinder meets the box, and the merged solid
      assert_eq(b.edges(select=New).length(), 2)
      assert_eq(b.vertices(select=New).length(), 2)
      assert_eq(b.faces(select=New).length(), 0)
      assert_eq(b.solids(select=New).length(), 1)
      assert_eq(b.wires(select=New).length(), 2)
    }),
  )
}

// ---------------------------------------------------------------------------
// test_build_part.py

///|
test "BuildPart: select LAST vertices, edges, faces, solids" {
  let tall = @build123d.BuildPart(b => {
    b.add(@build123d.Box(10, 10, 10))
    assert_eq(b.vertices().length(), 8)
    assert_eq(b.edges().length(), 12)
    b.add(@build123d.Box(5, 5, 20, align=cmin3()))
  })
  assert_eq(tall.vertices(select=Last).length(), 8)
  assert_eq(tall.edges(select=Last).length(), 12)
  let boss = @build123d.BuildPart(b => {
    b.add(@build123d.Box(10, 10, 10))
    assert_eq(b.faces().length(), 6)
    let top = b
      .faces()
      .filter_by_axis(@geometry.Axis::z())
      .sort_by(@geometry.Axis::z())[-1]
    ignore(
      b.sketch(s => s.add(@build123d.Rectangle(5, 5)), on=[top.to_plane()]),
    )
    ignore(b.extrude(amount=5))
  })
  assert_eq(boss.faces().length(), 11)
  // the extrusion's five exposed faces; the box top it merged into was only
  // rebuilt, so it is not part of the last operation
  assert_eq(boss.faces(select=Last).length(), 5)
  let blocks = @build123d.BuildPart(b => {
    for i in [5.0, 10.0] {
      b.locate(@build123d.Locations::points([(3.0 * i, 0.0, 0.0)]), () => {
        b.add(@build123d.Box(10, 10, i))
      })
    }
    b.add(@build123d.Box(20, 5, 5))
  })
  assert_eq(blocks.solids().length(), 2)
  assert_eq(blocks.solids(select=Last).length(), 1)
}

///|
test "BuildPart: a split's last face is the cut face" {
  for case in [(@enums.Keep::Top, 1), (Both, 2)] {
    let (keep, count) = case
    let built = @build123d.BuildPart(b => {
      b.add(@build123d.Box(4, 4, 4))
      ignore(b.split(bisect_by=ByPlane(@geometry.Plane::xy()), keep~))
    })
    assert_eq(built.solids().length(), count)
    let last = built.faces(select=Last)
    assert_eq(last.length(), 1)
    assert_true(last[0].center().z.abs() < 1.0e-6)
    assert_eq(built.edges(select=Last).length(), 4)
    assert_eq(built.faces(select=New).length(), 1)
  }
}

// ---------------------------------------------------------------------------
// test_build_sketch.py

///|
test "BuildSketch: select LAST vertices, edges, faces" {
  ignore(
    @build123d.BuildSketch(s => {
      s.add(@build123d.Rectangle(10, 10))
      assert_eq(s.vertices().length(), 4)
      assert_eq(s.edges().length(), 4)
      s.add(@build123d.Rectangle(5, 20, align=Some((Center, Min))))
      assert_eq(s.vertices(select=Last).length(), 4)
      // the three edges of the new rectangle that survive the fuse; the
      // pieces of the old rectangle's split edge were only rebuilt
      assert_eq(s.edges(select=Last).length(), 3)
    }),
  )
  ignore(
    @build123d.BuildSketch(s => {
      s.add(@build123d.Rectangle(10, 10))
      s.locate(@build123d.Locations::points([(0.0, 20.0)]), () => {
        s.add(@build123d.Rectangle(5, 5))
      })
      assert_eq(s.faces().length(), 2)
      assert_eq(s.faces(select=Last).length(), 1)
    }),
  )
}

// ---------------------------------------------------------------------------
// test_direct_api/test_history.py TestAlgebraSelect

///|
test "algebra: a fused sketch" {
  let cross = @build123d.Rectangle(8, 2).add(@build123d.Rectangle(2, 8))
  // the four points where the arms cross are new; the second rectangle's
  // corners and the arms' surviving edges are last
  let fresh = cross.vertices(select=New)
  assert_eq(fresh.length(), 4)
  assert_eq(cross.vertices(select=Last).length(), 8)
  assert_eq(cross.edges(select=New).length(), 0)
  assert_eq(cross.edges(select=Last).length(), 6)
  for v in fresh {
    let p = v.to_vector()
    assert_true((p.x.abs() - 1.0).abs() < 1.0e-9)
    assert_true((p.y.abs() - 1.0).abs() < 1.0e-9)
  }
}

///|
test "algebra: a fused part" {
  let part = @build123d.Box(10, 10, 10).add(
    @build123d.Cylinder(2, 5, align=cmin3()).at(@build123d.Pos(z=5)),
  )
  let last = part.faces(select=Last)
  assert_eq(last.length(), 2)
  for f in last {
    assert_true(f.center().z > 5.0)
  }
  assert_eq(part.solids(select=New).length(), 1)
}

///|
test "algebra: cut and intersected parts" {
  let holed = @build123d.Box(10, 10, 10).sub(@build123d.Cylinder(1, 20))
  let last = holed.faces(select=Last)
  assert_eq(last.length(), 1)
  assert_true(last[0].geom_type() == Cylinder)
  assert_eq(holed.edges(select=New).length(), 2)
  let bar = @build123d.Box(10, 10, 10).intersect(@build123d.Box(30, 2, 2))
  assert_eq(bar.faces(select=Last).length(), 4)
  assert_eq(bar.faces(select=New).length(), 0)
}

///|
test "algebra: chained operations report the last one" {
  let three = @build123d.Box(10, 10, 10)
    .add(@build123d.Cylinder(1, 5, align=cmin3()).at(@build123d.Pos(z=5)))
    .add(@build123d.Sphere(1).at(@build123d.Pos(x=5)))
  let last = three.faces(select=Last)
  assert_eq(last.length(), 1)
  assert_true(last[0].geom_type() == Sphere)
}

///|
test "algebra: everything of self was there before" {
  // a multi-piece left operand: none of its untouched pieces is last
  let two = @build123d.Rectangle(2, 2).add(
    @build123d.Rectangle(2, 2).at(@build123d.Pos(x=5)),
  )
  let plus = two.add(@build123d.Rectangle(1, 4).at(@build123d.Pos(x=5)))
  assert_eq(plus.faces().length(), 2)
  assert_eq(plus.faces(select=Last).length(), 1)
}

///|
test "algebra: operations other than booleans" {
  let box = @build123d.Box(10, 10, 10)
  let rounded = box.fillet(
    1,
    box.edges().filter_by_axis(@geometry.Axis::z()).to_array(),
  )
  assert_eq(rounded.faces(select=Last).length(), 4)
  assert_eq(rounded.edges(select=New).length(), 16)
}

///|
test "algebra: a shape with no record cannot answer" {
  let msg = h_failure(() => {
    ignore(@build123d.Rectangle(8, 2).vertices(select=New))
  })
  assert_true(msg.contains("no record"))
  assert_eq(@build123d.Rectangle(8, 2).vertices(select=All).length(), 4)
}

// ---------------------------------------------------------------------------
// test_build_sheet.py

///|
test "sheet: make_sheet records the sewing" {
  let base = @topology.Face::make_rect(20, 20)
  let wall = @topology.Face::make_rect(
    20,
    10,
    plane=@geometry.Plane::new(
      origin=@geometry.Vector::new(10, 0, 5),
      x_dir=@geometry.Vector::new(0, 1, 0),
      z_dir=@geometry.Vector::new(1, 0, 0),
    ),
  )
  let sheet = @topology.Shell::make_sheet([base, wall])
  assert_eq(sheet.faces().length(), 2)
  ignore(sheet.history().unwrap().with_inputs([base], [wall]))
  let last = sheet.faces(select=Last)
  assert_eq(last.length(), 1)
  assert_true((last[0].area() - 200.0).abs() < 1.0e-5)
  // a sewn shell is not the same object as its faces; the record joins them
  assert_eq(sheet.edges(select=Last).length(), 4)
}

///|
test "sheet: a hole and a split make edges, not faces" {
  ignore(
    rectangle_sheet(100, 60, bend_radius=2, body=b => {
      ignore(
        b.flange(
          [b.edges().sort_by(@geometry.Axis::x())[-1]],
          length=10,
          position=MaterialInside,
        ),
      )
      assert_eq(b.faces(select=Last).length(), 2)
      // a hole makes no face, only an edge that no input had
      b.sub(
        @topology.Solid::make_cylinder(
          3,
          20,
          plane=@geometry.Plane::new(origin=@geometry.Vector::new(0, 0, -10)),
        ),
      )
      assert_eq(b.faces(select=Last).length(), 0)
      let last = b.edges(select=Last)
      assert_eq(last.length(), 1)
      assert_eq(b.edges(select=New).length(), 1)
      assert_true(last[0].geom_type() == Circle)
      ignore(
        b.split(
          faces=[b.flats().sort_by(@geometry.Axis::z())[0]],
          bisect_by=ByPlane(@geometry.Plane::xz()),
          keep=Both,
        ),
      )
      // the halves are the flat trimmed, not new faces, so what the split
      // made is the pair of cut edges, one on each half
      assert_eq(b.faces(select=Last).length(), 0)
      assert_eq(b.flats(select=Last).length(), 0)
      let cut = b.edges(select=Last)
      assert_eq(cut.length(), 2)
      assert_eq(b.edges(select=New).length(), 2)
      for e in cut {
        assert_true(e.geom_type() == Line)
      }
    }),
  )
}

///|
test "sheet: a second flange round a box makes eight faces last" {
  ignore(
    rectangle_sheet(500, 500, thickness=3, bend_radius=5, body=b => {
      ignore(
        b.flange(
          b.flats()[0].rims().filter_by_geom_type(Line).to_array(),
          length=220,
          gaps=(1, 1),
        ),
      )
      let top = b.rims().group_by(axis=@geometry.Axis::z())
      ignore(
        b.flange(top.at(top.length() - 1).to_array(), length=25, gaps=(1, 1)),
      )
      assert_eq(b.faces(select=Last).length(), 8)
      let flats = b.flats().group_by(axis=@geometry.Axis::z())
      assert_eq(flats.at(flats.length() - 1).length(), 4)
    }),
  )
}
