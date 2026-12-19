///|
/// The command palette (⌘K or Ctrl+K): type a few letters of a model, a
/// parameter, a view, a toggle or an export, and run it from the keyboard.
#derive(Eq, Debug)
struct Palette {
  /// what has been typed
  query : String
  /// which of the matching commands is picked, from the top
  selected : Int32
}

///|
/// A command the palette offers: what it says, a hint beside it, other
/// words it can be found by, and the message it sends.
priv struct Command {
  label : String
  hint : String
  words : String
  msg : Msg
}

///|
/// Every command that makes sense for the page as it is now.
fn commands(s : State) -> Array[Command] {
  let out : Array[Command] = []
  let add = (label, hint, words, msg) => out.push({ label, hint, words, msg, })
  let m = s.model()
  // the parameters of the model on show, and its choices one by one
  for i, param in m.params {
    match param.kind {
      Range(..) =>
        add(
          "Set \{param.label.to_lower()}",
          "\{@logic.fmt_value(s.values()[i])}",
          "parameter",
          FocusParam(i),
        )
      Choice(options) =>
        for k, option in options {
          if s.values()[i] != k.to_double() {
            add(
              "\{param.label}: \{option}",
              m.name,
              "parameter",
              Set(i, k.to_double()),
            )
          }
        }
    }
  }
  for i, other in @spec.models {
    if i != s.edits.current.model {
      add(other.name, "Model", "model part show", Select(i))
    }
  }
  if s.edits.can_undo() {
    add("Undo", "⌘Z", "back history", Undo)
  }
  if s.edits.can_redo() {
    add("Redo", "⇧⌘Z", "forward history", Redo)
  }
  if s.values() != m.defaults() {
    add("Reset \{m.name.to_lower()}", "Defaults", "parameters", Reset)
  }
  for v in @logic.views {
    if v.0 != s.view {
      add("View: \{v.0}", "Camera", "look standard", Look(v.0))
    }
  }
  add("Fit the part", "Camera", "frame zoom view", Fit)
  let toggle = (name : String, on : Bool, t : Toggle) => {
    add(
      "Turn \{name} \{if on { "off" } else { "on" }}",
      "View",
      "toggle show",
      Flip(t),
    )
  }
  toggle("turntable", s.spin, Spin)
  toggle("edges", s.edges, Edges)
  toggle("X-ray", s.xray, Xray)
  if m.dimensions.length() > 0 {
    toggle("dimensions", s.dimensions, Dimensions)
  }
  if s.ready && s.shown is Some(_) {
    for kind, f in formats {
      add("Download \{f.0}", f.1, "export save file", Export(kind))
    }
  }
  out
}

///|
/// The commands that match what has been typed, best first.
fn matching(s : State, p : Palette) -> Array[Command] {
  let all = commands(s)
  @logic.rank(p.query, all.map(c => c.label), also=all.map(c => c.words)).map(i => {
    all[i]
  })
}

///|
/// The palette over the page: hidden while closed.
fn palette_view(s : State, emit : @cmd.Emit[Msg]) -> Html {
  let children : Array[Html] = match s.palette {
    None => []
    Some(pal) => {
      let found = matching(s, pal)
      let selected = pal.selected.clamp(min=0, max=(found.length() - 1).max(0))
      let keys = (ev : @dom.KeyboardEvent) => {
        match ev.key() {
          "ArrowDown" => {
            ev.prevent_default()
            emit(PaletteMove(1))
          }
          "ArrowUp" => {
            ev.prevent_default()
            emit(PaletteMove(-1))
          }
          "Enter" => {
            ev.prevent_default()
            emit(PaletteRun(selected))
          }
          "Escape" => emit(PaletteClose)
          // the palette keeps the focus until it closes
          "Tab" => {
            ev.prevent_default()
            @rabbita.none
          }
          _ => @rabbita.none
        }
      }
      let list = if found.is_empty() {
        p(class="palette-empty", "No command matches “\{pal.query}”.")
      } else {
        ul(
          id="palette-list",
          attrs=attrs().role("listbox").aria_label("Commands"),
          found.mapi((k, c) => {
            li(
              id="cmd-\{k}",
              class="palette-item",
              on_click=emit(PaletteRun(k)),
              attrs=attrs().role("option").aria_selected(yes(k == selected)),
              [
                span(class="palette-label", c.label),
                span(class="palette-hint", c.hint),
              ],
            )
          }),
        )
      }
      [
        div(
          class="palette-backdrop",
          on_click=emit(PaletteClose),
          ([] : Array[Html]),
        ),
        div(
          class="palette-box",
          attrs=attrs()
            .role("dialog")
            .aria_label("Commands")
            .attribute("aria-modal", "true"),
          [
            input(
              id="palette-input",
              value=pal.query,
              placeholder="Type a command, a model or a parameter…",
              auto_complete="off",
              on_input=emit.map(q => PaletteQuery(q)),
              attrs=attrs()
                .role("combobox")
                .aria_label("Command")
                .aria_expanded("true")
                .aria_controls("palette-list")
                .attribute("aria-activedescendant", "cmd-\{selected}")
                .on_keydown(keys),
            ),
            list,
          ],
        ),
      ]
    }
  }
  div(id="palette", hidden=s.palette is None, children)
}
