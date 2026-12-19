// build123d's import_dxf (import_dxf.py). build123d reads DXF with ezdxf;
// here a small reader takes the group codes of an ASCII DXF file and turns
// the model space entities into shapes the way build123d does.
//
// API differences: shapes come back as `@topology.Shape` (lines, arcs and
// splines are Edges, polylines Wires, filled SOLID/TRACE/3DFACE entities
// Faces, POINTs Vertices, TEXT and MTEXT the Compound of a Text's glyph
// faces, its Text attributes left behind: process_text and process_mtext
// give the Text objects themselves). Unsupported entities are reported in
// `warnings` ("Unable to convert X"); binary DXF is not read.

///|
priv struct DxfTag {
  code : Int32
  value : String
}

///|
priv struct DxfEntity {
  kind : String
  tags : Array[DxfTag]
  vertices : Array[DxfEntity] // POLYLINE vertices
}

///|
priv struct DxfBlock {
  name : String
  base : @geometry.Vector
  entities : Array[DxfEntity]
}

///|
priv struct DxfDoc {
  entities : Array[DxfEntity]
  blocks : Map[String, DxfBlock]
  inserting : Array[String] // the blocks being inserted, innermost last
}

///|
fn DxfEntity::first(self : DxfEntity, code : Int32) -> String? {
  for t in self.tags {
    if t.code == code {
      return Some(t.value)
    }
  }
  None
}

///|
fn parse_double(s : String) -> Double {
  @string.parse_double(s.trim(chars=" \t\r")) catch {
    _ => 0.0
  }
}

///|
fn parse_int(s : String) -> Int32 {
  @string.parse_int(s.trim(chars=" \t\r")) catch {
    _ => parse_double(s).to_int()
  }
}

///|
fn DxfEntity::num(
  self : DxfEntity,
  code : Int32,
  default~ : Double = 0.0,
) -> Double {
  match self.first(code) {
    Some(v) => parse_double(v)
    None => default
  }
}

///|
fn DxfEntity::int(
  self : DxfEntity,
  code : Int32,
  default~ : Int32 = 0,
) -> Int32 {
  match self.first(code) {
    Some(v) => parse_int(v)
    None => default
  }
}

///|
/// The point of group codes `code`, `code + 10`, `code + 20`.
fn DxfEntity::point(
  self : DxfEntity,
  code : Int32,
  default~ : @geometry.Vector = @geometry.Vector::new(0, 0, 0),
) -> @geometry.Vector {
  match self.first(code) {
    Some(_) =>
      @geometry.Vector::new(
        self.num(code),
        self.num(code + 10),
        self.num(code + 20),
      )
    None => default
  }
}

///|
fn read_dxf_tags(text : String) -> Array[DxfTag] raise {
  let lines = text
    .split("\n")
    .map(l => l.trim_end(chars="\r").to_owned())
    .collect()
  let tags = []
  let mut i = 0
  while i + 1 < lines.length() {
    let code_text = lines[i].trim(chars=" \t")
    if code_text == "" && i + 1 >= lines.length() - 1 {
      break
    }
    let code = @string.parse_int(code_text.to_owned()) catch {
      _ => raise value_error("not a group code")
    }
    tags.push({ code, value: lines[i + 1], })
    i += 2
  }
  tags
}

///|
/// The entities between `start` and the end of the section (or block), with
/// each POLYLINE's VERTEX entities gathered into it.
fn read_entities(
  tags : Array[DxfTag],
  start : Int32,
  stop_kinds : Array[String],
) -> (Array[DxfEntity], Int32) {
  let out : Array[DxfEntity] = []
  let mut i = start
  let mut open_polyline : DxfEntity? = None
  while i < tags.length() {
    let t = tags[i]
    if t.code != 0 {
      i += 1
      continue
    }
    let kind = t.value.trim(chars=" ").to_owned()
    if stop_kinds.contains(kind) {
      break
    }
    let body = []
    i += 1
    while i < tags.length() && tags[i].code != 0 {
      body.push(tags[i])
      i += 1
    }
    let entity = { kind, tags: body, vertices: [], }
    match (kind, open_polyline) {
      ("VERTEX", Some(p)) => p.vertices.push(entity)
      ("SEQEND", _) => open_polyline = None
      ("ATTRIB", _) => ()
      _ => {
        out.push(entity)
        if kind == "POLYLINE" {
          open_polyline = Some(entity)
        }
      }
    }
  }
  (out, i)
}

///|
fn parse_dxf(text : String) -> DxfDoc raise {
  let tags = read_dxf_tags(text)
  if !tags.iter().any(t => t.code == 0 && t.value.trim(chars=" ") == "SECTION") {
    raise value_error("no sections")
  }
  let doc = { entities: [], blocks: Map([]), inserting: [], }
  let mut i = 0
  while i < tags.length() {
    let t = tags[i]
    if t.code == 0 &&
      t.value.trim(chars=" ") == "SECTION" &&
      i + 1 < tags.length() {
      let name = tags[i + 1].value.trim(chars=" ").to_owned()
      if name == "ENTITIES" {
        let (entities, next) = read_entities(tags, i + 2, ["ENDSEC"])
        doc.entities.append(entities)
        i = next
        continue
      } else if name == "BLOCKS" {
        let mut k = i + 2
        while k < tags.length() &&
              !(tags[k].code == 0 && tags[k].value.trim(chars=" ") == "ENDSEC") {
          if tags[k].code == 0 && tags[k].value.trim(chars=" ") == "BLOCK" {
            let mut j = k + 1
            let head = []
            while j < tags.length() && tags[j].code != 0 {
              head.push(tags[j])
              j += 1
            }
            let header = { kind: "BLOCK", tags: head, vertices: [], }
            let (entities, next) = read_entities(tags, j, ["ENDBLK"])
            let name = header.first(2).unwrap_or("")
            doc.blocks[name.to_upper()] = {
              name,
              base: header.point(10),
              entities,
            }
            k = next + 1
          } else {
            k += 1
          }
        }
        i = k
        continue
      }
    }
    i += 1
  }
  doc
}

// ---------------------------------------------------------------------------
// Entities to shapes

///|
fn as_shape(s : &@topology.AnyShape) -> @topology.Shape {
  @topology.Shape::from_any(s)
}

///|
/// build123d CenterArc with a numeric arc size.
fn center_arc(
  center : @geometry.Vector,
  radius : Double,
  start_angle : Double,
  arc_size : Double,
) -> @topology.Edge raise {
  let direction : @enums.AngularDirection = if arc_size > 0.0 {
    CounterClockwise
  } else {
    Clockwise
  }
  let normalized = py_mod(arc_size + 360.0, 360.0)
  let end_angle = start_angle + normalized
  let start_angle = if normalized == 360.0 { end_angle } else { start_angle }
  @topology.Edge::make_circle(
    radius,
    plane=@geometry.Plane::new(origin=center),
    start_angle~,
    end_angle~,
    angular_direction=direction,
  )
}

///|
/// build123d EllipticalCenterArc with a numeric arc size.
fn elliptical_center_arc(
  center : @geometry.Vector,
  x_radius : Double,
  y_radius : Double,
  start_angle : Double,
  arc_size : Double,
  rotation : Double,
) -> @topology.Edge raise {
  let r = rotation * @math.PI / 180.0
  @topology.Edge::make_ellipse(
    x_radius,
    y_radius,
    plane=@geometry.Plane::new(
      origin=center,
      x_dir=@geometry.Vector::new(@math.cos(r), @math.sin(r), 0),
    ),
    start_angle~,
    end_angle=start_angle + arc_size,
    angular_direction=if arc_size >= 0.0 { CounterClockwise } else { Clockwise },
  )
}

///|
/// build123d SagittaArc: the arc from `start` to `end` whose middle is
/// `sagitta` to the left of the chord.
fn sagitta_arc(
  start : @geometry.Vector,
  end : @geometry.Vector,
  sagitta : Double,
) -> @topology.Edge raise {
  let mid = start.add(end).multiply(0.5)
  let chord = end.sub(start).normalized().multiply(sagitta.abs())
  let offset = if sagitta > 0.0 {
    @geometry.Vector::new(-chord.y, chord.x, chord.z)
  } else {
    @geometry.Vector::new(chord.y, -chord.x, chord.z)
  }
  @topology.Edge::make_three_point_arc(start, mid.add(offset), end)
}

///|
fn py_mod(a : Double, b : Double) -> Double {
  a - b * (a / b).floor()
}

///|
fn dist(a : @geometry.Vector, b : @geometry.Vector) -> Double {
  a.sub(b).length()
}

///|
/// build123d `_convert_bulge_polyline`: points are (x, y, bulge).
fn convert_bulge_polyline(
  points : Array[(Double, Double, Double)],
  closed : Bool,
  z_value : Double,
  label : String,
  warnings : Array[String],
) -> @topology.Shape? raise {
  let edges = []
  let n = points.length()
  let segments = if closed { n } else { n - 1 }
  for i in 0..<segments {
    let (x0, y0, b) = points[i]
    let (x1, y1, _) = points[(i + 1) % n]
    let start = @geometry.Vector::new(x0, y0, z_value)
    let end = @geometry.Vector::new(x1, y1, z_value)
    let bulge = -1.0 * b
    if dist(start, end) < @geometry.tolerance {
      continue
    }
    if bulge.abs() < @geometry.tolerance {
      edges.push(@topology.Edge::make_line(start, end))
    } else {
      edges.push(sagitta_arc(start, end, bulge * dist(start, end) / 2.0))
    }
  }
  if edges.is_empty() {
    warnings.push("Skipping degenerate \{label}")
    return None
  }
  if edges.length() == 1 {
    return Some(as_shape(edges[0]))
  }
  Some(as_shape(@topology.Wire::new(edges)))
}

///|
/// The OCS to WCS map of an extrusion direction (DXF's arbitrary axis
/// algorithm).
fn ocs_to_wcs(
  extrusion : @geometry.Vector,
  p : @geometry.Vector,
) -> @geometry.Vector raise {
  let n = extrusion.normalized()
  if n.x == 0.0 && n.y == 0.0 && n.z == 1.0 {
    return p
  }
  let ax = if n.x.abs() < 1.0 / 64.0 && n.y.abs() < 1.0 / 64.0 {
    @geometry.Vector::new(0, 1, 0).cross(n).normalized()
  } else {
    @geometry.Vector::new(0, 0, 1).cross(n).normalized()
  }
  let ay = n.cross(ax).normalized()
  ax.multiply(p.x).add(ay.multiply(p.y)).add(n.multiply(p.z))
}

///|
/// The four corners of a filled entity in outline order (ezdxf's
/// `wcs_vertices`).
fn filled_vertices(entity : DxfEntity) -> Array[@geometry.Vector] raise {
  let v0 = entity.point(10)
  let v1 = entity.point(11)
  let v2 = entity.point(12)
  let v3 = entity.point(13, default=v2)
  let corners = if v3 == v2 {
    [v0, v1, v2]
  } else if entity.kind == "3DFACE" {
    [v0, v1, v2, v3]
  } else {
    // SOLID and TRACE store the corners in the order 0, 1, 3, 2
    [v0, v1, v3, v2]
  }
  if entity.kind == "3DFACE" {
    corners
  } else {
    let extrusion = entity.point(210, default=@geometry.Vector::new(0, 0, 1))
    corners.map(p => ocs_to_wcs(extrusion, p)) catch {
      _ => corners
    }
  }
}

///|
/// build123d `process_spline`.
fn process_spline(entity : DxfEntity) -> @topology.Edge raise {
  let control_points = []
  let fit_points = []
  let knots = []
  let weights = []
  let mut i = 0
  let tags = entity.tags
  while i < tags.length() {
    let t = tags[i]
    let xyz = fn() {
      @geometry.Vector::new(
        parse_double(t.value),
        if i + 1 < tags.length() {
          parse_double(tags[i + 1].value)
        } else {
          0.0
        },
        if i + 2 < tags.length() && tags[i + 2].code == t.code + 20 {
          parse_double(tags[i + 2].value)
        } else {
          0.0
        },
      )
    }
    match t.code {
      10 => control_points.push(xyz())
      11 => fit_points.push(xyz())
      40 => knots.push(parse_double(t.value))
      41 => weights.push(parse_double(t.value))
      _ => ()
    }
    i += 1
  }
  let degree = entity.int(71, default=3)
  let periodic = (entity.int(70) & 2) != 0
  if !control_points.is_empty() && !knots.is_empty() {
    return @topology.io_make_bspline(
      control_points,
      knots,
      degree,
      weights~,
      periodic~,
    )
  }
  if !fit_points.is_empty() {
    let tangents = match (entity.first(12), entity.first(13)) {
      (Some(_), Some(_)) => [entity.point(12), entity.point(13)]
      _ => []
    }
    return @topology.Edge::make_spline(fit_points, tangents~)
  }
  raise value_error(
    "Unsupported SPLINE entity: missing control points and knots",
  )
}

///|
/// The start angle and signed size of a HATCH arc or ellipse edge from its
/// group codes 50, 51 and 73. A clockwise edge (73 = 0) stores its angles
/// clockwise, as 360 - angle (ezdxf turns them into counter-clockwise
/// start 360 - end and end 360 - start): it starts at 360 - start and runs
/// clockwise to 360 - end. (build123d starts it at ezdxf's start angle,
/// which draws the mirror image of the arc.)
fn hatch_angles(start : Double, end : Double, ccw : Double) -> (Double, Double) {
  if ccw != 0.0 {
    (start, end - start)
  } else {
    (360.0 - start, -(end - start))
  }
}

///|
/// build123d `process_hatch`: the boundary paths the hatch style renders,
/// polyline paths as bulge polylines and edge paths as their edges.
fn process_hatch(
  entity : DxfEntity,
  warnings : Array[String],
) -> Array[@topology.Shape] raise {
  let tags = entity.tags
  let z_value = entity.num(30)
  let style = entity.int(75)
  let out = []
  let mut i = 0
  while i < tags.length() && tags[i].code != 91 {
    i += 1
  }
  if i >= tags.length() {
    return out
  }
  let path_count = parse_int(tags[i].value)
  i += 1
  let num = fn(k : Int32) { parse_double(tags[k].value) }
  // the value of the next tag with `code`, from i on
  let next = fn(code : Int32) -> Double {
    while i < tags.length() && tags[i].code != code {
      i += 1
    }
    if i >= tags.length() {
      return 0.0
    }
    let v = num(i)
    i += 1
    v
  }
  for _ in 0..<path_count {
    let flags = next(92).to_int()
    let shape = if (flags & 2) != 0 {
      let has_bulge = next(72).to_int() != 0
      let closed = next(73).to_int() != 0
      let n = next(93).to_int()
      let points = []
      for _ in 0..<n {
        let x = next(10)
        let y = next(20)
        let b = if has_bulge && i < tags.length() && tags[i].code == 42 {
          let v = num(i)
          i += 1
          v
        } else {
          0.0
        }
        points.push((x, y, b))
      }
      convert_bulge_polyline(points, closed, z_value, "HATCH", warnings)
    } else {
      let n = next(93).to_int()
      let edges = []
      for _ in 0..<n {
        let kind = next(72).to_int()
        match kind {
          1 => {
            let (x0, y0, x1, y1) = (next(10), next(20), next(11), next(21))
            edges.push(
              @topology.Edge::make_line(
                @geometry.Vector::new(x0, y0, z_value),
                @geometry.Vector::new(x1, y1, z_value),
              ),
            )
          }
          2 => {
            let (cx, cy, r) = (next(10), next(20), next(40))
            let (s, size) = hatch_angles(next(50), next(51), next(73))
            edges.push(
              center_arc(@geometry.Vector::new(cx, cy, z_value), r, s, size),
            )
          }
          3 => {
            let (cx, cy, mx, my) = (next(10), next(20), next(11), next(21))
            let ratio = next(40)
            let (s, size) = hatch_angles(next(50), next(51), next(73))
            let x_radius = (mx * mx + my * my).sqrt()
            edges.push(
              elliptical_center_arc(
                @geometry.Vector::new(cx, cy, z_value),
                x_radius,
                x_radius * ratio,
                s,
                size,
                @math.atan2(my, mx) * 180.0 / @math.PI,
              ),
            )
          }
          4 => {
            let degree = next(94).to_int()
            let rational = next(73) != 0.0
            let periodic = next(74) != 0.0
            let nk = next(95).to_int()
            let nc = next(96).to_int()
            let knots = Array::makei(nk, _ => next(40))
            let points = []
            let weights = []
            for _ in 0..<nc {
              let x = next(10)
              let y = next(20)
              points.push(@geometry.Vector::new(x, y, z_value))
              if rational && i < tags.length() && tags[i].code == 42 {
                weights.push(num(i))
                i += 1
              }
            }
            edges.push(
              @topology.io_make_bspline(
                points,
                knots,
                degree,
                weights~,
                periodic~,
              ),
            )
          }
          _ => raise value_error("Unsupported HATCH edge type: \{kind}")
        }
      }
      if edges.is_empty() {
        None
      } else if edges.length() == 1 {
        Some(as_shape(edges[0]))
      } else {
        Some(as_shape(@topology.Wire::new(edges)))
      }
    }
    // ezdxf's rendering_paths: style 1 keeps external and outermost paths,
    // style 2 external paths only
    let rendered = match style {
      1 => (flags & (1 | 16)) != 0
      2 => (flags & 1) != 0
      _ => true
    }
    if rendered && shape is Some(s) {
      out.push(s)
    }
  }
  out
}

///|
fn process_entity(
  entity : DxfEntity,
  doc : DxfDoc,
  warnings : Array[String],
) -> Array[@topology.Shape] raise {
  match entity.kind {
    "LINE" => {
      let start = entity.point(10)
      let end = entity.point(11)
      if dist(start, end) < @geometry.tolerance {
        warnings.push("Skipping degenerate LINE")
        return []
      }
      [as_shape(@topology.Edge::make_line(start, end))]
    }
    "CIRCLE" =>
      [
        as_shape(
          @topology.Edge::make_circle(
            entity.num(40),
            plane=@geometry.Plane::new(origin=entity.point(10)),
          ),
        ),
      ]
    "ARC" => {
      // ezdxf's angles(): from the start angle counter-clockwise to the end
      let start = py_mod(entity.num(50), 360.0)
      let mut stop = py_mod(entity.num(51), 360.0)
      if stop <= start {
        stop += 360.0
      }
      let arc_size = py_mod(stop - start + 360.0, 360.0)
      [as_shape(center_arc(entity.point(10), entity.num(40), start, arc_size))]
    }
    "ELLIPSE" => {
      let major = entity.point(11)
      let x_radius = (major.x * major.x + major.y * major.y).sqrt()
      let y_radius = x_radius * entity.num(40, default=1.0)
      let rotation = @math.atan2(major.y, major.x) * 180.0 / @math.PI
      let start = entity.num(41)
      let end = entity.num(42, default=2.0 * @math.PI)
      let start_angle = start * 180.0 / @math.PI
      let arc_size = py_mod((end - start) * 180.0 / @math.PI + 360.0, 360.0)
      [
        as_shape(
          elliptical_center_arc(
            entity.point(10),
            x_radius,
            y_radius,
            start_angle,
            arc_size,
            rotation,
          ),
        ),
      ]
    }
    "LWPOLYLINE" => {
      let points : Array[(Double, Double, Double)] = []
      for t in entity.tags {
        match t.code {
          10 => points.push((parse_double(t.value), 0.0, 0.0))
          20 =>
            if points.last() is Some((x, _, b)) {
              points[points.length() - 1] = (x, parse_double(t.value), b)
            }
          42 =>
            if points.last() is Some((x, y, _)) {
              points[points.length() - 1] = (x, y, parse_double(t.value))
            }
          _ => ()
        }
      }
      if points.length() < 2 {
        warnings.push("Skipping degenerate LWPOLYLINE")
        return []
      }
      let closed = (entity.int(70) & 1) != 0
      match
        convert_bulge_polyline(
          points,
          closed,
          entity.num(38),
          "LWPOLYLINE",
          warnings,
        ) {
        Some(s) => [s]
        None => []
      }
    }
    "POLYLINE" => {
      let flags = entity.int(70)
      if (flags & 8) != 0 {
        raise value_error("Unsupported POLYLINE mode: AcDb3dPolyline")
      } else if (flags & 16) != 0 {
        raise value_error("Unsupported POLYLINE mode: AcDbPolygonMesh")
      } else if (flags & 64) != 0 {
        raise value_error("Unsupported POLYLINE mode: AcDbPolyFaceMesh")
      }
      if entity.vertices.length() < 2 {
        warnings.push("Skipping degenerate POLYLINE")
        return []
      }
      let points = entity.vertices.map(v => {
        let p = v.point(10)
        (p.x, p.y, v.num(42))
      })
      let z_value = entity.vertices[0].num(30)
      match
        convert_bulge_polyline(
          points,
          (flags & 1) != 0,
          z_value,
          "POLYLINE",
          warnings,
        ) {
        Some(s) => [s]
        None => []
      }
    }
    "POINT" => {
      let p = entity.point(10)
      [as_shape(@topology.Vertex::new(p.x, p.y, p.z))]
    }
    "SPLINE" => [as_shape(process_spline(entity))]
    "SOLID" | "TRACE" | "3DFACE" =>
      [
        as_shape(
          @topology.Face::new(
            @topology.Wire::make_polygon(filled_vertices(entity)),
          ),
        ),
      ]
    "HATCH" => process_hatch(entity, warnings)
    "INSERT" => process_insert(entity, doc, warnings)
    "TEXT" => [as_shape(process_text(entity))]
    "MTEXT" => [as_shape(process_mtext(entity))]
    kind => {
      warnings.push("Unable to convert \{kind}")
      []
    }
  }
}

///|
/// build123d `process_text`: TEXT (group codes 1 text, 10 insert, 11 align
/// point, 40 height, 50 rotation, 72/73 alignment) as a Text.
fn process_text(entity : DxfEntity) -> @build123d.Text raise {
  let h_alignment : @enums.TextAlign = match entity.int(72) {
    1 | 4 => Center // centre, middle
    2 => Right
    _ => Left // left, aligned, fit
  }
  let v_alignment : @enums.TextAlign = match entity.int(73) {
    2 => Center
    3 => Top
    _ => Bottom // baseline approximated by the bottom
  }
  let position = if (entity.int(72) != 0 || entity.int(73) != 0) &&
    entity.first(11) is Some(_) {
    entity.point(11)
  } else {
    entity.point(10)
  }
  @build123d.Text(
    entity.first(1).unwrap_or(""),
    entity.num(40, default=2.5), // ezdxf's default height
    rotation=entity.num(50),
    text_align=(h_alignment, v_alignment),
  ).at(@build123d.Pos::of(position))
}

///|
/// build123d `process_mtext`: MTEXT (text in codes 3 then 1, 10 insert, 40
/// character height, 50 rotation, 71 attachment point) as a Text of its
/// plain text.
fn process_mtext(entity : DxfEntity) -> @build123d.Text raise {
  let text_align : (@enums.TextAlign, @enums.TextAlign) = match entity.int(71) {
    2 => (Center, TopFirstLine)
    3 => (Right, TopFirstLine)
    4 => (Left, Center)
    5 => (Center, Center)
    6 => (Right, Center)
    7 => (Left, Bottom)
    8 => (Center, Bottom)
    9 => (Right, Bottom)
    _ => (Left, TopFirstLine)
  }
  let raw = StringBuilder::StringBuilder()
  for t in entity.tags {
    if t.code == 3 {
      raw.write_string(t.value)
    }
  }
  raw.write_string(entity.first(1).unwrap_or(""))
  @build123d.Text(
    mtext_plain_text(raw.to_string()),
    entity.num(40, default=2.5),
    rotation=entity.num(50),
    text_align~,
  ).at(@build123d.Pos::of(entity.point(10)))
}

///|
/// The text of an MTEXT without its inline formatting (ezdxf `plain_text`):
/// `\P` is a line break, `\~` a space, `\S a^b;` a stacked fraction
/// shown as a/b; font, height, colour and other `\X...;` codes, the
/// underline/overline/strike toggles and grouping braces go.
fn mtext_plain_text(raw : String) -> String {
  let chars = raw.to_array()
  let out = StringBuilder::StringBuilder()
  let n = chars.length()
  let mut i = 0
  while i < n {
    let c = chars[i]
    if c == '{' || c == '}' {
      i += 1
      continue
    }
    if c != '\\' || i + 1 >= n {
      out.write_char(c)
      i += 1
      continue
    }
    let code = chars[i + 1]
    match code {
      'P' | 'X' => {
        out.write_char('\n')
        i += 2
      }
      '~' => {
        out.write_char(' ')
        i += 2
      }
      '\\' | '{' | '}' => {
        out.write_char(code)
        i += 2
      }
      'L' | 'l' | 'O' | 'o' | 'K' | 'k' => i += 2
      'S' => {
        // stacked text up to ';': a^b, a/b or a#b
        i += 2
        while i < n && chars[i] != ';' {
          let s = chars[i]
          out.write_char(if s == '^' || s == '#' { '/' } else { s })
          i += 1
        }
        i += 1
      }
      'f' | 'F' | 'H' | 'W' | 'Q' | 'T' | 'A' | 'C' | 'c' | 'p' => {
        // a code with an argument ending at ';'
        i += 2
        while i < n && chars[i] != ';' {
          i += 1
        }
        i += 1
      }
      _ => {
        out.write_char(code)
        i += 2
      }
    }
  }
  out.to_string()
}

///|
/// build123d `process_insert`: the block's shapes placed (and arrayed) as the
/// INSERT says: base point to the origin, scaled, rotated about Z, moved to
/// the insertion point.
fn process_insert(
  entity : DxfEntity,
  doc : DxfDoc,
  warnings : Array[String],
) -> Array[@topology.Shape] raise {
  let name = entity.first(2).unwrap_or("")
  let block = match doc.blocks.get(name.to_upper()) {
    Some(b) => b
    None => raise value_error("Undefined block: \{name}")
  }
  // a block that (indirectly) inserts itself would never end
  if doc.inserting.contains(name.to_upper()) {
    raise value_error("Recursive block reference: \{name}")
  }
  doc.inserting.push(name.to_upper())
  let insert = entity.point(10)
  let sx = entity.num(41, default=1.0)
  let sy = entity.num(42, default=1.0)
  let sz = {
    let z = entity.num(43, default=1.0)
    if z == 0.0 {
      1.0
    } else {
      z
    }
  }
  let angle = entity.num(50) * @math.PI / 180.0
  let (c, s) = (@math.cos(angle), @math.sin(angle))
  let columns = entity.int(70, default=1)
  let rows = entity.int(71, default=1)
  let column_spacing = entity.num(44)
  let row_spacing = entity.num(45)
  let base = block.base
  let out = []
  for block_entity in block.entities {
    for shape in process_entity(block_entity, doc, warnings) {
      for row in 0..<rows {
        for column in 0..<columns {
          let ox = column.to_double() * column_spacing * sx
          let oy = row.to_double() * row_spacing * sy
          let tx = insert.x + c * ox - s * oy
          let ty = insert.y + s * ox + c * oy
          let tz = insert.z
          // p' = R S (p - base) + t
          let l = [c * sx, -s * sy, 0.0, s * sx, c * sy, 0.0, 0.0, 0.0, sz]
          let lb = [
            l[0] * base.x + l[1] * base.y + l[2] * base.z,
            l[3] * base.x + l[4] * base.y + l[5] * base.z,
            l[6] * base.x + l[7] * base.y + l[8] * base.z,
          ]
          out.push(
            @topology.io_affine_transform(shape, [
              l[0],
              l[1],
              l[2],
              tx - lb[0],
              l[3],
              l[4],
              l[5],
              ty - lb[1],
              l[6],
              l[7],
              l[8],
              tz - lb[2],
            ]),
          )
        }
      }
    }
  }
  doc.inserting.pop() |> ignore
  out
}

///|
/// Import the model space of a DXF file as shapes (build123d `import_dxf`).
/// What could not be converted is reported in `warnings`, if given.
pub fn import_dxf(
  dxf_file : String,
  warnings~ : Array[String] = [],
) -> Array[@topology.Shape] raise {
  if !@topology.path_exists(dxf_file) {
    raise @topology.FileNotFoundError(dxf_file)
  }
  let bytes = @topology.read_file(dxf_file)
  // only a file that cannot be read becomes "Failed to read" (ezdxf's
  // DXFStructureError); errors converting its entities stay as they are
  import_dxf_text(dxf_decode(bytes), warnings~) catch {
    @geometry.ValueError("Failed to read DXF text") =>
      raise value_error("Failed to read \{dxf_file}")
    e => raise e
  }
}

///|
/// `import_dxf` of the text of a DXF file.
pub fn import_dxf_text(
  text : String,
  warnings~ : Array[String] = [],
) -> Array[@topology.Shape] raise {
  let doc = parse_dxf(text) catch {
    _ => raise value_error("Failed to read DXF text")
  }
  let out = []
  for entity in doc.entities {
    if entity.int(67) == 1 {
      continue // paper space
    }
    out.append(process_entity(entity, doc, warnings))
  }
  out
}

///|
/// The text of a DXF file as ezdxf reads it: UTF-8 from R2007 ($ACADVER
/// AC1021 and later), else one byte per character.
fn dxf_decode(bytes : Bytes) -> String {
  let text = latin1(bytes)
  let version = match text.find("$ACADVER") {
    Some(i) => {
      // the value two lines further on: "$ACADVER", " 1", "AC1032"
      let lines = text.view(start_offset=i).split("\n").take(3).collect()
      if lines.length() == 3 {
        lines[2].trim(chars=" \t\r").to_owned()
      } else {
        ""
      }
    }
    None => ""
  }
  if version >= "AC1021" {
    @utf8.decode_lossy(bytes)
  } else {
    text
  }
}

///|
fn latin1(bytes : Bytes) -> String {
  let sb = StringBuilder()
  for b in bytes {
    sb.write_char(b.to_int().unsafe_to_char())
  }
  sb.to_string()
}
