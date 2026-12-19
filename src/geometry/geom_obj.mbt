// build123d's `intersect` and `&` accept and return any of the geometric
// classes (or a Shape, which the topology package handles). MoonBit has no
// union types, so the four geometric kinds are wrapped in one enum.

///|
/// One of the geometric objects build123d's `intersect` takes and returns.
pub(all) enum GeomObj {
  Vec(Vector)
  Ax(Axis)
  Loc(Location)
  Pln(Plane)
}

///|
pub impl Eq for GeomObj with fn equal(self, other) {
  match (self, other) {
    (Vec(a), Vec(b)) => a == b
    (Ax(a), Ax(b)) => a == b
    (Loc(a), Loc(b)) => a == b
    (Pln(a), Pln(b)) => a == b
    _ => false
  }
}

///|
pub impl Show for GeomObj with fn output(self, logger) {
  match self {
    Vec(v) => logger.write_string(v.repr())
    Ax(a) => logger.write_string(a.repr())
    Loc(l) => logger.write_string(l.repr())
    Pln(p) => logger.write_string(p.repr())
  }
}
