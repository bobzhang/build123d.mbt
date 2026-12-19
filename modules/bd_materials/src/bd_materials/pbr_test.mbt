// Ported from bd_materials tests/test_catalog.py (the PBR resolution
// tests). The expected values were produced by running bd_materials'
// pbr.py against threejs_materials' bundled factories.

///|
struct Look {
  name : String
  color : Array[Double]?
  metalness : Double?
  roughness : Double?
  transmission : Double?
  thickness : Double?
  repeat : (Double, Double)?
  rotation : Double?
  normalize_uvs : Bool
  tint : (Double, Double, Double, Double)?
}

///|
fn near(a : Double, b : Double) -> Bool {
  (a - b).abs() <= 1.0e-6
}

///|
fn near_opt(a : Double?, b : Double?) -> Bool {
  match (a, b) {
    (None, None) => true
    (Some(x), Some(y)) => near(x, y)
    _ => false
  }
}

///|
fn check_look(
  key : String,
  fm : @bd_materials.FinishedMaterial,
  e : Look,
) -> Unit raise {
  let p = fm.pbr()
  let v = p.values
  let ctx = "\{key}: "
  assert_eq(ctx + p.name, ctx + e.name)
  match (v.color, e.color) {
    (None, None) => ()
    (Some(c), Some(x)) => {
      assert_eq(c.length(), 3)
      for i in 0..<3 {
        if !near(c[i], x[i]) {
          fail("\{ctx}color mismatch")
        }
      }
    }
    _ => fail("\{ctx}color mismatch")
  }
  if !near_opt(v.metalness, e.metalness) {
    fail("\{ctx}metalness mismatch")
  }
  if !near_opt(v.roughness, e.roughness) {
    fail("\{ctx}roughness mismatch")
  }
  if !near_opt(v.transmission, e.transmission) {
    fail("\{ctx}transmission mismatch")
  }
  if !near_opt(v.thickness, e.thickness) {
    fail("\{ctx}thickness mismatch")
  }
  match (p.texture_repeat, e.repeat) {
    (None, None) => ()
    (Some((u, w)), Some((x, y))) if near(u, x) && near(w, y) => ()
    _ => fail("\{ctx}texture_repeat mismatch")
  }
  if !near_opt(p.texture_rotation, e.rotation) {
    fail("\{ctx}texture_rotation mismatch")
  }
  assert_eq(
    ctx + p.normalize_uvs.to_string(),
    ctx + e.normalize_uvs.to_string(),
  )
  match e.tint {
    None => ()
    Some((r, g, b, a)) => {
      let (r2, g2, b2, a2) = p.interpolate_color()
      if !(near(r, r2) && near(g, g2) && near(b, b2) && near(a, a2)) {
        fail("\{ctx}interpolate_color mismatch")
      }
    }
  }
}

///|
/// One case per branch in pbr.py's dispatch and per surface handler, plus
/// the process / UV-transform cases of test_catalog.py.
fn pbr_cases() -> Array[(String, @bd_materials.FinishedMaterial)] raise {
  [
    ("alu_bare", @bd_materials.aluminum()),
    (
      "pla_color_fdm",
      @bd_materials.pla(color="red", process=@bd_materials.fdm()),
    ),
    ("pmma_clear_pane", @bd_materials.pmma(color="clear", thickness_mm=3)),
    ("pc_pane", @bd_materials.pc(thickness_mm=4)),
    (
      "pc_translucent",
      @bd_materials.pc(color="white", opacity=0.65, roughness=0.3),
    ),
    ("cfrp", @bd_materials.cfrp()),
    ("boro_pane", @bd_materials.borosilicate(color="green", thickness_mm=5)),
    ("oak", @bd_materials.hardwood()),
    ("paper", @bd_materials.paper()),
    ("cardboard", @bd_materials.cardboard()),
    ("woven_color", @bd_materials.woven(color="blue")),
    ("alu_brushed", @bd_materials.aluminum(finish=@bd_materials.brushed())),
    (
      "alu_bead_blast",
      @bd_materials.aluminum(finish=@bd_materials.bead_blast()),
    ),
    ("steel_slm_rough", @bd_materials.mild_steel(process=@bd_materials.slm())),
    (
      "alu_anodize",
      @bd_materials.aluminum(finish=@bd_materials.anodize("blue")),
    ),
    (
      "steel_black_oxide",
      @bd_materials.mild_steel(finish=@bd_materials.black_oxide()),
    ),
    ("alu_dye", @bd_materials.aluminum(finish=@bd_materials.dye("red"))),
    ("nylon_dye", @bd_materials.nylon(finish=@bd_materials.dye("blue"))),
    ("ss_pvd_clear", @bd_materials.stainless(finish=@bd_materials.pvd())),
    (
      "ss_pvd_gold",
      @bd_materials.stainless(finish=@bd_materials.pvd(color="gold")),
    ),
    ("ss_chrome", @bd_materials.stainless(finish=@bd_materials.chrome())),
    ("brass_gold", @bd_materials.brass(finish=@bd_materials.gold_plate())),
    ("copper_silver", @bd_materials.copper(finish=@bd_materials.silver_plate())),
    ("copper_nickel", @bd_materials.copper(finish=@bd_materials.nickel_plate())),
    ("copper_tin", @bd_materials.copper(finish=@bd_materials.tin_plate())),
    (
      "steel_zinc",
      @bd_materials.mild_steel(finish=@bd_materials.zinc_plate(color="yellow")),
    ),
    (
      "ti_vacuum",
      @bd_materials.titanium(finish=@bd_materials.vacuum_plating("black")),
    ),
    (
      "steel_powder",
      @bd_materials.mild_steel(finish=@bd_materials.powder_coat("red")),
    ),
    (
      "alu_spray_matte",
      @bd_materials.aluminum(
        finish=@bd_materials.spray_paint("green", sheen=MATTE),
      ),
    ),
    (
      "steel_ecoat",
      @bd_materials.mild_steel(finish=@bd_materials.electrophoresis()),
    ),
    (
      "steel_ecoat_white",
      @bd_materials.mild_steel(
        finish=@bd_materials.electrophoresis(color="white"),
      ),
    ),
    (
      "alu_brushed_ecoat",
      @bd_materials.aluminum(finish=[
        @bd_materials.brushed(),
        @bd_materials.electrophoresis(),
      ]),
    ),
    (
      "alu_brushed_anodize",
      @bd_materials.aluminum(finish=[
        @bd_materials.brushed(),
        @bd_materials.anodize("black"),
      ]),
    ),
    ("oak_scaled", @bd_materials.hardwood(grade=OAK, scale=(2, 2), rotation=30)),
    ("woven_scaled", @bd_materials.woven(scale=(2, 2))),
    (
      "alu_brushed_scaled",
      @bd_materials.aluminum(
        finish=@bd_materials.brushed(scale=(3, 1), rotation=90),
      ),
    ),
    ("nylon_sls2", @bd_materials.nylon(process=@bd_materials.sls(scale=(2, 2)))),
    (
      "pla_fdm90",
      @bd_materials.pla(color="red", process=@bd_materials.fdm(rotation=90)),
    ),
    (
      "asa_fdm_01_10",
      @bd_materials.asa(
        process=@bd_materials.fdm(layer_height_mm=0.1, mm_per_uv=10),
      ),
    ),
    (
      "asa_skin",
      @bd_materials.asa(color="red", process=@bd_materials.fdm_skin()),
    ),
    (
      "asa_skin_m45",
      @bd_materials.asa(process=@bd_materials.fdm_skin(rotation=-45)),
    ),
    (
      "asa_skin_06",
      @bd_materials.asa(process=@bd_materials.fdm_skin(line_width_mm=0.6)),
    ),
    ("alu_skin", @bd_materials.aluminum(process=@bd_materials.fdm_skin())),
    ("alu_fdm", @bd_materials.aluminum(process=@bd_materials.fdm())),
    ("nylon_mjf", @bd_materials.nylon(process=@bd_materials.mjf())),
    (
      "pla_molded",
      @bd_materials.pla(color="red", process=@bd_materials.molded()),
    ),
    ("pmma_op035", @bd_materials.pmma(opacity=0.35)),
    ("boro_r03", @bd_materials.borosilicate(roughness=0.3)),
    (
      "oak_brushed4",
      @bd_materials.hardwood(
        scale=(2, 2),
        finish=@bd_materials.brushed(scale=(4, 4)),
      ),
    ),
    ("walnut", @bd_materials.walnut()),
    ("felt", @bd_materials.felt()),
    ("foamboard", @bd_materials.foamboard()),
    ("leather_red", @bd_materials.leather(color="red")),
  ]
}

///|
fn expected_looks() -> Map[String, Look] {
  Map([
    (
      "alu_bare",
      {
        name: "aluminum",
        color: Some([0.962128, 0.965359, 0.96582]),
        metalness: Some(1.0),
        roughness: Some(0.0),
        transmission: None,
        thickness: None,
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: Some((0.9621, 0.9654, 0.9658, 1.0)),
      },
    ),
    (
      "pla_color_fdm",
      {
        name: "plastic_fdm",
        color: Some([1.0, 0.0, 0.0]),
        metalness: Some(0.0),
        roughness: Some(1.0),
        transmission: None,
        thickness: None,
        repeat: Some((0.15625, 0.15625)),
        rotation: None,
        normalize_uvs: false,
        tint: None,
      },
    ),
    (
      "pmma_clear_pane",
      {
        name: "acrylic",
        color: Some([1.0, 1.0, 1.0]),
        metalness: Some(0.0),
        roughness: Some(0.0),
        transmission: Some(1.0),
        thickness: Some(3.0),
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: Some((1.0, 1.0, 1.0, 0.3)),
      },
    ),
    (
      "pc_pane",
      {
        name: "acrylic",
        color: Some([1.0, 1.0, 1.0]),
        metalness: Some(0.0),
        roughness: Some(0.0),
        transmission: Some(1.0),
        thickness: Some(4.0),
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: Some((1.0, 1.0, 1.0, 0.3)),
      },
    ),
    (
      "pc_translucent",
      {
        name: "acrylic",
        color: Some([1.0, 1.0, 1.0]),
        metalness: Some(0.0),
        roughness: Some(0.3),
        transmission: Some(0.35),
        thickness: Some(1.0),
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: Some((1.0, 1.0, 1.0, 0.755)),
      },
    ),
    (
      "cfrp",
      {
        name: "carbon_fiber",
        color: Some([1.0, 1.0, 1.0]),
        metalness: Some(1.0),
        roughness: Some(1.0),
        transmission: None,
        thickness: None,
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: None,
      },
    ),
    (
      "boro_pane",
      {
        name: "glass",
        color: Some([0.0, 0.501961, 0.0]),
        metalness: Some(0.0),
        roughness: Some(0.0),
        transmission: Some(1.0),
        thickness: Some(5.0),
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: Some((0.0, 0.502, 0.0, 0.3)),
      },
    ),
    (
      "oak",
      {
        name: "oak",
        color: Some([1.0, 1.0, 1.0]),
        metalness: Some(0.0),
        roughness: Some(1.0),
        transmission: None,
        thickness: None,
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: None,
      },
    ),
    (
      "paper",
      {
        name: "paper",
        color: Some([1.0, 1.0, 1.0]),
        metalness: Some(0.0),
        roughness: Some(1.0),
        transmission: None,
        thickness: None,
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: None,
      },
    ),
    (
      "cardboard",
      {
        name: "corrugated_cardboard",
        color: Some([1.0, 1.0, 1.0]),
        metalness: Some(0.0),
        roughness: Some(1.0),
        transmission: None,
        thickness: None,
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: None,
      },
    ),
    (
      "woven_color",
      {
        name: "fabric_weave",
        color: Some([0.0, 0.0, 1.0]),
        metalness: Some(0.0),
        roughness: Some(1.0),
        transmission: None,
        thickness: None,
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: None,
      },
    ),
    (
      "alu_brushed",
      {
        name: "aluminum_brushed",
        color: Some([0.962128, 0.965359, 0.96582]),
        metalness: Some(1.0),
        roughness: Some(1.0),
        transmission: None,
        thickness: None,
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: Some((0.9621, 0.9654, 0.9658, 1.0)),
      },
    ),
    (
      "alu_bead_blast",
      {
        name: "aluminum_matte",
        color: Some([0.962128, 0.965359, 0.96582]),
        metalness: Some(1.0),
        roughness: Some(1.0),
        transmission: None,
        thickness: None,
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: Some((0.9621, 0.9654, 0.9658, 1.0)),
      },
    ),
    (
      "steel_slm_rough",
      {
        name: "steel_matte",
        color: Some([0.754781, 0.743855, 0.731391]),
        metalness: Some(1.0),
        roughness: Some(1.0),
        transmission: None,
        thickness: None,
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: Some((0.7548, 0.7439, 0.7314, 1.0)),
      },
    ),
    (
      "alu_anodize",
      {
        name: "aluminum_anodized",
        color: Some([0.0, 0.0, 1.0]),
        metalness: Some(1.0),
        roughness: Some(0.3),
        transmission: None,
        thickness: None,
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: Some((0.0, 0.0, 1.0, 1.0)),
      },
    ),
    (
      "steel_black_oxide",
      {
        name: "metallic_coat_matte",
        color: Some([0.164706, 0.164706, 0.164706]),
        metalness: Some(1.0),
        roughness: Some(0.5),
        transmission: None,
        thickness: None,
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: Some((0.1647, 0.1647, 0.1647, 1.0)),
      },
    ),
    (
      "alu_dye",
      {
        name: "aluminum_anodized",
        color: Some([1.0, 0.0, 0.0]),
        metalness: Some(1.0),
        roughness: Some(0.3),
        transmission: None,
        thickness: None,
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: Some((1.0, 0.0, 0.0, 1.0)),
      },
    ),
    (
      "nylon_dye",
      {
        name: "plastic",
        color: Some([0.0, 0.0, 1.0]),
        metalness: Some(0.0),
        roughness: Some(0.15),
        transmission: None,
        thickness: None,
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: Some((0.0, 0.0, 1.0, 1.0)),
      },
    ),
    (
      "ss_pvd_clear",
      {
        name: "stainless",
        color: Some([0.837305, 0.820409, 0.796552]),
        metalness: Some(1.0),
        roughness: Some(0.0),
        transmission: None,
        thickness: None,
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: Some((0.8373, 0.8204, 0.7966, 1.0)),
      },
    ),
    (
      "ss_pvd_gold",
      {
        name: "metallic_coat_gloss",
        color: Some([1.0, 0.843137, 0.0]),
        metalness: Some(1.0),
        roughness: Some(0.12),
        transmission: None,
        thickness: None,
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: Some((1.0, 0.8431, 0.0, 1.0)),
      },
    ),
    (
      "ss_chrome",
      {
        name: "chrome",
        color: Some([0.828914, 0.846136, 0.854847]),
        metalness: Some(1.0),
        roughness: Some(0.0),
        transmission: None,
        thickness: None,
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: Some((0.8289, 0.8461, 0.8548, 1.0)),
      },
    ),
    (
      "brass_gold",
      {
        name: "gold",
        color: Some([1.0, 0.892678, 0.590001]),
        metalness: Some(1.0),
        roughness: Some(0.0),
        transmission: None,
        thickness: None,
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: Some((1.0, 0.8927, 0.59, 1.0)),
      },
    ),
    (
      "copper_silver",
      {
        name: "silver",
        color: Some([0.996033, 0.993377, 0.988483]),
        metalness: Some(1.0),
        roughness: Some(0.0),
        transmission: None,
        thickness: None,
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: Some((0.996, 0.9934, 0.9885, 1.0)),
      },
    ),
    (
      "copper_nickel",
      {
        name: "nickel",
        color: Some([0.85268, 0.82155, 0.77542]),
        metalness: Some(1.0),
        roughness: Some(0.0),
        transmission: None,
        thickness: None,
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: Some((0.8527, 0.8215, 0.7754, 1.0)),
      },
    ),
    (
      "copper_tin",
      {
        name: "tin_matte",
        color: Some([0.78, 0.8, 0.79]),
        metalness: Some(1.0),
        roughness: Some(1.0),
        transmission: None,
        thickness: None,
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: Some((0.78, 0.8, 0.79, 1.0)),
      },
    ),
    (
      "steel_zinc",
      {
        name: "zinc_matte",
        color: Some([1.0, 1.0, 0.0]),
        metalness: Some(1.0),
        roughness: Some(1.0),
        transmission: None,
        thickness: None,
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: Some((1.0, 1.0, 0.0, 1.0)),
      },
    ),
    (
      "ti_vacuum",
      {
        name: "coat_gloss",
        color: Some([0.0, 0.0, 0.0]),
        metalness: Some(0.0),
        roughness: Some(0.12),
        transmission: None,
        thickness: None,
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: Some((0.0, 0.0, 0.0, 1.0)),
      },
    ),
    (
      "steel_powder",
      {
        name: "coat_gloss",
        color: Some([1.0, 0.0, 0.0]),
        metalness: Some(0.0),
        roughness: Some(0.12),
        transmission: None,
        thickness: None,
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: Some((1.0, 0.0, 0.0, 1.0)),
      },
    ),
    (
      "alu_spray_matte",
      {
        name: "coat_matte",
        color: Some([0.0, 0.501961, 0.0]),
        metalness: Some(0.0),
        roughness: Some(0.5),
        transmission: None,
        thickness: None,
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: Some((0.0, 0.502, 0.0, 1.0)),
      },
    ),
    (
      "steel_ecoat",
      {
        name: "coat_gloss",
        color: Some([0.180392, 0.180392, 0.180392]),
        metalness: Some(0.0),
        roughness: Some(0.4),
        transmission: None,
        thickness: None,
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: Some((0.1804, 0.1804, 0.1804, 1.0)),
      },
    ),
    (
      "steel_ecoat_white",
      {
        name: "coat_gloss",
        color: Some([1.0, 1.0, 1.0]),
        metalness: Some(0.0),
        roughness: Some(0.4),
        transmission: None,
        thickness: None,
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: Some((1.0, 1.0, 1.0, 1.0)),
      },
    ),
    (
      "alu_brushed_ecoat",
      {
        name: "aluminum_brushed",
        color: Some([0.180392, 0.180392, 0.180392]),
        metalness: Some(1.0),
        roughness: Some(0.3),
        transmission: None,
        thickness: None,
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: Some((0.1804, 0.1804, 0.1804, 1.0)),
      },
    ),
    (
      "alu_brushed_anodize",
      {
        name: "aluminum_brushed",
        color: Some([0.0, 0.0, 0.0]),
        metalness: Some(1.0),
        roughness: Some(0.3),
        transmission: None,
        thickness: None,
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: Some((0.0, 0.0, 0.0, 1.0)),
      },
    ),
    (
      "oak_scaled",
      {
        name: "oak",
        color: Some([1.0, 1.0, 1.0]),
        metalness: Some(0.0),
        roughness: Some(1.0),
        transmission: None,
        thickness: None,
        repeat: Some((0.5, 0.5)),
        rotation: Some(30.0),
        normalize_uvs: true,
        tint: None,
      },
    ),
    (
      "woven_scaled",
      {
        name: "fabric_weave",
        color: Some([1.0, 1.0, 1.0]),
        metalness: Some(0.0),
        roughness: Some(1.0),
        transmission: None,
        thickness: None,
        repeat: Some((0.5, 0.5)),
        rotation: None,
        normalize_uvs: true,
        tint: None,
      },
    ),
    (
      "alu_brushed_scaled",
      {
        name: "aluminum_brushed",
        color: Some([0.962128, 0.965359, 0.96582]),
        metalness: Some(1.0),
        roughness: Some(1.0),
        transmission: None,
        thickness: None,
        repeat: Some((0.333333, 1.0)),
        rotation: Some(90.0),
        normalize_uvs: true,
        tint: Some((0.9621, 0.9654, 0.9658, 1.0)),
      },
    ),
    (
      "nylon_sls2",
      {
        name: "plastic_rough",
        color: Some([1.0, 1.0, 1.0]),
        metalness: Some(0.0),
        roughness: Some(1.0),
        transmission: None,
        thickness: None,
        repeat: Some((0.5, 0.5)),
        rotation: None,
        normalize_uvs: true,
        tint: None,
      },
    ),
    (
      "pla_fdm90",
      {
        name: "plastic_fdm",
        color: Some([1.0, 0.0, 0.0]),
        metalness: Some(0.0),
        roughness: Some(1.0),
        transmission: None,
        thickness: None,
        repeat: Some((0.15625, 0.15625)),
        rotation: Some(90.0),
        normalize_uvs: false,
        tint: None,
      },
    ),
    (
      "asa_fdm_01_10",
      {
        name: "plastic_fdm",
        color: Some([1.0, 1.0, 1.0]),
        metalness: Some(0.0),
        roughness: Some(1.0),
        transmission: None,
        thickness: None,
        repeat: Some((3.125, 3.125)),
        rotation: None,
        normalize_uvs: false,
        tint: None,
      },
    ),
    (
      "asa_skin",
      {
        name: "plastic_fdm_skin",
        color: Some([1.0, 0.0, 0.0]),
        metalness: Some(0.0),
        roughness: Some(1.0),
        transmission: None,
        thickness: None,
        repeat: Some((0.15625, 0.15625)),
        rotation: Some(45.0),
        normalize_uvs: false,
        tint: None,
      },
    ),
    (
      "asa_skin_m45",
      {
        name: "plastic_fdm_skin",
        color: Some([1.0, 1.0, 1.0]),
        metalness: Some(0.0),
        roughness: Some(1.0),
        transmission: None,
        thickness: None,
        repeat: Some((0.15625, 0.15625)),
        rotation: Some(-45.0),
        normalize_uvs: false,
        tint: None,
      },
    ),
    (
      "asa_skin_06",
      {
        name: "plastic_fdm_skin",
        color: Some([1.0, 1.0, 1.0]),
        metalness: Some(0.0),
        roughness: Some(1.0),
        transmission: None,
        thickness: None,
        repeat: Some((0.104167, 0.104167)),
        rotation: Some(45.0),
        normalize_uvs: false,
        tint: None,
      },
    ),
    (
      "alu_skin",
      {
        name: "aluminum_matte",
        color: Some([0.962128, 0.965359, 0.96582]),
        metalness: Some(1.0),
        roughness: Some(1.0),
        transmission: None,
        thickness: None,
        repeat: Some((1.0, 1.0)),
        rotation: Some(45.0),
        normalize_uvs: true,
        tint: Some((0.9621, 0.9654, 0.9658, 1.0)),
      },
    ),
    (
      "alu_fdm",
      {
        name: "aluminum_matte",
        color: Some([0.962128, 0.965359, 0.96582]),
        metalness: Some(1.0),
        roughness: Some(1.0),
        transmission: None,
        thickness: None,
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: Some((0.9621, 0.9654, 0.9658, 1.0)),
      },
    ),
    (
      "nylon_mjf",
      {
        name: "plastic_rough",
        color: Some([1.0, 1.0, 1.0]),
        metalness: Some(0.0),
        roughness: Some(1.0),
        transmission: None,
        thickness: None,
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: None,
      },
    ),
    (
      "pla_molded",
      {
        name: "plastic",
        color: Some([1.0, 0.0, 0.0]),
        metalness: Some(0.0),
        roughness: Some(0.15),
        transmission: None,
        thickness: None,
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: Some((1.0, 0.0, 0.0, 1.0)),
      },
    ),
    (
      "pmma_op035",
      {
        name: "acrylic",
        color: Some([1.0, 1.0, 1.0]),
        metalness: Some(0.0),
        roughness: Some(0.0),
        transmission: Some(0.65),
        thickness: Some(1.0),
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: Some((1.0, 1.0, 1.0, 0.545)),
      },
    ),
    (
      "boro_r03",
      {
        name: "glass",
        color: Some([0.992934, 0.997799, 0.997799]),
        metalness: Some(0.0),
        roughness: Some(0.3),
        transmission: Some(1.0),
        thickness: Some(1.0),
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: Some((0.9929, 0.9978, 0.9978, 0.3)),
      },
    ),
    (
      "oak_brushed4",
      {
        name: "oak",
        color: Some([1.0, 1.0, 1.0]),
        metalness: Some(0.0),
        roughness: Some(1.0),
        transmission: None,
        thickness: None,
        repeat: Some((0.25, 0.25)),
        rotation: None,
        normalize_uvs: true,
        tint: None,
      },
    ),
    (
      "walnut",
      {
        name: "walnut",
        color: Some([1.0, 1.0, 1.0]),
        metalness: Some(0.0),
        roughness: Some(1.0),
        transmission: None,
        thickness: None,
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: None,
      },
    ),
    (
      "felt",
      {
        name: "felt",
        color: Some([1.0, 1.0, 1.0]),
        metalness: Some(0.0),
        roughness: Some(1.0),
        transmission: None,
        thickness: None,
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: None,
      },
    ),
    (
      "foamboard",
      {
        name: "foamboard",
        color: Some([1.0, 1.0, 1.0]),
        metalness: Some(0.0),
        roughness: Some(1.0),
        transmission: None,
        thickness: None,
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: None,
      },
    ),
    (
      "leather_red",
      {
        name: "leather",
        color: Some([1.0, 0.0, 0.0]),
        metalness: Some(0.0),
        roughness: Some(1.0),
        transmission: None,
        thickness: None,
        repeat: None,
        rotation: None,
        normalize_uvs: true,
        tint: None,
      },
    ),
  ])
}

///|
test "finish / color / process paths resolve to the Python looks" {
  let expected = expected_looks()
  let cases = pbr_cases()
  assert_eq(cases.length(), expected.length())
  for case in cases {
    let (key, fm) = case
    match expected.get(key) {
      Some(e) => check_look(key, fm, e)
      None => fail("no expectation for \{key}")
    }
  }
}

///|
test "every material resolves a pbr look" {
  for m in @bd_materials.all_materials() {
    let fm = if m.transparent {
      @bd_materials.FinishedMaterial::new(m, thickness_mm=3)
    } else {
      @bd_materials.FinishedMaterial::new(m)
    }
    assert_true(fm.pbr().name != "")
  }
}

///|
test "fdm process renders layer lines for every filament family" {
  let families = [
    @bd_materials.pla(process=@bd_materials.fdm()),
    @bd_materials.abs_(process=@bd_materials.fdm()),
    @bd_materials.asa(process=@bd_materials.fdm()),
    @bd_materials.petg(process=@bd_materials.fdm()),
    @bd_materials.tpu(process=@bd_materials.fdm()),
    @bd_materials.nylon(process=@bd_materials.fdm()),
    @bd_materials.pp(process=@bd_materials.fdm()),
  ]
  for fm in families {
    assert_eq(fm.pbr().name, "plastic_fdm")
  }
}

///|
test "fdm layer height scales the authored tile" {
  for case in [(0.2, 6.4), (0.1, 3.2), (0.3, 9.6)] {
    let (layer_height_mm, tile_mm) = case
    let look = @bd_materials.pla(process=@bd_materials.fdm(layer_height_mm~)).pbr()
    assert_eq(look.normalize_uvs, false)
    assert_true(pair_close(look.texture_repeat, 1.0 / tile_mm, 1.0 / tile_mm))
  }
  for mm_per_uv in [1.0, 10.0, 25.0] {
    let look = @bd_materials.asa(process=@bd_materials.fdm(mm_per_uv~)).pbr()
    assert_true(
      pair_close(look.texture_repeat, mm_per_uv / 6.4, mm_per_uv / 6.4),
    )
  }
  for case in [(0.4, 6.4), (0.2, 3.2), (0.6, 9.6)] {
    let (line_width_mm, tile_mm) = case
    let look = @bd_materials.asa(process=@bd_materials.fdm_skin(line_width_mm~)).pbr()
    assert_true(pair_close(look.texture_repeat, 1.0 / tile_mm, 1.0 / tile_mm))
  }
  // the wall and the skin pitches are measured separately
  let wall = @bd_materials.asa(process=@bd_materials.fdm(layer_height_mm=0.4)).pbr()
  let skin = @bd_materials.asa(
    process=@bd_materials.fdm_skin(line_width_mm=0.4),
  ).pbr()
  assert_true(pair_close(wall.texture_repeat, 1.0 / 12.8, 1.0 / 12.8))
  assert_true(pair_close(skin.texture_repeat, 1.0 / 6.4, 1.0 / 6.4))
}

///|
test "fdm keeps its millimetre-true uv transform when rotated" {
  for rotation in [0.0, 90.0, 45.0] {
    let look = @bd_materials.pla(
      color="red",
      process=@bd_materials.fdm(rotation~),
    ).pbr()
    assert_eq(look.normalize_uvs, false)
    assert_true(pair_close(look.texture_repeat, 1.0 / 6.4, 1.0 / 6.4))
    assert_eq(look.texture_rotation.unwrap_or(0.0), rotation)
  }
  for rotation in [45.0, -45.0, 0.0] {
    let look = @bd_materials.asa(process=@bd_materials.fdm_skin(rotation~)).pbr()
    assert_eq(look.texture_rotation.unwrap_or(0.0), rotation)
  }
  let skin = @bd_materials.asa(color="red", process=@bd_materials.fdm_skin())
  assert_true(skin.process is Some({ process: FDM, skin: true, .. }))
}

///|
test "bare process enum reads as the route's defaults" {
  let bare = @bd_materials.pla(color="red", process=@bd_materials.Process::FDM)
  assert_eq(bare.process, Some(@bd_materials.AppliedProcess::new(FDM)))
  assert_eq(
    bare.pbr().name,
    @bd_materials.pla(color="red", process=@bd_materials.fdm()).pbr().name,
  )
}

///|
test "smooth processes keep the clean base" {
  for
    fm in [
      @bd_materials.pla(color="red"),
      @bd_materials.pla(color="red", process=@bd_materials.molded()),
      @bd_materials.pla(color="red", process=@bd_materials.machined()),
    ] {
    let look = fm.pbr()
    assert_eq(look.name, "plastic")
    assert_eq(look.maps.normal, None)
  }
}

///|
test "opacity maps to transmission and roughness overrides" {
  for opacity in [0.0, 0.35, 1.0] {
    for
      fm in [
        @bd_materials.pc(color="white", opacity~),
        @bd_materials.pmma(opacity~),
        @bd_materials.borosilicate(opacity~),
      ] {
      assert_true(near_opt(fm.pbr().values.transmission, Some(1.0 - opacity)))
    }
  }
  assert_true(near_opt(@bd_materials.pc().pbr().values.transmission, Some(1.0)))
  for roughness in [0.0, 0.3, 1.0] {
    for
      fm in [
        @bd_materials.pc(roughness~),
        @bd_materials.pmma(roughness~),
        @bd_materials.borosilicate(roughness~),
      ] {
      assert_true(near_opt(fm.pbr().values.roughness, Some(roughness)))
    }
  }
  let v = @bd_materials.pc(color="white", opacity=0.45, roughness=0.3).pbr().values
  assert_true(near_opt(v.transmission, Some(0.55)))
  assert_true(near_opt(v.roughness, Some(0.3)))
}

///|
test "pbr setter pins a tuned look" {
  let m = @bd_materials.pc(color="white", thickness_mm=2, opacity=0.45)
  m.set_pbr(m.pbr().overridden(roughness=0.45))
  let v = m.pbr().values
  assert_true(near_opt(v.roughness, Some(0.45)))
  assert_true(near_opt(v.transmission, Some(0.55)))
  assert_true(near_opt(v.thickness, Some(2.0)))
  assert_eq(m.opacity, Some(0.45))
}

///|
test "texture scale and rotation apply" {
  assert_eq(@bd_materials.hardwood(grade=OAK).pbr().texture_repeat, None)
  let oak = @bd_materials.hardwood(grade=OAK, scale=(2, 2), rotation=30).pbr()
  assert_eq(oak.texture_repeat, Some((0.5, 0.5)))
  assert_eq(oak.texture_rotation, Some(30.0))
  assert_eq(
    @bd_materials.aluminum(finish=@bd_materials.brushed(scale=(4, 4))).pbr().texture_repeat,
    Some((0.25, 0.25)),
  )
  let both = @bd_materials.hardwood(
    scale=(2, 2),
    finish=@bd_materials.brushed(scale=(4, 4)),
  ).pbr()
  assert_eq(both.texture_repeat, Some((0.25, 0.25)))
  // an isotropic sintered surface tiles like any other texture
  let look = @bd_materials.nylon(process=@bd_materials.sls(scale=(2, 2))).pbr()
  assert_eq(look.normalize_uvs, true)
  assert_eq(look.texture_repeat, Some((0.5, 0.5)))
}

///|
test "normalize color shapes" {
  let cases : Array[(@bd_materials.ColorInput?, @bd_materials.RgbSpec?)] = [
    (None, None),
    (Some(Named("white")), Some(Str("#ffffff"))),
    (Some(Named("#ff8800")), Some(Str("#ff8800"))),
    (Some(Named("dodgerblue")), Some(Str("#1e90ff"))),
    (Some(Named("chrome")), Some(Str("#c8ccce"))),
    (Some(Named("notacolorname")), Some(Str("notacolorname"))),
    (Some(Named("  Red ")), Some(Str("#ff0000"))),
    (Some(Code(0xFF8800)), Some(Str("#ff8800"))),
    (Some(Rgb(1.0, 0.5, 0.0)), Some(Tuple(1.0, 0.5, 0.0))),
    (Some(Rgba(1.0, 0.5, 0.0, 0.3)), Some(Tuple(1.0, 0.5, 0.0))),
    (Some(NamedAlpha("red", 0.5)), Some(Str("#ff0000"))),
    (Some(CodeAlpha(0xFF8800, 128.0)), Some(Str("#ff8800"))),
  ]
  for case in cases {
    assert_eq(@bd_materials.normalize_color(case.0), case.1)
  }
  // natural / clear mean "the substrate's own colour"
  assert_eq(@bd_materials.normalize_color(Some(Named("natural"))), None)
  assert_eq(@bd_materials.normalize_color(Some(Named("clear"))), None)
}

///|
test "custom material resolves pbr" {
  assert_eq(@bd_materials.custom_metal("X", 4500).pbr().name, "stainless")
  assert_eq(@bd_materials.custom_plastic("X", 1100).pbr().name, "plastic")
  assert_eq(@bd_materials.custom_glass("X", 2500).pbr().name, "glass")
  assert_eq(@bd_materials.custom_wood("X", 650).pbr().name, "oak")
  assert_eq(@bd_materials.custom_paper("X", 700).pbr().name, "paper")
  assert_eq(@bd_materials.custom_textile("X", 400).pbr().name, "fabric_weave")
}
