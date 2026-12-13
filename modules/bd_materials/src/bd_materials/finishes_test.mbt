// The finish and process verbs (README sections 4 and 5); expected reprs
// from the Python package. Python keeps int scales as given ("(3, 1)"); the
// MoonBit scale is always (Double, Double), so it prints "(3.0, 1.0)".

///|
test "finish groups and tables" {
  assert_eq(@bd_materials.FinishKey::all().length(), 5 + 7 + 8 + 3 + 3)
  assert_eq(@bd_materials.all_finishes().length(), 26)
  assert_eq(
    @bd_materials.chemical_finish(ANODIZED).repr(),
    "Finish(name='Anodized', notes='typical colors: natural, black, gray, gold, rose gold, red, blue, champagne, brown, purple, green, orange')",
  )
}

///|
test "finish verbs" {
  assert_eq(
    @bd_materials.pvd().repr(),
    "AppliedFinish(finish=Finish(name='PVD (Physical Vapor Deposition)', notes='typical colors: gold, rose gold, black, gunmetal, blue'), color='clear', sheen=None, scale=(1.0, 1.0), rotation=0.0)",
  )
  assert_eq(
    @bd_materials.electrophoresis().repr(),
    "AppliedFinish(finish=Finish(name='Electrophoresis', notes=None), color='black', sheen=None, scale=(1.0, 1.0), rotation=0.0)",
  )
  assert_eq(
    @bd_materials.silkscreen().repr(),
    "AppliedFinish(finish=Finish(name='Silkscreen', notes=None), color='black', sheen=None, scale=(1.0, 1.0), rotation=0.0)",
  )
  assert_eq(
    @bd_materials.vacuum_plating("black", sheen=MATTE).repr(),
    "AppliedFinish(finish=Finish(name='Vacuum plating', notes=None), color='black', sheen=<Sheen.MATTE: 2>, scale=(1.0, 1.0), rotation=0.0)",
  )
  assert_eq(
    @bd_materials.zinc_plate().repr(),
    "AppliedFinish(finish=Finish(name='Zinc plating', notes='corrosion protection for ferrous steels; typical colors: clear, blue, yellow, black'), color='clear', sheen=None, scale=(1.0, 1.0), rotation=0.0)",
  )
  let b = @bd_materials.brushed(scale=(3, 1), rotation=90)
  assert_eq(b.scale, (3.0, 1.0))
  assert_eq(b.rotation, 90.0)
  assert_eq(b.finish.name, "Brushed")
}

///|
test "process verbs" {
  assert_eq(
    @bd_materials.fdm_skin().repr(),
    "AppliedProcess(process=<Process.FDM: 'fdm'>, scale=(1.0, 1.0), rotation=45.0, pitch_mm=0.4, skin=True, mm_per_uv=1.0)",
  )
  assert_eq(
    @bd_materials.machined().repr(),
    "AppliedProcess(process=<Process.MACHINED: 'machined'>, scale=(1.0, 1.0), rotation=0.0, pitch_mm=None, skin=False, mm_per_uv=1.0)",
  )
  let s = @bd_materials.sls(scale=(2, 2))
  assert_eq(s.process, SLS)
  assert_eq(s.scale, (2.0, 2.0))
  assert_eq(@bd_materials.fdm().pitch_mm, Some(0.2))
  assert_eq(@bd_materials.authored_skin_rotation, 45.0)
}
