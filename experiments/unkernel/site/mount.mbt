fn model() -> Unit raise {
  let v = @geometry.Vector::new
  let box = @topology.Solid::make_box(60.0, 40.0, 10.0)
    .translate(v(-30, -20, -5))
  let hole = @topology.Solid::make_cylinder(5.0, 20.0)
  let plate = box.sub([
    hole.translate(v(15, 0, -10)),
    hole.translate(v(-15, 0, -10)),
  ]).to_solid().unwrap()
  let top = plate.edges()
    .group_by(axis=@geometry.Axis::z())[-1]
  let base = plate.fillet(1.5, top.to_array())
  let boss = @topology.Solid::make_cylinder(8.0, 10.0)
    .translate(v(0, 0, 5))
  let part = base.add([boss])
  println("volume=\{part.volume()}")
  println("valid=\{part.is_valid()}")
  @topology.export_stl(part, "part.stl", tolerance=0.01)
}

fn main {
  model() catch { e => println("error=\{e}") }
}
