import { viewport } from "./viewer.js";
const $ = (selector) => document.querySelector(selector);
let scene;
const editor = $("textarea");
const labels = [...document.querySelectorAll("#times b")];
const out = $("#log");
const log = (text) => {
  out.textContent += text + "\n";
  out.scrollTop = out.scrollHeight;
};
const state = (text, kind = "") => {
  $("#status").className = kind;
  $("#status").textContent = text;
};
const ms = (n) => n.toLocaleString("en-US") + " ms";
const samples = {};
const drafts = {};
let worker,
  mesh,
  ready = false,
  busy = false,
  submitted = "",
  buildId = 0,
  completed = 0;
const token =
  /(\/\/.*)|("[^"\n]*")|(@\w+)|\b(fn|let|raise|catch|if|else|true|false)\b|(\b\d+(?:\.\d+)?\b)/g;

// The textarea handles input. The two layers underneath follow its scroll position.
function highlight() {
  const src = editor.value;
  const html = src.replaceAll("&", "&amp;").replaceAll("<", "&lt;").replaceAll(">", "&gt;");
  $("#syntax").innerHTML =
    html.replace(
      token,
      (all, c, s, p, k) =>
        '<span class="' +
        (c ? "comment" : s ? "str" : p ? "pkg" : k ? "kw" : "num") +
        '">' +
        all +
        "</span>",
    ) + "\n ";
  $("#lines").textContent =
    src
      .split("\n")
      .map((_, i) => i + 1)
      .join("\n") + "\n ";
  scroll();
}
function scroll() {
  $("#syntax").scrollTop = $("#lines").scrollTop = editor.scrollTop;
  $("#syntax").scrollLeft = editor.scrollLeft;
}

function buttons() {
  $("#run").disabled = !ready || busy;
  $("#save").disabled = busy || !mesh || editor.value !== submitted;
  $("#example").disabled = $("#reset").disabled = busy || !ready;
}
function changed() {
  highlight();
  buttons();
  if (ready && !busy)
    state(
      editor.value === submitted && mesh ? "Valid solid" : "Source changed · Run to update",
      editor.value === submitted && mesh ? "ok" : "",
    );
}
editor.oninput = () => {
  drafts[$("#example").value] = editor.value;
  changed();
};
editor.onscroll = scroll;
editor.onkeydown = (e) => {
  if ((e.ctrlKey || e.metaKey) && e.key === "Enter") {
    e.preventDefault();
    $("#run").click();
  }
};

function sample() {
  const key = $("#example").value;
  editor.value = drafts[key] ?? samples[key];
  editor.scrollTop = editor.scrollLeft = 0;
  changed();
}
$("#example").onchange = () => {
  sample();
  run();
};
$("#reset").onclick = () => {
  delete drafts[$("#example").value];
  sample();
};

$("#save").onclick = () => {
  const link = document.createElement("a");
  link.download = "part.stl";
  link.href = URL.createObjectURL(new Blob([mesh], { type: "model/stl" }));
  link.click();
  setTimeout(() => URL.revokeObjectURL(link.href), 10000);
};

function run() {
  if (!ready || busy) return;
  busy = true;
  submitted = editor.value;
  mesh = null;
  buttons();
  $("details").open = false;
  $("#total").textContent = "…";
  for (const b of labels) b.textContent = "…";
  log("── Run " + ++buildId + " ──");
  worker.postMessage({ type: "build", source: submitted });
}
$("#run").onclick = run;

function error(text, fatal = false) {
  busy = false;
  if (fatal) {
    ready = false;
    $("#machine").className = "";
    $("#machine").textContent = "Restart required";
  }
  state(
    (fatal ? "Linux unavailable" : "Run failed") + (completed ? " · Showing last result" : ""),
    "bad",
  );
  if (!completed) $("#message").textContent = "See the build log below";
  log(text);
  $("details").open = true;
  out.scrollTop = out.scrollHeight;
  $("#total").textContent = "—";
  labels.forEach((b) => (b.textContent = "—"));
  buttons();
}

function boot() {
  worker?.terminate();
  busy = ready = false;
  mesh = null;
  buttons();
  $("#machine").className = "";
  $("#machine").textContent = "Starting unkernel";
  out.textContent = "";
  worker = new Worker("./linux.js", { type: "module" });
  worker.onerror = (event) => error(event.message || "Worker failed", true);
  worker.onmessage = ({ data: m }) => {
    if (m.type === "stage") {
      state(m.name + "…");
      if (!completed) $("#message").textContent = m.name + "…";
    } else if (m.type === "boot") {
      $("#machine").textContent = "unkernel · " + m.linux;
      log(m.linux + " · " + ms(m.ms));
    } else if (m.type === "ready") {
      log(m.version + "\nLoad toolchain · " + ms(m.ms));
      $("#machine").className = "ready";
      ready = true;
      run();
    } else if (m.type === "result") {
      try {
        const size = scene.show(m.mesh);
        const { count } = m;
        mesh = m.mesh;
        completed++;
        $("#message").hidden = true;
        $("#volume").textContent =
          m.volume.toLocaleString("en-US", { maximumFractionDigits: 3 }) + " mm³";
        $("#box").textContent = size.join(" × ") + " mm";
        $("#triangles").textContent = count.toLocaleString("en-US");
        $("#total").textContent = ms(m.total);
        m.times.forEach((n, i) => (labels[i].textContent = ms(n)));
        log(
          m.stdout.trim() +
            "\npart.stl · " +
            mesh.length +
            " bytes · " +
            count +
            " triangles\n" +
            m.times.join(" + ") +
            " ms · total " +
            ms(m.total),
        );
        busy = false;
        changed();
        if (editor.value === submitted) state("Valid solid · Run " + buildId, "ok");
      } catch (e) {
        error(e.message);
      }
    } else error(m.error, m.type === "fatal");
  };
  worker.postMessage({ type: "boot" });
}

try {
  scene = viewport($("#canvas"));
  $("#fit").onclick = scene.fit;
  await Promise.all(
    ["mount", "example"].map(async (name) => {
      const response = await fetch("./" + name + ".mbt");
      if (!response.ok) throw Error("Failed to load " + name + ".mbt");
      samples[name] = await response.text();
    }),
  );
  editor.disabled = false;
  sample();
  $("#restart").onclick = boot;
  $("#restart").disabled = false;
  boot();
} catch (e) {
  error(e.message, true);
}
