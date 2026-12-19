// build123d's objects_part.py: Box, Cone, Cylinder, Sphere, Torus, Wedge
// and the holes. Each is a Part; `rotation` is (x, y, z) degrees and
// `align` one Align per axis (None: as built), as in build123d.

///|
/// A box of `length` (x) by `width` (y) by `height` (z).
pub fn Box::Box(
  length : Double,
  width : Double,
  height : Double,
  rotation~ : (Double, Double, Double) = (0, 0, 0),
  align~ : (@enums.Align, @enums.Align, @enums.Align)? = Some(center3),
) -> Box raise {
  {
    base: part_object(
      @topology.Solid::make_box(length, width, height),
      rotation,
      align,
    ),
  }
}

///|
/// A cone, or a truncated one, `arc_size` degrees round.
pub fn Cone::Cone(
  bottom_radius : Double,
  top_radius : Double,
  height : Double,
  arc_size~ : Double = 360.0,
  rotation~ : (Double, Double, Double) = (0, 0, 0),
  align~ : (@enums.Align, @enums.Align, @enums.Align)? = Some(center3),
) -> Cone raise {
  {
    base: part_object(
      @topology.Solid::make_cone(
        bottom_radius,
        top_radius,
        height,
        angle=arc_size,
      ),
      rotation,
      align,
    ),
  }
}

///|
/// A cylinder, `arc_size` degrees round.
pub fn Cylinder::Cylinder(
  radius : Double,
  height : Double,
  arc_size~ : Double = 360.0,
  rotation~ : (Double, Double, Double) = (0, 0, 0),
  align~ : (@enums.Align, @enums.Align, @enums.Align)? = Some(center3),
) -> Cylinder raise {
  {
    base: part_object(
      @topology.Solid::make_cylinder(radius, height, angle=arc_size),
      rotation,
      align,
    ),
  }
}

///|
/// A sphere, or the part of one between the latitudes `arc_size1` and
/// `arc_size2`, `arc_size3` degrees round.
pub fn Sphere::Sphere(
  radius : Double,
  arc_size1~ : Double = -90.0,
  arc_size2~ : Double = 90.0,
  arc_size3~ : Double = 360.0,
  rotation~ : (Double, Double, Double) = (0, 0, 0),
  align~ : (@enums.Align, @enums.Align, @enums.Align)? = Some(center3),
) -> Sphere raise {
  {
    base: part_object(
      @topology.Solid::make_sphere(
        radius,
        angle1=arc_size1,
        angle2=arc_size2,
        angle3=arc_size3,
      ),
      rotation,
      align,
    ),
  }
}

///|
/// A torus, or part of one.
pub fn Torus::Torus(
  major_radius : Double,
  minor_radius : Double,
  minor_start_angle~ : Double = 0.0,
  minor_end_angle~ : Double = 360.0,
  major_angle~ : Double = 360.0,
  rotation~ : (Double, Double, Double) = (0, 0, 0),
  align~ : (@enums.Align, @enums.Align, @enums.Align)? = Some(center3),
) -> Torus raise {
  {
    base: part_object(
      @topology.Solid::make_torus(
        major_radius,
        minor_radius,
        start_angle=minor_start_angle,
        end_angle=minor_end_angle,
        major_angle~,
      ),
      rotation,
      align,
    ),
  }
}

///|
/// A wedge: a near face `xsize` by `zsize`, a far face spanning
/// [xmin, xmax] x [zmin, zmax], `ysize` apart.
pub fn Wedge::Wedge(
  xsize : Double,
  ysize : Double,
  zsize : Double,
  xmin : Double,
  zmin : Double,
  xmax : Double,
  zmax : Double,
  rotation~ : (Double, Double, Double) = (0, 0, 0),
  align~ : (@enums.Align, @enums.Align, @enums.Align)? = Some(center3),
) -> Wedge raise {
  if xsize <= 0.0 || ysize <= 0.0 || zsize <= 0.0 {
    raise @geometry.ValueError(
      "xsize, ysize & zsize must all be greater than zero",
    )
  }
  {
    base: part_object(
      @topology.Solid::make_wedge(xsize, ysize, zsize, xmin, zmin, xmax, zmax),
      rotation,
      align,
    ),
  }
}

// ---------------------------------------------------------------------------
// Holes: cutters pointing down -z from the origin. build123d sizes a
// through hole from the builder's part when `depth` is None; outside a
// builder a depth is required.

///|
fn hole_depth(depth : Double?) -> Double raise {
  match depth {
    Some(d) => d
    None => raise @geometry.ValueError("No depth provided")
  }
}

///|
fn check_point_angle(point_angle : Double?, depth : Double?) -> Unit raise {
  guard point_angle is Some(angle) else { return }
  if depth is None {
    raise @geometry.ValueError(
      "A drill point needs a blind hole: provide a depth",
    )
  }
  if !(0.0 < angle && angle < 180.0) {
    raise @geometry.ValueError(
      "point_angle must be between 0 and 180 degrees, not \{angle}",
    )
  }
}

///|
fn down(z : Double) -> @geometry.Plane raise {
  @geometry.Plane::new(origin=v3(0, 0, z), z_dir=v3(0, 0, -1))
}

///|
/// The cone a drill point leaves below the full diameter of a blind hole.
fn drill_point(
  radius : Double,
  depth : Double,
  point_angle : Double,
) -> @topology.Solid raise {
  @topology.Solid::make_cone(
    radius,
    0.0,
    radius / @math.tan(point_angle / 2.0 * @math.PI / 180.0),
    plane=down(-depth),
  )
}

///|
/// A hole of `radius`, `depth` deep (build123d `Hole`; centred on the
/// origin as build123d's alignment leaves it).
pub fn Hole::Hole(
  radius : Double,
  depth? : Double,
  point_angle? : Double,
) -> Hole raise {
  check_point_angle(point_angle, depth)
  let d = hole_depth(depth)
  match point_angle {
    None =>
      {
        base: part_object(
          @topology.Solid::make_cylinder(radius, d, plane=down(0.0)),
          (0, 0, 0),
          Some(center3),
        ),
      }
    Some(angle) => {
      let half = d / 2.0
      let solid = @topology.Solid::make_cylinder(radius, d, plane=down(half)).fuse([
          drill_point(radius, half, angle),
        ],
      )
      { base: part_object(solid, (0, 0, 0), None), }
    }
  }
}

///|
/// A hole with a counterbore of `counter_bore_radius`,
/// `counter_bore_depth` deep.
pub fn CounterBoreHole::CounterBoreHole(
  radius : Double,
  counter_bore_radius : Double,
  counter_bore_depth : Double,
  depth? : Double,
  point_angle? : Double,
) -> CounterBoreHole raise {
  check_point_angle(point_angle, depth)
  let d = hole_depth(depth)
  let cutters : Array[&@topology.AnyShape] = [
    @topology.Solid::make_cylinder(
      counter_bore_radius,
      counter_bore_depth + d,
      plane=@geometry.Plane::new(origin=v3(0, 0, -counter_bore_depth)),
    ),
  ]
  if point_angle is Some(angle) {
    cutters.push(drill_point(radius, d, angle))
  }
  let fused = @topology.Solid::make_cylinder(radius, d, plane=down(0.0)).fuse(
    cutters,
  )
  { base: part_object(fused, (0, 0, 0), None), }
}

///|
/// A hole with a countersink of `counter_sink_radius` and an included
/// angle of `counter_sink_angle` degrees.
pub fn CounterSinkHole::CounterSinkHole(
  radius : Double,
  counter_sink_radius : Double,
  depth? : Double,
  counter_sink_angle~ : Double = 82.0,
  point_angle? : Double,
) -> CounterSinkHole raise {
  check_point_angle(point_angle, depth)
  let d = hole_depth(depth)
  let cone_height = counter_sink_radius /
    @math.tan(counter_sink_angle / 2.0 * @math.PI / 180.0)
  let cutters : Array[&@topology.AnyShape] = [
    @topology.Solid::make_cone(
      counter_sink_radius,
      0.0,
      cone_height,
      plane=down(0.0),
    ),
    @topology.Solid::make_cylinder(counter_sink_radius, d),
  ]
  if point_angle is Some(angle) {
    cutters.push(drill_point(radius, d, angle))
  }
  let fused = @topology.Solid::make_cylinder(radius, d, plane=down(0.0)).fuse(
    cutters,
  )
  { base: part_object(fused, (0, 0, 0), None), }
}

///|
/// The convex hull of `points` as a solid.
pub fn[P : VectorLike] ConvexPolyhedron::ConvexPolyhedron(
  points : Array[P],
  rotation~ : (Double, Double, Double) = (0, 0, 0),
  align~ : (@enums.Align, @enums.Align, @enums.Align)? = None,
) -> ConvexPolyhedron raise {
  {
    base: part_object(
      @topology.Solid::make_convex_hull(vectors(points)),
      rotation,
      align,
    ),
  }
}
