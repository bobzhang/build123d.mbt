// Ported from build123d tests/test_build_sheet.py: SheetMetalParameters,
// BuildSheet's base behaviour, insert, solid cutters, thickening, and the
// sheet inside a BuildPart.

///|
/// The +X edge of an XY rectangular sheet (test_build_sheet.right_edge).
fn right_edge(sheet : @topology.Shell) -> Array[@topology.Edge] raise {
  [sheet.edges().filter_by_axis(@geometry.Axis::y()).sort_by(@geometry.Axis::x())[-1]]
}

///|
/// Thicken a finished BuildSheet through the algebra API.
fn materialize(bs : @build123d.BuildSheet) -> @build123d.Part raise {
  @build123d.thicken_sheet(bs.sheet(), sheet_parameters=bs.sheet_parameters())
}

///|
/// The message a failing call raises, or "" when it succeeds.
fn sheet_message(f : () -> Unit raise) -> String {
  f() catch {
    e => "\{e}"
  } noraise {
    _ => ""
  }
}

///|
fn has_message(f : () -> Unit raise, part : String) -> Bool {
  sheet_message(f).contains(part)
}

///|
fn approx(a : Double, b : Double, places? : Int = 5) -> Bool {
  (a - b).abs() < 0.5 * @math.pow(10.0, -places.to_double())
}

///|
fn rectangle_sheet(
  w : Double,
  h : Double,
  thickness? : Double = 1.0,
  bend_radius? : Double,
  k_factor? : Double = 0.5,
  sheet_surface? : @enums.SheetSurface = Inside,
  body? : (@build123d.BuildSheet) -> Unit raise = _ => (),
) -> @build123d.BuildSheet raise {
  @build123d.BuildSheet(
    thickness~,
    bend_radius?,
    k_factor~,
    sheet_surface~,
    b => {
      ignore(b.sketch(s => s.add(@build123d.Rectangle(w, h))))
      body(b)
    },
  )
}

///|
test "SheetMetalParameters: defaults and validation" {
  let p = @build123d.SheetMetalParameters(thickness=1)
  assert_eq(p.bend_radius, None)
  assert_eq(p.resolved_bend_radius(), 1.0)
  assert_eq(p.k_factor, 0.5)
  assert_eq(p.sheet_surface, Inside)
  assert_eq(
    @build123d.SheetMetalParameters(thickness=1, bend_radius=2).resolved_bend_radius(),
    2.0,
  )
  assert_eq(
    sheet_message(() => ignore(@build123d.SheetMetalParameters(thickness=0))),
    "ValueError: thickness must be positive",
  )
  assert_true(
    has_message(
      () => ignore(@build123d.SheetMetalParameters(thickness=1, bend_radius=-1)),
      "bend_radius",
    ),
  )
  assert_true(
    has_message(
      () => ignore(@build123d.SheetMetalParameters(thickness=1, k_factor=1.5)),
      "k_factor",
    ),
  )
}

///|
test "BuildSheet: accessors" {
  let builder = @build123d.BuildSheet(thickness=1.5, _ => ())
  assert_eq(builder.thickness(), 1.5)
  assert_true(builder.sheet().is_empty())
  assert_true(builder.sheet_local().is_empty())
  let first = @topology.Shell::from_face(@topology.Face::make_rect(10, 10))
  builder.set_sheet(first)
  assert_true(builder.sheet().is_same(first))
}

///|
test "BuildSheet: edges are refused" {
  let built = @build123d.BuildSheet(thickness=1.5, b => {
    ignore(b.sketch(s => s.add(@build123d.Rectangle(20, 10))))
    assert_true(
      has_message(
        () => {
          ignore(
            b.line(l => l.add(@build123d.Line((0.0, 0.0), (5.0, 0.0)))),
          )
        },
        "no edges or wires",
      ),
    )
    assert_true(
      has_message(
        () => b.add(@topology.Edge::make_line(v3(0, 0, 0), v3(1, 0, 0))),
        "BuildSheet insert accepts",
      ),
    )
  })
  assert_eq(built.sheet().faces().length(), 1)
}

///|
fn v3(x : Double, y : Double, z : Double) -> @geometry.Vector {
  @geometry.Vector::new(x, y, z)
}

///|
test "BuildSheet: bends and flats" {
  ignore(
    rectangle_sheet(100, 60, bend_radius=2, body=b => {
      ignore(
        b.flange(
          b.edges().filter_by_axis(@geometry.Axis::x()).to_array(),
          length=20,
        ),
      )
      let bends = b.bends()
      let flats = b.flats()
      assert_eq(bends.length(), 2)
      assert_eq(flats.length(), 3)
      assert_eq(bends.length() + flats.length(), b.faces().length())
      assert_eq(
        b.bends(select=Last).length() + b.flats(select=Last).length(),
        b.faces(select=Last).length(),
      )
    }),
  )
}

///|
test "Shell::make_sheet: the sheet invariant" {
  assert_true(@topology.Shell::make_sheet([]).is_empty())
  let sphere = @topology.Solid::make_sphere(1).faces()[0]
  assert_true(
    has_message(
      () => ignore(@topology.Shell::make_sheet([sphere])),
      "planar and cylindrical",
    ),
  )
  let face = @topology.Face::make_rect(10, 10)
  assert_true(
    has_message(
      () => {
        ignore(
          @topology.Shell::make_sheet([
            face,
            @topology.Face::make_rect(10, 10).translate(v3(50, 0, 0)),
          ]),
        )
      },
      "one connected shell",
    ),
  )
  // two faces meeting at an edge sew into one sheet
  let wall = @topology.Face::make_rect(
    20,
    10,
    plane=@geometry.Plane::new(
      origin=v3(10, 0, 5),
      x_dir=v3(0, 1, 0),
      z_dir=v3(1, 0, 0),
    ),
  )
  let sheet = @topology.Shell::make_sheet([
    @topology.Face::make_rect(20, 20),
    wall,
  ])
  assert_eq(sheet.faces().length(), 2)
  assert_true(approx(sheet.area(), 600))
}

///|
test "Shell::cut_sheet: solids cut every face, faces only where coplanar" {
  let bs = @build123d.BuildSheet(thickness=1, b => {
    ignore(b.sketch(s => s.add(@build123d.Rectangle(40, 20))))
    ignore(b.flange([b.edges().sort_by(@geometry.Axis::x())[-1]], length=10))
  })
  let sheet = bs.sheet()
  let pierced = sheet.cut_sheet([
    @build123d.Cylinder(1, 40, rotation=(0, 90, 0)).as_shape(),
  ])
  assert_true(pierced.is_valid())
  assert_true(pierced.area() < sheet.area())
  assert_eq(pierced.bends().length(), 1)
  let notched = sheet.cut_sheet([
    Face(@topology.Face::make_rect(4, 4).translate(v3(0, 5, 0))),
  ])
  assert_true(approx(notched.area(), sheet.area() - 16))
  assert_true(
    has_message(
      () => {
        ignore(
          sheet.cut_sheet([
            Face(@topology.Face::make_rect(4, 4).translate(v3(0, 0, 3))),
          ]),
        )
      },
      "coplanar",
    ),
  )
}

///|
test "BuildSheet: context modes" {
  let face = @topology.Face::make_rect(10, 10)
  ignore(
    @build123d.BuildSheet(thickness=1, b => {
      b.add(face, mode=Private)
      assert_true(b.sheet_local().is_empty())
      assert_eq(
        sheet_message(() => b.add(face, mode=Subtract)),
        "ValueError: Nothing to subtract from",
      )
      assert_true(
        has_message(() => b.add(face, mode=Intersect), "Mode.INTERSECT"),
      )
      b.add(face, mode=Replace)
      assert_true(approx(b.sheet_local().area(), 100))
      assert_true(
        has_message(
          () => b.add(@topology.Solid::make_box(1, 1, 1)),
          "only with Mode.SUBTRACT",
        ),
      )
    }),
  )
}

///|
test "BuildSheet: base from a sketch, with a hole" {
  let bs = rectangle_sheet(100, 60)
  assert_eq(bs.sheet_local().faces().length(), 1)
  assert_true(approx(bs.sheet_local().area(), 6000))
  assert_true(approx(materialize(bs).volume(), 6000))
  let holed = @build123d.BuildSheet(thickness=1, b => {
    ignore(b.sketch(s => s.add(@build123d.Rectangle(100, 60))))
    ignore(b.sketch(s => s.add(@build123d.Circle(10)), mode=Subtract))
  })
  let expected = 6000.0 - @math.PI * 100.0
  assert_true(approx(holed.sheet().area(), expected))
  assert_true(approx(materialize(holed).volume(), expected, places=4))
}

///|
test "BuildSheet: touching coplanar sketches merge" {
  let bs = @build123d.BuildSheet(thickness=2, b => {
    ignore(b.sketch(s => s.add(@build123d.Rectangle(10, 10))))
    ignore(
      b.sketch(s => {
        s.locate(@build123d.Locations::points([(10.0, 0.0)]), () => {
          s.add(@build123d.Rectangle(10, 10))
        })
      }),
    )
  })
  assert_eq(bs.sheet().faces().length(), 1)
  assert_true(approx(bs.sheet().area(), 200))
  assert_true(approx(materialize(bs).volume(), 400))
}

///|
test "BuildSheet: a disconnected addition is atomic" {
  ignore(
    rectangle_sheet(10, 10, body=b => {
      let original = b.sheet_local()
      assert_true(
        has_message(
          () => {
            ignore(
              b.sketch(s => {
                s.locate(@build123d.Locations::points([(20.0, 0.0)]), () => {
                  s.add(@build123d.Rectangle(10, 10))
                })
              }),
            )
          },
          "connected shell",
        ),
      )
      assert_true(b.sheet_local().is_same(original))
      assert_true(approx(b.sheet_local().area(), 100))
    }),
  )
}

///|
test "BuildSheet: defaults and invalid parameters" {
  let bs = rectangle_sheet(10, 10, thickness=1.5)
  assert_true(approx(bs.bend_radius(), 1.5))
  assert_true(approx(bs.k_factor(), 0.5))
  assert_eq(bs.sheet_surface(), Inside)
  assert_eq(
    bs.sheet_parameters(),
    @build123d.SheetMetalParameters(thickness=1.5),
  )
  let custom = @build123d.BuildSheet(thickness=1.5, bend_radius=2, _ => ())
  assert_eq(
    custom.sheet_parameters(),
    @build123d.SheetMetalParameters(thickness=1.5, bend_radius=2),
  )
  assert_eq(custom.bend_radius(), 2.0)
  for
    make in [
      () => ignore(@build123d.BuildSheet(thickness=0, _ => ())),
      () => ignore(@build123d.BuildSheet(thickness=1, bend_radius=-1, _ => ())),
      () => ignore(@build123d.BuildSheet(thickness=1, k_factor=1.5, _ => ())),
    ] {
    assert_true(has_message(make, "ValueError"))
  }
}

///|
test "BuildSheet: workplane placement" {
  let bs = @build123d.BuildSheet(
    workplanes=[@geometry.Plane::xz()],
    thickness=1,
    b => ignore(b.sketch(s => s.add(@build123d.Rectangle(10, 10)))),
  )
  assert_true(approx(bs.sheet_local().bounding_box().size.z, 0))
  assert_true(approx(bs.sheet().bounding_box().size.y, 0))
  let material = materialize(bs)
  assert_true(approx(material.bounding_box().size.y, 1))
  assert_true(approx(material.volume(), 100))
}

///|
test "BuildSheet: the reference surface offsets the material" {
  let expected : Array[(@enums.SheetSurface, Double, Double)] = [
    (Inside, -2, 0),
    (Outside, 0, 2),
    (Mid, -1, 1),
    (Neutral, -1.5, 0.5),
  ]
  for item in expected {
    let (surface, min_z, max_z) = item
    let bs = rectangle_sheet(
      10,
      10,
      thickness=2,
      sheet_surface=surface,
      k_factor=0.25,
    )
    let bbox = materialize(bs).bounding_box()
    assert_true(approx(bbox.min.z, min_z))
    assert_true(approx(bbox.max.z, max_z))
  }
}

///|
test "BuildPart: a sheet waits for thicken_sheet" {
  let parent = @build123d.BuildPart(p => {
    let bs = p.sheet(thickness=1, b => {
      ignore(b.sketch(s => s.add(@build123d.Rectangle(10, 10))))
    })
    assert_eq(p.pending_sheets().length(), 1)
    let (pending, parameters) = p.pending_sheets()[0]
    assert_true(pending.is_same(bs.sheet()))
    assert_eq(parameters, bs.sheet_parameters())
    assert_true(p.part().is_empty())
    ignore(p.thicken_sheet())
    assert_eq(p.pending_sheets().length(), 0)
  })
  assert_true(approx(parent.part().volume(), 100))
  assert_eq(
    sheet_message(() => {
      ignore(@build123d.BuildPart(p => ignore(p.thicken_sheet())))
    }),
    "ValueError: A face or sketch must be provided to thicken",
  )
}

///|
test "thicken_sheet: validation" {
  let parameters = @build123d.SheetMetalParameters(thickness=1)
  assert_eq(
    sheet_message(() => {
      ignore(
        @build123d.thicken_sheet(
          @topology.Shell::make_sheet([]),
          sheet_parameters=parameters,
        ),
      )
    }),
    "ValueError: Can't thicken an empty sheet Shell",
  )
}

///|
test "BuildSheet: insert a face, a shell and a builder" {
  let bs = @build123d.BuildSheet(thickness=1, b => {
    b.add(@topology.Face::make_rect(10, 10))
  })
  assert_true(approx(bs.sheet().area(), 100))
  assert_true(approx(materialize(bs).volume(), 100))
  let reusable = @topology.Shell::from_face(@topology.Face::make_rect(10, 10))
  let from_shell = @build123d.BuildSheet(thickness=1, b => b.add(reusable))
  assert_eq(from_shell.sheet().faces().length(), 1)
  assert_true(approx(materialize(from_shell).volume(), 100))
  let source = rectangle_sheet(10, 10, sheet_surface=Neutral)
  let target = @build123d.BuildSheet(
    thickness=1,
    sheet_surface=Neutral,
    b => b.add_sheet(source),
  )
  assert_true(approx(target.sheet().area(), source.sheet().area()))
  assert_true(
    approx(materialize(target).volume(), materialize(source).volume()),
  )
}

///|
test "BuildSheet: insert uses a 3D rotation and the locations" {
  let bs = @build123d.BuildSheet(thickness=1, b => {
    b.locate(@build123d.Locations::points([(0.0, 5.0, 0.0)]), () => {
      b.add(@topology.Face::make_rect(10, 10), rotation=v3(90, 0, 0))
    })
  })
  let bbox = bs.sheet().bounding_box()
  assert_true(approx(bbox.size.x, 10))
  assert_true(approx(bbox.size.y, 0))
  assert_true(approx(bbox.size.z, 10))
  assert_true(approx(bbox.min.y, 5))
  assert_true(approx(materialize(bs).bounding_box().size.y, 1))
}

///|
test "BuildSheet: insert refuses solids and other parameters" {
  ignore(
    @build123d.BuildSheet(thickness=1, b => {
      assert_true(
        has_message(
          () => b.add(@topology.Solid::make_box(1, 1, 1)),
          "only with Mode.SUBTRACT",
        ),
      )
    }),
  )
  let source = rectangle_sheet(10, 10)
  ignore(
    @build123d.BuildSheet(thickness=2, b => {
      assert_true(
        has_message(() => b.add_sheet(source), "same sheet parameters"),
      )
    }),
  )
  ignore(
    @build123d.BuildSheet(thickness=1, sheet_surface=Outside, b => {
      assert_true(
        has_message(() => b.add_sheet(source), "same sheet parameters"),
      )
    }),
  )
  let neutral = rectangle_sheet(10, 10, sheet_surface=Neutral, k_factor=0.25)
  ignore(
    @build123d.BuildSheet(thickness=1, sheet_surface=Neutral, b => {
      assert_true(
        has_message(() => b.add_sheet(neutral), "same sheet parameters"),
      )
    }),
  )
  // a disconnected insert leaves the sheet as it was
  ignore(
    rectangle_sheet(10, 10, body=b => {
      let original = b.sheet_local()
      assert_true(
        has_message(
          () => {
            b.add(@topology.Face::make_rect(10, 10).translate(v3(20, 0, 0)))
          },
          "connected shell",
        ),
      )
      assert_true(b.sheet_local().is_same(original))
    }),
  )
}

///|
/// A 100 x 60 base with one 20mm wall, optionally cut.
fn walled(cut? : (@build123d.BuildSheet) -> Unit raise = _ => ()) -> @topology.Shell raise {
  @build123d.BuildSheet(thickness=1, bend_radius=2, b => {
    ignore(b.sketch(s => s.add(@build123d.Rectangle(100, 60))))
    ignore(
      b.flange(
        [
          b
          .edges()
          .filter_by_geom_type(Line)
          .sort_by(@geometry.Axis::y())[-1],
        ],
        length=20,
      ),
    )
    cut(b)
  }).sheet()
}

///|
fn check_sheet_geometry(sheet : @topology.Shell) -> Unit raise {
  assert_true(sheet.is_valid())
  assert_eq(sheet.shells().length(), 1)
  for face in sheet.faces() {
    let kind = face.geom_type()
    assert_true(kind == Plane || kind == Cylinder)
  }
}

///|
test "solid cutters: a solid punches a hole" {
  let punch = @build123d.Cylinder(4, 20).at(@build123d.Pos(z=-5))
  let sheet = walled(cut=b => b.add(punch, mode=Subtract))
  check_sheet_geometry(sheet)
  let mut holes = 0
  for face in sheet.faces() {
    holes += face.inner_wires().length()
  }
  assert_eq(holes, 1)
  assert_true(approx(sheet.area(), walled().area() - @math.PI * 16, places=3))
}

///|
test "solid cutters: a cut across a bend leaves cylinders" {
  let notch = @build123d.Box(6, 30, 30)
  let before = walled()
  let bend_center = before.faces().filter_by_geom_type(Cylinder)[0].center()
  let sheet = walled(cut=b => {
    b.locate(@build123d.Locations::points([bend_center]), () => b.sub(notch))
  })
  check_sheet_geometry(sheet)
  assert_eq(sheet.faces().filter_by_geom_type(Cylinder).length(), 2)
  assert_true(sheet.area() < before.area())
  // the cut material survives thickening
  let part = @build123d.thicken_sheet(
    sheet,
    sheet_parameters=@build123d.SheetMetalParameters(thickness=1, bend_radius=2),
  )
  assert_true(part.is_valid())
  assert_eq(part.solids().length(), 1)
}

///|
test "solid cutters: a cut may not sever the sheet" {
  assert_true(
    has_message(
      () => ignore(walled(cut=b => b.sub(@build123d.Box(10, 200, 200)))),
      "ValueError",
    ),
  )
}

///|
test "thicken_sheet: every reference surface gives one solid" {
  let sheet = walled()
  let counts = []
  for surface in [
    @enums.SheetSurface::Inside,
    Outside,
    Mid,
    Neutral,
  ] {
    let parameters = @build123d.SheetMetalParameters(
      thickness=1,
      bend_radius=2,
      sheet_surface=surface,
      k_factor=0.4,
    )
    let part = @build123d.thicken_sheet(sheet, sheet_parameters=parameters)
    assert_true(part.is_valid())
    assert_eq(part.solids().length(), 1)
    counts.push(part.faces().length())
  }
  for c in counts {
    assert_eq(c, counts[0])
  }
  let flat = @topology.Shell::from_face(@topology.Face::make_rect(100, 60))
  let box = @build123d.thicken_sheet(
    flat,
    sheet_parameters=@build123d.SheetMetalParameters(
      thickness=2,
      sheet_surface=Mid,
    ),
  ).bounding_box()
  assert_true(approx(box.min.z, -1))
  assert_true(approx(box.max.z, 1))
}
