// The OpenCascade side of build123d's import_svg (shim/svg_shim.cpp, a port
// of the geometry half of ocpsvg): plumbing for `@importers.import_svg`.

///|
/// One wire of SVG path segments (`segments` holds 9 doubles per segment,
/// see shim/svg.spec), the segments OpenCascade can't make an edge of left
/// out; `closed` appends a closing segment if needed. None if no edge could
/// be made.
pub fn io_svg_wire(segments : Array[Double], closed : Bool) -> Wire? {
  let raw = raw_svg_wire(
    FixedArray::from_array(segments),
    segments.length() / 9,
    closed,
  )
  if raw_is_null(raw) {
    None
  } else {
    Some(ShapeLike::from_data(ShapeData::new(raw)))
  }
}

///|
/// ocpsvg faces_from_wire_soup: faces (normals up, holes from the even-odd
/// nesting of the wires) of coplanar wires. None if the wires can't make
/// faces (ocpsvg's InvalidWiresForFace).
pub fn io_svg_faces(wires : Array[Wire]) -> Array[Face]? raise OcctError {
  let raw = raw_svg_faces(FixedArray::from_array(wires.map(w => w.data.raw)))
  if raw_is_null(raw) {
    let msg = last_error()
    if msg.contains("InvalidWiresForFace") {
      return None
    }
    raise OcctError(msg)
  }
  let compound : Compound = ShapeLike::from_data(ShapeData::new(raw))
  Some(
    compound
    .children()
    .filter_map(s => {
      match s {
        Face(f) => Some(f)
        _ => None
      }
    }),
  )
}

///|
/// ocpsvg's document transform: translate by (x, y), then (if `flip`)
/// mirror about the X axis, keeping the orientation of faces.
pub fn io_svg_place(
  shape : Shape,
  x : Double,
  y : Double,
  flip : Bool,
) -> Shape raise OcctError {
  Shape::cast_raw(check(raw_svg_place(raw_of(shape), x, y, flip)))
}
