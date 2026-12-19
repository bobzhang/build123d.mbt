// Helper tests ported from build123d tests/test_brep_from_stl.py (the cases
// that need no monkeypatching, plus real-value checks of the numeric
// replacements for numpy/scipy).

///|
fn wb_v(x : Double, y : Double, z : Double) -> @geometry.Vector {
  @geometry.Vector::new(x, y, z)
}

///|
fn wb_close(a : Double, b : Double, tol~ : Double = 1.0e-6) -> Bool {
  (a - b).abs() <= tol
}

///|
fn wb_dummy_face() -> @topology.Face raise {
  @topology.Face::make_rect(1, 1)
}

///|
/// build123d's `make_face_sample`.
fn wb_sample(
  index : Int32,
  center : @geometry.Vector,
  normal : @geometry.Vector,
) -> FaceSample raise {
  { index, face: wb_dummy_face(), center, normal, }
}

///|
/// build123d's `make_mesh_index`.
fn wb_mesh_index(
  samples : Array[FaceSample],
  faces? : Array[@topology.Face],
  adjacency? : Array[Array[Int32]],
) -> MeshIndex {
  let faces = match faces {
    Some(f) => f
    None => samples.map(s => s.face)
  }
  { faces, samples, face_key_lookup: Map([]), adjacency, }
}

///|
fn wb_triangle(
  a : @geometry.Vector,
  b : @geometry.Vector,
  c : @geometry.Vector,
) -> @topology.Face raise {
  @topology.Face::new(@topology.Wire::make_polygon([a, b, c], close=true))
}

///|
/// A shape's triangulation as a shape of triangle faces.
fn wb_mesh(shape : &@topology.AnyShape) -> @topology.Shape raise {
  let (vertices, triangles, _) = @topology.io_mesh_shape(
    shape,
    @geometry.Location::identity(),
    0.01,
    0.5,
  )
  @topology.io_shape_from_mesh(vertices, triangles)
}

///|
fn wb_cylinder(
  indices : Array[Int32],
  point : @geometry.Vector,
  radius : Double,
  residual : Double,
) -> CylinderPatch {
  {
    face_indices: indices,
    axis_point: point,
    axis_direction: wb_v(0, 0, 1),
    radius,
    normal_sign: 1,
    residual,
  }
}

///|
test "helper edge cases" {
  assert_eq(median_scalar([1.0, 3.0, 2.0]), 2.0)
  assert_eq(median_scalar([4.0, 1.0, 3.0, 2.0]), 2.5)
  assert_eq(cluster_points([(0.0, 0.0)], 0.1, 2).length(), 0)
  assert_eq(cluster_unit_vectors([wb_v(1, 0, 0)], 0.1, 2).length(), 0)
  assert_true(
    pick_non_collinear_triplet([wb_v(0, 0, 0), wb_v(1, 0, 0)]) is None,
  )
  assert_true(
    pick_non_collinear_triplet([wb_v(0, 0, 0), wb_v(1, 0, 0), wb_v(2, 0, 0)])
    is None,
  )
  assert_true(
    circumradius_from_points(wb_v(0, 0, 0), wb_v(1, 0, 0), wb_v(2, 0, 0))
    is None,
  )
  assert_true(relative_radius_spread([0.0, 0.0, 1.0]).is_inf())
  let msg = try {
    ignore(unit(wb_v(0, 0, 0)))
    ""
  } catch {
    e => e.to_string()
  }
  assert_true(msg.contains("near-zero"))
  let msg = try {
    ignore(fit_plane_to_points([wb_v(0, 0, 0), wb_v(1, 0, 0)]))
    ""
  } catch {
    e => e.to_string()
  }
  assert_true(msg.contains("at least three points"))
}

///|
test "numeric helpers" {
  // the circumradius of a right triangle is half its hypotenuse
  let r = circumradius_from_points(wb_v(0, 0, 0), wb_v(2, 0, 0), wb_v(0, 2, 0))
  assert_true(wb_close(r.unwrap(), 2.0.sqrt()))
  // Python's round(i * last / (max_count - 1)), half to even
  let values = Array::makei(10, i => i)
  assert_eq(evenly_spaced_subset(values, 4), [0, 3, 6, 9])
  assert_eq(evenly_spaced_subset(values, 5), [0, 2, 4, 7, 9])
  assert_eq(evenly_spaced_subset(values, 1), [0])
  assert_eq(evenly_spaced_subset(values, 0), [])
  // canonical directions point along their largest positive component
  let d = canonicalize_direction(wb_v(0.1, -2, 0.5))
  assert_true(d.y > 0 && wb_close(d.length(), 1.0))
  // plane fit (numpy's SVD): a tilted plane through known points
  let n0 = wb_v(1, 2, 3).normalized()
  let (u, w) = plane_basis(n0)
  let points = [
    u,
    w,
    u.multiply(-2.0) + w,
    u.multiply(0.5) - w.multiply(3.0),
    u + w.multiply(2.0),
  ].map(p => p + wb_v(1, 1, 1))
  let (origin, normal) = fit_plane_to_points(points)
  assert_true(wb_close(normal.dot(n0), 1.0, tol=1.0e-12))
  assert_true(wb_close((origin - wb_v(1, 1, 1)).dot(n0), 0.0, tol=1.0e-12))
  // numpy.linalg.lstsq: an exact solution and a rank-deficient system
  let (x, rank) = lstsq(
    [[1, 0, 0, 1], [0, 1, 0, 1], [0, 0, 1, 1], [1, 1, 1, 1], [2, 0, 1, 1]],
    [3, 4, 5, 8, 7],
    4,
  )
  assert_eq(rank, 4)
  for i, e in [1.0, 2.0, 3.0, 2.0] {
    assert_true(wb_close(x[i], e, tol=1.0e-9))
  }
  let (_, rank) = lstsq(
    [[1, 0, 0, 1], [0, 1, 0, 1], [2, 1, 0, 1], [3, 3, 0, 1]],
    [1, 2, 3, 4],
    4,
  )
  assert_eq(rank, 3)
}

///|
test "dbscan" {
  // two dense groups plus one noise point
  let points = [
    (0.0, 0.0),
    (0.05, 0.0),
    (0.0, 0.05),
    (0.05, 0.05),
    (5.0, 5.0),
    (5.05, 5.0),
    (5.0, 5.05),
    (10.0, 0.0),
  ]
  let masks = cluster_points(points, 0.1, 3)
  assert_eq(masks.length(), 2)
  assert_eq(masks[0], [true, true, true, true, false, false, false, false])
  assert_eq(masks[1], [false, false, false, false, true, true, true, false])
  // a chain whose ends are border points
  let chain = [(0.0, 0.0), (0.09, 0.0), (0.18, 0.0), (0.27, 0.0), (0.36, 0.0)]
  let masks = cluster_points(chain, 0.1, 3)
  assert_eq(masks, [[true, true, true, true, true]])
  // a border point between two clusters joins the first one
  let xs = [0.0, 0.03, 0.06, 0.09, 0.17, 0.25, 0.28, 0.31, 0.34]
  let masks = cluster_points(xs.map(x => (x, 0.0)), 0.1, 4)
  assert_eq(masks, [
    [true, true, true, true, true, false, false, false, false],
    [false, false, false, false, false, true, true, true, true],
  ])
  // unit vectors within a cosine distance
  let masks = cluster_unit_vectors(
    [wb_v(0, 0, 1), wb_v(0.01, 0, 1), wb_v(0, 0.01, 1), wb_v(1, 0, 0)],
    0.03,
    3,
  )
  assert_eq(masks, [[true, true, true, false]])
}

///|
test "face edge midpoint adjacency ignores non manifold edges" {
  let a = wb_v(0, 0, 0)
  let b = wb_v(1, 0, 0)
  let faces = [
    wb_triangle(a, b, wb_v(0, 1, 0)),
    wb_triangle(a, b, wb_v(0, -1, 0)),
    wb_triangle(a, b, wb_v(0, 0, 1)),
  ]
  let samples = Array::makei(3, i => {
    index: i,
    face: faces[i],
    center: wb_v(0, 0, 0),
    normal: wb_v(0, 0, 1),
  })
  let adjacency = face_edge_midpoint_adjacency(wb_mesh_index(samples, faces~))
  assert_eq(adjacency.map(a => a.length()), [0, 0, 0])
  // two faces sharing the edge are neighbours across its midpoint
  let adjacency = face_edge_midpoint_adjacency(
    wb_mesh_index(samples[0:2].to_owned(), faces=faces[0:2].to_owned()),
  )
  assert_eq(adjacency[0].length(), 1)
  assert_eq(adjacency[0][0].0, 1)
  assert_true(adjacency[0][0].1 == wb_v(0.5, 0, 0))
}

///|
test "face error helpers" {
  let cylinder = wb_cylinder([0], wb_v(0, 0, 0), 1.0, 0.0)
  let sphere : SpherePatch = {
    face_indices: [0],
    center: wb_v(0, 0, 0),
    radius: 1.0,
    residual: 0.0,
  }
  let on_axis = wb_sample(0, wb_v(0, 0, 0), wb_v(1, 0, 0))
  let far = wb_sample(0, wb_v(2, 0, 0), wb_v(1, 0, 0))
  let on = wb_sample(0, wb_v(1, 0, 0), wb_v(1, 0, 0))
  assert_true(cylinder_face_error(on_axis, cylinder, 10.0) is None)
  assert_true(cylinder_face_error(far, cylinder, 10.0) is None)
  assert_true(sphere_face_error(on_axis, sphere, 10.0) is None)
  assert_true(sphere_face_error(far, sphere, 10.0) is None)
  assert_eq(cylinder_face_error(on, cylinder, 10.0), Some(0.0))
  assert_eq(sphere_face_error(on, sphere, 10.0), Some(0.0))
}

///|
test "grow curved patch skips zero length radials" {
  let samples = [
    wb_sample(0, wb_v(0, 0, 0), wb_v(1, 0, 0)),
    wb_sample(1, wb_v(1, 0, 0), wb_v(1, 0, 0)),
  ]
  let mesh_index = wb_mesh_index(samples, adjacency=[[], []])
  let grown = grow_cylinder_patch(
    mesh_index,
    wb_cylinder([0, 1], wb_v(0, 0, 0), 1.0, 0.25),
    [0, 1],
    10.0,
  )
  assert_true(wb_close(grown.radius, 1.0))
  assert_eq(grown.face_indices, [0, 1])
  let samples = [
    wb_sample(0, wb_v(0, 0, 0), wb_v(1, 0, 0)),
    wb_sample(1, wb_v(1, 0, 0), wb_v(-1, 0, 0)),
  ]
  let mesh_index = wb_mesh_index(samples, adjacency=[[], []])
  let grown = grow_sphere_patch(
    mesh_index,
    { face_indices: [0, 1], center: wb_v(0, 0, 0), radius: 1.0, residual: 0.5, },
    [0, 1],
    10.0,
  )
  assert_true(wb_close(grown.radius, 1.0))
  assert_true(wb_close(grown.residual, 0.0))
}

///|
test "build plane patch rejects a single face" {
  let samples = [wb_sample(0, wb_v(0, 0, 0), wb_v(0, 0, 1))]
  assert_true(build_plane_patch(wb_mesh_index(samples), [0], 1.0) is None)
  // two coplanar triangles make a plane patch spanning both
  let faces = [
    wb_triangle(wb_v(0, 0, 1), wb_v(2, 0, 1), wb_v(2, 1, 1)),
    wb_triangle(wb_v(0, 0, 1), wb_v(2, 1, 1), wb_v(0, 1, 1)),
  ]
  let samples = Array::makei(2, i => {
    index: i,
    face: faces[i],
    center: faces[i].center(),
    normal: wb_v(0, 0, 1),
  })
  let patch = build_plane_patch(wb_mesh_index(samples, faces~), [0, 1], 1.0).unwrap()
  assert_true(patch.normal == wb_v(0, 0, 1))
  assert_true(
    wb_close(patch.u_max - patch.u_min, 1.0) ||
    wb_close(patch.u_max - patch.u_min, 2.0),
  )
  let face = build_plane_face(patch)
  assert_true(wb_close(face.area(), 2.0))
  let bb = face.bounding_box()
  assert_true((bb.min - wb_v(0, 0, 1)).length() < 1.0e-9)
  assert_true((bb.max - wb_v(2, 1, 1)).length() < 1.0e-9)
  // a tilted second face is rejected
  let faces = [
    faces[0],
    wb_triangle(wb_v(0, 0, 1), wb_v(2, 1, 1), wb_v(0, 1, 3)),
  ]
  let samples = Array::makei(2, i => {
    index: i,
    face: faces[i],
    center: faces[i].center(),
    normal: faces[i].normal_at(),
  })
  assert_true(
    build_plane_patch(wb_mesh_index(samples, faces~), [0, 1], 1.0) is None,
  )
}

///|
test "merge equivalent cylinders" {
  // every radial is zero: the merged group is dropped
  let mesh_index = wb_mesh_index([wb_sample(0, wb_v(0, 0, 0), wb_v(1, 0, 0))])
  let patches = [
    wb_cylinder([0], wb_v(0, 0, 0), 1.0, 0.1),
    wb_cylinder([0], wb_v(0, 0, 0), 1.0, 0.2),
  ]
  assert_eq(merge_equivalent_cylinders(mesh_index, patches, 10.0).length(), 0)
  let mesh_index = wb_mesh_index([
    wb_sample(0, wb_v(1, 0, 0), wb_v(1, 0, 0)),
    wb_sample(1, wb_v(0, 1, 0), wb_v(0, 1, 0)),
  ])
  let patches = [
    wb_cylinder([0], wb_v(0, 0, 0), 1.0, 0.1),
    wb_cylinder([1], wb_v(0, 0, 0), 1.0, 0.2),
  ]
  let merged = merge_equivalent_cylinders(mesh_index, patches, 10.0)
  assert_eq(merged.length(), 1)
  assert_eq(merged[0].face_indices, [0, 1])
  assert_true(wb_close(merged[0].radius, 1.0))
  // a different radius stays separate
  let patches = [
    wb_cylinder([0], wb_v(0, 0, 0), 1.0, 0.1),
    wb_cylinder([1], wb_v(0, 0, 0), 2.0, 0.2),
  ]
  assert_eq(merge_equivalent_cylinders(mesh_index, patches, 10.0).length(), 2)
}

///|
test "fit local cylinder" {
  let parallel = Array::makei(4, i => {
    wb_sample(i, wb_v(i.to_double(), 0, 0), wb_v(1, 0, 0))
  }) catch {
    _ => []
  }
  assert_true(fit_local_cylinder(parallel, 10.0) is None)
  // build123d test_fit_local_cylinder_large_sample_set
  let samples = []
  for index in 0..<96 {
    let angle = 2.0 * @math.PI * index.to_double() / 96.0
    let x = @math.cos(angle)
    let y = @math.sin(angle)
    let z = -1.0 + 2.0 * (index % 12).to_double() / 11.0
    samples.push(wb_sample(index, wb_v(x, y, z), wb_v(x, y, 0)))
  }
  let patch = fit_local_cylinder(samples, 10.0).unwrap()
  assert_true(
    wb_close(patch.axis_direction.dot(wb_v(0, 0, 1)), 1.0, tol=1.0e-2),
  )
  assert_true(wb_close(patch.radius, 1.0, tol=1.0e-2))
  assert_eq(patch.normal_sign, 1)
  // inward normals flip the sign; a radius beyond the shape is rejected
  let inward = samples.map(s => { ..s, normal: -s.normal, })
  assert_eq(fit_local_cylinder(inward, 10.0).unwrap().normal_sign, -1)
  let big = samples.map(s => { ..s, center: s.center.multiply(20.0), })
  assert_true(fit_local_cylinder(big, 10.0) is None)
}

///|
test "fit local sphere" {
  assert_true(fit_local_sphere([], 10.0) is None)
  // collinear and coplanar samples are rank deficient
  let line = Array::makei(4, i => {
    wb_sample(i, wb_v(i.to_double(), 0, 0), wb_v(1, 0, 0))
  }) catch {
    _ => []
  }
  assert_true(fit_local_sphere(line, 10.0) is None)
  let large_radius = [
    wb_sample(0, wb_v(25, 0, 0), wb_v(1, 0, 0)),
    wb_sample(1, wb_v(-25, 0, 0), wb_v(-1, 0, 0)),
    wb_sample(2, wb_v(0, 25, 0), wb_v(0, 1, 0)),
    wb_sample(3, wb_v(0, -25, 0), wb_v(0, -1, 0)),
    wb_sample(4, wb_v(0, 0, 25), wb_v(0, 0, 1)),
  ]
  assert_true(fit_local_sphere(large_radius, 10.0) is None)
  // samples on a sphere about (1, 2, 3) of radius 2
  let c = wb_v(1, 2, 3)
  let dirs = [
    wb_v(1, 0, 0),
    wb_v(0, 1, 0),
    wb_v(0, 0, 1),
    wb_v(-1, 0, 0),
    wb_v(1, 1, 1).normalized(),
    wb_v(-1, 1, -1).normalized(),
  ]
  let samples = Array::makei(dirs.length(), i => {
    wb_sample(i, c + dirs[i].multiply(2.0), dirs[i])
  }) catch {
    _ => []
  }
  let sphere = fit_local_sphere(samples, 10.0).unwrap()
  assert_true((sphere.center - c).length() < 1.0e-9)
  assert_true(wb_close(sphere.radius, 2.0, tol=1.0e-9))
  assert_eq(sphere.face_indices, [0, 1, 2, 3, 4, 5])
  // tangential normals fail the normal check
  let bad = samples.map(s => {
    ..s,
    normal: s.normal.cross(wb_v(0.3, 0.5, 0.8)).normalized(),
  }) catch {
    _ => []
  }
  assert_true(fit_local_sphere(bad, 10.0) is None)
  // so a cylinder patch of these samples looks spherical
  let cylinder = wb_cylinder([0, 1, 2, 3], wb_v(0, 0, 0), 1.0, 1.0)
  assert_true(cylinder_patch_looks_spherical(samples, cylinder, 10.0))
  assert_true(!cylinder_patch_looks_spherical(line, cylinder, 10.0))
}

///|
test "suppress duplicate spheres" {
  let patches : Array[SpherePatch] = [
    { face_indices: [0, 1], center: wb_v(0, 0, 0), radius: 1.0, residual: 0.2, },
    {
      face_indices: [0, 1],
      center: wb_v(0.01, 0, 0),
      radius: 1.01,
      residual: 0.1,
    },
  ]
  let kept = suppress_duplicate_spheres(patches, 0.1)
  assert_eq(kept.length(), 1)
  assert_eq(kept[0].residual, 0.1)
  // far apart centres are kept
  let patches : Array[SpherePatch] = [
    { face_indices: [0, 1], center: wb_v(0, 0, 0), radius: 1.0, residual: 0.2, },
    { face_indices: [0, 1], center: wb_v(1, 0, 0), radius: 1.0, residual: 0.1, },
  ]
  assert_eq(suppress_duplicate_spheres(patches, 0.1).length(), 2)
}

///|
test "validate bounded cylinder" {
  let mesh = wb_mesh(@topology.Solid::make_cylinder(1, 2))
  let mesh_index = MeshIndex::from_shape(mesh)
  let side = mesh_index.samples
    .filter(s => s.normal.z.abs() < 1.0e-6)
    .map(s => s.index)
  assert_true(side.length() > 10)
  let patch = wb_cylinder(side, wb_v(0, 0, 0), 1.0, 0.0)
  assert_true(validate_bounded_cylinder(patch, mesh_index.face_set(side), 10.0))
  // a sector of the side is still a bounded cylinder; the wrong radius, or
  // too few vertices, is rejected
  let faces = mesh_index.face_set(side)
  assert_true(validate_bounded_cylinder(patch, faces[0:5].to_owned(), 10.0))
  let wrong = { ..patch, radius: 1.5, }
  assert_true(
    !validate_bounded_cylinder(wrong, mesh_index.face_set(side), 10.0),
  )
  assert_true(!validate_bounded_cylinder(patch, faces[0:2].to_owned(), 10.0))
}

///|
test "cylinder like face indices" {
  let mesh = wb_mesh(@topology.Solid::make_cylinder(1, 2))
  let mesh_index = MeshIndex::from_shape(mesh)
  let side = mesh_index.samples
    .filter(s => s.normal.z.abs() < 1.0e-6)
    .map(s => s.index)
  // on this coarse mesh each side triangle has one finite neighbour radius
  // (the centres across a quad's diagonal are collinear with its midpoint),
  // so none is classified as cylinder-like; with the caps allowed, the
  // triangles at the rim get a second, larger estimate
  let adjacency = face_edge_midpoint_adjacency(mesh_index)
  let signature = face_radius_signature(adjacency, mesh_index, side[0], side)
  assert_eq(signature.length(), 2)
  assert_true(signature[1].is_inf())
  assert_eq(cylinder_like_face_indices(mesh_index, side), [])
  let all = mesh_index.all_indices()
  let like = cylinder_like_face_indices(mesh_index, all)
  for i in like {
    let sig = face_radius_signature(adjacency, mesh_index, i, all).filter(v => {
      !v.is_inf()
    })
    assert_true(sig.length() >= 2)
  }
}

///|
test "detect primitives of a single face" {
  // build123d test_detect_primitives_empty_sort_pair_path, unmocked
  let face = @topology.Face::make_rect(1, 1)
  let (primitives, leftovers, code) = detect_primitives(face)
  assert_eq(primitives.length(), 0)
  assert_eq(leftovers.length(), 1)
  assert_true(leftovers.at(0).is_same(face))
  assert_eq(code, [])
}

///|
test "shape to code" {
  // a rectangle in the XY plane
  let face = @topology.Face::make_rect(2, 1)
  let line = shape_to_code(face)
  assert_eq(
    line.expr,
    "@build123d.Rectangle(2.0, 1.0, align=Some((@enums.Align::Min, @enums.Align::Min))).at(@build123d.Pos(x=-1.0, y=-0.5)).at(@geometry.Plane::xy()).face()",
  )
  assert_eq(line.key_name, "Plane.XY")
  // a cylinder off the axis-aligned planes is placed by its location
  let cylinder = @topology.Solid::make_cylinder(1, 2)
    .moved(@geometry.Location::new(orientation=wb_v(30, 0, 0)))
    .faces()
    .to_array()
    .filter(f => f.geom_type() == Cylinder)[0]
  let line = shape_to_code(cylinder)
  assert_eq(line.key_name, "Location")
  assert_true(line.expr.contains(".moved(@geometry.Location::new("))
  // a sphere sorts last
  let sphere = @topology.Solid::make_sphere(1.5)
    .moved(@geometry.Location::new(position=wb_v(1, 2, 3)))
    .faces()
    .at(0)
  let line = shape_to_code(sphere)
  assert_eq(
    line.expr,
    "@build123d.Sphere(1.5).at(@build123d.Pos(x=1.0, y=2.0, z=3.0)).faces().at(0)",
  )
  assert_eq(line.key_name, "ZZZ")
  assert_true(lex_compare("Plane.ZY", "ZZZ") < 0)
  assert_true(lex_compare("Location", "Plane.XY") < 0)
}
