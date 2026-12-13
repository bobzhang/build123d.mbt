// The gallery page: pick a model, move its sliders; a Web Worker
// (worker.js) rebuilds the solid with the MoonBit models and OpenCascade
// and sends back a mesh, which three.js draws.
import * as THREE from "three";
import { OrbitControls } from "three/addons/controls/OrbitControls.js";
import { RoomEnvironment } from "three/addons/environments/RoomEnvironment.js";

// Each model: its slider list in the order models.mbt reads them.
// A parameter is [name, label, min, max, step, value] or, for a choice,
// [name, label, [option labels], value index].
const MODELS = [
  {
    id: "plate", name: "Plate", color: "#8fa9d9",
    blurb: "build123d's classic: a block minus two holes, its top edges selected with group_by and filleted, and a boss fused on top.",
    params: [
      ["length", "Length", 20, 120, 1, 60],
      ["width", "Width", 20, 80, 1, 40],
      ["thickness", "Thickness", 2, 30, 0.5, 10],
      ["hole", "Hole radius", 0, 15, 0.5, 5],
      ["fillet", "Top fillet radius", 0, 6, 0.25, 1.5],
      ["boss", "Boss radius", 0, 20, 0.5, 8],
      ["bossHeight", "Boss height", 0, 40, 0.5, 10],
    ],
  },
  {
    id: "spring", name: "Spring", color: "#c9a227",
    blurb: "A circle swept along a helix, carried by the Frenet frame so it stays square to the wire.",
    params: [
      ["turns", "Turns", 2, 20, 0.5, 8],
      ["pitch", "Pitch", 2, 20, 0.5, 6],
      ["coil", "Coil radius", 5, 40, 0.5, 15],
      ["wire", "Wire radius", 0.5, 6, 0.1, 1.6],
    ],
  },
  {
    id: "gear", name: "Gear", color: "#b87333",
    blurb: "An involute gear: each flank is a spline through the involute of the base circle. Helical gears are extruded while turning; herringbone gears are lofted through turned copies of the profile.",
    params: [
      ["teeth", "Teeth", 8, 60, 1, 24],
      ["module", "Module", 0.5, 5, 0.25, 2],
      ["thickness", "Face width", 2, 40, 1, 12],
      ["helix", "Helix angle (°)", 0, 45, 1, 20],
      ["bore", "Bore radius", 0, 30, 0.5, 6],
      ["style", "Style", ["Spur", "Helical", "Herringbone"], 1],
    ],
  },
  {
    id: "tower", name: "Twisted tower", color: "#5aa38f",
    blurb: "A smooth loft through regular polygons that turn, taper and bulge on the way up, hollowed by a second loft inside it.",
    params: [
      ["sides", "Sides", 3, 12, 1, 6],
      ["radius", "Radius", 10, 50, 1, 25],
      ["height", "Height", 30, 200, 1, 120],
      ["twist", "Twist (°)", -360, 360, 5, 90],
      ["taper", "Taper", 0, 0.8, 0.05, 0.35],
      ["bulge", "Bulge", -0.4, 0.6, 0.05, 0.2],
      ["wall", "Wall (0 = solid)", 0, 8, 0.5, 2],
    ],
  },
  {
    id: "vase", name: "Vase", color: "#d77a61",
    blurb: "A spline profile revolved about the axis, hollowed by a second revolution a wall's thickness inside it.",
    params: [
      ["height", "Height", 40, 200, 1, 120],
      ["foot", "Foot radius", 10, 50, 0.5, 30],
      ["belly", "Belly radius", 10, 70, 0.5, 45],
      ["neck", "Neck radius", 5, 40, 0.5, 16],
      ["lip", "Lip radius", 5, 50, 0.5, 22],
      ["wall", "Wall (0 = solid)", 0, 6, 0.5, 2],
    ],
  },
  {
    id: "knot", name: "Torus knot", color: "#9b6fd1",
    blurb: "A curve that winds p times around the axis and q times through the hole, made into a tube by lofting through circles placed square to it. The volume matches π r² × the curve's length.",
    params: [
      ["p", "p (turns around)", 1, 7, 1, 3],
      ["q", "q (turns through)", 1, 9, 1, 7],
      ["major", "Major radius", 15, 50, 1, 30],
      ["minor", "Minor radius", 4, 20, 0.5, 12],
      ["tube", "Tube radius", 0.5, 8, 0.25, 4],
    ],
  },
  {
    id: "elbow", name: "Pipe elbow", color: "#7d8a99",
    blurb: "A ring swept along a straight, an arc and a straight, with a bolted flange extruded square to each end and fused on.",
    params: [
      ["radius", "Pipe radius", 4, 30, 0.5, 12],
      ["wall", "Wall", 0.5, 6, 0.5, 2],
      ["bend", "Bend radius", 10, 100, 1, 40],
      ["angle", "Bend angle (°)", 0, 180, 5, 90],
      ["straight", "Straight length", 5, 80, 1, 30],
      ["bolts", "Bolts", 0, 12, 1, 6],
    ],
  },
  {
    id: "car", name: "Car", color: "#a3111c", lines: false,
    blurb: "A modern electric saloon at about 1:10, in 30-odd parts. The body is lofted through cross-sections and four cylinders cut its wheel arches; the cabin is a second loft whose roof is one long arc. The slim lamps are thin lofts through quads placed where fans of rays leave the body, so they hug it round the corners.",
    params: [
      ["length", "Length", 380, 540, 5, 470],
      ["width", "Width", 160, 210, 1, 185],
      ["height", "Height", 125, 180, 1, 144],
      ["cabin", "Roof length", 0.06, 0.3, 0.01, 0.16],
      ["shift", "Cabin position", -0.08, 0.08, 0.01, 0],
      ["wheel", "Wheel radius", 26, 40, 1, 34],
      ["style", "Body", ["Saloon", "Fastback", "Crossover"], 0],
      ["roof", "Roof", ["Glass", "Body colour"], 0],
    ],
  },
];

const SWATCHES = ["model", "#c0c4cc", "#d4af37", "#b87333", "#2f5fd0", "#e8e4dc", "#222831"];

const $ = (id) => document.getElementById(id);
const nav = $("models"), form = $("params"), status = $("status"), stats = $("stats");
const busy = $("busy"), code = $("code");
let model = MODELS[0];
let values = [];
let sources = {};

// --- choosing a model and its parameters --------------------------------------
for (const [index, m] of MODELS.entries()) {
  const b = document.createElement("button");
  b.type = "button";
  b.className = "card";
  b.dataset.id = m.id;
  b.innerHTML = `<span class="dot" style="background:${m.color}"></span>${m.name}`;
  b.addEventListener("click", () => select(index));
  nav.append(b);
}

function isChoice(p) { return Array.isArray(p[2]); }
function defaults(m) { return m.params.map((p) => (isChoice(p) ? p[3] : p[5])); }
const fmtValue = (x) => String(Math.round(x * 1000) / 1000);

function select(index, given) {
  model = MODELS[index];
  values = given && given.length === model.params.length ? given : defaults(model);
  for (const c of nav.children) c.setAttribute("aria-current", c.dataset.id === model.id);
  $("model-title").textContent = model.name;
  $("model-blurb").textContent = model.blurb;
  form.replaceChildren(...model.params.map((p, i) => row(p, i)));
  showSource();
  if (colour === "model") material.color.set(model.color);
  // outlines suit the machined parts; the car reads better without them
  $("lines").checked = model.lines ?? true;
  if (edges) edges.visible = $("lines").checked;
  framed = false;
  schedule();
}

function row(p, i) {
  const div = document.createElement("div");
  div.className = "param";
  if (isChoice(p)) {
    const [name, label, options] = p;
    div.innerHTML = `<span class="label">${label}</span><span class="segments" role="radiogroup" aria-label="${label}"></span>`;
    const group = div.querySelector(".segments");
    options.forEach((text, k) => {
      const b = document.createElement("button");
      b.type = "button";
      b.textContent = text;
      b.setAttribute("role", "radio");
      b.setAttribute("aria-checked", values[i] === k);
      b.addEventListener("click", () => {
        values[i] = k;
        for (const o of group.children) o.setAttribute("aria-checked", o === b);
        schedule();
      });
      group.append(b);
    });
    div.dataset.name = name;
    return div;
  }
  const [name, label, min, max, step] = p;
  div.innerHTML = `<label for="p-${name}">${label}</label>
    <output id="o-${name}" for="p-${name}">${fmtValue(values[i])}</output>
    <input id="p-${name}" type="range" min="${min}" max="${max}" step="${step}" value="${values[i]}">`;
  const input = div.querySelector("input");
  const output = div.querySelector("output");
  input.addEventListener("input", () => {
    values[i] = Number(input.value);
    output.value = fmtValue(values[i]);
    schedule();
  });
  return div;
}

// links to a model and its parameters: #gear/24,2,12,20,6,1
function readHash() {
  const [id, list] = location.hash.slice(1).split("/");
  const index = Math.max(0, MODELS.findIndex((m) => m.id === id));
  const given = list ? list.split(",").map(Number).filter((x) => !Number.isNaN(x)) : null;
  return [index, given];
}
function writeHash() {
  history.replaceState(null, "", `#${model.id}/${values.map(fmtValue).join(",")}`);
}

// --- the worker ---------------------------------------------------------------
const worker = new Worker(new URL("./worker.js", import.meta.url), { type: "module" });
let ready = false, inFlight = null, queued = false, nextId = 1;

function schedule() {
  writeHash();
  queued = true;
  pump();
}

// one build at a time; while one runs, only the latest parameters wait
function pump() {
  if (!ready || inFlight || !queued) return;
  queued = false;
  inFlight = { id: nextId++, model: MODELS.indexOf(model) };
  busy.hidden = false;
  worker.postMessage({ type: "build", ...inFlight, params: values });
}

worker.onmessage = ({ data }) => {
  switch (data.type) {
    case "ready":
      ready = true;
      for (const id of ["step", "stl"]) $(id).disabled = false;
      pump();
      break;
    case "mesh":
    case "error": {
      // a result for the model on show is drawn even if newer parameters
      // wait, so dragging a slider animates the part
      const current = inFlight && data.id === inFlight.id && inFlight.model === MODELS.indexOf(model);
      inFlight = null;
      busy.hidden = !queued;
      if (current) {
        if (data.type === "mesh") {
          showMesh(data);
          setStatus(`Built in ${Math.round(data.ms)} ms with OpenCascade (WebAssembly).`);
        } else {
          setStatus(`Can't build this part: ${data.message}. Showing the last one that worked.`, true);
        }
      }
      pump();
      break;
    }
    case "file":
      download(data.name, data.bytes);
      break;
    case "failed":
      setStatus(`Export failed: ${data.message}`, true);
      break;
  }
};
worker.onerror = (e) => setStatus(`The model worker failed to start: ${e.message ?? e}`, true);

function setStatus(text, error = false) {
  status.textContent = text;
  status.className = error ? "error" : "";
}

function download(name, bytes) {
  const a = document.createElement("a");
  a.href = URL.createObjectURL(new Blob([bytes], { type: "application/octet-stream" }));
  a.download = `${model.id}${name.slice(name.lastIndexOf("."))}`;
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 1000);
}
for (const [id, kind] of [["step", 0], ["stl", 1]]) {
  $(id).addEventListener("click", () => worker.postMessage({ type: "export", kind }));
}

// --- the viewer ---------------------------------------------------------------
const view = $("view");
const renderer = new THREE.WebGLRenderer({ antialias: true, alpha: true });
renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
renderer.toneMapping = THREE.ACESFilmicToneMapping;
renderer.shadowMap.enabled = true;
renderer.shadowMap.type = THREE.PCFSoftShadowMap;
renderer.localClippingEnabled = true;
view.append(renderer.domElement);

const scene = new THREE.Scene();
scene.environment = new THREE.PMREMGenerator(renderer).fromScene(new RoomEnvironment(), 0.04).texture;
const camera = new THREE.PerspectiveCamera(35, 1, 0.1, 10000);
camera.up.set(0, 0, 1);
const controls = new OrbitControls(camera, renderer.domElement);
controls.enableDamping = true;
controls.autoRotateSpeed = 1.5;

const sun = new THREE.DirectionalLight(0xffffff, 1.6);
sun.castShadow = true;
sun.shadow.mapSize.set(2048, 2048);
sun.shadow.bias = -0.0005;
scene.add(sun, sun.target);
scene.add(new THREE.HemisphereLight(0xffffff, 0x9098a0, 0.5));

const ground = new THREE.Mesh(new THREE.PlaneGeometry(1, 1), new THREE.ShadowMaterial({ opacity: 0.18 }));
ground.receiveShadow = true;
scene.add(ground);
const grid = new THREE.GridHelper(1, 20, 0xc9ccd3, 0xdfe1e6);
grid.rotation.x = Math.PI / 2;
grid.material.transparent = true;
grid.material.opacity = 0.6;
scene.add(grid);

const cutPlane = new THREE.Plane(new THREE.Vector3(-1, 0, 0), 1e9);
const material = new THREE.MeshPhysicalMaterial({
  color: MODELS[0].color, metalness: 0.35, roughness: 0.38, clearcoat: 0.6, clearcoatRoughness: 0.12,
  polygonOffset: true, polygonOffsetFactor: 1, polygonOffsetUnits: 1,
  clippingPlanes: [cutPlane],
});
// the car's other finishes, by Finish::index in car.mbt (0 is the paint)
const finish = (options) => new THREE.MeshPhysicalMaterial({
  polygonOffset: true, polygonOffsetFactor: 1, polygonOffsetUnits: 1,
  clippingPlanes: [cutPlane], ...options,
});
const materials = [
  material,
  finish({ color: 0x1a2533, metalness: 0.1, roughness: 0.04, clearcoat: 1 }), // glass
  finish({ color: 0x1b1c1f, metalness: 0, roughness: 0.85 }), // rubber
  finish({ color: 0xdfe3e8, metalness: 1, roughness: 0.16 }), // chrome
  finish({ color: 0xfff6dc, emissive: 0xffe9a8, emissiveIntensity: 0.55, roughness: 0.1 }), // lamp
  finish({ color: 0xb3121f, emissive: 0x6a0710, emissiveIntensity: 0.6, roughness: 0.15 }), // tail lamp
  finish({ color: 0x24272c, metalness: 0.2, roughness: 0.55 }), // trim
  finish({ color: 0x5d636b, metalness: 0.9, roughness: 0.3 }), // alloy
];
// the inside of a section shows in a flat colour, like a cut face
const inside = new THREE.MeshBasicMaterial({ color: 0xd94f3d, side: THREE.BackSide, clippingPlanes: [cutPlane] });
const edgeMaterial = new THREE.LineBasicMaterial({ color: 0x1d2433, transparent: true, opacity: 0.75, clippingPlanes: [cutPlane] });
let mesh = null, back = null, edges = null, box = null, framed = false;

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
  renderer.render(scene, camera);
});

function fit() {
  if (!box) return;
  const size = box.getSize(new THREE.Vector3()).length();
  const center = box.getCenter(new THREE.Vector3());
  controls.target.copy(center);
  camera.position.copy(center).add(new THREE.Vector3(0.95, -1.35, 0.8).multiplyScalar(size));
  camera.near = size / 200;
  camera.far = size * 200;
  camera.updateProjectionMatrix();
}

// ground, grid, shadow camera and section plane follow the part
function place() {
  const size = box.getSize(new THREE.Vector3());
  const center = box.getCenter(new THREE.Vector3());
  const span = Math.max(size.x, size.y, size.z) * 4;
  for (const o of [ground, grid]) {
    o.position.set(center.x, center.y, box.min.z - span * 1e-4);
    o.scale.setScalar(span);
  }
  grid.scale.set(span, span, span);
  const r = size.length();
  sun.position.copy(center).add(new THREE.Vector3(-0.6, -0.8, 1.6).multiplyScalar(r));
  sun.target.position.copy(center);
  Object.assign(sun.shadow.camera, { left: -r, right: r, top: r, bottom: -r, near: r * 0.1, far: r * 4 });
  sun.shadow.camera.updateProjectionMatrix();
  applyCut();
}

function showMesh({ vertices, triangles, lines, stats: s, groups }) {
  const geometry = new THREE.BufferGeometry();
  geometry.setAttribute("position", new THREE.BufferAttribute(new Float32Array(vertices), 3));
  geometry.setIndex(new THREE.BufferAttribute(Uint32Array.from(triangles), 1));
  // (first triangle, count, finish) per part
  for (let i = 0; i + 2 < groups.length; i += 3) {
    geometry.addGroup(groups[i] * 3, groups[i + 1] * 3, groups[i + 2]);
  }
  geometry.computeVertexNormals();
  geometry.computeBoundingBox();
  const outline = new THREE.BufferGeometry();
  outline.setAttribute("position", new THREE.BufferAttribute(new Float32Array(lines), 3));
  for (const o of [mesh, back, edges]) if (o) { scene.remove(o); o.geometry.dispose(); }
  mesh = new THREE.Mesh(geometry, materials);
  mesh.castShadow = true;
  back = new THREE.Mesh(geometry, inside);
  edges = new THREE.LineSegments(outline, edgeMaterial);
  edges.visible = $("lines").checked;
  showInside();
  scene.add(mesh, back, edges);
  box = geometry.boundingBox;
  place();
  if (!framed) { fit(); framed = true; }

  const [volume, area, faces, nEdges, vertexCount, sx, sy, sz, tris, valid, parts] = s;
  const fmt = (x, d = 1) => x.toLocaleString(undefined, { maximumFractionDigits: d });
  stats.innerHTML = [
    ["Volume", `${fmt(volume)} mm³`],
    ["Surface area", `${fmt(area)} mm²`],
    ["Bounding box", `${fmt(sx)} × ${fmt(sy)} × ${fmt(sz)} mm`],
    ["Faces / edges / vertices", `${faces} / ${nEdges} / ${vertexCount}`],
    ["Triangles", fmt(tris, 0)],
    ...(parts > 1 ? [["Parts", fmt(parts, 0)]] : []),
    [parts > 1 ? "Every part valid" : "Valid solid", valid ? "yes" : "no"],
  ].map(([k, v]) => `<dt>${k}</dt><dd>${v}</dd>`).join("");
}

// --- view options -------------------------------------------------------------
$("spin").addEventListener("change", (e) => { controls.autoRotate = e.target.checked; });
$("lines").addEventListener("change", (e) => { if (edges) edges.visible = e.target.checked; });
$("xray").addEventListener("change", (e) => {
  const on = e.target.checked;
  for (const m of materials) {
    Object.assign(m, { transparent: on, opacity: on ? 0.35 : 1, depthWrite: !on });
    m.needsUpdate = true;
  }
  showInside();
  edgeMaterial.opacity = on ? 1 : 0.75;
});
$("fit").addEventListener("click", fit);

function applyCut() {
  if (!box) return;
  const t = Number($("cut").value) / 100;
  // 100% shows everything; below that, cut away the part beyond x
  cutPlane.constant = t >= 1 ? 1e9 : box.min.x + (box.max.x - box.min.x) * t;
  showInside();
}

// the red inside only while a section is cut, where it reads as the cut
// face; otherwise a thin wall's coarse mesh could let it show through
function showInside() {
  if (back) back.visible = Number($("cut").value) < 100 && !$("xray").checked;
}
$("cut").addEventListener("input", applyCut);

let colour = "model";
const swatches = $("swatches");
for (const c of SWATCHES) {
  const b = document.createElement("button");
  b.type = "button";
  b.className = "swatch";
  b.title = c === "model" ? "Model colour" : c;
  b.style.background = c === "model" ? "conic-gradient(#8fa9d9, #c9a227, #b87333, #5aa38f, #d77a61, #9b6fd1, #8fa9d9)" : c;
  b.setAttribute("aria-pressed", c === colour);
  b.addEventListener("click", () => {
    colour = c;
    material.color.set(c === "model" ? model.color : c);
    for (const o of swatches.children) o.setAttribute("aria-pressed", o === b);
  });
  swatches.append(b);
}

// --- source -------------------------------------------------------------------
const KEYWORDS = /^(fn|let|mut|if|else|match|for|in|return|raise|guard|is|try|catch|while|pub|struct|enum|true|false)$/;
function highlight(src) {
  const esc = (s) => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
  return src.replace(
    /(\/\/[^\n]*)|("(?:[^"\\]|\\.)*")|(@[a-z_]+(?:\.[A-Za-z_]+)?)|\b(\d+(?:\.\d+)?(?:e-?\d+)?)\b|\b([A-Za-z_]\w*)\b|([^"/@\w]+|.)/g,
    (m, comment, string, pkg, number, word, other) => {
      if (comment) return `<span class="c">${esc(comment)}</span>`;
      if (string) return `<span class="s">${esc(string)}</span>`;
      if (pkg) return `<span class="p">${esc(pkg)}</span>`;
      if (number) return `<span class="n">${number}</span>`;
      if (word) {
        if (KEYWORDS.test(word)) return `<span class="k">${word}</span>`;
        if (/^[A-Z]/.test(word)) return `<span class="t">${word}</span>`;
        return word;
      }
      return esc(other);
    },
  );
}
function showSource() {
  code.innerHTML = sources[model.id] ? highlight(sources[model.id]) : "";
}
fetch("models.json").then((r) => r.json()).then((s) => { sources = s; showSource(); }).catch(() => {});

// --- start ----------------------------------------------------------------------
select(...readHash());
window.addEventListener("hashchange", () => {
  const [index, given] = readHash();
  if (MODELS[index] !== model || (given && given.join() !== values.join())) select(index, given);
});
