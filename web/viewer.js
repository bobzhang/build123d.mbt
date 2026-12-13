import * as THREE from "three";
import { OrbitControls } from "three/addons/controls/OrbitControls.js";
import { createAxis, createDimensions } from "./dimensions.js";
import { createMaterials, colors } from "./materials.js";

const directions = {
  Isometric: [0.88, -1.28, 1.06],
  Top: [0, -0.00001, 1], Front: [0, -1, 0], Right: [1, 0, 0],
  Back: [0, 1, 0], Left: [-1, 0, 0], Bottom: [0, -0.00001, -1],
};

export function createViewer(editDimension) {
  const view = document.getElementById("view");
  const renderer = new THREE.WebGLRenderer({ antialias: true, alpha: true });
  renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
  view.append(renderer.domElement);

  const scene = new THREE.Scene();
  const camera = new THREE.OrthographicCamera(-1, 1, 1, -1, 0.1, 1500);
  camera.up.set(0, 0, 1);
  camera.position.fromArray(directions.Isometric).setLength(500);
  const controls = new OrbitControls(camera, renderer.domElement);
  controls.minZoom = 0.5;
  controls.maxZoom = 140;
  controls.zoomToCursor = true;

  const paint = createMaterials();
  const surface = new THREE.Mesh(new THREE.BufferGeometry(), paint.surface);
  const outline = new THREE.LineSegments(new THREE.BufferGeometry(),
    new THREE.LineBasicMaterial({ transparent: true }));
  const floor = new THREE.Mesh(new THREE.PlaneGeometry(3000, 3000), paint.floor);
  floor.renderOrder = -1;
  surface.visible = outline.visible = floor.visible = false;
  scene.add(surface, outline, floor);
  const updateDimensions = createDimensions(editDimension);
  const updateAxis = createAxis();
  let values, width, height, frameId;
  let dimensions = true;
  let plateVisible = false;
  let automatic = true;
  let currentView = "Isometric";

  // One render per changed frame, no animation loop while idle.
  function draw() {
    if (frameId) return;
    frameId = requestAnimationFrame(() => {
      frameId = null;
      renderer.render(scene, camera);
      updateAxis(camera);
      updateDimensions(camera, width, height, dimensions && plateVisible && values);
      document.querySelector("#camera button span").textContent = currentView;
      document.querySelectorAll("#angles button").forEach(button =>
        button.setAttribute("aria-pressed", button.textContent === currentView));
    });
  }

  const direction = new THREE.Vector3();
  controls.addEventListener("change", () => {
    direction.subVectors(camera.position, controls.target).normalize();
    currentView = Object.keys(directions).find(key =>
      direction.dot(new THREE.Vector3(...directions[key]).normalize()) > 0.99999) || "Custom";
    draw();
  });
  controls.addEventListener("start", () => { automatic = false; });

  // Measure the projected mesh, not its 3D diagonal. This leaves room for
  // labels in portrait windows and for the toolbar on short displays.
  function fit(keepScale = false) {
    if (!values || !width || !height) return;
    camera.updateMatrixWorld();
    const right = new THREE.Vector3().setFromMatrixColumn(camera.matrixWorld, 0);
    const up = new THREE.Vector3().setFromMatrixColumn(camera.matrixWorld, 1);
    const points = surface.geometry.attributes.position;
    const bounds = new THREE.Box2();
    const v = new THREE.Vector3();
    const screen = new THREE.Vector2();
    for (let i = 0; i < points.count; i++) {
      v.fromBufferAttribute(points, i);
      bounds.expandByPoint(screen.set(v.dot(right), v.dot(up)));
    }
    const size = bounds.getSize(new THREE.Vector2());
    const center = bounds.getCenter(new THREE.Vector2());
    const compact = height < 450;
    const sideSpace = dimensions ? (compact ? 106 : 144) : 40;
    const verticalSpace = compact ? 130 : (dimensions ? 200 : 150);
    const availableWidth = Math.min(width * .76, width - sideSpace);
    const availableHeight = Math.min(height * .63, Math.max(86, height - verticalSpace));
    const scale = Math.max(controls.minZoom, Math.min(availableWidth / size.x, availableHeight / size.y));
    if (!keepScale || camera.zoom > scale || camera.zoom < scale * 0.65) camera.zoom = scale;
    camera.updateProjectionMatrix();

    const offset = camera.position.clone().sub(controls.target);
    const lift = dimensions ? Math.min(14, height * .035) : 0;
    const topDown = Math.abs(up.z) < 0.001;
    const shift = dimensions && !compact && width < 700 ? (topDown ? -8 : 8) : 0;
    controls.target.copy(right.multiplyScalar(center.x - shift / camera.zoom))
      .addScaledVector(up, center.y - lift / camera.zoom);
    camera.position.copy(controls.target).add(offset);
    controls.update();
    automatic = true;
    draw();
  }

  function resize() {
    width = view.clientWidth;
    height = view.clientHeight;
    if (!width || !height) return;
    renderer.setSize(width, height);
    Object.assign(camera, { left: -width/2, right: width/2, top: height/2, bottom: -height/2 });
    camera.updateProjectionMatrix();
    fit();
    draw();
  }
  new ResizeObserver(resize).observe(view);
  resize();

  return {
    views: Object.keys(directions), colors, fit,
    orient(name) {
      camera.position.fromArray(directions[name]).setLength(500).add(controls.target);
      controls.update();
      fit();
    },
    zoom(factor) {
      automatic = false;
      camera.zoom = THREE.MathUtils.clamp(camera.zoom * factor, controls.minZoom, controls.maxZoom);
      camera.updateProjectionMatrix();
      controls.update();
      draw();
    },
    wireframe(on) {
      surface.visible = Boolean(values) && !on;
      paint.uniforms.shadow.value = !on;
      outline.material.opacity = on ? 1 : 0.57;
      draw();
    },
    color(hex) {
      paint.uniforms.tint.value.set(hex);
      outline.material.color.set(hex).multiplyScalar(0.085);
      draw();
    },
    grid(on) { paint.uniforms.grid.value = on; draw(); },
    ruler(on) { dimensions = on; draw(); },
    show({ vertices, triangles, lines, stats }, next) {
      const geometry = new THREE.BufferGeometry();
      geometry.setAttribute("position", new THREE.Float32BufferAttribute(vertices, 3));
      geometry.setIndex(new THREE.Uint32BufferAttribute(triangles, 1));
      geometry.computeVertexNormals();
      const edges = new THREE.BufferGeometry();
      edges.setAttribute("position", new THREE.Float32BufferAttribute(lines, 3));

      surface.geometry.dispose();
      outline.geometry.dispose();
      surface.geometry = geometry;
      outline.geometry = edges;
      paint.resize(next);
      // The holes can remove the whole plate, leaving only the boss.
      plateVisible = stats[7] > (next[5] ? next[6] : 0) + 1e-6;
      floor.position.z = (plateVisible ? -1 : 1) * next[2] / 2 - 0.01;
      floor.visible = outline.visible = true;
      values = next;
      this.wireframe(!paint.uniforms.shadow.value);
      if (automatic) fit(true);
      draw();
    },
  };
}
