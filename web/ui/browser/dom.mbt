///|
/// A DOM element the viewer draws itself (outside rabbita's tree).
#external
pub type Element

///|
pub extern "js" fn element_by_id(id : String) -> Element =
  #|(id) => document.getElementById(id)

///|
pub extern "js" fn create(tag : String) -> Element =
  #|(tag) => document.createElement(tag)

///|
pub extern "js" fn create_svg(tag : String) -> Element =
  #|(tag) => document.createElementNS("http://www.w3.org/2000/svg", tag)

///|
pub extern "js" fn Element::append(self : Element, child : Element) -> Unit =
  #|(e, c) => e.append(c)

///|
pub extern "js" fn Element::remove(self : Element) -> Unit =
  #|(e) => e.remove()

///|
pub extern "js" fn Element::set_attr(
  self : Element,
  name : String,
  value : String,
) -> Unit =
  #|(e, n, v) => { if (e.getAttribute(n) !== v) e.setAttribute(n, v); }

///|
pub extern "js" fn Element::set_style(
  self : Element,
  name : String,
  value : String,
) -> Unit =
  #|(e, n, v) => { if (e.style.getPropertyValue(n) !== v) e.style.setProperty(n, v); }

///|
pub extern "js" fn Element::set_text(self : Element, text : String) -> Unit =
  #|(e, t) => { if (e.textContent !== t) e.textContent = t; }

///|
pub extern "js" fn Element::set_hidden(self : Element, hidden : Bool) -> Unit =
  #|(e, h) => { if (e.hidden !== h) e.hidden = h; }

///|
pub extern "js" fn Element::value(self : Element) -> String =
  #|(e) => String(e.value)

///|
pub extern "js" fn Element::set_value(self : Element, v : String) -> Unit =
  #|(e, v) => { e.value = v; }

///|
pub extern "js" fn Element::focus(self : Element) -> Unit =
  #|(e) => { e.focus(); e.select?.(); }

///|
pub extern "js" fn Element::width(self : Element) -> Double =
  #|(e) => e.clientWidth

///|
pub extern "js" fn Element::height(self : Element) -> Double =
  #|(e) => e.clientHeight

///|
/// The element's height including its border, or 0 when it isn't shown.
pub extern "js" fn Element::outer_height(self : Element) -> Double =
  #|(e) => e ? e.offsetHeight : 0

///|
pub extern "js" fn Element::on(
  self : Element,
  event : String,
  f : () -> Unit,
) -> Unit =
  #|(e, ev, f) => e.addEventListener(ev, () => f())

///|
/// Call `f` with the key pressed while `self` has focus.
pub extern "js" fn Element::on_key(
  self : Element,
  f : (String) -> Unit,
) -> Unit =
  #|(e, f) => e.addEventListener("keydown", (x) => f(x.key))

///|
/// Call `f` with the element's new size whenever it changes.
pub extern "js" fn Element::on_resize(
  self : Element,
  f : (Double, Double) -> Unit,
) -> Unit =
  #|(e, f) => new ResizeObserver(() => f(e.clientWidth, e.clientHeight)).observe(e)

///|
/// Where the element's top edge is on the screen, in pixels from the top
/// of the window (after any transform).
pub extern "js" fn Element::top(self : Element) -> Double =
  #|(e) => e.getBoundingClientRect().top

///|
/// Take back a style set with `set_style`, so the stylesheet's applies.
pub extern "js" fn Element::clear_style(self : Element, name : String) -> Unit =
  #|(e, n) => e.style.removeProperty(n)

///|
/// Follow a finger or mouse dragging the element: `start` is called once
/// a press begins to move, `follow` gets how far it has gone since it was
/// pressed, in pixels, and `end` the same and its speed when let go, in
/// pixels per millisecond. Distances count up the screen, or to the right
/// when `horizontal`. A press that hardly moves is left as a click.
extern "js" fn drag_events(
  e : Element,
  horizontal : Bool,
  start : () -> Unit,
  follow : (Double) -> Unit,
  end : (Double, Double) -> Unit,
) -> Unit =
  #|(e, horizontal, start, follow, end) => {
  #|  const at = (ev) => horizontal ? -ev.clientX : ev.clientY;
  #|  let id = null, p0 = 0, moved = false, trail = [];
  #|  e.addEventListener("pointerdown", (ev) => {
  #|    // one pointer at a time: a second finger doesn't take the drag over
  #|    if (ev.button !== 0 || id !== null) return;
  #|    ev.preventDefault(); // no text selection while dragging
  #|    id = ev.pointerId; p0 = at(ev); moved = false;
  #|    trail = [[ev.timeStamp, p0]];
  #|    e.setPointerCapture(id);
  #|  });
  #|  e.addEventListener("pointermove", (ev) => {
  #|    if (ev.pointerId !== id) return;
  #|    if (!moved && Math.abs(at(ev) - p0) > 5) { moved = true; start(); }
  #|    trail.push([ev.timeStamp, at(ev)]);
  #|    if (trail.length > 6) trail.shift();
  #|    if (moved) follow(p0 - at(ev));
  #|  });
  #|  const finish = (ev) => {
  #|    if (ev.pointerId !== id) return;
  #|    id = null;
  #|    if (!moved) return;
  #|    const [t0, pa] = trail[0];
  #|    const dt = ev.timeStamp - t0;
  #|    end(p0 - at(ev), dt > 0 ? (pa - at(ev)) / dt : 0);
  #|    // the click that ends a drag is not a tap
  #|    const eat = (c) => { c.stopPropagation(); c.preventDefault(); };
  #|    window.addEventListener("click", eat, { capture: true, once: true });
  #|    setTimeout(() => window.removeEventListener("click", eat, { capture: true }), 0);
  #|  };
  #|  e.addEventListener("pointerup", finish);
  #|  e.addEventListener("pointercancel", finish);
  #|  e.addEventListener("lostpointercapture", finish);
  #|}

///|
/// Follow the element dragged up and down (see `drag_events`): distances
/// and speeds count up the screen.
pub fn Element::on_vertical_drag(
  self : Element,
  start : () -> Unit,
  follow : (Double) -> Unit,
  end : (Double, Double) -> Unit,
) -> Unit {
  drag_events(self, false, start, follow, end)
}

///|
/// Follow the element dragged left and right (see `drag_events`):
/// distances and speeds count to the right.
pub fn Element::on_horizontal_drag(
  self : Element,
  start : () -> Unit,
  follow : (Double) -> Unit,
  end : (Double, Double) -> Unit,
) -> Unit {
  drag_events(self, true, start, follow, end)
}

///|
/// The element's width on screen, border included.
pub extern "js" fn Element::box_width(self : Element) -> Double =
  #|(e) => e.getBoundingClientRect().width

///|
/// Call `f` when a transition of the element's own `property` ends (not
/// one of its children's).
pub extern "js" fn Element::on_transition_end(
  self : Element,
  property : String,
  f : () -> Unit,
) -> Unit =
  #|(e, p, f) => e.addEventListener("transitionend", (ev) => {
  #|  if (ev.target === e && ev.propertyName === p) f();
  #|})
