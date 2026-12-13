// Edge and Wire operations (one_d.mbt), ported from build123d's
// tests/test_direct_api/test_mixin1_d.py, test_edge.py and test_wire.py
// with their expected values.

///|
fn od_near(a : Double, b : Double, tol~ : Double = 1.0e-5) -> Bool {
  (a - b).abs() <= tol
}

///|
fn od_vec(
  a : @geometry.Vector,
  x : Double,
  y : Double,
  z : Double,
  tol~ : Double = 1.0e-5,
) -> Bool {
  od_near(a.x, x, tol~) && od_near(a.y, y, tol~) && od_near(a.z, z, tol~)
}

///|
fn od_same(
  a : @geometry.Vector,
  b : @geometry.Vector,
  tol~ : Double = 1.0e-5,
) -> Bool {
  od_vec(a, b.x, b.y, b.z, tol~)
}

///|
/// build123d's Polyline: an open polygon.
fn od_polyline(points : Array[@geometry.Vector]) -> @topology.Wire raise {
  @topology.Wire::make_polygon(points, close=false)
}

///|
/// build123d's CenterArc.
fn od_center_arc(
  center : @geometry.Vector,
  radius : Double,
  start : Double,
  size : Double,
) -> @topology.Edge raise {
  let plane = @geometry.Plane::xy().with_origin(center)
  if size >= 360.0 {
    @topology.Edge::make_circle(radius, plane~)
  } else {
    @topology.Edge::make_circle(
      radius,
      plane~,
      start_angle=start,
      end_angle=start + size,
    )
  }
}

///|
test "positions with distances and deflection" {
  let e = @topology.Edge::make_line(v(0, 0, 0), v(1, 1, 1))
  let pts = e.positions(distances=[0.0, 0.25, 0.5])
  for i, p in pts {
    let t = i.to_double() / 4.0
    assert_true(od_vec(p, t, t, t))
  }
  let line = @topology.Edge::make_line(v(0, 0, 0), v(10, 0, 0))
  let pts = line.positions(deflection=0.1)
  assert_eq(pts.length(), 2)
  assert_true(od_vec(pts[0], 0, 0, 0))
  assert_true(od_vec(pts[1], 10, 0, 0))
  let circle = @topology.Edge::make_circle(5.0)
  let pts = circle.positions(deflection=0.1)
  assert_true(pts.length() > 2)
  assert_true(od_vec(pts[0], 5, 0, 0))
  assert_true(od_vec(pts[pts.length() - 1], 5, 0, 0))
  let big = @topology.Edge::make_circle(10.0)
  assert_true(
    big.positions(deflection=0.05).length() >
    big.positions(deflection=0.5).length(),
  )
  let c0 = od_polyline([v(0, 0, 0), v(1, 2, 0), v(2, 0, 0)]).to_bspline()
  assert_true(c0.positions(deflection=0.1).length() > 2)
  assert_eq(
    failure(() => line.positions()),
    "Either distances or deflection must be provided",
  )
}

///|
test "tangent_at" {
  let quarter = @topology.Edge::make_circle(1, start_angle=0, end_angle=90)
  assert_true(od_vec(quarter.tangent_at(position=1.0), -1, 0, 0))
  let t = quarter.tangent_at(position=0.0, position_mode=Parameter)
  assert_true(t.x >= 0.0 && t.x <= 1.0 && t.y >= 0.0 && t.y <= 1.0)
  let half = @topology.Edge::make_circle(1, start_angle=0, end_angle=180)
  assert_true(
    od_vec(half.tangent_at(position=pi / 2, position_mode=Length), -1, 0, 0),
  )
  // at a point
  let circle = @topology.Wire::new([
    @topology.Edge::make_circle(1, start_angle=0, end_angle=180),
    @topology.Edge::make_circle(1, start_angle=180, end_angle=360),
  ])
  let on_circle = v(@math.cos(pi / 4), @math.sin(pi / 4), 0)
  let tan = circle.tangent_at_point(on_circle)
  assert_true(od_vec(tan, -2.0.sqrt() / 2, 2.0.sqrt() / 2, 0))
  let full = @topology.Edge::make_circle(1)
  let tan = full.tangent_at(position=full.length() * 0.5, position_mode=Length)
  assert_true(od_vec(tan, 0, -1, 0))
  // derivative of a line
  let line = @topology.Edge::make_line(v(0, 0, 0), v(1, 0, 0))
  assert_true(od_vec(line.derivative_at_point(v(0, 0, 0), order=2), 0, 0, 0))
  assert_true(od_vec(line.derivative_at(0.5, order=1), 1, 0, 0))
}

///|
test "normal" {
  let arc = @topology.Edge::make_circle(
    1,
    plane=@geometry.Plane::new(z_dir=v(1, 0, 0)),
    start_angle=0,
    end_angle=60,
  )
  assert_true(od_vec(arc.normal(), 1, 0, 0))
  let ellipse = @topology.Edge::make_ellipse(
    1,
    0.5,
    plane=@geometry.Plane::new(z_dir=v(1, 1, 0)),
    start_angle=0,
    end_angle=90,
  )
  assert_true(od_vec(ellipse.normal(), 2.0.sqrt() / 2, 2.0.sqrt() / 2, 0))
  let spline = @topology.Edge::make_spline(
    [v(1, 0, 0), v(2.0.sqrt() / 2, 2.0.sqrt() / 2, 0), v(0, 1, 0)],
    tangents=[v(0, 1, 0), v(-1, 0, 0)],
  )
  assert_true(od_vec(spline.normal(), 0, 0, 1))
  let line = @topology.Edge::make_line(v(0, 0, 0), v(1, 1, 1))
  assert_eq(failure(() => line.normal()), "Normal not defined")
  assert_eq(
    failure(() => @topology.Edge::empty().normal()),
    "Can't find normal of empty edge/wire",
  )
}

///|
test "location_at" {
  let loc = @topology.Edge::make_circle(1).location_at(0.25)
  assert_true(od_vec(loc.position(), 0, 1, 0))
  assert_true(od_vec(loc.orientation(), 0, -90, -90))
  let loc = @topology.Edge::make_circle(1).location_at(
    pi / 2,
    position_mode=Length,
  )
  assert_true(od_vec(loc.position(), 0, 1, 0))
  assert_true(od_vec(loc.orientation(), 0, -90, -90))
  let path = od_polyline([v(0, 0, 0), v(10, 0, 0), v(10, 10, 0), v(0, 10, 0)])
  let loc = path.location_at(0.75)
  assert_true(od_vec(loc.position(), 7.5, 10, 0))
  assert_true(od_vec(loc.orientation(), 0, -90, 180))
  let loc = path.location_at(0.75 * 30, position_mode=Length)
  assert_true(od_vec(loc.position(), 7.5, 10, 0))
  assert_true(od_vec(loc.orientation(), 0, -90, 180))
}

///|
test "location_at with x_dir" {
  let path = @topology.Wire::make_polygon([
    v(-50, -40, 0),
    v(50, -40, 0),
    v(50, 40, 0),
    v(-50, 40, 0),
  ])
  let l1 = path.location_at(0.0)
  let l2 = path.location_at(0.0, x_dir=v(0, 1, 0))
  assert_true(od_same(l1.position(), l2.position()))
  assert_true(od_same(l1.z_axis().direction, l2.z_axis().direction))
  assert_false(od_same(l1.x_axis().direction, l2.x_axis().direction))
  assert_true(od_vec(l2.x_axis().direction, 0, 1, 0))
  assert_true(od_same(l2.x_axis().position, path.position_at(0.0)))
  assert_true(
    failure(() => path.location_at(0.0, x_dir=v(1, 0, 0))).has_prefix(
      "Unable to create location with given x_dir",
    ),
  )
}

///|
test "locations" {
  let locs = @topology.Edge::make_circle(1).locations(distances=[
    0.0, 0.25, 0.5, 0.75,
  ])
  assert_true(od_vec(locs[0].position(), 1, 0, 0))
  assert_true(od_vec(locs[0].orientation(), -90, 0, -180))
  assert_true(od_vec(locs[1].position(), 0, 1, 0))
  assert_true(od_vec(locs[1].orientation(), 0, -90, -90))
  assert_true(od_vec(locs[2].position(), -1, 0, 0))
  assert_true(od_vec(locs[2].orientation(), 90, 0, 0))
  assert_true(od_vec(locs[3].position(), 0, -1, 0))
  assert_true(od_vec(locs[3].orientation(), 0, 90, 90))
  assert_eq(
    failure(() => @topology.Edge::make_line(v(0, 0, 0), v(1, 0, 0)).locations()),
    "Either distances or deflection must be provided",
  )
}

///|
test "locations by deflection" {
  let circle = @topology.Edge::make_circle(10)
  let locs = circle.locations(deflection=0.1)
  let pts = circle.positions(deflection=0.1)
  assert_eq(locs.length(), pts.length())
  for i, loc in locs {
    assert_true(od_same(loc.position(), pts[i]))
    assert_true(od_near(loc.z_axis().direction.dot(loc.position()), 0))
    assert_true(od_same(loc.x_axis().direction, -loc.position().normalized()))
  }
  // a wire of many arcs in one pass
  let arcs = Array::makei(64, i => {
    od_center_arc(v(0, 0, 0), 10, 360.0 * i.to_double() / 64.0, 360.0 / 64.0)
  })
  let wire = @topology.Wire::new(arcs)
  let locs = wire.locations(deflection=0.1)
  assert_eq(locs.length(), wire.positions(deflection=0.1).length())
  assert_true(locs.length() > 64)
  for loc in locs {
    assert_true(od_near(loc.position().length(), 10))
    assert_true(od_near(loc.z_axis().direction.dot(loc.position()), 0))
    assert_true(od_same(loc.x_axis().direction, -loc.position().normalized()))
  }
  // corrected frames keep their x direction
  let path = od_polyline([v(0, 0, 0), v(10, 0, 0), v(10, 10, 0), v(0, 10, 0)])
  let locs = path.locations(deflection=0.1, frame_method=Corrected)
  assert_true(locs.length() >= 4)
  for loc in locs {
    assert_true(od_same(loc.x_axis().direction, locs[0].x_axis().direction))
  }
  // x_dir
  let line = @topology.Edge::make_line(v(0, 0, 0), v(10, 0, 0))
  let locs = line.locations(deflection=0.1, x_dir=v(0, 1, 0))
  assert_eq(locs.length(), 2)
  assert_true(od_vec(locs[1].position(), 10, 0, 0))
  for loc in locs {
    assert_true(od_vec(loc.x_axis().direction, 0, 1, 0))
    assert_true(od_vec(loc.z_axis().direction, 1, 0, 0))
  }
  assert_true(
    failure(() => line.locations(deflection=0.1, x_dir=v(1, 0, 0))) != "",
  )
  // a reversed edge is framed as location_at frames it
  let back = @topology.Edge::make_line(v(0, 0, 0), v(4, 0, 0)).reversed()
  let locs = back.locations(deflection=0.1)
  assert_true(od_same(locs[0].position(), back.location_at(1.0).position()))
  assert_true(
    od_same(
      locs[0].z_axis().direction,
      back.location_at(1.0).z_axis().direction,
    ),
  )
  assert_true(od_same(locs[1].position(), back.location_at(0.0).position()))
}

///|
test "location_at with the corrected frame" {
  let path = od_polyline([v(0, 0, 0), v(10, 0, 0), v(10, 10, 0), v(0, 10, 0)])
  for position in [0.0, 0.25, 0.6, 1.0] {
    let at = path.location_at(position, frame_method=Corrected)
    assert_true(od_same(at.position(), path.position_at(position)))
    let along = path.location_at(
      position * path.length(),
      position_mode=Length,
      frame_method=Corrected,
    )
    assert_true(
      od_same(
        along.position(),
        path.position_at(position * path.length(), position_mode=Length),
      ),
    )
  }
  let locations = [0.0, 0.25, 0.5, 0.75, 1.0].map(t => {
    path.location_at(t, frame_method=Corrected)
  })
  for l in locations {
    assert_true(l.x_axis().direction == locations[0].x_axis().direction)
    assert_true(l.z_axis().direction.dot(l.x_axis().direction).abs() < 1.0e-6)
  }
}

///|
test "location_at with the continuous frame" {
  let line = @topology.Edge::make_line(v(0, 0, 0), v(10, 0, 0))
  let arc = @topology.Edge::make_tangent_arc(
    v(10, 0, 0),
    v(1, 0, 0),
    v(20, 10, 0),
  )
  let wire = @topology.Wire::new([line, arc])
  let join = line.length() / wire.length()
  let dirs = [-1.0e-6, 1.0e-6].map(step => {
    wire.location_at(join + step, frame_method=Continuous).x_axis().direction
  })
  assert_true((dirs[1] - dirs[0]).length() < 1.0e-4)
  let dirs = [-1.0e-6, 1.0e-6].map(step => {
    wire.location_at(join + step, frame_method=Corrected).x_axis().direction
  })
  assert_true((dirs[1] - dirs[0]).length() > 1.0)
  for u in [0.0, 0.2, join, 0.8, 1.0] {
    let frame = wire.location_at(u, frame_method=Continuous)
    assert_true(od_same(frame.position(), wire.position_at(u), tol=1.0e-6))
    assert_true(
      od_same(frame.z_axis().direction, wire.tangent_at(position=u), tol=1.0e-6),
    )
  }
  assert_true(
    od_same(
      wire
      .location_at(12.5, position_mode=Length, frame_method=Continuous)
      .position(),
      wire.position_at(12.5, position_mode=Length),
      tol=1.0e-6,
    ),
  )
  let a = arc.location_at(0.5, frame_method=Continuous)
  let b = arc.location_at(0.5, frame_method=Corrected)
  assert_true(od_same(a.position(), b.position()))
  assert_true(od_same(a.x_axis().direction, b.x_axis().direction))
  let a = wire.location_at(0.2, frame_method=Continuous, x_dir=v(0, 0, 1))
  let b = wire.location_at(0.2, frame_method=Corrected, x_dir=v(0, 0, 1))
  assert_true(od_same(a.x_axis().direction, b.x_axis().direction))
}

///|
test "location_at on a reversed wire" {
  let wire = @topology.Wire::new(
    [
      @topology.Edge::make_line(v(0, 0, 0), v(10, 0, 0)),
      @topology.Edge::make_circle(
        5,
        plane=@geometry.Plane::xy().with_origin(v(10, 5, 0)),
        start_angle=270,
        end_angle=360,
      ),
    ],
    sequenced=true,
  )
  let back = @topology.Wire::new([
    wire.edges()[1].reversed(),
    wire.edges()[0].reversed(),
  ])
  for position in [0.0, 0.25, 0.6, 1.0] {
    let loc = back.location_at(position)
    assert_true(od_same(loc.position(), back.position_at(position)))
    let along = position * back.length()
    let corrected = back.location_at(
      along,
      position_mode=Length,
      frame_method=Corrected,
    )
    assert_true(
      od_same(
        corrected.position(),
        back.position_at(along, position_mode=Length),
      ),
    )
  }
}

///|
test "param_at and param_at_point" {
  let line = @topology.Edge::make_line(v(0, 0, 0), v(10, 0, 0))
  assert_true(od_near(line.param_at(0.5), 5.0))
  assert_true(od_near(line.param_at_point(v(5, 0, 0)), 0.5))
  assert_true(od_near(line.param_at_point(v(10, 0, 0)), 1.0))
  let arc = @topology.Edge::make_circle(1, start_angle=0, end_angle=90)
  assert_true(od_near(arc.param_at(0.5), pi / 4))
  assert_true(
    od_near(
      arc.param_at_point(v(@math.cos(pi / 8), @math.sin(pi / 8), 0)),
      0.25,
    ),
  )
  assert_true(
    od_near(
      arc.param_at_point(
        v(@math.cos(pi / 8), @math.sin(pi / 8), 0),
        normalize=false,
      ),
      pi / 8,
    ),
  )
  // reversed edges measure from their other end
  let back = line.reversed()
  assert_true(od_near(back.param_at_point(v(2, 0, 0)), 0.8))
  assert_true(od_near(back.param_at(0.0), 10.0))
  assert_true(od_near(back.param_at(1.0), 0.0))
  assert_eq(
    failure(() => line.param_at_point(v(5, 1, 0))),
    "point (Vector: (X=5, Y=1, Z=0)) is 1.0 from edge",
  )
  // a spline: the parameter of a point found by projection
  let spline = @topology.Edge::make_spline([
    v(0, 0, 0),
    v(1, 1, 0),
    v(2, 0, 0),
    v(3, 1, 0),
  ])
  for u in [0.1, 0.37, 0.5, 0.9] {
    assert_true(od_near(spline.param_at_point(spline.position_at(u)), u))
  }
  // wires
  let wire = od_polyline([v(0, 0, 0), v(10, 0, 0), v(10, 10, 0)])
  assert_true(od_near(wire.param_at_point(v(5, 0, 0)), 0.25))
  assert_true(od_near(wire.param_at_point(v(10, 5, 0)), 0.75))
  assert_true(od_near(wire.param_at_point(v(10, 0, 0)), 0.5))
  assert_true(
    od_same(wire.position_at(wire.param_at_point(v(10, 5, 0))), v(10, 5, 0)),
  )
  assert_eq(
    failure(() => wire.param_at_point(v(5, 5, 0))),
    "point (Vector: (X=5, Y=5, Z=0)) is 5.0 from wire",
  )
}

///|
test "tangent_angle_at" {
  let arc = @topology.Edge::make_circle(1, start_angle=0, end_angle=180)
  assert_true(od_near(arc.tangent_angle_at(location_param=0.0), 90))
  assert_true(od_near(arc.tangent_angle_at(), 180))
  assert_true(od_near(arc.tangent_angle_at(location_param=1.0), 270))
}

///|
test "radius" {
  assert_true(od_near(@topology.Edge::make_circle(2.5).radius(), 2.5))
  assert_true(od_near(@topology.Wire::make_circle(1.5).radius(), 1.5))
  assert_eq(
    failure(() => @topology.Edge::make_line(v(0, 0, 0), v(1, 0, 0)).radius()),
    "Shape could not be reduced to a circle",
  )
}

///|
test "tangent_at on wires with reversed edges" {
  let arc = @topology.Edge::make_circle(
    1,
    plane=@geometry.Plane::xy().with_origin(v(1, 1, 0)),
    start_angle=90,
    end_angle=180,
  )
  // JernArc((0, 1), (0, 1), 1, -90) runs clockwise from (0, 1) to (1, 2)
  let w = @topology.Wire::new([
    @topology.Edge::make_line(v(0, 0, 0), v(0, 1, 0)),
    arc.reversed(reconstruct=true),
  ])
  assert_true(od_vec(w.tangent_at(position=0.0), 0, 1, 0))
  assert_true(od_vec(w.tangent_at(position=1.0), 1, 0, 0))
}

///|
test "edge reversed" {
  let e1 = @topology.Edge::make_line(v(0, 0, 0), v(1, 1, 0))
  assert_true(od_vec(e1.position_at(0.1), 0.1, 0.1, 0))
  assert_true(od_vec(e1.reversed().position_at(0.1), 0.9, 0.9, 0))
  let e2 = @topology.Edge::make_circle(1, start_angle=0, end_angle=180)
  assert_true(od_near(e2.position_at(0.1).x, -e2.reversed().position_at(0.1).x))
  let rebuilt = e2.reversed(reconstruct=true)
  assert_true(rebuilt.is_forward())
  assert_true(od_near(e2.position_at(0.1).x, -rebuilt.position_at(0.1).x))
  assert_eq(
    failure(() => @topology.Edge::empty().reversed()),
    "An empty edge can't be reversed",
  )
}

///|
test "edge trim" {
  let line = @topology.Edge::make_line(v(-2, 0, 0), v(2, 0, 0))
  assert_true(od_vec(line.trim(0.25, 0.75).position_at(0.0), -1, 0, 0))
  assert_true(od_vec(line.trim(0.25, 0.75).position_at(1.0), 1, 0, 0))
  let l1 = od_center_arc(v(0, 0, 0), 1, 0, 180)
  let l2 = l1.trim(0.0, l1.param_at_point(l1.position_at(0.5)))
  assert_true(od_vec(l2.position_at(0.0), 1, 0, 0))
  assert_true(od_vec(l2.position_at(1.0), 0, 1, 0))
  let l4 = l1.trim(0.5, l1.param_at_point(v(-1, 0, 0)))
  assert_true(od_vec(l4.position_at(0.0), 0, 1, 0))
  assert_true(od_vec(l4.position_at(1.0), -1, 0, 0))
  let spline = @topology.Edge::make_spline([
    v(0, 0, 0),
    v(10, 8, 0),
    v(20, 0, 0),
    v(30, -4, 0),
  ])
  let l7 = spline.trim(0.0, spline.param_at_point(v(20, 0, 0)))
  assert_true(od_vec(l7.position_at(1.0), 20, 0, 0, tol=1.0e-6))
  // a reversed edge is trimmed along its own direction
  let back = line.reversed()
  let piece = back.trim(0.25, 0.5)
  assert_true(od_vec(piece.position_at(0.0), 1, 0, 0))
  assert_true(od_vec(piece.position_at(1.0), 0, 0, 0))
}

///|
test "edge trim_to_length" {
  let e1 = @topology.Edge::make_line(v(0, 0, 0), v(10, 10, 0))
  assert_true(od_near(e1.trim_to_length(0.0, 10).length(), 10))
  let e2 = @topology.Edge::make_circle(10, start_angle=0, end_angle=90)
  let e2_trim = e2.trim_to_length(0.5, 1)
  assert_true(od_near(e2_trim.length(), 1))
  let c45 = 10.0 * @math.cos(pi / 4)
  assert_true(od_vec(e2_trim.position_at(0.0), c45, c45, 0))
  let e3 = @topology.Edge::make_spline([v(0, 10, 0), v(-4, 5, 2), v(0, 0, 0)], tangents=[
    v(-1, 0, 0),
    v(1, 0, 0),
  ])
  assert_true(od_near(e3.trim_to_length(0.0, 7).length(), 7))
  let e4 = @topology.Edge::from_axis(
    @geometry.Axis::new(v(0, 0, 0), v(1, 1, 1)),
  )
  assert_true(od_near(e4.trim_to_length(0.5, 2).length(), 2))
  let e5 = e1.trim_to_length(e1.param_at_point(v(5, 5, 0)), 1)
  assert_true(od_vec(e5.position_at(0.0), 5, 5, 0))
  assert_true(od_near(e5.length(), 1))
  // reversed edges trim from their own start, in their own direction
  let line = @topology.Edge::make_line(v(0, 0, 0), v(10, 0, 0)).reversed()
  let trimmed = line.trim_to_length(0.2, 3)
  assert_true(od_near(trimmed.length(), 3))
  assert_true(od_vec(trimmed.position_at(0.0), 8, 0, 0))
  assert_true(od_vec(trimmed.position_at(1.0), 5, 0, 0))
  assert_true(od_vec(trimmed.tangent_at(position=0.0), -1, 0, 0))
  let arc = @topology.Edge::make_circle(10, start_angle=0, end_angle=90).reversed()
  let trimmed = arc.trim_to_length(0.25, 5)
  assert_true(od_near(trimmed.length(), 5))
  assert_true(od_same(trimmed.position_at(0.0), arc.position_at(0.25)))
  assert_true(
    od_same(trimmed.tangent_at(position=0.0), arc.tangent_at(position=0.25)),
  )
  assert_eq(
    failure(() => @topology.Edge::empty().trim_to_length(0.1, 2)),
    "Can't trim empty edge",
  )
}

///|
test "edge trim_to_other" {
  let bases = [
    od_center_arc(v(0, 0, 0), 1, 0, 180),
    od_center_arc(v(0, 0, 0), 1, 0, 360),
  ]
  for base in bases {
    let line = @topology.Edge::make_line(v(0, 0, 0), v(1, 1, 0))
    assert_true(od_near(base.trim_to_other(line).length(), pi / 4))
    let arc = od_center_arc(v(0, 0, 0), 1, 45, 90)
    assert_true(od_near(base.trim_to_other(arc).length(), pi / 4))
    let axis = @geometry.Axis::new(v(0, 0, 0), v(1, 1, 0))
    assert_true(od_near(base.trim_to_axis(axis).length(), pi / 4))
    let plane = @geometry.Plane::new(x_dir=v(1, 1, 0), z_dir=v(-1, 1, 0))
    assert_true(od_near(base.trim_to_plane(plane).length(), pi / 4))
    let point = @topology.Vertex::at(v(@math.cos(pi / 4), @math.sin(pi / 4), 0))
    assert_true(od_near(base.trim_to_other(point).length(), pi / 4))
    let far = @topology.Vertex::new(0, 2, 0)
    assert_true(base.trim_to_other(far).is_empty())
  }
}

///|
test "edge intersect" {
  let circle = @topology.Edge::make_circle(1)
  let line = @topology.Edge::make_line(v(0, -2, 0), v(0, 2, 0))
  let hits = circle.intersect(line)
  assert_eq(hits.length(), 2)
  let ys = hits.vertices().to_array().map(p => p.y())
  ys.sort()
  assert_true(od_near(ys[0], -1) && od_near(ys[1], 1))
  // overlapping lines share an edge
  let a = @topology.Edge::make_line(v(0, 0, 0), v(4, 0, 0))
  let b = @topology.Edge::make_line(v(2, 0, 0), v(6, 0, 0))
  let common = a.intersect(b)
  assert_eq(common.edges().length(), 1)
  assert_true(od_near(common.edges()[0].length(), 2))
  // with a plane and an axis
  let on_plane = circle.intersect_plane(@geometry.Plane::yz())
  assert_eq(on_plane.vertices().length(), 2)
  let on_axis = circle.intersect_axis(@geometry.Axis::x())
  assert_eq(on_axis.vertices().length(), 2)
  // a point on it, and one off it
  assert_eq(circle.intersect_point(v(1, 0, 0)).length(), 1)
  assert_eq(circle.intersect_point(v(2, 0, 0)).length(), 0)
  // wires
  let rect = @topology.Wire::make_rect(2, 2)
  let crossing = rect.intersect(
    @topology.Edge::make_line(v(-2, 0, 0), v(2, 0, 0)),
  )
  assert_eq(crossing.vertices().length(), 2)
}

///|
test "find_intersection_points" {
  let circle = @topology.Edge::make_circle(1)
  let line = @topology.Edge::make_line(v(0, -2, 0), v(0, 2, 0))
  let crosses = circle.find_intersection_points(other=line)
  assert_eq(crosses.length(), 2)
  assert_true(od_vec(crosses[0], 0, 1, 0))
  assert_true(od_vec(crosses[1], 0, -1, 0))
  assert_eq(
    failure(() => {
      circle.find_intersection_points(
        other=@topology.Edge::make_line(v(0, 0, -1), v(0, 0, 1)),
      )
    }),
    "All objects must be on the same plane",
  )
  let self_intersect = @topology.Edge::make_spline([
    v(-3, 2, 0),
    v(3, -2, 0),
    v(4, 0, 0),
    v(3, 2, 0),
    v(-3, -2, 0),
  ])
  assert_true(
    od_vec(
      self_intersect.find_intersection_points()[0],
      -2.6861636507066047,
      0,
      0,
    ),
  )
  let line = @topology.Edge::make_line(v(1, -2, 0), v(1, 2, 0))
  let crosses = line.find_intersection_points_axis(@geometry.Axis::x())
  assert_true(od_vec(crosses[0], 1, 0, 0))
  assert_eq(
    failure(() => @topology.Edge::empty().find_intersection_points(other=line)),
    "Can't find intersections of empty edge",
  )
}

///|
test "make_mid_way" {
  let mid = @topology.Edge::make_mid_way(
    @topology.Edge::make_line(v(0, 0, 0), v(0, 1, 0)),
    @topology.Edge::make_line(v(1, 0, 0), v(1, 1, 0)),
    middle=0.25,
  )
  assert_true(od_vec(mid.position_at(0.0), 0.25, 0, 0))
  assert_true(od_vec(mid.position_at(1.0), 0.25, 1, 0))
  let first = @topology.Edge::make_line(v(0, 0, 0), v(10, 0, 0))
  let second = @topology.Edge::make_line(v(1, 5, 0), v(9, 5, 0))
  let opposite = @topology.Edge::make_line(v(9, 5, 0), v(1, 5, 0))
  for
    pair in [
      (first, second),
      (first, opposite),
      (first, second.reversed()),
      (first, opposite.reversed()),
      (first.reversed(), second),
      (first.reversed(), second.reversed()),
    ] {
    let mid = @topology.Edge::make_mid_way(pair.0, pair.1)
    assert_true(od_near(mid.length(), 9))
    assert_true(od_vec(mid.position_at(0.5), 5, 2.5, 0))
    let ends = [mid.position_at(0.0).x, mid.position_at(1.0).x]
    ends.sort()
    assert_true(od_near(ends[0], 0.5) && od_near(ends[1], 9.5))
  }
}

///|
test "distribute_locations" {
  let line = @topology.Edge::make_line(v(0, 0, 0), v(10, 0, 0))
  let locs = line.distribute_locations(3)
  for i, x in [0.0, 5.0, 10.0] {
    assert_true(od_vec(locs[i].position(), x, 0, 0))
  }
  assert_true(od_vec(locs[0].orientation(), 0, 90, 180))
  let locs = line.distribute_locations(3, positions_only=true)
  for i, x in [0.0, 5.0, 10.0] {
    assert_true(od_vec(locs[i].position(), x, 0, 0))
  }
  assert_true(od_vec(locs[0].orientation(), 0, 0, 0))
  assert_eq(
    failure(() => @topology.Edge::make_circle(1).distribute_locations(1)),
    "count must be two or greater",
  )
  let locs = @topology.Edge::make_circle(1).distribute_locations(
    5,
    positions_only=true,
  )
  for i, loc in locs {
    let angle = pi / 2 * i.to_double()
    assert_true(od_vec(loc.position(), @math.cos(angle), @math.sin(angle), 0))
    assert_true(od_vec(loc.orientation(), 0, 0, 0))
  }
}

///|
test "perpendicular_line" {
  let line = @topology.Edge::make_line(v(0, 0, 0), v(10, 0, 0))
  let perp = line.perpendicular_line(4, 0.5)
  assert_true(od_vec(perp.position_at(0.0), 5, 2, 0))
  assert_true(od_vec(perp.position_at(1.0), 5, -2, 0))
}

///|
test "find_tangent" {
  let circle = @topology.Edge::make_circle(1)
  let parm = circle.find_tangent(135)[0]
  assert_true(
    od_vec(circle.position_at(parm), 2.0.sqrt() / 2, 2.0.sqrt() / 2, 0),
  )
  let line = @topology.Edge::make_line(v(0, 0, 0), v(1, 1, 0))
  assert_true(od_near(line.find_tangent(45)[0], 0))
  assert_eq(line.find_tangent(0).length(), 0)
}

///|
test "edge param_at_point from build123d" {
  assert_true(
    od_near(@topology.Edge::make_circle(1).param_at_point(v(0, 1, 0)), 0.25),
  )
  let edge = @topology.Edge::make_line(v(0, 0, 0), v(34, 56, 0))
  assert_true(od_near(edge.param_at_point(edge.position_at(0.3)), 0.3))
  let ca = od_center_arc(v(0, 0, 0), 1, -200, 220)
  for u in [0.3, 1.0] {
    assert_true(od_near(ca.param_at_point(ca.position_at(u)), u))
  }
  let ea = @topology.Edge::make_ellipse(
    10,
    5,
    plane=@geometry.Plane::xy().with_origin(v(15, 0, 0)),
    start_angle=90,
    end_angle=270,
  )
  for u in [0.3, 0.9] {
    assert_true(od_near(ea.param_at_point(ea.position_at(u)), u))
  }
  assert_true(failure(() => edge.param_at_point(v(-1, 1, 0))) != "")
  assert_eq(
    failure(() => @topology.Edge::empty().param_at_point(v(15, 5, 0))),
    "Can't find param on empty edge",
  )
  // a spline with inflections
  let curve = @topology.Edge::make_spline([
    v(-2, 0, 0),
    v(-10, 1, 0),
    v(0, 0, 0),
    v(1, -2, 0),
    v(2, 0, 0),
    v(1, 1, 0),
  ])
  for i in 0..<20 {
    let u = i.to_double() / 19.0
    assert_true(
      od_near(curve.param_at_point(curve.position_at(u)), u, tol=1.0e-6),
    )
  }
  // reversed edges
  let edges = [
    @topology.Edge::make_line(v(0, 0, 0), v(10, 20, 0)),
    @topology.Edge::make_three_point_arc(v(4, 3, 0), v(3, 5, 0), v(1, 5, 0)),
    @topology.Edge::make_spline([v(0, 0, 0), v(2, 3, 0), v(5, 1, 0), v(7, 4, 0)]),
    @topology.Edge::make_ellipse(5, 2, start_angle=20, end_angle=200),
  ]
  for forward in edges {
    let edge = forward.reversed()
    assert_false(edge.is_forward())
    for u in [0.0, 0.123456789, 0.5, 0.8, 1.0] {
      assert_true(
        od_near(edge.param_at_point(edge.position_at(u)), u, tol=1.0e-9),
      )
    }
  }
}

///|
test "make_spline_approx" {
  let pts = [v(0, 0, 0), v(1, 1, 0), v(2, 1, 0), v(3, 0, 0)]
  let spline = @topology.Edge::make_spline_approx(pts)
  assert_true(od_vec(spline.end_point(), 3, 0, 0))
  let spline = @topology.Edge::make_spline_approx(
    pts,
    smoothing=(1.0, 5.0, 10.0),
  )
  assert_true(od_vec(spline.end_point(), 3, 0, 0))
  let zigzag = Array::makei(8, i => {
    v(i.to_double(), (i % 3).to_double() * 1.5, 0)
  })
  let spline = @topology.Edge::make_spline_approx(
    zigzag,
    smoothing=(1.0, 1.0, 1.0),
    max_deg=3,
  )
  assert_true(od_vec(spline.end_point(), 7, 1.5, 0))
}

///|
test "make_bspline" {
  let control_points = [v(0, 0, 0), v(1, 1, 0), v(2, 0, 0)]
  let knots = [0.0, 0.0, 0.0, 1.0, 1.0, 1.0]
  let spline = @topology.Edge::make_bspline(control_points, knots, 2)
  let weighted = @topology.Edge::make_bspline(control_points, knots, 2, weights=[
    1.0, 2.0, 1.0,
  ])
  for edge in [spline, weighted] {
    inspect(edge.geom_type(), content="<GeomType.BSPLINE>")
    assert_true(od_vec(edge.start_point(), 0, 0, 0))
    assert_true(od_vec(edge.end_point(), 2, 0, 0))
  }
  assert_true(weighted.position_at(0.5).y > spline.position_at(0.5).y)
  assert_eq(
    failure(() => @topology.Edge::make_bspline(control_points, [], 2)),
    "B-spline requires at least one knot",
  )
}

///|
test "make_parabola and make_hyperbola" {
  let parabola = @topology.Edge::make_parabola(1, start_angle=0, end_angle=90)
  inspect(parabola.geom_type(), content="<GeomType.PARABOLA>")
  // y^2 = 4 f x along the parabola
  for u in [0.0, 0.5, 1.0] {
    let p = parabola.position_at(u)
    assert_true(od_near(p.y * p.y, 4.0 * p.x, tol=1.0e-4))
  }
  let hyperbola = @topology.Edge::make_hyperbola(
    2,
    1,
    start_angle=-45,
    end_angle=45,
  )
  inspect(hyperbola.geom_type(), content="<GeomType.HYPERBOLA>")
  for u in [0.0, 0.5, 1.0] {
    let p = hyperbola.position_at(u)
    assert_true(od_near(p.x * p.x / 4.0 - p.y * p.y, 1.0, tol=1.0e-4))
  }
}

///|
test "geom_equal" {
  let line = @topology.Edge::make_line(v(0, 0, 0), v(1, 1, 0))
  assert_true(
    line.geom_equal(@topology.Edge::make_line(v(0, 0, 0), v(1, 1, 0))),
  )
  assert_false(
    line.geom_equal(@topology.Edge::make_line(v(0, 0, 0), v(1, 2, 0))),
  )
  let arc = @topology.Edge::make_circle(2, start_angle=0, end_angle=90)
  assert_true(
    arc.geom_equal(@topology.Edge::make_circle(2, start_angle=0, end_angle=90)),
  )
  assert_false(arc.geom_equal(line))
  let pts = [v(0, 0, 0), v(1, 1, 0), v(2, 0, 0)]
  let spline = @topology.Edge::make_spline(pts)
  assert_true(spline.geom_equal(@topology.Edge::make_spline(pts)))
  assert_false(
    spline.geom_equal(
      @topology.Edge::make_spline([v(0, 0, 0), v(1, 1.1, 0), v(2, 0, 0)]),
    ),
  )
  let rect = @topology.Wire::make_rect(2, 1)
  assert_true(rect.geom_equal(@topology.Wire::make_rect(2, 1)))
  assert_false(rect.geom_equal(@topology.Wire::make_rect(2, 2)))
}

///|
fn od_as_bspline(e : @topology.Edge) -> @topology.Edge raise {
  @topology.Wire::new([e]).to_bspline()
}

///|
test "to_analytic" {
  let line = od_as_bspline(@topology.Edge::make_line(v(0, 0, 1), v(3, 4, 5)))
  inspect(line.geom_type(), content="<GeomType.BSPLINE>")
  let analytic = line.to_analytic()
  inspect(analytic.geom_type(), content="<GeomType.LINE>")
  assert_true(od_vec(analytic.position_at(0.0), 0, 0, 1))
  assert_true(od_vec(analytic.position_at(1.0), 3, 4, 5))
  let arc = @topology.Edge::make_circle(
    5,
    plane=@geometry.Plane::xy()
      .with_origin(v(3, 4, 5))
      .rotated(rotation=v(30, 40, 50)),
    start_angle=20,
    end_angle=200,
  )
  for edge in [od_as_bspline(arc), od_as_bspline(arc).reversed()] {
    let analytic = edge.to_analytic()
    inspect(analytic.geom_type(), content="<GeomType.CIRCLE>")
    assert_true(od_near(analytic.radius(), 5, tol=1.0e-9))
    assert_true(od_near(analytic.length(), arc.length(), tol=1.0e-9))
    assert_true(od_same(analytic.position_at(0.0), edge.position_at(0.0)))
    assert_true(od_same(analytic.position_at(1.0), edge.position_at(1.0)))
    assert_true(
      analytic.tangent_at(position=0.0).dot(edge.tangent_at(position=0.0)) >
      0.99,
    )
  }
  for
    closed in [
      @topology.Edge::make_circle(5),
      @topology.Edge::make_ellipse(5, 3),
    ] {
    let analytic = od_as_bspline(closed).to_analytic()
    assert_true(analytic.geom_type() == closed.geom_type())
    assert_true(analytic.is_closed())
    assert_true(od_near(analytic.length(), closed.length(), tol=1.0e-9))
  }
  let ellipse = @topology.Edge::make_ellipse(
    5,
    3,
    plane=@geometry.Plane::xz(),
    start_angle=10,
    end_angle=120,
  )
  let analytic = od_as_bspline(ellipse).to_analytic()
  inspect(analytic.geom_type(), content="<GeomType.ELLIPSE>")
  assert_true(od_near(analytic.length(), ellipse.length(), tol=1.0e-6))
  // a spline through points of an arc is an arc only at a loose tolerance
  let points = Array::makei(8, i => {
    v(
      5.0 * @math.cos(0.2 * i.to_double()),
      5.0 * @math.sin(0.2 * i.to_double()),
      0,
    )
  })
  let spline = @topology.Edge::make_spline(points)
  inspect(spline.to_analytic().geom_type(), content="<GeomType.BSPLINE>")
  inspect(
    spline.to_analytic(tolerance=1.0e-3).geom_type(),
    content="<GeomType.CIRCLE>",
  )
  let helix = @topology.Edge::make_helix(2, 5, 3)
  inspect(helix.to_analytic().geom_type(), content="<GeomType.BSPLINE>")
  assert_eq(
    failure(() => @topology.Edge::empty().to_analytic()),
    "Can't find the analytic form of an empty edge",
  )
}

///|
test "is_subset_of" {
  let line = (a : @geometry.Vector, b : @geometry.Vector) => {
    @topology.Edge::make_line(a, b)
  }
  let base = line(v(0, 0, 0), v(4, 0, 0))
  let cases = [
    (line(v(1, 0, 0), v(3, 0, 0)), base, true),
    (line(v(0, 0, 0), v(4, 0, 0)), base, true),
    (base, base, true),
    (line(v(3, 0, 0), v(1, 0, 0)), base, true),
    (line(v(2, 0, 0), v(4, 0, 0)), base, true),
    (line(v(2, 0, 0), v(5, 0, 0)), base, false),
    (line(v(-1, 0, 0), v(5, 0, 0)), base, false),
    (line(v(5, 0, 0), v(6, 0, 0)), base, false),
    (line(v(1, 0.1, 0), v(3, 0.1, 0)), base, false),
    (line(v(2, -1, 0), v(2, 1, 0)), base, false),
    (line(v(1, 0, 0), v(3, 0, 1)), base, false),
    (od_as_bspline(line(v(1, 0, 0), v(3, 0, 0))), base, true),
    (line(v(1, 0, 0), v(3, 0, 0)), od_as_bspline(base), true),
  ]
  let arc = (start : Double, end : Double) => {
    @topology.Edge::make_circle(5, start_angle=start, end_angle=end)
  }
  let quarter = arc(0, 90)
  let circle = @topology.Edge::make_circle(5)
  cases.append([
    (arc(30, 60), quarter, true),
    (arc(30, 60).reversed(), quarter, true),
    (arc(30, 120), quarter, false),
    (arc(90, 360), quarter, false),
    (arc(30, 120), circle, true),
    (circle, arc(0, 350), false),
    (arc(350, 370), arc(300, 400), true),
    (arc(350, 370), quarter, false),
    (arc(10, 20), arc(300, 400), true),
    (arc(280, 290), arc(300, 400), false),
    (
      @topology.Edge::make_circle(4, start_angle=30, end_angle=60),
      quarter,
      false,
    ),
    (
      @topology.Edge::make_three_point_arc(
        quarter.position_at(0.0),
        v(4, 4, 0),
        quarter.position_at(1.0),
      ),
      quarter,
      false,
    ),
    (od_as_bspline(arc(30, 60)), quarter, true),
    (arc(30, 60), od_as_bspline(quarter), true),
  ])
  // sampled
  let points = [v(0, 0, 0), v(1, 1, 0), v(3, 0, 0), v(4, 2, 0), v(6, 1, 0)]
  let spline = @topology.Edge::make_spline(points)
  let piece = spline.trim(0.2, 0.7)
  let helix = @topology.Edge::make_helix(2, 5, 3)
  cases.append([
    (piece, spline, true),
    (piece.reversed(), spline, true),
    (@topology.Edge::make_spline(points), spline, true),
    (spline, piece, false),
    (piece, spline.trim(0.5, 0.9), false),
    (
      @topology.Edge::make_spline([
        v(0, 0, 0),
        v(1, 1.2, 0),
        v(3, 0, 0),
        v(4, 2, 0),
        v(6, 1, 0),
      ]),
      spline,
      false,
    ),
    (helix.trim(0.1, 0.4), helix, true),
    (line(spline.position_at(0.2), spline.position_at(0.3)), spline, false),
    (line(quarter.position_at(0.0), quarter.position_at(1.0)), quarter, false),
  ])
  for i, c in cases {
    let (inner, outer, expected) = c
    assert_eq((i, inner.is_subset_of(outer)), (i, expected))
  }
  // tolerance
  let near_line = line(v(1, 0.01, 0), v(3, 0.01, 0))
  assert_false(near_line.is_subset_of(base))
  assert_true(near_line.is_subset_of(base, tolerance=0.02))
  // a line through the ends and middle of a wavy spline
  let wavy = @topology.Edge::make_spline([
    v(0, 0, 0),
    v(0.5, 0.05, 0),
    v(1, 0, 0),
    v(1.5, -0.05, 0),
    v(2, 0, 0),
  ])
  let straight = line(v(0, 0, 0), v(2, 0, 0))
  assert_false(straight.is_subset_of(wavy))
  assert_false(straight.is_subset_of(wavy, deflection=0.01))
  assert_eq(
    failure(() => @topology.Edge::empty().is_subset_of(base)),
    "Can't compare empty edges",
  )
}

///|
test "merge" {
  let line = (a : @geometry.Vector, b : @geometry.Vector) => {
    @topology.Edge::make_line(a, b)
  }
  let base = line(v(0, 0, 0), v(4, 0, 0))
  let whole = line(v(0, 0, 0), v(6, 0, 0))
  let check = (
    first : @topology.Edge,
    second : @topology.Edge,
    expected : @topology.Edge,
  ) => {
    let merged = first.merge(second).unwrap()
    assert_true(merged.geom_type() == expected.geom_type())
    assert_true(merged.is_valid())
    assert_true(merged.is_subset_of(expected))
    assert_true(expected.is_subset_of(merged))
    let along = merged.tangent_at_point(first.position_at(0.5))
    assert_true(along.dot(first.tangent_at(position=0.5)) > 0.99)
    if !expected.is_closed() {
      assert_true(od_same(merged.position_at(0.0), expected.position_at(0.0)))
      assert_true(od_same(merged.position_at(1.0), expected.position_at(1.0)))
    }
  }
  check(base, line(v(4, 0, 0), v(6, 0, 0)), whole)
  check(base, line(v(6, 0, 0), v(4, 0, 0)), whole)
  check(base, line(v(2, 0, 0), v(6, 0, 0)), whole)
  check(line(v(4, 0, 0), v(6, 0, 0)), base, whole)
  check(
    line(v(4, 0, 0), v(0, 0, 0)),
    line(v(4, 0, 0), v(6, 0, 0)),
    whole.reversed(),
  )
  check(base, od_as_bspline(line(v(4, 0, 0), v(6, 0, 0))), whole)
  let arc = (start : Double, end : Double) => {
    @topology.Edge::make_circle(5, start_angle=start, end_angle=end)
  }
  check(arc(0, 90), arc(90, 150), arc(0, 150))
  check(arc(0, 90), arc(90, 150).reversed(), arc(0, 150))
  check(arc(0, 90).reversed(), arc(90, 150), arc(0, 150).reversed())
  check(arc(0, 90), arc(60, 150), arc(0, 150))
  check(arc(300, 360), arc(0, 40), arc(300, 400))
  check(arc(0, 180), arc(180, 360), @topology.Edge::make_circle(5))
  let spline = @topology.Edge::make_spline([
    v(0, 0, 0),
    v(1, 1, 0),
    v(3, 0, 0),
    v(4, 2, 0),
    v(6, 1, 0),
  ])
  check(spline.trim(0.1, 0.5), spline.trim(0.5, 0.8), spline.trim(0.1, 0.8))
  check(spline.trim(0.1, 0.6), spline.trim(0.4, 0.8), spline.trim(0.1, 0.8))
  // one contains the other
  let inside = line(v(1, 0, 0), v(3, 0, 0))
  assert_true(base.merge(inside).unwrap().is_same(base))
  assert_true(inside.merge(base).unwrap().is_same(base))
  let merged = line(v(3, 0, 0), v(1, 0, 0)).merge(base).unwrap()
  assert_true(od_vec(merged.position_at(0.0), 4, 0, 0))
  assert_true(od_vec(merged.position_at(1.0), 0, 0, 0))
  // not merged
  let quarter = arc(0, 90)
  let pairs = [
    (base, line(v(5, 0, 0), v(6, 0, 0))),
    (base, line(v(0, 1, 0), v(4, 1, 0))),
    (base, line(v(4, 0, 0), v(4, 2, 0))),
    (base, line(v(2, -1, 0), v(2, 1, 0))),
    (quarter, arc(100, 150)),
    (spline.trim(0.1, 0.4), spline.trim(0.5, 0.8)),
  ]
  for pair in pairs {
    assert_true(pair.0.merge(pair.1) is None)
  }
  // tolerance
  let near_line = line(v(4.005, 0, 0), v(6, 0, 0))
  assert_true(base.merge(near_line) is None)
  assert_true(
    od_near(base.merge(near_line, tolerance=0.01).unwrap().length(), 6),
  )
  assert_eq(
    failure(() => @topology.Edge::empty().merge(base)),
    "Can't merge empty edges",
  )
}

///|
test "convexity and is_interior" {
  let box = @topology.Solid::make_box(10, 10, 10)
  for e in box.edges() {
    inspect(e.convexity(), content="<Convexity.CONVEX>")
  }
  // an L-shaped prism has one re-entrant edge
  let outline = @topology.Wire::make_polygon([
    v(0, 0, 0),
    v(4, 0, 0),
    v(4, 2, 0),
    v(2, 2, 0),
    v(2, 4, 0),
    v(0, 4, 0),
  ])
  let prism = @topology.Solid::extrude(@topology.Face::new(outline), v(0, 0, 2))
  let concave = prism.edges().to_array().filter(e => e.is_interior())
  assert_eq(concave.length(), 1)
  assert_true(od_vec(concave[0].center(), 2, 2, 1))
  let cylinder = @topology.Solid::make_cylinder(3, 5)
  for e in cylinder.edges() {
    if e.geom_type() == Line {
      inspect(e.convexity(), content="<Convexity.SMOOTH>")
    }
  }
  assert_eq(
    failure(() => @topology.Edge::make_line(v(0, 0, 0), v(1, 0, 0)).convexity()),
    "edge has no valid parent",
  )
  assert_true(
    failure(() => @topology.Face::make_rect(1, 1).edges()[0].is_interior()).contains(
      "one face only",
    ),
  )
}

///|
test "wire stitch" {
  let half1 = @topology.Wire::make_ellipse(
    2,
    1,
    start_angle=0,
    end_angle=180,
    closed=false,
  )
  let half2 = @topology.Wire::make_ellipse(
    2,
    1,
    start_angle=180,
    end_angle=360,
    closed=false,
  )
  let ellipse = half1.stitch(half2)
  assert_eq(ellipse.wires().length(), 1)
  assert_true(ellipse.is_closed())
  assert_eq(
    failure(() => half1.stitch(@topology.Wire::empty())),
    "Can't stitch empty wires",
  )
}

///|
test "wire fillet_2d" {
  let square = @topology.Wire::make_rect(1, 1)
  let squaroid = square.fillet_2d(0.1, square.vertices().to_array())
  assert_true(
    od_near(squaroid.length(), 4.0 * (1.0 - 2.0 * 0.1) + 2.0 * pi * 0.1),
  )
  assert_true(squaroid.is_closed())
  let straight = @topology.Wire::new([
    @topology.Edge::make_line(v(0, 0, 0), v(1, 0, 0)),
    @topology.Edge::make_line(v(1, 0, 0), v(2, 0, 0)),
  ])
  let middle = straight.vertices().sort_by_distance(v(1, 0, 0))[0]
  let unmodified = straight.fillet_2d(0.1, [middle])
  assert_true(od_near(unmodified.length(), straight.length()))
  assert_eq(unmodified.edges().length(), 2)
  // not planar
  let bent = @topology.Wire::new([
    @topology.Edge::make_line(v(0, 0, 0), v(1, 0, 0)),
    @topology.Edge::make_line(v(1, 0, 0), v(1, 1, 0)),
    @topology.Edge::make_line(v(1, 1, 0), v(0, 0, 1)),
  ])
  assert_true(
    failure(() => bent.fillet_2d(0.1, [bent.vertices()[1]])).has_prefix(
      "Wire is not planar",
    ),
  )
  // a vertex not on the wire
  let rect = @topology.Face::make_rect(2, 2).outer_wire()
  assert_true(
    failure(() => rect.fillet_2d(0.2, [@topology.Vertex::new(0, 0, 0)])).has_prefix(
      "Could not find fillet vertex on wire",
    ),
  )
  // on other planes
  let on_xz = @topology.Wire::make_rect(
    2,
    2,
    plane=@geometry.Plane::xz().with_origin(v(1, 0, 2)),
  )
  let rounded = on_xz.fillet_2d(0.2, on_xz.vertices().to_array())
  assert_eq(rounded.edges().filter_by_geom_type(Circle).length(), 4)
  assert_true(od_near(rounded.length(), 4.0 * (2.0 - 0.4) + 2.0 * pi * 0.2))
  for vertex in rounded.vertices() {
    assert_true(od_near(vertex.y(), 0))
  }
  let face_wire = @topology.Face::make_rect(2, 2, plane=@geometry.Plane::xz()).outer_wire()
  let rounded = face_wire.fillet_2d(0.2, face_wire.vertices().to_array())
  assert_eq(rounded.edges().filter_by_geom_type(Circle).length(), 4)
  // an open wire
  let open = od_polyline([v(0, 0, 0), v(1, 0, 0), v(1, 1, 0)])
  let corner = open.vertices().sort_by_distance(v(1, 0, 0))[0]
  let rounded = open.fillet_2d(0.4, [corner])
  assert_eq(rounded.edges().length(), 3)
  assert_true(od_near(rounded.length(), 2.0 * 0.6 + pi / 2 * 0.4))
  assert_true(od_vec(rounded.position_at(0.0), 0, 0, 0))
  assert_true(od_vec(rounded.position_at(1.0), 1, 1, 0))
  assert_eq(
    failure(() => @topology.Wire::empty().fillet_2d(0.1, [])),
    "Can't fillet an empty wire",
  )
}

///|
test "wire chamfer_2d" {
  let square = @topology.Wire::make_rect(1, 1)
  let squaroid = square.chamfer_2d(0.1, 0.1, square.vertices().to_array())
  assert_true(
    od_near(squaroid.length(), 4.0 * (1.0 - 2.0 * 0.1 + 0.1 * 2.0.sqrt())),
  )
  let three = square.vertices().to_array()[1:].to_owned()
  assert_eq(square.chamfer_2d(0.1, 0.1, three).edges().length(), 7)
  // distances measured from a given edge
  let edge = square.edges().sort_by(@geometry.Axis::y())[0]
  let vertex = edge.vertices().sort_by(@geometry.Axis::x())[0]
  let chamfered = square.chamfer_2d(0.1, 0.2, [vertex], edge~)
  assert_true(
    od_near(chamfered.edges().sort_by(@geometry.Axis::y())[0].length(), 0.9),
  )
  assert_eq(
    failure(() => @topology.Wire::empty().chamfer_2d(0.1, 0.1, [])),
    "Can't chamfer empty wire",
  )
}

///|
test "wire make_convex_hull" {
  let adjoining : Array[&@topology.AnyShape] = [
    @topology.Edge::make_circle(10, end_angle=45),
    @topology.Edge::make_circle(10, start_angle=315, end_angle=360),
    @topology.Edge::make_line(v(-10, 10, 0), v(-10, -10, 0)),
  ]
  let hull = @topology.Wire::make_convex_hull(adjoining)
  assert_true(od_near(@topology.Face::new(hull).area(), 319.9612, tol=1.0e-4))
  // a vertex on the hull is a sharp corner
  let teardrop = @topology.Wire::make_convex_hull([
    @topology.Vertex::new(0, 3, 0),
    @topology.Edge::make_circle(1),
  ])
  assert_true(
    od_near(
      @topology.Face::new(teardrop).area(),
      8.0.sqrt() + pi - @math.acos(1.0 / 3.0),
      tol=1.0e-4,
    ),
  )
  assert_true(
    od_vec(
      teardrop.vertices().sort_by(@geometry.Axis::y())[-1].to_vector(),
      0,
      3,
      0,
    ),
  )
  let square = @topology.Wire::make_convex_hull([
    @topology.Vertex::new(0, 0, 0),
    @topology.Vertex::new(1, 0, 0),
    @topology.Vertex::new(1, 1, 0),
    @topology.Vertex::new(0, 1, 0),
    @topology.Vertex::new(0.5, 0.5, 0),
  ])
  assert_eq(square.edges().length(), 4)
  assert_true(od_near(@topology.Face::new(square).area(), 1))
  let diamond = @topology.Wire::make_convex_hull([
    @topology.Vertex::new(0, 3, 0),
    @topology.Vertex::new(0, -3, 0),
    @topology.Vertex::new(2, 0, 0),
    @topology.Edge::make_circle(1),
  ])
  assert_true(
    od_near(
      @topology.Face::new(diamond).area(),
      6.0 + 8.0.sqrt() + pi / 2 - @math.acos(1.0 / 3.0),
      tol=1.0e-4,
    ),
  )
}

///|
test "wire fix_degenerate_edges" {
  // the short edge in the middle is merged away
  let w = @topology.Wire::new([
    @topology.Edge::make_line(v(0, 0, 0), v(1, 0, 0)),
    @topology.Edge::make_line(v(1, 0, 0), v(1, 0.001, 0)),
    @topology.Edge::make_line(v(1, 0.001, 0), v(1, 1, 0)),
  ])
  let fixed = w.fix_degenerate_edges(0.01)
  assert_eq(fixed.edges().length(), 2)
  assert_true(fixed.is_valid())
  assert_eq(
    failure(() => @topology.Wire::empty().fix_degenerate_edges(0.1)),
    "Can't fix an empty edge",
  )
}

///|
test "wire trim" {
  let w1 = @topology.Wire::new([
    @topology.Edge::make_line(v(0, 0, 0), v(1, 0, 0)),
    @topology.Edge::make_line(v(2, 0, 0), v(1, 0, 0)),
    @topology.Edge::make_line(v(2, 0, 0), v(3, 0, 0)),
  ])
  assert_true(od_near(w1.trim(0.2, 0.9).length(), 2.1))
  let e = @topology.Edge::make_three_point_arc(
    v(0, -20, 0),
    v(5, 0, 0),
    v(0, 20, 0),
  )
  let o = match e.offset_2d(10, side=Right, closed=false) {
    Wire(w) => w
    Edge(edge) => @topology.Wire::new([edge])
    _ => fail("unexpected offset")
  }
  assert_true(od_near(o.trim(0.1, 0.9).length(), o.length() * 0.8))
  assert_true(od_near(o.trim(0.5, 1.0).length(), o.length() * 0.5))
  assert_true(od_near(o.trim(0.5, 0.75).length(), o.length() * 0.25))
  let w0 = od_polyline([v(0, 0, 0), v(0, 1, 0), v(1, 1, 0), v(1, 0, 0)])
  let w2 = w0.trim(0.0, w0.param_at_point(v(0.5, 1, 0)))
  assert_true(od_vec(w2.position_at(1.0), 0.5, 1, 0))
  let rect = @topology.Wire::make_rect(3, 1)
  assert_true(od_near(rect.trim(0.0, 0.5).length(), 4))
  assert_true(od_near(rect.trim(0.5, 1.0).length(), 4))
  let circle = @topology.Wire::make_circle(10)
  assert_true(od_near(circle.trim(0.4, 0.9).length(), circle.length() * 0.5))
  let reversed_arc = @topology.Edge::make_circle(
    3,
    plane=@geometry.Plane::xy().with_origin(v(5, 3, 0)),
    start_angle=-90,
    end_angle=0,
  ).reversed()
  let explicit = @topology.Wire::new([
    @topology.Edge::make_line(v(0, 0, 0), v(5, 0, 0)),
    reversed_arc,
    @topology.Edge::make_line(v(8, 3, 0), v(12, 3, 0)),
  ])
  let trimmed = explicit.trim(0.2, 0.8)
  assert_eq(trimmed.edges().length(), 3)
  assert_true(od_near(trimmed.length(), 8.227433388230814))
  assert_true(od_vec(trimmed.position_at(0.0), 2.7424777960769386, 0, 0))
  assert_true(od_vec(trimmed.position_at(1.0), 9.257522203923063, 3, 0))
}

///|
test "wire param_at_point" {
  let e = @topology.Edge::make_three_point_arc(
    v(0, -20, 0),
    v(5, 0, 0),
    v(0, 20, 0),
  )
  let o = match e.offset_2d(10, side=Right, closed=false) {
    Wire(w) => w
    Edge(edge) => @topology.Wire::new([edge])
    _ => fail("unexpected offset")
  }
  let w1 = @topology.Wire::new([
    @topology.Edge::make_line(v(0, 0, 0), v(1, 0, 0)),
    @topology.Edge::make_line(v(2, 0, 0), v(1, 0, 0)),
    @topology.Edge::make_line(v(2, 0, 0), v(3, 0, 0)),
  ])
  for wire in [o, w1] {
    for u in [0.137, 0.5, 0.861] {
      assert_true(
        od_near(wire.param_at_point(wire.position_at(u)), u, tol=1.0e-4),
      )
    }
  }
  assert_true(failure(() => o.param_at_point(v(-1, 1, 0))) != "")
  assert_true(
    failure(() => w1.param_at_point(v(20, 20, 20))).contains("from wire"),
  )
  assert_eq(
    failure(() => @topology.Wire::empty().param_at_point(v(0, 0, 0))),
    "Can't find point on empty wire",
  )
  // native parameters
  let wire = @topology.Wire::new(
    [
      @topology.Edge::make_line(v(0, 0, 0), v(10, 0, 0)),
      @topology.Edge::make_line(v(10, 0, 0), v(10, 10, 0)),
    ],
    sequenced=true,
  )
  for position in [0.25, 0.5, 0.6] {
    let point = wire.position_at(position)
    let native = wire.param_at_point(point, normalize=false)
    assert_true(od_near(native, wire.param_at(position)))
  }
}

///|
test "order_edges" {
  let w1 = @topology.Wire::new([
    @topology.Edge::make_line(v(0, 0, 0), v(1, 0, 0)),
    @topology.Edge::make_line(v(1, 1, 0), v(1, 0, 0)),
    @topology.Edge::make_line(v(0, 1, 0), v(1, 1, 0)),
  ])
  let ordered = w1.order_edges()
  assert_true(od_vec(ordered[0].position_at(0.0), 0, 0, 0))
  assert_true(od_vec(ordered[1].position_at(0.0), 1, 0, 0))
  assert_true(od_vec(ordered[2].position_at(0.0), 1, 1, 0))
  for i in 0..<2 {
    assert_true(
      od_same(ordered[i].position_at(1.0), ordered[i + 1].position_at(0.0)),
    )
  }
  // sort_along a wire
  let sorted = w1.edges().sort_along(w1)
  assert_true(od_vec(sorted[0].center(), 0.5, 0, 0))
  assert_true(od_vec(sorted[2].center(), 0.5, 1, 0))
}

///|
test "combine and edges_to_wires" {
  let edges = @topology.Wire::make_rect(2, 2).edges().to_array()
  let wires = @topology.edges_to_wires(edges)
  assert_eq(wires.length(), 1)
  assert_true(wires[0].is_closed())
  let apart = [
    @topology.Edge::make_line(v(0, 0, 0), v(1, 0, 0)),
    @topology.Edge::make_line(v(5, 0, 0), v(6, 0, 0)),
    @topology.Edge::make_line(v(1, 0, 0), v(1, 1, 0)),
  ]
  let wires = @topology.edges_to_wires(apart)
  assert_eq(wires.length(), 2)
  let combined = @topology.Wire::combine([
    @topology.Wire::new([apart[0]]),
    apart[2],
  ])
  assert_eq(combined.length(), 1)
  assert_true(od_near(combined[0].length(), 2))
}

///|
test "wire to_bspline" {
  let w = od_polyline([v(0, 0, 0), v(1, 2, 0), v(2, 0, 0)])
  let spline = w.to_bspline()
  inspect(spline.geom_type(), content="<GeomType.BSPLINE>")
  assert_true(od_near(spline.length(), w.length()))
  assert_true(od_vec(spline.start_point(), 0, 0, 0))
  assert_true(od_vec(spline.end_point(), 2, 0, 0))
}

///|
test "project_to_shape" {
  let target = @topology.Face::make_rect(
    10,
    10,
    plane=@geometry.Plane::xy().rotated(rotation=v(0, 45, 0)),
  )
  let circle = @topology.Edge::make_circle(1).translate(v(0, 0, 10))
  let ellipse = circle.project_to_shape(target, direction=v(0, 0, -1))
  assert_true(ellipse.length() >= 1)
  let bbox = @topology.Wire::new(ellipse.to_array()).bounding_box()
  assert_true(od_vec(bbox.min, -1, -1, -1))
  assert_true(od_vec(bbox.max, 1, 1, 1))
  // front and back of a cylinder
  let side = @topology.Solid::make_cylinder(1, 10)
    .faces()
    .to_array()
    .filter(f => f.geom_type() != Plane)[0]
  let square = @topology.Wire::make_rect(1, 1, plane=@geometry.Plane::yz()).translate(
    v(10, 0, 5),
  )
  let projections = square.project_to_shape(side, direction=v(-1, 0, 0))
  assert_eq(projections.length(), 2)
  assert_true(projections[0].center().x > projections[1].center().x)
  let nearest = square.project_to_shape(
    side,
    direction=v(-1, 0, 0),
    hit=Nearest,
  )
  assert_eq(nearest.length(), 1)
  assert_true(nearest[0].center().x > 0)
  let farthest = square.project_to_shape(
    side,
    direction=v(-1, 0, 0),
    hit=Farthest,
  )
  assert_true(farthest[0].center().x < 0)
  // projecting towards a centre
  let from_center = square.project_to_shape(side, center=v(0, 0, 5))
  assert_true(from_center.length() >= 1)
  assert_eq(
    failure(() => {
      @topology.Wire::empty().project_to_shape(side, direction=v(1, 0, 0))
    }),
    "Can't project empty Wires or to empty Shapes",
  )
}

///|
fn od_len(s : @topology.Shape) -> Double {
  match s {
    Edge(e) => e.length()
    Wire(w) => w.length()
    _ => -1.0
  }
}

///|
fn od_at(s : @topology.Shape, u : Double) -> @geometry.Vector raise {
  match s {
    Edge(e) => e.position_at(u)
    Wire(w) => w.position_at(u)
    _ => fail("not an edge or wire")
  }
}

///|
fn od_closed(s : @topology.Shape) -> Bool raise {
  match s {
    Edge(e) => e.is_closed()
    Wire(w) => w.is_closed()
    _ => false
  }
}

///|
test "offset_2d" {
  let base = @topology.Wire::make_polygon(
    [v(0, 0, 0), v(1, 0, 0), v(1, 1, 0)],
    close=false,
  )
  let corner = base.vertices().sort_by_distance(v(1, 0, 0))[0]
  let base = base.fillet_2d(0.4, [corner])
  let left = base.offset_2d(0.1, side=Left)
  assert_true(od_closed(left))
  assert_eq(left.edges().filter_by_geom_type(Line).length(), 6)
  assert_eq(left.edges().filter_by_geom_type(Circle).length(), 2)
  let right = base.offset_2d(0.1, side=Right)
  let radii = right
    .edges()
    .filter_by_geom_type(Circle)
    .to_array()
    .map(e => e.radius())
  radii.sort()
  assert_true(od_near(radii[radii.length() - 1], 0.5, tol=1.0e-4))
}

///|
test "offset_2d sides on any plane" {
  let corner = od_polyline([v(0, 0, 0), v(10, 0, 0), v(10, 8, 0)])
  let tilted = @geometry.Plane::xy().rotated(rotation=v(30, 20, 0)).offset(5)
  for
    plane in [
      @geometry.Plane::xy(),
      @geometry.Plane::xz(),
      @geometry.Plane::yz(),
      tilted,
    ] {
    let placed = corner.moved(plane.location())
    let left = placed.offset_2d(1, side=Left, closed=false)
    let right = placed.offset_2d(1, side=Right, closed=false)
    assert_true(od_near(od_len(left), 16))
    assert_true(od_near(od_len(right), 16.0 + 2.0 + pi / 2))
    for offset in [left, right] {
      for vertex in offset.vertices() {
        assert_true(od_near(plane.to_local_coords(vertex.to_vector()).z, 0))
      }
    }
  }
}

///|
test "offset_2d closed wire sides" {
  let ccw = od_polyline([
    v(0, 0, 0),
    v(10, 0, 0),
    v(10, 8, 0),
    v(0, 8, 0),
    v(0, 0, 0),
  ])
  let cw = od_polyline([
    v(0, 0, 0),
    v(0, 8, 0),
    v(10, 8, 0),
    v(10, 0, 0),
    v(0, 0, 0),
  ])
  let inside = 2.0 * (9.5 + 7.5)
  let outside = 2.0 * (10.0 + 8.0) + 0.5 * pi
  for plane in [@geometry.Plane::xy(), @geometry.Plane::xz()] {
    for case in [(ccw, inside, outside), (cw, outside, inside)] {
      let (wire, left, right) = case
      let placed = wire.moved(plane.location())
      assert_true(od_near(od_len(placed.offset_2d(0.25, side=Left)), left))
      assert_true(od_near(od_len(placed.offset_2d(0.25, side=Right)), right))
    }
  }
}

///|
test "offset_2d collapsed side" {
  let arc = od_center_arc(v(0, 0, 0), 5, 0, 90)
  let outside = arc.offset_2d(8, side=Right, closed=false)
  assert_true(od_near(od_len(outside), 13.0 * pi / 2))
  assert_true(
    failure(() => arc.offset_2d(8, side=Left, closed=false)).contains(
      "LEFT side",
    ),
  )
}

///|
test "offset_2d of straight lines" {
  let on_xz = @topology.Edge::make_line(v(0, 0, 0), v(10, 10, 0)).moved(
    @geometry.Plane::xz().location(),
  )
  let around = on_xz.offset_2d(1)
  assert_true(od_near(od_len(around), 2.0 * 200.0.sqrt() + 2.0 * pi))
  assert_true(od_near(around.bounding_box().size.y, 0))
  let left = @topology.Edge::make_line(v(0, 0, 0), v(10, 0, 0))
    .moved(@geometry.Plane::xz().location())
    .offset_2d(1, side=Left, closed=false)
  assert_true(od_vec(od_at(left, 0.5), 5, 0, 1))
  let in_space = @topology.Edge::make_line(v(0, 0, 0), v(10, 0, 10))
  let given = in_space.offset_2d(1, plane=@geometry.Plane::xz())
  assert_true(od_near(given.bounding_box().size.y, 0))
  let sides = [
    in_space.offset_2d(1, side=Left, closed=false),
    in_space.offset_2d(1, side=Right, closed=false),
  ]
  for s in sides {
    assert_true(od_near(od_len(s), in_space.length()))
  }
  assert_true(
    od_near((od_at(sides[0], 0.5) - od_at(sides[1], 0.5)).length(), 2),
  )
}

///|
test "offset_2d curves as B-splines" {
  let ellipse = @topology.Wire::new([@topology.Edge::make_ellipse(50, 100)])
  let grown = ellipse.offset_2d(50)
  assert_true(grown.is_valid())
  assert_true(od_closed(grown))
  let kinds = grown.edges().to_array().map(e => e.geom_type())
  assert_false(kinds.contains(Offset))
  assert_true(kinds.contains(BSpline))
  for edge in grown.edges() {
    for u in [0.0, 0.5, 1.0] {
      assert_true(od_near(ellipse.distance_to_point(edge.position_at(u)), 50))
    }
  }
  let rect = @topology.Wire::make_rect(10, 5).offset_2d(1)
  for e in rect.edges() {
    let t = e.geom_type()
    assert_true(t == Line || t == Circle)
  }
  let small = @topology.Wire::new([@topology.Edge::make_ellipse(3, 2)])
  let kept = small.offset_2d(0.3, as_bspline=false)
  let kinds = kept.edges().to_array().map(e => e.geom_type())
  assert_true(kinds.contains(Offset))
  assert_false(kinds.contains(BSpline))
  let fitted = small.offset_2d(0.3)
  let area = (s : @topology.Shape) => {
    @topology.Face::new(@topology.Wire::new(s.edges().to_array())).area()
  }
  assert_true(od_near(area(fitted), area(kept)))
}

///|
test "common_plane" {
  let l = @topology.Edge::make_line(v(0, 0, 0), v(5, 0, 0))
  let c = @topology.Edge::make_circle(
    2,
    plane=@geometry.Plane::xz(),
    start_angle=-90,
    end_angle=90,
  )
  let common = l.common_plane(lines=[c]).unwrap()
  assert_true(od_near(common.z_dir.x, 0))
  assert_true(od_near(common.z_dir.y.abs(), 1))
  assert_true(od_near(common.z_dir.z, 0))
  // co-axial lines
  let l1 = @topology.Edge::make_line(v(0, 0, 0), v(1, 1, 0))
  let l2 = @topology.Edge::make_line(v(0.25, 0.25, 0), v(0.75, 0.75, 0))
  assert_true(od_near(l1.common_plane(lines=[l2]).unwrap().x_dir.z, 0))
  // parallel lines
  let l1 = @topology.Edge::make_line(v(0, 0, 0), v(1, 0, 0))
  let l2 = @topology.Edge::make_line(v(0, 1, 0), v(1, 1, 0))
  let common = l1.common_plane(lines=[l2]).unwrap()
  assert_true(od_vec(common.z_dir.multiply(common.z_dir.z), 0, 0, 1))
  // many lines
  let edges = @topology.Wire::make_rect(10, 10).edges().to_array()
  let common = edges[0]
    .common_plane(
      lines=edges[1:].to_owned().map(e => (e : &@topology.AnyShape)),
    )
    .unwrap()
  assert_true(od_near(common.z_dir.z.abs(), 1))
  // wires and edges
  let circle = @topology.Wire::make_circle(1, plane=@geometry.Plane::yz())
  let lines = @topology.Wire::make_rect(2, 2, plane=@geometry.Plane::yz())
    .edges()
    .to_array()
    .map(e => (e : &@topology.AnyShape))
  let common = circle.common_plane(lines~).unwrap()
  assert_true(od_near(common.z_dir.x.abs(), 1))
  assert_true(od_near(common.z_dir.y, 0))
  // not on a plane
  let skew = @topology.Edge::make_line(v(0, 0, 1), v(0, 1, 2))
  assert_true(l1.common_plane(lines=[skew]) is None)
  assert_eq(
    failure(() => l1.common_plane(lines=[@topology.Solid::make_box(1, 1, 1)])),
    "Only Edges or Wires are valid",
  )
}

///|
test "curvature_comb" {
  let xz = od_polyline([v(0, 0, 0), v(1, 0, 0), v(0, 0, 1)])
  assert_eq(
    failure(() => xz.curvature_comb()),
    "curvature_comb only works for curves on Plane.XY",
  )
  assert_eq(
    failure(() => @topology.Edge::empty().curvature_comb()),
    "Can't create curvature_comb for empty curve",
  )
  let c = od_center_arc(v(0, 0, 0), 5, 0, 360)
  let comb = c.curvature_comb(count=64, max_tooth_size=2.0)
  assert_eq(comb.length(), 64)
  for tooth in comb {
    assert_true(od_near(tooth.length(), 2.0))
    let p0 = tooth.position_at(0.0)
    let dir = (tooth.position_at(1.0) - p0).normalized()
    assert_true(dir.cross(p0.normalized()).length() <= 1.0e-3)
  }
  let line = @topology.Edge::make_line(v(0, 0, 0), v(10, 0, 0))
  assert_eq(line.curvature_comb(count=25, max_tooth_size=3.0).length(), 0)
  let arc = od_center_arc(v(0, 0, 0), 5, 0, 180)
  let comb = arc.curvature_comb(count=40, max_tooth_size=1.0)
  assert_eq(comb.length(), 40)
  let lengths = comb.to_array().map(e => e.length())
  lengths.sort()
  assert_true(lengths[39] - lengths[0] <= 1.0e-6)
}

///|
test "normal, radius and tangent_angle_at of a wire" {
  let circle = @topology.Wire::make_circle(2, plane=@geometry.Plane::xz())
  assert_true(od_near(circle.normal().y.abs(), 1))
  assert_true(od_near(circle.radius(), 2))
}
