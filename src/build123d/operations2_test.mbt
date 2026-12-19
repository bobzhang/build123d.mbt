///|
test "draft" {
  let cube = @build123d.Box(10, 10, 10, align=Some((Center, Center, Min)))
  let sides = cube.faces().to_array().filter(f => f.normal_at().z.abs() < 0.5)
  let drafted = @build123d.draft(cube, sides, @geometry.Plane::xy(), 5)
  let top = 10.0 - 2.0 * 10.0 * @math.tan(5.0 * @math.PI / 180.0)
  let frustum = 10.0 / 3.0 * (100.0 + top * top + 10.0 * top)
  // the sides lean in by 5 degrees: a frustum
  assert_true(close(drafted.volume(), frustum, tol=1.0e-6))
  let built = @build123d.BuildPart(b => {
    b.add(@build123d.Box(10, 10, 10, align=Some((Center, Center, Min))))
    let sides = b.faces().to_array().filter(f => f.normal_at().z.abs() < 0.5)
    ignore(b.draft(sides, @geometry.Plane::xy(), 5))
  })
  assert_true(close(built.part().volume(), drafted.volume(), tol=1.0e-6))
  let sphere = @build123d.Sphere(1)
  let message = try
    @build123d.draft(
      sphere,
      sphere.faces().to_array(),
      @geometry.Plane::xy(),
      5,
    )
  catch {
    e => "\{e}"
  } noraise {
    _ => ""
  }
  inspect(
    message,
    content=(
      #|ValueError: Draft not supported on face(s) with geometry: SPHERE
    ),
  )
}

///|
test "project_workplane, scale, project" {
  let plane = @build123d.project_workplane(
    (0.0, 0.0, 0.0),
    (1.0, 1.0, 0.0),
    (0.0, 0.0, 1.0),
    5,
  )
  assert_true(at(plane.origin, 0, 0, 5))
  assert_true(at(plane.x_dir, 1.0 / 2.0.sqrt(), 1.0 / 2.0.sqrt(), 0))
  let doubled = @build123d.scale([@build123d.Box(1, 1, 1)], 2).part()
  assert_true(close(doubled.volume(), 8.0))
  let line = @build123d.Line((0.0, 0.0, 5.0), (3.0, 4.0, 5.0))
  let shadow = @build123d.project([line], @geometry.Plane::xy()).curve()
  assert_true(close(shadow.length(), 5.0, tol=1.0e-6))
  assert_true(close(shadow.bounding_box().max.z, 0.0, tol=1.0e-6))
  let pts = @build123d.project_points([(1.0, 2.0, 7.0)], @geometry.Plane::xy())
  assert_true(at(pts[0], 1, 2, 0))
}

///|
test "full_round" {
  let pi = @math.PI
  let r = @build123d.Rectangle(4, 2)
  let right = r.edges().sort_by(@geometry.Axis::x())[-1]
  let rounded = @build123d.full_round(r, right)
  // a semicircle of radius 1 replaces the last square of the end
  assert_true(close(rounded.area(), 6.0 + pi / 2.0, tol=1.0e-4))
  assert_true(close(rounded.bounding_box().max.x, 2.0, tol=1.0e-4))
  let hollow = @build123d.full_round(r, right, invert=true)
  assert_true(close(hollow.area(), 6.0 - pi / 2.0, tol=1.0e-4))
}
