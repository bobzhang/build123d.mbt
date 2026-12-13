// Review fixes in two_d.mbt (second reviewer pass).

///|
test "review: make_bezier_surface refuses ragged weights" {
  let points = [
    [v(0, 0, 0), v(1, 0, 0), v(2, 0, 0)],
    [v(0, 1, 0), v(1, 1, 1), v(2, 1, 0)],
    [v(0, 2, 0), v(1, 2, 0), v(2, 2, 0)],
  ]
  inspect(
    failure(() => {
      @topology.Face::make_bezier_surface(points, weights=[
        [1, 1, 1],
        [1],
        [1, 1, 1],
      ])
    }),
    content="A weight must be provided for each control point",
  )
  // the right count in all, in rows of the wrong lengths
  inspect(
    failure(() => {
      @topology.Face::make_bezier_surface(points, weights=[
        [1, 1, 1],
        [1, 1],
        [1, 1, 1, 1],
      ])
    }),
    content="A weight must be provided for each control point",
  )
  let rational = @topology.Face::make_bezier_surface(points, weights=[
    [1, 1, 1],
    [1, 2, 1],
    [1, 1, 1],
  ])
  assert_true(rational.is_valid())
}
