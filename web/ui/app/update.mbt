///|
/// The worker, the viewer and the newest mesh live outside the state:
/// they are handles to the browser, not values to compare.
let worker : Ref[@browser.Worker?] = { val: None, }

///|
let the_viewer : Ref[@viewer.Viewer?] = { val: None, }

///|
/// The newest mesh on screen (or waiting for the viewer), to show again
/// once the viewer has loaded.
let latest : Ref[(@browser.Mesh, @logic.Snapshot)?] = { val: None, }

///|
/// Where the focus was before the palette opened, to give it back.
let focus_before : Ref[@browser.Element?] = { val: None, }

///|
/// A command that runs `f`.
fn run(f : () -> Unit) -> @cmd.Cmd {
  @cmd.custom_cmd(_ => f())
}

///|
/// A command that runs `f` once the page has been drawn.
fn after_render(f : () -> Unit) -> @cmd.Cmd {
  @cmd.custom_cmd(_ => f(), kind=@cmd.after_render)
}

///|
/// Give the focus back to where it was before the palette opened.
fn restore_focus() -> Unit {
  if focus_before.val is Some(e) {
    e.focus()
  }
  focus_before.val = None
}

///|
fn with_viewer(f : (@viewer.Viewer) -> Unit) -> @cmd.Cmd {
  run(() => if the_viewer.val is Some(v) { f(v) })
}

///|
/// Start the next build, if the worker is free and parameters wait. One
/// build at a time; while one runs only the newest parameters wait. While
/// a slider is held the build is a draft: a coarse mesh without the slow
/// measures, so the part keeps up with the slider.
fn pump(s : State) -> (State, @cmd.Cmd) {
  guard s.ready && s.building is None && s.queued else {
    return (s, @rabbita.none)
  }
  let id = s.next_id
  let job = s.edits.current
  let draft = s.edits.current != s.edits.committed
  (
    { ..s, queued: false, building: Some((id, job, draft)), next_id: id + 1, },
    run(() => {
      if worker.val is Some(w) {
        w.build(id, job.model, job.values, draft~)
      }
    }),
  )
}

///|
/// The parameters changed: update the link and build them.
fn schedule(s : State) -> (State, @cmd.Cmd) {
  let hash = @logic.format_hash(s.edits.current.model, s.edits.current.values)
  let (s, build) = pump({ ..s, queued: true, })
  (s, @rabbita.batch([run(() => @browser.replace_hash(hash)), build]))
}

///|
/// New edits are on show: a new model frames afresh and takes its own
/// edge setting.
fn moved_to(s : State, edits : @logic.Edits) -> State {
  if edits.current.model == s.edits.current.model {
    { ..s, edits, }
  } else {
    let m = @spec.models[edits.current.model]
    { ..s, edits, framed: false, edges: m.edges, view_menu: false, }
  }
}

///|
/// The parameters of the newest state, for `show_number`.
let values_now : Ref[Array[Double]] = { val: [], }

///|
/// The box of parameter `i` shows its value (a number typed out of range
/// is snapped, or one that isn't a number dropped, and the box must say
/// so even when the value is the same). The value is read when the frame
/// comes, as a slider, undo or another model may have changed it since.
fn show_number(i : Int32) -> @cmd.Cmd {
  run(() => {
    @browser.next_frame(() => {
      if values_now.val.get(i) is Some(x) {
        @browser.set_input_value("n-\{i}", @logic.fmt_value(x))
      }
    })
  })
}

///|
fn update(s : State, msg : Msg, emit : @cmd.Emit[Msg]) -> (State, @cmd.Cmd) {
  ignore(emit)
  let (next, cmd) = step(s, msg)
  values_now.val = next.values()
  (next, @rabbita.batch([cmd, sync_viewer(s, next)]))
}

///|
fn step(s : State, msg : Msg) -> (State, @cmd.Cmd) {
  match msg {
    Select(index) => {
      if index == s.edits.current.model {
        return (s, @rabbita.none)
      }
      let m = @spec.models[index]
      schedule(
        moved_to(s, s.edits.commit({ model: index, values: m.defaults(), })),
      )
    }
    Drag(i, raw) => {
      guard @logic.parse_number(raw) is Some(x) else {
        return (s, @rabbita.none)
      }
      let values = s.values().copy()
      values[i] = s.model().params[i].snap(x)
      if values == s.values() {
        return (s, @rabbita.none)
      }
      schedule({ ..s, edits: s.edits.preview({ ..s.edits.current, values, }), })
    }
    Release => {
      let s = { ..s, edits: s.edits.settle(), }
      // a draft on screen, or on its way, is built again in full
      if s.draft_shown || s.building is Some((_, _, true)) {
        pump({ ..s, queued: true, })
      } else {
        (s, @rabbita.none)
      }
    }
    Set(i, x) => {
      let x = s.model().params[i].snap(x)
      let values = s.values().copy()
      values[i] = x
      if values == s.values() {
        return (s, show_number(i))
      }
      let s = { ..s, edits: s.edits.commit({ ..s.edits.current, values, }), }
      let (s, cmd) = schedule(s)
      (s, @rabbita.batch([cmd, show_number(i)]))
    }
    EditDimension(id, i, x) =>
      if id == s.model().id {
        step(s, Set(i, x))
      } else {
        (s, @rabbita.none)
      }
    Typed(i, raw) =>
      match @logic.parse_number(raw) {
        Some(x) => step(s, Set(i, x))
        None => (s, show_number(i))
      }
    Undo =>
      if s.edits.can_undo() {
        schedule(moved_to(s, s.edits.undo()))
      } else {
        (s, @rabbita.none)
      }
    Redo =>
      if s.edits.can_redo() {
        schedule(moved_to(s, s.edits.redo()))
      } else {
        (s, @rabbita.none)
      }
    Reset => {
      let current = s.edits.current
      let defaults = s.model().defaults()
      if current.values == defaults {
        return (s, @rabbita.none)
      }
      schedule({ ..s, edits: s.edits.commit({ ..current, values: defaults, }), })
    }
    HashChanged => {
      let (model, values) = @logic.parse_hash(@browser.get_hash())
      let asked : @logic.Snapshot = { model, values, }
      if asked == s.edits.current {
        return (s, @rabbita.none)
      }
      schedule(moved_to(s, s.edits.commit(asked)))
    }
    WorkerReady => pump({ ..s, ready: true, })
    Built(id, ms, mesh) => {
      guard s.building is Some((running, job, draft)) && running == id else {
        return (s, @rabbita.none)
      }
      let s = { ..s, building: None, }
      // a result for the model on show is drawn even if newer parameters
      // wait, so dragging a slider animates the part
      if job.model != s.edits.current.model {
        return pump(s)
      }
      let refit = !s.framed
      latest.val = Some((mesh, job))
      let shown = (job, mesh.stats())
      let status = if draft { Previewed(ms) } else { Built(ms) }
      let (s, next) = pump({
        ..s,
        shown: Some(shown),
        framed: true,
        status,
        draft_shown: draft,
      })
      let draw = with_viewer(v => {
        v.show(mesh, @spec.models[job.model], job.values, refit~)
      })
      (s, @rabbita.batch([draw, next]))
    }
    BuildFailed(id, _, message) => {
      guard s.building is Some((running, job, _)) && running == id else {
        return (s, @rabbita.none)
      }
      let s = { ..s, building: None, }
      if job.model != s.edits.current.model {
        return pump(s)
      }
      pump({ ..s, status: Failed(message), })
    }
    Export(kind) => {
      // the swatch picked, or (-1) each model's own colour
      let paint = if s.colour == 0 {
        -1
      } else {
        @logic.hex_rgb(s.paint()).unwrap_or(-1)
      }
      (s, run(() => if worker.val is Some(w) { w.export_file(kind, paint~) }))
    }
    Exported(name, bytes) =>
      // the worker names the file after the model it exported
      (s, run(() => @browser.download(name, bytes)))
    ExportFailed(message) =>
      ({ ..s, status: ExportFailed(message), }, @rabbita.none)
    WorkerBroken(message) =>
      // nothing builds or exports any more
      (
        {
          ..s,
          building: None,
          ready: false,
          status: Broken("The model worker failed: \{message}"),
        },
        @rabbita.none,
      )
    ViewerBroken(message) =>
      (
        { ..s, status: Broken("The 3D view failed to load: \{message}"), },
        @rabbita.none,
      )
    Sources(text) => {
      let sources : Map[String, String] = {}
      let parsed = Some(@json.parse(text)) catch { _ => None }
      if parsed is Some(Object(items)) {
        for k, v in items {
          if v is @json.Json::String(code) {
            sources[k] = code
          }
        }
      }
      ({ ..s, sources, }, @rabbita.none)
    }
    ViewerReady(v) => {
      the_viewer.val = Some(v)
      // what it shows (if anything has built) is framed, and counts as
      // framed only if it is the model on show
      let framed = s.shown is Some((job, _)) &&
        job.model == s.edits.current.model
      let s = { ..s, framed, }
      let draw = run(() => {
        apply_all(v, s)
        if latest.val is Some((mesh, job)) {
          v.show(mesh, @spec.models[job.model], job.values, refit=true)
        }
      })
      (s, draw)
    }
    ViewChanged(name) => ({ ..s, view: name, }, @rabbita.none)
    Flip(t) =>
      match t {
        Spin => ({ ..s, spin: !s.spin, }, @rabbita.none)
        Edges => ({ ..s, edges: !s.edges, }, @rabbita.none)
        Xray => ({ ..s, xray: !s.xray, }, @rabbita.none)
        Dimensions => ({ ..s, dimensions: !s.dimensions, }, @rabbita.none)
      }
    Section(raw) =>
      match @logic.parse_number(raw) {
        Some(x) =>
          (
            { ..s, section: x.round().to_int().clamp(min=0, max=100), },
            @rabbita.none,
          )
        None => (s, @rabbita.none)
      }
    Colour(i) => ({ ..s, colour: i, }, @rabbita.none)
    Look(name) => ({ ..s, view_menu: false, }, with_viewer(v => v.look(name)))
    Fit => ({ ..s, view_menu: false, }, with_viewer(v => v.fit()))
    ViewMenu(open) => ({ ..s, view_menu: open, }, @rabbita.none)
    SheetTap => step(s, SheetTo(s.sheet.next()))
    // the viewer frames the part again once the sheet (and the toolbar on
    // it) has moved
    SheetTo(sheet) => ({ ..s, sheet, }, @rabbita.none)
    PanelWidth(w) => {
      let panel = @logic.panel_width(w)
      ({ ..s, panel, }, run(() => @browser.store_number(panel_key, panel)))
    }
    PanelBy(dx) => step(s, PanelWidth(s.panel + dx))
    PaletteToggle =>
      if s.palette is Some(_) {
        step(s, PaletteClose)
      } else {
        (
          { ..s, palette: Some({ query: "", selected: 0, }), view_menu: false, },
          @rabbita.batch([
            run(() => focus_before.val = Some(@browser.active_element())),
            after_render(() => @browser.focus_select("palette-input")),
          ]),
        )
      }
    PaletteClose => ({ ..s, palette: None, }, run(restore_focus))
    PaletteQuery(query) =>
      match s.palette {
        Some(_) =>
          ({ ..s, palette: Some({ query, selected: 0, }), }, @rabbita.none)
        None => (s, @rabbita.none)
      }
    PaletteMove(by) => {
      guard s.palette is Some(p) else { return (s, @rabbita.none) }
      let n = matching(s, p).length()
      if n == 0 {
        return (s, @rabbita.none)
      }
      // round the ends, as a menu does
      let selected = (p.selected.clamp(min=0, max=n - 1) + by + n) % n
      (
        { ..s, palette: Some({ ..p, selected, }), },
        after_render(() => @browser.scroll_into_view("cmd-\{selected}")),
      )
    }
    PaletteRun(k) => {
      guard s.palette is Some(p) else { return (s, @rabbita.none) }
      let found = matching(s, p)
      guard k >= 0 && k < found.length() else { return (s, @rabbita.none) }
      let (next, cmd) = step({ ..s, palette: None, }, found[k].msg)
      (next, @rabbita.batch([run(restore_focus), cmd]))
    }
    FocusParam(i) => {
      // on a phone, raise the sheet enough to show the box
      let s = if s.sheet == Peek { { ..s, sheet: Half, } } else { s }
      (
        s,
        after_render(() => {
          @browser.scroll_into_view("n-\{i}")
          @browser.focus_select("n-\{i}")
        }),
      )
    }
  }
}

///|
/// Every view option of `s`, applied to the viewer.
fn apply_all(v : @viewer.Viewer, s : State) -> Unit {
  v.set_spin(s.spin)
  v.set_edges(s.edges)
  v.set_xray(s.xray)
  v.set_dimensions(s.dimensions)
  v.set_section(s.section.to_double() / 100.0)
  v.set_paint(s.paint())
}

///|
/// The view options that changed from `a` to `b`, applied to the viewer.
fn sync_viewer(a : State, b : State) -> @cmd.Cmd {
  if a.spin == b.spin &&
    a.edges == b.edges &&
    a.xray == b.xray &&
    a.dimensions == b.dimensions &&
    a.section == b.section &&
    a.paint() == b.paint() {
    return @rabbita.none
  }
  with_viewer(v => {
    if a.spin != b.spin {
      v.set_spin(b.spin)
    }
    if a.edges != b.edges {
      v.set_edges(b.edges)
    }
    if a.xray != b.xray {
      v.set_xray(b.xray)
    }
    if a.dimensions != b.dimensions {
      v.set_dimensions(b.dimensions)
    }
    if a.section != b.section {
      v.set_section(b.section.to_double() / 100.0)
    }
    if a.paint() != b.paint() {
      v.set_paint(b.paint())
    }
  })
}
