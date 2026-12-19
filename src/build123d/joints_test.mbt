// build123d tests/test_joints.py, with its expected values.

///|
fn jv(x : Double, y : Double, z : Double) -> @geometry.Vector {
  @geometry.Vector::new(x, y, z)
}

///|
/// assertVectorAlmostEquals(v, (x, y, z), places)
fn vec_almost(
  v : @geometry.Vector,
  x : Double,
  y : Double,
  z : Double,
  places~ : Int32 = 5,
) -> Unit raise {
  let tol = 0.5 * @math.pow(10.0, -places.to_double())
  if (v.x - x).abs() > tol || (v.y - y).abs() > tol || (v.z - z).abs() > tol {
    fail("\{v.repr()} != (\{x}, \{y}, \{z})")
  }
}

///|
fn loc(
  x : Double,
  y : Double,
  z : Double,
  rx~ : Double = 0,
  ry~ : Double = 0,
  rz~ : Double = 0,
) -> @geometry.Location {
  @geometry.Location::new(position=jv(x, y, z), orientation=jv(rx, ry, rz))
}

///|
fn ax(
  px : Double,
  py : Double,
  pz : Double,
  dx : Double,
  dy : Double,
  dz : Double,
) -> @geometry.Axis raise {
  @geometry.Axis::new(jv(px, py, pz), jv(dx, dy, dz))
}

///|
/// The error `f` raises as text, or "" when it succeeds.
fn raised(f : () -> Unit raise) -> String {
  try f() catch {
    e => e.to_string()
  } noraise {
    _ => ""
  }
}

///|
fn solid_box(x : Double, y : Double, z : Double) -> @topology.Solid raise {
  @topology.Solid::make_box(x, y, z)
}

// ---------------------------------------------------------------------------
// TestRigidJoint

///|
test "rigid joint" {
  let base = solid_box(1, 1, 1)
  let j1 = @build123d.RigidJoint(
    label="top",
    to_part=base,
    joint_location=loc(0.5, 0.5, 1),
  )
  let fixed_top = solid_box(1, 1, 1)
  let j2 = @build123d.RigidJoint(
    label="bottom",
    to_part=fixed_top,
    joint_location=loc(0.5, 0.5, 0),
  )
  j1.attach(j2)
  let bbox = fixed_top.bounding_box()
  vec_almost(bbox.min, 0, 0, 1)
  vec_almost(bbox.max, 1, 1, 2)
  vec_almost(j2.symbol().location().position(), 0.5, 0.5, 1, places=6)
  vec_almost(j2.symbol().location().orientation(), 0, 0, 0, places=6)
  assert_true(j1.connected_to is Some(Rigid(j)) && physical_equal(j, j2))
}

///|
#warnings("-deprecated")
test "connect_to is the deprecated attach" {
  let base = solid_box(1, 1, 1)
  let j1 = @build123d.RigidJoint(
    label="top",
    to_part=base,
    joint_location=loc(0.5, 0.5, 1),
  )
  let other = solid_box(1, 1, 1)
  let j2 = @build123d.RigidJoint(
    label="bottom",
    to_part=other,
    joint_location=loc(0.5, 0.5, 0),
  )
  j1.connect_to(j2)
  vec_almost(other.bounding_box().min, 0, 0, 1)
  assert_true(j1.connected_to == Some(j2.as_joint()))
}

///|
test "a joint with no part is free" {
  assert_true(@build123d.RigidJoint(label="test").parent is None)
  assert_true(@build123d.RevoluteJoint(label="test").parent is None)
  assert_true(@build123d.LinearJoint(label="test").parent is None)
  assert_true(@build123d.CylindricalJoint(label="test").parent is None)
  assert_true(@build123d.BallJoint(label="test").parent is None)
  inspect(
    raised(() => @build123d.RigidJoint(to_part=solid_box(1, 1, 1)) |> ignore),
    content="ValueError: A joint bound to a part needs a label",
  )
}

// ---------------------------------------------------------------------------
// TestRevoluteJoint

///|
test "revolute joint with angle reference" {
  let revolute_base = @topology.Solid::make_cylinder(1, 1)
  let j1 = @build123d.RevoluteJoint(
    label="top",
    to_part=revolute_base,
    axis=ax(0, 0, 1, 0, 0, 1),
    angle_reference=jv(1, 0, 0),
    angular_range=(0, 180),
  )
  let fixed_top = solid_box(1, 0.5, 1)
  let j2 = @build123d.RigidJoint(
    label="bottom",
    to_part=fixed_top,
    joint_location=loc(0.5, 0.25, 0),
  )
  j1.attach(j2, angle=90)
  let bbox = fixed_top.bounding_box()
  vec_almost(bbox.min, -0.25, -0.5, 1)
  vec_almost(bbox.max, 0.25, 0.5, 2)
  vec_almost(j2.symbol().location().position(), 0, 0, 1, places=6)
  vec_almost(j2.symbol().location().orientation(), 0, 0, 90, places=6)
  assert_eq(j1.symbol().edges().length(), 3)
  assert_eq(j1.angle, Some(90.0))
}

///|
test "revolute joint uses angle reference when connecting to rigid" {
  let p1 = @build123d.Box(1, 1, 1)
  let j1 = @build123d.RevoluteJoint(
    label="j1",
    to_part=p1,
    axis=@geometry.Axis::z(),
    angle_reference=jv(1, 1, 0),
  )
  let p2 = @build123d.Box(0.2, 0.2, 2)
  let j2 = @build123d.RigidJoint(
    label="j2",
    to_part=p2,
    joint_location=@geometry.Location::identity(),
  )
  j1.attach(j2, angle=22.5)
  vec_almost(p2.location().orientation(), 0, 0, 67.5, places=6)
}

///|
test "revolute joint absolute locations" {
  let b1 = @build123d.Box(10, 10, 1)
  let b2 = @build123d.Box(5, 5, 1)
  let j1 = @build123d.RigidJoint(
    label="j1",
    to_part=b1,
    joint_location=loc(-4, -4, 0.5),
  )
  let j2 = @build123d.RevoluteJoint(
    label="j2",
    to_part=b2,
    axis=ax(2.5, 2.5, 0, 0, -1, 0),
  )
  j1.attach(j2, angle=0)
  let p = j2.location().position()
  vec_almost(j1.location().position(), p.x, p.y, p.z)
  let o = j2.location().orientation()
  vec_almost(j1.location().orientation(), o.x, o.y, o.z)
}

///|
test "linear joint carrying a revolute joint" {
  let base = @build123d.Box(10, 10, 2)
  let arm = @build123d.Box(2, 1, 2, align=Some((Center, Center, Min)))
  let top_edges = base
    .edges()
    .filter_by_axis(@geometry.Axis::x(), tolerance=30)
    .sort_by(@geometry.Axis::z())
    .to_array()
  let n = top_edges.length()
  let e0 = top_edges[n - 2]
  let e1 = top_edges[n - 1]
  let mid = @topology.Edge::make_mid_way(e0, e1, middle=0.33)
  let linear_axis = @geometry.Axis::from_points(
    mid.position_at(0.0),
    mid.position_at(1.0),
  )
  let j1 = @build123d.LinearJoint(
    label="slot",
    to_part=base,
    axis=linear_axis,
    linear_range=(0, e0.length()),
  )
  let j2 = @build123d.RevoluteJoint(
    label="pin",
    to_part=arm,
    axis=@geometry.Axis::z(),
    angular_range=(0, 360),
  )
  j1.attach(j2, position=6, angle=60)
  let target = linear_axis.position + linear_axis.direction.multiply(6)
  vec_almost(j2.location().position(), target.x, target.y, target.z)
  vec_almost(j2.location().orientation(), 0, 0, 60)
  assert_eq(j1.position, Some(6.0))
  assert_eq(j1.angle, Some(60.0))
}

///|
test "revolute joint about a non-z axis" {
  let base_part = @build123d.Box(6, 4, 2)
  let rotating_part = @build123d.Cone(2, 1, 2)
  let j1 = @build123d.RevoluteJoint(
    label="j1",
    to_part=base_part,
    axis=ax(3, 0, 1, 0, -1, 0),
  )
  let j2 = @build123d.RigidJoint(
    label="j2",
    to_part=rotating_part,
    joint_location=loc(-2, 0, -1, rx=90, rz=-90),
  )
  j1.attach(j2, angle=30)
  vec_almost(base_part.location().position(), 0, 0, 0)
  vec_almost(base_part.location().orientation(), 0, 0, 0)
  vec_almost(rotating_part.location().position(), 4.23, 0, 2.87, places=2)
  vec_almost(rotating_part.location().orientation(), 0, -30, 0)
  vec_almost(j1.location().position(), 3, 0, 1)
  vec_almost(j1.location().orientation(), 90, 0, -90)
  vec_almost(j2.location().position(), 3, 0, 1)
  vec_almost(j2.location().orientation(), 90, 0, -60)
}

///|
test "revolute joint without angle reference" {
  let j1 = @build123d.RevoluteJoint(
    label="top",
    to_part=@topology.Solid::make_cylinder(1, 1),
    axis=ax(0, 0, 1, 0, 0, 1),
  )
  vec_almost(j1.angle_reference, 1, 0, 0)
}

///|
test "revolute joint errors" {
  // angle_reference must be normal to the axis
  inspect(
    raised(() => {
      @build123d.RevoluteJoint(
        label="top",
        to_part=@topology.Solid::make_cylinder(1, 1),
        axis=ax(0, 0, 1, 0, 0, 1),
        angle_reference=jv(1, 0, 1),
      )
      |> ignore
    }),
    content="ValueError: angle_reference must be normal to axis",
  )
  // the angle must be within bounds
  let j1 = @build123d.RevoluteJoint(
    label="top",
    to_part=@topology.Solid::make_cylinder(1, 1),
    angular_range=(0, 180),
  )
  let j2 = @build123d.RigidJoint(
    label="bottom",
    to_part=solid_box(1, 0.5, 1),
    joint_location=loc(0.5, 0.25, 0),
  )
  inspect(
    raised(() => j1.attach(j2, angle=270)),
    content="ValueError: angle (270) must in range of (0, 180)",
  )
  // a revolute joint connects only to a rigid joint
  let j3 = @build123d.RevoluteJoint(
    label="bottom",
    to_part=solid_box(1, 0.5, 1),
    angular_range=(0, 180),
  )
  inspect(
    raised(() => j1.as_joint().attach(j3, angle=0)),
    content="TypeError: other must of type RigidJoint not RevoluteJoint",
  )
}

// ---------------------------------------------------------------------------
// TestLinearJoint

///|
test "linear joint carrying a rigid joint" {
  let base = solid_box(1, 1, 1)
  let j1 = @build123d.LinearJoint(
    label="top",
    to_part=base,
    axis=ax(0, 0.5, 1, 1, 0, 0),
    linear_range=(0, 1),
  )
  let fixed_top = solid_box(1, 1, 1)
  let j2 = @build123d.RigidJoint(
    label="bottom",
    to_part=fixed_top,
    joint_location=loc(0.5, 0.5, 0),
  )
  j1.attach(j2, position=0.25)
  let bbox = fixed_top.bounding_box()
  vec_almost(bbox.min, -0.25, 0, 1)
  vec_almost(bbox.max, 0.75, 1, 2)
  vec_almost(j2.symbol().location().position(), 0.25, 0.5, 1, places=6)
  vec_almost(j2.symbol().location().orientation(), 0, 0, 0, places=6)
}

///|
test "linear joint carrying a revolute joint" {
  let linear_base = solid_box(1, 1, 1)
  let j1 = @build123d.LinearJoint(
    label="top",
    to_part=linear_base,
    axis=ax(0, 0.5, 1, 1, 0, 0),
    linear_range=(0, 1),
  )
  let revolute_top = solid_box(1, 0.5, 1).locate(loc(-0.5, -0.25, 0))
  let j2 = @build123d.RevoluteJoint(
    label="top",
    to_part=revolute_top,
    axis=ax(0, 0, 0, 0, 0, 1),
    angle_reference=jv(1, 0, 0),
    angular_range=(0, 180),
  )
  j1.attach(j2, position=0.25, angle=90)
  let bbox = revolute_top.bounding_box()
  vec_almost(bbox.min, 0, 0, 1)
  vec_almost(bbox.max, 0.5, 1, 2)
  vec_almost(j2.symbol().location().position(), 0.25, 0.5, 1, places=6)
  vec_almost(j2.symbol().location().orientation(), 0, 0, 90, places=6)
  assert_eq(j1.symbol().edges().length(), 2)
  inspect(
    raised(() => j1.attach(j2, position=5, angle=90)),
    content="ValueError: position (5) must in range of (0, 1)",
  )
  inspect(
    raised(() => j1.attach(j2, position=0.5, angle=270)),
    content="ValueError: angle (270) must in range of (0, 180)",
  )
  let ball = @build123d.BallJoint(label="b", to_part=solid_box(1, 1, 1))
  inspect(
    raised(() => j1.attach(ball, position=0.5, angle=90)),
    content="TypeError: other must of type RigidJoint or RevoluteJoint not BallJoint",
  )
  inspect(
    raised(() => j1.relative_to(ball) |> ignore),
    content="TypeError: other must of type RigidJoint or RevoluteJoint not BallJoint",
  )
}

///|
test "linear joint default range and error message" {
  let j1 = @build123d.LinearJoint(label="one", to_part=@build123d.Box(1, 1, 1))
  let j2 = @build123d.RigidJoint(label="two", to_part=@build123d.Box(1, 1, 1))
  inspect(
    raised(() => j1.attach(j2, position=-1)),
    content="ValueError: position (-1) must in range of (0, inf)",
  )
}

// ---------------------------------------------------------------------------
// TestCylindricalJoint

///|
test "cylindrical joint" {
  let cylindrical_base = solid_box(1, 1, 1)
    .locate(loc(-0.5, -0.5, 0))
    .cut([@topology.Solid::make_cylinder(0.3, 1)])
  let j1 = @build123d.CylindricalJoint(
    label="base",
    to_part=cylindrical_base,
    axis=ax(0, 0, 1, 0, 0, -1),
    angle_reference=jv(1, 0, 0),
    linear_range=(0, 1),
    angular_range=(0, 90),
  )
  let dowel = @topology.Solid::make_cylinder(0.3, 1).cut([
    solid_box(1, 1, 1).locate(loc(-0.5, 0, 0)),
  ])
  let j2 = @build123d.RigidJoint(
    label="bottom",
    to_part=dowel,
    joint_location=loc(0, 0, 0),
  )
  j1.attach(j2, position=0.25, angle=90)
  let dowel_bbox = dowel.bounding_box()
  vec_almost(dowel_bbox.min, 0, -0.3, -0.25)
  vec_almost(dowel_bbox.max, 0.3, 0.3, 0.75)
  vec_almost(j1.symbol().location().position(), 0, 0, 1, places=6)
  vec_almost(j1.symbol().location().orientation(), -180, 0, -180, places=6)
  assert_eq(j1.symbol().edges().length(), 3)
  inspect(
    raised(() => j1.attach(j2, position=5, angle=90)),
    content="ValueError: position (5) must in range of (0, 1)",
  )
  inspect(
    raised(() => j1.attach(j2, position=0.5, angle=270)),
    content="ValueError: angle (270) must in range of (0, 90)",
  )
  inspect(
    raised(() => j1.as_joint().attach(j1.as_joint(), position=0.5)),
    content="TypeError: other must of type RigidJoint not CylindricalJoint",
  )
}

///|
test "cylindrical joint errors" {
  inspect(
    raised(() => {
      @build123d.CylindricalJoint(
        label="base",
        to_part=solid_box(1, 1, 1),
        axis=ax(0, 0, 1, 0, 0, -1),
        angle_reference=jv(1, 0, 1),
        linear_range=(0, 1),
        angular_range=(0, 90),
      )
      |> ignore
    }),
    content="ValueError: angle_reference must be normal to axis",
  )
  let j1 = @build123d.CylindricalJoint(
    label="base",
    to_part=solid_box(1, 1, 1),
    axis=ax(0, 0, 1, 0, 0, -1),
    linear_range=(0, 1),
    angular_range=(0, 90),
  )
  let j2 = @build123d.RigidJoint(
    label="bottom",
    to_part=@topology.Solid::make_cylinder(1, 1),
    joint_location=loc(0.5, 0.25, 0),
  )
  inspect(
    raised(() => j1.attach(j2, position=0.5, angle=270)),
    content="ValueError: angle (270) must in range of (0, 90)",
  )
  inspect(
    raised(() => j1.attach(j2, position=4, angle=30)),
    content="ValueError: position (4) must in range of (0, 1)",
  )
}

// ---------------------------------------------------------------------------
// TestBallJoint

///|
test "ball joint" {
  let socket_base = solid_box(1, 1, 1).cut([
    @topology.Solid::make_sphere(
      0.3,
      plane=@geometry.Plane::xy().with_origin(jv(0.5, 0.5, 1)),
    ),
  ])
  let j1 = @build123d.BallJoint(
    label="socket",
    to_part=socket_base,
    joint_location=loc(0.5, 0.5, 1),
    angular_range=((-45, 45), (-45, 45), (0, 360)),
  )
  let ball_rod = @topology.Solid::make_cylinder(0.15, 2).fuse([
    @topology.Solid::make_sphere(0.3).locate(loc(0, 0, 2)),
  ])
  let j2 = @build123d.RigidJoint(
    label="ball",
    to_part=ball_rod,
    joint_location=loc(0, 0, 2, rx=180),
  )
  j1.attach(j2, angles=(45, 45, 0))
  let plane_face = ball_rod.faces().filter_by_geom_type(Plane).to_array()[0]
  vec_almost(plane_face.center_of(Geometry), 1.914213562373095, -0.5, 2)
  vec_almost(j1.symbol().location().position(), 0.5, 0.5, 1, places=6)
  vec_almost(j1.symbol().location().orientation(), 0, 0, 0, places=6)
  inspect(
    raised(() => j1.attach(j2, angles=(90, 45, 0))),
    content="ValueError: angles ((90, 45, 0)) must in range of ((-45, 45), (-45, 45), (0, 360))",
  )
  inspect(
    raised(() => j1.as_joint().attach(j1.as_joint(), angles=(0, 0, 0))),
    content="TypeError: other must of type RigidJoint not BallJoint",
  )
}

///|
test "ball joint angles are checked as given" {
  // compared as the numbers asked for, not as they read back from the
  // rotation, where Z returns within +/-180 and Y within +/-90
  let rod = @build123d.RigidJoint(label="rod", to_part=@build123d.Box(1, 1, 1))
  for
    angles in [
      (0.0, 0.0, 270.0),
      (350, 0, 0),
      (0, 100, 0),
      (0, 0, 0),
      (0, 0, 360),
    ] {
    let ball = @build123d.BallJoint(
      label="ball",
      to_part=@build123d.Box(1, 1, 1),
    )
    let placed = ball.relative_to(rod, angles~)
    assert_true(
      placed == @geometry.Location::rotation(x=angles.0, y=angles.1, z=angles.2),
    )
  }
  let ball = @build123d.BallJoint(label="ball", to_part=@build123d.Box(1, 1, 1))
  for angles in [(0.0, 0.0, -10.0), (-10, 0, 0)] {
    assert_true(
      raised(() => ball.relative_to(rod, angles~) |> ignore).has_prefix(
        "ValueError: angles (",
      ),
    )
  }
}

///|
test "ball joint rotation is checked by its angles" {
  let rod = @build123d.RigidJoint(label="rod", to_part=@build123d.Box(1, 1, 1))
  let ball = @build123d.BallJoint(
    label="ball",
    to_part=@build123d.Box(1, 1, 1),
    angular_range=((-14, 14), (-14, 14), (0, 360)),
  )
  ball.relative_to(rod, rotation=@geometry.Location::rotation(x=5, y=10))
  |> ignore
  ball.relative_to(
    rod,
    rotation=@geometry.Location::rotation(x=5, y=10, z=-1.0e-12),
  )
  |> ignore
  inspect(
    raised(() => {
      ball.relative_to(rod, rotation=@geometry.Location::rotation(x=20))
      |> ignore
    }),
    content="ValueError: angles (None) must in range of ((-14, 14), (-14, 14), (0, 360))",
  )
}

///|
test "ball joint angle types" {
  let ball = @build123d.BallJoint(
    label="ball",
    to_part=solid_box(1, 1, 1),
    joint_location=@geometry.Location::identity(),
  )
  let rigid = @build123d.RigidJoint(
    label="rigid",
    to_part=solid_box(1, 1, 1),
    joint_location=@geometry.Location::identity(),
  )
  let identity = @geometry.Location::identity()
  assert_true(
    ball.relative_to(rigid, rotation=@geometry.Location::rotation()) == identity,
  )
  assert_true(ball.relative_to(rigid, angles=(0, 0, 0)) == identity)
  assert_true(ball.relative_to(rigid) == identity)
}

// ---------------------------------------------------------------------------
// TestJointOrder: whichever joint attaches, the other part moves

///|
fn parent_position(j : &@build123d.IsJoint) -> @geometry.Vector raise {
  j.as_joint().parent().unwrap().location().position()
}

///|
test "joint order rigid-rigid" {
  let j1 = @build123d.RigidJoint(
    label="one",
    to_part=@build123d.Box(1, 1, 1),
    joint_location=loc(1, 2, 3),
  )
  let j2 = @build123d.RigidJoint(label="two", to_part=@build123d.Sphere(0.5))
  j1.attach(j2)
  vec_almost(parent_position(j1), 0, 0, 0)
  vec_almost(parent_position(j2), 1, 2, 3)
  let j1 = @build123d.RigidJoint(
    label="one",
    to_part=@build123d.Box(1, 1, 1),
    joint_location=loc(1, 2, 3),
  )
  let j2 = @build123d.RigidJoint(label="two", to_part=@build123d.Sphere(0.5))
  j2.attach(j1)
  vec_almost(parent_position(j2), 0, 0, 0)
  vec_almost(parent_position(j1), -1, -2, -3)
}

///|
test "joint order rigid-ball" {
  let j1 = @build123d.RigidJoint(
    label="one",
    to_part=@build123d.Box(1, 1, 1),
    joint_location=loc(1, 2, 3),
  )
  let j2 = @build123d.BallJoint(label="two", to_part=@build123d.Sphere(0.5))
  j1.attach(j2, angles=(0, 0, 0))
  vec_almost(parent_position(j1), 0, 0, 0)
  vec_almost(parent_position(j2), 1, 2, 3)
  let j1 = @build123d.RigidJoint(
    label="one",
    to_part=@build123d.Box(1, 1, 1),
    joint_location=loc(1, 2, 3),
  )
  let j2 = @build123d.BallJoint(label="two", to_part=@build123d.Sphere(0.5))
  j2.attach(j1, angles=(0, 0, 0))
  vec_almost(parent_position(j2), 0, 0, 0)
  vec_almost(parent_position(j1), -1, -2, -3)
}

///|
test "joint order rigid-cylindrical" {
  let j1 = @build123d.RigidJoint(
    label="one",
    to_part=@build123d.Box(1, 1, 1),
    joint_location=loc(1, 2, 3),
  )
  let j2 = @build123d.CylindricalJoint(
    label="two",
    to_part=@build123d.Sphere(0.5),
  )
  j1.attach(j2, position=0, angle=0)
  vec_almost(parent_position(j1), 0, 0, 0)
  vec_almost(parent_position(j2), 1, 2, 3)
  let j1 = @build123d.RigidJoint(
    label="one",
    to_part=@build123d.Box(1, 1, 1),
    joint_location=loc(1, 2, 3),
  )
  let j2 = @build123d.CylindricalJoint(
    label="two",
    to_part=@build123d.Sphere(0.5),
  )
  j2.attach(j1, position=0, angle=0)
  vec_almost(parent_position(j2), 0, 0, 0)
  vec_almost(parent_position(j1), -1, -2, -3)
}

///|
test "joint order rigid-linear" {
  let j1 = @build123d.RigidJoint(
    label="one",
    to_part=@build123d.Box(1, 1, 1),
    joint_location=loc(1, 2, 3),
  )
  let j2 = @build123d.LinearJoint(label="two", to_part=@build123d.Sphere(0.5))
  j1.attach(j2, position=0)
  vec_almost(parent_position(j1), 0, 0, 0)
  vec_almost(parent_position(j2), 1, 2, 3)
  let j1 = @build123d.RigidJoint(
    label="one",
    to_part=@build123d.Box(1, 1, 1),
    joint_location=loc(1, 2, 3),
  )
  let j2 = @build123d.LinearJoint(label="two", to_part=@build123d.Sphere(0.5))
  j2.attach(j1, position=0)
  vec_almost(parent_position(j2), 0, 0, 0)
  vec_almost(parent_position(j1), -1, -2, -3)
}

///|
test "joint order rigid-revolute" {
  let j1 = @build123d.RigidJoint(
    label="one",
    to_part=@build123d.Box(1, 1, 1),
    joint_location=loc(1, 2, 3),
  )
  let j2 = @build123d.RevoluteJoint(label="two", to_part=@build123d.Sphere(0.5))
  j1.attach(j2, angle=0)
  vec_almost(parent_position(j1), 0, 0, 0)
  vec_almost(parent_position(j2), 1, 2, 3)
  let j1 = @build123d.RigidJoint(
    label="one",
    to_part=@build123d.Box(1, 1, 1),
    joint_location=loc(1, 2, 3),
  )
  let j2 = @build123d.RevoluteJoint(label="two", to_part=@build123d.Sphere(0.5))
  j2.attach(j1, angle=0)
  vec_almost(parent_position(j2), 0, 0, 0)
  vec_almost(parent_position(j1), -1, -2, -3)
}

// ---------------------------------------------------------------------------
// Joints follow their part; JointDict (build123d's part.joints)

///|
test "a joint follows its part when the part moves" {
  let part = @build123d.Box(10, 10, 2).moved(loc(20, 0, 0))
  // the joint location is given in world coordinates
  let top = @build123d.RigidJoint(
    label="top",
    to_part=part,
    joint_location=loc(22, 3, 1, ry=30),
  )
  vec_almost(top.relative_location.position(), 2, 3, 1)
  vec_almost(top.location().position(), 22, 3, 1)
  vec_almost(top.location().orientation(), 0, 30, 0)
  part.locate(loc(0, 0, 10)) |> ignore
  vec_almost(top.location().position(), 2, 3, 11)
  // and copies of the joints follow a copy of the part (build123d's
  // part.located(...).joints)
  let joints = @build123d.JointDict::of(part, [top])
  let located = part.located(loc(0, 0, 50))
  let copied = joints.copy_to(located)
  vec_almost(copied["top"].location().position(), 2, 3, 51)
  assert_true(copied["top"] != top.as_joint())
  vec_almost(top.location().position(), 2, 3, 11)
}

///|
test "copies keep the connection by reference" {
  let base = @build123d.Box(10, 10, 2)
  let arm = @build123d.Box(2, 2, 10)
  let top = @build123d.RigidJoint(
    label="top",
    to_part=base,
    joint_location=loc(0, 0, 1),
  )
  let bottom = @build123d.RigidJoint(
    label="bottom",
    to_part=arm,
    joint_location=loc(0, 0, -5),
  )
  top.attach(bottom)
  vec_almost(arm.center(), 0, 0, 6)
  let copy = @build123d.JointDict::of(base, [top]).copy_to(
    base.moved(loc(100, 0, 0)),
  )
  let joint = copy["top"]
  assert_true(joint.connected_to() == Some(bottom.as_joint()))
  vec_almost(joint.location().position(), 100, 0, 1)
}

///|
test "booleans keep joints where they were with rebind_to" {
  let part = @build123d.Box(10, 10, 2).moved(loc(20, 0, 0))
  let joints = @build123d.JointDict::new(part)
  joints["top"] = @build123d.RigidJoint(joint_location=loc(22, 3, 1, ry=30)).as_joint()
  let tool = @build123d.Cylinder(1, 5).moved(loc(20, 0, 0))
  let result = part.sub(tool)
  vec_almost(result.location().position(), 0, 0, 0)
  let kept = joints.rebind_to(result)
  vec_almost(kept["top"].location().position(), 22, 3, 1)
  vec_almost(kept["top"].location().orientation(), 0, 30, 0)
}

///|
test "a free joint has its own location" {
  let free = @build123d.RigidJoint(joint_location=loc(5, 0, 1))
  assert_true(free.parent is None)
  inspect(free.label, content="")
  vec_almost(free.location().position(), 5, 0, 1)
  assert_true(free.symbol().bounding_box().diagonal() > 0.0)
  inspect(
    raised(() => {
      free.attach(
        @build123d.RigidJoint(joint_location=@geometry.Location::identity()),
      )
    }),
    content="ValueError: A free joint cannot be connected; bind it to a part first",
  )
}

///|
test "assignment binds a joint where it is" {
  let part = @build123d.Box(2, 2, 2).moved(loc(5, 0, 0))
  let part_joints = @build123d.JointDict::new(part)
  let free = @build123d.RigidJoint(joint_location=loc(5, 0, 1))
  part_joints["lid"] = free.as_joint()
  assert_true(part_joints["lid"] == free.as_joint())
  inspect(free.label, content="lid")
  assert_true(
    free.parent is Some(p) && physical_equal(p.shape_data(), part.shape_data()),
  )
  vec_almost(free.location().position(), 5, 0, 1)
  vec_almost(free.relative_location.position(), 0, 0, 1)
  // a joint moves across from another part without moving in the world
  let other = @build123d.Box(2, 2, 2)
  let other_joints = @build123d.JointDict::new(other)
  other_joints["lid"] = free.as_joint()
  assert_true(!part_joints.contains("lid"))
  vec_almost(free.location().position(), 5, 0, 1)
  vec_almost(free.relative_location.position(), 5, 0, 1)
  other_joints.remove("lid") |> ignore
  assert_true(free.parent is None)
  vec_almost(free.location().position(), 5, 0, 1)
}

///|
test "joint dict methods attach and free" {
  let part = @build123d.Box(2, 2, 2)
  let joints = @build123d.JointDict::new(part)
  let a = @build123d.RigidJoint()
  let b = @build123d.RigidJoint(joint_location=loc(0, 0, 1))
  joints["a"] = a.as_joint()
  joints["b"] = b.as_joint()
  inspect(
    joints.labels(),
    content=(
      #|[a, b]
    ),
  )
  assert_true(a.parent is Some(_) && b.parent is Some(_))
  assert_true(joints.remove("a") == Some(a.as_joint()))
  assert_true(a.parent is None)
  assert_true(joints.remove("a") is None)
  assert_eq(joints.length(), 1)
  joints.clear()
  assert_true(b.parent is None)
  assert_eq(joints.length(), 0)
}

///|
test "update takes labelled joints placed by locations" {
  let part = @build123d.Box(20, 20, 2)
  let joints = @build123d.JointDict::new(part)
  let pins = @build123d.Joint::Rigid(
    @build123d.RigidJoint(label="pin", joint_location=loc(0, 0, 1)),
  ).at_each(@build123d.GridLocations(10, 0, 2, 1))
  joints.update(pins)
  inspect(
    joints.labels(),
    content=(
      #|[pin0, pin1]
    ),
  )
  assert_true(joints["pin0"] == pins[0])
  vec_almost(pins[1].location().position(), 5, 0, 1)
  // a taken label is replaced, the earlier joint freed where it was
  let replacement = @build123d.RigidJoint(joint_location=loc(0, 0, -1))
  joints["pin0"] = replacement.as_joint()
  assert_true(joints["pin0"] == replacement.as_joint())
  assert_true(pins[0].parent() is None)
  vec_almost(pins[0].location().position(), -5, 0, 1)
  // every joint labelled, labels distinct
  inspect(
    raised(() => joints.update([@build123d.RigidJoint()])),
    content="ValueError: A joint added to a part needs a label",
  )
  inspect(
    raised(() => {
      joints.update([
        @build123d.RigidJoint(label="x"),
        @build123d.RigidJoint(label="x"),
      ])
    }),
    content="ValueError: Joint labels must be unique, got ['x', 'x']",
  )
  inspect(
    joints.labels(),
    content=(
      #|[pin0, pin1]
    ),
  )
}

///|
test "moving a free joint places copies" {
  let joint = @build123d.Joint::Rigid(
    @build123d.RigidJoint(label="mount", joint_location=loc(0, 0, 1)),
  )
  let one = joint.moved(loc(1, 2, 3))
  assert_true(one != joint)
  inspect(one.label(), content="mount")
  vec_almost(one.location().position(), 1, 2, 4)
  let grid = joint.at_each(@build123d.GridLocations(60, 60, 2, 2))
  inspect(
    grid.map(j => j.label()),
    content=(
      #|[mount0, mount1, mount2, mount3]
    ),
  )
  vec_almost(grid[0].location().position(), -30, -30, 1)
  let turned = @build123d.Joint::Revolute(
    @build123d.RevoluteJoint(axis=@geometry.Axis::z()),
  ).moved(@geometry.Plane::xz())
  guard turned is Revolute(r) else { fail("not revolute") }
  vec_almost(r.relative_axis.direction, 0, -1, 0)
  let bound = @build123d.Box(1, 1, 1)
  let top = @build123d.RigidJoint(
    label="top",
    to_part=bound,
    joint_location=loc(0, 0, 0.5),
  )
  inspect(
    raised(() => top.as_joint().moved(loc(1, 0, 0)) |> ignore),
    content="ValueError: Joint 'top' is bound to a part and cannot be moved; make a free joint at its location instead",
  )
}

///|
test "axis joints moved under a rotation turn their reference" {
  // the axis and its angle reference turn together and stay normal
  let turned = loc(5, 0, 0, rz=90)
  let hinge = @build123d.Joint::Revolute(
    @build123d.RevoluteJoint(
      label="hinge",
      axis=@geometry.Axis::x(),
      angle_reference=jv(0, 1, 0),
    ),
  ).moved(turned)
  let screw = @build123d.Joint::Cylindrical(
    @build123d.CylindricalJoint(
      label="screw",
      axis=@geometry.Axis::x(),
      angle_reference=jv(0, 1, 0),
    ),
  ).moved(turned)
  let slide = @build123d.Joint::Linear(
    @build123d.LinearJoint(label="slide", axis=@geometry.Axis::x()),
  ).moved(turned)
  guard (hinge, screw, slide) is (Revolute(h), Cylindrical(s), Linear(l)) else {
    fail("wrong kinds")
  }
  for a in [h.relative_axis, s.relative_axis, l.relative_axis] {
    vec_almost(a.position, 5, 0, 0)
    vec_almost(a.direction, 0, 1, 0)
  }
  vec_almost(h.angle_reference, -1, 0, 0)
  vec_almost(s.angle_reference, -1, 0, 0)
  // a joint moved across to a part turned 90 degrees keeps its reference
  // normal to its axis
  let a = @build123d.Box(4, 4, 4)
  let c = @build123d.Box(4, 4, 4).rotate(@geometry.Axis::z(), 90)
  let h = @build123d.RevoluteJoint(
    label="h",
    to_part=a,
    axis=@geometry.Axis::x(),
    angle_reference=jv(0, 1, 0),
  )
  @build123d.JointDict::new(c)["h"] = h.as_joint()
  assert_true(h.angle_reference.dot(h.relative_axis.direction).abs() < 1.0e-5)
  vec_almost(h.relative_axis.direction, 0, -1, 0)
}

///|
test "a joint set again under its label replaces the earlier one" {
  let nut = @build123d.Box(10, 10, 2)
  let joints = @build123d.JointDict::new(nut)
  let first = @build123d.RigidJoint(joint_location=loc(0, 0, 1))
  joints["b"] = first.as_joint()
  let second = @build123d.RigidJoint(joint_location=loc(0, 0, 1, rx=180))
  joints["b"] = second.as_joint()
  assert_true(joints["b"] == second.as_joint())
  inspect(
    joints.labels(),
    content=(
      #|[b]
    ),
  )
  vec_almost(second.location().z_axis().direction, 0, 0, -1)
  // the earlier joint is freed where it was
  assert_true(first.parent is None)
  vec_almost(first.location().position(), 0, 0, 1)
}

///|
test "joint symbols" {
  let part = @build123d.Box(12, 12, 12)
  let rigid = @build123d.RigidJoint(
    label="r",
    to_part=part,
    joint_location=loc(0, 0, 6),
  )
  // three axes with a two-edge arrow head each (build123d also adds text)
  let triad = rigid.symbol()
  assert_eq(triad.edges().length(), 9)
  vec_almost(triad.location().position(), 0, 0, 6)
  let size = part.bounding_box(optimal=false).diagonal() / 12.0
  let x_axis = triad.edges().sort_by(@geometry.Axis::x()).to_array()
  assert_true(x_axis.iter().any(e => (e.length() - size).abs() < 1.0e-6))
  let ball = @build123d.BallJoint(
    label="b",
    to_part=part,
    joint_location=loc(1, 2, 3),
  )
  let symbol = ball.symbol()
  assert_eq(symbol.edges().length(), 3)
  vec_almost(symbol.location().position(), 1, 2, 3)
  // a free joint's symbol is drawn at a nominal size of 10
  let free = @build123d.RevoluteJoint()
  let r = free.symbol().edges().filter_by_geom_type(Circle).to_array()[0].radius()
  assert_true((r - 10.0 / 30.0).abs() < 1.0e-9)
}

///|
test "any joint dispatches relative_to" {
  let rod = @build123d.RigidJoint(
    label="rod",
    to_part=@build123d.Box(1, 1, 1),
    joint_location=loc(0, 0, 1),
  )
  let hinge = @build123d.RevoluteJoint(
    label="h",
    to_part=@build123d.Box(1, 1, 1),
    angular_range=(0, 180),
  )
  let a = hinge.as_joint().relative_to(rod, angle=90)
  let b = hinge.relative_to(rod, angle=90)
  assert_true(a == b)
  vec_almost(a.position(), 0, 0, -1)
  vec_almost(a.orientation(), 0, 0, 90)
  // and the rigid joint's view of it is the inverse
  let c = rod.relative_to(hinge, angle=90)
  assert_true(c == b.inverse())
  inspect(hinge.as_joint(), content="RevoluteJoint('h')")
}

// ---------------------------------------------------------------------------
// TestJointTransforms, TestJointPropagation and TestJointOperations: here
// the joints are carried to the result explicitly (copy_to, rebind_to,
// transform_to / mirror_to / scale_to) where build123d carries them itself.

///|
/// TestJointTransforms.jointed_part: the part and its joints.
fn jointed_part() -> (@build123d.Box, @build123d.JointDict) raise {
  let part = @build123d.Box(10, 10, 2).moved(loc(20, 0, 0))
  let joints = @build123d.JointDict::new(part)
  joints.update([
    @build123d.RigidJoint(
      label="top",
      to_part=part,
      joint_location=loc(22, 3, 1, ry=30),
    ).as_joint(),
    @build123d.RevoluteJoint(
      label="hinge",
      to_part=part,
      axis=ax(25, 0, 1, 1, 0, 0),
      angle_reference=jv(0, 1, 0),
    ).as_joint(),
    @build123d.BallJoint(
      label="ball",
      to_part=part,
      joint_location=loc(18, 0, 1),
      angle_reference=@geometry.Plane::xz(),
    ).as_joint(),
    @build123d.CylindricalJoint(
      label="screw",
      to_part=part,
      axis=ax(20, -3, 1, 0, 0, 1),
      angle_reference=jv(1, 0, 0),
    ).as_joint(),
  ])
  (part, joints)
}

///|
fn angle_reference(j : @build123d.Joint) -> @geometry.Vector {
  match j {
    Revolute(r) => r.angle_reference
    Cylindrical(c) => c.angle_reference
    _ => abort("no angle reference vector")
  }
}

///|
fn relative_axis(j : @build123d.Joint) -> @geometry.Axis {
  match j {
    Revolute(r) => r.relative_axis
    Cylindrical(c) => c.relative_axis
    Linear(l) => l.relative_axis
    _ => abort("no axis")
  }
}

///|
test "mirror method" {
  let (part, joints) = jointed_part()
  let mirrored = part.mirror(mirror_plane=@geometry.Plane::yz())
  let mj = joints.mirror_to(mirrored, mirror_plane=@geometry.Plane::yz())
  assert_true((mirrored.center().x - -20.0).abs() < 1.0e-5)
  let top = mj["top"]
  assert_true(top.parent().unwrap().is_same(@topology.Shape::of_any(mirrored)))
  assert_true(
    top.location() == joints["top"].location().mirror(@geometry.Plane::yz()),
  )
  let hinge = mj["hinge"]
  vec_almost(hinge.location().position(), -25, 0, 1)
  let d = relative_axis(hinge).direction
  vec_almost(d, -1, 0, 0)
  vec_almost(angle_reference(hinge), 0, 1, 0)
  match mj["ball"] {
    Ball(b) => assert_true(b.angle_reference == @geometry.Plane::xz())
    _ => fail("not a ball joint")
  }
  let screw = mj["screw"]
  vec_almost(screw.location().position(), -20, -3, 1)
  vec_almost(angle_reference(screw), -1, 0, 0)
  // the original is untouched
  vec_almost(joints["top"].location().position(), 22, 3, 1)
}

///|
test "mirror across each principal plane" {
  let (part, joints) = jointed_part()
  for
    plane in [
      @geometry.Plane::xy(),
      @geometry.Plane::xz(),
      @geometry.Plane::yz(),
    ] {
    let mirrored = part.mirror(mirror_plane=plane)
    let mj = joints.mirror_to(mirrored, mirror_plane=plane)
    assert_true(mj["top"].location() == joints["top"].location().mirror(plane))
    let hinge = mj["hinge"]
    let n = plane.z_dir
    let mirror_point = (p : @geometry.Vector) => {
      p - n.multiply(2.0 * (p - plane.origin).dot(n))
    }
    let mirror_dir = (d : @geometry.Vector) => d - n.multiply(2.0 * d.dot(n))
    let expected = mirror_point(jv(25, 0, 1))
    vec_almost(hinge.location().position(), expected.x, expected.y, expected.z)
    let z = @geometry.Plane::from_location(hinge.location()).z_dir
    let ez = mirror_dir(jv(1, 0, 0))
    vec_almost(z, ez.x, ez.y, ez.z)
    assert_true(
      angle_reference(hinge).dot(relative_axis(hinge).direction).abs() < 1.0e-5,
    )
  }
}

///|
test "mirrored hinge motion" {
  // a reflection reverses the sense of rotation: the mirrored hinge at an
  // angle points its axis and reference where the mirror of the original at
  // the negated angle does
  let connected_frame = fn(base : @build123d.JointDict, angle : Double) raise {
    let peg = @build123d.Box(1, 1, 6)
    let p = @build123d.RigidJoint(
      label="p",
      to_part=peg,
      joint_location=loc(0, 0, -3),
    )
    base["h"].attach(p, angle~)
    @geometry.Plane::from_location(p.location())
  }
  let mirror_x = (v : @geometry.Vector) => jv(-v.x, v.y, v.z)
  for
    case in [
      (ax(0, 0, 1, 1, 0, 0), jv(0, 0, 1)), // normal to Plane.YZ
      (ax(0, 0, 1, 0, 0, 1), jv(1, 0, 0)), // lies in Plane.YZ
    ] {
    let base = @build123d.Box(10, 10, 2)
    let joints = @build123d.JointDict::of(base, [
      @build123d.RevoluteJoint(
        label="h",
        to_part=base,
        axis=case.0,
        angle_reference=case.1,
        angular_range=(-180, 180),
      ),
    ])
    let mirrored = base.mirror(mirror_plane=@geometry.Plane::yz())
    let mj = joints.mirror_to(mirrored, mirror_plane=@geometry.Plane::yz())
    let original = connected_frame(joints, -30)
    let reflected = connected_frame(mj, 30)
    let o = mirror_x(original.origin)
    vec_almost(reflected.origin, o.x, o.y, o.z)
    let z = mirror_x(original.z_dir)
    vec_almost(reflected.z_dir, z.x, z.y, z.z)
    let x = mirror_x(original.x_dir)
    vec_almost(reflected.x_dir, x.x, x.y, x.z)
  }
}

///|
test "mirrored linear joint motion" {
  let base = @build123d.Box(10, 10, 2)
  let joints = @build123d.JointDict::of(base, [
    @build123d.LinearJoint(
      label="slide",
      to_part=base,
      axis=ax(0, 0, 1, 1, 0, 0),
      linear_range=(0, 10),
    ),
  ])
  let mirrored = base.mirror(mirror_plane=@geometry.Plane::yz())
  let mj = joints.mirror_to(mirrored, mirror_plane=@geometry.Plane::yz())
  for case in [(joints, 4.0), (mj, -4.0)] {
    let peg = @build123d.Box(1, 1, 1)
    let p = @build123d.RigidJoint(
      label="p",
      to_part=peg,
      joint_location=loc(0, 0, 0),
    )
    case.0["slide"].attach(p, position=4)
    vec_almost(peg.center(), case.1, 0, 1)
  }
}

///|
test "frames after locate, rotate and copy" {
  let (part, joints) = jointed_part()
  let located = part.located(loc(0, 0, 10))
  vec_almost(joints.copy_to(located)["top"].location().position(), 2, 3, 11)
  let rotated = part.rotate(@geometry.Axis::z(), 90)
  vec_almost(joints.copy_to(rotated)["top"].location().position(), -3, 22, 1)
  let copied = part.moved(@geometry.Location::identity())
  let cj = joints.copy_to(copied)
  assert_true(
    cj["top"].parent().unwrap().is_same(@topology.Shape::of_any(copied)),
  )
  assert_true(cj["top"].location() == joints["top"].location())
}

///|
test "scale and transformed rotation" {
  // scale is about the part's location, (20, 0, 0)
  let (part, joints) = jointed_part()
  let scaled = part.scale(2)
  let sj = joints.scale_to(scaled, 2)
  vec_almost(sj["top"].location().position(), 24, 6, 2)
  vec_almost(sj["top"].location().orientation(), 0, 30, 0)
  vec_almost(sj["hinge"].location().position(), 30, 0, 2)
  // regenerating the geometry gives the same joints as moving it
  let moved = joints.copy_to(part.rotate(@geometry.Axis::z(), 90))
  let turn = @geometry.Matrix::identity()
  turn.rotate(@geometry.Axis::z(), 90)
  let regenerated_part = part.rotate(@geometry.Axis::z(), 90, transform=true)
  let regenerated = joints.transform_to(regenerated_part, turn)
  for label in ["top", "ball"] {
    let a = moved[label].location()
    let b = regenerated[label].location()
    vec_almost(b.position(), a.position().x, a.position().y, a.position().z)
    vec_almost(
      b.orientation(),
      a.orientation().x,
      a.orientation().y,
      a.orientation().z,
    )
  }
  let a = moved["hinge"].location().position()
  vec_almost(regenerated["hinge"].location().position(), a.x, a.y, a.z)
  let az = @geometry.Plane::from_location(moved["hinge"].location()).z_dir
  vec_almost(
    @geometry.Plane::from_location(regenerated["hinge"].location()).z_dir,
    az.x,
    az.y,
    az.z,
  )
}

///|
test "joints through booleans: algebra mode" {
  // test_algebra_mode
  let b = @build123d.Box(2, 2, 2)
  let top = b.faces().sort_by(@geometry.Axis::z())
  let joints = @build123d.JointDict::of(b, [
    @build123d.RigidJoint(
      label="top",
      to_part=b,
      joint_location=top[top.length() - 1].location_at_uv(0.5, 0.5),
    ),
  ])
  let c = b.sub(@build123d.Cylinder(0.5, 2))
  vec_almost(joints.rebind_to(c)["top"].location().position(), 0, 0, 1)
  // test_algebra_fuse_keeps_joints: overlapping, touching or apart
  let b = @build123d.Box(2, 2, 2)
  let joints = @build123d.JointDict::of(b, [
    @build123d.RigidJoint(label="top", to_part=b, joint_location=loc(0, 0, 1)),
  ])
  for
    other in [
      @build123d.Box(1, 1, 3),
      @build123d.Box(1, 1, 1).moved(loc(0, 0, 1.5)),
      @build123d.Box(1, 1, 1).moved(loc(50, 0, 0)),
    ] {
    let fused = b.add(other)
    let fj = joints.rebind_to(fused)
    vec_almost(fj["top"].location().position(), 0, 0, 1)
    assert_true(
      fj["top"].parent().unwrap().is_same(@topology.Shape::of_any(fused)),
    )
  }
}

///|
test "joints survive an empty result and cutters' joints stay off" {
  // test_joints_survive_an_empty_result
  let part = @build123d.Box(10, 10, 2).moved(loc(20, 0, 0))
  let joints = @build123d.JointDict::of(part, [
    @build123d.RigidJoint(
      label="top",
      to_part=part,
      joint_location=loc(22, 3, 1),
    ),
  ])
  let nothing = part.intersect(@build123d.Box(1, 1, 1))
  assert_true(nothing.is_empty())
  let kept = joints.rebind_to(nothing)
  assert_true(kept.contains("top"))
  vec_almost(kept["top"].location().position(), 22, 3, 1)
  // test_cutter_joints_stay_off_the_result
  let part = @build123d.Box(10, 10, 2)
  let joints = @build123d.JointDict::of(part, [
    @build123d.RigidJoint(
      label="top",
      to_part=part,
      joint_location=loc(0, 0, 1),
    ),
  ])
  let cutter = @build123d.Cylinder(1, 5)
  let _tool = @build123d.JointDict::of(cutter, [
    @build123d.RigidJoint(label="tool", to_part=cutter),
  ])
  let result = part.sub(cutter)
  assert_eq(joints.rebind_to(result).labels(), ["top"])
}

///|
test "joints through operations rebuilding a solid" {
  // TestJointOperations.test_methods, the joints carried by rebind_to
  let jointed = fn() raise {
    let part = solid_box(10, 10, 4).moved(loc(20, 0, 0))
    let joints = @build123d.JointDict::of(part, [
      @build123d.RigidJoint(
        label="top",
        to_part=part,
        joint_location=loc(22, 3, 4, ry=30),
      ),
    ])
    (part, joints)
  }
  let check = fn(
    result : &@topology.AnyShape,
    joints : @build123d.JointDict,
  ) raise {
    let kept = joints.rebind_to(result)
    assert_true(
      kept["top"].parent().unwrap().is_same(@topology.Shape::of_any(result)),
    )
    vec_almost(kept["top"].location().position(), 22, 3, 4)
    vec_almost(kept["top"].location().orientation(), 0, 30, 0)
  }
  let (p, j) = jointed()
  check(
    p.fillet(1, p.edges().filter_by_axis(@geometry.Axis::z()).to_array()),
    j,
  )
  let (p, j) = jointed()
  check(
    p.chamfer(1, p.edges().filter_by_axis(@geometry.Axis::z()).to_array()),
    j,
  )
  let (p, j) = jointed()
  check(p.split(ByPlane(@geometry.Plane::xy()))[0], j)
  let (p, j) = jointed()
  check(p.intersect([@build123d.Box(8, 8, 8).moved(loc(20, 0, 0))])[0], j)
}
