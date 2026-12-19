// Helpers shared by the ported tests (the curve builders of ocp_gordon's
// tests: GeomAPI_Interpolate, B-splines from poles with uniform knots).

///|
fn p3(x : Double, y : Double, z : Double) -> Pnt {
  Pnt::new(x, y, z)
}

///|
/// create_bspline_curve: GeomAPI_Interpolate(points, False, 1e-9).
fn create_bspline_curve(points : Array[Pnt]) -> BSplineCurve raise {
  interpolate_points(points, tolerance=1.0e-9)
}

///|
/// create_bspline_curve_from_poles: a clamped curve with uniform inner
/// knots on [0, 1].
fn curve_from_poles(
  points : Array[Pnt],
  degree~ : Int32 = 3,
) -> BSplineCurve raise {
  let n = points.length()
  let inner = n - degree - 1
  let knots = [0.0]
  let mults = [degree + 1]
  for i in 0..<inner {
    knots.push((i.to_double() + 1.0) / (inner.to_double() + 1.0))
    mults.push(1)
  }
  knots.push(1.0)
  mults.push(degree + 1)
  BSplineCurve::new(points, knots, mults, degree)
}

///|
fn pnt_near(a : Pnt, b : Pnt, tol : Double) -> Bool {
  a.distance(b) <= tol
}

///|
fn assert_pnt_near(a : Pnt, b : Pnt, tol~ : Double = 1.0e-7) -> Unit raise {
  if !pnt_near(a, b, tol) {
    fail("\{a} is not within \{tol} of \{b}")
  }
}

///|
fn assert_near(a : Double, b : Double, tol~ : Double = 1.0e-7) -> Unit raise {
  if (a - b).abs() > tol {
    fail("\{a} is not within \{tol} of \{b}")
  }
}

///|
/// The message of the error `f` raises (fails if it raises none).
fn error_of(f : () -> Unit raise GordonError) -> GordonError raise {
  try f() catch {
    e => return e
  } noraise {
    _ => fail("no error raised")
  }
}
