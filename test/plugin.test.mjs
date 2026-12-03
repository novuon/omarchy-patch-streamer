import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { runInNewContext } from "node:vm";

const read = (file) => readFileSync(new URL("../" + file, import.meta.url), "utf8");
const manifest = JSON.parse(read("manifest.json"));
const model = {};
runInNewContext(read("Model.js").replace(/^\.pragma library\s*/, ""), model);

test("manifest entry exists and the popup uses translated labels", () => {
  const panel = read(manifest.entryPoints.barWidget);
  const translations = JSON.parse(read("i18n/en.json"));
  assert.equal(manifest.id, "patch.streamer");
  for (const [, key] of panel.matchAll(/strings\.tn?\("([^"]+)"/g)) {
    assert.ok(Object.hasOwn(translations, key), "Missing translation: " + key);
  }
});

test("tooltip content cannot be interpreted as HTML", () => {
  assert.equal(model.plainText('<img src="file:///tmp/test">&'),
    '&lt;img src="file:///tmp/test"&gt;&amp;');
});

test("the source menu includes the virtual display once and keeps Patch surfaces", () => {
  const options = model.buildVideoOptions(
    [{ name: "STREAM" }, { name: "DP-1", width: 1920, height: 1080 }],
    "STREAM", "%1 (%2×%3)", "Performer", "Visualiser", "Audio only");
  assert.deepEqual(Array.from(options, (option) => option.value),
    ["output:STREAM", "output:DP-1", "performer", "visualiser", "none"]);
});

test("RTMP configuration sends the selected video and audio sources", () => {
  const payload = model.buildStartPayload({
    kind: "rtmp", target: "rtmp://127.0.0.1:1935/live", key: "fixture",
    source: "device:monitor", picture: "output:STREAM", preset: "1080p60",
  });
  assert.equal(payload.video_preset, "1080p60");
  assert.equal(payload.picture, "output:STREAM");
  assert.equal(payload.source, "device:monitor");
  assert.equal(payload.key, "fixture");
  assert.equal(payload.codec, "aac");
});
