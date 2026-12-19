// Module constants and the shared error type of build123d's geometry.py.

///|
/// Default linear tolerance.
pub let tolerance : Double = 1.0e-6

///|
/// Number of decimal digits in `tolerance`.
pub let tol_digits : Int32 = 6

///|
/// Default gap used when adding to a bounding box.
pub let tol : Double = 1.0e-2

///|
pub let deg2rad : Double = 3.141592653589793 / 180.0

///|
pub let rad2deg : Double = 180.0 / 3.141592653589793

///|
/// Digits kept in the keys that decide equality and hashing.
let geom_key_digits : Int32 = 5

///|
/// Errors raised where build123d raises ValueError (or a construction error
/// from OCCT, e.g. a null direction).
pub(all) suberror ValueError {
  ValueError(String)
}

///|
pub impl Show for ValueError with fn output(self, logger) {
  match self {
    ValueError(msg) => logger.write_string("ValueError: " + msg)
  }
}

///|
/// Round to the equality-key precision, folding -0.0 into 0.0.
fn key_round(v : Double) -> Double {
  py_round(v, geom_key_digits) + 0.0
}

///|
/// Python's math.radians.
fn radians(degrees : Double) -> Double {
  degrees * deg2rad
}

///|
/// Python's math.degrees.
fn degrees(radians : Double) -> Double {
  radians * rad2deg
}
