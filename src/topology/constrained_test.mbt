// build123d's tests/test_direct_api/test_constrained_arcs.py and
// test_constrained_lines.py with their expected values. The objects of
// objects_curve.py are written with the topology constructors: Line as
// make_line, CenterArc as make_circle about a centre, PolarLine as a line
// to the polar end point.

///|
fn ct_line(
  x1 : Double,
  y1 : Double,
  x2 : Double,
  y2 : Double,
) -> @topology.Edge raise {
  @topology.Edge::make_line(v(x1, y1, 0), v(x2, y2, 0))
}

///|
/// CenterArc(center, radius, start_angle, arc_size).
fn ct_arc(
  cx : Double,
  cy : Double,
  r : Double,
  start : Double,
  size : Double,
) -> @topology.Edge raise {
  let plane = @geometry.Plane::new(origin=v(cx, cy, 0))
  if size >= 360.0 {
    @topology.Edge::make_circle(r, plane~)
  } else {
    @topology.Edge::make_circle(
      r,
      plane~,
      start_angle=start,
      end_angle=start + size,
    )
  }
}

///|
/// PolarLine(start, length, angle): diagonal length.
fn ct_polar(length : Double, angle : Double) -> @topology.Edge raise {
  let a = angle * pi / 180.0
  ct_line(0, 0, length * @math.cos(a), length * @math.sin(a))
}

///|
/// PolarLine((0, 0), 4, -20, length_mode=LengthMode.HORIZONTAL).
fn ct_polar_horizontal() -> @topology.Edge raise {
  let a = -20.0 * pi / 180.0
  ct_line(0, 0, 4.0, 4.0 * @math.tan(a))
}

///|
fn ct(e : @topology.Edge) -> @topology.Tangent {
  OnEdge(e, Unqualified)
}

///|
fn ct_pt(x : Double, y : Double) -> @topology.Tangent {
  Through(v(x, y, 0))
}

///|
fn ct_dist(t : @topology.Tangent, p : @geometry.Vector) -> Double raise {
  match t {
    OnEdge(e, _) => e.distance_to(@topology.Vertex::at(p))
    OnAxis(a, _) =>
      @topology.Edge::from_axis(a).distance_to(@topology.Vertex::at(p))
    Through(q) => (q - p).length()
  }
}

///|
fn ct_start(e : @topology.Edge) -> @geometry.Vector raise {
  e.position_at(0.0)
}

///|
fn ct_end(e : @topology.Edge) -> @geometry.Vector raise {
  e.position_at(1.0)
}

///|
fn ct_permutations(
  items : Array[@topology.Tangent],
) -> Array[Array[@topology.Tangent]] {
  if items.length() <= 1 {
    return [items.copy()]
  }
  let out = []
  for i, item in items {
    let rest = items.copy()
    rest.remove(i) |> ignore
    for p in ct_permutations(rest) {
      out.push([item, ..p])
    }
  }
  out
}

///|
fn ct_has_curves(arcs : @topology.ShapeList[@topology.Edge]) -> Bool {
  arcs.to_array().all(e => e.length() > 0.0)
}

///|
test "constrained arcs: argument processing" {
  let solid = @topology.Solid::make_box(1, 1, 1)
  assert_true(
    failure(() => @topology.Tangent::of(solid)).has_prefix("Invalid tangency"),
  )
  inspect(
    failure(() => @topology.Edge::make_constrained_arcs([], radius=0.1)),
    content="Provide 1 to 3 tangency targets.",
  )
  inspect(
    failure(() => {
      @topology.Edge::make_constrained_arcs(
        [ct_pt(0, 0), ct_pt(0, 0.5)],
        radius=0.5,
        center=v(0, 0.25, 0),
      )
    }),
    content="Unsupported or ambiguous combination of constraints.",
  )
  inspect(
    failure(() => {
      @topology.Edge::make_constrained_arcs(
        [ct_pt(0, 0), ct_pt(0, 0.5)],
        radius=-0.5,
      )
    }),
    content="radius must be > 0.0",
  )
}

///|
test "constrained arcs: two edges and a radius" {
  let e1 = ct_line(-2, 0, 2, 0)
  let e2 = ct_line(0, -2, 0, 2)
  let both = @topology.Edge::make_constrained_arcs(
    [ct(e1), ct(e2)],
    radius=0.5,
    sagitta=Both,
  )
  inspect(both.length(), content="8")
  let short = @topology.Edge::make_constrained_arcs(
    [ct(e1), ct(e2)],
    radius=0.5,
  )
  inspect(short.length(), content="4")
  assert_true(ct_has_curves(short))
  // every arc is a quarter of a circle of radius 0.5 or three quarters
  for arc in short {
    assert_true(near(arc.radius(), 0.5))
    assert_true(near(arc.length(), 0.25 * pi, tol=1.0e-5))
  }
  let e1 = ct_arc(0, 0, 1, 0, 90)
  let e2 = ct_line(1, 0, 2, 0)
  inspect(
    @topology.Edge::make_constrained_arcs([ct(e1), ct(e2)], radius=0.5).length(),
    content="1",
  )
}

///|
test "constrained arcs: points and a radius" {
  inspect(
    @topology.Edge::make_constrained_arcs(
      [ct_pt(0, 0), ct_pt(0, 0.5)],
      radius=0.5,
    ).length(),
    content="2",
  )
  let arcs = @topology.Edge::make_constrained_arcs(
    [
      @topology.Tangent::of(@topology.Vertex::new(0, 0, 0)),
      @topology.Tangent::of(@topology.Vertex::new(0, 0.5, 0)),
    ],
    radius=0.5,
  )
  inspect(arcs.length(), content="2")
  for arc in arcs {
    assert_true(vec_near(ct_start(arc), 0, 0, 0))
    assert_true(vec_near(ct_end(arc), 0, 0.5, 0))
  }
  // the point goes after the edge
  let e1 = ct_line(0, 0, 1, 0)
  inspect(
    @topology.Edge::make_constrained_arcs([ct_pt(0, 0.5), ct(e1)], radius=0.5).length(),
    content="1",
  )
  inspect(
    failure(() => {
      @topology.Edge::make_constrained_arcs(
        [ct_pt(0, 0), ct_pt(10, 0)],
        radius=2.0,
      )
    }),
    content="Unable to find a tangent arc",
  )
}

///|
test "constrained arcs: two tangencies with the centre on a curve" {
  let c1 = ct_polar_horizontal()
  let c2 = ct_line(4, -2, 4, 2)
  let on = ct_line(3, -2, 3, 2)
  inspect(
    @topology.Edge::make_constrained_arcs([ct(c1), ct(c2)], center_on=on).length(),
    content="1",
  )
  let vertical = ct_line(0, -5, 0, 5)
  inspect(
    @topology.Edge::make_constrained_arcs(
      [ct_pt(0, 3), ct_pt(5, 0)],
      center_on=vertical,
    ).length(),
    content="1",
  )
  let top = ct_line(-5, 3, 5, 3)
  inspect(
    @topology.Edge::make_constrained_arcs(
      [ct(top), ct_pt(5, 0)],
      center_on=vertical,
    ).length(),
    content="1",
  )
  let arcs = @topology.Edge::make_constrained_arcs(
    [ct(top), ct_pt(5, 0)],
    center_on=@topology.Edge::from_axis(@geometry.Axis::y()),
  )
  inspect(arcs.length(), content="1")
  // the circle through (5, 0) tangent to y = 3 centred on x = 0
  let arc = arcs[0]
  assert_true(near(arc.arc_center().y, -8.0 / 3.0, tol=1.0e-5))
  assert_true(near(arc.radius(), 3.0 + 8.0 / 3.0, tol=1.0e-5))
  inspect(
    failure(() => {
      @topology.Edge::make_constrained_arcs(
        [ct(top), ct(ct_line(-5, 0, 5, 0))],
        center_on=ct_line(-5, -1, 5, -1),
      )
    }),
    content="Unable to find a tangent arc with center_on constraint",
  )
  inspect(
    failure(() => {
      @topology.Edge::make_constrained_arcs(
        [ct(ct_line(0, 0, 5, 0)), ct(ct_line(0, 0, 0, 5))],
        center_on=ct_line(20, 20, 22, 22),
      )
    }),
    content="Unable to find a tangent arc with center_on constraint",
  )
}

///|
test "constrained arcs: sagitta with the centre on a curve" {
  let c1 = ct_line(-10, 0, 10, 0)
  let c2 = ct_line(0, -10, 0, 10)
  let both = @topology.Edge::make_constrained_arcs(
    [ct(c1), ct(c2)],
    center_on=ct_line(-10, 1, 10, 1),
    sagitta=Both,
  )
  assert_true(both.length() >= 2)
  let on = ct_line(3, -10, 3, 10)
  let short = @topology.Edge::make_constrained_arcs(
    [ct(c1), ct(c2)],
    center_on=on,
  )
  let long = @topology.Edge::make_constrained_arcs(
    [ct(c1), ct(c2)],
    center_on=on,
    sagitta=Long,
  )
  inspect(short.length(), content="2")
  inspect(long.length(), content="2")
  assert_true(long[0].length() > short[0].length())
  // tangencies off the trimmed edges are dropped
  let tiny_first = ct_line(0.0, 0.0, 0.01, 0.0)
  inspect(
    @topology.Edge::make_constrained_arcs(
      [ct(tiny_first), ct(ct_line(10.0, -10.0, 10.0, 10.0))],
      center_on=ct_line(5.0, -10.0, 5.0, 10.0),
    ).length(),
    content="0",
  )
  inspect(
    @topology.Edge::make_constrained_arcs(
      [ct_pt(0.0, 2.0), ct(ct_line(10.0, -0.005, 10.0, 0.005))],
      center_on=ct_line(-10.0, 2.0, 10.0, 2.0),
    ).length(),
    content="0",
  )
  let several = @topology.Edge::make_constrained_arcs(
    [ct(ct_line(-20, 0, 20, 0)), ct(ct_line(0, -20, 0, 20))],
    center_on=ct_line(-20, -2, 20, -2),
    sagitta=Both,
  )
  assert_true(several.length() >= 2)
}

///|
test "constrained arcs: one tangency and a centre" {
  let arcs = @topology.Edge::make_constrained_arcs(
    [ct(ct_polar(4, 60))],
    center=v(2, 1, 0),
  )
  inspect(arcs.length(), content="1")
  assert_true(arcs[0].is_closed())
  let arcs = @topology.Edge::make_constrained_arcs(
    [OnAxis(@geometry.Axis::x(), Unqualified)],
    center=v(2, 1, 5),
  )
  inspect(arcs.length(), content="1")
  assert_true(arcs[0].is_closed())
  assert_true(near(arcs[0].radius(), 1.0))
  let arcs = @topology.Edge::make_constrained_arcs(
    [ct(ct_arc(0, 0, 1, 180, 5))],
    center=v(2, 0, 0),
  )
  inspect(arcs.length(), content="1")
  assert_true(arcs[0].is_closed())
  assert_true(near(arcs[0].radius(), 3.0))
  let arcs = @topology.Edge::make_constrained_arcs(
    [ct_pt(-2.5, 1.5)],
    center=v(-2, 1, 0),
  )
  inspect(arcs.length(), content="1")
  assert_true(arcs[0].is_closed())
  assert_true(near(arcs[0].radius(), (0.5 : Double).sqrt()))
  inspect(
    @topology.Edge::make_constrained_arcs([ct_pt(0, 0)], center=v(0, 0, 0)).length(),
    content="0",
  )
}

///|
test "constrained arcs: one tangency, a radius and the centre on a curve" {
  let c1 = ct_polar_horizontal()
  let arcs = @topology.Edge::make_constrained_arcs(
    [ct(c1)],
    radius=1.0,
    center_on=ct_line(3, -2, 3, 2),
  )
  inspect(arcs.length(), content="1")
  assert_true(arcs[0].is_closed())
  let arcs = @topology.Edge::make_constrained_arcs(
    [ct(c1)],
    radius=1.0,
    center_on=@topology.Edge::from_axis(@geometry.Axis::x()),
  )
  inspect(arcs.length(), content="1")
  assert_true(arcs[0].is_closed())
  assert_true(near(arcs[0].arc_center().y, 0.0))
  assert_true(
    failure(() => {
      @topology.Edge::make_constrained_arcs(
        [ct(ct_line(0, 10, 10, 10))],
        radius=1.0,
        center_on=@topology.Edge::from_axis(@geometry.Axis::x()),
      )
    }) !=
    "",
  )
}

///|
test "constrained arcs: three tangencies" {
  let c5 = ct_polar(4, 60)
  let c6 = ct_polar(4, 40)
  let c7 = ct_arc(0, 0, 4, 0, 90)
  let tan3 = @topology.Edge::make_constrained_arcs([ct(c5), ct(c6), ct(c7)])
  inspect(tan3.length(), content="1")
  assert_false(tan3[0].is_closed())
  inspect(
    @topology.Edge::make_constrained_arcs(
      [ct(c5), ct(c6), ct(c7)],
      sagitta=Both,
    ).length(),
    content="2",
  )
  let r = failure(() => {
    @topology.Edge::make_constrained_arcs([
      ct(ct_line(0, 0, 0, 1)),
      ct(ct_line(0, 0, 1, 0)),
      ct(ct_line(0, 0, 0, -1)),
    ])
  })
  assert_true(
    r == "" || r == "Unable to find a circle tangent to all three objects",
  )
  inspect(
    failure(() => {
      @topology.Edge::make_constrained_arcs([
        ct(ct_line(0, 0, 10, 0)),
        ct(ct_line(0, 2, 10, 2)),
        ct(ct_line(0, 5, 10, 5)),
      ])
    }),
    content="Unable to find a circle tangent to all three objects",
  )
  inspect(
    @topology.Edge::make_constrained_arcs([
      ct(ct_line(-1, 0, -1, 2)),
      ct(ct_line(1, 0, 1, 2)),
      ct(ct_line(-1, 0, -0.75, 0)),
    ]).length(),
    content="0",
  )
  // test correct trimming in _make_3tan_arcs
  let c1 = ct_arc(0, 20, 20, -90, 90)
  let c2 = ct_arc(5, 25, 10, -90, 90)
  let ln1 = @topology.Edge::make_line(ct_end(c1), ct_end(c2))
  let tan3 = @topology.Edge::make_constrained_arcs([ct(c1), ct(c2), ct(ln1)])
  assert_true(ln1.distance_to(tan3[0]) < 1.0e-6)
}

///|
test "constrained arcs: run from the first tangency to the second" {
  let v1 = @topology.Tangent::of(@topology.Vertex::new(0, 0, 0))
  let v2 = @topology.Tangent::of(@topology.Vertex::new(1, 0, 0))
  let c5 = ct(ct_polar(4, 60))
  let c6 = ct(ct_polar(4, 40))
  let c7 = ct(ct_arc(0, 0, 4, 0, 90))
  for sagitta in [@enums.Sagitta::Short, Long, Both] {
    let cases = [
      (
        v1,
        v2,
        @topology.Edge::make_constrained_arcs([v1, v2], radius=1.0, sagitta~),
      ),
      (
        v1,
        v2,
        @topology.Edge::make_constrained_arcs(
          [v1, v2],
          center_on=ct_line(-5, 1, 5, 1),
          sagitta~,
        ),
      ),
      (
        v1,
        v2,
        @topology.Edge::make_constrained_arcs(
          [v1, v2],
          center_on=ct_line(-5, -1, 5, -1),
          sagitta~,
        ),
      ),
      (c5, c6, @topology.Edge::make_constrained_arcs([c5, c6, c7], sagitta~)),
    ]
    for case in cases {
      let (first, second, arcs) = case
      assert_true(arcs.length() > 0)
      for arc in arcs {
        assert_true(ct_dist(first, ct_start(arc)) < 1.0e-6)
        assert_true(ct_dist(second, ct_end(arc)) < 1.0e-6)
      }
    }
  }
}

///|
test "constrained arcs: a point before an edge still starts the arc" {
  let edge = ct_line(0, 0, 10, 0)
  let points = [
    ct_pt(5, 3),
    @topology.Tangent::of(@topology.Vertex::new(5, 3, 0)),
  ]
  for sagitta in [@enums.Sagitta::Short, Long, Both] {
    for point in points {
      for point_first in [true, false] {
        for by_radius in [true, false] {
          let tangencies = if point_first {
            [point, ct(edge)]
          } else {
            [ct(edge), point]
          }
          let arcs = if by_radius {
            @topology.Edge::make_constrained_arcs(
              tangencies,
              radius=4.0,
              sagitta~,
            )
          } else {
            @topology.Edge::make_constrained_arcs(
              tangencies,
              center_on=ct_line(-20, 5, 20, 5),
              sagitta~,
            )
          }
          assert_true(arcs.length() > 0)
          for arc in arcs {
            let (start, end) = if point_first {
              (ct_start(arc), ct_end(arc))
            } else {
              (ct_end(arc), ct_start(arc))
            }
            assert_true((start - v(5, 3, 0)).length() < 1.0e-6)
            assert_true(edge.distance_to(@topology.Vertex::at(end)) < 1.0e-6)
          }
        }
      }
    }
  }
}

///|
test "constrained arcs: an axis with a tangency acts as the edge" {
  let circle = ct_arc(0, 3, 1, 0, 360)
  let arcs = @topology.Edge::make_constrained_arcs(
    [OnAxis(@geometry.Axis::x(), Unqualified), ct(circle)],
    radius=1.0,
    sagitta=Both,
  )
  let expected = @topology.Edge::make_constrained_arcs(
    [ct(@topology.Edge::from_axis(@geometry.Axis::x())), ct(circle)],
    radius=1.0,
    sagitta=Both,
  )
  inspect(arcs.length(), content="2")
  inspect(expected.length(), content="2")
  for i in 0..<2 {
    assert_true((ct_start(arcs[i]) - ct_start(expected[i])).length() < 1.0e-6)
    assert_true((ct_end(arcs[i]) - ct_end(expected[i])).length() < 1.0e-6)
    assert_true(near(arcs[i].length(), expected[i].length()))
  }
}

///|
test "constrained arcs: three tangencies with points, in any order" {
  let cases : Array[(Array[@topology.Tangent], Int32)] = [
    ([ct(ct_line(0, 0, 10, 0)), ct(ct_line(0, 0, 0, 10)), ct_pt(3, 3)], 2),
    ([ct(ct_line(0, 0, 10, 0)), ct_pt(3, 3), ct_pt(5, 2)], 2),
    (
      [
        ct_pt(0, 0),
        @topology.Tangent::of(@topology.Vertex::new(2, 0, 0)),
        ct_pt(1, 3),
      ],
      2,
    ),
    ([ct(ct_arc(0, 0, 5, 0, 360)), ct_pt(1, 0), ct_pt(0, 1)], 4),
    ([ct(ct_arc(0, 0, 5, 0, 360)), ct(ct_line(-4, -1, 4, -1)), ct_pt(0, 1)], 4),
    (
      [ct(ct_arc(0, 0, 5, 0, 360)), ct(ct_arc(1, 1, 1, 0, 360)), ct_pt(-1, -1)],
      8,
    ),
  ]
  for case in cases {
    let (tangencies, count) = case
    for ordered in ct_permutations(tangencies) {
      let arcs = @topology.Edge::make_constrained_arcs(ordered, sagitta=Both)
      assert_eq(arcs.length(), count)
      for arc in arcs {
        assert_true(ct_dist(ordered[0], ct_start(arc)) < 1.0e-6)
        assert_true(ct_dist(ordered[1], ct_end(arc)) < 1.0e-6)
      }
    }
  }
}

///|
test "constrained arcs: centre on a curve, ends on the tangencies" {
  let cases : Array[Array[@topology.Tangent]] = [
    [ct(ct_arc(0, 0, 5, 0, 360)), ct_pt(8, 1)],
    [ct(ct_arc(0, 0, 5, 0, 360)), ct_pt(1, 0)],
    [ct(ct_arc(1, 1, 1, 0, 360)), ct_pt(-1, -1)],
    [ct(ct_arc(0, 0, 5, 0, 360)), ct(ct_line(-10, -7, 10, -7))],
    [ct(ct_arc(0, 0, 5, 0, 360)), ct(ct_line(-4, -1, 4, -1))],
  ]
  for center_on in [ct_line(-20, 0.5, 20, 0.5), ct_line(0.3, -20, 0.3, 20)] {
    for tangencies in cases {
      for ordered in ct_permutations(tangencies) {
        let arcs = @topology.Edge::make_constrained_arcs(
          ordered,
          center_on~,
          sagitta=Both,
        )
        assert_true(arcs.length() > 0)
        for arc in arcs {
          assert_true(ct_dist(ordered[0], ct_start(arc)) < 1.0e-6)
          assert_true(ct_dist(ordered[1], ct_end(arc)) < 1.0e-6)
        }
      }
    }
  }
}

///|
test "constrained arcs: a circular centre locus keeps circles through the point" {
  let cases = [
    (ct_arc(0, 0, 5, 0, 360), v(8, 1, 0), ct_arc(0, 0, 2, 0, 360), 4),
    (ct_arc(0, 0, 5, 0, 360), v(1, 0, 0), ct_arc(0, 0, 2, 0, 360), 2),
    (ct_arc(1, 1, 1, 0, 360), v(-1, -1, 0), ct_arc(1, -1, 9, 0, 360), 4),
  ]
  for case in cases {
    let (circle, point, center_on, count) = case
    for circle_first in [true, false] {
      let ordered = if circle_first {
        [ct(circle), Through(point)]
      } else {
        [Through(point), ct(circle)]
      }
      let arcs = @topology.Edge::make_constrained_arcs(
        ordered,
        center_on~,
        sagitta=Both,
      )
      assert_eq(arcs.length(), count)
      for arc in arcs {
        assert_true(
          ((arc.arc_center() - point).length() - arc.radius()).abs() < 1.0e-6,
        )
        assert_true(
          center_on.distance_to(@topology.Vertex::at(arc.arc_center())) < 1.0e-6,
        )
        let (start, end) = if circle_first {
          (ct_start(arc), ct_end(arc))
        } else {
          (ct_end(arc), ct_start(arc))
        }
        assert_true(circle.distance_to(@topology.Vertex::at(start)) < 1.0e-6)
        assert_true((end - point).length() < 1.0e-6)
      }
    }
  }
}

///|
test "constrained arcs: solver failures" {
  inspect(
    failure(() => {
      @topology.Edge::make_constrained_arcs(
        [ct(ct_arc(0, 0, 5, 0, 360)), ct(ct_arc(1, 1, 1, 0, 360))],
        center_on=ct_line(-20, 0.5, 20, 0.5),
      )
    }),
    content="Unable to find a tangent arc with center_on constraint",
  )
  inspect(
    failure(() => {
      @topology.Edge::make_constrained_arcs(
        [OnEdge(ct_line(-5, 0, 5, 0), Enclosing), ct(ct_arc(0, 3, 1, 0, 360))],
        radius=1.0,
      )
    }),
    content="Unable to find a tangent arc",
  )
}

///|
test "constrained arcs: centre on a line, trimmed correctly" {
  let c1 = ct_arc(0, 20, 20, -90, 90)
  let ln2 = @topology.Edge::make_line(ct_end(c1), v(10, 20, 0))
  let ln3 = @topology.Edge::make_line(v(10, 10, 0), ct_end(ln2))
  let arcs = @topology.Edge::make_constrained_arcs(
    [ct(c1), ct(ln2)],
    center_on=ln3,
  )
  let lowest = arcs[0].vertices().sort_by(@geometry.Axis::y())[0]
  assert_true(c1.distance_to(lowest) < 1.0e-6)
}

///|
test "constrained arcs: eggplant" {
  let left = ct_arc(-2, 0, 0.75, 0, 360)
  let right = ct_arc(2, 0, 1.0, 0, 360)
  let bottom = @topology.Edge::make_constrained_arcs(
      [OnEdge(right, Outside), OnEdge(left, Outside)],
      radius=6.0,
    ).sort_by(@geometry.Axis::y())[0]
  let top = @topology.Edge::make_constrained_arcs(
    [OnEdge(right, Enclosing), OnEdge(left, Enclosing)],
    radius=8.0,
  ).sort_by(@geometry.Axis::y())
  let top = top[top.length() - 1]
  let bx = bottom.vertices().sort_by(@geometry.Axis::x())
  let tx = top.vertices().sort_by(@geometry.Axis::x())
  let egg_right = @topology.Edge::make_three_point_arc(
    bx[bx.length() - 1].to_vector(),
    ct_start(right),
    tx[tx.length() - 1].to_vector(),
  )
  let egg_left = @topology.Edge::make_three_point_arc(
    bx[0].to_vector(),
    left.position_at(0.5),
    tx[0].to_vector(),
  )
  let egg = @topology.Wire::new([egg_left, top, egg_right, bottom])
  assert_true(egg.is_closed())
  // C1: the arcs meet with matching tangents
  for
    pair in [
      (bottom, egg_right),
      (egg_right, top),
      (top, egg_left),
      (egg_left, bottom),
    ] {
    let (a, b) = pair
    let (_, pa, _) = a.distance_to_with_closest_points(b)
    let ta = a.tangent_at_point(pa)
    let tb = b.tangent_at_point(pa)
    assert_true(ta.cross(tb).length() < 1.0e-5)
  }
}

///|
test "constrained lines: two curves" {
  let c1 = @topology.Edge::make_circle(1.0)
  let c2 = c1.translate(v(3, 0, 0))
  let lines = @topology.Edge::make_constrained_lines(ct(c1), ct(c2))
  inspect(lines.length(), content="4")
  for ln in lines {
    assert_true(c1.distance_to(ln) < 1.0e-6)
    assert_true(c2.distance_to(ln) < 1.0e-6)
  }
  inspect(
    @topology.Edge::make_constrained_lines(OnEdge(c1, Enclosing), ct(c2)).length(),
    content="2",
  )
  inspect(
    @topology.Edge::make_constrained_lines(
      OnEdge(c1, Enclosing),
      OnEdge(c2, Enclosing),
    ).length(),
    content="1",
  )
  inspect(
    @topology.Edge::make_constrained_lines(ct(c1), ct(c1)).length(),
    content="0",
  )
  inspect(
    failure(() => {
      @topology.Edge::make_constrained_lines(
        OnAxis(@geometry.Axis::x(), Unqualified),
        OnAxis(@geometry.Axis::y(), Unqualified),
      )
    }),
    content="Unable to find common tangent line(s)",
  )
}

///|
test "constrained lines: a curve and a point" {
  let c1 = @topology.Edge::make_circle(1.0)
  let lines = @topology.Edge::make_constrained_lines(ct(c1), ct_pt(2, 0))
  inspect(lines.length(), content="2")
  for ln in lines {
    assert_true(ln.distance_to(@topology.Vertex::new(2, 0, 0)) < 1.0e-6)
    assert_true(c1.distance_to(ln) < 1.0e-6)
    // tangent from (2, 0): the line is sqrt(3) long
    assert_true(near(ln.length(), (3.0 : Double).sqrt(), tol=1.0e-6))
  }
  inspect(
    @topology.Edge::make_constrained_lines(ct_pt(3, 0), ct(c1)).length(),
    content="2",
  )
  inspect(
    failure(() => @topology.Edge::make_constrained_lines(ct(c1), ct_pt(0, 0))),
    content="Unable to find common tangent line(s)",
  )
}

///|
test "constrained lines: at an angle to a reference axis" {
  let c1 = @topology.Edge::make_circle(1.0)
  let x_axis : @topology.Tangent = OnAxis(@geometry.Axis::x(), Unqualified)
  let y_axis : @topology.Tangent = OnAxis(@geometry.Axis::y(), Unqualified)
  let lines = @topology.Edge::make_constrained_lines(ct(c1), x_axis, angle=30.0)
  inspect(lines.length(), content="2")
  for ln in lines {
    assert_true(c1.distance_to(ln) < 1.0e-6)
    assert_true(ct_end(ln).y.abs() < 1.0e-6)
  }
  let lines = @topology.Edge::make_constrained_lines(ct(c1), y_axis, angle=30.0)
  inspect(lines.length(), content="2")
  for ln in lines {
    assert_true(c1.distance_to(ln) < 1.0e-6)
    assert_true(ct_end(ln).x.abs() < 1.0e-6)
  }
  inspect(
    @topology.Edge::make_constrained_lines(
      OnEdge(c1, Enclosing),
      y_axis,
      angle=30.0,
    ).length(),
    content="1",
  )
  inspect(
    @topology.Edge::make_constrained_lines(
      OnEdge(c1, Enclosing),
      y_axis,
      direction=v(1, 1, 0),
    ).length(),
    content="1",
  )
  inspect(
    @topology.Edge::make_constrained_lines(ct(c1), x_axis, angle=0.0).length(),
    content="0",
  )
  inspect(
    @topology.Edge::make_constrained_lines(
      ct(c1),
      OnAxis(@geometry.Axis::new(v(0, -2, 0), v(1, 0, 0)), Unqualified),
      angle=0.0,
    ).length(),
    content="0",
  )
  inspect(
    @topology.Edge::make_constrained_lines(
      ct(c1),
      OnAxis(@geometry.Axis::new(v(1, 0, 0), v(0, 1, 0)), Unqualified),
      angle=0.0,
    ).length(),
    content="0",
  )
  inspect(
    @topology.Edge::make_constrained_lines(
      ct(c1.translate(v(0, 1.0 + 1.0e-7, 0))),
      x_axis,
      angle=0.0,
    ).length(),
    content="0",
  )
  inspect(
    failure(() => {
      @topology.Edge::make_constrained_lines(
        ct(c1),
        OnAxis(@geometry.Axis::z(), Unqualified),
        angle=1.0,
      )
    }),
    content="reference Axis can't be perpendicular to Plane.XY",
  )
  inspect(
    failure(() => {
      @topology.Edge::make_constrained_lines(
        ct(c1),
        OnAxis(@geometry.Axis::new(v(1, 2, 3), v(0, 0, -1)), Unqualified),
        angle=1.0,
      )
    }),
    content="reference Axis can't be perpendicular to Plane.XY",
  )
}
