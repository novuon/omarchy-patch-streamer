import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { runInNewContext } from "node:vm";

const read = (file) => readFileSync(new URL("../" + file, import.meta.url), "utf8");
const manifest = JSON.parse(read("manifest.json"));
const model = {};
runInNewContext(read("Model.js").replace(/^\.pragma library\s*/, ""), model);

test("manifest entry exists and every window uses translated labels", () => {
  const translations = JSON.parse(read("i18n/en.json"));
  assert.equal(manifest.id, "patch.streamer");
  for (const file of [manifest.entryPoints.barWidget, "Arranger.qml"]) {
    const qml = read(file);
    assert.ok(!/strings\.tn?\([^"]/.test(qml), file + ": translation keys must be literal");
    for (const [, key] of qml.matchAll(/strings\.tn?\("([^"]+)"/g)) {
      assert.ok(Object.hasOwn(translations, key), file + ": missing translation: " + key);
    }
  }
});

test("the arranger only ever addresses windows by a checked address", () => {
  const qml = read("Arranger.qml");
  // Every Hyprland call builds its window selector from an address that
  // passed validAddress(); titles never reach a dispatch.
  assert.ok(/function validAddress\(a\) \{ return \/\^0x\[0-9a-fA-F\]\{1,16\}\$\/\.test/.test(qml));
  for (const line of qml.split("\n").filter((l) => l.includes("Hyprland.dispatch("))) {
    assert.ok(!/title/.test(line), "dispatch must not use a title: " + line.trim());
  }
});

test("the preview is drawn by the compositor, not by screenshots", () => {
  assert.ok(read("Panel.qml").includes("StreamView {"));
  assert.ok(!read("helper.py").includes("grim"));
});

test("tooltip content cannot be interpreted as HTML", () => {
  assert.equal(model.plainText('<img src="file:///tmp/test">&'),
    '&lt;img src="file:///tmp/test"&gt;&amp;');
});

test("the source menu offers STREAM once, the displays by name, and audio only", () => {
  const options = model.buildVideoOptions(
    [{ name: "STREAM" }, { name: "DP-1", width: 3840, height: 2160, description: "LG Electronics LG Ultra HD 0x000246B6" },
     { name: "HDMI-A-1", width: 1920, height: 1080, description: "<b>x</b>" }],
    "STREAM", "%1 · %2 (%3×%4)", "Audio only");
  assert.deepEqual(Array.from(options, (option) => option.value),
    ["output:STREAM", "output:DP-1", "output:HDMI-A-1", "none"]);
  assert.equal(options[1].label, "LG Electronics LG Ultra HD · DP-1 (3840×2160)");
  assert.ok(!/[<>]/.test(options[2].label));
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

test("Go Live needs the server URL and, for RTMP, the stream key", () => {
  assert.equal(model.missingSetting("rtmp", "", ""), "server");
  assert.equal(model.missingSetting("rtmp", "rtmps://de.pscp.tv:443/x", ""), "key");
  assert.equal(model.missingSetting("rtmp", "rtmps://de.pscp.tv:443/x", "k"), "");
  assert.equal(model.missingSetting("rtmp", "rtmp://host/live/streamkey", ""), "");
  assert.equal(model.missingSetting("srt", "srt://host:9000", ""), "");
  assert.equal(model.missingSetting("file", "", ""), "file");
});

test("the destination summary never shows credentials", () => {
  assert.equal(model.displayTarget("rtmp", "rtmps://de.pscp.tv:443/x"), "de.pscp.tv:443/x");
  assert.equal(model.displayTarget("rtmp", "rtmp://user:pw@host/live/secretkey?token=1"), "host/live");
  assert.equal(model.displayTarget("srt", "srt://host:9000?passphrase=secret"), "host:9000");
});

test("the stream key is trimmed and never written to settings", () => {
  const payload = model.buildStartPayload({ kind: "rtmp", target: " rtmps://a/x ", key: " k \n" });
  assert.equal(payload.key, "k");
  assert.equal(payload.target, "rtmps://a/x");
  const panel = read(manifest.entryPoints.barWidget);
  const save = panel.slice(panel.indexOf("function saveSettings"), panel.indexOf("function saveSecrets"));
  assert.ok(!/destKey|srtPassphrase|destPassword/.test(save));
});

test("translations exist for every destination kind", () => {
  const translations = JSON.parse(read("i18n/en.json"));
  for (const kind of ["rtmp", "srt", "icecast", "file"]) {
    for (const prefix of ["kind", "placeholder", "hint"]) {
      assert.ok(Object.hasOwn(translations, `${prefix}.${kind}`), `${prefix}.${kind}`);
    }
  }
});
