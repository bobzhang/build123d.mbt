// Ported from build123d tests/test_sheet_utils.py (the kernel side of the
// sheet: material side, unfolding, the sheet invariant) and the sheet
// selectors of tests/test_build_sheet.py.

///|
/// The message a failing call raises, or "" when it succeeds.
fn sheet_failure(f : () -> Unit raise) -> String {
  f() catch {
    e => "\{e}"
  } noraise {
    _ => ""
  }
}

///|
test "material_side reads the face, not the edge given" {
  let face = @topology.Face::make_rect(20, 10)
  let right = face.edges().sort_by(@geometry.Axis::x())[-1]
  for candidate in [
    right,
    right.reversed(),
    face.translate(v(7, 0, 0)).edges().sort_by(@geometry.Axis::x())[-1],
  ] {
    assert_true(vec_near(face.material_side(candidate), -1, 0, 0))
  }
  // a hole's edges run the other way, and the material is outside them
  let holed = @topology.Face::make_rect(20, 10).make_holes([
    @topology.Wire::make_circle(2),
  ])
  let hole_edge = holed.inner_wires()[0].edges()[0]
  let side = holed.material_side(hole_edge)
  assert_true(side.dot(hole_edge.position_at(0.5)) > 0.0)
  assert_eq(
    sheet_failure(() => {
      ignore(
        face.material_side(@topology.Edge::make_line(v(0, 0, 0), v(1, 0, 0))),
      )
    }),
    "ValueError: the edge is not an edge of the face",
  )
}

///|
test "is_partner: the same face at any location" {
  let face = @topology.Face::make_rect(2, 1)
  assert_true(@topology.is_partner(face, face.translate(v(5, 0, 0))))
  assert_true(face.is_partner(face.translate(v(0, 3, 0))))
  assert_false(face.is_partner(@topology.Face::make_rect(2, 1)))
}

///|
test "Shell::make_sheet: one face, and faces that do not connect" {
  let face = @topology.Face::make_rect(2, 1)
  let shell = @topology.Shell::make_sheet([face])
  assert_true(shell.is_valid())
  assert_eq(shell.faces().length(), 1)
  assert_true(
    sheet_failure(() => {
      ignore(
        @topology.Shell::make_sheet([face, face.translate(v(5, 0, 0))]),
      )
    }).contains("one connected shell"),
  )
  // coplanar faces merge only when asked
  let halves = [
    @topology.Face::make_rect(10, 10),
    @topology.Face::make_rect(10, 10).translate(v(10, 0, 0)),
  ]
  assert_eq(@topology.Shell::make_sheet(halves).faces().length(), 2)
  assert_eq(
    @topology.Shell::make_sheet(halves, merge_coplanar=true).faces().length(),
    1,
  )
  assert_true(
    near(@topology.Shell::make_sheet(halves, merge_coplanar=true).area(), 200),
  )
}

///|
test "unfold_shell: validation" {
  assert_true(
    sheet_failure(() => {
      ignore(@topology.unfold_shell(@topology.Shell::make_sheet([])))
    }).contains("non-empty Shell"),
  )
  let cylinder = @topology.Solid::make_cylinder(2, 3)
    .faces()
    .filter_by_geom_type(Cylinder)[0]
  assert_true(
    sheet_failure(() => {
      ignore(@topology.unfold_shell(@topology.Shell::from_face(cylinder)))
    }).contains("at least one planar face"),
  )
  // a loop of tangent faces, a stadium tube, has no place to start
  let stadium = @topology.Face::make_rect(14, 6)
    .fuse([
      @topology.Face::new(@topology.Wire::make_circle(3)).translate(v(7, 0, 0)),
      @topology.Face::new(@topology.Wire::make_circle(3)).translate(v(-7, 0, 0)),
    ])
    .clean()
    .faces()[0]
  let tube = @topology.Shell::extrude(stadium.outer_wire(), v(0, 0, 5))
  assert_true(
    sheet_failure(() => ignore(@topology.unfold_shell(tube))).contains(
      "requires a cut",
    ),
  )
  // a box is closed too, but its faces meet at 90° with no bend
  assert_true(
    sheet_failure(() => {
      ignore(
        @topology.unfold_shell(@topology.Solid::make_box(1, 1, 1).shell()),
      )
    }).contains("joins two flats at 90° with no bend"),
  )
}

///|
test "unfold_shell: a flat sheet develops in place" {
  let face = @topology.Face::make_rect(20, 10).translate(v(3, 4, 0))
  let (flat, records) = @topology.unfold_shell(@topology.Shell::from_face(face))
  assert_true(flat.is_valid())
  assert_eq(flat.faces().length(), 1)
  assert_true(near(flat.area(), 200))
  assert_eq(records.length(), 1)
  let (developed, record) = records[0]
  assert_true(near(developed.area(), 200))
  assert_false(record.is_bend)
  assert_true(record.sheet_face.is_same(face))
  assert_true(near(@topology.precise_area(flat), 200, tol=1.0e-9))
}

///|
test "fold_lines and rims of a sewn sheet" {
  let sheet = @topology.Shell::make_sheet([
    @topology.Face::make_rect(10, 10),
    @topology.Face::make_rect(10, 10).translate(v(10, 0, 0)),
  ])
  assert_eq(sheet.fold_lines().length(), 1)
  assert_true(near(sheet.fold_lines()[0].length(), 10))
  assert_eq(sheet.rims().length(), 6)
  for flat in sheet.faces() {
    assert_eq(flat.fold_lines().length(), 1)
    assert_eq(flat.rims().length(), 3)
  }
  assert_true(
    sheet_failure(() => ignore(@topology.Face::make_rect(1, 1).rims())).contains(
      "not selected from a sheet",
    ),
  )
  // the faces each side of the fold line
  let line = sheet.fold_lines()[0]
  assert_eq(
    @topology.topo_explore_connected_faces(line, parent=sheet).length(),
    2,
  )
}

///|
test "is_positive_bend and wrap_strip" {
  // a cylinder's own faces point away from its axis: a bend away from them
  let side = @topology.Solid::make_cylinder(2, 3)
    .faces()
    .filter_by_geom_type(Cylinder)[0]
  assert_false(side.is_positive_bend())
  assert_true(side.negate().is_positive_bend())
  // a strip as wide as the bend's arc rolled through 90 degrees at radius 2
  let arc = @math.PI
  let strip = @topology.Face::make_rect(arc, 10).translate(v(arc / 2.0, 0, 0))
  let bent = strip.wrap_strip(v(0, 0, 0), v(1, 0, 0), v(0, 0, 1), 90, 2, arc)
  assert_true(bent.geom_type() == Cylinder)
  assert_true(near(bent.radius().unwrap(), 2))
  assert_true(near(bent.area(), 10.0 * @math.PI, tol=1.0e-5))
  // it starts on the near line and ends a radius up and over, at (2, 0, 2)
  let box = bent.bounding_box()
  assert_true(near(box.min.x, 0, tol=1.0e-5) && near(box.max.x, 2, tol=1.0e-5))
  assert_true(near(box.min.z, 0, tol=1.0e-5) && near(box.max.z, 2, tol=1.0e-5))
}
