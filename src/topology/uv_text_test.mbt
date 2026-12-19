// build123d's project_faces cases with text (test_projection.py), skipped
// before text was ported. They use the default font, Arial.

///|
fn sphere_arch() -> (@topology.Solid, @topology.Edge) raise {
  let sphere = @topology.Solid::make_sphere(50)
  let cutter = @topology.Solid::make_cylinder(
    80,
    100,
    plane=@geometry.Plane::new(
      origin=@geometry.Vector::new(-50, 0, -70),
      z_dir=@geometry.Vector::new(1, 0, 0),
    ),
  )
  let arch = sphere.sub([cutter]).edges().sort_by(@geometry.Axis::z())[0]
  (sphere, arch)
}

///|
test "project_faces: text onto a sphere" {
  let (sphere, arch) = sphere_arch()
  let text = @topology.Compound::make_text("dog", 14)
  // start a little in, so no character spans the sphere's edge
  let projected = sphere.project_faces(
    text.faces().to_array(),
    arch,
    start=0.01,
  )
  let shapes = @topology.Compound::new(
    projected.to_array().map(s => s.as_any()),
  )
  assert_eq(shapes.solids().length(), 0)
  assert_eq(shapes.faces().length(), 3)
}

///|
test "project_faces: free vertices from sewing are ignored" {
  let (sphere, arch) = sphere_arch()
  let text = @topology.Compound::make_text("'t", 15, align=(Min, Center))
  let flat = text.faces().to_array()
  let projected = sphere.project_faces(flat, arch).to_array()
  // one region per glyph
  assert_eq(projected.length(), 2)
  for i, curved in projected {
    assert_true((curved.area() / flat[i].area() - 1.0).abs() < 0.05)
  }
}
