///|
/// What the viewer tells the page.
pub(all) struct Events {
  /// the camera now shows this standard view, or "Custom"
  view_changed : (String) -> Unit
  /// the user typed `value` for parameter `index` of the model with this
  /// id into a dimension label
  edit : (String, Int32, Double) -> Unit
  /// three.js could not be loaded
  failed : (String) -> Unit
}

///|
/// The vertical field of view, in degrees.
let fov : Double = 35.0

///|
/// A dimension drawn over the part: its lines, its label and the box the
/// label turns into while it is edited.
priv struct DimWidget {
  dim : @spec.Dimension
  group : @browser.Element
  extensions : @browser.Element
  line : @browser.Element
  label : @browser.Element
  number : @browser.Element
}

///|
/// One end of an axis of the orientation widget.
priv struct AxisEnd {
  axis : Int32
  sign : Double
  button : @browser.Element
  line : @browser.Element
}

///|
/// The 3D view. Build one with `start`; it lives as long as the page.
pub struct Viewer {
  priv t : Three
  priv renderer : Renderer
  priv scene : Scene
  priv camera : Camera
  priv controls : Controls
  priv sun : Obj
  priv ground : Obj
  priv grid : Obj
  priv cut : Obj
  priv finishes : FixedArray[Obj]
  priv inside : Obj
  priv edge_material : Obj
  priv events : Events
  priv dims_layer : @browser.Element
  priv dims_svg : @browser.Element
  priv editor : @browser.Element
  priv axis_ends : Array[AxisEnd]
  priv mut width : Double
  priv mut height : Double
  priv mut part : Obj?
  priv mut lo : @logic.V3
  priv mut hi : @logic.V3
  priv mut model : @spec.Model?
  priv mut values : Array[Double]
  priv mut widgets : Array[DimWidget]
  priv mut editing : Int32? // the widget being edited
  priv mut show_edges : Bool
  priv mut xray : Bool
  priv mut section : Double // 0..1 of the part's length kept; 1 keeps all
  priv mut show_dims : Bool
  priv mut automatic : Bool // the camera follows the part until moved by hand
  priv mut view_name : String
  priv mut dirty : Bool
}

///|
/// Load three.js and set up the view in the element with id `view`; the
/// dimensions go in `dims` and the orientation widget in `axis`. `done`
/// gets the viewer.
pub fn start(
  view~ : String,
  dims~ : String,
  axis~ : String,
  events : Events,
  done : (Viewer) -> Unit,
) -> Unit {
  load_three(
    t => done(Viewer::new(t, view~, dims~, axis~, events)),
    events.failed,
  )
}

///|
fn Viewer::new(
  t : Three,
  view~ : String,
  dims~ : String,
  axis~ : String,
  events : Events,
) -> Viewer {
  let view_el = @browser.element_by_id(view)
  let renderer = make_renderer(t, view_el)
  let scene = make_scene(t, renderer)
  let camera = make_camera(t, fov)
  // the viewer exists by the time anyone drags the view
  let me : Ref[Viewer?] = { val: None, }
  let controls = make_controls(t, camera, renderer, () => {
    if me.val is Some(v) {
      v.automatic = false
    }
  })
  let cut = make_cut(t)
  let dims_layer = @browser.element_by_id(dims)
  let dims_svg = @browser.create_svg("svg")
  let defs = @browser.create_svg("defs")
  let marker = @browser.create_svg("marker")
  for
    kv in [
      ("id", "arrow"),
      ("orient", "auto-start-reverse"),
      ("markerUnits", "userSpaceOnUse"),
      ("markerWidth", "8"),
      ("markerHeight", "7"),
      ("refX", "8"),
      ("refY", "3.5"),
    ] {
    marker.set_attr(kv.0, kv.1)
  }
  let head = @browser.create_svg("path")
  head.set_attr("d", "M0 1 8 3.5 0 6Z")
  head.set_attr("fill", "currentColor")
  marker.append(head)
  defs.append(marker)
  dims_svg.append(defs)
  dims_layer.append(dims_svg)
  let editor = @browser.create("input")
  editor.set_attr("type", "number")
  editor.set_attr("class", "dim-editor")
  editor.set_attr("inputmode", "decimal")
  editor.set_hidden(true)
  dims_layer.append(editor)
  let v : Viewer = {
    t,
    renderer,
    scene,
    camera,
    controls,
    sun: make_sun(t, scene),
    ground: make_ground(t, scene),
    grid: make_grid(t, scene),
    cut,
    finishes: make_finishes(t, cut, "#8fa9d9"),
    inside: make_inside(t, cut),
    edge_material: make_edge_material(t, cut),
    events,
    dims_layer,
    dims_svg,
    editor,
    axis_ends: make_axis(@browser.element_by_id(axis)),
    width: 0,
    height: 0,
    part: None,
    lo: @logic.V3::new(-1, -1, -1),
    hi: @logic.V3::new(1, 1, 1),
    model: None,
    values: [],
    widgets: [],
    editing: None,
    show_edges: true,
    xray: false,
    section: 1,
    show_dims: true,
    automatic: true,
    view_name: "",
    dirty: true,
  }
  me.val = Some(v)
  for end in v.axis_ends {
    end.button.on("click", () => {
      let dir = @logic.V3::new(0, 0, 0).with_axis(end.axis, end.sign)
      // looking along z, keep the screen's up as +y
      let dir = if end.axis == 2 {
        dir + @logic.V3::new(0, -1.0e-5, 0)
      } else {
        dir
      }
      v.look_along(dir)
    })
  }
  editor.on_key(key => {
    if key == "Enter" {
      v.finish_edit(true)
    } else if key == "Escape" {
      v.finish_edit(false)
    }
  })
  editor.on("blur", () => v.finish_edit(true))
  view_el.on_resize((w, h) => v.resize(w, h))
  // on a phone the toolbar rides on the sheet of controls: when it has
  // moved, the room for the part has changed
  @browser.element_by_id("tools").on_transition_end("bottom", () => v.refit())
  v.resize(view_el.width(), view_el.height())
  v.look_along(@logic.views[0].1)
  animate(renderer, () => v.frame())
  v
}

///|
/// The orientation widget: an axis per direction, with a button at each
/// end that turns the view to look along it.
fn make_axis(root : @browser.Element) -> Array[AxisEnd] {
  let svg = @browser.create_svg("svg")
  svg.set_attr("viewBox", "0 0 96 96")
  root.append(svg)
  let ends = []
  for axis in 0..<3 {
    for sign in [1.0, -1.0] {
      let line = @browser.create_svg("path")
      let colour = ["#e25b57", "#2caa76", "#4285e9"][axis]
      line.set_attr("stroke", if sign > 0.0 { colour } else { "#b1b9c5" })
      line.set_attr("stroke-width", if sign > 0.0 { "2" } else { "1.25" })
      svg.append(line)
      let button = @browser.create("button")
      button.set_attr("type", "button")
      let name = ["X", "Y", "Z"][axis]
      let view = match (axis, sign > 0.0) {
        (0, true) => "Right"
        (0, false) => "Left"
        (1, true) => "Back"
        (1, false) => "Front"
        (2, true) => "Top"
        _ => "Bottom"
      }
      button.set_attr("class", if sign > 0.0 { "end" } else { "end minus" })
      button.set_attr(
        "title",
        "\{view} view (look along \{if sign > 0.0 { "−" } else { "+" }}\{name})",
      )
      button.set_attr("aria-label", "\{view} view")
      button.set_style("--axis", colour)
      if sign > 0.0 {
        button.set_text(name)
      }
      root.append(button)
      ends.push({ axis, sign, button, line, })
    }
  }
  ends
}

///|
fn Viewer::resize(self : Viewer, w : Double, h : Double) -> Unit {
  if w <= 0.0 || h <= 0.0 {
    return
  }
  self.width = w
  self.height = h
  set_size(self.renderer, self.camera, w, h)
  self.dims_svg.set_attr("width", w.to_string())
  self.dims_svg.set_attr("height", h.to_string())
  if self.automatic {
    self.fit(keep_distance=true)
  }
  self.dirty = true
}

///|
/// One frame: move the camera (damping, turntable), draw, and redraw the
/// overlays when the camera moved.
fn Viewer::frame(self : Viewer) -> Unit {
  let moved = controls_update(self.controls)
  render(self.renderer, self.scene, self.camera)
  if moved || self.dirty {
    self.dirty = false
    self.update_overlays()
  }
}

///|
fn Viewer::basis(self : Viewer) -> @logic.Frame {
  let e = camera_basis(self.camera)
  {
    right: @logic.V3::new(e[0], e[1], e[2]),
    up: @logic.V3::new(e[3], e[4], e[5]),
    back: @logic.V3::new(e[6], e[7], e[8]),
  }
}

///|
/// How far the toolbar's top is from the bottom of the view: it sits at
/// the bottom, or on a phone just above the sheet of controls.
fn Viewer::below_tools(self : Viewer) -> Double {
  let tools = @browser.element_by_id("tools")
  self.height - (tools.top() - self.dims_layer.top())
}

///|
/// The room the part leaves free in the view: the toolbar at the bottom,
/// the view menu and orientation widget at the top right, the status at
/// the top left, and space for the dimensions when they show.
fn Viewer::window(self : Viewer) -> @logic.Window? {
  let tools = self.below_tools()
  let dims = if self.dims_shown() { 56.0 } else { 0.0 }
  let side = 0.04 * self.width + dims
  @logic.Window::new(
    self.width,
    self.height,
    fov,
    left=side,
    right=side,
    top=0.05 * self.height + 36.0 + dims * 0.3,
    bottom=tools + 8.0 + dims * 0.8,
  )
}

///|
/// Frame the part: the nearest camera, in its current direction, that
/// shows the whole projected mesh inside the free room. With
/// `keep_distance`, the camera only moves nearer or farther when the part
/// no longer fits or has shrunk well inside the view, so changes of size
/// still show.
pub fn Viewer::fit(self : Viewer, keep_distance~ : Bool = false) -> Unit {
  guard self.part is Some(part) else { return }
  guard self.window() is Some(window) else { return }
  let frame = self.basis()
  let fitter = @logic.Fitter::new((self.lo + self.hi).scale(0.5), frame, window)
  let points = part_positions(part)
  let n = points.length() / 3
  // a few hundred thousand points take a few milliseconds
  for i in 0..<n {
    fitter.add(
      @logic.V3::new(
        points.at(3 * i),
        points.at(3 * i + 1),
        points.at(3 * i + 2),
      ),
    )
  }
  // the dimensions hang on the bounding box, whose corners can stand out
  // of a round part
  if self.dims_shown() {
    for x in [self.lo.x, self.hi.x] {
      for y in [self.lo.y, self.hi.y] {
        for z in [self.lo.z, self.hi.z] {
          fitter.add(@logic.V3::new(x, y, z))
        }
      }
    }
  }
  let pose = camera_pose(self.camera, self.controls)
  let current = @logic.V3::new(
    pose[0] - pose[3],
    pose[1] - pose[4],
    pose[2] - pose[5],
  ).length()
  let nearest = fitter.nearest()
  let distance = if keep_distance &&
    current < nearest * 1.6 &&
    current >= nearest {
    Some(current)
  } else {
    None
  }
  guard fitter.fit(distance?) is Some(fit) else { return }
  let eye = fit.target + frame.back.scale(fit.distance)
  let size = (self.hi - self.lo).length().max(1.0e-3)
  place_camera(
    self.camera,
    self.controls,
    eye.x,
    eye.y,
    eye.z,
    fit.target.x,
    fit.target.y,
    fit.target.z,
    size / 200.0,
    fit.distance + size * 200.0,
  )
  self.automatic = true
  self.dirty = true
}

///|
/// Turn the view to look from direction `dir` (from the part to the
/// camera) and frame the part.
fn Viewer::look_along(self : Viewer, dir : @logic.V3) -> Unit {
  let pose = camera_pose(self.camera, self.controls)
  let target = @logic.V3::new(pose[3], pose[4], pose[5])
  let distance = @logic.V3::new(pose[0], pose[1], pose[2]) - target
  let eye = target + dir.normalize().scale(distance.length().max(1.0))
  place_camera(
    self.camera,
    self.controls,
    eye.x,
    eye.y,
    eye.z,
    target.x,
    target.y,
    target.z,
    0.1,
    10000.0,
  )
  self.fit()
  // the axes and the view's name follow even with nothing to frame yet
  self.dirty = true
}

///|
/// Frame the part again for a view whose free room changed (the sheet of
/// controls moved), unless the camera was moved by hand.
fn Viewer::refit(self : Viewer) -> Unit {
  if self.automatic {
    self.fit()
  }
  self.dirty = true
}

///|
/// Show a standard view by name (logic.views).
pub fn Viewer::look(self : Viewer, name : String) -> Unit {
  for v in @logic.views {
    if v.0 == name {
      self.look_along(v.1)
    }
  }
}

///|
/// Show a mesh of `model` built from `values`. `refit` frames it afresh
/// (a new model); otherwise the camera follows it if it hasn't been moved
/// by hand.
pub fn Viewer::show(
  self : Viewer,
  mesh : @browser.Mesh,
  model : @spec.Model,
  values : Array[Double],
  refit~ : Bool,
) -> Unit {
  let part = make_part(
    self.t,
    mesh,
    self.finishes,
    self.inside,
    self.edge_material,
  )
  if self.part is Some(old) {
    remove_part(self.scene, old)
  }
  add_part(self.scene, part)
  self.part = Some(part)
  let b = part_box(part)
  self.lo = @logic.V3::new(b[0], b[1], b[2])
  self.hi = @logic.V3::new(b[3], b[4], b[5])
  let same_model = self.model is Some(m) && m.id == model.id
  self.model = Some(model)
  self.values = values
  if !same_model {
    self.make_widgets(model)
  }
  self.apply_visibility()
  self.place_stage()
  if refit {
    self.fit()
  } else if self.automatic {
    self.fit(keep_distance=true)
  }
  self.dirty = true
}

///|
/// Ground, grid, shadow and section plane follow the part.
fn Viewer::place_stage(self : Viewer) -> Unit {
  let size = self.hi - self.lo
  let centre = (self.lo + self.hi).scale(0.5)
  let span = size.x.max(size.y).max(size.z) * 4.0
  for o in [self.ground, self.grid] {
    set_position(o, centre.x, centre.y, self.lo.z - span * 1.0e-4)
    set_scale(o, span)
  }
  let r = size.length()
  let s = centre + @logic.V3::new(-0.6, -0.8, 1.6).scale(r)
  aim_sun(self.sun, s.x, s.y, s.z, centre.x, centre.y, centre.z, r)
  self.apply_cut()
}

///|
fn Viewer::apply_cut(self : Viewer) -> Unit {
  let c = if self.section >= 1.0 {
    1.0e9
  } else {
    self.lo.x + (self.hi.x - self.lo.x) * self.section
  }
  set_cut_constant(self.cut, c)
  self.apply_visibility()
}

///|
/// The red inside shows only while a section is cut, where it reads as the
/// cut face; otherwise a thin wall's coarse mesh could let it show through.
fn Viewer::apply_visibility(self : Viewer) -> Unit {
  if self.part is Some(p) {
    set_part_visibility(p, self.show_edges, self.section < 1.0 && !self.xray)
  }
}

///|
pub fn Viewer::set_edges(self : Viewer, on : Bool) -> Unit {
  self.show_edges = on
  self.apply_visibility()
}

///|
pub fn Viewer::set_xray(self : Viewer, on : Bool) -> Unit {
  self.xray = on
  set_xray(self.finishes, self.edge_material, on)
  self.apply_visibility()
}

///|
/// Keep the part up to `t` (0..1) of its length along x; 1 keeps it all.
pub fn Viewer::set_section(self : Viewer, t : Double) -> Unit {
  self.section = t
  self.apply_cut()
}

///|
pub fn Viewer::set_spin(self : Viewer, on : Bool) -> Unit {
  set_auto_rotate(self.controls, on)
}

///|
/// The paint colour, as #rrggbb.
pub fn Viewer::set_paint(self : Viewer, colour : String) -> Unit {
  set_color(self.finishes[0], colour)
}

///|
pub fn Viewer::set_dimensions(self : Viewer, on : Bool) -> Unit {
  if on == self.show_dims {
    return
  }
  self.show_dims = on
  if !on {
    self.finish_edit(false)
  }
  if self.automatic {
    self.fit(keep_distance=true)
  }
  self.dirty = true
}

// --- dimensions -----------------------------------------------------------------

///|
fn Viewer::make_widgets(self : Viewer, model : @spec.Model) -> Unit {
  self.finish_edit(false)
  for w in self.widgets {
    w.group.remove()
    w.label.remove()
  }
  self.widgets = model.dimensions.mapi((i, dim) => {
    let group = @browser.create_svg("g")
    let extensions = @browser.create_svg("path")
    extensions.set_attr("class", "ext")
    let line = @browser.create_svg("path")
    line.set_attr("marker-start", "url(#arrow)")
    line.set_attr("marker-end", "url(#arrow)")
    group.append(extensions)
    group.append(line)
    self.dims_svg.append(group)
    let label = @browser.create("button")
    label.set_attr("type", "button")
    label.set_attr("class", "dim")
    let number = @browser.create("span")
    let unit = @browser.create("span")
    unit.set_attr("class", "unit")
    unit.set_text("mm")
    label.append(number)
    label.append(unit)
    self.dims_layer.append(label)
    label.on("click", () => self.begin_edit(i))
    { dim, group, extensions, line, label, number, }
  })
}

///|
/// The parameter's value where the shown part has it, or None when the
/// part doesn't measure it (a boss wider than the plate, say).
fn Viewer::measured(self : Viewer, dim : @spec.Dimension) -> (Double, Double)? {
  guard self.values.get(dim.param) is Some(value) else { return None }
  let lo = self.lo.get(dim.axis)
  let extent = self.hi.get(dim.axis) - lo
  match dim.span {
    Whole =>
      if (extent - value).abs() <= 1.0e-3 * value + 0.05 {
        Some((lo, self.hi.get(dim.axis)))
      } else {
        None
      }
    FromMin =>
      if value > 0.0 && value <= extent + 0.05 {
        Some((lo, lo + value))
      } else {
        None
      }
  }
}

///|
fn Viewer::project_fn(self : Viewer) -> (@logic.V3) -> @logic.P2? {
  p => {
    let s = project(self.t, self.camera, p.x, p.y, p.z, self.width, self.height)
    if s.length() == 2 {
      Some(@logic.P2::new(s[0], s[1]))
    } else {
      None
    }
  }
}

///|
fn pt(p : @logic.P2) -> String {
  "\{(p.x * 10.0).round() / 10.0} \{(p.y * 10.0).round() / 10.0}"
}

///|
fn Viewer::update_overlays(self : Viewer) -> Unit {
  let frame = self.basis()
  // the view's name, for the view menu
  let name = @logic.view_name(frame.back).unwrap_or("Custom")
  if name != self.view_name {
    self.view_name = name
    (self.events.view_changed)(name)
  }
  // the orientation widget: each world axis as the camera sees it
  for end in self.axis_ends {
    let d = @logic.V3::new(0, 0, 0).with_axis(end.axis, end.sign)
    let x = d.dot(frame.right) * 34.0
    let y = -d.dot(frame.up) * 34.0
    end.line.set_attr(
      "d",
      "M48 48l\{(x * 10.0).round() / 10.0} \{(y * 10.0).round() / 10.0}",
    )
    end.button.set_style(
      "left",
      "\{((48.0 + x) / 0.96 * 10.0).round() / 10.0}%",
    )
    end.button.set_style("top", "\{((48.0 + y) / 0.96 * 10.0).round() / 10.0}%")
    end.button.set_style(
      "z-index",
      (2.0 + 2.0 * d.dot(frame.back)).round().to_int().to_string(),
    )
  }
  // the dimensions
  let project = self.project_fn()
  let taken : Array[@logic.P2] = []
  let tools_top = self.height - self.below_tools()
  for i, w in self.widgets {
    let placed = if self.show_dims && self.part is Some(_) {
      match self.measured(w.dim) {
        Some((from, to)) =>
          @logic.place_dimension(
            self.lo,
            self.hi,
            w.dim.axis,
            from,
            to,
            project,
            offset=(self.width.min(self.height) * 0.055).max(22.0).min(44.0),
            shortest=if w.dim.axis == 2 { 30.0 } else { 50.0 },
          )
        None => None
      }
    } else {
      None
    }
    // hidden where the label would leave the view, sit on the toolbar or
    // the orientation widget, or cover another label
    let shown = match placed {
      Some(p) => {
        let l = p.label
        let clear = l.x > 30.0 &&
          l.x < self.width - 30.0 &&
          l.y > 18.0 &&
          l.y < tools_top &&
          !(l.x > self.width - 150.0 && l.y < 150.0) &&
          taken
          .iter()
          .all(q => (l.x - q.x).abs() >= 64.0 || (l.y - q.y).abs() >= 28.0)
        if clear {
          taken.push(l)
          Some(p)
        } else {
          None
        }
      }
      None => None
    }
    match shown {
      Some(p) => {
        w.group.set_style("display", "")
        w.line.set_attr("d", "M\{pt(p.start)}L\{pt(p.end)}")
        w.extensions.set_attr(
          "d",
          p.extensions.map(e => "M\{pt(e.0)}L\{pt(e.1)}").join(""),
        )
        let editing = self.editing is Some(j) && j == i
        w.label.set_hidden(editing)
        w.label.set_style("left", "\{(p.label.x * 10.0).round() / 10.0}px")
        w.label.set_style("top", "\{(p.label.y * 10.0).round() / 10.0}px")
        let value = @logic.fmt_value(self.values[w.dim.param])
        w.number.set_text(value)
        guard self.model is Some(model)
        let param = model.params[w.dim.param]
        w.label.set_attr("title", "\{param.label}: click to edit")
        w.label.set_attr("aria-label", "Edit \{param.label}, \{value} mm")
        if editing {
          self.editor.set_style(
            "left",
            "\{(p.label.x * 10.0).round() / 10.0}px",
          )
          self.editor.set_style("top", "\{(p.label.y * 10.0).round() / 10.0}px")
        }
      }
      None => {
        w.group.set_style("display", "none")
        w.label.set_hidden(true)
        if self.editing is Some(j) && j == i {
          self.finish_edit(false)
        }
      }
    }
  }
}

///|
/// Turn dimension `i`'s label into a box to type its value in.
fn Viewer::begin_edit(self : Viewer, i : Int32) -> Unit {
  guard self.widgets.get(i) is Some(w) else { return }
  guard self.model is Some(model)
  let param = model.params[w.dim.param]
  if param.kind is Range(min~, max~, step~) {
    self.editor.set_attr("min", min.to_string())
    self.editor.set_attr("max", max.to_string())
    self.editor.set_attr("step", step.to_string())
  }
  self.editor.set_attr("aria-label", param.label + " in millimetres")
  self.editor.set_value(@logic.fmt_value(self.values[w.dim.param]))
  self.editing = Some(i)
  self.editor.set_hidden(false)
  self.dirty = true
  self.update_overlays()
  self.editor.focus()
}

///|
/// Stop editing a dimension; with `commit`, send what was typed.
fn Viewer::finish_edit(self : Viewer, commit : Bool) -> Unit {
  guard self.editing is Some(i) else { return }
  self.editing = None
  self.editor.set_hidden(true)
  self.dirty = true
  guard commit && self.widgets.get(i) is Some(w) else { return }
  if @logic.parse_number(self.editor.value()) is Some(x) {
    guard self.model is Some(model) else { return }
    (self.events.edit)(model.id, w.dim.param, x)
  }
}

///|
/// Dimensions are drawn for the part on show.
fn Viewer::dims_shown(self : Viewer) -> Bool {
  self.show_dims && self.widgets.length() > 0 && self.part is Some(_)
}
