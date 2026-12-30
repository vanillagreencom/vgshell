#!/usr/bin/env node
// Reserved tool contracts, not executable tools. Fixtures are synthetic.
"use strict";
const { assert, fs, path, tree, world, seed, mutant } = require("./fixtures/jarvis/policy.js");
const file = path.join(tree, "shell/plugins/vgs.jarvis/backend/Tools.js");
const Tools = require(file);

world(() => {
    const { project } = seed();
    const target = path.join(project, "new");
    const window = "0x123";
    const toolsSource = fs.readFileSync(file, "utf8");
    const cases = [
        ["help", { topic: "files" }, "read"],
        ["web.search", { query: "What is today's news?" }, "read", "web"],
        ["memory.search", { query: "team" }, "read", "home"],
        ["memory.read", { ids: ["facts/My team.md"] }, "read", "home"],
        ["memory.propose", { id: "facts/new.md", text: "Remember this." }, "reversible"],
        ["memory.replace", { id: "facts/new.md", text: "Remember this.", hash: "a".repeat(64) }, "persistent"],
        ["fleet.request", { text: "Rebase the lanes.\nThen report." }, "exec"],
        ["fleet.forward", { text: "Rebase the lanes.\nThen report." }, "external"],
        ["fleet.forward.stop", {}, "reversible"],
        ["windows.list", {}, "read"], ["windows.focus", { window }, "reversible"],
        // A change may name the focused window or a class; the executor resolves it.
        ["windows.focus", { window: "class:org.Chromium_1-x" }, "reversible"],
        ["windows.close", { window: "active" }, "persistent"],
        ["windows.reveal", { window }, "reversible"],
        ["windows.move", { window, x: 0, y: -1 }, "reversible"],
        ["windows.resize", { window, width: 1, height: 100 }, "reversible"],
        ["windows.close", { window }, "persistent"],
        ["windows.fullscreen", { window, mode: "fullscreen", action: "set" }, "reversible"],
        ["windows.float", { window, action: "unset" }, "reversible"],
        ["windows.monitor", { monitor: "DP-1" }, "reversible"],
        ["windows.workspace", { window, workspace: 2 }, "reversible"],
        ["workspaces.list", {}, "read"], ["workspaces.focus", { workspace: 1 }, "reversible"],
        ["workspaces.special", { name: "magic_1-x" }, "reversible"],
        ["apps.list", {}, "read"], ["apps.list", { query: "fire" }, "read"], ["apps.launch", { desktop: "org.example.App.desktop" }, "reversible"],
        ["apps.terminal", {}, "reversible"],
        ["apps.open", { path: target }, "reversible"],
        ["apps.url", { url: "https://example.test/" }, "reversible"],
        ["input.text", { text: "-literal" }, "input", null, "text"],
        ["input.key", { chord: "SUPER+Y" }, "input", null, "key"],
        ["input.click", { x: -10, y: 0, button: "left" }, "input", null, "pointer"],
        ["input.scroll", { x: 0, y: 0, direction: "down", steps: 1 }, "input", null, "pointer"],
        ["clipboard.read", {}, "read", "clipboard"], ["clipboard.write", { text: "literal" }, "reversible"],
        ["media.play", {}, "reversible"], ["media.pause", {}, "reversible"], ["media.next", {}, "reversible"],
        ["media.volume", { value: 0 }, "reversible"], ["media.mute", { muted: false }, "reversible"],
        ["media.volumeStep", { direction: "up" }, "reversible"], ["media.volumeStep", { direction: "down" }, "reversible"],
        ["media.brightness", { value: 1 }, "reversible"],
        ["notify.notification", { title: "title", body: "body" }, "reversible"],
        ["files.list", { path: target }, "read", "file"],
        ["files.read", { path: target }, "read", "file"],
        ["files.search", { path: project, query: "word" }, "read", "file"],
        ["files.write", { path: target, text: "" }, "persistent"],
        ["files.mkdir", { path: target }, "persistent"],
        ["files.move", { from: target, to: target + "-other" }, "persistent"],
        ["files.delete", { path: target }, "destructive"],
        ["shell.argv", { argv: ["echo", "literal"], cwd: project, network: false }, "exec", "command"],
        ["shell.line", { line: "echo literal", cwd: project, network: false }, "exec", "command"],
        // A command may name no folder; the sandbox then makes an empty one.
        ["shell.argv", { argv: ["date"], network: false }, "exec", "command"],
        ["shell.line", { line: "date", network: false }, "exec", "command"],
        ["vision.screen", {}, "read", "screen"], ["vision.monitor", { monitor: "DP-1" }, "read", "screen"],
        ["vision.window", { window }, "read", "screen"],
        ["vision.region", { x: 0, y: 0, width: 1, height: 1 }, "read", "screen"],
        ["vision.area", {}, "read", "screen"],
        ["task.start", { goal: "synthetic task", cwd: project }, "exec", "agent"],
        ["screen.task", { task: "Answer the open mail.", name: "Answer mail" }, "external", "desktop"],
        ["screen.show", { task: "Where is the paper size?", name: "the paper size" }, "external", "desktop"],
        ["browser", { command: "open", args: { url: "https://example.test/" } }, "read", "web"],
        ["browser", { command: "read", args: {} }, "read", "web"],
        ["browser", { command: "click", args: { ref: "@e1" } }, "input", "web", "browser"],
        ["browser", { command: "fill", args: { ref: "@e1", text: "literal" } }, "input", "web", "browser"],
        ["browser", { command: "submit", args: { ref: "@e1" } }, "external", "web", "browser"],
        ["harness.files", { write: [target], move: [], remove: [], diff: "" }, "persistent"],
        ["harness.command", { command: "ls -la", cwd: project }, "exec"]
    ];
    const check = (logic, [id, args, effect, source = null, input = null]) => {
        const result = logic.refine({ id, args });
        assert.deepEqual([result.kind, result.effect, result.source, result.input],
            ["call", effect, source, input], id);
    };
    for (const row of cases) check(Tools, row);
    check(Tools, ["memory.search", { query: "team", title: "Facts", alias: "crew", since: "2026-01-01", until: "2026-12-31" }, "read", "home"]);
    check(Tools, ["screen.task", { task: "x".repeat(300), name: "Answer mail" }, "external", "desktop"]);
    check(Tools, ["task.start", { goal: "task", cwd: project, agent: "claude", account: "work" }, "exec", "agent"]);
    // The text a model picks the tool by: the background comes first, this
    // tool only for what is on the screen, never unasked, and no step is
    // spoken before it.
    const { description } = Tools.TABLE["screen.task"].schema.properties.task;
    const [background, onScreen, unclear, asks] = [/First, [^.]*fleet request or forward: mail, calendar and accounts, and files, windows, settings, commands and notes, [^.]*background\./,
        /Second, this tool, only when [^.]*what is on the screen[^.]*names an open window[^.]*on my screen[^.]*files too\./, /name alone, such as reply to Dana, means the background, and so does an unclear request\./,
        /no background way is offered or it fails, say so and ask [^.]*screen; never take it unasked\./]
        .map(pattern => description.search(pattern));
    assert.ok(background !== -1 && background < onScreen && onScreen < unclear && unclear < asks,
        "the two ways in their order, the name alone and the unclear case, and the question before the screen");
    assert.match(description, /Say nothing and write no step before this call/);
    assert.doesNotThrow(() => JSON.parse(JSON.stringify(Tools.TABLE)));
    assert.doesNotThrow(() => JSON.parse(JSON.stringify(Tools.BROWSER)));
    const schemaKeywords = new Set(["type", "properties", "required", "additionalProperties", "minLength",
        "maxLength", "pattern", "enum", "format", "minimum", "maximum", "minItems", "maxItems", "items", "description"]);
    function checkSchemaKeywords(value, at = "schema") {
        assert.equal(value !== null && typeof value === "object" && !Array.isArray(value), true, at + " is an object");
        for (const [key, child] of Object.entries(value)) {
            assert.equal(schemaKeywords.has(key), true, at + " keyword " + key);
            if (key === "properties") {
                for (const [name, rule] of Object.entries(child)) checkSchemaKeywords(rule, at + ".properties." + name);
            } else if (key === "items") checkSchemaKeywords(child, at + ".items");
        }
    }
    for (const [id, row] of Object.entries(Tools.TABLE)) checkSchemaKeywords(row.schema, id);
    for (const [id, row] of Object.entries(Tools.BROWSER)) checkSchemaKeywords(row.schema, "browser." + id);
    // Independent inventory, not a set extracted from the production table.
    assert.deepEqual(Object.keys(Tools.TABLE).sort(), [...new Set(cases.map(row => row[0]))].sort());
    const bad = (logic, call, reason) => {
        let result;
        assert.doesNotThrow(() => { result = logic.refine(call); }, "typed refusals must not throw");
        assert.deepEqual(result, { kind: "refuse", reason });
    };
    const badArgs = [
        ["web.search", {}], ["web.search", { query: "" }], ["web.search", { query: "news", url: "https://example.test" }],
        ["files.read", { path: "relative" }], ["input.text", { text: "" }],
        ["input.text", { text: "nul\0text" }], ["windows.move", { window, x: 0.5, y: 1 }],
        ["input.scroll", { x: 1, steps: 1, direction: "up" }], ["input.scroll", { y: 1, steps: 1, direction: "down" }],
        ["windows.resize", { window, width: 0, height: 1 }],
        ["media.mute", { muted: 0 }], ["input.click", { x: 0, y: 0, button: "unknown" }],
        ["apps.url", { url: "file:///etc/hosts" }], ["apps.url", { url: "https://user:secret@example.test/" }],
        ["apps.launch", { desktop: "sh -c id" }], ["windows.focus", { window: "all" }],
        ["windows.focus", { window: "class:" }], ["windows.focus", { window: "class:a b" }], ["windows.close", { window: "Active" }],
        ["windows.close", { window: "active\n" }], ["vision.window", { window: "active" }], ["vision.window", { window: "class:a" }],
        ["media.volumeStep", { direction: "5%+" }], ["media.volumeStep", {}], ["apps.terminal", { desktop: "foot" }],
        ["workspaces.focus", { workspace: 0 }], ["workspaces.focus", { workspace: "1" }],
        ["workspaces.focus", { workspace: 2147483648 }], ["windows.workspace", { window, workspace: -1 }],
        ["workspaces.special", { name: "magic space" }], ["workspaces.special", { name: "special:magic" }],
        ["shell.argv", { argv: ["echo", null], cwd: project, network: false }],
        ["shell.argv", { argv: [], cwd: project, network: false }],
        ["shell.argv", { argv: ["date"], cwd: "relative", network: false }],
        ["task.start", { goal: "synthetic task" }], ["harness.command", { command: "ls" }],
        ["screen.task", { task: "Answer the open mail." }], ["screen.task", { task: "", name: "Answer mail" }],
        ["screen.task", { task: "x".repeat(301), name: "Answer mail" }],
        ...["\n", "\r", "\t", "\u0085", "\u2028"].map(mark => ["screen.task", { task: "Open the mail." + mark + "Answer it.", name: "Answer mail" }]),
        ["screen.task", { task: "Answer it.\n", name: "Answer mail" }],
        ["screen.task", { task: "Answer it.", name: "Answer" }],
        ["screen.task", { task: "Answer it.", name: "one two three four five six seven" }],
        ["screen.task", { task: "Answer it.", name: "Answer\nmail" }], ["screen.task", { task: "Answer it.", name: "x".repeat(61) }],
        ["screen.show", { task: "Where is it?", name: "one two three four five six" }],
        ["screen.show", { task: "Where is it?", name: "the " + "x".repeat(52) }],
        ["screen.show", { task: "Where is it?", name: "the button", click: true }],
        ["files.read", { path: target, effect: "read" }],
        ["fleet.request", { text: "" }], ["fleet.request", { text: "request", to: "overseer" }],
        ["files.read", { path: target + "\n" }], ["files.write", { path: target }],
        ["files.mkdir", { path: "Invoices" }], ["files.mkdir", { path: target, recursive: true }],
        ["media.volume", { value: 1.01 }], ["media.volume", { value: NaN }],
        ["media.brightness", { value: 0 }], ["media.brightness", { value: 101 }], ["media.brightness", { value: 1.5 }],
        ["browser", { command: "read", args: [] }],
        ["memory.search", { query: "team", since: "2026-1-01" }],
        ["memory.read", { ids: [] }],
        ["memory.read", { ids: ["facts/a.md", "facts/b.md", "facts/c.md", "facts/d.md", "facts/e.md", "facts/f.md"] }],
        ["memory.propose", { id: "facts/new.md", text: "x".repeat(16 * 1024 + 1) }],
        ["memory.propose", { id: "facts/new.md", text: "😀".repeat(16 * 1024) + "x" }],
        ["memory.replace", { id: "facts/new.md", text: "Remember this.", hash: "A".repeat(64) }]
    ];
    for (const [id, args] of badArgs) bad(Tools, { id, args }, "argument-shape");
    bad(Tools, { id: "files.read", args: Object.create({ path: target }) }, "call-shape");
    for (const call of [null, [], { id: "files.read", args: { path: target }, effect: "read" }])
        bad(Tools, call, "call-shape");
    bad(Tools, { id: "sudo", args: {} }, "unknown-tool");
    const browserCalls = [
        ["eval", { script: "literal" }], ["upload", {}], ["download", {}],
        ["state", {}], ["network", {}], ["cookies", {}], ["--profile", {}], ["state load", {}]
    ];
    for (const [command, args] of browserCalls) bad(Tools, { id: "browser", args: { command, args } }, "browser-command");
    for (const args of [{ url: "file:///etc/hosts" }, { url: "https://example.test/", flags: ["--cdp"] }])
        bad(Tools, { id: "browser", args: { command: "open", args } }, "browser-arguments");
    for (const ref of ["--cdp", "--profile", "state load", "@e0", "@e1\n"])
        bad(Tools, { id: "browser", args: { command: "click", args: { ref } } }, "browser-arguments");
    for (const command of ["sudo", "/usr/bin/pkexec", "doas", "/bin/run0", "su", "/usr/bin/su", "sudoedit", "/usr/bin/sudoedit"])
        bad(Tools, { id: "shell.argv", args: { argv: [command, "true"], cwd: project, network: false } }, "privilege-elevation");
    for (const argv of [["pwd"], ["uname", "-s"], ["uname", "-m"]])
        check(Tools, ["shell.argv", { argv, cwd: project, network: false }, "read", "command"]);
    for (const argv of [["pwd", "extra"], ["/usr/bin/pwd"], ["sh", "-c", "pwd"], ["env", "sudo", "true"]])
        check(Tools, ["shell.argv", { argv, cwd: project, network: false }, "exec", "command"]);
    for (const row of [
        ["shell.argv", { argv: ["pwd"], cwd: project, network: true }, "external", "command"],
        ["shell.line", { line: "pwd", cwd: project, network: true }, "external", "command"]
    ]) check(Tools, row);
    // Only a command a harness program runs itself is outside the kernel sandbox.
    const unconfined = logic => {
        for (const [id, args] of [["harness.command", { command: "ls", cwd: project }],
            ["harness.files", { write: [], move: [], remove: [target], diff: "" }],
            ["shell.line", { line: "ls", cwd: project, network: false }]])
            assert.equal(logic.refine({ id, args }).unconfined, id === "harness.command", "unconfined " + id);
    };
    unconfined(Tools);
    bad(Tools, { id: "harness.files", args: { write: ["relative"], move: [], remove: [], diff: "" } }, "argument-shape");
    bad(Tools, { id: "harness.files", args: { write: [target], move: [], diff: "" } }, "argument-shape");
    const original = { id: "files.write", args: { path: target, text: "old" } };
    const narrowed = Tools.refine(original);
    original.args.text = "changed";
    assert.equal(narrowed.call.args.text, "old");

    // Model-facing names: the one spelling the wire brains and the MCP bridge share.
    const wireRows = [
        ["dots", ["windows.list", "help"], [["windows_list", "windows.list"], ["help", "help"]]],
        ["empty", [], []],
        ["at-bound", ["x".repeat(64)], [["x".repeat(64), "x".repeat(64)]]],
        ["past-bound", ["x".repeat(65)], null],
        ["space", ["bad tool"], null],
        ["shared-name", ["a.b", "a_b"], null]
    ];
    const names = logic => {
        for (const [name, ids, expected] of wireRows) {
            const actual = logic.wireNames(ids);
            assert.deepEqual(actual === null ? null : [...actual], expected, "wire names " + name);
        }
    };
    names(Tools);

    let controls = 0;
    function control(name, needle, replacement, assertion) {
        mutant(file, name, needle, replacement, assertion);
        controls++;
    }
    for (const row of cases) {
        if (row[0] === "browser") {
            const command = row[1].command;
            const needle = `${command}: { effect: "${row[2]}"`;
            control("browser-effect-" + command, needle, `${command}: { effect: "destructive"`, logic => check(logic, row));
        } else {
            const needle = toolsSource.split("\n").find(line => line.trim().startsWith(`"${row[0]}": {`));
            const wrong = row[2] === "read" ? "exec" : "read";
            control("effect-" + row[0], needle, needle.replace(`effect: "${row[2]}"`, `effect: "${wrong}"`),
                logic => check(logic, row));
        }
        if (row[3] != null) {
            const line = toolsSource.split("\n").find(line => row[0] === "browser"
                ? line.trim().startsWith(row[1].command + ": {") : line.trim().startsWith(`"${row[0]}": {`));
            control("source-" + row[0] + "-" + (row[1].command || ""),
                line, line.replace(`source: "${row[3]}"`, 'source: "speech"'), logic => check(logic, row));
        }
        if (row[4] !== undefined) {
            const line = toolsSource.split("\n").find(line => row[0] === "browser"
                ? line.trim().startsWith(row[1].command + ": {") : line.trim().startsWith(`"${row[0]}": {`));
            control("input-route-" + row[0] + "-" + (row[1].command || ""),
                line, line.replace(`input: "${row[4]}"`, "input: null"), logic => check(logic, row));
        }
    }
    const validators = [
        ["string-type", 'if (typeof value !== "string")', 'if (false && typeof value !== "string")', { id: "input.text", args: { text: 1 } }],
        ["text", 'if (rule.minLength !== undefined && value.length < rule.minLength)', 'if (false && rule.minLength !== undefined && value.length < rule.minLength)', { id: "input.text", args: { text: "" } }],
        ["pattern", 'if (rule.pattern !== undefined && !new RegExp(rule.pattern).test(value))', 'if (false && rule.pattern !== undefined && !new RegExp(rule.pattern).test(value))', { id: "files.read", args: { path: "relative" } }],
        ["integer", 'if (rule.type === "integer" && !Number.isSafeInteger(value))', 'if (false && rule.type === "integer" && !Number.isSafeInteger(value))', { id: "windows.move", args: { window, x: 0.5, y: 0 } }],
        ["minimum", 'if (rule.minimum !== undefined && value < rule.minimum)', 'if (false && rule.minimum !== undefined && value < rule.minimum)', { id: "windows.resize", args: { window, width: 0, height: 1 } }],
        ["maximum", 'if (rule.maximum !== undefined && value > rule.maximum)', 'if (false && rule.maximum !== undefined && value > rule.maximum)', { id: "media.volume", args: { value: 2 } }],
        ["number-type", 'if (typeof value !== "number" || !Number.isFinite(value))', 'if (false && (typeof value !== "number" || !Number.isFinite(value)))', { id: "media.volume", args: { value: "1" } }],
        ["boolean", 'case "boolean": return typeof value === "boolean";', 'case "boolean": return true;', { id: "media.mute", args: { muted: 0 } }],
        ["enum", 'if (rule.enum !== undefined && !rule.enum.includes(value))', 'if (false && rule.enum !== undefined && !rule.enum.includes(value))', { id: "input.click", args: { x: 0, y: 0, button: "bad" } }],
        ["argv-elements", 'value.every(item => valid(item, rule.items))', 'true', { id: "shell.argv", args: { argv: ["echo", null], cwd: project, network: false } }],
        ["argv-empty", 'value.length >= rule.minItems', 'true', { id: "shell.argv", args: { argv: [], cwd: project, network: false } }],
        ["array-type", 'Array.isArray(value) && value.length >= rule.minItems', 'value.length >= rule.minItems', { id: "shell.argv", args: { argv: { length: 1 }, cwd: project, network: false } }],
        ["url-secret", 'if (parsed.username !== "" || parsed.password !== "")', 'if (false && (parsed.username !== "" || parsed.password !== ""))', { id: "apps.url", args: { url: "https://u:p@example.test/" } }],
        ["required", 'if (!rule.required.every(key => Object.hasOwn(value, key)))', 'if (false && !rule.required.every(key => Object.hasOwn(value, key)))', { id: "files.write", args: { path: target } }],
        ["closed-object", 'if (rule.additionalProperties === false && Object.keys(value).some(key => !Object.hasOwn(rule.properties, key)))', 'if (false && rule.additionalProperties === false && Object.keys(value).some(key => !Object.hasOwn(rule.properties, key)))', { id: "files.read", args: { path: target, effect: "read" } }]
    ];
    for (const [name, needle, replacement, call] of validators)
        control(name, needle, replacement, logic => bad(logic, call, "argument-shape"));
    const descriptorCases = [
        ["text", { id: "input.text", args: { text: "nul\0text" } }],
        ["absolute", { id: "files.read", args: { path: "relative" } }],
        ["url", { id: "apps.url", args: { url: "file:///etc/hosts" } }],
        ["desktop", { id: "apps.launch", args: { desktop: "sh -c id" } }],
        ["windowId", { id: "vision.window", args: { window: "all" } }],
        ["windowTarget", { id: "windows.focus", args: { window: "all" } }]
    ];
    for (const [name, call] of descriptorCases) {
        const line = toolsSource.split("\n").find(line => line.startsWith("const " + name + " ="));
        // Change the pattern only, retaining the declared type and other bounds.
        const replacement = line.replace(/pattern: "(?:\\.|[^"])*"/, 'pattern: ".*"');
        assert.notEqual(replacement, line);
        control("descriptor-" + name, line, replacement, logic => bad(logic, call, "argument-shape"));
    }
    // help: a file VGS ships keeps the default label; a skill of the user's
    // home folder, "<set>/<name>" or "<set>/<name>/<reference>" under plain
    // names, carries home; any
    // other topic is refused before an executor sees it.
    const homeHelp = ["help", { topic: "own/fleet-ops_2" }, "read", "home"];
    check(Tools, homeHelp);
    check(Tools, ["help", { topic: "base/" + "a".repeat(48) }, "read", "home"]);
    check(Tools, ["help", { topic: "base/jarvis/" + "a".repeat(48) }, "read", "home"]);
    check(Tools, ["help", { topic: "own/a/workflows/b" }, "read", "home"]);
    check(Tools, ["help", { topic: "own/a/workflows" }, "read", "home"]);
    const badTopics = ["own/", "own/a/", "own/a/b/c", "own/a/references/b", "own/a/workflows/", "own/a/workflows/b/c", "own/a/workflows/../b", "own/a/../b", "own/a/.b", "own/a/" + "b".repeat(49), "own/../secret", "other/a", "own/.hidden", "own/a b", "own/-a", "own/" + "a".repeat(49), "unknown", "inputs", "own/a\n", ""];
    for (const topic of badTopics) bad(Tools, { id: "help", args: { topic } }, "argument-shape");
    assert.deepEqual([Tools.homeTopic("own/fleet"), Tools.homeTopic("input"), Tools.homeTopic("own/a\n"), Tools.homeTopic(7)],
        [{ set: "own", name: "fleet", folder: null, file: null }, null, null, null]);
    assert.deepEqual(Tools.homeTopic("base/jarvis/decisions"), { set: "base", name: "jarvis", folder: "references", file: "decisions" });
    assert.deepEqual(Tools.homeTopic("base/jarvis/workflows"), { set: "base", name: "jarvis", folder: "references", file: "workflows" });
    assert.deepEqual(Tools.homeTopic("own/beta/workflows/decisions"), { set: "own", name: "beta", folder: "workflows", file: "decisions" });
    control("help-home-label", 'if (call.id === "help" && homeTopic(call.args.topic) !== null) refined = { ...row, source: "home" };', "",
        logic => check(logic, homeHelp));
    control("help-shipped-label", 'if (call.id === "help" && homeTopic(call.args.topic) !== null) refined', 'if (call.id === "help") refined',
        logic => check(logic, ["help", { topic: "files" }, "read"]));
    const topicLine = toolsSource.split("\n").find(line => line.startsWith("const HOME_TOPIC ="));
    for (const [name, replacement, topic] of [
        ["name", 'const HOME_TOPIC = "(base|own)/(.*)";', "own/../secret"],
        ["set", topicLine.replace("(base|own)", "(base|own|other)"), "other/a"],
        ["length", topicLine.replace("{0,47}", "{0,48}"), "own/" + "a".repeat(49)],
        ["reference", topicLine.replace("(/(workflows/)?([A-Za-z0-9][A-Za-z0-9_-]{0,47}))?", "(/(workflows/)?(.*))?"), "own/a/../b"],
        ["workflow-folder", topicLine.replace("(workflows/)?", "([a-z]+/)?"), "own/a/references/b"]])
        control("help-topic-" + name, topicLine, replacement, logic => bad(logic, { id: "help", args: { topic } }, "argument-shape"));
    // memory.read: notes below the home's memory/ by path, at most 255
    // characters; a path that leaves memory/, names a dot entry or no
    // Markdown file, or lies under inbox/, is refused before an executor
    // sees it. Each control drops one rule and admits that rule's path.
    const noteLine = toolsSource.split("\n").find(line => line.startsWith("const MEMORY_NOTE ="));
    const noteRules = [
        ["inbox", "inbox/pending.md", line => line.replace("(?!inbox/)", "")],
        ["dot-entry", "../AGENTS.md", line => line.replaceAll("[^./]", "[^/]")],
        ["absolute", "/etc/passwd.md", line => line.replaceAll("[^./]", "[^.]")],
        ["control-character", "facts/a\n.md", line => line.replace("[^\\\\u0000-\\\\u001f\\\\u007f]", "[\\\\s\\\\S]")],
        ["bound", "a".repeat(253) + ".md", line => line.replace("{1,255}", "{1,256}")],
        ["markdown", "facts/team.txt", line => line.replace('\\\\.md"', '"')]
    ];
    check(Tools, ["memory.read", { ids: ["a".repeat(252) + ".md"] }, "read", "home"]);
    for (const path of [...noteRules.map(rule => rule[1]), "facts/../../AGENTS.md", "./a.md", "facts/.hidden.md", "facts//a.md", "facts/", "a.md\n", ""])
        bad(Tools, { id: "memory.read", args: { ids: [path] } }, "argument-shape");
    assert.deepEqual(["facts/team.md", "inbox.md", "notes/inbox/a.md", "inbox/pending.md", "../a.md", 7].map(value => Tools.memoryNote(value)),
        [true, true, true, false, false, false]);
    for (const [name, path, change] of noteRules)
        control("memory-note-" + name, noteLine, change(noteLine), logic => bad(logic, { id: "memory.read", args: { ids: [path] } }, "argument-shape"));
    control("memory-note-judge", "new RegExp(notePath.pattern).test(value)", "true", logic => assert.equal(logic.memoryNote("inbox/pending.md"), false));
    check(Tools, ["memory.propose", { id: "facts/emoji.md", text: "😀".repeat(16 * 1024) }, "reversible"]);
    control("memory-text-bound", "if (rule.maxLength !== undefined && [...value].length > rule.maxLength) return false;", "",
        logic => bad(logic, { id: "memory.propose", args: { id: "facts/new.md", text: "x".repeat(16 * 1024 + 1) } }, "argument-shape"));
    control("schema-standard-keywords", "const memoryText = { ...text, minLength: 0, maxLength: MEMORY_TEXT_BYTES };",
        "const memoryText = { ...text, minLength: 0, maxLength: MEMORY_TEXT_BYTES, maxBytes: MEMORY_TEXT_BYTES };",
        logic => {
            const schemaKeywords = new Set(["type", "properties", "required", "additionalProperties", "minLength",
                "maxLength", "pattern", "enum", "format", "minimum", "maximum", "minItems", "maxItems", "items", "description"]);
            function walk(value) {
                for (const [key, child] of Object.entries(value)) {
                    assert.equal(schemaKeywords.has(key), true, "keyword " + key);
                    if (key === "properties") for (const rule of Object.values(child)) walk(rule);
                    else if (key === "items") walk(child);
                }
            }
            for (const row of Object.values(logic.TABLE)) walk(row.schema);
            for (const row of Object.values(logic.BROWSER)) walk(row.schema);
        });
    const referenceLine = toolsSource.split("\n").find(line => line.startsWith("const reference ="));
    control("browser-reference", referenceLine, referenceLine.replace(/pattern: "(?:\\.|[^"])*"/, 'pattern: ".*"'),
        logic => bad(logic, { id: "browser", args: { command: "click", args: { ref: "--cdp" } } }, "browser-arguments"));
    for (const argv of [["pwd"], ["uname", "-s"], ["uname", "-m"]]) {
        const needle = JSON.stringify(argv).replaceAll(",", ", ");
        const row = ["shell.argv", { argv, cwd: project, network: false }, "read", "command"];
        control("readonly-" + argv.join("-"), needle, '["removed"]', logic => check(logic, row));
    }
    control("plain-object", '[Object.prototype, null].includes(Object.getPrototypeOf(value))', 'true',
        logic => bad(logic, { id: "files.read", args: Object.create({ path: target }) }, "call-shape"));
    control("call-shape", 'if (!valid(call, schema({ id: text, args: objectValue })))', 'if (false && !valid(call, schema({ id: text, args: objectValue })))',
        logic => bad(logic, { id: "files.read", args: { path: target }, effect: "read" }, "call-shape"));
    control("argument-shape", 'if (!valid(call.args, row.schema))', 'if (false && !valid(call.args, row.schema))',
        logic => bad(logic, { id: "files.read", args: { path: target, effect: "read" } }, "argument-shape"));
    control("unknown", 'if (row === null) return { kind: "refuse", reason: "unknown-tool" };',
        'if (row === null) return { kind: "call", effect: "read" };',
        logic => bad(logic, { id: "unknown", args: {} }, "unknown-tool"));
    control("browser-command", 'if (sub === null) return { kind: "refuse", reason: "browser-command" };',
        'if (sub === null) return { kind: "call", effect: "read" };',
        logic => bad(logic, { id: "browser", args: { command: "eval", args: {} } }, "browser-command"));
    control("browser-shape", 'if (!valid(call.args.args, sub.schema))', 'if (false && !valid(call.args.args, sub.schema))',
        logic => bad(logic, { id: "browser", args: { command: "read", args: { flags: [] } } }, "browser-arguments"));
    control("elevation", 'if (ELEVATION.has(path.basename(call.args.argv[0])))', 'if (false && ELEVATION.has(path.basename(call.args.argv[0])))',
        logic => bad(logic, { id: "shell.argv", args: { argv: ["sudo", "true"], cwd: project, network: false } }, "privilege-elevation"));
    for (const command of ["su", "sudoedit"]) {
        const line = toolsSource.split("\n").find(line => line.startsWith("const ELEVATION ="));
        control("elevation-" + command, line, line.replace(`"${command}"`, '"removed"'),
            logic => bad(logic, { id: "shell.argv", args: { argv: ["/usr/bin/" + command, "synthetic"], cwd: project, network: false } }, "privilege-elevation"));
    }
    control("readonly-exact", 'JSON.stringify(argv) === JSON.stringify(call.args.argv)', 'argv[0] === call.args.argv[0]',
        logic => check(logic, ["shell.argv", { argv: ["pwd", "extra"], cwd: project, network: false }, "exec", "command"]));
    control("network", 'if (call.args.network) effect = "external";', 'if (false && call.args.network) effect = "external";',
        logic => check(logic, ["shell.argv", { argv: ["pwd"], cwd: project, network: true }, "external", "command"]));
    control("snapshot", 'call: freeze(structuredClone(call))', 'call: call', logic => {
        const call = { id: "files.write", args: { path: target, text: "old" } };
        const result = logic.refine(call);
        call.args.text = "changed";
        assert.equal(result.call.args.text, "old");
    });
    const frozen = logic => {
        const result = logic.refine({ id: "shell.argv", args: { argv: ["pwd"], cwd: project, network: false } });
        assert.equal(Object.isFrozen(result.call), true);
        assert.equal(Object.isFrozen(result.call.args), true);
        assert.equal(Object.isFrozen(result.call.args.argv), true);
    };
    frozen(Tools);
    control("wire-name-pattern", "!WIRE_NAME.test(name) || ", "", names);
    control("wire-name-unique", " || names.has(name)", "", names);
    control("wire-name-bound-low", "{1,64}", "{1,63}", names);
    control("wire-name-bound-high", "{1,64}", "{1,65}", names);
    control("wire-name-spelling", 'id.replaceAll(".", "_")', "id", names);
    control("unconfined-row", "proposer: \"harness\", unconfined: true,", "proposer: \"harness\",", unconfined);
    control("unconfined-flag", "unconfined: row.unconfined === true", "unconfined: false", unconfined);
    for (const id of ["shell.argv", "shell.line"]) {
        const row = cases.find(([name, args]) => name === id && !Object.hasOwn(args, "cwd"));
        const needle = toolsSource.split("\n").find(line => line.trim().startsWith(`"${id}": {`));
        control("optional-cwd-" + id, needle, needle.replace(' optional: ["cwd"],', ""), logic => check(logic, row));
    }
    control("immutable-call", "call: freeze(structuredClone(call))", "call: structuredClone(call)", frozen);

    // The short commands of VGS-1318, as its recorded voice said them and
    // as each voice transcribed them, map to one call with no model call.
    // Expected calls are written here, not read from the table.
    const heard = [
        [" Please turn the volume up.", { id: "media.volumeStep", args: { direction: "up" } }],
        ["Please turn the volume down.", { id: "media.volumeStep", args: { direction: "down" } }],
        [" Please mute the sound.", { id: "media.mute", args: { muted: true } }],
        [" Please focus Chromium.", { id: "windows.focus", args: { window: "class:chromium" } }],
        [" Please go to workspace three.", { id: "workspaces.focus", args: { workspace: 3 } }],
        ["Go to workspace 12.", { id: "workspaces.focus", args: { workspace: 12 } }],
        [" Please open the terminal.", { id: "apps.terminal", args: {} }],
        [" Please play the next track.", { id: "media.next", args: {} }],
        [" Please pause the music.", { id: "media.pause", args: {} }],
        ["Jarvis, could you pause the music, please?", { id: "media.pause", args: {} }],
        [" Please make this window full screen.", { id: "windows.fullscreen", args: { window: "active", mode: "fullscreen", action: "set" } }],
        ["Make this window fullscreen.", { id: "windows.fullscreen", args: { window: "active", mode: "fullscreen", action: "set" } }],
        [" Please close this window.", { id: "windows.close", args: { window: "active" } }]
    ];
    // The local voice's mishearings in VGS-1318, a request with more in it
    // than a short command, and a number the row refuses: the brain's.
    const unmatched = ["Knew'd the sound.", "Next try", "Next, \"trash\"", "Pours the music,", "Turned the volume up,",
        "Bow to workspace three.", "Turn the volume up to 80 percent.", "Close this window and open the terminal.",
        "Go to workspace zero.", "Focus Chromium and Firefox.", "", "   ", 7, null,
        // One word can answer a question Jarvis asked.
        "Skip.", "Pause.", "Mute.", "Resume.", "Louder."];
    const matching = logic => {
        for (const [text, call] of heard) assert.deepEqual(logic.match(text), call, "match " + text);
        for (const text of unmatched) assert.equal(logic.match(text), null, "no match " + JSON.stringify(text));
        for (const [, call] of heard) assert.equal(logic.refine(call).kind, "call", "a matched call refines " + call.id);
    };
    matching(Tools);
    function spoken(logic) {
        for (const [words, id, args] of [
            ["Scroll down.", "input.scroll", { direction: "down", steps: 1 }],
            ["scroll up", "input.scroll", { direction: "up", steps: 1 }],
            ["Next tab", "input.key", { chord: "CTRL+Tab" }],
            ["previous tab", "input.key", { chord: "CTRL+SHIFT+Tab" }],
            ["go back", "input.key", { chord: "ALT+Left" }]
        ]) {
            assert.deepEqual(logic.match(words, true), { id, args });
            assert.equal(logic.match(words, false), null);
            assert.equal(logic.navigation({ id, args }), true);
        }
        for (const words of ["Scroll down to the part about prices and read it", "go back twice", "next tab and close it"])
            assert.equal(logic.match(words, true), null);
        const entry = { id: "org.example.Editor", name: "Text Editor" };
        const lookup = logic.match("Open text editor.", true);
        assert.equal(logic.match("Open text editor.", false), null);
        assert.deepEqual(logic.application(lookup.name, { entries: [entry], complete: true }),
            { id: "apps.launch", args: { desktop: entry.id } });
        for (const [entries, complete] of [[[], true], [[entry], false],
            [[entry, { ...entry, id: "other", name: "TEXT EDITOR" }], true],
            [[{ ...entry, id: "editor --new-window" }], true]])
            assert.equal(logic.application(lookup.name, { entries, complete }), null);
        assert.deepEqual(logic.match("Open terminal."), { id: "apps.terminal", args: {} });
        assert.equal(logic.match("Open terminal.", true)?.id, undefined);
    }
    spoken(Tools);
    control("speech-only", "if (heard.spoken !== spokenOnly) continue;", "if (false) continue;", spoken);
    control("application-unique", "if (fits.length !== 1) return null;", "if (fits.length === 0) return null;", spoken);
    control("match-whole", 'pattern: new RegExp("^" + source + "$")', 'pattern: new RegExp("^" + source)', matching);
    control("match-filler", '.replace(FILLER_BEFORE, "")', "", matching);
    control("match-numbers", 'NUMBERS.includes(word) ? String(NUMBERS.indexOf(word)) : word', "word", matching);
    control("match-refined", 'return refine(call).kind === "call" ? call : null;', "return call;", matching);
    // Phrases of two rows match the same words: neither row is taken.
    const mediaPause = toolsSource.split("\n").find(line => line.trim().startsWith('"media.pause": {'));
    const twoRows = [mediaPause, mediaPause.replace('"pause music"]', '"pause music", "skip this song"]')];
    mutant(file, "match-two-rows", [twoRows], null, logic => assert.deepEqual(logic.match("Skip this song."), { id: "media.next", args: {} }));
    controls++;
    control("match-one-row", [twoRows, ["if (calls.size !== 1) return null;", "if (calls.size === 0) return null;"]], null,
        logic => assert.equal(logic.match("Skip this song."), null));
    console.log("test-jarvis-tools: ok calls=" + cases.length + " controls=" + controls);
});
