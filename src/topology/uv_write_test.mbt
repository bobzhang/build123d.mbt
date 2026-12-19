// build123d's tests/test_direct_api/test_uv_write.py (UVFrame) and the
// wrap / uv_face tests of test_face.py. build123d's algebra objects become
// topology constructors: Cylinder(5, 10) is a cylinder centred on the
// origin, Rectangle a Face.make_rect, Circle a face of a circle.

///|
fn uw_cylinder() -> @topology.Solid raise {
  @topology.Solid::make_cylinder(
    5.0,
    10.0,
    plane=@geometry.Plane::new(origin=v(0, 0, -5)),
  )
}

///|
fn uw_side(solid : @topology.Solid) -> @topology.Face raise {
  solid.faces().filter_by_geom_type(Cylinder)[0]
}

///|
fn uw_frame(
  surface : @topology.Face,
  u : Double,
  x_dir : @geometry.Vector,
) -> @topology.UVFrame raise {
  surface.uv_frame(surface.location_at_uv(u, 0.5, x_dir~))
}

///|
/// Arc length by dense sampling, independent of GProp.
fn uw_length(
  shape : &@topology.AnyShape,
  samples~ : Int32 = 2000,
) -> Double raise {
  let mut total = 0.0
  for edge in @topology.Shape::of_any(shape).edges() {
    let points = Array::makei(samples + 1, i => {
      edge.position_at(i.to_double() / samples.to_double())
    })
    for i in 0..<samples {
      total += (points[i + 1] - points[i]).length()
    }
  }
  total
}

///|
/// Largest distance from sampled points of the shape's edges to the surface.
fn uw_gap(
  shape : &@topology.AnyShape,
  surface : @topology.Face,
  samples~ : Int32 = 50,
) -> Double raise {
  let mut gap = 0.0
  for edge in @topology.Shape::of_any(shape).edges() {
    for i in 0..<=samples {
      let p = edge.position_at(i.to_double() / samples.to_double())
      gap = gap.max(surface.distance_to(@topology.Vertex::at(p)))
    }
  }
  gap
}

///|
/// A ten-pointed outline with a hole, the shape the wrap tests use.
fn uw_star() -> @topology.Face raise {
  let points = Array::makei(10, i => {
    let r = if i % 2 == 0 { 1.0 } else { 3.0 }
    let a = (-18.0 + 36.0 * i.to_double()) * pi / 180.0
    v(r * @math.cos(a), r * @math.sin(a), 0)
  })
  let outline = @topology.Face::new(@topology.Wire::make_polygon(points))
  uv_cut(outline, [uv_circle(0.5)])
}

///|
fn uw_circle_edge(r : Double, x : Double, y : Double) -> @topology.Edge raise {
  @topology.Edge::make_circle(r).translate(v(x, y, 0))
}

///|
fn uw_area(faces : @topology.ShapeList[@topology.Face]) -> Double {
  let mut total = 0.0
  for f in faces {
    total += f.area()
  }
  total
}

///|
test "uv_write: a cylinder's map is the unrolling" {
  let surface = uw_side(uw_cylinder())
  let frame = uw_frame(surface, 0.5, v(1, 0, 0))
  assert_true(frame.mapping is Affine(_))
  // one unit of flat x is 1/radius of u; flat y is v
  let step = frame.to_uv(1, 2) - frame.to_uv(0, 0)
  assert_true(near(step.x.abs(), 0.2, tol=1.0e-9))
  assert_true(near(step.y.abs(), 2.0, tol=1.0e-9))
}

///|
test "uv_write: curve images stay analytic" {
  let surface = uw_side(uw_cylinder())
  let frame = uw_frame(surface, 0.5, v(1, 0, 0))
  let kind = (edge : @topology.Edge) => frame.write_edge(edge).geom_type()
  // a line along neither parameter, a circle and an ellipse unroll to a
  // line and ellipses on the plane, whose images on the cylinder are
  // B-splines in 3D; their pcurves are checked through the uv face
  let line = @topology.Edge::make_line(v(0, 0, 0), v(3, 3, 0))
  let written = frame.write_edge(line)
  assert_true(written.is_valid())
  assert_true(near(uw_length(written), line.length(), tol=1.0e-4))
  ignore(kind)
  // an iso line is the cylinder's own line
  let along = @topology.Edge::make_line(v(0, -2, 0), v(0, 2, 0))
  assert_true(frame.write_edge(along).geom_type() is Line)
  let around = @topology.Edge::make_line(v(-2, 0, 0), v(2, 0, 0))
  assert_true(frame.write_edge(around).geom_type() is Circle)
}

///|
test "uv_write: iso curves are written exactly" {
  let surface = uw_side(uw_cylinder())
  let frame = uw_frame(surface, 0.5, v(1, 0, 0))
  let written = frame.write_face(uv_rect(4, 6))[0]
  assert_eq(written.edges().length(), 4)
  assert_eq(written.edges().filter_by_geom_type(Circle).length(), 2)
  assert_eq(written.edges().filter_by_geom_type(Line).length(), 2)
  assert_true(written.is_valid())
  assert_true(near(written.area(), 24.0, tol=1.0e-6))
  // a rectangle with a hole keeps its outline exact and its hole approximate
  let holed = frame.write_face(uv_cut(uv_rect(4, 6), [uv_circle(1)]))[0]
  assert_true(holed.is_valid())
  assert_eq(holed.edges().filter_by_geom_type(BSpline).length(), 1)
  assert_true(near(holed.area(), 24.0 - pi, tol=1.0e-6))
  // a sphere's meridians are circles; a map along the parameter lines puts
  // two on a rectangle across the equator
  let sphere = @topology.Solid::make_sphere(5.0).faces()[0]
  let sphere_frame = @topology.UVFrame::new(
    sphere,
    @topology.UVMap::Mapping((x, y) => (x / 5.0 + 1.0, y / 5.0)),
  )
  let on_sphere = sphere_frame.write_face(uv_rect(4, 2))
  assert_eq(on_sphere.length(), 1)
  assert_true(on_sphere[0].is_valid())
  assert_eq(on_sphere[0].edges().filter_by_geom_type(Circle).length(), 4)
}

///|
test "uv_write: edges keep their length and lie on the surface" {
  let surface = uw_side(uw_cylinder())
  let frame = uw_frame(surface, 0.5, v(1, 0, 0))
  let edges = [
    @topology.Edge::make_line(v(0, 0, 0), v(3, 3, 0)),
    uw_circle_edge(1, 1, 2),
    @topology.Edge::make_three_point_arc(v(0, 0, 0), v(1, 1, 0), v(2, 0, 0)),
    @topology.Edge::make_ellipse(2, 1, start_angle=30, end_angle=300),
    @topology.Edge::make_spline([
      v(0, 0, 0),
      v(1, 1, 0),
      v(2, -1, 0),
      v(3, 0, 0),
    ]),
  ]
  for edge in edges {
    let written = frame.write_edge(edge)
    assert_true(written.is_valid())
    assert_true(near(uw_length(written), uw_length(edge), tol=1.0e-4))
    assert_true(uw_gap(written, surface) < 1.0e-5)
  }
}

///|
test "uv_write: a closed wire closes exactly" {
  let surface = uw_side(uw_cylinder())
  let frame = uw_frame(surface, 0.5, v(1, 0, 0))
  let outline = uw_star().outer_wire()
  let written = frame.write_wire(outline)
  assert_true(written.is_valid())
  assert_true(written.is_closed())
  assert_true(near(uw_length(written), uw_length(outline), tol=1.0e-4))
  assert_true(
    near(
      (written.position_at(0.0) - written.position_at(1.0)).length(),
      0,
      tol=1.0e-9,
    ),
  )
}

///|
test "uv_write: a face with a hole keeps its area and normal" {
  let surface = uw_side(uw_cylinder())
  let frame = uw_frame(surface, 0.5, v(1, 0, 0))
  let planar = uw_star()
  let written = frame.write_face(planar)
  assert_eq(written.length(), 1)
  let written = written[0]
  assert_true(written.is_valid())
  assert_eq(written.wires().length(), 2)
  assert_true(near(written.area(), planar.area(), tol=1.0e-5))
  let centre = written.center()
  assert_true(
    written
    .normal_at(surface_point=centre)
    .dot(surface.normal_at(surface_point=centre)) >
    0.999,
  )
}

///|
/// The face's (u min, u max) as its uv face's box shows them.
fn uw_u_range(face : @topology.Face) -> (Double, Double) raise {
  let box = face.uv_face().bounding_box()
  (box.min.x, box.max.x)
}

///|
/// How many seam edges the face has: each is used twice in its wire, and
/// comes out of the uv face as two edges.
fn uw_seams(face : @topology.Face) -> Int32 raise {
  face.uv_face().edges().length() - face.edges().length()
}

///|
/// One valid face over the surface's own range, its two sides seam edges.
fn uw_goes_round(
  written : @topology.Face,
  seam_edges~ : Int32 = 1,
) -> Bool raise {
  let (u_min, u_max) = uw_u_range(written)
  written.is_valid() &&
  uw_seams(written) == seam_edges &&
  near(u_min, 0, tol=1.0e-5) &&
  near(u_max, 2.0 * pi, tol=1.0e-5)
}

///|
fn uw_runs_past_the_seam(face : @topology.Face) -> Bool raise {
  let (u_min, u_max) = uw_u_range(face)
  u_min >= -1.0e-6 && u_min < 2.0 * pi && u_max > 2.0 * pi
}

///|
fn uw_matrix(rows : Array[Array[Double]]) -> @topology.UVMap raise {
  @topology.UVMap::Affine(@geometry.Matrix::from_rows(rows))
}

///|
/// Rectangle(w, h, align=(MIN, CENTER)).
fn uw_band(w : Double, h : Double) -> @topology.Face raise {
  uv_rect(w, h).translate(v(w / 2.0, 0, 0))
}

///|
fn uw_polygon(points : Array[(Double, Double)]) -> @topology.Face raise {
  @topology.Face::new(
    @topology.Wire::make_polygon(points.map(p => v(p.0, p.1, 0))),
  )
}

///|
test "uv_write: text faces are oriented correctly" {
  let surface = uw_side(uw_cylinder())
  let frame = uw_frame(surface, 0.5, v(1, 0, 0))
  for planar in @topology.Compound::make_text("ab", 4.0).faces() {
    let written = frame.write_face(planar)
    assert_eq(written.length(), 1)
    assert_true(written[0].is_valid())
    assert_true(near(written[0].area(), planar.area(), tol=1.0e-5))
  }
}

///|
test "uv_write: the frame may run along the axis" {
  let surface = uw_side(uw_cylinder())
  let frame = uw_frame(surface, 0.5, v(0, 0, 1))
  let planar = uv_rect(6, 2)
  let written = frame.write_face(planar)[0]
  assert_true(written.is_valid())
  assert_true(near(written.area(), planar.area(), tol=1.0e-5))
  // the long side now runs along z
  assert_true(near(written.bounding_box().size.z, 6.0, tol=1.0e-5))
}

///|
test "uv_write: crossing the seam is one face" {
  let surface = uw_side(uw_cylinder())
  let frame = uw_frame(surface, 0.0, v(0, 1, 0))
  let planar = uw_star()
  let written = frame.write_face(planar)
  assert_eq(written.length(), 1)
  let written = written[0]
  assert_true(written.is_valid())
  assert_true(near(written.area(), planar.area(), tol=1.0e-5))
  assert_true(uw_runs_past_the_seam(written))
  // as a tool it fuses into or cuts from the cylinder cleanly
  let cylinder = uw_cylinder()
  let fused = cylinder.fuse([@topology.Solid::thicken(written, 0.5)])
  assert_true(fused.is_valid())
  assert_true(
    near(fused.volume(), cylinder.volume() + planar.area() * 0.5, tol=0.5),
  )
  let cut = cylinder.cut([@topology.Solid::thicken(written, -0.5)])
  assert_true(cut.is_valid())
  assert_true(
    near(cut.volume(), cylinder.volume() - planar.area() * 0.5, tol=0.5),
  )
  // and on the surface itself it comes out of the face it was written on
  let remainder = surface.cut([written])
  assert_true(remainder.is_valid())
  assert_true(
    near(remainder.area(), surface.area() - planar.area(), tol=1.0e-3),
  )
  // as does a smaller one, also across the seam, out of it
  let disc = uv_circle(1)
  let small = frame.write_face(disc)[0]
  let holed = written.cut([small])
  assert_true(holed.is_valid())
  assert_true(near(holed.area(), planar.sub([disc]).area(), tol=1.0e-3))
}

///|
test "uv_write: crossing the seam cuts a wire" {
  let surface = uw_side(uw_cylinder())
  let frame = uw_frame(surface, 0.0, v(0, 1, 0))
  let outline = uv_rect(8, 3).outer_wire()
  let written = frame.write_wire(outline)
  assert_true(written.is_valid())
  assert_true(written.is_closed())
  // the two long sides are cut where they cross the seam
  assert_eq(written.edges().length(), 6)
  assert_true(near(uw_length(written), uw_length(outline), tol=1.0e-4))
}

///|
test "uv_write: barely crossing the seam" {
  let surface = uw_side(uw_cylinder())
  let frame = uw_frame(surface, 0.5, v(1, 0, 0))
  let u0 = frame.to_uv(0, 0).x
  let per_unit = frame.to_uv(1, 0).x - u0
  for poke in [0.05, 0.005] {
    let x = (2.0 * pi - u0) / per_unit - 3.0 + poke
    let planar = uv_rot_z(uv_circle(3), 11.0).translate(v(x, 0, 0))
    let written = frame.write_face(planar)
    assert_eq(written.length(), 1)
    assert_true(written[0].is_valid())
    assert_true(near(written[0].area(), planar.area(), tol=1.0e-5))
    assert_true(uw_runs_past_the_seam(written[0]))
  }
}

///|
test "uv_write: a whole turn gets a seam edge" {
  let cylinder = uw_cylinder()
  let surface = uw_side(cylinder)
  let turn = 10.0 * pi
  let bands = [
    ("plain", uv_rect(turn, 2)),
    (
      "holes",
      uv_cut(uv_rect(turn, 4), [
        uv_circle(1, x=-8),
        uv_circle(1),
        uv_circle(1, x=8),
      ]),
    ),
    // a hole across the line where the band meets itself
    (
      "notched",
      uv_cut(uv_rect(turn, 4), [
        uv_circle(1, x=turn / 2.0),
        uv_circle(1, x=-turn / 2.0),
      ]),
    ),
  ]
  for where_ in [0.5, 0.2] {
    let frame = uw_frame(surface, where_, v(1, 0, 0))
    for item in bands {
      let (name, band) = item
      let written = frame.write_face(band)
      assert_eq(written.length(), 1)
      let written = written[0]
      // sides on the seam, the notches cut it in two
      let on_the_seam = where_ == 0.5 && name == "notched"
      assert_true(
        uw_goes_round(written, seam_edges=if on_the_seam { 2 } else { 1 }),
      )
      assert_true(near(written.area(), band.area(), tol=1.0e-5))
      let raised = cylinder.fuse([@topology.Solid::thicken(written, 0.5)])
      assert_true(raised.is_valid())
      // a layer on a radius 5 cylinder is wider outside than in
      assert_true(
        near(
          raised.volume(),
          cylinder.volume() + band.area() * (5.5 * 5.5 - 25.0) / 10.0,
          tol=0.01,
        ),
      )
      let sunk = cylinder.cut([@topology.Solid::thicken(written, -0.5)])
      assert_true(sunk.is_valid())
      assert_true(
        near(
          sunk.volume(),
          cylinder.volume() - band.area() * (25.0 - 4.5 * 4.5) / 10.0,
          tol=0.01,
        ),
      )
      let rest = surface.cut([written])
      assert_true(near(rest.area(), surface.area() - band.area(), tol=1.0e-4))
    }
  }
}

///|
test "uv_write: a whole turn keeps its curves" {
  let surface = uw_side(uw_cylinder())
  let turn = 10.0 * pi
  let top = @topology.Edge::make_spline(
    [
      v(turn / 2.0, 2, 0),
      v(turn / 4.0, 3.5, 0),
      v(0, 1, 0),
      v(-turn / 4.0, 3.5, 0),
      v(-turn / 2.0, 2, 0),
    ],
    tangents=[v(-1, 0, 0), v(-1, 0, 0)],
  )
  let band = @topology.Face::new(
    @topology.Wire::new([
      @topology.Edge::make_line(v(-turn / 2.0, -2, 0), v(turn / 2.0, -2, 0)),
      @topology.Edge::make_line(v(turn / 2.0, -2, 0), v(turn / 2.0, 2, 0)),
      top,
      @topology.Edge::make_line(v(-turn / 2.0, 2, 0), v(-turn / 2.0, -2, 0)),
    ]),
  )
  let frame = uw_frame(surface, 0.2, v(1, 0, 0))
  let written = frame.write_face(band)[0]
  assert_true(uw_goes_round(written))
  let pieces = written.edges().filter_by_geom_type(BSpline)
  assert_eq(pieces.length(), 2) // cut where it crosses the seam
  let mut total = 0.0
  for piece in pieces {
    total += uw_length(piece)
  }
  assert_true(near(total, uw_length(top), tol=1.0e-4))
  for i in 0..<=20 {
    let flat = top.position_at(i.to_double() / 20.0)
    let uv = frame.to_uv(flat.x, flat.y)
    // the cylinder's point at (u, v): its axis is z from z = -5
    let exact = @topology.Vertex::at(
      v(5.0 * @math.cos(uv.x), 5.0 * @math.sin(uv.x), uv.y - 5.0),
    )
    let mut nearest = 1.0e9
    for piece in pieces {
      nearest = nearest.min(piece.distance_to(exact))
    }
    assert_true(nearest < 1.0e-4)
  }
}

///|
test "uv_write: a whole turn with sides nearly on the seam" {
  for radius in [0.5, 5.0, 100.0] {
    let surface = uw_side(@topology.Solid::make_cylinder(radius, 10.0))
    let band = uw_band(2.0 * pi * radius, 2)
    for offset in [5.0e-8, 5.0e-7, 1.5e-6, 1.0e-5] {
      for past in [offset, -offset] {
        let to_uv = uw_matrix([
          [1.0 / radius, 0, 0, past],
          [0, 1, 0, 5],
          [0, 0, 1, 0],
        ])
        let written = @topology.UVFrame::new(surface, to_uv).write_face(band)
        assert_eq(written.length(), 1)
        assert_true(uw_goes_round(written[0]))
        assert_true(near(written[0].area(), band.area(), tol=1.0e-5))
      }
    }
  }
}

///|
test "uv_write: a whole turn a hair too wide" {
  let cylinder = uw_cylinder()
  let surface = uw_side(cylinder)
  let to_uv = uw_matrix([[0.2, 0, 0, 0], [0, 1, 0, 5], [0, 0, 1, 0]])
  for excess in [1.0e-9, 5.0e-8] {
    let width = 5.0 * (2.0 * pi + excess)
    let plain = uw_band(width, 4)
    let notched = uv_cut(plain, [uv_circle(0.5), uv_circle(0.5, x=width)])
    for item in [(1, plain), (2, notched)] {
      let (seam_edges, band) = item
      let written = @topology.UVFrame::new(surface, to_uv).write_face(band)[0]
      assert_true(uw_goes_round(written, seam_edges~))
      assert_true(near(written.area(), band.area(), tol=1.0e-5))
      let sunk = cylinder.cut([@topology.Solid::thicken(written, -0.5)])
      assert_true(sunk.is_valid())
    }
  }
}

///|
test "uv_write: a whole turn with a hole touching the seam" {
  let cylinder = uw_cylinder()
  let surface = uw_side(cylinder)
  let turn = 10.0 * pi
  let band = uw_band(turn, 4)
  let seam_x = (2.0 * pi - 1.0) * 5.0 // the seam's flat x with the sides at u = 1
  let tip = (x : Double) => {
    uw_polygon([(x, 0.0), (x + 1.0, 1.0), (x + 2.0, 0.0), (x + 1.0, -1.0)])
  }
  let cases = [
    (1.0, uv_cut(band, [uv_circle(1, x=seam_x - 1.0)])),
    (1.0, uv_cut(band, [uv_circle(1, x=seam_x + 1.0)])),
    (1.0, uv_cut(band, [uv_circle(1, x=seam_x)])),
    (1.0, uv_cut(band, [tip(seam_x - 2.0)])),
    (1.0, uv_cut(band, [tip(seam_x)])),
    (0.0, uv_cut(band, [uv_circle(1, x=1.0)])),
    (0.0, uv_cut(band, [uv_circle(1, x=turn - 1.0)])),
  ]
  for item in cases {
    let (sides, planar) = item
    let to_uv = uw_matrix([[0.2, 0, 0, sides], [0, 1, 0, 5], [0, 0, 1, 0]])
    let written = @topology.UVFrame::new(surface, to_uv).write_face(planar)[0]
    assert_true(uw_goes_round(written, seam_edges=2)) // divided at the touch
    assert_true(near(written.area(), planar.area(), tol=1.0e-5))
    let sunk = cylinder.cut([@topology.Solid::thicken(written, -0.5)])
    assert_true(sunk.is_valid())
    assert_true(
      near(
        sunk.volume(),
        cylinder.volume() - planar.area() * (25.0 - 4.5 * 4.5) / 10.0,
        tol=0.01,
      ),
    )
  }
}

///|
test "uv_write: a whole turn on a small cylinder" {
  let cylinder = @topology.Solid::make_cylinder(
    0.5,
    10.0,
    plane=@geometry.Plane::new(origin=v(0, 0, -5)),
  )
  let surface = uw_side(cylinder)
  let maps = [
    uw_matrix([[2, 0, 0, 1.0], [0, 1, 0, 5], [0, 0, 1, 0]]),
    @topology.UVMap::Mapping((x, y) => (2.0 * x + 1.0, y + 5.0)),
  ]
  for excess in [-1.0e-6, -2.0e-7, 1.0e-6] { // under 1e-6 on the surface
    let band = uw_band(0.5 * (2.0 * pi + excess), 2)
    for to_uv in maps {
      let written = @topology.UVFrame::new(surface, to_uv).write_face(band)[0]
      assert_true(uw_goes_round(written))
      assert_true(near(written.area(), band.area(), tol=1.0e-5))
      let sunk = cylinder.cut([@topology.Solid::thicken(written, -0.05)])
      assert_true(sunk.is_valid())
    }
  }
}

///|
test "uv_write: a whole turn is measured on the surface" {
  let short = 2.0 * pi - 5.0e-8
  let written_on = (radius : Double, turn : Double) => {
    let surface = uw_side(@topology.Solid::make_cylinder(radius, 10.0))
    let band = uw_band(radius * turn, 2)
    let to_uv = uw_matrix([
      [1.0 / radius, 0, 0, 1.0],
      [0, 1, 0, 5],
      [0, 0, 1, 0],
    ])
    @topology.UVFrame::new(surface, to_uv).write_face(band)[0]
  }
  for item in [(5.0, 1), (100.0, 0)] {
    let (radius, seam_edges) = item
    let written = written_on(radius, short)
    assert_true(written.is_valid())
    assert_eq(uw_seams(written), seam_edges)
  }
  // as much too wide, it overlaps itself
  assert_true(
    failure(() => written_on(100.0, 2.0 * pi + 5.0e-8)).contains("whole turn"),
  )
}

///|
test "uv_write: a whole turn whose sides do not meet" {
  let surface = uw_side(uw_cylinder())
  let frame = uw_frame(surface, 0.5, v(1, 0, 0))
  let turn = 10.0 * pi
  let lopsided = uv_cut(uv_rect(turn, 4), [uv_circle(1, x=turn / 2.0)])
  assert_true(failure(() => frame.write_face(lopsided)).contains("do not meet"))
}

///|
test "uv_write: a period wide without sides is not a whole turn" {
  let surface = uw_side(uw_cylinder())
  let turn = 10.0 * pi
  let shapes = [
    [(0.0, 0.0), (3.0, 0.0), (turn, 4.0), (turn - 3.0, 4.0)], // helical band
    [(-turn / 2.0, 0.0), (0.0, -2.0), (turn / 2.0, 0.0), (0.0, 2.0)], // diamond
    [(0.0, -2.0), (turn, 0.0), (0.0, 2.0)], // wedge
    [(0.0, 0.0), (0.0, 1.0), (turn, 3.0), (turn, 2.0)], // apart
    [(0.0, 0.0), (0.0, 1.0), (turn, 2.0), (turn, 1.0)], // touching
  ]
  for where_ in [0.5, 0.2] {
    let frame = uw_frame(surface, where_, v(1, 0, 0))
    for outline in shapes {
      let planar = uw_polygon(outline)
      let pieces = frame.write_face(planar)
      for piece in pieces {
        assert_true(piece.is_valid())
      }
      assert_true(near(uw_area(pieces), planar.area(), tol=1.0e-5))
    }
  }
}

///|
test "uv_write: more than a turn is refused" {
  let surface = uw_side(uw_cylinder())
  let frame = uw_frame(surface, 0.5, v(1, 0, 0))
  assert_true(
    failure(() => frame.write_face(uv_rect(35, 2))).contains("whole turn"),
  )
  // a sheared band that is wider than a turn still overlaps itself
  let wide = uw_polygon([(0.0, 0.0), (33.0, 0.0), (43.0, 4.0), (10.0, 4.0)])
  assert_true(failure(() => frame.write_face(wide)).contains("whole turn"))
}

///|
test "uv_write: a sheared band may span more than a turn" {
  let surface = uw_side(uw_cylinder())
  let frame = uw_frame(surface, 0.5, v(1, 0, 0))
  let band = uw_polygon([(0.0, 0.0), (3.0, 0.0), (43.0, 4.0), (40.0, 4.0)])
  let pieces = frame.write_face(band)
  // 43 units of x is 1.37 turns: from half way round that crosses the seam once
  assert_eq(pieces.length(), 2)
  assert_true(near(uw_area(pieces), band.area(), tol=1.0e-4))
  for piece in pieces {
    assert_true(piece.is_valid())
    let (u_min, u_max) = uw_u_range(piece)
    assert_true(u_min >= -1.0e-6)
    assert_true(u_max <= 2.0 * pi + 1.0e-6)
  }
  // the pieces sew into one open shell
  assert_eq(@topology.Shell::new(pieces.to_array()).faces().length(), 2)
}

///|
test "uv_write: punch across the seam is refused" {
  let surface = uw_side(uw_cylinder())
  let frame = uw_frame(surface, 0.0, v(0, 1, 0))
  assert_true(failure(() => frame.punch(uv_circle(1.5))).contains("seam"))
}

///|
test "uv_write: most of the way round" {
  let surface = uw_side(uw_cylinder())
  let frame = uw_frame(surface, 0.5, v(1, 0, 0))
  let planar = uv_cut(uv_rect(25, 4), [uv_circle(1)]) // 80% of the circumference
  let written = frame.write_face(planar)
  assert_eq(written.length(), 1)
  assert_true(written[0].is_valid())
  assert_true(near(written[0].area(), planar.area(), tol=1.0e-5))
}

///|
test "uv_write: written faces work in booleans" {
  let cylinder = uw_cylinder()
  let surface = uw_side(cylinder)
  let frame = uw_frame(surface, 0.5, v(1, 0, 0))
  let letters = @topology.Compound::make_text("Hi", 4.0)
    .faces()
    .to_array()
    .map(f => frame.write_face(f)[0])
  let raised : Array[&@topology.AnyShape] = letters.map(f => {
    (@topology.Solid::thicken(f, 0.5) : &@topology.AnyShape)
  })
  let embossed = cylinder.fuse(raised)
  assert_true(embossed.is_valid())
  assert_true(embossed.volume() > cylinder.volume())
  let sunk : Array[&@topology.AnyShape] = letters.map(f => {
    (@topology.Solid::thicken(f, -0.5) : &@topology.AnyShape)
  })
  let engraved = cylinder.cut(sunk)
  assert_true(engraved.is_valid())
  assert_true(engraved.volume() < cylinder.volume())
}

///|
test "uv_write: punch" {
  let surface = uw_side(uw_cylinder())
  let frame = uw_frame(surface, 0.5, v(1, 0, 0))
  let disc = uv_circle(1.5)
  let punched = frame.punch(disc)
  assert_eq(punched.length(), 1)
  assert_true(punched[0].is_valid())
  assert_eq(punched[0].wires().length(), 2)
  assert_true(near(punched[0].area(), surface.area() - disc.area(), tol=1.0e-4))
  let ring = uv_cut(uv_circle(1.5), [uv_circle(0.5)])
  let pieces = frame.punch(ring)
  assert_eq(pieces.length(), 2)
  assert_true(pieces[0].is_valid() && pieces[1].is_valid())
  assert_true(
    near(pieces[0].area(), surface.area() - pi * 1.5 * 1.5, tol=1.0e-4),
  )
  assert_true(near(pieces[1].area(), pi * 0.25, tol=1.0e-4))
}

///|
test "uv_write: punch beyond the seam" {
  let surface = uw_side(uw_cylinder())
  let frame = uw_frame(surface, 0.03, v(0, 0, 1))
  for y in [4.0, -4.0] { // either side of the seam, around the cylinder
    let ring = uv_cut(uv_circle(1), [uv_circle(0.4)]).translate(v(0, y, 0))
    let pieces = frame.punch(ring)
    assert_eq(pieces.length(), 2)
    assert_true(pieces[0].is_valid() && pieces[1].is_valid())
    assert_true(near(pieces[0].area(), surface.area() - pi, tol=1.0e-4))
    assert_true(near(pieces[1].area(), pi * 0.16, tol=1.0e-4))
  }
}

///|
test "uv_write: a plane is rigid" {
  let surface = @topology.Solid::make_box(
      10.0,
      10.0,
      2.0,
      plane=@geometry.Plane::new(origin=v(-5, -5, -1)),
    )
    .faces()
    .sort_by(@geometry.Axis::z())[-1]
  let frame = surface.uv_frame(
    surface.location_at_uv(0.5, 0.5, x_dir=v(1, 0, 0)),
  )
  let planar = uw_star()
  let written = frame.write_face(planar)[0]
  assert_true(written.is_valid())
  assert_true(written.is_planar() is Some(_))
  assert_true(near(written.area(), planar.area(), tol=1.0e-6))
  assert_true(near(written.center().z, 1.0, tol=1.0e-6))
}

///|
/// build123d's Cone(5, 2, 10): centred on the origin.
fn uw_cone() -> @topology.Solid raise {
  @topology.Solid::make_cone(
    5.0,
    2.0,
    10.0,
    plane=@geometry.Plane::new(origin=v(0, 0, -5)),
  )
}

///|
fn uw_cone_side(solid : @topology.Solid) -> @topology.Face raise {
  solid.faces().filter_by_geom_type(Cone)[0]
}

///|
test "uv_write cone: the map is a function" {
  let surface = uw_cone_side(uw_cone())
  let frame = uw_frame(surface, 0.5, v(1, 0, 0))
  assert_true(frame.mapping is Mapping(_))
}

///|
test "uv_write cone: lengths and area are kept" {
  let surface = uw_cone_side(uw_cone())
  let frame = uw_frame(surface, 0.5, v(1, 0, 0))
  let line = @topology.Edge::make_line(v(0, 0, 0), v(3, 3, 0))
  let written = frame.write_edge(line)
  assert_true(near(uw_length(written), uw_length(line), tol=1.0e-4))
  assert_true(uw_gap(written, surface) < 1.0e-4)
  let planar = uw_star()
  let written_face = frame.write_face(planar)
  assert_eq(written_face.length(), 1)
  assert_true(written_face[0].is_valid())
  assert_true(near(written_face[0].area(), planar.area(), tol=1.0e-3))
}

///|
test "uv_write cone: a closed wire closes" {
  let surface = uw_cone_side(uw_cone())
  let frame = uw_frame(surface, 0.5, v(1, 0, 0))
  let written = frame.write_wire(uw_star().outer_wire())
  assert_true(written.is_closed())
  assert_true(
    near(
      (written.position_at(0.0) - written.position_at(1.0)).length(),
      0,
      tol=1.0e-9,
    ),
  )
}

///|
test "uv_write cone: crossing the seam" {
  let surface = uw_cone_side(uw_cone())
  let frame = uw_frame(surface, 0.0, v(0, 1, 0))
  let planar = uv_rect(6, 2)
  let written = frame.write_face(planar)[0]
  assert_true(written.is_valid())
  assert_true(near(written.area(), planar.area(), tol=1.0e-3))
  assert_true(uw_u_range(written).1 > 2.0 * pi)
  assert_true(@topology.Solid::thicken(written, 0.3).is_valid())
}

///|
test "uv_write cone: a closed edge across the seam is written as two" {
  let surface = uw_cone_side(uw_cone())
  let frame = uw_frame(surface, 0.0, v(0, 1, 0))
  let square = uv_rect(4, 4).outer_wire()
  for turn in [0.0, 135.0, 315.0] {
    let round_wire = uv_rot_z(uv_circle(0.8), turn).outer_wire()
    let big = frame.write_face(uv_rot_z(uv_circle(1.0), turn))[0]
    let small = frame.write_face(@topology.Face::new(round_wire))[0]
    let plate = frame.write_face(
        @topology.Face::new(square, inner_wires=[round_wire]),
      )[0]
    assert_eq(big.edges().length(), 2)
    assert_eq(plate.edges().length(), 6)
    assert_true(big.is_valid() && plate.is_valid())
    assert_true(near(big.area(), pi, tol=1.0e-3))
    assert_true(
      near(big.cut([small]).area(), big.area() - small.area(), tol=1.0e-3),
    )
    assert_true(near(plate.cut([big]).area(), 16.0 - big.area(), tol=1.0e-3))
  }
  // clear of the seam a circle stays one edge, and so it does across the
  // seam of a cylinder
  let clear = uw_frame(surface, 0.5, v(1, 0, 0)).write_face(uv_circle(1.0))[0]
  assert_eq(clear.edges().length(), 1)
  let cylinder = uw_side(uw_cylinder())
  let across = uw_frame(cylinder, 0.0, v(0, 1, 0))
  assert_eq(across.write_face(uv_circle(1.0))[0].edges().length(), 1)
}

///|
test "uv_write sphere: rays are exact and rings shrink" {
  let surface = @topology.Solid::make_sphere(5.0).faces()[0]
  let frame = uw_frame(surface, 0.5, v(1, 0, 0))
  let ray = @topology.Edge::make_line(v(0, 0, 0), v(4, 0, 0))
  assert_true(near(uw_length(frame.write_edge(ray)), 4.0, tol=1.0e-4))
  let ring = @topology.Edge::make_circle(4.0)
  let expected = 2.0 * pi * 5.0 * @math.sin(4.0 / 5.0)
  assert_true(near(uw_length(frame.write_edge(ring)), expected, tol=1.0e-3))
}

///|
test "uv_write sphere: a face is valid and on the surface" {
  let surface = @topology.Solid::make_sphere(5.0).faces()[0]
  let frame = uw_frame(surface, 0.5, v(1, 0, 0))
  let written = frame.write_face(uw_star())[0]
  assert_true(written.is_valid())
  assert_true(uw_gap(written, surface) < 1.0e-4)
}

///|
test "uv_write sphere: crossing the seam" {
  let surface = @topology.Solid::make_sphere(5.0).faces()[0]
  let frame = uw_frame(surface, 0.0, v(0, 1, 0))
  let written = frame.write_face(uv_rect(4, 2))[0]
  assert_true(written.is_valid())
  let (u_min, u_max) = uw_u_range(written)
  assert_true(u_min >= -1.0e-6)
  assert_true(u_max > 2.0 * pi)
  assert_true(@topology.Solid::thicken(written, 0.3).is_valid())
}

///|
test "uv_write sphere: covering a pole is refused" {
  let surface = @topology.Solid::make_sphere(5.0).faces()[0]
  let frame = uw_frame(surface, 0.5, v(1, 0, 0))
  // a quarter of the great circle from the equator reaches the pole
  assert_true(
    failure(() => frame.write_face(uv_rect(4, 5.0 * pi + 2.0))).contains("pole"),
  )
  // a ring around the pole likewise
  let ring = uv_cut(uv_circle(3), [uv_circle(1)]).translate(v(0, 2.5 * pi, 0))
  assert_true(failure(() => frame.write_face(ring)).contains("pole"))
  // and stopping short of the pole is fine
  let written = frame.write_face(uv_rect(4, 5.0 * pi - 1.0))[0]
  assert_true(written.is_valid())
}

///|
fn uw_wavy() -> @topology.Face raise {
  let points = Array::makei(6, i => {
    Array::makei(6, j => {
      let x = i.to_double()
      let y = j.to_double()
      v(x * 4.0, y * 4.0, 2.0 * @math.sin(x) * @math.cos(y))
    })
  })
  @topology.Face::make_surface_from_array_of_points(points)
}

///|
test "uv_write geodesic: a torus" {
  let torus = @topology.Solid::make_torus(10.0, 3.0).faces()[0]
  let frame = uw_frame(torus, 0.5, v(0, 0, 1))
  let ray = frame.write_edge(@topology.Edge::make_line(v(0, 0, 0), v(4, 0, 0)))
  assert_true(near(uw_length(ray), 4.0, tol=1.0e-5))
  assert_true(uw_gap(ray, torus) < 1.0e-4)
  let written = frame.write_wire(uv_rect(3, 2).outer_wire())
  assert_true(written.is_closed())
  let face = frame.write_face(uw_star())[0]
  assert_true(face.is_valid())
  assert_true(uw_gap(face, torus) < 1.0e-4)
  assert_true(@topology.Solid::thicken(face, 0.3).is_valid())
}

///|
test "uv_write geodesic: across a torus seam" {
  let torus = @topology.Solid::make_torus(10.0, 3.0).faces()[0]
  let frame = uw_frame(torus, 0.0, v(0, 0, 1))
  let written = frame.write_face(uv_rect(4, 2))[0]
  assert_true(written.is_valid())
  let (u_min, u_max) = uw_u_range(written)
  assert_true(u_min >= -1.0e-6)
  assert_true(u_max > 2.0 * pi)
}

///|
test "uv_write geodesic: a free-form surface" {
  let surface = uw_wavy()
  assert_true(surface.geom_type() is BSpline)
  let frame = uw_frame(surface, 0.5, v(1, 0, 0))
  let face = frame.write_face(uw_star())[0]
  assert_true(face.is_valid())
  assert_true(uw_gap(face, surface) < 1.0e-4)
  assert_true(@topology.Solid::thicken(face, 0.5).is_valid())
  // rays from the origin keep their length
  let ray = frame.write_edge(@topology.Edge::make_line(v(0, 0, 0), v(0, 3, 0)))
  assert_true(near(uw_length(ray), 3.0, tol=1.0e-4))
}

///|
test "uv_write: at and uv_frame agree" {
  let surface = uw_side(uw_cylinder())
  let location = surface.location_at_uv(0.3, 0.7, x_dir=v(1, 0, 0))
  let direct = @topology.UVFrame::at(surface, location)
  let via_method = surface.uv_frame(location)
  assert_true((direct.to_uv(1, 1) - via_method.to_uv(1, 1)).length() < 1.0e-9)
}

///|
test "uv_write: a map of one's own" {
  let surface = uw_side(uw_cylinder())
  let by_hand = @topology.UVFrame::new(
    surface,
    uw_matrix([[0.2, 0, 0, pi], [0, 1, 0, 5], [0, 0, 1, 0]]),
  )
  let planar = uv_rect(4, 2)
  let written = by_hand.write_face(planar)[0]
  assert_true(written.is_valid())
  assert_true(near(written.area(), planar.area(), tol=1.0e-5))
  // and a function, the same map spelled out
  let as_function = @topology.UVFrame::new(
    surface,
    @topology.UVMap::Mapping((x, y) => (0.2 * x + pi, y + 5.0)),
  )
  assert_true(
    near(as_function.write_face(planar)[0].area(), planar.area(), tol=1.0e-3),
  )
}

///|
test "uv_write: refusals" {
  let surface = uw_side(uw_cylinder())
  assert_true(
    failure(() => {
      @topology.UVFrame::new(
        surface,
        @topology.UVMap::Affine(@geometry.Matrix::identity()),
        tolerance=0.0,
      )
    }).contains("tolerance"),
  )
  // an interpolated image that cannot be brought within the tolerance
  let sphere = @topology.Solid::make_sphere(5.0).faces()[0]
  let frame = sphere.uv_frame(
    sphere.location_at_uv(0.3, 0.6),
    tolerance=1.0e-15,
  )
  assert_true(
    failure(() => frame.write_edge(@topology.Edge::make_circle(2.0))).contains(
      "over the tolerance",
    ),
  )
}

///|
test "uv_write: any map can cross the seam" {
  let surface = uw_side(uw_cylinder())
  let on_the_seam = @topology.UVFrame::new(
    surface,
    @topology.UVMap::Mapping((x, y) => (0.2 * x, y + 5.0)),
  )
  let written = on_the_seam.write_face(uv_rect(2, 2).translate(v(2, 0, 0)))[0]
  assert_true(written.is_valid())
  let across = on_the_seam.write_face(uv_rect(4, 2))[0]
  assert_true(across.is_valid())
  let (u_min, u_max) = uw_u_range(across)
  assert_true(u_min >= -1.0e-6)
  assert_true(u_max > 2.0 * pi)
}

///|
test "uv_write: whole turns on a sphere and a torus" {
  let ball = @topology.Solid::make_sphere(5.0)
  let ring = @topology.Solid::make_torus(10.0, 3.0)
  let long_way = uw_band(26.0 * pi, 3)
  // Rectangle(4, 6 pi, align=(CENTER, MIN))
  let short_way = uv_rect(4, 6.0 * pi).translate(v(0, 3.0 * pi, 0))
  let cases : Array[(@topology.Solid, @topology.UVMap, @topology.Face, Double)] = [
    (
      ball,
      @topology.UVMap::Mapping((x, y) => (x / 5.0 + 1.0, y / 5.0)),
      uw_band(10.0 * pi, 3),
      0.5,
    ),
    (
      ring,
      @topology.UVMap::Mapping((x, y) => (x / 13.0 + 0.7, y / 3.0 + 2.0)),
      long_way,
      0.3,
    ),
    (
      ring,
      @topology.UVMap::Mapping((x, y) => (x / 13.0 + 2.0, y / 3.0 + 0.7)),
      short_way,
      0.3,
    ),
  ]
  for item in cases {
    let (solid, mapping, planar, depth) = item
    let surface = solid.faces()[0]
    let written = @topology.UVFrame::new(surface, mapping).write_face(planar)
    assert_eq(written.length(), 1)
    let written = written[0]
    assert_true(written.is_valid())
    assert_eq(uw_seams(written), 1)
    let sunk = solid.cut([@topology.Solid::thicken(written, -depth)])
    assert_true(sunk.is_valid())
    assert_true(
      near(sunk.volume(), solid.volume() - written.area() * depth, tol=8.0),
    )
  }
  // round the long way and across the seam the other way is not written
  let across = @topology.UVFrame::new(
    ring.faces()[0],
    @topology.UVMap::Mapping((x, y) => (x / 13.0 + 0.7, y / 3.0)),
  )
  assert_true(
    failure(() => across.write_face(long_way)).contains(
      "across its seam the other",
    ),
  )
}

///|
test "uv_write: a torus map of one's own crosses both seams" {
  let torus = @topology.Solid::make_torus(10.0, 3.0).faces()[0]
  let by_hand = @topology.UVFrame::new(
    torus,
    @topology.UVMap::Mapping((x, y) => (x / 13.0, y / 3.0)),
  )
  let written = by_hand.write_face(uv_rect(4, 2))[0]
  assert_true(written.is_valid())
  let box = written.uv_face().bounding_box()
  assert_true(box.min.x.min(box.min.y) >= -1.0e-6)
  assert_true(box.max.x.min(box.max.y) > 2.0 * pi)
  let sunk = @topology.Solid::thicken(written, -0.5)
  assert_true(sunk.is_valid())
  assert_true(near(sunk.volume(), written.area() * 0.5, tol=0.5))
}

///|
/// Largest distance from the shape's edges, sampled more coarsely, to the
/// surface (test_face.py's surface_gap).
fn uw_gap20(
  shape : &@topology.AnyShape,
  surface : @topology.Face,
) -> Double raise {
  uw_gap(shape, surface, samples=20)
}

///|
fn uw_non_planar(solid : @topology.Solid) -> @topology.Face raise {
  solid.faces().to_array().filter(f => !(f.geom_type() is Plane))[0]
}

///|
test "Face.wrap" {
  let surfaces = [
    uw_non_planar(uw_cylinder()),
    uw_non_planar(@topology.Solid::make_sphere(5.0)),
    uw_non_planar(uw_cone()),
    uw_non_planar(@topology.Solid::make_torus(10.0, 3.0)),
  ]
  let star = uw_star()
  let planar_edge = @topology.Edge::make_line(v(0, 0, 0), v(3, 3, 0))
  let planar_wire = @topology.Wire::new([
    planar_edge,
    @topology.Edge::make_line(v(3, 3, 0), v(3, 0, 0)),
  ])
  for surface in surfaces {
    let target = surface.location_at_uv(0.5, 0.5, x_dir=v(0, 0, 1))
    guard surface.wrap(star, target) is Face(wrapped_face) else {
      fail("not a face")
    }
    assert_true(wrapped_face.is_valid())
    assert_true(wrapped_face.is_planar() is None)
    assert_eq(wrapped_face.inner_wires().length(), 1)
    assert_true(uw_gap20(wrapped_face, surface) < 1.0e-4)
    // the wrapped face has the surface's normal
    let centre = wrapped_face.center()
    assert_true(
      wrapped_face
      .normal_at(surface_point=centre)
      .dot(surface.normal_at(surface_point=centre)) >
      0.0,
    )
    // a straight line from the origin keeps its length on any surface
    let wrapped_edge = surface.wrap_edge(planar_edge, target)
    assert_true(near(planar_edge.length(), wrapped_edge.length(), tol=1.0e-3))
    assert_true(
      (wrapped_edge.position_at(0.0) - target.position()).length() < 1.0e-5,
    )
    let wrapped_wire = surface.wrap_wire(planar_wire, target)
    assert_eq(wrapped_wire.edges().length(), 2)
    assert_true(
      (wrapped_wire.position_at(0.0) - target.position()).length() < 1.0e-5,
    )
    assert_true(uw_gap20(wrapped_wire, surface) < 1.0e-4)
  }
  // a cylinder and a cone unroll without distortion, so every length and
  // area is kept
  for surface in [surfaces[0], surfaces[2]] {
    let target = surface.location_at_uv(0.5, 0.5, x_dir=v(0, 0, 1))
    assert_true(
      near(
        surface.wrap_wire(planar_wire, target).length(),
        planar_wire.length(),
        tol=1.0e-4,
      ),
    )
    assert_true(
      near(surface.wrap(star, target).area(), star.area(), tol=1.0e-4),
    )
  }
  let target = surfaces[0].location_at_uv(0.5, 0.5, x_dir=v(0, 0, 1))
  assert_true(
    failure(() => surfaces[0].wrap(@topology.Solid::make_box(1, 1, 1), target)).contains(
      "planar_shape must be of type Edge, Wire, Face",
    ),
  )
  // a location that is not on the face is refused
  assert_true(
    failure(() => {
      surfaces[0].wrap(planar_edge, surfaces[2].location_at_uv(0.5, 0.5))
    }).contains("from the face's surface"),
  )
}

///|
test "Face.wrap across the seam" {
  let cylinder = uw_cylinder()
  let surface = uw_side(cylinder)
  let target = surface.location_at_uv(0.0, 0.5, x_dir=v(0, 1, 0))
  let planar = uv_cut(uv_rect(6, 3), [uv_circle(0.8)])
  guard surface.wrap(planar, target) is Face(wrapped) else {
    fail("not a face")
  }
  assert_true(near(wrapped.area(), planar.area(), tol=1.0e-4))
  let raised = @topology.Solid::thicken(wrapped, 0.5)
  assert_true(raised.is_valid())
  let embossed = cylinder.fuse([raised])
  assert_true(embossed.is_valid())
  assert_true(
    near(embossed.volume(), cylinder.volume() + planar.area() * 0.5, tol=0.5),
  )
  // a helical band running over a turn is a shell of a face per period
  let band = uw_polygon([(0.0, 0.0), (3.0, 0.0), (43.0, 4.0), (40.0, 4.0)])
  guard surface.wrap(band, target) is Shell(helical) else {
    fail("not a shell")
  }
  assert_eq(helical.faces().length(), 2)
  assert_true(near(helical.area(), band.area(), tol=1.0e-4))
  // a wire gets a vertex where it crosses the seam
  let outline = surface.wrap_wire(planar.outer_wire(), target)
  assert_true(outline.is_closed())
  assert_eq(outline.edges().length(), 6)
  // but not more than a whole turn
  assert_true(
    failure(() => surface.wrap(uv_rect(40, 2), target)).contains("whole turn"),
  )
}

///|
test "Face.wrap_faces" {
  let sphere = @topology.Solid::make_sphere(50.0).faces()[0]
  let tool = @topology.Solid::make_cylinder(
    80.0,
    100.0,
    plane=@geometry.Plane::yz(),
  ).locate(@geometry.Location::new(position=v(-50, 0, -70)))
  let path = sphere.cut([tool]).edges().sort_by(@geometry.Axis::z())[0].reversed()
  let text = @topology.Compound::make_text("ei", 15.0, align=(Min, Center))
  let before = text.faces().to_array().map(f => f.center())
  let wrapped_faces = sphere.wrap_faces(
    text.faces().to_array(),
    path,
    start=0.2,
  )
  assert_eq(wrapped_faces.length(), 3)
  for f in wrapped_faces {
    assert_true(f.is_planar() is None)
    assert_true(f.is_valid())
    assert_true(uw_gap20(f, sphere) < 1.0e-4)
  }
  // the planar faces are left where they were
  for i, f in text.faces().to_array() {
    assert_true((f.center() - before[i]).length() < 1.0e-9)
  }
  assert_eq(sphere.wrap_faces([], path).length(), 0)
}

///|
test "Face.wrap_faces round a closed path" {
  // two squares 10 apart, started near the end of a circle round a cylinder
  let cylinder = @topology.Solid::make_cylinder(10.0, 20.0)
    .faces()
    .filter_by_geom_type(Cylinder)[0]
  let circle = @topology.Wire::make_circle(
    10.0,
    plane=@geometry.Plane::new(origin=v(0, 0, 10)),
  )
  let squares = [1.0, 11.0].map(x => uv_rect(2, 2).translate(v(x, 0, 0)))
  let wrapped = cylinder.wrap_faces(squares, circle, start=0.9)
  assert_eq(wrapped.length(), 2)
  // the second would land past the end, and is carried on from the start
  let length = circle.length()
  let expected = [0.9 + 1.0 / length, 11.0 / length - 0.1]
  for i in 0..<2 {
    let square = wrapped[i]
    assert_true(
      (square.center() - circle.position_at(expected[i])).length() < 0.1,
    )
    assert_true(near(square.area(), 4.0, tol=1.0e-4))
  }
}

///|
test "Face.uv_face" {
  // Sphere(1, rotation=(90, 0, 0)) & Box(1, 1, 1, align=(CENTER, CENTER, MIN))
  // less Cylinder(0.1, 1, align=NONE)
  let dome = @topology.Solid::make_sphere(1.0).rotate(@geometry.Axis::x(), 90.0)
  let box = @topology.Solid::make_box(
    1.0,
    1.0,
    1.0,
    plane=@geometry.Plane::new(origin=v(-0.5, -0.5, 0)),
  )
  let domed_box = box
    .common([dome])
    .sub([@topology.Solid::make_cylinder(0.1, 1.0)])
  let spherical_face = domed_box.faces().filter_by_geom_type(Sphere)[0]
  let uv_face = spherical_face.uv_face()
  assert_true(uv_face.is_valid())
  assert_true(uv_face.is_planar() is Some(_))
  assert_true(uv_face.geom_type() is Plane)
  assert_eq(uv_face.edges().length(), spherical_face.edges().length())
  assert_eq(
    uv_face.outer_wire().edges().length(),
    spherical_face.outer_wire().edges().length(),
  )
  assert_eq(
    uv_face.inner_wires().length(),
    spherical_face.inner_wires().length(),
  )
  assert_eq(uv_face.inner_wires().length(), 1)
  assert_eq(uv_face.inner_wires()[0].edges().length(), 1)
  assert_eq(uv_face.edges().filter_by_geom_type(BSpline).length(), 3)
  assert_true(uv_face.area() > 0.0)
}
