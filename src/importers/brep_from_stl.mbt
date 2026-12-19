// build123d's brep_from_stl.py: analytic B-rep faces (planes, cylinders and
// spheres) rebuilt from a triangulated mesh (an STL import, or the faces of
// any shape), plus build123d code that rebuilds them.
//
// The pipeline is build123d's: a mesh index (face centres, normals,
// adjacency); planes from the faces of the cleaned mesh; spheres from
// connected faces whose neighbour radii agree, fitted by least squares and
// grown; cylinders from sewn groups of equal-area faces and from local
// seeds, fitted from the clustered cross products of normals and the
// clustered intersections of projected normals, grown, refitted, validated
// and merged; then the remaining coplanar components as planes.
//
// numpy and scipy are replaced by small exact equivalents: DBSCAN over all
// pairs (instead of a k-d tree), union-find connected components, a
// one-sided Jacobi SVD for the plane fits and the sphere's least squares
// (with numpy's rank cutoff).
//
// API differences: `detect_primitives` returns the code as MoonBit for this
// port (`let r0 = @build123d.Rectangle(...).at(...).face()` ...) instead of
// Python, ordered by build123d's key (plane name, then offset). The mesh
// must have one face per triangle (e.g. `Mesher::read`); the single
// triangulated face `import_stl` returns has no surface to measure. The
// helpers stay private (build123d's `fit_local_cylinder`, `detect_spheres`
// etc. are public there).

///|
let bfs_eps : Double = 1.0e-9

///|
let bfs_inf : Double = 1.0 / 0.0

///|
/// A stable merge sort (Python's sorted) by a three-way comparison.
fn[T] stable_sort(items : Array[T], cmp : (T, T) -> Int32) -> Unit {
  let n = items.length()
  if n < 2 {
    return
  }
  let mid = n / 2
  let left = items[0:mid].to_owned()
  let right = items[mid:].to_owned()
  stable_sort(left, cmp)
  stable_sort(right, cmp)
  let mut i = 0
  let mut j = 0
  for k in 0..<n {
    if j >= right.length() || (i < left.length() && cmp(left[i], right[j]) <= 0) {
      items[k] = left[i]
      i += 1
    } else {
      items[k] = right[j]
      j += 1
    }
  }
}

///|
priv struct FaceSample {
  index : Int32
  face : @topology.Face
  center : @geometry.Vector
  normal : @geometry.Vector
}

///|
priv struct PlanePatch {
  face_indices : Array[Int32] // sorted
  origin : @geometry.Vector
  normal : @geometry.Vector
  u_min : Double
  u_max : Double
  v_min : Double
  v_max : Double
}

///|
priv struct CylinderPatch {
  face_indices : Array[Int32]
  axis_point : @geometry.Vector
  axis_direction : @geometry.Vector
  radius : Double
  normal_sign : Int32
  residual : Double
}

///|
priv struct SpherePatch {
  face_indices : Array[Int32]
  center : @geometry.Vector
  radius : Double
  residual : Double
}

///|
priv enum Patch {
  PlaneP(PlanePatch)
  CylinderP(CylinderPatch)
  SphereP(SpherePatch)
}

///|
priv struct MeshIndex {
  faces : Array[@topology.Face]
  samples : Array[FaceSample]
  face_key_lookup : Map[String, Int32]
  mut adjacency : Array[Array[Int32]]? // sorted neighbours of each face
}

// ---------------------------------------------------------------------------
// Index sets (Python sets of face indices, iterated in increasing order)

///|
fn set_of(items : Array[Int32]) -> Array[Int32] {
  let out = items.copy()
  out.sort()
  let dedup = []
  for i, v in out {
    if i == 0 || v != out[i - 1] {
      dedup.push(v)
    }
  }
  dedup
}

///|
fn set_union(a : Array[Int32], b : Array[Int32]) -> Array[Int32] {
  set_of(a + b)
}

///|
fn set_contains(s : Array[Int32], v : Int32) -> Bool {
  s.binary_search(v) is Ok(_)
}

///|
fn set_minus(a : Array[Int32], b : Array[Int32]) -> Array[Int32] {
  a.filter(v => !set_contains(b, v))
}

///|
fn set_intersect(a : Array[Int32], b : Array[Int32]) -> Array[Int32] {
  a.filter(v => set_contains(b, v))
}

// ---------------------------------------------------------------------------
// Numeric helpers

///|
fn vround(v : Double, digits : Int32) -> Int64 {
  // Python's round(v, digits) as an exact key
  (v * @math.pow(10.0, digits.to_double())).round().to_int64()
}

///|
fn vertex_key(v : @geometry.Vector) -> String {
  "\{vround(v.x, 9)},\{vround(v.y, 9)},\{vround(v.z, 9)}"
}

///|
fn mean_scalar(values : Array[Double]) -> Double {
  let mut s = 0.0
  for v in values {
    s += v
  }
  s / values.length().to_double()
}

///|
fn median_scalar(values : Array[Double]) -> Double {
  let ordered = values.copy()
  ordered.sort()
  let middle = ordered.length() / 2
  if ordered.length() % 2 == 1 {
    ordered[middle]
  } else {
    (ordered[middle - 1] + ordered[middle]) / 2.0
  }
}

///|
fn std_scalar(values : Array[Double]) -> Double {
  let mean = mean_scalar(values)
  let mut s = 0.0
  for v in values {
    s += (v - mean) * (v - mean)
  }
  (s / values.length().to_double()).sqrt()
}

///|
fn mean_vector(vectors : Array[@geometry.Vector]) -> @geometry.Vector {
  let mut total = @geometry.Vector::zero()
  for v in vectors {
    total = total + v
  }
  total.divide(vectors.length().to_double())
}

///|
/// Python's round(x) of a non-negative rational num / den (half to even).
fn round_ratio(num : Int32, den : Int32) -> Int32 {
  let q = num / den
  let r = num % den
  if 2 * r > den || (2 * r == den && q % 2 == 1) {
    q + 1
  } else {
    q
  }
}

///|
fn[T] evenly_spaced_subset(values : Array[T], max_count : Int32) -> Array[T] {
  if max_count <= 0 {
    return []
  }
  if values.length() <= max_count {
    return values.copy()
  }
  if max_count == 1 {
    return [values[0]]
  }
  let last = values.length() - 1
  Array::makei(max_count, i => values[round_ratio(i * last, max_count - 1)])
}

///|
fn unit(v : @geometry.Vector) -> @geometry.Vector raise {
  if v.length() <= bfs_eps {
    raise @geometry.ValueError("Cannot normalize near-zero vector")
  }
  v.normalized()
}

///|
/// Flip a direction so that its largest component is positive.
fn canonicalize_direction(
  direction : @geometry.Vector,
) -> @geometry.Vector raise {
  let u = unit(direction)
  let values = [u.x, u.y, u.z]
  let mut max_index = 0
  for i in 1..<3 {
    if values[i].abs() > values[max_index].abs() {
      max_index = i
    }
  }
  if values[max_index] >= 0.0 {
    u
  } else {
    -u
  }
}

///|
fn plane_basis(
  normal : @geometry.Vector,
) -> (@geometry.Vector, @geometry.Vector) raise {
  let helper = if @geometry.Vector::new(1, 0, 0).dot(normal).abs() > 0.9 {
    @geometry.Vector::new(0, 1, 0)
  } else {
    @geometry.Vector::new(1, 0, 0)
  }
  let u = unit(normal.cross(helper))
  let v = unit(normal.cross(u))
  (u, v)
}

///|
fn plane_point_distances(
  points : Array[@geometry.Vector],
  origin : @geometry.Vector,
  normal : @geometry.Vector,
) -> Array[Double] {
  points.map(p => (p - origin).dot(normal).abs())
}

///|
fn pick_non_collinear_triplet(
  points : Array[@geometry.Vector],
) -> (@geometry.Vector, @geometry.Vector, @geometry.Vector)? {
  let n = points.length()
  for i in 0..<n {
    for j in (i + 1)..<n {
      for k in (j + 1)..<n {
        let (a, b, c) = (points[i], points[j], points[k])
        if (b - a).cross(c - a).length() > bfs_eps {
          return Some((a, b, c))
        }
      }
    }
  }
  None
}

///|
fn circumradius_from_points(
  a : @geometry.Vector,
  b : @geometry.Vector,
  c : @geometry.Vector,
) -> Double? {
  let side_a = (b - c).length()
  let side_b = (a - c).length()
  let side_c = (a - b).length()
  let area_twice = (b - a).cross(c - a).length()
  if area_twice <= bfs_eps {
    None
  } else {
    Some(side_a * side_b * side_c / (2.0 * area_twice))
  }
}

///|
/// One-sided Jacobi SVD of a (rows x n) matrix: singular values, the right
/// singular vectors (columns of V, as arrays) and the columns of A V.
fn jacobi_svd(
  rows : Array[Array[Double]],
  n : Int32,
) -> (Array[Double], Array[Array[Double]], Array[Array[Double]]) {
  let m = rows.length()
  // columns of A and of V
  let a = Array::makei(n, j => Array::makei(m, i => rows[i][j]))
  let v = Array::makei(n, j => {
    Array::makei(n, i => if i == j { 1.0 } else { 0.0 })
  })
  for _sweep in 0..<60 {
    let mut rotated = false
    for p in 0..<n {
      for q in (p + 1)..<n {
        let mut alpha = 0.0
        let mut beta = 0.0
        let mut gamma = 0.0
        for i in 0..<m {
          alpha += a[p][i] * a[p][i]
          beta += a[q][i] * a[q][i]
          gamma += a[p][i] * a[q][i]
        }
        if gamma.abs() <= 1.0e-15 * (alpha * beta).sqrt() || gamma == 0.0 {
          continue
        }
        rotated = true
        let zeta = (beta - alpha) / (2.0 * gamma)
        let t = (if zeta >= 0.0 { 1.0 } else { -1.0 }) /
          (zeta.abs() + (1.0 + zeta * zeta).sqrt())
        let c = 1.0 / (1.0 + t * t).sqrt()
        let s = c * t
        for i in 0..<m {
          let ap = a[p][i]
          let aq = a[q][i]
          a[p][i] = c * ap - s * aq
          a[q][i] = s * ap + c * aq
        }
        for i in 0..<n {
          let vp = v[p][i]
          let vq = v[q][i]
          v[p][i] = c * vp - s * vq
          v[q][i] = s * vp + c * vq
        }
      }
    }
    if !rotated {
      break
    }
  }
  let sigma = Array::makei(n, j => {
    let mut s = 0.0
    for i in 0..<m {
      s += a[j][i] * a[j][i]
    }
    s.sqrt()
  })
  (sigma, v, a)
}

///|
/// Fit a plane to points (numpy's SVD of the centred points): the centroid
/// and the canonical normal.
fn fit_plane_to_points(
  points : Array[@geometry.Vector],
) -> (@geometry.Vector, @geometry.Vector) raise {
  if points.length() < 3 {
    raise @geometry.ValueError("Need at least three points to fit a plane")
  }
  let centroid = mean_vector(points)
  let rows = points.map(p => {
    let d = p - centroid
    [d.x, d.y, d.z]
  })
  let (sigma, v, _) = jacobi_svd(rows, 3)
  let mut smallest = 0
  for j in 1..<3 {
    if sigma[j] < sigma[smallest] {
      smallest = j
    }
  }
  let n = v[smallest]
  (centroid, canonicalize_direction(@geometry.Vector::new(n[0], n[1], n[2])))
}

///|
/// numpy.linalg.lstsq: the minimum-norm solution and the rank.
fn lstsq(
  rows : Array[Array[Double]],
  rhs : Array[Double],
  n : Int32,
) -> (Array[Double], Int32) {
  let m = rows.length()
  let (sigma, v, av) = jacobi_svd(rows, n)
  let mut smax = 0.0
  for s in sigma {
    if s > smax {
      smax = s
    }
  }
  let cutoff = 2.220446049250313e-16 *
    (if m > n { m } else { n }).to_double() *
    smax
  let x = Array::make(n, 0.0)
  let mut rank = 0
  for j in 0..<n {
    if sigma[j] > cutoff {
      rank += 1
      // u_j = av_j / s_j; x += v_j (u_j . b) / s_j
      let mut ub = 0.0
      for i in 0..<m {
        ub += av[j][i] * rhs[i]
      }
      let coef = ub / (sigma[j] * sigma[j])
      for k in 0..<n {
        x[k] += v[j][k] * coef
      }
    }
  }
  (x, rank)
}

// ---------------------------------------------------------------------------
// Clustering

///|
fn uf_find(parent : Array[Int32], i : Int32) -> Int32 {
  let mut r = i
  while parent[r] != r {
    r = parent[r]
  }
  let mut j = i
  while parent[j] != r {
    let next = parent[j]
    parent[j] = r
    j = next
  }
  r
}

///|
/// DBSCAN by Euclidean distance: one mask per cluster, clusters numbered by
/// their first core row; a border row joins the first-numbered cluster that
/// reaches it.
fn dbscan(
  rows : Array[Array[Double]],
  eps : Double,
  min_samples : Int32,
) -> Array[Array[Bool]] {
  let size = rows.length()
  let pairs : Array[(Int32, Int32)] = []
  let degree = Array::make(size, 0)
  for i in 0..<size {
    for j in (i + 1)..<size {
      let mut d = 0.0
      for k in 0..<rows[i].length() {
        let t = rows[i][k] - rows[j][k]
        d += t * t
      }
      if d.sqrt() <= eps {
        pairs.push((i, j))
        degree[i] += 1
        degree[j] += 1
      }
    }
  }
  let is_core = degree.map(d => d + 1 >= min_samples)
  if !is_core.contains(true) {
    return []
  }
  let parent = Array::makei(size, i => i)
  for p in pairs {
    let (i, j) = p
    if is_core[i] && is_core[j] {
      let ri = uf_find(parent, i)
      let rj = uf_find(parent, j)
      if ri != rj {
        if ri < rj {
          parent[rj] = ri
        } else {
          parent[ri] = rj
        }
      }
    }
  }
  let labels = Array::make(size, -1)
  let root_label : Map[Int32, Int32] = Map([])
  for i in 0..<size {
    if is_core[i] {
      let r = uf_find(parent, i)
      match root_label.get(r) {
        Some(l) => labels[i] = l
        None => {
          let l = root_label.length()
          root_label[r] = l
          labels[i] = l
        }
      }
    }
  }
  let count = root_label.length()
  let border = Array::make(size, count)
  for p in pairs {
    let (i, j) = p
    if is_core[i] != is_core[j] {
      let (b, c) = if is_core[i] { (j, i) } else { (i, j) }
      if labels[c] < border[b] {
        border[b] = labels[c]
      }
    }
  }
  for i in 0..<size {
    if border[i] < count {
      labels[i] = border[i]
    }
  }
  Array::makei(count, l => labels.map(x => x == l))
}

///|
fn cluster_points(
  points : Array[(Double, Double)],
  eps : Double,
  min_samples : Int32,
) -> Array[Array[Bool]] {
  if points.length() < min_samples {
    return []
  }
  dbscan(points.map(p => [p.0, p.1]), eps, min_samples)
}

///|
/// Cluster unit vectors within a cosine distance (1 - cos) of `eps`.
fn cluster_unit_vectors(
  vectors : Array[@geometry.Vector],
  eps : Double,
  min_samples : Int32,
) -> Array[Array[Bool]] {
  if vectors.length() < min_samples {
    return []
  }
  let rows = vectors.map(v => {
    let l = v.length()
    [v.x / l, v.y / l, v.z / l]
  })
  dbscan(rows, (2.0 * eps).sqrt(), min_samples)
}

///|
fn mask_count(mask : Array[Bool]) -> Int32 {
  mask.filter(b => b).length()
}

///|
/// The first of the largest masks.
fn best_mask(masks : Array[Array[Bool]]) -> Array[Bool] {
  let mut best = masks[0]
  for m in masks {
    if mask_count(m) > mask_count(best) {
      best = m
    }
  }
  best
}

// ---------------------------------------------------------------------------
// The mesh index

///|
fn edge_key(edge : @topology.Edge) -> String raise {
  let ends = edge.vertices().to_array().map(v => vertex_key(v.center()))
  ends.sort()
  ends[0] + "|" + ends[ends.length() - 1]
}

///|
fn face_key(face : @topology.Face) -> String raise {
  let keys = face.vertices().to_array().map(v => vertex_key(v.center()))
  keys.sort()
  keys.join("|")
}

///|
fn MeshIndex::from_shape(shape : @topology.Shape) -> MeshIndex raise {
  let faces = shape.faces().to_array()
  let samples = []
  let lookup : Map[String, Int32] = Map([])
  for index, face in faces {
    samples.push({
      index,
      face,
      center: face.center(),
      normal: unit(face.normal_at()),
    })
    lookup[face_key(face)] = index
  }
  { faces, samples, face_key_lookup: lookup, adjacency: None, }
}

///|
fn MeshIndex::neighbours(self : MeshIndex, index : Int32) -> Array[Int32] raise {
  match self.adjacency {
    Some(a) => a[index]
    None => {
      let edge_faces : Map[String, Array[Int32]] = Map([])
      for i, face in self.faces {
        for edge in face.edges() {
          let k = edge_key(edge)
          match edge_faces.get(k) {
            Some(l) => if !l.contains(i) { l.push(i) }
            None => edge_faces[k] = [i]
          }
        }
      }
      let adjacency : Array[Array[Int32]] = Array::makei(self.faces.length(), _ => {
        []
      })
      for _, indices in edge_faces {
        for i in indices {
          for j in indices {
            if i != j {
              adjacency[i].push(j)
            }
          }
        }
      }
      let a = adjacency.map(set_of)
      self.adjacency = Some(a)
      a[index]
    }
  }
}

///|
fn MeshIndex::face_set(
  self : MeshIndex,
  indices : Array[Int32],
) -> Array[@topology.Face] {
  indices.map(i => self.faces[i])
}

///|
fn MeshIndex::all_indices(self : MeshIndex) -> Array[Int32] {
  Array::makei(self.faces.length(), i => i)
}

///|
fn unique_face_vertices(
  faces : Array[@topology.Face],
) -> Array[@geometry.Vector] raise {
  let seen : Map[String, @geometry.Vector] = Map([])
  for face in faces {
    for vertex in face.vertices() {
      let c = vertex.center()
      let k = vertex_key(c)
      if !seen.contains(k) {
        seen[k] = c
      }
    }
  }
  seen.values().to_array()
}

///|
fn bfs_patch(
  mesh_index : MeshIndex,
  seed : Int32,
  allowed : Array[Int32],
  max_depth : Int32,
) -> Array[Int32] raise {
  let visited = [seed]
  let frontier = [(seed, 0)]
  let patch = []
  let mut head = 0
  while head < frontier.length() {
    let (index, depth) = frontier[head]
    head += 1
    patch.push(index)
    if depth >= max_depth {
      continue
    }
    for n in mesh_index.neighbours(index) {
      if visited.contains(n) || !set_contains(allowed, n) {
        continue
      }
      visited.push(n)
      frontier.push((n, depth + 1))
    }
  }
  patch
}

///|
fn group_indices_by_area(
  mesh_index : MeshIndex,
  allowed : Array[Int32],
  tol_digits : Int32,
) -> Array[Array[Int32]] {
  let keys : Array[Int64] = []
  let groups : Map[Int64, Array[Int32]] = Map([])
  for i in allowed {
    let k = vround(mesh_index.faces[i].area(), tol_digits)
    match groups.get(k) {
      Some(g) => g.push(i)
      None => {
        groups[k] = [i]
        keys.push(k)
      }
    }
  }
  let out = keys.map(k => groups.get(k).unwrap())
  // sorted by size, largest first (stable)
  stable_sort(out, fn(a, b) { b.length().compare(a.length()) })
  out
}

///|
fn indices_from_sewn_component(
  mesh_index : MeshIndex,
  component : @topology.ShapeList[@topology.Face],
) -> Array[Int32] raise {
  let out = []
  for face in component {
    match mesh_index.face_key_lookup.get(face_key(face)) {
      Some(i) => out.push(i)
      None => ()
    }
  }
  set_of(out)
}

///|
/// For each face, its neighbours across manifold edges (shared by exactly
/// two faces) and the midpoints of those edges.
fn face_edge_midpoint_adjacency(
  mesh_index : MeshIndex,
) -> Array[Array[(Int32, @geometry.Vector)]] raise {
  let keys : Array[String] = []
  let edge_faces : Map[String, Array[Int32]] = Map([])
  let midpoints : Map[String, @geometry.Vector] = Map([])
  for i, face in mesh_index.faces {
    for edge in face.edges() {
      let k = edge_key(edge)
      match edge_faces.get(k) {
        Some(l) => l.push(i)
        None => {
          edge_faces[k] = [i]
          keys.push(k)
        }
      }
      let vs = edge.vertices().to_array().map(v => v.center())
      midpoints[k] = (vs[0] + vs[vs.length() - 1]).divide(2.0)
    }
  }
  let adjacency : Array[Array[(Int32, @geometry.Vector)]] = Array::makei(
    mesh_index.faces.length(),
    _ => [],
  )
  for k in keys {
    let indices = edge_faces.get(k).unwrap()
    if indices.length() != 2 {
      continue
    }
    let m = midpoints.get(k).unwrap()
    adjacency[indices[0]].push((indices[1], m))
    adjacency[indices[1]].push((indices[0], m))
  }
  for a in adjacency {
    stable_sort(a, fn(x, y) { x.0.compare(y.0) })
  }
  adjacency
}

// ---------------------------------------------------------------------------
// Primitive faces

///|
fn build_plane_face(patch : PlanePatch) -> @topology.Face raise {
  let u_size = patch.u_max - patch.u_min
  let v_size = patch.v_max - patch.v_min
  let u_center = (patch.u_min + patch.u_max) / 2.0
  let v_center = (patch.v_min + patch.v_max) / 2.0
  let (u_vec, _) = plane_basis(patch.normal)
  let plane = @geometry.Plane::new(
    origin=patch.origin,
    x_dir=u_vec,
    z_dir=patch.normal,
  )
  // plane * Pos(u_center, v_center, 0) * Rectangle(u_size, v_size)
  let loc = @geometry.Location::from_plane(plane) *
    @geometry.Location::new(
      position=@geometry.Vector::new(u_center, v_center, 0),
    )
  @topology.Face::make_rect(u_size, v_size).moved(loc)
}

///|
fn build_cylinder_face(
  patch : CylinderPatch,
  support_faces : Array[@topology.Face],
) -> @topology.Face raise {
  let vertices = unique_face_vertices(support_faces)
  let axis_values = vertices.map(v => {
    (v - patch.axis_point).dot(patch.axis_direction)
  })
  let radial_distances = []
  for vertex in vertices {
    let offset = vertex - patch.axis_point
    let radial = offset -
      patch.axis_direction.multiply(offset.dot(patch.axis_direction))
    if radial.length() <= bfs_eps {
      continue
    }
    radial_distances.push(radial.length())
  }
  let mut axis_min = axis_values[0]
  let mut axis_max = axis_values[0]
  for a in axis_values {
    axis_min = if a < axis_min { a } else { axis_min }
    axis_max = if a > axis_max { a } else { axis_max }
  }
  let radius = median_scalar(radial_distances)
  let plane = @geometry.Plane::new(
    origin=patch.axis_point + patch.axis_direction.multiply(axis_min),
    z_dir=patch.axis_direction,
  )
  let cylinder = @topology.Solid::make_cylinder(radius, axis_max - axis_min).moved(
    @geometry.Location::from_plane(plane),
  )
  let faces = cylinder
    .faces()
    .to_array()
    .filter(f => f.geom_type() == @enums.GeomType::Cylinder)
  if faces.is_empty() {
    raise @geometry.ValueError(
      "Expected cylindrical face while building cylinder primitive",
    )
  }
  if patch.normal_sign > 0 {
    faces[0]
  } else {
    -faces[0]
  }
}

///|
fn build_sphere_face(
  patch : SpherePatch,
  support_faces : Array[@topology.Face],
) -> @topology.Face raise {
  let vertices = unique_face_vertices(support_faces)
  let radius = median_scalar(vertices.map(v => (v - patch.center).length()))
  @topology.Solid::make_sphere(radius)
  .moved(@geometry.Location::new(position=patch.center))
  .faces()
  .at(0)
}

// ---------------------------------------------------------------------------
// Local signatures and patch growth

///|
fn relative_radius_spread(signature : Array[Double]) -> Double {
  let finite = signature.filter(v => !v.is_inf())
  if finite.length() < 3 {
    return bfs_inf
  }
  let low = finite[0]
  let mid = finite[finite.length() / 2]
  let high = finite[finite.length() - 1]
  if mid <= bfs_eps {
    return bfs_inf
  }
  (high - low) / mid
}

///|
/// The radii implied by the face's neighbours, sorted.
fn face_radius_signature(
  edge_adjacency : Array[Array[(Int32, @geometry.Vector)]],
  mesh_index : MeshIndex,
  face_index : Int32,
  allowed : Array[Int32],
) -> Array[Double] {
  let sample = mesh_index.samples[face_index]
  let estimates = []
  for item in edge_adjacency[face_index] {
    let (n, midpoint) = item
    if !set_contains(allowed, n) {
      continue
    }
    let neighbour = mesh_index.samples[n]
    estimates.push(
      circumradius_from_points(sample.center, neighbour.center, midpoint).unwrap_or(
        bfs_inf,
      ),
    )
  }
  estimates.sort()
  estimates
}

///|
fn connected_face_components(
  mesh_index : MeshIndex,
  face_indices : Array[Int32],
) -> Array[Array[Int32]] raise {
  let remaining = set_of(face_indices)
  let in_remaining : Map[Int32, Bool] = Map([])
  for i in remaining {
    in_remaining[i] = true
  }
  let components = []
  for seed in remaining {
    if in_remaining.get(seed) != Some(true) {
      continue
    }
    in_remaining[seed] = false
    let component = [seed]
    let frontier = [seed]
    while frontier.pop() is Some(index) {
      for n in mesh_index.neighbours(index) {
        if in_remaining.get(n) != Some(true) {
          continue
        }
        in_remaining[n] = false
        component.push(n)
        frontier.push(n)
      }
    }
    components.push(set_of(component))
  }
  stable_sort(components, fn(a, b) { b.length().compare(a.length()) })
  components
}

///|
fn sphere_like_face_components(
  mesh_index : MeshIndex,
  allowed : Array[Int32],
  similarity_tolerance : Double,
) -> Array[Array[Int32]] raise {
  let edge_adjacency = face_edge_midpoint_adjacency(mesh_index)
  let sphere_like = []
  for i in allowed {
    let signature = face_radius_signature(
      edge_adjacency, mesh_index, i, allowed,
    )
    if signature.is_empty() {
      continue
    }
    if relative_radius_spread(signature) <= similarity_tolerance {
      sphere_like.push(i)
    }
  }
  connected_face_components(mesh_index, sphere_like)
}

///|
fn cylinder_face_error(
  sample : FaceSample,
  patch : CylinderPatch,
  shape_scale : Double,
) -> Double? {
  let offset = sample.center - patch.axis_point
  let radial = offset -
    patch.axis_direction.multiply(offset.dot(patch.axis_direction))
  if radial.length() <= bfs_eps {
    return None
  }
  let radius_error = (radial.length() - patch.radius).abs()
  let normal_error = 1.0 -
    radial.divide(radial.length()).dot(sample.normal).abs()
  let radius_tolerance = max2(shape_scale * 0.01, patch.radius * 0.02)
  if radius_error > radius_tolerance || normal_error > 0.03 {
    return None
  }
  Some(radius_error / max2(radius_tolerance, bfs_eps) + normal_error / 0.03)
}

///|
fn sphere_face_error(
  sample : FaceSample,
  patch : SpherePatch,
  shape_scale : Double,
) -> Double? {
  let radial = patch.center - sample.center
  if radial.length() <= bfs_eps {
    return None
  }
  let radius_error = (radial.length() - patch.radius).abs()
  let normal_error = 1.0 -
    radial.divide(radial.length()).dot(sample.normal).abs()
  let radius_tolerance = max2(shape_scale * 0.01, patch.radius * 0.02)
  if radius_error > radius_tolerance || normal_error > 0.03 {
    return None
  }
  Some(radius_error / max2(radius_tolerance, bfs_eps) + normal_error / 0.03)
}

///|
fn bounding_boxes_overlap(
  a : @geometry.BoundBox,
  b : @geometry.BoundBox,
  tolerance : Double,
) -> Bool {
  !(a.max.x < b.min.x - tolerance ||
  b.max.x < a.min.x - tolerance ||
  a.max.y < b.min.y - tolerance ||
  b.max.y < a.min.y - tolerance ||
  a.max.z < b.min.z - tolerance ||
  b.max.z < a.min.z - tolerance)
}

///|
/// The faces reachable from the patch through compatible neighbours.
fn grow_indices(
  mesh_index : MeshIndex,
  start : Array[Int32],
  allowed : Array[Int32],
  compatible : (FaceSample) -> Bool,
) -> Array[Int32] raise {
  let claimed = set_intersect(set_of(start), allowed)
  let in_claimed : Map[Int32, Bool] = Map([])
  for i in claimed {
    in_claimed[i] = true
  }
  let frontier = claimed.copy()
  while frontier.pop() is Some(index) {
    for n in mesh_index.neighbours(index) {
      if in_claimed.contains(n) || !set_contains(allowed, n) {
        continue
      }
      if !compatible(mesh_index.samples[n]) {
        continue
      }
      in_claimed[n] = true
      claimed.push(n)
      frontier.push(n)
    }
  }
  set_of(claimed)
}

///|
fn grow_cylinder_patch(
  mesh_index : MeshIndex,
  patch : CylinderPatch,
  allowed : Array[Int32],
  shape_scale : Double,
) -> CylinderPatch raise {
  let claimed = grow_indices(mesh_index, patch.face_indices, allowed, s => {
    cylinder_face_error(s, patch, shape_scale) is Some(_)
  })
  let radii = []
  let residuals = []
  for i in claimed {
    let sample = mesh_index.samples[i]
    let offset = sample.center - patch.axis_point
    let radial = offset -
      patch.axis_direction.multiply(offset.dot(patch.axis_direction))
    if radial.length() <= bfs_eps {
      continue
    }
    radii.push(radial.length())
    residuals.push(
      1.0 - radial.divide(radial.length()).dot(sample.normal).abs(),
    )
  }
  {
    ..patch,
    face_indices: claimed,
    radius: if radii.is_empty() {
      patch.radius
    } else {
      mean_scalar(radii)
    },
    residual: if residuals.is_empty() {
      patch.residual
    } else {
      mean_scalar(residuals)
    },
  }
}

///|
fn grow_sphere_patch(
  mesh_index : MeshIndex,
  patch : SpherePatch,
  allowed : Array[Int32],
  shape_scale : Double,
) -> SpherePatch raise {
  let claimed = grow_indices(mesh_index, patch.face_indices, allowed, s => {
    sphere_face_error(s, patch, shape_scale) is Some(_)
  })
  let radii = []
  let residuals = []
  for i in claimed {
    let sample = mesh_index.samples[i]
    let radial = patch.center - sample.center
    if radial.length() <= bfs_eps {
      continue
    }
    radii.push(radial.length())
    residuals.push(
      1.0 - radial.divide(radial.length()).dot(sample.normal).abs(),
    )
  }
  {
    ..patch,
    face_indices: claimed,
    radius: if radii.is_empty() {
      patch.radius
    } else {
      mean_scalar(radii)
    },
    residual: if residuals.is_empty() {
      patch.residual
    } else {
      mean_scalar(residuals)
    },
  }
}

// ---------------------------------------------------------------------------
// Planes

///|
fn plane_like_face_components(
  mesh_index : MeshIndex,
  allowed : Array[Int32],
  normal_digits : Int32,
) -> Array[Array[Int32]] raise {
  let keys : Array[String] = []
  let groups : Map[String, Array[Int32]] = Map([])
  for i in allowed {
    let n = canonicalize_direction(mesh_index.samples[i].normal)
    let k = "\{vround(n.x, normal_digits)},\{vround(n.y, normal_digits)},\{vround(n.z, normal_digits)}"
    match groups.get(k) {
      Some(g) => g.push(i)
      None => {
        groups[k] = [i]
        keys.push(k)
      }
    }
  }
  let components = []
  for k in keys {
    components.append(
      connected_face_components(mesh_index, groups.get(k).unwrap()),
    )
  }
  stable_sort(components, fn(a, b) { b.length().compare(a.length()) })
  components
}

///|
fn detect_planes_from_clean_proxy(
  shape : @topology.Shape,
  mesh_index : MeshIndex,
  normal_tolerance~ : Double = 1.0e-3,
  plane_tolerance_factor~ : Double = 0.002,
  bbox_tolerance_factor~ : Double = 0.002,
  inside_tolerance_factor~ : Double = 0.002,
  min_proxy_edges~ : Int32 = 4,
  min_proxy_area_ratio~ : Double = 0.5,
) -> Array[PlanePatch] raise {
  let shape_scale = shape.bounding_box().diagonal()
  let plane_tolerance = shape_scale * plane_tolerance_factor
  let bbox_tolerance = shape_scale * bbox_tolerance_factor
  let inside_tolerance = shape_scale * inside_tolerance_factor
  let cleaned = shape.clean()
  let proxy_faces = []
  for f in cleaned.faces() {
    if f.edges().length() >= min_proxy_edges {
      proxy_faces.push(f)
    }
  }
  if proxy_faces.is_empty() {
    return []
  }
  let mut max_area = 0.0
  for f in proxy_faces {
    max_area = max2(max_area, f.area())
  }
  let proxy_faces = proxy_faces.filter(f => {
    f.area() >= max_area * min_proxy_area_ratio
  })
  let patches = []
  for proxy in proxy_faces {
    let proxy_normal = canonicalize_direction(proxy.normal_at())
    let proxy_center = proxy.center()
    let proxy_bbox = proxy.bounding_box()
    let matched = []
    for sample in mesh_index.samples {
      if 1.0 - sample.normal.dot(proxy_normal).abs() > normal_tolerance {
        continue
      }
      let distance = (sample.center - proxy_center).dot(proxy_normal).abs()
      if distance > plane_tolerance {
        continue
      }
      if !bounding_boxes_overlap(
          sample.face.bounding_box(),
          proxy_bbox,
          bbox_tolerance,
        ) {
        continue
      }
      if !proxy.is_inside(sample.center, tolerance=inside_tolerance) {
        continue
      }
      matched.push(sample.index)
    }
    if matched.length() < 2 {
      continue
    }
    let vertices = unique_face_vertices(mesh_index.face_set(matched))
    let (u_vec, v_vec) = plane_basis(proxy_normal)
    let us = vertices.map(v => (v - proxy_center).dot(u_vec))
    let vs = vertices.map(v => (v - proxy_center).dot(v_vec))
    patches.push({
      face_indices: set_of(matched),
      origin: proxy_center,
      normal: proxy_normal,
      u_min: min_of(us),
      u_max: max_of(us),
      v_min: min_of(vs),
      v_max: max_of(vs),
    })
  }
  patches
}

///|
fn min_of(values : Array[Double]) -> Double {
  let mut m = values[0]
  for v in values {
    if v < m {
      m = v
    }
  }
  m
}

///|
fn max_of(values : Array[Double]) -> Double {
  let mut m = values[0]
  for v in values {
    if v > m {
      m = v
    }
  }
  m
}

///|
fn build_plane_patch(
  mesh_index : MeshIndex,
  face_indices : Array[Int32],
  shape_scale : Double,
  plane_tolerance_factor~ : Double = 0.003,
  normal_tolerance~ : Double = 0.01,
) -> PlanePatch? raise {
  if face_indices.length() < 2 {
    return None
  }
  let vertices = unique_face_vertices(mesh_index.face_set(face_indices))
  if vertices.length() < 3 {
    return None
  }
  let (origin, normal) = fit_plane_to_points(vertices)
  let normal = canonicalize_direction(normal)
  let distances = plane_point_distances(vertices, origin, normal)
  if max_of(distances) > shape_scale * plane_tolerance_factor {
    return None
  }
  for i in face_indices {
    if 1.0 - mesh_index.samples[i].normal.dot(normal).abs() > normal_tolerance {
      return None
    }
  }
  let (u_vec, v_vec) = plane_basis(normal)
  let us = vertices.map(v => (v - origin).dot(u_vec))
  let vs = vertices.map(v => (v - origin).dot(v_vec))
  Some({
    face_indices: set_of(face_indices),
    origin,
    normal,
    u_min: min_of(us),
    u_max: max_of(us),
    v_min: min_of(vs),
    v_max: max_of(vs),
  })
}

///|
fn detect_planes_from_normals(
  shape : @topology.Shape,
  mesh_index : MeshIndex,
  blocked : Array[Int32],
  normal_digits~ : Int32 = 3,
  min_component_size~ : Int32 = 2,
  min_two_face_area_factor~ : Double = 0.05,
) -> Array[PlanePatch] raise {
  let shape_scale = shape.bounding_box().diagonal()
  let patches = []
  let mut remaining = set_minus(mesh_index.all_indices(), blocked)
  for
    component in plane_like_face_components(
      mesh_index, remaining, normal_digits,
    ) {
    let component = component.filter(i => set_contains(remaining, i))
    if component.length() < min_component_size {
      continue
    }
    if component.length() == 2 {
      let area = mesh_index.faces[component[0]].area() +
        mesh_index.faces[component[1]].area()
      if area < shape_scale * shape_scale * min_two_face_area_factor {
        continue
      }
    }
    match build_plane_patch(mesh_index, component, shape_scale) {
      Some(patch) => {
        patches.push(patch)
        remaining = set_minus(remaining, patch.face_indices)
      }
      None => ()
    }
  }
  patches
}

// ---------------------------------------------------------------------------
// Cylinders

///|
fn direction_angle_delta(
  a : @geometry.Vector,
  b : @geometry.Vector,
) -> Double raise {
  let dot = canonicalize_direction(a).dot(canonicalize_direction(b)).abs()
  @math.acos(min2(1.0, max2(-1.0, dot)))
}

///|
fn perpendicular_axis_shift(
  point_a : @geometry.Vector,
  direction_a : @geometry.Vector,
  point_b : @geometry.Vector,
  direction_b : @geometry.Vector,
) -> Double raise {
  let average = canonicalize_direction(
    mean_vector([
      canonicalize_direction(direction_a),
      canonicalize_direction(direction_b),
    ]),
  )
  let delta = point_b - point_a
  (delta - average.multiply(delta.dot(average))).length()
}

///|
fn merge_equivalent_cylinders(
  mesh_index : MeshIndex,
  patches : Array[CylinderPatch],
  shape_scale : Double,
  axis_angle_tolerance~ : Double = 0.04,
  axis_shift_factor~ : Double = 0.015,
  radius_ratio_tolerance~ : Double = 0.12,
) -> Array[CylinderPatch] raise {
  let groups : Array[Array[CylinderPatch]] = []
  for patch in patches {
    let mut placed = false
    for group in groups {
      let r = group[0]
      if direction_angle_delta(r.axis_direction, patch.axis_direction) <=
        axis_angle_tolerance &&
        perpendicular_axis_shift(
          r.axis_point,
          r.axis_direction,
          patch.axis_point,
          patch.axis_direction,
        ) <=
        shape_scale * axis_shift_factor &&
        (r.radius - patch.radius).abs() /
        max2(max2(r.radius, patch.radius), bfs_eps) <=
        radius_ratio_tolerance {
        group.push(patch)
        placed = true
        break
      }
    }
    if !placed {
      groups.push([patch])
    }
  }
  let merged = []
  for group in groups {
    if group.length() == 1 {
      merged.push(group[0])
      continue
    }
    let mut face_indices = []
    for p in group {
      face_indices = set_union(face_indices, p.face_indices)
    }
    let axis_direction = canonicalize_direction(
      mean_vector(group.map(p => p.axis_direction)),
    )
    let axis_point = mean_vector(group.map(p => p.axis_point))
    let radii = []
    let residuals = []
    for i in face_indices {
      let sample = mesh_index.samples[i]
      let offset = sample.center - axis_point
      let radial = offset - axis_direction.multiply(offset.dot(axis_direction))
      if radial.length() <= bfs_eps {
        continue
      }
      radii.push(radial.length())
      residuals.push(
        1.0 - radial.divide(radial.length()).dot(sample.normal).abs(),
      )
    }
    if radii.is_empty() {
      continue
    }
    let mut sign = 0
    for p in group {
      sign += p.normal_sign * p.face_indices.length()
    }
    merged.push({
      face_indices,
      axis_point,
      axis_direction,
      radius: mean_scalar(radii),
      normal_sign: if sign >= 0 {
        1
      } else {
        -1
      },
      residual: mean_scalar(residuals),
    })
  }
  merged
}

///|
fn validate_bounded_cylinder(
  patch : CylinderPatch,
  support_faces : Array[@topology.Face],
  shape_scale : Double,
  plane_tolerance_factor~ : Double = 0.004,
  radius_tolerance_factor~ : Double = 0.01,
  min_bin_fraction~ : Double = 0.35,
  max_radius_std_ratio~ : Double = 0.08,
  plane_parallel_tolerance~ : Double = 0.02,
  end_radius_ratio_tolerance~ : Double = 0.12,
) -> Bool raise {
  let vertices = unique_face_vertices(support_faces)
  if vertices.length() < 6 {
    return false
  }
  let radial_distances = []
  for vertex in vertices {
    let offset = vertex - patch.axis_point
    let radial = offset -
      patch.axis_direction.multiply(offset.dot(patch.axis_direction))
    if radial.length() <= bfs_eps {
      continue
    }
    radial_distances.push(radial.length())
  }
  if radial_distances.is_empty() {
    return false
  }
  let radius_tolerance = max2(
    shape_scale * radius_tolerance_factor,
    patch.radius * 0.02,
  )
  let radius_mean = mean_scalar(radial_distances)
  let radius_std = std_scalar(radial_distances)
  if (radius_mean - patch.radius).abs() > radius_tolerance {
    return false
  }
  if radius_std / max2(radius_mean, bfs_eps) > max_radius_std_ratio {
    return false
  }
  let center = mean_vector(vertices)
  let negative_bin = []
  let positive_bin = []
  for v in vertices {
    if (v - center).dot(patch.axis_direction) < 0.0 {
      negative_bin.push(v)
    } else {
      positive_bin.push(v)
    }
  }
  if negative_bin.length() < 3 || positive_bin.length() < 3 {
    return false
  }
  let total = vertices.length().to_double()
  if negative_bin.length().to_double() / total < min_bin_fraction ||
    positive_bin.length().to_double() / total < min_bin_fraction {
    return false
  }
  let plane_tolerance = shape_scale * plane_tolerance_factor
  let end_normals = []
  let end_radii = []
  for point_bin in [negative_bin, positive_bin] {
    let (origin, normal) = fit_plane_to_points(point_bin)
    let distances = plane_point_distances(point_bin, origin, normal)
    if max_of(distances) > plane_tolerance ||
      mean_scalar(distances) > plane_tolerance / 2.0 {
      return false
    }
    end_normals.push(normal)
    match pick_non_collinear_triplet(point_bin) {
      None => return false
      Some((a, b, c)) =>
        match circumradius_from_points(a, b, c) {
          Some(r) if r > bfs_eps => end_radii.push(r)
          _ => return false
        }
    }
  }
  if (end_normals[0].dot(end_normals[1]).abs() - 1.0).abs() >
    plane_parallel_tolerance {
    return false
  }
  let mean_end_radius = mean_scalar(end_radii)
  if mean_end_radius <= bfs_eps {
    return false
  }
  if max_of(end_radii.map(r => (r - mean_end_radius).abs())) / mean_end_radius >
    end_radius_ratio_tolerance {
    return false
  }
  if max_of(radial_distances.map(r => (r - mean_end_radius).abs())) /
    mean_end_radius >
    0.2 {
    return false
  }
  true
}

///|
fn intersect_2d_lines(
  point_a : (Double, Double),
  direction_a : (Double, Double),
  point_b : (Double, Double),
  direction_b : (Double, Double),
) -> (Double, Double)? {
  let determinant = direction_b.0 * direction_a.1 -
    direction_a.0 * direction_b.1
  if determinant.abs() <= bfs_eps {
    return None
  }
  let dx = point_b.0 - point_a.0
  let dy = point_b.1 - point_a.1
  let scale_a = (direction_b.0 * dy - direction_b.1 * dx) / determinant
  Some(
    (point_a.0 + scale_a * direction_a.0, point_a.1 + scale_a * direction_a.1),
  )
}

///|
fn fit_local_cylinder(
  samples : Array[FaceSample],
  shape_scale : Double,
  max_pair_face_count~ : Int32 = 64,
  max_intersection_face_count~ : Int32 = 64,
) -> CylinderPatch? raise {
  let axis_samples = evenly_spaced_subset(samples, max_pair_face_count)
  let records : Array[((Int32, Int32), @geometry.Vector)] = []
  for i in 0..<axis_samples.length() {
    for j in (i + 1)..<axis_samples.length() {
      let a = axis_samples[i]
      let b = axis_samples[j]
      let cross = a.normal.cross(b.normal)
      if cross.length() <= 1.0e-3 {
        continue
      }
      records.push(((a.index, b.index), canonicalize_direction(cross)))
    }
  }
  if records.is_empty() {
    return None
  }
  let masks = cluster_unit_vectors(records.map(r => r.1), 0.03, 4)
  if masks.is_empty() {
    return None
  }
  let mask = best_mask(masks)
  let cluster = []
  for k, r in records {
    if mask[k] {
      cluster.push(r)
    }
  }
  let face_indices = set_of(cluster.map(r => r.0.0) + cluster.map(r => r.0.1))
  if face_indices.length() < 4 {
    return None
  }
  let face_group = samples.filter(s => set_contains(face_indices, s.index))
  let axis_direction = canonicalize_direction(
    mean_vector(cluster.map(r => r.1)),
  )
  let (u_vec, v_vec) = plane_basis(axis_direction)
  let center_samples = evenly_spaced_subset(
    face_group, max_intersection_face_count,
  )
  let points_2d = []
  let normals_2d = []
  let axis_coords = []
  for sample in center_samples {
    let pn = (sample.normal.dot(u_vec), sample.normal.dot(v_vec))
    let l = (pn.0 * pn.0 + pn.1 * pn.1).sqrt()
    if l <= 1.0e-3 {
      continue
    }
    points_2d.push((sample.center.dot(u_vec), sample.center.dot(v_vec)))
    normals_2d.push((pn.0 / l, pn.1 / l))
    axis_coords.push(sample.center.dot(axis_direction))
  }
  if points_2d.length() < 4 {
    return None
  }
  let intersections = []
  for i in 0..<points_2d.length() {
    for j in (i + 1)..<points_2d.length() {
      match
        intersect_2d_lines(
          points_2d[i],
          normals_2d[i],
          points_2d[j],
          normals_2d[j],
        ) {
        Some(p) => intersections.push(p)
        None => ()
      }
    }
  }
  if intersections.length() < 4 {
    return None
  }
  let point_masks = cluster_points(intersections, shape_scale * 0.03, 4)
  if point_masks.is_empty() {
    return None
  }
  let pmask = best_mask(point_masks)
  let best_points = []
  for k, p in intersections {
    if pmask[k] {
      best_points.push(p)
    }
  }
  let cx = mean_scalar(best_points.map(p => p.0))
  let cy = mean_scalar(best_points.map(p => p.1))
  let axis_point = u_vec.multiply(cx) +
    v_vec.multiply(cy) +
    axis_direction.multiply(mean_scalar(axis_coords))
  let radii = []
  let residuals = []
  let alignments = []
  for sample in face_group {
    let offset = sample.center - axis_point
    let radial = offset - axis_direction.multiply(offset.dot(axis_direction))
    if radial.length() <= bfs_eps {
      continue
    }
    radii.push(radial.length())
    let a = radial.divide(radial.length()).dot(sample.normal)
    alignments.push(a)
    residuals.push(1.0 - a.abs())
  }
  if radii.is_empty() {
    return None
  }
  let radius = mean_scalar(radii)
  if radius <= bfs_eps || radius > shape_scale {
    return None
  }
  let radius_std = std_scalar(radii)
  let residual = mean_scalar(residuals)
  if radius_std / max2(radius, bfs_eps) > 0.15 || residual > 0.05 {
    return None
  }
  Some({
    face_indices,
    axis_point,
    axis_direction,
    radius,
    normal_sign: if mean_scalar(alignments) >= 0.0 {
      1
    } else {
      -1
    },
    residual,
  })
}

///|
fn cylinder_like_face_indices(
  mesh_index : MeshIndex,
  allowed : Array[Int32],
  pair_similarity_tolerance~ : Double = 0.35,
  anisotropy_ratio_threshold~ : Double = 1.5,
) -> Array[Int32] raise {
  let edge_adjacency = face_edge_midpoint_adjacency(mesh_index)
  let out = []
  for i in allowed {
    let finite = face_radius_signature(edge_adjacency, mesh_index, i, allowed).filter(v => {
        !v.is_inf()
      },
    )
    if finite.length() < 2 {
      continue
    }
    if finite.length() == 2 {
      let (low, high) = (finite[0], finite[1])
      if low <= bfs_eps {
        continue
      }
      let anisotropy = if high > bfs_eps { high / low } else { 0.0 }
      if anisotropy >= anisotropy_ratio_threshold {
        out.push(i)
      }
      continue
    }
    let (low, mid, high) = (finite[0], finite[1], finite[2])
    if low <= bfs_eps || mid <= bfs_eps {
      continue
    }
    let pair_similarity = (mid - low).abs() / mid
    let anisotropy = if high > bfs_eps { high / mid } else { 0.0 }
    if pair_similarity <= pair_similarity_tolerance &&
      anisotropy >= anisotropy_ratio_threshold {
      out.push(i)
    }
  }
  set_of(out)
}

///|
fn fit_local_sphere(
  samples : Array[FaceSample],
  shape_scale : Double,
  radius_std_ratio_limit~ : Double = 0.2,
  normal_error_limit~ : Double = 0.08,
) -> SpherePatch? {
  if samples.length() < 4 {
    return None
  }
  let rows = samples.map(s => [s.center.x, s.center.y, s.center.z, 1.0])
  let rhs = samples.map(s => -s.center.dot(s.center))
  let (coeffs, rank) = lstsq(rows, rhs, 4)
  if rank < 4 {
    return None
  }
  let center = @geometry.Vector::new(
    -coeffs[0] / 2.0,
    -coeffs[1] / 2.0,
    -coeffs[2] / 2.0,
  )
  let radius_sq = center.dot(center) - coeffs[3]
  if radius_sq <= bfs_eps {
    return None
  }
  let radii = []
  let normal_errors = []
  for s in samples {
    let radial = center - s.center
    let l = radial.length()
    if l <= bfs_eps {
      continue
    }
    radii.push(l)
    normal_errors.push(1.0 - radial.divide(l).dot(s.normal).abs())
  }
  if radii.length() < 4 {
    return None
  }
  let radius = mean_scalar(radii)
  if radius <= bfs_eps || radius > shape_scale {
    return None
  }
  let radius_std = std_scalar(radii)
  let normal_error = mean_scalar(normal_errors)
  let residual = mean_scalar(radii.map(r => (r - radius).abs()))
  if radius_std / max2(radius, bfs_eps) > radius_std_ratio_limit {
    return None
  }
  if normal_error > normal_error_limit {
    return None
  }
  Some({
    face_indices: set_of(samples.map(s => s.index)),
    center,
    radius,
    residual,
  })
}

///|
fn cylinder_patch_looks_spherical(
  samples : Array[FaceSample],
  patch : CylinderPatch,
  shape_scale : Double,
  residual_factor~ : Double = 0.35,
) -> Bool {
  match fit_local_sphere(samples, shape_scale) {
    None => false
    Some(sphere) => sphere.residual <= patch.residual * residual_factor
  }
}

///|
fn finalize_cylinder_patch(
  mesh_index : MeshIndex,
  patch : CylinderPatch,
  remaining : Array[Int32],
  shape_scale : Double,
  min_component_size : Int32,
  require_bounded_validation : Bool,
) -> CylinderPatch? raise {
  let mut grown = grow_cylinder_patch(mesh_index, patch, remaining, shape_scale)
  if grown.face_indices.length() < min_component_size {
    return None
  }
  let mut grown_samples = grown.face_indices.map(i => mesh_index.samples[i])
  match fit_local_cylinder(grown_samples, shape_scale) {
    Some(refit) => {
      grown = grow_cylinder_patch(mesh_index, refit, remaining, shape_scale)
      if grown.face_indices.length() < min_component_size {
        return None
      }
      grown_samples = grown.face_indices.map(i => mesh_index.samples[i])
    }
    None => ()
  }
  if require_bounded_validation {
    if !validate_bounded_cylinder(
        grown,
        mesh_index.face_set(grown.face_indices),
        shape_scale,
      ) {
      return None
    }
  } else if cylinder_patch_looks_spherical(grown_samples, grown, shape_scale) {
    return None
  }
  Some(grown)
}

///|
fn detect_cylinders(
  shape : @topology.Shape,
  mesh_index : MeshIndex,
  blocked : Array[Int32],
  area_tol_digits~ : Int32 = 5,
  pair_similarity_tolerance~ : Double = 0.35,
  anisotropy_ratio_threshold~ : Double = 1.5,
  local_seed_depth~ : Int32 = 2,
  min_component_size~ : Int32 = 4,
) -> Array[CylinderPatch] raise {
  let mut remaining = set_minus(mesh_index.all_indices(), blocked)
  let shape_scale = shape.bounding_box().diagonal()
  let patches = []
  for
    area_group in group_indices_by_area(mesh_index, remaining, area_tol_digits) {
    for component in @topology.Face::sew_faces(mesh_index.face_set(area_group)) {
      let indices = indices_from_sewn_component(mesh_index, component).filter(i => {
        set_contains(remaining, i)
      })
      if indices.length() < min_component_size {
        continue
      }
      let samples = indices.map(i => mesh_index.samples[i])
      match fit_local_cylinder(samples, shape_scale) {
        None => continue
        Some(patch) =>
          match
            finalize_cylinder_patch(
              mesh_index, patch, remaining, shape_scale, min_component_size, true,
            ) {
            Some(p) => {
              patches.push(p)
              remaining = set_minus(remaining, p.face_indices)
            }
            None => ()
          }
      }
    }
  }
  let tried = []
  let seeds = cylinder_like_face_indices(
    mesh_index,
    remaining,
    pair_similarity_tolerance~,
    anisotropy_ratio_threshold~,
  )
  for seed in seeds {
    if !set_contains(remaining, seed) || tried.contains(seed) {
      continue
    }
    tried.push(seed)
    let local_ids = bfs_patch(mesh_index, seed, remaining, local_seed_depth)
    if local_ids.length() < min_component_size {
      continue
    }
    match
      fit_local_cylinder(local_ids.map(i => mesh_index.samples[i]), shape_scale) {
      None => continue
      Some(patch) =>
        match
          finalize_cylinder_patch(
            mesh_index, patch, remaining, shape_scale, min_component_size, false,
          ) {
          Some(p) => {
            patches.push(p)
            remaining = set_minus(remaining, p.face_indices)
          }
          None => ()
        }
    }
  }
  merge_equivalent_cylinders(mesh_index, patches, shape_scale)
}

// ---------------------------------------------------------------------------
// Spheres

///|
fn suppress_duplicate_spheres(
  patches : Array[SpherePatch],
  center_tolerance : Double,
  radius_ratio_tolerance~ : Double = 0.1,
  overlap_ratio_tolerance~ : Double = 0.5,
) -> Array[SpherePatch] {
  let ordered = patches.copy()
  stable_sort(ordered, fn(a, b) {
    let c = a.residual.compare(b.residual)
    if c != 0 {
      c
    } else {
      b.face_indices.length().compare(a.face_indices.length())
    }
  })
  let kept : Array[SpherePatch] = []
  for patch in ordered {
    let mut duplicate = false
    for k in kept {
      let center_shift = (patch.center - k.center).length()
      let radius_delta = (patch.radius - k.radius).abs() /
        max2(max2(patch.radius, k.radius), bfs_eps)
      let smaller = if patch.face_indices.length() < k.face_indices.length() {
        patch.face_indices.length()
      } else {
        k.face_indices.length()
      }
      let overlap = set_intersect(patch.face_indices, k.face_indices)
        .length()
        .to_double() /
        (if smaller > 1 { smaller } else { 1 }).to_double()
      if center_shift <= center_tolerance &&
        radius_delta <= radius_ratio_tolerance &&
        overlap >= overlap_ratio_tolerance {
        duplicate = true
        break
      }
    }
    if !duplicate {
      kept.push(patch)
    }
  }
  kept
}

///|
fn detect_spheres(
  shape : @topology.Shape,
  mesh_index : MeshIndex,
  blocked : Array[Int32],
  similarity_tolerance~ : Double = 0.2,
  min_component_size~ : Int32 = 6,
) -> Array[SpherePatch] raise {
  let mut remaining = set_minus(mesh_index.all_indices(), blocked)
  let shape_scale = shape.bounding_box().diagonal()
  let patches = []
  for
    group in sphere_like_face_components(
      mesh_index, remaining, similarity_tolerance,
    ) {
    for component in @topology.Face::sew_faces(mesh_index.face_set(group)) {
      let indices = indices_from_sewn_component(mesh_index, component).filter(i => {
        set_contains(remaining, i)
      })
      if indices.length() < min_component_size {
        continue
      }
      match
        fit_local_sphere(indices.map(i => mesh_index.samples[i]), shape_scale) {
        None => continue
        Some(patch) => {
          let grown = grow_sphere_patch(
            mesh_index, patch, remaining, shape_scale,
          )
          if grown.face_indices.length() < min_component_size {
            continue
          }
          patches.push(grown)
          remaining = set_minus(remaining, grown.face_indices)
        }
      }
    }
  }
  suppress_duplicate_spheres(patches, shape_scale * 0.03)
}

// ---------------------------------------------------------------------------
// Code

///|
let code_tolerance : Double = 1.0e-4

///|
/// The axis-aligned planes: normal, x direction, MoonBit constructor,
/// build123d name, offset sign, offset coordinate, in-plane coordinates.
priv struct PlaneConfig {
  z_dir : @geometry.Vector
  x_dir : @geometry.Vector
  code : String
  name : String
  sign : Double
  offset : (Double, Double, Double) -> Double
  pos : (Double, Double, Double) -> (Double, Double)
}

///|
fn plane_configs() -> Array[PlaneConfig] {
  let v = @geometry.Vector::new
  [
    {
      z_dir: v(0, 0, 1),
      x_dir: v(1, 0, 0),
      code: "xy",
      name: "Plane.XY",
      sign: 1,
      offset: (_, _, z) => z,
      pos: (x, y, _) => (x, y),
    },
    {
      z_dir: v(0, 0, -1),
      x_dir: v(0, 1, 0),
      code: "yx",
      name: "Plane.YX",
      sign: -1,
      offset: (_, _, z) => z,
      pos: (x, y, _) => (y, x),
    },
    {
      z_dir: v(0, 1, 0),
      x_dir: v(0, 0, 1),
      code: "zx",
      name: "Plane.ZX",
      sign: 1,
      offset: (_, y, _) => y,
      pos: (x, _, z) => (z, x),
    },
    {
      z_dir: v(0, -1, 0),
      x_dir: v(1, 0, 0),
      code: "xz",
      name: "Plane.XZ",
      sign: -1,
      offset: (_, y, _) => y,
      pos: (x, _, z) => (x, z),
    },
    {
      z_dir: v(1, 0, 0),
      x_dir: v(0, 1, 0),
      code: "yz",
      name: "Plane.YZ",
      sign: 1,
      offset: (x, _, _) => x,
      pos: (_, y, z) => (y, z),
    },
    {
      z_dir: v(-1, 0, 0),
      x_dir: v(0, 0, 1),
      code: "zy",
      name: "Plane.ZY",
      sign: -1,
      offset: (x, _, _) => x,
      pos: (_, y, z) => (z, y),
    },
  ]
}

///|
fn find_plane_config(z_dir : @geometry.Vector) -> PlaneConfig? {
  for c in plane_configs() {
    if z_dir.dot(c.z_dir) > 1.0 - code_tolerance {
      return Some(c)
    }
  }
  None
}

///|
fn round_digits(v : Double, digits : Int32) -> Double {
  let s = @math.pow(10.0, digits.to_double())
  (v * s).round() / s
}

///|
/// One line of code: the expression, and build123d's sort key (the name of
/// the plane, "Location" or "ZZZ", and the offset as written).
priv struct CodeLine {
  expr : String
  key_name : String
  key_offset : Double
}

///|
fn g6(v : Double) -> String {
  code_num(v, 6)
}

///|
/// build123d's `_offset`: the plane, offset when it is not ~0.
fn offset_code(c : PlaneConfig, value : Double) -> (String, Double) {
  if value.abs() < code_tolerance {
    ("@geometry.Plane::\{c.code}()", 0.0)
  } else {
    (
      "@geometry.Plane::\{c.code}().offset(\{g6(value)})",
      @string.parse_double(@geometry.py_format_g(value, 6)) catch {
        _ => value
      },
    )
  }
}

///|
/// build123d's `_pos`: the in-plane translation, None when ~0.
fn pos_code(a : Double, b : Double) -> String? {
  if a.abs() < code_tolerance && b.abs() < code_tolerance {
    None
  } else {
    Some("@build123d.Pos(x=\{g6(a)}, y=\{g6(b)})")
  }
}

///|
fn location_code(loc : @geometry.Location) -> String {
  let (p, r) = loc.to_tuple()
  "@geometry.Location::new(position=@geometry.Vector::new(\{g6(p.x)}, \{g6(p.y)}, \{g6(p.z)}), orientation=@geometry.Vector::new(\{g6(r.x)}, \{g6(r.y)}, \{g6(r.z)}))"
}

///|
fn shape_to_code(primitive : @topology.Face) -> CodeLine raise {
  match primitive.geom_type() {
    Plane => {
      let mut pln = primitive.to_plane()
      let cfg = find_plane_config(pln.z_dir)
      match cfg {
        Some(c) =>
          pln = @geometry.Plane::new(
            origin=pln.origin,
            x_dir=c.x_dir,
            z_dir=c.z_dir,
          )
        None => ()
      }
      let to_local = @geometry.Location::from_plane(pln).inverse()
      let local_rect = primitive.moved(to_local)
      let vertices = local_rect.vertices()
      let first = vertices
        .group_by(axis=@geometry.Axis::x())
        .at(0)
        .sort_by(@geometry.Axis::y())
        .at(0)
        .center()
      let global_origin = pln.from_local_coords(
        @geometry.Vector::new(first.x, first.y, 0),
      )
      pln = pln.shift_origin(global_origin)
      let size = local_rect.bounding_box().size
      let mut w = size.x
      let mut height = size.y
      let rect_plane = @geometry.Plane::new(
        origin=pln.from_local_coords(
          @geometry.Vector::new(w / 2.0, height / 2.0, 0),
        ),
        x_dir=pln.x_dir,
        z_dir=pln.z_dir,
      )
      let rect = @topology.Face::make_rect(w, height, plane=rect_plane)
      let common = rect.intersect([primitive])
      let common_face = match common.to_array() {
        [Face(f), ..] => Some(f)
        _ => None
      }
      match common_face {
        None =>
          return {
            expr: "Error in generating planar rectangle",
            key_name: "ZZZ",
            key_offset: 0.0,
          }
        Some(f) =>
          if (f.area() - primitive.area()).abs() > code_tolerance {
            let t = w
            w = height
            height = t
          }
      }
      let o = pln.origin
      let (x, y, z) = (
        round_digits(o.x, @geometry.tol_digits),
        round_digits(o.y, @geometry.tol_digits),
        round_digits(o.z, @geometry.tol_digits),
      )
      let rect_code = "@build123d.Rectangle(\{g6(w)}, \{g6(height)}, align=Some((@enums.Align::Min, @enums.Align::Min)))"
      match cfg {
        Some(c) => {
          let (plane_code, offset) = offset_code(
            c,
            c.sign * (c.offset)(x, y, z),
          )
          let (a, b) = (c.pos)(x, y, z)
          let pos = match pos_code(a, b) {
            Some(p) => ".at(\{p})"
            None => ""
          }
          {
            expr: "\{rect_code}\{pos}.at(\{plane_code}).face()",
            key_name: c.name,
            key_offset: offset,
          }
        }
        None =>
          {
            expr: "\{rect_code}.at(\{location_code(@geometry.Location::from_plane(pln))}).face()",
            key_name: "Location",
            key_offset: 0.0,
          }
      }
    }
    Cylinder => {
      let axis = match primitive.axis_of_rotation() {
        Some(a) => a
        None => raise @geometry.ValueError("cylinder without an axis")
      }
      let mut pln = @geometry.Plane::from_axis(axis)
      let cfg = find_plane_config(pln.z_dir)
      match cfg {
        Some(c) =>
          pln = @geometry.Plane::new(
            origin=pln.origin,
            x_dir=c.x_dir,
            z_dir=c.z_dir,
          )
        None => ()
      }
      let local_ids = primitive.moved(
        @geometry.Location::from_plane(pln).inverse(),
      )
      let height = local_ids.bounding_box().size.z
      let o = pln.origin
      let (x, y, z) = (
        round_digits(o.x, @geometry.tol_digits),
        round_digits(o.y, @geometry.tol_digits),
        round_digits(o.z, @geometry.tol_digits),
      )
      let radius = primitive.radius().unwrap_or(0.0)
      let face_code = "@topology.Face::extrude(@build123d.Circle(\{g6(radius)}).edge(), @geometry.Vector::new(0.0, 0.0, \{g6(height)}))"
      match cfg {
        Some(c) => {
          let (plane_code, offset) = offset_code(
            c,
            c.sign * (c.offset)(x, y, z),
          )
          let (a, b) = (c.pos)(x, y, z)
          let loc = match pos_code(a, b) {
            Some(_) =>
              "@geometry.Location::from_plane(\{plane_code}) * @geometry.Location::new(position=@geometry.Vector::new(\{g6(a)}, \{g6(b)}, 0.0))"
            None => "@geometry.Location::from_plane(\{plane_code})"
          }
          {
            expr: "\{face_code}.moved(\{loc})",
            key_name: c.name,
            key_offset: offset,
          }
        }
        None =>
          {
            expr: "\{face_code}.moved(\{location_code(primitive.location())})",
            key_name: "Location",
            key_offset: 0.0,
          }
      }
    }
    Sphere => {
      let p = primitive.position()
      let r = primitive.radius().unwrap_or(0.0)
      {
        expr: "@build123d.Sphere(\{g6(r)}).at(@build123d.Pos(x=\{g6(p.x)}, y=\{g6(p.y)}, z=\{g6(p.z)})).faces().at(0)",
        key_name: "ZZZ",
        key_offset: 0.0,
      }
    }
    _ =>
      raise @geometry.ValueError(
        "unexpected primitive \{primitive.geom_type()}",
      )
  }
}

// ---------------------------------------------------------------------------
// detect_primitives

///|
/// Detect analytic primitives in a mesh (build123d `detect_primitives`):
/// planes (as rectangles), cylinders and spheres rebuilt as Faces, the mesh
/// faces no primitive claimed, and one line of MoonBit code per primitive
/// (`let r0 = ...`, `c` for cylinders, `s` for spheres) that rebuilds it,
/// in the order of the primitives.
pub fn detect_primitives(
  mesh : &@topology.AnyShape,
) -> (
  @topology.ShapeList[@topology.Face],
  @topology.ShapeList[@topology.Face],
  Array[String],
) raise {
  let mesh = @topology.Shape::of_any(mesh)
  let mesh_index = MeshIndex::from_shape(mesh)
  let clean_planes = detect_planes_from_clean_proxy(mesh, mesh_index)
  let mut clean_indices = []
  for p in clean_planes {
    clean_indices = set_union(clean_indices, p.face_indices)
  }
  let spheres = detect_spheres(mesh, mesh_index, clean_indices)
  let mut sphere_indices = []
  for p in spheres {
    sphere_indices = set_union(sphere_indices, p.face_indices)
  }
  let cylinders = detect_cylinders(
    mesh,
    mesh_index,
    set_union(clean_indices, sphere_indices),
  )
  let mut cylinder_indices = []
  for p in cylinders {
    cylinder_indices = set_union(cylinder_indices, p.face_indices)
  }
  let normal_planes = detect_planes_from_normals(
    mesh,
    mesh_index,
    set_union(set_union(clean_indices, sphere_indices), cylinder_indices),
  )
  let patches : Array[Patch] = clean_planes.map(p => PlaneP(p)) +
    cylinders.map(p => CylinderP(p)) +
    spheres.map(p => SphereP(p)) +
    normal_planes.map(p => PlaneP(p))
  let primitives = []
  let mut claimed = []
  for patch in patches {
    match patch {
      PlaneP(p) => {
        claimed = set_union(claimed, p.face_indices)
        primitives.push(build_plane_face(p))
      }
      CylinderP(p) => {
        claimed = set_union(claimed, p.face_indices)
        primitives.push(
          build_cylinder_face(p, mesh_index.face_set(p.face_indices)),
        )
      }
      SphereP(p) => {
        claimed = set_union(claimed, p.face_indices)
        primitives.push(
          build_sphere_face(p, mesh_index.face_set(p.face_indices)),
        )
      }
    }
  }
  let leftovers = mesh_index.face_set(
    set_minus(mesh_index.all_indices(), claimed),
  )
  let pairs = []
  for p in primitives {
    pairs.push((p, shape_to_code(p)))
  }
  stable_sort(pairs, fn(a, b) {
    let c = lex_compare(a.1.key_name, b.1.key_name)
    if c != 0 {
      c
    } else {
      a.1.key_offset.compare(b.1.key_offset)
    }
  })
  let n = pairs.length()
  let digits = if n <= 1 {
    0
  } else {
    @math.ceil(@math.log10(n.to_double())).to_int()
  }
  let code_lines = []
  for i, pair in pairs {
    let expr = pair.1.expr
    let prefix = if expr.contains("Rectangle") {
      "r"
    } else if expr.contains("Circle") {
      "c"
    } else if expr.contains("Sphere") {
      "s"
    } else {
      "None"
    }
    let mut number = i.to_string()
    while number.length() < digits {
      number = "0" + number
    }
    code_lines.push("let \{prefix}\{number} = \{expr}")
  }
  (
    @topology.ShapeList::new(pairs.map(p => p.0)),
    @topology.ShapeList::new(leftovers),
    code_lines,
  )
}

///|
fn max2(a : Double, b : Double) -> Double {
  if a >= b {
    a
  } else {
    b
  }
}

///|
fn min2(a : Double, b : Double) -> Double {
  if a <= b {
    a
  } else {
    b
  }
}

///|
/// Python's string ordering (by characters, not by length first).
fn lex_compare(a : String, b : String) -> Int32 {
  let n = if a.length() < b.length() { a.length() } else { b.length() }
  for i in 0..<n {
    let c = a.code_unit_at(i).compare(b.code_unit_at(i))
    if c != 0 {
      return c
    }
  }
  a.length().compare(b.length())
}
