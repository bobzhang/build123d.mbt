// bd_materials/processes.py: manufacturing processes, how a part was
// produced and the surface that leaves.
//
// A Process is the intrinsic route; the verb functions (`fdm(rotation=90)`,
// `sls()`) bind the per-part texture geometry to it and return an
// AppliedProcess, the same shape finishes use for Finish / AppliedFinish.
// `process` and `finish` are mutually exclusive on a material.

///|
/// The printed layer pitch the bundled FDM wall map is authored at (mm).
pub let authored_layer_height_mm : Double = 0.2

///|
/// The extrusion width the bundled FDM skin map is authored at (mm).
pub let authored_line_width_mm : Double = 0.4

///|
/// The infill direction the skin map is authored at (degrees).
pub let authored_skin_rotation : Double = 45.0

///|
/// How a part is produced: the intrinsic route.
#derive(Eq, Debug)
pub(all) enum Process {
  FDM
  SLS
  MJF
  /// metal powder-bed / additive
  SLM
  /// SLA / DLP resin
  VAT
  MOLDED
  MACHINED
  CAST
  WROUGHT
}

///|
/// The member name ("FDM").
pub fn Process::name(self : Process) -> String {
  match self {
    FDM => "FDM"
    SLS => "SLS"
    MJF => "MJF"
    SLM => "SLM"
    VAT => "VAT"
    MOLDED => "MOLDED"
    MACHINED => "MACHINED"
    CAST => "CAST"
    WROUGHT => "WROUGHT"
  }
}

///|
/// The member value ("fdm").
pub fn Process::value(self : Process) -> String {
  self.name().to_lower()
}

///|
pub impl Show for Process with fn output(self, logger) {
  logger.write_string("<Process.\{self.name()}: '\{self.value()}'>")
}

///|
/// A process plus the per-part geometry of the surface it leaves.
#derive(Eq, Debug)
pub(all) struct AppliedProcess {
  process : Process
  /// texture UV scale (u, v); 1 = as-authored
  scale : (Double, Double)
  /// texture rotation in degrees (counterclockwise)
  rotation : Double
  /// FDM: the pitch of the extrusion lines this face shows, in mm (the
  /// layer height on a wall, the infill line width on a skin)
  pitch_mm : Double?
  /// FDM: the solid top/bottom surface rather than the wall
  skin : Bool
  /// mm one UV unit spans on this face; 1 = already metric
  mm_per_uv : Double
}

///|
/// `AppliedProcess(process)` with that route's defaults.
#alias(new, pending_deprecated="Use `AppliedProcess(...)` instead")
pub fn AppliedProcess::AppliedProcess(
  process : Process,
  scale~ : (Double, Double) = (1.0, 1.0),
  rotation~ : Double = 0.0,
  pitch_mm? : Double,
  skin~ : Bool = false,
  mm_per_uv~ : Double = 1.0,
) -> AppliedProcess {
  { process, scale, rotation, pitch_mm, skin, mm_per_uv, }
}

///|
/// Python's dataclass repr (also its str).
pub fn AppliedProcess::repr(self : AppliedProcess) -> String {
  let pitch = match self.pitch_mm {
    Some(p) => py_repr(p)
    None => "None"
  }
  let skin = if self.skin { "True" } else { "False" }
  "AppliedProcess(process=\{self.process}, scale=\{py_tuple([self.scale.0, self.scale.1])}, rotation=\{py_repr(self.rotation)}, pitch_mm=\{pitch}, skin=\{skin}, mm_per_uv=\{py_repr(self.mm_per_uv)})"
}

///|
pub impl Show for AppliedProcess with fn output(self, logger) {
  logger.write_string(self.repr())
}

///|
/// Anything accepted as `process=`: an AppliedProcess, or a bare Process
/// (Python's deprecated spelling: it reads as that route's defaults).
pub(open) trait IntoProcess {
  fn to_applied_process(Self) -> AppliedProcess
}

///|
pub impl IntoProcess for AppliedProcess with fn to_applied_process(self) {
  self
}

///|
pub impl IntoProcess for Process with fn to_applied_process(self) {
  AppliedProcess::new(self)
}

///|
fn into_process(p : &IntoProcess?) -> AppliedProcess? {
  match p {
    Some(p) => Some(p.to_applied_process())
    None => None
  }
}

// --- additive: the routes that leave an as-built relief ----------------------

///|
/// Fused-deposition (filament) printing: extruded layer lines.
/// `layer_height_mm` is the printed layer pitch (the map is authored at 0.2
/// and rendered millimetre-true); `rotation` lays the lines parallel to the
/// base plate; `mm_per_uv` is how many mm one UV unit spans on the face
/// (pass a sphere's radius, whose latitude parameter is an angle).
pub fn fdm(
  layer_height_mm~ : Double = authored_layer_height_mm,
  rotation~ : Double = 0.0,
  mm_per_uv~ : Double = 1.0,
) -> AppliedProcess {
  AppliedProcess::new(FDM, rotation~, pitch_mm=layer_height_mm, mm_per_uv~)
}

///|
/// Fused-deposition printing, the solid top/bottom surface (the skin):
/// side-by-side infill beads. Its pitch is the extrusion width
/// (`line_width_mm`, authored at 0.4); `rotation` is the infill direction
/// (authored at 45; -45 for the bottom face).
pub fn fdm_skin(
  line_width_mm~ : Double = authored_line_width_mm,
  rotation~ : Double = authored_skin_rotation,
) -> AppliedProcess {
  AppliedProcess::new(FDM, rotation~, pitch_mm=line_width_mm, skin=true)
}

///|
/// Selective laser sintering: a matte sintered-powder surface (isotropic,
/// `scale` only).
pub fn sls(scale~ : (Double, Double) = (1.0, 1.0)) -> AppliedProcess {
  AppliedProcess::new(SLS, scale~)
}

///|
/// Multi Jet Fusion: a matte fused-powder surface.
pub fn mjf(scale~ : (Double, Double) = (1.0, 1.0)) -> AppliedProcess {
  AppliedProcess::new(MJF, scale~)
}

///|
/// Selective laser melting: metal powder bed, a matte as-built surface.
pub fn slm(scale~ : (Double, Double) = (1.0, 1.0)) -> AppliedProcess {
  AppliedProcess::new(SLM, scale~)
}

// --- routes with no as-made relief -------------------------------------------

///|
/// Vat photopolymerization (SLA / DLP): a smooth as-printed resin surface.
pub fn vat() -> AppliedProcess {
  AppliedProcess::new(VAT)
}

///|
/// Injection / compression molding: takes the tool's smooth surface.
pub fn molded() -> AppliedProcess {
  AppliedProcess::new(MOLDED)
}

///|
/// Machined from stock: a smooth as-cut surface.
pub fn machined() -> AppliedProcess {
  AppliedProcess::new(MACHINED)
}

///|
/// Cast: a smooth as-cast surface.
pub fn cast() -> AppliedProcess {
  AppliedProcess::new(CAST)
}

///|
/// Wrought / formed stock: a smooth mill surface.
pub fn wrought() -> AppliedProcess {
  AppliedProcess::new(WROUGHT)
}
