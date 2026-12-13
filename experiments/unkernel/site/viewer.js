import * as T from "three";
import { OrbitControls } from "./three/OrbitControls.js";
import { STLLoader } from "./three/STLLoader.js";
import { toCreasedNormals } from "./three/BufferGeometryUtils.js";

export function viewport(container) {
  const scene = new T.Scene();
  const camera = new T.OrthographicCamera(-1, 1, 1, -1, 0.01, 5000);
  camera.up.set(0, 0, 1);
  camera.position.set(1, -1.4, 1.14).setLength(500);
  const renderer = new T.WebGLRenderer({ alpha: true, antialias: true });
  renderer.setPixelRatio(Math.min(devicePixelRatio, 2));
  container.append(renderer.domElement);
  const orbit = new OrbitControls(camera, renderer.domElement);
  orbit.minZoom = 0.1;
  orbit.maxZoom = 150;
  const draw = () => renderer.render(scene, camera);
  orbit.addEventListener("change", draw);
  const grid = new T.GridHelper(600, 120, 0x8799b4, 0x9eb1c9);
  grid.rotation.x = Math.PI / 2;
  grid.material.transparent = true;
  grid.material.opacity = 0.19;
  grid.visible = false;
  scene.add(grid);
  scene.add(new T.HemisphereLight(0xfff8f1, 0xd6e2ff, 1.45));
  for (const [xyz, intensity] of [
    [[-35, -65, 90], 2.1],
    [[55, 45, 55], 0.95],
  ]) {
    const key = new T.DirectionalLight(0xffffff, intensity);
    key.position.set(...xyz);
    scene.add(key);
  }
  let model, edges, span;
  const surface = new T.MeshStandardMaterial({
    color: 0xff7225,
    metalness: 0.16,
    roughness: 0.44,
    polygonOffset: true,
    polygonOffsetFactor: 1,
    polygonOffsetUnits: 1,
  });
  const edgeMat = new T.LineBasicMaterial({ color: 0x78311c, transparent: true, opacity: 0.58 });
  function fit() {
    const w = container.clientWidth,
      h = container.clientHeight;
    if (!w || !h) return;
    renderer.setSize(w, h);
    Object.assign(camera, { left: -w / 2, right: w / 2, top: h / 2, bottom: -h / 2 });
    if (model) {
      orbit.target.set(0, 0, 0);
      camera.position.set(1, -1.4, 1.14).setLength(Math.max(200, span.length() * 4));
      camera.far = camera.position.length() * 10;
      camera.zoom = Math.min(
        (0.78 * w) / (0.814 * span.x + 0.581 * span.y),
        (0.76 * h) / (0.33 * span.x + 0.45 * span.y + 0.85 * span.z),
      );
    }
    camera.updateProjectionMatrix();
    orbit.update();
    draw();
  }
  new ResizeObserver(fit).observe(container);
  function show(bytes) {
    const data = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
    const geometry = toCreasedNormals(new STLLoader().parse(data), 0.54);
    geometry.center();
    geometry.computeBoundingBox();
    span = geometry.boundingBox.getSize(new T.Vector3());
    if (!Number.isFinite(span.length())) throw Error("Invalid model coordinates");
    if (model) {
      scene.remove(model, edges);
      model.geometry.dispose();
      edges.geometry.dispose();
    }
    model = new T.Mesh(geometry, surface);
    edges = new T.LineSegments(new T.EdgesGeometry(geometry, 24), edgeMat);
    grid.position.z = -span.z / 2 - 0.03;
    grid.visible = true;
    scene.add(model, edges);
    fit();
    return span.toArray().map((n) => Number(n.toFixed(2)));
  }
  return { show, fit };
}
