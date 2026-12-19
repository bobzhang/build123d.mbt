// Constructors and sweeps. Expected values are worked out by hand: lengths
// of lines, arcs and helices, areas and volumes of prisms, revolutions,
// cones and pipes.

///|
fn v(x : Double, y : Double, z : Double) -> @geometry.Vector {
  @geometry.Vector::new(x, y, z)
}

///|
let pi : Double = @math.PI

///|
/// The message of the error `f` raises, or "" when it succeeds.
fn[T] failure(f : () -> T raise) -> String {
  try {
    ignore(f())
    ""
  } catch {
    @geometry.ValueError(m) => m
    @topology.OcctError(m) => m
    e => "\{e}"
  }
}

///|
test "edges: lines, circles, arcs" {
  let line = @topology.Edge::make_line(v(0, 0, 0), v(3, 4, 0))
  assert_true(near(line.length(), 5.0))
  assert_false(line.is_closed())
  inspect(line.geom_type(), content="<GeomType.LINE>")
  let circle = @topology.Edge::make_circle(2.0)
  assert_true(near(circle.length(), 4.0 * pi))
  assert_true(circle.is_closed())
  assert_true(vec_near(circle.arc_center(), 0, 0, 0))
  let quarter = @topology.Edge::make_circle(
    2.0,
    start_angle=0.0,
    end_angle=90.0,
  )
  assert_true(near(quarter.length(), pi))
  assert_true(vec_near(quarter.start_point(), 2, 0, 0))
  assert_true(vec_near(quarter.end_point(), 0, 2, 0))
  // clockwise from 0 to 90 goes the long way round
  let long = @topology.Edge::make_circle(
    2.0,
    start_angle=0.0,
    end_angle=90.0,
    angular_direction=Clockwise,
  )
  assert_true(near(long.length(), 3.0 * pi))
  assert_true(vec_near(long.start_point(), 2, 0, 0))
  assert_true(vec_near(long.end_point(), 0, 2, 0))
  let shifted = @topology.Edge::make_circle(
    1.0,
    plane=@geometry.Plane::xy().offset(3.0),
  )
  assert_true(vec_near(shifted.arc_center(), 0, 0, 3))
  let three = @topology.Edge::make_three_point_arc(
    v(0, 0, 0),
    v(1, 1, 0),
    v(2, 0, 0),
  )
  assert_true(near(three.length(), pi))
  assert_true(vec_near(three.arc_center(), 1, 0, 0))
  let tangent = @topology.Edge::make_tangent_arc(
    v(0, 0, 0),
    v(1, 0, 0),
    v(1, 1, 0),
  )
  assert_true(near(tangent.length(), pi / 2.0))
  assert_true(vec_near(tangent.arc_center(), 0, 1, 0))
  assert_true(
    failure(() => line.arc_center()) == "<GeomType.LINE> has no arc center",
  )
}

///|
test "edges: ellipses, splines, beziers, helices" {
  let ellipse = @topology.Edge::make_ellipse(1.0, 2.0)
  assert_true(ellipse.is_closed())
  let bb = ellipse.bounding_box(optimal=true)
  assert_true(near(bb.size.x, 2.0, tol=1.0e-4))
  assert_true(near(bb.size.y, 4.0, tol=1.0e-4))
  let half = @topology.Edge::make_ellipse(
    3.0,
    1.0,
    start_angle=0.0,
    end_angle=180.0,
  )
  assert_true(vec_near(half.start_point(), 3, 0, 0))
  assert_true(vec_near(half.end_point(), -3, 0, 0))
  assert_true(near(half.position_at(0.5).y, 1.0, tol=1.0e-6))
  let points = [v(0, 0, 0), v(1, 2, 0), v(3, 1, 0), v(4, 4, 1)]
  let spline = @topology.Edge::make_spline(points)
  assert_true(vec_near(spline.start_point(), 0, 0, 0))
  assert_true(vec_near(spline.end_point(), 4, 4, 1))
  inspect(spline.geom_type(), content="<GeomType.BSPLINE>")
  let tangent_spline = @topology.Edge::make_spline([v(0, 0, 0), v(2, 0, 0)], tangents=[
    v(0, 1, 0),
    v(0, -1, 0),
  ])
  assert_true(tangent_spline.position_at(0.5).y > 0.1)
  assert_true(
    failure(() => @topology.Edge::make_spline(points, parameters=[0.0, 1.0])) !=
    "",
  )
  let bezier = @topology.Edge::make_bezier([v(0, 0, 0), v(1, 2, 0), v(2, 0, 0)])
  assert_true(vec_near(bezier.end_point(), 2, 0, 0))
  // the middle of a quadratic Bézier is halfway to the middle pole; the
  // arc length lookup (GCPnts_AbscissaPoint, as in build123d) is approximate
  let middle = bezier.position_at(0.5)
  assert_true(
    near(middle.x, 1.0, tol=1.0e-2) && near(middle.y, 1.0, tol=1.0e-4),
  )
  assert_true(failure(() => @topology.Edge::make_bezier([v(0, 0, 0)])) != "")
  let helix = @topology.Edge::make_helix(1.0, 3.0, 1.0)
  // three turns, each the diagonal of a 2π by 1 rectangle
  let turn = (4.0 * pi * pi + 1.0).sqrt()
  assert_true(near(helix.length(), 3.0 * turn, tol=1.0e-4))
  assert_true(vec_near(helix.start_point(), 1, 0, 0))
  assert_true(near(helix.end_point().z, 3.0, tol=1.0e-6))
  let vertex_edge = @topology.Edge::extrude(
    @topology.Vertex::new(1, 1, 1),
    v(0, 0, 2),
  )
  assert_true(near(vertex_edge.length(), 2.0))
}

///|
test "wires: polygons, rectangles, sequencing, closing" {
  let square = @topology.Wire::make_polygon([
    v(0, 0, 0),
    v(1, 0, 0),
    v(1, 1, 0),
    v(0, 1, 0),
  ])
  assert_true(square.is_closed())
  assert_eq(square.edges().length(), 4)
  assert_true(near(square.length(), 4.0))
  let open = @topology.Wire::make_polygon(
    [v(0, 0, 0), v(1, 0, 0), v(1, 1, 0)],
    close=false,
  )
  assert_false(open.is_closed())
  let closed = open.close()
  assert_true(closed.is_closed())
  assert_eq(closed.edges().length(), 3)
  assert_true(near(closed.length(), 2.0 + 2.0.sqrt()))
  let rect = @topology.Wire::make_rect(2.0, 3.0)
  assert_true(near(rect.length(), 10.0))
  assert_true(vec_near(rect.center_of(Mass), 0, 0, 0))
  // the geometric centre of a wire is the point halfway along it
  assert_true(vec_near(rect.center(), -1, -1.5, 0))
  // edges given out of order are joined in order
  let a = @topology.Edge::make_line(v(0, 0, 0), v(1, 0, 0))
  let b = @topology.Edge::make_line(v(1, 0, 0), v(1, 1, 0))
  let c = @topology.Edge::make_line(v(1, 1, 0), v(0, 1, 0))
  let wire = @topology.Wire::new([a, c, b], sequenced=true)
  assert_true(vec_near(wire.end_point(), 0, 1, 0))
  assert_eq(wire.edges().length(), 3)
  let far = @topology.Edge::make_line(v(5, 5, 5), v(6, 5, 5))
  assert_true(
    failure(() => @topology.Wire::new([a, far])) == "Edges are disconnected",
  )
  let circle = @topology.Wire::make_circle(1.0)
  assert_true(circle.is_closed())
  let arc = @topology.Wire::make_ellipse(
    2.0,
    1.0,
    start_angle=0.0,
    end_angle=180.0,
  )
  assert_true(arc.is_closed())
  assert_eq(arc.edges().length(), 2)
}

///|
test "faces: from wires, with holes, rectangles" {
  let outer = @topology.Wire::make_rect(10.0, 10.0)
  let hole = @topology.Wire::make_circle(2.0)
  let plain = @topology.Face::new(outer)
  assert_true(near(plain.area(), 100.0))
  let face = @topology.Face::new(outer, inner_wires=[hole])
  assert_true(near(face.area(), 100.0 - 4.0 * pi, tol=1.0e-6))
  assert_eq(face.inner_wires().length(), 1)
  assert_eq(face.outer_wire().edges().length(), 4)
  assert_true(face.is_valid())
  let rect = @topology.Face::make_rect(2.0, 4.0, plane=@geometry.Plane::xz())
  assert_true(near(rect.area(), 8.0))
  assert_true(near(rect.bounding_box().size.z, 4.0))
  let open = @topology.Wire::make_polygon(
    [v(0, 0, 0), v(1, 0, 0), v(1, 1, 0)],
    close=false,
  )
  assert_true(
    failure(() => @topology.Face::new(open)) ==
    "Face can only be created with closed wires",
  )
  let bent = @topology.Wire::make_polygon([
    v(0, 0, 0),
    v(1, 0, 0),
    v(1, 1, 1),
    v(0, 1, 0),
  ])
  assert_true(
    failure(() => @topology.Face::new(bent)) ==
    "Cannot build face(s): wires not planar",
  )
  let strip = @topology.Face::extrude(
    @topology.Edge::make_line(v(0, 0, 0), v(3, 0, 0)),
    v(0, 2, 0),
  )
  assert_true(near(strip.area(), 6.0))
  let tube = @topology.Shell::extrude(
    @topology.Wire::make_circle(1.0),
    v(0, 0, 5),
  )
  assert_true(near(tube.area(), 10.0 * pi, tol=1.0e-6))
  let wall = @topology.Face::revolve(
    @topology.Edge::make_line(v(2, 0, 0), v(2, 0, 3)),
    360.0,
    @geometry.Axis::z(),
  )
  assert_true(near(wall.area(), 12.0 * pi, tol=1.0e-6))
}

///|
test "solids: extrude, revolve" {
  let face = @topology.Face::new(@topology.Wire::make_rect(10.0, 10.0), inner_wires=[
    @topology.Wire::make_circle(2.0),
  ])
  let plate = @topology.Solid::extrude(face, v(0, 0, 5))
  assert_true(near(plate.volume(), 5.0 * (100.0 - 4.0 * pi), tol=1.0e-6))
  assert_true(plate.is_valid())
  assert_eq(plate.faces().length(), 7)
  // a 2 x 2 square 5 from the axis sweeps 2π·5·4
  let section = @topology.Face::make_rect(
    2.0,
    2.0,
    plane=@geometry.Plane::new(
      origin=v(5, 0, 0),
      x_dir=v(1, 0, 0),
      z_dir=v(0, -1, 0),
    ),
  )
  let ring = @topology.Solid::revolve(section, 360.0, @geometry.Axis::z())
  assert_true(near(ring.volume(), 40.0 * pi, tol=1.0e-6))
  let half = @topology.Solid::revolve(section, 180.0, @geometry.Axis::z())
  assert_true(near(half.volume(), 20.0 * pi, tol=1.0e-6))
}

///|
test "solids: loft" {
  let bottom = @topology.Wire::make_circle(1.0)
  let top = @topology.Wire::make_circle(
    1.0,
    plane=@geometry.Plane::xy().offset(2.0),
  )
  let cylinder = @topology.Solid::loft([bottom, top])
  assert_true(near(cylinder.volume(), 2.0 * pi, tol=1.0e-4))
  let apex = @topology.Vertex::new(0, 0, 3)
  let cone = @topology.Solid::loft([bottom, apex], ruled=true)
  assert_true(near(cone.volume(), pi, tol=1.0e-4))
  let square = @topology.Wire::make_rect(2.0, 2.0)
  let small = @topology.Wire::make_rect(
    1.0,
    1.0,
    plane=@geometry.Plane::xy().offset(3.0),
  )
  // a frustum of a square pyramid: h/3 (A1 + A2 + √(A1·A2))
  let frustum = @topology.Solid::loft([square, small], ruled=true)
  assert_true(near(frustum.volume(), 7.0, tol=1.0e-6))
  let sides = @topology.Shell::loft([square, small], ruled=true)
  assert_eq(sides.faces().length(), 4)
  assert_true(
    failure(() => @topology.Solid::loft([square])) ==
    "More than one wire is required",
  )
  assert_true(
    failure(() => @topology.Solid::loft([square, apex, small])) ==
    "The vertex must be either at the beginning or end of the list",
  )
}

///|
test "solids: sweep" {
  let path = @topology.Wire::new([
    @topology.Edge::make_line(v(0, 0, 0), v(0, 0, 10)),
  ])
  let disc = @topology.Face::new(@topology.Wire::make_circle(1.0))
  let rod = @topology.Solid::sweep(disc, path)
  assert_true(near(rod.volume(), 10.0 * pi, tol=1.0e-6))
  let washer = @topology.Face::new(@topology.Wire::make_circle(1.0), inner_wires=[
    @topology.Wire::make_circle(0.5),
  ])
  let pipe = @topology.Solid::sweep(washer, path)
  assert_true(near(pipe.volume(), 10.0 * pi * 0.75, tol=1.0e-6))
  assert_true(pipe.is_valid())
  // a quarter bend of radius 5: Pappus gives area x path length
  let bend = @topology.Wire::new([
    @topology.Edge::make_circle(
      5.0,
      plane=@geometry.Plane::xz(),
      start_angle=0.0,
      end_angle=90.0,
    ),
  ])
  let section = @topology.Face::new(
    @topology.Wire::make_circle(
      0.5,
      plane=@geometry.Plane::new(origin=v(5, 0, 0), z_dir=v(0, 0, 1)),
    ),
  )
  let elbow = @topology.Solid::sweep(section, bend)
  assert_true(near(elbow.volume(), 0.25 * pi * 2.5 * pi, tol=1.0e-4))
  let coil = @topology.Solid::sweep(
    @topology.Face::new(
      @topology.Wire::make_circle(
        0.2,
        plane=@geometry.Plane::new(origin=v(1, 0, 0), z_dir=v(0, 1, 0)),
      ),
    ),
    @topology.Wire::new([@topology.Edge::make_helix(1.0, 2.0, 1.0)]),
    frame=Frenet,
  )
  assert_true(coil.is_valid())
  assert_true(coil.volume() > 0.0)
  assert_true(
    failure(() => {
      @topology.Solid::sweep(disc, path, normal=v(0, 0, 1), binormal=v(0, 1, 0))
    }) !=
    "",
  )
}

///|
test "max_fillet" {
  let plate = @topology.Solid::make_box(60.0, 40.0, 2.5)
  let top = plate.edges().group_by(axis=@geometry.Axis::z())[-1].to_array()
  assert_eq(
    failure(() => plate.fillet(3.0, top)),
    "Failed creating a fillet with radius of 3, try a smaller value or use max_fillet() to find the largest valid fillet radius",
  )
  let largest = plate.max_fillet(top, tolerance=0.01, max_iterations=30)
  assert_true(largest > 2.0 && largest < 2.5)
  assert_true(plate.fillet(largest, top).is_valid())
  // build123d's defaults stop after 10 halvings of twice the diagonal
  assert_true(failure(() => plate.max_fillet(top)) != "")
}
