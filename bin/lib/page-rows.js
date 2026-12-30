#!/usr/bin/env node
// The rows each tab of a plugin's Settings page draws, which a page
// reference `page:<plugin id>/<tab>/<key>` can open, as the page's own
// judges place them: Settings its schema fields, `Keys`, its Keys section,
// while PluginLogic.bindRows gives the manifest a bind at its defaults, a
// declared key's or a pad's, its steps (SetupState.isStep), its stored key
// lists and its lists (Steps.rowsEntries), the tools a row can stand for
// while they are missing, and `Attention`, the group a problem stands in,
// while it has a step or such a tool; and Details those Steps.detailEntries
// draws, of PluginLogic.statusRows over the manifest with a value for each
// entry, since Details draws none that is not published. scripts/check-user-commands.py reads it, so a placement rule
// lives in those judges alone.
//
// Usage: node bin/lib/page-rows.js PLUGINS_DIR
// stdout: one JSON object, { "<plugin directory>": { "Settings": [keys],
// "Details": [keys] } }, for each directory of PLUGINS_DIR that holds a
// manifest.json. The manifest is read as written, not judged:
// check-manifests refuses a manifest that does not validate, and a
// reference into it is still judged by what it declares; its Keys section,
// which only the validated manifest's binds place, counts no bind.
// A refusal is one keyed line on stderr and exit 2:
//   page-rows: refused: arguments
//   page-rows: refused: unreadable path=<file> error=<cause>
"use strict";
const fs = require("fs");
const path = require("path");
const { load } = require("./qml-library.js");

const repo = path.join(__dirname, "..", "..");
const logic = load(path.join(repo, "shell", "Core", "PluginLogic.js"));
const setup = load(path.join(repo, "shell", "Commons", "SetupState.js"));
const steps = load(path.join(repo, "shell", "plugins", "vgs.settings", "Steps.js"), { "qs.Commons 1.0": { SetupState: setup } });

function refuse(line) {
    process.stderr.write("page-rows: refused: " + line + "\n");
    process.exit(2);
}

const isObject = value => value !== null && typeof value === "object" && !Array.isArray(value);

// Whether the page draws its Keys section at the manifest's defaults: the
// binds PluginLogic.bindRows gives it with no user configuration, as the
// page's row holds them.
function keysDrawn(raw, dir) {
    const judged = logic.validateManifest(raw, dir);
    return judged.ok && logic.bindRows({ plugins: [] }, judged.manifest, {}).length > 0;
}

function rows(file) {
    let raw;
    try { raw = JSON.parse(fs.readFileSync(file, "utf8")); }
    catch (error) { refuse("unreadable path=" + file + " error=" + (error.code || error.message.split("\n")[0])); }
    if (!isObject(raw)) return { Settings: [], Details: [] };
    const status = logic.statusRows({ status: isObject(raw.status) ? raw.status : {}, secrets: raw.secrets }, {});
    const tools = Array.isArray(raw.requirements) ? logic.normalRequirements(raw.requirements) : [];
    const toolKeys = setup.passiveTools(tools).map(row => setup.toolKey(row.name));
    const own = status.filter(entry => setup.isStep(entry) || entry.placement === "settings").concat(steps.rowsEntries(status, "Settings")).map(entry => entry.key);
    return {
        Settings: (isObject(raw.schema) ? Object.keys(raw.schema) : []).concat(keysDrawn(raw, path.dirname(file)) ? ["Keys"] : [],
            own, toolKeys, toolKeys.length > 0 || status.some(setup.isStep) ? [setup.ATTENTION_KEY] : []),
        Details: steps.detailEntries(status.map(entry => Object.assign({}, entry, { report: "reported" })), null).map(entry => entry.key)
    };
}

if (process.argv.length !== 3) refuse("arguments");
const base = process.argv[2];
let names;
try { names = fs.readdirSync(base); }
catch (error) { refuse("unreadable path=" + base + " error=" + (error.code || error.message)); }
const out = {};
for (const name of names.sort()) {
    const file = path.join(base, name, "manifest.json");
    if (fs.existsSync(file)) out[name] = rows(file);
}
process.stdout.write(JSON.stringify(out) + "\n");
