import { checkSupport, createKernel } from "./uk/web.mjs";
import { compile, install } from "./compiler.js";

let vm;
const stage = (name) => postMessage({ type: "stage", name });

async function boot() {
  const support = await checkSupport();
  if (!support.ok) throw new Error(support.problems.join(" / "));
  stage("Booting Linux");
  const start = performance.now();
  vm = await createKernel({ memoryMiB: 1024 });
  vm.exited.then(({ kind }) => postMessage({ type: "fatal", error: "Linux exited · " + kind }));
  const { stdout } = await vm.exec("uname", ["-srm"]);
  postMessage({ type: "boot", linux: stdout.trim(), ms: Math.round(performance.now() - start) });

  stage("Loading the ARM64 toolchain");
  const before = performance.now();
  const response = await fetch("./guest.tar.gz");
  if (!response.ok) throw new Error("Cannot load guest.tar.gz (HTTP " + response.status + ")");
  const stream = response.body.pipeThrough(new DecompressionStream("gzip"));
  const tar = new Uint8Array(await new Response(stream).arrayBuffer());
  const version = await install(vm, tar);
  postMessage({ type: "ready", version: version.trim(), ms: Math.round(performance.now() - before) });
}

self.onmessage = async ({ data }) => {
  try {
    if (data.type === "boot") return await boot();
    const result = await compile(vm, data.source, stage);
    postMessage({ type: "result", ...result }, [result.mesh.buffer]);
  } catch (error) {
    postMessage({ type: data.type === "boot" ? "fatal" : "error", error: error.message });
  }
};
