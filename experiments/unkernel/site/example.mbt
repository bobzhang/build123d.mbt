fn model() -> Unit raise {
  let plate = @topology.Solid::make_box(60.0, 40.0, 10.0)
  let hole = @topology.Solid::make_cylinder(5.0, 14.0)
    .translate(@geometry.Vector::new(30.0, 20.0, -2.0))
  let part = plate.sub([hole]).to_solid().unwrap()
  println("volume=\{part.volume()}")
  println("valid=\{part.is_valid()}")
  @topology.export_stl(part, "part.stl", tolerance=0.05)
}

fn main {
  model() catch { e => println("error=\{e}") }
}
