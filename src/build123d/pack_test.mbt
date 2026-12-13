// build123d tests/test_pack.py.

///|
/// `random.seed(123456); [(randint(1, 20), randint(1, 20)) for _ in range(50)]`
/// from Python, for test_random_boxes.
let random_box_sizes : Array[(Int, Int)] = [
  (10, 1),
  (6, 1),
  (3, 2),
  (9, 1),
  (4, 8),
  (16, 6),
  (1, 17),
  (5, 13),
  (12, 2),
  (6, 2),
  (15, 17),
  (15, 15),
  (17, 6),
  (17, 18),
  (2, 4),
  (3, 4),
  (17, 3),
  (3, 5),
  (11, 19),
  (10, 15),
  (17, 20),
  (11, 12),
  (9, 8),
  (4, 9),
  (9, 3),
  (4, 7),
  (15, 13),
  (2, 1),
  (16, 4),
  (14, 4),
  (6, 13),
  (8, 1),
  (20, 17),
  (14, 4),
  (20, 17),
  (8, 17),
  (20, 17),
  (4, 13),
  (9, 19),
  (2, 12),
  (14, 4),
  (2, 17),
  (8, 2),
  (7, 6),
  (18, 8),
  (12, 12),
  (7, 3),
  (17, 11),
  (18, 17),
  (9, 19),
]

///|
/// The widths and heights test_random_slots draws after
/// `random.seed(123456)`.
let random_slot_sizes : Array[(Int, Int)] = [
  (11, 4),
  (2, 1),
  (7, 6),
  (2, 1),
  (4, 1),
  (3, 1),
  (10, 8),
  (2, 1),
  (5, 4),
  (9, 2),
  (17, 6),
  (7, 4),
  (2, 1),
  (18, 1),
  (6, 5),
  (14, 9),
  (13, 7),
  (3, 1),
  (7, 5),
  (3, 1),
  (16, 9),
  (18, 17),
  (16, 12),
  (16, 15),
  (18, 4),
  (7, 6),
  (18, 13),
  (19, 9),
  (3, 1),
  (5, 3),
  (4, 2),
  (5, 1),
  (18, 2),
  (4, 3),
  (4, 3),
  (6, 2),
  (12, 11),
  (20, 2),
  (11, 4),
  (16, 3),
  (18, 8),
  (12, 6),
  (13, 12),
  (10, 6),
  (9, 4),
  (5, 1),
  (10, 9),
  (10, 6),
  (4, 3),
  (5, 3),
]

///|
test "pack2d grows right when that keeps the atlas squarish" {
  let packed = @build123d.pack2d(
    [(2.0, 10.0), (3.0, 2.0)],
    size => size.0,
    size => size.1,
  )
  inspect(packed, content="[(0, 0), (2, 0)]")
}

///|
test "pack2d needs objects" {
  let empty : Array[(Double, Double)] = []
  let msg = try @build123d.pack2d(empty, s => s.0, s => s.1) |> ignore catch {
    e => e.to_string()
  } noraise {
    _ => ""
  }
  inspect(msg.contains("no objects to pack"), content="true")
}

///|
test "pack simple" {
  let packed = @build123d.pack(
    [
      @build123d.Box(10, 2, 1),
      @build123d.Box(1, 5, 1),
      @build123d.Box(1, 5, 1),
    ],
    1,
  )
  // padding is working, as is the preference towards square(ish) output
  inspect(
    packed.map(p => p.bounding_box()),
    content="[bbox: 0.0 <= x <= 10.0, 0.0 <= y <= 2.0, -0.5 <= z <= 0.5, bbox: 0.0 <= x <= 1.0, 3.0 <= y <= 8.0, -0.5 <= z <= 0.5, bbox: 2.0 <= x <= 3.0, 3.0 <= y <= 8.0, -0.5 <= z <= 0.5]",
  )
}

///|
test "pack align_z puts the bottoms on Plane.XY" {
  let packed = @build123d.pack(
    [@build123d.Box(2, 2, 4), @build123d.Box(1, 1, 1)],
    0.5,
    align_z=true,
  )
  for p in packed {
    assert_true((p.bounding_box().min.z - 0.0).abs() < 1.0e-9)
  }
  inspect(
    packed[1].bounding_box(),
    content="bbox: 2.5 <= x <= 3.5, 0.0 <= y <= 1.0, 0.0 <= z <= 1.0",
  )
}

///|
test "pack random boxes" {
  let boxes = random_box_sizes.map(s => @build123d.Box(
    s.0.to_double(),
    s.1.to_double(),
    1,
  ))
  // not raising shows the packing doesn't overlap
  let packed = @build123d.pack(boxes, 1)
  let all = @build123d.Part(packed.map(p => (p : &@topology.AnyShape)))
  inspect(
    all.bounding_box(),
    content="bbox: 0.0 <= x <= 94.0, 0.0 <= y <= 86.0, -0.5 <= z <= 0.5",
  )
}

///|
test "pack random slots" {
  let slots = random_slot_sizes.map(s => @build123d.SlotOverall(
    s.0.to_double(),
    s.1.to_double(),
  ))
  let packed = @build123d.pack(slots, 1)
  let bb = @build123d.Sketch(packed.map(p => (p : &@topology.AnyShape))).bounding_box()
  assert_true(bb.min == @geometry.Vector::new(0, 0, 0))
  assert_true(bb.max == @geometry.Vector::new(70, 63, 0))
}
