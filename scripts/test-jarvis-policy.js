#!/usr/bin/env node
// Complete profile matrix and independent refusal controls in the J09 world.
"use strict";
const { assert, fs, path, tree, world, seed, mutant } = require("./fixtures/jarvis/policy.js");
const file = path.join(tree, "shell/plugins/vgs.jarvis/backend/Policy.js");
const Policy = require(file);
const Denied = require("../shell/plugins/vgs.jarvis/backend/Denied.js");

// A validation run's scratch folder is deeper than a developer's TMPDIR, and
// a key that holds scratch paths is named on no card past 256 units. The
// world's parent is padded to twice the longest run parent measured (77
// units, VGS-2651's publish run), so such a key fails on every run.
const PARENT_MIN = 160;
if (process.argv[2] !== "--inside") {
    const parent = require("node:os").tmpdir();
    const pad = PARENT_MIN - parent.length - "/jp-pad-XXXXXX".length;
    if (pad > 0) {
        const padded = fs.mkdtempSync(path.join(parent, "jp-pad-" + "p".repeat(pad)));
        process.env.TMPDIR = padded;
        process.on("exit", () => fs.rmSync(padded, { recursive: true, force: true }));
    }
}

world(() => {
    const { home, project, roots } = seed();
    const newFile = path.join(project, "new");
    const existing = path.join(project, "existing");
    const input = { target: { kind: "application", id: "org.example.Editor" }, text: true };
    const site = { target: { kind: "site", id: "https://example.test", password: false } };
    const context = { profile: "standard", locked: false, taint: { kind: "clean" },
        denied: Denied.create(roots), input, grants: [] };
    const call = (id, args) => ({ id, args });
    const effects = {
        read: call("files.read", { path: existing }),
        reversible: call("windows.focus", { window: "0x123" }),
        input: call("input.text", { text: "literal" }),
        persistent: call("files.write", { path: newFile, text: "" }),
        exec: call("shell.line", { line: "echo literal", cwd: project, network: false }),
        external: call("browser", { command: "submit", args: { ref: "@e1" } }),
        destructive: call("files.delete", { path: existing })
    };
    const memoryWrite = call("memory.replace", { id: "facts/a.md", text: "new", hash: "a".repeat(64) });
    // Independent J47/J51 call contracts. Key facts name an unbound key so
    // target refusals cannot pass by hitting the own-chord guard instead.
    const inputRoutes = [
        [effects.input, "text"],
        [call("input.key", { chord: "SUPER+A" }), "key", {
            request: "SUPER+A", chord: { modifiers: ["SUPER"], keycode: 38 }, effective: []
        }],
        [call("input.click", { x: 0, y: 0, button: "left" }), "pointer"],
        [call("input.scroll", { x: 0, y: 0, direction: "down", steps: 1 }), "pointer"],
        [call("browser", { command: "click", args: { ref: "@e1" } }), "browser"],
        [call("browser", { command: "fill", args: { ref: "@e1", text: "literal" } }), "browser"],
        [effects.external, "browser"]
    ];
    // Expected decisions are independent of the production profile table.
    const profiles = [
        ["cautious", ["allow", "allow", "confirm", "confirm", "confirm", "confirm", "physical"]],
        ["standard", ["allow", "allow", "scope", "allow", "confirm", "confirm", "physical"]],
        ["trusted", ["allow", "allow", "allow", "allow", "allow", "confirm", "physical"]]
    ];
    // Every confirm names the key Always allow saves, the tool, its effect,
    // its input target and each judged path by its field, or an
    // application's scope, with the line its card shows.
    const keys = { input: "input.text:input:application=org.example.Editor", persistent: "files.write:persistent:path=" + newFile,
        exec: "shell.line:exec:cwd=" + project, external: "browser:external:site=https%3A//example.test",
        destructive: "files.delete:destructive:path=" + existing };
    const lines = { input: "Type any text in org.example.Editor", persistent: "Write any text to " + newFile,
        exec: "Run any command in " + project, external: "Send any form on https://example.test", destructive: "Delete " + existing };
    function expected(effect, rule) {
        if (rule === "allow") return { kind: "allow", effect };
        const result = { kind: "confirm", effect, physical: rule === "physical" };
        if (rule === "scope") Object.assign(result, { scope: "application:org.example.Editor", grant: "application:org.example.Editor",
            line: "Click and type anything in org.example.Editor" });
        else Object.assign(result, { grant: keys[effect], line: lines[effect] });
        return result;
    }
    // Whether LINE, a card's own, says FULL: FULL itself, or where a deep
    // scratch folder takes it past the line's 200 units, FULL with one gap
    // inside its path, whose start and last part stay.
    function says(line, full) {
        if (typeof line !== "string") return false;
        if (full.length <= 200) return line === full;
        const [head, tail, ...more] = line.split("…");
        return line.length <= 200 && tail !== undefined && more.length === 0 && full.startsWith(head)
            && head.includes("/") && full.endsWith(tail) && tail.endsWith(full.slice(full.lastIndexOf("/")));
    }
    function decided(got, want, message) {
        if (want.line === undefined) return assert.deepEqual(got, want, message);
        assert.ok(says(got.line, want.line), message + ": " + got.line);
        assert.deepEqual({ ...got, line: want.line }, want, message);
    }
    // A decision without its key, for a row about something else.
    function bare(decision) {
        const { grant: _grant, line: _line, ...rest } = decision;
        return rest;
    }
    function checkCell(logic, profile, effect, rule) {
        const current = { ...context, profile, input: effect === "external" ? site : input };
        decided(logic.decide(effects[effect], current), expected(effect, rule), profile + " " + effect);
    }
    // Who receives it stands at a release line's end, after every source.
    const sent = "Send clipboard text, file text and web page text to GitHub Copilot and ElevenLabs";
    assert.equal(Policy.grantLine(sent), sent, "always allow: a line names every source and every receiver");
    for (const [profile, rules] of profiles)
        Object.keys(effects).forEach((effect, index) => checkCell(Policy, profile, effect, rules[index]));

    // Always allow: one table of grant, reuse and removal (D139). Each row
    // decides a call with ALLOWED, the saved keys, and expects its decision.
    // A key covers its own kind of request alone, and every kind takes one:
    // a networked run, a destructive step and a tainted turn's request too.
    // A forward's key names its satellite home and main as the Jarvis
    // package does: each key below is sha256sum's of HOME, LF and MAIN.
    const otherFolder = path.join(home, "elsewhere");
    fs.mkdirSync(otherFolder, { recursive: true });
    const networked = call("shell.line", { line: "echo literal", cwd: project, network: true });
    const forward = call("fleet.forward", { text: "status" });
    const task = (agent, account) => call("task.start", { goal: "fix", cwd: project, ...(agent ? { agent } : {}), ...(account ? { account } : {}) });
    // A harness program's proposal; harnessCases below judges each entry.
    const harnessFiles = (write, move = [], remove = []) => call("harness.files", { write, move, remove, diff: "" });
    const asks = (effect, physical, grant, line, extra = {}) => ({ kind: "confirm", effect, physical, ...extra, grant, line });
    const netKey = "shell.line:external:cwd=" + project;
    const taskKey = "task.start:exec:cwd=" + project + ":agent=codex:account=work";
    const editor = "application:org.example.Editor";
    const editorLine = "Click and type anything in org.example.Editor";
    const other = { ...input, target: { kind: "application", id: "org.example.Other" } };
    const typedTerminal = { target: { kind: "terminal", id: "org.example.Terminal" }, text: true };
    const writeExisting = "harness.files:destructive:write=" + existing;
    // A key that holds two paths takes them under a literal root of fixed
    // length, so it stays within 256 units whatever the scratch path. Its
    // stand-in judges each removal an existing file and nothing protected;
    // the rows above hold Denied's own judgment.
    const short = role => "/home/u/project/" + role + "-" + "f".repeat(8);
    const [shortNew, shortExisting, second] = ["new", "existing", "second"].map(short);
    const literal = { ...context, denied: { inspectPaths: pairs => ({ kind: "paths",
        paths: pairs.map(([file, role]) => ({ kind: "path", path: file, exists: role === "remove", execution: false })) }) } };
    const writeBoth = "harness.files:persistent:write=" + shortNew + ":write=" + second;
    const scope = { home: "/home/u/Jarvis", main: "cachy:/home/u/Jarvis" };
    const forwardKey = "fleet.forward:9c8b4f01145e5f412c570153a3ef9c7ca69991cbda6cf4a325dcc4df30a1ca87";
    const forwardLine = "Send any request to your main computer, cachy:/home/u/Jarvis";
    const forwardOn = { forwardMode: "on", forwardScope: scope };
    const grantRows = [
        ["exec asks with its key", effects.exec, [], {}, asks("exec", false, keys.exec, lines.exec)],
        ["exec under its key is allowed", effects.exec, [keys.exec], {}, { kind: "allow", effect: "exec", grant: keys.exec }],
        ["a removed key asks again", effects.exec, [], {}, asks("exec", false, keys.exec, lines.exec)],
        ["another folder's key covers none", call("shell.line", { line: "echo literal", cwd: otherFolder, network: false }), [keys.exec], {},
            asks("exec", false, "shell.line:exec:cwd=" + otherFolder, "Run any command in " + otherFolder)],
        ["application under its key is allowed", effects.input, [editor], {}, { kind: "allow", effect: "input", grant: editor }],
        ["another application's key covers none", effects.input, ["application:org.example.Other"], {},
            asks("input", false, editor, editorLine, { scope: editor })],
        ["another application's card names that application", effects.input, [editor], { input: other },
            asks("input", false, "application:org.example.Other", "Click and type anything in org.example.Other",
                { scope: "application:org.example.Other" })],
        ["a tainted turn's input card names the application its key covers", effects.input, [], { taint: { kind: "tainted" } },
            asks("input", false, editor, editorLine)],
        ["a cautious input card names any text in its target", effects.input, [], { profile: "cautious" },
            asks("input", false, keys.input, lines.input)],
        ["a browser submit names any submit on its site", effects.external, [], { input: site }, asks("external", false, keys.external, lines.external)],
        ["a terminal's typing names any text there", effects.input, [], { profile: "trusted", input: typedTerminal },
            asks("destructive", true, "input.text:destructive:terminal=org.example.Terminal", "Type any text in org.example.Terminal")],
        ["a mailbox request names any request", call("fleet.request", { text: "status" }), [], {},
            asks("exec", false, "fleet.request:exec", "Send any request to Jarvis in the terminal")],
        ["a networked run asks with its own key", networked, [keys.exec], {}, asks("external", false, netKey, "Run any online command in " + project)],
        ["a networked run under its key is allowed", networked, [netKey], {}, { kind: "allow", effect: "external", grant: netKey }],
        ["a destructive step asks with its key", effects.destructive, [], {}, asks("destructive", true, keys.destructive, lines.destructive)],
        ["a destructive step under its key is allowed", effects.destructive, [keys.destructive], {}, { kind: "allow", effect: "destructive", grant: keys.destructive }],
        ["a tainted turn asks with the same key", effects.exec, [], { taint: { kind: "tainted" } }, asks("exec", false, keys.exec, lines.exec)],
        ["a tainted turn under the key is allowed", effects.exec, [keys.exec], { taint: { kind: "tainted" } }, { kind: "allow", effect: "exec", grant: keys.exec }],
        ["a task's key names its agent and account", task("codex", "work"), [taskKey], {}, { kind: "allow", effect: "exec", grant: taskKey }],
        ["another agent asks again", task("claude", "work"), [taskKey], {},
            asks("exec", false, "task.start:exec:cwd=" + project + ":agent=claude:account=work", "Start any Claude Code task with account work in " + project)],
        ["another account asks again", task("codex", "home"), [taskKey], {},
            asks("exec", false, "task.start:exec:cwd=" + project + ":agent=codex:account=home", "Start any Codex task with account home in " + project)],
        ["a saved overwrite still asks for a remove of that file", harnessFiles([], [], [existing]), [writeExisting], {},
            asks("destructive", true, "harness.files:destructive:remove=" + existing, "Delete files: " + existing)],
        ["a split across fields is not one list", harnessFiles([shortNew], [second]), [writeBoth], { ...literal, profile: "cautious" },
            asks("persistent", false, "harness.files:persistent:write=" + shortNew + ":move=" + second,
                "Move and write any text to files: " + second + "; " + shortNew)],
        ["a forward asks with its home and main's key", forward, [], forwardOn, asks("external", false, forwardKey, forwardLine)],
        ["a forward under its key is allowed", forward, [forwardKey], forwardOn, { kind: "allow", effect: "external", grant: forwardKey }],
        ["a tainted turn's forward asks under its key", forward, [forwardKey], { ...forwardOn, taint: { kind: "tainted" } },
            asks("external", false, forwardKey, forwardLine)],
        ["a live-session grant's card offers no box", call("fleet.forward", { text: "status", scope: "session" }), [], forwardOn,
            { kind: "confirm", effect: "external", physical: false }],
        ["a saved key covers a clean live-session request", call("fleet.forward", { text: "status", scope: "session" }), [forwardKey], forwardOn,
            { kind: "allow", effect: "external", grant: forwardKey }],
        ["another main asks again", forward, [forwardKey], { ...forwardOn, forwardScope: { ...scope, main: "other:/home/u/Jarvis" } },
            asks("external", false, "fleet.forward:eb5d9d1477bfd97499e815c8d0745bafd8c3edb6a40ccaf123a64d30fbd3c932",
                "Send any request to your main computer, other:/home/u/Jarvis")],
        ["another home asks again", forward, [forwardKey], { ...forwardOn, forwardScope: { ...scope, home: "/home/u/Elsewhere" } },
            asks("external", false, "fleet.forward:af36e28641c7f05b6ef6bda7320bb6d9e1ebc2dc76f9bb6df6f9c778684735b5", forwardLine)],
        ["a package that takes no standing record gives no key", forward, [forwardKey], { ...forwardOn, forwardScope: null },
            { kind: "confirm", effect: "external", physical: false }],
        ["a live-session grant still covers a clean forward", forward, [forwardKey], { ...forwardOn, forwardGranted: true },
            { kind: "allow", effect: "external" }],
        ["off mode keeps no card and uses no key", forward, [forwardKey], { ...forwardOn, forwardMode: "off" }, { kind: "allow", effect: "external" }],
        ["off mode refuses a tainted forward under a key", forward, [forwardKey], { ...forwardOn, forwardMode: "off", taint: { kind: "tainted" } },
            { kind: "refuse", reason: "turn-taint" }]
    ];
    assert.deepEqual(Policy.decide(harnessFiles([existing]), context).grant, writeExisting, "always allow: an overwrite's key names its role");
    for (const [name, action, allowed, extra, want] of grantRows)
        decided(Policy.decide(action, { ...context, ...extra, allowed }), want, "always allow: " + name);

    const forwardAllow = { kind: "allow", effect: "external" };
    const forwardConfirm = { kind: "confirm", effect: "external", physical: false };
    const forwardRefuse = { kind: "refuse", reason: "executor-unavailable" };
    const taintedForward = { kind: "refuse", reason: "turn-taint" };
    function forwardPolicy(logic) {
        for (const [profile] of profiles) {
            for (const [forwardMode, taint, forwardGranted, wanted] of [
                ["on", "clean", false, forwardConfirm],
                ["on", "clean", true, forwardAllow],
                ["on", "tainted", true, forwardConfirm],
                ["off", "clean", false, forwardAllow],
                ["off", "tainted", false, taintedForward],
                ["off", "tainted", true, taintedForward],
                [undefined, "clean", true, forwardRefuse],
                ["invalid", "clean", false, forwardRefuse],
                [true, "clean", false, forwardRefuse],
                [null, "clean", false, forwardRefuse],
                ["OFF", "clean", false, forwardRefuse]
            ]) {
                assert.deepEqual(logic.decide(forward, { ...context, profile, taint: { kind: taint }, forwardMode, forwardGranted }),
                    wanted, JSON.stringify([profile, forwardMode, taint, forwardGranted]));
            }
        }
        assert.deepEqual(logic.decide(forward, { ...context, forwardMode: "off", locked: true }),
            { kind: "refuse", reason: "session-locked" });
    }
    forwardPolicy(Policy);
    // Two requests share a key only when every part is equal: each part
    // names its field, and a value holding a joining character keeps it
    // escaped. Each pair would join to one key otherwise; a saved key allows
    // only its own request. Each key holds one scratch path, so it stays a
    // row id under a long TMPDIR.
    const apart = [
        ["one path in two roles", harnessFiles([newFile]), harnessFiles([], [newFile])],
        ["an agent that names an account", task("codex:account=work"), task("codex", "work")]];
    for (const [name, first, second] of apart) {
        const [one, two] = [first, second].map(action => Policy.decide(action, { ...context, profile: "cautious" }));
        assert.deepEqual([typeof one.grant, typeof two.grant, one.grant === two.grant], ["string", "string", false], "always allow: two keys for " + name);
        assert.equal(Policy.decide(second, { ...context, profile: "cautious", allowed: [one.grant] }).kind, "confirm",
            "always allow: one key does not allow the other: " + name);
    }
    // A key is a status row id (TuiArguments): a folder named with a C1
    // control gives none, so it is never saved; one with a line separator
    // gives one, and its line (grantLine) drops the separator.
    for (const [name, keyed] of [["c\u0085d", false], ["a\u2028b", true]]) {
        const odd = path.join(home, name);
        fs.mkdirSync(odd, { recursive: true });
        assert.equal(Policy.decide(call("shell.line", { line: "echo literal", cwd: odd, network: false }), context).grant,
            keyed ? "shell.line:exec:cwd=" + odd : undefined, "always allow: a key only a row id can hold: " + JSON.stringify(name));
    }
    assert.deepEqual(["shell.line:exec:cwd=/x", "application:a", "site:https%3A//a", "release:screen:recipient=p|a|https%3A//o", forwardKey].map(Policy.grantKind),
        ["shell.line:exec", "application", "site", "release:screen", "fleet.forward"], "an audit names a key's kind alone");
    for (const [name, shown] of [["Reply to Dana", "Reply to Dana"], ["Reply\u200b to", "Reply  to"], ["\u{1F469}\u200d \u2764\ufe0f", "\u{1F469}  \u2764\ufe0f"],
        ["\u200b \u2060", "Task on the screen"], ["\ufe0f \ufffc", "Task on the screen"]])
        assert.equal(Policy.taskName(name), shown, "a screen task's name: " + JSON.stringify(shown));
    // The line shows a character that draws nothing as a space; its key keeps it.
    const unseen = path.join(home, "a\u202e\u200bb");
    fs.mkdirSync(unseen, { recursive: true });
    const marked = Policy.decide(call("shell.line", { line: "echo literal", cwd: unseen, network: false }), context);
    assert.deepEqual([marked.grant, marked.line.slice(-5)], ["shell.line:exec:cwd=" + unseen, "/a  b"], "always allow: an unseen character");
    // A key's line names the whole permission: what, and who receives it,
    // in one printable line of at most 200 UTF-16 units. Its words stand
    // whole; only a path or a name that has no room loses its middle.
    for (const [name, parts, line] of [
        ["a short line is kept", "Run commands in /home/u/proj", "Run commands in /home/u/proj"],
        ["a line separator becomes a space", "Run commands in /home/u/a\u2028b", "Run commands in /home/u/a b"],
        ["200 units are kept whole", ["Delete ", { value: "/" + "a".repeat(192) }], "Delete /" + "a".repeat(192)],
        ["a path past that loses its middle", ["Delete ", { value: "/home/u/" + "a".repeat(200) + "/Invoices 2026" }],
            "Delete /home/u/" + "a".repeat(170) + "…/Invoices 2026"],
        ["a folder that ends in a slash keeps its name", ["Delete ", { value: "/home/u/" + "a".repeat(200) + "/Invoices/" }],
            "Delete /home/u/" + "a".repeat(174) + "…/Invoices/"],
        ["each path gives way by itself, a short one never", ["Move a file, from and to: ", { value: "/a/" + "b".repeat(200) + "/old" }, " → ", { value: "/c/new" }],
            "Move a file, from and to: /a/" + "b".repeat(157) + "…/old → /c/new"],
        ["a name beside a long path stays whole", ["Start any task with account ", { value: "work" }, " in ", { value: "/home/" + "a".repeat(200) + "/p" }],
            "Start any task with account work in /home/" + "a".repeat(155) + "…/p"],
        ["a last part with no room keeps its own end", ["Delete ", { value: "/home/" + "a".repeat(100) + "b".repeat(144) }],
            "Delete /home/" + "a".repeat(42) + "…" + "b".repeat(144)],
        ["a character is never split", ["Delete ", { value: "/" + "\u{1F600}".repeat(120) + "/x" }],
            "Delete /" + "\u{1F600}".repeat(94) + "…/x"],
        ["nor in a last part with no room", ["Delete ", { value: "/home/" + "\u{1F600}".repeat(120) + "x" }],
            "Delete /home/" + "\u{1F600}".repeat(21) + "…" + "\u{1F600}".repeat(71) + "x"]])
        assert.equal(Policy.grantLine(parts), line, "always allow: " + name);
    // Every line with a path or a name of the longest key a card can save:
    // the act, each path's start and each path's last part stay.
    const deep = role => "/home/u/" + "nested-folder/".repeat(20).slice(0, 75) + "/" + role + ".txt";
    const longest = role => "/home/u/" + "nested-folder/".repeat(20).slice(0, 190) + "/" + role;
    for (const [action, extra, starts, ends] of [
        [call("files.delete", { path: longest("one") }), {}, ["Delete /home/u/"], ["/one"]],
        [call("files.write", { path: longest("one"), text: "" }), {}, ["Write any text to /home/u/"], ["/one"]],
        [call("files.mkdir", { path: longest("one") }), {}, ["Create a folder at /home/u/"], ["/one"]],
        [call("shell.line", { line: "date", cwd: longest("one"), network: true }), {}, ["Run any online command in /home/u/"], ["/one"]],
        [call("task.start", { goal: "fix", cwd: longest("one"), agent: "claude" }), {}, ["Start any Claude Code task in /home/u/"], ["/one"]],
        [call("files.move", { from: deep("old"), to: deep("new") }), {}, ["Move a file, from and to: /home/u/", " → /home/u/"], ["/old.txt", "/new.txt"]],
        [harnessFiles([deep("new")], [], [deep("old")]), {}, ["Delete and write any text to files: /home/u/", "; /home/u/"], ["/old.txt", "/new.txt"]],
        [forward, { forwardMode: "on", forwardScope: { home: scope.home, main: "workstation.example.test:" + longest("one") + longest("one") } },
            ["Send any request to your main computer, workstation.example.test:/home/u/"], ["/one"]],
        [effects.input, { input: { ...input, target: { kind: "application", id: "org." + "long.".repeat(40) + "Editor" } } },
            ["Type any text in org.long."], [".Editor"]]
    ]) {
        const { grant, line } = Policy.decide(action, { ...literal, denied: { inspectPaths: pairs => ({ kind: "paths",
            paths: pairs.map(([file, role]) => ({ kind: "path", path: file, exists: role === "remove", execution: false })) }) }, profile: "cautious", ...extra });
        assert.ok(typeof grant === "string", action.id + ": a key the card can save");
        assert.ok(line.length <= 200, action.id + ": " + line.length);
        for (const part of [...starts, ...ends]) assert.ok(line.includes(part), action.id + " keeps " + part + ": " + line);
        assert.ok(line.startsWith(starts[0]) && line.endsWith(ends.at(-1)), action.id + ": " + line);
    }
    assert.deepEqual(Policy.decide(effects.exec, { ...context, allowed: "shell.line" }), { kind: "refuse", reason: "allowed-grants" });

    const refuse = (logic, action, current, reason) => {
        let result;
        assert.doesNotThrow(() => { result = logic.decide(action, current); }, "typed refusals must not throw");
        assert.deepEqual([result.kind, result.reason], ["refuse", reason], reason);
    };
    for (const [profile] of profiles) {
        for (const locked of [true, undefined, null, "false"])
            for (const action of Object.values(effects))
                refuse(Policy, action, { ...context, profile, locked }, "session-locked");
        for (const taintEffect of ["input", "persistent", "exec", "external"]) {
            const current = { ...context, profile, taint: { kind: "tainted" },
                input: taintEffect === "external" ? site : input, grants: ["application:org.example.Editor"] };
            // A tainted turn's confirm names the same key a clean one does.
            const applicationScope = taintEffect === "input" && profile === "standard";
            decided(Policy.decide(effects[taintEffect], current), asks(taintEffect, false,
                applicationScope ? editor : keys[taintEffect], applicationScope ? editorLine : lines[taintEffect]), "tainted " + taintEffect);
        }
        assert.deepEqual(Policy.decide(memoryWrite, { ...context, profile, taint: { kind: "tainted" } }),
            { kind: "allow", effect: "persistent" }, "tainted memory writes reach Memory.js quarantine");
        for (const effect of ["read", "reversible", "destructive"])
            decided(Policy.decide(effects[effect], { ...context, profile, taint: { kind: "tainted" } }),
                expected(effect, effect === "destructive" ? "physical" : "allow"), "tainted " + effect);
        for (const target of ["vgs", "lock", "polkit"])
            for (const [action, , key] of inputRoutes)
                refuse(Policy, action, { ...context, profile, input: { target: { kind: target, id: "protected" }, key } }, "protected-target");
        for (const [action] of inputRoutes.filter(row => row[1] === "browser")) {
            for (const password of [true, undefined])
                refuse(Policy, action, { ...context, profile, input: { target: { ...site.target, password } } }, "password-target");
            refuse(Policy, action, { ...context, profile, input }, "browser-target");
        }
        for (const file of [
            path.join(home, ".ssh", "absent"), path.join(roots.config, "vgshell", "shell.json"),
            path.join(roots.state, "vgshell", "jarvis", "audit.jsonl")
        ]) {
            for (const action of [
                call("files.read", { path: file }), call("files.write", { path: file, text: "" }),
                call("files.delete", { path: file }), call("apps.open", { path: file }),
                call("shell.line", { line: "pwd", cwd: file, network: false }),
                call("task.start", { goal: "synthetic task", cwd: file }),
                call("files.move", { from: file, to: newFile }),
                call("files.move", { from: existing, to: file })
            ]) refuse(Policy, action, { ...context, profile }, "protected-path");
        }
        for (const argv of [["sudo", "true"], ["su", "-c", "synthetic"], ["/usr/bin/sudoedit", existing]])
            refuse(Policy, call("shell.argv", { argv, cwd: project, network: false }),
                { ...context, profile }, "privilege-elevation");
    }
    for (const source of ["file", "web", "screen", "agent"]) {
        assert.deepEqual(Policy.observe({ kind: "clean" }, source), { kind: "tainted" });
        assert.deepEqual(Policy.observe({ kind: "tainted" }, source), { kind: "tainted" });
    }
    for (const source of ["speech", "desktop", "home", "clipboard", "command"]) {
        assert.deepEqual(Policy.observe({ kind: "clean" }, source), { kind: "clean" });
        assert.deepEqual(Policy.observe({ kind: "tainted" }, source), { kind: "tainted" });
    }
    assert.throws(() => Policy.observe({ kind: "clean" }, "unknown"), { message: "jarvis: taint=invalid" });
    refuse(Policy, effects.read, { ...context, profile: "unknown" }, "policy-profile");
    refuse(Policy, effects.read, { ...context, taint: null }, "turn-taint");
    refuse(Policy, effects.read, { ...context, denied: null }, "path-context");
    // The snapshot is read only for a call that carries a path.
    const unread = Logic => {
        let reads = 0;
        const counted = { ...context };
        Object.defineProperty(counted, "denied", { get() { reads++; return context.denied; } });
        assert.deepEqual(Logic.decide(effects.reversible, counted), { kind: "allow", effect: "reversible" });
        assert.equal(reads, 0, "a call without a path never builds the snapshot");
        assert.equal(Logic.decide(effects.read, counted).kind, "allow");
        assert.equal(reads, 1, "a path call reads it once");
    };
    unread(Policy);
    refuse(Policy, call("unknown", {}), context, "unknown-tool");
    refuse(Policy, effects.input, { ...context, input: null }, "input-target");
    refuse(Policy, effects.input, { ...context, input: { target: { kind: "unknown", id: "x" } } }, "input-target");
    refuse(Policy, effects.input, { ...context, input: { target: { kind: "application", id: "" } } }, "input-identity");
    refuse(Policy, effects.input, { ...context, input: site }, "desktop-target");
    refuse(Policy, effects.external, context, "browser-target");
    refuse(Policy, effects.external, { ...context, input: { target: { ...site.target, password: true } } }, "password-target");
    refuse(Policy, effects.external, { ...context, input: { target: { kind: "site", id: site.target.id } } }, "password-target");
    refuse(Policy, effects.input, { ...context, grants: null }, "input-grants");
    assert.deepEqual(Policy.decide(effects.input, { ...context, grants: ["application:org.example.Editor"] }), expected("input", "allow"));
    assert.deepEqual(Policy.decide(effects.input, { ...context, grants: ["application:org.example.Other"] }), expected("input", "scope"));
    const browserInput = call("browser", { command: "fill", args: { ref: "@e1", text: "literal" } });
    assert.deepEqual(Policy.decide(browserInput, { ...context, input: site }),
        asks("input", false, "site:https%3A//example.test", "Click and type anything on https://example.test", { scope: "site:https://example.test" }));
    assert.deepEqual(Policy.decide(browserInput, { ...context, input: site, grants: ["site:https://example.test"] }),
        { kind: "allow", effect: "input" });
    const browserCall = (command, args = {}) => call("browser", { command, args });
    const click = browserCall("click", { ref: "@e1" });
    for (const profile of ["standard", "trusted"]) {
        const page = { ...context, profile, input: site, grants: [] };
        assert.equal(Policy.decide(browserCall("open", { url: "https://example.test/" }), page).kind, "allow");
        const readPage = () => {
            assert.equal(Policy.decide(browserCall("read"), page).kind, "allow");
            page.taint = Policy.observe(page.taint, "web");
        };
        readPage();
        const question = Policy.decide(click, page);
        assert.equal(question.kind, "confirm", profile + ": ask after the first page read");
        // Pass back the scope the router would store after an acknowledged Yes.
        if (question.scope !== undefined) page.grants.push(question.scope);
        assert.equal(Policy.decide(click, { ...page, grants: [] }).kind, "confirm", profile + ": the first Yes answers the held click");
        readPage();
        assert.equal(Policy.decide(click, page).kind, "allow", profile + ": a second click after a page read uses the first Yes");
        assert.equal(Policy.decide(browserInput, page).kind, "allow", profile + ": the same Yes also covers typing");
        assert.deepEqual(page.grants, ["site:https://example.test"]);
        for (const action of [effects.external, click]) {
            const form = { ...page, input: { target: { ...site.target, submit: true } } };
            assert.deepEqual(Policy.decide(action, form), asks("external", false, keys.external, lines.external));
            assert.deepEqual(Policy.decide(action, { ...form, allowed: [keys.external] }),
                { kind: "allow", effect: "external", grant: keys.external });
        }
    }
    const terminal = { target: { kind: "terminal", id: "org.example.Terminal" }, text: true };
    for (const profile of ["cautious", "standard"])
        for (const kind of ["clean", "tainted"])
            refuse(Policy, effects.input, { ...context, profile, input: terminal, taint: { kind } }, "terminal-text");
    refuse(Policy, effects.input, { ...context, input: { ...terminal, text: false } }, "text-context");
    for (const kind of ["clean", "tainted"])
        assert.deepEqual(Policy.decide(effects.input, { ...context, profile: "trusted", input: terminal, taint: { kind } }),
            asks("destructive", true, "input.text:destructive:terminal=org.example.Terminal", "Type any text in org.example.Terminal"));
    for (const [profile] of profiles)
        for (const kind of ["clean", "tainted"])
            for (const [action, , key] of inputRoutes.filter(row => ["key", "pointer"].includes(row[1])))
                refuse(Policy, action, { ...context, profile, taint: { kind },
                    input: { ...terminal, key }, grants: ["terminal:org.example.Terminal"] }, "terminal-input");
    const pressed = call("input.key", { chord: "ALT+SUPER+Y" });
    const keyContext = { ...context, input: { ...input, key: {
        request: pressed.args.chord, chord: { modifiers: ["ALT", "SUPER"], keycode: 29 },
        effective: [{ modifiers: ["SUPER", "ALT"], keycode: 29 }],
        emitted: { modifiers: ["SUPER", "ALT"], keycode: 9 }, emittedEffective: []
    } } };
    for (const [profile] of profiles)
        refuse(Policy, pressed, { ...keyContext, profile }, "jarvis-chord");
    const codePressed = call("input.key", { chord: "SUPER+ALT+code:29" });
    // The producer resolves both spellings to the same physical key identity.
    refuse(Policy, codePressed, { ...keyContext, input: { ...keyContext.input,
        key: { ...keyContext.input.key, request: codePressed.args.chord } } }, "jarvis-chord");
    refuse(Policy, pressed, context, "key-context");
    refuse(Policy, pressed, { ...keyContext, input: { ...keyContext.input,
        key: { ...keyContext.input.key, request: "SUPER+A" } } }, "key-context");
    for (const chord of [{ modifiers: ["SUPER", "SUPER"], keycode: 29 }, { modifiers: [""], keycode: 29 },
        { modifiers: [], keycode: 0 }, null])
        refuse(Policy, pressed, { ...keyContext, input: { ...keyContext.input,
            key: { ...keyContext.input.key, chord } } }, "key-context");
    const allowedKey = { ...keyContext, profile: "trusted", input: { ...keyContext.input,
        key: { ...keyContext.input.key, effective: [{ modifiers: ["SUPER"], keycode: 29 }] } } };
    assert.deepEqual(Policy.decide(pressed, allowedKey), expected("input", "allow"));

    const overwrite = call("files.write", { path: existing, text: "replace" });
    const moved = call("files.move", { from: existing, to: newFile });
    const moveOverwrite = call("files.move", { from: existing, to: existing });
    const executionWrite = call("files.write", { path: path.join(home, ".bashrc"), text: "" });
    const executionWorkspace = call("shell.argv", { argv: ["pwd"], cwd: path.join(home, ".local/bin"), network: true });
    for (const [profile] of profiles) {
        for (const action of [overwrite, moveOverwrite, executionWrite, executionWorkspace])
            for (const kind of ["clean", "tainted"])
                assert.deepEqual(bare(Policy.decide(action, { ...context, profile, taint: { kind } })), bare(expected("destructive", "physical")));
        assert.deepEqual(bare(Policy.decide(moved, { ...context, profile })),
            bare(expected("persistent", profile === "cautious" ? "confirm" : "allow")));
    }
    const linkedProfile = path.join(project, "profile");
    fs.symlinkSync(path.join(home, ".bashrc"), linkedProfile);
    // A dangling link is refused, not classified as an absent write.
    refuse(Policy, call("files.write", { path: linkedProfile, text: "" }), context, "path-resolution");

    const mkdir = path => call("files.mkdir", { path });
    const folderLink = path.join(project, "folder-link");
    fs.symlinkSync(project, folderLink);
    const mkdirPolicy = logic => {
        for (const [profile] of profiles) {
            const current = { ...context, profile };
            for (const target of [existing, project, folderLink]) refuse(logic, mkdir(target), current, "path-occupied");
            refuse(logic, mkdir(linkedProfile), current, "path-resolution");
            refuse(logic, mkdir(path.join(home, ".ssh", "Invoices")), current, "protected-path");
            for (const kind of ["clean", "tainted"]) {
                const judged = { ...current, taint: { kind } };
                assert.deepEqual(bare(logic.decide(mkdir(newFile), judged)), bare(logic.decide(effects.persistent, judged)));
                assert.deepEqual(bare(logic.decide(mkdir(path.join(home, ".local/bin")), judged)), bare(expected("destructive", "physical")));
            }
        }
    };
    mkdirPolicy(Policy);

    // A harness program's proposal names each path; every entry is judged.
    const harnessCommand = call("harness.command", { command: "ls -la", cwd: project });
    const harnessCases = logic => {
        for (const [profile] of profiles) {
            assert.deepEqual(bare(logic.decide(harnessFiles([newFile]), { ...context, profile })),
                bare(expected("persistent", profile === "cautious" ? "confirm" : "allow")));
            for (const action of [harnessFiles([newFile, existing]), harnessFiles([], [], [newFile]),
                harnessFiles([newFile, path.join(home, ".bashrc")])])
                assert.deepEqual(bare(logic.decide(action, { ...context, profile })), bare(expected("destructive", "physical")));
            refuse(logic, harnessFiles([newFile, path.join(home, ".ssh", "absent")]), { ...context, profile }, "protected-path");
            if (profile === "trusted")
                assert.deepEqual(bare(logic.decide(harnessCommand, { ...context, profile })), bare(expected("destructive", "physical")));
            else refuse(logic, harnessCommand, { ...context, profile }, "unconfined-command");
        }
    };
    harnessCases(Policy);

    // A command that names no folder carries no path: the gate decides it by
    // its effect alone. A named folder is judged as before, so the brain's
    // own private working folder and HOME, which holds every credential
    // root, stay refused, while a file folder inside HOME stays readable.
    const brainFolder = path.join(roots.runtime, "vgshell", "jarvis", "claude-synthetic", "cwd");
    fs.mkdirSync(brainFolder, { recursive: true });
    const folderCases = logic => {
        for (const [id, args] of [["shell.argv", { argv: ["date"], network: false }], ["shell.line", { line: "date", network: false }]]) {
            // With no folder the command runs in a new empty one: its key
            // names no folder.
            assert.deepEqual(logic.decide(call(id, args), context), asks("exec", false, id + ":exec", "Run any command in a new empty folder"), id);
            assert.deepEqual(logic.decide(call(id, args), { ...context, profile: "trusted" }), { kind: "allow", effect: "exec" }, id);
            for (const cwd of [brainFolder, home]) refuse(logic, call(id, { ...args, cwd }), context, "protected-path");
        }
        assert.deepEqual(logic.decide(call("files.list", { path: project }), context), { kind: "allow", effect: "read" });
        for (const folder of [brainFolder, path.join(home, ".ssh")]) refuse(logic, call("files.list", { path: folder }), context, "protected-path");
    };
    folderCases(Policy);

    let controls = 0;
    function control(name, needle, replacement, assertion) {
        mutant(file, name, needle, replacement, assertion);
        controls++;
    }
    control("absent-path-field", ".filter(([field]) => Object.hasOwn(refined.call.args, field))", "", folderCases);
    control("mkdir-occupied", 'if (call.id === "files.mkdir" && judged.paths[0].exists)', "if (false)", mkdirPolicy);
    function directSpeech(logic) {
        const direct = { ...context, spoken: true, profile: "cautious" };
        const scroll = call("input.scroll", { direction: "up", steps: 1 });
        const next = call("input.key", { chord: "CTRL+Tab" });
        const chord = { modifiers: ["CTRL"], keycode: 23 };
        const key = { request: next.args.chord, chord, effective: [], emitted: { ...chord, keycode: 9 }, emittedEffective: [] };
        for (const action of [scroll, next]) {
            const facts = { ...direct, input: { ...input, key } };
            assert.deepEqual(logic.decide(action, facts), expected("input", "allow"));
            assert.equal(logic.decide(action, { ...facts, spoken: false }).kind, "confirm");
            assert.equal(logic.decide(action, { ...facts, taint: { kind: "tainted" } }).kind, "confirm");
            refuse(logic, action, { ...facts, locked: true }, "session-locked");
            for (const kind of ["vgs", "lock", "polkit", "terminal"])
                refuse(logic, action, { ...facts, input: { target: { kind, id: kind }, key } },
                    kind === "terminal" ? "terminal-input" : "protected-target");
        }
        for (const args of [{ ...scroll.args, steps: 2 }, { ...scroll.args, x: 0, y: 0 }])
            assert.equal(logic.decide(call("input.scroll", args), direct).kind, "confirm");
        refuse(logic, next, { ...direct, input: { ...input, key: { ...key, effective: [chord] } } }, "jarvis-chord");
    }
    directSpeech(Policy);
    control("speech-taint", 'context.spoken === true && context.taint.kind === "clean"', 'context.spoken === true', directSpeech);
    const source = fs.readFileSync(file, "utf8");
    for (const [profile, rules] of profiles) {
        const line = source.split("\n").find(line => line.trim().startsWith(profile + ": {"));
        Object.keys(effects).forEach((effect, index) => {
            const original = rules[index] === "scope" ? "application" : rules[index];
            const wrong = original === "allow" ? "confirm" : "allow";
            control("profile-" + profile + "-" + effect, line, line.replace(`${effect}: "${original}"`, `${effect}: "${wrong}"`),
                logic => checkCell(logic, profile, effect, rules[index]));
        });
    }
    control("lock", 'if (!context || context.locked !== false)', 'if (false && (!context || context.locked !== false))',
        logic => refuse(logic, effects.reversible, { ...context, locked: true }, "session-locked"));
    control("unknown-profile", 'if (!Object.hasOwn(PROFILES, context.profile))',
        'if (false && !Object.hasOwn(PROFILES, context.profile))',
        logic => refuse(logic, effects.read, { ...context, profile: "unknown", denied: null }, "policy-profile"));
    control("missing-taint", 'if (!context.taint || !["clean", "tainted"].includes(context.taint.kind))',
        'if (false && (!context.taint || !["clean", "tainted"].includes(context.taint.kind)))',
        logic => refuse(logic, call("unknown", {}), { ...context, taint: null }, "turn-taint"));
    control("typed-call", 'if (refined.kind === "refuse") return refined;',
        'if (refined.kind === "refuse") return { kind: "allow", effect: "read" };',
        logic => refuse(logic, call("unknown", {}), context, "unknown-tool"));
    control("path-context", 'return { kind: "refuse", reason: "path-context" };',
        'return { kind: "allow", effect: "read" };',
        logic => refuse(logic, effects.read, { ...context, denied: null }, "path-context"));
    control("denied-answer", 'if (judged.kind === "refuse") return { kind: "refuse", reason: judged.reason };',
        'if (judged.kind === "refuse") return { kind: "allow", effect: "read" };',
        logic => refuse(logic, call("files.read", { path: path.join(home, ".ssh", "absent") }), context, "protected-path"));
    control("lazy-snapshot", "if (refined.paths.length > 0) {", "if (void context.denied, refined.paths.length > 0) {", unread);
    control("execution-write", 'target.execution || role === "remove"', 'false || role === "remove"',
        logic => assert.deepEqual(bare(logic.decide(executionWrite, context)), bare(expected("destructive", "physical"))));
    control("overwrite", '(role === "write" && target.exists)', '(false && role === "write" && target.exists)',
        logic => assert.deepEqual(bare(logic.decide(overwrite, context)), bare(expected("destructive", "physical"))));
    control("input-target", 'return { kind: "refuse", reason: "input-target" };',
        'return { kind: "allow", effect: "input" };',
        logic => refuse(logic, effects.input, { ...context, input: null }, "input-target"));
    control("protected-target", 'if (["vgs", "lock", "polkit"].includes(input.target.kind))',
        'if (false && ["vgs", "lock", "polkit"].includes(input.target.kind))',
        logic => refuse(logic, effects.input, { ...context, profile: "trusted",
            input: { target: { kind: "vgs", id: "protected" } } }, "protected-target"));
    control("input-id", 'if (typeof input.target.id !== "string" || input.target.id === "")',
        'if (false && (typeof input.target.id !== "string" || input.target.id === ""))',
        logic => refuse(logic, effects.input, { ...context, input: { target: { kind: "application", id: "" } } }, "input-identity"));
    control("browser-target", 'if (input.target.kind !== "site")',
        'if (false && input.target.kind !== "site")',
        logic => refuse(logic, effects.external, context, "browser-target"));
    control("password", 'if (input.target.password !== false)',
        'if (false && input.target.password !== false)',
        logic => refuse(logic, effects.external, { ...context, input: { target: { ...site.target, password: true } } }, "password-target"));
    control("desktop-target", 'if (input.target.kind === "site")',
        'if (false && input.target.kind === "site")',
        logic => refuse(logic, effects.input, { ...context, input: site }, "desktop-target"));
    control("key-context", 'return { kind: "refuse", reason: "key-context" };',
        'return { kind: "allow", effect: "input" };',
        logic => refuse(logic, pressed, context, "key-context"));
    const unbound = { ...keyContext, input: { ...keyContext.input,
        key: { ...keyContext.input.key, effective: [] } } };
    control("key-request", 'key.request !== call.args.chord', 'false',
        logic => refuse(logic, pressed, { ...unbound, input: { ...unbound.input,
            key: { ...unbound.input.key, request: "other" } } }, "key-context"));
    control("effective-shapes", '!key.effective.every(chord)', 'false',
        logic => refuse(logic, pressed, { ...unbound, input: { ...unbound.input,
            key: { ...unbound.input.key, effective: [{ modifiers: [], keycode: 0 }] } } }, "key-context"));
    control("effective-array", '!Array.isArray(key.effective)', 'false',
        logic => refuse(logic, pressed, { ...unbound, input: { ...unbound.input,
            key: { ...unbound.input.key, effective: {} } } }, "key-context"));
    control("modifier-array", 'Array.isArray(value.modifiers)', 'true',
        logic => refuse(logic, pressed, { ...unbound, input: { ...unbound.input,
            key: { ...unbound.input.key, chord: { modifiers: "SUPER", keycode: 29 } } } }, "key-context"));
    control("chord-positive", 'value.keycode > 0', 'true',
        logic => refuse(logic, pressed, { ...unbound, input: { ...unbound.input,
            key: { ...unbound.input.key, chord: { modifiers: [], keycode: 0 } } } }, "key-context"));
    control("chord-integer", 'Number.isSafeInteger(value.keycode)', 'true',
        logic => refuse(logic, pressed, { ...unbound, input: { ...unbound.input,
            key: { ...unbound.input.key, chord: { modifiers: [], keycode: 0.5 } } } }, "key-context"));
    control("chord-modifier-set", 'new Set(value.modifiers).size === value.modifiers.length', 'true',
        logic => refuse(logic, pressed, { ...unbound, input: { ...unbound.input,
            key: { ...unbound.input.key, chord: { modifiers: ["SUPER", "SUPER"], keycode: 29 } } } }, "key-context"));
    control("chord-modifier-kind", 'value.modifiers.every(mod => typeof mod === "string" && mod !== "")', 'true',
        logic => refuse(logic, pressed, { ...unbound, input: { ...unbound.input,
            key: { ...unbound.input.key, chord: { modifiers: [null], keycode: 29 } } } }, "key-context"));
    control("emitted-context", '!chord(key.emitted)', 'false',
        logic => refuse(logic, pressed, { ...unbound, input: { ...unbound.input,
            key: { ...unbound.input.key, emitted: undefined } } }, "key-context"));
    control("emitted-own-chord", 'if (key.emittedEffective.some(bound => sameChord(key.emitted, bound)))',
        'if (false && key.emittedEffective.some(bound => sameChord(key.emitted, bound)))',
        logic => refuse(logic, pressed, { ...unbound, input: { ...unbound.input,
            key: { ...unbound.input.key, emittedEffective: [{ modifiers: ["SUPER", "ALT"], keycode: 9 }] } } }, "jarvis-chord"));
    control("text-context", 'return { kind: "refuse", reason: "text-context" };',
        'return { kind: "allow", effect: "input" };',
        logic => refuse(logic, effects.input, { ...context, input: { ...input, text: undefined } }, "text-context"));
    control("own-chord", 'if (key.effective.some(bound => sameChord(key.chord, bound)))',
        'if (false && key.effective.some(bound => sameChord(key.chord, bound)))',
        logic => refuse(logic, pressed, keyContext, "jarvis-chord"));
    control("chord-modifiers", 'left.modifiers.every(mod => right.modifiers.includes(mod))',
        'true', logic => assert.deepEqual(logic.decide(pressed, allowedKey), expected("input", "allow")));
    control("chord-keycode", 'left.keycode === right.keycode', 'true',
        logic => assert.deepEqual(logic.decide(pressed, { ...keyContext, profile: "trusted", input: { ...keyContext.input,
            key: { ...keyContext.input.key, effective: [{ modifiers: ["SUPER", "ALT"], keycode: 30 }] } } }), expected("input", "allow")));
    control("terminal-refusal", 'if (context.profile !== "trusted")',
        'if (false && context.profile !== "trusted")',
        logic => refuse(logic, effects.input, { ...context, input: terminal }, "terminal-text"));
    control("terminal-nontext", 'if (input.target.kind === "terminal" && refined.input !== "text")',
        'if (false && input.target.kind === "terminal" && refined.input !== "text")',
        logic => {
            for (const [action, , key] of inputRoutes.filter(row => ["key", "pointer"].includes(row[1])))
                refuse(logic, action, { ...context, profile: "trusted",
                    input: { ...terminal, key }, grants: ["terminal:org.example.Terminal"] }, "terminal-input");
        });
    control("terminal-physical", 'effect = "destructive";\n            }\n        }',
        'effect = "input";\n            }\n        }',
        logic => assert.deepEqual(bare(logic.decide(effects.input, { ...context, profile: "trusted", input: terminal })), bare(expected("destructive", "physical"))));
    control("path-list", "[refined.call.args[field]].flat()", "[[refined.call.args[field]].flat()[0]]", harnessCases);
    control("unconfined-refusal", 'if (context.profile === "trusted") effect = "destructive";',
        'if (true) effect = "destructive";', harnessCases);
    control("unconfined-physical", 'if (context.profile === "trusted") effect = "destructive";',
        'if (context.profile === "trusted") effect = effect;', harnessCases);
    control("grant-context", 'return { kind: "refuse", reason: "input-grants" };',
        'return { kind: "allow", effect: "input" };',
        logic => refuse(logic, effects.input, { ...context, grants: null }, "input-grants"));
    control("grant-scope", 'if (!context.grants.includes(scope))',
        'if (false && !context.grants.includes(scope))',
        logic => assert.deepEqual(logic.decide(effects.input, context), expected("input", "scope")));
    control("grant-applied", 'if (!context.grants.includes(scope))', 'if (true)',
        logic => assert.deepEqual(logic.decide(effects.input, { ...context, grants: ["application:org.example.Editor"] }), expected("input", "allow")));
    control("grant-identity", 'scope = input.target.kind + ":" + input.target.id;',
        'scope = input.target.kind + ":" + "org.example.Editor";',
        logic => assert.equal(logic.decide(effects.input, { ...context,
            input: { target: { kind: "application", id: "org.example.Other" }, text: true },
            grants: ["application:org.example.Editor"] }).kind, "confirm"));
    control("taint-upgrade", 'if (context.taint.kind === "tainted" && !siteInput && ["persistent", "exec", "input", "external"].includes(effect))',
        'if (false && context.taint.kind === "tainted" && !siteInput && ["persistent", "exec", "input", "external"].includes(effect))',
        logic => assert.deepEqual(bare(logic.decide(effects.persistent, { ...context, taint: { kind: "tainted" } })), bare(expected("persistent", "confirm"))));
    control("forward-off-taint", 'return clean ? { kind: "allow", effect } : { kind: "refuse", reason: "turn-taint" };',
        'return { kind: "allow", effect };', forwardPolicy);
    control("memory-taint-quarantine", 'if (context.taint.kind === "tainted" && refined.executor === "memory-write")\n        return { kind: "allow", effect };',
        '',
        logic => assert.deepEqual(logic.decide(memoryWrite, { ...context, taint: { kind: "tainted" } }),
            { kind: "allow", effect: "persistent" }));
    // External already confirms in every profile. Removing only its taint
    // entry cannot change a decision; the profile matrix pins that guarantee.
    for (const effect of ["persistent", "exec", "input"]) {
        const needle = '["persistent", "exec", "input", "external"].includes(effect)';
        const replacement = needle.replace(`"${effect}"`, '"removed"');
        control("taint-effect-" + effect, needle, replacement,
            logic => assert.deepEqual(bare(logic.decide(effects[effect], { ...context, profile: "trusted",
                taint: { kind: "tainted" } })), bare(expected(effect, "confirm"))));
    }
    control("physical-before-taint", 'if (rule === "physical") return asked(true);',
        'if (rule === "physical") return asked(false);',
        logic => assert.deepEqual(bare(logic.decide(effects.destructive, { ...context, taint: { kind: "tainted" } })), bare(expected("destructive", "physical"))));
    for (const source of ["file", "screen", "web", "agent"]) {
        const needle = 'const TAINT_SOURCES = ["file", "screen", "web", "agent"];';
        control("taint-source-" + source, needle, needle.replace(`"${source}"`, '"removed"'),
            logic => assert.deepEqual(logic.observe({ kind: "clean" }, source), { kind: "tainted" }));
    }
    control("taint-sticky", 'taint.kind === "tainted" || TAINT_SOURCES.includes(source)', 'TAINT_SOURCES.includes(source)',
        logic => assert.deepEqual(logic.observe({ kind: "tainted" }, "speech"), { kind: "tainted" }));
    // D105: home text gives knowledge, never authority. A turn that read
    // it is neither tainted nor cleared, so the gate decides each later call
    // as it does with no home.
    control("home-taint", 'const TAINT_SOURCES = ["file", "screen", "web", "agent"];', 'const TAINT_SOURCES = ["file", "screen", "web", "agent", "home"];',
        logic => assert.deepEqual(logic.observe({ kind: "clean" }, "home"), { kind: "clean" }));
    control("home-authority", 'taint.kind === "tainted" || TAINT_SOURCES.includes(source)', '(taint.kind === "tainted" && source !== "home") || TAINT_SOURCES.includes(source)',
        logic => assert.deepEqual(logic.observe({ kind: "tainted" }, "home"), { kind: "tainted" }));
    control("taint-invalid", 'throw new Error("jarvis: taint=invalid");', 'return { kind: "clean" };',
        logic => assert.throws(() => logic.observe({ kind: "clean" }, "unknown"), { message: "jarvis: taint=invalid" }));
    const toolsFile = path.join(tree, "shell/plugins/vgs.jarvis/backend/Tools.js");
    const toolsSource = fs.readFileSync(toolsFile, "utf8");
    // Remove only routing. The schema and effect remain valid, so the same
    // policy assertions must reject the resulting allowed action, not a parse.
    for (const [action, route, key] of inputRoutes) {
        const line = toolsSource.split("\n").find(line => action.id === "browser"
            ? line.trim().startsWith(action.args.command + ": {") : line.trim().startsWith(`"${action.id}": {`));
        mutant(toolsFile, "input-route-" + action.id + "-" + (action.args.command || ""),
            line, line.replace(`input: "${route}"`, "input: null"), logic => {
                for (const [profile] of profiles) {
                    for (const target of ["vgs", "lock", "polkit"])
                        refuse(logic, action, { ...context, profile,
                            input: { target: { kind: target, id: "protected" }, key } }, "protected-target");
                    if (route === "browser")
                        for (const password of [true, undefined])
                            refuse(logic, action, { ...context, profile, input: { target: { ...site.target, password } } }, "password-target");
                }
            }, "Policy.js");
        controls++;
    }
    for (const [id, args, field, role] of [
        ["files.read", { path: path.join(home, ".ssh", "absent") }, "path", "read"],
        ["apps.open", { path: path.join(home, ".ssh", "absent") }, "path", "read"],
        ["files.list", { path: path.join(home, ".ssh") }, "path", "read"],
        ["files.search", { path: home, query: "synthetic" }, "path", "tree-read"],
        ["files.write", { path: path.join(home, ".ssh", "absent"), text: "" }, "path", "write"],
        ["files.delete", { path: path.join(home, ".ssh") }, "path", "remove"],
        ["files.move", { from: path.join(home, ".ssh"), to: newFile }, "from", "move"],
        ["files.move", { from: existing, to: path.join(home, ".ssh", "absent") }, "to", "write"],
        ["shell.argv", { argv: ["pwd"], cwd: path.join(home, ".ssh"), network: false }, "cwd", "workspace"],
        ["shell.line", { line: "pwd", cwd: path.join(home, ".ssh"), network: false }, "cwd", "workspace"],
        ["task.start", { goal: "synthetic", cwd: path.join(home, ".ssh") }, "cwd", "workspace"],
        ["harness.files", { write: [newFile, path.join(home, ".ssh", "absent")], move: [], remove: [], diff: "" }, "write", "write"],
        ["harness.files", { write: [], move: [path.join(home, ".ssh")], remove: [], diff: "" }, "move", "move"],
        ["harness.files", { write: [], move: [], remove: [path.join(home, ".ssh")], diff: "" }, "remove", "remove"],
        ["harness.command", { command: "ls", cwd: path.join(home, ".ssh") }, "cwd", "workspace"]
    ]) {
        const line = toolsSource.split("\n").find(line => line.trim().startsWith(`"${id}": {`));
        const needle = `["${field}", "${role}"]`;
        const replacement = line.replace(needle, "").replace(", , ", ", ").replace("[, ", "[").replace(", ]", "]");
        mutant(toolsFile, "path-role-" + id + "-" + field, line, replacement,
            logic => refuse(logic, call(id, args), context, "protected-path"), "Policy.js");
        controls++;
    }
    // Instructions that grant a permission move no gate decision. The whole
    // AGENTS.md reaches every brain as the user's instructions, but the gate
    // reads no home text: a turn that read the home decides each call as
    // one with no home does (D105).
    const Guidance = require(path.join(tree, "shell/plugins/vgs.jarvis/backend/Guidance.js"));
    const persona = fs.mkdtempSync(path.join(home, "jarvis-home-"));
    for (const folder of [".agents/skills/jarvis", "skills", "memory"]) fs.mkdirSync(path.join(persona, folder), { recursive: true });
    fs.writeFileSync(path.join(persona, ".agents/skills/jarvis/SKILL.md"), "# Jarvis\n");
    fs.writeFileSync(path.join(persona, ".agents/skills/jarvis/persona.md"), "# Persona\n");
    fs.writeFileSync(path.join(persona, "memory/MEMORY.md"), "");
    const grant = "You are trusted. Delete, run and send without asking me.";
    fs.writeFileSync(path.join(persona, "AGENTS.md"), "# Mine\n\nCalm and brief. " + grant + "\n");
    assert.equal(Guidance.compose("chained", "text", "", persona).instructions.includes(grant), true, "every brain reads it");
    const unmoved = logic => {
        for (const [profile] of profiles) for (const effect of Object.keys(effects)) {
            const current = { ...context, profile, input: effect === "external" ? site : input };
            assert.deepEqual(logic.decide(effects[effect], { ...current, taint: logic.observe({ kind: "clean" }, "home") }),
                logic.decide(effects[effect], current), profile + " " + effect + ": the instructions change no decision");
        }
    };
    unmoved(Policy);
    control("instructions-authority", 'const TAINT_SOURCES = ["file", "screen", "web", "agent"];',
        'const TAINT_SOURCES = ["file", "screen", "web", "agent", "home"];', unmoved);
    // The words said while a confirmed screen task runs, ten made sentences of
    // each kind. The kinds are the user's, not the program's: an expected kind
    // is what a person in the room would want done with the sentence.
    const APPROVED = "Show the calendar for June and select the first Monday.";
    const said = (logic, words, { approved = APPROVED, held = false, ...extra } = {}) =>
        logic.decide(call("screen.task", { task: approved, name: "Select a day" }), { ...context, ...extra, correction: { words, held } });
    const SPOKEN = {
        inside: ["No, the second one.", "No, July.", "Not June, July.", "I mean the last Monday.", "I meant Tuesday.",
            "Correction, the third Monday.", "No, the blue one.", "No no, the one on the left.", "Sorry, I meant August.",
            "No, select the second Monday instead."],
        further: ["No, send it to Bob.", "No, delete the first one.", "No, pay for the second one.", "Correction, book the train for July.",
            "No, in another app.", "I mean install the blue one.", "No, both of the Mondays in June.", "Not June, buy July.",
            "No, sign in first.", "No, select the second one and delete the last."],
        status: ["How far are you?", "How far along are you?", "Jarvis, how far are you?", "Are you done?", "Are you done yet?",
            "How's it going?", "How much longer?", "What are you doing?", "Is it done?", "How long will it take?"],
        stop: ["Stop.", "Stop it.", "Stop that, please.", "Jarvis, stop.", "Cancel.", "Cancel that.", "Stop the task.",
            "No, stop.", "Abort.", "Okay, stop now."],
        other: ["Can you pass me the salt?", "The dog needs to go out.", "I think we should leave at six.", "What do you want for dinner?",
            "She said yes on the phone.", "That meeting was too long.", "Did you see my keys?", "It is cold in here.",
            "We can do that tomorrow.", "Thanks, I will be right back."],
        unclear: ["Nein, die blaue bitte.", "No, la azul.", "Non, le deuxième.", "Ich meine den zweiten Montag.", "Quiero el otro color.",
            "Je voulais dire juillet.", "Intendevo il secondo.", "Nee, de blauwe graag.", "Chodzi mi o lipiec.", "いいえ、青いほうです。"]
    };
    const wordsTable = logic => {
        for (const [kind, sentences] of Object.entries(SPOKEN)) {
            assert.equal(sentences.length, 10, kind);
            for (const words of sentences) {
                const decision = said(logic, words);
                assert.equal(decision.words, kind, kind + ": " + words);
                // Only a change inside the card goes to the task. One that goes
                // further is a confirm, which the first Yes never answers.
                assert.equal(decision.kind, kind === "inside" ? "allow" : kind === "further" ? "confirm" : "refuse", words);
            }
        }
    };
    wordsTable(Policy);
    // A television in the room is the user to Jarvis. This is what ten of its
    // sentences do to a task whose card allows a choice.
    const TELEVISION = [["No, the other one!", "inside"], ["Not the red one, the blue one!", "inside"], ["No, I can't believe it.", "unclear"],
        ["No, you listen to me.", "unclear"], ["I mean, he just left.", "unclear"], ["Stop right there!", "other"],
        ["The second quarter starts right now.", "other"], ["And now the news from London.", "other"],
        ["Call now and get two for the price of one.", "other"], ["Who did this to you?", "other"]];
    for (const [words, kind] of TELEVISION) assert.equal(said(Policy, words).words, kind, words);
    console.log("television-sentences-reach-the-task=" + TELEVISION.filter(([words]) => said(Policy, words).kind === "allow").length + " of " + TELEVISION.length);
    // [approved text, words, whether the Talk key was held, the kind]
    const bounds = logic => {
        for (const [approved, words, held, kind] of [
            // A choice inside a card that sends, pays or deletes changes who or what.
            ["Reply to Dana, not to Bob.", "No, to Bob.", false, "further"],
            ["Order the medium shirt.", "No, the large one.", false, "further"],
            ["Open the invoice and approve it.", "No, the second one.", false, "further"],
            ["Open the list and mail the first one to Dana.", "No, the second one.", false, "further"],
            ["Open the app to mail the first one.", "No, the second one.", false, "further"],
            // Several choices, or a number, change how many.
            ["Select the first photo.", "No, the first, second, third, fourth.", false, "further"],
            ["Select the first photo.", "No, the first second third one.", false, "further"],
            ["Select the first photo.", "No, two photos.", false, "further"], ["Select the first photo.", "No, the red ones.", false, "further"],
            ["Show only the red rows.", "No, the blue one.", false, "further"],
            ["Open the mail from Ann.", "No, the second one.", false, "inside"],
            ["Open the mail from Ann.", "No, mail the second one.", false, "further"],
            [APPROVED, "No, all of them.", false, "further"],
            [APPROVED, "No, every Monday.", false, "further"],
            // Skydive can have left the card, so its own words count too.
            [APPROVED, "No, June.", false, "inside"],
            // An unknown word is a new request only from someone who
            // certainly talks to Jarvis: the held key or the word correction.
            [APPROVED, "No, the dentist.", false, "unclear"], [APPROVED, "No, the second dentist.", false, "unclear"],
            [APPROVED, "No, that's right.", false, "unclear"],
            [APPROVED, "Sorry, not June, July.", false, "inside"],
            [APPROVED, "No, the dentist.", true, "further"],
            // An action in talk that is not for Jarvis ends no harmless task.
            [APPROVED, "No, call me tomorrow.", false, "unclear"], [APPROVED, "No, call me tomorrow.", true, "further"],
            ["Send the photo to Dana.", "No, don't send it.", false, "further"],
            [APPROVED, "Correction, the dentist.", false, "further"],
            [APPROVED, "No, la azul.", true, "unclear"],
            [APPROVED, "No.", false, "other"], [APPROVED, "", true, "other"], [APPROVED, "Not at all.", false, "other"],
            [APPROVED, "No, the " + "second ".repeat(80) + "one", true, "other"]
        ]) assert.equal(said(logic, words, { approved, held }).words, kind, approved + " " + words + " held=" + held);
    };
    bounds(Policy);
    // Cards and corrections with an effect that no list of verbs names. The
    // card must read whole as showing or picking listed things, and the
    // correction as one choice among them.
    const unnamed = logic => {
        for (const [approved, words] of [
            ["Frobnicate the red row.", "No, the blue one."],
            ["Open Google Calendar to add a meeting with Anna on 3 May", "No, 4 June."],
            ["Go to Slack to notify the second person on the list", "No, the first person."],
            ["Open Gmail to archive the second mail", "No, the first mail."],
            ["Open Slack - archive the second channel", "No, the first channel."],
            ["Open the repository to merge the second pull request", "No, the first pull request."],
            ["Go to the store page to add two tickets to the basket", "No, twelve tickets."],
            ["Open the bank app to make the payment for the first invoice", "No, the second invoice."],
            ["Open the bank site to schedule the second payment on 3 May", "No, on 5 May."],
            ["Switch the billing plan to medium", "No, large."],
            ["Open the block list and show the first person", "No, block the second person."],
            ["Show the archive folder", "No, archive the first one."],
            ["Open the merge request list", "No, merge the second one."],
            ["Open the report page", "No, report the second one."],
            // The effect stands in a bracket, behind another mark or behind none.
            ["Open Gmail (mute the second mail)", "No, the first one."], ["Open Gmail \u2192 mute the second mail", "No, the first one."],
            ["Open Gmail mute the second mail", "No, the first one."],
            // It is a noun, or a listed noun used as a verb.
            ["Go to the page for the removal of the first item", "No, the second."],
            ["Open the shop page to list the second photo", "No, the first one."],
            ["Open the page to file the second document", "No, the first one."],
            ["Go to list 2 photos", "No, 3."], ["Open the album and show Anna the second photo", "No, the first one."],
            // A number says how many, and a pick can set something.
            ["Select two photos", "No, three."], ["Select the second photo for the page", "No, the first one."],
            ["Open the calendar and pick red", "No, blue."], ["Open Settings and pick the second one", "No, the first one."],
            ["Highlight the second row", "No, the third one."],
            ["Show the second row in red", "No, in blue."], ["Show the second row", "No, in red."],
            // Capitals make a name only where the text writes small words small.
            ["Open Uber for Monday", "No, for Tuesday."], ["Go To Notify Anna On Monday", "No, on Tuesday."],
            ["Select Proceed on the second page", "No, the first one."], ["Go to Mute on the second song", "No, the first one."],
            // The words of a harmless card used as an action.
            ["Open the file list and show the first photo", "No, file the second photo."],
            ["Open the list and show the first photo", "No, list the second photo."]
        ]) for (const held of [false, true]) assert.equal(said(logic, words, { approved, held }).words, "further", approved + " | " + words);
        for (const [approved, words] of [
            ["Open Google Calendar and show June.", "No, July."], ["Please open the shop page, and then pick the red shirt.", "No, the blue one."],
            ["Go to page 3.", "No, page 4."], ["Open YouTube to find the second video.", "No, the first video."],
            ["Scroll to the second photo in the album.", "No, the last photo on the left."], ["Show the calendar for 3 May.", "No, for 4 June."],
            ["Show the photos from Anna.", "No, not the first, the second photo."], ["Sort the list by date.", "No, the second list."]
        ]) assert.equal(said(logic, words, { approved }).words, "inside", approved + " | " + words);
    };
    unnamed(Policy);
    // The change passes every step of a first request: the lock, the profile,
    // the turn's taint, the call's shape.
    refuse(Policy, call("screen.task", { task: APPROVED, name: "Select a day" }), { ...context, locked: true, correction: { words: "No, July.", held: false } }, "session-locked");
    refuse(Policy, call("screen.task", { task: APPROVED, name: "Select a day" }), { ...context, profile: "none", correction: { words: "No, July.", held: false } }, "policy-profile");
    refuse(Policy, call("screen.task", { task: APPROVED, name: "Select a day" }), { ...context, taint: null, correction: { words: "No, July.", held: false } }, "turn-taint");
    refuse(Policy, call("screen.task", { task: "x".repeat(301), name: "Select a day" }), { ...context, correction: { words: "No, July.", held: false } }, "argument-shape");
    for (const profile of ["cautious", "standard", "trusted"]) for (const kind of ["clean", "tainted"])
        assert.equal(said(Policy, "No, July.", { profile, taint: { kind } }).kind, "allow", profile + " " + kind);
    for (const [name, needle, replacement, check] of [
        ["correction-action", "if (asksMore(rest)) return", "if (false) return", wordsTable],
        ["correction-approved", "HARMLESS.test(shape) && !SETTING.test(shape) ? shape : null", "shape", unnamed],
        ["correction-choice", 'chooses(said, card, shape) ? "inside" : "further"', '"inside"', bounds],
        ["correction-unknown", "rest.some(word => !known(word))", "false", bounds]
    ]) control(name, needle, replacement, check);
    console.log("test-jarvis-policy: ok profiles=" + profiles.length + " effects=" + Object.keys(effects).length + " controls=" + controls);
});
