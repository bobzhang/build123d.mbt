///|
/// The location's hash, with its #, decoded (as it is when it can't be:
/// a stray %).
pub extern "js" fn get_hash() -> String =
  #|() => { try { return decodeURIComponent(location.hash); } catch { return location.hash; } }

///|
/// Change the hash without adding to the browser's history.
pub extern "js" fn replace_hash(hash : String) -> Unit =
  #|(hash) => { if (location.hash !== hash) history.replaceState(null, "", hash); }

///|
/// Call `f` when the user changes the hash (by hand, or back and forward).
pub extern "js" fn on_hash_change(f : () -> Unit) -> Unit =
  #|(f) => window.addEventListener("hashchange", () => f())

///|
/// Call `undo` on ⌘Z / Ctrl+Z and `redo` on ⇧⌘Z / Ctrl+Y / Ctrl+Shift+Z,
/// except while typing in a text or number box, which has its own undo.
pub extern "js" fn on_undo_keys(undo : () -> Unit, redo : () -> Unit) -> Unit =
  #|(undo, redo) => document.addEventListener("keydown", (e) => {
  #|  const t = e.target;
  #|  if (t && (t.isContentEditable || (t.tagName === "INPUT" && t.type !== "range" && t.type !== "checkbox") || t.tagName === "TEXTAREA")) return;
  #|  if (!(e.metaKey || e.ctrlKey) || e.altKey) return;
  #|  const k = e.key.toLowerCase();
  #|  if (k === "z" && !e.shiftKey) { e.preventDefault(); undo(); }
  #|  else if ((k === "z" && e.shiftKey) || k === "y") { e.preventDefault(); redo(); }
  #|})

///|
/// Fetch `url` as text: `ok` gets it; nothing happens when it fails.
pub extern "js" fn fetch_text(url : String, ok : (String) -> Unit) -> Unit =
  #|(url, ok) => { fetch(url).then((r) => r.ok ? r.text() : Promise.reject()).then(ok, () => {}); }

///|
/// `x` as the reader's locale writes it, with at most `digits` decimals.
pub extern "js" fn locale_number(x : Double, digits : Int32) -> String =
  #|(x, d) => x.toLocaleString(undefined, { maximumFractionDigits: d })

///|
/// Run `f` after the next render.
pub extern "js" fn next_frame(f : () -> Unit) -> Unit =
  #|(f) => requestAnimationFrame(() => f())

///|
/// Set a text or number box's shown value (a controlled input the user
/// typed into keeps its text otherwise).
pub extern "js" fn set_input_value(id : String, value : String) -> Unit =
  #|(id, value) => { const e = document.getElementById(id); if (e && e.value !== value) e.value = value; }

///|
/// Focus a box and select its text.
pub extern "js" fn focus_select(id : String) -> Unit =
  #|(id) => { const e = document.getElementById(id); if (e) { e.focus(); e.select?.(); } }

///|
/// Set the document's title.
pub extern "js" fn set_title(title : String) -> Unit =
  #|(t) => { document.title = t; }

///|
/// The window's height in pixels.
pub extern "js" fn window_height() -> Double =
  #|() => window.innerHeight

///|
/// A number the page saved in this browser under `key` (see
/// `store_number`), or NaN when there is none.
pub extern "js" fn stored_number(key : String) -> Double =
  #|(k) => { try { return parseFloat(localStorage.getItem(k) ?? ""); } catch { return NaN; } }

///|
/// Save a number in this browser, for the next visit.
pub extern "js" fn store_number(key : String, x : Double) -> Unit =
  #|(k, x) => { try { localStorage.setItem(k, String(x)); } catch {} }

///|
/// The element that has the keyboard's focus (the page's body if none).
pub extern "js" fn active_element() -> Element =
  #|() => document.activeElement ?? document.body

///|
/// Scroll the element with this id into view, as little as needed.
pub extern "js" fn scroll_into_view(id : String) -> Unit =
  #|(id) => document.getElementById(id)?.scrollIntoView({ block: "nearest" })

///|
/// Call `f` for ⌘K (Ctrl+K elsewhere), wherever the focus is.
pub extern "js" fn on_palette_key(f : () -> Unit) -> Unit =
  #|(f) => window.addEventListener("keydown", (e) => {
  #|  if ((e.metaKey || e.ctrlKey) && !e.altKey && e.key.toLowerCase() === "k") {
  #|    e.preventDefault();
  #|    f();
  #|  }
  #|})
