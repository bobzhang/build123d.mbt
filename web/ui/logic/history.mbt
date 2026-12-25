///|
/// A model and its parameters: what the page shows, and what undo
/// returns to.
#derive(Eq, Debug)
pub(all) struct Snapshot {
  model : Int32
  values : Array[Double]
}

///|
/// The edit history. `current` is on screen; `committed` is where the last
/// edit ended. They differ while a slider is being dragged: the drag
/// becomes one step when it ends (`settle`), so undo takes it back whole.
#derive(Eq, Debug)
pub(all) struct Edits {
  current : Snapshot
  committed : Snapshot
  past : Array[Snapshot]
  future : Array[Snapshot]
}

///|
/// How many steps undo remembers.
pub let history_limit : Int32 = 100

///|
#alias(new, pending_deprecated="Use `Edits(...)` instead")
pub fn Edits::Edits(start : Snapshot) -> Edits {
  { current: start, committed: start, past: [], future: [], }
}

///|
/// Show `s` without making it a step yet (a slider being dragged).
pub fn Edits::preview(self : Edits, s : Snapshot) -> Edits {
  { ..self, current: s, }
}

///|
/// Make what is on screen a step, if it changed since the last one.
pub fn Edits::settle(self : Edits) -> Edits {
  if self.current == self.committed {
    return self
  }
  let past = self.past.copy()
  past.push(self.committed)
  if past.length() > history_limit {
    past.remove(0) |> ignore
  }
  { current: self.current, committed: self.current, past, future: [], }
}

///|
/// Show `s` as a step of its own.
pub fn Edits::commit(self : Edits, s : Snapshot) -> Edits {
  self.preview(s).settle()
}

///|
pub fn Edits::can_undo(self : Edits) -> Bool {
  self.current != self.committed || self.past.length() > 0
}

///|
pub fn Edits::can_redo(self : Edits) -> Bool {
  self.current == self.committed && self.future.length() > 0
}

///|
/// Back one step (an unfinished drag counts as one).
pub fn Edits::undo(self : Edits) -> Edits {
  let e = self.settle()
  guard e.past.last() is Some(back) else { return e }
  let past = e.past.copy()
  past.pop() |> ignore
  let future = e.future.copy()
  future.push(e.current)
  { current: back, committed: back, past, future, }
}

///|
/// Forward one step, after an undo.
pub fn Edits::redo(self : Edits) -> Edits {
  guard self.can_redo() && self.future.last() is Some(next) else { return self }
  let future = self.future.copy()
  future.pop() |> ignore
  let past = self.past.copy()
  past.push(self.current)
  { current: next, committed: next, past, future, }
}
