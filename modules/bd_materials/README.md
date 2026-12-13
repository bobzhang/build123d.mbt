# bd_materials

A MoonBit port of [bd_materials](https://github.com/build123d/bd_materials),
the material library for [build123d](https://github.com/gumyr/build123d):
95 engineering grades (metals, plastics, resins, glass, wood, paper,
textiles) with typical-value property ranges, finishes, manufacturing
processes, and the PBR looks used to render them.

It is pure MoonBit (no dependencies), and is used by
[build123d.mbt](https://github.com/bobzhang/build123d.mbt) for
`set_material`, `mass` and the materials written into glTF exports.

```moonbit
let alu = @bd_materials.aluminum(grade=G7075_T6)
println(alu.name())          // "Alu_G7075_T6"
let look = alu.pbr()         // colour, metalness, roughness, ...
let pla = @bd_materials.resolve("pla")  // by name, with "did you mean" errors
```

- Families and grades: `aluminum`, `stainless`, `mild_steel`, `pla`, `abs_`, ... and the
  `<x>_materials()` tables; `material_names()` lists every name.
- Look-up by name: `resolve`, `factory`, `canonical_name`.
- Finishes and processes: the finish groups and process verbs of the Python
  package, combined into a `FinishedMaterial`.

The catalogue tables are generated from the Python package's sources by
`tools/gen_catalog.mbtx`, so the values are exactly bd_materials' values.

License: Apache-2.0, like the Python package.
