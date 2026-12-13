import { parameters, presets, normalize, History } from "./model.mjs";

const $ = selector => document.querySelector(selector);
const byId = id => document.getElementById(id);
const history = new History();
const pressed = (element, on) => element.setAttribute("aria-pressed", on);
const icon = name => `<svg aria-hidden="true"><use href="icons.svg#${name}"/></svg>`;
let viewer;

// Dropdowns use ordinary buttons so Tab, Enter and Space work throughout.
let openMenu;
function closeMenu() {
  if (!openMenu) return;
  openMenu.setAttribute("aria-expanded", false);
  openMenu.nextElementSibling.hidden = true;
  openMenu = null;
}

document.addEventListener("click", event => {
  const toggle = event.target.closest(".dropdown > button");
  const wasOpen = toggle === openMenu;
  closeMenu();
  if (toggle && !wasOpen) {
    openMenu = toggle;
    toggle.setAttribute("aria-expanded", true);
    toggle.nextElementSibling.hidden = false;
  }
});
document.addEventListener("focusin", event => {
  if (!openMenu?.parentElement.contains(event.target)) closeMenu();
});

function showPanel(edit) {
  pressed($("#edit"), edit);
  pressed($("#inspect"), !edit);
  $("#parameters").hidden = !edit;
  $("#measures").hidden = edit;
}
$("#edit").onclick = () => showPanel(true);
$("#inspect").onclick = () => showPanel(false);

function editDimension(key) {
  showPanel(true);
  expand(false);
  const input = byId(key);
  input.closest("details").open = true;
  input.focus();
  input.select();
}

let group;
const fields = parameters.map((param, i) => {
  const { key, label, min, max, step } = param;
  if (param.group) {
    group = document.createElement("details");
    group.open = true;
    group.innerHTML = `<summary>${icon(param.icon)}${param.group}${icon("down")}</summary>`;
    $("#params").append(group);
  }
  const row = document.createElement("div");
  row.className = "param";
  row.innerHTML = `<label for="${key}">${label}</label>
    <div class="value"><input id="${key}" type="number" inputmode="decimal"
      min="${min}" max="${max}" step="${step}" title="${min}–${max} mm, step ${step}"><span>mm</span></div>
    <input type="range" aria-label="${label} in millimeters" min="${min}" max="${max}" step="${step}">`;
  group.append(row);
  const input = byId(key);
  const slider = row.querySelector('[type="range"]');
  function sync(value) {
    input.value = slider.value = value;
    slider.style.setProperty("--progress", (value - min) / (max - min) * 100 + "%");
  }
  function change(value) {
    const next = { ...history.current, values: history.current.values.with(i, value) };
    apply(next);
  }
  row.querySelector(".value span").onclick = () => input.focus();
  input.onfocus = () => input.select();
  input.onkeydown = event => {
    if (event.key === "Escape") input.value = history.current.values[i];
    if (["Escape", "Enter"].includes(event.key)) input.blur();
  };
  input.onchange = () => {
    const n = input.valueAsNumber;
    change(Number.isFinite(n) ? normalize(n, param) : history.current.values[i]);
  };
  slider.oninput = () => {
    sync(slider.valueAsNumber);
    requestBuild({ ...history.current, values: history.current.values.with(i, slider.valueAsNumber) });
  };
  slider.onchange = () => change(slider.valueAsNumber);
  return sync;
});

for (const preset of presets) {
  const option = document.createElement("button");
  const [x, y, z, , , , h] = preset.values;
  option.innerHTML = `<span>${preset.name}<small>${x} × ${y} × ${z + h} mm</small></span>${icon("check")}`;
  option.onclick = () => {
    apply(preset);
    viewer?.orient("Isometric");
  };
  $("#preset-list").append(option);
}

function apply(next) {
  if (next) history.commit(next);
  const model = history.current;
  fields.forEach((sync, i) => sync(model.values[i]));
  $("#model-name").textContent = model.name;
  document.title = model.name + " · build123d.mbt";
  document.querySelectorAll("#preset-list button").forEach((button, i) => {
    pressed(button, model.name === presets[i].name);
  });
  $("#undo").disabled = !history.undoStack.length;
  $("#redo").disabled = !history.redoStack.length;
  requestBuild(model);
}
$("#undo").onclick = () => { history.undo(); apply(); };
$("#redo").onclick = () => { history.redo(); apply(); };
$("#reset").onclick = () => apply(presets.find(p => p.name === history.current.name));

function measures([volume, area, faces, edges, verts, x, y, z, tris, valid]) {
  const fmt = n => n.toLocaleString("en-US", { maximumFractionDigits: 2 });
  const rows = pairs => pairs.map(([key, value]) => `<dt>${key}</dt><dd>${value}</dd>`).join("");
  $("#properties").innerHTML = rows([
    ["Volume", fmt(volume) + " mm³"], ["Surface area", fmt(area) + " mm²"],
    ["Bounds", [x, y, z].map(fmt).join(" × ") + " mm"], ["Valid solid", valid ? "Yes" : "No"],
  ]);
  $("#topology").innerHTML = rows([
    ["Faces", faces], ["Edges", edges], ["Vertices", verts], ["Triangles", fmt(tris)],
  ]);
}

function status(message, state = "busy") {
  $("#status span").textContent = message;
  $("#status").className = state;
  $("#export").disabled = state !== "valid";
  if (state !== "valid" && openMenu === $("#export")) closeMenu();
}

function notice(message, action, callback) {
  $("#notice").hidden = false;
  $("#notice span").textContent = message;
  $("#notice button").textContent = action;
  $("#notice button").onclick = callback;
}

// Allow at most one in-flight build. Dragging only queues the newest values.
let ready = false;
let active = null;
let pending = null;
let requested;
let lastGood;
let failed = false;
const worker = new Worker(new URL("./worker.js", import.meta.url), { type: "module" });
function pump() {
  if (!ready || !viewer || active || !pending) return;
  active = pending;
  pending = null;
  worker.postMessage(active);
}

function requestBuild(model) {
  if (failed) return;
  if (requested?.name === model.name && requested.values.every((v, i) => model.values[i] === v)) return;
  requested = model;
  pending = { type: "build", ...model };
  $("#notice").hidden = true;
  $("#download").hidden = true;
  if (ready) status("Rebuilding…");
  pump();
}

let toastTimer;
function download({ path, bytes }) {
  const link = document.createElement("a");
  link.href = URL.createObjectURL(new Blob([bytes], { type: "application/octet-stream" }));
  link.download = path.split("/").pop();
  link.click();
  const toast = $("#download");
  toast.textContent = link.download + " ready";
  toast.hidden = false;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => { toast.hidden = true; }, 2800);
  setTimeout(() => URL.revokeObjectURL(link.href), 30000);
}

worker.onmessage = ({ data }) => {
  const job = active;
  active = null;
  if (data.type === "ready") {
    ready = true;
    return pump();
  }
  if (data.type === "file") download(data);
  if (pending) return pump();
  $("#loading").hidden = true;
  if (data.type === "error" && job.type === "export") {
    status("Valid solid", "valid");
    notice("Export failed. " + data.message, "Dismiss", () => { $("#notice").hidden = true; });
    return;
  }
  if (data.type === "error" || (data.type === "mesh" && !data.stats[9])) {
    status("Build failed", "error");
    const reason = data.message || "These dimensions produced an invalid solid";
    const detail = reason.charAt(0).toUpperCase() + reason.slice(1).replace(/\.$/, "");
    notice(detail + (lastGood ? ". Showing the last valid model." : "."),
      "Restore", () => apply(lastGood || presets[0]));
    return;
  }
  if (data.type === "mesh") {
    viewer.show(data, job.values);
    measures(data.stats);
    $("#time span").textContent = Math.round(data.ms) + " ms";
    lastGood = { name: job.name, values: job.values };
  }
  status("Valid solid", "valid");
};

for (const [id, kind] of [["step", 0], ["stl", 1]]) {
  byId(id).onclick = () => {
    if ($("#export").disabled) return;
    $("#notice").hidden = true;
    status("Exporting " + id.toUpperCase() + "…");
    active = { type: "export", kind };
    worker.postMessage(active);
  };
}

function fatal(message) {
  failed = true;
  worker.terminate();
  $("#loading").hidden = true;
  status("Unavailable", "error");
  notice(message, "Reload", () => location.reload());
}
worker.onerror = () => fatal("OpenCascade could not run. Check the WebAssembly files and reload.");

function expand(on) {
  document.body.classList.toggle("expanded", on);
  const button = $("#focus");
  button.innerHTML = icon(on ? "collapse" : "expand");
  button.ariaLabel = button.title = on ? "Show parameters" : "Expand viewport";
}

function setupViewer() {
  for (const name of viewer.views) {
    const button = document.createElement("button");
    button.innerHTML = name + icon("check");
    button.onclick = () => viewer.orient(name);
    $("#angles").append(button);
  }
  document.querySelectorAll("#axis button").forEach(button => {
    button.onclick = () => viewer.orient(button.dataset.view);
  });
  for (const [label, color] of Object.entries(viewer.colors)) {
    const button = document.createElement("button");
    button.style.setProperty("--color", color);
    button.ariaLabel = button.title = label;
    button.onclick = () => {
      viewer.color(color);
      for (const other of $("#colors").children) pressed(other, other === button);
    };
    $("#colors").append(button);
  }
  $("#colors button").onclick();
  for (const id of ["grid", "ruler", "solid", "wire"]) {
    byId(id).onclick = () => {
      if (id === "solid" || id === "wire") {
        pressed($("#solid"), id === "solid");
        pressed($("#wire"), id === "wire");
        viewer.wireframe(id === "wire");
      } else {
        const on = byId(id).getAttribute("aria-pressed") !== "true";
        pressed(byId(id), on);
        viewer[id](on);
      }
    };
  }
  $("#fit").onclick = () => viewer.fit();
  $("#plus").onclick = () => viewer.zoom(1.2);
  $("#minus").onclick = () => viewer.zoom(1 / 1.2);
  $("#focus").onclick = () => expand(!document.body.classList.contains("expanded"));
}

document.addEventListener("keydown", event => {
  if ($("#source").open || event.target.matches("input[type=number]")) return;
  const key = event.key.toLowerCase();
  if (key === "Escape") {
    if (openMenu) { openMenu.focus(); closeMenu(); }
    else expand(false);
    return;
  }
  if (event.metaKey || event.ctrlKey) {
    if (key === "z") {
      event.preventDefault();
      byId(event.shiftKey ? "redo" : "undo").click();
    }
    return;
  }
  if (event.altKey) return;
  const id = { f: "fit", g: "grid", d: "ruler", "+": "plus", "=": "plus", "-": "minus", w: "wire" }[key];
  if (id) byId(id === "wire" && $("#wire").ariaPressed === "true" ? "solid" : id).click();
});

const dialog = $("#source");
$(".dialog-head button").onclick = () => dialog.close();
$("#code").onclick = async () => {
  const args = history.current.values.map(v => Number.isInteger(v) ? v + ".0" : String(v));
  const call = `// Current parameters (mm)\nlet part = build_part(\n  ${args.join(", ")},\n)`;
  const code = $("pre code");
  code.textContent = call;
  $("#copy span").textContent = "Copy code";
  dialog.showModal();
  try {
    const response = await fetch("./main.mbt");
    if (!response.ok) return;
    const source = await response.text();
    const definition = source.match(/fn build_part\([\s\S]*?\n\}/);
    if (definition) code.textContent = call + "\n\n" + definition[0];
  } catch { /* The invocation and link to the complete source remain available. */ }
};
$("#copy").onclick = async () => {
  try {
    await navigator.clipboard.writeText($("pre code").textContent);
    $("#copy span").textContent = "Copied";
  } catch {
    window.getSelection().selectAllChildren($("pre code"));
    $("#copy span").textContent = "Press ⌘/Ctrl C";
  }
};

apply();
import("./viewer.js").then(({ createViewer }) => {
  viewer = createViewer(editDimension);
  setupViewer();
  pump();
}).catch(error => {
  console.error(error);
  fatal("Cannot start the 3D viewer. Check the connection and WebGL support.");
});
