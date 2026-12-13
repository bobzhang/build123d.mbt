// build123d's build_sheet.py: the builder for constant-thickness sheet
// metal. Construction works on a connected reference Shell of flats
// (planes) and bends (cylinders); where build123d writes
//
//   with BuildSheet(thickness=1, bend_radius=2) as bs:
//       with BuildSketch():
//           Rectangle(100, 60)
//       flange(bs.edges().filter_by(Axis.X), length=20)
//
// here it is
//
//   let bs = BuildSheet(thickness=1, bend_radius=2, b => {
//     ignore(b.sketch(s => s.add(Rectangle(100, 60))))
//     ignore(b.flange(b.edges().filter_by_axis(Axis::x()).to_array(), length=20))
//   })
//   bs.sheet()
//
// Inside a BuildPart, `p.sheet(...)` builds one and leaves the placed shell
// with its parameters pending for `p.thicken_sheet()`.
//
// Select.LAST and Select.NEW are worked out from the sheet before and after
// an operation (build123d follows its ShapeHistory record): a face is the
// last operation's when no face before it lay on its surface and overlapped
// it, so a face only trimmed is not; an edge when no edge before it had its
// geometry.

///|
/// Builds a sheet metal reference Shell (build123d `BuildSheet`).
pub struct BuildSheet {
  priv parameters : SheetMetalParameters
  priv workplanes : Array[@geometry.Plane]
  priv mut sheet : @topology.Shell
  priv mut before : Array[@topology.Face]
  priv mut brought : Array[@topology.Face]
  priv mut locations : Array[@geometry.Location]
}

///|
/// Run `body` on a new sheet builder. The shell is built on Plane.XY and
/// placed on each of `workplanes` when published.
pub fn BuildSheet::BuildSheet(
  body : (BuildSheet) -> Unit raise,
  workplanes? : Array[@geometry.Plane] = [@geometry.Plane::xy()],
  thickness~ : Double,
  bend_radius? : Double,
  k_factor? : Double = 0.5,
  sheet_surface? : @enums.SheetSurface = Inside,
) -> BuildSheet raise {
  let parameters = SheetMetalParameters::SheetMetalParameters(
    thickness~,
    bend_radius?,
    k_factor~,
    sheet_surface~,
  )
  let b = {
    parameters,
    workplanes,
    sheet: empty_shell(),
    before: [],
    brought: [],
    locations: [@geometry.Location::identity()],
  }
  body(b)
  b
}

///|
fn empty_shell() -> @topology.Shell {
  try @topology.Shell::make_sheet([]) catch {
    _ => panic()
  }
}

///|
/// Parameters relating the reference shell to its material.
pub fn BuildSheet::sheet_parameters(self : BuildSheet) -> SheetMetalParameters {
  self.parameters
}

///|
pub fn BuildSheet::thickness(self : BuildSheet) -> Double {
  self.parameters.thickness
}

///|
/// The default physical inside bend radius.
pub fn BuildSheet::bend_radius(self : BuildSheet) -> Double {
  self.parameters.resolved_bend_radius()
}

///|
pub fn BuildSheet::k_factor(self : BuildSheet) -> Double {
  self.parameters.k_factor
}

///|
pub fn BuildSheet::sheet_surface(self : BuildSheet) -> @enums.SheetSurface {
  self.parameters.sheet_surface
}

///|
/// The reference shell in local construction coordinates: what the
/// operations work on, an empty Shell until the first face is added.
pub fn BuildSheet::sheet_local(self : BuildSheet) -> @topology.Shell {
  self.sheet
}

///|
/// Replace the local reference shell (build123d's `sheet` setter).
pub fn BuildSheet::set_sheet(self : BuildSheet, sheet : @topology.Shell) -> Unit {
  self.sheet = sheet
}

///|
/// The reference shell placed on each workplane.
pub fn BuildSheet::sheets(self : BuildSheet) -> Array[@topology.Shell] raise {
  if self.sheet.is_empty() {
    return []
  }
  self.workplanes.map(p => {
    // on Plane.XY the local shell is the placed one, the same shape
    let xy = @geometry.Plane::xy()
    if p.origin == xy.origin && p.x_dir == xy.x_dir && p.z_dir == xy.z_dir {
      self.sheet
    } else {
      self.sheet.moved(@geometry.Location::from_plane(p))
    }
  })
}

///|
/// The placed reference shell (build123d `sheet`), on the first workplane;
/// empty before anything is built. `sheets()` gives one per workplane.
pub fn BuildSheet::sheet(self : BuildSheet) -> @topology.Shell raise {
  match self.sheets() {
    [] => self.sheet
    placed => placed[0]
  }
}

///|
/// Run `body` with objects going to each of `places`.
pub fn[L : Places] BuildSheet::locate(
  self : BuildSheet,
  places : L,
  body : () -> Unit raise,
) -> Unit raise {
  let saved = self.locations
  let inner = []
  for outer in saved {
    for p in places.locations() {
      inner.push(outer * p)
    }
  }
  self.locations = inner
  body() catch {
    e => {
      self.locations = saved
      raise e
    }
  }
  self.locations = saved
}

///|
/// Two faces on one surface: the same plane, or coaxial cylinders of one
/// radius.
fn same_surface(a : @topology.Face, b : @topology.Face) -> Bool {
  try {
    let kind = a.geom_type()
    if kind != b.geom_type() {
      return false
    }
    match kind {
      Plane => {
        let n = a.normal_at(surface_point=a.center())
        let m = b.normal_at(surface_point=b.center())
        n.cross(m).length() < 1.0e-9 &&
        (b.center() - a.center()).dot(n).abs() < 1.0e-6
      }
      Cylinder =>
        match (a.axis_of_rotation(), b.axis_of_rotation()) {
          (Some(p), Some(q)) =>
            p.is_coaxial(q) &&
            (a.radius().unwrap_or(0.0) - b.radius().unwrap_or(0.0)).abs() <
            1.0e-6
          _ => false
        }
      _ => false
    }
  } catch {
    _ => false
  }
}

///|
/// A face that is what an earlier face was, trimmed or added to: on its
/// surface and overlapping it.
fn carried_over(face : @topology.Face, earlier : @topology.Face) -> Bool {
  if !same_surface(face, earlier) {
    return false
  }
  try {
    let mut area = 0.0
    for piece in @topology.ShapeOps::intersect(face, [earlier]) {
      area += piece.area()
    }
    area > 1.0e-6
  } catch {
    _ => false
  }
}

///|
/// Two edges with the same geometry: the same kind, length and ends.
fn same_edge(a : @topology.Edge, b : @topology.Edge) -> Bool {
  try {
    if a.geom_type() != b.geom_type() || (a.length() - b.length()).abs() > 1.0e-6 {
      return false
    }
    let (a0, a1) = (a.position_at(0.0), a.position_at(1.0))
    let (b0, b1) = (b.position_at(0.0), b.position_at(1.0))
    let ends = ((a0 - b0).length() < 1.0e-6 && (a1 - b1).length() < 1.0e-6) ||
      ((a0 - b1).length() < 1.0e-6 && (a1 - b0).length() < 1.0e-6)
    ends && (a.position_at(0.5) - b.position_at(0.5)).length() < 1.0e-6
  } catch {
    _ => false
  }
}

///|
fn sheet_face_edges(faces : Array[@topology.Face]) -> Array[@topology.Edge] raise {
  let out = []
  for face in faces {
    out.append(face.edges().to_array())
  }
  out
}

///|
/// The faces of the sheet the last operation made or moved (Select.LAST):
/// those on no surface an earlier face overlapped, so a face that was only
/// trimmed is not one; Select.NEW leaves out those brought in.
fn BuildSheet::selected_faces(
  self : BuildSheet,
  select : @enums.Select,
) -> Array[@topology.Face] raise {
  let now = self.sheet.faces().to_array()
  let made = (f : @topology.Face) => !self.before.iter().any(b => carried_over(f, b))
  match select {
    All => now
    Last => now.filter(made)
    New =>
      now.filter(f => made(f) && !self.brought.iter().any(b => carried_over(f, b)))
  }
}

///|
/// The edges of the sheet no edge before the last operation matches
/// (Select.LAST); Select.NEW leaves out the edges of what was brought in.
fn BuildSheet::selected_edges(
  self : BuildSheet,
  select : @enums.Select,
) -> Array[@topology.Edge] raise {
  let now = self.sheet.edges().to_array()
  let earlier = sheet_face_edges(self.before)
  let made = now.filter(e => !earlier.iter().any(b => same_edge(e, b)))
  match select {
    All => now
    Last => made
    New => {
      let brought = sheet_face_edges(self.brought)
      made.filter(e => !brought.iter().any(b => same_edge(e, b)))
    }
  }
}

///|
pub fn BuildSheet::faces(
  self : BuildSheet,
  select? : @enums.Select = All,
) -> @topology.ShapeList[@topology.Face] raise {
  match select {
    All => self.sheet.faces()
    _ => {
      // keep the sheet on the faces' route, as sheet.faces() does
      let chosen = self.selected_faces(select)
      self.sheet.faces().filter_by(f => chosen.iter().any(c => c.is_same(f)))
    }
  }
}

///|
pub fn BuildSheet::edges(
  self : BuildSheet,
  select? : @enums.Select = All,
) -> @topology.ShapeList[@topology.Edge] raise {
  match select {
    All => self.sheet.edges()
    _ => {
      let chosen = self.selected_edges(select)
      self.sheet.edges().filter_by(e => chosen.iter().any(c => c.is_same(e)))
    }
  }
}

///|
pub fn BuildSheet::wires(
  self : BuildSheet,
  select? : @enums.Select = All,
) -> @topology.ShapeList[@topology.Wire] raise {
  match select {
    All => self.sheet.wires()
    _ => {
      let out = []
      for face in self.selected_faces(select) {
        out.append(face.wires().to_array())
      }
      @topology.ShapeList::new(out)
    }
  }
}

///|
pub fn BuildSheet::vertices(
  self : BuildSheet,
  select? : @enums.Select = All,
) -> @topology.ShapeList[@topology.Vertex] raise {
  match select {
    All => self.sheet.vertices()
    _ => {
      let chosen = []
      for edge in self.selected_edges(select) {
        chosen.append(edge.vertices().to_array())
      }
      self.sheet.vertices().filter_by(v => chosen.iter().any(c => c.is_same(v)))
    }
  }
}

///|
/// The bends of the sheet: its cylindrical faces.
pub fn BuildSheet::bends(
  self : BuildSheet,
  select? : @enums.Select = All,
) -> @topology.ShapeList[@topology.Face] raise {
  self.faces(select~).filter_by_geom_type(Cylinder)
}

///|
/// The flats of the sheet: its planar faces.
pub fn BuildSheet::flats(
  self : BuildSheet,
  select? : @enums.Select = All,
) -> @topology.ShapeList[@topology.Face] raise {
  self.faces(select~).filter_by_geom_type(Plane)
}

///|
fn BuildSheet::sheet_edges(
  self : BuildSheet,
  edges : @topology.ShapeList[@topology.Edge],
  select : @enums.Select,
) -> @topology.ShapeList[@topology.Edge] raise {
  if select == All {
    return edges
  }
  let chosen = self.edges(select~).to_array()
  edges.filter_by(e => chosen.iter().any(c => e.is_same(c)))
}

///|
/// The fold lines of the sheet: straight edges between two coplanar flats.
/// To fold one, take it through the flat that stays:
/// `flats()[i].fold_lines()`.
pub fn BuildSheet::fold_lines(
  self : BuildSheet,
  select? : @enums.Select = All,
) -> @topology.ShapeList[@topology.Edge] raise {
  self.sheet_edges(self.sheet.fold_lines(), select)
}

///|
/// The rims of the sheet: the free edges of its flats, what `flange` and
/// `hem` consume.
pub fn BuildSheet::rims(
  self : BuildSheet,
  select? : @enums.Select = All,
) -> @topology.ShapeList[@topology.Edge] raise {
  self.sheet_edges(self.sheet.rims(), select)
}

///|
fn no_edges() -> Error {
  @geometry.ValueError(
    "BuildSheet takes no edges or wires - draw sheet material in a nested BuildSketch",
  )
}

///|
/// Integrate shapes into the continuously sewn reference shell (build123d
/// `BuildSheet._add_to_context`): ADD sews faces in, joining the new ones
/// to coplanar faces they touch; SUBTRACT trims the sheet with solids or
/// coplanar faces; REPLACE takes the shell an operation made.
fn BuildSheet::add_to_context(
  self : BuildSheet,
  objects : Array[@topology.Shape],
  mode : @enums.Mode,
) -> Unit raise {
  if mode == Private || objects.is_empty() {
    return
  }
  let incoming_faces = []
  let incoming_solids : Array[@topology.Shape] = []
  let incoming_shells = []
  for obj in objects {
    match obj {
      Face(f) => incoming_faces.push(f)
      Shell(s) => {
        incoming_shells.push(s)
        incoming_faces.append(s.faces().to_array())
      }
      Edge(_) | Wire(_) => raise no_edges()
      Solid(_) => incoming_solids.push(obj)
      Compound(c) =>
        if c.solids().length() > 0 {
          for s in c.solids() {
            incoming_solids.push(Solid(s))
          }
        } else if c.faces().length() > 0 {
          incoming_faces.append(c.faces().to_array())
        } else if c.edges().length() > 0 {
          raise no_edges()
        }
      Vertex(_) =>
        raise @geometry.ValueError(
          "BuildSheet only accepts Face, Sketch, Shell, or Solid inputs",
        )
    }
  }
  if incoming_solids.length() > 0 && mode != Subtract {
    raise @geometry.ValueError(
      "BuildSheet accepts Solids only as cutters with Mode.SUBTRACT",
    )
  }
  if incoming_faces.is_empty() && incoming_solids.is_empty() {
    return
  }
  let existing = self.sheet.faces().to_array()
  let new_shell = match mode {
    Add =>
      @topology.Shell::make_sheet(existing + incoming_faces, merge=incoming_faces)
    Subtract => {
      if existing.is_empty() {
        raise @geometry.ValueError("Nothing to subtract from")
      }
      self.sheet.cut_sheet(
        incoming_solids + incoming_faces.map(f => @topology.Shape::Face(f)),
      )
    }
    Replace =>
      if incoming_shells.length() == 1 && objects.length() == 1 {
        incoming_shells[0]
      } else {
        @topology.Shell::make_sheet(incoming_faces)
      }
    Intersect =>
      raise @geometry.ValueError("BuildSheet does not yet support Mode.INTERSECT")
    Private => return
  }
  self.before = existing
  self.brought = if mode == Replace {
    incoming_faces.filter(f => !existing.iter().any(e => carried_over(f, e)))
  } else {
    incoming_faces
  }
  self.sheet = new_shell
}

///|
/// Add a Face, Shell or Sketch at each current location (build123d
/// `insert` into a BuildSheet), turned by `rotation` (degrees about x, y,
/// z) first. A Solid, or a Part, is taken only with `mode=Subtract`, as a
/// cutter through every face it passes, bends included.
pub fn BuildSheet::add(
  self : BuildSheet,
  obj : &@topology.AnyShape,
  mode? : @enums.Mode = Add,
  rotation? : @geometry.Vector = @geometry.Vector::zero(),
) -> Unit raise {
  let s = shape(obj)
  match s {
    Solid(_) =>
      if mode != Subtract {
        raise @geometry.ValueError(
          "BuildSheet insert accepts Solids only with Mode.SUBTRACT",
        )
      }
    Compound(c) if c.solids().length() > 0 =>
      if mode != Subtract {
        raise @geometry.ValueError(
          "BuildSheet insert accepts Solids only with Mode.SUBTRACT",
        )
      }
    Face(_) | Shell(_) | Compound(_) => ()
    _ =>
      raise @geometry.ValueError(
        "BuildSheet insert accepts Face, Sketch, Shell, or a Solid cutter",
      )
  }
  let turned = s.moved(@geometry.Location::new(orientation=rotation))
  self.add_to_context(self.locations.map(loc => turned.moved(loc)), mode)
}

///|
/// Cut `obj` (a solid, a part, or faces coplanar with sheet faces), at each
/// current location, out of the sheet.
pub fn BuildSheet::sub(self : BuildSheet, obj : &@topology.AnyShape) -> Unit raise {
  self.add(obj, mode=Subtract)
}

///|
/// Add another builder's sheet (build123d `insert(builder)`); its
/// parameters must be this builder's.
pub fn BuildSheet::add_sheet(
  self : BuildSheet,
  other : BuildSheet,
  mode? : @enums.Mode = Add,
) -> Unit raise {
  if other.parameters != self.parameters {
    raise @geometry.ValueError(
      "Inserted BuildSheet must use the same sheet parameters",
    )
  }
  if other.sheet.is_empty() {
    return
  }
  self.add(other.sheet, mode~)
}

///|
/// Build a sketch and sew its faces, at each current location, into the
/// sheet (`mode=Add`), or cut them out of it (`mode=Subtract`).
pub fn BuildSheet::sketch(
  self : BuildSheet,
  body : (BuildSketch) -> Unit raise,
  mode? : @enums.Mode = Add,
) -> Sketch raise {
  let s = BuildSketch::BuildSketch(body)
  let placed = []
  for loc in self.locations {
    placed.append(s.sketch_local().faces().to_array().map(f => f.moved(loc)))
  }
  self.add_to_context(placed.map(f => @topology.Shape::Face(f)), mode)
  { base: @topology.Compound::new(anys(placed)) }
}

///|
/// Nothing in a sheet is made from lines: refused, as build123d refuses a
/// BuildLine nested in a BuildSheet.
pub fn BuildSheet::line(
  self : BuildSheet,
  body : (BuildLine) -> Unit raise,
) -> Curve raise {
  ignore(self)
  ignore(BuildLine::BuildLine(body))
  raise no_edges()
}

///|
/// Flange free edges of the sheet (build123d `flange` in a BuildSheet).
pub fn BuildSheet::flange(
  self : BuildSheet,
  edges : Array[@topology.Edge],
  length~ : Double,
  angle? : Double = 90.0,
  radius? : Double,
  gaps? : (Double, Double) = (0.0, 0.0),
  position? : @enums.BendPosition = BendOutside,
  length_mode? : @enums.LengthMode = Diagonal,
  length_from? : @enums.LengthFrom = Tangent,
) -> @topology.Shell raise {
  flange_impl(
    Some(self),
    edges,
    length,
    angle,
    radius,
    gaps,
    position,
    length_mode,
    length_from,
    None,
  )
}

///|
/// Fold the sheet along `bend_line`, selected through the face that stays
/// (build123d `bend` in a BuildSheet).
pub fn BuildSheet::bend(
  self : BuildSheet,
  bend_line : @topology.Edge,
  angle? : Double = 90.0,
  radius? : Double,
  position? : @enums.BendPosition = BendOutside,
) -> @topology.Shell raise {
  bend_impl(Some(self), bend_line, angle, radius, position, None)
}

///|
/// Step the sheet sideways through two opposite bends (build123d `jog` in a
/// BuildSheet).
pub fn BuildSheet::jog(
  self : BuildSheet,
  edges : Array[@topology.Edge],
  offset~ : Double,
  angle? : Double = 90.0,
  length? : Double,
  radius? : Double,
  gaps? : (Double, Double) = (0.0, 0.0),
  position? : @enums.BendPosition = BendOutside,
) -> @topology.Shell raise {
  jog_impl(
    Some(self),
    edges,
    offset,
    angle,
    length,
    radius,
    gaps,
    position,
    None,
  )
}

///|
/// Hem free edges of the sheet (build123d `hem` in a BuildSheet).
pub fn BuildSheet::hem(
  self : BuildSheet,
  edges : Array[@topology.Edge],
  hem_type? : @enums.HemType = Flat,
  width? : Double,
  opening? : Double,
  radius? : Double,
  roll_angle? : Double,
) -> @topology.Shell raise {
  hem_impl(Some(self), edges, hem_type, width, opening, radius, roll_angle, None)
}

///|
/// The flat pattern of the sheet (build123d `unfold` in a BuildSheet).
pub fn BuildSheet::unfold(
  self : BuildSheet,
  sheet? : @topology.Shell,
  align? : Array[@enums.Align] = [NoAlign],
) -> UnfoldOutput raise {
  unfold_impl(Some(self), sheet, None, align)
}

// ---------------------------------------------------------------------------
// BuildSheet inside BuildPart

///|
/// Build a sheet whose placed shell, with its parameters, waits for
/// `thicken_sheet` (build123d `with BuildSheet(...)` inside a BuildPart).
pub fn BuildPart::sheet(
  self : BuildPart,
  body : (BuildSheet) -> Unit raise,
  workplanes? : Array[@geometry.Plane] = [@geometry.Plane::xy()],
  thickness~ : Double,
  bend_radius? : Double,
  k_factor? : Double = 0.5,
  sheet_surface? : @enums.SheetSurface = Inside,
) -> BuildSheet raise {
  let s = BuildSheet::BuildSheet(
    body,
    workplanes~,
    thickness~,
    bend_radius?,
    k_factor~,
    sheet_surface~,
  )
  for placed in s.sheets() {
    self.pending_sheets.push((placed, s.parameters))
  }
  s
}

///|
/// Sheets waiting for `thicken_sheet`, with their parameters.
pub fn BuildPart::pending_sheets(
  self : BuildPart,
) -> Array[(@topology.Shell, SheetMetalParameters)] {
  self.pending_sheets
}

///|
/// Thicken the pending sheets into the part (build123d `thicken()` with a
/// pending BuildSheet).
pub fn BuildPart::thicken_sheet(
  self : BuildPart,
  mode? : @enums.Mode = Add,
) -> Part raise {
  if self.pending_sheets.is_empty() {
    raise @geometry.ValueError("A face or sketch must be provided to thicken")
  }
  let sheets = self.pending_sheets.copy()
  self.pending_sheets.clear()
  let solids = []
  for item in sheets {
    let (sheet, parameters) = item
    solids.append(
      thicken_sheet(sheet, sheet_parameters=parameters).solids().to_array(),
    )
  }
  self.take(solids.map(s => @topology.Shape::Solid(s)), mode)
  Part::from_shape(@topology.Compound::new(anys(solids)).as_shape())
}
