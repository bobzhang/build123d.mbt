// build123d's enums for the constrained arcs and lines
// (topology/constrained_lines.py).

///|
/// How a constrained circle or line touches a curve (build123d `Tangency`,
/// OpenCascade's GccEnt_Position): any way, enclosing the curve, enclosed
/// by it or outside it.
#derive(Eq, Hash)
pub(all) enum Tangency {
  Unqualified
  Enclosing
  Enclosed
  Outside
}

///|
/// The GccEnt_Position value.
pub fn Tangency::to_int(self : Tangency) -> Int32 {
  match self {
    Unqualified => 0
    Enclosing => 1
    Enclosed => 2
    Outside => 3
  }
}

///|
pub impl Show for Tangency with fn output(self, logger) {
  logger.write_string(
    match self {
      Unqualified => "<Tangency.UNQUALIFIED>"
      Enclosing => "<Tangency.ENCLOSING>"
      Enclosed => "<Tangency.ENCLOSED>"
      Outside => "<Tangency.OUTSIDE>"
    },
  )
}

///|
/// Which of the two arcs between two points of a circle to keep (build123d
/// `Sagitta`): the shorter, the longer or both.
#derive(Eq, Hash)
pub(all) enum Sagitta {
  Short
  Long
  Both
}

///|
pub impl Show for Sagitta with fn output(self, logger) {
  logger.write_string(
    match self {
      Short => "<Sagitta.SHORT>"
      Long => "<Sagitta.LONG>"
      Both => "<Sagitta.BOTH>"
    },
  )
}
