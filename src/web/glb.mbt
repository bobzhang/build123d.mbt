// The part on screen as binary glTF (.glb): the page's own mesh, one
// primitive per finish, turned from z up in millimetres to glTF's y up
// in metres. Written here rather than by OpenCascade's glTF writer, which
// would add about 0.9 MB (gzipped) to the page's WebAssembly.

///|
/// A #rrggbb colour as linear RGB, for glTF's colour factors.
fn linear_rgb(hex : String) -> (Double, Double, Double) {
  let channel = (i : Int32) => {
    let digit = (c : UInt16) => {
      let c = c.to_int()
      if c >= '0'.to_int() && c <= '9'.to_int() {
        c - '0'.to_int()
      } else if c >= 'a'.to_int() && c <= 'f'.to_int() {
        c - 'a'.to_int() + 10
      } else if c >= 'A'.to_int() && c <= 'F'.to_int() {
        c - 'A'.to_int() + 10
      } else {
        0
      }
    }
    let s = if hex.length() >= 7 {
      (digit(hex.code_unit_at(1 + 2 * i)) * 16 +
      digit(hex.code_unit_at(2 + 2 * i))).to_double() /
      255.0
    } else {
      0.8
    }
    // sRGB to linear
    if s <= 0.04045 {
      s / 12.92
    } else {
      @math.pow((s + 0.055) / 1.055, 2.4)
    }
  }
  (channel(0), channel(1), channel(2))
}

///|
/// A number for the JSON part: finite, shortest form.
fn num(x : Double) -> String {
  if x.is_nan() || x.is_inf() {
    "0"
  } else {
    x.to_string()
  }
}

///|
/// Per-vertex normals: the sum of the faces around each vertex, as the
/// page's view computes them.
fn vertex_normals(mesh : Mesh) -> FixedArray[Double] {
  let v = mesh.vertices
  let n = FixedArray::make(v.length(), 0.0)
  let t = mesh.triangles
  let mut i = 0
  while i + 2 < t.length() {
    let a = t[i].to_int() * 3
    let b = t[i + 1].to_int() * 3
    let c = t[i + 2].to_int() * 3
    let (ux, uy, uz) = (v[b] - v[a], v[b + 1] - v[a + 1], v[b + 2] - v[a + 2])
    let (wx, wy, wz) = (v[c] - v[a], v[c + 1] - v[a + 1], v[c + 2] - v[a + 2])
    let (nx, ny, nz) = (uy * wz - uz * wy, uz * wx - ux * wz, ux * wy - uy * wx)
    for k in [a, b, c] {
      n[k] += nx
      n[k + 1] += ny
      n[k + 2] += nz
    }
    i += 3
  }
  let mut k = 0
  while k + 2 < n.length() {
    let l = (n[k] * n[k] + n[k + 1] * n[k + 1] + n[k + 2] * n[k + 2]).sqrt()
    if l > 0.0 {
      n[k] /= l
      n[k + 1] /= l
      n[k + 2] /= l
    } else {
      n[k + 2] = 1.0
    }
    k += 3
  }
  n
}

///|
/// The mesh as a .glb file; `paint` is the colour of the first finish.
fn glb(mesh : Mesh, paint : String) -> Bytes {
  let count = mesh.vertices.length() / 3
  let normals = vertex_normals(mesh)
  let bin = @buffer.new()
  // positions, then normals, then each part's indices
  let lo = [1.0e300, 1.0e300, 1.0e300]
  let hi = [-1.0e300, -1.0e300, -1.0e300]
  for i in 0..<mesh.vertices.length() {
    // the bounds of what is written: the coordinates as 32-bit floats
    let f = Float::from_double(mesh.vertices[i])
    let x = f.to_double()
    lo[i % 3] = lo[i % 3].min(x)
    hi[i % 3] = hi[i % 3].max(x)
    bin.write_float_le(f)
  }
  for x in normals {
    bin.write_float_le(Float::from_double(x))
  }
  let index_start = bin.length()
  for x in mesh.triangles {
    bin.write_uint_le(x.to_int().reinterpret_as_uint())
  }
  let views = [
    "{\"buffer\":0,\"byteOffset\":0,\"byteLength\":\{count * 12},\"target\":34962}",
    "{\"buffer\":0,\"byteOffset\":\{count * 12},\"byteLength\":\{count * 12},\"target\":34962}",
    "{\"buffer\":0,\"byteOffset\":\{index_start},\"byteLength\":\{mesh.triangles.length() * 4},\"target\":34963}",
  ]
  let accessors = [
    "{\"bufferView\":0,\"componentType\":5126,\"count\":\{count},\"type\":\"VEC3\",\"min\":[\{num(lo[0])},\{num(lo[1])},\{num(lo[2])}],\"max\":[\{num(hi[0])},\{num(hi[1])},\{num(hi[2])}]}",
    "{\"bufferView\":1,\"componentType\":5126,\"count\":\{count},\"type\":\"VEC3\"}",
  ]
  // one primitive per part: its run of triangles, with its finish
  let primitives = []
  let used : Array[Int32] = []
  let g = mesh.groups
  let mut i = 0
  while i + 2 < g.length() {
    let first = g[i].to_int()
    let tris = g[i + 1].to_int()
    let finish = g[i + 2].to_int().clamp(min=0, max=@spec.finishes.length() - 1)
    if tris > 0 {
      let material = match used.search(finish) {
        Some(k) => k
        None => {
          used.push(finish)
          used.length() - 1
        }
      }
      accessors.push(
        "{\"bufferView\":2,\"byteOffset\":\{first * 12},\"componentType\":5125,\"count\":\{tris * 3},\"type\":\"SCALAR\"}",
      )
      primitives.push(
        "{\"attributes\":{\"POSITION\":0,\"NORMAL\":1},\"indices\":\{accessors.length() - 1},\"material\":\{material}}",
      )
    }
    i += 3
  }
  let materials = used.map(k => {
    let f = @spec.finishes[k]
    let (r, gr, b) = linear_rgb(if f.color == "" { paint } else { f.color })
    let glow = if f.emissive == "" {
      ""
    } else {
      let (er, eg, eb) = linear_rgb(f.emissive)
      let s = f.emissive_strength
      ",\"emissiveFactor\":[\{num(er * s)},\{num(eg * s)},\{num(eb * s)}]"
    }
    "{\"name\":\"\{f.name}\",\"pbrMetallicRoughness\":{\"baseColorFactor\":[\{num(r)},\{num(gr)},\{num(b)},1],\"metallicFactor\":\{num(f.metalness)},\"roughnessFactor\":\{num(f.roughness)}}\{glow}}"
  })
  // z up in millimetres to y up in metres: a quarter turn about x
  let json =
    $|{"asset":{"version":"2.0","generator":"build123d.mbt gallery"},"scene":0,"scenes":[{"nodes":[0]}],
    $|"nodes":[{"mesh":0,"rotation":[-0.7071067811865476,0,0,0.7071067811865476],"scale":[0.001,0.001,0.001]}],
    $|"meshes":[{"primitives":[\{primitives.join(",")}]}],"materials":[\{materials.join(",")}],
    $|"buffers":[{"byteLength":\{bin.length()}}],"bufferViews":[\{views.join(",")}],
    $|"accessors":[\{accessors.join(",")}]}
  let text = @buffer.new()
  text.write_string_utf8(json.replace_all(old="\n", new=""))
  while text.length() % 4 != 0 {
    text.write_byte(b' ')
  }
  while bin.length() % 4 != 0 {
    bin.write_byte(b'\x00')
  }
  let out = @buffer.new()
  out.write_uint_le(0x46546C67) // "glTF"
  out.write_uint_le(2)
  out.write_uint_le(
    (12 + 8 + text.length() + 8 + bin.length()).reinterpret_as_uint(),
  )
  out.write_uint_le(text.length().reinterpret_as_uint())
  out.write_uint_le(0x4E4F534A) // "JSON"
  out.write_bytesview(text.to_bytes())
  out.write_uint_le(bin.length().reinterpret_as_uint())
  out.write_uint_le(0x004E4942) // "BIN"
  out.write_bytesview(bin.to_bytes())
  out.to_bytes()
}
