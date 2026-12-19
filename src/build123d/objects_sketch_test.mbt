///|
test "sketch objects" {
  let pi = @math.PI
  assert_true(close(@build123d.Circle(2).area(), 4.0 * pi))
  assert_true(close(@build123d.Circle(2, arc_size=90).area(), pi))
  assert_true(close(@build123d.Ellipse(3, 2).area(), 6.0 * pi))
  let r = @build123d.Rectangle(4, 3)
  assert_true(close(r.area(), 12.0))
  assert_true(at(r.bounding_box().min, -2, -1.5, 0))
  let corner = @build123d.Rectangle(4, 3, align=Some((Min, Min)))
  assert_true(at(corner.bounding_box().min, 0, 0, 0))
  let turned = @build123d.Rectangle(4, 2, rotation=90)
  assert_true(close(turned.bounding_box().size.y, 4.0))
  let tri = @build123d.Polygon([(0.0, 0.0), (1.0, 0.0), (0.0, 1.0)])
  assert_true(close(tri.area(), 0.5))
  assert_true(at(tri.bounding_box().min, 0, 0, 0))
  let hex = @build123d.RegularPolygon(1, 6)
  assert_true(close(hex.area(), 3.0 * 3.0.sqrt() / 2.0))
  let hex_minor = @build123d.RegularPolygon(1, 6, major_radius=false)
  assert_true(close(hex_minor.area(), 2.0 * 3.0.sqrt()))
  assert_true(close(hex_minor.bounding_box().size.y, 2.0))
  let trap = @build123d.Trapezoid(10, 2, 45)
  assert_true(close(trap.area(), 16.0))
  let rounded = @build123d.RectangleRounded(4, 2, 0.5)
  assert_true(close(rounded.area(), 8.0 - (4.0 - pi) * 0.25))
  let t345 = @build123d.Triangle(a=3, b=4, c=5)
  assert_true(close(t345.area(), 6.0))
  let equilateral = @build123d.Triangle(c=1, a_angle=60, b_angle=60)
  assert_true(close(equilateral.area(), 3.0.sqrt() / 4.0))
  let sas = @build123d.Triangle(a=3, b=4, c_angle=90)
  assert_true(close(sas.area(), 6.0))
  assert_true(close(@build123d.Superellipse(2, 2, order=2).area(), pi))
  // |x|^4 + |y|^4 <= 1 has area 4 G(5/4)^2 / G(3/2) = 3.7081
  assert_true(close(@build123d.Superellipse(2, 2).area(), 3.7081, tol=1.0e-2))
}

///|
test "sketch objects refuse what build123d refuses" {
  let message = fn(f : () -> Unit raise) {
    try f() catch {
      e => "\{e}"
    } noraise {
      _ => ""
    }
  }
  inspect(
    message(() => ignore(@build123d.RegularPolygon(1, 2))),
    content=(
      #|ValueError: RegularPolygon must have at least three sides, not 2
    ),
  )
  inspect(
    message(() => ignore(@build123d.Triangle(a=1, b=1))),
    content=(
      #|ValueError: One length and two other values must be provided
    ),
  )
  inspect(
    message(() => ignore(@build123d.Trapezoid(1, 2, 30))),
    content=(
      #|ValueError: Trapezoid top invalid - change angles
    ),
  )
}

///|
test "sketch booleans" {
  let pi = @math.PI
  let plate = @build123d.Rectangle(4, 4).sub(@build123d.Circle(1))
  assert_true(close(plate.area(), 16.0 - pi))
  let s = @build123d.Rectangle(4, 4).sketch() -
    @build123d.Circle(1).at(@build123d.Pos(x=2)).sketch()
  assert_true(close(s.area(), 16.0 - pi / 2.0))
  assert_eq(s.faces().length(), 1)
}
