// Port of build123d tests/test_direct_api/test_bound_box.py

///|
/// unittest assertAlmostEqual(first, second, places) for Vectors:
/// round(abs(first - second), places) == 0.
fn bb_assert_vec_almost(
  a : @geometry.Vector,
  b : @geometry.Vector,
  places : Int,
) -> Unit raise {
  if a == b {
    return
  }
  let diff = (a - b).length()
  if @geometry.py_round(diff, places) != 0.0 {
    fail("\{a} != \{b} within \{places} places (diff \{diff})")
  }
}

///|
fn[T : Eq + Show] bb_assert_eq(a : T, b : T) -> Unit raise {
  if a != b {
    fail("\{a} != \{b}")
  }
}

///|
/// TestBoundBox._box: an exact axis-aligned bounding box (Bnd_Box, gap 0).
fn bb_box(
  min_corner : (Double, Double, Double),
  max_corner : (Double, Double, Double),
) -> @geometry.BoundBox {
  @geometry.BoundBox::from_extents(
    @geometry.Vector::new(min_corner.0, min_corner.1, min_corner.2),
    @geometry.Vector::new(max_corner.0, max_corner.1, max_corner.2),
  )
}

// skipped: test_constructor_errors - Python TypeErrors for argument types / TopoDS_Shape

// skipped: test_shape_constructor - needs Solid.make_box

///|
test "TestBoundBox: test_empty_shape_constructor" {
  // BoundBox(Solid()) / BoundBox(shape=Solid()) is the box of nothing;
  // Solid().bounding_box() is the same void box, whose extents are all 0.0.
  let bbox = @geometry.BoundBox::empty()
  let zero = @geometry.Vector::new(0.0, 0.0, 0.0)
  // self.assertIsNone(bbox.wrapped)
  assert_true(bbox.is_empty())
  bb_assert_eq(bbox.min, zero)
  bb_assert_eq(bbox.max, zero)
  bb_assert_eq(bbox.size, zero)
}

///|
test "TestBoundBox: test_empty_box_predicates" {
  let empty = @geometry.BoundBox::empty()
  let box = bb_box((0, 0, 0), (1, 1, 1))
  assert_true(!(empty.covers(box)))
  assert_true(!(empty.covered_by(box)))
  assert_true(!(empty.contains(box)))
  assert_true(!(empty.contains_properly(box)))
  assert_true(!(empty.within(box)))
  assert_true(!(empty.intersects(box)))
  assert_true(empty.disjoint(box))
  assert_true(!(empty.touches(box)))
  assert_true(!(empty.overlaps(box)))
}

// skipped: test_basic_bounding_box - needs Vertex/Solid bounding boxes (and deprecated find_outside_box_2d)

///|
test "TestBoundBox: test_spatial_predicates" {
  let outer = bb_box((0, 0, 0), (3, 3, 3))
  let inner = bb_box((1, 1, 1), (2, 2, 2))
  let partial = bb_box((2, 2, 2), (4, 4, 4))
  let touching = bb_box((3, 0, 0), (4, 1, 1))
  let disjoint = bb_box((4, 0, 0), (5, 1, 1))
  let boundary_face = bb_box((0, 0, 0), (3, 3, 0))
  let near = bb_box((3.0 + 0.5e-6, 0, 0), (4, 1, 1))
  assert_true(outer.covers(inner))
  assert_true(inner.covered_by(outer))
  assert_true(outer.contains(inner))
  assert_true(inner.within(outer))
  assert_true(outer.contains_properly(inner))
  assert_true(outer.contains(outer))
  assert_true(outer.within(outer))
  assert_true(!(outer.contains_properly(outer)))
  assert_true(outer.covers(boundary_face))
  assert_true(boundary_face.covered_by(outer))
  assert_true(!(outer.contains(boundary_face)))
  assert_true(!(boundary_face.within(outer)))
  assert_true(outer.intersects(partial))
  assert_true(outer.overlaps(partial))
  assert_true(!(outer.overlaps(outer)))
  assert_true(!(outer.contains(partial)))
  assert_true(!(partial.contains(outer)))
  assert_true(outer.intersects(touching))
  assert_true(outer.touches(touching))
  assert_true(!(outer.overlaps(touching)))
  assert_true(outer.disjoint(disjoint))
  assert_true(!(outer.intersects(disjoint)))
  assert_true(outer.intersects(near))
  assert_true(!(outer.overlaps(near)))
  assert_true(outer.disjoint(near, tolerance=0.0))
  let diagonal_near = bb_box((3.0 + 0.8e-6, 3.0 + 0.8e-6, 0), (4, 4, 1))
  assert_true(!(outer.intersects(diagonal_near)))
  assert_true(outer.disjoint(diagonal_near))
  // skipped: inner.is_inside(outer) - deprecated BoundBox.is_inside has no MoonBit API
}

///|
test "TestBoundBox: test_lower_dimensional_predicates" {
  let outer_rectangle = bb_box((0, 0, 0), (3, 3, 0))
  let inner_rectangle = bb_box((1, 1, 0), (2, 2, 0))
  let partial_rectangle = bb_box((2, 2, 0), (4, 4, 0))
  let touching_rectangle = bb_box((3, 0, 0), (4, 1, 0))
  let parallel_rectangle = bb_box((0, 0, 1), (3, 3, 1))
  assert_true(outer_rectangle.contains(inner_rectangle))
  assert_true(outer_rectangle.contains_properly(inner_rectangle))
  assert_true(inner_rectangle.within(outer_rectangle))
  assert_true(outer_rectangle.overlaps(partial_rectangle))
  assert_true(outer_rectangle.touches(touching_rectangle))
  assert_true(outer_rectangle.disjoint(parallel_rectangle))
  assert_true(!(outer_rectangle.overlaps(parallel_rectangle)))
  let outer_line = bb_box((0, 0, 0), (3, 0, 0))
  let inner_line = bb_box((1, 0, 0), (2, 0, 0))
  let partial_line = bb_box((2, 0, 0), (4, 0, 0))
  let touching_line = bb_box((3, 0, 0), (4, 0, 0))
  assert_true(outer_line.contains(inner_line))
  assert_true(outer_line.contains_properly(inner_line))
  assert_true(outer_line.overlaps(partial_line))
  assert_true(outer_line.touches(touching_line))
}

///|
test "TestBoundBox: test_bounding_box_repr" {
  // Solid.make_box(1, 1, 1).bounding_box() is exactly 0..1 on each axis;
  // the box is built from its extents here (no Solid in this package).
  let bb = bb_box((0, 0, 0), (1, 1, 1))
  bb_assert_eq(
    "\{bb}",
    "bbox: 0.0 <= x <= 1.0, 0.0 <= y <= 1.0, 0.0 <= z <= 1.0",
  )
}

///|
test "TestBoundBox: test_center_of_boundbox" {
  // Solid.make_box(1, 1, 1).bounding_box(), built from its extents
  bb_assert_vec_almost(
    bb_box((0, 0, 0), (1, 1, 1)).center(),
    @geometry.Vector::new(0.5, 0.5, 0.5),
    5,
  )
}

///|
test "TestBoundBox: test_combined_center_of_boundbox" {
  // pass
  ()
}

// skipped: test_clean_boundbox - needs Solid.make_sphere and meshing
