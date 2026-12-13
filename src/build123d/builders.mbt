// build123d's builder mode (build_common.py, build_part.py,
// build_sketch.py, build_line.py). A builder is made by running a body that
// adds objects and applies operations; where build123d writes
//
//   with BuildPart() as p:
//       Box(60, 40, 10)
//       with Locations((15, 0), (-15, 0)):
//           Cylinder(5, 10, mode=Mode.SUBTRACT)
//       fillet(p.edges().group_by(Axis.Z)[-1], 1.5)
//
// here it is
//
//   let p = BuildPart(b => {
//     b.add(Box(60, 40, 10))
//     b.locate(Locations::points([(15.0, 0.0), (-15.0, 0.0)]), () => {
//       b.sub(Cylinder(5, 10))
//     })
//     b.fillet(b.edges().group_by(Axis::z())[-1].to_array(), 1.5)
//   })
//   p.part()
//
// Objects added are placed at each location of the current `locate`
// (initially the builder's workplanes); operations work on what the
// builder holds and its pending faces and edges.
//
// Select.LAST and Select.NEW come from the record of the last operation
// (@topology.ShapeHistory), as in build123d: what the builder held before
// and what the operation brought in, and what the kernel says became of
// each of their sub-shapes.

///|
/// What all three builders share: what has been built (carrying the record
/// of the last operation), and the locations new objects go to.
priv struct Core {
  /// 3 for BuildPart, 2 for BuildSketch, 1 for BuildLine
  dim : Int
  mut obj : @topology.Compound
  mut locations : Array[@geometry.Location]
  /// the material assigned to the builder's output (materials.mbt)
  mut material : @bd_materials.FinishedMaterial?
}

///|
fn Core::new(dim : Int, locations : Array[@geometry.Location]) -> Core {
  let empty = @topology.Compound::empty()
  { dim, obj: empty, locations, material: None }
}

///|
/// The kind of shape this builder keeps, from a shape that may hold it.
fn Core::keep(self : Core, s : @topology.Shape) -> Array[@topology.Shape] raise {
  match self.dim {
    3 => s.solids().to_array().map(x => @topology.Shape::Solid(x))
    2 => s.faces().to_array().map(x => @topology.Shape::Face(x))
    _ => s.edges().to_array().map(x => @topology.Shape::Edge(x))
  }
}

///|
/// Combine `objects` with what the builder holds (build123d
/// `_add_to_context`); returns the faces and edges that are not of the
/// builder's own kind, for the caller to keep as pending.
fn Core::combine(
  self : Core,
  objects : Array[@topology.Shape],
  mode : @enums.Mode,
) -> (Array[@topology.Face], Array[@topology.Edge]) raise {
  if mode == Private || objects.is_empty() {
    return ([], [])
  }
  let before = self.obj
  let mine = []
  let faces = []
  let edges = []
  for o in objects {
    mine.append(self.keep(o))
    if self.dim == 3 {
      faces.append(o.faces().to_array().filter(_ => !(o is Solid(_))))
    }
    if self.dim >= 2 {
      match o {
        Edge(e) => edges.push(e)
        Wire(w) => edges.append(w.edges().to_array())
        Compound(c) =>
          for child in c.children() {
            match child {
              Edge(e) => edges.push(e)
              Wire(w) => edges.append(w.edges().to_array())
              _ => ()
            }
          }
        _ => ()
      }
    }
  }
  if self.dim == 3 {
    // faces of solids are not pending: only loose faces and shells
    faces.clear()
    for o in objects {
      match o {
        Face(f) => faces.push(f)
        Shell(s) => faces.append(s.faces().to_array())
        Compound(c) =>
          for child in c.children() {
            match child {
              Face(f) => faces.push(f)
              Shell(s) => faces.append(s.faces().to_array())
              _ => ()
            }
          }
        _ => ()
      }
    }
  }
  // what the operation did to its inputs, when the kernel says, and the
  // shapes it brought in (none when it rebuilt the whole object)
  let mut history : @topology.ShapeHistory? = None
  let mut brought_in = mine
  if !mine.is_empty() {
    let others = anys(mine)
    let held = self.obj.children().length() > 0
    let combined : @topology.Shape = match mode {
      Add if self.dim == 1 => {
        // lines are kept side by side: nothing changed, all untouched
        history = Some(@topology.ShapeHistory::new())
        @topology.Compound::new(anys(self.obj.children() + mine)).as_shape()
      }
      Add if !held =>
        if mine.length() == 1 {
          let only = mine[0]
          let record = @topology.ShapeHistory::new()
          let cleaned = only.clean()
          history = Some(record.merge(cleaned.history()))
          cleaned
        } else {
          let fused = mine[0].fuse(others[1:].to_array())
          history = fused.history()
          fused
        }
      Add => {
        let fused = self.obj.fuse(others)
        history = fused.history()
        fused
      }
      Subtract => {
        if !held {
          raise @geometry.ValueError("Nothing to subtract from")
        }
        let cut = self.obj.cut(others)
        history = cut.history()
        cut
      }
      Intersect => {
        if !held {
          raise @geometry.ValueError("Nothing to intersect with")
        }
        let common = self.obj.as_shape().common([@topology.Compound::new(others)])
        history = common.history()
        common
      }
      Replace => {
        // the replacement is the result, so nothing was brought in; its
        // record, if the operation kept one, relates it to what it replaces
        brought_in = []
        history = @topology.ShapeHistory::of(anys(objects))
        @topology.Compound::new(others).as_shape()
      }
      Private => panic()
    }
    self.obj = @topology.Compound::new(anys(self.keep(combined)))
  }
  // the record of this operation, with what was there before and what was
  // brought in, answers Select.LAST and Select.NEW; without one, the
  // sub-shapes still identical to before are untouched and the rest new
  let record = match history {
    Some(h) => h
    None => @topology.ShapeHistory::new()
  }
  ignore(
    record.with_inputs(
      if before.is_empty() { [] } else { [before] },
      anys(brought_in),
    ),
  )
  @topology.made_by(self.obj, Some(record))
  (if self.dim == 3 { faces } else { [] }, if self.dim >= 2 { edges } else { [] })
}

///|
/// Copies of `obj` at each current location.
fn Core::place(
  self : Core,
  obj : &@topology.AnyShape,
) -> Array[@topology.Shape] raise {
  self.locations.map(loc => shape(obj).moved(loc))
}

///|
/// Run `body` with the locations narrowed to `places` at each current
/// location (build123d `with Locations(...)`).
fn[L : Places] Core::locate(
  self : Core,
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
fn[T : @topology.ShapeLike] dedup(xs : Array[T]) -> Array[T] {
  let out : Array[T] = []
  for x in xs {
    if !out.iter().any(o => o.is_same(x)) {
      out.push(x)
    }
  }
  out
}

///|
/// build123d's selectors: everything, what the last operation brought in
/// or created (Last), or what it created outright (New), as the object's
/// own record classifies them (build123d `_selected`).
fn[T] Core::select(
  self : Core,
  select : @enums.Select,
  get : (@topology.Shape, @enums.Select) -> Array[T] raise,
) -> @topology.ShapeList[T] raise {
  @topology.ShapeList::new(get(self.obj.as_shape(), select))
}

///|
fn verts(
  s : @topology.Shape,
  select : @enums.Select,
) -> Array[@topology.Vertex] raise {
  match select {
    All => dedup(s.vertices().to_array())
    _ => s.vertices(select~).to_array()
  }
}

///|
fn edges(s : @topology.Shape, select : @enums.Select) -> Array[@topology.Edge] raise {
  s.edges(select~).to_array()
}

///|
/// The wires: all of them, or the selected edges joined up (build123d's
/// builder `wires`).
fn wires(s : @topology.Shape, select : @enums.Select) -> Array[@topology.Wire] raise {
  match select {
    All => s.wires().to_array()
    _ =>
      @topology.Wire::combine(anys(s.edges(select~).to_array())).to_array()
  }
}

///|
fn faces(s : @topology.Shape, select : @enums.Select) -> Array[@topology.Face] raise {
  s.faces(select~).to_array()
}

///|
fn solids(
  s : @topology.Shape,
  select : @enums.Select,
) -> Array[@topology.Solid] raise {
  s.solids(select~).to_array()
}

///|
fn planes_locations(planes : Array[@geometry.Plane]) -> Array[@geometry.Location] {
  planes.map(p => @geometry.Location::from_plane(p))
}

// ---------------------------------------------------------------------------
// BuildPart

///|
/// Builds a Part (build123d `BuildPart`).
pub struct BuildPart {
  priv core : Core
  priv pending_faces : Array[@topology.Face]
  priv pending_edges : Array[@topology.Edge]
  /// placed sheets from `sheet` (build_sheet.mbt), waiting for thicken_sheet
  priv pending_sheets : Array[(@topology.Shell, SheetMetalParameters)]
}

///|
/// Run `body` on a new part builder; `workplanes` are where objects go by
/// default.
pub fn BuildPart::BuildPart(
  body : (BuildPart) -> Unit raise,
  workplanes? : Array[@geometry.Plane] = [@geometry.Plane::xy()],
) -> BuildPart raise {
  let b = {
    core: Core::new(3, planes_locations(workplanes)),
    pending_faces: [],
    pending_edges: [],
    pending_sheets: [],
  }
  body(b)
  b.core.publish_material()
  b
}

///|
/// The part built.
pub fn BuildPart::part(self : BuildPart) -> Part {
  { base: self.core.obj }
}

///|
/// Faces waiting for an operation such as extrude or loft.
pub fn BuildPart::pending_faces(self : BuildPart) -> Array[@topology.Face] {
  self.pending_faces
}

///|
/// Edges waiting for an operation such as sweep.
pub fn BuildPart::pending_edges(self : BuildPart) -> Array[@topology.Edge] {
  self.pending_edges
}

///|
fn BuildPart::take(
  self : BuildPart,
  made : Array[@topology.Shape],
  mode : @enums.Mode,
) -> Unit raise {
  let (faces, edges) = self.core.combine(made, mode)
  self.pending_faces.append(faces)
  self.pending_edges.append(edges)
}

///|
/// Add `obj` at each current location, combined by `mode`.
pub fn BuildPart::add(
  self : BuildPart,
  obj : &@topology.AnyShape,
  mode? : @enums.Mode = Add,
) -> Unit raise {
  self.take(self.core.place(obj), mode)
}

///|
/// Cut `obj`, at each current location, from the part.
pub fn BuildPart::sub(self : BuildPart, obj : &@topology.AnyShape) -> Unit raise {
  self.add(obj, mode=Subtract)
}

///|
/// Keep only what the part has in common with `obj` at each location.
pub fn BuildPart::intersect(
  self : BuildPart,
  obj : &@topology.AnyShape,
) -> Unit raise {
  self.add(obj, mode=Intersect)
}

///|
/// Run `body` with objects going to each of `places` (build123d
/// `with Locations(...)`, `with GridLocations(...)`, ...).
pub fn[L : Places] BuildPart::locate(
  self : BuildPart,
  places : L,
  body : () -> Unit raise,
) -> Unit raise {
  self.core.locate(places, body)
}

///|
/// Build a sketch and place its faces at each of `on` (by default the
/// current locations) as pending faces (build123d `with BuildSketch()`
/// inside a BuildPart).
pub fn BuildPart::sketch(
  self : BuildPart,
  body : (BuildSketch) -> Unit raise,
  on? : Array[@geometry.Plane],
  mode? : @enums.Mode = Add,
) -> Sketch raise {
  let s = BuildSketch::BuildSketch(body)
  let locations = match on {
    Some(planes) => planes_locations(planes)
    None => self.core.locations
  }
  let placed = []
  for loc in locations {
    placed.append(faces(s.core.obj.as_shape().moved(loc), All))
  }
  self.take(placed.map(f => @topology.Shape::Face(f)), mode)
  { base: @topology.Compound::new(anys(placed)) }
}

///|
/// Build lines and keep their edges as pending edges, placed at each
/// current location (build123d `with BuildLine()` inside a BuildPart).
pub fn BuildPart::line(
  self : BuildPart,
  body : (BuildLine) -> Unit raise,
  mode? : @enums.Mode = Add,
) -> Curve raise {
  let l = BuildLine::BuildLine(body)
  let placed = []
  for loc in self.core.locations {
    placed.append(edges(l.core.obj.as_shape().moved(loc), All))
  }
  self.take(placed.map(e => @topology.Shape::Edge(e)), mode)
  { base: @topology.Compound::new(anys(placed)) }
}

///|
/// The part's vertices: all of them, or those the last operation changed.
pub fn BuildPart::vertices(
  self : BuildPart,
  select? : @enums.Select = All,
) -> @topology.ShapeList[@topology.Vertex] raise {
  self.core.select(select, verts)
}

///|
pub fn BuildPart::edges(
  self : BuildPart,
  select? : @enums.Select = All,
) -> @topology.ShapeList[@topology.Edge] raise {
  self.core.select(select, edges)
}

///|
pub fn BuildPart::wires(
  self : BuildPart,
  select? : @enums.Select = All,
) -> @topology.ShapeList[@topology.Wire] raise {
  self.core.select(select, wires)
}

///|
pub fn BuildPart::faces(
  self : BuildPart,
  select? : @enums.Select = All,
) -> @topology.ShapeList[@topology.Face] raise {
  self.core.select(select, faces)
}

///|
pub fn BuildPart::solids(
  self : BuildPart,
  select? : @enums.Select = All,
) -> @topology.ShapeList[@topology.Solid] raise {
  self.core.select(select, solids)
}

///|
fn BuildPart::faces_or_pending(
  self : BuildPart,
  given : &@topology.AnyShape?,
  what : String,
) -> Array[@topology.Face] raise {
  match given {
    Some(g) => faces_of([g])
    None => {
      if self.pending_faces.is_empty() {
        raise @geometry.ValueError("A face or sketch must be provided to \{what}")
      }
      let faces = self.pending_faces.copy()
      self.pending_faces.clear()
      faces
    }
  }
}

///|
/// Extrude `to_extrude`, or the pending faces, into the part.
pub fn BuildPart::extrude(
  self : BuildPart,
  to_extrude? : &@topology.AnyShape,
  amount? : Double,
  dir? : @geometry.Vector,
  until? : @enums.Until,
  target? : &@topology.AnyShape,
  both? : Bool = false,
  taper? : Double = 0.0,
  mode? : @enums.Mode = Add,
) -> Part raise {
  let faces = self.faces_or_pending(to_extrude, "extrude")
  let target : &@topology.AnyShape = match target {
    Some(t) => t
    None => self.core.obj
  }
  let solids = extrude_faces(faces, amount?, dir?, until?, target~, both~, taper~)
  self.take(solids.map(s => @topology.Shape::Solid(s)), mode)
  Part::from_shape(@topology.Compound::new(anys(solids)).as_shape())
}

///|
/// Revolve `profiles`, or the pending faces, into the part.
pub fn BuildPart::revolve(
  self : BuildPart,
  profiles? : &@topology.AnyShape,
  axis? : @geometry.Axis = @geometry.Axis::z(),
  revolution_arc? : Double = 360.0,
  mode? : @enums.Mode = Add,
) -> Part raise {
  let faces = self.faces_or_pending(profiles, "revolve")
  let solids = revolve_faces(faces, axis~, revolution_arc~)
  self.take(solids.map(s => @topology.Shape::Solid(s)), mode)
  Part::from_shape(@topology.Compound::new(anys(solids)).as_shape())
}

///|
/// Loft through `sections`, or the pending faces, into the part.
pub fn BuildPart::loft(
  self : BuildPart,
  sections? : Array[&@topology.AnyShape],
  ruled? : Bool = false,
  mode? : @enums.Mode = Add,
) -> Part raise {
  let sections = match sections {
    Some(s) => s
    None => {
      let s = anys(self.pending_faces)
      self.pending_faces.clear()
      s
    }
  }
  let solid = loft_sections(sections, ruled~)
  self.take([Solid(solid)], mode)
  Part::from_shape(solid.as_shape())
}

///|
/// Sweep `sections` (or the pending faces) along `path` (or the pending
/// edges) into the part.
pub fn BuildPart::sweep(
  self : BuildPart,
  sections? : Array[&@topology.AnyShape],
  path? : &@topology.AnyShape,
  multisection? : Bool = false,
  transition? : @enums.Transition = Transformed,
  frame? : @enums.SweepFrame = Corrected,
  normal? : @geometry.Vector,
  binormal? : @geometry.Vector,
  mode? : @enums.Mode = Add,
) -> Part raise {
  let path : &@topology.AnyShape = match path {
    Some(p) => p
    None => {
      if self.pending_edges.is_empty() {
        raise @geometry.ValueError("path must be provided")
      }
      let w = @topology.Wire::new(self.pending_edges.copy())
      self.pending_edges.clear()
      w
    }
  }
  let sections = match sections {
    Some(s) => s
    None => {
      if self.pending_faces.is_empty() {
        raise @geometry.ValueError("No sections provided")
      }
      let s = anys(self.pending_faces)
      self.pending_faces.clear()
      s
    }
  }
  let made = sweep(
    sections,
    path,
    multisection~,
    transition~,
    frame~,
    normal?,
    binormal?,
  )
  let shape = match made {
    Part3(p) => p.as_shape()
    Sketch2(s) => s.as_shape()
    Curve1(c) => c.as_shape()
  }
  self.take([shape], mode)
  Part::from_shape(shape)
}

///|
/// Thicken `to_thicken`, or the pending faces, into the part.
pub fn BuildPart::thicken(
  self : BuildPart,
  amount : Double,
  to_thicken? : &@topology.AnyShape,
  normal_override? : @geometry.Vector,
  both? : Bool = false,
  mode? : @enums.Mode = Add,
) -> Part raise {
  let faces = self.faces_or_pending(to_thicken, "thicken")
  let solids = thicken_faces(faces, amount, normal_override?, both~)
  self.take(solids.map(s => @topology.Shape::Solid(s)), mode)
  Part::from_shape(@topology.Compound::new(anys(solids)).as_shape())
}

///|
/// Round the part's `edges` to `radius`.
pub fn BuildPart::fillet(
  self : BuildPart,
  edges : Array[@topology.Edge],
  radius : Double,
) -> Part raise {
  let made = self.part().fillet(radius, edges)
  self.take([made.as_shape()], Replace)
  made
}

///|
/// Chamfer the part's `edges` by `length` (and `length2`, or at `angle`
/// degrees).
pub fn BuildPart::chamfer(
  self : BuildPart,
  edges : Array[@topology.Edge],
  length : Double,
  length2? : Double,
  angle? : Double,
  reference? : @topology.Face,
) -> Part raise {
  let length2 = chamfer_length2(length, length2, angle)
  let made = self.part().chamfer(length, edges, length2~, face?=reference)
  self.take([made.as_shape()], Replace)
  made
}

///|
/// Mirror `objects` (by default the part) about `about`, adding the copy.
pub fn BuildPart::mirror(
  self : BuildPart,
  objects? : Array[&@topology.AnyShape],
  about? : @geometry.Plane = @geometry.Plane::xz(),
  mode? : @enums.Mode = Add,
) -> Part raise {
  let objects = match objects {
    Some(o) => o
    None => [self.core.obj]
  }
  let made = mirror(objects, about~).part()
  self.take([made.as_shape()], mode)
  made
}

///|
/// Offset the part (or `objects`), replacing it; `openings` hollow it.
pub fn BuildPart::offset(
  self : BuildPart,
  amount : Double,
  objects? : Array[&@topology.AnyShape],
  openings? : Array[@topology.Face] = [],
  kind? : @enums.Kind = Arc,
  mode? : @enums.Mode = Replace,
) -> Part raise {
  let objects = match objects {
    Some(o) => o
    None => [self.core.obj]
  }
  let made = offset(objects, amount, openings~, kind~).part()
  self.take([made.as_shape()], mode)
  made
}

///|
/// Keep the `keep` side of the part split by `bisect_by`.
pub fn BuildPart::split(
  self : BuildPart,
  bisect_by? : @topology.SplitTool = ByPlane(@geometry.Plane::xz()),
  keep? : @enums.Keep = Top,
  mode? : @enums.Mode = Replace,
) -> Part raise {
  let made = split([self.core.obj], bisect_by~, keep~).part()
  self.take([made.as_shape()], mode)
  made
}

///|
/// Sections of the part on `section_by`; they become pending faces.
pub fn BuildPart::section(
  self : BuildPart,
  section_by? : Array[@geometry.Plane] = [@geometry.Plane::xy()],
  height? : Double = 0.0,
) -> Sketch raise {
  let made = section(self.core.obj, section_by~, height~)
  self.pending_faces.append(made.faces().to_array())
  made
}

// ---------------------------------------------------------------------------
// BuildSketch

///|
/// Builds a Sketch on the XY plane, placed on its workplanes when done
/// (build123d `BuildSketch`).
pub struct BuildSketch {
  priv core : Core
  priv workplanes : Array[@geometry.Plane]
  priv pending_edges : Array[@topology.Edge]
}

///|
/// Run `body` on a new sketch builder.
pub fn BuildSketch::BuildSketch(
  body : (BuildSketch) -> Unit raise,
  workplanes? : Array[@geometry.Plane] = [@geometry.Plane::xy()],
) -> BuildSketch raise {
  let s = {
    core: Core::new(2, [@geometry.Location::new()]),
    workplanes,
    pending_edges: [],
  }
  body(s)
  s.core.publish_material()
  s
}

///|
/// The sketch, placed on each workplane.
pub fn BuildSketch::sketch(self : BuildSketch) -> Sketch raise {
  let placed = []
  for loc in planes_locations(self.workplanes) {
    placed.append(faces(self.core.obj.as_shape().moved(loc), All))
  }
  { base: @topology.Compound::new(anys(placed)) }
}

///|
/// The sketch on the XY plane.
pub fn BuildSketch::sketch_local(self : BuildSketch) -> Sketch {
  { base: self.core.obj }
}

///|
pub fn BuildSketch::pending_edges(self : BuildSketch) -> Array[@topology.Edge] {
  self.pending_edges
}

///|
fn BuildSketch::take(
  self : BuildSketch,
  made : Array[@topology.Shape],
  mode : @enums.Mode,
) -> Unit raise {
  let (_, edges) = self.core.combine(made, mode)
  self.pending_edges.append(edges)
}

///|
/// Add `obj` at each current location, combined by `mode`.
pub fn BuildSketch::add(
  self : BuildSketch,
  obj : &@topology.AnyShape,
  mode? : @enums.Mode = Add,
) -> Unit raise {
  self.take(self.core.place(obj), mode)
}

///|
pub fn BuildSketch::sub(self : BuildSketch, obj : &@topology.AnyShape) -> Unit raise {
  self.add(obj, mode=Subtract)
}

///|
pub fn BuildSketch::intersect(
  self : BuildSketch,
  obj : &@topology.AnyShape,
) -> Unit raise {
  self.add(obj, mode=Intersect)
}

///|
/// Run `body` with objects going to each of `places`.
pub fn[L : Places] BuildSketch::locate(
  self : BuildSketch,
  places : L,
  body : () -> Unit raise,
) -> Unit raise {
  self.core.locate(places, body)
}

///|
/// Build lines whose edges become pending edges, e.g. for `make_face`.
pub fn BuildSketch::line(
  self : BuildSketch,
  body : (BuildLine) -> Unit raise,
) -> Curve raise {
  let l = BuildLine::BuildLine(body)
  let placed = []
  for loc in self.core.locations {
    placed.append(edges(l.core.obj.as_shape().moved(loc), All))
  }
  self.pending_edges.append(placed)
  { base: @topology.Compound::new(anys(placed)) }
}

///|
/// A face from the pending edges (or `edges`), added to the sketch
/// (build123d `make_face`).
pub fn BuildSketch::make_face(
  self : BuildSketch,
  edges? : Array[@topology.Edge],
  mode? : @enums.Mode = Add,
) -> Sketch raise {
  let edges = match edges {
    Some(e) => e
    None => {
      let e = self.pending_edges.copy()
      self.pending_edges.clear()
      e
    }
  }
  let made = make_face(edges)
  self.take([made.as_shape()], mode)
  made
}

///|
pub fn BuildSketch::vertices(
  self : BuildSketch,
  select? : @enums.Select = All,
) -> @topology.ShapeList[@topology.Vertex] raise {
  self.core.select(select, verts)
}

///|
pub fn BuildSketch::edges(
  self : BuildSketch,
  select? : @enums.Select = All,
) -> @topology.ShapeList[@topology.Edge] raise {
  self.core.select(select, edges)
}

///|
pub fn BuildSketch::wires(
  self : BuildSketch,
  select? : @enums.Select = All,
) -> @topology.ShapeList[@topology.Wire] raise {
  self.core.select(select, wires)
}

///|
pub fn BuildSketch::faces(
  self : BuildSketch,
  select? : @enums.Select = All,
) -> @topology.ShapeList[@topology.Face] raise {
  self.core.select(select, faces)
}

///|
/// Round the sketch's `vertices` to `radius`.
pub fn BuildSketch::fillet(
  self : BuildSketch,
  vertices : Array[@topology.Vertex],
  radius : Double,
) -> Sketch raise {
  let made = fillet_vertices(self.core.obj, radius, vertices)
  self.take([made.as_shape()], Replace)
  made
}

///|
/// Chamfer the sketch's `vertices`.
pub fn BuildSketch::chamfer(
  self : BuildSketch,
  vertices : Array[@topology.Vertex],
  length : Double,
  length2? : Double,
  angle? : Double,
) -> Sketch raise {
  let made = chamfer_vertices(self.core.obj, length, vertices, length2?, angle?)
  self.take([made.as_shape()], Replace)
  made
}

///|
/// Offset the sketch in its plane, replacing it.
pub fn BuildSketch::offset(
  self : BuildSketch,
  amount : Double,
  kind? : @enums.Kind = Arc,
  mode? : @enums.Mode = Replace,
) -> Sketch raise {
  let made = offset([self.core.obj], amount, kind~).sketch()
  self.take([made.as_shape()], mode)
  made
}

///|
/// Mirror the sketch (or `objects`) about `about`, adding the copy.
pub fn BuildSketch::mirror(
  self : BuildSketch,
  objects? : Array[&@topology.AnyShape],
  about? : @geometry.Plane = @geometry.Plane::yz(),
  mode? : @enums.Mode = Add,
) -> Sketch raise {
  let objects = match objects {
    Some(o) => o
    None => [self.core.obj]
  }
  let made = mirror(objects, about~).sketch()
  self.take([made.as_shape()], mode)
  made
}

// ---------------------------------------------------------------------------
// BuildLine

///|
/// Builds a Curve (build123d `BuildLine`).
pub struct BuildLine {
  priv core : Core
  priv workplane : @geometry.Plane
}

///|
/// Run `body` on a new line builder; the lines are drawn on `workplane`.
pub fn BuildLine::BuildLine(
  body : (BuildLine) -> Unit raise,
  workplane? : @geometry.Plane = @geometry.Plane::xy(),
) -> BuildLine raise {
  let l = {
    core: Core::new(1, [@geometry.Location::from_plane(workplane)]),
    workplane,
  }
  body(l)
  l.core.publish_material()
  l
}

///|
/// The curve built.
pub fn BuildLine::line(self : BuildLine) -> Curve {
  { base: self.core.obj }
}

///|
/// The workplane the lines are drawn on.
pub fn BuildLine::workplane(self : BuildLine) -> @geometry.Plane {
  self.workplane
}

///|
/// Add `obj` at each current location.
pub fn BuildLine::add(
  self : BuildLine,
  obj : &@topology.AnyShape,
  mode? : @enums.Mode = Add,
) -> Unit raise {
  ignore(self.core.combine(self.core.place(obj), mode))
}

///|
/// Run `body` with objects going to each of `places`.
pub fn[L : Places] BuildLine::locate(
  self : BuildLine,
  places : L,
  body : () -> Unit raise,
) -> Unit raise {
  self.core.locate(places, body)
}

///|
pub fn BuildLine::vertices(
  self : BuildLine,
  select? : @enums.Select = All,
) -> @topology.ShapeList[@topology.Vertex] raise {
  self.core.select(select, verts)
}

///|
pub fn BuildLine::edges(
  self : BuildLine,
  select? : @enums.Select = All,
) -> @topology.ShapeList[@topology.Edge] raise {
  self.core.select(select, edges)
}

///|
/// Mirror the lines (or `objects`) about `about`, adding the copy.
pub fn BuildLine::mirror(
  self : BuildLine,
  objects? : Array[&@topology.AnyShape],
  about? : @geometry.Plane = @geometry.Plane::yz(),
) -> Curve raise {
  let objects = match objects {
    Some(o) => o
    None => [self.core.obj]
  }
  let made = mirror(objects, about~).curve()
  ignore(self.core.combine([made.as_shape()], Add))
  made
}
