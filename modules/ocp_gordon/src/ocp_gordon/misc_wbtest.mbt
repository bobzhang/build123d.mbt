// Port of ocp_gordon's tests/test_misc.py (math_BFGS). The Python builds
// its curves with GeomAPI_PointsToBSpline (default tolerance 1e-3); with 3
// and 4 points that is an interpolation, done here with GeomAPI_Interpolate
// reparametrised to [0, 1].

///|
fn bfgs_test_curves() -> (Array[BSplineCurve], Array[BSplineCurve]) raise {
  let pts = Array::makei(3, i => {
    Array::makei(4, j => {
      let u = i.to_double() * 8.0 / 2.0
      let v = j.to_double() * 5.0 / 3.0
      p3(u, v, 0.5 * @math.sin(u * 0.5) * @math.cos(v * 0.5))
    })
  })
  let profiles = pts.map(row => approx_curve(row))
  let guides = Array::makei(4, j => approx_curve(pts.map(row => row[j])))
  (profiles, guides)
}

///|
test "math_bfgs curve-curve distance" {
  let (profiles, guides) = bfgs_test_curves()
  let c1 = profiles[1]
  let c2 = guides[0]
  c1.segment(0.0, 0.0625)
  c2.segment(0.425, 0.5)
  let (u0, u1) = (c1.first_parameter(), c1.last_parameter())
  let (v0, v1) = (c2.first_parameter(), c2.last_parameter())
  // CurveCurveDistanceObjectiveArcTan (identity activation), with its
  // gradient as written in the Python (the ranges appear squared)
  let f = (x : Array[Double]) => {
    let u = x[0] * (u1 - u0) + u0
    let v = x[1] * (v1 - v0) + v0
    let (p1, d1) = c1.d1(u)
    let (p2, d2) = c2.d1(v)
    let diff = p1 - p2
    (
      diff.square_magnitude(),
      [
        2.0 * diff.dot(d1) * (u1 - u0) * (u1 - u0),
        -2.0 * diff.dot(d2) * (v1 - v0) * (v1 - v0),
      ],
    )
  }
  let x = [0.0, 0.0]
  let tolerance = 1.0e-10
  assert_true(math_bfgs(f, x, tolerance))
  let (value, _) = f(x)
  assert_true(value.abs() < tolerance)
  // the minimum is the network's intersection point (4, 0, z)
  let p = c1.value(x[0] * (u1 - u0) + u0)
  assert_pnt_near(p, p3(4, 0, 0.5 * @math.sin(2.0)), tol=1.0e-5)
}

///|
test "math_bfgs quadratic function" {
  let f = (x : Array[Double]) => {
    (x[0] * x[0] + x[1] * x[1], [2.0 * x[0], 2.0 * x[1]])
  }
  let x = [3.0, 4.0]
  assert_true(math_bfgs(f, x, 1.0e-6))
  assert_true(x[0].abs() < 0.1 && x[1].abs() < 0.1)
  let (value, _) = f(x)
  assert_true(value.abs() < 1.0e-6)
}
