// The parameter-space half of build123d's uv_write.py that sheet metal's
// miter and reliefs use: `Face.uv_face` and `UVFrame` are those of
// uv_write.mbt (the general port, any surface and whole turns); here are
// only the affine shorthands sheet metal builds its frames with. Affine
// maps are exact for planes and cylinders, the faces of a sheet.

///|
/// The frame of `face` with the affine map u = a x + b y + u0,
/// v = c x + d y + v0 (build123d `UVFrame(face, Matrix(...))`).
pub fn UVFrame::affine(
  face : Face,
  a : Double,
  b : Double,
  u0 : Double,
  c : Double,
  d : Double,
  v0 : Double,
) -> UVFrame raise {
  UVFrame::new(
    face,
    Affine(
      @geometry.Matrix::from_rows([
        [a, b, 0.0, u0],
        [c, d, 0.0, v0],
        [0.0, 0.0, 1.0, 0.0],
      ]),
    ),
  )
}

///|
/// The identity frame of a face: flat (x, y) is (u, v) (build123d
/// `UVFrame(face, Matrix())`).
pub fn UVFrame::identity(face : Face) -> UVFrame raise {
  UVFrame::affine(face, 1.0, 0.0, 0.0, 0.0, 1.0, 0.0)
}

///|
/// The face's parameter range: u min, u max, v min, v max (build123d
/// `Face._uv_bounds`, BRepTools::UVBounds).
pub fn Face::uv_extent(self : Face) -> (Double, Double, Double, Double) raise {
  needs_geometry(self, "surface")
  self.uv_bounds()
}
