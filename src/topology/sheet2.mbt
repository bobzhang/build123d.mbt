// The parameter-space half of build123d's uv_write.py that sheet metal's
// miter and reliefs use (shim/sheet2_shim.cpp): `Face.uv_face` and a
// `UVFrame` with an affine map, which lays a planar shape out in a face's
// (u, v) parameters (`lift`) and writes it onto the face's surface
// (`write_face`). Affine maps are exact for planes and cylinders, the faces
// of a sheet.
//
// Not ported: `UVFrame.at` and the cone, sphere and geodesic maps,
// `write_edge`, `write_wire`, `punch`, and writing a shape that spans a whole
// turn of a periodic surface.

///|
/// The face's boundary laid out on its own parameter plane: a planar face on
/// Plane.XY whose x is the surface's u and y its v (build123d
/// `Face.uv_face`).
pub fn Face::uv_face(self : Face) -> Face raise {
  needs_geometry(self, "surface")
  typed(raw_sheet2_uv_face(self.data.raw), Face, "uv face")
}

///|
/// A flat coordinate system laid onto a face through an affine map from flat
/// (x, y) to the face's (u, v) (build123d `UVFrame` with a `Matrix`
/// mapping): u = a x + b y + u0, v = c x + d y + v0.
pub struct UVFrame {
  face : Face
  a : Double
  b : Double
  u0 : Double
  c : Double
  d : Double
  v0 : Double
}

///|
/// The frame of `face` with the map u = a x + b y + u0, v = c x + d y + v0.
pub fn UVFrame::new(
  face : Face,
  a : Double,
  b : Double,
  u0 : Double,
  c : Double,
  d : Double,
  v0 : Double,
) -> UVFrame {
  { face, a, b, u0, c, d, v0 }
}

///|
/// The identity frame of a face: flat (x, y) is (u, v).
pub fn UVFrame::identity(face : Face) -> UVFrame {
  UVFrame::new(face, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0)
}

///|
fn UVFrame::map(self : UVFrame) -> FixedArray[Double] {
  [self.a, self.b, self.u0, self.c, self.d, self.v0]
}

///|
/// The parameters a flat point lands on, as a point of the uv plane.
pub fn UVFrame::to_uv(self : UVFrame, x : Double, y : Double) -> @geometry.Vector {
  @geometry.Vector::new(
    self.a * x + self.b * y + self.u0,
    self.c * x + self.d * y + self.v0,
    0.0,
  )
}

///|
/// A planar face on Plane.XY laid out where it lands in the face's
/// parameters, as a planar face on Plane.XY with x as u and y as v.
pub fn UVFrame::lift(self : UVFrame, planar : Face) -> Face raise {
  typed(raw_sheet2_lift(planar.data.raw, self.map()), Face, "lifted face")
}

///|
/// A planar face on Plane.XY written onto the frame's face, holes included:
/// on the face's own surface, with its orientation and placement. The shape
/// must span less than a whole turn of a periodic surface.
pub fn UVFrame::write_face(self : UVFrame, planar : Face) -> Face raise {
  typed(
    raw_sheet2_write_face(self.face.data.raw, planar.data.raw, self.map()),
    Face,
    "written face",
  )
}

///|
/// The face's parameter range: u min, u max, v min, v max (build123d
/// `Face._uv_bounds`, BRepTools::UVBounds).
pub fn Face::uv_extent(self : Face) -> (Double, Double, Double, Double) raise {
  needs_geometry(self, "surface")
  self.uv_bounds()
}
