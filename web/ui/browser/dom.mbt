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
pub extern "js" fn Element::set_attr(self : Element, name : String, value : String) -> Unit =
  #|(e, n, v) => { if (e.getAttribute(n) !== v) e.setAttribute(n, v); }

///|
pub extern "js" fn Element::set_style(self : Element, name : String, value : String) -> Unit =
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
pub extern "js" fn Element::on(self : Element, event : String, f : () -> Unit) -> Unit =
  #|(e, ev, f) => e.addEventListener(ev, () => f())

///|
/// Call `f` with the key pressed while `self` has focus.
pub extern "js" fn Element::on_key(self : Element, f : (String) -> Unit) -> Unit =
  #|(e, f) => e.addEventListener("keydown", (x) => f(x.key))

///|
/// Call `f` with the element's new size whenever it changes.
pub extern "js" fn Element::on_resize(self : Element, f : (Double, Double) -> Unit) -> Unit =
  #|(e, f) => new ResizeObserver(() => f(e.clientWidth, e.clientHeight)).observe(e)
