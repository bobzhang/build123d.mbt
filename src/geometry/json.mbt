// build123d.geometry.GeomEncoder / geometry_hook: each object becomes a
// one-key JSON object naming its type, e.g. {"Vector": [1.0, 2.0, 4.0]}.

///|
/// A geometric value read back from JSON.
pub(all) enum GeomValue {
  GAxis(Axis)
  GColor(Color)
  GLocation(Location)
  GPlane(Plane)
  GVector(Vector)
}

///|
fn json_numbers(values : Array[Double]) -> Json {
  Json::array(values.map(fn(v) { Json::number(v) }))
}

///|
pub impl ToJson for Vector with fn to_json(self) {
  { "Vector": json_numbers(self.to_array()) }
}

///|
pub impl ToJson for Axis with fn to_json(self) {
  {
    "Axis": Json::array([
      json_numbers(self.position.to_array()),
      json_numbers(self.direction.to_array()),
    ]),
  }
}

///|
pub impl ToJson for Location with fn to_json(self) {
  {
    "Location": Json::array([
      json_numbers(self.position().to_array()),
      json_numbers(self.orientation().to_array()),
    ]),
  }
}

///|
pub impl ToJson for Plane with fn to_json(self) {
  {
    "Plane": Json::array([
      json_numbers(self.origin.to_array()),
      json_numbers(self.x_dir.to_array()),
      json_numbers(self.z_dir.to_array()),
    ]),
  }
}

///|
pub impl ToJson for Color with fn to_json(self) {
  { "Color": json_numbers(self.to_array()) }
}

///|
fn json_to_numbers(j : Json) -> Array[Double] raise ValueError {
  match j {
    Array(items) =>
      items.map(item => {
        match item {
          Number(v, ..) => v
          _ =>
            raise ValueError("Invalid geometry json value \{item.stringify()}")
        }
      })
    _ => raise ValueError("Invalid geometry json value \{j.stringify()}")
  }
}

///|
fn json_to_vectors(j : Json, n : Int32) -> Array[Vector] raise ValueError {
  match j {
    Array(items) if items.length() == n =>
      items.map(item => Vector::from_array(json_to_numbers(item)))
    _ => raise ValueError("Invalid geometry json value \{j.stringify()}")
  }
}

///|
/// Decode a one-key geometry object (GeomEncoder.geometry_hook).
pub fn geometry_from_json(j : Json) -> GeomValue raise ValueError {
  guard j is Object(map) && map.length() == 1 else {
    raise ValueError("Invalid geometry json object \{j.stringify()}")
  }
  let (key, value) = map.iter().collect()[0]
  match key {
    "Vector" => GVector(Vector::from_array(json_to_numbers(value)))
    "Color" => GColor(Color::from_array(json_to_numbers(value)))
    "Axis" => {
      let v = json_to_vectors(value, 2)
      GAxis(Axis::new(v[0], v[1]))
    }
    "Location" => {
      let v = json_to_vectors(value, 2)
      GLocation(Location::new(position=v[0], orientation=v[1]))
    }
    "Plane" => {
      let v = json_to_vectors(value, 3)
      GPlane(Plane::new(origin=v[0], x_dir=v[1], z_dir=v[2]))
    }
    _ => raise ValueError("Unknown geometry type \{key}")
  }
}
