#!/usr/bin/env node
"use strict";
const fs = require("fs");
const path = require("path");
const os = require("node:os");
const { load } = require("../bin/lib/qml-library.js");

const LOGIC = path.join(__dirname, "..", "shell", "plugins", "vgs.screensaver", "ScreensaverLogic.js");
const HELP = path.join(__dirname, "fixtures", "screensaver", "ttfx-help.txt");
let failures = 0;

function report(name, got, want) {
  const g = JSON.stringify(got);
  const w = JSON.stringify(want);
  if (g === w) {
    console.log("  ok    " + name);
    return;
  }
  failures += 1;
  console.log("  FAIL  " + name + "\n        got  " + g + "\n        want " + w);
}

function rowsOf(ctx, frame, previous) {
  return ctx.parseFrame(frame, previous).rows;
}

function suite(ctx, check) {
  const help = fs.readFileSync(HELP, "utf8");
  const choices = ctx.effectChoices(help);
  check("effects include random first", choices[0], { label: "Random", value: "random" });
  check("effects include beams", choices.some(c => c.value === "beams"), true);
  check("effects include thunderstorm", choices.some(c => c.value === "thunderstorm"), true);
  check("effects omit help", choices.some(c => c.value === "help"), false);

  const frame = "\u001b7\u001b[2A\u001b[38;2;255;0;0mR R\u001b[0m&\n<\u001b[48;2;0;0;255mB";
  check("frame parser escapes text, preserves spaces and resets SGR", rowsOf(ctx, frame), ["<font color=\"#ff0000\">R&nbsp;R</font>&amp;", "&lt;B"]);
  check("non-SGR CSI is ignored but trailing text stays", rowsOf(ctx, "\u001b[?25lA\u001b[2NB"), ["AB"]);
  check("run merging keeps one font tag for same colour", rowsOf(ctx, "\u001b[38;2;1;2;3mA\u001b[38;2;1;2;3mB"), ["<font color=\"#010203\">AB</font>"]);
  const first = ctx.parseFrame("\u001b[38;2;1;2;3m\nA");
  const second = ctx.parseFrame("\u001b[38;2;4;5;6m\nA", first);
  check("changed carried-in colour reparses unchanged raw row", [second.parsedRows, second.reusedRows, second.rows[1]], [2, 0, "<font color=\"#040506\">A</font>"]);
  const third = ctx.parseFrame("\u001b[38;2;4;5;6m\nA", second);
  check("same raw rows and colours reuse parsed rows", [third.parsedRows, third.reusedRows], [0, 2]);
  const many = Array.from({ length: 4100 }, (_, i) => `\u001b[38;2;${i};0;0mX`).join("");
  check("colour cache has a ceiling", ctx.parseFrame(many).cacheSize <= ctx.COLOR_CACHE_MAX, true);
  check("canvas size floors cells", ctx.canvasSize(2560, 1440, 15, 32), { columns: 170, rows: 45 });
  check("newest frame drops older rows", ctx.newestFrame(["old"], ["new"]), ["new"]);
  check("art problems keep the art in use", ctx.artResult("/old/art.txt", "/new/art.txt", "image"), { inUse: "/old/art.txt", problem: "image" });
  check("art success takes the next file", ctx.artResult("/old/art.txt", "/new/art.txt", ""), { inUse: "/new/art.txt", problem: "" });
  check("an image failure keeps the logo when there was no earlier art", ctx.artResult("", "/new/image.png", "image"), { inUse: "", problem: "image" });
  check("an unreadable file keeps the previous path", ctx.artResult("/old/art.txt", "/new/art.txt", "file"), { inUse: "/old/art.txt", problem: "file" });
  check("a picture failure gives a usable format and explains the fallback", ctx.artStatus("image"), {
    tone: "warning", text: "VGS could not use the picture",
    hint: "Choose another PNG or SVG under Picture or text. VGS keeps the previous art if it can still read it, or shows its logo."
  });
  check("a file failure gives a path check and explains the fallback", ctx.artStatus("file"), {
    tone: "warning", text: "VGS could not read the file",
    hint: "Check the path under Picture or text or choose another text file. VGS keeps the previous art if it can still read it, or shows its logo."
  });
  check("unknown art problems use the file guidance", ctx.artStatus("unknown"), ctx.artStatus("file"));
  check("the readable art has no warning", ctx.artStatus(""), null);
  check("missing programs keep their install guidance", [ctx.artStatus("magick").text, ctx.artStatus("awk").text],
    ["To show a picture, install ImageMagick", "To show a picture, install awk"]);
  check("binary text art is refused", ctx.textArtProblem("JPEG\0bytes"), "type");
  check("plain text art is accepted", ctx.textArtProblem("VGS\n"), "");
  check("conversion exits classify status keys", [
    ctx.conversionProblem(0, false),
    ctx.conversionProblem(1, false),
    ctx.conversionProblem(0, true)
  ], ["", "image", "slow"]);
  check("missing image tools classify status keys", [
    ctx.imageRequirementProblem(["magick"]),
    ctx.imageRequirementProblem(["awk"]),
    ctx.imageRequirementProblem([])
  ], ["magick", "awk", ""]);
  check("art conversion retry skips timed-out images", [
    ctx.retryArtAfterScan("/a/b.png", "image"),
    ctx.retryArtAfterScan("/a/b.png", "slow"),
    ctx.retryArtAfterScan("/a/b.txt", "image"),
    ctx.retryArtAfterScan("/a/b.png", "")
  ], [true, false, false, false]);
  check("ttfx readiness waits for the requirement", [ctx.ttfxReady(["ttfx"]), ctx.ttfxReady([])], [false, true]);
  check("random command uses random flag", ctx.command("/art", "random", 30, 80, 24, "#000000").slice(-1), ["--random-effect"]);
  check("named command passes the effect", ctx.command("/art", "beams", 30, 80, 24, "#000000").slice(-1), ["beams"]);
  check("colorshift overrides both default gradients with RGB theme ink", ctx.command("/art", "colorshift", 30, 80, 24, "#000000", "#ff5a36", "#ff9c86").slice(-7),
    ["colorshift", "--gradient-stops", "ff5a36", "ff9c86", "--final-gradient-stops", "ff5a36", "ff9c86"]);
  const exits = ctx.createExitState();
  check("quick exits fail after the limit", [
    ctx.effectExitAction(0, 100, exits),
    ctx.effectExitAction(1000, 1100, exits),
    ctx.effectExitAction(2000, 2100, exits)
  ], ["restart", "restart", "fail"]);
  const resetExits = ctx.createExitState();
  ctx.effectExitAction(0, 100, resetExits);
  ctx.effectExitAction(1000, 2500, resetExits);
  check("a long run resets quick exit counting", [
    ctx.effectExitAction(3000, 3100, resetExits),
    ctx.effectExitAction(4000, 4100, resetExits)
  ], ["restart", "restart"]);
}

function runCase(name, file) {
  console.log(name);
  suite(load(file), (row, got, want) => report(row, got, want));
}

runCase("screensaver logic", LOGIC);

const producer = load(path.join(__dirname, "..", "shell", "Core", "PluginLogic.js"));
const setup = load(path.join(__dirname, "..", "shell", "Commons", "SetupState.js"));
const pluginDir = path.dirname(LOGIC);
const manifest = producer.validateManifest(JSON.parse(fs.readFileSync(path.join(pluginDir, "manifest.json"), "utf8")), pluginDir).manifest;
const requirements = producer.requirementRows(manifest, ["ttfx"], {});
report("ttfx stays required by Screensaver and installs on request", requirements.filter(r => r.name === "ttfx").map(r => [r.optional, r.onRequest, r.packages]), [[false, true, { aur: "ttfx" }]]);
const running = { enabled: true, startState: "running" };
report("missing ttfx needs attention, with its install", setup.setupProblems([], requirements, running).map(row => [row.key, row.kind, row.buttons[0].commands]), [["tool:ttfx", "todo", ["ttfx"]]]);
report("Settings requests the missing ttfx install", producer.noticeRequest(manifest, ["ttfx"], {}, "requested", ["ttfx"]).commands, ["ttfx"]);
const installedRequirements = producer.requirementRows(manifest, [], {});
report("installed ttfx needs nothing", setup.setupProblems([], installedRequirements, running), []);

const controls = [
  ["colorshift theme colors reach both phases", 'args.push("--gradient-stops", stops[0], stops[1], "--final-gradient-stops", stops[0], stops[1]);', 'args.push("--gradient-stops", stops[0], stops[1]);'],
  ["SGR reset is handled", "if (code === 0 || code === 39) {\n            color = \"\";\n        }", "if (false) {\n            color = \"\";\n        }"],
  ["help is not an effect", "if (value === \"help\" || seen[value]) continue;", "if (seen[value]) continue;"],
  ["only newest frame is kept", "function newestFrame(previous, next) {\n    return next;\n}", "function newestFrame(previous, next) {\n    return (previous || []).concat(next);\n}"],
  ["HTML spaces preserve columns", "out += \"&nbsp;\";", "out += ch;"],
  ["entity escaping handles ampersand", "out += \"&amp;\";", "out += ch;"],
  ["same raw row with changed carried colour reparses", "state.rawRows[i] === raw && state.colorsIn[i] === color", "state.rawRows[i] === raw"],
  ["same colour run is merged", "if (next !== KEEP_COLOR && next !== current) {", "if (next !== KEEP_COLOR) {"],
  ["colour cache is bounded", "if (state.cacheSize > COLOR_CACHE_MAX) {", "if (false) {"],
  ["art problems keep the art in use", "return { inUse: problem === \"\" ? next : inUse, problem: problem };", "return { inUse: next, problem: problem };"],
  ["binary text art is refused", "return String(text).indexOf(\"\\u0000\") === -1 ? \"\" : \"type\";", "return \"\";"],
  ["conversion timeout is slow", "if (timedOut) return \"slow\";", "if (false) return \"slow\";"],
  ["missing magick is reported", "if (values.indexOf(\"magick\") !== -1) return \"magick\";", "if (false) return \"magick\";"],
  ["timed-out image conversion is not retried on rescan", "return isArtImage(art) && problem !== \"\" && problem !== \"slow\";", "return isArtImage(art) && problem !== \"\";"],
  ["missing ttfx prevents the help process", "return (missing || []).indexOf(\"ttfx\") === -1;", "return true;"],
  ["quick exits stop respawn", "if (state.quickExits >= QUICK_EXIT_LIMIT) {", "if (false) {"],
];

for (const [name, needle, replacement] of controls) {
  const scratchRoot = os.tmpdir();
  fs.mkdirSync(scratchRoot, { recursive: true });
  const dir = fs.mkdtempSync(path.join(scratchRoot, "vgs-screensaver-logic-"));
  try {
    const copy = path.join(dir, "ScreensaverLogic.js");
    const text = fs.readFileSync(LOGIC, "utf8");
    const count = text.split(needle).length - 1;
    if (count !== 1) {
      failures += 1;
      console.log("  FAIL  control " + name + " matched " + count + " times");
      continue;
    }
    fs.writeFileSync(copy, text.replace(needle, replacement));
    let tripped = false;
    const savedFailures = failures;
    suite(load(copy), (row, got, want) => { if (JSON.stringify(got) !== JSON.stringify(want)) tripped = true; });
    failures = savedFailures;
    if (tripped) console.log("  ok    control " + name + " turns the suite red");
    else {
      failures += 1;
      console.log("  FAIL  control " + name + " did not turn the suite red");
    }
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
}

if (failures) {
  console.log("FAIL screensaver logic failures=" + failures);
  process.exit(1);
}
console.log("PASS screensaver logic");
