// build123d's pickling of the algebra types (persistence.py with
// Shape.__getstate__): Part, Sketch and Curve to and from bytes, keeping
// their label and colour. Any object (Box, Circle, Line...) is written with
// `@topology.dumps` (or `to_bytes` here); it is read back as its algebra
// type, as MoonBit has no per-object pickling (build123d gives back a Box).

///|
/// The part with its label and colour as bytes (build123d
/// `pickle.dumps(part)`).
pub fn Part::to_bytes(self : Part) -> Bytes raise {
  @topology.dumps(self)
}

///|
/// The part written by `to_bytes` or `@topology.dumps` (build123d
/// `pickle.loads`).
pub fn Part::from_bytes(data : Bytes) -> Part raise {
  Part::from_shape(@topology.loads(data))
}

///|
/// The sketch with its label and colour as bytes.
pub fn Sketch::to_bytes(self : Sketch) -> Bytes raise {
  @topology.dumps(self)
}

///|
/// The sketch written by `to_bytes` or `@topology.dumps`.
pub fn Sketch::from_bytes(data : Bytes) -> Sketch raise {
  Sketch::from_shape(@topology.loads(data))
}

///|
/// The curve with its label and colour as bytes.
pub fn Curve::to_bytes(self : Curve) -> Bytes raise {
  @topology.dumps(self)
}

///|
/// The curve written by `to_bytes` or `@topology.dumps`.
pub fn Curve::from_bytes(data : Bytes) -> Curve raise {
  Curve::from_shape(@topology.loads(data))
}
