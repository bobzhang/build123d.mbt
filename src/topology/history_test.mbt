// build123d tests/test_direct_api/test_history.py (TestShapeHistory).

///|
fn hbox() -> @topology.Solid raise {
  @topology.Solid::make_box(10, 10, 10)
}

///|
fn top_of(s : @topology.Solid) -> @topology.Face raise {
  s.faces().sort_by(@geometry.Axis::z())[-1]
}

///|
fn record(s : &@topology.AnyShape) -> @topology.ShapeHistory raise {
  match @topology.ShapeHistory::of([s]) {
    Some(h) => h
    None => fail("the shape carries no record")
  }
}

///|
test "boolean records untouched, modified, removed and generated" {
  let box = hbox()
  let top = top_of(box)
  let cylinder = @topology.Solid::make_cylinder(
    2,
    5,
    plane=@geometry.Plane::new(origin=v(5, 5, 10), x_dir=v(1, 0, 0)),
  )
  let fused = box.fuse([cylinder])
  let history = record(fused)
  assert_eq(history.modified(top).length(), 1)
  for side in box.faces().filter_by_axis(@geometry.Axis::z(), reverse=true) {
    assert_eq(history.modified(side).length(), 0)
    assert_false(history.is_removed(side))
  }
  let bottom_cap = cylinder.faces().sort_by(@geometry.Axis::z())[0]
  assert_true(history.is_removed(bottom_cap))
  assert_eq(history.generated(top).length(), 0)
  // a cylinder through the box: the circles where it pierces the top and
  // bottom are generated from those faces
  let through = box.fuse([
    @topology.Solid::make_cylinder(
      2,
      20,
      plane=@geometry.Plane::new(origin=v(5, 5, -5), x_dir=v(1, 0, 0)),
    ),
  ])
  let history = record(through)
  assert_true(history.generated(top).length() >= 1)
  assert_eq(history.modified(top).length(), 1)
}

///|
test "clean history is merged into the boolean" {
  let box = hbox()
  let slab = @topology.Solid::make_box(
    10,
    10,
    5,
    plane=@geometry.Plane::new(origin=v(0, 0, 10), x_dir=v(1, 0, 0)),
  )
  let fused = box.fuse([slab])
  let history = record(fused)
  let side = box.faces().sort_by(@geometry.Axis::x())[0]
  let merged = history.modified(side)
  assert_eq(merged.length(), 1)
  assert_true(near(merged[0].area(), 150, tol=1.0e-5))
}

///|
test "trace answers from the result side" {
  let box = hbox()
  let cylinder = @topology.Solid::make_cylinder(
    2,
    20,
    plane=@geometry.Plane::new(origin=v(5, 5, -5), x_dir=v(1, 0, 0)),
  )
  let fused = box.fuse([cylinder])
  let trace = record(fused).trace([box])
  let mut untouched = 0
  let mut modified = 0
  let mut generated = 0
  let mut other = 0
  for face in fused.faces() {
    if trace.is_untouched(face) {
      untouched += 1
    } else if trace.is_modified(face) {
      modified += 1
    } else if trace.is_generated(face) {
      generated += 1
    } else {
      other += 1
    }
  }
  // four box sides untouched, top and bottom rebuilt, and the cylinder's
  // faces are not the box's at all
  assert_eq((untouched, modified, generated, other), (4, 2, 0, 4))
  let circles = fused.edges().to_array().filter(e => trace.is_generated(e))
  assert_true(circles.length() >= 2)
  for e in circles {
    assert_true(e.geom_type() == Circle)
  }
}

///|
test "algorithm history from a fillet" {
  let box = hbox()
  let vertical = box.edges().filter_by_axis(@geometry.Axis::z()).to_array()
  let rounded = box.fillet(1, vertical)
  let history = record(rounded)
  let trace = history.trace([box])
  let faces = rounded.faces().to_array()
  assert_eq(faces.filter(f => trace.is_modified(f)).length(), 6)
  assert_eq(faces.filter(f => trace.is_generated(f)).length(), 4)
  assert_eq(faces.filter(f => trace.is_descendant(f)).length(), 10)
  // the filleted edges are gone and the fillet faces came from them
  for edge in vertical {
    assert_true(history.is_removed(edge))
    assert_eq(history.generated(edge).length(), 1)
  }
}

///|
test "sewing history" {
  let left = @topology.Face::make_rect(4, 4)
  let right = @topology.Face::make_rect(
    4,
    4,
    plane=@geometry.Plane::new(origin=v(4, 0, 0), x_dir=v(1, 0, 0)),
  )
  let sheet = @topology.Shell::make_sheet([left, right])
  let history = record(sheet)
  for face in [left, right] {
    assert_eq(history.modified(face).length(), 1)
  }
  // the two coincident edges were merged into one edge of the shell
  let left_edge = left.edges().sort_by(@geometry.Axis::x())[-1]
  let right_edge = right.edges().sort_by(@geometry.Axis::x())[0]
  let merged_left = history.modified(left_edge)
  let merged_right = history.modified(right_edge)
  assert_eq(merged_left.length(), 1)
  assert_true(merged_left[0].is_same(merged_right[0]))
}

///|
test "relocation history" {
  let box = hbox()
  let moved = box.moved(
    @geometry.Plane::new(origin=v(1, 2, 3), x_dir=v(1, 0, 0)).location(),
  )
  let history = @topology.ShapeHistory::from_relocation(box, moved)
  for face in box.faces() {
    let placed = history.modified(face)
    assert_eq(placed.length(), 1)
    assert_true(@topology.is_partner(placed[0], face))
    assert_false(placed[0].is_same(face))
  }
  // nothing moved, nothing recorded
  assert_false(@topology.ShapeHistory::from_relocation(box, box).has_modified())
}

///|
/// The same kernel shape at the same place. (build123d compares with
/// IsSame, which needs the one TopLoc_Location object build123d moves both
/// with; each move here makes its own.)
fn same_place(a : @topology.Shape, b : @topology.Shape) -> Bool raise {
  @topology.is_partner(a, b) && (a.center() - b.center()).length() < 1.0e-6
}

///|
test "relocation history preserves relative locations" {
  let box = hbox()
  let motions = [
    @geometry.Location::pos(x=13, y=-7, z=5),
    @geometry.Location::new(orientation=v(17, 31, -23)),
    @geometry.Location::pos(x=-4, y=8, z=2) *
    @geometry.Location::new(orientation=v(-29, 7, 41)),
  ]
  let initial = @geometry.Location::pos(x=3, y=-5, z=7) *
    @geometry.Location::new(orientation=v(11, 23, 37))
  let starting = [box, box, box.moved(initial)]
  for i, before in starting {
    let motion = motions[i]
    let after = before.moved(motion)
    let history = @topology.ShapeHistory::from_relocation(before, after)
    for sub in @topology.tracked_subshapes([before]) {
      let mapped = history.modified(sub)
      assert_eq(mapped.length(), 1)
      assert_true(same_place(mapped[0], sub.moved(motion)))
    }
  }
  let occurrences = box
    .moved(@geometry.Location::pos(x=20))
    .fuse([box.moved(@geometry.Location::pos(x=-20))])
  assert_true(occurrences.history() is Some(_))
  let motion = @geometry.Location::pos(x=1, y=2, z=3) *
    @geometry.Location::new(orientation=v(19, 13, -7))
  let relocated = occurrences.moved(motion)
  let history = @topology.ShapeHistory::from_relocation(occurrences, relocated)
  for sub in @topology.tracked_subshapes([occurrences]) {
    let mapped = history.modified(sub)
    assert_eq(mapped.length(), 1)
    assert_true(same_place(mapped[0], sub.moved(motion)))
  }
}

///|
test "unrecorded and empty placements keep no history" {
  let unrecorded = hbox()
  let vertex = @topology.Vertex::new(1, 2, 3)
  let empty = @topology.Compound::empty()
  let location = @geometry.Location::pos(x=1, y=2, z=3)
  assert_true(unrecorded.moved(location).history() is None)
  assert_true(unrecorded.located(location).history() is None)
  assert_true(vertex.moved(location).history() is None)
  assert_true(empty.moved(location).history() is None)
  assert_true(empty.located(location).history() is None)
}

///|
test "a moved copy keeps the record and answers where it is" {
  let recorded = hbox().cut([@topology.Solid::make_cylinder(2, 20)])
  let last = recorded.faces(select=Last)
  assert_eq(last.length(), 1)
  let location = @geometry.Location::pos(x=12, y=-8, z=5) *
    @geometry.Location::new(orientation=v(13, 0, 29))
  for
    placed in [
      recorded.moved(location),
      recorded.located(location),
      recorded
      .located(location)
      .located(@geometry.Location::pos(x=-7, y=12, z=3)),
      recorded.rotate(@geometry.Axis::z(), 31, transform=true),
      recorded.mirror(mirror_plane=@geometry.Plane::yz()),
      recorded.scale(2),
    ] {
    assert_true(placed.history() is Some(_))
    let moved_last = placed.faces(select=Last)
    assert_eq(moved_last.length(), 1)
    assert_true(moved_last[0].geom_type() == Cylinder)
    assert_eq(placed.edges(select=New).length(), 2)
    assert_eq(placed.faces(select=New).length(), 0)
  }
}

///|
test "merge returns self and tolerates none" {
  let history = @topology.ShapeHistory::new()
  assert_true(physical_equal(history.merge(None), history))
  assert_true(
    physical_equal(history.merge(Some(@topology.ShapeHistory::new())), history),
  )
}

///|
test "unsupported types are not tracked" {
  let history = @topology.ShapeHistory::new()
  let wire = top_of(hbox()).outer_wire()
  assert_eq(history.modified(wire).length(), 0)
  assert_eq(history.generated(wire).length(), 0)
  assert_false(history.is_removed(wire))
}

///|
test "tracked_subshapes" {
  let subs = @topology.tracked_subshapes([hbox(), @topology.Compound::empty()])
  assert_eq(subs.length(), 8 + 12 + 6 + 1)
}

///|
test "a shape with no record cannot answer" {
  let msg = failure(() => @topology.Face::make_rect(8, 2).vertices(select=New))
  assert_true(msg.contains("no record"))
  assert_eq(@topology.Face::make_rect(8, 2).vertices(select=All).length(), 4)
}

///|
test "split records the splitter" {
  let box = hbox()
  let (top, bottom) = box.split_both(
    ByPlane(@geometry.Plane::new(origin=v(0, 0, 5), x_dir=v(1, 0, 0))),
  )
  assert_eq(top.length(), 1)
  assert_eq(bottom.length(), 1)
  let history = record(top[0])
  // each side face was cut in two, the top and bottom left alone
  let side = box.faces().sort_by(@geometry.Axis::x())[0]
  assert_eq(history.modified(side).length(), 2)
  assert_eq(history.modified(top_of(box)).length(), 0)
  // the cut face is new
  let cut = top[0].faces(select=New)
  assert_eq(cut.length(), 1)
  assert_true(near(cut[0].center().z, 5))
}

///|
test "2D fillet and chamfer of a face record" {
  let square = @topology.Face::make_rect(10, 10)
  let rounded = square.fillet_2d(1, square.vertices().to_array())
  assert_eq(rounded.edges().length(), 8)
  let history = record(rounded)
  ignore(history.with_inputs([square], []))
  assert_eq(rounded.edges(select=New).length(), 4)
  assert_eq(rounded.edges(select=Last).length(), 4)
  assert_eq(rounded.faces(select=Last).length(), 0)
  assert_eq(rounded.vertices(select=New).length(), 8)
  let cut = square.chamfer_2d(1, 1, square.vertices().to_array())
  ignore(record(cut).with_inputs([square], []))
  assert_eq(cut.edges(select=New).length(), 4)
  assert_eq(cut.faces(select=Last).length(), 0)
}
