// The worker and the Node smoke test run exactly the same guest commands.
async function shell(vm, command, options) {
  const { exitCode, signal, stdout, stderr } = await vm.exec("sh", ["-ec", command], options);
  if (exitCode !== 0 || signal) {
    const message = options?.encoding === "buffer" ? new TextDecoder().decode(stderr) : stderr || stdout;
    throw new Error(message || `Guest command failed (exit ${exitCode}, signal ${signal})`);
  }
  return stdout;
}

export async function install(vm, tar) {
  await shell(vm, "cd / && tar -xf -", { input: tar });
  return shell(vm, "/work/moon/bin/moonc -v; /work/moon/bin/internal/tcc -v; ls /lib/libTKernel.so.*");
}

const stages = [
  ["Compiling MoonBit", "sh -e compile.sh"],
  ["Generating C", "sh -e link.sh"],
  [
    "Running TinyCC and OCCT",
    "LD_LIBRARY_PATH=/work/lib moon/bin/internal/tcc -DMOONBIT_NATIVE_NO_SYS_HEADER -Bmoon/lib -Imoon/include -Llib -lcad -lm -run _build/native/release/build/demo/demo.c",
  ],
];

export async function compile(vm, source, onStage = () => {}) {
  const start = performance.now();
  // Pass user code on stdin. Remove old outputs so failed runs never reuse an STL.
  await shell(
    vm,
    "cd /work; rm -f part.stl _build/native/release/build/demo/demo.*; cat >src/demo/main.mbt",
    { input: source },
  );
  const times = [];
  let stdout;
  for (const [name, command] of stages) {
    onStage(name);
    const before = performance.now();
    stdout = await shell(
      vm,
      "cd /work; export MOON_HOME=/work/moon PATH=/work/moon/bin:$PATH; " + command,
    );
    times.push(Math.round(performance.now() - before));
  }

  const volume = Number(stdout.match(/^volume=(.+)$/m)?.[1]);
  if (/^error=/m.test(stdout) || !/^valid=true$/m.test(stdout) || !Number.isFinite(volume)) {
    throw new Error(stdout || "Expected valid=true and volume=<number> on stdout");
  }
  const mesh = await shell(vm, "cat /work/part.stl", { encoding: "buffer" });
  const count = mesh.length >= 84 && new DataView(mesh.buffer, mesh.byteOffset).getUint32(80, true);
  if (!count || count * 50 + 84 !== mesh.length) throw new Error("Invalid binary STL");
  return { mesh, count, volume, stdout, times, total: Math.round(performance.now() - start) };
}
