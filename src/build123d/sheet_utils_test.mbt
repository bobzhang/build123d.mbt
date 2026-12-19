// Ported from build123d tests/test_sheet_utils.py: the bend calculations
// every sheet operation shares, and the face map of a flat pattern.

///|
test "neutral_radius: a non-positive neutral radius is refused" {
  // an OUTSIDE reference face of radius 1 on a 2 thick sheet puts the inside
  // of the bend at radius -1
  let parameters = @build123d.SheetMetalParameters(
    thickness=2,
    k_factor=0.25,
    sheet_surface=Outside,
  )
  assert_true(
    has_message(
      () => ignore(@build123d.neutral_radius(1, parameters, true)),
      "non-positive neutral radius",
    ),
  )
}

///|
test "surface_offset is measured from the inside of the bend" {
  let expected : Array[(@enums.SheetSurface, Double, Double)] = [
    (Inside, 0, 3),
    (Outside, 3, 0),
    (Mid, 1.5, 1.5),
    (Neutral, 0.99, 2.01),
  ]
  for item in expected {
    let (surface, up, down) = item
    let parameters = @build123d.SheetMetalParameters(
      thickness=3,
      k_factor=0.33,
      sheet_surface=surface,
    )
    assert_true(
      approx(@build123d.surface_offset(parameters, true), up, places=9),
    )
    assert_true(
      approx(@build123d.surface_offset(parameters, false), down, places=9),
    )
  }
}

///|
test "neutral_radius is the same for both bend directions" {
  for surface in [@enums.SheetSurface::Inside, Outside, Mid, Neutral] {
    let parameters = @build123d.SheetMetalParameters(
      thickness=3,
      k_factor=0.33,
      sheet_surface=surface,
    )
    for positive in [true, false] {
      let shell_radius = @build123d.reference_radius(
        2,
        parameters,
        if positive {
          90
        } else {
          -90
        },
      )
      assert_true(
        approx(
          @build123d.neutral_radius(shell_radius, parameters, positive),
          2.99,
          places=9,
        ),
      )
    }
  }
}

///|
test "bend_allowance is the neutral arc" {
  let parameters = @build123d.SheetMetalParameters(
    thickness=3,
    k_factor=0.33,
    sheet_surface=Outside,
  )
  assert_true(
    approx(
      @build123d.bend_allowance(2, 90, parameters),
      2.99 * @math.PI / 2.0,
      places=9,
    ),
  )
  assert_true(
    approx(
      @build123d.bend_allowance(2, -90, parameters),
      2.99 * @math.PI / 2.0,
      places=9,
    ),
  )
}

///|
test "material_offsets: where the material lies about the reference" {
  let offsets = (surface : @enums.SheetSurface) => {
    @build123d.material_offsets(
      @build123d.SheetMetalParameters(
        thickness=2,
        k_factor=0.25,
        sheet_surface=surface,
      ),
    )
  }
  assert_eq(offsets(Inside), (0.0, -2.0))
  assert_eq(offsets(Outside), (2.0, 0.0))
  assert_eq(offsets(Mid), (1.0, -1.0))
  // the neutral fibre is k * t above the inside face
  assert_eq(offsets(Neutral), (0.5, -1.5))
}

///|
test "FaceMap: lookup by face, wherever the face is" {
  let map : @build123d.FaceMap[Int32] = @build123d.FaceMap::new()
  let a = @topology.Face::make_rect(1, 1)
  let b = @topology.Face::make_rect(2, 2)
  map.set(a, 1)
  map.set(b, 2)
  assert_eq(map.length(), 2)
  assert_eq(map.at(a), 1)
  assert_eq(map.get(b.translate(v3(5, 0, 0))), Some(2))
  map.set(a.translate(v3(0, 1, 0)), 3)
  assert_eq(map.length(), 2)
  assert_eq(map.at(a), 3)
  assert_eq(map.values(), [3, 2])
  assert_false(map.contains(@topology.Face::make_rect(1, 1)))
  assert_eq(map.get(@topology.Face::make_rect(1, 1)), None)
  assert_true(
    has_message(
      () => ignore(map.at(@topology.Face::make_rect(1, 1))),
      "not in the map",
    ),
  )
}

///|
test "unfold_sheet: faces sharing a curved edge are placed" {
  let bs = rectangle_sheet(40, 30, bend_radius=2, body=b => {
    ignore(b.flange([b.rims().sort_by(@geometry.Axis::x())[-1]], length=10))
  })
  let sheet = bs.sheet()
  let base = sheet.flats().sort_by(@geometry.Axis::z())[0]
  let arc = @topology.Solid::make_cylinder(
      8,
      5,
      plane=@geometry.Plane::xy().offset(-2),
    )
    .faces()
    .filter_by_geom_type(Cylinder)[0]
  let pieces = []
  for piece in base.split(ByFace(arc), keep=All) {
    pieces.append(piece.faces().to_array())
  }
  assert_eq(pieces.length(), 2)
  let others = sheet.faces().to_array().filter(f => !f.is_same(base))
  let split = @topology.Shell::make_sheet(pieces + others)
  assert_eq(split.faces().length(), 4)
  let flat = @build123d.unfold_sheet(split, bs.sheet_parameters()).flat
  assert_true(flat.is_valid())
  assert_eq(flat.faces().length(), 4)
  let whole = @build123d.unfold_sheet(sheet, bs.sheet_parameters()).flat
  assert_true(approx(flat.area(), whole.area(), places=6))
}
