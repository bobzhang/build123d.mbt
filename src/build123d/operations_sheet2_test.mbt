// Ported from build123d tests/test_build_sheet.py: miter (TestMiter,
// TestStaleSelections), corner_relief (TestCornerRelief and the relief cases
// of TestFlangeNegativeGaps and TestSheetSelectors) and bend_relief
// (TestBendRelief). Helpers right_edge, materialize, sheet_message,
// has_message, approx and rectangle_sheet are in build_sheet_test.mbt,
// ops_params in operations_sheet_test.mbt.

///|
fn ax_x() -> @geometry.Axis {
  @geometry.Axis::x()
}

///|
fn ax_y() -> @geometry.Axis {
  @geometry.Axis::y()
}

///|
fn ax_z() -> @geometry.Axis {
  @geometry.Axis::z()
}

///|
/// The last group of a group_by.
fn[T] last_group(groups : @topology.GroupBy[T]) -> @topology.ShapeList[T] {
  groups.at(groups.length() - 1)
}

///|
/// The vertex of `vertices` nearest `point`.
fn nearest_vertex(
  vertices : @topology.ShapeList[@topology.Vertex],
  point : @geometry.Vector,
) -> @topology.Vertex {
  let mut best = vertices[0]
  for v in vertices {
    if (v.to_vector() - point).length() < (best.to_vector() - point).length() {
      best = v
    }
  }
  best
}

///|
/// The free rim of the single flange in a test sheet.
fn flange_rim(sheet : @topology.Shell) -> @topology.Edge raise {
  let wall = sheet.faces().filter_by_geom_type(Plane).sort_by(ax_z())[-1]
  wall.edges().sort_by(ax_z())[-1]
}

///|
/// Four flanges folded into a square hole, each with an 18 long rim.
fn hole_walls(
  gaps~ : Double = 3.5,
  length~ : Double = 10.0,
  radius? : Double,
  body~ : (@build123d.BuildSheet) -> Unit raise = _ => (),
) -> @build123d.BuildSheet raise {
  @build123d.BuildSheet(thickness=1, bend_radius=2, b => {
    ignore(
      b.sketch(s => {
        s.add(@build123d.Rectangle(100, 60))
        s.locate(@build123d.Locations::points([(25.0, 0.0)]), () => {
          s.sub(@build123d.Rectangle(25, 25))
        })
      }),
    )
    let hole = b.flats().sort_by(ax_z())[0].inner_wires()[0]
    ignore(
      b.flange(hole.edges().to_array(), length~, radius?, gaps=(gaps, gaps)),
    )
    body(b)
  })
}

///|
/// The four walls around the hole.
fn hole_wall_faces(
  b : @build123d.BuildSheet,
) -> @topology.ShapeList[@topology.Face] raise {
  let walls = b
    .flats()
    .filter_by_axis(ax_z(), reverse=true)
    .sort_by_distance(p3(25, 0, 0))
  @topology.ShapeList::new(walls.to_array()[0:4].to_owned())
}

///|
/// The top corners of the hole's walls.
fn hole_wall_tops(b : @build123d.BuildSheet) -> Array[@topology.Vertex] raise {
  last_group(hole_wall_faces(b).vertices().group_by(axis=ax_z())).to_array()
}

///|
test "miter: a positive miter trims the flange" {
  let bs = rectangle_sheet(20, 10, bend_radius=2, body=b => {
    ignore(b.flange(right_edge(b.sheet_local()), length=5, gaps=(1, 1)))
    let area_before = b.sheet_local().area()
    let rim = flange_rim(b.sheet_local())
    let result = b.miter(rim.vertices().to_array(), angle=10)
    let expected_removed = 25.0 * @math.tan(10.0 * @math.PI / 180.0)
    assert_true(approx(area_before - result.area(), expected_removed))
    assert_eq(result.faces().filter_by_geom_type(Cylinder).length(), 1)
    assert_true(result.is_valid())
  })
  let material = materialize(bs)
  assert_true(material.is_valid())
  assert_eq(material.solids().length(), 1)
}

///|
test "miter: a negative miter extends the flange" {
  ignore(
    rectangle_sheet(20, 10, bend_radius=2, body=b => {
      ignore(b.flange(right_edge(b.sheet_local()), length=5, gaps=(1, 1)))
      let area_before = b.sheet_local().area()
      let rim = flange_rim(b.sheet_local())
      let result = b.miter(rim.vertices().to_array(), angle=-10)
      let expected_added = 25.0 * @math.tan(10.0 * @math.PI / 180.0)
      assert_true(approx(result.area() - area_before, expected_added))
      assert_true(result.is_valid())
    }),
  )
}

///|
test "miter: algebra mode" {
  let parameters = ops_params()
  let sheet = @build123d.Rectangle(20, 10)
  let flanged = @build123d.flange(
    right_edge(@topology.Shell::from_face(sheet.face())),
    length=5,
    radius=2,
    gaps=(1, 1),
    sheet_parameters=parameters,
  )
  let rim = flange_rim(flanged)
  let result = @build123d.miter([rim.vertices()[0]], angle=10)
  assert_true(result.area() < flanged.area())
  assert_true(result.is_valid())
}

///|
test "miter: miters that pass each other meet instead" {
  let cases : Array[(Double, Double?)] = [
    (40, None),
    (45, Some(9.0)),
    (60, Some(18.0 / (2.0 * @math.tan(60.0 * @math.PI / 180.0)))),
  ]
  for case in cases {
    let (angle, apex) = case
    let builder = hole_walls(body=b => {
      ignore(b.miter(hole_wall_tops(b), angle~))
    })
    let wall = hole_wall_faces(builder)[0]
    assert_true(builder.sheet_local().is_valid())
    match apex {
      None => assert_eq(wall.vertices().length(), 4)
      Some(apex) => {
        assert_eq(wall.vertices().length(), 3)
        assert_true(approx(wall.area(), 18.0 * apex / 2.0, places=6))
      }
    }
  }
}

///|
test "miter: a miter keeps the rest of the outline" {
  let bs = rectangle_sheet(40, 20, bend_radius=2, body=b => {
    ignore(b.flange([b.edges().sort_by(ax_x())[-1]], length=10))
    let wall = b.flats().sort_by(ax_z())[-1]
    let corner = last_group(wall.vertices().group_by(axis=ax_z())).sort_by(
        ax_y(),
      )[0]
    ignore(b.fillet([corner], 3))
    let wall = b.flats().sort_by(ax_z())[-1]
    b.sub(
      @topology.Face::new(
        @topology.Wire::make_circle(2, plane=wall_plane(wall, 0)),
      ),
    )
    let wall = b.flats().sort_by(ax_z())[-1]
    let corner = last_group(wall.vertices().group_by(axis=ax_z())).sort_by(
        ax_y(),
      )[-1]
    ignore(b.miter([corner], angle=20))
  })
  let wall = bs.sheet().flats().sort_by(ax_z())[-1]
  // the filleted corner and the hole survive; only the mitered side moved
  assert_eq(wall.edges().filter_by_geom_type(Circle).length(), 2)
  assert_eq(wall.inner_wires().length(), 1)
  assert_true(bs.sheet().is_valid())
}

///|
/// The plane of a vertical wall, its x along the rim (build123d
/// `Plane(wall)`), moved `shift` along x.
fn wall_plane(wall : @topology.Face, shift : Double) -> @geometry.Plane raise {
  let normal = wall.normal_at(surface_point=wall.center())
  let x_dir = p3(0, 0, 1).cross(normal)
  @geometry.Plane::new(
    origin=wall.center() + x_dir.multiply(shift),
    x_dir~,
    z_dir=normal,
  )
}

///|
test "miter: a miter across a hole is refused" {
  ignore(
    rectangle_sheet(40, 20, bend_radius=2, body=b => {
      ignore(b.flange([b.edges().sort_by(ax_x())[-1]], length=10))
      let wall = b.flats().sort_by(ax_z())[-1]
      b.sub(
        @topology.Face::new(
          @topology.Wire::make_circle(2, plane=wall_plane(wall, -7)),
        ),
      )
      let wall = b.flats().sort_by(ax_z())[-1]
      let tops = last_group(wall.vertices().group_by(axis=ax_z())).to_array()
      assert_true(
        has_message(() => ignore(b.miter(tops, angle=40)), "across a hole"),
      )
    }),
  )
}

///|
test "miter: a lone miter leaves through the far side" {
  let builder = hole_walls(body=b => {
    let corner = last_group(
        hole_wall_faces(b)[0].vertices().group_by(axis=ax_z()),
      )[0]
    ignore(b.miter([corner], angle=70))
  })
  let wall = hole_wall_faces(builder)[0]
  assert_eq(wall.vertices().length(), 3)
  let tan70 = @math.tan(70.0 * @math.PI / 180.0)
  assert_true(approx(wall.area(), 18.0 * (18.0 / tan70) / 2.0, places=6))
  assert_true(builder.sheet_local().is_valid())
}

///|
test "miter: a triangular flange still forms" {
  let builder = hole_walls(body=b => {
    ignore(b.miter(hole_wall_tops(b), angle=45))
  })
  let parameters = builder.sheet_parameters()
  let part = @build123d.thicken_sheet(
    builder.sheet_local(),
    sheet_parameters=parameters,
  )
  let flat = @build123d.unfold(
      builder.sheet_local(),
      sheet_parameters=parameters,
    ).flat
  assert_true(part.is_valid())
  assert_true(approx(part.volume(), flat.area(), places=6))
}

///|
/// A 60 x 40 plate with a 15 long flange on its -y edge.
fn front_flange(
  body~ : (@build123d.BuildSheet) -> Unit raise = _ => (),
) -> @build123d.BuildSheet raise {
  rectangle_sheet(60, 40, bend_radius=2, body=b => {
    ignore(
      b.flange([b.edges().filter_by_axis(ax_x()).sort_by(ax_y())[0]], length=15),
    )
    body(b)
  })
}

///|
/// The rim of the front flange.
fn front_rim(b : @build123d.BuildSheet) -> @topology.Edge raise {
  b.flats().filter_by_axis(ax_z(), reverse=true)[0].edges().sort_by(ax_z())[-1]
}

///|
test "miter: through_bend carries the cut to the fold line" {
  let allowance = 2.5 * @math.PI / 2.0 // neutral radius times a right angle
  let slope = @math.tan(30.0 * @math.PI / 180.0)
  let builder = front_flange(body=b => {
    ignore(
      b.miter(front_rim(b).vertices().to_array(), angle=30, through_bend=true),
    )
  })
  let parameters = builder.sheet_parameters()
  let flat = @build123d.unfold(
      builder.sheet_local(),
      sheet_parameters=parameters,
    ).flat
  let square = 2400.0 + 60.0 * allowance + 900.0 // base, bend and wall untrimmed
  let per_end = allowance * allowance * slope / 2.0 +
    (allowance + (allowance + 15.0)) * 15.0 * slope / 2.0
  assert_true(approx(square - flat.area(), 2.0 * per_end))
  let part = @build123d.thicken_sheet(
    builder.sheet_local(),
    sheet_parameters=parameters,
  )
  assert_true(approx(part.volume(), flat.area(), places=3))
}

///|
test "miter: an extending miter widens the bend" {
  let bs = rectangle_sheet(40, 20, bend_radius=2, body=b => {
    ignore(b.flange([b.edges().sort_by(ax_x())[-1]], length=10))
    let wall = b.flats().sort_by(ax_z())[-1]
    ignore(
      b.miter(
        last_group(wall.vertices().group_by(axis=ax_z())).to_array(),
        angle=-20,
        through_bend=true,
      ),
    )
  })
  assert_true(bs.sheet().is_valid())
  let bend = bs.bends()[0]
  let allowance = 2.5 * @math.PI / 2.0
  let reach = allowance * @math.tan(20.0 * @math.PI / 180.0)
  let lengths = bend.edges().to_array().map(e => e.length())
  lengths.sort()
  assert_true(approx(lengths[3], 20.0 + 2.0 * reach)) // the far tangent
  assert_true(approx(lengths[2], 20)) // the fold line
  // the sides run across the bend on the reference surface, where the arc
  // is the surface's, and along it by the reach
  let surface_arc = bend.radius().unwrap() * @math.PI / 2.0
  for side in lengths[:2] {
    assert_true(
      approx(side, (surface_arc * surface_arc + reach * reach).sqrt()),
    )
  }
  let wall = bs.flats().sort_by(ax_z())[-1]
  assert_eq(wall.edges().length(), 4) // no steps at the tangent
  // in the flat pattern the miter is one straight cut from rim to blank edge
  let flat = @build123d.unfold(
      bs.sheet(),
      sheet_parameters=bs.sheet_parameters(),
    ).flat
  let sloped = flat
    .edges()
    .to_array()
    .filter(e => {
      let along = (try! e.tangent_at(position=0.5)).dot(p3(1, 0, 0)).abs()
      1.0e-6 < along && along < 1.0 - 1.0e-6
    })
  assert_eq(sloped.length(), 4) // two per mitered end
  for edge in sloped {
    let partners = sloped.filter(other => {
      !other.is_same(edge) && (try! edge.distance_to(other)) < 1.0e-6
    })
    assert_eq(partners.length(), 1)
    let cross = edge
      .tangent_at(position=0.5)
      .cross(partners[0].tangent_at(position=0.5))
    assert_true(approx(cross.length(), 0, places=6))
  }
}

///|
test "miter: without through_bend the bend is untouched" {
  let mut before = 0.0
  let builder = front_flange(body=b => {
    before = b.bends()[0].area()
    ignore(b.miter(front_rim(b).vertices().to_array(), angle=30))
  })
  assert_true(approx(builder.bends()[0].area(), before, places=6))
}

///|
/// Four flanges folded into a hole and mitered through their bends, so they
/// come to a point at each corner with no gap between them.
fn mitered_hole_sheet(
  body~ : (@build123d.BuildSheet) -> Unit raise = _ => (),
) -> @build123d.BuildSheet raise {
  hole_walls(gaps=0, length=6, body=b => {
    ignore(b.miter(hole_wall_tops(b), angle=45, through_bend=true))
    body(b)
  })
}

///|
test "miter: mitered bends let hole flanges meet" {
  let mut flat = @topology.Shell::from_face(@topology.Face::make_rect(1, 1))
  let builder = mitered_hole_sheet(body=b => flat = b.unfold().flat)
  assert_true(builder.sheet_local().is_valid())
  let pieces = flat.faces().sort_by_key(f => -f.area()).to_array()[1:].to_owned()
  for index, first in pieces {
    for second in pieces[index + 1:] {
      let mut shared = 0.0
      for piece in @topology.ShapeOps::intersect(first, [second]) {
        for f in piece.faces() {
          shared += f.area()
        }
      }
      assert_true(approx(shared, 0, places=6))
    }
  }
}

///|
test "miter: through_bend needs sheet_parameters in algebra mode" {
  let builder = front_flange()
  let rim = flange_rim(builder.sheet_local())
  assert_true(
    has_message(
      () => {
        ignore(
          @build123d.miter([rim.vertices()[0]], angle=30, through_bend=true),
        )
      },
      "sheet_parameters is required",
    ),
  )
}

///|
test "miter: algebra mode refuses vertices from different shells" {
  let parameters = ops_params()
  let sheets = []
  for _ in 0..<2 {
    sheets.push(
      @build123d.flange(
        right_edge(
          @topology.Shell::from_face(@build123d.Rectangle(20, 10).face()),
        ),
        length=5,
        radius=2,
        gaps=(1, 1),
        sheet_parameters=parameters,
      ),
    )
  }
  let vertices = sheets.map(s => (try! flange_rim(s)).vertices()[0])
  assert_true(
    has_message(
      () => ignore(@build123d.miter(vertices, angle=10)),
      "same sheet Shell",
    ),
  )
  assert_true(
    has_message(
      () => ignore(@build123d.miter([@topology.Vertex::new(0, 0, 0)], angle=10)),
      "belong to a sheet Shell",
    ),
  )
}

///|
test "miter: validation" {
  assert_eq(
    sheet_message(() => ignore(@build123d.miter([]))),
    "ValueError: miter requires at least one vertex",
  )
  ignore(
    rectangle_sheet(20, 10, bend_radius=2, body=b => {
      ignore(b.flange(right_edge(b.sheet_local()), length=5, gaps=(1, 1)))
      let rim = flange_rim(b.sheet_local())
      assert_eq(
        sheet_message(() => ignore(b.miter([rim.vertices()[0]], angle=90))),
        "ValueError: angle must be strictly between -90 and 90 degrees",
      )
      let base_vertex = b.faces().sort_by(ax_x())[0].vertices()[0]
      assert_eq(
        sheet_message(() => ignore(b.miter([base_vertex], angle=10))),
        "ValueError: Each miter vertex must identify exactly one free flange rim endpoint",
      )
    }),
  )
}

///|
test "stale selections: a stale rim is named as stale" {
  ignore(
    rectangle_sheet(40, 20, bend_radius=2, body=b => {
      ignore(b.flange([b.edges().sort_by(ax_x())[-1]], length=10))
      let wall = b.flats().sort_by(ax_z())[-1]
      let rim = wall.rims().sort_by(ax_z())[-1]
      ignore(b.miter(rim.vertices().to_array(), angle=10)) // rebuilds the wall
      assert_true(
        has_message(
          () => ignore(b.flange([rim], length=5)),
          "not part of the current sheet",
        ),
      )
      assert_true(
        has_message(
          () => ignore(b.miter(rim.vertices().to_array(), angle=10)),
          "not part of the current sheet",
        ),
      )
      // the same selection made again is fine
      let fresh = b.flats().sort_by(ax_z())[-1].rims().sort_by(ax_z())[-1]
      ignore(b.flange([fresh], length=5))
      assert_eq(b.bends().length(), 2)
    }),
  )
}

// ---------------------------------------------------------------------------
// corner_relief

///|
fn relief_params() -> @build123d.SheetMetalParameters raise {
  ops_params(bend_radius=2)
}

///|
let relief_scale : Double = 2.0 / 2.5 // reference radius over neutral radius, k = 0.5

///|
/// How much the blank loses - where a relief is laid out.
fn blank_removed(
  before : @topology.Shell,
  after : @topology.Shell,
) -> Double raise {
  let p = relief_params()
  @build123d.unfold(before, sheet_parameters=p).flat.area() -
  @build123d.unfold(after, sheet_parameters=p).flat.area()
}

///|
/// A base with two adjoining walls, so two bends share a corner.
fn two_flange_sheet(
  body~ : (@build123d.BuildSheet) -> Unit raise = _ => (),
) -> @build123d.BuildSheet raise {
  rectangle_sheet(100, 60, bend_radius=2, body=b => {
    let edges = b.edges().filter_by_geom_type(Line)
    ignore(
      b.flange(
        [edges.sort_by(ax_y())[-1], edges.sort_by(ax_x())[-1]],
        length=20,
      ),
    )
    body(b)
  })
}

///|
/// The vertex where the two bends meet.
fn shared_corner(sheet : @topology.Shell) -> @topology.Vertex raise {
  nearest_vertex(sheet.vertices(), p3(50, 30, 0))
}

///|
fn round_relief(
  vertices : Array[@topology.Vertex],
  radius : Double,
  offset~ : Double = 0.0,
) -> @topology.Shell raise {
  @build123d.corner_relief(
    vertices,
    relief_type=Round,
    radius~,
    offset~,
    sheet_parameters=relief_params(),
  )
}

///|
test "corner_relief: ROUND removes three quarters of a circle" {
  let sheet = two_flange_sheet().sheet_local()
  let result = round_relief([shared_corner(sheet)], 3.0)
  assert_true(result.is_valid())
  assert_true(approx(blank_removed(sheet, result), 0.75 * @math.PI * 9.0))
  let quarter = @math.PI * 9.0 / 4.0
  assert_true(
    approx(sheet.area() - result.area(), quarter * (1.0 + 2.0 * relief_scale)),
  )
}

///|
test "corner_relief: a relief carries on into the flanges" {
  let sheet = two_flange_sheet().sheet_local()
  let walls = sheet.flats().sort_by_key(f => f.area()).to_array()[:2].to_owned()
  let result = round_relief([shared_corner(sheet)], 6.0)
  assert_true(result.is_valid())
  assert_true(
    approx(blank_removed(sheet, result), 0.75 * @math.PI * 36.0, places=4),
  )
  let after = result.flats().sort_by_key(f => f.area()).to_array()
  for i in 0..<2 {
    assert_true(after[i].area() < walls[i].area() - 1.0)
  }
}

///|
test "corner_relief: bends of different width" {
  let p = relief_params()
  let base = @topology.Shell::from_face(@build123d.Rectangle(60, 40).face())
  let sheet = @build123d.flange(
    [base.edges().sort_by(ax_x())[0]],
    length=15,
    angle=45,
    sheet_parameters=p,
  )
  let sheet = @build123d.flange(
    [sheet.flats().sort_by(ax_z())[0].edges().sort_by(ax_y())[0]],
    length=15,
    angle=90,
    sheet_parameters=p,
  )
  let corner = nearest_vertex(
    sheet.flats().sort_by(ax_z())[0].vertices(),
    p3(-30, -20, 0),
  )
  for radius in [1.0, 2.0, 3.0] {
    let result = round_relief([corner], radius)
    assert_true(result.is_valid())
    assert_true(
      approx(
        blank_removed(sheet, result),
        0.75 * @math.PI * radius * radius,
        places=4,
      ),
    )
  }
}

///|
test "corner_relief: SQUARE removes three quarters of a square" {
  let sheet = two_flange_sheet().sheet_local()
  let result = @build123d.corner_relief(
    [shared_corner(sheet)],
    relief_type=Square,
    size=5.0,
    sheet_parameters=relief_params(),
  )
  assert_true(approx(blank_removed(sheet, result), 0.75 * 25.0))
}

///|
test "corner_relief: a relief keeps its shape on the blank" {
  let sheet = two_flange_sheet().sheet_local()
  let corner = shared_corner(sheet)
  let round = round_relief([corner], 3.0)
  assert_true(
    approx(blank_removed(sheet, round), 0.75 * @math.PI * 9.0, places=4),
  )
  let square = @build123d.corner_relief(
    [corner],
    relief_type=Square,
    size=5.0,
    sheet_parameters=relief_params(),
  )
  assert_true(approx(blank_removed(sheet, square), 0.75 * 25.0, places=4))
}

///|
/// Four walls set back from each other, so every corner is open.
fn gapped_sheet(gap : Double) -> @build123d.BuildSheet raise {
  rectangle_sheet(100, 60, bend_radius=2, body=b => {
    ignore(b.flange(b.edges().to_array(), length=20, gaps=(gap, gap)))
  })
}

///|
test "corner_relief: ROUND on a gapped corner" {
  for gap in [2.0, 3.1] {
    let radius = 3.0
    let sheet = gapped_sheet(gap).sheet_local()
    let corner = nearest_vertex(
      sheet.faces().sort_by(ax_z())[0].vertices(),
      p3(-50, -30, 0),
    )
    let result = round_relief([corner], radius)
    assert_true(result.is_valid())
    let reach = @cmp.minimum(gap, radius)
    let strip = (
        reach * (radius * radius - reach * reach).sqrt() +
        radius * radius * @math.asin(reach / radius)
      ) /
      2.0
    assert_true(
      approx(
        blank_removed(sheet, result),
        0.75 * @math.PI * radius * radius - 2.0 * strip,
      ),
    )
  }
}

///|
/// A plate with a flanged hole, so two bends meet at a corner the sheet
/// wraps around rather than stops at.
fn hole_sheet(
  gaps~ : Double = 3.0,
  body~ : (@build123d.BuildSheet) -> Unit raise = _ => (),
) -> @build123d.BuildSheet raise {
  @build123d.BuildSheet(thickness=1, bend_radius=2, b => {
    ignore(
      b.sketch(s => {
        s.add(@build123d.Rectangle(100, 60))
        s.sub(@build123d.Rectangle(40, 20))
      }),
    )
    let hole = b.flats().sort_by(ax_z())[0].inner_wires()[0].edges()
    ignore(
      b.flange(
        [hole.sort_by(ax_x())[0], hole.sort_by(ax_y())[0]],
        length=15,
        gaps=(gaps, gaps),
      ),
    )
    body(b)
  })
}

///|
/// The corner of the hole where the two flanges meet.
fn hole_corner(sheet : @topology.Shell) -> @topology.Vertex raise {
  nearest_vertex(sheet.flats().sort_by(ax_z())[0].vertices(), p3(-20, -10, 0))
}

///|
test "corner_relief: a relief at a corner the sheet wraps around" {
  let cases : Array[(@enums.ReliefType, Double)] = [
    (Round, 0.75 * @math.PI * 1.5 * 1.5),
    (Square, 0.75 * 2.0 * 2.0),
  ]
  for case in cases {
    let (relief_type, area) = case
    let sheet = hole_sheet().sheet_local()
    let corner = hole_corner(sheet)
    let result = match relief_type {
      Round => round_relief([corner], 1.5)
      _ =>
        @build123d.corner_relief(
          [corner],
          relief_type=Square,
          size=2.0,
          sheet_parameters=relief_params(),
        )
    }
    assert_true(result.is_valid())
    assert_true(approx(sheet.area() - result.area(), area, places=6))
  }
}

///|
test "corner_relief: a wrapped corner relief still unfolds" {
  let builder = hole_walls(gaps=0.5, length=10.0, radius=1.0, body=b => {
    ignore(b.miter(hole_wall_tops(b), angle=45, through_bend=true))
    let base = b.flats().sort_by(ax_z())[0]
    let corners = [
      p3(12.5, -12.5, 0),
      p3(12.5, 12.5, 0),
      p3(37.5, -12.5, 0),
      p3(37.5, 12.5, 0),
    ].map(p => nearest_vertex(base.vertices(), p))
    ignore(b.corner_relief([corners[0]], relief_type=Round, radius=1.0))
    let fresh = (p : @geometry.Vector) => {
      nearest_vertex(b.flats().sort_by(ax_z())[0].vertices(), p)
    }
    ignore(
      b.corner_relief([fresh(p3(12.5, 12.5, 0))], relief_type=Square, size=2.0),
    )
    ignore(
      b.corner_relief(
        [fresh(p3(37.5, -12.5, 0)), fresh(p3(37.5, 12.5, 0))],
        relief_type=Obround,
        length=4.0,
        width=2.0,
      ),
    )
  })
  let parameters = builder.sheet_parameters()
  let part = @build123d.thicken_sheet(
    builder.sheet_local(),
    sheet_parameters=parameters,
  )
  for sheet in [builder.sheet_local(), builder.sheet()] {
    let flat = @build123d.unfold_sheet(sheet, parameters).flat
    assert_true(flat.is_valid())
    assert_true(approx(part.volume(), flat.area(), places=3))
  }
}

///|
test "corner_relief: a wrapped corner relief can reach past the gaps" {
  let p = relief_params()
  let sheet = hole_sheet().sheet_local()
  let result = round_relief([hole_corner(sheet)], 5.0)
  assert_true(result.is_valid())
  let before = sheet.bends().to_array().map(f => f.area())
  let after = result.bends().to_array().map(f => f.area())
  before.sort()
  after.sort()
  for i, was in before {
    assert_true(after[i] < was - 1.0)
  }
  let flat = @build123d.unfold_sheet(result, p).flat
  assert_true(flat.is_valid())
  assert_true(
    approx(
      flat.area(),
      @build123d.thicken_sheet(result, sheet_parameters=p).volume(),
      places=3,
    ),
  )
  assert_true(
    has_message(
      () => {
        ignore(
          @build123d.corner_relief(
            [hole_corner(sheet)],
            relief_type=ConstantWidth,
            depth=2,
            sheet_parameters=p,
          ),
        )
      },
      "wraps around this corner",
    ),
  )
}

///|
test "corner_relief: a relief across a mitered wrapped corner" {
  for radius in [1.0, 2.0, 3.0] {
    let sheet = mitered_hole_sheet().sheet_local()
    let corner = nearest_vertex(
      sheet.flats().sort_by(ax_z())[0].vertices(),
      p3(12.5, -12.5, 0),
    )
    let result = round_relief([corner], radius)
    assert_true(result.is_valid())
    // three quadrants of sheet plus one shared by the two bends
    assert_true(
      approx(
        sheet.area() - result.area(),
        @math.PI * radius * radius * (0.75 + 0.25 * relief_scale),
        places=4,
      ),
    )
  }
}

///|
/// The four outer corners of a rectangular base of half sizes `w` and `h`.
fn outer_corners(
  base : @topology.Face,
  w : Double,
  h : Double,
) -> Array[@topology.Vertex] raise {
  [p3(-w, -h, 0), p3(w, -h, 0), p3(w, h, 0), p3(-w, h, 0)].map(p => {
    nearest_vertex(base.vertices(), p)
  })
}

///|
test "corner_relief: OBROUND lies along the diagonal into the base" {
  let (length, width) = (12.0, 5.0)
  let mut corners = []
  let mut base = @topology.Face::make_rect(1, 1)
  let mut result = @topology.Shell::from_face(base)
  ignore(
    rectangle_sheet(60, 40, bend_radius=2, body=b => {
      ignore(b.flange(b.rims().to_array(), length=15, gaps=(3.1, 3.1)))
      base = b.flats().sort_by(ax_z())[0]
      corners = outer_corners(base, 30, 20)
      result = b.corner_relief(corners, relief_type=Obround, length~, width~)
    }),
  )
  assert_true(result.is_valid())
  let after = result.flats().sort_by(ax_z())[0]
  let margin = 0.3
  for corner in corners {
    let corner = corner.to_vector()
    let toward = base.center() - corner
    let sign = (x : Double) => if x < 0.0 { -1.0 } else { 1.0 }
    let inward = p3(sign(toward.x), sign(toward.y), 0).normalized()
    for
      item in [
        (width / 2.0 + margin, false),
        (length / 2.0 - margin, false),
        (length / 2.0 + margin, true),
      ] {
      let (reach, material) = item
      let point = corner + inward.multiply(reach)
      assert_eq(after.distance_to_point(point) < 1.0e-6, material)
    }
  }
}

///|
test "corner_relief: a wrapped corner relief survives forming" {
  let builder = hole_sheet(body=b => {
    ignore(
      b.corner_relief(
        [hole_corner(b.sheet_local())],
        relief_type=Round,
        radius=1.5,
      ),
    )
  })
  let parameters = builder.sheet_parameters()
  let flat = @build123d.unfold(
      builder.sheet_local(),
      sheet_parameters=parameters,
    ).flat
  let part = @build123d.thicken_sheet(
    builder.sheet_local(),
    sheet_parameters=parameters,
  )
  assert_true(approx(part.volume(), flat.area(), places=6))
}

///|
test "corner_relief: the corner vertex is removed" {
  let sheet = two_flange_sheet().sheet_local()
  let corner = shared_corner(sheet).to_vector()
  let result = round_relief([shared_corner(sheet)], 3.0)
  assert_false(
    result
    .vertices()
    .iter()
    .any(v => (v.to_vector() - corner).length() < @geometry.tolerance),
  )
}

///|
test "corner_relief: offset moves the relief along the miter line" {
  for sides in [3, 4, 6] {
    let mut hole = None
    let builder = @build123d.BuildSheet(thickness=1, bend_radius=2, b => {
      ignore(b.sketch(s => s.add(@build123d.RegularPolygon(40, sides))))
      ignore(b.flange(b.rims().to_array(), length=10, gaps=(3, 3)))
      let base = b.flats().filter_by_axis(ax_z())[0]
      let corner = base.vertices().sort_by(ax_x())[-1]
      ignore(b.corner_relief([corner], relief_type=Round, radius=1, offset=-5))
      let wires = b.flats().filter_by_axis(ax_z())[0].inner_wires()
      assert_eq(wires.length(), 1)
      hole = Some(wires[0])
    })
    // the corner is at (40, 0) and its bisector is the X axis
    let centre = hole.unwrap().bounding_box().center()
    assert_true((centre - p3(35, 0, 0)).length() < 1.0e-5)
    // moved clear of the corner, the relief leaves it in place
    assert_true(
      builder
      .sheet()
      .vertices()
      .iter()
      .any(v => (v.to_vector() - p3(40, 0, 0)).length() < @geometry.tolerance),
    )
  }
}

///|
/// The faces of a flat pattern fused into one.
fn fused_blank(flat : @topology.Shell) -> @topology.Shape raise {
  let faces = flat.faces().to_array()
  faces[0].fuse(faces[1:].to_owned().map(f => (f : &@topology.AnyShape)))
}

///|
test "corner_relief: a relief keeps its shape and place at any corner angle" {
  for sides in [3, 6] {
    for offset in [-3.0, 0.0, 2.0] {
      let mut before = None
      let mut after = None
      ignore(
        @build123d.BuildSheet(thickness=1, bend_radius=2, b => {
          ignore(b.sketch(s => s.add(@build123d.RegularPolygon(40, sides))))
          ignore(b.flange(b.rims().to_array(), length=12, gaps=(3, 3)))
          before = Some(fused_blank(b.unfold().flat))
          let base = b.flats().filter_by_axis(ax_z())[0]
          let corner = base.vertices().sort_by(ax_x())[-1]
          ignore(
            b.corner_relief([corner], relief_type=Round, radius=7, offset~),
          )
          after = Some(fused_blank(b.unfold().flat))
        }),
      )
      let after = after.unwrap()
      // the corner is at (40, 0) and its miter is the X axis
      let circle = @topology.Face::new(
        @topology.Wire::make_circle(
          7,
          plane=@geometry.Plane::new(origin=p3(40.0 + offset, 0, 0)),
        ),
      )
      let expected = before.unwrap().cut([circle])
      assert_true(approx(after.area(), expected.area(), places=3))
      assert_true(approx(after.cut([expected]).area(), 0, places=3))
    }
  }
}

///|
test "corner_relief: an offset relief sits on the miter of a closed corner" {
  let mut before = 0.0
  let mut after = 0.0
  let builder = @build123d.BuildSheet(thickness=1.5, bend_radius=1.5, b => {
    ignore(b.sketch(s => s.add(@build123d.Rectangle(100, 100))))
    ignore(b.flange(b.rims().to_array(), length=40, gaps=(-1.3, -1.3)))
    before = @topology.precise_area(b.unfold().flat)
    let base = b.flats().filter_by_axis(ax_z())[0]
    let corners = outer_corners(base, 50, 50)
    ignore(
      b.corner_relief(
        corners,
        relief_type=Round,
        radius=0.3,
        offset=1.3 * 2.0.sqrt() / 2.0,
      ),
    )
    after = @topology.precise_area(b.unfold().flat)
    assert_true(
      approx(b.flats().filter_by_axis(ax_z())[0].area(), base.area(), places=6),
    )
  })
  assert_true(builder.sheet().is_valid())
  assert_true(approx(before - after, 4.0 * @math.PI * 0.09, places=4))
}

///|
test "corner_relief: offset is refused where it means nothing" {
  let sheet = two_flange_sheet().sheet_local()
  let corner = shared_corner(sheet)
  assert_true(
    has_message(
      () => {
        ignore(
          @build123d.corner_relief(
            [corner],
            relief_type=ConstantWidth,
            depth=2,
            offset=1,
            sheet_parameters=relief_params(),
          ),
        )
      },
      "does not accept offset",
    ),
  )
  // past both bends with no flange there, the relief has nothing to cut
  assert_eq(
    sheet_message(() => ignore(round_relief([corner], 1, offset=30))),
    "ValueError: the relief removed nothing",
  )
}

///|
test "corner_relief: builder mode" {
  let mut before = 0.0
  let builder = two_flange_sheet(body=b => {
    before = b.sheet_local().area()
    let corner = shared_corner(b.sheet_local())
    ignore(b.corner_relief([corner], relief_type=Round, radius=3.0))
  })
  let quarter = @math.PI * 9.0 / 4.0
  assert_true(
    approx(
      before - builder.sheet_local().area(),
      quarter * (1.0 + 2.0 * relief_scale),
    ),
  )
}

///|
test "corner_relief: validation" {
  assert_eq(
    sheet_message(() => {
      ignore(@build123d.corner_relief([], sheet_parameters=relief_params()))
    }),
    "ValueError: corner_relief requires at least one vertex",
  )
  let sheet = two_flange_sheet().sheet_local()
  let corner = shared_corner(sheet)
  let p = relief_params()
  assert_eq(
    sheet_message(() => {
      ignore(
        @build123d.corner_relief(
          [corner],
          relief_type=Round,
          sheet_parameters=p,
        ),
      )
    }),
    "ValueError: radius is required for ReliefType.ROUND",
  )
  assert_eq(
    sheet_message(() => {
      ignore(
        @build123d.corner_relief([corner], radius=-1.0, sheet_parameters=p),
      )
    }),
    "ValueError: radius must be positive",
  )
  assert_eq(
    sheet_message(() => {
      ignore(
        @build123d.corner_relief(
          [corner],
          relief_type=Square,
          size=5.0,
          depth=1.0,
          sheet_parameters=p,
        ),
      )
    }),
    "ValueError: ReliefType.SQUARE does not accept depth - it takes size",
  )
  assert_eq(
    sheet_message(() => {
      ignore(
        @build123d.corner_relief(
          [corner],
          relief_type=Obround,
          length=3.0,
          width=8.0,
          sheet_parameters=p,
        ),
      )
    }),
    "ValueError: length must exceed width",
  )
  assert_eq(
    sheet_message(() => ignore(@build123d.corner_relief([corner], radius=3.0))),
    "ValueError: sheet_parameters is required in Algebra mode",
  )
}

///|
test "corner_relief: the corner must have two bends" {
  let sheet = two_flange_sheet().sheet_local()
  let opposite = nearest_vertex(sheet.vertices(), p3(-50, -30, 0))
  assert_eq(
    sheet_message(() => ignore(round_relief([opposite], 3.0))),
    "ValueError: 0 fold line(s) pass through this corner, expected 2",
  )
}

///|
test "corner_relief: a relief reshapes faces without making them last" {
  ignore(
    rectangle_sheet(100, 60, bend_radius=2, body=b => {
      ignore(b.flange(b.edges().to_array(), length=20, gaps=(3.1, 3.1)))
      let base = b.faces().sort_by(ax_z())[0]
      ignore(
        b.corner_relief(
          outer_corners(base, 50, 30),
          relief_type=Round,
          radius=3,
        ),
      )
      assert_eq(b.faces(select=Last).length(), 0)
      assert_true(b.edges(select=Last).length() > 0)
    }),
  )
}

// ---------------------------------------------------------------------------
// constant width corner relief and closed corners (TestCornerRelief,
// TestFlangeNegativeGaps)

///|
test "corner_relief: CONSTANT_WIDTH continues the flange gap" {
  let sheet = two_flange_sheet().sheet_local()
  let corner = shared_corner(sheet).to_vector()
  let result = @build123d.corner_relief(
    [shared_corner(sheet)],
    relief_type=ConstantWidth,
    depth=6.0,
    sheet_parameters=relief_params(),
  )
  assert_true(result.is_valid())
  // the walls run 2 past the fold lines (the bend radius), so their sides
  // nearest the corner are 2 * sqrt(2) apart across the mirror plane, whose
  // normal lies between the two unroll directions, +y and +x
  let normal = p3(0, 1, 0) - p3(1, 0, 0)
  let normal = normal.normalized()
  let gap = 2.0 * 2.0.sqrt()
  let mut flanks = 0
  for edge in result.edges() {
    if @topology.topo_explore_connected_faces(edge, parent=result).length() != 1 {
      continue
    }
    if edge.distance_to_point(corner) > 12.0 {
      continue
    }
    let offsets = Array::makei(21, i => {
      (try! edge.position_at(i.to_double() / 20.0)) - corner
    }).map(d => d.dot(normal))
    let high = offsets.fold(init=-1.0e308, (a, b) => if b > a { b } else { a })
    let low = offsets.fold(init=1.0e308, (a, b) => if b < a { b } else { a })
    if high - low > 1.0e-6 {
      continue
    }
    flanks += 1
    assert_true(approx(offsets[0].abs(), gap / 2.0, places=6))
  }
  assert_eq(flanks, 6)
}

///|
/// A 100 x 100 box of 40 high walls closed over its corners by `gaps`,
/// each corner relieved by a round relief of radius 5 when `relieve`.
fn closed_box(
  gaps : Double,
  relieve~ : Bool = true,
  body~ : (@build123d.BuildSheet) -> Unit raise = _ => (),
) -> @build123d.BuildSheet raise {
  @build123d.BuildSheet(thickness=1.5, bend_radius=1.5, b => {
    ignore(b.sketch(s => s.add(@build123d.Rectangle(100, 100))))
    ignore(b.flange(b.rims().to_array(), length=40, gaps=(gaps, gaps)))
    if relieve {
      let base = b.flats().filter_by_axis(ax_z())[0]
      ignore(
        b.corner_relief(
          outer_corners(base, 50, 50),
          relief_type=Round,
          radius=5,
        ),
      )
    }
    body(b)
  })
}

///|
/// How much of a flat pattern lies under more than one of its faces.
fn doubled(flat : @topology.Shell) -> Double raise {
  let mut total = 0.0
  for f in flat.faces() {
    total += @topology.precise_area(f)
  }
  total - @topology.precise_area(fused_blank(flat))
}

///|
test "corner_relief: a closed corner with a clearance and a relief" {
  let bs = closed_box(-1.3)
  let sheet = bs.sheet()
  assert_eq(sheet.faces().length(), 9)
  assert_true(sheet.is_valid())
  let walls = sheet.flats().filter_by_axis(ax_z(), reverse=true)
  let plus_x = walls.sort_by(ax_x())[-1]
  let plus_y = walls.sort_by(ax_y())[-1]
  assert_true(approx(plus_x.bounding_box().max.y, 51.3))
  // each wall stops 0.2 short of the other, so the ends are a diagonal apart
  assert_true(approx(plus_x.distance_to(plus_y), 0.2 * 2.0.sqrt()))
  let bends = sheet.bends()
  let common = @topology.ShapeOps::intersect(bends.sort_by(ax_x())[-1], [
    bends.sort_by(ax_y())[-1],
  ])
  let mut shared_edges = 0
  for piece in common {
    shared_edges += piece.edges().length()
  }
  assert_eq(shared_edges, 0)
  let flat = @build123d.unfold_sheet(sheet, bs.sheet_parameters()).flat
  assert_true(flat.is_valid())
  let part = @build123d.BuildPart(p => {
    ignore(
      p.sheet(thickness=1.5, bend_radius=1.5, b => {
        ignore(b.sketch(s => s.add(@build123d.Rectangle(100, 100))))
        ignore(b.flange(b.rims().to_array(), length=40, gaps=(-1.3, -1.3)))
        let base = b.flats().filter_by_axis(ax_z())[0]
        ignore(
          b.corner_relief(
            outer_corners(base, 50, 50),
            relief_type=Round,
            radius=5,
          ),
        )
      }),
    )
    ignore(p.thicken_sheet())
  }).part()
  assert_true(part.is_valid())
  assert_eq(part.solids().length(), 1)
}

///|
test "corner_relief: a narrow relief runs along the miter through the bend" {
  let mut flat = None
  let bs = closed_box(-1.3, relieve=false, body=b => {
    let base = b.flats().filter_by_axis(ax_z())[0]
    ignore(
      b.corner_relief(
        outer_corners(base, 50, 50),
        relief_type=Obround,
        length=8,
        width=0.5,
      ),
    )
    flat = Some(b.unfold().flat)
  })
  assert_eq(bs.sheet().faces().length(), 9)
  assert_true(bs.sheet().is_valid())
  assert_true(approx(doubled(flat.unwrap()), 0))
}

///|
/// How many bends reach both sides of the mirror plane of the corner at
/// (50, 50).
fn across_the_miter(sheet : @topology.Shell) -> Int32 raise {
  let mut count = 0
  for bend in sheet.bends() {
    let sides = []
    for v in bend.vertices() {
      let p = v.to_vector()
      if p.x > 49.0 && p.y > 49.0 {
        sides.push(p.x - p.y)
      }
    }
    if sides.iter().any(s => s < -1.0e-6) && sides.iter().any(s => s > 1.0e-6) {
      count += 1
    }
  }
  count
}

///|
test "corner_relief: a CONSTANT_WIDTH relief drops what it cuts free" {
  let mut crossing = 0
  let mut flat = None
  let bs = closed_box(-1.4, relieve=false, body=b => {
    crossing = across_the_miter(b.sheet_local())
    let base = b.flats().filter_by_axis(ax_z())[0]
    ignore(
      b.corner_relief(
        outer_corners(base, 50, 50),
        relief_type=ConstantWidth,
        depth=3,
      ),
    )
    flat = Some(b.unfold().flat)
  })
  assert_eq(crossing, 2)
  assert_eq(across_the_miter(bs.sheet()), 0)
  assert_eq(bs.sheet().faces().length(), 9)
  assert_true(bs.sheet().is_valid())
  assert_true(approx(doubled(flat.unwrap()), 0))
}

///|
test "corner_relief: a CONSTANT_WIDTH relief needs a gap to continue" {
  let bs = closed_box(-1.5, relieve=false)
  let base = bs.flats().filter_by_axis(ax_z())[0]
  let corner = outer_corners(base, 50, 50)[0]
  assert_true(
    has_message(
      () => {
        ignore(
          @build123d.corner_relief(
            [corner],
            relief_type=ConstantWidth,
            depth=3,
            sheet_parameters=bs.sheet_parameters(),
          ),
        )
      },
      "flanges touch at this corner",
    ),
  )
}

///|
test "corner_relief: walls that touch close the sheet" {
  let bs = closed_box(-1.5)
  assert_true(
    has_message(
      () => ignore(@build123d.unfold_sheet(bs.sheet(), bs.sheet_parameters())),
      "joins two flats at 90° with no bend",
    ),
  )
}

// ---------------------------------------------------------------------------
// bend_relief

///|
/// Two walls held back from the ends of their edges, so all four bends stop
/// inside the blank without meeting another bend.
fn tab_sheet(
  gap~ : Double = 2.0,
  body~ : (@build123d.BuildSheet) -> Unit raise = _ => (),
) -> @build123d.BuildSheet raise {
  rectangle_sheet(100, 60, bend_radius=2, body=b => {
    ignore(
      b.flange(
        b.edges().filter_by_axis(ax_x()).to_array(),
        length=20,
        gaps=(gap, gap),
      ),
    )
    body(b)
  })
}

///|
fn sheet_bends(sheet : @topology.Shell) -> Array[@topology.Face] raise {
  sheet.faces().filter_by_geom_type(Cylinder).to_array()
}

///|
test "bend_relief: notches reach the material past each bend end" {
  let (depth, width) = (4.0, 1.5)
  let sheet = tab_sheet().sheet_local()
  let cases : Array[(@enums.ReliefType, Double)] = [
    (Square, depth * width),
    (Obround, width * (depth - width / 2.0) + @math.PI * width * width / 8.0),
  ]
  for case in cases {
    let (relief_type, area) = case
    let result = @build123d.bend_relief(
      sheet_bends(sheet),
      relief_type~,
      depth~,
      width~,
      sheet_parameters=relief_params(),
    )
    assert_true(result.is_valid())
    assert_true(approx(sheet.area() - result.area(), 4.0 * area, places=6))
  }
}

///|
test "bend_relief: ROUND is a hole centred on the end of the fold line" {
  let radius = 1.5
  let sheet = tab_sheet().sheet_local()
  let result = @build123d.bend_relief(
    sheet_bends(sheet),
    relief_type=Round,
    radius~,
    sheet_parameters=relief_params(),
  )
  assert_true(result.is_valid())
  assert_true(
    approx(
      blank_removed(sheet, result),
      4.0 * 0.75 * @math.PI * radius * radius,
    ),
  )
  let quarter = @math.PI * radius * radius / 4.0
  assert_true(
    approx(
      sheet.area() - result.area(),
      4.0 * quarter * (2.0 + relief_scale),
      places=6,
    ),
  )
}

///|
test "bend_relief: a relief survives developing" {
  let sheet = tab_sheet().sheet_local()
  // a K-factor of zero develops each bend at the radius of the shell itself,
  // so areas on the pattern and on the shell can be compared
  let geometric = ops_params(bend_radius=2, k_factor=0)
  let p = relief_params()
  let results = [
    @build123d.bend_relief(
      sheet_bends(sheet),
      relief_type=Round,
      radius=1.5,
      sheet_parameters=p,
    ),
    @build123d.bend_relief(
      sheet_bends(sheet),
      relief_type=Square,
      depth=3.0,
      width=1.5,
      sheet_parameters=p,
    ),
    @build123d.bend_relief(
      sheet_bends(sheet),
      relief_type=Obround,
      depth=3.0,
      width=1.5,
      sheet_parameters=p,
    ),
  ]
  for result in results {
    assert_true(
      approx(
        sheet.area() - result.area(),
        @build123d.unfold_sheet(sheet, geometric).flat.area() -
        @build123d.unfold_sheet(result, geometric).flat.area(),
        places=6,
      ),
    )
  }
}

///|
test "bend_relief: sizes default to the bend and the thickness" {
  let mut before = 0.0
  let builder = tab_sheet(body=b => {
    before = b.sheet_local().area()
    ignore(b.bend_relief(sheet_bends(b.sheet_local()), relief_type=Square))
  })
  let removed = before - builder.sheet_local().area()
  assert_true(approx(removed, 4.0 * (2.0 + 1.0) * 1.0, places=6))
}

///|
test "bend_relief: ends that reach the edge of the blank are left alone" {
  let sheet = tab_sheet(gap=0).sheet_local()
  let result = @build123d.bend_relief(
    sheet_bends(sheet),
    relief_type=Square,
    sheet_parameters=relief_params(),
  )
  assert_true(approx(sheet.area(), result.area(), places=9))
}

///|
test "bend_relief: a relief on a flange around a hole" {
  let mut before = 0.0
  let builder = @build123d.BuildSheet(thickness=1, bend_radius=2, b => {
    ignore(
      b.sketch(s => {
        s.add(@build123d.Rectangle(100, 60))
        s.sub(@build123d.Rectangle(40, 20))
      }),
    )
    let hole = b.flats().sort_by(ax_z())[0].inner_wires()[0]
    ignore(
      b.flange(
        [hole.edges().sort_by(ax_x())[0]],
        length=15,
        angle=45,
        gaps=(3, 3),
      ),
    )
    before = b.sheet_local().area()
    let bend = b.bends().sort_by_key(f => f.length().unwrap_or(0.0))[0]
    ignore(b.bend_relief([bend], relief_type=Square))
  })
  let removed = before - builder.sheet_local().area()
  assert_true(approx(removed, 2.0 * (2.0 + 1.0) * 1.0, places=6))
  assert_true(builder.sheet_local().is_valid())
}

///|
test "bend_relief: overlapping reliefs are a corner" {
  ignore(
    rectangle_sheet(100, 60, bend_radius=2, body=b => {
      ignore(b.flange(b.edges().to_array(), length=20, gaps=(2, 2)))
      assert_true(
        has_message(
          () => {
            ignore(
              b.bend_relief(sheet_bends(b.sheet_local()), relief_type=Square),
            )
          },
          "separates part of the face",
        ),
      )
    }),
  )
}

///|
test "bend_relief: a relief wider than the material takes the corner off" {
  let sheet = tab_sheet(gap=2).sheet_local()
  let result = @build123d.bend_relief(
    sheet_bends(sheet),
    relief_type=Square,
    depth=3,
    width=5,
    sheet_parameters=relief_params(),
  )
  assert_true(result.is_valid())
  // four bend ends, each notch clipped to the 2 wide gap
  assert_true(approx(sheet.area() - result.area(), 4.0 * 3.0 * 2.0, places=6))
  assert_eq(result.faces().length(), sheet.faces().length())
}

///|
test "bend_relief: input validation" {
  let sheet = tab_sheet().sheet_local()
  let bends = sheet_bends(sheet)
  let p = relief_params()
  assert_eq(
    sheet_message(() => ignore(@build123d.bend_relief([], sheet_parameters=p))),
    "ValueError: bend_relief requires at least one bend face",
  )
  assert_eq(
    sheet_message(() => {
      ignore(
        @build123d.bend_relief(
          [sheet.flats()[0]],
          relief_type=Square,
          depth=3,
          width=1,
          sheet_parameters=p,
        ),
      )
    }),
    "ValueError: bend_relief takes only cylindrical bend faces",
  )
  assert_eq(
    sheet_message(() => {
      ignore(
        @build123d.bend_relief(
          bends,
          relief_type=ConstantWidth,
          depth=3,
          sheet_parameters=p,
        ),
      )
    }),
    "ValueError: ReliefType.CONSTANT_WIDTH is only defined where two flanges meet - use corner_relief",
  )
  assert_eq(
    sheet_message(() => {
      ignore(
        @build123d.bend_relief(
          bends,
          relief_type=Square,
          radius=2.0,
          sheet_parameters=p,
        ),
      )
    }),
    "ValueError: ReliefType.SQUARE does not accept radius - it takes depth, width",
  )
  assert_eq(
    sheet_message(() => {
      ignore(
        @build123d.bend_relief(
          bends,
          relief_type=Square,
          depth=3,
          width=-1,
          sheet_parameters=p,
        ),
      )
    }),
    "ValueError: width must be positive",
  )
  assert_eq(
    sheet_message(() => {
      ignore(
        @build123d.bend_relief(
          bends,
          relief_type=Obround,
          depth=1,
          width=4,
          sheet_parameters=p,
        ),
      )
    }),
    "ValueError: depth must exceed half the width",
  )
  assert_eq(
    sheet_message(() => {
      ignore(@build123d.bend_relief(bends, relief_type=Square))
    }),
    "ValueError: sheet_parameters is required in Algebra mode",
  )
}

///|
test "bend_relief: a relief at every bend position" {
  let tan45 = @math.tan(@math.PI / 4.0)
  let expected : Array[(@enums.BendPosition, Double)] = [
    (BendOutside, 0.0),
    (MaterialInside, 2.0 * tan45),
    (MaterialOutside, 3.0 * tan45),
    (Center, 2.5 * @math.PI / 2.0 / 2.0),
  ]
  for item in expected {
    let (position, setback) = item
    let mut before = 0.0
    let mut after = 0.0
    let builder = rectangle_sheet(60, 40, bend_radius=2, body=b => {
      ignore(
        b.flange(
          [b.rims().sort_by(ax_y())[-1]],
          length=15,
          position~,
          gaps=(10, 10),
        ),
      )
      before = b.unfold().flat.area()
      ignore(
        b.bend_relief([b.bends()[0]], relief_type=Square, depth=3, width=2),
      )
      after = b.unfold().flat.area()
    })
    assert_true(builder.sheet().is_valid())
    // two notches, each width wide and depth plus the setback deep
    assert_true(approx(before - after, 2.0 * 2.0 * (3.0 + setback), places=3))
  }
}

// ---------------------------------------------------------------------------
// generic operations on a sheet (TestGenericOperations)

///|
/// The top corners of every wall of a sheet (build123d
/// `faces().sort_by(Axis.Y).vertices().group_by(Axis.Z)[-1]`).
fn top_corners(
  faces : @topology.ShapeList[@topology.Face],
) -> Array[@topology.Vertex] raise {
  last_group(faces.vertices().group_by(axis=ax_z())).to_array()
}

///|
test "sheet chamfer and fillet: flange vertices in a builder" {
  for fillet in [false, true] {
    let bs = rectangle_sheet(100, 60, bend_radius=2, body=b => {
      ignore(b.flange(b.edges().to_array(), length=20, gaps=(3.1, 3.1)))
      let area_before = b.sheet_local().area()
      let vertices = top_corners(b.faces().sort_by(ax_y()))
      let result = if fillet {
        b.fillet(vertices, 5)
      } else {
        b.chamfer(vertices, 10)
      }
      assert_true(result.area() < area_before)
      assert_true(b.sheet_local().area() < area_before)
      assert_true(b.sheet_local().is_valid())
    })
    assert_true(materialize(bs).is_valid())
  }
}

///|
/// A 100 x 60 plate flanged all round in algebra mode.
fn algebra_tray() -> @topology.Shell raise {
  @build123d.flange(
    @topology.Shell::from_face(@build123d.Rectangle(100, 60).face())
    .edges()
    .to_array(),
    length=20,
    radius=2,
    gaps=(3.1, 3.1),
    sheet_parameters=ops_params(),
  )
}

///|
test "sheet chamfer and fillet: algebra mode preserves the shell" {
  for fillet in [false, true] {
    let sheet = algebra_tray()
    let vertices = top_corners(
      @topology.ShapeList::new([sheet.faces().sort_by(ax_y())[-1]]),
    )
    let result = if fillet {
      @build123d.fillet_sheet(vertices, 5)
    } else {
      @build123d.chamfer_sheet(vertices, 5)
    }
    assert_true(result.is_valid())
    assert_true(result.area() < sheet.area())
  }
}

///|
test "sheet chamfer then miter in algebra mode" {
  let sheet = algebra_tray()
  let sheet = @build123d.chamfer_sheet(
    top_corners(@topology.ShapeList::new([sheet.faces().sort_by(ax_y())[-1]])),
    10,
  )
  let result = @build123d.miter(
    top_corners(@topology.ShapeList::new([sheet.faces().sort_by(ax_y())[0]])),
    angle=20,
  )
  assert_true(result.is_valid())
}

///|
test "sheet chamfer and fillet refuse shared vertices" {
  for fillet in [false, true] {
    ignore(
      rectangle_sheet(20, 10, bend_radius=2, body=b => {
        ignore(b.flange(right_edge(b.sheet_local()), length=5))
        let bend_vertex = b.faces().filter_by_geom_type(Cylinder)[0].vertices()[0]
        let op = () => {
          ignore(
            if fillet {
              b.fillet([bend_vertex], 1)
            } else {
              b.chamfer([bend_vertex], 1)
            },
          )
        }
        assert_true(has_message(op, "free boundary"))
      }),
    )
  }
}

///|
test "sheet mirror preserves the sheet normal" {
  let half = @topology.Face::make_rect(10, 10).translate(p3(5, 0, 0))
  let bs = @build123d.BuildSheet(thickness=1, b => {
    b.add(half)
    let result = b.mirror(faces=[half], about=@geometry.Plane::yz())
    assert_true(approx(result.area(), 200))
    assert_eq(result.faces().length(), 1)
    assert_true(result.faces()[0].normal_at().z > 0.0)
  })
  assert_true(approx(materialize(bs).volume(), 200))
}

///|
test "sheet split" {
  let cases : Array[(@enums.Keep, Double, Double)] = [
    (Top, 0, 10),
    (Bottom, -10, 0),
  ]
  for case in cases {
    let (keep, low, high) = case
    let bs = rectangle_sheet(20, 10, body=b => {
      let result = b.split(bisect_by=ByPlane(@geometry.Plane::yz()), keep~)
      assert_true(approx(result.area(), 100))
      assert_true(approx(result.bounding_box().min.x, low))
      assert_true(approx(result.bounding_box().max.x, high))
    })
    assert_true(approx(materialize(bs).volume(), 100))
  }
}

///|
test "sheet split: validation and a private split in two" {
  ignore(
    rectangle_sheet(20, 10, body=b => {
      let face = b.faces()[0]
      let yz = @topology.SplitTool::ByPlane(@geometry.Plane::yz())
      assert_true(
        has_message(
          () => ignore(b.split(faces=[face], bisect_by=yz, mode=Add)),
          "Mode.REPLACE or Mode.PRIVATE",
        ),
      )
      assert_true(
        has_message(
          () => {
            ignore(
              b.split(faces=[@topology.Face::make_rect(5, 5)], bisect_by=yz),
            )
          },
          "current sheet",
        ),
      )
      let private_result = b.split(
        faces=[face],
        bisect_by=yz,
        keep=Both,
        mode=Private,
      )
      assert_eq(private_result.faces().length(), 2)
      assert_true(approx(private_result.area(), face.area()))
      assert_true(approx(b.sheet_local().area(), face.area()))
      assert_eq(b.sheet_local().faces().length(), 1)
    }),
  )
}
