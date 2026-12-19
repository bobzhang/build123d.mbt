// build123d/topology/two_d.py: Face.make_gordon_surface. The curve-network
// interpolation is the pure MoonBit ocp_gordon module; OpenCascade only
// turns the input edges into B-spline data (build123d's to_geom_curve and
// ocp_gordon's conversion of other curves, tp_edge_gordon_bspline) and the
// resulting B-spline surface into a face (tp_make_bspline_face).

///|
/// The curve build123d's to_geom_curve hands to ocp_gordon, as a B-spline:
/// a point becomes a zero-length degree 1 curve.
fn gordon_curve(shape : &AnyShape) -> @ocp_gordon.BSplineCurve raise {
  match any_class_type(shape) {
    Vertex => {
      let vertex : Vertex = ShapeLike::from_data(shape.shape_data())
      let v = vertex.to_vector()
      let p = @ocp_gordon.Pnt::new(v.x, v.y, v.z)
      gordon_check(() => {
        @ocp_gordon.BSplineCurve::new([p, p], [0.0, 1.0], [2, 2], 1)
      })
    }
    Edge => {
      if any_is_empty(shape) {
        raise value_error("input Edge cannot be empty")
      }
      let buf = take_buffer(raw_edge_gordon_bspline(any_raw(shape)))
      let degree = buf[0].to_int()
      let periodic = buf[1] != 0.0
      let nk = buf[2].to_int()
      let np = buf[3].to_int()
      let rational = buf[4] != 0.0
      let knots = Array::makei(nk, i => buf[5 + i])
      let mults = Array::makei(nk, i => buf[5 + nk + i].to_int())
      let at = 5 + 2 * nk
      let poles = Array::makei(np, i => {
        @ocp_gordon.Pnt::new(
          buf[at + 3 * i],
          buf[at + 3 * i + 1],
          buf[at + 3 * i + 2],
        )
      })
      let weights = if rational {
        Some(Array::makei(np, i => buf[at + 3 * np + i]))
      } else {
        None
      }
      gordon_check(() => {
        @ocp_gordon.BSplineCurve::new(
          poles,
          knots,
          mults,
          degree,
          weights?,
          periodic~,
        )
      })
    }
    _ =>
      raise value_error("profiles and guides must be points (Vertex) or Edges")
  }
}

///|
/// Run an ocp_gordon computation: its ValueErrors become
/// @geometry.ValueError, its other errors pass through.
fn[T] gordon_check(f : () -> T raise @ocp_gordon.GordonError) -> T raise {
  f() catch {
    @ocp_gordon.ValueError(msg) => raise value_error(msg)
    e => raise e
  }
}

///|
/// A Gordon surface interpolating a network of profile and guide curves
/// (build123d `Face.make_gordon_surface`). Profiles and guides are Edges or
/// points given as Vertices (build123d's VectorLike); only the first or
/// last profile or guide may be a point, and at least one profile and one
/// guide must be a curve. Every profile must intersect every guide, and
/// both ends of each profile (guide) must lie on a guide (profile).
/// `tolerance` is used for the surface construction and the intersections.
/// Raises ValueError for an empty Edge, and ocp_gordon's errors when the
/// network cannot be interpolated.
pub fn Face::make_gordon_surface(
  profiles : Array[&AnyShape],
  guides : Array[&AnyShape],
  tolerance~ : Double = 3.0e-4,
) -> Face raise {
  let ucurves = profiles.map(gordon_curve)
  let vcurves = guides.map(gordon_curve)
  let surface = gordon_check(() => {
    @ocp_gordon.interpolate_curve_network(ucurves, vcurves, tolerance~)
  })
  let nuk = surface.nb_u_knots()
  let nvk = surface.nb_v_knots()
  let nup = surface.nb_u_poles()
  let nvp = surface.nb_v_poles()
  let data = [
    surface.u_degree().to_double(),
    surface.v_degree().to_double(),
    nuk.to_double(),
    nvk.to_double(),
    nup.to_double(),
    nvp.to_double(),
  ]
  data.append(surface.u_knots())
  data.append(surface.v_knots())
  data.append(surface.u_multiplicities().map(m => m.to_double()))
  data.append(surface.v_multiplicities().map(m => m.to_double()))
  for row in surface.poles() {
    for p in row {
      data.push(p.x)
      data.push(p.y)
      data.push(p.z)
    }
  }
  typed(
    raw_make_bspline_face(FixedArray::from_array(data)),
    Face,
    "make_gordon_surface",
  )
}
