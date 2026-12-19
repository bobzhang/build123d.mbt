// Ported from build123d tests/test_build_sheet.py: flange (TestFlange,
// TestFlangeNegativeGaps, TestFlangePosition, TestLengthFrom,
// TestLengthMode), bend (TestBend, TestBendAllowance, TestSheetSelectors),
// jog (TestJog), hem (TestHem, TestHemParameters), unfold
// (TestUnfoldOperation, TestUnfoldFaceMap, TestUnfold) and sheet_shells
// (TestSheetShells). Helpers right_edge, materialize, sheet_message,
// has_message, approx, rectangle_sheet and v3 are in build_sheet_test.mbt.

///|
fn ops_params(
  thickness~ : Double = 1.0,
  bend_radius? : Double,
  k_factor~ : Double = 0.5,
  sheet_surface~ : @enums.SheetSurface = Inside,
) -> @build123d.SheetMetalParameters raise {
  @build123d.SheetMetalParameters(
    thickness~,
    bend_radius?,
    k_factor~,
    sheet_surface~,
  )
}

///|
/// The faces of a sheet with a z near zero, of one kind.
fn flat_at_zero(sheet : @topology.Shell) -> Array[@topology.Face] raise {
  let out = []
  for f in sheet.flats() {
    if f.center().z.abs() < 1.0e-9 {
      out.push(f)
    }
  }
  out
}

///|
/// A plate split into two faces along x = 0 (build123d's
/// `split(bs.faces()[0], bisect_by=Plane.YZ, keep=Keep.BOTH)`).
fn split_halves(b : @build123d.BuildSheet, axis_x~ : Bool = true) -> Unit raise {
  let plane = if axis_x { @geometry.Plane::yz() } else { @geometry.Plane::xz() }
  let faces = b.sheet_local().faces().to_array()
  let target = faces.filter(f => f.geom_type() == Plane)
  let face = target[0]
  let pieces = []
  for keep in [@enums.Keep::Top, Bottom] {
    for piece in @topology.ShapeOps::split(face, ByPlane(plane), keep~) {
      pieces.append(piece.faces().to_array())
    }
  }
  let rest = faces.filter(f => !f.is_same(face))
  b.add(@topology.Shell::make_sheet(rest + pieces), mode=Replace)
}

///|
test "outward_direction handles both edge orientations" {
  let face = @topology.Face::make_rect(20, 10)
  let edges = face.edges().to_array()
  edges.push(edges[0].reversed())
  for edge in edges {
    let (outward, normal) = @build123d.outward_direction(edge, face)
    let probe = edge.position_at(0.5) + outward.multiply(1.0e-4)
    assert_false(face.is_inside(probe))
    assert_true(approx(normal.z, 1, places=6))
  }
}

///|
test "flange: surface and material" {
  let bs = rectangle_sheet(100, 60, bend_radius=2, body=b => {
    let result = b.flange(right_edge(b.sheet_local()), length=10)
    assert_eq(result.faces().filter_by_geom_type(Plane).length(), 2)
    assert_eq(result.faces().filter_by_geom_type(Cylinder).length(), 1)
  })
  let sector = @math.PI / 4.0 * (9.0 - 4.0) * 60.0
  let material = materialize(bs)
  assert_true(approx(material.volume(), 6000.0 + sector + 600.0, places=3))
  assert_true(bs.sheet().is_valid())
  assert_true(material.is_valid())
  let bbox = material.bounding_box()
  assert_true(approx(bbox.max.z, 12, places=3))
  assert_true(approx(bbox.max.x, 53, places=3))
}

///|
test "flange: positive and negative direction" {
  for angle in [90.0, -90.0] {
    let bs = rectangle_sheet(20, 10, bend_radius=2, body=b => {
      ignore(b.flange(right_edge(b.sheet_local()), length=5, angle~))
    })
    let bbox = bs.sheet().bounding_box()
    if angle > 0.0 {
      assert_true(bbox.max.z > 0.0)
      assert_true(approx(bbox.min.z, 0))
    } else {
      assert_true(bbox.min.z < 0.0)
      assert_true(approx(bbox.max.z, 0))
    }
  }
}

///|
test "flange: the bend is drawn at the reference surface's radius" {
  let expected : Array[(Double, @enums.SheetSurface, Double)] = [
    (90, Inside, 2),
    (90, Outside, 3),
    (90, Mid, 2.5),
    (90, Neutral, 2.25),
    (-90, Inside, 3),
    (-90, Outside, 2),
    (-90, Mid, 2.5),
    (-90, Neutral, 2.75),
  ]
  for item in expected {
    let (angle, surface, radius) = item
    let bs = rectangle_sheet(
      20,
      10,
      bend_radius=2,
      sheet_surface=surface,
      k_factor=0.25,
      body=b => ignore(b.flange(right_edge(b.sheet_local()), length=5, angle~)),
    )
    let cylinder = bs.sheet().faces().filter_by_geom_type(Cylinder)[0]
    assert_true(approx(cylinder.radius().unwrap(), radius))
    assert_true(materialize(bs).is_valid())
  }
}

///|
test "flange: gaps and several edges" {
  let bs = rectangle_sheet(100, 60, bend_radius=2, body=b => {
    ignore(b.flange(right_edge(b.sheet_local()), length=10, gaps=(5, 10)))
  })
  let trimmed = 60.0 - 5.0 - 10.0
  let sector = @math.PI / 4.0 * (9.0 - 4.0) * trimmed
  assert_true(
    approx(materialize(bs).volume(), 6000.0 + sector + 10.0 * trimmed, places=3),
  )
  let multi = rectangle_sheet(100, 60, bend_radius=2, body=b => {
    ignore(
      b.flange(
        b.edges().filter_by_geom_type(Line).to_array(),
        length=10,
        gaps=(3.1, 3.1),
      ),
    )
  })
  assert_eq(multi.sheet().faces().filter_by_geom_type(Cylinder).length(), 4)
  assert_eq(multi.sheet().faces().filter_by_geom_type(Plane).length(), 5)
  assert_true(materialize(multi).is_valid())
}

///|
test "flange: errors" {
  ignore(
    rectangle_sheet(20, 20, body=b => {
      let edge = right_edge(b.sheet_local())
      assert_eq(
        sheet_message(() => ignore(b.flange(edge, length=0))),
        "ValueError: length must be positive",
      )
      assert_eq(
        sheet_message(() => ignore(b.flange(edge, length=5, angle=0))),
        "ValueError: angle must be in [-270, 270] degrees and non-zero",
      )
      assert_true(
        has_message(() => ignore(b.flange(edge, length=5, angle=271)), "angle"),
      )
      assert_eq(
        sheet_message(() => ignore(b.flange(edge, length=5, radius=-1))),
        "ValueError: radius can't be negative",
      )
      assert_true(
        has_message(
          () => ignore(b.flange(edge, length=5, gaps=(15, 15))),
          "ValueError",
        ),
      )
      // a negative gap extends the bend past the edge, so it is allowed
      assert_eq(b.flange(edge, length=5, gaps=(-1, 0)).faces().length(), 3)
    }),
  )
  assert_eq(
    sheet_message(() => {
      ignore(@build123d.flange([], length=5, sheet_parameters=ops_params()))
    }),
    "ValueError: flange requires at least one edge",
  )
  ignore(
    @build123d.BuildSheet(thickness=1, b => {
      ignore(b.sketch(s => s.add(@build123d.Circle(10))))
      assert_true(
        has_message(
          () => ignore(b.flange([b.edges()[0]], length=5)),
          "must be linear",
        ),
      )
    }),
  )
}

///|
test "flange: algebra mode" {
  let sheet = @topology.Shell::from_face(@build123d.Rectangle(100, 60).face())
  let parameters = ops_params(
    bend_radius=2,
    k_factor=0.4,
    sheet_surface=Outside,
  )
  let result = @build123d.flange(
    right_edge(sheet),
    length=10,
    sheet_parameters=parameters,
  )
  assert_eq(result.faces().filter_by_geom_type(Cylinder).length(), 1)
  assert_true(
    approx(result.faces().filter_by_geom_type(Cylinder)[0].radius().unwrap(), 3),
  )
  assert_true(result.is_valid())
  assert_true(
    has_message(
      () => ignore(@build123d.flange(right_edge(sheet), length=5)),
      "required in Algebra mode",
    ),
  )
  // a bare face is a blank of its own
  let face = @topology.Face::make_rect(20, 10)
  let edge = face
    .edges()
    .filter_by_axis(@geometry.Axis::y())
    .sort_by(@geometry.Axis::x())[-1]
  let from_face = @build123d.flange(
    [edge],
    length=5,
    radius=2,
    sheet_parameters=ops_params(),
  )
  assert_eq(from_face.faces().length(), 3)
  assert_true(
    has_message(
      () => {
        ignore(
          @build123d.flange(
            [@topology.Edge::make_line(v3(0, 0, 0), v3(0, 10, 0))],
            length=5,
            radius=2,
            sheet_parameters=ops_params(),
          ),
        )
      },
      "Face, Sketch, or Shell",
    ),
  )
  let shared = from_face
    .edges()
    .filter_by_geom_type(Line)
    .filter_by(e => {
      @topology.topo_explore_connected_faces(e, parent=from_face).length() == 2
    })[0]
  assert_true(
    has_message(
      () => {
        ignore(
          @build123d.flange(
            [shared],
            length=5,
            radius=2,
            sheet_parameters=ops_params(),
          ),
        )
      },
      "free sheet boundary",
    ),
  )
}

///|
test "flange: a negative gap runs the wall past its edge" {
  let bs = rectangle_sheet(100, 100, thickness=1.5, bend_radius=1.5, body=b => {
    ignore(
      b.flange(
        [b.rims().sort_by(@geometry.Axis::x())[-1]],
        length=40,
        gaps=(-10, -10),
      ),
    )
  })
  let wall = bs.sheet().flats().sort_by(@geometry.Axis::x())[-1]
  assert_eq(bs.sheet().faces().length(), 3)
  assert_true(bs.sheet().is_valid())
  assert_true(approx(wall.bounding_box().size.y, 120))
  assert_true(bs.unfold().flat.is_valid())
}

///|
test "flange: flanges run past a corner are mitred on the blank" {
  let allowance = @math.PI / 2.0 * 2.25
  for item in [(4, 1.3 * 1.3), (3, 1.3 * 1.3 * @math.tan(@math.PI / 6.0))] {
    let (sides, shared) = item
    let mut base = 0.0
    let mut edge = 0.0
    let bs = @build123d.BuildSheet(thickness=1.5, bend_radius=1.5, b => {
      ignore(b.sketch(s => s.add(@build123d.RegularPolygon(60, sides))))
      base = b.sheet_local().area()
      edge = b.rims()[0].length()
      ignore(b.flange(b.rims().to_array(), length=40, gaps=(-1.3, -1.3)))
    })
    assert_true(bs.sheet().is_valid())
    let flat = bs.unfold().flat
    let n = sides.to_double()
    let extended = n * (edge + 2.0 * 1.3) * (allowance + 40.0)
    assert_true(
      approx(
        @topology.precise_area(flat),
        base + extended - n * shared,
        places=4,
      ),
    )
  }
}

///|
test "flange: a set back bend refuses a negative gap" {
  ignore(
    rectangle_sheet(100, 100, thickness=1.5, bend_radius=1.5, body=b => {
      assert_true(
        has_message(
          () => {
            ignore(
              b.flange(
                b.rims().to_array(),
                length=40,
                gaps=(-1, -1),
                position=MaterialInside,
              ),
            )
          },
          "leave gaps wider",
        ),
      )
    }),
  )
}

///|
fn flanged_at(
  position : @enums.BendPosition,
  angle~ : Double = 90.0,
  gaps~ : (Double, Double) = (0.0, 0.0),
) -> @build123d.BuildSheet raise {
  rectangle_sheet(100, 60, bend_radius=2, body=b => {
    ignore(
      b.flange(right_edge(b.sheet_local()), length=10, angle~, position~, gaps~),
    )
  })
}

///|
fn position_setback(position : @enums.BendPosition) -> Double {
  let allowance = 2.5 * @math.PI / 2.0
  match position {
    BendOutside => 0.0
    Center => allowance / 2.0
    MaterialInside => 2.0
    MaterialOutside => 3.0
  }
}

///|
let all_positions : Array[@enums.BendPosition] = [
  BendOutside,
  Center,
  MaterialInside,
  MaterialOutside,
]

///|
test "flange position: the bend is set back from the edge" {
  for position in all_positions {
    for angle in [90.0, -90.0] {
      let bs = flanged_at(position, angle~)
      let base = bs.sheet().flats().sort_by(@geometry.Axis::x())[0]
      assert_true(
        approx(
          base.bounding_box().max.x,
          50.0 - position_setback(position),
          places=6,
        ),
      )
      assert_eq(bs.sheet().faces().length(), 3)
      assert_true(materialize(bs).is_valid())
    }
  }
}

///|
test "flange position: the mould lines land on the edge" {
  for angle in [90.0, -90.0] {
    let inside = materialize(flanged_at(MaterialInside, angle~))
    assert_true(approx(inside.bounding_box().max.x, 51, places=6))
    let outside = materialize(flanged_at(MaterialOutside, angle~))
    assert_true(approx(outside.bounding_box().max.x, 50, places=6))
  }
}

///|
test "flange position: the blank round trips" {
  let allowance = 2.5 * @math.PI / 2.0
  for position in all_positions {
    let bs = flanged_at(position)
    let flat = @build123d.unfold(
        bs.sheet(),
        sheet_parameters=bs.sheet_parameters(),
      ).flat
    let length = 110.0 + allowance - position_setback(position)
    assert_true(approx(flat.bounding_box().size.x, length, places=6))
    assert_true(approx(@topology.precise_area(flat), 60.0 * length, places=4))
  }
}

///|
test "flange position: gaps leave the face beside the bend alone" {
  let bs = flanged_at(MaterialOutside, gaps=(5, 5))
  let base = bs.sheet().flats().sort_by(@geometry.Axis::x())[0]
  assert_true(approx(base.bounding_box().max.x, 50, places=6))
  assert_true(approx(base.area(), 6000.0 - 3.0 * 50.0, places=6))
  assert_true(materialize(bs).is_valid())
}

///|
test "flange position: the outline rolls into the bend" {
  let bs = @build123d.BuildSheet(thickness=1, bend_radius=5, b => {
    ignore(
      b.sketch(s => {
        s.add(@build123d.Rectangle(100, 60))
        s.locate(@build123d.Locations::points([(47.0, 0.0)]), () => {
          s.sub(@build123d.Circle(1))
        })
      }),
    )
    ignore(
      b.flange(right_edge(b.sheet_local()), length=10, position=MaterialOutside),
    )
  })
  let bend = bs.sheet().bends()[0]
  assert_eq(bend.inner_wires().length(), 1)
  assert_eq(
    bs.sheet().flats().sort_by(@geometry.Axis::x())[0].inner_wires().length(),
    0,
  )
  let flat = @build123d.unfold(
      bs.sheet(),
      sheet_parameters=bs.sheet_parameters(),
    ).flat
  let allowance = 5.5 * @math.PI / 2.0
  assert_true(
    approx(
      @topology.precise_area(flat),
      60.0 * (110.0 + allowance - 6.0) - @math.PI,
      places=4,
    ),
  )
  assert_true(materialize(bs).is_valid())
}

///|
test "flange position: flanges on every edge share the face" {
  let bs = rectangle_sheet(100, 60, bend_radius=2, body=b => {
    ignore(
      b.flange(
        b.edges().to_array(),
        length=10,
        gaps=(3.1, 3.1),
        position=MaterialInside,
      ),
    )
  })
  assert_eq(bs.sheet().bends().length(), 4)
  assert_eq(bs.sheet().flats().length(), 5)
  let base = bs.sheet().flats().sort_by(@geometry.Axis::z())[0]
  assert_true(
    approx(
      base.area(),
      6000.0 - 2.0 * 2.0 * (100.0 + 60.0 - 4.0 * 3.1),
      places=6,
    ),
  )
  let material = materialize(bs)
  assert_true(material.is_valid())
  assert_true(approx(material.bounding_box().max.x, 51, places=6))
}

///|
test "flange position: overlapping bends and short faces are refused" {
  ignore(
    rectangle_sheet(100, 60, bend_radius=2, body=b => {
      assert_true(
        has_message(
          () => {
            ignore(
              b.flange(b.edges().to_array(), length=10, position=MaterialInside),
            )
          },
          "gaps wider than 2",
        ),
      )
      ignore(
        b.flange(
          b.edges().to_array(),
          length=10,
          gaps=(2.5, 2.5),
          position=MaterialInside,
        ),
      )
      assert_eq(b.bends().length(), 4)
    }),
  )
  ignore(
    rectangle_sheet(4, 60, bend_radius=10, body=b => {
      assert_true(
        has_message(
          () => {
            ignore(
              b.flange(
                right_edge(b.sheet_local()),
                length=10,
                position=MaterialOutside,
              ),
            )
          },
          "does not fit",
        ),
      )
    }),
  )
  ignore(
    rectangle_sheet(100, 60, bend_radius=2, body=b => {
      let edge = right_edge(b.sheet_local())
      assert_true(
        has_message(
          () => {
            ignore(
              b.flange(edge, length=10, angle=180, position=MaterialInside),
            )
          },
          "mould line",
        ),
      )
      // a 180 fold has no corner to place, but the bend still has a middle
      ignore(b.flange(edge, length=10, angle=180, position=Center))
      assert_eq(b.bends().length(), 1)
    }),
  )
}

///|
test "flange position: algebra mode and selectors" {
  let result = @build123d.flange(
    right_edge(@topology.Shell::from_face(@build123d.Rectangle(100, 60).face())),
    length=10,
    position=MaterialInside,
    sheet_parameters=ops_params(bend_radius=2),
  )
  assert_true(result.is_valid())
  assert_true(
    approx(
      result.flats().sort_by(@geometry.Axis::x())[0].bounding_box().max.x,
      48,
      places=6,
    ),
  )
  assert_eq(result.rims().length(), 6)
  assert_eq(result.fold_lines().length(), 0)
}

///|
fn flanged_from(
  length_from : @enums.LengthFrom,
  angle~ : Double = 90.0,
  position~ : @enums.BendPosition = BendOutside,
) -> @build123d.BuildSheet raise {
  rectangle_sheet(100, 60, bend_radius=2, body=b => {
    ignore(
      b.flange(
        right_edge(b.sheet_local()),
        length=10,
        angle~,
        length_from~,
        position~,
      ),
    )
  })
}

///|
test "length_from: the wall ends the length from the sharp" {
  let origins : Array[@enums.LengthFrom] = [Tangent, InnerSharp, OuterSharp]
  for item in [(90.0, [12.0, 10, 9]), (-90.0, [13.0, 11, 10])] {
    let (angle, tops) = item
    for i, origin in origins {
      let material = materialize(flanged_from(origin, angle~))
      let bbox = material.bounding_box()
      let reach = if angle > 0.0 { bbox.max.z } else { -bbox.min.z }
      assert_true(approx(reach, tops[i], places=6))
      assert_true(material.is_valid())
    }
  }
}

///|
test "length_from: an acute fold takes the sharp from its tangent" {
  let wall = flanged_from(OuterSharp, angle=60)
    .sheet()
    .flats()
    .sort_by(@geometry.Axis::z())[-1]
  assert_true(
    approx(wall.area() / 60.0, 10.0 - 3.0 * @math.tan(@math.PI / 6.0), places=6),
  )
  let inner = flanged_from(InnerSharp, angle=60)
    .sheet()
    .flats()
    .sort_by(@geometry.Axis::z())[-1]
  assert_true(
    approx(
      inner.area() / 60.0,
      10.0 - 2.0 * @math.tan(@math.PI / 6.0),
      places=6,
    ),
  )
  let bbox = materialize(flanged_from(OuterSharp, position=MaterialOutside)).bounding_box()
  assert_true(approx(bbox.max.x, 50, places=6))
  assert_true(approx(bbox.max.z, 9, places=6))
  assert_true(approx(bbox.min.z, -1, places=6))
}

///|
test "length_from and length_mode: validation" {
  let bs = rectangle_sheet(100, 60, bend_radius=2, body=b => {
    let edge = right_edge(b.sheet_local())
    assert_true(
      has_message(
        () => ignore(b.flange(edge, length=3, length_from=OuterSharp)),
        "no wall",
      ),
    )
    assert_true(
      has_message(
        () => {
          ignore(b.flange(edge, length=10, angle=180, length_from=InnerSharp))
        },
        "mould line",
      ),
    )
    assert_true(
      has_message(
        () => ignore(b.flange(edge, length=10, angle=180, length_mode=Vertical)),
        "no height",
      ),
    )
    assert_true(
      has_message(
        () => {
          ignore(b.flange(edge, length=10, angle=90, length_mode=Horizontal))
        },
        "no run",
      ),
    )
    // a wall just longer than the setback is a wall
    ignore(b.flange(edge, length=3.001, length_from=OuterSharp))
  })
  assert_eq(bs.sheet().flats().length(), 2)
}

///|
fn wall_of(
  length : Double,
  length_mode : @enums.LengthMode,
  angle : Double,
) -> Double raise {
  let bs = rectangle_sheet(100, 60, bend_radius=2, body=b => {
    ignore(b.flange(right_edge(b.sheet_local()), length~, angle~, length_mode~))
  })
  bs.sheet().flats().sort_by_key(f => f.area())[0].area() / 60.0
}

///|
test "length_mode: height and run are sides of the wall's triangle" {
  let wall = wall_of(10, Diagonal, 60)
  let rad = @math.PI / 3.0
  for
    item in [
      (@enums.LengthMode::Vertical, 10.0 * @math.sin(rad)),
      (Horizontal, 10.0 * @math.cos(rad)),
    ] {
    let (mode, side) = item
    for angle in [60.0, -60.0] {
      assert_true(approx(wall_of(side, mode, angle), wall, places=6))
    }
  }
  assert_true(
    approx(wall_of(10, Vertical, 90), wall_of(10, Diagonal, 90), places=6),
  )
  // at 120 degrees the wall leans back; its run is still a size
  assert_true(
    approx(
      wall_of(10.0 * @math.cos(rad), Horizontal, 120),
      wall_of(10, Diagonal, 120),
      places=6,
    ),
  )
}

///|
/// A flat blank already divided along the lines it folds on.
fn blank(
  cuts : Array[Double],
  width : Double,
  depth~ : Double = 5.0,
) -> @topology.Shell raise {
  let bounds = [0.0] + cuts + [width]
  let faces = []
  for i in 0..<(bounds.length() - 1) {
    let near = bounds[i]
    let far = bounds[i + 1]
    faces.push(
      @topology.Face::make_rect(far - near, depth).translate(
        v3((near + far) / 2.0, 0, 0),
      ),
    )
  }
  @topology.Shell::make_sheet(faces)
}

///|
let bend_parameters : @build123d.SheetMetalParameters = try! @build123d.SheetMetalParameters(
  thickness=1,
  bend_radius=1,
  sheet_surface=Neutral,
)

///|
/// The foldable face nearest the origin, and its fold line.
fn leftmost_fold(
  sheet : @topology.Shell,
) -> (@topology.Face, @topology.Edge) raise {
  let faces = sheet
    .faces()
    .filter_by_geom_type(Plane)
    .filter_by(f => f.fold_lines().length() > 0)
    .sort_by(@geometry.Axis::x())
  (faces[0], faces[0].fold_lines()[0])
}

///|
test "bend: the bend takes its own width from the sheet" {
  let arc = @math.PI / 2.0 * 1.5
  let (_, line) = leftmost_fold(blank([5.0], 10.0))
  let result = @build123d.bend(
    line,
    angle=90,
    radius=1,
    sheet_parameters=bend_parameters,
  )
  assert_true(result.is_valid())
  let legs = result.flats().to_array().map(f => f.area() / 5.0)
  legs.sort()
  let arcs = result.bends().to_array().map(f => f.area() / 5.0)
  assert_true(approx(arcs[0], arc, places=6))
  assert_true(approx(legs[1], 5.0, places=6))
  assert_true(approx(legs[0], 5.0 - arc, places=6))
  assert_true(approx(result.area() / 5.0, 10.0, places=6))
}

///|
test "bend: the face the edge came from stays" {
  for item in [(true, 3.0), (false, 7.0)] {
    let (near, expected) = item
    let sheet = blank([3.0], 10.0)
    let faces = sheet.faces().sort_by(@geometry.Axis::x())
    let face = if near { faces[0] } else { faces[-1] }
    let result = @build123d.bend(
      face.fold_lines()[0],
      angle=90,
      radius=1,
      sheet_parameters=bend_parameters,
    )
    let flat = flat_at_zero(result)
    assert_eq(flat.length(), 1)
    assert_true(approx(flat[0].area() / 5.0, expected, places=6))
  }
}

///|
test "bend: position moves the bend along the line" {
  for
    item in [
      (@enums.BendPosition::BendOutside, 0.0),
      (MaterialInside, 1.0),
      (Center, @math.PI / 2.0 * 1.5 / 2.0),
      (MaterialOutside, 2.0),
    ] {
    let (position, setback) = item
    let (_, line) = leftmost_fold(blank([5.0], 10.0))
    let result = @build123d.bend(
      line,
      angle=90,
      radius=1,
      position~,
      sheet_parameters=bend_parameters,
    )
    let fixed = flat_at_zero(result)
    assert_true(approx(fixed[0].area() / 5.0, 5.0 - setback, places=6))
    assert_true(approx(result.area() / 5.0, 10.0, places=6))
  }
}

///|
test "bend: folds chain and carry what is attached" {
  let mut sheet = blank([8.0, 16.0, 24.0], 32.0)
  for angle in [90.0, -90.0, 90.0] {
    let (_, line) = leftmost_fold(sheet)
    sheet = @build123d.bend(
      line,
      angle~,
      radius=1,
      sheet_parameters=bend_parameters,
    )
  }
  assert_true(sheet.is_valid())
  assert_eq(sheet.faces().length(), 7)
  assert_true(approx(sheet.area() / 5.0, 32.0, places=6))
  let part = @build123d.thicken_sheet(sheet, sheet_parameters=bend_parameters)
  assert_true(
    approx(
      part.volume(),
      @build123d.unfold(sheet, sheet_parameters=bend_parameters).flat.area(),
      places=5,
    ),
  )
}

///|
test "bend: input validation" {
  let sheet = blank([5.0], 10.0)
  let (face, line) = leftmost_fold(sheet)
  let free = face
    .edges()
    .filter_by(e => {
      @topology.topo_explore_connected_faces(e, parent=sheet).length() == 1 &&
      (e.length() - 5.0).abs() < 1.0e-9
    })[0]
  assert_true(
    has_message(
      () => {
        ignore(
          @build123d.bend(
            @topology.Edge::make_line(v3(5, -2.5, 0), v3(5, 2.5, 0)),
            sheet_parameters=bend_parameters,
          ),
        )
      },
      "not selected through a face",
    ),
  )
  assert_true(
    has_message(
      () => ignore(@build123d.bend(free, sheet_parameters=bend_parameters)),
      "shared with exactly one other face",
    ),
  )
  assert_true(
    has_message(
      () => {
        ignore(@build123d.bend(line, angle=0, sheet_parameters=bend_parameters))
      },
      "non-zero",
    ),
  )
  assert_true(
    has_message(
      () => {
        ignore(
          @build123d.bend(
            line,
            angle=90,
            radius=4,
            sheet_parameters=bend_parameters,
          ),
        )
      },
      "does not fit",
    ),
  )
  assert_true(
    has_message(
      () => {
        ignore(
          @build123d.bend(
            line,
            angle=180,
            position=MaterialInside,
            sheet_parameters=bend_parameters,
          ),
        )
      },
      "never meet",
    ),
  )
  assert_true(
    has_message(
      () => ignore(@build123d.bend(line)),
      "sheet_parameters is required",
    ),
  )
  // an edge taken off the sheet, not through a face, cannot say what stays
  let loose = sheet
    .edges()
    .filter_by(e => {
      @topology.topo_explore_connected_faces(e, parent=sheet).length() == 2
    })[0]
  assert_true(
    has_message(
      () => ignore(@build123d.bend(loose, sheet_parameters=bend_parameters)),
      "not selected through a face",
    ),
  )
}

///|
test "bend: the face is found through a wire too" {
  let sheet = blank([5.0], 10.0)
  let face = sheet.faces().sort_by(@geometry.Axis::x())[0]
  let line = face
    .outer_wire()
    .edges()
    .filter_by(e => {
      @topology.topo_explore_connected_faces(e, parent=sheet).length() == 2
    })[0]
  let result = @build123d.bend(
    line,
    angle=90,
    radius=1,
    sheet_parameters=bend_parameters,
  )
  assert_true(approx(flat_at_zero(result)[0].area() / 5.0, 5.0, places=6))
}

///|
test "bend: an edge of a bend, or a bend, cannot be folded" {
  let (_, line) = leftmost_fold(blank([5.0], 10.0))
  let folded = @build123d.bend(
    line,
    angle=90,
    radius=1,
    sheet_parameters=bend_parameters,
  )
  let cylinder = folded.faces().filter_by_geom_type(Cylinder)[0]
  let tangent = cylinder.edges().filter_by_geom_type(Line)[0]
  assert_true(
    has_message(
      () => ignore(@build123d.bend(tangent, sheet_parameters=bend_parameters)),
      "selected through a planar face",
    ),
  )
  let base = folded
    .faces()
    .filter_by_geom_type(Plane)
    .sort_by(@geometry.Axis::x())[0]
  let shared = base
    .edges()
    .filter_by(e => {
      @topology.topo_explore_connected_faces(e, parent=folded).length() == 2
    })[0]
  assert_true(
    has_message(
      () => ignore(@build123d.bend(shared, sheet_parameters=bend_parameters)),
      "already bent",
    ),
  )
}

///|
test "bend allowance: the legs share what the allowance leaves" {
  let allowance = (2.0 + 0.33 * 3.0) * @math.PI / 2.0
  for surface in [@enums.SheetSurface::Inside, Outside, Mid, Neutral] {
    for angle in [90.0, -90.0] {
      let bs = @build123d.BuildSheet(
        thickness=3,
        bend_radius=2,
        k_factor=0.33,
        sheet_surface=surface,
        b => {
          ignore(b.sketch(s => s.add(@build123d.Rectangle(40, 100))))
          split_halves(b, axis_x=false)
          let fold_line = b.faces().sort_by(@geometry.Axis::y())[-1]
            .edges()
            .filter_by_axis(@geometry.Axis::x())
            .sort_by(@geometry.Axis::y())[0]
          ignore(b.bend(fold_line, angle~, position=Center))
        },
      )
      let sheet = bs.sheet()
      let legs = sheet.faces().filter_by_geom_type(Plane)
      assert_eq(legs.length(), 2)
      for leg in legs {
        assert_true(
          approx(leg.area() / 40.0, (100.0 - allowance) / 2.0, places=6),
        )
      }
      assert_true(
        approx(
          sheet.bends()[0].radius().unwrap(),
          @build123d.reference_radius(2, bs.sheet_parameters(), angle),
          places=6,
        ),
      )
      let flat = bs.unfold().flat
      assert_true(approx(flat.area(), 4000, places=4))
      assert_true(approx(flat.bounding_box().size.y, 100, places=6))
    }
  }
}

///|
test "selectors: fold lines and rims" {
  let bs = rectangle_sheet(40, 100, body=b => {
    split_halves(b, axis_x=false)
    assert_eq(b.fold_lines().length(), 1)
    assert_true(approx(b.fold_lines()[0].length(), 40, places=6))
    assert_eq(b.rims().length(), 6)
  })
  let sheet = bs.sheet()
  assert_eq(sheet.fold_lines().length(), 1)
  assert_eq(sheet.rims().length(), 6)
  for flat in sheet.flats() {
    assert_eq(flat.fold_lines().length(), 1)
    assert_eq(flat.rims().length(), 3)
  }
  ignore(
    rectangle_sheet(40, 20, bend_radius=2, body=b => {
      ignore(b.flange([b.edges().sort_by(@geometry.Axis::x())[-1]], length=10))
      assert_eq(b.fold_lines().length(), 0)
      assert_eq(b.rims().length(), 6)
      assert_eq(b.rims(select=Last).length(), 3)
      for e in b.rims(select=Last) {
        assert_true(e.center().x > 20.0)
      }
    }),
  )
  assert_true(
    has_message(
      () => ignore(@topology.Face::make_rect(1, 1).fold_lines()),
      "not selected from a sheet",
    ),
  )
  assert_true(
    has_message(
      () => ignore(@topology.Face::make_rect(1, 1).rims()),
      "not selected from a sheet",
    ),
  )
}

///|
test "selectors: a bend in builder mode through a flat" {
  let bs = rectangle_sheet(10, 5, bend_radius=1, sheet_surface=Neutral, body=b => {
    split_halves(b)
    let near = b.flats().sort_by(@geometry.Axis::x())[0]
    ignore(b.bend(near.fold_lines()[0], angle=90))
    assert_eq(b.bends().length(), 1)
    assert_eq(b.flats().length(), 2)
    assert_true(
      approx(
        b.flats().sort_by(@geometry.Axis::z())[0].normal_at().z,
        1,
        places=6,
      ),
    )
    assert_true(
      approx(
        b.flats().sort_by(@geometry.Axis::z())[-1].normal_at().x.abs(),
        1,
        places=6,
      ),
    )
  })
  assert_true(bs.sheet().is_valid())
}

///|
test "selectors: LAST is what the operation made or moved" {
  ignore(
    rectangle_sheet(100, 60, bend_radius=2, body=b => {
      ignore(
        b.flange(
          [b.edges().sort_by(@geometry.Axis::x())[-1]],
          length=10,
          position=MaterialInside,
        ),
      )
      // the bend and its wall; the base was only notched
      assert_eq(b.faces(select=Last).length(), 2)
      assert_eq(b.bends(select=Last).length(), 1)
      for f in b.faces(select=Last) {
        assert_true(f.center().x > 45.0)
      }
    }),
  )
  ignore(
    rectangle_sheet(100, 60, bend_radius=2, body=b => {
      split_halves(b)
      ignore(b.flange([b.rims().sort_by(@geometry.Axis::x())[-1]], length=10))
      ignore(
        b.bend(
          b.flats().sort_by(@geometry.Axis::x())[0].fold_lines()[0],
          angle=30,
        ),
      )
      let last = b.faces(select=Last)
      // the bend, the far flat, its bend and wall
      assert_eq(last.length(), 4)
      for f in last {
        assert_false(f.center().x < 0.0)
      }
      assert_eq(b.faces().length(), 5)
    }),
  )
}

///|
test "selectors: a fold line survives a later operation" {
  ignore(
    rectangle_sheet(100, 60, bend_radius=2, body=b => {
      split_halves(b)
      assert_eq(b.fold_lines().length(), 1)
      ignore(b.flange([b.rims().sort_by(@geometry.Axis::y())[-1]], length=10))
      assert_eq(b.fold_lines().length(), 1)
      ignore(
        b.bend(
          b.flats().sort_by(@geometry.Axis::x())[0].fold_lines()[0],
          angle=90,
        ),
      )
      assert_eq(b.bends().length(), 2)
    }),
  )
}

///|
test "selectors: a sheet of one flat has only rims" {
  ignore(
    @build123d.BuildSheet(thickness=3, bend_radius=5, b => {
      ignore(
        b.sketch(s => {
          s.add(@build123d.Rectangle(200, 300))
          s.locate(@build123d.GridLocations(20, 20, 5, 5), () => {
            s.sub(@build123d.Circle(5))
          })
        }),
      )
      let flat = b.flats()[0]
      assert_eq(flat.rims().length(), 4 + 25)
      assert_eq(flat.rims().length(), b.rims().length())
      assert_eq(flat.rims().filter_by_geom_type(Circle).length(), 25)
      assert_eq(flat.fold_lines().length(), 0)
    }),
  )
}

///|
fn jogged(
  offset : Double,
  angle~ : Double = 90.0,
  position~ : @enums.BendPosition = BendOutside,
) -> @build123d.BuildSheet raise {
  rectangle_sheet(100, 60, bend_radius=2, body=b => {
    split_halves(b)
    let line = b.flats().sort_by(@geometry.Axis::x())[0].fold_lines()[0]
    ignore(b.jog([line], offset~, angle~, position~))
  })
}

///|
test "jog: the far flat steps by the offset" {
  for offset in [10.0, -10.0] {
    for angle in [90.0, 60.0, 120.0] {
      let bs = jogged(offset, angle~)
      let flats = bs.sheet().flats().sort_by(@geometry.Axis::x())
      assert_eq(flats.length(), 3)
      assert_eq(bs.sheet().bends().length(), 2)
      assert_true(approx(flats[0].center().z, 0, places=6))
      assert_true(approx(flats[-1].center().z, offset, places=6))
      assert_true(approx(flats[-1].normal_at().z, 1, places=6))
      assert_true(materialize(bs).is_valid())
    }
  }
}

///|
test "jog: the run makes up what the bends do not climb" {
  let run = jogged(10).sheet().flats().sort_by(@geometry.Axis::x())[1]
  assert_true(approx(run.area() / 60.0, 10.0 - 5.0, places=6))
  assert_true(approx(run.normal_at().x.abs(), 1, places=6))
  let rad = @math.PI / 3.0
  let steep = jogged(10, angle=60).sheet().flats().sort_by(@geometry.Axis::x())[1]
  assert_true(
    approx(
      steep.area() / 60.0,
      (10.0 - 5.0 * (1.0 - @math.cos(rad))) / @math.sin(rad),
      places=6,
    ),
  )
}

///|
test "jog: the blank round trips and the far flat is carried" {
  for item in [(10.0, 90.0), (-10.0, 60.0), (10.0, 120.0)] {
    let (offset, angle) = item
    let bs = jogged(offset, angle~)
    let flat = @build123d.unfold(
        bs.sheet(),
        sheet_parameters=bs.sheet_parameters(),
      ).flat
    assert_true(approx(flat.bounding_box().size.x, 100, places=6))
    assert_true(approx(@topology.precise_area(flat), 6000, places=4))
  }
  let allowance = 2.5 * @math.PI / 2.0
  let consumed = 2.0 * allowance + 5.0
  let far = jogged(10).sheet().flats().sort_by(@geometry.Axis::x())[-1]
  assert_true(approx(far.bounding_box().max.x, 50.0 + 5.0 - consumed, places=6))
  assert_true(approx(far.bounding_box().min.x, 5, places=6))
  // position sets the first bend back
  let set_back = jogged(10, position=MaterialInside)
  let near = set_back.sheet().flats().sort_by(@geometry.Axis::x())[0]
  assert_true(approx(near.bounding_box().max.x, -2, places=6))
  assert_true(
    approx(
      set_back.sheet().flats().sort_by(@geometry.Axis::x())[-1].center().z,
      10,
      places=6,
    ),
  )
  assert_true(
    approx(@topology.precise_area(set_back.unfold().flat), 6000, places=4),
  )
}

///|
test "jog: a jog carries what is attached" {
  let bs = rectangle_sheet(100, 60, bend_radius=2, body=b => {
    ignore(b.flange([b.edges().sort_by(@geometry.Axis::x())[-1]], length=10))
    split_halves(b)
    let line = b.flats().sort_by(@geometry.Axis::x())[0].fold_lines()[0]
    ignore(b.jog([line], offset=10))
  })
  let wall = bs.sheet().flats().sort_by(@geometry.Axis::z())[-1]
  assert_true(approx(wall.bounding_box().min.z, 12, places=6))
  assert_eq(bs.sheet().bends().length(), 3)
  assert_true(materialize(bs).is_valid())
}

///|
test "jog: off a free edge it is a stepped flange" {
  let allowance = 2.5 * @math.PI / 2.0
  for item in [(@enums.BendPosition::BendOutside, 0.0), (MaterialInside, 2.0)] {
    let (position, setback) = item
    let bs = rectangle_sheet(100, 60, bend_radius=2, body=b => {
      ignore(
        b.jog(
          right_edge(b.sheet_local()),
          offset=10,
          length=15,
          gaps=(5, 5),
          position~,
        ),
      )
    })
    assert_eq(bs.sheet().bends().length(), 2)
    assert_eq(bs.sheet().flats().length(), 3)
    let far = bs.sheet().flats().sort_by(@geometry.Axis::x())[-1]
    assert_true(approx(far.center().z, 10, places=6))
    assert_true(
      approx(far.bounding_box().max.x, 50.0 - setback + 5.0 + 15.0, places=6),
    )
    assert_true(approx(far.bounding_box().size.y, 50, places=6))
    let flat = bs.unfold().flat
    assert_true(
      approx(
        @topology.precise_area(flat),
        6000.0 + 50.0 * (2.0 * allowance + 5.0 + 15.0 - setback),
        places=4,
      ),
    )
    assert_true(materialize(bs).is_valid())
  }
}

///|
test "jog: algebra mode" {
  let halves = @topology.Shell::make_sheet([
    @topology.Face::make_rect(50, 60).translate(v3(-25, 0, 0)),
    @topology.Face::make_rect(50, 60).translate(v3(25, 0, 0)),
  ])
  let parameters = ops_params(bend_radius=2)
  let line = halves.flats().sort_by(@geometry.Axis::x())[0].fold_lines()[0]
  let result = @build123d.jog([line], offset=8, sheet_parameters=parameters)
  assert_eq(result.bends().length(), 2)
  assert_true(
    approx(
      result.flats().sort_by(@geometry.Axis::x())[-1].center().z,
      8,
      places=6,
    ),
  )
  let stepped = @build123d.jog(
    right_edge(halves),
    offset=8,
    length=10,
    sheet_parameters=parameters,
  )
  assert_eq(stepped.bends().length(), 2)
  assert_true(approx(stepped.bounding_box().max.x, 65, places=6))
  assert_true(
    has_message(
      () => ignore(@build123d.jog([line], offset=8)),
      "required in Algebra mode",
    ),
  )
}

///|
test "jog: validation" {
  ignore(
    rectangle_sheet(100, 60, bend_radius=2, body=b => {
      let rim = right_edge(b.sheet_local())
      assert_true(
        has_message(() => ignore(b.jog(rim, offset=10)), "positive length"),
      )
      assert_true(
        has_message(() => ignore(b.jog(rim, offset=0, length=10)), "non-zero"),
      )
      assert_true(
        has_message(
          () => ignore(b.jog(rim, offset=10, angle=-90, length=10)),
          "in (0, 180)",
        ),
      )
      assert_true(
        has_message(
          () => ignore(b.jog(rim, offset=1, length=10)),
          "offset must exceed",
        ),
      )
      assert_true(
        has_message(
          () => ignore(b.jog([], offset=10, length=10)),
          "at least one edge",
        ),
      )
      split_halves(b)
      let line = b.flats().sort_by(@geometry.Axis::x())[0].fold_lines()[0]
      assert_true(
        has_message(
          () => ignore(b.jog([line], offset=10, length=10)),
          "not a fold line",
        ),
      )
      assert_true(
        has_message(
          () => ignore(b.jog([line], offset=10, gaps=(2, 2))),
          "not a fold line",
        ),
      )
      assert_true(
        has_message(
          () => ignore(b.jog([b.fold_lines()[0]], offset=10)),
          "selected through a face",
        ),
      )
      assert_true(
        has_message(
          () => ignore(b.jog([line, right_edge(b.sheet_local())[0]], offset=10)),
          "single fold line",
        ),
      )
      assert_true(
        has_message(() => ignore(b.jog([line], offset=200)), "does not fit"),
      )
      assert_true(
        has_message(
          () => {
            ignore(
              b.jog([@topology.Edge::make_circle(5)], offset=10, length=10),
            )
          },
          "must be straight",
        ),
      )
    }),
  )
}

///|
test "hem: the four types" {
  let cases : Array[(@enums.HemType, Double?, Double?, Double?, Double?, Int32)] = [
    (Flat, Some(8), None, None, None, 3),
    (Open, Some(8), Some(2), None, None, 3),
    (Rolled, None, None, Some(3), Some(270), 2),
    (Teardrop, Some(12), None, Some(3), None, 3),
  ]
  for item in cases {
    let (hem_type, width, opening, radius, roll_angle, count) = item
    let bs = rectangle_sheet(100, 60, bend_radius=2, body=b => {
      ignore(
        b.hem(
          right_edge(b.sheet_local()),
          hem_type~,
          width?,
          opening?,
          radius?,
          roll_angle?,
        ),
      )
    })
    assert_eq(bs.sheet().faces().length(), count)
    assert_eq(bs.sheet().faces().filter_by_geom_type(Cylinder).length(), 1)
    assert_true(bs.sheet().is_valid())
    let material = materialize(bs)
    assert_true(material.is_valid())
    assert_true(material.volume() > 6000.0)
  }
}

///|
test "hem: open and rolled material volume" {
  let open = rectangle_sheet(100, 60, body=b => {
    ignore(
      b.hem(right_edge(b.sheet_local()), hem_type=Open, width=8, opening=2),
    )
  })
  let open_sector = @math.PI / 2.0 * (4.0 - 1.0) * 60.0
  assert_true(
    approx(materialize(open).volume(), 6000.0 + open_sector + 360.0, places=3),
  )
  let rolled = rectangle_sheet(100, 60, bend_radius=3, body=b => {
    ignore(b.hem(right_edge(b.sheet_local()), hem_type=Rolled, roll_angle=270))
  })
  let rolled_sector = 1.5 * @math.PI / 2.0 * (16.0 - 9.0) * 60.0
  assert_true(
    approx(materialize(rolled).volume(), 6000.0 + rolled_sector, places=3),
  )
}

///|
test "hem: algebra mode" {
  let sheet = @topology.Shell::from_face(@topology.Face::make_rect(100, 60))
  let result = @build123d.hem(
    right_edge(sheet),
    hem_type=Open,
    width=8,
    opening=2,
    sheet_parameters=ops_params(),
  )
  assert_eq(result.faces().length(), 3)
  let rolled = @build123d.hem(
    right_edge(sheet),
    hem_type=Rolled,
    roll_angle=270,
    sheet_parameters=ops_params(bend_radius=3),
  )
  assert_true(
    approx(rolled.faces().filter_by_geom_type(Cylinder)[0].radius().unwrap(), 3),
  )
  assert_true(
    has_message(
      () => {
        ignore(
          @build123d.hem(right_edge(sheet), hem_type=Open, width=8, opening=2),
        )
      },
      "required in Algebra mode",
    ),
  )
}

///|
test "hem: profile parameter validation" {
  ignore(
    rectangle_sheet(100, 60, body=b => {
      let edge = right_edge(b.sheet_local())
      let check = (f : () -> @topology.Shell raise, part : String) => {
        assert_true(has_message(() => ignore(f()), part))
      }
      check(
        () => b.hem(edge, hem_type=Flat, width=8, opening=1),
        "only accepts width",
      )
      check(() => b.hem(edge, hem_type=Open, width=8), "positive opening")
      check(
        () => b.hem(edge, hem_type=Open, width=8, opening=0),
        "positive opening",
      )
      check(
        () => b.hem(edge, hem_type=Open, width=8, opening=2, radius=1),
        "width and opening",
      )
      check(
        () => b.hem(edge, hem_type=Teardrop, width=12, radius=3, roll_angle=270),
        "doesn't accept roll_angle",
      )
      check(
        () => b.hem(edge, hem_type=Rolled, width=8),
        "radius and roll_angle",
      )
      check(() => b.hem(edge, hem_type=Flat), "width is required")
      check(() => b.hem(edge, hem_type=Open, opening=2), "width is required")
      check(() => b.hem(edge, hem_type=Teardrop, radius=3), "width is required")
      check(
        () => b.hem(edge, hem_type=Rolled, opening=1),
        "radius and roll_angle",
      )
    }),
  )
  assert_true(
    has_message(
      () => ignore(@build123d.hem([], width=8, sheet_parameters=ops_params())),
      "at least one edge",
    ),
  )
}

///|
test "hem_parameters: profiles" {
  let (leg, angle, radius) = @build123d.hem_parameters(
    Flat,
    1,
    Some(8),
    0,
    None,
    None,
  )
  assert_true(approx(leg, 8.0 - (1.0 + @build123d.min_bend_radius), places=6))
  assert_true(approx(angle, 180, places=6))
  assert_true(approx(radius, @build123d.min_bend_radius, places=6))
  let (leg, angle, radius) = @build123d.hem_parameters(
    Open,
    1,
    Some(8),
    2,
    None,
    None,
  )
  assert_true(approx(leg, 6, places=6))
  assert_true(approx(angle, 180, places=6))
  assert_true(approx(radius, 1, places=6))
  let (leg, angle, radius) = @build123d.hem_parameters(
    Rolled,
    1,
    None,
    0,
    Some(3),
    None,
  )
  assert_true(approx(leg, 0, places=6))
  assert_true(
    approx(angle, 270.0 + @math.asin(0.75) * 180.0 / @math.PI, places=6),
  )
  assert_true(approx(radius, 3, places=6))
  let (leg, angle, _) = @build123d.hem_parameters(
    Teardrop,
    1,
    Some(12),
    0,
    Some(3),
    None,
  )
  let theta = (angle - 180.0) * @math.PI / 180.0 / 2.0
  assert_true(approx(leg - 12.0 + 4.0 + @math.sin(2.0 * theta), 0, places=6))
}

///|
test "hem_parameters: errors and special teardrops" {
  let fails = [
    () => @build123d.hem_parameters(Open, 1, Some(8), -1, None, None),
    () => @build123d.hem_parameters(Open, 1, None, 1, None, None),
    () => @build123d.hem_parameters(Flat, 1, Some(0.5), 0, None, None),
    () => @build123d.hem_parameters(Rolled, 1, None, 0, None, None),
    () => @build123d.hem_parameters(Rolled, 1, None, 0, Some(3), Some(0)),
    () => @build123d.hem_parameters(Rolled, 1, None, 0, Some(3), Some(350)),
    () => @build123d.hem_parameters(Teardrop, 1, Some(12), 0, None, None),
    () => @build123d.hem_parameters(Teardrop, 1, Some(12), -1, Some(3), None),
    () => @build123d.hem_parameters(Teardrop, 1, None, 0, Some(3), None),
    () => @build123d.hem_parameters(Teardrop, 1, Some(3), 0, Some(3), None),
    () => @build123d.hem_parameters(Teardrop, 1, Some(8), 3, Some(3), None),
  ]
  for f in fails {
    assert_true(has_message(() => ignore(f()), "ValueError"))
  }
  assert_eq(
    @build123d.hem_parameters(Teardrop, 1, Some(8), 1, Some(3), None),
    (2.0, 270.0, 3.0),
  )
  assert_eq(
    @build123d.hem_parameters(Teardrop, 1, Some(12), 6, Some(3), None),
    @build123d.hem_parameters(Open, 1, Some(8), 6, None, None),
  )
  let (leg, angle, radius) = @build123d.hem_parameters(
    Teardrop,
    1,
    Some(12),
    1,
    Some(3),
    None,
  )
  assert_true(leg > 0.0)
  assert_true(angle > 180.0)
  assert_eq(radius, 3.0)
}

///|
fn flanged_blank(
  k_factor~ : Double = 0.4,
) -> (@topology.Shell, @build123d.SheetMetalParameters) raise {
  let parameters = ops_params(bend_radius=2, k_factor~)
  let base = @topology.Shell::from_face(@build123d.Rectangle(100, 60).face())
  let sheet = @build123d.flange(
    [
      base
      .edges()
      .filter_by_axis(@geometry.Axis::x())
      .sort_by(@geometry.Axis::y())[-1],
    ],
    length=20,
    sheet_parameters=parameters,
  )
  (sheet, parameters)
}

///|
test "unfold: builder and algebra mode agree" {
  let (sheet, parameters) = flanged_blank()
  let algebra = @build123d.unfold(sheet, sheet_parameters=parameters).flat.area()
  assert_true(
    approx(algebra, @build123d.unfold_sheet(sheet, parameters).flat.area()),
  )
  let bs = rectangle_sheet(100, 60, bend_radius=2, k_factor=0.4, body=b => {
    ignore(
      b.flange(
        [b.edges().filter_by_geom_type(Line).sort_by(@geometry.Axis::y())[-1]],
        length=20,
      ),
    )
  })
  assert_true(approx(bs.unfold().flat.area(), algebra))
  assert_true(
    has_message(
      () => {
        ignore(
          @build123d.unfold(
            @topology.Shell::make_sheet([]),
            sheet_parameters=parameters,
          ),
        )
      },
      "empty sheet Shell",
    ),
  )
  // exact only at k=0.5, where the neutral and mid surfaces coincide
  let (half, params) = flanged_blank(k_factor=0.5)
  assert_true(
    approx(
      @build123d.thicken_sheet(half, sheet_parameters=params).volume(),
      @build123d.unfold(half, sheet_parameters=params).flat.area() *
      params.thickness,
    ),
  )
}

///|
test "unfold: the flat pattern lands on Plane.XY" {
  let (sheet, parameters) = flanged_blank()
  let reference = @build123d.unfold(sheet, sheet_parameters=parameters).flat
  let placements = [
    sheet.translate(v3(500, 300, 200)),
    sheet.moved(@geometry.Location::new(orientation=v3(30, 40, 50))),
    sheet
    .moved(@geometry.Location::new(orientation=v3(15, 25, 35)))
    .translate(v3(10, 20, 30)),
  ]
  for placed in placements {
    let flat = @build123d.unfold(placed, sheet_parameters=parameters).flat
    let box = flat.bounding_box()
    assert_true(approx(box.size.z, 0))
    assert_true(approx(box.min.z, 0))
    assert_true(approx(flat.area(), reference.area()))
    assert_true(approx(box.min.x, reference.bounding_box().min.x))
  }
}

///|
test "unfold: align places the pattern within Plane.XY" {
  let (sheet, parameters) = flanged_blank()
  let loose = @build123d.unfold(sheet, sheet_parameters=parameters).flat.bounding_box()
  let cornered = @build123d.unfold(sheet, sheet_parameters=parameters, align=[
    Min,
  ]).flat.bounding_box()
  assert_true(approx(cornered.min.x, 0))
  assert_true(approx(cornered.min.y, 0))
  assert_true(approx(cornered.size.x, loose.size.x))
  assert_true(approx(cornered.size.y, loose.size.y))
  let centred = @build123d.unfold(sheet, sheet_parameters=parameters, align=[
    Center,
  ]).flat.bounding_box()
  assert_true(approx(centred.center().x, 0))
  assert_true(approx(centred.center().y, 0))
  let mixed = @build123d.unfold(sheet, sheet_parameters=parameters, align=[
    Min,
    Center,
  ]).flat.bounding_box()
  assert_true(approx(mixed.min.x, 0))
  assert_true(approx(mixed.center().y, 0))
  // the default leaves the pattern registered with the sheet
  assert_false(approx(loose.min.x, 0))
}

///|
test "unfold: a shell of bends alone cannot be unfolded" {
  let arc = @topology.Edge::make_circle(20, start_angle=0, end_angle=120)
  let rolled = @topology.Shell::from_face(
    @topology.Face::extrude(arc, v3(0, 0, 40)),
  )
  let (_, parameters) = flanged_blank()
  assert_true(
    has_message(
      () => ignore(@build123d.unfold(rolled, sheet_parameters=parameters)),
      "at least one planar face",
    ),
  )
}

///|
test "unfold: a flange into a hole unfolds into it" {
  let bs = @build123d.BuildSheet(thickness=1, bend_radius=2, b => {
    ignore(
      b.sketch(s => {
        s.add(@build123d.Rectangle(100, 60))
        s.locate(@build123d.Locations::points([(25.0, 0.0)]), () => {
          s.sub(@build123d.Rectangle(25, 25))
        })
      }),
    )
    let hole = b.flats().sort_by(@geometry.Axis::z())[0].inner_wires()[0]
    ignore(b.flange(hole.edges().to_array(), length=10, gaps=(3.5, 3.5)))
  })
  let flat = bs.unfold().flat
  let plate = flat.faces().sort_by_key(f => f.area())[-1]
  for face in flat.faces() {
    if face.is_same(plate) {
      continue
    }
    let box = face.bounding_box()
    assert_true(box.min.x >= 12.5 - 1.0e-6)
    assert_true(box.max.x <= 37.5 + 1.0e-6)
    assert_true(box.min.y >= -12.5 - 1.0e-6)
    assert_true(box.max.y <= 12.5 + 1.0e-6)
  }
  let part = @build123d.thicken_sheet(
    bs.sheet_local(),
    sheet_parameters=bs.sheet_parameters(),
  )
  assert_true(approx(part.volume(), flat.area(), places=4))
}

///|
fn two_flanges() -> (@build123d.BuildSheet, @build123d.UnfoldOutput) raise {
  let bs = rectangle_sheet(40, 30, bend_radius=2, k_factor=0.4, body=b => {
    ignore(
      b.flange([b.rims().sort_by(@geometry.Axis::x())[-1]], length=10, angle=90),
    )
    ignore(
      b.flange([b.rims().sort_by(@geometry.Axis::x())[0]], length=10, angle=-90),
    )
  })
  (bs, bs.unfold(align=[Min]))
}

///|
test "unfold face map: every face names its source" {
  let (bs, output) = two_flanges()
  let flat = output.flat
  let face_map = output.face_map
  assert_eq(face_map.length(), 5)
  let mut bends = 0
  for face in flat.faces() {
    assert_true(face_map.contains(face))
    let source = face_map.at(face).sheet_face
    assert_true(bs.sheet_local().faces().iter().any(f => source.is_same(f)))
    if face_map.at(face).is_bend {
      bends += 1
    }
  }
  assert_eq(bends, 2)
  let base = face_map.at(flat.faces().sort_by_key(f => f.area())[-1])
  assert_false(base.is_bend)
  assert_eq(base.angle, 0.0)
  assert_true(base.bend_line is None)
  assert_false(base.up)
  let stranger = @topology.Face::make_rect(1, 1)
  assert_false(face_map.contains(stranger))
  assert_true(face_map.get(stranger) is None)
  // the lookup survives moving the pattern
  for face in flat.translate(v3(5, 7, 0)).faces() {
    assert_true(face_map.contains(face))
  }
}

///|
test "unfold face map: a bend carries its angle, radii, line and direction" {
  let (_, output) = two_flanges()
  let strips = []
  for f in output.flat.faces() {
    if output.face_map.at(f).is_bend {
      strips.push(f)
    }
  }
  let up = []
  let down = []
  for strip in strips {
    let record = output.face_map.at(strip)
    if record.up {
      up.push(record)
    } else {
      down.push(record)
    }
    assert_true(approx(record.angle, 90))
    assert_true(approx(record.inside_radius, 2))
    assert_true(approx(record.neutral_radius, 2.4))
    let line = record.bend_line.unwrap()
    assert_true(approx(line.length(), 30))
    assert_true((line.center() - strip.center()).length() < 1.0e-5)
  }
  assert_eq((up.length(), down.length()), (1, 1))
  assert_true(
    up[0].bend_line.unwrap().center().x > down[0].bend_line.unwrap().center().x,
  )
}

///|
test "unfold face map: bend lines follow the alignment" {
  let (sheet, parameters) = flanged_blank()
  let loose = @build123d.unfold(sheet, sheet_parameters=parameters)
  let cornered = @build123d.unfold(sheet, sheet_parameters=parameters, align=[
    Min,
  ])
  let shift = cornered.flat.bounding_box().min - loose.flat.bounding_box().min
  assert_true(shift.length() > 1.0)
  let lines = (output : @build123d.UnfoldOutput) => {
    output.face_map
    .values()
    .filter(r => r.is_bend)
    .map(r => r.bend_line.unwrap())
  }
  let loose_lines = lines(loose)
  let cornered_lines = lines(cornered)
  assert_eq(loose_lines.length(), 1)
  assert_eq(cornered_lines.length(), 1)
  assert_true(
    (loose_lines[0].center() + shift - cornered_lines[0].center()).length() <
    1.0e-5,
  )
  // with a K-factor of zero a bend develops at its inside radius
  let geometric = ops_params(thickness=parameters.thickness, k_factor=0)
  let records = @build123d.unfold_sheet(sheet, geometric).face_map.values()
  let bend_records = records.filter(r => r.is_bend)
  assert_eq(bend_records.length(), 1)
  assert_true(approx(bend_records[0].inside_radius, 2))
  assert_true(approx(bend_records[0].neutral_radius, 2))
}

///|
test "unfold: a sharp fold is refused" {
  let base = @topology.Face::make_rect(30, 40).translate(v3(15, 0, 0))
  let wall = @topology.Face::make_rect(40, 25, plane=@geometry.Plane::yz()).translate(
    v3(0, 0, 12.5),
  )
  let sheet = @topology.Shell::new([base, wall])
  assert_true(
    has_message(
      () => {
        ignore(
          @build123d.unfold(
            sheet,
            sheet_parameters=ops_params(thickness=1.5, k_factor=0.4),
          ),
        )
      },
      "edge at (0.0, 0.0, 0.0) joins two flats at 90° with no bend",
    ),
  )
}

///|
test "unfold: neutral axis development" {
  for angle in [90.0, -90.0] {
    let expected_area = 150.0 + 10.0 * 2.25 * @math.PI / 2.0
    for surface in [@enums.SheetSurface::Inside, Outside, Mid, Neutral] {
      let parameters = ops_params(k_factor=0.25, sheet_surface=surface)
      let sheet = @build123d.flange(
        right_edge(
          @topology.Shell::from_face(@build123d.Rectangle(10, 10).face()),
        ),
        length=5,
        angle~,
        radius=2,
        sheet_parameters=parameters,
      )
      let neutral = @build123d.unfold_sheet(sheet, parameters).flat
      assert_true(neutral.is_valid())
      assert_true(approx(neutral.area(), expected_area))
      assert_true(approx(neutral.bounding_box().size.z, 0))
    }
  }
  assert_true(
    has_message(
      () => {
        ignore(
          @build123d.unfold_sheet(@topology.Shell::make_sheet([]), ops_params()),
        )
      },
      "non-empty Shell",
    ),
  )
}

///|
test "sheet_shells: a plate" {
  let (larger, smaller, thickness) = @build123d.sheet_shells(
    @build123d.Box(40, 30, 2),
  )
  assert_true(approx(thickness, 2, places=6))
  assert_true(approx(larger.area(), 1200, places=6))
  assert_true(approx(smaller.area(), 1200, places=6))
  assert_eq(larger.faces().length(), 1)
  assert_eq(smaller.faces().length(), 1)
  // a plate is a sheet three ways; only being told picks the others
  let (larger, smaller, thickness) = @build123d.sheet_shells(
    @build123d.Box(40, 30, 2),
    thickness=30,
  )
  assert_eq(thickness, 30.0)
  assert_true(approx(larger.area(), 80, places=6))
  assert_true(approx(smaller.area(), 80, places=6))
  // a sixteenth of an inch, which does not round to three places
  let (_, _, measured) = @build123d.sheet_shells(@build123d.Box(40, 30, 1.5875))
  assert_true(approx(measured, 1.5875, places=6))
}

///|
test "sheet_shells: an extruded profile" {
  let profile = @build123d.Rectangle(40, 20).sub(
    @build123d.Rectangle(36, 20).at(@build123d.Pos(y=2)),
  )
  let channel = @topology.Solid::extrude(profile.face(), v3(0, 0, 300))
  let (larger, smaller, thickness) = @build123d.sheet_shells(channel)
  assert_true(approx(thickness, 2, places=6))
  assert_eq(larger.faces().length(), 3)
  assert_eq(smaller.faces().length(), 3)
  assert_true(approx(larger.area(), (40.0 + 2.0 * 20.0) * 300.0, places=4))
  assert_true(approx(smaller.area(), (36.0 + 2.0 * 18.0) * 300.0, places=4))
}

///|
test "sheet_shells: narrower than thick" {
  let mut part = @build123d.Box(40, 30, 2).sub(
    @build123d.Box(4, 0.5, 2).at(@build123d.Pos(x=19, y=-8)),
  )
  for y in [0.0, 8.0] {
    part = part.sub(@build123d.Box(4, 0.5, 2).at(@build123d.Pos(x=19, y~)))
  }
  let (larger, smaller, thickness) = @build123d.sheet_shells(part)
  assert_true(approx(thickness, 2, places=6))
  assert_true(approx(larger.area(), 1200.0 - 3.0 * 1.5, places=4))
  assert_true(approx(smaller.area(), larger.area(), places=4))
}

///|
test "sheet_shells: bends settle the thickness" {
  let tube = @build123d.Cylinder(20, 100).sub(@build123d.Cylinder(18, 100))
  let (larger, smaller, thickness) = @build123d.sheet_shells(tube)
  assert_true(approx(thickness, 2, places=6))
  assert_true(approx(larger.area(), 2.0 * @math.PI * 20.0 * 100.0, places=4))
  assert_true(approx(smaller.area(), 2.0 * @math.PI * 18.0 * 100.0, places=4))
  // a counterbore's cylinders are coaxial too, but end to end
  let plate = @build123d.Box(40, 30, 3)
    .sub(@build123d.Cylinder(3, 3))
    .sub(@build123d.Cylinder(6, 1).at(@build123d.Pos(z=1)))
  assert_eq(@build123d.bend_pairs(plate.faces().to_array()).length(), 0)
}

///|
test "sheet_shells: a formed sheet comes apart and unfolds" {
  let (sheet, parameters) = flanged_blank()
  let part = @build123d.thicken_sheet(sheet, sheet_parameters=parameters)
  let (larger, smaller, thickness) = @build123d.sheet_shells(part)
  assert_true(approx(thickness, 1, places=4))
  assert_true(larger.is_valid() && smaller.is_valid())
  assert_true(larger.area() > smaller.area())
  assert_eq(larger.faces().length(), smaller.faces().length())
  let outer = larger.bounding_box()
  let inner = smaller.bounding_box()
  assert_true(outer.size.z > inner.size.z)
  // the solid and the part agree
  let from_solid = @build123d.sheet_shells(part.solids()[0])
  assert_true(approx(from_solid.2, thickness, places=6))
  assert_true(approx(from_solid.0.area(), larger.area(), places=6))
  // a recovered surface is a usable reference shell
  let flat = @build123d.unfold(
      smaller,
      sheet_parameters=ops_params(thickness~, k_factor=0.4),
    ).flat
  assert_true(flat.is_valid())
  for f in flat.faces() {
    assert_true(f.is_planar_face())
  }
  let reference = @build123d.unfold(sheet, sheet_parameters=parameters).flat
  assert_true(
    approx(
      @topology.precise_area(flat),
      @topology.precise_area(reference),
      places=4,
    ),
  )
  // the wrong thickness is refused rather than replaced by a found one
  assert_true(
    has_message(
      () => ignore(@build123d.sheet_shells(part, thickness=1.2)),
      "1.2 apart form",
    ),
  )
}

///|
test "sheet_shells: refusals" {
  assert_true(
    has_message(
      () => {
        ignore(
          @build123d.sheet_shells(
            @build123d.Box(1, 1, 1).add(
              @build123d.Box(1, 1, 1).at(@build123d.Pos(x=5)),
            ),
          ),
        )
      },
      "one solid",
    ),
  )
  assert_true(
    has_message(
      () => ignore(@build123d.sheet_shells(@build123d.Box(10, 10, 10))),
      "not the two sides",
    ),
  )
  assert_true(
    has_message(
      () => ignore(@build123d.sheet_shells(@build123d.Sphere(5))),
      "no pair of faces",
    ),
  )
  assert_true(
    has_message(
      () => {
        ignore(@build123d.sheet_shells(@build123d.Box(40, 30, 2), tolerance=0))
      },
      "tolerance must be positive",
    ),
  )
  assert_true(
    has_message(
      () => {
        ignore(@build123d.sheet_shells(@build123d.Box(40, 30, 2), thickness=0))
      },
      "thickness must be positive",
    ),
  )
}

///|
/// Split every face of a builder's sheet a tool crosses (build123d's
/// `split(bisect_by=..., keep=Keep.BOTH)` in a BuildSheet).
fn split_sheet(
  b : @build123d.BuildSheet,
  tool : @topology.SplitTool,
) -> Unit raise {
  let pieces = []
  for face in b.sheet_local().faces() {
    for piece in face.split(tool, keep=All) {
      pieces.append(piece.faces().to_array())
    }
  }
  b.add(@topology.Shell::make_sheet(pieces), mode=Replace)
}

///|
fn outline_sketches() -> Array[(String, @build123d.Sketch)] raise {
  let square = @build123d.Rectangle(40, 40)
  let corner = square.vertices().sort_by_distance(v3(20, -20, 0))[0]
  [
    ("plain", square.sub(@topology.Compound::new([]))),
    (
      "tapered",
      @build123d.Polygon(
        [(-20.0, -20.0), (20.0, -20.0), (14.0, 20.0), (-14.0, 20.0)],
        align=None,
      ).sub(@topology.Compound::new([])),
    ),
    ("rounded", square.fillet(20, [corner])),
    ("notched", square.sub(@build123d.Circle(3).at(@build123d.Pos(x=20)))),
    ("holed", square.sub(@build123d.Circle(1))),
  ]
}

///|
/// A blank split across its middle and bent along the split.
fn fold_blank(
  blank : @build123d.Sketch,
  angle : Double,
  surface : @enums.SheetSurface,
) -> @build123d.BuildSheet raise {
  @build123d.BuildSheet(
    thickness=1,
    bend_radius=2,
    k_factor=0.4,
    sheet_surface=surface,
    b => {
      b.add(blank, mode=Replace)
      split_sheet(b, ByPlane(@geometry.Plane::xz()))
      let fold_line = b.faces().sort_by(@geometry.Axis::y())[-1]
        .edges()
        .filter_by_axis(@geometry.Axis::x())
        .sort_by(@geometry.Axis::y())[0]
      ignore(b.bend(fold_line, angle~, position=Center))
    },
  )
}

///|
test "bend outline: folding is an isometry of the blank" {
  for item in outline_sketches() {
    let (_, blank) = item
    let bs = fold_blank(blank, 90, Neutral)
    assert_true(bs.sheet().is_valid())
    assert_true(
      approx(@topology.precise_area(bs.sheet()), blank.area(), places=6),
    )
  }
}

///|
test "bend outline: unfolding returns the blank" {
  for item in outline_sketches() {
    let (_, blank) = item
    for surface in [@enums.SheetSurface::Mid, Inside] {
      for angle in [90.0, -90.0] {
        let bs = fold_blank(blank, angle, surface)
        assert_true(bs.sheet().is_valid())
        let flat = @build123d.unfold(
            bs.sheet(),
            sheet_parameters=bs.sheet_parameters(),
          ).flat
        assert_true(
          approx(@topology.precise_area(flat), blank.area(), places=6),
        )
      }
    }
  }
}

///|
fn sorted_names(names : Array[String]) -> Array[String] {
  names.sort()
  names
}

///|
test "bend outline: the outline lands on the bend" {
  let sketches = outline_sketches()
  let holed = fold_blank(sketches[4].1, 90, Neutral).sheet()
  let bends = holed.bends()
  assert_eq(bends.length(), 1)
  assert_eq(bends[0].inner_wires().length(), 1)
  assert_true(
    approx(bends[0].inner_wires()[0].length(), 2.0 * @math.PI, places=4),
  )
  let kinds = (sheet : @topology.Shell) => {
    let names = sheet.bends()[0].edges().to_array().map(e => "\{e.geom_type()}")
    names.sort()
    names
  }
  assert_eq(
    kinds(fold_blank(sketches[0].1, 90, Neutral).sheet()),
    sorted_names([
      "<GeomType.CIRCLE>", "<GeomType.CIRCLE>", "<GeomType.LINE>", "<GeomType.LINE>",
    ]),
  )
  assert_eq(
    kinds(fold_blank(sketches[1].1, 90, Neutral).sheet()),
    sorted_names([
      "<GeomType.BSPLINE>", "<GeomType.BSPLINE>", "<GeomType.LINE>", "<GeomType.LINE>",
    ]),
  )
}

///|
/// A 60 x 40 body with a tab on its right side from Y=10, and a wider head
/// past the tab if `head` is given.
fn body_and_tab(
  tab_width~ : Double = 20.0,
  head~ : Double = 0.0,
) -> @build123d.Sketch raise {
  let mut blank = @build123d.Rectangle(60, 40, align=Some((Min, Min))).add(
    @build123d.Rectangle(tab_width, 20, align=Some((Min, Min))).at(
      @build123d.Pos(x=60, y=10),
    ),
  )
  if head > 0.0 {
    blank = blank.add(
      @build123d.Rectangle(head, 40, align=Some((Min, Min))).at(
        @build123d.Pos(x=60.0 + tab_width),
      ),
    )
  }
  blank
}

///|
/// A 40 x 40 body with a 30 x 10 tab on top, joined to the body only from
/// X=joined_from to X=30.
fn tabbed_body(joined_from : Double) -> @build123d.Sketch raise {
  @build123d.Rectangle(40, 40, align=Some((Min, Min)))
  .add(
    @build123d.Rectangle(30, 10, align=Some((Min, Min))).at(
      @build123d.Pos(y=40),
    ),
  )
  .sub(
    @build123d.Rectangle(joined_from, 1, align=Some((Min, Min))).at(
      @build123d.Pos(y=39),
    ),
  )
}

///|
/// The tab of tabbed_body, split at X=10.
fn tab_split() -> @topology.SplitTool raise {
  ByFace(
    @topology.Face::extrude(
      @topology.Edge::make_line(v3(10, 40, -1), v3(10, 50, -1)),
      v3(0, 0, 2),
    ),
  )
}

///|
test "fold extent: a set back bend takes only the strip beside its line" {
  let bs = @build123d.BuildSheet(thickness=1, bend_radius=1, b => {
    b.add(body_and_tab(), mode=Replace)
    split_sheet(b, ByPlane(@geometry.Plane::yz().offset(60)))
    let body = b.flats().sort_by(@geometry.Axis::x())[0]
    ignore(b.bend(body.fold_lines()[0], angle=90, position=MaterialInside))
    let bends = b.bends()
    assert_eq(bends.length(), 1)
    let box = bends[0].bounding_box()
    assert_true(approx(box.min.y, 10))
    assert_true(approx(box.max.y, 30))
    let base = b.flats().sort_by(@geometry.Axis::z())[0]
    assert_true(approx(base.bounding_box().max.x, 60))
    assert_true(base.is_inside(v3(59.5, 5, 0)))
  })
  assert_true(bs.sheet().is_valid())
}

///|
test "fold extent: a jog takes only the strip beside its line" {
  let bs = @build123d.BuildSheet(thickness=1, bend_radius=1, b => {
    b.add(body_and_tab(), mode=Replace)
    split_sheet(b, ByPlane(@geometry.Plane::yz().offset(60)))
    let body = b.flats().sort_by(@geometry.Axis::x())[0]
    ignore(b.jog([body.fold_lines()[0]], offset=5, position=MaterialInside))
    assert_eq(b.bends().length(), 2)
    for bend in b.bends() {
      let box = bend.bounding_box()
      assert_true(approx(box.min.y, 10))
      assert_true(approx(box.max.y, 30))
    }
  })
  assert_true(bs.sheet().is_valid())
}

///|
test "fold extent: a far face widening past the bend swings whole" {
  let bs = @build123d.BuildSheet(thickness=1, bend_radius=1, b => {
    b.add(body_and_tab(tab_width=10, head=20), mode=Replace)
    split_sheet(b, ByPlane(@geometry.Plane::yz().offset(60)))
    ignore(
      b.bend(
        b.flats().sort_by(@geometry.Axis::x())[0].fold_lines()[0],
        angle=90,
      ),
    )
    let wall = b.flats().sort_by(@geometry.Axis::z())[-1]
    assert_true(approx(wall.normal_at().x.abs(), 1, places=6))
    let box = wall.bounding_box()
    assert_true(approx(box.min.y, 0))
    assert_true(approx(box.max.y, 40))
  })
  assert_true(bs.sheet().is_valid())
}

///|
test "fold extent: a freed tab folds the same from either side" {
  for held_tab in [true, false] {
    let mut blank_area = 0.0
    let bs = @build123d.BuildSheet(thickness=1, bend_radius=1, b => {
      b.add(tabbed_body(20), mode=Replace)
      blank_area = b.sheet_local().area()
      split_sheet(b, tab_split())
      let flats = b.flats()
      let face = if held_tab {
        flats.sort_by(@geometry.Axis::y())[-1]
      } else {
        flats.sort_by_key(f => f.area())[-1]
      }
      ignore(b.bend(face.fold_lines()[0], angle=90, position=MaterialInside))
      let bends = b.bends()
      assert_eq(bends.length(), 1)
      let box = bends[0].bounding_box()
      assert_true(approx(box.min.y, 40))
      assert_true(approx(box.max.y, 50))
      assert_eq(b.flats().length(), 2)
    })
    assert_true(bs.sheet().is_valid())
    let flat = bs.unfold().flat
    assert_true(approx(@topology.precise_area(flat), blank_area, places=6))
  }
}

///|
test "fold extent: material hinged behind the line stays" {
  let mut blank_area = 0.0
  let bs = @build123d.BuildSheet(thickness=1, bend_radius=1, b => {
    b.add(tabbed_body(11), mode=Replace)
    blank_area = b.sheet_local().area()
    split_sheet(b, tab_split())
    let tab = b.flats().sort_by(@geometry.Axis::y())[-1]
    ignore(b.bend(tab.fold_lines()[0], angle=90, position=MaterialInside))
    let bends = b.bends()
    assert_eq(bends.length(), 1)
    let box = bends[0].bounding_box()
    assert_true(approx(box.min.y, 0))
    assert_true(approx(box.max.y, 50))
  })
  assert_true(bs.sheet().is_valid())
  let flat = bs.unfold().flat
  assert_true(approx(@topology.precise_area(flat), blank_area, places=6))
}

///|
test "fold extent: a fold that would tear the sheet is refused" {
  ignore(
    @build123d.BuildSheet(thickness=1, bend_radius=1, b => {
      b.add(tabbed_body(11), mode=Replace)
      ignore(b.flange([b.edges().sort_by(@geometry.Axis::y())[0]], length=5))
      split_sheet(b, tab_split())
      let tab = b.flats().sort_by(@geometry.Axis::y())[-1]
      assert_true(
        has_message(
          () => ignore(b.bend(tab.fold_lines()[0], angle=90)),
          "would tear",
        ),
      )
    }),
  )
}

///|
test "fold extent: a cut-out on the line folds on both sides of it" {
  let cases : Array[(@enums.BendPosition, () -> @topology.Shape raise)] = [
    (Center, () => @build123d.Circle(5).as_shape()),
    (BendOutside, () => @build123d.Rectangle(30, 4).as_shape()),
  ]
  for item in cases {
    let (position, cut_out) = item
    for stretch in [0, 1] {
      let mut blank_area = 0.0
      let bs = @build123d.BuildSheet(thickness=1, bend_radius=4, b => {
        ignore(
          b.sketch(s => {
            s.add(@build123d.Rectangle(60, 30))
            s.sub(cut_out())
          }),
        )
        blank_area = b.sheet_local().area()
        split_sheet(b, ByPlane(@geometry.Plane::yz()))
        let lines = b.flats().sort_by(@geometry.Axis::x())[0].fold_lines()
        assert_eq(lines.length(), 2)
        ignore(b.bend(lines[stretch], angle=90, position~))
        let bends = b.bends().sort_by(@geometry.Axis::y())
        assert_eq(bends.length(), 2)
        assert_true(approx(bends[0].bounding_box().min.y, -15))
        assert_true(approx(bends[1].bounding_box().max.y, 15))
        assert_true(approx(bends[0].area(), bends[1].area()))
      })
      assert_true(bs.sheet().is_valid())
      let flat = bs.unfold().flat
      assert_true(approx(@topology.precise_area(flat), blank_area, places=6))
    }
  }
  // a jog does the same
  let mut blank_area = 0.0
  let bs = rectangle_sheet(100, 60, bend_radius=2, body=b => {
    ignore(b.sketch(s => s.add(@build123d.Rectangle(40, 6)), mode=Subtract))
    blank_area = b.sheet_local().area()
    split_sheet(b, ByPlane(@geometry.Plane::yz()))
    ignore(
      b.jog(
        [b.flats().sort_by(@geometry.Axis::x())[0].fold_lines()[0]],
        offset=10,
      ),
    )
    assert_eq(b.bends().length(), 4)
  })
  assert_true(bs.sheet().is_valid())
  assert_true(
    approx(@topology.precise_area(bs.unfold().flat), blank_area, places=6),
  )
}
