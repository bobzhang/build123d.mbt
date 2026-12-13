///|
/// The shape behind any shape-like value, as the Shape enum.
pub fn Shape::of_any(s : &AnyShape) -> Shape {
  any_shape(s)
}

///|
/// The shape-like value as an `&AnyShape`.
pub fn Shape::as_any(self : Shape) -> &AnyShape {
  self
}
