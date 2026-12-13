# ocp_gordon

A pure-MoonBit port of [ocp_gordon](https://github.com/gongfan99/ocp_gordon):
Gordon surfaces, which interpolate a network of curves (profiles in one
direction, guides in the other) with a single B-spline surface.

`interpolate_curve_network(ucurves, vcurves, tolerance~)` takes the two
families as `BSplineCurve`s and returns a `BSplineSurface`. The module has
its own B-spline types and the OpenCascade algorithms the Python package
relied on (knot insertion and removal, degree elevation, interpolation,
reparametrisation), plus the scipy optimisers it used (bounded
`minimize_scalar`, BFGS with a Wolfe line search). It has no dependencies.

[build123d.mbt](https://github.com/bobzhang/build123d.mbt) uses it for
`Face.make_gordon_surface(profiles, guides)`, which converts edges to
B-splines, calls this module, and builds the OpenCascade face.

License: Apache-2.0, like the Python package.
