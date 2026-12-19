// build123d's persistence.py (pickle support): shapes to and from binary
// BREP bytes in memory (BinTools.Write_s / Read_s), locations to and from
// seven float32 values, and the pickling of build123d objects that keeps
// their label and colour (Shape.__getstate__ / __setstate__).
//
// Differences from build123d: MoonBit has no pickle, so `dumps` / `loads`
// stand for `pickle.dumps(shape)` / `pickle.loads(data)` with their own
// byte format (below), and `Assembly::dumps` / `Assembly::loads` for
// pickling a Compound with children. As in build123d, the record of how a
// shape was made (here `topo_path`) is left behind, and a group's compound
// is rebuilt from its children when it is loaded.
//
// The `dumps` format (all numbers little-endian):
//   "B3DP", version byte (1), kind byte (0 a shape, 1 an assembly), node
//   node      = label (u32 byte count, UTF-8), colour (byte 0 none, 1 then
//               4 f64 sRGBA), then for a shape: brep; for an assembly: u32
//               child count, then a leaf's brep, or a group's location
//               (byte 0 none, 1 then 13 f64 trsf parts) and its child nodes
//   brep      = u32 byte count, binary BREP (serialize_shape)

///|
/// `length` bytes packed eight to a double in the shim's buffer.
fn packed_bytes(length : Int32) -> Bytes raise OcctError {
  let words = take_buffer(if length < 0 { length } else { (length + 7) / 8 })
  Bytes::makei(length, i => {
    let word = words[i / 8].reinterpret_as_uint64()
    (word >> (8 * (i % 8))).to_byte()
  })
}

///|
/// The shape as binary BREP bytes, its triangulation included (build123d
/// `serialize_shape`, OCCT `BinTools::Write`).
pub fn serialize_shape(shape : &AnyShape) -> Bytes raise OcctError {
  packed_bytes(raw_brep_to_bytes(any_raw(shape)))
}

///|
/// The shape in binary BREP bytes, as its own type (build123d
/// `deserialize_shape`, OCCT `BinTools::Read` then `downcast`).
pub fn deserialize_shape(buffer : Bytes) -> Shape raise OcctError {
  Shape::cast_raw(check(raw_brep_from_bytes(buffer, buffer.length())))
}

///|
/// The location as 28 bytes: its translation and rotation quaternion
/// (x, y, z, w) as float32 (build123d `serialize_location`). Single
/// precision, and any scale is dropped, as in build123d.
pub fn serialize_location(
  location : @geometry.Location,
) -> Bytes raise OcctError {
  packed_bytes(raw_location_to_bytes(location.to_trsf_parts()))
}

///|
/// The location in bytes written by `serialize_location` (build123d
/// `deserialize_location`).
pub fn deserialize_location(
  buffer : Bytes,
) -> @geometry.Location raise OcctError {
  let parts = take_buffer(raw_location_from_bytes(buffer, buffer.length()))
  @geometry.Location::from_trsf_parts(parts[:])
}

// ---------------------------------------------------------------------------
// Pickling

///|
let pickle_magic : Bytes = b"B3DP"

///|
let pickle_version : Byte = b'\x01'

///|
fn write_brep(out : @buffer.Buffer, shape : &AnyShape) -> Unit raise OcctError {
  let brep = serialize_shape(shape)
  out.write_uint_le(brep.length().reinterpret_as_uint())
  out.write_bytesview(brep)
}

///|
fn write_attributes(out : @buffer.Buffer, data : ShapeData) -> Unit {
  let label = @utf8.encode(data.label)
  out.write_uint_le(label.length().reinterpret_as_uint())
  out.write_bytesview(label)
  match data.color {
    None => out.write_byte(b'\x00')
    Some(color) => {
      out.write_byte(b'\x01')
      for v in color.to_array() {
        out.write_double_le(v)
      }
    }
  }
}

///|
fn header(kind : Byte) -> @buffer.Buffer {
  let out = @buffer.Buffer()
  out.write_bytesview(pickle_magic)
  out.write_byte(pickle_version)
  out.write_byte(kind)
  out
}

///|
/// The shape with its label and colour as bytes, build123d's
/// `pickle.dumps(shape)`; read back with `loads`. Works for any shape-like
/// value (an Edge, a Solid, a Part, a Box...).
pub fn dumps(shape : &AnyShape) -> Bytes raise OcctError {
  let out = header(b'\x00')
  write_attributes(out, shape.shape_data())
  write_brep(out, shape)
  out.to_bytes()
}

///|
priv struct ByteReader {
  data : Bytes
  mut at : Int32
}

///|
fn ByteReader::take(self : ByteReader, n : Int32) -> BytesView raise OcctError {
  // compared without adding, so a huge n can't overflow past the check
  if n < 0 || n > self.data.length() - self.at {
    raise OcctError("loads: the data is truncated")
  }
  let view = self.data[self.at:self.at + n]
  self.at += n
  view
}

///|
fn ByteReader::byte(self : ByteReader) -> Byte raise OcctError {
  self.take(1)[0]
}

///|
fn ByteReader::u64(self : ByteReader, n : Int32) -> UInt64 raise OcctError {
  let bytes = self.take(n)
  let mut v = 0UL
  for i in 0..<n {
    v = v | (bytes[i].to_uint64() << (8 * i))
  }
  v
}

///|
fn ByteReader::count(self : ByteReader) -> Int32 raise OcctError {
  let v = self.u64(4)
  if v > 0x7fffffffUL {
    raise OcctError("loads: the data is corrupt (a count out of range)")
  }
  v.to_int()
}

///|
fn ByteReader::double(self : ByteReader) -> Double raise OcctError {
  self.u64(8).reinterpret_as_double()
}

///|
fn ByteReader::brep(self : ByteReader) -> Shape raise OcctError {
  let n = self.count()
  deserialize_shape(self.take(n).to_owned())
}

///|
fn ByteReader::attributes(
  self : ByteReader,
) -> (String, @geometry.Color?) raise OcctError {
  let n = self.count()
  let label = @utf8.decode_lossy(self.take(n))
  let color = if self.byte() == b'\x00' {
    None
  } else {
    let (r, g, b, a) = (
      self.double(),
      self.double(),
      self.double(),
      self.double(),
    )
    Some(@geometry.Color::new(r, g, b, alpha=a))
  }
  (label, color)
}

///|
fn reader(data : Bytes, kind : Byte) -> ByteReader raise OcctError {
  let r : ByteReader = { data, at: 0, }
  if r.take(4).to_owned() != pickle_magic {
    raise OcctError("loads: not build123d pickle data")
  }
  if r.byte() != pickle_version {
    raise OcctError("loads: unsupported version")
  }
  if r.byte() != kind {
    raise OcctError(
      if kind == b'\x00' {
        "loads: the data is an assembly (use Assembly::loads)"
      } else {
        "loads: the data is not an assembly (use loads)"
      },
    )
  }
  r
}

///|
/// The shape written by `dumps`, with its label and colour, as its own type
/// (build123d's `pickle.loads(data)`).
pub fn loads(data : Bytes) -> Shape raise OcctError {
  let r = reader(data, b'\x00')
  let (label, color) = r.attributes()
  let shape = r.brep()
  shape.set_label(label)
  shape.set_color(color)
  shape
}

///|
/// `loads` as a given type: `let s : Solid = loads_as(data)`. Raises if the
/// data holds a shape of another type.
pub fn[T : ShapeLike] loads_as(data : Bytes) -> T raise OcctError {
  let shape = loads(data)
  let typed = T::from_data(shape.shape_data())
  // a CompSolid is held as a Solid
  if AnyShape::class_type(typed) != AnyShape::class_type(shape) {
    raise OcctError(
      "loads: the data is a \{shape.shape_type()}, not a \{AnyShape::class_type(typed)}",
    )
  }
  typed
}

///|
fn write_node(out : @buffer.Buffer, node : Assembly) -> Unit raise OcctError {
  write_attributes(out, node.shape.shape_data())
  out.write_uint_le(node.children.length().reinterpret_as_uint())
  if node.children.is_empty() {
    write_brep(out, node.shape)
    return
  }
  // a group's compound is rebuilt from its children: only its location is
  // written (build123d writes an empty compound at that location)
  let parts = node.location().to_trsf_parts()
  if parts == @geometry.Location::identity().to_trsf_parts() &&
    raw_location_is_identity(raw_of(node.shape)) {
    out.write_byte(b'\x00')
  } else {
    out.write_byte(b'\x01')
    for v in parts {
      out.write_double_le(v)
    }
  }
  for child in node.children {
    write_node(out, child)
  }
}

///|
/// Has the shape no TopLoc_Location at all?
fn raw_location_is_identity(raw : RawShape) -> Bool {
  location_of_raw(raw).to_trsf_parts() ==
  @geometry.Location::identity().to_trsf_parts()
}

///|
fn read_node(r : ByteReader) -> Assembly raise OcctError {
  let (label, color) = r.attributes()
  let count = r.count()
  if count == 0 {
    let shape = r.brep()
    shape.set_label(label)
    shape.set_color(color)
    return { shape, children: [], }
  }
  let location = if r.byte() == b'\x00' {
    None
  } else {
    let parts = Array::makei(13, _ => 0.0)
    for i in 0..<13 {
      parts[i] = r.double()
    }
    Some(@geometry.Location::from_trsf_parts(parts[:]))
  }
  let children = []
  for _ in 0..<count {
    children.push(read_node(r))
  }
  Assembly::new(children, label~, color?, location?)
}

///|
/// The assembly (its tree of shapes with their labels, colours and
/// locations) as bytes, build123d's `pickle.dumps` of a Compound with
/// children; read back with `Assembly::loads`.
pub fn Assembly::dumps(self : Assembly) -> Bytes raise OcctError {
  let out = header(b'\x01')
  write_node(out, self)
  out.to_bytes()
}

///|
/// The assembly written by `Assembly::dumps`, each group's compound rebuilt
/// from its children.
pub fn Assembly::loads(data : Bytes) -> Assembly raise OcctError {
  read_node(reader(data, b'\x01'))
}
