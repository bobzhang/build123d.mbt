// Port of build123d tests/test_align.py

///|
fn[T : Eq + Show] al_assert_eq(a : T, b : T, msg : String) -> Unit raise {
  if a != b {
    fail("\{msg}: \{a} != \{b}")
  }
}

///|
test "test_align" {
  // pytest parametrize over x/y/z alignments (64 combinations)
  let x_params : Array[(@enums.Align, Double)] = [
    (Max, -0.5),
    (Center, 0.25),
    (Min, 1),
    (NoAlign, 0),
  ]
  let y_params : Array[(@enums.Align, Double)] = [
    (Max, -1),
    (Center, 0.25),
    (Min, 1.5),
    (NoAlign, 0),
  ]
  let z_params : Array[(@enums.Align, Double)] = [
    (Max, -1),
    (Center, -0.75),
    (Min, -0.5),
    (NoAlign, 0),
  ]
  for z in z_params {
    for y in y_params {
      for x in x_params {
        let (x_align, x_expect) = x
        let (y_align, y_expect) = y
        let (z_align, z_expect) = z
        let offset = @geometry.to_align_offset(
          @geometry.Vector::new(-1, -1.5, 0.5),
          @geometry.Vector::new(0.5, 1.0, 1.0),
          [x_align, y_align, z_align],
        )
        let id = "\{x_align}-\{y_align}-\{z_align}"
        al_assert_eq(offset.x, x_expect, id + " X")
        al_assert_eq(offset.y, y_expect, id + " Y")
        al_assert_eq(offset.z, z_expect, id + " Z")
      }
    }
  }
}

///|
test "test_align_single" {
  // Python's to_align_offset also takes a single Align for all axes; the
  // MoonBit API only takes one Align per axis (missing overload), so the
  // single-Align result is written out as build123d computes it:
  // NONE -> (0, 0, 0), MIN -> -min_point, MAX -> -max_point,
  // CENTER -> -center.
  let min_point = @geometry.Vector::new(-1, -1.5, 0.5)
  let max_point = @geometry.Vector::new(0.5, 1, 1)
  let alignments : Array[@enums.Align] = [Min, Center, Max, NoAlign]
  for alignment in alignments {
    let expected = @geometry.to_align_offset(min_point, max_point, [
      alignment, alignment, alignment,
    ])
    let offset = match alignment {
      NoAlign => @geometry.Vector::new(0, 0, 0)
      Min => -min_point
      Max => -max_point
      Center => -(min_point + max_point).divide(2.0)
    }
    al_assert_eq(expected, offset, "\{alignment}")
  }
}

///|
test "test_align_center" {
  let min_point = @geometry.Vector::new(-1, -1.5, 0.5)
  let max_point = @geometry.Vector::new(0.5, 1, 1)
  let center = @geometry.Vector::new(4, 2, 6)
  // align=Align.CENTER (single Align) -> one Align per axis
  let offset = @geometry.to_align_offset(
    min_point,
    max_point,
    [Center, Center, Center],
    center~,
  )
  al_assert_eq(offset, -center, "center")
}
