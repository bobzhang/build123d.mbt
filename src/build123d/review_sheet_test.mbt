// Tests for review findings on the sheet-metal operations.

///|
test "review: unfold face map faces follow the alignment" {
  let bs = rectangle_sheet(40, 30, bend_radius=2, k_factor=0.4, body=b => {
    ignore(
      b.flange([b.rims().sort_by(@geometry.Axis::x())[-1]], length=10, angle=90),
    )
  })
  let output = bs.unfold(align=[Min])
  let flat_faces = output.flat.faces().to_array()
  let keys = output.face_map.faces()
  assert_eq(keys.length(), flat_faces.length())
  // the map's faces sit where the aligned pattern's faces are, not where
  // the pattern was before it was aligned
  for key in keys {
    assert_true(
      flat_faces
      .iter()
      .any(f => {
        f.is_partner(key) && (f.center() - key.center()).length() < 1.0e-6
      }),
    )
    assert_true(output.face_map.contains(key))
  }
}
