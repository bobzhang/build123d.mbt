// build123d's pack.py: arrange shapes in a compact, non-overlapping,
// square-ish layout in Plane.XY (the packer of pack_utils.py is
// @topology.pack2d, shared with tessellate_with_uvs).

///|
/// The positions that pack rectangles `width_fn(o)` by `length_fn(o)` into
/// a square-ish area, in the order of `objects` (build123d `_pack2d`; see
/// `@topology.pack2d`, where pack_utils lives so that tessellate_with_uvs
/// can use it too).
///
/// Raises ValueError if there are no objects.
pub fn[T] pack2d(
  objects : Array[T],
  width_fn : (T) -> Double,
  length_fn : (T) -> Double,
) -> Array[(Double, Double)] raise {
  @topology.pack2d(objects, width_fn, length_fn)
}

///|
/// `objects` moved to a square-ish arrangement in Plane.XY, `padding`
/// apart, each bounding box's minimum X and Y on its packed position, and
/// with `align_z` its bottom on Plane.XY (build123d `pack`).
///
/// Raises ValueError if there are no objects.
pub fn[S : @topology.ShapeLike] pack(
  objects : Array[S],
  padding : Double,
  align_z~ : Bool = false,
) -> Array[S] raise {
  let boxes = objects.map(o => o.bounding_box())
  let sizes = boxes.map(b => (b.size.x + padding, b.size.y + padding))
  let indexes = Array::makei(objects.length(), i => i)
  let translations = pack2d(indexes, i => sizes[i].0, i => sizes[i].1)
  let translated = objects.mapi((i, o) => {
    let bb = boxes[i]
    let (tx, ty) = translations[i]
    let z = if align_z { -bb.min.z } else { 0.0 }
    o.moved(
      @geometry.Location::pos(x=tx - bb.min.x, y=ty - bb.min.y) *
      @geometry.Location::pos(z~),
    )
  })
  // Check the packing didn't cause any overlaps.
  let bb = translated.map(t => t.bounding_box())
  for i in 0..<bb.length() {
    for j in (i + 1)..<bb.length() {
      let min_x = @cmp.maximum(bb[i].min.x, bb[j].min.x)
      let min_y = @cmp.maximum(bb[i].min.y, bb[j].min.y)
      let max_x = @cmp.minimum(bb[i].max.x, bb[j].max.x)
      let max_y = @cmp.minimum(bb[i].max.y, bb[j].max.y)
      if max_x > min_x && max_y > min_y {
        fail("Objects at indexes \{i} and \{j - i - 1} overlap!")
      }
    }
  }
  translated
}
