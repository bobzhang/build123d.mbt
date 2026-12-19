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
// Select.LAST and Select.NEW follow the sheet's ShapeHistory record: the
// sewing and the booleans that made each face, with the sheet before the
// operation and the faces it brought in, so a face only trimmed or notched
// is not the last operation's.

///|
/// Builds a sheet metal reference Shell (build123d `BuildSheet`).
struct BuildSheet {
  parameters : SheetMetalParameters
  workplanes : Array[@geometry.Plane]
  mut sheet : @topology.Shell
  mut locations : Array[@geometry.Location]
}

///|
/// Run `body` on a new sheet builder. The shell is built on Plane.XY and
/// placed on each of `workplanes` when published.
pub fn BuildSheet::BuildSheet(
  body : (BuildSheet) -> Unit raise,
  workplanes~ : Array[@geometry.Plane] = [@geometry.Plane::xy()],
  thickness~ : Double,
  bend_radius? : Double,
  k_factor~ : Double = 0.5,
  sheet_surface~ : @enums.SheetSurface = Inside,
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
    locations: [@geometry.Location::identity()],
  }
  body(b)
  b
}

///|
fn empty_shell() -> @topology.Shell {
  @topology.Shell::make_sheet([]) catch {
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
pub fn BuildSheet::set_sheet(
  self : BuildSheet,
  sheet : @topology.Shell,
) -> Unit {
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
pub fn BuildSheet::faces(
  self : BuildSheet,
  select~ : @enums.Select = All,
) -> @topology.ShapeList[@topology.Face] raise {
  self.sheet.faces(select~)
}

///|
pub fn BuildSheet::edges(
  self : BuildSheet,
  select~ : @enums.Select = All,
) -> @topology.ShapeList[@topology.Edge] raise {
  self.sheet.edges(select~)
}

///|
/// The sheet's wires: all of them, or the selected edges joined up.
pub fn BuildSheet::wires(
  self : BuildSheet,
  select~ : @enums.Select = All,
) -> @topology.ShapeList[@topology.Wire] raise {
  match select {
    All => self.sheet.wires()
    _ => @topology.Wire::combine(anys(self.edges(select~).to_array()))
  }
}

///|
pub fn BuildSheet::vertices(
  self : BuildSheet,
  select~ : @enums.Select = All,
) -> @topology.ShapeList[@topology.Vertex] raise {
  self.sheet.vertices(select~)
}

///|
/// The bends of the sheet: its cylindrical faces.
pub fn BuildSheet::bends(
  self : BuildSheet,
  select~ : @enums.Select = All,
) -> @topology.ShapeList[@topology.Face] raise {
  self.faces(select~).filter_by_geom_type(Cylinder)
}

///|
/// The flats of the sheet: its planar faces.
pub fn BuildSheet::flats(
  self : BuildSheet,
  select~ : @enums.Select = All,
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
  select~ : @enums.Select = All,
) -> @topology.ShapeList[@topology.Edge] raise {
  self.sheet_edges(self.sheet.fold_lines(), select)
}

///|
/// The rims of the sheet: the free edges of its flats, what `flange` and
/// `hem` consume.
pub fn BuildSheet::rims(
  self : BuildSheet,
  select~ : @enums.Select = All,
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
  let before : Array[&@topology.AnyShape] = if self.sheet.is_empty() {
    []
  } else {
    [self.sheet]
  }
  let new_shell = match mode {
    Add =>
      @topology.Shell::make_sheet(
        existing + incoming_faces,
        merge=incoming_faces,
      )
    Subtract => {
      if existing.is_empty() {
        raise @geometry.ValueError("Nothing to subtract from")
      }
      self.sheet.cut_sheet(
        incoming_solids + incoming_faces.map(f => @topology.Shape::Face(f)),
      )
    }
    // an operation hands over the sheet it has already sewn, record and
    // all; anything else is sewn here
    Replace =>
      if incoming_shells.length() == 1 &&
        objects.length() == 1 &&
        incoming_shells[0].history() is Some(_) {
        incoming_shells[0]
      } else {
        @topology.Shell::make_sheet(incoming_faces)
      }
    Intersect =>
      raise @geometry.ValueError(
        "BuildSheet does not yet support Mode.INTERSECT",
      )
    Private => return
  }
  self.sheet = new_shell
  // the shell's record says what became of each face; the builder says
  // which faces were there before and which the operation brought in. A
  // replacement carries the faces it left alone, and the ones the record
  // traces back to a face that was there, along with the ones it made;
  // only the last are brought in
  let record = match new_shell.history() {
    Some(h) => h
    None => @topology.ShapeHistory::new()
  }
  let brought = if mode == Replace {
    let carried : Array[&@topology.AnyShape] = anys(existing)
    for e in existing {
      for m in record.modified(e) {
        carried.push(m)
      }
    }
    // a face the operation moved shares its shape with the one that was
    // there, but not its place, and is brought in like a new one
    incoming_faces.filter(f => !carried.iter().any(c => f.is_same(c)))
  } else {
    incoming_faces
  }
  ignore(record.with_inputs(before, anys(brought)))
  @topology.made_by(new_shell, Some(record))
}

///|
/// Add a Face, Shell or Sketch at each current location (build123d
/// `insert` into a BuildSheet), turned by `rotation` (degrees about x, y,
/// z) first. A Solid, or a Part, is taken only with `mode=Subtract`, as a
/// cutter through every face it passes, bends included.
pub fn BuildSheet::add(
  self : BuildSheet,
  obj : &@topology.AnyShape,
  mode~ : @enums.Mode = Add,
  rotation~ : @geometry.Vector = @geometry.Vector::zero(),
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
pub fn BuildSheet::sub(
  self : BuildSheet,
  obj : &@topology.AnyShape,
) -> Unit raise {
  self.add(obj, mode=Subtract)
}

///|
/// Add another builder's sheet (build123d `insert(builder)`); its
/// parameters must be this builder's.
pub fn BuildSheet::add_sheet(
  self : BuildSheet,
  other : BuildSheet,
  mode~ : @enums.Mode = Add,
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
  mode~ : @enums.Mode = Add,
) -> Sketch raise {
  let s = BuildSketch::BuildSketch(body)
  let placed = []
  for loc in self.locations {
    placed.append(s.sketch_local().faces().to_array().map(f => f.moved(loc)))
  }
  self.add_to_context(placed.map(f => @topology.Shape::Face(f)), mode)
  { base: @topology.Compound::new(anys(placed)), }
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
  angle~ : Double = 90.0,
  radius? : Double,
  gaps~ : (Double, Double) = (0.0, 0.0),
  position~ : @enums.BendPosition = BendOutside,
  length_mode~ : @enums.LengthMode = Diagonal,
  length_from~ : @enums.LengthFrom = Tangent,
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
  angle~ : Double = 90.0,
  radius? : Double,
  position~ : @enums.BendPosition = BendOutside,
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
  angle~ : Double = 90.0,
  length? : Double,
  radius? : Double,
  gaps~ : (Double, Double) = (0.0, 0.0),
  position~ : @enums.BendPosition = BendOutside,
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
  hem_type~ : @enums.HemType = Flat,
  width? : Double,
  opening? : Double,
  radius? : Double,
  roll_angle? : Double,
) -> @topology.Shell raise {
  hem_impl(
    Some(self),
    edges,
    hem_type,
    width,
    opening,
    radius,
    roll_angle,
    None,
  )
}

///|
/// The flat pattern of the sheet (build123d `unfold` in a BuildSheet).
pub fn BuildSheet::unfold(
  self : BuildSheet,
  sheet? : @topology.Shell,
  align~ : Array[@enums.Align] = [NoAlign],
) -> UnfoldOutput raise {
  unfold_impl(Some(self), sheet, None, align)
}

// ---------------------------------------------------------------------------
// BuildSheet inside BuildPart

///|
/// Build a sheet whose placed shell, with its parameters, waits for
/// `thicken_sheet` (build123d `with BuildSheet(...)` inside a BuildPart);
/// one shell per current location and workplane.
pub fn BuildPart::sheet(
  self : BuildPart,
  body : (BuildSheet) -> Unit raise,
  workplanes~ : Array[@geometry.Plane] = [@geometry.Plane::xy()],
  thickness~ : Double,
  bend_radius? : Double,
  k_factor~ : Double = 0.5,
  sheet_surface~ : @enums.SheetSurface = Inside,
) -> BuildSheet raise {
  let s = BuildSheet::BuildSheet(
    body,
    workplanes~,
    thickness~,
    bend_radius?,
    k_factor~,
    sheet_surface~,
  )
  // published at each current location times each of its workplanes, as
  // build123d publishes a nested builder
  for loc in self.core.locations {
    for placed in s.sheets() {
      let at = if loc == @geometry.Location::identity() {
        placed
      } else {
        placed.moved(loc)
      }
      self.pending_sheets.push((at, s.parameters))
    }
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
  mode~ : @enums.Mode = Add,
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
