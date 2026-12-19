// build123d's pack_utils.py: the growing bin packer behind pack (in
// src/build123d/pack.mbt) and the uv atlas of tessellate_with_uvs.

///|
/// A node of the packing tree (pack_utils `_Node`).
priv struct PackNode {
  mut used : Bool
  x : Double
  y : Double
  w : Double
  h : Double
  mut down : PackNode?
  mut right : PackNode?
}

///|
fn PackNode::new(
  x~ : Double = 0.0,
  y~ : Double = 0.0,
  w~ : Double = 0.0,
  h~ : Double = 0.0,
  used~ : Bool = false,
  down? : PackNode,
  right? : PackNode,
) -> PackNode {
  { used, x, y, w, h, down, right, }
}

///|
fn find_node(start : PackNode?, w : Double, h : Double) -> PackNode? {
  guard start is Some(node) else { return None }
  if node.used {
    match find_node(node.right, w, h) {
      Some(found) => Some(found)
      None => find_node(node.down, w, h)
    }
  } else if w <= node.w && h <= node.h {
    Some(node)
  } else {
    None
  }
}

///|
fn split_node(node : PackNode, w : Double, h : Double) -> PackNode {
  node.used = true
  node.down = Some(
    PackNode::new(x=node.x, y=node.y + h, w=node.w, h=node.h - h),
  )
  node.right = Some(PackNode::new(x=node.x + w, y=node.y, w=node.w - w, h~))
  node
}

///|
/// The positions that pack rectangles `width_fn(o)` by `length_fn(o)` into
/// a square-ish area, in the order of `objects` (build123d `_pack2d`, a
/// port of jakesgordon's growing bin packer).
///
/// Raises ValueError if there are no objects.
pub fn[T] pack2d(
  objects : Array[T],
  width_fn : (T) -> Double,
  length_fn : (T) -> Double,
) -> Array[(Double, Double)] raise {
  if objects.is_empty() {
    raise @geometry.ValueError("no objects to pack")
  }
  let sized = objects.mapi((i, o) => (i, width_fn(o), length_fn(o)))
  // Python sorts by min side then (stably) by max side, both descending:
  // the same as one sort by (max desc, min desc, index)
  sized.sort_by((a, b) => {
    let (ia, wa, ha) = a
    let (ib, wb, hb) = b
    let c = wb.max(hb).compare(wa.max(ha))
    if c != 0 {
      return c
    }
    let c = wb.min(hb).compare(wa.min(ha))
    if c != 0 {
      return c
    }
    ia.compare(ib)
  })
  let mut root = PackNode::new(w=sized[0].1, h=sized[0].2)
  fn grow_right(w : Double, h : Double) -> PackNode raise {
    root = PackNode::new(
      used=true,
      w=root.w + w,
      h=root.h,
      down=root,
      right=PackNode::new(x=root.w, w~, h=root.h),
    )
    guard find_node(Some(root), w, h) is Some(node) else {
      fail("Failed to grow right! w: \{w}, h: \{h}")
    }
    split_node(node, w, h)
  }

  fn grow_down(w : Double, h : Double) -> PackNode raise {
    root = PackNode::new(
      used=true,
      w=root.w,
      h=root.h + h,
      down=PackNode::new(y=root.h, w=root.w, h~),
      right=root,
    )
    guard find_node(Some(root), w, h) is Some(node) else {
      fail("Failed to grow down! w: \{w}, h: \{h}")
    }
    split_node(node, w, h)
  }

  let translations : Array[(Double, Double)] = Array::make(
    objects.length(),
    (0.0, 0.0),
  )
  for item in sized {
    let (i, w, h) = item
    let node = match find_node(Some(root), w, h) {
      Some(node) => split_node(node, w, h)
      None => {
        let can_grow_down = w <= root.w
        let can_grow_right = h <= root.h
        let should_grow_right = can_grow_right && root.h >= root.w + w
        let should_grow_down = can_grow_down && root.w >= root.h + h
        if should_grow_right {
          grow_right(w, h)
        } else if should_grow_down {
          grow_down(w, h)
        } else if can_grow_right {
          grow_right(w, h)
        } else if can_grow_down {
          grow_down(w, h)
        } else {
          fail("Failed to grow! w: \{w}, h: \{h}")
        }
      }
    }
    translations[i] = (node.x, node.y)
  }
  translations
}
