import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { test } from "node:test";
import { gunzipSync } from "node:zlib";
import { createKernel } from "unkernel";
import { compile, install } from "./site/compiler.js";

const site = new URL("../../_build/unkernel/site/", import.meta.url);

test("edit and recompile a native CAD program in one Linux guest", async (t) => {
  const tar = gunzipSync(await readFile(new URL("guest.tar.gz", site)));
  const vm = await createKernel({ memoryMiB: 1024 });
  t.after(() => vm.stop());
  t.diagnostic(await install(vm, tar));

  const mount = await readFile(new URL("mount.mbt", site), "utf8");
  const sample = await readFile(new URL("example.mbt", site), "utf8");
  async function check(source, expected) {
    const { mesh, count, volume, total } = await compile(vm, source);
    t.diagnostic(`${volume} mm³, ${count} triangles in ${total} ms`);
    assert.ok(Math.abs(volume - expected) < 1e-5, `Expected ${expected}, got ${volume}`);
    assert.ok(count > 0);
    assert.equal(mesh.length, 84 + 50 * count);
    return mesh;
  }
  await check(mount, 24312.174772);
  const original = await check(sample, 24000 - Math.PI * 5 ** 2 * 10);
  const enlarged = await check(sample.replace("5.0, 14.0", "8.0, 14.0"), 24000 - Math.PI * 8 ** 2 * 10);
  assert.notDeepEqual(original, enlarged);
  await assert.rejects(
    compile(vm, sample.replace("make_cylinder", "make_cylinderr")),
    /E4015.*make_cylinderr/,
  );
  const slot = sample
    .replace("make_cylinder(5.0, 14.0)", "make_box(20.0, 12.0, 14.0)")
    .replace("30.0, 20.0", "20.0, 14.0");
  const cut = await check(slot, 24000 - 20 * 12 * 10);
  assert.equal(cut.length, 84 + 50 * 32);

  // A successful program that skips the export must not return the previous mesh.
  await assert.rejects(compile(vm, slot.replace("part.stl", "other.stl")), /part\.stl/);
});
