///|
using @html {
  a,
  aside,
  button,
  code,
  dd,
  details,
  div,
  dl,
  dt,
  h1,
  h2,
  header,
  input,
  label,
  li,
  main_,
  nav,
  p,
  pre,
  section,
  span,
  summary,
  text,
  ul,
  type Attrs,
  type Html,
}

///|
fn attrs() -> Attrs {
  Attrs::build()
}

///|
fn yes(b : Bool) -> String {
  if b {
    "true"
  } else {
    "false"
  }
}

///|
/// The page.
fn view(s : State, emit : @cmd.Emit[Msg]) -> Html {
  // on a phone the panel is a sheet over the view, as high as `data-sheet`
  // says (web/style.css)
  main_(
    id="page",
    attrs=attrs()
      .attribute("data-sheet", s.sheet.name())
      .style("--panel-width", "\{s.panel}px"),
    [
      aside(id="panel", [
        sheet_handle(s, emit),
        header([
          h1([text("build123d"), span(".mbt")]),
          p([
            text("Parametric parts modelled with a MoonBit port of "),
            a(href="https://github.com/gumyr/build123d", "build123d"),
            text(
              ", on OpenCascade compiled to WebAssembly. Every change rebuilds the solid in your browser: sweeps, lofts, booleans, fillets and meshing.",
            ),
          ]),
        ]),
        model_picker(s, emit),
        parameters(s, emit),
        measures(s),
        exports(s, emit),
        source(s),
      ]),
      splitter(s),
      stage(s, emit),
      palette_view(s, emit),
    ],
  )
}

///|
/// The panel's edge on a wide screen: drag it to make the panel wider or
/// narrower (main.mbt follows the drag and the keys). Hidden on a phone.
fn splitter(s : State) -> Html {
  div(
    id="splitter",
    title="Drag to resize the panel; double-click to reset",
    attrs=attrs()
      .role("separator")
      .aria_label("Panel width")
      .attribute("aria-orientation", "vertical")
      .attribute("aria-valuenow", "\{s.panel}")
      .attribute("aria-valuemin", "\{@logic.panel_min}")
      .attribute("aria-valuemax", "\{@logic.panel_max}")
      .attribute("tabindex", "0"),
    ([] : Array[Html]),
  )
}

///|
/// The handle at the top of the phone's sheet: tap it for the next height,
/// or drag it (main.mbt follows the drag). Hidden on wider screens.
fn sheet_handle(s : State, emit : @cmd.Emit[Msg]) -> Html {
  let label = match s.sheet {
    Full => "Show the part"
    _ => "Show more controls"
  }
  button(
    type_="button",
    id="sheet-handle",
    class="sheet-handle",
    on_click=emit(SheetTap),
    attrs=attrs()
      .aria_label(label)
      .aria_expanded(yes(s.sheet != Peek))
      .aria_controls("panel"),
    [span(class="grip", "")],
  )
}

///|
fn model_picker(s : State, emit : @cmd.Emit[Msg]) -> Html {
  nav(
    id="models",
    attrs=attrs().aria_label("Models"),
    @spec.models.mapi((i, m) => {
      button(
        type_="button",
        class="card",
        on_click=emit(Select(i)),
        attrs=attrs().aria_current(yes(i == s.edits.current.model)),
        [span(class="dot", style=["background:\{m.color}"], ""), text(m.name)],
      )
    }),
  )
}

///|
fn parameters(s : State, emit : @cmd.Emit[Msg]) -> Html {
  let m = s.model()
  let mod_key = "⌘/Ctrl"
  section(attrs=attrs().aria_labelledby("model-title"), [
    div(class="title-row", [
      h2(id="model-title", m.name),
      div(class="history", attrs=attrs().role("group").aria_label("History"), [
        button(
          type_="button",
          title="Undo (\{mod_key} Z)",
          disabled=!s.edits.can_undo(),
          on_click=emit(Undo),
          attrs=attrs().aria_label("Undo"),
          "↶",
        ),
        button(
          type_="button",
          title="Redo (\{mod_key} ⇧ Z)",
          disabled=!s.edits.can_redo(),
          on_click=emit(Redo),
          attrs=attrs().aria_label("Redo"),
          "↷",
        ),
        button(
          type_="button",
          title="Back to this model's defaults",
          disabled=s.values() == m.defaults(),
          on_click=emit(Reset),
          "Reset",
        ),
        button(
          type_="button",
          class="palette-button",
          title="Commands (\{mod_key} K)",
          on_click=emit(PaletteToggle),
          attrs=attrs().aria_label("Commands").aria_haspopup("dialog"),
          "⌘K",
        ),
      ]),
    ]),
    p(id="model-blurb", class="blurb", m.blurb),
    div(id="params", m.params.mapi((i, param) => param_row(s, emit, i, param))),
  ])
}

///|
fn param_row(
  s : State,
  emit : @cmd.Emit[Msg],
  i : Int32,
  param : @spec.Param,
) -> Html {
  let value = s.values()[i]
  match param.kind {
    Choice(options) =>
      div(class="param", [
        span(class="label", param.label),
        span(
          class="segments",
          attrs=attrs().role("radiogroup").aria_label(param.label),
          options.mapi((k, option) => {
            button(
              type_="button",
              on_click=emit(Set(i, k.to_double())),
              attrs=attrs()
                .role("radio")
                .aria_checked(yes(value == k.to_double())),
              option,
            )
          }),
        ),
      ])
    Range(min~, max~, step~) => {
      let bounds = () => {
        attrs()
        .attribute("min", @logic.fmt_value(min))
        .attribute("max", @logic.fmt_value(max))
        .attribute("step", @logic.fmt_value(step))
      }
      let shown = @logic.fmt_value(value)
      div(class="param", [
        label(for_="p-\{i}", param.label),
        input(
          input_type=Number,
          id="n-\{i}",
          class="number",
          value=shown,
          inputmode="decimal",
          title="\{@logic.fmt_value(min)} to \{@logic.fmt_value(max)}, in steps of \{@logic.fmt_value(step)}",
          on_change=emit.map(raw => Typed(i, raw)),
          attrs=bounds().aria_label(param.label),
        ),
        input(
          input_type=Range,
          id="p-\{i}",
          value=shown,
          on_input=emit.map(raw => Drag(i, raw)),
          on_change=emit.map(_ => Release),
          attrs=bounds().aria_label(param.label),
        ),
      ])
    }
  }
}

///|
fn status_line(s : State) -> Html {
  let (message, error) = match s.status {
    Loading => ("Loading OpenCascade (about 5 MB)…", false)
    Built(ms) =>
      (
        "Built in \{ms.round().to_int()} ms with OpenCascade (WebAssembly).",
        false,
      )
    Previewed(ms) =>
      (
        "Preview in \{ms.round().to_int()} ms; full quality when you let go.",
        false,
      )
    Failed(why) =>
      (
        if s.shown is Some(_) {
          "Can't build this part: \{why}. Showing the last one that worked."
        } else {
          "Can't build this part: \{why}."
        },
        true,
      )
    ExportFailed(why) => ("Export failed: \{why}", true)
    Broken(why) => (why, true)
  }
  p(
    id="status",
    class=if error { "error" } else { "" },
    attrs=attrs().role("status"),
    if s.status is Loading {
      [span(class="spinner", ""), text(message)]
    } else {
      [text(message)]
    },
  )
}

///|
fn measures(s : State) -> Html {
  let rows : Array[(String, String)] = match s.shown {
    None => []
    Some((_, st)) => {
      let fmt = (x : Double, d : Int32) => @browser.locale_number(x, d)
      // a draft leaves out the slow measures (NaN): they come with the
      // full build
      let measure = (x : Double, unit : String) => {
        if x.is_nan() {
          "…"
        } else {
          "\{fmt(x, 1)} \{unit}"
        }
      }
      let parts = st[10]
      let rows = [
        ("Volume", measure(st[0], "mm³")),
        ("Surface area", measure(st[1], "mm²")),
        (
          "Bounding box",
          "\{fmt(st[5], 1)} × \{fmt(st[6], 1)} × \{fmt(st[7], 1)} mm",
        ),
        (
          "Faces / edges / vertices",
          "\{st[2].to_int()} / \{st[3].to_int()} / \{st[4].to_int()}",
        ),
        ("Triangles", fmt(st[8], 0)),
      ]
      if parts > 1.0 {
        rows.push(("Parts", fmt(parts, 0)))
      }
      rows.push(
        (
          if parts > 1.0 {
            "Every part valid"
          } else {
            "Valid solid"
          },
          if st[9].is_nan() {
            "…"
          } else if st[9] > 0.0 {
            "yes"
          } else {
            "no"
          },
        ),
      )
      rows
    }
  }
  let items : Array[Html] = []
  for r in rows {
    items.push(dt(r.0))
    items.push(dd(r.1))
  }
  section(attrs=attrs().aria_labelledby("measures-title"), [
    h2(id="measures-title", "Measures"),
    dl(id="stats", items),
    status_line(s),
  ])
}

///|
fn exports(s : State, emit : @cmd.Emit[Msg]) -> Html {
  let can = s.ready && s.shown is Some(_)
  let note = if s.status is Failed(_) {
    "Exports the part on screen, the last one that built"
  } else {
    "Exports the part on screen"
  }
  section(
    class="actions",
    formats.mapi((kind, f) => {
      button(
        type_="button",
        id="export-\{f.0.to_lower()}",
        disabled=!can,
        title=note,
        on_click=emit(Export(kind)),
        "Download \{f.0}",
      )
    }),
  )
}

///|
fn source(s : State) -> Html {
  let m = s.model()
  let pieces = match s.sources.get(m.id) {
    Some(src) =>
      @logic.highlight(src).map(piece => {
        let (kind, t) = piece
        match kind {
          Plain => text(t)
          Comment => span(class="c", t)
          Str => span(class="s", t)
          Package => span(class="p", t)
          Number => span(class="n", t)
          Keyword => span(class="k", t)
          TypeName => span(class="t", t)
        }
      })
    None => []
  }
  details(id="source", [
    summary("MoonBit source of this model"),
    pre([code(id="code", pieces)]),
    p([
      a(
        href="https://github.com/bobzhang/build123d.mbt/blob/main/src/web/models.mbt",
        "All models",
      ),
      text(" · "),
      a(href="https://github.com/bobzhang/build123d.mbt", "Repository"),
      text(" · "),
      a(href="https://mooncakes.io/docs/bobzhang/build123d", "Package"),
    ]),
  ])
}

///|
fn toggle(
  emit : @cmd.Emit[Msg],
  t : Toggle,
  on : Bool,
  name : String,
  disabled~ : Bool = false,
) -> Html {
  label(class="toggle", [
    input(
      input_type=Checkbox,
      checked=on,
      on_change=emit.map(_ => Flip(t)),
      attrs=attrs().disabled(disabled),
    ),
    text(" " + name),
  ])
}

///|
fn stage(s : State, emit : @cmd.Emit[Msg]) -> Html {
  let views = @logic.views.map(v => {
    button(
      type_="button",
      on_click=emit(Look(v.0)),
      attrs=attrs().aria_pressed(yes(v.0 == s.view)),
      v.0,
    )
  })
  views.push(
    button(type_="button", class="fit", on_click=emit(Fit), "Fit the part"),
  )
  let has_dims = s.model().dimensions.length() > 0
  div(id="stage", [
    // three.js, the dimensions and the orientation widget draw into these
    div(
      id="view",
      attrs=attrs().aria_label(
        "3D view of the part; drag to rotate, scroll to zoom, right-drag to pan",
      ),
      ([] : Array[Html]),
    ),
    div(id="dims", ([] : Array[Html])),
    div(
      class="backdrop",
      hidden=!s.view_menu,
      on_click=emit(ViewMenu(false)),
      ([] : Array[Html]),
    ),
    div(id="viewbar", [
      button(
        type_="button",
        class="view-button",
        on_click=emit(ViewMenu(!s.view_menu)),
        attrs=attrs().aria_expanded(yes(s.view_menu)).aria_controls("views"),
        [text(s.view), span(class="caret", "▾")],
      ),
      div(id="views", class="menu", hidden=!s.view_menu, views),
      div(
        id="axis",
        attrs=attrs().role("group").aria_label("Look along an axis"),
        ([] : Array[Html]),
      ),
    ]),
    div(id="busy", hidden=!s.busy(), [
      span(class="spinner", ""),
      text("building…"),
    ]),
    div(id="tools", attrs=attrs().role("toolbar").aria_label("View options"), [
      toggle(emit, Spin, s.spin, "Turntable"),
      toggle(emit, Edges, s.edges, "Edges"),
      toggle(emit, Xray, s.xray, "X-ray"),
      toggle(
        emit,
        Dimensions,
        s.dimensions && has_dims,
        "Dimensions",
        disabled=!has_dims,
      ),
      label(class="section", [
        text("Section "),
        input(
          input_type=Range,
          value=s.section.to_string(),
          on_input=emit.map(raw => Section(raw)),
          attrs=attrs()
            .attribute("min", "0")
            .attribute("max", "100")
            .aria_label("Section plane position"),
        ),
      ]),
      span(
        class="swatches",
        attrs=attrs().aria_label("Colour"),
        swatches.mapi((i, c) => {
          let model_colour = c == "model"
          button(
            type_="button",
            class="swatch",
            title=if model_colour { "Model colour" } else { c },
            style=[
              "background:" +
              (if model_colour {
                "conic-gradient(#8fa9d9, #c9a227, #b87333, #5aa38f, #d77a61, #9b6fd1, #8fa9d9)"
              } else {
                c
              }),
            ],
            on_click=emit(Colour(i)),
            attrs=attrs().aria_pressed(yes(i == s.colour)),
            "",
          )
        }),
      ),
      button(type_="button", title="Frame the part", on_click=emit(Fit), "Fit"),
    ]),
  ])
}
