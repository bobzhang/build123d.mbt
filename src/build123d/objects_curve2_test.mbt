// build123d's tests of ConstrainedArcs / ConstrainedLines
// (test_constrained_arcs.py, test_constrained_lines.py), DoubleTangentArc,
// EllipticalStartArc and IntersectingLine (test_build_line.py),
// BlendCurve (test_blendcurve.py) and Airfoil (test_airfoil.py).

///|
fn c2_tan(s : &@topology.AnyShape) -> @topology.Tangent raise {
  @topology.Tangent::of(s)
}

///|
fn[T] c2_err(f : () -> T raise) -> String {
  try {
    ignore(f())
    ""
  } catch {
    @geometry.ValueError(m) => m
    e => "\{e}"
  }
}

///|
test "ConstrainedArcs" {
  let unit_circle = @topology.Edge::make_circle(1.0)
  let y_axis : @topology.Tangent = OnAxis(@geometry.Axis::y(), Unqualified)
  let arcs = @build123d.ConstrainedArcs(
    [c2_tan(unit_circle), y_axis],
    radius=1.0,
  )
  inspect(arcs.edges().length(), content="4")
  let axis_centered = @build123d.ConstrainedArcs(
    [c2_tan(@build123d.Line((0.0, 0.0), (4.0, 0.0)))],
    radius=1.0,
    center_on=@topology.Edge::from_axis(@geometry.Axis::y()),
  )
  inspect(axis_centered.edges().length(), content="2")
  let drawing = @build123d.BuildLine(l => {
    l.add(
      @build123d.ConstrainedArcs([c2_tan(unit_circle), y_axis], radius=1.0, selector=a => {
        let groups = a.group_by(axis=@geometry.Axis::y())
        groups[groups.length() - 1]
      }),
    )
  })
  inspect(drawing.edges().length(), content="2")
  inspect(
    c2_err(() => {
      @build123d.ConstrainedArcs([c2_tan(unit_circle), y_axis], radius=1.0, selector=l => {
        l.filter_by_geom_type(Line)
      })
    }),
    content="selector must return an Edge or list of Edges, not None",
  )
  // test correct trimming in _make_2tan_on_arcs
  let c1 = @build123d.CenterArc((0.0, 20.0), 20, -90, 90)
  let ln2 = @build123d.Line(c1.position_at(1.0), v3(10, 20, 0))
  let ln3 = @build123d.Line(v3(10, 10, 0), ln2.position_at(1.0))
  let ln4 = @build123d.ConstrainedArcs([c2_tan(c1), c2_tan(ln2)], center_on=ln3)
  let lowest = ln4.vertices().sort_by(@geometry.Axis::y())[0]
  assert_true(c1.distance_to(lowest) < 1.0e-6)
}

///|
fn v3(x : Double, y : Double, z : Double) -> @geometry.Vector {
  @geometry.Vector::new(x, y, z)
}

///|
test "ConstrainedLines" {
  let unit_circle = @topology.Edge::make_circle(1.0)
  let y_axis : @topology.Tangent = OnAxis(@geometry.Axis::y(), Unqualified)
  let lines = @build123d.ConstrainedLines(
    c2_tan(unit_circle),
    y_axis,
    direction=v3(1, 1, 0),
  )
  inspect(lines.edges().length(), content="2")
  let drawing = @build123d.BuildLine(l => {
    l.add(
      @build123d.ConstrainedLines(
        c2_tan(unit_circle),
        y_axis,
        direction=v3(1, 1, 0),
        selector=l => {
          let sorted = l.sort_by(@geometry.Axis::y())
          @topology.ShapeList::new([sorted[sorted.length() - 1]])
        },
      ),
    )
  })
  inspect(drawing.edges().length(), content="1")
  inspect(
    c2_err(() => {
      @build123d.ConstrainedLines(
        c2_tan(unit_circle),
        y_axis,
        direction=v3(1, 1, 0),
        selector=l => l.filter_by_geom_type(Circle),
      )
    }),
    content="selector must return an Edge or list of Edges, not None",
  )
}

///|
test "DoubleTangentArc" {
  let l1 = @build123d.Line((10.0, 0.0), (30.0, 20.0))
  let l2 = @build123d.DoubleTangentArc((0.0, 5.0), (1.0, 0.0), l1)
  let (_, p1, p2) = l1.distance_to_with_closest_points(l2)
  assert_true((p1 - p2).length() < 1.0e-5)
  assert_true(
    (l1.tangent_at_point(p1) - l2.tangent_at_point(p2)).length() < 1.0e-5,
  )
  let l3 = @build123d.Line((10.0, 0.0), (20.0, -10.0))
  let l4 = @build123d.DoubleTangentArc((0.0, 0.0), (1.0, 0.0), l3)
  let (_, p1, p2) = l3.distance_to_with_closest_points(l4)
  assert_true((p1 - p2).length() < 1.0e-5)
  assert_true(
    (l3.tangent_at_point(p1) - l4.tangent_at_point(p2)).length() < 1.0e-5,
  )
  let l5 = @build123d.Polyline([(20.0, -10.0), (10.0, 0.0), (20.0, 10.0)])
  let l6 = @build123d.DoubleTangentArc((0.0, 0.0), (1.0, 0.0), l5, keep=Bottom)
  let (_, p1, p2) = l5.distance_to_with_closest_points(l6)
  assert_true((p1 - p2).length() < 1.0e-5)
  assert_true(
    (l5.tangent_at_point(p1) + l6.tangent_at_point(p2)).length() < 1.0e-5,
  )
  let l9 = @build123d.EllipticalCenterArc(
    (15.0, 0.0),
    10,
    5,
    start_angle=90,
    arc_size=180,
  )
  inspect(
    c2_err(() => {
      @build123d.DoubleTangentArc(
        (0.0, 0.0, 0.0),
        (1.0, 0.0, 0.0),
        l9,
        keep=Both,
      )
    }),
    content="Only the TOP or BOTTOM options are supported not <Keep.BOTH>",
  )
  inspect(
    c2_err(() => {
      @build123d.DoubleTangentArc((0.0, 0.0, 0.0), (0.0, 0.0, 1.0), l9)
    }),
    content="DoubleTangentArc only works on a single plane",
  )
  let l11 = @build123d.Line((10.0, 0.0), (20.0, 0.0))
  inspect(
    c2_err(() => {
      @build123d.DoubleTangentArc((0.0, 0.0, 0.0), (1.0, 0.0, 0.0), l11)
    }),
    content="OcctError: No double tangent arcs found",
  )
}

///|
test "EllipticalStartArc" {
  let a = @build123d.EllipticalStartArc(
    (1.0, 1.0),
    (0.0, 1.0),
    3,
    1,
    90,
    major_axis_dir=v3(1, 1, 0),
  )
  assert_true(at(a.as_edge().arc_center(), -1.2360679775, -0.7888543819998, 0))
  let b = @build123d.EllipticalStartArc(
    (0.0, 1.0),
    (-1.0, 0.0),
    5,
    1,
    180,
    start_angle=90,
  )
  assert_true(at(b.as_edge().arc_center(), 0, 0, 0))
  assert_true(at(b.position_at(1.0), 0, -1, 0))
  inspect(
    c2_err(() => @build123d.EllipticalStartArc((0.0, 0.0), (1.0, 0.0), 5, 3, 90)),
    content="Either start_angle or major_axis_dir must be provided",
  )
  let c = @build123d.EllipticalStartArc(
    (1.0, 1.0),
    (0.0, 1.0),
    3,
    1,
    -45,
    start_angle=45,
  )
  assert_true(c.length() < 5.0)
  // limits
  let stop = @build123d.Line((3.0, -5.0), (3.0, 5.0))
  let arc = @build123d.EllipticalStartArc(
    (0.0, 0.0),
    (1.0, 0.0),
    4,
    2,
    0,
    start_angle=270,
    limit=stop,
  )
  assert_true(at(arc.position_at(0.0), 0, 0, 0))
  assert_true(at(arc.position_at(1.0), 3, 2.0 - 1.75.sqrt(), 0))
  assert_true(at(arc.tangent_at(position=0.0), 1, 0, 0))
  let by_angle = @build123d.EllipticalStartArc(
    (0.0, 0.0),
    (1.0, 0.0),
    4,
    2,
    90,
    start_angle=270,
  )
  assert_true(
    by_angle.distance_to(@topology.Vertex::at(arc.position_at(1.0))) < 1.0e-5,
  )
  let behind = @build123d.Line((-3.0, -5.0), (-3.0, 5.0))
  let arc = @build123d.EllipticalStartArc(
    (0.0, 0.0),
    (1.0, 0.0),
    4,
    2,
    0,
    start_angle=270,
    limit=behind,
  )
  assert_true(at(arc.position_at(1.0), -3, 2.0 - 1.75.sqrt(), 0))
  let arc = @build123d.EllipticalStartArc(
    (0.0, 0.0),
    (1.0, 0.0),
    4,
    2,
    0,
    major_axis_dir=v3(1, 0, 0),
    limit=stop,
  )
  assert_true(at(arc.position_at(1.0), 3, 2.0 - 1.75.sqrt(), 0))
  assert_true(
    c2_err(() => {
      @build123d.EllipticalStartArc(
        (0.0, 0.0),
        (1.0, 0.0),
        4,
        2,
        0,
        start_angle=270,
        limit=@build123d.Line((30.0, -5.0), (30.0, 5.0)),
      )
    }) !=
    "",
  )
}

///|
test "IntersectingLine" {
  let l1 = @build123d.Line((0.0, 0.0), (10.0, 0.0))
  let l2 = @build123d.IntersectingLine((5.0, 10.0), (0.0, -1.0), l1)
  assert_true(close(l2.length(), 10.0, tol=1.0e-5))
  let l3 = @build123d.Line((0.0, 0.0), (10.0, 10.0))
  let l4 = @build123d.IntersectingLine((0.0, 10.0), (1.0, -1.0), l3)
  assert_true(at(l4.position_at(1.0), 5, 5, 0))
  inspect(
    c2_err(() => @build123d.IntersectingLine((0.0, 10.0), (1.0, 1.0), l3)),
    content="No intersections found",
  )
}

///|
fn c2_edges() -> (@topology.Edge, @topology.Edge) raise {
  let m1 = @build123d.CenterArc((0.0, 0.0), 5, -10, 200)
    .as_edge()
    .reversed()
    .moved(@geometry.Location::pos(x=-10.0, y=3.0))
  let m2 = @build123d.Spline([(-3.0, 9.0), (0.0, 0.0), (3.0, 9.0)])
    .as_edge()
    .moved(@geometry.Location::pos(x=5.0, y=-13.0))
  (m1, m2)
}

///|
test "BlendCurve" {
  let (m1, m2) = c2_edges()
  let bc = @build123d.BlendCurve(m1, m2, continuity=C0)
  let either = (p : @geometry.Vector, e : @topology.Edge) => {
    (p - e.position_at(0.0)).length() < 1.0e-6 ||
    (p - e.position_at(1.0)).length() < 1.0e-6
  }
  assert_true(either(bc.position_at(0.0), m1))
  assert_true(either(bc.position_at(1.0), m2))
  inspect(bc.geom_type(), content="<GeomType.LINE>")
  for continuity in [@enums.ContinuityLevel::C1, C2] {
    let start_pt = m1.position_at(1.0)
    let end_pt = m2.position_at(0.0)
    let (s0, s1) = (1.7, 0.8)
    let bc = @build123d.BlendCurve(
      m1,
      m2,
      continuity~,
      end_points=(start_pt, end_pt),
      tangent_scalars=(s0, s1),
    )
    assert_true((bc.position_at(0.0) - start_pt).length() < 1.0e-6)
    assert_true((bc.position_at(1.0) - end_pt).length() < 1.0e-6)
    let d1s = m1.derivative_at(1.0, order=1).multiply(s0)
    let d1e = m2.derivative_at(0.0, order=1).multiply(s1)
    assert_true((bc.derivative_at(0.0, order=1) - d1s).length() < 1.0e-6)
    assert_true((bc.derivative_at(1.0, order=1) - d1e).length() < 1.0e-6)
    inspect(bc.geom_type(), content="<GeomType.BEZIER>")
    if continuity == C2 {
      let d2s = m1.derivative_at(1.0, order=2)
      let d2e = m2.derivative_at(0.0, order=2)
      assert_true((bc.derivative_at(0.0, order=2) - d2s).length() < 1.0e-6)
      assert_true((bc.derivative_at(1.0, order=2) - d2e).length() < 1.0e-6)
    }
  }
  let a = @build123d.Line((0.0, 0.0), (1.0, 0.0))
  let b = @build123d.Line((2.0, 0.0), (2.0, 1.0))
  let bc = @build123d.BlendCurve(a, b, continuity=C0)
  assert_true(at(bc.position_at(0.0), 1, 0, 0))
  assert_true(at(bc.position_at(1.0), 2, 0, 0))
  inspect(
    c2_err(() => {
      @build123d.BlendCurve(
        m1,
        m2,
        continuity=C1,
        end_points=(m1.position_at(0.5), m2.position_at(0.0)),
      )
    }),
    content="end_points must be at either the start or end of a curve",
  )
}

///|
test "Airfoil" {
  let cases = [
    ("2412", (0.02, 0.4, 0.12)),
    ("0012", (0.0, 0.0, 0.12)),
    ("2213.323", (0.02, 0.2, 0.13323)),
    ("NACA2412", (0.02, 0.4, 0.12)),
  ]
  for case in cases {
    let (code, (m, p, t)) = case
    let (m2, p2, t2) = @build123d.Airfoil::parse_naca4(code)
    assert_true(close(m, m2) && close(p, p2) && close(t, t2))
  }
  let section = @build123d.Airfoil::section("2412", n_points=40)
  inspect(section.code, content="2412")
  assert_true(close(section.max_camber, 0.02))
  assert_true(close(section.camber_pos, 0.4))
  assert_true(close(section.thickness, 0.12))
  assert_false(section.finite_te)
  assert_true(section.camber_line().length() > 0.99)
  let finite = @build123d.Airfoil("2412", finite_te=true, n_points=40)
  inspect(finite.edges().length(), content="2")
  assert_true(finite.is_closed())
  let infinite = @build123d.Airfoil("2412", n_points=40)
  inspect(infinite.edges().length(), content="1")
  assert_true(infinite.edges()[0].is_closed())
  // camber x increases along the chord, within [0, 1]
  let xs = @build123d.Airfoil::section("2412", n_points=100).camber_points.map(p => {
    p.x
  })
  for i in 1..<xs.length() {
    assert_true(xs[i] >= xs[i - 1])
  }
  assert_true(xs[0] >= -1.0e-9 && xs[xs.length() - 1] <= 1.0 + 1.0e-9)
  // thickness scales with the last two digits
  let height = (code : String) => {
    let edge = @build123d.Airfoil(code, n_points=120).edges()[0]
    let ys = Array::makei(500, i => edge.position_at(i.to_double() / 499.0).y)
    ys.fold(init=-1.0e9, @cmp.maximum) - ys.fold(init=1.0e9, @cmp.minimum)
  }
  assert_true(close(height("0010") / height("0020"), 0.5, tol=0.025))
  let mid = section.camber_points[section.camber_points.length() / 2]
  assert_true(mid.y.abs() < 0.05)
}
