// Builder methods for the operations in operations2.mbt.

///|
/// Draft the part's `faces` by `angle` degrees about `neutral_plane`.
pub fn BuildPart::draft(
  self : BuildPart,
  faces : Array[@topology.Face],
  neutral_plane : @geometry.Plane,
  angle : Double,
) -> Part raise {
  let made = draft(self.core.obj, faces, neutral_plane, angle)
  self.take([made.as_shape()], Replace)
  made
}

///|
/// Scale the part by `by` about `about`, replacing it.
pub fn BuildPart::scale(
  self : BuildPart,
  by : Double,
  about? : @geometry.Vector,
) -> Part raise {
  let made = scale([self.core.obj], by, about?).part()
  self.take([made.as_shape()], Replace)
  made
}

///|
/// Scale the sketch by `by` about `about`, replacing it.
pub fn BuildSketch::scale(
  self : BuildSketch,
  by : Double,
  about? : @geometry.Vector,
) -> Sketch raise {
  let made = scale([self.core.obj], by, about?).sketch()
  self.take([made.as_shape()], Replace)
  made
}
