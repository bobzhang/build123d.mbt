// Port of ocp_gordon's tests/test_intersect_bsplines.py. The Python builds
// its curves with GeomAPI_PointsToBSpline(points, 3, 8, C2, 1e-9); here they
// interpolate the points (GeomAPI_Interpolate), which passes through them as
// well, reparametrised to [0, 1] as the approximation's curves are.

///|
fn approx_curve(points : Array[Pnt]) -> BSplineCurve raise {
  let c = create_bspline_curve(points)
  reparametrize_bspline(c, 0.0, 1.0)
  c
}

///|
fn line_segment(
  a : Pnt,
  b : Pnt,
  num_points~ : Int32 = 10,
) -> BSplineCurve raise {
  approx_curve(
    Array::makei(num_points, i => {
      let t = i.to_double() / (num_points - 1).to_double()
      a.bary_center(1.0 - t, b, t)
    }),
  )
}

///|
fn single_intersection(
  c1 : BSplineCurve,
  c2 : BSplineCurve,
  expected : Pnt,
) -> IntersectionResult raise {
  let r = intersect_bsplines(c1, c2, tolerance=1.0e-6)
  assert_eq(r.length(), 1)
  assert_pnt_near(r[0].point(), expected, tol=1.0e-6)
  assert_pnt_near(c2.value(r[0].parm_on_curve2()), expected, tol=1.0e-6)
  r[0]
}

///|
test "intersect straight lines" {
  single_intersection(
    line_segment(p3(0, 0, 0), p3(1, 0, 0)),
    line_segment(p3(0, 0, 0), p3(0, 1, 0)),
    p3(0, 0, 0),
  )
  |> ignore
  let r = single_intersection(
    line_segment(p3(0, 0, 0), p3(2, 2, 0)),
    line_segment(p3(0, 2, 0), p3(2, 0, 0)),
    p3(1, 1, 0),
  )
  assert_near(r.parm_on_curve1(), 0.5, tol=1.0e-6)
  assert_near(r.parm_on_curve2(), 0.5, tol=1.0e-6)
  single_intersection(
    line_segment(p3(0, 0, 0), p3(2, 2, 0)),
    line_segment(p3(0, 2, 0), p3(1, 1, 0)),
    p3(1, 1, 0),
  )
  |> ignore
  let none = intersect_bsplines(
    line_segment(p3(0, 0, 0), p3(2, 2, 0)),
    line_segment(p3(0, 2, 0), p3(0.5, 1.5, 0)),
    tolerance=1.0e-6,
  )
  assert_eq(none.length(), 0)
  let parallel = intersect_bsplines(
    line_segment(p3(0, 0, 0), p3(2, 0, 0)),
    line_segment(p3(0, 1, 0), p3(2, 1, 0)),
    tolerance=1.0e-6,
  )
  assert_eq(parallel.length(), 0)
}

///|
test "intersect identical curves" {
  let curve = approx_curve([p3(0, 0, 0), p3(1, 1, 0), p3(2, 0, 0)])
  let r = intersect_bsplines(curve, curve, tolerance=1.0e-6)
  assert_true(r.length() > 0)
  for i in r {
    assert_pnt_near(
      curve.value(i.parm_on_curve1()),
      curve.value(i.parm_on_curve2()),
      tol=1.0e-6,
    )
  }
}

///|
test "intersect 3d curves" {
  let dataset = [
    [p3(0, 0, 0), p3(0.1, 0.5, 0), p3(0, 1, 0)],
    [p3(0, 0, 0), p3(1, 0.5, 0), p3(2, 0.2, 0)],
    [p3(0, 0, 0), p3(0.2, 0.2, 0), p3(0.2, 3, -0.1)],
    [p3(0, 0, 0), p3(1, 0.5, 0.2), p3(2, 0.2, 0.4)],
    [p3(0, 0, 0), p3(1, 1, 1), p3(2, 0, 2)],
    [p3(0, 2, 2), p3(1, 1, 1), p3(2, 2, 0)],
    [p3(0.2, 0, 0), p3(0.5, 0.25, 0), p3(1, 0.4, 0)],
    [p3(0, 0, 0), p3(1, 0.5, 0)],
    [p3(0.2, 0, 0.2), p3(0.5, 0.25, 0), p3(1, 0.4, -0.2)],
    [p3(0, 0, 0), p3(1, 0.5, 0)],
    [p3(0.5, 0.26, 0.01), p3(0.5, 0.25, 0), p3(0.5, 0.26, -0.01)],
    [p3(0, 0, 0), p3(0.5, 0.25, 0), p3(1, 0.45, 0)],
    [p3(0.5, 0.25, 0.01), p3(0.5, 0.25, 0), p3(0.5, 0.251, -0.01)],
    [p3(0, 0, 0), p3(0.5, 0.25, 0), p3(1, 0.45, 0)],
  ]
  let expected = [
    p3(0, 0, 0),
    p3(0, 0, 0),
    p3(1, 1, 1),
    p3(0.5, 0.25, 0),
    p3(0.5, 0.25, 0),
    p3(0.5, 0.25, 0),
    p3(0.5, 0.25, 0),
  ]
  for i, t in expected {
    let c1 = approx_curve(dataset[2 * i])
    let c2 = approx_curve(dataset[2 * i + 1])
    let r = intersect_bsplines(c1, c2, tolerance=1.0e-6)
    let found = r
      .iter()
      .any(x => {
        let p = x.point()
        (p.x - t.x).abs() < 1.0e-6 &&
        (p.y - t.y).abs() < 1.0e-6 &&
        (p.z - t.z).abs() < 1.0e-6
      })
    if !found {
      fail("#\{i} dataset failed: \{r.length()} found")
    }
  }
}

///|
test "intersect tolerance handling" {
  let l1 = line_segment(p3(0, 0, 0), p3(2, 0, 0))
  let l2 = line_segment(p3(0, 1.0e-7, 0), p3(2, 1.0e-7, 0))
  assert_eq(intersect_bsplines(l1, l2, tolerance=1.0e-8).length(), 0)
  intersect_bsplines(l1, l2, tolerance=1.0e-5) |> ignore
}

///|
test "bounding box intersection" {
  let b1 = BoundingBox::of_curve(line_segment(p3(0, 0, 0), p3(1, 1, 1)))
  let b2 = BoundingBox::of_curve(line_segment(p3(0.5, 0.5, 0.5), p3(2, 2, 2)))
  assert_true(b1.intersects(b2, 1.0e-6))
  let b3 = BoundingBox::of_curve(line_segment(p3(10, 10, 10), p3(11, 11, 11)))
  assert_true(!b1.intersects(b3, 1.0e-6))
}

///|
/// GeomConvert::CurveToBSplineCurve of a full circle of radius `r` in the
/// plane y = `y`, centred on the y axis, starting at (r, y, 0) and turning
/// from +x to +z: OCCT's periodic rational form with three 120 degree arcs.
fn circle_bspline(y : Double, r : Double) -> BSplineCurve raise {
  let pi = @math.PI
  let poles = Array::makei(6, i => {
    let a = i.to_double() * pi / 3.0
    let d = if i % 2 == 0 { r } else { 2.0 * r }
    p3(d * @math.cos(a), y, d * @math.sin(a))
  })
  BSplineCurve::new(
    poles,
    [0.0, 2.0 * pi / 3.0, 4.0 * pi / 3.0, 2.0 * pi],
    [2, 2, 2, 2],
    2,
    weights=[1.0, 0.5, 1.0, 0.5, 1.0, 0.5],
    periodic=true,
  )
}

///|
fn rotate_about_y(curve : BSplineCurve, deg : Double) -> BSplineCurve raise {
  let a = deg * @math.PI / 180.0
  let poles = curve
    .poles()
    .map(p => {
      p3(
        p.x * @math.cos(a) + p.z * @math.sin(a),
        p.y,
        -p.x * @math.sin(a) + p.z * @math.cos(a),
      )
    })
  BSplineCurve::new(
    poles,
    curve.knots(),
    curve.multiplicities(),
    curve.degree(),
  )
}

///|
test "intersect spline and circle" {
  let c = circle_bspline(5.0, 2.0)
  // on the circle (the parametrisation is not angular between knots)
  for i in 0..<=24 {
    let p = c.value(i.to_double() * @math.PI / 12.0)
    assert_near(p.y, 5.0, tol=1.0e-12)
    assert_near((p.x * p.x + p.z * p.z).sqrt(), 2.0, tol=1.0e-12)
  }
  assert_pnt_near(
    c.value(2.0 * @math.PI / 3.0),
    p3(-1.0, 5.0, 3.0.sqrt()),
    tol=1.0e-12,
  )
  assert_pnt_near(
    c.value(@math.PI / 3.0),
    p3(1.0, 5.0, 3.0.sqrt()),
    tol=1.0e-12,
  )
  let radius = 10.0
  let length = 36.0
  let outer = approx_curve([p3(0.8, 1, 0), p3(1.1, 0.35, 0), p3(1.0, 0, 0)])
  let inner = approx_curve([p3(0.9, 0, 0), p3(0.85, 0.35, 0), p3(0.7, 1, 0)])
  let n = 40
  let points = []
  for curve in [outer, inner] {
    for i in 0..<=n {
      let p = curve.value(i.to_double() / n.to_double())
      points.push(p3(p.x * radius, p.y * length, 0.0))
    }
  }
  let guide1 = approx_curve(points)
  let guides = [
    guide1,
    rotate_about_y(guide1, 90.0),
    rotate_about_y(guide1, 180.0),
    rotate_about_y(guide1, 270.0),
  ]
  let to_circle = (v : Pnt) => {
    circle_bspline(v.y, (v.x * v.x + v.z * v.z).sqrt())
  }
  let profiles = [
    to_circle(guide1.value(guide1.first_parameter())),
    to_circle(guide1.value(guide1.last_parameter())),
  ]
  for i, profile in profiles {
    for j, guide in guides {
      let r = intersect_bsplines(profile, guide, tolerance=1.0e-6)
      let expected = if j == 0 { 2 } else { 1 }
      if r.length() != expected {
        fail("#\{i} profile and #\{j} guide: \{r.length()} intersections")
      }
    }
  }
}

///|
test "intersect bspline with kink" {
  let curve1 = BSplineCurve::new(
    [
      p3(0.0, 0.0, 0.0),
      p3(0.95, 8.96, -1.49),
      p3(3.42, -5.68, -0.76),
      p3(5, -4, 1),
      p3(6.9, 12.6, 10.2),
      p3(5.96, -23.42, 5.70),
      p3(8.0, 4.0, -3.0),
    ],
    [0.0, 0.35, 1.0],
    [4, 3, 4],
    3,
  )
  let curve2 = BSplineCurve::new(
    [p3(5, -4, 1), p3(8.0, 4.0, -13.0)],
    [0.0, 1.0],
    [2, 2],
    1,
  )
  let r = intersect_bsplines(curve1, curve2, tolerance=1.0e-6)
  assert_eq(r.length(), 1)
  assert_pnt_near(r[0].point(), p3(5, -4, 1), tol=1.0e-6)
}

///|
test "intersect tangent curves" {
  let c1 = approx_curve([p3(0.2, 0, 0.2), p3(0.5, 0.25, 0), p3(1, 0.4, -0.2)])
  let c2 = line_segment(p3(0, 0, 0), p3(1, 0.5, 0))
  let r = intersect_bsplines(c1, c2, tolerance=1.0e-6)
  assert_true(r.iter().any(x => pnt_near(x.point(), p3(0.5, 0.25, 0), 1.7e-6)))
}

///|
test "line_line_intersection_3d" {
  let (t, s, possible) = line_line_intersection_3d(
    p3(1.7158016474124649, 70.0, 3.774703119306688),
    p3(0.4615237049031605, 69.99999999999999, 2.1221380939367966),
    p3(1.8186963349214254, 65.40824062829344, 1.4524829412147489),
    p3(0.5197234841721123, 74.5, 3.7052765158278875),
    1.0015,
  )
  assert_true(possible)
  assert_true(t >= 0.0 && t <= 1.0)
  assert_true(s >= 0.0 && s <= 1.0)
}

///|
test "is_point_on_line_segment" {
  let a = p3(0, 0, 0)
  let b = p3(10, 0, 0)
  let (t, on) = is_point_on_line_segment(p3(5, 0, 0), a, b)
  assert_true(on)
  assert_near(t, 0.5)
  let (t, on) = is_point_on_line_segment(p3(0, 0, 0), a, b)
  assert_true(on)
  assert_near(t, 0.0)
  let (t, on) = is_point_on_line_segment(p3(10, 0, 0), a, b)
  assert_true(on)
  assert_near(t, 1.0)
  let (t, on) = is_point_on_line_segment(p3(-1, 0, 0), a, b)
  assert_true(!on && t < 0.0)
  let (t, on) = is_point_on_line_segment(p3(11, 0, 0), a, b)
  assert_true(!on && t > 1.0)
  let (_, on) = is_point_on_line_segment(p3(5, 1, 0), a, b)
  assert_true(!on)
  let (t, on) = is_point_on_line_segment(
    p3(5, 1.0e-8, 0),
    a,
    b,
    max_curvature=1.0000001,
  )
  assert_true(on)
  assert_near(t, 0.5)
  let (_, on) = is_point_on_line_segment(p3(5, 1, 0), a, a)
  assert_true(!on)
  let (_, on) = is_point_on_line_segment(p3(5, 0, 0), a, a)
  assert_true(!on)
}
