// build123d's VectorLike: a point can be given as a Vector or a tuple.

///|
/// A point or direction: a Vector, (x, y) or (x, y, z).
pub(open) trait VectorLike {
  fn to_vector(Self) -> @geometry.Vector
}

///|
pub impl VectorLike for @geometry.Vector with fn to_vector(self) {
  self
}

///|
pub impl VectorLike for (Double, Double) with fn to_vector(self) {
  @geometry.Vector::new(self.0, self.1, 0.0)
}

///|
pub impl VectorLike for (Double, Double, Double) with fn to_vector(self) {
  @geometry.Vector::new(self.0, self.1, self.2)
}

///|
fn[P : VectorLike] vectors(points : Array[P]) -> Array[@geometry.Vector] {
  points.map(p => p.to_vector())
}

///|
fn deg(x : Double) -> Double {
  x * @math.PI / 180.0
}
