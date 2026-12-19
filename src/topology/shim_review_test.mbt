// Regression tests for defects a review of the C++ shim found: crashes on
// degenerate input, buffers overrun, locations applied twice and tolerances
// that misjudge small values.

///|
test "shim: read_file refuses a directory" {
  let dir = @topology.make_temp_dir()
  assert_true(failure(() => @topology.read_file(dir)) != "")
}

///|
test "shim: shape_from_mesh with no triangles raises instead of crashing" {
  assert_true(failure(() => @topology.io_shape_from_mesh([], [])) != "")
  // every triangle degenerate: nothing is sewn either
  assert_true(
    failure(() => {
      @topology.io_shape_from_mesh([v(0, 0, 0), v(1, 0, 0), v(2, 0, 0)], [
        (0, 1, 2),
      ])
    }) !=
    "",
  )
}

///|
test "shim: affine_transform keeps a tiny non-uniform scale" {
  let box = @topology.Solid::make_box(10, 10, 10)
  let s = 1.0e-7
  let scaled = @topology.io_affine_transform(box, [
    s,
    0,
    0,
    0,
    0,
    2.0 * s,
    0,
    0,
    0,
    0,
    3.0 * s,
    0,
  ])
  // the box grows by the shape's tolerance on every side: compare steps
  let size = scaled.bounding_box().size
  assert_true(near(size.y - size.x, 1.0e-6, tol=1.0e-9))
  assert_true(near(size.z - size.y, 1.0e-6, tol=1.0e-9))
}

///|
test "shim: transform_shape takes a small uniform scale" {
  let box = @topology.Solid::make_box(10, 10, 10)
  let s = 1.0e-5
  let m = @geometry.Matrix::from_rows([
    [s, 0, 0, 0],
    [0, s, 0, 0],
    [0, 0, s, 0],
    [0, 0, 0, 1],
  ])
  let scaled = box.transform_shape(m)
  assert_true(near(scaled.bounding_box().size.x, 1.0e-4, tol=1.0e-10))
}

///|
test "shim: offset_2d of a moved one-edge face stays where the face is" {
  let circle = @topology.Edge::make_circle(2.0)
  let face = @topology.Face::new(@topology.Wire::new([circle])).moved(
    @geometry.Location::new(position=v(10, 0, 0)),
  )
  let grown = face.offset_2d(1.0)
  assert_eq(grown.length(), 1)
  assert_true(vec_near(grown[0].center(), 10, 0, 0))
  assert_true(near(grown[0].area(), 9.0 * pi))
  let shrunk = face.offset_2d(-1.0)
  assert_true(vec_near(shrunk[0].center(), 10, 0, 0))
  assert_true(near(shrunk[0].area(), pi))
}

///|
test "shim: zero pitch and zero twist raise instead of building NaN geometry" {
  assert_true(
    failure(() => @topology.Edge::make_helix(0.0, 10.0, 1.0)) ==
    "float division by zero",
  )
  let square = @topology.Wire::make_rect(2.0, 2.0)
  assert_true(
    failure(() => {
      @topology.Solid::extrude_linear_with_rotation(
        square,
        v(0, 0, 0),
        v(0, 0, 5),
        0.0,
      )
    }) ==
    "float division by zero",
  )
}

///|
test "shim: a Bezier surface with a short row of weights is refused" {
  let points = [[v(0, 0, 0), v(1, 0, 0)], [v(0, 1, 0), v(1, 1, 1)]]
  assert_true(
    failure(() => {
      @topology.Face::make_bezier_surface(points, weights=[[1.0, 1.0], [1.0]])
    }) ==
    "A weight must be provided for each control point",
  )
}
