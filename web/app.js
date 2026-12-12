// The demo page: parameters in, MoonBit model (part.mjs) rebuilds the solid
// with OpenCascade, the mesh comes back here and three.js draws it.
import * as THREE from "three";
import { OrbitControls } from "three/addons/controls/OrbitControls.js";
import createPart from "./part.mjs";

// name, label, min, max, step, value (millimetres); order matches web_rebuild
const PARAMS = [
  ["length", "Length", 20, 120, 1, 60],
  ["width", "Width", 20, 80, 1, 40],
  ["thickness", "Thickness", 2, 30, 0.5, 10],
  ["hole", "Hole radius", 0, 15, 0.5, 5],
  ["fillet", "Top fillet radius", 0, 6, 0.25, 1.5],
  ["boss", "Boss radius", 0, 20, 0.5, 8],
  ["bossHeight", "Boss height", 0, 40, 0.5, 10],
];

const form = document.getElementById("params");
const status = document.getElementById("status");
const stats = document.getElementById("stats");
const inputs = PARAMS.map(([name, label, min, max, step, value]) => {
  const row = document.createElement("div");
  row.className = "param";
  row.innerHTML = `<label for="p-${name}">${label}</label>
    <output id="o-${name}" for="p-${name}">${value}</output>
    <input id="p-${name}" type="range" min="${min}" max="${max}" step="${step}" value="${value}">`;
  form.append(row);
  const input = row.querySelector("input");
  const output = row.querySelector("output");
  input.addEventListener("input", () => {
    output.value = input.value;
    schedule();
  });
  return input;
});

// --- viewer -----------------------------------------------------------------
const view = document.getElementById("view");
const renderer = new THREE.WebGLRenderer({ antialias: true });
renderer.setPixelRatio(window.devicePixelRatio);
renderer.setClearColor(0xf6f6f4);
view.append(renderer.domElement);
const scene = new THREE.Scene();
const camera = new THREE.PerspectiveCamera(35, 1, 0.1, 10000);
camera.up.set(0, 0, 1);
const controls = new OrbitControls(camera, renderer.domElement);
controls.enableDamping = true;
scene.add(new THREE.HemisphereLight(0xffffff, 0x8a8a90, 1.6));
const sun = new THREE.DirectionalLight(0xffffff, 1.4);
scene.add(sun);
const grid = new THREE.GridHelper(400, 40, 0xd0d0cc, 0xe4e4e0);
grid.rotation.x = Math.PI / 2;
scene.add(grid);

const material = new THREE.MeshStandardMaterial({
  color: 0x8fa9d9, metalness: 0.1, roughness: 0.55,
  polygonOffset: true, polygonOffsetFactor: 1, polygonOffsetUnits: 1,
});
const edgeMaterial = new THREE.LineBasicMaterial({ color: 0x1d2433 });
let mesh = null;
let edges = null;
let framed = false;

function resize() {
  const { clientWidth: w, clientHeight: h } = view;
  renderer.setSize(w, h);
  camera.aspect = w / h;
  camera.updateProjectionMatrix();
}
new ResizeObserver(resize).observe(view);
resize();

renderer.setAnimationLoop(() => {
  controls.update();
  sun.position.copy(camera.position).add(new THREE.Vector3(20, 10, 40));
  renderer.render(scene, camera);
});

function frame(box) {
  const size = box.getSize(new THREE.Vector3()).length();
  const center = box.getCenter(new THREE.Vector3());
  controls.target.copy(center);
  camera.position.copy(center).add(new THREE.Vector3(0.9, -1.3, 0.85).multiplyScalar(size));
  camera.near = size / 100;
  camera.far = size * 100;
  camera.updateProjectionMatrix();
  grid.position.z = box.min.z - 0.01;
}

function showMesh(vertices, triangles, lines, s) {
  const geometry = new THREE.BufferGeometry();
  geometry.setAttribute("position", new THREE.BufferAttribute(new Float32Array(vertices), 3));
  geometry.setIndex(new THREE.BufferAttribute(Uint32Array.from(triangles), 1));
  geometry.computeVertexNormals();
  geometry.computeBoundingBox();
  const outline = new THREE.BufferGeometry();
  outline.setAttribute("position", new THREE.BufferAttribute(new Float32Array(lines), 3));
  if (mesh) { scene.remove(mesh); mesh.geometry.dispose(); }
  if (edges) { scene.remove(edges); edges.geometry.dispose(); }
  mesh = new THREE.Mesh(geometry, material);
  edges = new THREE.LineSegments(outline, edgeMaterial);
  scene.add(mesh, edges);
  if (!framed) { frame(geometry.boundingBox); framed = true; }
  else grid.position.z = geometry.boundingBox.min.z - 0.01;

  const [volume, area, faces, nEdges, vertexCount, sx, sy, sz, tris, valid] = s;
  const fmt = (x, d = 1) => x.toLocaleString(undefined, { maximumFractionDigits: d });
  stats.innerHTML = [
    ["Volume", `${fmt(volume)} mm³`],
    ["Surface area", `${fmt(area)} mm²`],
    ["Bounding box", `${fmt(sx)} × ${fmt(sy)} × ${fmt(sz)}`],
    ["Faces / edges / vertices", `${faces} / ${nEdges} / ${vertexCount}`],
    ["Triangles", fmt(tris, 0)],
    ["Valid solid", valid ? "yes" : "no"],
  ].map(([k, v]) => `<dt>${k}</dt><dd>${v}</dd>`).join("");
}

// --- model ------------------------------------------------------------------
let lastError = null;
const part = await createPart({
  onMesh: (v, t, l, s) => { lastError = null; showMesh(v, t, l, s); },
  onError: (message) => { lastError = message; },
  onExport: (path) => download(path),
  print: (text) => console.log(text),
  printErr: (text) => console.warn(text),
});

let pending = false;
function schedule() {
  if (pending) return;
  pending = true;
  // let the slider repaint first; rebuilds run on this thread
  requestAnimationFrame(() => setTimeout(rebuild, 0));
}

function rebuild() {
  pending = false;
  const t0 = performance.now();
  part._web_rebuild(...inputs.map((i) => Number(i.value)));
  const ms = performance.now() - t0;
  if (lastError) {
    status.textContent = `Can't build this part: ${lastError}. Showing the last one that worked.`;
    status.className = "error";
  } else {
    status.textContent = `Rebuilt in ${Math.round(ms)} ms with OpenCascade (WebAssembly).`;
    status.className = "";
  }
}

function download(path) {
  const bytes = part.FS.readFile(path);
  const blob = new Blob([bytes], { type: "application/octet-stream" });
  const a = document.createElement("a");
  a.href = URL.createObjectURL(blob);
  a.download = path.slice(1);
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 1000);
}

for (const [id, kind] of [["step", 0], ["stl", 1]]) {
  const button = document.getElementById(id);
  button.disabled = false;
  button.addEventListener("click", () => part._web_export(kind));
}
rebuild();
