// Enumerations from build123d/build_enums.py used by the objects and the
// builders.

///|
/// How a builder combines a new object with what it holds.
#derive(Eq, Hash, Show)
pub(all) enum Mode {
  Add
  Subtract
  Intersect
  Replace
  Private
}

///|
/// Which length of a polar line is given.
#derive(Eq, Hash, Show)
pub(all) enum LengthMode {
  Diagonal
  Horizontal
  Vertical
}

///|
/// Which of a builder's shapes a selector returns: all of them, those of
/// the last operation, or those the last operation made new.
#derive(Eq, Hash, Show)
pub(all) enum Select {
  All
  Last
  New
}

///|
/// How far an extrusion goes when it runs to a face.
#derive(Eq, Hash, Show)
pub(all) enum Until {
  Next
  Last
  Previous
  First
}
