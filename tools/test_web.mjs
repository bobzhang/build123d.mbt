// Run after web/build.sh or web/build.sh --ui-only. No browser or npm install needed.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { History, parameters, presets, normalize } from "../web/model.mjs";
import createPart from "../_build/site/part.mjs";

test("numeric input respects range and step", () => {
  const fillet = parameters.find(p => p.key === "fillet");
  assert.equal(normalize(-1, fillet), 0);
  assert.equal(normalize(1.62, fillet), 1.5);
  assert.equal(normalize(1.63, fillet), 1.75);
  assert.equal(normalize(8, fillet), 6);
});

test("undo and redo skip unchanged values and discard abandoned edits", () => {
  const edits = new History();
  edits.commit(presets[1]);
  edits.commit(structuredClone(presets[1]));
  edits.undo();
  assert.equal(edits.current, presets[0]);
  edits.redo();
  assert.equal(edits.current, presets[1]);
  edits.undo();
  edits.commit(presets[2]);
  edits.redo();
  assert.equal(edits.current, presets[2]);
});

test("the browser kernel builds every preset, recovers from errors and exports both formats", () => {
  const wasm = new WebAssembly.Module(readFileSync(new URL("../_build/site/part.wasm", import.meta.url)));
  let stats, error, path;
  return createPart({
    // The web target expects a URL. Instantiate its local binary directly in Node.
    instantiateWasm(imports, done) { done(new WebAssembly.Instance(wasm, imports), wasm); },
    onMesh(vertices, triangles, lines, measurements) {
      assert.ok(vertices.length && triangles.length && lines.length);
      assert.equal(triangles.length, measurements[8] * 3);
      stats = measurements;
    },
    onError(message) { error = message; },
    onExport(name) { path = name; },
    print() {},
  }).then(part => {
    for (const { name, values } of presets) {
      stats = undefined;
      assert.equal(values.length, parameters.length);
      values.forEach((value, i) => assert.equal(normalize(value, parameters[i]), value));
      part._web_rebuild(...values);
      assert.equal(error, undefined, name);
      assert.equal(stats[9], 1, name);
      const [x, y, z, , , r, h] = values;
      assert.deepEqual(Array.from(stats.slice(5, 8)), [x, y, z + (r ? h : 0)], name);
    }
    part._web_rebuild(60, 40, 2, 5, 5, 8, 10);
    assert.match(error, /fillet/);
    error = undefined;
    part._web_rebuild(...presets[0].values);
    assert.equal(error, undefined);
    assert.equal(stats[9], 1);
    part._web_export(0);
    assert.equal(path, "/part.step");
    assert.match(part.FS.readFile(path, { encoding: "utf8" }), /MANIFOLD_SOLID_BREP/);
    part._web_export(1);
    assert.equal(path, "/part.stl");
    const stl = Buffer.from(part.FS.readFile(path));
    assert.ok(stl.length > 84);
    assert.equal(stl.length, 84 + stl.readUInt32LE(80) * 50);
  });
});
