///|
/// Python's `(arc_size + 360) % 360` is a floored modulo: an arc_size below
/// -360 wraps to the same arc as arc_size + 360.
test "CenterArc below -360 degrees wraps like build123d" {
  let cw = @build123d.CenterArc((0.0, 0.0), 1, 0, -90)
  let wrapped = @build123d.CenterArc((0.0, 0.0), 1, 0, -450)
  assert_true(close(wrapped.length(), cw.length()))
  assert_true(at(wrapped.start_point(), 1, 0, 0))
  assert_true(at(wrapped.end_point(), 0, -1, 0))
  assert_true(at(wrapped.position_at(0.5), 0.5.sqrt(), -0.5.sqrt(), 0))
}

///|
/// build123d zips tangents with tangent_scalars; a short list mustn't abort.
test "Spline with fewer tangent_scalars than tangents raises, not aborts" {
  let r = try {
    @build123d.Spline(
      [(0.0, 0.0), (1.0, 1.0), (2.0, 0.0)],
      tangents=[v3(1, 0, 0), v3(1, 0, 0)],
      tangent_scalars=[1.0],
    )
    |> ignore
    "ok"
  } catch {
    _ => "raised"
  }
  inspect(r, content="raised")
}

///|
/// build123d checks that both joints are bound before relative_to records
/// the position it was asked for.
test "attaching a free joint leaves its position untouched" {
  let free = @build123d.LinearJoint(label="free", linear_range=(0, 10))
  let other = @build123d.RigidJoint(
    label="r",
    to_part=@build123d.Box(1, 1, 1),
  )
  inspect(
    raised(() => free.attach(other, position=5)),
    content="ValueError: A free joint cannot be connected; bind it to a part first",
  )
  assert_true(free.position is None)
  let free_joint = @build123d.LinearJoint(label="free2", linear_range=(0, 10))
  inspect(
    raised(() => free_joint.as_joint().attach(other, position=5)),
    content="ValueError: A free joint cannot be connected; bind it to a part first",
  )
  assert_true(free_joint.position is None)
}
