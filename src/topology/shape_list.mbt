// build123d's ShapeList and GroupBy: lists of shapes with selectors.
// Python's single `filter_by(Axis | Plane | GeomType | callable)` is split
// into one method per kind of argument.

///|
/// An ordered list of shapes of one type (build123d `ShapeList`).
struct ShapeList[T] {
  items : Array[T]
}

///|
#alias(new, pending_deprecated="Use `ShapeList(...)` instead")
pub fn[T] ShapeList::ShapeList(items : Array[T]) -> ShapeList[T] {
  { items, }
}

///|
pub fn[T] ShapeList::length(self : ShapeList[T]) -> Int32 {
  self.items.length()
}

///|
pub fn[T] ShapeList::is_empty(self : ShapeList[T]) -> Bool {
  self.items.is_empty()
}

///|
#alias("_[_]")
pub fn[T] ShapeList::at(self : ShapeList[T], index : Int32) -> T {
  let i = if index < 0 { self.items.length() + index } else { index }
  self.items[i]
}

///|
pub fn[T] ShapeList::iter(self : ShapeList[T]) -> Iter[T] {
  self.items.iter()
}

///|
pub fn[T] ShapeList::to_array(self : ShapeList[T]) -> Array[T] {
  self.items.copy()
}

///|
/// The first item; raises for an empty list.
pub fn[T] ShapeList::first(self : ShapeList[T]) -> T raise {
  match self.items.get(0) {
    Some(x) => x
    None => raise value_error("Can't get the first item of an empty ShapeList")
  }
}

///|
/// The last item; raises for an empty list.
pub fn[T] ShapeList::last(self : ShapeList[T]) -> T raise {
  match self.items.last() {
    Some(x) => x
    None => raise value_error("Can't get the last item of an empty ShapeList")
  }
}

///|
/// build123d's `+`: both lists, one after the other.
pub fn[T] ShapeList::concat(
  self : ShapeList[T],
  other : ShapeList[T],
) -> ShapeList[T] {
  { items: [..self.items, ..other.items], }
}

///|
pub impl[T] Add for ShapeList[T] with fn add(self, other) {
  self.concat(other)
}

///|
pub impl[T : ShapeLike] Sub for ShapeList[T] with fn sub(self, other) {
  self.difference(other)
}

///|
pub impl[T : ShapeLike] BitAnd for ShapeList[T] with fn land(self, other) {
  self.intersection(other)
}

///|
/// build123d's `-`: the items not in `other`.
pub fn[T : ShapeLike] ShapeList::difference(
  self : ShapeList[T],
  other : ShapeList[T],
) -> ShapeList[T] {
  {
    items: self.items.filter(x => {
      !other.items.iter().any(y => shapes_equal(x, y))
    }),
  }
}

///|
/// build123d's `&`: the items also in `other`.
pub fn[T : ShapeLike] ShapeList::intersection(
  self : ShapeList[T],
  other : ShapeList[T],
) -> ShapeList[T] {
  {
    items: self.items.filter(x => {
      other.items.iter().any(y => shapes_equal(x, y))
    }),
  }
}

///|
/// The items for which `predicate` holds (or not, with `reverse`).
pub fn[T] ShapeList::filter_by(
  self : ShapeList[T],
  predicate : (T) -> Bool raise?,
  reverse~ : Bool = false,
) -> ShapeList[T] raise? {
  let out = []
  for x in self.items {
    if predicate(x) != reverse {
      out.push(x)
    }
  }
  { items: out, }
}

///|
/// The axis of a planar face (its normal through its centre), of a
/// revolved face, or of a straight edge, as build123d's filter_by(Axis).
fn[T : ShapeLike] shape_axis(shape : T) -> @geometry.Axis? raise {
  let raw = raw_of(shape)
  if shape.is_empty() {
    return None
  }
  match raw_type(raw) {
    Face => {
      if raw_face_is_planar(raw, @geometry.tolerance) {
        let out = FixedArray::make(6, 0.0)
        raw_face_normal_uv_min(raw, out)
        let normal = @geometry.Vector::new(out[3], out[4], out[5]).normalized()
        return Some(@geometry.Axis::new(shape.center(), normal))
      }
      let out = FixedArray::make(6, 0.0)
      if raw_face_axis_of_rotation(raw, out) {
        Some(
          @geometry.Axis::new(
            @geometry.Vector::new(out[0], out[1], out[2]),
            @geometry.Vector::new(out[3], out[4], out[5]),
          ),
        )
      } else {
        None
      }
    }
    Edge =>
      if shape.geom_type() == Line {
        let range = FixedArray::make(2, 0.0)
        raw_edge_range(raw, range)
        let out = FixedArray::make(6, 0.0)
        raw_edge_d1(raw, range[0], out)
        let dir = @geometry.Vector::new(out[3], out[4], out[5]).normalized()
        Some(
          @geometry.Axis::new(
            @geometry.Vector::new(out[0], out[1], out[2]),
            dir,
          ),
        )
      } else {
        None
      }
    _ => None
  }
}

///|
/// The faces and straight edges parallel to `axis` (build123d's
/// `filter_by(Axis)`).
pub fn[T : ShapeLike] ShapeList::filter_by_axis(
  self : ShapeList[T],
  axis : @geometry.Axis,
  reverse~ : Bool = false,
  tolerance~ : Double = 1.0e-5,
) -> ShapeList[T] raise {
  self.filter_by(reverse~, s => {
    match shape_axis(s) {
      Some(a) => axis.is_parallel(a, angular_tolerance=tolerance)
      None => false
    }
  })
}

///|
/// The planar faces parallel to `plane` (build123d's `filter_by(Plane)`,
/// for faces; edges and wires are not supported yet and never match).
pub fn[T : ShapeLike] ShapeList::filter_by_plane(
  self : ShapeList[T],
  plane : @geometry.Plane,
  reverse~ : Bool = false,
  tolerance~ : Double = 1.0e-5,
) -> ShapeList[T] raise {
  let plane_axis = @geometry.Axis::new(plane.origin, plane.z_dir)
  self.filter_by(reverse~, s => {
    let raw = raw_of(s)
    if s.is_empty() ||
      raw_type(raw) != Face ||
      !raw_face_is_planar(raw, @geometry.tolerance) {
      return false
    }
    let out = FixedArray::make(6, 0.0)
    raw_face_normal_uv_min(raw, out)
    let normal = @geometry.Vector::new(out[3], out[4], out[5]).normalized()
    plane_axis.is_parallel(
      @geometry.Axis::new(s.center(), normal),
      angular_tolerance=tolerance,
    )
  })
}

///|
/// The items of one geometry type (build123d's `filter_by(GeomType)`).
pub fn[T : ShapeLike] ShapeList::filter_by_geom_type(
  self : ShapeList[T],
  geom_type : @enums.GeomType,
  reverse~ : Bool = false,
) -> ShapeList[T] raise {
  self.filter_by(reverse~, s => s.geom_type() == geom_type)
}

///|
/// Position of a shape's centre along an axis.
fn[T : ShapeLike] axis_key(
  inverse : @geometry.Location,
  shape : T,
) -> Double raise {
  let c = shape.center()
  inverse.mul(@geometry.Location::pos(x=c.x, y=c.y, z=c.z)).position().z
}

///|
/// The items whose centres lie between `minimum` and `maximum` along
/// `axis`, sorted along it (build123d `filter_by_position`).
pub fn[T : ShapeLike] ShapeList::filter_by_position(
  self : ShapeList[T],
  axis : @geometry.Axis,
  minimum : Double,
  maximum : Double,
  inclusive~ : (Bool, Bool) = (true, true),
) -> ShapeList[T] raise {
  let plane = @geometry.Plane::from_axis(axis)
  let (lo_in, hi_in) = inclusive
  self
  .filter_by(o => {
    let z = plane.to_local_coords(o.center()).z
    (if lo_in { minimum <= z } else { minimum < z }) &&
    (if hi_in { z <= maximum } else { z < maximum })
  })
  .sort_by(axis)
}

///|
/// The items whose `measure` is `value`, within `tolerance`
/// (build123d `filter_by_value`).
pub fn[T] ShapeList::filter_by_value(
  self : ShapeList[T],
  measure : (T) -> Double raise?,
  value : Double,
  tolerance~ : Double = @geometry.tolerance,
  reverse~ : Bool = false,
) -> ShapeList[T] raise? {
  self.filter_by(reverse~, o => (measure(o) - value).abs() <= tolerance)
}

///|
/// Stable sort by a key, as Python's `sorted` (also with `reverse`).
fn[T, K : Compare] sorted_by_key(
  items : Array[T],
  key : (T) -> K raise?,
  reverse : Bool,
) -> Array[T] raise? {
  let keyed = FixedArray::makei(items.length(), i => (key(items[i]), i))
  keyed.stable_sort_by((a, b) => {
    if reverse {
      b.0.compare(a.0)
    } else {
      a.0.compare(b.0)
    }
  })
  Array::makei(items.length(), i => items[keyed[i].1])
}

///|
/// Sorted by the position of the centres along `axis` (build123d
/// `sort_by(Axis)`).
pub fn[T : ShapeLike] ShapeList::sort_by(
  self : ShapeList[T],
  axis : @geometry.Axis,
  reverse~ : Bool = false,
) -> ShapeList[T] raise {
  let inverse = axis.location().inverse()
  { items: sorted_by_key(self.items, o => axis_key(inverse, o), reverse), }
}

///|
/// Sorted by a key computed from each item (build123d `sort_by(callable)`).
pub fn[T, K : Compare] ShapeList::sort_by_key(
  self : ShapeList[T],
  key : (T) -> K raise?,
  reverse~ : Bool = false,
) -> ShapeList[T] raise? {
  { items: sorted_by_key(self.items, key, reverse), }
}

///|
/// Sorted by the distance of the centres from a point (build123d
/// `sort_by_distance`, for a point).
pub fn[T : ShapeLike] ShapeList::sort_by_distance(
  self : ShapeList[T],
  point : @geometry.Vector,
  reverse~ : Bool = false,
) -> ShapeList[T] raise {
  {
    items: sorted_by_key(
      self.items,
      o => (o.center() - point).length(),
      reverse,
    ),
  }
}

///|
/// Shapes grouped by a key, in key order (build123d `GroupBy`).
struct GroupBy[T] {
  keys : Array[Double]
  groups : Array[ShapeList[T]]
}

///|
pub fn[T] GroupBy::length(self : GroupBy[T]) -> Int32 {
  self.groups.length()
}

///|
#alias("_[_]")
pub fn[T] GroupBy::at(self : GroupBy[T], index : Int32) -> ShapeList[T] {
  let i = if index < 0 { self.groups.length() + index } else { index }
  self.groups[i]
}

///|
pub fn[T] GroupBy::iter(self : GroupBy[T]) -> Iter[ShapeList[T]] {
  self.groups.iter()
}

///|
pub fn[T] GroupBy::keys(self : GroupBy[T]) -> Array[Double] {
  self.keys.copy()
}

///|
/// The group whose key is `key` (build123d `GroupBy.group`).
pub fn[T] GroupBy::group(self : GroupBy[T], key : Double) -> ShapeList[T] raise {
  for i, k in self.keys {
    if k == key {
      return self.groups[i]
    }
  }
  raise value_error("Key \{key} not found in groups")
}

///|
/// The group that contains `shape` (build123d `GroupBy.group_for`).
pub fn[T : ShapeLike] GroupBy::group_for(
  self : GroupBy[T],
  shape : T,
) -> ShapeList[T] raise {
  for g in self.groups {
    if g.items.iter().any(x => shapes_equal(x, shape)) {
      return g
    }
  }
  raise value_error("Shape not found in any group")
}

///|
fn[T] group_sorted(
  items : Array[T],
  key : (T) -> Double raise?,
  reverse : Bool,
) -> GroupBy[T] raise? {
  let keyed = items.map(x => (key(x), x))
  let order = sorted_by_key(keyed, kx => kx.0, reverse)
  let keys = []
  let groups : Array[Array[T]] = []
  for kx in order {
    if keys.last() is Some(k) && k == kx.0 {
      groups[groups.length() - 1].push(kx.1)
    } else {
      keys.push(kx.0)
      groups.push([kx.1])
    }
  }
  { keys, groups: groups.map(ShapeList::new), }
}

///|
/// Group by the position of the centres along `axis`, rounded to
/// `tol_digits` decimals (build123d `group_by(Axis)`).
pub fn[T : ShapeLike] ShapeList::group_by(
  self : ShapeList[T],
  axis~ : @geometry.Axis = @geometry.Axis::z(),
  reverse~ : Bool = false,
  tol_digits~ : Int32 = @geometry.tol_digits,
) -> GroupBy[T] raise {
  let inverse = axis.location().inverse()
  group_sorted(
    self.items,
    o => @geometry.py_round(axis_key(inverse, o), tol_digits),
    reverse,
  )
}

///|
/// Group by a key computed from each item, rounded to `tol_digits`
/// decimals (build123d `group_by(callable)`).
pub fn[T] ShapeList::group_by_key(
  self : ShapeList[T],
  key : (T) -> Double raise?,
  reverse~ : Bool = false,
  tol_digits~ : Int32 = @geometry.tol_digits,
) -> GroupBy[T] raise? {
  group_sorted(self.items, o => @geometry.py_round(key(o), tol_digits), reverse)
}

///|
fn[T, U] flat_map_shapes(
  self : ShapeList[T],
  f : (T) -> ShapeList[U] raise,
) -> ShapeList[U] raise {
  let out = []
  for x in self.items {
    out.append(f(x).items)
  }
  { items: out, }
}

///|
pub fn[T : ShapeLike] ShapeList::vertices(
  self : ShapeList[T],
) -> ShapeList[Vertex] raise {
  flat_map_shapes(self, s => s.vertices())
}

///|
pub fn[T : ShapeLike] ShapeList::edges(
  self : ShapeList[T],
) -> ShapeList[Edge] raise {
  flat_map_shapes(self, s => s.edges())
}

///|
pub fn[T : ShapeLike] ShapeList::wires(
  self : ShapeList[T],
) -> ShapeList[Wire] raise {
  flat_map_shapes(self, s => s.wires())
}

///|
pub fn[T : ShapeLike] ShapeList::faces(
  self : ShapeList[T],
) -> ShapeList[Face] raise {
  flat_map_shapes(self, s => s.faces())
}

///|
pub fn[T : ShapeLike] ShapeList::shells(
  self : ShapeList[T],
) -> ShapeList[Shell] raise {
  flat_map_shapes(self, s => s.shells())
}

///|
pub fn[T : ShapeLike] ShapeList::solids(
  self : ShapeList[T],
) -> ShapeList[Solid] raise {
  flat_map_shapes(self, s => s.solids())
}

///|
/// The items as `Shape` values (for lists of mixed types).
pub fn[T : ShapeLike] ShapeList::to_shapes(
  self : ShapeList[T],
) -> ShapeList[Shape] {
  { items: self.items.map(s => s.as_shape()), }
}

///|
/// The items as trait objects, for boolean operations.
pub fn[T : AnyShape] ShapeList::as_any(self : ShapeList[T]) -> Array[&AnyShape] {
  self.items.map(s => (s : &AnyShape))
}
