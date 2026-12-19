///|
/// What the status line says.
#derive(Eq, Debug)
enum Status {
  Loading
  Built(Double) // in this many ms
  Previewed(Double) // a coarse build while a slider is held, in this many ms
  Failed(String) // why the parameters on show can't be built
  ExportFailed(String)
  Broken(String) // the worker or the viewer failed to start
}

///|
/// The view options of the toolbar.
#derive(Eq, Debug)
enum Toggle {
  Spin
  Edges
  Xray
  Dimensions
}

///|
/// The colours offered for the part; the first is each model's own.
let swatches : Array[String] = [
  "model", "#c0c4cc", "#d4af37", "#b87333", "#2f5fd0", "#e8e4dc", "#222831",
]

///|
/// The export formats: the worker's kind, a label and the file's extension.
let formats : Array[(String, String)] = [
  ("STEP", ".step"),
  ("STL", ".stl"),
  ("glTF", ".glb"),
]

///|
/// The page's state.
#derive(Eq, Debug)
struct State {
  /// the model and parameters on show, with the undo history
  edits : @logic.Edits
  /// the worker has loaded
  ready : Bool
  /// the build running in the worker: its id, what it builds, and whether
  /// it is a draft (coarse, while a slider is held)
  building : (Int32, @logic.Snapshot, Bool)?
  /// newer parameters wait for it
  queued : Bool
  next_id : Int32
  status : Status
  /// the part on screen: what it was built from, and its measures
  shown : (@logic.Snapshot, Array[Double])?
  /// the part on screen is a draft, to be built again in full
  draft_shown : Bool
  /// the model on show has been framed once (a new model frames afresh)
  framed : Bool
  /// each model's MoonBit source, by id (models.json)
  sources : Map[String, String]
  spin : Bool
  edges : Bool
  xray : Bool
  dimensions : Bool
  /// how much of the part's length the section keeps, 0..100
  section : Int32
  /// which swatch colours the part
  colour : Int32
  /// the standard view the camera shows, or "Custom"
  view : String
  view_menu : Bool
  /// on a phone, how high the sheet of controls stands
  sheet : @logic.Sheet
  /// on a wide screen, the panel's width in pixels (dragged by its edge)
  panel : Double
  /// the command palette, while it is open
  palette : Palette?
}

///|
/// What can happen.
enum Msg {
  /// the user picked a model
  Select(Int32)
  /// a slider moves (not yet a step of undo)
  Drag(Int32, String)
  /// the slider was let go: the drag becomes one step
  Release
  /// a parameter is set: a choice, a number box
  Set(Int32, Double)
  /// a dimension label of the model with this id was edited
  EditDimension(String, Int32, Double)
  /// a number box was typed in
  Typed(Int32, String)
  Undo
  Redo
  Reset
  HashChanged
  WorkerReady
  Built(Int32, Double, @browser.Mesh)
  BuildFailed(Int32, Double, String)
  Exported(String, @browser.FileBytes)
  ExportFailed(String)
  WorkerBroken(String)
  Export(Int32)
  Sources(String)
  ViewerReady(@viewer.Viewer)
  ViewerBroken(String)
  ViewChanged(String)
  Flip(Toggle)
  Section(String)
  Colour(Int32)
  Look(String)
  Fit
  ViewMenu(Bool)
  /// the sheet's handle was tapped (or clicked, or pressed with a key)
  SheetTap
  /// the sheet was dragged and let go: it rests here
  SheetTo(@logic.Sheet)
  /// the panel's edge was dragged, or its width set by a key
  PanelWidth(Double)
  /// a key moved the panel's edge by this many pixels
  PanelBy(Double)
  /// ⌘K: open the command palette, or close it
  PaletteToggle
  PaletteClose
  /// what is typed in the palette changed
  PaletteQuery(String)
  /// pick the next (1) or previous (-1) command
  PaletteMove(Int32)
  /// run the palette's command at this place in its list
  PaletteRun(Int32)
  /// go to parameter i's number box
  FocusParam(Int32)
}

///|
fn State::model(self : State) -> @spec.Model {
  @spec.models[self.edits.current.model]
}

///|
fn State::values(self : State) -> Array[Double] {
  self.edits.current.values
}

///|
/// The state for a page opened at `hash`.
fn State::new(hash : String, panel~ : Double = @logic.panel_default) -> State {
  let (model, values) = @logic.parse_hash(hash)
  {
    edits: @logic.Edits::new({ model, values, }),
    ready: false,
    building: None,
    draft_shown: false,
    queued: true,
    next_id: 1,
    status: Loading,
    shown: None,
    framed: false,
    sources: {},
    spin: false,
    edges: @spec.models[model].edges,
    xray: false,
    dimensions: true,
    section: 100,
    colour: 0,
    view: "Isometric",
    view_menu: false,
    sheet: Peek,
    panel: @logic.panel_width(panel),
    palette: None,
  }
}

///|
/// The paint colour: the model's own or a swatch.
fn State::paint(self : State) -> String {
  if self.colour == 0 {
    self.model().color
  } else {
    swatches[self.colour]
  }
}

///|
/// The part on screen is busy being replaced.
fn State::busy(self : State) -> Bool {
  self.building is Some(_)
}

///|
/// Where this browser remembers the panel's width.
let panel_key : String = "build123d.gallery.panel"
