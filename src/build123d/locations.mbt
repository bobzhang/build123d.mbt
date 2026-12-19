// build123d's location lists (build_common.py): Locations, GridLocations,
// PolarLocations and HexLocations. Use them with `obj.at_each(places)`,
// build123d's `places * obj`, or in a builder to place what it adds.

///|
/// Anything that gives a list of locations.
pub(open) trait Places {
  fn locations(Self) -> Array[@geometry.Location]
}

///|
pub impl[P : Placement] Places for Array[P] with fn locations(self) {
  self.map(p => p.location())
}

///|
/// Locations at the given placements or points (build123d `Locations`).
pub struct Locations {
  locs : Array[@geometry.Location]
}

///|
/// `Locations([Pos(x=1), Rot(z=45)])`.
pub fn[P : Placement] Locations::Locations(places : Array[P]) -> Locations {
  { locs: places.map(p => p.location()), }
}

///|
/// Locations at the given points.
pub fn[P : VectorLike] Locations::points(points : Array[P]) -> Locations {
  { locs: points.map(p => @geometry.Location::new(position=p.to_vector())), }
}

///|
pub impl Places for Locations with fn locations(self) {
  self.locs
}

///|
/// A grid of `x_count` by `y_count` locations, `x_spacing` and
/// `y_spacing` apart, its extent aligned by `align`.
pub struct GridLocations {
  locs : Array[@geometry.Location]
  /// the grid's size
  size : @geometry.Vector
  /// its bottom-left and top-right points
  min : @geometry.Vector
  max : @geometry.Vector
}

///|
pub fn GridLocations::GridLocations(
  x_spacing : Double,
  y_spacing : Double,
  x_count : Int32,
  y_count : Int32,
  align~ : (@enums.Align, @enums.Align) = center2,
) -> GridLocations raise {
  if x_count < 1 || y_count < 1 {
    raise @geometry.ValueError(
      "At least 1 elements required, requested \{x_count}, \{y_count}",
    )
  }
  let size = v3(
    x_spacing * (x_count - 1).to_double(),
    y_spacing * (y_count - 1).to_double(),
    0,
  )
  let offset = @geometry.to_align_offset(v3(0, 0, 0), size, [align.0, align.1])
  let locs = []
  for i in 0..<x_count {
    for j in 0..<y_count {
      let p = offset +
        v3(i.to_double() * x_spacing, j.to_double() * y_spacing, 0)
      locs.push(@geometry.Location::new(position=p))
    }
  }
  { locs, size, min: offset, max: offset + size, }
}

///|
pub impl Places for GridLocations with fn locations(self) {
  self.locs
}

///|
/// `count` locations round a circle of `radius`, from `start_angle` over
/// `angular_range` degrees, each turned to face outward when `rotate`;
/// `endpoint` puts the last one at the end of the range.
pub struct PolarLocations {
  locs : Array[@geometry.Location]
}

///|
pub fn PolarLocations::PolarLocations(
  radius : Double,
  count : Int32,
  start_angle~ : Double = 0.0,
  angular_range~ : Double = 360.0,
  rotate~ : Bool = true,
  endpoint~ : Bool = false,
) -> PolarLocations raise {
  if count < 1 {
    raise @geometry.ValueError(
      "At least 1 elements required, requested \{count}",
    )
  }
  let step = if count == 1 {
    0.0
  } else {
    angular_range / (count - (if endpoint { 1 } else { 0 })).to_double()
  }
  let locs = Array::makei(count, i => {
    let angle = start_angle + step * i.to_double()
    let p = v3(radius, 0, 0).rotate(@geometry.Axis::z(), angle)
    @geometry.Location::new(position=p) *
    @geometry.Location::rotation(z=if rotate { angle } else { 0.0 })
  })
  { locs, }
}

///|
pub impl Places for PolarLocations with fn locations(self) {
  self.locs
}

///|
/// Locations in a hexagonal grid, `x_count` columns of `y_count`, for
/// hexagons of apothem `radius` (or circumradius when `major_radius`).
pub struct HexLocations {
  locs : Array[@geometry.Location]
  /// apothem and diagonal of the hexagons
  apothem : Double
  diagonal : Double
}

///|
pub fn HexLocations::HexLocations(
  radius : Double,
  x_count : Int32,
  y_count : Int32,
  major_radius~ : Bool = false,
  align~ : (@enums.Align, @enums.Align) = center2,
) -> HexLocations raise {
  let (diagonal, apothem) = if major_radius {
    (2.0 * radius, radius * @math.cos(@math.PI / 6.0))
  } else {
    (4.0 * radius / 3.0.sqrt(), radius)
  }
  let x_spacing = 3.0 * diagonal / 4.0
  let y_spacing = diagonal * 3.0.sqrt() / 2.0
  if x_spacing <= 0.0 || y_spacing <= 0.0 || x_count < 1 || y_count < 1 {
    raise @geometry.ValueError("Spacing and count must be > 0 ")
  }
  let points = []
  for x = 0; x < x_count; x = x + 2 {
    for y in 0..<y_count {
      points.push(
        v3(
          x_spacing * x.to_double(),
          y_spacing * y.to_double() + y_spacing / 2.0,
          0,
        ),
      )
    }
  }
  for x = 1; x < x_count; x = x + 2 {
    for y in 0..<y_count {
      points.push(
        v3(x_spacing * x.to_double(), y_spacing * y.to_double() + y_spacing, 0),
      )
    }
  }
  let xs = points.map(p => p.x)
  let ys = points.map(p => p.y)
  let min_corner = v3(min_of(xs), min_of(ys), 0)
  let size = v3(max_of(xs) - min_of(xs), max_of(ys) - min_of(ys), 0)
  let offset = @geometry.to_align_offset(v3(0, 0, 0), size, [align.0, align.1])
  let locs = points.map(p => {
    @geometry.Location::new(position=p + offset - min_corner)
  })
  { locs, apothem, diagonal, }
}

///|
pub impl Places for HexLocations with fn locations(self) {
  self.locs
}

///|
pub extend Locations with Places::{locations}

///|
pub extend GridLocations with Places::{locations}

///|
pub extend PolarLocations with Places::{locations}

///|
pub extend HexLocations with Places::{locations}
