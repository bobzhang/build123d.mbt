// Port of build123d tests/test_direct_api/test_vector_like.py

///|
/// unittest's assertAlmostEqual for Vectors: equal (5-digit key) passes,
/// otherwise round(abs(a - b), places) == 0.
fn vlt_almost_vec(
  a : @geometry.Vector,
  b : @geometry.Vector,
  places~ : Int32 = 7,
) -> Unit raise {
  if a == b {
    return
  }
  let d = (a - b).length()
  if @geometry.py_round(d, places) != 0.0 {
    fail("\{a.repr()} != \{b.repr()} within \{places} places (diff \{d})")
  }
}

// skipped VectorLike: test_axis_from_vertex: needs Vertex

///|
test "VectorLike: test_axis_from_vector" {
  let axis = @geometry.Axis::new(
    @geometry.Vector::new(1, 2, 3),
    @geometry.Vector::new(0, 0, 1),
  )
  vlt_almost_vec(axis.position, @geometry.Vector::new(1, 2, 3), places=5)
  vlt_almost_vec(axis.direction, @geometry.Vector::new(0, 0, 1), places=5)
}

///|
test "VectorLike: test_axis_from_tuple" {
  let axis = @geometry.Axis::new(
    @geometry.Vector::from_array([1, 2, 3]),
    @geometry.Vector::from_array([0, 0, 1]),
  )
  vlt_almost_vec(axis.position, @geometry.Vector::new(1, 2, 3), places=5)
  vlt_almost_vec(axis.direction, @geometry.Vector::new(0, 0, 1), places=5)
}
