// three.js through JS FFI. The page's import map resolves "three"; the
// module is loaded with a dynamic import, so this package needs no JS
// file of its own.

///|
/// three.js's exports, with OrbitControls and RoomEnvironment.
#external
type Three

///|
#external
type Renderer

///|
#external
type Scene

///|
#external
type Camera

///|
#external
type Controls

///|
/// Any other three.js object: lights, meshes, materials, planes.
#external
type Obj

///|
/// A typed array of numbers.
#external
type Floats

///|
extern "js" fn load_three(
  done : (Three) -> Unit,
  failed : (String) -> Unit,
) -> Unit =
  #|(done, failed) => Promise.all([
  #|  import("three"),
  #|  import("three/addons/controls/OrbitControls.js"),
  #|  import("three/addons/environments/RoomEnvironment.js"),
  #|]).then(([T, O, R]) => done({ ...T, OrbitControls: O.OrbitControls, RoomEnvironment: R.RoomEnvironment }))
  #|  // a failure to load, or to start (no WebGL, say)
  #|  .catch((e) => failed(String(e?.message ?? e)))

///|
extern "js" fn make_renderer(t : Three, parent : @browser.Element) -> Renderer =
  #|(T, parent) => {
  #|  const r = new T.WebGLRenderer({ antialias: true, alpha: true, preserveDrawingBuffer: false });
  #|  r.setPixelRatio(Math.min(window.devicePixelRatio, 2));
  #|  r.toneMapping = T.ACESFilmicToneMapping;
  #|  r.shadowMap.enabled = true;
  #|  r.shadowMap.type = T.PCFSoftShadowMap;
  #|  r.localClippingEnabled = true;
  #|  parent.append(r.domElement);
  #|  return r;
  #|}

///|
extern "js" fn make_scene(t : Three, r : Renderer) -> Scene =
  #|(T, r) => {
  #|  const s = new T.Scene();
  #|  const pmrem = new T.PMREMGenerator(r), room = new T.RoomEnvironment();
  #|  s.environment = pmrem.fromScene(room, 0.04).texture;
  #|  room.dispose();
  #|  pmrem.dispose();
  #|  s.add(new T.HemisphereLight(0xffffff, 0x9098a0, 0.5));
  #|  return s;
  #|}

///|
extern "js" fn make_camera(t : Three, fov : Double) -> Camera =
  #|(T, fov) => { const c = new T.PerspectiveCamera(fov, 1, 0.1, 10000); c.up.set(0, 0, 1); return c; }

///|
extern "js" fn make_controls(
  t : Three,
  c : Camera,
  r : Renderer,
  start : () -> Unit,
) -> Controls =
  #|(T, c, r, start) => {
  #|  const o = new T.OrbitControls(c, r.domElement);
  #|  o.enableDamping = true;
  #|  o.autoRotateSpeed = 1.5;
  #|  o.addEventListener("start", () => start());
  #|  return o;
  #|}

///|
extern "js" fn make_sun(t : Three, s : Scene) -> Obj =
  #|(T, s) => {
  #|  const sun = new T.DirectionalLight(0xffffff, 1.6);
  #|  sun.castShadow = true;
  #|  sun.shadow.mapSize.set(2048, 2048);
  #|  sun.shadow.bias = -0.0005;
  #|  s.add(sun, sun.target);
  #|  return sun;
  #|}

///|
extern "js" fn make_ground(t : Three, s : Scene) -> Obj =
  #|(T, s) => {
  #|  const g = new T.Mesh(new T.PlaneGeometry(1, 1), new T.ShadowMaterial({ opacity: 0.18 }));
  #|  g.receiveShadow = true;
  #|  s.add(g);
  #|  return g;
  #|}

///|
extern "js" fn make_grid(t : Three, s : Scene) -> Obj =
  #|(T, s) => {
  #|  const g = new T.GridHelper(1, 20, 0xc9ccd3, 0xdfe1e6);
  #|  g.rotation.x = Math.PI / 2;
  #|  g.material.transparent = true;
  #|  g.material.opacity = 0.6;
  #|  s.add(g);
  #|  return g;
  #|}

///|
/// The section plane: it keeps what lies at x below its constant.
extern "js" fn make_cut(t : Three) -> Obj =
  #|(T) => new T.Plane(new T.Vector3(-1, 0, 0), 1e9)

///|
/// A material for a finish (spec.finishes): colour, metalness, roughness,
/// glow and lacquer. `color` is the paint's for the first.
extern "js" fn make_finish(
  t : Three,
  cut : Obj,
  color : String,
  metalness : Double,
  roughness : Double,
  emissive : String,
  glow : Double,
  clearcoat : Double,
) -> Obj =
  #|(T, cut, color, metalness, roughness, emissive, glow, clearcoat) => new T.MeshPhysicalMaterial({
  #|  polygonOffset: true, polygonOffsetFactor: 1, polygonOffsetUnits: 1, clippingPlanes: [cut],
  #|  color, metalness, roughness, clearcoat, clearcoatRoughness: 0.12,
  #|  ...(emissive ? { emissive, emissiveIntensity: glow } : {}),
  #|})

///|
/// The finishes, by Finish::index in src/web/car.mbt; 0 is the paint.
fn make_finishes(t : Three, cut : Obj, paint : String) -> FixedArray[Obj] {
  FixedArray::makei(@spec.finishes.length(), i => {
    let f = @spec.finishes[i]
    make_finish(
      t,
      cut,
      if f.color == "" {
        paint
      } else {
        f.color
      },
      f.metalness,
      f.roughness,
      f.emissive,
      f.emissive_strength,
      f.clearcoat,
    )
  })
}

///|
/// The inside of a section shows in a flat colour, like a cut face.
extern "js" fn make_inside(t : Three, cut : Obj) -> Obj =
  #|(T, cut) => new T.MeshBasicMaterial({ color: 0xd94f3d, side: T.BackSide, clippingPlanes: [cut] })

///|
extern "js" fn make_edge_material(t : Three, cut : Obj) -> Obj =
  #|(T, cut) => new T.LineBasicMaterial({ color: 0x1d2433, transparent: true, opacity: 0.75, clippingPlanes: [cut] })

///|
/// The mesh as three objects: the part, its inside (for sections) and its
/// edges. Returns { mesh, back, edges, box: [min x, y, z, max x, y, z],
/// positions }.
extern "js" fn make_part(
  t : Three,
  m : @browser.Mesh,
  finishes : FixedArray[Obj],
  inside : Obj,
  edge_material : Obj,
) -> Obj =
  #|(T, m, finishes, inside, edgeMaterial) => {
  #|  const geometry = new T.BufferGeometry();
  #|  const positions = new Float32Array(m.vertices);
  #|  geometry.setAttribute("position", new T.BufferAttribute(positions, 3));
  #|  geometry.setIndex(new T.BufferAttribute(Uint32Array.from(m.triangles), 1));
  #|  // (first triangle, count, finish) per part
  #|  const g = m.groups;
  #|  for (let i = 0; i + 2 < g.length; i += 3) geometry.addGroup(g[i] * 3, g[i + 1] * 3, g[i + 2]);
  #|  geometry.computeVertexNormals();
  #|  geometry.computeBoundingBox();
  #|  const outline = new T.BufferGeometry();
  #|  outline.setAttribute("position", new T.BufferAttribute(new Float32Array(m.lines), 3));
  #|  const mesh = new T.Mesh(geometry, finishes);
  #|  mesh.castShadow = true;
  #|  const back = new T.Mesh(geometry, inside);
  #|  const edges = new T.LineSegments(outline, edgeMaterial);
  #|  const b = geometry.boundingBox;
  #|  return { mesh, back, edges, positions, box: [b.min.x, b.min.y, b.min.z, b.max.x, b.max.y, b.max.z] };
  #|}

///|
extern "js" fn part_box(p : Obj) -> FixedArray[Double] = "(p) => p.box"

///|
extern "js" fn part_positions(p : Obj) -> Floats = "(p) => p.positions"

///|
extern "js" fn Floats::length(self : Floats) -> Int32 = "(a) => a.length"

///|
extern "js" fn Floats::at(self : Floats, i : Int32) -> Double = "(a, i) => a[i]"

///|
extern "js" fn add_part(s : Scene, p : Obj) -> Unit =
  #|(s, p) => s.add(p.mesh, p.back, p.edges)

///|
extern "js" fn remove_part(s : Scene, p : Obj) -> Unit =
  #|(s, p) => { s.remove(p.mesh, p.back, p.edges); p.mesh.geometry.dispose(); p.edges.geometry.dispose(); }

///|
extern "js" fn set_part_visibility(
  p : Obj,
  edges : Bool,
  inside : Bool,
) -> Unit =
  #|(p, edges, inside) => { p.edges.visible = edges; p.back.visible = inside; }

///|
extern "js" fn set_position(
  o : Obj,
  x : Double,
  y : Double,
  z : Double,
) -> Unit =
  #|(o, x, y, z) => o.position.set(x, y, z)

///|
extern "js" fn set_scale(o : Obj, s : Double) -> Unit =
  #|(o, s) => o.scale.setScalar(s)

///|
/// Aim the sun at (x, y, z) from (sx, sy, sz), its shadow covering r
/// around the target.
extern "js" fn aim_sun(
  sun : Obj,
  sx : Double,
  sy : Double,
  sz : Double,
  x : Double,
  y : Double,
  z : Double,
  r : Double,
) -> Unit =
  #|(sun, sx, sy, sz, x, y, z, r) => {
  #|  sun.position.set(sx, sy, sz);
  #|  sun.target.position.set(x, y, z);
  #|  Object.assign(sun.shadow.camera, { left: -r, right: r, top: r, bottom: -r, near: r * 0.1, far: r * 4 });
  #|  sun.shadow.camera.updateProjectionMatrix();
  #|}

///|
extern "js" fn set_cut_constant(cut : Obj, c : Double) -> Unit =
  #|(cut, c) => { cut.constant = c; }

///|
extern "js" fn set_xray(
  finishes : FixedArray[Obj],
  edge_material : Obj,
  on : Bool,
) -> Unit =
  #|(finishes, edgeMaterial, on) => {
  #|  for (const m of finishes) {
  #|    Object.assign(m, { transparent: on, opacity: on ? 0.35 : 1, depthWrite: !on });
  #|    m.needsUpdate = true;
  #|  }
  #|  edgeMaterial.opacity = on ? 1 : 0.75;
  #|}

///|
extern "js" fn set_color(material : Obj, color : String) -> Unit =
  #|(m, c) => m.color.set(c)

///|
extern "js" fn set_size(
  r : Renderer,
  c : Camera,
  w : Double,
  h : Double,
) -> Unit =
  #|(r, c, w, h) => { r.setSize(w, h); c.aspect = w / h; c.updateProjectionMatrix(); }

///|
extern "js" fn render(r : Renderer, s : Scene, c : Camera) -> Unit =
  #|(r, s, c) => r.render(s, c)

///|
extern "js" fn animate(r : Renderer, f : () -> Unit) -> Unit =
  #|(r, f) => r.setAnimationLoop(() => f())

///|
/// Advance the controls (damping, turntable); whether the camera moved.
extern "js" fn controls_update(o : Controls) -> Bool =
  #|(o) => o.update()

///|
extern "js" fn set_auto_rotate(o : Controls, on : Bool) -> Unit =
  #|(o, on) => { o.autoRotate = on; }

///|
/// The camera's position and the point it orbits: [px, py, pz, tx, ty, tz].
extern "js" fn camera_pose(c : Camera, o : Controls) -> FixedArray[Double] =
  #|(c, o) => [c.position.x, c.position.y, c.position.z, o.target.x, o.target.y, o.target.z]

///|
/// The camera's right, up and back directions, as it is now: 9 numbers.
extern "js" fn camera_basis(c : Camera) -> FixedArray[Double] =
  #|(c) => {
  #|  c.updateMatrixWorld();
  #|  const e = c.matrixWorld.elements;
  #|  return [e[0], e[1], e[2], e[4], e[5], e[6], e[8], e[9], e[10]];
  #|}

///|
/// Put the camera at `p` looking at `t`, with near and far planes.
extern "js" fn place_camera(
  c : Camera,
  o : Controls,
  px : Double,
  py : Double,
  pz : Double,
  tx : Double,
  ty : Double,
  tz : Double,
  near : Double,
  far : Double,
) -> Unit =
  #|(c, o, px, py, pz, tx, ty, tz, near, far) => {
  #|  // drop any spin left over from a drag or the turntable
  #|  const damping = o.enableDamping;
  #|  o.enableDamping = false;
  #|  o.update();
  #|  o.enableDamping = damping;
  #|  o.target.set(tx, ty, tz);
  #|  c.position.set(px, py, pz);
  #|  c.near = near;
  #|  c.far = far;
  #|  c.lookAt(tx, ty, tz);
  #|  c.updateProjectionMatrix();
  #|  o.update();
  #|}

///|
/// Where (x, y, z) shows in a w × h view, in pixels: [x, y], or [] when
/// it is behind the camera.
extern "js" fn project(
  t : Three,
  c : Camera,
  x : Double,
  y : Double,
  z : Double,
  w : Double,
  h : Double,
) -> FixedArray[Double] =
  #|(T, c, x, y, z, w, h) => {
  #|  const v = new T.Vector3(x, y, z).applyMatrix4(c.matrixWorldInverse);
  #|  if (v.z >= 0) return [];
  #|  v.applyMatrix4(c.projectionMatrix);
  #|  return [(v.x + 1) * w / 2, (1 - v.y) * h / 2];
  #|}
