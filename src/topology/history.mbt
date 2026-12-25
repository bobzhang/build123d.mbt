// build123d/topology/history.py: what an operation did to the sub-shapes of
// its inputs, as the kernel reports it - which it left alone, which it
// rebuilt (modified), which it made from another (generated) and which it
// removed. A ShapeHistory wraps OpenCascade's BRepTools_History (an opaque
// handle from shim/history_shim.cpp, freed like a shape), so the record of
// one operation can be merged with the next and the chain read from the
// original inputs to the final result.
//
// A shape made by an operation that records carries the record (build123d's
// `_history`, `history()` here), with the place the shape stood when it was
// recorded; `vertices`, `edges`, `wires`, `faces`, `shells` and `solids`
// take `select=Last` (what the operation brought in or created) or
// `select=New` (what it created outright) and answer from it. The builders
// answer their selectors the same way.
//
// Recording operations: fuse, cut and common (with the clean that follows
// them), clean, split, the 3D fillet and chamfer, the 2D fillet and chamfer
// of faces and the chamfer of wires (BRepFilletAPI_MakeFillet2d), sewing a
// sheet, split_by_silhouette, moves and transformed copies. build123d's
// MakeShapeLike protocol (Modified/Generated of a BRepBuilderAPI_MakeShape)
// lives in the shim, where the algorithms are: `from_algorithm`,
// `from_boolean`, `from_unify` and `from_sewing` are collected there as each
// operation runs. Not recorded here: the custom Wire.fillet_2d,
// extrude_taper's draft, Solid.draft and joining edges into a Curve. The
// sewing build123d records when a Shell is added to (Shell + Face) has no
// counterpart, as that operation is a plain fuse here.

///|
/// The record of what an operation did to its inputs' sub-shapes (build123d
/// `ShapeHistory`). Each tracked sub-shape (vertex, edge, face, solid) of
/// an input ends up untouched, modified, generating or removed. A record
/// also knows which inputs were already there (`before`) and which the
/// operation brought in (`brought`), which is what lets a sub-shape of the
/// result be classified as last or new.
///
/// Shared, like a Python object: `merge` and `with_inputs` change it in
/// place for every holder.
struct ShapeHistory {
  raw : RawShape
  mut before : Array[RawShape]
  mut brought : Array[RawShape]
  mut traces : (Trace, Trace)?
}

///|
/// A ShapeHistory read from the result's side for a set of inputs
/// (build123d `Trace`): for any sub-shape of the result, whether it was one
/// of the inputs' sub-shapes left untouched, was modified from one, or was
/// generated from one.
struct Trace {
  raw : RawShape
}

///|
pub impl Show for ShapeHistory with fn output(self, logger) {
  let has = raw_history_has(self.raw)
  logger.write_string(
    "ShapeHistory(modified=\{(has & 1) != 0}, generated=\{(has & 2) != 0}, removed=\{(has & 4) != 0})",
  )
}

///|
fn ShapeHistory::of_raw(
  raw : RawShape,
  before : Array[RawShape],
  brought : Array[RawShape],
) -> ShapeHistory {
  { raw, before, brought, traces: None, }
}

///|
fn raws_of_any(shapes : Array[&AnyShape]) -> Array[RawShape] {
  shapes.filter(s => !any_is_empty(s)).map(any_raw)
}

///|
/// An empty record: every sub-shape of the inputs untouched.
#alias(new, pending_deprecated="Use `ShapeHistory(...)` instead")
pub fn ShapeHistory::ShapeHistory(
  before~ : Array[&AnyShape] = [],
  brought~ : Array[&AnyShape] = [],
) -> ShapeHistory {
  ShapeHistory::of_raw(
    raw_history_new(),
    raws_of_any(before),
    raws_of_any(brought),
  )
}

///|
fn ShapeHistory::empty_raw(
  before : Array[RawShape],
  brought : Array[RawShape],
) -> ShapeHistory {
  ShapeHistory::of_raw(raw_history_new(), before, brought)
}

///|
/// The record the last recording shim call kept, if it kept one.
fn taken_history(
  before : Array[RawShape],
  brought : Array[RawShape],
) -> ShapeHistory? {
  let raw = raw_history_take()
  if raw_is_null(raw) {
    None
  } else {
    Some(ShapeHistory::of_raw(raw, before, brought))
  }
}

///|
/// The record of moving a shape: each sub-shape modified into its moved
/// self (build123d `from_relocation`). Sub-shapes whose place did not
/// change are left untouched.
pub fn ShapeHistory::from_relocation(
  before : &AnyShape,
  after : &AnyShape,
) -> ShapeHistory raise {
  ShapeHistory::raw_relocation(any_raw(before), any_raw(after))
}

///|
fn ShapeHistory::raw_relocation(
  before : RawShape,
  after : RawShape,
) -> ShapeHistory raise {
  ShapeHistory::of_raw(
    check(raw_history_from_relocation(before, after)),
    [before],
    [],
  )
}

///|
/// The records `shapes` carry from the operations that made them, merged
/// into one, or None if none carries one (build123d `ShapeHistory.of`; a
/// record several shapes share is taken once).
pub fn ShapeHistory::of(shapes : Array[&AnyShape]) -> ShapeHistory? {
  let found = []
  for s in shapes {
    if s.shape_data().history is Some(h) &&
      !found.iter().any(f => physical_equal(f, h)) {
      found.push(h)
    }
  }
  match found.length() {
    0 => None
    1 => Some(found[0])
    _ => {
      let before = []
      let brought = []
      for h in found {
        before.append(h.before)
        brought.append(h.brought)
      }
      let merged = ShapeHistory::empty_raw(before, brought)
      for h in found {
        ignore(merged.merge(Some(h)))
      }
      Some(merged)
    }
  }
}

///|
/// Record that `before` was rebuilt into `after`, for what an algorithm did
/// but does not say (build123d `add_modified`).
pub fn ShapeHistory::add_modified(
  self : ShapeHistory,
  before : &AnyShape,
  after : &AnyShape,
) -> ShapeHistory {
  if !any_is_empty(before) && !any_is_empty(after) {
    ignore(raw_history_add_modified(self.raw, any_raw(before), any_raw(after)))
    self.traces = None
  }
  self
}

///|
/// Extend this record with the operation that came after it (build123d
/// `merge`); None leaves it as it is.
pub fn ShapeHistory::merge(
  self : ShapeHistory,
  later : ShapeHistory?,
) -> ShapeHistory {
  if later is Some(l) {
    ignore(raw_history_merge(self.raw, l.raw))
    self.traces = None
  }
  self
}

///|
/// Say which inputs were already there and which were brought in
/// (build123d `with_inputs`).
pub fn ShapeHistory::with_inputs(
  self : ShapeHistory,
  before : Array[&AnyShape],
  brought : Array[&AnyShape],
) -> ShapeHistory {
  self.set_inputs(raws_of_any(before), raws_of_any(brought))
}

///|
fn ShapeHistory::set_inputs(
  self : ShapeHistory,
  before : Array[RawShape],
  brought : Array[RawShape],
) -> ShapeHistory {
  self.before = before
  self.brought = brought
  self.traces = None
  self
}

///|
/// The inputs that were already there.
pub fn ShapeHistory::before(self : ShapeHistory) -> Array[Shape] {
  self.before.map(Shape::cast_raw)
}

///|
/// The inputs the operation brought in.
pub fn ShapeHistory::brought(self : ShapeHistory) -> Array[Shape] {
  self.brought.map(Shape::cast_raw)
}

///|
fn ShapeHistory::from_sides(self : ShapeHistory) -> (Trace, Trace) {
  match self.traces {
    Some(t) => t
    None => {
      let t = (self.raw_trace(self.before), self.raw_trace(self.brought))
      self.traces = Some(t)
      t
    }
  }
}

///|
fn ShapeHistory::is_last_raw(self : ShapeHistory, raw : RawShape) -> Bool {
  let (from_before, from_brought) = self.from_sides()
  if (from_brought.query(raw) & 3) != 0 {
    return true
  }
  (from_before.query(raw) & 3) == 0
}

///|
fn ShapeHistory::is_new_raw(self : ShapeHistory, raw : RawShape) -> Bool {
  let (from_before, from_brought) = self.from_sides()
  (from_brought.query(raw) & 3) == 0 && (from_before.query(raw) & 3) == 0
}

///|
/// Did the operation bring this sub-shape of the result in, or create it?
/// One that descends from something brought in, untouched or rebuilt, is
/// last; one that descends only from what was there before is not; one the
/// record can't attribute to any input is new, and so last (build123d
/// `is_last`).
pub fn ShapeHistory::is_last(self : ShapeHistory, shape : &AnyShape) -> Bool {
  if any_is_empty(shape) {
    return false
  }
  self.is_last_raw(any_raw(shape))
}

///|
/// Did this sub-shape of the result exist in no input, in any form
/// (build123d `is_new`)?
pub fn ShapeHistory::is_new(self : ShapeHistory, shape : &AnyShape) -> Bool {
  if any_is_empty(shape) {
    return false
  }
  self.is_new_raw(any_raw(shape))
}

///|
fn shapes_of_compound(raw : RawShape) -> Array[Shape] {
  if raw_is_null(raw) {
    []
  } else {
    raw_children(raw).map(Shape::cast_raw)
  }
}

///|
/// What an input sub-shape was rebuilt into, if anything.
pub fn ShapeHistory::modified(
  self : ShapeHistory,
  shape : &AnyShape,
) -> Array[Shape] {
  if any_is_empty(shape) {
    return []
  }
  shapes_of_compound(raw_history_modified(self.raw, any_raw(shape)))
}

///|
/// What was made from an input sub-shape, if anything.
pub fn ShapeHistory::generated(
  self : ShapeHistory,
  shape : &AnyShape,
) -> Array[Shape] {
  if any_is_empty(shape) {
    return []
  }
  shapes_of_compound(raw_history_generated(self.raw, any_raw(shape)))
}

///|
/// Was an input sub-shape removed by the operation?
pub fn ShapeHistory::is_removed(self : ShapeHistory, shape : &AnyShape) -> Bool {
  !any_is_empty(shape) && raw_history_is_removed(self.raw, any_raw(shape))
}

///|
/// Does the record say any sub-shape was modified (BRepTools_History
/// `HasModified`)?
pub fn ShapeHistory::has_modified(self : ShapeHistory) -> Bool {
  (raw_history_has(self.raw) & 1) != 0
}

///|
pub fn ShapeHistory::has_generated(self : ShapeHistory) -> Bool {
  (raw_history_has(self.raw) & 2) != 0
}

///|
pub fn ShapeHistory::has_removed(self : ShapeHistory) -> Bool {
  (raw_history_has(self.raw) & 4) != 0
}

///|
fn ShapeHistory::raw_trace(
  self : ShapeHistory,
  inputs : Array[RawShape],
) -> Trace {
  { raw: raw_history_trace(self.raw, FixedArray::from_array(inputs)), }
}

///|
/// Index the record from the result's side for the given inputs.
pub fn ShapeHistory::trace(
  self : ShapeHistory,
  inputs : Array[&AnyShape],
) -> Trace {
  self.raw_trace(raws_of_any(inputs))
}

///|
fn Trace::query(self : Trace, raw : RawShape) -> Int32 {
  if raw_is_null(self.raw) {
    0
  } else {
    raw_trace_query(self.raw, raw)
  }
}

///|
/// Was this result sub-shape an input sub-shape, unchanged?
pub fn Trace::is_untouched(self : Trace, shape : &AnyShape) -> Bool {
  (self.query(any_raw(shape)) & 1) != 0
}

///|
/// Was this result sub-shape rebuilt from an input sub-shape?
pub fn Trace::is_modified(self : Trace, shape : &AnyShape) -> Bool {
  (self.query(any_raw(shape)) & 2) != 0
}

///|
/// Was this result sub-shape made from an input sub-shape of another kind?
pub fn Trace::is_generated(self : Trace, shape : &AnyShape) -> Bool {
  (self.query(any_raw(shape)) & 4) != 0
}

///|
/// Did this result sub-shape come from the inputs in any way?
pub fn Trace::is_descendant(self : Trace, shape : &AnyShape) -> Bool {
  self.query(any_raw(shape)) != 0
}

///|
/// Every distinct vertex, edge, face and solid of the given shapes
/// (build123d `tracked_subshapes`).
pub fn tracked_subshapes(shapes : Array[&AnyShape]) -> Array[Shape] {
  shapes_of_compound(
    raw_tracked_subshapes(FixedArray::from_array(raws_of_any(shapes))),
  )
}

// ---------------------------------------------------------------------------
// The record a shape carries

///|
/// Note the record of how the shape was made, where it stands now
/// (build123d `_made_by`).
fn ShapeData::made_by(self : ShapeData, history : ShapeHistory?) -> Unit {
  self.history = history
  self.history_at = match history {
    Some(_) if !raw_is_empty(self.raw) => Some(raw_history_anchor(self.raw))
    _ => None
  }
}

///|
/// Give `shape` the record of the operation that made it (build123d
/// `_made_by`), for `select=Last` and `select=New`; None takes it away.
pub fn made_by(shape : &AnyShape, history : ShapeHistory?) -> Unit {
  shape.shape_data().made_by(history)
}

///|
/// A copy of the attributes around a moved or relocated copy of the
/// shape: the record goes with it, still naming the sub-shapes where the
/// shape stood when it was recorded (build123d `_placed` keeps `_history`
/// and `_history_at`).
fn ShapeData::relocated(self : ShapeData, raw : RawShape) -> ShapeData {
  let data = self.with_raw(raw)
  if !raw_is_empty(raw) {
    data.history = self.history
    data.history_at = self.history_at
  }
  data
}

///|
/// The record, brought to where the shape is now (build123d
/// `_history_here`): a relocated shape's record names the sub-shapes where
/// it was, so an operation extending the record needs it chained forward.
fn ShapeData::history_here(self : ShapeData) -> ShapeHistory? {
  match (self.history, self.history_at) {
    (Some(h), Some(anchor)) if !raw_is_empty(self.raw) &&
      !raw_history_same_location(anchor, self.raw) => {
      let here = ShapeHistory::empty_raw(h.before, h.brought).merge(Some(h))
      let recorded = raw_history_key(anchor, self.raw, self.raw)
      let moved = ShapeHistory::raw_relocation(recorded, self.raw) catch {
        _ => return Some(here)
      }
      Some(here.merge(Some(moved)))
    }
    _ => self.history
  }
}

///|
/// The record of a transformed copy (build123d `_transformed` chains the
/// transform's record after the shape's own); None when the shape has no
/// record or the copy can't be matched.
fn ShapeData::transformed_history(
  self : ShapeData,
  copy : RawShape,
) -> ShapeHistory? {
  guard self.history is Some(h) else { return None }
  let source = match self.history_at {
    Some(anchor) if !raw_history_same_location(anchor, self.raw) =>
      raw_history_key(anchor, self.raw, self.raw)
    _ => self.raw
  }
  let step = raw_history_from_copy(source, copy)
  if raw_is_null(step) {
    return None
  }
  Some(
    ShapeHistory::empty_raw(h.before, h.brought)
    .merge(Some(h))
    .merge(Some(ShapeHistory::of_raw(step, [], []))),
  )
}

///|
fn select_name(select : @enums.Select) -> String {
  match select {
    All => "ALL"
    Last => "LAST"
    New => "NEW"
  }
}

///|
/// Narrow a list of this shape's sub-shapes by what the operation that made
/// it did (build123d `Shape._select`).
fn[T : ShapeLike] select_recorded(
  data : ShapeData,
  shapes : ShapeList[T],
  select : @enums.Select,
) -> ShapeList[T] raise {
  if select == All {
    return shapes
  }
  guard data.history is Some(record) else {
    raise value_error(
      "Select.\{select_name(select)} needs a record of how this shape was made, and this one has none - it is the result of no recorded operation",
    )
  }
  // the record names the sub-shapes where the shape was when it was
  // recorded: map each back there to look it up
  let key = match data.history_at {
    Some(anchor) if !raw_is_empty(data.raw) &&
      !raw_history_same_location(anchor, data.raw) =>
      (raw : RawShape) => raw_history_key(anchor, data.raw, raw)
    _ => (raw : RawShape) => raw
  }
  shapes.filter_by(s => {
    let k = key(raw_of(s))
    if select == Last {
      record.is_last_raw(k)
    } else {
      record.is_new_raw(k)
    }
  })
}

///|
/// The same shape without a record (build123d re-wrapping `shape.wrapped`):
/// what an operation that starts from a shape builds on, so the record it
/// makes begins at that shape rather than carrying on from how it was made.
pub fn[S : ShapeLike] unrecorded(shape : S) -> S {
  ShapeLike::from_data(data_of(shape).with_raw(raw_of(shape)))
}
