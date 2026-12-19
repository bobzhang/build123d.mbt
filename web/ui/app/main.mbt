///|
/// On a phone, drag the sheet of controls by its handle. While it moves
/// the page follows the finger directly (no message per move); let go, it
/// comes to rest at the nearest height, or the next one for a flick.
fn follow_sheet(send : (Msg) -> Unit) -> Unit {
  let page = @browser.element_by_id("page")
  let panel = @browser.element_by_id("panel")
  let from : Ref[Double] = { val: 0.0, }
  @browser.element_by_id("sheet-handle").on_vertical_drag(
    () => {
      from.val = @browser.window_height() - panel.top()
      page.set_style("--sheet-speed", "0s")
    },
    up => {
      let stops = @logic.sheet_stops(@browser.window_height())
      let h = (from.val + up).clamp(min=stops[0] * 0.6, max=stops[2])
      page.set_style("--sheet", "\{h}px")
    },
    (up, speed) => {
      let stops = @logic.sheet_stops(@browser.window_height())
      page.clear_style("--sheet")
      page.clear_style("--sheet-speed")
      send(SheetTo(@logic.settle_sheet(from.val + up, speed, stops)))
    },
  )
}

///|
/// On a wide screen, drag the panel's edge to resize it: the page follows
/// the pointer directly and sends the width once, when let go. The arrow
/// keys move a focused edge, Home and End take it to its bounds, and Enter
/// or a double-click puts it back.
fn follow_splitter(send : (Msg) -> Unit) -> Unit {
  let page = @browser.element_by_id("page")
  let panel = @browser.element_by_id("panel")
  let splitter = @browser.element_by_id("splitter")
  let from : Ref[Double] = { val: 0.0, }
  splitter.on_horizontal_drag(
    () => from.val = panel.box_width(),
    right => {
      page.set_style(
        "--panel-width",
        "\{@logic.panel_width(from.val + right)}px",
      )
    },
    (right, _) => {
      // the width let go at, on the page even when the state keeps the
      // one it had (the page draws nothing new then)
      page.set_style(
        "--panel-width",
        "\{@logic.panel_width(from.val + right)}px",
      )
      send(PanelWidth(from.val + right))
    },
  )
  splitter.on("dblclick", () => send(PanelWidth(@logic.panel_default)))
  splitter.on_key(key => {
    match key {
      "ArrowLeft" => send(PanelBy(-16.0))
      "ArrowRight" => send(PanelBy(16.0))
      "Home" => send(PanelWidth(@logic.panel_min))
      "End" => send(PanelWidth(@logic.panel_max))
      "Enter" => send(PanelWidth(@logic.panel_default))
      _ => ()
    }
  })
}

///|
/// The page's starting state, and what starts with it: the worker, the
/// listeners for the hash and undo keys, the models' sources, and (once
/// the page is drawn) the 3D view.
fn start_page(emit : @cmd.Emit[Msg]) -> (State, @cmd.Cmd) {
  let s = State::new(
    @browser.get_hash(),
    panel=@browser.stored_number(panel_key),
  )
  let hash = @logic.format_hash(s.edits.current.model, s.edits.current.values)
  let start = @cmd.custom_cmd(scheduler => {
    let send = (m : Msg) => scheduler.add(emit(m))
    @browser.replace_hash(hash)
    worker.val = Some(
      @browser.Worker::start({
        ready: () => send(WorkerReady),
        mesh: (id, ms, mesh) => send(Built(id, ms, mesh)),
        error: (id, ms, why) => send(BuildFailed(id, ms, why)),
        file: (name, bytes) => send(Exported(name, bytes)),
        failed: why => send(ExportFailed(why)),
        crashed: why => send(WorkerBroken(why)),
      }),
    )
    @browser.on_hash_change(() => send(HashChanged))
    @browser.on_undo_keys(() => send(Undo), () => send(Redo))
    @browser.on_palette_key(() => send(PaletteToggle))
    @browser.fetch_text("models.json", text => send(Sources(text)))
  })
  let view = @cmd.custom_cmd(
    scheduler => {
      let send = (m : Msg) => scheduler.add(emit(m))
      follow_sheet(send)
      follow_splitter(send)
      @viewer.start(
        view="view",
        dims="dims",
        axis="axis",
        {
          view_changed: name => send(ViewChanged(name)),
          edit: (id, i, x) => send(EditDimension(id, i, x)),
          failed: why => send(ViewerBroken(why)),
        },
        v => send(ViewerReady(v)),
      )
    },
    kind=@cmd.after_render,
  )
  (s, @rabbita.batch([start, view]))
}

///|
fn main {
  @rabbita.new(() => {
    let (state, emit) = @rabbita.create_state_with_init(
      init=start_page,
      update~,
    )
    state.view(s => view(s, emit))
  }).mount("app")
}
