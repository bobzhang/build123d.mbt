///|
test "public API reachable from blackbox tests" {
  let v = @geometry.Vector::new(1, 2, 3)
  inspect(
    v,
    content=(
      #|Vector: (X=1, Y=2, Z=3)
    ),
  )
  let c = @geometry.Color::new(1, 0.5, 0)
  inspect(c, content="Color: (1.0, 0.5, 0.0, 1.0) near 'DARKORANGE1'")
  inspect(
    @geometry.Color::new(1, 0, 0),
    content="Color: (1.0, 0.0, 0.0, 1.0) is 'RED'",
  )
  inspect(
    @geometry.Axis::z().repr(),
    content=(
      #|Axis((0, 0, 0), (0, 0, 1))
    ),
  )
  inspect(
    @geometry.Plane::xy().repr(),
    content=(
      #|Plane((0, 0, 0), (1, 0, 0), (0, 0, 1))
    ),
  )
  inspect(
    @geometry.Location::new(
      position=@geometry.Vector::new(1, 2, 3),
      orientation=@geometry.Vector::new(10, 20, 30),
    ).repr(),
    content=(
      #|Location((1, 2, 3), (10, 20, 30))
    ),
  )
}
