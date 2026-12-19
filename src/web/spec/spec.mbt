///|
/// How a parameter is set: a slider over a range, or one of a few named
/// choices (whose value is the option's index).
#derive(Eq, Debug)
pub(all) enum Kind {
  Range(min~ : Double, max~ : Double, step~ : Double)
  Choice(Array[String])
}

///|
/// One of a model's parameters, in the order the model reads them.
#derive(Eq, Debug)
pub(all) struct Param {
  /// a short identifier, for tests and labels' ids
  name : String
  /// what the page calls it
  label : String
  kind : Kind
  default : Double
}

///|
/// Which stretch of the part's bounding box a dimension label spans.
#derive(Eq, Debug)
pub(all) enum Span {
  /// the whole extent along the axis: the parameter is the part's size
  Whole
  /// from the low end of the box, as long as the parameter (a plate's
  /// thickness, under a boss)
  FromMin
}

///|
/// A dimension drawn on the part: along `axis` (0 = x, 1 = y, 2 = z) it
/// shows parameter `param`, and clicking it edits that parameter.
#derive(Eq, Debug)
pub(all) struct Dimension {
  axis : Int32
  param : Int32
  span : Span
}

///|
/// A model of the gallery. Its index in `models` is the index the worker
/// builds (src/web/main.mbt).
#derive(Eq, Debug)
pub(all) struct Model {
  id : String
  name : String
  /// the paint colour, as #rrggbb
  color : String
  blurb : String
  /// whether edges are drawn by default (machined parts: yes; the car: no)
  edges : Bool
  params : Array[Param]
  dimensions : Array[Dimension]
}

///|
/// The most parameters a model has: the worker's entry point takes eight.
pub let max_params : Int32 = 8

///|
fn range(
  name : String,
  label : String,
  min : Double,
  max : Double,
  step : Double,
  default : Double,
) -> Param {
  { name, label, kind: Range(min~, max~, step~), default, }
}

///|
fn choice(
  name : String,
  label : String,
  options : Array[String],
  default : Int32,
) -> Param {
  { name, label, kind: Choice(options), default: default.to_double(), }
}

///|
fn dim(axis : Int32, param : Int32, span~ : Span = Whole) -> Dimension {
  { axis, param, span, }
}

///|
/// The gallery's models, in the page's order.
pub let models : Array[Model] = [
  {
    id: "plate",
    name: "Plate",
    color: "#8fa9d9",
    blurb: "build123d's classic: a block minus two holes, its top edges selected with group_by and filleted, and a boss fused on top.",
    edges: true,
    params: [
      range("length", "Length", 20, 120, 1, 60),
      range("width", "Width", 20, 80, 1, 40),
      range("thickness", "Thickness", 2, 30, 0.5, 10),
      range("hole", "Hole radius", 0, 15, 0.5, 5),
      range("fillet", "Top fillet radius", 0, 6, 0.25, 1.5),
      range("boss", "Boss radius", 0, 20, 0.5, 8),
      range("bossHeight", "Boss height", 0, 40, 0.5, 10),
    ],
    dimensions: [dim(0, 0), dim(1, 1), dim(2, 2, span=FromMin)],
  },
  {
    id: "spring",
    name: "Spring",
    color: "#c9a227",
    blurb: "A circle swept along a helix, carried by the Frenet frame so it stays square to the wire.",
    edges: true,
    params: [
      range("turns", "Turns", 2, 20, 0.5, 8),
      range("pitch", "Pitch", 2, 20, 0.5, 6),
      range("coil", "Coil radius", 5, 40, 0.5, 15),
      range("wire", "Wire radius", 0.5, 6, 0.1, 1.6),
    ],
    dimensions: [],
  },
  {
    id: "gear",
    name: "Gear",
    color: "#b87333",
    blurb: "An involute gear: each flank is a spline through the involute of the base circle. Helical gears are extruded while turning; herringbone gears are lofted through turned copies of the profile.",
    edges: true,
    params: [
      range("teeth", "Teeth", 8, 60, 1, 24),
      range("module", "Module", 0.5, 5, 0.25, 2),
      range("thickness", "Face width", 2, 40, 1, 12),
      range("helix", "Helix angle (°)", 0, 45, 1, 20),
      range("bore", "Bore radius", 0, 30, 0.5, 6),
      choice("style", "Style", ["Spur", "Helical", "Herringbone"], 1),
    ],
    dimensions: [dim(2, 2)],
  },
  {
    id: "tower",
    name: "Twisted tower",
    color: "#5aa38f",
    blurb: "A smooth loft through regular polygons that turn, taper and bulge on the way up, hollowed by a second loft inside it.",
    edges: true,
    params: [
      range("sides", "Sides", 3, 12, 1, 6),
      range("radius", "Radius", 10, 50, 1, 25),
      range("height", "Height", 30, 200, 1, 120),
      range("twist", "Twist (°)", -360, 360, 5, 90),
      range("taper", "Taper", 0, 0.8, 0.05, 0.35),
      range("bulge", "Bulge", -0.4, 0.6, 0.05, 0.2),
      range("wall", "Wall (0 = solid)", 0, 8, 0.5, 2),
    ],
    dimensions: [dim(2, 2)],
  },
  {
    id: "vase",
    name: "Vase",
    color: "#d77a61",
    blurb: "A spline profile revolved about the axis, hollowed by a second revolution a wall's thickness inside it.",
    edges: true,
    params: [
      range("height", "Height", 40, 200, 1, 120),
      range("foot", "Foot radius", 10, 50, 0.5, 30),
      range("belly", "Belly radius", 10, 70, 0.5, 45),
      range("neck", "Neck radius", 5, 40, 0.5, 16),
      range("lip", "Lip radius", 5, 50, 0.5, 22),
      range("wall", "Wall (0 = solid)", 0, 6, 0.5, 2),
    ],
    dimensions: [dim(2, 0)],
  },
  {
    id: "knot",
    name: "Torus knot",
    color: "#9b6fd1",
    blurb: "A curve that winds p times around the axis and q times through the hole, made into a tube by lofting through circles placed square to it. The volume matches π r² × the curve's length.",
    edges: true,
    params: [
      range("p", "p (turns around)", 1, 7, 1, 3),
      range("q", "q (turns through)", 1, 9, 1, 7),
      range("major", "Major radius", 15, 50, 1, 30),
      range("minor", "Minor radius", 4, 20, 0.5, 12),
      range("tube", "Tube radius", 0.5, 8, 0.25, 4),
    ],
    dimensions: [],
  },
  {
    id: "elbow",
    name: "Pipe elbow",
    color: "#7d8a99",
    blurb: "A ring swept along a straight, an arc and a straight, with a bolted flange extruded square to each end and fused on.",
    edges: true,
    params: [
      range("radius", "Pipe radius", 4, 30, 0.5, 12),
      range("wall", "Wall", 0.5, 6, 0.5, 2),
      range("bend", "Bend radius", 10, 100, 1, 40),
      range("angle", "Bend angle (°)", 0, 180, 5, 90),
      range("straight", "Straight length", 5, 80, 1, 30),
      range("bolts", "Bolts", 0, 12, 1, 6),
    ],
    dimensions: [],
  },
  {
    id: "car",
    name: "Car",
    color: "#a3111c",
    blurb: "A modern electric saloon at about 1:10, in 30-odd parts. The body is lofted through cross-sections and four cylinders cut its wheel arches; the cabin is a second loft whose roof is one long arc. The slim lamps are thin lofts through quads placed where fans of rays leave the body, so they hug it round the corners.",
    edges: false,
    params: [
      range("length", "Length", 380, 540, 5, 470),
      range("width", "Width", 160, 210, 1, 185),
      range("height", "Height", 125, 180, 1, 144),
      range("cabin", "Roof length", 0.06, 0.3, 0.01, 0.16),
      range("shift", "Cabin position", -0.08, 0.08, 0.01, 0),
      range("wheel", "Wheel radius", 26, 40, 1, 34),
      choice("style", "Body", ["Saloon", "Fastback", "Crossover"], 0),
      choice("roof", "Roof", ["Glass", "Body colour"], 0),
    ],
    // its lamps and mirrors stand a little proud of the length, width and
    // height it is given, so no dimension matches them exactly
    dimensions: [],
  },
]

///|
/// The model with this id, and its index.
pub fn find(id : StringView) -> (Int32, Model)? {
  for i, m in models {
    if m.id == id.to_owned() {
      return Some((i, m))
    }
  }
  None
}

///|
/// The model's default parameters.
pub fn Model::defaults(self : Model) -> Array[Double] {
  self.params.map(p => p.default)
}

///|
/// The nearest value the parameter accepts: within its range and on its
/// step (from the range's low end), or a valid choice. Not-a-number gives
/// the default.
pub fn Param::snap(self : Param, x : Double) -> Double {
  if x.is_nan() {
    return self.default
  }
  match self.kind {
    Range(min~, max~, step~) => {
      let x = if x < min { min } else if x > max { max } else { x }
      let k = ((x - min) / step).round()
      // round away the float noise of min + k * step (0.1 steps, say)
      let y = ((min + k * step) * 1.0e9).round() / 1.0e9
      if y > max {
        max
      } else {
        y
      }
    }
    Choice(options) => {
      let k = x.round()
      if k < 0.0 {
        0.0
      } else if k > (options.length() - 1).to_double() {
        (options.length() - 1).to_double()
      } else {
        k
      }
    }
  }
}

///|
/// `values` made valid for the model: one per parameter, each snapped; or
/// None when the count is wrong.
pub fn Model::accept(
  self : Model,
  values : ArrayView[Double],
) -> Array[Double]? {
  guard values.length() == self.params.length() else { return None }
  Some(self.params.mapi((i, p) => p.snap(values[i])))
}

///|
/// What a part is made of, as the page draws it and the glTF export
/// paints it: by `Finish::index` in src/web/car.mbt. The first, the
/// paint, takes the model's colour (or the swatch picked).
#derive(Eq, Debug)
pub(all) struct Finish {
  name : String
  /// #rrggbb; empty for the paint
  color : String
  metalness : Double
  roughness : Double
  /// #rrggbb, or empty when it doesn't glow
  emissive : String
  emissive_strength : Double
  /// a clear lacquer over it, 0..1 (the page only)
  clearcoat : Double
}

///|
pub let finishes : Array[Finish] = [
  finish("paint", "", 0.35, 0.38, clearcoat=0.6),
  finish("glass", "#1a2533", 0.1, 0.04, clearcoat=1.0),
  finish("rubber", "#1b1c1f", 0.0, 0.85),
  finish("chrome", "#dfe3e8", 1.0, 0.16),
  finish("lamp", "#fff6dc", 0.0, 0.1, emissive="#ffe9a8", strength=0.55),
  finish("tail lamp", "#b3121f", 0.0, 0.15, emissive="#6a0710", strength=0.6),
  finish("trim", "#24272c", 0.2, 0.55),
  finish("alloy", "#5d636b", 0.9, 0.3),
]

///|
fn finish(
  name : String,
  color : String,
  metalness : Double,
  roughness : Double,
  emissive~ : String = "",
  strength~ : Double = 0.0,
  clearcoat~ : Double = 0.0,
) -> Finish {
  {
    name,
    color,
    metalness,
    roughness,
    emissive,
    emissive_strength: strength,
    clearcoat,
  }
}
