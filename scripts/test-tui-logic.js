#!/usr/bin/env node
// Table-driven checks for the floating TUI decisions in
// shell/Core/PluginLogic.js: the manifest's `tui` key and its normalized
// shape, the core's own TUI table, the arguments a plugin's script takes,
// the launch of a plugin's own script, of a listed TUI by key and of the
// core's own TUI with arguments, a manager row's listed screens and the
// manager's open of one, the core answer for a TUI shown on screen,
// the busy key and the launcher state among the refusals, the ssh
// request's name and host and its `done`, the listed rows,
// the log lines of a launcher's, a probe's and a reap's end, the exit records
// and the runs, state and `done` answers they make, and a run's window. The
// file loads under node through bin/lib/qml-library.js,
// as the shell loads it. The controls at the end edit a copy of the judge,
// one rule at a time, and the suite must fail on every copy. TuiRunner.qml's
// focus runs here too, on the windows of Hyprland's reply, and so does its
// one judge of a plugin's own script request with the notice's resume. Exit 1
// when a row or a control fails.
"use strict";
const fs = require("fs");
const os = require("os");
const path = require("path");
const vm = require("vm");
const { spawnSync } = require("child_process");
const { load } = require("../bin/lib/qml-library.js");

const CORE = path.join(__dirname, "..", "shell", "Core");
const BIN = path.join(__dirname, "..", "bin");
const LOGIC = path.join(CORE, "PluginLogic.js");
const CONFIG = path.join(CORE, "ConfigLogic.js");
const ARGUMENTS = path.join(__dirname, "..", "shell", "Commons", "TuiArguments.js");
const IMPORTS = [
    [path.join(__dirname, "..", "shell", "Ui", "icons", "Lucide.js"), path.join("shell", "Ui", "icons", "Lucide.js")],
    [path.join(__dirname, "..", "shell", "Ui", "icons", "Own.js"), path.join("shell", "Ui", "icons", "Own.js")],
    [path.join(CORE, "PackageManagers.js"), path.join("shell", "Core", "PackageManagers.js")],
    [path.join(CORE, "PackageReview.js"), path.join("shell", "Core", "PackageReview.js")],
    [path.join(CORE, "HyprlandLayer.js"), path.join("shell", "Core", "HyprlandLayer.js")],
    [path.join(CORE, "MonitorLogic.js"), path.join("shell", "Core", "MonitorLogic.js")],
    [path.join(CORE, "Pads.js"), path.join("shell", "Core", "Pads.js")],
    [path.join(__dirname, "..", "shell", "Commons", "SettingValues.js"), path.join("shell", "Commons", "SettingValues.js")],
    [path.join(__dirname, "..", "shell", "Commons", "PageReference.js"), path.join("shell", "Commons", "PageReference.js")],
];

let failures = 0;
function report(name, got, want) {
    const g = JSON.stringify(got), w = JSON.stringify(want);
    if (g === w) { console.log("  ok    " + name); return; }
    failures += 1;
    console.log("  FAIL  " + name + "\n        got  " + g + "\n        want " + w);
}

const hello = { script: "tui/hello.sh", title: "Hello" };
const listed = { script: "tui/update.sh", title: "Update", size: "wide", presentation: "plain", entry: { label: "Update the system", icon: "terminal", group: "System" } };
function manifestWith(tui, capabilities) {
    const raw = { schemaVersion: 1, id: "acme.tui", name: "T", version: "1", author: "a", description: "d", kinds: ["service"], entryPoints: { service: "S.qml" }, capabilities: capabilities === undefined ? ["tui"] : capabilities };
    if (tui !== undefined) raw.tui = tui;
    return raw;
}

// Every row against one loaded judge, `ctx`, each result handed to `check`.
function suite(ctx, check) {
    // The manifest's `tui` key: [name, tui value, capabilities or undefined
    // for ["tui"], null for accepted or the start of the refusal].
    const keyRows = [
        ["one script with a title", { hello: hello }, undefined, null],
        ["a script with fixed arguments", { hello: Object.assign({ args: ["voice", "--quiet"] }, hello) }, undefined, null],
        ["fixed arguments that are an empty list", { hello: Object.assign({ args: [] }, hello) }, undefined, "tui.hello.args must be a non-empty list of at most 16 printable arguments"],
        ["fixed arguments that are a string", { hello: Object.assign({ args: "voice" }, hello) }, undefined, "tui.hello.args must be a non-empty list"],
        ["a fixed argument on two lines", { hello: Object.assign({ args: ["a\nb"] }, hello) }, undefined, "tui.hello.args must be a non-empty list"],
        ["more fixed arguments than a run takes", { hello: Object.assign({ args: Array.from({ length: 17 }, (_, i) => "a" + i) }, hello) }, undefined, "tui.hello.args must be a non-empty list"],
        ["a listed script with every key", { update: listed }, undefined, null],
        ["a script in a subdirectory of tui/", { hello: { script: "tui/sub/run_1.sh", title: "Hello" } }, undefined, null],
        ["a title of 60 characters", { hello: { script: "tui/hello.sh", title: "t".repeat(60) } }, undefined, null],
        ["no tui key with capability tui", undefined, undefined, null],
        ["tui that is a list", [hello], undefined, "tui must be an object of script names to scripts"],
        ["tui with no script", {}, undefined, "tui must declare at least one script"],
        ["tui without capability tui", { hello: hello }, [], "tui needs capability tui"],
        ["a name with an upper case letter", { Hello: hello }, undefined, "tui name \"Hello\" must be lower case letters, digits and dashes"],
        ["a name with a slash", { "a/b": hello }, undefined, "tui name \"a/b\" must be lower case letters"],
        ["a script entry that is a string", { hello: "tui/hello.sh" }, undefined, "tui.hello must be an object"],
        ["a script entry with an unknown key", { hello: Object.assign({ command: "sh -c x" }, hello) }, undefined, "tui.hello has unknown key \"command\""],
        ["a script that is an absolute path", { hello: { script: "/bin/sh", title: "Hello" } }, undefined, "tui.hello.script must be a relative path under tui/ inside the plugin, got \"/bin/sh\""],
        ["a script outside tui/", { hello: { script: "hello.sh", title: "Hello" } }, undefined, "tui.hello.script must be a relative path under tui/"],
        ["a script that climbs out of tui/", { hello: { script: "tui/../manifest.json", title: "Hello" } }, undefined, "tui.hello.script must be a relative path under tui/"],
        ["a script with a dot segment", { hello: { script: "tui/./hello.sh", title: "Hello" } }, undefined, "tui.hello.script must be a relative path under tui/"],
        ["a hidden script", { hello: { script: "tui/.hello.sh", title: "Hello" } }, undefined, "tui.hello.script must be a relative path under tui/"],
        ["the tui directory itself", { hello: { script: "tui/", title: "Hello" } }, undefined, "tui.hello.script must be a relative path under tui/"],
        ["a script with an empty segment", { hello: { script: "tui//hello.sh", title: "Hello" } }, undefined, "tui.hello.script must be a relative path under tui/"],
        ["a script with a space", { hello: { script: "tui/hel lo.sh", title: "Hello" } }, undefined, "tui.hello.script must be a relative path under tui/"],
        ["a script that is not a string", { hello: { script: ["tui/hello.sh"], title: "Hello" } }, undefined, "tui.hello.script must be a relative path under tui/"],
        ["a script without a title", { hello: { script: "tui/hello.sh" } }, undefined, "tui.hello.title must be one printable line of 1 to 60 characters"],
        ["a blank title", { hello: { script: "tui/hello.sh", title: "  " } }, undefined, "tui.hello.title must be one printable line"],
        ["a title of 61 characters", { hello: { script: "tui/hello.sh", title: "t".repeat(61) } }, undefined, "tui.hello.title must be one printable line"],
        ["a title with a newline", { hello: { script: "tui/hello.sh", title: "a\nb" } }, undefined, "tui.hello.title must be one printable line"],
        ["a title with a C1 control character", { hello: { script: "tui/hello.sh", title: "a\u009bb" } }, undefined, "tui.hello.title must be one printable line"],
        ["a size no window class has", { hello: Object.assign({ size: "huge" }, hello) }, undefined, "tui.hello.size must be one of default, wide, tall, got \"huge\""],
        ["a size naming a prototype member", { hello: Object.assign({ size: "toString" }, hello) }, undefined, "tui.hello.size must be one of"],
        ["an unknown presentation", { hello: Object.assign({ presentation: "loud" }, hello) }, undefined, "tui.hello.presentation must be one of full, plain, got \"loud\""],
        ["an entry that is a string", { hello: Object.assign({ entry: "Hello" }, hello) }, undefined, "tui.hello.entry must be an object"],
        ["an entry with an unknown key", { hello: Object.assign({ entry: Object.assign({ action: "x" }, listed.entry) }, hello) }, undefined, "tui.hello.entry has unknown key \"action\""],
        ["an entry without a label", { hello: Object.assign({ entry: { icon: "terminal", group: "System" } }, hello) }, undefined, "tui.hello.entry.label must be one printable line of 1 to 60 characters"],
        ["an entry label of 61 characters", { hello: Object.assign({ entry: { label: "l".repeat(61), icon: "terminal", group: "System" } }, hello) }, undefined, "tui.hello.entry.label must be one printable line"],
        ["an entry icon outside the shipped set", { hello: Object.assign({ entry: { label: "L", icon: "no-such-icon", group: "System" } }, hello) }, undefined, "tui.hello.entry.icon must name an icon of the shipped set, shell/Ui/icons/Lucide.js, got \"no-such-icon\""],
        ["an entry without an icon", { hello: Object.assign({ entry: { label: "L", group: "System" } }, hello) }, undefined, "tui.hello.entry.icon must name an icon of the shipped set"],
        ["an entry without a group", { hello: Object.assign({ entry: { label: "L", icon: "terminal" } }, hello) }, undefined, "tui.hello.entry.group must be one printable line of 1 to 60 characters"],
        ["an entry marked as a settings screen", { hello: Object.assign({ entry: Object.assign({ settings: true }, listed.entry) }, hello) }, undefined, null],
        ["an entry settings that is no boolean", { hello: Object.assign({ entry: Object.assign({ settings: "yes" }, listed.entry) }, hello) }, undefined, "tui.hello.entry.settings must be a boolean when present"],
        ["an entry group with a tab", { hello: Object.assign({ entry: { label: "L", icon: "terminal", group: "a\tb" } }, hello) }, undefined, "tui.hello.entry.group must be one printable line"],
    ];
    for (const [name, tui, capabilities, want] of keyRows) {
        const r = ctx.validateManifest(manifestWith(tui, capabilities), "/p");
        check("validateManifest tui: " + name, r.ok ? null : r.error.slice(0, want === null ? 0 : want.length), want);
    }

    // A script's `requires` against a manifest that declares acme-sync and
    // the optional acme-other: [name, requires, null for accepted or the
    // start of the refusal].
    const requiresRows = [
        ["requires one declared command", ["acme-sync"], null],
        ["requires a declared optional command", ["acme-sync", "acme-other"], null],
        ["requires an undeclared command", ["acme-sync", "gum"], "tui.hello.requires.1 must name a requirement of the manifest's requirements, got \"gum\""],
        ["requires a command twice", ["acme-sync", "acme-sync"], "tui.hello.requires.1 repeats \"acme-sync\""],
        ["requires nothing", [], null],
        ["requires that is a string", "acme-sync", "tui.hello.requires must be a list of the manifest's requirements"],
    ];
    for (const [name, requires, want] of requiresRows) {
        const raw = manifestWith({ hello: Object.assign({ requires: requires }, hello) });
        raw.requirements = [{ command: "acme-sync", purpose: "Syncs" }, { command: "acme-other", optional: true, purpose: "Others" }];
        const r = ctx.validateManifest(raw, "/p");
        check("validateManifest tui: " + name, r.ok ? null : r.error.slice(0, want === null ? 0 : want.length), want);
    }

    // The size classes are the Hyprland layer's window table's.
    check("TUI_SIZES are the layer's size classes", ctx.TUI_SIZES, ["default", "wide", "tall"]);

    // The normalized manifest.
    const plain = ctx.validateManifest(manifestWith(undefined), "/p").manifest;
    check("a manifest without tui carries an empty tui", plain.tui, {});
    const normal = ctx.validateManifest(manifestWith({ hello: hello, update: listed }), "/p").manifest;
    check("an absent size, presentation, entry and requires are normalized", normal.tui.hello, { script: "tui/hello.sh", title: "Hello", size: "default", presentation: "full", entry: null, requires: null, args: [] });
    check("a declared size, presentation and entry are kept", normal.tui.update, Object.assign({}, listed, { requires: null, args: [] }));
    const requiring = manifestWith({ hello: Object.assign({ requires: ["acme-sync"] }, hello) });
    requiring.requirements = [{ command: "acme-sync", purpose: "Syncs" }];
    check("a declared requires is kept", ctx.validateManifest(requiring, "/p").manifest.tui.hello.requires, ["acme-sync"]);
    const needless = manifestWith({ hello: Object.assign({ requires: [] }, hello) });
    needless.requirements = [{ command: "acme-sync", purpose: "Syncs" }];
    check("an empty requires is kept, not read as absent", ctx.validateManifest(needless, "/p").manifest.tui.hello.requires, []);
    check("the normalized entry does not alias the raw manifest", (() => { const raw = manifestWith({ update: JSON.parse(JSON.stringify(listed)) }); const m = ctx.validateManifest(raw, "/p").manifest; m.tui.update.entry.label = "x"; return raw.tui.update.entry.label; })(), "Update the system");

    // tuiArgsValid: [name, args, accepted].
    const argRows = [
        ["absent arguments", undefined, true],
        ["no arguments", [], true],
        ["sixteen arguments", Array(16).fill("a"), true],
        ["seventeen arguments", Array(17).fill("a"), false],
        ["an argument of 256 characters", ["a".repeat(256)], true],
        ["an argument of 257 characters", ["a".repeat(257)], false],
        ["an empty argument", ["a", ""], false],
        ["an argument with a newline", ["a\nb"], false],
        ["an argument with a C1 control character", ["a\u0085b"], false],
        ["shell syntax is an argument like any other", ["$(touch x); rm -rf ~", "a b"], true],
        ["a number", [3], false],
        ["an object with a length", [{ length: 1 }], false],
        ["null", null, false],
        ["a string instead of a list", "abc", false],
    ];
    for (const [name, args, want] of argRows) check("tuiArgsValid: " + name, ctx.tuiArgsValid(args), want);

    // tuiRun: [name, enabled, launcher state, busy keys, script name, args,
    // argv, or the answer and the action it asks for].
    const record = ["--record", "acme.tui/hello", "--run", "7-1"];
    const argvHello = ["launch", "--title", "Hello", "--size", "default", "--presentation", "full", "--plugin", "acme.tui", "--dir", "/run/src/r1"].concat(record, ["--", "tui/hello.sh"]);
    const runRows = [
        ["a declared script with arguments", true, "present", [], "hello", ["a b", "$(x)"], argvHello.concat(["a b", "$(x)"])],
        ["a declared script without arguments", true, "present", [], "update", undefined, ["launch", "--title", "Update", "--size", "wide", "--presentation", "plain", "--plugin", "acme.tui", "--dir", "/run/src/r1", "--record", "acme.tui/update", "--run", "7-1", "--", "tui/update.sh"]],
        ["a launcher no probe has answered yet starts the launch", true, "unknown", [], "hello", [], argvHello],
        ["another key's live run starts the launch", true, "present", ["acme.tui/update", "acme.other/hello"], "hello", [], argvHello],
        ["a name the manifest does not declare", true, "present", [], "other", [], ["refused: tui=other reason=undeclared", "none"]],
        ["a name that is a prototype member", true, "present", [], "constructor", [], ["refused: tui=constructor reason=undeclared", "none"]],
        ["a name that is not a string", true, "present", [], 3, [], ["refused: tui=3 reason=undeclared", "none"]],
        ["a name with a space is quoted", true, "present", [], "a b", [], ["refused: tui=\"a b\" reason=undeclared", "none"]],
        ["a disabled plugin", false, "present", [], "hello", [], ["refused: tui=hello reason=disabled", "none"]],
        ["arguments the judge refuses", true, "present", [], "hello", ["a\nb"], ["refused: tui=hello reason=args", "none"]],
        ["a busy key refuses and asks for its window", true, "present", ["acme.tui/hello"], "hello", [], ["refused: tui=hello reason=busy", "focus"]],
        ["a missing launcher refuses and asks for a probe", true, "missing", [], "hello", [], ["refused: tui=hello reason=launcher-missing", "probe"]],
        ["a busy key is refused before a missing launcher", true, "missing", ["acme.tui/hello"], "hello", [], ["refused: tui=hello reason=busy", "focus"]],
        ["an undeclared name is refused before a busy key", true, "present", ["acme.tui/other"], "other", [], ["refused: tui=other reason=undeclared", "none"]],
        ["an undeclared name is refused before a missing launcher", true, "missing", [], "other", [], ["refused: tui=other reason=undeclared", "none"]],
        ["a disabled plugin is refused before a busy key", false, "present", ["acme.tui/hello"], "hello", [], ["refused: tui=hello reason=disabled", "none"]],
        ["a disabled plugin is refused before a missing launcher", false, "missing", [], "hello", [], ["refused: tui=hello reason=disabled", "none"]],
        ["refused arguments come before a busy key", true, "present", ["acme.tui/hello"], "hello", ["a\nb"], ["refused: tui=hello reason=args", "none"]],
        ["refused arguments come before a missing launcher", true, "missing", [], "hello", ["a\nb"], ["refused: tui=hello reason=args", "none"]],
    ];
    const running = Object.assign({ __revision: "r1" }, normal);
    const runner = (launcher, busy) => ({ launcher: launcher, busy: busy, run: "7-1" });
    const service = { id: "acme.updates", kind: "service", active: true, manifest: { capabilities: ["autoUpdate"], capabilityKinds: {} } };
    for (const [name, caller, enabled, source, busy, refusal] of [
        ["the bundled service", service, true, "bundled", [], ""],
        ["another plugin without the capability", { ...service, id: "acme.other", manifest: { capabilities: ["tui"], capabilityKinds: {} } }, true, "bundled", [], "owner"],
        ["an installed replacement", service, true, "installed", [], "owner"],
        ["a disabled service", service, false, "bundled", [], "owner"],
        ["a released service", { ...service, active: false }, true, "bundled", [], "owner"],
        ["a window", { ...service, kind: "window" }, true, "bundled", [], "owner"],
        ["a live run", service, true, "bundled", ["core/auto-update"], "busy"]
    ]) {
        const launch = ctx.tuiAutoUpdate(caller, enabled, source, runner("missing", busy));
        check("Auto update: " + name, launch, refusal
            ? { ok: false, answer: "refused: tui=auto-update reason=" + refusal, action: "none", key: null }
            : { ok: true, key: "core/auto-update", run: "7-1", argv: ["auto-update", "--run", "7-1"] });
    }
    for (const [wanted, verb] of [[true, "auto-on"], [false, "auto-off"]]) {
        const launch = ctx.tuiAutoAccess("/core/bin", runner("present", []), wanted);
        check("fixed access choice " + verb, launch, { ok: true, key: "core/auto-access", run: "7-1",
            argv: ["launch", "--title", "Auto update", "--size", "default", "--presentation", "full",
                "--record", "core/auto-access", "--run", "7-1", "--", "/core/bin/vgshell", "sudo", verb] });
        check("both choices share the same lock " + verb,
            ctx.tuiAutoAccess("/core/bin", runner("present", ["core/auto-access"]), wanted).ok, false);
    }
    check("a verb cannot substitute for a boolean", ctx.tuiAutoAccess("/core/bin", runner("present", []), "grant").ok, false);
    check("a missing terminal refuses the access request", ctx.tuiAutoAccess("/core/bin", runner("missing", []), true).ok, false);
    check("the public launcher cannot open the access key",
        ctx.tuiOpen({}, [], "/run/src", "/core/bin", runner("present", []), ctx.CORE_TUIS, {}, "core/auto-access").ok, false);
    const off = "vpn-kill-switch-off";
    check("the public launcher cannot open the kill switch terminal",
        ctx.tuiOpen({}, [], "/run/src", "/core/bin", runner("present", []), ctx.CORE_TUIS, {}, "core/" + off).ok, false);
    check("the kill switch terminal takes no extra arguments",
        ctx.tuiCore(ctx.CORE_TUIS, "/core/bin", runner("present", []), off, ["extra"]).ok, false);
    check("the kill switch terminal cannot have a separate plugin key",
        ctx.tuiCore(ctx.CORE_TUIS, "/core/bin", runner("present", []), off, [], "vgs.vpn").ok, false);
    for (const [name, enabled, launcher, busy, script, args, want] of runRows) {
        const r = ctx.tuiRun(running, enabled, "/run/src", runner(launcher, busy), script, args);
        check("tuiRun: " + name, r.ok ? r.argv : [r.answer, r.action], want);
    }
    // A script's fixed arguments come before a run's own, and both count
    // toward one run's ceiling.
    const fixed = Object.assign({ __revision: "r1" }, ctx.validateManifest(manifestWith({ hello: Object.assign({ args: ["voice"] }, hello) }), "/p").manifest);
    const fixedArgv = argvHello.slice(0, -1).concat(["tui/hello.sh", "voice"]);
    for (const [name, args, want] of [
        ["fixed arguments alone", [], fixedArgv],
        ["fixed arguments before a run's own", ["openai"], fixedArgv.concat(["openai"])],
        ["fixed and run arguments past the ceiling", Array.from({ length: 16 }, (_, i) => "a" + i), ["refused: tui=hello reason=args", "none"]]
    ]) {
        const r = ctx.tuiRun(fixed, true, "/run/src", runner("present", []), "hello", args);
        check("tuiRun: " + name, r.ok ? r.argv : [r.answer, r.action], want);
    }
    check("tuiRun keys a launch by plugin and name", ctx.tuiRun(running, true, "/run/src", runner("present", []), "hello", []).key, "acme.tui/hello");
    check("tuiRun hands the launch the runner's run id", ctx.tuiRun(running, true, "/run/src", runner("present", []), "hello", []).run, "7-1");
    check("tuiRun names the busy key it asks to focus", ctx.tuiRun(running, true, "/run/src", runner("present", ["acme.tui/hello"]), "hello", []).key, "acme.tui/hello");
    check("tuiRun throws on a launcher state no rule covers", (() => { try { ctx.tuiRun(running, true, "/run/src", runner("gone", []), "hello", []); return "answered"; } catch (e) { return e.message; } })(), "tui: launcher state \"gone\" is not one of unknown, present, missing");

    // tuiOpen and tuiEntries over two plugins, one disabled, and a core table.
    const other = Object.assign({ __revision: "r2" }, ctx.validateManifest(Object.assign(manifestWith({ fix: { script: "tui/fix.sh", title: "Fix", entry: { label: "Fix it", icon: "wrench", group: "Tools" } } }), { id: "acme.other" }), "/q").manifest);
    const manifests = { "acme.tui": running, "acme.other": other };
    const core = {
        doctor: { argv: ["vgshell", "doctor"], title: "Doctor", size: "tall", presentation: "full", entry: { label: "Check the system", icon: "stethoscope", group: "System" } },
        quiet: { argv: ["true"], title: "Quiet", size: "default", presentation: "plain", entry: null },
    };
    const doctorArgv = ["launch", "--title", "Doctor", "--size", "tall", "--presentation", "full", "--record", "core/doctor", "--run", "7-1", "--", "/core/bin/vgshell", "doctor"];
    // tuiOpen: [name, enabled ids, launcher state, busy keys, key, argv, or
    // the answer and the action it asks for].
    const openRows = [
        ["a listed plugin script opens with no arguments", ["acme.tui"], "present", [], "acme.tui/update", ["launch", "--title", "Update", "--size", "wide", "--presentation", "plain", "--plugin", "acme.tui", "--dir", "/run/src/r1", "--record", "acme.tui/update", "--run", "7-1", "--", "tui/update.sh"]],
        ["a core TUI opens its command with no plugin", [], "present", [], "core/doctor", doctorArgv],
        ["a declared script without an entry is not listed", ["acme.tui"], "present", [], "acme.tui/hello", ["refused: tui=acme.tui/hello reason=undeclared", "none"]],
        ["a disabled plugin's listed script", ["acme.tui"], "present", [], "acme.other/fix", ["refused: tui=acme.other/fix reason=disabled", "none"]],
        ["an unknown plugin", ["acme.tui"], "present", [], "acme.none/fix", ["refused: tui=acme.none/fix reason=undeclared", "none"]],
        ["an unknown core TUI", [], "present", [], "core/none", ["refused: tui=core/none reason=undeclared", "none"]],
        ["a core name that is a prototype member", [], "present", [], "core/constructor", ["refused: tui=core/constructor reason=undeclared", "none"]],
        ["a core TUI with no entry is not listed", [], "present", [], "core/quiet", ["refused: tui=core/quiet reason=undeclared", "none"]],
        ["a key with no slash", ["acme.tui"], "present", [], "acme.tui", ["refused: tui=acme.tui reason=undeclared", "none"]],
        ["a key with no owner", ["acme.tui"], "present", [], "/update", ["refused: tui=/update reason=undeclared", "none"]],
        ["a key that is not a string", ["acme.tui"], "present", [], null, ["refused: tui=null reason=undeclared", "none"]],
        ["a listed plugin script with a busy key", ["acme.tui"], "present", ["acme.tui/update"], "acme.tui/update", ["refused: tui=acme.tui/update reason=busy", "focus"]],
        ["a core TUI with a busy key", [], "present", ["core/doctor"], "core/doctor", ["refused: tui=core/doctor reason=busy", "focus"]],
        ["a listed plugin script with a missing launcher", ["acme.tui"], "missing", [], "acme.tui/update", ["refused: tui=acme.tui/update reason=launcher-missing", "probe"]],
        ["a core TUI with a missing launcher", [], "missing", [], "core/doctor", ["refused: tui=core/doctor reason=launcher-missing", "probe"]],
        ["an unknown key is refused before a busy key", [], "present", ["core/none"], "core/none", ["refused: tui=core/none reason=undeclared", "none"]],
        ["an unknown key is refused before a missing launcher", [], "missing", [], "core/none", ["refused: tui=core/none reason=undeclared", "none"]],
        ["a disabled plugin is refused before a busy key", ["acme.tui"], "present", ["acme.other/fix"], "acme.other/fix", ["refused: tui=acme.other/fix reason=disabled", "none"]],
        ["a disabled plugin is refused before a missing launcher", ["acme.tui"], "missing", [], "acme.other/fix", ["refused: tui=acme.other/fix reason=disabled", "none"]],
        ["a launcher no probe has answered yet opens the key", [], "unknown", [], "core/doctor", doctorArgv],
    ];
    for (const [name, enabledIds, launcher, busy, key, want] of openRows) {
        const r = ctx.tuiOpen(manifests, enabledIds, "/run/src", "/core/bin", runner(launcher, busy), core, {}, key);
        check("tuiOpen: " + name, r.ok ? r.argv : [r.answer, r.action], want);
    }
    check("tuiOpen keys a launch by the key it opened", ctx.tuiOpen(manifests, [], "/run/src", "/core/bin", runner("present", []), core, {}, "core/doctor").key, "core/doctor");
    check("tuiOpen hands a plugin launch the runner's run id", ctx.tuiOpen(manifests, ["acme.tui"], "/run/src", "/core/bin", runner("present", []), core, {}, "acme.tui/update").run, "7-1");
    check("tuiOpen names the busy key it asks to focus", ctx.tuiOpen(manifests, [], "/run/src", "/core/bin", runner("present", ["core/doctor"]), core, {}, "core/doctor").key, "core/doctor");
    // tuiOpen of a plugin script whose commands are missing: [name, enabled
    // ids, busy keys, missing names by owner, key, argv, the install
    // request, or the answer and the action it asks for]. A script that
    // lacks a command it needs raises its owner's notice, as tuiRunFor's
    // does; `requires: []` needs none.
    const needing = Object.assign({ __revision: "r3" }, ctx.validateManifest(Object.assign(manifestWith({
        sync: { script: "tui/sync.sh", title: "Sync", requires: ["acme-sync"], entry: { label: "Sync now", icon: "refresh-cw", group: "Tools" } },
        free: { script: "tui/free.sh", title: "Free", requires: [], entry: { label: "Free run", icon: "wrench", group: "Tools" } },
    }), { id: "acme.req", requirements: [{ command: "acme-sync", purpose: "Syncs" }] }), "/q").manifest);
    const needingArgv = (name, title) => ["launch", "--title", title, "--size", "default", "--presentation", "full", "--plugin", "acme.req", "--dir", "/run/src/r3", "--record", "acme.req/" + name, "--run", "7-1", "--", "tui/" + name + ".sh"];
    const installRows = [
        ["a script whose required command is missing raises the notice for the commands it lacks", ["acme.req"], [], { "acme.req": ["acme-other", "acme-sync"] }, "acme.req/sync", { ok: true, kind: "install", id: "acme.req", name: "sync", commands: ["acme-sync"] }],
        ["a script whose required command is present launches", ["acme.req"], [], { "acme.req": [] }, "acme.req/sync", needingArgv("sync", "Sync")],
        ["a script with requires [] launches while a command is missing", ["acme.req"], [], { "acme.req": ["acme-sync"] }, "acme.req/free", needingArgv("free", "Free")],
        ["another owner's missing command holds nothing", ["acme.req"], [], { "acme.other": ["acme-sync"] }, "acme.req/sync", needingArgv("sync", "Sync")],
        ["a disabled plugin is refused before its missing command", [], [], { "acme.req": ["acme-sync"] }, "acme.req/sync", ["refused: tui=acme.req/sync reason=disabled", "none"]],
        ["a missing command is judged before a busy key, as tuiRunFor judges it", ["acme.req"], ["acme.req/sync"], { "acme.req": ["acme-sync"] }, "acme.req/sync", { ok: true, kind: "install", id: "acme.req", name: "sync", commands: ["acme-sync"] }],
    ];
    for (const [name, enabledIds, busy, missing, key, want] of installRows) {
        const r = ctx.tuiOpen({ "acme.req": needing }, enabledIds, "/run/src", "/core/bin", runner("present", busy), core, missing, key);
        check("tuiOpen: " + name, r.ok ? (r.kind === "install" ? r : r.argv) : [r.answer, r.action], want);
    }
    // tuiCore: [name, launcher state, busy keys, core name, arguments, argv,
    // or the answer and the action it asks for]. The core opens its own
    // rows, listed or not, with arguments after their argv.
    const quietArgv = rest => ["launch", "--title", "Quiet", "--size", "default", "--presentation", "plain", "--record", "core/quiet", "--run", "7-1", "--", "/core/bin/true"].concat(rest);
    const coreOpenRows = [
        ["an unlisted core TUI opens with its arguments", "present", [], "quiet", ["--manager", "aur", "a;b"], quietArgv(["--manager", "aur", "a;b"])],
        ["a listed core TUI opens with its arguments", "present", [], "doctor", ["--json"], doctorArgv.concat(["--json"])],
        ["no argument list opens the argv alone", "present", [], "quiet", undefined, quietArgv([])],
        ["an unknown core name", "present", [], "none", ["a"], ["refused: tui=core/none reason=undeclared", "none"]],
        ["a core name that is a prototype member", "present", [], "constructor", [], ["refused: tui=core/constructor reason=undeclared", "none"]],
        ["a name that is not a string", "present", [], null, [], ["refused: tui=core/null reason=undeclared", "none"]],
        ["seventeen arguments", "present", [], "quiet", Array(17).fill("a"), ["refused: tui=core/quiet reason=args", "none"]],
        ["an empty argument", "present", [], "quiet", [""], ["refused: tui=core/quiet reason=args", "none"]],
        ["arguments that are not a list", "present", [], "quiet", "a", ["refused: tui=core/quiet reason=args", "none"]],
        ["a busy key", "present", ["core/quiet"], "quiet", ["a"], ["refused: tui=core/quiet reason=busy", "focus"]],
        ["a missing launcher", "missing", [], "quiet", ["a"], ["refused: tui=core/quiet reason=launcher-missing", "probe"]],
        ["arguments are judged before a busy key", "present", ["core/quiet"], "quiet", [""], ["refused: tui=core/quiet reason=args", "none"]],
    ];
    for (const [name, launcher, busy, coreName, args, want] of coreOpenRows) {
        const r = ctx.tuiCore(core, "/core/bin", runner(launcher, busy), coreName, args);
        check("tuiCore: " + name, r.ok ? r.argv : [r.answer, r.action], want);
    }
    check("tuiCore keys a launch by core/<name>", ctx.tuiCore(core, "/core/bin", runner("present", []), "quiet", []).key, "core/quiet");
    const editArgRows = [
        ["relative path", "hypr/hyprland.lua", undefined, { ok: true, args: ["hypr/hyprland.lua"] }],
        ["relative path with line", "hypr/hyprland.lua", 12, { ok: true, args: ["hypr/hyprland.lua", "12"] }],
        ["absolute path", "/home/me/.local/share/vgs/AGENTS.md", undefined, { ok: true, args: ["/home/me/.local/share/vgs/AGENTS.md"] }],
        ["absolute path with line", "/etc/pacman.d/hooks/vgs.hook", "3", { ok: true, args: ["/etc/pacman.d/hooks/vgs.hook", "3"] }],
        ["parent path refused", "hypr/../secret", undefined, { ok: false, answer: "refused: edit=hypr/../secret reason=parent" }],
        ["absolute parent path refused", "/home/me/../other/file", undefined, { ok: false, answer: "refused: edit=/home/me/../other/file reason=parent" }],
        ["newline refused, no path echoed", "hypr/a\nrefused: forged", undefined, { ok: false, answer: "refused: edit=path reason=control" }],
        ["NUL refused", "/tmp/a\u0000b", undefined, { ok: false, answer: "refused: edit=path reason=control" }],
        ["unit separator refused", "a\u001fb", undefined, { ok: false, answer: "refused: edit=path reason=control" }],
        ["delete refused", "/tmp/a\u007fb", undefined, { ok: false, answer: "refused: edit=path reason=control" }],
        ["a control character before a parent segment names no path", "../a\tb", undefined, { ok: false, answer: "refused: edit=path reason=control" }],
        ["empty path refused", "", undefined, { ok: false, answer: "refused: edit=path reason=empty" }],
        ["bad line refused", "hypr/hyprland.lua", "0", { ok: false, answer: "refused: line=0 reason=positive-integer" }],
    ];
    for (const [name, file, line, want] of editArgRows)
        check("editArgs: " + name, ctx.editArgs(file, line), want);
    // editRoute: how the core opens a cited path, the home folder /home/me
    // and the configuration directory /home/me/.config.
    const editRouteRows = [
        ["a relative file opens in the editor", "hypr/hyprland.lua", 7, { ok: true, kind: "file", args: ["hypr/hyprland.lua", "7"] }],
        ["an absolute file opens in the editor", "/etc/pacman.d/hooks/vgs.hook", undefined, { ok: true, kind: "file", args: ["/etc/pacman.d/hooks/vgs.hook"] }],
        ["a home file opens as an absolute path", "~/.local/share/vgs/AGENTS.md", undefined, { ok: true, kind: "file", args: ["/home/me/.local/share/vgs/AGENTS.md"] }],
        ["a home folder opens in the file manager", "~/.local/share/vgs/skills/", undefined, { ok: true, kind: "folder", path: "/home/me/.local/share/vgs/skills/" }],
        ["an absolute folder opens in the file manager", "/etc/pacman.d/hooks/", undefined, { ok: true, kind: "folder", path: "/etc/pacman.d/hooks/" }],
        ["a relative folder opens under the configuration directory", "hypr/", undefined, { ok: true, kind: "folder", path: "/home/me/.config/hypr/" }],
        ["a folder takes no line", "hypr/", 3, { ok: false, answer: "refused: line=3 reason=folder" }],
        ["a tilde not before a slash stays relative", "~notes.md", undefined, { ok: true, kind: "file", args: ["~notes.md"] }],
        ["a home path that climbs out is refused", "~/../other/AGENTS.md", undefined, { ok: false, answer: "refused: edit=/home/me/../other/AGENTS.md reason=parent" }],
        ["a home path with a control character is refused", "~/a\nb", undefined, { ok: false, answer: "refused: edit=path reason=control" }],
        ["an empty path is refused", "", undefined, { ok: false, answer: "refused: edit=path reason=empty" }],
    ];
    for (const [name, file, line, want] of editRouteRows)
        check("editRoute: " + name, ctx.editRoute(file, line, "/home/me", "/home/me/.config"), want);
    let homeless = "returned";
    try { ctx.editRoute("~/a", undefined, "", "/c"); } catch (e) { homeless = e.message.startsWith("editRoute: home ") ? "threw" : e.message; }
    check("editRoute: a home that is no absolute path is an invariant failure", homeless, "threw");
    // A plugin's file action runs the core editor as the plugin's own run.
    const owned = ctx.tuiCore(core, "/core/bin", runner("present", []), "quiet", ["a"], "acme.tui");
    check("tuiCore keys an owned launch by <plugin id>/<name>", [owned.key, owned.argv.slice(owned.argv.indexOf("--record"), owned.argv.indexOf("--record") + 2)], ["acme.tui/quiet", ["--record", "acme.tui/quiet"]]);
    check("tuiCore: an owned launch carries no plugin snapshot", owned.argv.indexOf("--plugin"), -1);
    check("tuiCore: an owned busy key is refused by its name", [ctx.tuiCore(core, "/core/bin", runner("present", ["acme.tui/quiet"]), "quiet", ["a"], "acme.tui").answer], ["refused: tui=quiet reason=busy"]);
    check("tuiCore: a core busy key does not hold an owned one", ctx.tuiCore(core, "/core/bin", runner("present", ["core/quiet"]), "quiet", ["a"], "acme.tui").ok, true);
    check("tuiEntries: the core's and every enabled plugin's listed TUIs, by key", ctx.tuiEntries(manifests, ["acme.tui"], core), [
        { key: "acme.tui/update", plugin: "acme.tui", name: "update", title: "Update", label: "Update the system", icon: "terminal", group: "System" },
        { key: "core/doctor", plugin: "core", name: "doctor", title: "Doctor", label: "Check the system", icon: "stethoscope", group: "System" },
    ]);
    check("tuiEntries: a plugin enabled again lists its TUIs again", ctx.tuiEntries(manifests, ["acme.other", "acme.tui"], {}).map(e => e.key), ["acme.other/fix", "acme.tui/update"]);
    check("tuiEntries: an enabled id with no manifest lists nothing", ctx.tuiEntries(manifests, ["acme.gone"], {}), []);

    // listedTuis: the manager row's listed screens, in manifest order.
    const ordered = ctx.validateManifest(manifestWith({ zeta: listed, hello: hello, alpha: Object.assign({}, listed, { entry: { label: "First things", icon: "wrench", group: "Tools", settings: true } }) }), "/p").manifest;
    check("listedTuis: each script with an entry, in manifest order, a settings screen marked", ctx.listedTuis(ordered), [
        { name: "zeta", label: "Update the system", icon: "terminal", settings: false },
        { name: "alpha", label: "First things", icon: "wrench", settings: true },
    ]);
    check("listedTuis: a manifest with no tui key lists none", ctx.listedTuis(ctx.validateManifest(manifestWith(undefined), "/p").manifest), []);
    // listedTuiRequest: [name, manifest, id, TUI name, the request or the
    // manager's reply]. The request's run judges a disabled plugin, as the
    // tuiRun rows above read.
    const listedRows = [
        ["a listed script", normal, "acme.tui", "update", { kind: "tui", name: "update" }],
        ["a declared script without an entry", normal, "acme.tui", "hello", "refused: tui=hello reason=undeclared"],
        ["a name the manifest does not declare", normal, "acme.tui", "other", "refused: tui=other reason=undeclared"],
        ["a name that is a prototype member", normal, "acme.tui", "constructor", "refused: tui=constructor reason=undeclared"],
        ["a name that is not a string", normal, "acme.tui", null, "refused: tui=null reason=undeclared"],
        ["an id no plugin has", null, "acme.none", "update", "unknown: acme.none"],
        ["an id that is not a string", null, 7, "update", "unknown: 7"],
    ];
    for (const [name, manifest, id, tui, want] of listedRows) {
        const r = ctx.listedTuiRequest(manifest, id, tui);
        check("listedTuiRequest: " + name, r.ok ? { kind: r.kind, name: r.name } : r.answer, want);
    }

    // coreTuiError: [name, TUI name, row, null for accepted or the start of
    // the refusal].
    const doctor = core.doctor;
    const coreRow = (change) => Object.assign({}, doctor, change);
    const without = (key) => { const row = coreRow({}); delete row[key]; return row; };
    const coreRows = [
        ["a row with every key", "doctor", doctor, null],
        ["a row without an entry", "quiet", coreRow({ entry: null }), null],
        ["a command with arguments at the limit", "doctor", coreRow({ argv: ["vgshell"].concat(Array(16).fill("a")) }), null],
        ["a helper of the core's bin/", "doctor", coreRow({ argv: ["vgshell-sudo-grant", "status"] }), null],
        ["a name with an upper case letter", "Doctor", doctor, "core TUI name \"Doctor\" must be lower case letters, digits and dashes"],
        ["a row that is a string", "doctor", "vgshell doctor", "core/doctor must be an object"],
        ["a row with a script", "doctor", coreRow({ script: "tui/x.sh" }), "core/doctor has unknown key \"script\""],
        ["a row without an entry key", "doctor", without("entry"), "core/doctor needs key entry"],
        ["a row without a size", "doctor", without("size"), "core/doctor needs key size"],
        ["a row without a presentation", "doctor", without("presentation"), "core/doctor needs key presentation"],
        ["an argv that is a string", "doctor", coreRow({ argv: "vgshell doctor" }), "core/doctor.argv must start with a command of the core's bin/ directory, got \"vgshell doctor\""],
        ["an empty argv", "doctor", coreRow({ argv: [] }), "core/doctor.argv must start with a command of the core's bin/ directory"],
        ["a command that is a path", "doctor", coreRow({ argv: ["/usr/bin/vgshell", "doctor"] }), "core/doctor.argv must start with a command of the core's bin/ directory"],
        ["a command outside the core", "doctor", coreRow({ argv: ["sh", "-c", "x"] }), "core/doctor.argv must start with a command of the core's bin/ directory"],
        ["a command with a trailing dash", "doctor", coreRow({ argv: ["vgshell-"] }), "core/doctor.argv must start with a command of the core's bin/ directory"],
        ["an empty argument", "doctor", coreRow({ argv: ["vgshell", ""] }), "core/doctor.argv takes at most 16 arguments of 1 to 256 characters with no control character"],
        ["an argument with a control character", "doctor", coreRow({ argv: ["vgshell", "a\nb"] }), "core/doctor.argv takes at most 16 arguments"],
        ["seventeen arguments", "doctor", coreRow({ argv: ["vgshell"].concat(Array(17).fill("a")) }), "core/doctor.argv takes at most 16 arguments"],
        ["a blank title", "doctor", coreRow({ title: " " }), "core/doctor.title must be one printable line"],
        ["a size no window class has", "doctor", coreRow({ size: "huge" }), "core/doctor.size must be one of default, wide, tall"],
        ["an unknown presentation", "doctor", coreRow({ presentation: "loud" }), "core/doctor.presentation must be one of full, plain"],
        ["an entry that is a string", "doctor", coreRow({ entry: "Doctor" }), "core/doctor.entry must be an object"],
        ["an entry icon outside the shipped set", "doctor", coreRow({ entry: { label: "L", icon: "no-such-icon", group: "System" } }), "core/doctor.entry.icon must name an icon of the shipped set"],
    ];
    for (const [name, tuiName, row, want] of coreRows) {
        const got = ctx.coreTuiError(tuiName, row);
        check("coreTuiError: " + name, want === null ? got : got.slice(0, want.length), want === null ? "" : want);
    }
    const thrown = (table) => { try { return ctx.coreTuiTable(table) === table ? "accepted" : "replaced"; } catch (e) { return e.message; } };
    check("coreTuiTable returns a judged table", thrown({ doctor: doctor }), "accepted");
    check("coreTuiTable throws on a row's first defect", thrown({ doctor: doctor, bad: without("argv") }), "tui: core/bad needs key argv");

    // The shipped table: the package pickers, the passwordless sudo grant,
    // the requirement report, the plugin and theme adds, the system steps,
    // the requirement notice's install and the plugin manager's rows for one plugin, each
    // command a file of the core's bin/ its owner may run.
    const shipped = {
        "dictation-setup": { argv: ["vgshell", "dictation", "setup"], title: "Set up dictation", size: "default", presentation: "full", entry: null },
        "dictation-migrate": { argv: ["vgshell", "dictation", "migrate"], title: "Update speech model", size: "default", presentation: "full", entry: null },
        "pkg-install": { argv: ["vgshell", "pkg", "install"], title: "Install packages", size: "default", presentation: "full", entry: { label: "Install packages", icon: "package-plus", group: "Packages" } },
        "pkg-remove": { argv: ["vgshell", "pkg", "remove"], title: "Remove packages", size: "default", presentation: "full", entry: { label: "Remove packages", icon: "package-minus", group: "Packages" } },
        "sudo-grant": { argv: ["vgshell", "sudo", "grant"], title: "Passwordless sudo", size: "default", presentation: "full", entry: { label: "Passwordless sudo", icon: "shield-alert", group: "System" } },
        "sudo-revoke": { argv: ["vgshell", "sudo", "revoke"], title: "Passwordless sudo", size: "default", presentation: "plain", entry: null },
        "doctor": { argv: ["vgshell", "doctor"], title: "Needed programs", size: "default", presentation: "full", entry: { label: "Check needed programs", icon: "stethoscope", group: "System" } },
        "plugin-add": { argv: ["vgshell", "plugin", "add"], title: "Add a plugin", size: "default", presentation: "full", entry: { label: "Add a plugin", icon: "circle-plus", group: "Plugins" } },
        "theme-add": { argv: ["vgshell", "theme", "add"], title: "Add a theme", size: "default", presentation: "full", entry: { label: "Add a theme", icon: "palette", group: "Themes" } },
        "system": { argv: ["vgshell", "system"], title: "System setup", size: "default", presentation: "full", entry: null },
        "vpn-kill-switch-off": { argv: ["vgshell-system", "vpn-kill-switch-off"], title: "Turn off the VPN kill switch", size: "default", presentation: "full", entry: null },
        "requirements-install": { argv: ["vgshell", "pkg", "run", "install"], title: "Install programs", size: "default", presentation: "full", entry: null },
        "requirements-update": { argv: ["vgshell", "pkg", "run", "update"], title: "Update programs", size: "default", presentation: "full", entry: null },
        "requirements-retry": { argv: ["vgshell", "pkg", "retry"], title: "Try again without tests", size: "default", presentation: "full", entry: null },
        "edit": { argv: ["vgshell", "edit"], title: "Edit a file", size: "default", presentation: "plain", entry: null },
        "plugin-update": { argv: ["vgshell", "plugin", "update"], title: "Update a plugin", size: "wide", presentation: "full", entry: null },
        "plugin-remove": { argv: ["vgshell", "plugin", "remove"], title: "Remove a plugin", size: "default", presentation: "full", entry: null },
    };
    check("the core's TUI table holds its rows and no other", Object.keys(ctx.CORE_TUIS).sort(), Object.keys(shipped).sort());
    for (const name of Object.keys(shipped))
        check("the core's TUI " + name, ctx.CORE_TUIS[name], shipped[name]);
    check("every core command is an executable file of bin/", Object.keys(ctx.CORE_TUIS).filter(n => {
        const file = path.join(BIN, ctx.CORE_TUIS[n].argv[0]);
        const stat = fs.lstatSync(file, { throwIfNoEntry: false });
        return stat === undefined || !stat.isFile() || (stat.mode & 0o100) === 0;
    }), []);

    // managerTui: [name, action, id, source, the core name and arguments,
    // or the manager's reply].
    const managerRows = [
        ["update opens the plugin update for an installed plugin", "update", "acme.tui", "installed", ["plugin-update", ["acme.tui"]]],
        ["remove opens the plugin remove for an installed plugin", "remove", "acme.tui", "installed", ["plugin-remove", ["acme.tui"]]],
        ["update refuses a bundled plugin", "update", "vgs.bar", "bundled", "refused: bundled=vgs.bar"],
        ["remove refuses a bundled plugin", "remove", "vgs.bar", "bundled", "refused: bundled=vgs.bar"],
        ["an id no plugin has", "update", "acme.none", null, "unknown: acme.none"],
        ["an id that is not a string", "remove", 7, null, "unknown: 7"],
    ];
    for (const [name, action, id, source, want] of managerRows) {
        const r = ctx.managerTui(action, id, source);
        check("managerTui: " + name, r.ok ? [r.name, r.args] : r.answer, want);
    }
    const managerThrown = (action, source) => { try { ctx.managerTui(action, "acme.tui", source); return "answered"; } catch (e) { return e.message; } };
    check("managerTui throws on an action no row covers", managerThrown("add", "installed"), "manager: no TUI action \"add\", want one of update, remove");
    check("managerTui throws on a source no rule covers", managerThrown("update", "linked"), "manager: plugin source \"linked\" is not one of bundled, installed");
    // tuiShownAnswer: [name, key, answer, the shared shown answer].
    const answerRows = [
        ["a launch the runner started", "core/plugin-update", "ok", "ok"],
        ["the live window of the same core TUI the runner focused", "core/plugin-update", "refused: tui=core/plugin-update reason=busy", "ok"],
        ["the live window of the same plugin TUI the runner focused", "acme.tui/update", "refused: tui=acme.tui/update reason=busy", "ok"],
        ["a busy key of another TUI", "core/plugin-update", "refused: tui=core/plugin-remove reason=busy", "refused: tui=core/plugin-remove reason=busy"],
        ["no terminal", "core/plugin-add", "refused: tui=core/plugin-add reason=launcher-missing", "refused: tui=core/plugin-add reason=launcher-missing"],
        ["refused arguments", "core/plugin-remove", "refused: tui=core/plugin-remove reason=args", "refused: tui=core/plugin-remove reason=args"],
        ["a disabled plugin", "acme.tui/update", "refused: tui=acme.tui/update reason=disabled", "refused: tui=acme.tui/update reason=disabled"],
        ["an undeclared key", "acme.tui/missing", "refused: tui=acme.tui/missing reason=undeclared", "refused: tui=acme.tui/missing reason=undeclared"],
    ];
    for (const [name, key, answer, want] of answerRows)
        check("tuiShownAnswer: " + name, ctx.tuiShownAnswer(key, answer), want);
    check("every manager TUI opens an unlisted core row", Object.keys(ctx.MANAGER_TUIS).filter(a => {
        const row = ctx.CORE_TUIS[ctx.MANAGER_TUIS[a]];
        return row === undefined || row.entry !== null;
    }), []);

    // tuiLaunchOutcome: [name, completion, stderr, log line].
    const outcomeRows = [
        ["a launcher that handed the terminal its command", { code: 0, status: 0 }, "", ""],
        ["no xdg-terminal-exec on PATH", { code: 69, status: 0 }, "vgshell-tui: refused: terminal=missing\nxdg-terminal-exec is not on PATH", "tui: refused: tui=acme.tui/hello reason=launcher-missing"],
        ["a launcher that never started", null, "", "tui: launcher=unstarted tui=acme.tui/hello"],
        ["a bad invocation", { code: 2, status: 0 }, "vgshell-tui: refused: size=huge\nusage", "tui: launcher=failed tui=acme.tui/hello exit=2 status=0 vgshell-tui: refused: size=huge"],
        ["a launcher that crashed", { code: 0, status: 1 }, "", "tui: launcher=failed tui=acme.tui/hello exit=0 status=1 "],
    ];
    for (const [name, completion, stderr, want] of outcomeRows)
        check("tuiLaunchOutcome: " + name, ctx.tuiLaunchOutcome("acme.tui/hello", completion, stderr), want);

    // tuiLauncherAfter: [name, state before, completion, state after].
    const stateRows = [
        ["exit 0 finds the terminal", "unknown", { code: 0, status: 0 }, "present"],
        ["exit 0 after a missing state finds it again", "missing", { code: 0, status: 0 }, "present"],
        ["exit 69 finds no terminal", "present", { code: 69, status: 0 }, "missing"],
        ["exit 69 before any answer", "unknown", { code: 69, status: 0 }, "missing"],
        ["a process that never started says nothing", "missing", null, "missing"],
        ["a crash says nothing", "missing", { code: 0, status: 1 }, "missing"],
        ["a bad invocation says nothing", "unknown", { code: 2, status: 0 }, "unknown"],
    ];
    for (const [name, before, completion, want] of stateRows)
        check("tuiLauncherAfter: " + name, ctx.tuiLauncherAfter(before, completion), want);

    // tuiProbeOutcome: [name, completion, stderr, log line].
    const probeRows = [
        ["a probe that found the terminal", { code: 0, status: 0 }, "", ""],
        ["a probe that found none is recorded, not logged", { code: 69, status: 0 }, "vgshell-tui: refused: terminal=missing", ""],
        ["a probe that never started", null, "", "tui: probe=unstarted"],
        ["a probe with a bad invocation", { code: 2, status: 0 }, "vgshell-tui: refused: argument=x\nusage", "tui: probe=failed exit=2 status=0 vgshell-tui: refused: argument=x"],
        ["a probe that crashed", { code: 0, status: 1 }, "", "tui: probe=failed exit=0 status=1 "],
    ];
    for (const [name, completion, stderr, want] of probeRows)
        check("tuiProbeOutcome: " + name, ctx.tuiProbeOutcome(completion, stderr), want);

    // tuiLaunchDone: [name, completion, what `done` receives or null].
    const launchDoneRows = [
        ["a launcher that saw the record waits for the run", { code: 0, status: 0 }, null],
        ["no terminal", { code: 69, status: 0 }, { code: null, reason: "launcher-missing", package: null }],
        ["a silent terminal", { code: 1, status: 0 }, { code: null, reason: "launcher-failed", package: null }],
        ["a launcher that never started", null, { code: null, reason: "launcher-failed", package: null }],
        ["a launcher that crashed", { code: 0, status: 1 }, { code: null, reason: "launcher-failed", package: null }],
        ["a crash with the missing code", { code: 69, status: 1 }, { code: null, reason: "launcher-failed", package: null }],
    ];
    for (const [name, completion, want] of launchDoneRows)
        check("tuiLaunchDone: " + name, ctx.tuiLaunchDone(completion), want);

    // tuiSsh: [name, launcher state, device name, host, answer]. The name
    // and the host stay one argv element each, whatever they hold.
    const sshArgs = { ok: false, answer: "refused: tui=core/ssh reason=args", action: "none", key: null };
    const sshOk = (name, host) => ({ ok: true, key: "core/ssh", argv: ["ssh", "--name", name, "--host", host] });
    const label63 = "a".repeat(63);
    const host253 = [label63, label63, label63, "b".repeat(61)].join(".");
    const sshRows = [
        ["a device and its DNS name", "present", "attic-nas", "attic-nas.tail-fixture.ts.net", sshOk("attic-nas", "attic-nas.tail-fixture.ts.net")],
        ["an unknown launcher starts it", "unknown", "attic-nas", "attic-nas.tail-fixture.ts.net", sshOk("attic-nas", "attic-nas.tail-fixture.ts.net")],
        ["a name with spaces and shell text", "present", "my box; $(touch x) #{host} 'q'", "box.example", sshOk("my box; $(touch x) #{host} 'q'", "box.example")],
        ["a name outside ASCII", "present", "Ålands dator", "dator.example", sshOk("Ålands dator", "dator.example")],
        ["one label", "present", "nas", "nas", sshOk("nas", "nas")],
        ["a label of 63 characters", "present", "n", label63 + ".x", sshOk("n", label63 + ".x")],
        ["a host of 253 characters", "present", "n", host253, sshOk("n", host253)],
        ["an empty name", "present", "", "nas.example", sshArgs],
        ["a name with a newline", "present", "a\nb", "nas.example", sshArgs],
        ["a name of 257 characters", "present", "n".repeat(257), "nas.example", sshArgs],
        ["a name that is no string", "present", 7, "nas.example", sshArgs],
        ["a host that starts with -", "present", "n", "-oProxyCommand=x", sshArgs],
        ["a label that starts with -", "present", "n", "nas.-x", sshArgs],
        ["an upper-case host", "present", "n", "Nas.example", sshArgs],
        ["a host with its final dot", "present", "n", "nas.example.", sshArgs],
        ["an empty label", "present", "n", "nas..example", sshArgs],
        ["a host with a space", "present", "n", "nas example", sshArgs],
        ["a host with an underscore", "present", "n", "nas_1.example", sshArgs],
        ["an empty host", "present", "n", "", sshArgs],
        ["a host that is no string", "present", "n", null, sshArgs],
        ["a label of 64 characters", "present", "n", "a" + label63 + ".x", sshArgs],
        ["a host of 254 characters", "present", "n", host253 + "b", sshArgs],
        ["a missing launcher still allows attached reuse", "missing", "n", "nas.example", sshOk("n", "nas.example")],
        ["bad arguments are refused before the launcher", "missing", "", "nas.example", sshArgs],
    ];
    for (const [name, launcher, device, host, want] of sshRows)
        check("tuiSsh: " + name, ctx.tuiSsh({ launcher: launcher, busy: [], run: "9-1" }, device, host), want);

    // tuiSshDone: [name, completion, what `done` receives].
    const sshDoneRows = [
        ["a launcher that handed the terminal the session", { code: 0, status: 0 }, { code: 0, reason: null }],
        ["no terminal", { code: 69, status: 0 }, { code: null, reason: "launcher-missing" }],
        ["a bad invocation", { code: 2, status: 0 }, { code: null, reason: "launcher-failed" }],
        ["a launcher that never started", null, { code: null, reason: "launcher-failed" }],
    ];
    for (const [name, completion, want] of sshDoneRows)
        check("tuiSshDone: " + name, ctx.tuiSshDone(completion), want);

    const success = { code: 0, status: 0 };
    const badReply = { kind: "failed", done: { code: null, reason: "launcher-reply" } };
    const replyRows = [
        ["terminal start", success, "", { kind: "launched", done: { code: 0, reason: null } }],
        ["attached client", success, "reused=tailnet pid=4711\n", { kind: "reused", pid: 4711 }],
        ["missing newline", success, "reused=tailnet pid=4711", badReply],
        ["extra newline", success, "reused=tailnet pid=4711\n\n", badReply],
        ["leading text", success, "noise\nreused=tailnet pid=4711\n", badReply],
        ["trailing text", success, "reused=tailnet pid=4711\nnoise", badReply],
        ["zero PID", success, "reused=tailnet pid=0\n", badReply],
        ["unsafe PID", success, "reused=tailnet pid=9007199254740992\n", badReply],
        ["failed launch overrides reuse", { code: 1, status: 0 }, "reused=tailnet pid=4711\n", { kind: "failed", done: { code: null, reason: "launcher-failed" } }],
    ];
    for (const [name, completion, stdout, want] of replyRows)
        check("tuiSshResult: " + name, ctx.tuiSshResult(completion, stdout), want);

    const processRows = [
        ["snapshot", success, " 1 0\n 4711 4611\n 4611 4511\n", { ok: true, parents: { 1: 0, 4711: 4611, 4611: 4511 } }],
        ["empty snapshot", success, "", { ok: false, error: "process-reply" }],
        ["partial malformed snapshot", success, "1 0\nbad\n", { ok: false, error: "process-reply" }],
        ["duplicate process", success, "1 0\n1 0\n", { ok: false, error: "process-reply" }],
        ["zero process", success, "0 0\n", { ok: false, error: "process-reply" }],
        ["unsafe process", success, "9007199254740992 0\n", { ok: false, error: "process-reply" }],
        ["failed read", { code: 1, status: 0 }, "1 0\n", { ok: false, error: "process-read" }],
        ["crashed read", { code: 0, status: 1 }, "1 0\n", { ok: false, error: "process-read" }],
        ["unstarted read", null, "", { ok: false, error: "process-read" }],
    ];
    for (const [name, completion, text, want] of processRows)
        check("tuiProcesses: " + name, ctx.tuiProcesses(completion, text), want);

    // tuiRecord: [name, record object, null for accepted or the start of
    // the refusal].
    const win = { appId: "org.vgs.tui", title: "VGS · Hello" };
    const runningRecord = { key: "acme.tui/hello", run: "7-1", state: "running", code: null, startedAt: "2026-09-29T07:00:00.000Z", endedAt: null, window: win };
    const endedRecord = Object.assign({}, runningRecord, { state: "ended", code: 3, endedAt: "2026-09-29T07:00:05.000Z" });
    const recordRows = [
        ["a running record", runningRecord, null],
        ["an ended record", endedRecord, null],
        ["a reaped record with a null code", Object.assign({}, endedRecord, { code: null }), null],
        ["a core key", Object.assign({}, runningRecord, { key: "core/doctor" }), null],
        ["a list", [runningRecord], "record is not an object"],
        ["a key with no slash", Object.assign({}, runningRecord, { key: "acme.tui" }), "record key \"acme.tui\" is not a launch key"],
        ["a key whose owner is no plugin id", Object.assign({}, runningRecord, { key: "acme/hello" }), "record key \"acme/hello\" is not a launch key"],
        ["a key whose name is no name", Object.assign({}, runningRecord, { key: "acme.tui/Hello" }), "record key \"acme.tui/Hello\" is not a launch key"],
        ["a key with no slash that splits into two valid halves", Object.assign({}, runningRecord, { key: "corex" }), "record key \"corex\" is not a launch key"],
        ["a key with two slashes", Object.assign({}, runningRecord, { key: "acme.tui/a/b" }), "record key \"acme.tui/a/b\" is not a launch key"],
        ["a run that is a number", Object.assign({}, runningRecord, { run: 7 }), "record run 7 is malformed"],
        ["a run with a slash", Object.assign({}, runningRecord, { run: "7/1" }), "record run \"7/1\" is malformed"],
        ["an unknown state", Object.assign({}, runningRecord, { state: "paused" }), "record state \"paused\" is not one of starting, running, ended"],
        ["only Auto update has a starting record", Object.assign({}, runningRecord, { state: "starting" }), "record starting requires core/auto-update"],
        ["a running record with a code", Object.assign({}, runningRecord, { code: 0 }), "record code 0 does not fit state running"],
        ["an ended record with a fractional code", Object.assign({}, endedRecord, { code: 1.5 }), "record code 1.5 does not fit state ended"],
        ["an ended record with a string code", Object.assign({}, endedRecord, { code: "0" }), "record code \"0\" does not fit state ended"],
        ["no startedAt", Object.assign({}, runningRecord, { startedAt: "" }), "record startedAt must be a string"],
        ["a running record with an endedAt", Object.assign({}, runningRecord, { endedAt: "2026-09-29T07:00:05.000Z" }), "record endedAt \"2026-09-29T07:00:05.000Z\" does not fit state running"],
        ["an ended record with no endedAt", Object.assign({}, endedRecord, { endedAt: null }), "record endedAt null does not fit state ended"],
        ["no window", Object.assign({}, runningRecord, { window: null }), "record window must be { appId, title }"],
        ["a window with no title", Object.assign({}, runningRecord, { window: { appId: "org.vgs.tui" } }), "record window must be { appId, title }"],
    ];
    for (const [name, value, want] of recordRows) {
        const r = ctx.tuiRecord(JSON.stringify(value));
        check("tuiRecord: " + name, r.ok ? null : r.error.slice(0, want === null ? 0 : want.length), want);
    }
    check("tuiRecord: text that is no JSON", ctx.tuiRecord("{ nope").error.startsWith("record is not JSON: "), true);
    check("tuiRecord keeps the known fields alone", ctx.tuiRecord(JSON.stringify(Object.assign({ extra: 1 }, endedRecord))).record, Object.assign({}, endedRecord, { package: null }));

    // tuiRecord's package outcome: [name, record fields over endedRecord,
    // the record's package, packageError]. PackageReview.packageOutcome is
    // the judge and scripts/fixtures/pkg-review/failure-test.js holds its
    // rules; these rows hold that tuiRecord hands it the record's own run
    // and code, keeps an accepted outcome and keeps the record when the
    // judge refuses one.
    const checkFailed = { kind: "package-check-failed", manager: "pacman", helper: "paru", package: "ttfx", status: 1, retry: { originRun: "7-1", state: "available" } };
    const packageRows = [
        ["a record without the field", { code: 1 }, null, null],
        ["an outcome the judge accepts", { code: 1, package: checkFailed }, checkFailed, null],
        ["an available retry of another run", { code: 1, package: Object.assign({}, checkFailed, { retry: { originRun: "6-1", state: "available" } }) }, null, "retry-run"],
        ["a status that is not the record's code", { code: 2, package: checkFailed }, null, "status"],
    ];
    for (const [name, fields, wantPackage, wantError] of packageRows) {
        const r = ctx.tuiRecord(JSON.stringify(Object.assign({}, endedRecord, fields)));
        check("tuiRecord package: " + name, r.ok ? { code: r.record.code, package: r.record.package, packageError: r.packageError } : r.error, { code: fields.code, package: wantPackage, packageError: wantError });
    }

    // tuiRuns, tuiBusyKeys, tuiState and tuiRunDone over one set of records:
    // hello's first run ended, its second is running, update's run was
    // reaped and fix's first run ended before its second ended.
    const at = (s) => "2026-09-29T07:00:" + s + ".000Z";
    // rec is a record as tuiRecord returns it, with its package; recText the
    // record's text as the presenter writes it, which carries the field only
    // with an outcome.
    const rec = (key, run, state, code, started, ended, outcome) => ({ key: key, run: run, state: state, code: code, startedAt: at(started), endedAt: ended === null ? null : at(ended), window: win, package: outcome === undefined ? null : outcome });
    const recText = (record) => {
        const fields = Object.assign({}, record);
        if (fields.package === null) delete fields.package;
        return JSON.stringify(fields);
    };
    const set = [
        rec("acme.tui/hello", "1-1", "ended", 0, "01", "02"),
        rec("acme.tui/hello", "2-1", "running", null, "03", null),
        rec("acme.tui/update", "3-1", "running", null, "04", null),
        rec("acme.tui/update", "3-1", "ended", null, "04", "09"),
        rec("acme.other/fix", "4-1", "ended", 4, "04", "06"),
        rec("acme.other/fix", "5-1", "ended", 1, "05", "07"),
        rec("core/requirements-install", "6-1", "ended", 1, "05", "08", { kind: "package-failed", manager: "pacman", helper: null, status: 1 }),
    ];
    const runs = ctx.tuiRuns(set);
    check("tuiRuns: a key's live run is its running record", runs.keys["acme.tui/hello"].running.run, "2-1");
    check("tuiRuns: a key's ended run survives its next run's start", runs.keys["acme.tui/hello"].ended.run, "1-1");
    check("tuiRuns: a run with an ended record is not running", runs.keys["acme.tui/update"].running, null);
    check("tuiRuns: an ended record wins over its run's running one in either order", ctx.tuiRuns(set.slice().reverse()).keys["acme.tui/update"].running, null);
    check("tuiRuns: the ended run is the one that started last", runs.keys["acme.other/fix"].ended.run, "5-1");
    check("tuiRuns: a run reap ended late does not stand over a later run", ctx.tuiRuns([rec("acme.tui/hello", "9-1", "ended", 0, "10", "11"), rec("acme.tui/hello", "8-1", "ended", null, "08", "12")]).keys["acme.tui/hello"].ended.run, "9-1");
    check("tuiRuns: the live run is the one that started last", ctx.tuiRuns([rec("acme.tui/hello", "6-1", "running", null, "06", null), rec("acme.tui/hello", "8-1", "running", null, "08", null)]).keys["acme.tui/hello"].running.run, "8-1");
    check("tuiRuns: runs by id", Object.keys(runs.runs).sort(), ["1-1", "2-1", "3-1", "4-1", "5-1", "6-1"]);
    check("tuiRuns: no record, no key", ctx.tuiRuns([]), { runs: {}, keys: {} });
    check("tuiBusyKeys: running keys and launching keys, once each", ctx.tuiBusyKeys(runs, ["core/doctor", "acme.tui/hello"]), ["acme.tui/hello", "core/doctor"]);
    check("tuiBusyKeys: a key whose runs all ended is free", ctx.tuiBusyKeys(runs, []).indexOf("acme.tui/update"), -1);
    const auto = ["starting", "running", "ended"].map(state => {
        const row = rec("core/auto-update", "10-1", state, state === "ended" ? 0 : null, "08", state === "ended" ? "10" : null);
        row.window = { appId: "vgs-auto-update", title: "Auto update" };
        return ctx.tuiRecord(recText(row)).record;
    });
    for (const [records, state] of [
        [[auto[0]], "starting"],
        [[auto[1], auto[0]], "running"],
        [[auto[0], auto[1]], "running"],
        [[auto[2], auto[0], auto[1]], "ended"],
        [[auto[0], auto[1], auto[2]], "ended"]
    ]) {
        const restored = ctx.tuiRuns(records);
        const live = state !== "ended";
        check("Auto update restores " + state, restored.runs["10-1"].state, state);
        check("Auto update holds the restart gate at " + state, ctx.tuiBusyKeys(restored, []), live ? ["core/auto-update"] : []);
        check("Auto update resumes its lock wait at " + state, ctx.tuiWaitRuns(restored, []),
            live ? [{ key: "core/auto-update", run: "10-1" }] : []);
        check("Auto update holds the log gate at " + state, ctx.autoUpdateState(restored, []),
            { running: live, code: live ? null : 0, endedAt: live ? null : at("10"), startedAt: live ? at("08") : null, endedRun: live ? null : "10-1" });
    }
    check("tuiState: the plugin's own names, running and last ended", ctx.tuiState(runs, "acme.tui", ["hello", "update", "never"], []), {
        hello: { running: true, code: 0, endedAt: at("02") },
        update: { running: false, code: null, endedAt: at("09") },
        never: { running: false, code: null, endedAt: null },
    });
    check("tuiState: another plugin's keys stay its own", ctx.tuiState(runs, "acme.other", ["hello"], []), { hello: { running: false, code: null, endedAt: null } });
    // A launch whose run has no record listed yet is live: the listing can
    // drop a directory change, and the key is already busy (tuiBusyKeys).
    check("tuiState: a launch with no record yet is running", ctx.tuiState(runs, "acme.tui", ["never"], ["acme.tui/never"]), { never: { running: true, code: null, endedAt: null } });
    check("tuiState: a launch keeps the key's last ended run", ctx.tuiState(runs, "acme.tui", ["update"], ["acme.tui/update"]), { update: { running: true, code: null, endedAt: at("09") } });
    check("tuiState: another plugin's launch stays its own", ctx.tuiState(runs, "acme.other", ["hello"], ["acme.tui/hello"]), { hello: { running: false, code: null, endedAt: null } });
    // tuiStateNames: a plugin's file action adds the editor's name.
    const filing = (tui, action) => Object.assign(manifestWith(tui), { capabilities: ["tui", "status"], status: { notes: { type: "state", label: "Notes", action: action } } });
    check("tuiStateNames: the scripts alone without a file action", ctx.tuiStateNames(ctx.validateManifest(filing({ hello: hello }, { label: "Say hello", tui: "hello" }), "/p").manifest), ["hello"]);
    check("tuiStateNames: a file action adds the editor's name", ctx.tuiStateNames(ctx.validateManifest(filing({ hello: hello }, { label: "Open notes", file: "~/notes.md" }), "/p").manifest), ["hello", ctx.STATUS_FILE_TUI]);
    check("tuiStateNames: a file action on a manifest with no tui", ctx.tuiStateNames(ctx.validateManifest(filing(undefined, { label: "Open notes", file: "~/notes.md" }), "/p").manifest), ["edit"]);
    const editRuns = ctx.tuiRuns([rec("acme.tui/edit", "7-1", "ended", 0, "07", "08")]);
    check("tuiState: a file action's editor run ends in the plugin's state", ctx.tuiState(editRuns, "acme.tui", ["edit"], []), { edit: { running: false, code: 0, endedAt: at("08") } });
    check("tuiRunDone: an ended run answers its code", ctx.tuiRunDone(runs, "1-1"), { code: 0, reason: null, package: null });
    check("tuiRunDone: a failed run answers its code", ctx.tuiRunDone(runs, "5-1"), { code: 1, reason: null, package: null });
    check("tuiRunDone: a package run answers its outcome", ctx.tuiRunDone(runs, "6-1"), { code: 1, reason: null, package: { kind: "package-failed", manager: "pacman", helper: null, status: 1 } });
    check("tuiRunDone: a reaped run vanished", ctx.tuiRunDone(runs, "3-1"), { code: null, reason: "vanished", package: null });
    check("tuiRunDone: a running run answers nothing yet", ctx.tuiRunDone(runs, "2-1"), null);
    check("tuiRunDone: a run with no record answers nothing yet", ctx.tuiRunDone(runs, "9-1"), null);

    // tuiWaitRuns and tuiWaitOutcome: the QML owner starts a wait for a
    // launched run once the launcher exits 0, and for a running record read
    // after restart. Only this judge accepts the wait's stdout as a record.
    check("tuiWaitRuns: a launched run without an ended record gets a wait", ctx.tuiWaitRuns(runs, [{ key: "acme.tui/new", run: "9-1" }]), [{ key: "acme.tui/hello", run: "2-1" }, { key: "acme.tui/new", run: "9-1" }]);
    check("tuiWaitRuns: a launched run that already ended gets no wait", ctx.tuiWaitRuns(runs, [{ key: "acme.tui/hello", run: "1-1" }]), [{ key: "acme.tui/hello", run: "2-1" }]);
    check("tuiWaitRuns: a running record after restart gets a wait", ctx.tuiWaitRuns(runs, []), [{ key: "acme.tui/hello", run: "2-1" }]);
    const waitEnded = recText(rec("acme.tui/hello", "2-1", "ended", 7, "03", "08"));
    // The wanted waits as a wait finishes: this run's own, and for the gone
    // rows a later run of the same key's alone, after the listing showed
    // this run ended.
    const waited = [{ key: "acme.tui/hello", run: "2-1" }];
    const laterOnly = [{ key: "acme.tui/hello", run: "3-1" }];
    const goneLine = "vgshell-tui: refused: wait=acme.tui/hello run=2-1 reason=gone\n";
    check("tuiWaitOutcome: accepts one ended record for this run", ctx.tuiWaitOutcome("acme.tui/hello", "2-1", waited, { code: 0, status: 0 }, waitEnded + "\n", ""), { record: rec("acme.tui/hello", "2-1", "ended", 7, "03", "08"), logs: [] });
    check("tuiWaitOutcome: a vanished record is accepted", ctx.tuiWaitOutcome("acme.tui/hello", "2-1", waited, { code: 0, status: 0 }, recText(rec("acme.tui/hello", "2-1", "ended", null, "03", "08")) + "\n", ""), { record: rec("acme.tui/hello", "2-1", "ended", null, "03", "08"), logs: [] });
    check("tuiWaitOutcome: a failed wait is logged", ctx.tuiWaitOutcome("acme.tui/hello", "2-1", waited, { code: 1, status: 0 }, "", "vgshell-tui: refused: wait=acme.tui/hello run=2-1 reason=lock-unopenable\n"), { record: null, logs: ["tui: wait=acme.tui/hello run=2-1 reason=failed exit=1 status=0 vgshell-tui: refused: wait=acme.tui/hello run=2-1 reason=lock-unopenable"] });
    check("tuiWaitOutcome: a gone run no longer awaited is a normal end", ctx.tuiWaitOutcome("acme.tui/hello", "2-1", laterOnly, { code: 3, status: 0 }, "", goneLine), { record: null, logs: [] });
    check("tuiWaitOutcome: a gone run nothing awaits is a normal end", ctx.tuiWaitOutcome("acme.tui/hello", "2-1", [], { code: 3, status: 0 }, "", goneLine), { record: null, logs: [] });
    check("tuiWaitOutcome: a gone run still awaited is logged", ctx.tuiWaitOutcome("acme.tui/hello", "2-1", waited.concat(laterOnly), { code: 3, status: 0 }, "", goneLine), { record: null, logs: ["tui: wait=acme.tui/hello run=2-1 reason=gone vgshell-tui: refused: wait=acme.tui/hello run=2-1 reason=gone"] });
    check("tuiWaitOutcome: a gone run is matched by its key as well as its run", ctx.tuiWaitOutcome("acme.tui/hello", "2-1", [{ key: "acme.tui/other", run: "2-1" }], { code: 3, status: 0 }, "", goneLine), { record: null, logs: [] });
    check("tuiWaitOutcome: exit 3 from a crashed wait is a failure", ctx.tuiWaitOutcome("acme.tui/hello", "2-1", laterOnly, { code: 3, status: 1 }, "", ""), { record: null, logs: ["tui: wait=acme.tui/hello run=2-1 reason=failed exit=3 status=1 "] });
    check("tuiWaitOutcome: stdout must hold one line", ctx.tuiWaitOutcome("acme.tui/hello", "2-1", waited, { code: 0, status: 0 }, waitEnded + "\n" + waitEnded + "\n", ""), { record: null, logs: ["tui: wait=acme.tui/hello run=2-1 reason=stdout-lines count=2"] });
    check("tuiWaitOutcome: stdout must be a record", ctx.tuiWaitOutcome("acme.tui/hello", "2-1", waited, { code: 0, status: 0 }, "{ nope\n", "").logs[0].startsWith("tui: wait=acme.tui/hello run=2-1 reason=record is not JSON: "), true);
    check("tuiWaitOutcome: stdout must be this run's ended record", ctx.tuiWaitOutcome("acme.tui/hello", "2-1", waited, { code: 0, status: 0 }, recText(rec("acme.tui/hello", "2-2", "ended", 0, "03", "08")) + "\n", ""), { record: null, logs: ["tui: wait=acme.tui/hello run=2-1 reason=record-mismatch"] });
    check("tuiWaitOutcome: a running record is refused", ctx.tuiWaitOutcome("acme.tui/hello", "2-1", waited, { code: 0, status: 0 }, recText(rec("acme.tui/hello", "2-1", "running", null, "03", null)) + "\n", ""), { record: null, logs: ["tui: wait=acme.tui/hello run=2-1 reason=record-mismatch"] });
    const cancelled = { kind: "package-cancelled", manager: "pacman", status: 130 };
    check("tuiWaitOutcome: an ended record carries its package outcome", ctx.tuiWaitOutcome("core/requirements-install", "2-1", [], { code: 0, status: 0 }, recText(rec("core/requirements-install", "2-1", "ended", 130, "03", "08", cancelled)) + "\n", ""), { record: rec("core/requirements-install", "2-1", "ended", 130, "03", "08", cancelled), logs: [] });
    check("tuiWaitOutcome: a refused package outcome keeps the record and is logged", ctx.tuiWaitOutcome("core/requirements-install", "2-1", [], { code: 0, status: 0 }, JSON.stringify(Object.assign(rec("core/requirements-install", "2-1", "ended", 1, "03", "08"), { package: cancelled })) + "\n", ""), { record: rec("core/requirements-install", "2-1", "ended", 1, "03", "08"), logs: ["tui: wait=core/requirements-install run=2-1 package-outcome=unavailable reason=status"] });
    check("tuiWaitOutcome: a wait that never started is logged", ctx.tuiWaitOutcome("acme.tui/hello", "2-1", waited, null, "", ""), { record: null, logs: ["tui: wait=acme.tui/hello run=2-1 reason=unstarted"] });

    // tuiWaitRecordsKept: [name, listed, waited, the runs kept]. A1 and A2
    // are two runs of one key, A1 started first; B1 is another key's.
    const a1Running = rec("acme.tui/hello", "20-1", "running", null, "01", null);
    const a1Ended = rec("acme.tui/hello", "20-1", "ended", 0, "01", "02");
    const a2Ended = rec("acme.tui/hello", "21-1", "ended", 3, "03", "04");
    const b1Ended = rec("acme.tui/other", "22-1", "ended", 1, "02", "05");
    const keptRows = [
        ["a stale running record keeps its run's wait record beside a later run's", [a1Running], [a1Ended, a2Ended], ["20-1", "21-1"]],
        ["an older run the listing no longer holds is dropped", [], [a1Ended, a2Ended], ["21-1"]],
        ["a run whose ended record is listed is dropped", [a1Running, a1Ended], [a1Ended], []],
        ["the latest of each key is kept", [], [a2Ended, b1Ended], ["21-1", "22-1"]],
        ["no wait records keep nothing", [a1Running], [], []]
    ];
    for (const [name, listed, waited, want] of keptRows)
        check("tuiWaitRecordsKept: " + name, ctx.tuiWaitRecordsKept(listed, waited).map(r => r.run), want);
    check("tuiWaitRecordsKept: the stale run stays ended beside a later run", ctx.tuiRuns([a1Running].concat(ctx.tuiWaitRecordsKept([a1Running], [a1Ended, a2Ended]))).keys["acme.tui/hello"].running, null);

    // tuiWindow: [name, windows, the result].
    const w = (address, appId, title) => ({ address: address, appId: appId, title: title });
    const windowRows = [
        ["one window with the app-id and the title", [w("a1", "org.vgs.tui", "VGS · Hello"), w("b2", "org.vgs.tui", "VGS · Other")], { state: "found", address: "0xa1" }],
        ["an address that has its prefix", [w("0xa1", "org.vgs.tui", "VGS · Hello")], { state: "found", address: "0xa1" }],
        ["the title under another app-id", [w("a1", "org.vgs.tui.wide", "VGS · Hello")], { state: "none" }],
        ["the app-id under another title", [w("a1", "org.vgs.tui", "VGS · Hello!")], { state: "none" }],
        ["a match with no address yet", [w("", "org.vgs.tui", "VGS · Hello")], { state: "none" }],
        ["no window", [], { state: "none" }],
        ["two windows alike", [w("a1", "org.vgs.tui", "VGS · Hello"), w("b2", "org.vgs.tui", "VGS · Hello")], { state: "ambiguous", count: 2 }],
    ];
    for (const [name, windows, want] of windowRows)
        check("tuiWindow: " + name, ctx.tuiWindow(windows, win), want);

    const p = (address, pid, mapped = true) => ({ address, pid, mapped });
    const processWindowRows = [
        ["exact PID", [p("0xa1", 4711)], {}, { state: "found", address: "0xa1" }],
        ["terminal ancestor", [p("a1", 4511)], { 4711: 4611, 4611: 4511 }, { state: "found", address: "0xa1" }],
        ["nearest ancestor", [p("0xb2", 4511), p("0xa1", 4611)], { 4711: 4611, 4611: 4511 }, { state: "found", address: "0xa1" }],
        ["unmapped window ignored", [p("0xb2", 4711, false), p("0xa1", 4611)], { 4711: 4611 }, { state: "found", address: "0xa1" }],
        ["Ghostty same-PID ambiguity", [p("0xb2", 4511), p("0xa1", 4511)], { 4711: 4611, 4611: 4511 }, { state: "ambiguous", count: 2 }],
        ["ambiguity never falls back to a farther ancestor", [p("0xb2", 4611), p("0xa1", 4611), p("0xc3", 4511)], { 4711: 4611, 4611: 4511 }, { state: "ambiguous", count: 2 }],
        ["no mapped ancestor", [], { 4711: 1, 1: 0 }, { state: "none" }],
        ["missing process", [], {}, { state: "unread", error: "process-missing" }],
        ["ancestry cycle", [], { 4711: 4611, 4611: 4711 }, { state: "unread", error: "process-ancestry" }],
    ];
    for (const [name, windows, parents, want] of processWindowRows)
        check("tuiWindow process: " + name, ctx.tuiWindow(windows, { pid: 4711 }, parents), want);

    // tuiReapOutcome: [name, completion, stdout, stderr, log lines].
    const reapRows = [
        ["a reap that ended nothing", { code: 0, status: 0 }, "", "", []],
        ["a reap that ended two runs", { code: 0, status: 0 }, "reaped=acme.tui/hello run=2-1\nreaped=core/doctor run=3-1\n", "", [{ level: "info", text: "tui: reaped=acme.tui/hello run=2-1" }, { level: "info", text: "tui: reaped=core/doctor run=3-1" }]],
        ["a line no reap prints", { code: 0, status: 0 }, "reaped everything\n", "", [{ level: "error", text: "tui: reap=unparsed line=\"reaped everything\"" }]],
        ["a reap that failed on one record", { code: 1, status: 0 }, "reaped=core/doctor run=3-1\n", "vgshell-tui: refused: reap=/r/x reason=malformed\n", [{ level: "info", text: "tui: reaped=core/doctor run=3-1" }, { level: "error", text: "tui: reap=failed exit=1 status=0 vgshell-tui: refused: reap=/r/x reason=malformed" }]],
        ["a reap that crashed", { code: 0, status: 1 }, "", "", [{ level: "error", text: "tui: reap=failed exit=0 status=1 " }]],
        ["a reap that never started", null, "", "", [{ level: "error", text: "tui: reap=unstarted" }]],
    ];
    for (const [name, completion, stdout, stderr, want] of reapRows)
        check("tuiReapOutcome: " + name, ctx.tuiReapOutcome(completion, stdout, stderr), want);
}

suite(load(LOGIC), report);

// TuiRunner's focus reads the windows of Hyprland's reply, never
// Quickshell's Hyprland.toplevels, which can keep a closed window.
// windowsRead and
// windows run as TuiRunner.qml holds them, with the judge above, against a
// model that keeps a closed window of the same app-id and title; the
// control reads that model, as the runner once did.
const RUNNER = fs.readFileSync(path.join(CORE, "TuiRunner.qml"), "utf8");
const COMPOSITOR = fs.readFileSync(path.join(CORE, "Compositor.qml"), "utf8");
const SUMMON_HOST = fs.readFileSync(path.join(CORE, "..", "Hosts", "SummonHost.qml"), "utf8");
const SUMMON_POPUP = fs.readFileSync(path.join(CORE, "..", "Hosts", "SummonPopup.qml"), "utf8");
const TAILSCALE_BODY = fs.readFileSync(path.join(CORE, "..", "plugins", "vgs.tailscale", "TailscaleBody.qml"), "utf8");
const SSH_REPLY = load(path.join(CORE, "..", "Commons", "Reply.js"));
function runnerFunction(source, header) {
    const parts = source.split("    function " + header + " {\n");
    if (parts.length !== 2) throw new Error("TuiRunner function " + header + " occurs " + (parts.length - 1) + " times");
    return "function " + header + " {\n" + parts[1].split("\n    }\n")[0] + "\n}\n";
}

// Execute the shipped launcher and core request methods together. tmux and
// terminal are files in this suite's private PATH. Ancestry is synthetic;
// neither ps nor a compositor nor an ssh session starts in this proof.
function sshSuite(source, compositorSource, summonHostSource, logic, check) {
    const scratch = fs.mkdtempSync(path.join(os.tmpdir(), "tui-ssh-"));
    try {
        const stubs = path.join(scratch, "bin");
        fs.mkdirSync(stubs);
        const stub = (name, body) => fs.writeFileSync(path.join(stubs, name), "#!/bin/sh\n" + body + "\n", { mode: 0o700 });
        stub("tmux", 'case "$1" in\nhas-session) exit 0;;\nlist-clients) if [ "$ATTACHED" = 1 ]; then printf "4711\\n"; fi;;\nnew-window) printf "@7\\n";;\nselect-window) exit 0;;\n*) exit 91;;\nesac');
        stub("setsid", 'if [ "$1" = -f ] || [ "$1" = -w ]; then shift; fi\nexec "$@"');
        stub("xdg-terminal-exec", 'printf "launch\\n" >>"$TERMINAL_LOG"');
        const functions = ["provider(ctx)", "guarded(ctx, done, operation)", "ssh(name, host, done)", "sshFinished(process, stdout, stderr)",
            "sshParentsRead(pid, done, boundary, completion, text)", "sshFocusEnded(done, reason, detail)"]
            .map(header => runnerFunction(source, header)).join("");
        const focus = 'hl.dsp.focus({ window = "address:0xa1" })';
        const good = { code: 0, reason: null };
        const failed = reason => ({ code: null, reason });
        const rows = [
            ["attached", { attached: true }, 0, [focus], 1, good],
            ["attached minimized terminal", { attached: true, minimized: true }, 0, [load(path.join(CORE, "Dispatch.js")).revealFocusRequest("0xa1", true).request], 1, good],
            ["unattached", {}, 1, [], 0, good],
            ["attached with cached missing launcher", { attached: true, launcher: "missing" }, 0, [focus], 1, good],
            ["attached with unknown launcher", { attached: true, launcher: "unknown" }, 0, [focus], 1, good],
            ["terminal start proves launcher presence", { launcher: "unknown" }, 1, [], 0, good],
            ["unread process snapshot", { attached: true, parentsExit: 1 }, 0, [], 1, failed("focus-unread")],
            ["unread clients", { attached: true, windowError: true }, 0, [], 1, failed("focus-unread")],
            ["no terminal window", { attached: true, clients: [] }, 0, [], 1, failed("focus-none")],
            ["Ghostty windows share the terminal PID", { attached: true, clients: [
                { address: "0xa1", pid: 4511, mapped: true }, { address: "0xb2", pid: 4511, mapped: true }
            ] }, 0, [], 1, failed("focus-ambiguous")],
            ["focus admission refused", { attached: true, queueError: true }, 0, [], 1, failed("focus-failed")],
            ["focus dispatcher refused", { attached: true, dispatchReply: "refused" }, 0, [focus], 1, failed("focus-failed")],
            ["focus readback unread", { attached: true, readback: "bad" }, 0, [focus], 1, failed("focus-unread")],
            ["focus readback names another window", { attached: true, active: "0xb2", cause: "target-inactive" }, 0, [focus], 1, failed("focus-unconfirmed")],
            ["held registered layer with active target", { attached: true, layer: true, heldLayer: true, cause: "layer-held" }, 0, [focus], 1, failed("focus-unconfirmed")],
            ["absent registered layer with active target and unrelated bar", { attached: true, layer: true, releaseLayer: true }, 0, [focus], 1, good],
            ["unread layer enumeration with active target", { attached: true, readback: '{"address":"0xa1"}\n\n\n{"DP-1":{"levels":{}}}', cause: "layers-shape" }, 0, [focus], 1, failed("focus-unread")],
            ["popup native hide before focus cannot prove release", { attached: true, popup: true, nativeHideBeforeFocus: true, cause: "grab-release-unobservable" }, 0, [focus], 1, failed("focus-unconfirmed")],
            ["popup disposal preserves failure notification", { attached: true, popup: true, dispose: true, cause: "grab-release-unobservable" }, 0, [focus], 1, failed("focus-unconfirmed")],
        ];
        for (const [name, row, launches, focuses, lookups, done] of rows) {
            const terminalLog = path.join(scratch, "terminal-log");
            fs.writeFileSync(terminalLog, "");
            const calls = { focus: [], lookups: 0, done: [], jobs: [], notices: [], closes: 0, errors: [] };
            const lifetime = { active: true };
            // Consume the shipped popup's native-visibility handler and
            // normal hide methods. This proves local hide never becomes a
            // server popup-absence receipt, not Qt/Wayland delivery itself.
            const overlays = { grabs: 0, grabStarted() { this.grabs += 1; }, grabEnded() { this.grabs -= 1; } };
            const popup = vm.createContext({
                OverlayState: overlays, grabCounted: false, closing: false, backingWindowVisible: false,
                setMotion: () => { calls.closes += 1; }
            });
            vm.runInContext(["shareGrab(open)", "requestDismiss()"].map(header => runnerFunction(SUMMON_POPUP, header)).join(""), popup);
            const nativeHandler = SUMMON_POPUP.match(/^    onBackingWindowVisibleChanged: (.+)$/m);
            if (nativeHandler === null) throw new Error("popup native visibility handler missing");
            const nativeHide = () => {
                popup.backingWindowVisible = false;
                vm.runInContext(nativeHandler[1], popup);
            };
            if (row.popup) {
                popup.backingWindowVisible = true;
                vm.runInContext(nativeHandler[1], popup);
            }
            const screen = { name: "DP-1" };
            // The flyout is a summoned panel, the QML host's required kind.
            const host = vm.createContext({
                kind: "panel", PluginLogic: logic, openIds: row.popup ? ["acme.flyout"] : [],
                instances: { "acme.flyout": {} }, requests: { "acme.flyout": { anchored: true, screen } },
                closers: { "acme.flyout": popup.requestDismiss }, drop: () => { throw new Error("anchored popup bypassed normal hide"); }
            });
            vm.runInContext(["hide(id)", "yieldToWindow(screen)"].map(header => runnerFunction(summonHostSource, header)).join(""), host);
            let releaseLayer = null;
            const compositor = vm.createContext({
                Dispatch: load(path.join(CORE, "Dispatch.js")), Hyprland: { usingLua: true },
                Quickshell: { processId: 8111, screens: [screen] }, OverlayState: overlays, keyboardLayers: [], revealing: null,
                Qt: { callLater: callback => calls.jobs.push(callback) }, focusedScreen: () => screen,
                readWindows: callback => calls.jobs.push(() => callback({ ok: true,
                    clients: [{ address: "0xa1", mapped: true, monitor: 1,
                        workspace: row.minimized ? { type: "special", name: "special:vgs-away" } : { type: "normal", name: "1" } }], monitors: [{ id: 1, name: screen.name }] })),
                Plugins: { yieldToWindow: output => {
                    host.yieldToWindow(output);
                    if (row.releaseLayer) releaseLayer();
                    if (row.dispose) calls.jobs.push(() => { nativeHide(); lifetime.active = false; });
                } },
                enqueueRequest: (request, callback) => {
                    if (!request.ok) return request.error;
                    if (row.queueError) return "refused: dispatch-queue=full";
                    calls.focus.push(request.request);
                    calls.jobs.push(() => callback(row.dispatchReply || "ok"));
                    return "ok";
                },
                enqueue: (argv, callback) => {
                    const roots = row.heldLayer ? [{ namespace: "vgs:overlay", pid: 8111 }] : [{ namespace: "vgs:bar", pid: 8111 }];
                    calls.jobs.push(() => callback(row.readback || JSON.stringify({ address: row.active || "0xa1" })
                        + "\n\n\n" + JSON.stringify({ "DP-1": { levels: { "0": [], "1": [], "2": roots, "3": [] } } })));
                    return "ok";
                },
            });
            compositor.root = compositor;
            vm.runInContext(["focusBoundary()", "focusWindow(address, boundary, done)", "keyboardLayer(namespace)", "layersGone()"]
                .map(header => runnerFunction(compositorSource, header)).join(""), compositor);
            if (row.layer) releaseLayer = compositor.keyboardLayer("vgs:overlay");
            const sandbox = vm.createContext({
                Logic: logic, launcher: row.launcher || "present", launching: [],
                coreBin: BIN, console: { error: line => calls.errors.push(line) }, notificationHub: {}, Reply: SSH_REPLY,
                Notifier: { send: (ctx, app, options) => { calls.notices.push(options); return "ok"; } },
                runner: () => ({ launcher: row.launcher || "present", busy: [], run: "9-1" }),
                Compositor: {
                    focusBoundary: compositor.focusBoundary,
                    readWindows: callback => calls.jobs.push(() => {
                        if (row.nativeHideBeforeFocus) nativeHide();
                        callback(row.windowError ? { ok: false, error: "refused: windows=read-failed" }
                            : { ok: true, clients: row.clients || [{ address: "0xa1", pid: 4511, mapped: true }] });
                    }),
                    focusWindow: compositor.focusWindow,
                },
            });
            sandbox.root = sandbox;
            sandbox.sshLauncherComponent = {
                createObject: () => ({
                    destroy() {},
                    set running(value) {
                        if (!value) return;
                        const child = spawnSync("/usr/bin/bash", this.command, {
                            cwd: scratch, timeout: 10000, encoding: "utf8",
                            env: { PATH: stubs + ":/usr/bin:/bin", HOME: scratch, TMPDIR: scratch,
                                XDG_RUNTIME_DIR: scratch, XDG_CONFIG_HOME: scratch, XDG_STATE_HOME: scratch,
                                VGS_TEST_RUN: "1", TMUX_TMPDIR: scratch, LANG: "C",
                                ATTACHED: row.attached ? "1" : "0", TERMINAL_LOG: terminalLog },
                        });
                        if (child.error || child.signal) throw new Error("ssh fixture failed: " + (child.error || child.signal));
                        this.completion = { code: child.status, status: 0 };
                        sandbox.sshFinished(this, child.stdout, child.stderr);
                    },
                }),
            };
            sandbox.sshParentsComponent = {
                createObject: () => ({
                    set running(value) {
                        if (!value) return;
                        calls.lookups += 1;
                        sandbox.sshParentsRead(this.pid, this.done, this.focusBoundary, { code: row.parentsExit || 0, status: 0 },
                            "4711 4611\n4611 4511\n4511 1\n1 0\n");
                    },
                }),
            };
            vm.runInContext(functions, sandbox);
            const answer = sandbox.provider(lifetime).ssh("attic-nas", "nas.example", value => calls.done.push(value));
            while (calls.jobs.length > 0) calls.jobs.shift()();
            check("TuiRunner ssh integrated: " + name, {
                answer, launches: fs.readFileSync(terminalLog, "utf8").split("\n").filter(Boolean).length,
                focus: calls.focus, lookups: calls.lookups, done: calls.done, launching: sandbox.launching.length,
                launcher: sandbox.launcher, notices: calls.notices.length, closes: calls.closes,
                causes: calls.errors.flatMap(line => { const cause = /\bcause=([a-z-]+)/.exec(line); return cause === null ? [] : [cause[1]]; }),
            }, { answer: "ok", launches, focus: focuses, lookups, done: row.dispose ? [] : [done], launching: 0,
                launcher: row.attached ? row.launcher || "present" : "present",
                notices: done.reason === null ? 0 : 1, closes: row.popup ? 1 : 0,
                causes: row.cause ? [row.cause] : [] });
        }
    } finally {
        fs.rmSync(scratch, { recursive: true, force: true });
    }
}
sshSuite(RUNNER, COMPOSITOR, SUMMON_HOST, load(LOGIC), report);
for (const [name, source, needle, replacement, target, reddens] of [
    ["reuse focuses before success", RUNNER, "reader.running = true;", 'root.sshFocusEnded(done, null, "");', "runner"],
    ["focus requires truthful release and active readback", COMPOSITOR,
        'done(Dispatch.focusWindowState(text, address, namespaces.concat(root.keyboardLayers.map(layer => layer.namespace)),\n                        Quickshell.processId, unobservableGrab || OverlayState.grabs > 0));',
        'done({ ok: true });', "compositor"],
    ["reuse does not prove launcher presence", RUNNER,
        'if (result.kind === "launched" || (result.kind === "failed" && result.done.reason !== "launcher-reply"))',
        "if (true)", "runner"],
    ["focus refusal survives caller disposal", RUNNER, 'Notifier.send({ id: "core" }, "VGS", {',
        '((ctx, app, options, hub) => "ok")({ id: "core" }, "VGS", {', "runner"],
    ["a window yield hides an anchored popup", SUMMON_HOST, "(request.anchored || request.screen === screen)",
        "(!request.anchored && request.screen === screen)", "summon host",
        ["popup native hide before focus cannot prove release", "popup disposal preserves failure notification"]],
]) {
    report("control: " + name + " needle", source.split(needle).length - 1, 1);
    const red = [];
    sshSuite(target === "runner" ? source.replace(needle, replacement) : RUNNER,
        target === "compositor" ? source.replace(needle, replacement) : COMPOSITOR,
        target === "summon host" ? source.replace(needle, replacement) : SUMMON_HOST,
        load(LOGIC), (row, got, want) => { if (JSON.stringify(got) !== JSON.stringify(want)) red.push(row); });
    report("control: " + name + " detects the defect", red.length > 0, true);
    if (reddens) report("control: " + name + " fails its rows", red, reddens.map(row => "TuiRunner ssh integrated: " + row));
}

// The caller delegates all typed SSH failures to the shared reply owner;
// it must not label focus refusal as a failed new-terminal launch.
function sshCallerSuite(source, check) {
    for (const reason of ["focus-unread", "focus-none", "focus-ambiguous", "focus-failed", "focus-unconfirmed"]) {
        const replies = [];
        vm.runInNewContext(runnerFunction(source, "connectEnded(end)") + "connectEnded(end);", {
            end: { code: null, reason }, console: { warn() {} },
            Reply: { line: reply => { replies.push(reply); return "message"; } }
        });
        check("Tailscale SSH failure uses the shared category: " + reason, replies, ["refused: tui=core/ssh reason=" + reason]);
    }
}
sshCallerSuite(TAILSCALE_BODY, report);
const sshCallerNeedle = 'localProblem = Reply.line("refused: tui=core/ssh reason=" + end.reason);';
report("control: SSH caller category needle", TAILSCALE_BODY.split(sshCallerNeedle).length - 1, 1);
let sshCallerRed = 0;
sshCallerSuite(TAILSCALE_BODY.replace(sshCallerNeedle, 'localProblem = "terminal-open";'),
    (name, got, want) => { if (JSON.stringify(got) !== JSON.stringify(want)) sshCallerRed += 1; });
report("control: wrong-cause SSH caller mapping is detected", sshCallerRed > 0, true);

function runnerSuite(source, logic, check) {
    const win = { appId: "org.vgs.tui", title: "VGS · Hello" };
    const client = (address, appClass, title) => ({ address: address, class: appClass, title: title, mapped: true });
    const focused = state => {
        const calls = { reveal: [], reaps: 0, logs: [] };
        vm.runInNewContext(runnerFunction(source, "windowsRead(key, window, state)") + runnerFunction(source, "windows(clients)")
            + "windowsRead(\"acme.tui/hello\", window, state);", {
            Logic: logic, window: win, state: state, JSON: JSON, Error: Error, String: String,
            Hyprland: { toplevels: { values: [{ address: "dead", title: win.title, wayland: null, lastIpcObject: { class: win.appId } },
                { address: "a1", title: win.title, wayland: { appId: win.appId }, lastIpcObject: { class: win.appId } }] } },
            Compositor: { reveal: (addresses, awaitSender) => { calls.reveal.push(addresses); return "ok"; } },
            recordStore: { reap: () => { calls.reaps += 1; } },
            console: { warn: text => calls.logs.push(text), error: text => calls.logs.push(text) },
        });
        return { reveal: calls.reveal, reaps: calls.reaps, logs: calls.logs.length };
    };
    // rows: [name, Hyprland's reply, what the focus does]
    const rows = [
        ["the run's one window in the reply is brought into view", { ok: true, clients: [client("0xa1", win.appId, win.title), client("0xb2", win.appId, "VGS · Other")] }, { reveal: [["0xa1"]], reaps: 0, logs: 0 }],
        ["no window in the reply looks for dead runs", { ok: true, clients: [] }, { reveal: [], reaps: 1, logs: 1 }],
        ["a failed read moves nothing and logs", { ok: false, error: "refused: windows=read-failed windows=failed status=1" }, { reveal: [], reaps: 0, logs: 1 }],
    ];
    for (const [name, state, want] of rows) check("TuiRunner focus: " + name, focused(state), want);
}
runnerSuite(RUNNER, load(LOGIC), report);
{
    const reader = "        return clients.map(client => ({ address: String(client.address), appId: String(client[\"class\"]), title: String(client.title) }));";
    const model = "        return Hyprland.toplevels.values.map(t => ({ address: t.address, appId: t.wayland ? t.wayland.appId : t.lastIpcObject.class, title: t.title }));";
    report("control: TuiRunner's window reader occurs once", RUNNER.split(reader).length - 1, 1);
    let red = 0;
    try {
        runnerSuite(RUNNER.replace(reader, () => model), load(LOGIC), (name, got, want) => { if (JSON.stringify(got) !== JSON.stringify(want)) red += 1; });
    } catch (e) {
        red += 1;
    }
    report("control: the focus rows fail when the runner reads Hyprland.toplevels", red > 0, true);
}

// stateOf, as TuiRunner.qml holds it, reads a launch live before the
// listing shows any record of its run; the control drops the launches.
function stateSuite(source, logic, check) {
    const read = (pending, runs) => vm.runInNewContext(runnerFunction(source, "stateOf(ctx)") + "stateOf(ctx);", {
        Logic: logic, pending: pending, recordStore: { runs: runs }, frozen: value => value,
        ctx: { id: "acme.tui", manifest: { tui: { hello: {} } } },
    });
    check("TuiRunner state: a launch with no record yet reads running", read([{ key: "acme.tui/hello", run: "9-1" }], logic.tuiRuns([])).hello.running, true);
    check("TuiRunner state: no launch and no record reads idle", read([], logic.tuiRuns([])).hello.running, false);
}
stateSuite(RUNNER, load(LOGIC), report);
{
    const needle = "Logic.tuiStateNames(ctx.manifest), pending.map(p => p.key))";
    report("control: TuiRunner's state passes its launches once", RUNNER.split(needle).length - 1, 1);
    let red = 0;
    stateSuite(RUNNER.replace(needle, () => "Logic.tuiStateNames(ctx.manifest), [])"), load(LOGIC), (name, got, want) => { if (JSON.stringify(got) !== JSON.stringify(want)) red += 1; });
    report("control: the state rows fail when the runner drops its launches", red > 0, true);
}

// TuiRunner's run and runFor share one judge, request, with the plugin's
// missing commands: a script that lacks one raises the notice for the
// commands it lacks, holding the request, and the notice's resume starts the
// same script with the same arguments and `done`. run, runFor, request,
// resume and unstarted run as TuiRunner.qml holds them, and TuiRecords'
// handOver as that file holds it, with the judge above, against stand-ins
// for Registry, Notices and the launcher. The instance's snapshot and the
// registered manifest carry different revisions, so the started --dir
// names the one a request ran from.
const RECORDS = fs.readFileSync(path.join(CORE, "TuiRecords.qml"), "utf8");
const JARVIS = path.join(__dirname, "..", "shell", "plugins", "vgs.jarvis", "manifest.json");
function requestSuite(source, logic, check) {
    const judged = (raw, revision) => {
        const result = logic.validateManifest(raw, "/q");
        if (!result.ok) throw new Error("request fixture refused: " + result.error);
        return Object.assign({ __revision: revision }, logic.requirementOwner(result.manifest, { nvidia: { state: "present" } }));
    };
    const needingRaw = Object.assign(manifestWith({
        sync: { script: "tui/sync.sh", title: "Sync", requires: ["acme-sync"] },
    }), { id: "acme.req", requirements: [{ command: "acme-sync", purpose: "Syncs" }, { command: "acme-other", purpose: "Others" }] });
    const jarvisRaw = JSON.parse(fs.readFileSync(JARVIS, "utf8"));
    const plugins = {
        "acme.req": { live: judged(needingRaw, "r3"), registered: judged(needingRaw, "r9") },
        "vgs.jarvis": { live: judged(jarvisRaw, "j3"), registered: judged(jarvisRaw, "j9") },
    };
    const functions = ["run(ctx, name, args, done)", "runFor(id, name, args, ctx, done)", "request(id, manifest, held)", "recordStarted(launch, args)", "resume(id, held)", "unstarted(held)"]
        .map(header => runnerFunction(source, header)).join("")
        + ["handOver(id, done, result)", "frozen(value)"].map(header => runnerFunction(RECORDS, header)).join("")
        + "const recordStore = { handOver: handOver };\n";
    // STEPS run in order in one context, each [missing commands, busy keys,
    // call]; a call reads `captured`, the request the last notice held.
    const scenario = (id, steps) => {
        const seen = { notices: [], started: [], ends: [] };
        const done = result => seen.ends.push(Object.isFrozen(result) ? result : "unfrozen");
        const ctx = { id: id, manifest: plugins[id].live, active: true };
        const gone = { id: id, manifest: plugins[id].live, active: false };
        let missing = [];
        let busy = [];
        const sandbox = vm.createContext({
            Logic: logic, JSON: JSON, Error: Error, Object: Object, ctx: ctx, gone: gone, done: done, captured: null, startedArgs: {},
            console: { error: text => seen.ends.push("logged: " + text) },
            Registry: { isEnabled: () => true, sourceDir: "/run/src", manifests: { [id]: plugins[id].registered } },
            Notices: {
                missingOf: () => missing,
                raiseHeld: (owner, commands, held) => {
                    seen.notices.push([owner, commands, held.name, held.args]);
                    sandbox.captured = held;
                    return "ok";
                },
            },
            runner: () => ({ launcher: "present", busy: busy, run: "7-1" }),
            start: (launch, startCtx, startDone) => {
                if (!launch.ok) return launch.answer;
                seen.started.push({ dir: launch.argv[launch.argv.indexOf("--dir") + 1], script: launch.argv.slice(launch.argv.indexOf("--") + 1), done: startDone === done });
                return "ok";
            },
        });
        vm.runInContext(functions, sandbox);
        const answers = steps.map(([stepMissing, stepBusy, call]) => {
            missing = stepMissing;
            busy = stepBusy;
            return vm.runInContext(call, sandbox);
        });
        return { answers: answers, notices: seen.notices, started: seen.started, ends: seen.ends };
    };
    const held = owner => "{ name: \"sync\", args: [\"/file\"], ctx: " + owner + ", done: done }";
    const sync = (dir, done) => ({ dir: "/run/src/" + dir, script: ["tui/sync.sh", "/file"], done: done });
    const unstarted = { code: null, reason: "unstarted", package: null };
    // rows: [name, plugin id, steps, what the steps answer, the notices
    // raised as [id, commands, held name, held args], the starts, the ends]
    const rows = [
        ["run of a script whose required command is missing raises the notice for it alone", "acme.req",
            [[["acme-sync", "acme-other"], [], "run(ctx, \"sync\", [\"/file\"], done)"]],
            { answers: ["ok"], notices: [["acme.req", ["acme-sync"], "sync", ["/file"]]], started: [], ends: [] }],
        ["run of a script whose commands are present starts it from its instance's snapshot", "acme.req",
            [[["acme-other"], [], "run(ctx, \"sync\", [\"/file\"], done)"]],
            { answers: ["ok"], notices: [], started: [sync("r3", true)], ends: [] }],
        ["runFor of a script whose required command is missing holds a request no instance made", "acme.req",
            [[["acme-sync"], [], "runFor(\"acme.req\", \"sync\", [])"]],
            { answers: ["ok"], notices: [["acme.req", ["acme-sync"], "sync", []]], started: [], ends: [] }],
        ["runFor with a row's id starts the script with that id as its one argument", "acme.req",
            [[[], [], "runFor(\"acme.req\", \"sync\", [\"/file\"])"]],
            { answers: ["ok"], notices: [], started: [sync("r9", false)], ends: [] }],
        ["a scoped manager action uses the target's registered snapshot", "acme.req",
            [[[], [], "runFor(\"acme.req\", \"sync\", [\"/file\"], ctx, done)"]],
            { answers: ["ok"], notices: [], started: [sync("r9", true)], ends: [] }],
        ["a scoped manager action held for tools resumes the target manifest", "acme.req",
            [[["acme-sync"], [], "runFor(\"acme.req\", \"sync\", [\"/file\"], ctx, done)"], [[], [], "resume(\"acme.req\", captured)"]],
            { answers: ["ok", "ok"], notices: [["acme.req", ["acme-sync"], "sync", ["/file"]]], started: [sync("r9", true)], ends: [] }],
        ["a core-owned manager request keeps its callback through prerequisite installation", "acme.req",
            [[["acme-sync"], [], "request(\"acme.req\", Registry.manifests[\"acme.req\"], { name: \"sync\", args: [\"/file\"], ctx: null, done: done, current: () => true })"], [[], [], "resume(\"acme.req\", captured)"]],
            { answers: ["ok", "ok"], notices: [["acme.req", ["acme-sync"], "sync", ["/file"]]], started: [sync("r9", true)], ends: [] }],
        ["a superseded core request starts no script after prerequisite installation", "acme.req",
            [[["acme-sync"], [], "request(\"acme.req\", Registry.manifests[\"acme.req\"], { name: \"sync\", args: [\"/file\"], ctx: null, done: done, current: () => true })"], [[], [], "captured.current = () => false; resume(\"acme.req\", captured)"]],
            { answers: ["ok", "refused: tui=sync reason=superseded"], notices: [["acme.req", ["acme-sync"], "sync", ["/file"]]], started: [], ends: [unstarted] }],
        ["runFor of a status action with no argument starts the script alone", "acme.req",
            [[[], [], "runFor(\"acme.req\", \"sync\", undefined)"]],
            { answers: ["ok"], notices: [], started: [{ dir: "/run/src/r9", script: ["tui/sync.sh"], done: false }], ends: [] }],
        // A run is keyed by its script whatever its arguments: a second
        // row's press while the first row's window is open shows that
        // window and answers a refusal, never `ok`; the same row's press
        // again answers `ok`.
        ["runFor of another row while the first row's run is live answers busy-other", "acme.req",
            [[[], [], "runFor(\"acme.req\", \"sync\", [\"/a\"])"], [[], ["acme.req/sync"], "runFor(\"acme.req\", \"sync\", [\"/b\"])"]],
            { answers: ["ok", "refused: tui=sync reason=busy-other"], notices: [], started: [{ dir: "/run/src/r9", script: ["tui/sync.sh", "/a"], done: false }], ends: [] }],
        ["runFor of the same row while its run is live shows that window", "acme.req",
            [[[], [], "runFor(\"acme.req\", \"sync\", [\"/a\"])"], [[], ["acme.req/sync"], "runFor(\"acme.req\", \"sync\", [\"/a\"])"]],
            { answers: ["ok", "ok"], notices: [], started: [{ dir: "/run/src/r9", script: ["tui/sync.sh", "/a"], done: false }], ends: [] }],
        ["runFor with no argument of a live run this shell did not start shows its window", "acme.req",
            [[[], ["acme.req/sync"], "runFor(\"acme.req\", \"sync\", undefined)"]],
            { answers: ["ok"], notices: [], started: [], ends: [] }],
        ["runFor of a row while a run this shell did not start is live answers busy-other", "acme.req",
            [[[], ["acme.req/sync"], "runFor(\"acme.req\", \"sync\", [\"/a\"])"]],
            { answers: ["refused: tui=sync reason=busy-other"], notices: [], started: [], ends: [] }],
        ["runFor of a row id tuiArgsValid refuses starts nothing", "acme.req",
            [[[], [], "runFor(\"acme.req\", \"sync\", [\"\"])"]],
            { answers: ["refused: tui=sync reason=args"], notices: [], started: [], ends: [] }],
        ["resume of the request run held starts the same script, arguments and done", "acme.req",
            [[["acme-sync"], [], "run(ctx, \"sync\", [\"/file\"], done)"], [[], [], "resume(\"acme.req\", captured)"]],
            { answers: ["ok", "ok"], notices: [["acme.req", ["acme-sync"], "sync", ["/file"]]], started: [sync("r3", true)], ends: [] }],
        ["resume of a live instance's request runs its snapshot", "acme.req",
            [[[], [], "resume(\"acme.req\", " + held("ctx") + ")"]],
            { answers: ["ok"], notices: [], started: [sync("r3", true)], ends: [] }],
        ["resume of a gone instance's request runs the registered manifest without its done", "acme.req",
            [[[], [], "resume(\"acme.req\", " + held("gone") + ")"]],
            { answers: ["ok"], notices: [], started: [sync("r9", false)], ends: [] }],
        ["resume whose start is refused ends its done as unstarted, frozen", "acme.req",
            [[[], ["acme.req/sync"], "resume(\"acme.req\", " + held("ctx") + ")"]],
            { answers: ["refused: tui=sync reason=busy-other"], notices: [], started: [], ends: [unstarted] }],
        ["resume of a gone instance's request whose start is refused ends nothing", "acme.req",
            [[[], ["acme.req/sync"], "resume(\"acme.req\", " + held("gone") + ")"]],
            { answers: ["refused: tui=sync reason=busy-other"], notices: [], started: [], ends: [] }],
        ["a done that throws on unstarted is logged, not passed to the caller", "acme.req",
            [[[], ["acme.req/sync"], "resume(\"acme.req\", { name: \"sync\", args: [], ctx: ctx, done: () => { throw new Error(\"boom\"); } })"]],
            { answers: ["ok"], notices: [], started: [], ends: ["logged: capabilities: tui done of acme.req threw: boom"] }],
        ["Jarvis's task view lacking tmux and copilot asks for tmux alone, and resumes once tmux is found", "vgs.jarvis",
            [[["tmux", "copilot"], [], "run(ctx, \"task-view\", [\"task-1\"], done)"], [["copilot"], [], "resume(\"vgs.jarvis\", captured)"]],
            { answers: ["ok", "ok"], notices: [["vgs.jarvis", ["tmux"], "task-view", ["task-1"]]],
                started: [{ dir: "/run/src/j3", script: [plugins["vgs.jarvis"].live.tui["task-view"].script, "task-1"], done: true }], ends: [] }],
    ];
    for (const [name, id, steps, want] of rows) check("TuiRunner request: " + name, scenario(id, steps), want);
    // The notice the core raises for Jarvis's held task view lists and
    // requires tmux alone, as an offer of tmux would, not the optional
    // copilot it also lacks.
    const jarvis = plugins["vgs.jarvis"].live;
    const notice = r => [r.answer, r.commands, r.required];
    check("TuiRunner request: Jarvis's held task view notice lists and requires tmux alone",
        [notice(logic.noticeHeld(jarvis, ["tmux", "copilot"], {}, ["tmux"])), notice(logic.noticeRequest(jarvis, ["tmux", "copilot"], {}, "offered", ["tmux"]))],
        [["ok", ["tmux"], ["tmux"]], ["ok", ["tmux"], ["tmux"]]]);
}
requestSuite(RUNNER, load(LOGIC), report);
{
    const judged = "Notices.missingOf(id)";
    report("control: TuiRunner's request reads the missing commands once", RUNNER.split(judged).length - 1, 1);
    let red = 0;
    try {
        requestSuite(RUNNER.replace(judged, () => "[]"), load(LOGIC), (name, got, want) => { if (JSON.stringify(got) !== JSON.stringify(want)) red += 1; });
    } catch (e) {
        red += 1;
    }
    report("control: the request rows fail when run skips the requirement judge", red > 0, true);
}
// Each control drops one part of the busy-other rule from a copy of
// TuiRunner: runFor reading a busy key as `ok` whatever its arguments, and
// request recording no arguments of the run it starts.
for (const [label, needle, replacement] of [
    ["core callback is dropped after prerequisites", "held.ctx === null ? held : { name: held.name, args: held.args, ctx: null, done: undefined }", "{ name: held.name, args: held.args, ctx: null, done: undefined }"],
    ["superseded prerequisite request starts a new script", "if (held.current !== undefined && !held.current()) {", "if (false) {"],
    ["runFor reads every busy key as its own window", "return Logic.tuiArgsShownAnswer(Logic.tuiOwnKey(id, name), name, answer, args, startedArgs);", "return Logic.tuiShownAnswer(name, answer);"],
    ["request records no started arguments", "        recordStarted(launch, held.args);\n", ""]
]) {
    report("control: " + label + ": the text to replace occurs once", RUNNER.split(needle).length - 1, 1);
    let red = 0;
    try {
        requestSuite(RUNNER.replace(needle, () => replacement), load(LOGIC), (name, got, want) => { if (JSON.stringify(got) !== JSON.stringify(want)) red += 1; });
    } catch (e) {
        red += 1;
    }
    report("control: the request rows fail when " + label, red > 0, true);
}

// TuiRunner's edit and editFor share one route, openPath: a file is read by
// `gio info` and opens by its content type, a text file in the core editor,
// keyed `core/edit` or the plugin's `<id>/edit`, any other file in its
// default application, and a path gio finds nothing at opens nothing and
// answers `reason=missing` to the caller's `done`. A request for another
// file while the editor is live answers busy-other while it raises the
// live one, so a notice card that leaves on `ok` stays; a folder path opens
// in the file manager only once `test -d` finds a folder there, since gio
// drops the trailing `/` and opens a file in its default application.
// showInFolder checks the parent and adds the saved file to that launch.
// The TuiRunner.qml methods run with the judge above and stand-ins for the
// launcher, the folder check, the file read and runDetached.
function editSuite(source, logic, check) {
    const functions = ["provider(ctx)", "edit(path, line, done)", "editFor(id, path)", "guarded(ctx, done, operation)", "openPath(path, line, owner, done)", "openEditor(route, owner)",
        "fileKind(completion, output, errors)", "fileProbed(probe, completion, output, errors)", "recordStarted(launch, args)",
        "showInFolder(file)", "openFolder(path, done, showFile)", "folderChecked(path, completion, done, showFile)"]
        .map(header => runnerFunction(source, header)).join("");
    // STEPS run in order in one context, each [busy keys, call, the end of
    // the check the call starts: a folder check's { code, status }, a file
    // read's { completion, output }, null for one that never started].
    const scenario = steps => {
        const seen = { started: [], checks: [], probes: [], opened: [], done: [], logs: 0 };
        let busy = [];
        let end = null;
        const sandbox = vm.createContext({
            Logic: logic, JSON: JSON, Object: Object, Error: Error, startedArgs: {}, root: {}, coreBin: "/vgs/bin",
            Paths: { home: "/home/me", configHome: "/home/me/.config" },
            DesktopLaunch: { open: target => ["gio", "open", target] },
            Capabilities: { runDetached: argv => { seen.opened.push(argv); return "ok"; } },
            console: { warn: () => { seen.logs += 1; }, error: () => { seen.logs += 1; } },
            finished: answer => seen.done.push(answer),
            ctxLive: { active: true },
            ctxDead: { active: false },
            runner: () => ({ launcher: "present", busy: busy, run: "7-1" }),
            start: launch => {
                if (!launch.ok) return launch.answer;
                seen.started.push([launch.key, launch.argv.slice(launch.argv.indexOf("--") + 3)]);
                return "ok";
            },
            folderCheckComponent: {
                createObject: (parent, props) => {
                    seen.checks.push(props.path);
                    const process = Object.assign({}, props);
                    Object.defineProperty(process, "running", { set: () => sandbox.folderChecked(process.path, end, process.done, process.showFile) });
                    return process;
                },
            },
            fileProbeComponent: {
                createObject: (parent, props) => {
                    seen.probes.push(props.path);
                    const process = Object.assign({}, props);
                    Object.defineProperty(process, "running", { set: () => sandbox.fileProbed(process, end.completion, end.output, end.errors) });
                    return process;
                },
            },
        });
        vm.runInContext(functions, sandbox);
        sandbox.root.showInFolder = sandbox.showInFolder;
        sandbox.tui = sandbox.provider(sandbox.ctxLive);
        const answers = steps.map(([stepBusy, call, stepEnd]) => {
            busy = stepBusy;
            end = stepEnd;
            return vm.runInContext(call, sandbox);
        });
        return { answers: answers, started: seen.started, checks: seen.checks, probes: seen.probes, opened: seen.opened, done: seen.done, logs: seen.logs };
    };
    const folder = { code: 0, status: 0 };
    const notFolder = { code: 1, status: 0 };
    // What `gio info -a standard::type,standard::content-type` prints for a
    // file of content type TYPE, a folder with KIND "2".
    const info = (type, kind) => ({ completion: { code: 0, status: 0 }, output: "type: regular\nuri: file:///x\nattributes:\n  standard::type: " + (kind || "1") + "\n  standard::content-type: " + type + "\n" });
    const gone = { completion: { code: 2, status: 0 }, output: "", errors: "gio: file:///x: Error when getting information for file \u201c/x\u201d: No such file or directory" };
    const denied = { completion: { code: 2, status: 0 }, output: "", errors: "gio: file:///x: Error when getting information for file \u201c/x\u201d: Permission denied" };
    const unstarted = { completion: null, output: "", errors: "" };
    const none = { started: [], checks: [], probes: [], opened: [], done: [], logs: 0 };
    const want = fields => Object.assign({ answers: [] }, none, fields);
    const a = "/home/me/.config/hypr/a.lua";
    // rows: [name, steps, what the steps answer, start, check and open]
    const rows = [
        ["edit of a text file starts the core editor on it once gio read it", [[[], "edit(\"hypr/a.lua\", 3, finished)", info("text/x-lua")]],
            want({ answers: ["ok"], probes: [a], started: [["core/edit", ["hypr/a.lua", "3"]]], done: ["ok"] })],
        ["edit of a PDF opens it in its default application", [[[], "edit(\"/home/me/Docs/a.pdf\", undefined, finished)", info("application/pdf")]],
            want({ answers: ["ok"], probes: ["/home/me/Docs/a.pdf"], opened: [["gio", "open", "/home/me/Docs/a.pdf"]], done: ["ok"] })],
        ["edit of a spreadsheet opens it in its default application", [[[], "edit(\"~/Docs/a.xlsx\", undefined, finished)", info("application/vnd.openxmlformats-officedocument.spreadsheetml.sheet")]],
            want({ answers: ["ok"], probes: ["/home/me/Docs/a.xlsx"], opened: [["gio", "open", "/home/me/Docs/a.xlsx"]], done: ["ok"] })],
        ["edit of an image opens it in its default application", [[[], "edit(\"/home/me/a.png\", undefined, finished)", info("image/png")]],
            want({ answers: ["ok"], probes: ["/home/me/a.png"], opened: [["gio", "open", "/home/me/a.png"]], done: ["ok"] })],
        ["edit of a folder named with no slash opens it in the file manager", [[[], "edit(\"/home/me/Docs\", undefined, finished)", info("inode/directory", "2")]],
            want({ answers: ["ok"], probes: ["/home/me/Docs"], opened: [["gio", "open", "/home/me/Docs"]], done: ["ok"] })],
        ["edit of a missing file starts nothing and answers its reason", [[[], "edit(\"/home/me/Docs/a.pdf\", undefined, finished)", gone]],
            want({ answers: ["ok"], probes: ["/home/me/Docs/a.pdf"], done: ["refused: file=\"/home/me/Docs/a.pdf\" reason=missing"] })],
        ["edit of a missing text file starts no editor", [[[], "edit(\"hypr/a.lua\", undefined, finished)", gone]],
            want({ answers: ["ok"], probes: [a], done: ["refused: file=\"" + a + "\" reason=missing"] })],
        ["edit of a missing file with no done logs the reason", [[[], "edit(\"/home/me/a.pdf\")", gone]],
            want({ answers: ["ok"], probes: ["/home/me/a.pdf"], logs: 1 })],
        ["a read that cannot see the file opens nothing and is no gone file", [[[], "edit(\"/home/me/a.pdf\", undefined, finished)", denied]],
            want({ answers: ["ok"], probes: ["/home/me/a.pdf"], done: ["refused: file=\"/home/me/a.pdf\" reason=unreadable"] })],
        ["a read that never started opens nothing", [[[], "edit(\"/home/me/a.pdf\", undefined, finished)", unstarted]],
            want({ answers: ["ok"], probes: ["/home/me/a.pdf"], done: ["refused: file=\"/home/me/a.pdf\" reason=unreadable"] })],
        ["a program is never opened", [[[], "edit(\"/home/me/a.bin\", undefined, finished)", info("application/x-executable")]],
            want({ answers: ["ok"], probes: ["/home/me/a.bin"], done: ["refused: file=\"/home/me/a.bin\" reason=program"] })],
        ["a device or a pipe is never opened", [[[], "edit(\"/home/me/a.fifo\", undefined, finished)", info("inode/fifo", "4")]],
            want({ answers: ["ok"], probes: ["/home/me/a.fifo"], done: ["refused: file=\"/home/me/a.fifo\" reason=not-a-file"] })],
        ["edit of another file while the editor holds one answers busy-other", [[[], "edit(\"hypr/a.lua\", undefined, finished)", info("text/plain")], [["core/edit"], "edit(\"hypr/b.lua\", undefined, finished)", info("text/plain")]],
            want({ answers: ["ok", "ok"], probes: [a, "/home/me/.config/hypr/b.lua"], started: [["core/edit", ["hypr/a.lua"]]], done: ["ok", "refused: tui=core/edit reason=busy-other"] })],
        ["edit of a PDF while the editor holds a file still opens it", [[["core/edit"], "edit(\"/home/me/a.pdf\", undefined, finished)", info("application/pdf")]],
            want({ answers: ["ok"], probes: ["/home/me/a.pdf"], opened: [["gio", "open", "/home/me/a.pdf"]], done: ["ok"] })],
        ["edit of the same file while the editor holds it raises it", [[[], "edit(\"hypr/a.lua\", undefined, finished)", info("text/plain")], [["core/edit"], "edit(\"hypr/a.lua\", undefined, finished)", info("text/plain")]],
            want({ answers: ["ok", "ok"], probes: [a, a], started: [["core/edit", ["hypr/a.lua"]]], done: ["ok", "ok"] })],
        ["edit while an editor this shell did not start is live answers busy-other", [[["core/edit"], "edit(\"hypr/a.lua\", undefined, finished)", info("text/plain")]],
            want({ answers: ["ok"], probes: [a], done: ["refused: tui=core/edit reason=busy-other"] })],
        ["editFor of another file while the plugin's editor holds one answers busy-other", [[[], "editFor(\"acme.tui\", \"acme/a.toml\")", info("application/toml")], [["acme.tui/edit"], "editFor(\"acme.tui\", \"acme/b.toml\")", info("application/toml")]],
            want({ answers: ["ok", "ok"], probes: ["/home/me/.config/acme/a.toml", "/home/me/.config/acme/b.toml"], started: [["acme.tui/edit", ["acme/a.toml"]]], logs: 1 })],
        ["editFor of the same file while the plugin's editor holds it raises it", [[[], "editFor(\"acme.tui\", \"acme/a.toml\")", info("application/toml")], [["acme.tui/edit"], "editFor(\"acme.tui\", \"acme/a.toml\")", info("application/toml")]],
            want({ answers: ["ok", "ok"], probes: ["/home/me/.config/acme/a.toml", "/home/me/.config/acme/a.toml"], started: [["acme.tui/edit", ["acme/a.toml"]]] })],
        ["the core editor's file does not answer for a plugin's editor", [[[], "edit(\"acme/a.toml\", undefined, finished)", info("text/plain")], [["acme.tui/edit"], "editFor(\"acme.tui\", \"acme/a.toml\")", info("text/plain")]],
            want({ answers: ["ok", "ok"], probes: ["/home/me/.config/acme/a.toml", "/home/me/.config/acme/a.toml"], started: [["core/edit", ["acme/a.toml"]]], done: ["ok"], logs: 1 })],
        ["a plugin's done is dropped once its instance is gone", [[[], "edit(\"/home/me/a.pdf\", undefined, guarded(ctxDead, finished))", info("application/pdf")]],
            want({ answers: ["ok"], probes: ["/home/me/a.pdf"], opened: [["gio", "open", "/home/me/a.pdf"]] })],
        ["a plugin's done answers while its instance lives", [[[], "edit(\"/home/me/a.pdf\", undefined, guarded(ctxLive, finished))", info("application/pdf")]],
            want({ answers: ["ok"], probes: ["/home/me/a.pdf"], opened: [["gio", "open", "/home/me/a.pdf"]], done: ["ok"] })],
        ["a done that is no function is refused naming the member the plugin called", [[[], "(() => { try { guarded(ctxLive, 7, \"surfaces=openPage\"); } catch (e) { return e.message; } })()", null]],
            want({ answers: ["refused: surfaces=openPage done=not-a-function"] })],
        ["a folder path that is a folder opens in the file manager", [[[], "edit(\"~/.local/share/vgs/\")", folder]],
            want({ answers: ["ok"], checks: ["/home/me/.local/share/vgs/"], opened: [["gio", "open", "/home/me/.local/share/vgs/"]] })],
        ["a /-suffixed path to a file opens nothing and is logged", [[[], "edit(\"/home/me/.bashrc/\")", notFolder]],
            want({ answers: ["ok"], checks: ["/home/me/.bashrc/"], logs: 1 })],
        ["a folder that is a folder answers its done ok once the file manager started", [[[], "edit(\"~/.local/share/vgs/\", undefined, finished)", folder]],
            want({ answers: ["ok"], checks: ["/home/me/.local/share/vgs/"], opened: [["gio", "open", "/home/me/.local/share/vgs/"]], done: ["ok"] })],
        ["a /-suffixed path to a file answers its done not-a-folder and opens nothing", [[[], "edit(\"/home/me/.bashrc/\", undefined, finished)", notFolder]],
            want({ answers: ["ok"], checks: ["/home/me/.bashrc/"], done: ["refused: file=\"/home/me/.bashrc/\" reason=not-a-folder"] })],
        ["a folder check that never started answers its done unreadable", [[[], "edit(\"/home/me/Docs/\", undefined, finished)", null]],
            want({ answers: ["ok"], checks: ["/home/me/Docs/"], done: ["refused: file=\"/home/me/Docs/\" reason=unreadable"] })],
        ["a folder check that never started opens nothing and is logged", [[[], "editFor(\"acme.tui\", \"acme/\")", null]],
            want({ answers: ["ok"], checks: ["/home/me/.config/acme/"], logs: 1 })],
        ["Show checks the parent and passes the saved file to that folder launch only", [
            [[], 'tui.showInFolder("/home/me/My Captures/screen shot.png")', folder],
            [[], 'edit("/home/me/My Captures/")', folder]
        ], want({ answers: ["ok", "ok"], checks: ["/home/me/My Captures", "/home/me/My Captures/"], opened: [
            ["env", "VGS_SHOW_FILE=/home/me/My Captures/screen shot.png", "gio", "open", "/home/me/My Captures"],
            ["gio", "open", "/home/me/My Captures/"]
        ] })],
        ["Show opens the root for a file saved there", [[[], 'tui.showInFolder("/recording.mp4")', folder]],
            want({ answers: ["ok"], checks: ["/"], opened: [["env", "VGS_SHOW_FILE=/recording.mp4", "gio", "open", "/"]] })],
        ["Show opens nothing if the saved capture's parent is no longer a directory", [[[], 'tui.showInFolder("/home/me/My Captures/recording.mp4")', notFolder]],
            want({ answers: ["ok"], checks: ["/home/me/My Captures"], logs: 1 })],
        ["Show refuses a relative path before checking the parent", [[[], 'tui.showInFolder("captures/recording.mp4")', null]],
            want({ answers: ["refused: tui=showInFolder reason=path"] })],
        ["a refused path starts nothing", [[[], "edit(\"a/../x\")", null]],
            want({ answers: ["refused: edit=a/../x reason=parent"] })],
    ];
    for (const [name, steps, expected] of rows) check("TuiRunner edit: " + name, scenario(steps), expected);
    // The types the core editor takes, and the ones that open elsewhere.
    const typeRows = [
        ["text/plain", "editor"], ["text/x-shellscript", "editor"], ["text/csv", "editor"], ["application/json", "editor"], ["application/toml", "editor"],
        ["application/x-shellscript", "editor"], ["application/yaml", "editor"], ["application/xml", "editor"], ["application/x-zerosize", "editor"],
        ["application/pdf", "default"], ["application/vnd.oasis.opendocument.spreadsheet", "default"], ["image/png", "default"], ["image/svg+xml", "default"],
        ["video/mp4", "default"], ["application/zip", "default"], ["application/octet-stream", "default"],
        ["application/x-executable", "program"], ["application/x-pie-executable", "program"], ["application/vnd.appimage", "program"], ["application/x-sharedlib", "program"],
        ["application/x-msdownload", "program"], ["application/vnd.microsoft.portable-executable", "program"], ["application/x-bat", "program"], ["application/x-msi", "program"],
        ["application/x-ms-shortcut", "program"], ["application/java-archive", "program"], ["application/x-java-jnlp-file", "program"], ["application/vnd.flatpak.ref", "program"],
        ["application/x-perl", "editor"], ["application/x-ruby", "editor"], ["application/x-powershell", "editor"], ["text/x-python", "editor"], ["application/x-desktop", "editor"],
    ];
    const kinds = vm.createContext({ end: null });
    vm.runInContext(runnerFunction(source, "fileKind(completion, output, errors)"), kinds);
    for (const [type, want] of typeRows) {
        kinds.end = info(type);
        check("TuiRunner fileKind: " + type, vm.runInContext("fileKind(end.completion, end.output, end.errors)", kinds), want);
    }
    kinds.end = { completion: { code: 0, status: 0 }, output: "attributes:\n" };
    check("TuiRunner fileKind: output with no type is unreadable", vm.runInContext("fileKind(end.completion, end.output, end.errors)", kinds), "unreadable");
}
editSuite(RUNNER, load(LOGIC), report);
// Each control drops one rule from a copy of TuiRunner: the editor reading
// every busy key as its own file's window, a folder path opening whatever
// the check found, and Show losing the file it was asked to reveal.
for (const [label, needle, replacement] of [
    ["the editor drops the started-arguments comparison", "return Logic.tuiArgsShownAnswer(named.key, named.label, answer, route.args, startedArgs);", "return Logic.tuiShownAnswer(named.label, answer);"],
    ["the folder check admits a /-suffixed file", "else if (completion.status !== 0 || completion.code !== 0) answer", "else if (false) answer"],
    ["Show drops the file from the launch", "showFile === \"\" ? argv : [\"env\", \"VGS_SHOW_FILE=\" + showFile].concat(argv)", "argv"],
    ["a folder's end never reaches its done", "check.done = done === undefined ? null : done;", ""],
    ["every file opens in the editor", "return type[1].indexOf(\"text/\") === 0 || texts.indexOf(type[1]) !== -1 ? \"editor\" : \"default\";", "return \"editor\";"],
    ["a file gio cannot find still opens", "return /No such file or directory|Not a directory/.test(errors) ? \"missing\" : \"unreadable\";", ""],
    ["a read that failed for another cause reads as gone", "return /No such file or directory|Not a directory/.test(errors) ? \"missing\" : \"unreadable\";", "return \"missing\";"],
    ["a program opens in its default application", "if (programs.indexOf(type[1]) !== -1) return \"program\";", ""],
    ["a refused done names one member whatever was called", "throw new Error(\"refused: \" + operation + \" done=not-a-function\");", "throw new Error(\"refused: tui=edit done=not-a-function\");"]
]) {
    report("control: " + label + ": the text to replace occurs once", RUNNER.split(needle).length - 1, 1);
    let red = 0;
    try {
        editSuite(RUNNER.replace(needle, () => replacement), load(LOGIC), (name, got, want) => { if (JSON.stringify(got) !== JSON.stringify(want)) red += 1; });
    } catch (e) {
        red += 1;
    }
    report("control: the edit rows fail when " + label, red > 0, true);
}

// Plugins.openReference opens what an activated reference names and hands
// its caller the route's real answer: a file reference's path goes to the
// core edit route with the caller's `done`, which receives the answer the
// open ends in (a gone file's `reason=missing`, an editor busy with another
// file's `reason=busy-other`) and nothing before it; a Settings page's `ok`
// is its end, so its `done` is called at once; a refused reply ends no
// `done`. This is the one route a bar widget's openPage, capability
// `surfaces`' openPage, and the notice host open a reference by.
// openReference runs as Plugins.qml holds it, against stand-ins for the
// core edit route and the Settings page.
const PLUGINS = fs.readFileSync(path.join(CORE, "Plugins.qml"), "utf8");
function referenceSuite(source, hostSource, check) {
    const pageReference = load(path.join(__dirname, "..", "shell", "Commons", "PageReference.js"));
    const functions = [runnerFunction(source, "openReference(page, tab, done)"),
        runnerFunction(source, "openSettingsPage(page, tab, done)"),
        runnerFunction(hostSource, "summon(id, payloadJson, origin)"),
        runnerFunction(hostSource, "callOpen(id, instance, payloadJson, done)")].join("\n");
    const gone = "refused: file=\"/home/me/a.pdf\" reason=missing";
    const busy = "refused: tui=core/edit reason=busy-other";
    // EDIT answers the edit route, PAGE answers the reused Settings window,
    // and ENDS are replies the accepted operation delivers later.
    const scenario = (call, edit, page, ends) => {
        const seen = { edits: [], pages: [], done: [], atCall: null };
        let route = null;
        const sandbox = vm.createContext({
            PageReference: pageReference,
            PluginLogic: load(LOGIC),
            Capabilities: { tuis: { edit: (file, line, done) => { seen.edits.push([file, line, typeof done]); route = done; return edit; } } },
            Registry: { has: () => true, isEnabled: () => true, managerId: "vgs.settings" },
            kind: "window", requests: { "vgs.settings": {} }, closingReaders: {}, reopeners: {},
            instances: { "vgs.settings": { open: (json, done) => {
                const payload = JSON.parse(json);
                seen.pages.push([payload.plugin, payload.tab || ""]);
                if (page === "ok" && ends.length === 0 && done !== undefined) done("ok");
                else route = done;
                return page;
            } } },
            route: (verb, kind, id, json, origin) => sandbox[verb](id, json, origin),
            focusOpen: () => {},
            drop: () => { throw new Error("recoverable page result dropped the window"); },
            finished: answer => seen.done.push(answer),
        });
        vm.runInContext(functions, sandbox);
        const reply = vm.runInContext(call, sandbox);
        const atCall = seen.done.slice();
        for (const end of ends) route(end);
        return { reply: reply, edits: seen.edits, pages: seen.pages, atCall: atCall, done: seen.done };
    };
    const file = "file:%2Fhome%2Fme%2Fa.pdf";
    const rows = [
        ["a gone file's end reaches the caller's done, after the call", "openReference(\"" + file + "\", \"\", finished)", "ok", "ok", [gone],
            { reply: "ok", edits: [["/home/me/a.pdf", undefined, "function"]], pages: [], atCall: [], done: [gone] }],
        ["a busy editor's end reaches the caller's done", "openReference(\"" + file + "\", \"\", finished)", "ok", "ok", [busy],
            { reply: "ok", edits: [["/home/me/a.pdf", undefined, "function"]], pages: [], atCall: [], done: [busy] }],
        ["an opened file's end reaches the caller's done", "openReference(\"" + file + "\", \"\", finished)", "ok", "ok", ["ok"],
            { reply: "ok", edits: [["/home/me/a.pdf", undefined, "function"]], pages: [], atCall: [], done: ["ok"] }],
        ["a file the route refuses at once answers the reply and ends no done", "openReference(\"" + file + "\", \"\", finished)", "refused: edit=a/../x reason=parent", "ok", [],
            { reply: "refused: edit=a/../x reason=parent", edits: [["/home/me/a.pdf", undefined, "function"]], pages: [], atCall: [], done: [] }],
        ["a file with no done hands the route none", "openReference(\"" + file + "\", \"\")", "ok", "ok", [],
            { reply: "ok", edits: [["/home/me/a.pdf", undefined, "undefined"]], pages: [], atCall: [], done: [] }],
        ["an immediate Settings open completes once", "openReference(\"acme.models\", \"Setup\", finished)", "ok", "ok", [],
            { reply: "ok", edits: [], pages: [["acme.models", "Setup"]], atCall: ["ok"], done: ["ok"] }],
        ...["ok", "refused: page-open=cancelled", "refused: page-open=unsaved"].map(outcome =>
            ["a pending Settings open accepts with bare ok and completes later: " + outcome, "openReference(\"acme.models\", \"Setup/model\", finished)", "ok", "ok", [outcome],
                { reply: "ok", edits: [], pages: [["acme.models", "Setup/model"]], atCall: [], done: [outcome] }]),
        ["a Settings page that is refused ends no done", "openReference(\"acme.models\", \"\", finished)", "ok", "unknown: acme.models", [],
            { reply: "unknown: acme.models", edits: [], pages: [["acme.models", ""]], atCall: [], done: [] }],
        ["a Settings page with no done answers its reply", "openReference(\"acme.models\", \"\")", "ok", "ok", [],
            { reply: "ok", edits: [], pages: [["acme.models", ""]], atCall: [], done: [] }],
    ];
    for (const [name, call, edit, page, ends, expected] of rows)
        check("Plugins openReference: " + name, scenario(call, edit, page, ends), expected);
}
referenceSuite(PLUGINS, SUMMON_HOST, report);
for (const [layer, label, needle, replacement] of [
    ["plugins", "a file's open is handed no done", "return Capabilities.tuis.edit(file, undefined, done);", "return Capabilities.tuis.edit(file);"],
    ["plugins", "the Settings caller's done is dropped", "return openSettingsPage(page, tab, done);", "return openSettingsPage(page, tab);"],
    ["host", "the reused host completes an accepted request prematurely", "focusOpen(id);\n                return reply;", "focusOpen(id);\n                if (reply === \"ok\" && done !== undefined) done(reply);\n                return reply;"],
]) {
    const source = layer === "host" ? SUMMON_HOST : PLUGINS;
    report("control: " + label + ": the text to replace occurs once", source.split(needle).length - 1, 1);
    const changed = source.replace(needle, () => replacement);
    let red = 0;
    try {
        referenceSuite(layer === "plugins" ? changed : PLUGINS, layer === "host" ? changed : SUMMON_HOST,
            (name, got, want) => { if (JSON.stringify(got) !== JSON.stringify(want)) red += 1; });
    } catch (e) {
        red += 1;
    }
    report("control: the openReference rows fail when " + label, red > 0, true);
}

// A bar widget's frame.openPage hands its `done` to openReference through
// TuiRunner.guarded: the open's end reaches it while the widget's row is
// recorded under its bar, and is dropped once that row or the bar's rows
// are gone; a done that is no function is refused as `frame=openPage`
// before anything opens. widgetFrame and rowFor run as Plugins.qml holds
// them and guarded as TuiRunner.qml holds it, against a stand-in for
// openReference whose route ends `ok` after the call.
function frameSuite(plugins, runner, check) {
    const functions = runnerFunction(plugins, "widgetFrame(hostKey, id, locator, item)") + runnerFunction(plugins, "rowFor(hostKey, instance)")
        + runnerFunction(runner, "guarded(ctx, done, operation)");
    // CALL is openPage's argument list; GONE changes the build record after
    // the call and before the route ends.
    const scenario = (call, gone) => {
        const seen = { opened: [], done: [] };
        let route;
        const widget = {};
        const sandbox = vm.createContext({
            Logic: load(LOGIC), Reply: SSH_REPLY, Error: Error, item: widget,
            built: { "bar:DP-1": [{ instance: {} }, { instance: widget }] },
            console: { warn: () => {} },
            finished: answer => seen.done.push(answer),
            root: { openReference: (page, tab, done) => { seen.opened.push([page, tab, typeof done]); route = done; return "ok"; } },
        });
        sandbox.Capabilities = { tuis: { guarded: (ctx, done, operation) => sandbox.guarded(ctx, done, operation) } };
        vm.runInContext(functions, sandbox);
        let reply;
        try {
            reply = vm.runInContext("widgetFrame(\"bar:DP-1\", \"acme.clock\", null, item).openPage" + call, sandbox);
        } catch (e) {
            reply = e.message;
        }
        gone(sandbox);
        if (typeof route === "function") route("ok");
        return { reply: reply, opened: seen.opened, done: seen.done };
    };
    const file = "file:%2Fhome%2Fme%2Fa.pdf";
    const kept = () => {};
    const rows = [
        ["the open's end reaches done while the widget's row is recorded", "(\"" + file + "\", \"\", finished)", kept,
            { reply: "ok", opened: [[file, "", "function"]], done: ["ok"] }],
        ["the open's end is dropped once the widget's row is forgotten", "(\"" + file + "\", \"\", finished)", sandbox => { sandbox.built = { "bar:DP-1": [{ instance: {} }] }; },
            { reply: "ok", opened: [[file, "", "function"]], done: [] }],
        ["the open's end is dropped once the bar's rows are gone", "(\"" + file + "\", \"\", finished)", sandbox => { sandbox.built = {}; },
            { reply: "ok", opened: [[file, "", "function"]], done: [] }],
        ["no done hands openReference none", "(\"acme.clock\", \"Setup\")", kept,
            { reply: "ok", opened: [["acme.clock", "Setup", "undefined"]], done: [] }],
        ["a done that is no function is refused as frame=openPage and opens nothing", "(\"acme.clock\", \"\", 7)", kept,
            { reply: "refused: frame=openPage done=not-a-function", opened: [], done: [] }],
    ];
    for (const [name, call, gone, expected] of rows)
        check("Plugins frame.openPage: " + name, scenario(call, gone), expected);
}
frameSuite(PLUGINS, RUNNER, report);
// The control keeps the widget alive whatever the build record holds.
{
    const needle = "return Logic.hasOwn(built, hostKey) && rowFor(hostKey, item) !== undefined;";
    report("control: a gone widget still answers: the text to replace occurs once", PLUGINS.split(needle).length - 1, 1);
    let red = 0;
    try {
        frameSuite(PLUGINS.replace(needle, () => "return true;"), RUNNER, (name, got, want) => { if (JSON.stringify(got) !== JSON.stringify(want)) red += 1; });
    } catch (e) {
        red += 1;
    }
    report("control: the frame.openPage rows fail when a gone widget still answers", red > 0, true);
}

// Notices holds a plugin's script request while the notice for its lacking
// commands shows: a request it replaces or drops, Not now's hold(id, null),
// ends its `done` as unstarted, and once the notice closes the request
// resumes only while its script is declared and finds every command it
// needs. raiseHeld, hold and resume run as Notices.qml holds them, with the
// judge above, against stand-ins for Registry, the queue, admit and
// Capabilities.tuis.
const NOTICES = fs.readFileSync(path.join(CORE, "Notices.qml"), "utf8");
function noticesSuite(source, logic, check) {
    const manifest = Object.assign({ __revision: "r3" }, logic.validateManifest(Object.assign(manifestWith({
        sync: { script: "tui/sync.sh", title: "Sync", requires: ["acme-sync"] },
    }), { id: "acme.req", requirements: [{ command: "acme-sync", purpose: "Syncs" }, { command: "acme-other", purpose: "Others" }] }), "/q").manifest);
    const functions = ["raiseHeld(id, commands, held)", "hold(id, held)", "resume()"].map(header => runnerFunction(source, header)).join("");
    const first = { name: "sync", args: ["/a"], ctx: null, done: undefined };
    const second = { name: "sync", args: ["/b"], ctx: null, done: undefined };
    const undeclared = { name: "gone", args: [], ctx: null, done: undefined };
    // STATE: { resumes, queue ids, missing, admit's answer }; CALL runs
    // against it.
    const noticed = (state, call) => {
        const seen = { admitted: [], unstarted: [], resumed: [], warned: 0 };
        const sandbox = vm.createContext({
            Logic: logic, Object: Object, first: first, second: second,
            resumes: Object.assign({}, state.resumes),
            queue: state.queue.map(id => ({ id: id, commands: [], required: [] })),
            missingOf: () => state.missing,
            admit: (id, trigger, request) => { seen.admitted.push([id, trigger, request.answer, request.commands, request.required]); return state.admit; },
            Registry: { requirementOwners: { "acme.req": manifest }, commandVersions: {}, manifests: { "acme.req": manifest } },
            Capabilities: { tuis: {
                unstarted: held => seen.unstarted.push(held.args),
                resume: (id, held) => { seen.resumed.push([id, held === first]); return "ok"; },
            } },
            console: { warn: () => { seen.warned += 1; } },
        });
        vm.runInContext(functions, sandbox);
        const answer = vm.runInContext(call, sandbox);
        const held = {};
        for (const id of Object.keys(sandbox.resumes)) held[id] = sandbox.resumes[id].args;
        return { answer: answer === undefined ? null : answer, admitted: seen.admitted, held: held, unstarted: seen.unstarted, resumed: seen.resumed, warned: seen.warned };
    };
    const outcome = (answer, admitted, held, unstarted, resumed) => ({ answer: answer, admitted: admitted, held: held, unstarted: unstarted, resumed: resumed, warned: 0 });
    // rows: [name, state, call, what it answers, admits, leaves held,
    // ends as unstarted and resumes]
    const rows = [
        ["a held request's notice lists and requires its own commands, raised as a press", { resumes: {}, queue: [], missing: ["acme-sync", "acme-other"], admit: "ok" },
            "raiseHeld(\"acme.req\", [\"acme-sync\"], first)",
            outcome("ok", [["acme.req", "offered", "ok", ["acme-sync"], ["acme-sync"]]], { "acme.req": ["/a"] }, [], [])],
        ["a refused notice holds nothing", { resumes: {}, queue: [], missing: ["acme-sync"], admit: "refused: notices=full limit=8" },
            "raiseHeld(\"acme.req\", [\"acme-sync\"], first)",
            outcome("refused: notices=full limit=8", [["acme.req", "offered", "ok", ["acme-sync"], ["acme-sync"]]], {}, [], [])],
        ["a later request replaces the held one, which ends unstarted", { resumes: { "acme.req": first }, queue: ["acme.req"], missing: ["acme-sync"], admit: "ok" },
            "hold(\"acme.req\", second)",
            outcome(null, [], { "acme.req": ["/b"] }, [["/a"]], [])],
        ["a request for the held script with other arguments is refused and the held one stays", { resumes: { "acme.req": first }, queue: ["acme.req"], missing: ["acme-sync"], admit: "ok" },
            "raiseHeld(\"acme.req\", [\"acme-sync\"], second)",
            outcome("refused: tui=sync reason=busy-other", [], { "acme.req": ["/a"] }, [], [])],
        ["a request for the held script with its arguments again stays held", { resumes: { "acme.req": first }, queue: ["acme.req"], missing: ["acme-sync"], admit: "ok" },
            "raiseHeld(\"acme.req\", [\"acme-sync\"], { name: \"sync\", args: [\"/a\"], ctx: null, done: undefined })",
            outcome("ok", [["acme.req", "offered", "ok", ["acme-sync"], ["acme-sync"]]], { "acme.req": ["/a"] }, [["/a"]], [])],
        ["Not now drops the held request, which ends unstarted", { resumes: { "acme.req": first }, queue: ["acme.req"], missing: ["acme-sync"], admit: "ok" },
            "hold(\"acme.req\", null)",
            outcome(null, [], {}, [["/a"]], [])],
        ["a request whose notice still shows stays held", { resumes: { "acme.req": first }, queue: ["acme.req"], missing: [], admit: "ok" },
            "resume()",
            outcome(null, [], { "acme.req": ["/a"] }, [], [])],
        ["a closed notice with the command still missing ends the request unstarted", { resumes: { "acme.req": first }, queue: [], missing: ["acme-sync"], admit: "ok" },
            "resume()",
            outcome(null, [], {}, [["/a"]], [])],
        ["a closed notice whose script is no longer declared ends the request unstarted", { resumes: { "acme.req": undeclared }, queue: [], missing: [], admit: "ok" },
            "resume()",
            outcome(null, [], {}, [[]], [])],
        ["a closed notice with every command found resumes the held request", { resumes: { "acme.req": first }, queue: [], missing: ["acme-other"], admit: "ok" },
            "resume()",
            outcome(null, [], {}, [], [["acme.req", true]])],
    ];
    for (const [name, state, call, want] of rows) check("Notices held request: " + name, noticed(state, call), want);
}
noticesSuite(NOTICES, load(LOGIC), report);
{
    const ends = "        if (old !== null) Capabilities.tuis.unstarted(old);\n";
    report("control: Notices' hold ends a dropped request once", NOTICES.split(ends).length - 1, 1);
    let red = 0;
    try {
        noticesSuite(NOTICES.replace(ends, () => ""), load(LOGIC), (name, got, want) => { if (JSON.stringify(got) !== JSON.stringify(want)) red += 1; });
    } catch (e) {
        red += 1;
    }
    report("control: the held-request rows fail when hold drops a request without ending it", red > 0, true);
}
{
    const conflict = "        if (conflict !== \"\") return conflict;\n";
    report("control: Notices' raiseHeld refuses a conflicting request once", NOTICES.split(conflict).length - 1, 1);
    let red = 0;
    try {
        noticesSuite(NOTICES.replace(conflict, () => ""), load(LOGIC), (name, got, want) => { if (JSON.stringify(got) !== JSON.stringify(want)) red += 1; });
    } catch (e) {
        red += 1;
    }
    report("control: the held-request rows fail when another row's request replaces the held one", red > 0, true);
}

// The manager's act on a row runs as Capabilities.qml holds managerSubject,
// managerAct and managerStep, with the judge above, against stand-ins for
// Registry, PluginStatus and the runner: the row's id reaches runFor as its
// one argument, and an entry's own action reaches it with none.
const CAPABILITIES = fs.readFileSync(path.join(CORE, "Capabilities.qml"), "utf8");
const SYSTEM = fs.readFileSync(path.join(CORE, "SystemSteps.qml"), "utf8");
const VPN = JSON.parse(fs.readFileSync(path.join(CORE, "../plugins/vgs.vpn/manifest.json"), "utf8"));
const NETWORK = JSON.parse(fs.readFileSync(path.join(CORE, "../plugins/vgs.network/manifest.json"), "utf8"));

// The actual system provider, with only the caller's plugin installed.
// No probe, network, profile or published setup action is available.
function killSwitchSuite(source, logic, check) {
    const functions = ["provider(ctx, runner)", "canTurnOffKillSwitch(ctx)", "turnOffKillSwitch(ctx, runner, done)"]
        .map(header => runnerFunction(source, header)).join("");
    const busy = [];
    const launched = [];
    let completion;
    let afterProbe;
    let probes = 0;
    const env = vm.createContext({
        Logic: logic, steps: null,
        Registry: { manifests: {}, isEnabled: () => true, sourceOf: () => "bundled" },
        probe: () => probes++,
        refresh(ctx, done) {
            this.probe();
            afterProbe = done;
            return "ok";
        },
        runner: { openCore(name, args, done) {
            const request = logic.tuiCore(logic.CORE_TUIS, "/core/bin", { launcher: "present", busy, run: "7-1" }, name, args);
            if (!request.ok) return request.answer;
            launched.push(request.argv.slice(request.argv.indexOf("--") + 1));
            busy.push(request.key);
            completion = done;
            return "ok";
        } }
    });
    env.root = env;
    vm.runInContext(functions, env);
    const factory = CAPABILITIES.match(/^        system: (.*),$/m);
    const provide = vm.runInNewContext(factory[1], { systemSteps: env, tuis: env.runner });
    const lifetime = load(path.join(CORE, "Lifetime.js"));
    const delivered = [];
    const done = end => delivered.push([end.code, end.reason]);
    const view = (raw, kind) => {
        const manifest = logic.validateManifest(raw, "/fixture").manifest;
        manifest.__revision = "current";
        const id = manifest.id;
        env.Registry.manifests[id] = manifest;
        const life = lifetime.create(error => { throw error; });
        const ctx = { manifest, id, kind, get active() { return life.active; }, onDispose: life.register };
        return { life, system: provide(ctx) };
    };
    for (const raw of [VPN, NETWORK]) {
        const id = raw.id;
        env.Registry.manifests = {};
        for (const kind of ["pane", "panel"]) {
            const { system, life } = view(raw, kind);
            check(id + " lends system to " + kind, logic.instanceCapabilities(env.Registry.manifests[id], kind).includes("system"), true);
            check(id + " opening the view starts nothing", launched.length, probes);
            check(id + " requires completion", system.turnOffKillSwitch("extra") === "ok", false);
            check(id + " requires only completion", system.turnOffKillSwitch(done, "extra") === "ok", false);
            for (const code of [0, 10, 11, 12, 13, 14, 15, null]) {
                check(id + " starts the fixed operation", system.turnOffKillSwitch(done), "ok");
                check(id + " marks the fixed step without a setup report", system.state["vpn-kill-switch"].releasing, true);
                check(id + " passes exactly the core command", launched.at(-1), ["/core/bin/vgshell-system", "vpn-kill-switch-off"]);
                const other = view(raw === VPN ? NETWORK : VPN, kind);
                check(id + " shares the live terminal key", other.system.turnOffKillSwitch(done), "busy");
                check(id + " busy holds no callback", other.life.count, 0);
                check(id + " only starts once", launched.length, probes + 1);
                const reason = code === null ? "vanished" : null;
                const before = probes;
                busy.pop();
                completion({ code, reason, package: null });
                check(id + " clears the transient marker", system.state["vpn-kill-switch"], undefined);
                check(id + " probes once after completion", probes, before + 1);
                check(id + " waits for the fresh setup reading", delivered, []);
                afterProbe();
                check(id + " delivers the exact terminal result", delivered.splice(0), [[code, reason]]);
                check(id + " releases the completion", life.count, 0);
            }
            check(id + " starts before disposal", system.turnOffKillSwitch(done), "ok");
            life.drain();
            busy.pop();
            completion({ code: 0, reason: null, package: null });
            check(id + " still probes on disposal", probes, launched.length);
            check(id + " discards disposed callbacks", delivered, []);
            check(id + " rejects a released caller", system.turnOffKillSwitch(done) === "ok", false);
        }
    }
    check("a service has no release action", view(VPN, "service").system.turnOffKillSwitch, undefined);
    check("a widget has no release action", view(VPN, "bar-widget").system.turnOffKillSwitch, undefined);
    check("a pane without system has no release action",
        view({ ...VPN, capabilityKinds: { ...VPN.capabilityKinds, system: ["service"] } }, "pane").system.turnOffKillSwitch, undefined);
    check("a plugin without the step has no release action",
        view({ ...NETWORK, systemSteps: NETWORK.systemSteps.filter(step => step !== "vpn-kill-switch") }, "pane").system.turnOffKillSwitch, undefined);
    env.Registry.sourceOf = () => "installed";
    check("an installed replacement has no release action", view(VPN, "pane").system.turnOffKillSwitch, undefined);
    env.Registry.sourceOf = () => "bundled";
    const { system } = view(VPN, "panel");
    env.Registry.isEnabled = () => false;
    check("a disabled instance cannot start the terminal", system.turnOffKillSwitch(done) === "ok", false);
    env.Registry.isEnabled = () => true;
    env.Registry.sourceOf = () => "installed";
    check("an installed replacement invalidates a held action", system.turnOffKillSwitch(done) === "ok", false);
    env.Registry.sourceOf = () => "bundled";
    env.Registry.manifests[VPN.id] = { ...env.Registry.manifests[VPN.id], __revision: "new" };
    check("an old revision cannot start the terminal", system.turnOffKillSwitch(done) === "ok", false);
    check("no refused owner starts a launch", launched.length, probes);
}
killSwitchSuite(SYSTEM, load(LOGIC), report);

function managerSuite(source, logic, check) {
    const raw = JSON.parse(fs.readFileSync(path.join(__dirname, "smoke/fixtures/plugins/acme.rows/manifest.json"), "utf8"));
    const manifest = logic.validateManifest(raw, "/q").manifest;
    const values = logic.statusWrite(manifest, {}, "pairs", [{ id: "documents", label: "Documents", actions: ["remove"] }]).values;
    const functions = ["managerSubject(id)", "managerAct(id, key, row, rowAction, ctx, done)", "managerStep(id, request, ctx, done)"].map(header => runnerFunction(source, header)).join("");
    const act = call => {
        const runs = [];
        const sandbox = vm.createContext({
            Logic: logic, Error: Error, JSON: JSON,
            Registry: { has: id => id === "acme.rows", manifests: { "acme.rows": manifest }, isEnabled: () => true },
            PluginStatus: { valuesOf: () => values },
            tuis: { runFor: (id, name, args) => { runs.push([id, name, args === undefined ? "absent" : args]); return "ok"; } },
        });
        sandbox.root = sandbox;
        vm.runInContext(functions, sandbox);
        return { answer: vm.runInContext(call, sandbox), runs: runs };
    };
    check("manager act: a row's Remove runs its TUI with the row's id", act("managerAct(\"acme.rows\", \"pairs\", \"documents\", \"remove\")"),
        { answer: "ok", runs: [["acme.rows", "remove", ["documents"]]] });
    check("manager act: the list's Add runs its TUI with no argument", act("managerAct(\"acme.rows\", \"pairs\")"),
        { answer: "ok", runs: [["acme.rows", "add", "absent"]] });
    const systemRaw = JSON.parse(fs.readFileSync(path.join(__dirname, "smoke/fixtures/plugins/acme.system/manifest.json"), "utf8"));
    const systemManifest = logic.validateManifest(systemRaw, "/q").manifest;
    const steps = logic.systemUnknown("no-device");
    steps["apple-displays"] = { state: "needed", reason: "hidraw-denied" };
    const systemReport = logic.systemReport({ code: 0, status: 0 }, JSON.stringify({ steps }), "");
    const systemScenario = mode => {
        const lifetime = load(path.join(CORE, "Lifetime.js")).create(error => { throw error; });
        const scope = { onDispose: lifetime.register, get active() { return lifetime.active; } };
        let end;
        let probes = 0;
        const delivered = [];
        const sandbox = vm.createContext({
            Logic: logic, Error: Error, JSON: JSON,
            Registry: { has: () => true, manifests: { "acme.system": systemManifest }, isEnabled: () => true },
            PluginStatus: { valuesOf: () => ({ apple: { tone: "warning", text: "needed", action: true } }) },
            systemSteps: { actionRequest: args => logic.systemActionRequest(args, systemReport.steps), probe: () => probes++ },
            tuis: { openCore: (name, args, done) => { end = done; return mode === "busy" ? "refused: tui=core/system reason=busy" : "ok"; } },
            scope, finished: result => delivered.push(result)
        });
        sandbox.root = sandbox;
        vm.runInContext(functions, sandbox);
        const answer = vm.runInContext('managerAct("acme.system", "apple", undefined, undefined, scope, finished)', sandbox);
        const held = lifetime.count;
        if (mode === "disposed") lifetime.drain();
        if (mode !== "busy") end({ code: 1, reason: "ended" });
        return { answer, held, remaining: lifetime.count, probes, delivered };
    };
    check("system action completion is scoped and still probes after failure", systemScenario("live"),
        { answer: "ok", held: 1, remaining: 0, probes: 1, delivered: [{ code: 1, reason: "ended" }] });
    check("a disposed action drops completion while core still probes", systemScenario("disposed"),
        { answer: "ok", held: 1, remaining: 0, probes: 1, delivered: [] });
    check("a busy action promises no completion and releases its callback", systemScenario("busy"),
        { answer: "busy", held: 0, remaining: 0, probes: 0, delivered: [] });
}
managerSuite(CAPABILITIES, load(LOGIC), report);
{
    const hop = "        case \"tui\": return tuis.runFor(id, request.name, request.args, ctx, done);\n";
    report("control: managerStep hands runFor the request once", CAPABILITIES.split(hop).length - 1, 1);
    let red = 0;
    try {
        managerSuite(CAPABILITIES.replace(hop, () => "        case \"tui\": return tuis.runFor(id, request.name);\n"), load(LOGIC), (name, got, want) => { if (JSON.stringify(got) !== JSON.stringify(want)) red += 1; });
    } catch (e) {
        red += 1;
    }
    report("control: the manager rows fail when managerStep drops the request's arguments", red > 0, true);
}

// A Setup handler can consume one repair during its own dispatch. The
// service cannot manufacture a press, select its direction or save it.
function autoRetrySuite(logic, check) {
    const functions = ["managerSubject(id)", "managerAct(id, key, row, rowAction, ctx, done)",
        "managerStep(id, request, ctx, done)", "autoChoice(ctx, manifest, key, value, repair)", "retryAutoAccess(ctx)"]
        .map(header => runnerFunction(CAPABILITIES, header)).join("") + runnerFunction(RUNNER, "autoUpdateProvider(ctx, retry)");
    const id = "acme.updates";
    const manifest = { id, capabilities: ["autoUpdate"], settings: { autoUpdate: false, autoSystem: true },
        schema: { autoUpdate: { type: "boolean" }, autoSystem: { type: "boolean" } },
        status: { autoAccess: { type: "state", setup: "optional", action: { handler: true } } } };
    const page = { id: "acme.settings", kind: "window", active: true, manifest: { __revision: "r1" } };
    const service = { id, kind: "service", active: true, manifest };
    for (const [name, saved, caller, offered, target, want, manager = true] of [
        ["saved on", true, page, true, service, [true]],
        ["saved off", false, page, true, service, [false]],
        ["failed detection can remove only", true, page, true, service, [false], null],
        ["unsupported has no repair", true, page, true, service, [], false],
        ["unoffered", true, page, false, service, []],
        ["self press", true, service, true, service, []],
        ["released", true, page, true, { ...service, active: false }, []],
        ["other service", true, page, true, { ...service, id: "acme.other" }, []]
    ]) {
        const calls = [];
        const owner = {};
        const sandbox = vm.createContext({
            Logic: logic, autoRetryPress: null,
            Notices: { autoSystem: manager },
            Config: { shipped: { manager: { id: page.id } }, effective: { plugins: [{ id, autoUpdate: saved }] } },
            Registry: { has: () => true, manifests: { [id]: manifest, [page.id]: page.manifest },
                sourceOf: () => "bundled", isEnabled: () => true, autoChoiceOwner: () => owner },
            tuis: { chooseAutoAccess: choice => { calls.push(choice.wanted); return "ok"; } },
            PluginStatus: {
                valuesOf: () => ({ autoAccess: { action: offered } }),
                act: () => {
                    const reply = retry(!saved);
                    retry();
                    return reply;
                }
            }
        });
        sandbox.root = sandbox;
        vm.runInContext(functions, sandbox);
        const provider = sandbox.autoUpdateProvider(target, sandbox.retryAutoAccess);
        check("the autoUpdate provider uses the core's judges of the right",
            [provider.autoGrantReport === logic.autoGrantReport, provider.autoRight({ autoUpdate: true, autoSystem: true })], [true, manager === true]);
        const retry = provider.retryAccess;
        retry();
        sandbox.managerAct(id, "autoAccess", undefined, undefined, caller);
        retry();
        check("Setup retry " + name, [calls, sandbox.autoRetryPress], [want, null]);
    }
}
autoRetrySuite(load(LOGIC), report);

// Drive the real pending choice and guarded writer with a terminal recorder
// and independent disk and watcher readings. A late callback must not
// authorize a second save, even after a missed wait or a second press.
function autoAccessSuite(logic, check) {
    const functions = runnerFunction(RUNNER, "chooseAutoAccess(choice)") +
        runnerFunction(RUNNER, "autoAccessEnded(choice, end)") + runnerFunction(RUNNER, "checkAutoWait()") +
        runnerFunction(PLUGINS, "commitAutoChoice(choice)") + runnerFunction(PLUGINS, "setSetting(id, key, value)") +
        runnerFunction(PLUGINS, "writeSetting(id, key, value)");
    const run = (wanted, change, end) => {
        const id = "acme.updates";
        const key = change === "system" ? "autoSystem" : "autoUpdate";
        const manifest = { id, settings: { autoUpdate: change === "system", autoSystem: true }, schema: { autoUpdate: { type: "boolean" }, autoSystem: { type: "boolean" } } };
        const owner = {};
        const repair = change === "retry";
        const before = repair ? wanted : !wanted;
        const effective = { plugins: [{ id, [key]: before }] };
        const disk = { bytes: "old" };
        const calls = [];
        let done;
        const sandbox = vm.createContext({
            Logic: logic, coreBin: "/core/bin", autoRequest: null, autoWaitMissed: false, pending: [],
            Notices: { autoSystem: true },
            runner: () => ({ run: "7-1", busy: sandbox.pending.map(row => row.key), launcher: "present" }),
            start: (launch, owner, callback) => { calls.push(launch.argv.at(-1)); done = callback; return "ok"; },
            Registry: { has: () => true, manifests: { [id]: manifest }, isEnabled: () => true,
                autoChoiceOwner: () => change === "disabled" ? null : change === "replaced" ? {} : owner },
            Config: {
                effective, user: effective, userText: "old",
                compareUserFile: bytes => disk.bytes === bytes && sandbox.Config.userText === bytes ? "" : "changed",
                writeUser: value => {
                    calls.push(["save", value.plugins[0][key]]);
                    if (change === "refused") return "refused: user-config=unwritable";
                    sandbox.Config.effective = value;
                    sandbox.Config.userText = "new";
                    disk.bytes = change === "lost" ? "other" : "new";
                    return "ok";
                }
            },
            PluginStatus: { chosen: (owner, key, value, old) => calls.push(["chosen", value, old]) },
            recordStore: { settled: {}, waitId: (key, runId) => key + "|" + runId, deliver: (runId, result) => done(result) }
        });
        sandbox.root = sandbox;
        sandbox.Plugins = sandbox;
        vm.runInContext(functions, sandbox);
        const choice = { manifest, owner, key, before, value: wanted, wanted, repair };
        const accepted = sandbox.chooseAutoAccess(choice);
        const busy = sandbox.chooseAutoAccess({ ...choice, wanted: before });
        check("pending choice holds the old setting " + change,
            [accepted, busy.endsWith("reason=busy"), sandbox.Config.effective.plugins[0][key], calls.length],
            ["ok", true, before, 1]);
        if (change === "disk") disk.bytes = "external";
        if (change === "manager") sandbox.Notices.autoSystem = null;
        // The other half of the right moved while the terminal was open.
        if (change === "half") sandbox.Config.effective = { plugins: [{ id, autoUpdate: before, autoSystem: false }] };
        if (change === "choice") sandbox.Config.effective = { plugins: [{ id, autoUpdate: wanted }] };
        if (change === "missed") {
            // A lost directory event can leave the launch pending even
            // after the wait ends. Only its own run may be retired.
            sandbox.pending = [{ key: "core/auto-access", run: "7-1" }, { key: "core/edit", run: "7-2" }];
            sandbox.recordStore.settled["core/auto-access|7-1"] = true;
            sandbox.checkAutoWait();
            check("a missed access result releases only its launch", sandbox.pending, [{ key: "core/edit", run: "7-2" }]);
        }
        done(end);
        done({ code: 0, reason: null });
        const result = [sandbox.autoRequest, sandbox.autoResult.result, sandbox.autoResult.grant, calls.slice()];
        if (change === "missed") {
            sandbox.runner = () => ({ run: "7-3", busy: sandbox.pending.map(row => row.key), launcher: "present" });
            check("a fresh press can retry after a missed result", sandbox.chooseAutoAccess({ ...choice }), "ok");
        }
        return result;
    };
    for (const [name, wanted, end, result, grant, calls] of [
        ["on", true, { code: 0, reason: null }, "saved", "active", ["auto-on", ["save", true], ["chosen", true, false]]],
        ["off", false, { code: 0, reason: null }, "saved", "inactive", ["auto-off", ["save", false], ["chosen", false, true]]],
        ["manager", true, { code: 0, reason: null }, "stale", "active", ["auto-on"]],
        ["manager", false, { code: 0, reason: null }, "saved", "inactive", ["auto-off", ["save", false], ["chosen", false, true]]],
        ["system", false, { code: 0, reason: null }, "saved", "inactive", ["auto-off", ["save", false], ["chosen", false, true]]],
        ["half", true, { code: 0, reason: null }, "stale", "active", ["auto-on"]],
        ["retry", true, { code: 0, reason: null }, "repaired", "active", ["auto-on"]],
        ["retry", false, { code: 0, reason: null }, "repaired", "inactive", ["auto-off"]],
        ["refusal", true, { code: 1, reason: null }, "failed", "unknown", ["auto-on"]],
        ["cancel", false, { code: 130, reason: null }, "failed", "unknown", ["auto-off"]],
        ["launch", true, { code: null, reason: "launcher-failed" }, "unconfirmed", "unknown", ["auto-on"]],
        ["vanished", false, { code: null, reason: "vanished" }, "unconfirmed", "unknown", ["auto-off"]],
        ["missed", true, { code: 0, reason: null }, "unconfirmed", "unknown", ["auto-on"]],
        ["disk", true, { code: 0, reason: null }, "stale", "active", ["auto-on"]],
        ["choice", true, { code: 0, reason: null }, "stale", "active", ["auto-on"]],
        ["disabled", false, { code: 0, reason: null }, "stale", "inactive", ["auto-off"]],
        ["replaced", true, { code: 0, reason: null }, "stale", "active", ["auto-on"]],
        ["refused", true, { code: 0, reason: null }, "unconfirmed", "active", ["auto-on", ["save", true]]],
        ["lost", false, { code: 0, reason: null }, "unconfirmed", "inactive", ["auto-off", ["save", false]]]
    ]) check("attended access " + name, run(wanted, name, end), [null, result, grant, calls]);
}
autoAccessSuite(load(LOGIC), report);

// Each control removes one rule from a copy of the judge and keeps the text
// around it; the suite must fail on every copy. The copy sits at the
// judge's own place in a temporary tree, beside the files it imports.
const ARGUMENT_CONTROLS = [
    ["at most sixteen arguments", "if (!Array.isArray(args) || args.length > ARGS_MAX)", "if (!Array.isArray(args))"],
    ["arguments are a list", "if (!Array.isArray(args) || args.length > ARGS_MAX)", "if (args.length > ARGS_MAX)"],
    ["an argument is a string", "typeof arg === \"string\" && arg.length > 0", "arg.length > 0"],
    ["an argument is not empty", "typeof arg === \"string\" && arg.length > 0 && ", "typeof arg === \"string\" && "],
    ["an argument is at most 256 characters", "Array.from(arg).length <= ARG_MAX && ", ""],
    ["an argument holds no control character", " && !CONTROL_CHARACTER.test(arg);", ";"],
];
const CONFIG_CONTROLS = [
    ["a launch key has a slash", "if (slash === -1 || !NAME_PATTERN.test(key.slice(slash + 1)))", "if (!NAME_PATTERN.test(key.slice(slash + 1)))"],
    ["a launch key's name is a name", "if (slash === -1 || !NAME_PATTERN.test(key.slice(slash + 1)))", "if (slash === -1)"],
];
const CONTROLS = [
    ["access is a fixed verb", 'wanted ? "auto-on" : "auto-off"', 'wanted ? "grant" : "revoke"'],
    ["access needs a boolean", 'if (typeof wanted !== "boolean") return tuiRefusal(AUTO_ACCESS_KEY, "args");', ""],
    ["a gone wait is matched to its run by key and run", "return row.key === key && row.run === run;", "return row.key === key;"],
    ["a gone wait of a run still awaited is logged", "logs: awaited ? [prefix + \" reason=gone \"", "logs: false ? [prefix + \" reason=gone \""],
    ["a gone wait of a run no longer awaited logs nothing", "if (completion.status === 0 && completion.code === TUI_WAIT_GONE) {", "if (false) {"],
    ["tui is an object", "if (!isPlainObject(tui))\n        return \"tui must be an object", "if (false)\n        return \"tui must be an object"],
    ["tui declares a script", "if (names.length === 0)", "if (false)"],
    ["tui needs its capability", "if (capabilities.indexOf(\"tui\") === -1)", "if (false)"],
    ["a script name is a name", "if (!ConfigLogic.NAME_PATTERN.test(name))\n            return \"tui name ", "if (false)\n            return \"tui name "],
    ["a script entry is an object", "if (!isPlainObject(row))\n            return at + \" must be an object\";", "if (false)\n            return at + \" must be an object\";"],
    ["a script entry holds known keys", "if (TUI_KEYS.indexOf(keys[k]) === -1)", "if (false)"],
    ["a script matches the path rule", "|| !TUI_SCRIPT.test(row.script))", ")"],
    ["a script segment is neither dot nor hidden", "/^tui(\\/[A-Za-z0-9_][A-Za-z0-9._-]*)+$/", "/^tui(\\/[A-Za-z0-9._-]+)+$/"],
    ["a title is required", "if (!tuiText(row.title))", "if (false)"],
    ["text is not blank", "value.trim().length > 0 && ", ""],
    ["text is at most 60 characters", "Array.from(value).length <= TUI_TEXT_MAX && ", ""],
    ["text holds no control character", " && !TuiArguments.CONTROL_CHARACTER.test(value);", ";"],
    ["a size is a window class", "row.size !== undefined && TUI_SIZES.indexOf(row.size) === -1", "false"],
    ["a presentation is known", "row.presentation !== undefined && TUI_PRESENTATIONS.indexOf(row.presentation) === -1", "false"],
    ["an entry is an object", "if (!isPlainObject(entry))\n        return at + \".entry must be an object\";", "if (false)\n        return at + \".entry must be an object\";"],
    ["an entry holds known keys", "if (TUI_ENTRY_KEYS.indexOf(entryKeys[e]) === -1)", "if (false)"],
    ["an entry has a label", "if (!tuiText(entry.label))", "if (false)"],
    ["an entry icon is shipped", "if (typeof entry.icon !== \"string\" || !hasOwn(Lucide.ICONS, entry.icon))", "if (false)"],
    ["an entry has a group", "if (!tuiText(entry.group))", "if (false)"],
    ["an entry settings is a boolean", "if (entry.settings !== undefined && typeof entry.settings !== \"boolean\")", "if (false)"],
    ["a listed screen carries its settings mark", "settings: manifest.tui[name].entry.settings === true };", "settings: false };"],
    ["the tui judge runs the window judge", "        var windowError = tuiWindowError(at, row);\n        if (windowError !== \"\")\n            return windowError;\n", ""],
    ["the tui judge runs the entry judge", "        var entryError = tuiEntryError(at, row.entry);\n        if (entryError !== \"\")\n            return entryError;\n", ""],
    ["a core TUI name is a name", "if (!ConfigLogic.NAME_PATTERN.test(name))\n        return \"core TUI name ", "if (false)\n        return \"core TUI name "],
    ["a core row is an object", "if (!isPlainObject(row))\n        return at + \" must be an object\";", "if (false)\n        return at + \" must be an object\";"],
    ["a core row holds known keys", "if (CORE_TUI_KEYS.indexOf(keys[k]) === -1)", "if (false)"],
    ["a core row holds every key", "if (row[CORE_TUI_KEYS[m]] === undefined)", "if (false)"],
    ["a core command is judged", " || !CORE_TUI_COMMAND.test(row.argv[0]))", ")"],
    ["a core command is a core file name", "var CORE_TUI_COMMAND = /^vgshell(-[a-z]+)*$/;", "var CORE_TUI_COMMAND = /^[a-z\\/-]+$/;"],
    ["a core row's arguments are judged", "if (!tuiArgsValid(row.argv.slice(1)))", "if (false)"],
    ["a core row's window is judged", "    var windowError = tuiWindowError(at, row);\n    if (windowError !== \"\")\n        return windowError;\n    return row.entry", "    return row.entry"],
    ["a core row's entry is judged", "return row.entry === null ? \"\" : tuiEntryError(at, row.entry);", "return \"\";"],
    ["a core row may have no entry", "return row.entry === null ? \"\" : tuiEntryError(at, row.entry);", "return tuiEntryError(at, row.entry);", "tui: core/dictation-setup.entry must be an object"],
    ["the core table throws on a defect", "if (error !== \"\")\n            throw new Error(\"tui: \" + error);", "if (false)\n            throw new Error(\"tui: \" + error);"],
    ["open resolves a core command under the core's bin/", "[coreBin + \"/\" + row.argv[0]]", "[row.argv[0]]"],
    ["the manager's actions are a table", "if (!hasOwn(MANAGER_TUIS, action))", "if (false)"],
    ["the manager refuses an unknown id", "if (typeof id !== \"string\" || source === null)", "if (false)"],
    ["the plugin update asks before it fast-forwards", "argv: [\"vgshell\", \"plugin\", \"update\"],", "argv: [\"vgshell\", \"plugin\", \"update\", \"--yes\"],"],
    ["the plugin remove asks before it deletes", "argv: [\"vgshell\", \"plugin\", \"remove\"],", "argv: [\"vgshell\", \"plugin\", \"remove\", \"--yes\"],"],
    ["the shared answer maps a focused live window", "return answer === tuiRefusal(key, \"busy\").answer ? \"ok\" : answer;", "return answer;"],
    ["the shared answer maps only its own busy key", "return answer === tuiRefusal(key, \"busy\").answer ? \"ok\" : answer;", "return /reason=busy$/.test(answer) ? \"ok\" : answer;"],
    ["the plugin update opens wide", "title: \"Update a plugin\",\n        size: \"wide\",", "title: \"Update a plugin\",\n        size: \"default\","],
    ["the manager's sources are known", "    throw new Error(\"manager: plugin source \" + JSON.stringify(source)", "    return { ok: false, answer: \"refused: bundled=\" + id };\n    throw new Error(\"manager: plugin source \" + JSON.stringify(source)"],
    ["the manager refuses a bundled plugin", "    case \"bundled\":\n        return { ok: false, answer: \"refused: bundled=\" + id };", "    case \"bundled\":"],
    ["the manager's update opens the plugin update", "    update: \"plugin-update\",", "    update: \"plugin-remove\","],
    ["the manager's remove opens the plugin remove", "    remove: \"plugin-remove\"\n", "    remove: \"plugin-update\"\n"],
    ["the manifest judge runs the tui judge", "var badTui = tuiError(raw.tui, capabilities, requirements);", "var badTui = \"\";"],
    ["the tui judge runs the requires judge", "        var requiresError = tuiRequiresError(at, row.requires, requirements);\n        if (requiresError !== \"\")\n            return requiresError;\n", ""],
    ["a requires is a list", "if (!Array.isArray(requires))\n        return at + \".requires must", "if (false)\n        return at + \".requires must"],
    ["an empty requires is accepted", "if (!Array.isArray(requires))\n        return at + \".requires must", "if (!Array.isArray(requires) || requires.length === 0)\n        return at + \".requires must"],
    ["a required command is declared", "if (declared.indexOf(requires[n]) === -1)\n            return at + \".requires.", "if (false)\n            return at + \".requires."],
    ["a required command is named once", "if (requires.indexOf(requires[n]) !== n)\n            return at + \".requires.", "if (false)\n            return at + \".requires."],
    ["a normalized requires is kept", "requires: row.requires === undefined ? null : row.requires.slice()", "requires: null"],
    ["the manifest carries its tui normalized", "manifest.tui = normalTui(raw.tui === undefined ? {} : raw.tui);", "manifest.tui = raw.tui;"],
    ["an absent size is default", "size: row.size === undefined ? \"default\" : row.size", "size: row.size"],
    ["an absent presentation is full", "presentation: row.presentation === undefined ? \"full\" : row.presentation", "presentation: row.presentation"],
    ["an absent entry is null", "entry: row.entry === undefined ? null : clone(row.entry)", "entry: row.entry"],
    ["edit refuses a parent path", "if (path.split(\"/\").indexOf(\"..\") !== -1)", "if (false)"],
    ["edit refuses a bad line", "if (!/^[1-9][0-9]*$/.test(text))", "if (false)"],
    ["run opens only a declared script", "if (typeof name !== \"string\" || !hasOwn(manifest.tui, name))", "if (false)"],
    ["run refuses a disabled plugin", "if (!enabled)\n        return tuiRefusal(name, \"disabled\");", "if (false)\n        return tuiRefusal(name, \"disabled\");"],
    ["run judges its arguments", "    if (!tuiArgsValid(args) || !tuiArgsValid(", "    if (false && !tuiArgsValid("],
    ["run counts the fixed arguments", "|| !tuiArgsValid(manifest.tui[name].args.concat(args === undefined ? [] : args)))", ")"],
    ["fixed arguments are a tui key", "\"entry\", \"requires\", \"args\"];", "\"entry\", \"requires\"];"],
    ["fixed arguments are judged", "if (row.args !== undefined && (!Array.isArray(row.args) || row.args.length === 0 || !tuiArgsValid(row.args)))", "if (false)"],
    ["fixed arguments come first", "[row.script].concat(row.args, args === undefined ? [] : args)", "[row.script].concat(args === undefined ? [] : args)"],
    ["run starts from the published snapshot", "dir: sourceDir + \"/\" + manifest.__revision", "dir: manifest.__sourceDir"],
    ["the launch names the plugin", "argv.push(\"--plugin\", plugin.id, \"--dir\", plugin.dir);", "argv.push(\"--dir\", plugin.dir);"],
    ["open needs a key with a slash", "if (scoped === null)\n        return tuiRefusal(key, \"undeclared\");", "if (false)\n        return tuiRefusal(key, \"undeclared\");"],
    ["the core's install picker runs vgshell pkg install", "argv: [\"vgshell\", \"pkg\", \"install\"]", "argv: [\"vgshell\", \"pkg\", \"remove\"]"],
    ["a core TUI is found in the table by its own key", "if (typeof name !== \"string\" || !hasOwn(core, name))", "if (typeof name !== \"string\" || core[name] === undefined)"],
    ["open lists only a core TUI with an entry", "if (!hasOwn(core, name) || core[name].entry === null)", "if (!hasOwn(core, name))"],
    ["open needs an entry", " || manifests[owner].tui[name].entry === null)", ")"],
    ["open refuses a disabled plugin", "if (enabledIds.indexOf(owner) === -1)", "if (false)"],
    ["open raises the notice for a script that lacks a command", "    if (lacking.length > 0)\n        return { ok: true, kind: \"install\", id: owner, name: name, commands: lacking };\n", ""],
    ["open's notice names the commands the script lacks", "return { ok: true, kind: \"install\", id: owner, name: name, commands: lacking };", "return { ok: true, kind: \"install\", id: owner, name: name, commands: missing[owner] };"],
    ["entries skip a script without an entry", "if (row.entry === null)\n            return;", "if (false)\n            return;"],
    ["entries list enabled plugins alone", "    enabledIds.forEach(function (id) {", "    Object.keys(manifests).forEach(function (id) {"],
    ["entries sort by key", "return rows.sort(function (a, b) { return a.key < b.key ? -1 : a.key > b.key ? 1 : 0; });", "return rows;"],
    ["a label is quoted unless one visible word", "/^[\\x21-\\x7e]+$/.test(name)", "true"],
    ["a crashed launcher is a failure", "if (completion.status === 0 && completion.code === 0)", "if (completion.code === 0)"],
    ["exit 69 is launcher-missing", "if (key !== AUTO_UPDATE_KEY && completion.status === 0 && completion.code === TUI_LAUNCHER_MISSING)\n        return \"tui: refused: tui=\"", "if (false)\n        return \"tui: refused: tui=\""],
    ["a busy key refuses", "if (runner.busy.indexOf(key) !== -1) {", "if (false) {"],
    ["a busy key asks for its window", "        refusal.action = \"focus\";\n", ""],
    ["a missing launcher refuses", "} else if (runner.launcher === \"missing\") {", "} else if (false) {"],
    ["a missing launcher asks for a probe", "        refusal.action = \"probe\";\n", ""],
    ["a runner refusal names its key", "    refusal.key = key;\n", ""],
    ["a launcher state outside the table throws", "if (TUI_LAUNCHER_STATES.indexOf(runner.launcher) === -1)", "if (false)"],
    ["run consults the runner after the judge", "    var refusal = tuiRunnerRefusal(runner, name, key);\n    if (refusal !== null)\n        return refusal;\n", ""],
    ["open consults the runner for a core TUI", "    var refusal = tuiRunnerRefusal(runner, label, key);\n    if (refusal !== null)\n        return refusal;\n    var row = core[name];", "    var row = core[name];"],
    ["open consults the runner for a plugin TUI", "    if (pluginRefusal !== null)\n        return pluginRefusal;\n", ""],
    ["a launch carries its record key and run", "    argv.push(\"--record\", key, \"--run\", run);\n", ""],
    ["a launcher that saw the record waits for the run", "if (completion !== null && completion.status === 0 && completion.code === 0)\n        return null;", "if (false)\n        return null;"],
    ["a crashed launcher fails its done", "if (completion !== null && completion.status === 0 && completion.code === 0)\n        return null;", "if (completion !== null && completion.code === 0)\n        return null;"],
    ["no terminal answers done launcher-missing", "if (completion !== null && completion.status === 0 && completion.code === TUI_LAUNCHER_MISSING)\n        return { code: null, reason: \"launcher-missing\", package: null };", "if (false)\n        return { code: null, reason: \"launcher-missing\", package: null };"],
    ["a record that is no JSON is refused", "    try {\n        value = JSON.parse(text);\n    } catch (e) {\n        return { ok: false, error: \"record is not JSON: \" + e.message };\n    }", "    value = JSON.parse(text);"],
    ["a record is an object", "if (!isPlainObject(value))\n        return { ok: false, error: \"record is not an object\" };", "if (false)\n        return { ok: false, error: \"record is not an object\" };"],
    ["a record key is a launch key", "if (!tuiKeyValid(value.key))", "if (false)"],
    ["a launch key's owner is core or a plugin id", "(scoped.owner === \"core\" || ConfigLogic.PLUGIN_ID_PATTERN.test(scoped.owner))", "true"],
    ["a record run matches the run pattern", "if (typeof value.run !== \"string\" || !TUI_RUN_PATTERN.test(value.run))", "if (typeof value.run !== \"string\")"],
    ["a record run is a string", "if (typeof value.run !== \"string\" || !TUI_RUN_PATTERN.test(value.run))", "if (!TUI_RUN_PATTERN.test(value.run))"],
    ["a record state is known", "if (TUI_RECORD_STATES.indexOf(value.state) === -1)", "if (false)"],
    ["a running record has no code", "if (!(value.code === null || (ended && Number.isInteger(value.code))))", "if (!(value.code === null || Number.isInteger(value.code)))"],
    ["an ended record's code is an integer", "(ended && Number.isInteger(value.code))", "(ended && typeof value.code === \"number\")"],
    ["a record has a startedAt", "if (typeof value.startedAt !== \"string\" || value.startedAt.length === 0)", "if (false)"],
    ["a record's endedAt fits its state", "if (ended ? typeof value.endedAt !== \"string\" || value.endedAt.length === 0 : value.endedAt !== null)", "if (false)"],
    ["a record's window has an app-id and a title", "if (!isPlainObject(value.window) || typeof value.window.appId !== \"string\" || typeof value.window.title !== \"string\")", "if (!isPlainObject(value.window))"],
    ["an ended record wins over its run's running one", "if (!hasOwn(runs, record.run) || TUI_RECORD_STATES.indexOf(record.state) > TUI_RECORD_STATES.indexOf(runs[record.run].state))", "if (true)"],
    ["the live run is the one that started last", "if (slot.running === null || record.startedAt > slot.running.startedAt)", "if (slot.running === null)"],
    ["the ended run is the one that started last", "} else if (slot.ended === null || record.startedAt > slot.ended.startedAt) {", "} else if (slot.ended === null) {"],
    ["the ended run is not the one that ended last", "} else if (slot.ended === null || record.startedAt > slot.ended.startedAt) {", "} else if (slot.ended === null || record.endedAt > slot.ended.endedAt) {"],
    ["a key whose runs ended is not busy", "if (runs.keys[key].running !== null && busy.indexOf(key) === -1)", "if (busy.indexOf(key) === -1)"],
    ["a busy key is listed once", "if (runs.keys[key].running !== null && busy.indexOf(key) === -1)", "if (runs.keys[key].running !== null)"],
    ["busy keys are sorted", "    return busy.sort();", "    return busy;"],
    ["state reads running from the live run", "running: slot.running !== null || pending.indexOf(key) !== -1,", "running: pending.indexOf(key) !== -1,"],
    ["state reads running from a launch with no record yet", "running: slot.running !== null || pending.indexOf(key) !== -1,", "running: slot.running !== null,"],
    ["state reads the code of the last ended run", "code: slot.ended === null ? null : slot.ended.code,", "code: null,"],
    ["state reads the end of the last ended run", "endedAt: slot.ended === null ? null : slot.ended.endedAt", "endedAt: null"],
    ["a running run's done waits", "if (!hasOwn(runs.runs, run) || runs.runs[run].state !== \"ended\")", "if (!hasOwn(runs.runs, run))"],
    ["a reaped run's done says vanished", "reason: record.code === null ? \"vanished\" : null", "reason: null"],
    ["a launched run waits until it ended", "if (!hasOwn(runs.runs, row.run) || runs.runs[row.run].state !== \"ended\")", "if (false)"],
    ["a listed running run waits after restart", "if (running !== null)\n            add(key, running.run);", "if (false)\n            add(key, running.run);"],
    ["a wait prints exactly one record line", "if (lines.length !== 1)\n        return { record: null, logs: [prefix + \" reason=stdout-lines count=\" + lines.length] };", "if (false)\n        return { record: null, logs: [prefix + \" reason=stdout-lines count=\" + lines.length] };"],
    ["a wait record is this run and ended", "if (judged.record.key !== key || judged.record.run !== run || judged.record.state !== \"ended\")", "if (false)"],
    ["a stale listed running record keeps its run's wait record", "return hasOwn(listedRunning, record.run) || latest[record.key] === record;", "return latest[record.key] === record;"],
    ["a listed ended record drops the wait record", "if (hasOwn(listedEnded, record.run))\n            return false;", "if (false)\n            return false;"],
    ["the latest wait record of a key is kept", "return hasOwn(listedRunning, record.run) || latest[record.key] === record;", "return hasOwn(listedRunning, record.run);"],
    ["a window matches the app-id", "        return w.appId === window.appId && ", "        return "],
    ["a window matches the title", "w.title === window.title && typeof w.address", "typeof w.address"],
    ["a window needs an address", "w.title === window.title && typeof w.address === \"string\" && w.address !== \"\";", "w.title === window.title;"],
    ["two windows alike are ambiguous", "if (matches.length > 1)\n        return { state: \"ambiguous\"", "if (false)\n        return { state: \"ambiguous\""],
    ["an address gets its prefix once", "address.indexOf(\"0x\") === 0 ? address : \"0x\" + address", "\"0x\" + address"],
    ["a reap line is parsed", "/^reaped=[a-z0-9.-]+\\/[a-z0-9-]+ run=[a-z0-9-]+$/.test(line)", "true"],
    ["a crashed reap is a failure", "else if (completion.status !== 0 || completion.code !== 0)", "else if (completion.code !== 0)"],
    ["a reap that never started is logged", "if (completion === null)\n        lines.push({ level: \"error\", text: \"tui: reap=unstarted\" });\n    else if", "if (false)\n        lines.push({ level: \"error\", text: \"tui: reap=unstarted\" });\n    else if"],
    ["exit 0 is present", "    if (completion.code === 0)\n        return \"present\";", "    if (false)\n        return \"present\";"],
    ["exit 69 is missing", "    if (completion.code === TUI_LAUNCHER_MISSING)\n        return \"missing\";", "    if (false)\n        return \"missing\";"],
    ["a crash keeps the state", "if (completion === null || completion.status !== 0)\n        return state;", "if (completion === null)\n        return state;"],
    ["a probe that answered logs nothing", "if (completion.status === 0 && (completion.code === 0 || completion.code === TUI_LAUNCHER_MISSING))", "if (completion.status === 0 && completion.code === 0)"],
    ["a probe that never started is logged", "if (completion === null)\n        return \"tui: probe=unstarted\";", "if (false)\n        return \"tui: probe=unstarted\";"],
    ["openTui opens a listed core row only", "if (!hasOwn(core, name) || core[name].entry === null)", "if (!hasOwn(core, name))"],
    ["a manager row lists only a script with an entry", ".filter(function (name) { return manifest.tui[name].entry !== null; })", ""],
    ["the manager's open answers unknown for no plugin", "if (manifest === null)\n        return { ok: false, answer: \"unknown: \" + tuiLabel(id) };\n    if (!listedTuis(manifest)", "if (manifest === null)\n        return { ok: false, answer: \"unknown\" };\n    if (!listedTuis(manifest)"],
    ["the manager's open refuses a name the row does not list", "if (!listedTuis(manifest).some(function (tui) { return tui.name === name; }))", "if (false)"],
    ["the manager's open asks for the named TUI", "return { ok: true, kind: \"tui\", name: name };", "return { ok: true, kind: \"tui\", name: id };"],
    ["a core request's arguments are judged", "    if (!tuiArgsValid(args))\n        return tuiRefusal(label, \"args\");", "    if (false) return tuiRefusal(label, \"args\");"],
    ["the kill switch release takes no extra arguments", 'if (name === "vpn-kill-switch-off" && (owner !== undefined || (args !== undefined && args.length !== 0)))', "if (false)"],
    ["the old absolute refusal", "    if (EDIT_CONTROL.test(path))", "    if (path.charAt(0) === \"/\")\n        return { ok: false, answer: \"refused: edit=\" + tuiLabel(path) + \" reason=absolute\" };\n    if (EDIT_CONTROL.test(path))"],
    ["a path holds no control character", "    if (EDIT_CONTROL.test(path))\n        return { ok: false, answer: \"refused: edit=path reason=control\" };\n", ""],
    ["a control refusal names no path", "answer: \"refused: edit=path reason=control\"", "answer: \"refused: edit=\" + path + \" reason=control\""],
    ["a home path expands", "path.indexOf(\"~/\") === 0 ? home + path.slice(1) : path", "path"],
    ["a folder opens in the file manager", "if (expanded.charAt(expanded.length - 1) !== \"/\")", "if (true)"],
    ["a relative folder sits under the configuration directory", ": configHome + \"/\" + expanded };", ": expanded };"],
    ["a folder takes no line", "    if (judged.args.length > 1)\n        return { ok: false, answer: \"refused: line=\" + judged.args[1] + \" reason=folder\" };\n", ""],
    ["an owned launch is keyed by its owner", "    return { key: tuiOwnKey(owner, name), label: name };", "    return { key: \"core/\" + name, label: name };"],
    ["a file action names the editor in the plugin's state", "return files ? names.concat([STATUS_FILE_TUI]) : names;", "return names;"],
    ["a core request's arguments follow its argv", "row.argv.slice(1), args === undefined ? [] : args)", "row.argv.slice(1))"],
    ["a launcher that never started is logged", "if (completion === null)\n        return \"tui: launcher=unstarted", "if (false)\n        return \"tui: launcher=unstarted"],
    ["an ssh name is judged", "if (!tuiArgsValid([name]) || typeof host", "if (typeof host"],
    ["an ssh host is judged", " || !TUI_SSH_HOST.test(host))", ")"],
    ["an ssh host is bounded", " || host.length > TUI_SSH_HOST_MAX || ", " || "],
    ["an ssh label is bounded", "[a-z0-9-]{0,62}(\\.[a-z0-9][a-z0-9-]{0,62})*$/", "[a-z0-9-]*(\\.[a-z0-9][a-z0-9-]*)*$/"],
    ["a launched ssh ends with code 0", "return failed === null ? { code: 0, reason: null } : { code: failed.code, reason: failed.reason };", "return failed === null ? failed : { code: failed.code, reason: failed.reason };"],
    ["the package judge reads the record's run", "PackageReview.packageOutcome(value.package, value.run, value.code)", "PackageReview.packageOutcome(value.package, \"\", value.code)"],
    ["the package judge reads the record's code", "PackageReview.packageOutcome(value.package, value.run, value.code)", "PackageReview.packageOutcome(value.package, value.run, 0)"],
    ["an accepted package outcome stays on the record", "package: outcome !== null && outcome.ok ? outcome.outcome : null };", "package: null };"],
    ["a refused package outcome keeps the record", "return { ok: true, record: record, packageError:", "return outcome !== null && !outcome.ok ? { ok: false, error: outcome.error } : { ok: true, record: record, packageError:"],
    ["a run's done carries its record's package", "package: record.package };", "package: null };"],
    ["a refused package outcome on the wait path is logged", "logs: judged.packageError === null ? [] :", "logs: true ? [] :"],
];

const temp = fs.mkdtempSync(path.join(os.tmpdir(), "tui-logic-control-"));
try {
    for (const [source, relative] of IMPORTS) {
        fs.mkdirSync(path.dirname(path.join(temp, relative)), { recursive: true });
        fs.symlinkSync(source, path.join(temp, relative));
    }
    const logicSource = fs.readFileSync(LOGIC, "utf8");
    const configSource = fs.readFileSync(CONFIG, "utf8");
    const argumentSource = fs.readFileSync(ARGUMENTS, "utf8");
    const logicCopy = path.join(temp, "shell", "Core", "PluginLogic.js");
    const configCopy = path.join(temp, "shell", "Core", "ConfigLogic.js");
    const argumentCopy = path.join(temp, "shell", "Commons", "TuiArguments.js");
    const controls = CONTROLS.map(row => [logicCopy, logicSource, ...row])
        .concat(CONFIG_CONTROLS.map(row => [configCopy, configSource, ...row]))
        .concat(ARGUMENT_CONTROLS.map(row => [argumentCopy, argumentSource, ...row]));
    for (const [file, source, label, needle, replacement, loadRefusal] of controls) {
        const count = source.split(needle).length - 1;
        if (count !== 1) { report("control: " + label + ": the text to replace occurs once", count, 1); continue; }
        fs.writeFileSync(logicCopy, logicSource);
        fs.writeFileSync(configCopy, configSource);
        fs.writeFileSync(argumentCopy, argumentSource);
        fs.writeFileSync(file, source.replace(needle, () => replacement));
        // A control whose rule the shipped CORE_TUIS table reaches when the
        // file loads names the refusal coreTuiTable throws; the load is its
        // red.
        if (loadRefusal !== undefined) {
            let thrown = "loaded";
            try { load(logicCopy); } catch (e) { thrown = e.message; }
            report("control: the shipped table refuses to load without the rule: " + label, thrown, loadRefusal);
            continue;
        }
        // Loaded outside the try, so a copy that does not evaluate fails the
        // suite instead of passing for a control.
        const ctx = load(logicCopy);
        let red = 0;
        try {
            suite(ctx, (name, got, want) => { if (JSON.stringify(got) !== JSON.stringify(want)) red += 1; });
        } catch (e) {
            red += 1;
        }
        report("control: the suite fails without the rule: " + label, red > 0, true);
    }
} finally {
    fs.rmSync(temp, { recursive: true, force: true });
}

if (failures > 0) { console.log("test-tui-logic: " + failures + " failing"); process.exit(1); }
console.log("test-tui-logic: ok");
