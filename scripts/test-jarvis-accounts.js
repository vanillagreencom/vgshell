#!/usr/bin/env node
"use strict";
const { assert, fs, path, cp, tree, environment, world, mutant } = require("./fixtures/jarvis/accounts-world.js");
const plugin = path.join(tree, "shell/plugins/vgs.jarvis");
const statusReplyOk = require("../bin/lib/qml-library.js").load(path.join(tree, "shell/Core/PluginLogic.js")).statusReplyOk;
const http = require("node:http");
const privateValue = "fixture-secret-private";
const { load } = require("../bin/lib/qml-library.js");
const PageReference = load(path.join(tree, "shell/Commons/PageReference.js"));

world(async () => {
    const env = environment();
    const directory = path.join(env.XDG_STATE_HOME, "vgshell/jarvis");
    const { Accounts } = require(path.join(plugin, "backend/Accounts.js"));
    const { Secrets, ownReference } = require(path.join(plugin, "backend/Secrets.js"));
    const { PROVIDERS, cloudVoice, keyPresence, helperFailure, feedDiagnostic, probeFailure } = require(path.join(plugin, "AccountProviders.js"));
    const mode = (name, value) => fs.writeFileSync(path.join(env.XDG_STATE_HOME, name + "-mode"), value);
    const calls = name => fs.existsSync(path.join(env.XDG_STATE_HOME, name))
        ? fs.readFileSync(path.join(env.XDG_STATE_HOME, name), "utf8").trim().split("\n").filter(Boolean).map(JSON.parse) : [];
    const safe = value => assert.equal(JSON.stringify(value).includes(privateValue), false, "no secret in metadata, status or diagnosis");
    const markerReads = [];
    const markerChecks = [];
    let markerOrder = null;
    const originalStat = fs.lstatSync;
    fs.lstatSync = function (file, ...args) {
        if (typeof file === "string" && [".credentials.json", "auth.json"].includes(path.basename(file))) {
            markerChecks.push(file);
            if (markerOrder !== null) {
                const count = calls("cli-calls").length;
                assert.ok(count > markerOrder.value, "each marker check follows its candidate's vendor account command");
                markerOrder.value = count;
            }
        }
        return originalStat.call(fs, file, ...args);
    };
    for (const method of ["readFileSync", "openSync", "createReadStream"]) {
        const original = fs[method];
        fs[method] = function (file, ...args) {
            if (typeof file === "string" && [".credentials.json", "auth.json"].includes(path.basename(file)))
                markerReads.push([method, file]);
            return original.call(fs, file, ...args);
        };
    }
    const seed = (root, name, marker) => {
        const folder = path.join(root, name);
        fs.mkdirSync(folder, { recursive: true });
        if (marker) fs.writeFileSync(path.join(folder, marker), privateValue, { mode: 0o000 });
        return folder;
    };
    const defaultClaude = seed(env.HOME, ".claude", ".credentials.json");
    const nestedClaude = seed(env.XDG_CONFIG_HOME, ".claude-team", ".credentials.json");
    const unicodeClaude = seed(env.XDG_CONFIG_HOME, ".claude-équipe", ".credentials.json");
    const nestedCodex = seed(env.XDG_DATA_HOME, ".codex-business", "auth.json");
    // Folder names and the labels the documented rule gives them.
    const named = [[".5claude", "5"], [".claude-work", "work"], [".2codex", "2"]]
        .map(([name, label]) => [seed(env.HOME, name, name.includes("codex") ? "auth.json" : ".credentials.json"), label]);
    const hand = seed(env.HOME, "hand-added", ".credentials.json");
    const explicit = seed(env.HOME, "explicit", "auth.json");
    // An account folder one level down, and names the rule leaves out.
    seed(env.HOME, "projects/.claude", ".credentials.json");
    for (const name of [".claudia", ".abcdefghiclaude", "claude"]) seed(env.HOME, name, ".credentials.json");
    const linked = seed(process.env.JARVIS_TEST_ROOT, "link-target", ".credentials.json");
    fs.symlinkSync(linked, path.join(env.HOME, ".claude-link"));
    fs.symlinkSync(linked, path.join(env.XDG_DATA_HOME, "link-parent"));
    const store = new Accounts(directory, { ...env, CODEX_HOME: explicit,
        OPENAI_API_KEY: privateValue, VGSHELL_RUNNER_PID: "123" });
    store.add({ provider: "claude", directory: hand, label: "hand" });
    assert.equal(fs.statSync(store.file).mode & 0o777, 0o600);
    let cases = 0, controls = 0;
    // Execute the shipped QML publication callback. Process timing and drawing
    // remain the nested smoke's contract; these cases judge its write decision.
    const publicationSource = fs.readFileSync(path.join(plugin, "Accounts.qml"), "utf8");
    // choices are OpenAI keys, gemini Gemini keys and eleven ElevenLabs
    // keys; voice is the Voice
    // provider setting, and switchTo the one the user changes it to after
    // the read. The selected cloud voice's keys are offered, and its sole key
    // is chosen for the user unless they named one of their own; the reader
    // writes no Voice provider (the service migrates it). cleared is a
    // Voice key a removal cleared (KeyEditor.removed), which no sole key
    // takes until the user chooses (Jarvis decision, VGS-2335).
    const publicationCases = [
        { name: "sole", choices: ["key-a"], writes: ["key-a"] },
        { name: "gemini", choices: ["key-a"], gemini: ["key-g"], voice: "gemini", writes: ["key-g"] },
        { name: "other-voice", choices: ["key-a"], gemini: ["key-g"], selected: "key-g", writes: ["key-a"] },
        { name: "switch", choices: ["key-a"], gemini: ["key-g"], switchTo: "gemini", writes: ["key-a", "key-g"] },
        { name: "local-keeps", choices: ["key-a"], gemini: ["key-g", "key-h"], selected: "key-h", voice: "local", switchTo: "gemini", writes: [] },
        { name: "elevenlabs", choices: ["key-a"], gemini: ["key-g"], eleven: ["key-e"], voice: "elevenlabs", writes: ["key-e"] },
        { name: "elevenlabs-other-voice", choices: ["key-a"], eleven: ["key-e"], selected: "key-a", voice: "elevenlabs", writes: ["key-e"] },
        { name: "zero", choices: [], writes: [] },
        { name: "multiple", choices: ["key-a", "key-b"], writes: [] },
        { name: "explicit", choices: ["key-a"], selected: "key-b", writes: [] },
        { name: "failed", choices: ["key-a"], code: 1, writes: [] },
        { name: "invalid", choices: ["key-a"], invalid: true, writes: [] },
        { name: "stale", choices: ["key-a"], pending: true, writes: [] },
        { name: "cleared", choices: ["key-b"], cleared: true, writes: [] },
        { name: "refused", choices: ["key-a"], refuseWrite: true, writes: ["key-a"] },
        ...["accounts", "brains", "voiceAccounts", "apps"].map(key =>
            ({ name: "status-" + key, choices: ["key-a"], refuseStatus: key, writes: [] }))
    ];
    function publication(source, row, gate = path.join(plugin, "SetupGate.js")) {
        const vm = require("node:vm");
        const matches = ["publish", "publishVoice", "republishVoice"].map(name =>
            [...source.matchAll(new RegExp("^    function " + name + "\\([a-z]*\\) \\{\\n[\\s\\S]*?^    \\}", "gm"))]);
        assert.deepEqual(matches.map(found => found.length), [1, 1, 1]);
        const writes = [], reports = new Map(), warnings = [];
        let refreshed = 0;
        const initial = row.selected ?? "";
        const root = { pending: row.pending ?? false, voiceCleared: row.cleared ?? false, keyList: undefined, completion: { kind: "exited", code: row.code ?? 0 },
            diagnostic: { kind: "collected", text: "" },
            output: row.invalid ? "broken" : JSON.stringify({ accounts: [], brains: [],
                voiceAccounts: [...row.choices.map(value => ({ value, label: "Fixture " + value, provider: "openai" })),
                    ...(row.gemini ?? []).map(value => ({ value, label: "Fixture " + value, provider: "gemini" })),
                    ...(row.eleven ?? []).map(value => ({ value, label: "Fixture " + value, provider: "elevenlabs" }))],
                keys: [], apps: [], search: { partial: "" } }),
            refreshed: () => refreshed++, shell: { settings: { voiceAccount: initial, voiceProvider: row.voice ?? "realtime" },
                status: { isOk: statusReplyOk, set: (key, value) => {
                    if (row.refuseStatus === key && !reports.has(key)) { reports.set(key, null); return "refused"; }
                    reports.set(key, value); return "ok";
                } },
                configure: { set: (key, value) => {
                    assert.equal(key, "voiceAccount"); writes.push(value);
                    if (row.refuseWrite) return "refused";
                    root.shell.settings.voiceAccount = value; return "ok";
                } } } };
        const context = vm.createContext({ root, Providers: { cloudVoice, probeFailure },
            Gate: load(gate, { "qs.Commons 1.0": { PageReference } }), PageReference,
            Words: require(path.join(plugin, "AccountStatus.js")), console: { warn: value => warnings.push(value) } });
        vm.runInContext("(function() { with(root) { root.publishVoice = (" + matches[1][0][0] + "); root.republishVoice = ("
            + matches[2][0][0] + "); return (" + matches[0][0][0] + ").call(root); } })()", context);
        if (row.switchTo !== undefined) {
            root.shell.settings.voiceProvider = row.switchTo;
            root.republishVoice();
        }
        assert.deepEqual(writes, row.writes, row.name + ": the Voice key writes");
        assert.equal(root.shell.settings.voiceAccount, row.refuseWrite || row.writes.length === 0 ? initial : row.writes.at(-1));
        assert.equal(refreshed, 1);
        const failed = row.code === 1 || row.invalid || row.refuseStatus;
        assert.deepEqual(Array.from(reports.get("apps"), item => item.state.tone), failed ? ["danger"] : [], row.name + ": the apps list " + warnings.join(" "));
        assert.deepEqual(Array.from(reports.get("voiceAccounts"), item => item.value),
            failed ? [] : (row.switchTo ?? row.voice) === "gemini" ? row.gemini
                : (row.switchTo ?? row.voice) === "elevenlabs" ? row.eleven : row.choices);
        assert.equal(warnings.length, failed || row.refuseWrite ? 1 : 0);
    }
    for (const row of publicationCases) { publication(publicationSource, row); cases++; }
    const selectionControls = [
        ["sole", 'shell.configure.set("voiceAccount", chosen)', 'shell.configure.set("voiceAccount", "key-b")'],
        ["failed", 'if (code !== 0) throw new Error("probe");', "void code;"],
        ["invalid", "JSON.parse(output)", 'JSON.parse(output === "broken" ? JSON.stringify({accounts: [], brains: [], voiceAccounts: [{value: "key-a", label: "Fixture"}], keys: [], apps: [], search: {partial: ""}}) : output)'],
        ["stale", "const chosen = pending || ", "const chosen = "],
        ["cleared", 'voiceCleared && shell.settings.voiceAccount === ""', "false"],
        ["stale", 'const code = completion.kind === "exited" ? completion.code : -1;', 'if (pending) return; const code = completion.kind === "exited" ? completion.code : -1;'],
        ["refused", 'console.warn("jarvis-accounts: voice-selection=refused");\n        return true;\n    }', "void 0;\n        return true;\n    }"],
        ["switch", "if (shell !== null && voiceKeys !== undefined) publishVoice(voiceKeys);", "void voiceKeys;"]
    ];
    for (const key of ["accounts", "brains", "voiceAccounts", "apps"]) {
        const argument = { accounts: "accounts", brains: "value.brains", voiceAccounts: "voiceChoices", apps: "apps" }[key];
        const write = 'shell.status.set("' + key + '", ' + argument + ')';
        selectionControls.push(["status-" + key, write, '(' + write + ', "ok")']);
    }
    for (const [name, needle, replacement] of selectionControls) {
        assert.equal(publicationSource.split(needle).length - 1, 1);
        assert.throws(() => publication(publicationSource.replace(needle, replacement),
            publicationCases.find(row => row.name === name)), assert.AssertionError, name);
        controls++;
    }
    // The choice rule is SetupGate's: each control plants its defect in a copy.
    const gateSource = fs.readFileSync(path.join(plugin, "SetupGate.js"), "utf8");
    for (const [name, needle, replacement] of [
        ["zero", 'if (offered.length === 1 && (named === "" || other)) return offered[0].value;', 'if (offered.length <= 1 && (named === "" || other)) return offered.length === 1 ? offered[0].value : "key-z";'],
        ["multiple", 'if (offered.length === 1 && (named === "" || other))', 'if (offered.length >= 1 && (named === "" || other))'],
        ["explicit", 'if (offered.length === 1 && (named === "" || other))', "if (offered.length === 1)"],
        ["other-voice", 'if (offered.length === 1 && (named === "" || other))', 'if (offered.length === 1 && named === "")'],
        ["local-keeps", "    if (voice === null) return null;\n", ""],
        ["gemini", "return voice !== null && key.provider === voice.provider;", 'return voice !== null && key.provider === "openai";'],
        ["elevenlabs", "return voice !== null && key.provider === voice.provider;", 'return voice !== null && key.provider !== "elevenlabs";'],
        ["elevenlabs-other-voice", "    if (voice === null) return null;\n", '    if (voice === null || voice.provider === "elevenlabs") return null;\n']
    ]) {
        assert.equal(gateSource.split(needle).length - 1, 1, name + " gate mutation match");
        const copy = path.join(process.env.JARVIS_TEST_ROOT, "gate-" + name + ".js");
        fs.writeFileSync(copy, gateSource.replace(needle, replacement));
        assert.throws(() => publication(publicationSource, publicationCases.find(row => row.name === name), copy), assert.AssertionError, name);
        controls++;
    }
    const manifest = JSON.parse(fs.readFileSync(path.join(plugin, "manifest.json"), "utf8"));
    // Each Voice provider option's cloud voice: the key provider it speaks
    // with and the company the user reads, none for Local.
    assert.deepEqual(Object.fromEntries(manifest.schema.voiceProvider.options.map(option => [option.value, cloudVoice(option.value)])), {
        local: null,
        realtime: { provider: "openai", product: "OpenAI Realtime", company: "OpenAI" },
        gemini: { provider: "gemini", product: "Gemini Live", company: "Gemini" },
        elevenlabs: { provider: "elevenlabs", product: "ElevenLabs", company: "ElevenLabs" }
    }, "the cloud voice of each Voice provider");
    assert.equal(cloudVoice("auto"), null, "a value that is no Voice provider option has no cloud voice");
    cases++;
    const configured = value => assert.equal(value.capabilities.includes("configure"), true);
    configured(manifest);
    assert.deepEqual(manifest.settings.fallbacks, [], "backup list starts empty");
    assert.equal(manifest.schema.fallbacks.type, "list", "backup models use the Settings list control");
    assert.equal(manifest.schema.fallbacks.group, "AI model", "backup models stay with AI model settings");
    assert.equal(manifest.schema.fallbacks.items.brain.optionsFrom, "brains", "each backup chooses an account from the accepted model list");
    assert.equal(manifest.schema.fallbacks.items.model.allowCustom, true, "each backup can name a second model on one account");
    assert.throws(() => configured({ ...manifest, capabilities: manifest.capabilities.filter(value => value !== "configure") }),
        assert.AssertionError);
    cases++; controls++;
    const diagnosticCases = [
        ["jarvis-accounts: directory=link\n", "jarvis-accounts: directory=link"],
        ["jarvis-accounts: added=json\n", "jarvis-accounts: added=json"],
        ["jarvis-keys: busctl=missing\n", "jarvis-keys: busctl=missing"],
        ["jarvis-accounts: discovery=" + privateValue, ""],
        ["jarvis-accounts: added=json\n" + privateValue, ""],
        ["node: " + privateValue, ""],
        ["constructor: name=object", ""],
        ["jarvis-accounts: constructor=object", ""]
    ];
    for (const [input, expected] of diagnosticCases) {
        assert.equal(helperFailure(input), expected);
        cases++;
    }
    const collected = text => feedDiagnostic({ kind: "collected", text: "" }, text);
    const completionCases = [
        [{ kind: "starting" }, "", "jarvis-accounts: process=start-failed"],
        [{ kind: "crashed" }, privateValue, "jarvis-accounts: process=crashed"],
        [{ kind: "exited", code: 0 }, privateValue, "jarvis-accounts: output=invalid"],
        [{ kind: "exited", code: 1 }, "jarvis-accounts: added=json\n", "jarvis-accounts: added=json"],
        [{ kind: "exited", code: 1 }, privateValue, "jarvis-accounts: process=failed"]
    ];
    for (const [completion, text, expected] of completionCases) {
        const value = probeFailure(completion, collected(text));
        assert.equal(value, expected);
        safe(value);
        cases++;
    }
    let bounded = collected("x".repeat(256));
    assert.equal(bounded.kind, "collected");
    bounded = feedDiagnostic(bounded, "x");
    assert.deepEqual(bounded, { kind: "oversize" });
    assert.equal(probeFailure({ kind: "exited", code: 1 }, bounded), "jarvis-accounts: diagnostic=oversize");
    await mutant("AccountProviders.js", "safe-diagnostic-key",
        'if (!Array.isArray(codes) || codes.indexOf(match[3]) === -1) return "";',
        'if (false) return "";', folder => {
            const api = require(path.join(folder, "AccountProviders.js"));
            assert.equal(api.helperFailure("jarvis-accounts: discovery=" + privateValue), "");
        });
    controls++;
    await mutant("AccountProviders.js", "bounded-diagnostic", "if (text.length > MAX_DIAGNOSTIC_CHARS)",
        "if (false)", folder => {
            const api = require(path.join(folder, "AccountProviders.js"));
            assert.deepEqual(api.feedDiagnostic({ kind: "collected", text: "" }, "x".repeat(257)), { kind: "oversize" });
        });
    controls++;
    await mutant("AccountProviders.js", "preserved-diagnostic-cause",
        'return helperFailure(diagnostic.text) || "jarvis-accounts: process=failed";',
        'return "jarvis-accounts: process=failed";', folder => {
            const api = require(path.join(folder, "AccountProviders.js"));
            assert.equal(api.probeFailure({ kind: "exited", code: 1 }, collected("jarvis-accounts: added=json\n")),
                "jarvis-accounts: added=json");
        });
    controls++;

    function discovery(judge) {
        const before = markerReads.length;
        markerOrder = { value: calls("cli-calls").length };
        let rows;
        try { rows = judge.discover(); } finally { markerOrder = null; }
        assert.equal(markerReads.length, before, "no marker content API is called, even if mode 000 can be bypassed");
        assert.ok(rows.some(item => item.source.directory === nestedClaude && item.label === "team"), "config home Claude");
        assert.ok(rows.some(item => item.source.directory === unicodeClaude && item.label === "équipe"), "Unicode directory");
        assert.ok(rows.some(item => item.source.directory === nestedCodex && item.label === "business"), "data home Codex");
        for (const [folder, label] of named)
            assert.ok(rows.some(item => item.source.directory === folder && item.label === label), "named folder " + folder);
        assert.ok(rows.some(item => item.source.directory === hand && item.label === "hand"), "manual directory");
        assert.ok(rows.some(item => item.source.directory === explicit), "explicit directory");
        assert.ok(rows.some(item => item.source.directory === defaultClaude), "mode 000 marker");
        assert.equal(rows.find(item => item.source.directory === defaultClaude).marker, "present");
        assert.equal(rows.some(item => item.source.directory?.startsWith(path.join(env.HOME, "projects"))), false, "no descent");
        assert.equal(rows.some(item => /\/(\.claudia|\.abcdefghiclaude|claude)$/.test(item.source.directory ?? "")), false,
            "a name outside the rule");
        assert.equal(rows.some(item => item.source.directory?.includes("link")), false, "links excluded");
        assert.equal(rows.find(item => item.source.directory === nestedClaude).state.kind, "signed-in");
        assert.equal(rows.find(item => item.source.directory === nestedClaude).identity.kind, "match", "a folder name names no identity");
        assert.ok(rows.some(item => item.source.kind === "variable" && item.provider === "openai"));
        assert.ok(rows.some(item => item.source.kind === "local" && item.provider === "ollama"));
        assert.equal(rows.some(item => item.state.kind === "verified"), false, "discovery is never verification");
        safe(judge.status());
        return rows;
    }
    let rows = discovery(store);
    // Setup can start Ollama after the last scan. Its account identity must
    // survive an absent listener without offering an unavailable provider.
    const localId = rows.find(item => item.provider === "ollama").id;
    assert.equal(store.status().ollama, localId);
    mode("ports", "absent");
    const stopped = new Accounts(directory, env);
    stopped.discover();
    assert.equal(stopped.status().ollama, localId);
    assert.deepEqual(stopped.status().localIds, store.status().localIds);
    assert.equal(stopped.status().localIds.ollama, localId);
    assert.equal(stopped.status().brains.some(choice => choice.value === localId), false);
    mode("ports", "present");
    cases++;
    for (const call of [...calls("cli-calls"), ...calls("port-calls")]) {
        assert.equal(call.env.OPENAI_API_KEY, undefined);
        assert.equal(call.env.VGSHELL_RUNNER_PID, undefined);
        assert.ok(["auth,status", "login,status", "-H,-ltn"].includes(call.args.join(",")));
        safe(call);
    }
    assert.equal(calls("secret-calls").length, 0);
    cases++;

    for (const [name, value, expected] of [
        ["claude", "found", "found"], ["claude", "failed", "unavailable"], ["claude", "junk", "unavailable"],
        ["codex", "api", "signed-in"], ["codex", "found", "found"], ["codex", "failed", "unavailable"], ["codex", "junk", "unavailable"]
    ]) {
        mode(name, value);
        const item = store.discover().find(row => row.provider === name && row.source.directory);
        assert.equal(item.state.kind, expected);
        safe(store.status());
        mode(name, "signed-in");
        cases++;
    }

    const references = new Secrets(directory, env);
    for (const [selected, reason, needle, replacement] of [
        ["too-many", /items=limit-or-duplicate/, "paths.length > MAX_REFERENCES", "false"],
        ["duplicate", /items=limit-or-duplicate/, "new Set(paths).size !== paths.length", "false"],
        ["property-type", /items=reply/, "reply.type !== type", "false"],
        ["property-extra", /items=reply/, "reply.data.length !== 1", "false"],
        ["property-object", /items=reply/, "reply.type !== type || !Array.isArray(reply.data)", "reply.type !== type || false"],
        ["empty-label", /items=label/, 'fail("items=label");', "void 0;"]
    ]) {
        mode("bus", selected);
        const assertion = Store => assert.throws(() => new Store(directory, env).items(), reason);
        assertion(Secrets);
        await mutant("backend/Secrets.js", "items-" + selected, needle, replacement, folder =>
            assertion(require(path.join(folder, "backend/Secrets.js")).Secrets));
        controls++;
        cases++;
    }
    mode("bus", "unicode-label");
    assert.ok(references.items().some(item => item.label === "Other tool API clé"));
    mode("bus", "present");
    for (const value of ["present", "locked", "absent", "failed", "junk"]) {
        mode("bus", value);
        const ref = { provider: "openai", account: "other", origin: "https://api.openai.com",
            attributes: { application: "other-tool", id: "api-key" } };
        references.remember(ref);
        const item = store.discover().find(row => row.source.kind === "keyring");
        assert.equal(item.state.kind, value === "present" ? "found" : value === "locked" ? "locked" : "unavailable");
        assert.equal(store.status().brains.some(row => row.value === item.id), value === "present");
        assert.equal(store.status().voiceAccounts.some(row => row.value === item.id), value === "present");
        safe(store.status());
        cases++;
    }
    mode("bus", "present");
    const items = store.keyItems();
    assert.deepEqual(items.map(item => item.label), ["Other tool API key"]);
    store.remember(items[0].path, "anthropic", "chosen label");
    assert.deepEqual(references.references()[1].attributes, { application: "other-tool", id: "api-key" });
    const unicodeRef = { provider: "custom-tool", account: "clé", origin: "https://custom.invalid",
        attributes: { application: "other-tool", user: "développeur" } };
    references.remember(unicodeRef);
    assert.deepEqual(references.references()[2], unicodeRef);
    const ownedAlias = ownReference("anthropic", "Claude Code", "https://api.anthropic.com");
    references.remember(ownedAlias);
    assert.equal(store.discover().find(item => item.source.reference?.account === "Claude Code").state.kind, "found");
    // The cloud voices' keys: an OpenAI key serves Realtime, a Gemini key
    // serves Gemini Live and an ElevenLabs key, which runs no AI model,
    // speaks the replies; each choice names its provider. A key from the
    // environment is no stored key, and no voice takes it.
    references.remember(ownReference("gemini", "voice", "https://generativelanguage.googleapis.com"));
    references.remember(ownReference("elevenlabs", "voice", "https://api.elevenlabs.io"));
    const voiceOffers = Judge => {
        const judge = new Judge(directory, { ...env, OPENAI_API_KEY: privateValue, ELEVENLABS_API_KEY: privateValue });
        const rows = judge.discover();
        const wanted = rows.find(item => item.source.reference?.account === "other");
        const google = rows.find(item => item.source.reference?.account === "voice" && item.provider === "gemini");
        const eleven = rows.find(item => item.source.reference?.account === "voice" && item.provider === "elevenlabs");
        const environmentAccounts = rows.filter(item => ["openai", "elevenlabs"].includes(item.provider) && item.source.kind === "variable");
        assert.equal(environmentAccounts.length, 2, "the fixture discovers both environment accounts");
        const choices = judge.status().voiceAccounts;
        for (const environmentAccount of environmentAccounts)
            assert.equal(choices.some(choice => choice.value === environmentAccount.id), false, environmentAccount.provider);
        assert.deepEqual(choices.map(choice => [choice.value, choice.provider]).sort(),
            [[wanted.id, "openai"], [google.id, "gemini"], [eleven.id, "elevenlabs"]].sort());
        safe(choices);
    };
    voiceOffers(Accounts);
    for (const [name, needle, replacement] of [
        ["live-provider-offer", "usable.filter(voiced)", "usable"],
        ["live-gemini-offer", '["openai", "gemini"].includes(item.provider)', 'item.provider === "openai"'],
        ["elevenlabs-offer", 'item.provider === "elevenlabs" && ', "false && "],
        ["elevenlabs-stored-key", 'resolve(item.id)?.source.kind === "keyring"', "true"],
        ["live-offer-provider", "label: labels.get(item), provider: item.provider }))", "label: labels.get(item), provider: \"openai\" }))"],
        ["live-resolved-account-offer", 'if (resolved === null) return { kind: "refused", cause: "account-unavailable" };',
            'if (resolved === null) return { kind: "accepted", account: null };']
    ]) {
        await mutant("backend/Accounts.js", name, needle,
            replacement, folder => voiceOffers(require(path.join(folder, "backend/Accounts.js")).Accounts));
        controls++;
        cases++;
    }
    const stableReference = Judge => {
        const original = references.references().find(ref => ref.account === "other");
        const before = new Judge(directory, env).discover().find(item => item.source.reference?.account === "other").id;
        try {
            references.remember({ ...original, attributes: Object.fromEntries(Object.entries(original.attributes).reverse()) });
            const after = new Judge(directory, env).discover().find(item => item.source.reference?.account === "other").id;
            assert.equal(after, before, "dictionary order is not account identity");
        } finally { references.remember(original); }
    };
    stableReference(Accounts);
    await mutant("backend/Accounts.js", "stable-reference-id",
        'Object.fromEntries(Object.entries(value).sort(([left], [right]) => left < right ? -1 : left > right ? 1 : 0))',
        "value", folder => stableReference(require(path.join(folder, "backend/Accounts.js")).Accounts));
    controls++;
    cases++;
    const unknown = store.discover().find(item => item.provider === "custom-tool");
    assert.deepEqual(unknown.state, { kind: "unavailable", reason: "provider-unsupported" });
    assert.equal(store.status().brains.some(choice => choice.value === unknown.id), false);
    let unknownRequests = 0;
    await assert.rejects(() => store.verify(unknown.id, "user", async () => {
        unknownRequests++; return { kind: "inference", text: "OK" };
    }), /verify=provider-unsupported/);
    assert.equal(unknownRequests, 0);
    await mutant("backend/Accounts.js", "unknown-provider-verify",
        'fail("verify=provider-unsupported");',
        'void 0;', async folder => {
            const judge = new (require(path.join(folder, "backend/Accounts.js")).Accounts)(directory, env);
            const item = judge.discover().find(row => row.provider === "custom-tool");
            await assert.rejects(() => judge.verify(item.id, "user", async () => ({ kind: "inference", text: "OK" })),
                /verify=provider-unsupported/);
        });
    controls++;
    cases++;
    references.remember(ownReference("elevenlabs", "voice", "https://api.elevenlabs.io"));
    // The daemon resolves a saved choice without discovery's vendor commands.
    const resolution = Judge => {
        const judge = new Judge(directory, env);
        const found = store.discover();
        const before = [calls("cli-calls").length, calls("port-calls").length, calls("secret-calls").length];
        // Account resolution leaves the model for selection to decide.
        const keyring = found.find(item => item.source.reference?.account === "chosen label");
        assert.deepEqual(judge.resolve(keyring.id), { id: keyring.id, provider: "anthropic", label: "chosen label",
            source: keyring.source, model: "" });
        const other = found.find(item => item.source.reference?.account === "other");
        assert.deepEqual(judge.resolve(other.id), { id: other.id, provider: "openai", label: other.label,
            source: other.source, model: "" });
        const local = store.account(PROVIDERS.find(row => row.id === "ollama"), "local", { kind: "found" },
            { kind: "local", origin: "http://127.0.0.1:11434" });
        assert.deepEqual(judge.resolve(local.id), { id: local.id, provider: "ollama", label: "local",
            source: local.source, model: "" });
        const choices = judge.modelChoices({ brain: keyring.id, model: "current", fallbacks: [
            { brain: local.id, model: "mine" }, { brain: other.id, model: "next" },
            { brain: "unknown", model: "unknown" }
        ] });
        assert.equal(choices.active.local, false);
        assert.ok(choices.active.text.includes("chosen label"));
        assert.deepEqual(choices.backups.map(item => [item.local, item.ollama]), [[true, true], [false, false], [false, false]]);
        assert.ok(choices.backups[1].text.includes("next"));
        // A speech-only key is found, with no model, and the engine refuses it.
        const speech = found.find(item => item.provider === "elevenlabs");
        assert.ok(speech, "a speech-only key reference exists");
        assert.deepEqual(judge.resolve(speech.id), { id: speech.id, provider: "elevenlabs", label: speech.label,
            source: speech.source, model: "" });
        assert.deepEqual(judge.choose(speech.id), { kind: "refused", cause: "model-required" }, "a speech-only key");
        // A Claude Code folder's program is the brain, with its own default model.
        const claude = found.find(item => item.source.kind === "cli" && item.provider === "claude");
        assert.deepEqual(judge.resolve(claude.id), { id: claude.id, provider: "claude", label: claude.label,
            source: { kind: "cli", directory: claude.source.directory }, model: "" });
        for (const other of [unknown.id, "", "keyring:0"]) {
            let value;
            assert.doesNotThrow(() => { value = judge.resolve(other); }, "resolution judges every saved reference");
            assert.equal(value, null, "an unsupported or unknown id selects nothing");
        }
        assert.deepEqual([calls("cli-calls").length, calls("port-calls").length, calls("secret-calls").length], before,
            "resolution runs no vendor command, port read or key lookup");
    };
    resolution(Accounts);
    await mutant("backend/Accounts.js", "resolve-unsupported", 'if (source.kind === "keyring" && !keyProvider(row)) return null;', "",
        folder => resolution(require(path.join(folder, "backend/Accounts.js")).Accounts));
    controls++;
    cases++;
    // An Anthropic key offers its row's own list, read with no command,
    // port or key lookup. Another key and a speech-only
    // key offer none.
    const LEVELS = ["low", "medium", "high", "xhigh", "max"];
    const keyOffers = async Judge => {
        const judge = new Judge(directory, env);
        const found = store.discover();
        const before = [calls("cli-calls").length, calls("port-calls").length, calls("secret-calls").length];
        const answers = [];
        for (const account of ["chosen label", "other", "voice"])
            answers.push(await judge.readOffers(found.find(item => item.source.reference?.account === account).id));
        assert.deepEqual(answers, [{ kind: "read", offers: [
            { value: "claude-opus-5-5", label: "Claude Opus 5.5", efforts: LEVELS, effort: "medium" },
            { value: "claude-sonnet-5-5", label: "Claude Sonnet 5.5", efforts: LEVELS, effort: "high" },
            { value: "claude-haiku-4-5", label: "Claude Haiku 4.5", efforts: [], effort: "" }] },
        { kind: "none" }, { kind: "none" }]);
        assert.deepEqual([calls("cli-calls").length, calls("port-calls").length, calls("secret-calls").length], before,
            "a key's list runs no vendor command, port read or key lookup");
    };
    await keyOffers(Accounts);
    await mutant("backend/Accounts.js", "key-offers", "if (listed !== undefined) return", "if (false) return",
        folder => keyOffers(require(path.join(folder, "backend/Accounts.js")).Accounts));
    controls++;
    cases++;
    safe(fs.readFileSync(references.file, "utf8"));
    assert.throws(() => store.remember("/org/freedesktop/secrets/collection/test/cli", "openai", "login"), /reference=item-unavailable/);
    assert.throws(() => store.remember(items[0].path, "claude", "login"), /reference=provider/);
    assert.equal(calls("secret-calls").length, 0, "picker never looks up a secret");
    for (const call of calls("bus-calls")) {
        assert.equal(call.args.some(arg => /GetSecret|Unlock|search/.test(arg)), false);
        safe(call);
    }
    cases++;

    rows = store.discover();
    const chosen = rows.find(row => row.source.directory === nestedClaude).id;
    let inferenceCalls = 0;
    const request = async account => { inferenceCalls++; assert.equal(account.id, chosen); return { kind: "inference", text: "OK" }; };
    assert.equal(inferenceCalls, 0);
    await assert.rejects(() => store.verify(chosen, "automatic", request), /explicit-user-required/);
    assert.equal(inferenceCalls, 0);
    // The Claude route starts the harness; this stand-in answers only auth status.
    assert.deepEqual(await store.verify(chosen, "user"), { kind: "unavailable", reason: "harness-exit" });
    assert.ok(calls("cli-calls").some(call => call.args[0] === "-p" && call.env.CLAUDE_CONFIG_DIR === nestedClaude));
    assert.equal(inferenceCalls, 0);
    assert.deepEqual(await store.verify(chosen, "user", request), { kind: "verified" });
    assert.equal(inferenceCalls, 1);
    assert.equal(store.accounts.find(row => row.id === chosen).state.kind, "verified");
    store.discover();
    assert.equal(store.accounts.find(row => row.id === chosen).state.kind, "signed-in", "no cached verification");
    for (const response of [{ kind: "models", text: "OK" }, { kind: "inference", text: "" }, { kind: "signed-in", text: "OK" }])
        assert.equal((await store.verify(chosen, "user", async () => response)).kind, "unavailable");
    let finish;
    const held = store.verify(chosen, "user", () => new Promise(resolve => { finish = resolve; }));
    await assert.rejects(() => store.verify(chosen, "user", request), /verify=busy/);
    store.discover();
    finish({ kind: "inference", text: "OK" });
    assert.deepEqual(await held, { kind: "superseded" });
    assert.equal(store.accounts.find(row => row.id === chosen).state.kind, "signed-in");
    mode("bus", "locked");
    const lockedId = store.discover().find(row => row.source.kind === "keyring").id;
    await assert.rejects(() => store.verify(lockedId, "user", request), /verify=keyring-locked/);
    mode("bus", "present");
    cases++;

    const metadata = fs.readFileSync(store.file);
    const additions = Array.from({ length: 33 }, (_, index) => ({
        provider: "claude", directory: seed(process.env.JARVIS_TEST_ROOT, "added-" + index), label: String(index)
    }));
    for (const [data, expected, needle, replacement] of [
        ["[]".padEnd(65537, " "), /added=size/, "stat.size > MAX_BYTES", "false"],
        [JSON.stringify(additions), /added=limit/, "values.length > MAX_ROWS", "false"],
        [JSON.stringify([additions[0], additions[0]]), /added=duplicate/, 'fail("added=duplicate");', "void 0;"],
        [JSON.stringify([{ ...additions[0], token: privateValue }]), /added=shape/,
            'Object.keys(value).sort().join(",") !== "directory,label,provider"', "false"]
    ]) {
        fs.writeFileSync(store.file, data);
        const assertion = Judge => assert.throws(() => new Judge(directory, env).added(), expected);
        assertion(Accounts);
        await mutant("backend/Accounts.js", "metadata-" + expected.source, needle, replacement, folder =>
            assertion(require(path.join(folder, "backend/Accounts.js")).Accounts));
        fs.writeFileSync(store.file, metadata);
        controls++;
        cases++;
    }
    fs.writeFileSync(store.file, JSON.stringify(additions.slice(0, 32)));
    const addLimit = Judge => assert.throws(() => new Judge(directory, env).add(additions[32]), /added=limit/);
    addLimit(Accounts);
    await mutant("backend/Accounts.js", "added-write-limit", "entries.length > MAX_ROWS", "false", folder =>
        addLimit(require(path.join(folder, "backend/Accounts.js")).Accounts));
    fs.writeFileSync(store.file, metadata);
    controls++;
    for (const [data, expected] of [["junk", /added=json/], ["[]".padEnd(65537, " "), /added=size/],
        [JSON.stringify(Array(33).fill({ provider: "claude", directory: hand, label: "hand" })), /added=limit/],
        [JSON.stringify([{ provider: "claude", directory: hand, label: "hand", token: privateValue }]), /added=shape/]]) {
        fs.writeFileSync(store.file, data);
        assert.throws(() => store.discover(), expected);
        fs.writeFileSync(store.file, metadata);
        cases++;
    }
    assert.throws(() => store.add({ provider: "claude", directory: path.join(env.HOME, ".claude-link"), label: "link" }), /directory=link/);
    assert.throws(() => new Accounts(directory, { ...env, CLAUDE_CONFIG_DIR: path.join(env.HOME, ".claude-link") }).discover(), /directory=link/);
    // The core walk refuses a root that is no absolute normal path; the
    // judge names it by its own key.
    for (const root of ["relative/claude", path.join(env.HOME, "x") + "/../.claude"])
        assert.throws(() => new Accounts(directory, { ...env, CLAUDE_CONFIG_DIR: root }).discover(), /directory=absolute-normal-path-required/);
    fs.renameSync(store.file, store.file + ".saved");
    fs.symlinkSync(store.file + ".saved", store.file);
    assert.throws(() => store.discover(), /added=read-failed/);
    fs.unlinkSync(store.file);
    fs.renameSync(store.file + ".saved", store.file);
    cases++;

    // A home of its own: only its direct entries are read, whatever their number.
    const worldOf = name => {
        const root = path.join(process.env.JARVIS_TEST_ROOT, name);
        const own = { ...env, HOME: path.join(root, "home"), XDG_CONFIG_HOME: path.join(root, "config"),
            XDG_DATA_HOME: path.join(root, "data") };
        for (const folder of [own.HOME, own.XDG_CONFIG_HOME, own.XDG_DATA_HOME]) fs.mkdirSync(folder, { recursive: true });
        return { state: path.join(root, "state"), env: own };
    };
    const judgeIn = folder => require(path.join(folder, "backend/Accounts.js")).Accounts;
    // The core search the copy reads, and the folders it found by name.
    const foldersIn = folder => require(path.join(folder, "backend/Core.js")).folders().accountFolders;
    const byName = found => found.folders.filter(item => item.source === "folder");
    // An absent folder is never probed, so the check creates nothing: in
    // late-link mode the stand-in, as Claude Code makes the folder its
    // status command names, puts a link where CLAUDE_CONFIG_DIR names none.
    // The folder is neither listed, offered nor chosen.
    const late = path.join(env.HOME, "late-account");
    const present = file => {
        try { fs.lstatSync(file); return true; }
        catch (error) { if (error.code === "ENOENT") return false; throw error; }
    };
    const absentFolder = Judge => {
        const lateEnv = { ...env, CLAUDE_CONFIG_DIR: late };
        fs.mkdirSync(late);
        let id;
        try { id = new Judge(directory, lateEnv).discover().find(row => row.source.directory === late).id; }
        finally { fs.rmdirSync(late); }
        mode("claude", "late-link");
        const before = calls("cli-calls").length;
        try {
            const judge = new Judge(directory, lateEnv);
            const rows = judge.discover();
            assert.equal(calls("cli-calls").slice(before).some(call => call.env.CLAUDE_CONFIG_DIR === late), false,
                "discovery runs no vendor command for an absent folder");
            assert.equal(present(late), false, "discovery creates no folder");
            assert.equal(rows.some(row => row.id === id), false, "an absent folder is not listed");
            assert.equal(judge.status().brains.some(choice => choice.value === id), false, "an absent folder is not offered");
            const count = calls("cli-calls").length;
            assert.deepEqual(judge.choose(id), { kind: "refused", cause: "account-unavailable" }, "an absent folder is not chosen");
            assert.equal(calls("cli-calls").slice(count).some(call => call.env.CLAUDE_CONFIG_DIR === late), false,
                "the engine's choice runs no vendor command for an absent folder");
            assert.equal(present(late), false, "the engine's choice creates no folder");
        } finally {
            mode("claude", "signed-in");
            if (present(late)) fs.unlinkSync(late);
        }
    };
    absentFolder(Accounts);
    await mutant("backend/Accounts.js", "absent-folder-probed", 'if (opened.kind === "absent") return null;',
        'if (opened.kind === "absent") { const command = harness(row.id).statusCommand; if (command) this.run(command[0], command.slice(1), { [harness(row.id).variable]: candidate.directory }); return null; }',
        folder => absentFolder(judgeIn(folder)));
    controls++;
    cases++;
    // A folder removed after discovery is refused by Verify before the
    // vendor program starts, which would create the folder it names.
    const goneFolder = async Judge => {
        const gone = seed(env.HOME, ".claude-gone", ".credentials.json");
        let id;
        const judge = new Judge(directory, env);
        try { id = judge.discover().find(row => row.source.directory === gone).id; }
        finally { fs.rmSync(gone, { recursive: true }); }
        const before = calls("cli-calls").length;
        try {
            assert.deepEqual(await judge.verify(id, "user"), { kind: "unavailable", reason: "account-directory" }, "Verify refuses a removed folder");
            assert.equal(calls("cli-calls").slice(before).some(call => call.env.CLAUDE_CONFIG_DIR === gone), false,
                "Verify runs no vendor program for a removed folder");
            assert.equal(present(gone), false, "Verify creates no folder");
        } finally { fs.rmSync(gone, { recursive: true, force: true }); }
    };
    await goneFolder(Accounts);
    await mutant("backend/Accounts.js", "verify-absent-folder",
        'if (directory(account.source.directory).kind !== "directory") fail("verify=account-directory");', "",
        folder => goneFolder(judgeIn(folder)));
    controls++;
    cases++;
    // The engine's status check, inside every hello, stops a stalled vendor
    // command at its own bound, under the shell's 5000 ms first-hello
    // deadline, and reads it unavailable, which the engine still takes,
    // never signed out: the stand-in answers signed out only after 4000 ms.
    const stalledStatus = Judge => {
        const judge = new Judge(directory, env);
        const id = judge.discover().find(row => row.source.directory === nestedClaude).id;
        mode("claude", "slow");
        try {
            const before = calls("cli-calls").length;
            const answer = judge.choose(id);
            assert.equal(calls("cli-calls").slice(before).some(call => call.env.CLAUDE_CONFIG_DIR === nestedClaude), true,
                "the status command ran");
            assert.equal(answer.kind, "accepted", "choose() stops a stalled status command before its signed-out answer");
        } finally { mode("claude", "signed-in"); }
    };
    stalledStatus(Accounts);
    for (const [name, needle, replacement] of [
        ["choose-command-bound", "label: resolved.label }, CHOOSE_STATUS_MS);", "label: resolved.label });"],
        ["run-ignores-bound", "timeout, maxBuffer", "timeout: COMMAND_MS, maxBuffer"]]) {
        await mutant("backend/Accounts.js", name, needle, replacement, folder => stalledStatus(judgeIn(folder)));
        controls++;
    }
    cases++;
    // A signed-out folder, the vendor's own not logged in answer, is listed
    // signed-out, with Sign in for a provider that has one, and is neither
    // offered nor chosen; signed in, it is offered and chosen. A Copilot
    // folder, which no status command checks, stays offered.
    const copilotWorld = worldOf("copilot");
    const copilotFolder = seed(copilotWorld.env.HOME, ".copilot");
    const signedOutRule = Judge => {
        for (const [name, folder] of [["claude", nestedClaude], ["codex", nestedCodex]]) {
            for (const state of ["found", "signed-in"]) {
                const out = state === "found";
                const label = name + " " + state + ": ";
                mode(name, state);
                try {
                    const judge = new Judge(directory, env);
                    const rows = judge.discover();
                    const status = judge.status();
                    const at = rows.findIndex(row => row.source.directory === folder);
                    assert.ok(at >= 0, label + "fixture folder");
                    assert.deepEqual([rows[at].state.kind, status.accounts[at].state, status.accounts[at].value, status.accounts[at].signIn],
                        [state, state, out ? "signed-out" : "present", out], label + "listed");
                    assert.equal(status.brains.some(choice => choice.value === rows[at].id), !out, label + "offered");
                    assert.deepEqual(judge.choose(rows[at].id), out ? { kind: "refused", cause: "signed-out" }
                        : { kind: "accepted", account: { id: rows[at].id, provider: name, label: rows[at].label, source: rows[at].source, model: "" } },
                    label + "chosen");
                } finally { mode(name, "signed-in"); }
            }
        }
        const judge = new Judge(copilotWorld.state, copilotWorld.env);
        const rows = judge.discover();
        const status = judge.status();
        const at = rows.findIndex(row => row.source.directory === copilotFolder);
        assert.ok(at >= 0, "copilot fixture folder");
        assert.deepEqual([status.accounts[at].state, status.accounts[at].value, status.accounts[at].signIn], ["unchecked", "present", false], "copilot: listed");
        assert.equal(status.brains.some(choice => choice.value === rows[at].id), true, "copilot: offered");
        assert.equal(judge.choose(rows[at].id).kind, "accepted", "copilot: chosen");
    };
    signedOutRule(Accounts);
    for (const [name, needle, replacement] of [
        ["signed-out-accepted", 'if (signedOut(resolved.source, state)) return { kind: "refused", cause: "signed-out" };', ""],
        ["signed-out-choice-unchecked", "accepted(resolved, account.state.kind);", "accepted(resolved, null);"],
        ["signed-out-reads-present", 'value = out ? "signed-out" : "present";', 'value = "present";'],
        ["signed-out-reads-absent", 'value = out ? "signed-out" : "present";', 'value = out ? "absent" : "present";'],
        ["signed-out-no-sign-in", "signIn: out && Array.isArray(row.signIn),", "signIn: false,"],
        ["copilot-signed-out", 'return source.kind === "cli" && state === "found";', 'return source.kind === "cli" && ["found", "unchecked"].includes(state);']]) {
        await mutant("backend/Accounts.js", name, needle, replacement, folder => signedOutRule(judgeIn(folder)));
        controls++;
    }
    cases++;
    // The AI model list offers only the accounts Accounts.choose takes: no
    // key read from a variable or Cerebras key without a model. Local
    // servers offer their models through the existing Settings reader.
    references.remember(ownReference("cerebras", "fast", "https://api.cerebras.ai"));
    const modelList = Judge => {
        const judge = new Judge(directory, { ...env, CODEX_HOME: explicit, OPENAI_API_KEY: privateValue });
        const found = judge.discover();
        const offered = new Set(judge.status().brains.map(choice => choice.value));
        const one = test => { const item = found.find(test); assert.ok(item, "fixture account"); return item; };
        const variable = one(row => row.source.kind === "variable" && row.provider === "openai");
        const ollama = one(row => row.provider === "ollama");
        const cerebras = one(row => row.provider === "cerebras");
        const key = one(row => row.source.reference?.account === "chosen label");
        const claude = one(row => row.source.directory === nestedClaude);
        const codex = one(row => row.source.directory === nestedCodex);
        assert.deepEqual(judge.choose(variable.id), { kind: "refused", cause: "account-unavailable" }, "a variable key");
        assert.deepEqual(judge.choose(ollama.id), { kind: "refused", cause: "model-required" }, "a local server");
        assert.deepEqual(judge.choose(cerebras.id), { kind: "refused", cause: "model-required" }, "Cerebras");
        assert.deepEqual(judge.choose(key.id), { kind: "accepted", account: { id: key.id, provider: "anthropic",
            label: "chosen label", source: key.source, model: "" } }, "a stored key");
        for (const item of [claude, codex])
            assert.deepEqual(judge.choose(item.id), { kind: "accepted", account: { id: item.id, provider: item.provider,
                label: item.label, source: item.source, model: "" } }, item.provider);
        for (const item of [variable, cerebras])
            assert.equal(offered.has(item.id), false, "not offered: " + item.provider + " " + item.source.kind);
        for (const item of [key, claude, codex, ...found.filter(row => row.source.kind === "local")])
            assert.equal(offered.has(item.id), true, "offered: " + item.provider);
    };
    modelList(Accounts);
    for (const [file, name, needle, replacement] of [
        ["backend/Accounts.js", "model-rule", 'if (!modelProvider(row)) return', "if (false) return"],
        ["AccountProviders.js", "subscription-model", 'row.kind === "cli" || ', ""],
        ["AccountProviders.js", "local-model", 'row.kind === "local" || ', ""],
        ["AccountProviders.js", "probe-model", '(row.catalog === true || row.models !== undefined)', "row.probe !== undefined"],
        ["backend/Accounts.js", "list-accepted", 'usable.filter(item => accepted(resolve(item.id), item.state.kind).kind === "accepted");', "usable;"]]) {
        await mutant(file, name, needle, replacement, folder => modelList(judgeIn(folder)));
        controls++;
    }
    cases++;
    // Synthetic OpenAI-compatible model catalogs, from the server references
    // in Accounts.localOffers. Each request uses the real outbound owner in
    // this suite's private network. No inference or secret lookup is allowed.
    async function localModels(folder, only) {
        const Judge = judgeIn(folder);
        const choices = require(path.join(folder, "AccountProviders.js"));
        const offered = { kind: "read", offers: [
            { value: "fixture-model", label: "fixture-model", efforts: [], effort: "" },
            { value: "fixture-other", label: "fixture-other", efforts: [], effort: "" }] };
        const copy = "VGS-Jarvis:bonsai-2-27b-f3c4f4208659";
        const catalog = { data: [{ id: "VGS-Jarvis:mine" }, { id: copy }] };
        const readCopy = { kind: "read", offers: catalog.data.map(({ id }) => ({ value: id, label: id, efforts: [], effort: "" })) };
        const rows = [
            { name: "stored-copy", model: copy, catalog, read: readCopy, kind: "accepted" },
            { name: "lowercase-copy", model: copy.toLowerCase(), catalog, read: readCopy, cause: "model-unavailable" },
            { name: "chosen", model: "fixture-model", catalog: { data: [{ id: "fixture-model" }, { id: "fixture-other" }] }, read: offered, kind: "accepted" },
            { name: "missing", model: "", catalog: { data: [{ id: "fixture-model" }, { id: "fixture-other" }] }, read: offered, cause: "model-required" },
            { name: "unknown", model: "absent", catalog: { data: [{ id: "fixture-model" }, { id: "fixture-other" }] }, read: offered, cause: "model-unavailable" },
            { name: "empty", model: "fixture-model", catalog: { data: [] }, read: { kind: "read", offers: [] }, cause: "model-unavailable" },
            { name: "http", model: "fixture-model", status: 503, catalog: privateValue, read: { kind: "failed", reason: "http" }, cause: "models-unavailable" },
            { name: "json", model: "fixture-model", catalog: "{", read: { kind: "failed", reason: "reply-json" }, cause: "models-unavailable" },
            { name: "shape", model: "fixture-model", catalog: { data: [{}] }, read: { kind: "failed", reason: "shape" }, cause: "models-unavailable" },
            { name: "size", model: "fixture-model", catalog: { data: [], padding: "x".repeat(65537) }, read: { kind: "failed", reason: "reply-limit" }, cause: "models-unavailable" },
            { name: "timeout", model: "fixture-model", timeout: true, catalog: { data: [{ id: "fixture-model" }] }, read: { kind: "failed", reason: "aborted" }, cause: "models-unavailable" },
            { name: "narrow", model: "fixture-model", catalog: { data: [{ id: "fixture-model" }, { id: "fixture-model" }, { id: "bad\nmodel" }] },
                read: { kind: "read", offers: offered.offers.slice(0, 1) }, kind: "accepted" }
        ].filter(row => only === undefined || row.name === only);
        for (const provider of PROVIDERS.filter(row => row.kind === "local")) {
            let fixture, requests = 0, deadline;
            const server = http.createServer(async (request, response) => {
                assert.equal(request.method, "GET");
                assert.equal(request.url, "/v1/models");
                assert.equal(request.headers.authorization, undefined);
                const chunks = [];
                for await (const chunk of request) chunks.push(chunk);
                assert.equal(Buffer.concat(chunks).length, 0);
                requests++;
                const audit = fs.readdirSync(path.join(directory, "audit")).filter(file => file.endsWith(".jsonl"))
                    .flatMap(file => fs.readFileSync(path.join(directory, "audit", file), "utf8").trim().split("\n").map(JSON.parse));
                assert.equal(audit.at(-1).outcome, "pending");
                assert.equal(audit.at(-1).confirmed, "none");
                if (fixture.timeout) deadline.abort();
                response.writeHead(fixture.status ?? 200, { "content-type": "application/json" });
                response.end(typeof fixture.catalog === "string" ? fixture.catalog : JSON.stringify(fixture.catalog));
            });
            await new Promise(resolve => server.listen(provider.port, "127.0.0.1", resolve));
            try {
                const judge = new Judge(directory, env);
                const account = judge.localRows().find(item => item.row.id === provider.id);
                const id = judge.account(account.row, account.label, { kind: "found" }, account.source).id;
                const before = calls("secret-calls").length;
                for (const row of rows) {
                    fixture = row;
                    const count = requests;
                    const originalTimeout = AbortSignal.timeout;
                    if (row.timeout) {
                        deadline = new AbortController();
                        AbortSignal.timeout = () => deadline.signal;
                    }
                    let read;
                    try { read = await judge.readOffers(id); }
                    finally { AbortSignal.timeout = originalTimeout; }
                    assert.deepEqual(read, row.read, provider.id + " " + row.name);
                    assert.equal(requests, count + 1);
                    const selected = judge.choose(id, row.model, read);
                    if (row.kind === "accepted") {
                        assert.deepEqual(selected, { kind: "accepted", account: { id, provider: provider.id, label: "local", source: account.source, model: row.model } });
                    } else assert.deepEqual(selected, { kind: "refused", cause: row.cause });
                    const page = choices.modelChoice({ model: row.model, effort: "" }, read, provider.id);
                    assert.equal(page.model, row.model, "a local model stays unset until the user selects it");
                    if (read.kind === "read") assert.deepEqual(page.models.map(model => model.value), read.offers.map(model => model.value));
                    safe(read);
                    cases++;
                }
                assert.equal(calls("secret-calls").length, before);
            } finally { server.closeAllConnections(); await new Promise(resolve => server.close(resolve)); }
        }
    }
    await localModels(plugin);
    for (const [file, name, needle, replacement, row] of [
        ["backend/Accounts.js", "local-model-required", 'if (model === "") return { kind: "refused", cause: "model-required" };', "", "missing"],
        ["backend/Accounts.js", "local-model-offered", '!listed.offers.some(offer => offer.value === model)', "false", "unknown"],
        ["backend/Accounts.js", "local-catalog-state", 'if (listed.kind !== "read") return { kind: "refused", cause: "models-unavailable" };',
            'if (listed.kind !== "read") return { kind: "accepted", account: { ...resolved, model } };', "http"],
        ["backend/Accounts.js", "local-catalog-http", 'if (!response.response.ok) fail("models=http");', "", "http"],
        ["backend/Accounts.js", "local-catalog-shape", 'if (!Array.isArray(value?.data) || value.data.some(model => typeof model?.id !== "string")) fail("models=shape");',
            'if (!Array.isArray(value?.data) || value.data.some(model => typeof model?.id !== "string")) { offers = []; return true; }', "shape"],
        ["backend/Accounts.js", "local-catalog-bound", "if (size > bound)", "if (false)", "size"],
        ["backend/Accounts.js", "local-catalog-deadline", "        for (const signal of [stop, deadline]) {", "        for (const signal of [stop]) {", "timeout"],
        ["AccountProviders.js", "local-explicit-model", 'if (local && settings.model === "") return', "if (false) return", "missing"]
    ]) {
        await mutant(file, name, needle, replacement, folder => localModels(folder, row));
        controls++;
    }

    // Labels: an app account reads as its provider and its sign-in email,
    // or its provider alone while the email is unknown, never by its
    // folder's name (`.2codex` reads as Codex); grouped by provider, a
    // provider's emails in order.
    const labelWorld = (name, folders) => {
        const own = worldOf(name);
        fs.writeFileSync(path.join(own.env.XDG_STATE_HOME, "ports-mode"), "absent");
        const directories = folders.map(([folder, email]) => {
            const made = seed(own.env.HOME, folder);
            if (email !== null) fs.writeFileSync(path.join(made, "fixture-email"), email);
            return made;
        });
        return { own, directories };
    };
    const providerLabel = id => PROVIDERS.find(row => row.id === id).label;
    // WANT: [provider id, its email or null for none, folder name] for each
    // offered account.
    const checkLabels = (judge, found, want, name) => {
        const got = judge.status().brains.map(choice => {
            const item = found.find(account => account.id === choice.value);
            return { label: choice.label, provider: item.provider, folder: path.basename(item.source.directory), name: item.label };
        });
        assert.deepEqual(got.map(row => row.provider + " " + row.folder).sort(),
            want.map(([provider, , folder]) => provider + " " + folder).sort(), name + ": the accounts offered");
        // Accounts that would read the same read by their place among
        // them: "Codex, account 1" and "Codex, account 2".
        const base = ([provider, email]) => providerLabel(provider) + (email === null || email === "" ? "" : ", " + email);
        for (const row of got) {
            const wanted = want.find(([provider, , folder]) => provider === row.provider && folder === row.folder);
            const sharing = want.filter(other => base(other) === base(wanted)).length;
            if (sharing === 1) assert.equal(row.label, base(wanted), name + ": " + row.folder + " reads by its provider and email, not its folder name " + row.name);
            else assert.match(row.label, new RegExp("^" + base(wanted).replace(/[.*+?^${}()|[\]\\]/g, "\\$&") + ", account [1-" + sharing + "]$"),
                name + ": " + row.folder + " reads by its place among the accounts that share its label, not its folder name " + row.name);
        }
        assert.equal(new Set(got.map(row => row.label)).size, got.length, name + ": no two accounts read the same");
        const groups = got.map(row => providerLabel(row.provider));
        assert.deepEqual(groups, [...groups].sort(), name + ": grouped by provider");
        for (const provider of new Set(got.map(row => row.provider))) {
            const emails = got.filter(row => row.provider === provider)
                .map(row => want.find(([id, , folder]) => id === provider && folder === row.folder)[1])
                .filter(email => email !== null);
            assert.deepEqual(emails, [...emails].sort(), name + ": " + provider + " in email order");
        }
    };
    const several = labelWorld("labels", [[".claude", "bob@example.invalid"], [".claude-a", "zed@example.invalid"],
        [".claude-b", "amy@example.invalid"], [".claude-q", ""], [".2codex", null], [".codex", null]]);
    const single = labelWorld("single", [[".claude", "bob@example.invalid"], [".codex", null]]);
    const labels = Judge => {
        for (const [world, want, name] of [
            [several, [["claude", null, ".claude-q"], ["claude", "amy@example.invalid", ".claude-b"],
                ["claude", "bob@example.invalid", ".claude"], ["claude", "zed@example.invalid", ".claude-a"],
                ["codex", null, ".2codex"], ["codex", null, ".codex"]], "several"],
            [single, [["claude", "bob@example.invalid", ".claude"], ["codex", null, ".codex"]], "single"]]) {
            const judge = new Judge(world.own.state, world.own.env);
            checkLabels(judge, judge.discover(), want, name);
        }
    };
    labels(Accounts);
    for (const [name, needle, replacement] of [
        ["label-email", 'item.source.kind === "cli" ? item.email || "" : item.label', 'item.source.kind === "cli" ? "" : item.label'],
        ["label-folder-name", 'item.source.kind === "cli" ? item.email || "" : item.label', 'item.source.kind === "cli" ? item.email || item.label : item.label'],
        ["label-order", ".sort((left, right) => order(left.label, right.label) || order(left.value, right.value)).slice(0, MAX_ROWS);",
            ".slice(0, MAX_ROWS);"],
        ["label-shared", "if (!shared(label)) return [item, label];", "return [item, label];"]]) {
        await mutant("backend/Accounts.js", name, needle, replacement, folder => labels(judgeIn(folder)));
        controls++;
    }
    cases++;
    // A signed-in Codex account's email comes from its own program's
    // account/read, as AI Usage reads it: one bounded program per account,
    // CODEX_HOME its folder. Any failed or late read names no email. A
    // silent program must be killed by the reader. Start the deadline
    // only after both stand-ins answer initialize, even under host load.
    const codexWorld = labelWorld("codex-emails", [[".codex", "amy@example.invalid"], [".2codex", "zed@example.invalid"]]);
    const codexFolders = [".codex", ".2codex"].map(name => path.join(codexWorld.own.env.HOME, name));
    const noEmail = [["codex", null, ".codex"], ["codex", null, ".2codex"]];
    const codexEmails = async Judge => {
        for (const [appMode, want] of [
            ["chatgpt", [["codex", "amy@example.invalid", ".codex"], ["codex", "zed@example.invalid", ".2codex"]]],
            ["api", noEmail], ["exit", noEmail], ["silent", noEmail]]) {
            mode("codex-app", appMode);
            const judge = new Judge(codexWorld.own.state, codexWorld.own.env);
            const found = judge.discover();
            const before = calls("app-calls").length;
            const programs = [], started = [], deadlines = [];
            const spawn = cp.spawn, schedule = global.setTimeout;
            const silent = appMode === "silent";
            cp.spawn = (...args) => {
                const program = spawn(...args);
                const exit = new Promise(resolve => program.once("exit", (code, signal) => resolve(signal)));
                programs.push({ program, exit });
                if (silent) started.push(new Promise(resolve => program.stdout.once("data", resolve)));
                return program;
            };
            let watchdog;
            try {
                if (silent) global.setTimeout = (callback, delay) => {
                    deadlines.push({ callback, delay });
                };
                const reading = judge.readEmails(silent ? { deadlineMs: 300 } : {});
                global.setTimeout = schedule;
                if (silent) {
                    assert.deepEqual(deadlines.map(timer => timer.delay), [300, 300], "one bound per account");
                    await Promise.race([Promise.all(started), new Promise((resolve, reject) => {
                        watchdog = schedule(() => reject(new Error("silent programs did not start")), 5000);
                    })]);
                    for (const timer of deadlines) schedule(timer.callback, timer.delay);
                }
                await reading;
                if (silent)
                    assert.deepEqual(await Promise.all(programs.map(item => item.exit)), ["SIGKILL", "SIGKILL"], "silent: the bound ends each program");
            } finally {
                global.setTimeout = schedule;
                cp.spawn = spawn;
                clearTimeout(watchdog);
                if (silent) {
                    for (const { program } of programs)
                        if (program.exitCode === null && program.signalCode === null) program.kill("SIGKILL");
                    await Promise.all(programs.map(item => item.exit));
                }
            }
            checkLabels(judge, found, want, appMode);
            const reads = calls("app-calls").slice(before);
            assert.deepEqual(reads.map(call => call.env.CODEX_HOME).sort(), [...codexFolders].sort(), appMode + ": one program per account");
            for (const call of reads) assert.equal(call.env.VGSHELL_RUNNER_PID, undefined);
        }
        mode("codex-app", "chatgpt");
    };
    await codexEmails(Accounts);
    for (const [file, name, needle, replacement] of [
        ["backend/Accounts.js", "email-kept", "            item.email = await this.codexEmail(item.source.directory, deadlineMs ?? EMAIL_MS);\n", ""],
        ["bin/lib/codex-account.js", "refresh-token", "{ refreshToken: false }", "{ refreshToken: true }"],
        ["backend/Accounts.js", "email-deadline", "deadlineMs ?? EMAIL_MS);", "60000);"]]) {
        await mutant(file, name, needle, replacement, folder => codexEmails(judgeIn(folder)));
        mode("codex-app", "chatgpt");
        controls++;
    }
    cases++;
    const piHome = worldOf("pi-folders").env.HOME;
    const piConfig = path.join(piHome, ".config");
    const piData = path.join(piHome, ".local/share");
    const piRoots = [path.join(piHome, ".spi/agent"), path.join(piConfig, ".1pi/agent"), path.join(piData, ".pi-work/agent")];
    for (const dir of piRoots) fs.mkdirSync(dir, { recursive: true });
    fs.mkdirSync(path.join(piHome, ".pi-empty"));
    fs.mkdirSync(path.join(piHome, ".pi-file"));
    fs.writeFileSync(path.join(piHome, ".pi-file/agent"), "not a directory");
    const piLinked = path.join(piHome, "linked-agent");
    fs.mkdirSync(piLinked);
    fs.mkdirSync(path.join(piHome, ".pi-linked"));
    fs.symlinkSync(piLinked, path.join(piHome, ".pi-linked/agent"));
    const piExplicit = path.join(piHome, "explicit-agent");
    fs.mkdirSync(piExplicit);
    const piFolders = folder => {
        const { accountFolders } = require(path.join(folder, "backend/Core.js")).folders();
        for (const followLinks of [false, true]) {
            const found = accountFolders({ home: piHome, config: piConfig, data: piData,
                env: { PI_CODING_AGENT_DIR: piExplicit }, followLinks }).folders.filter(row => row.provider === "pi");
            assert.deepEqual(found.map(row => row.directory).sort(),
                [piExplicit, path.join(piHome, ".pi/agent"), ...piRoots, ...(followLinks ? [path.join(piHome, ".pi-linked/agent")] : [])].sort());
        }
    };
    piFolders(plugin);
    await mutant("bin/lib/account-folders.js", "pi-agent-subdirectory", 'entry.name, row.accountSubdir || ""', 'entry.name, ""', piFolders);
    controls++;
    cases++;

    const crowded = worldOf("crowded");
    const crowdedFolders = [seed(crowded.env.HOME, ".4claude"), seed(crowded.env.HOME, ".codex-work")];
    for (let i = 0; i < 4998; i++) fs.writeFileSync(path.join(crowded.env.HOME, String(i)), "");
    const crowdedSearch = folder => {
        const judge = new (judgeIn(folder))(crowded.state, crowded.env);
        const found = judge.discover();
        for (const directory of crowdedFolders) assert.ok(found.some(item => item.source.directory === directory), directory);
        assert.equal(judge.status().search.partial, "", "a home of 5000 entries is read whole");
    };
    crowdedSearch(plugin);
    await mutant("bin/lib/account-folders.js", "parent-entry-bound", "const MAX_PARENT_ENTRIES = 10000;",
        "const MAX_PARENT_ENTRIES = 200;", crowdedSearch);
    controls++;
    cases++;
    // Every home entry is an account folder: any directory read order puts
    // folders both before and past the bound. The expected names still
    // come from the bounded filesystem read, as the production walk does.
    const fullWorld = (name, entries) => {
        const full = worldOf(name);
        const fullConfig = seed(full.env.XDG_CONFIG_HOME, ".claude-config");
        const fullHome = Array.from({ length: entries }, (_, i) => seed(full.env.HOME, ".claude-" + i));
        const readFirst = [];
        const listing = fs.opendirSync(full.env.HOME);
        try {
            for (let entry; readFirst.length < 10000 && (entry = listing.readSync()) !== null;)
                readFirst.push(entry);
        } finally { listing.closeSync(); }
        assert.equal(readFirst.length, 10000, "the world reaches the entry bound");
        const expectedHome = readFirst.filter(entry => entry.isDirectory() && /^\.claude-[0-9]+$/.test(entry.name))
            .map(entry => path.join(full.env.HOME, entry.name)).sort();
        assert.ok(expectedHome.length > 0, "the names read before the bound hold an account folder");
        const admitted = new Set(expectedHome);
        assert.ok(fullHome.some(directory => !admitted.has(directory)), "an account folder is past the bound");
        return { full, fullConfig, expectedHome };
    };
    assert.throws(() => fullWorld("no-past-bound", 10000),
        { code: "ERR_ASSERTION", message: "an account folder is past the bound" });
    controls++;
    const { full, fullConfig, expectedHome } = fullWorld("full", 10001);
    const boundReached = folder => {
        const accountFolders = foldersIn(folder);
        let found;
        assert.doesNotThrow(() => { found = accountFolders({ home: full.env.HOME, config: full.env.XDG_CONFIG_HOME, data: full.env.XDG_DATA_HOME, env: {} }); });
        assert.equal(found.partial, "entry-limit");
        assert.deepEqual(byName(found).filter(item => path.dirname(item.directory) === full.env.HOME).map(item => item.directory).sort(),
            expectedHome, "the home folders read before the bound");
        assert.ok(found.folders.some(item => item.directory === fullConfig), "the next parent is still read");
        const judge = new (judgeIn(folder))(full.state, full.env);
        assert.doesNotThrow(() => judge.discover());
        assert.equal(judge.status().search.partial, "entry-limit");
    };
    boundReached(plugin);
    for (const [name, replacement] of [
        ["entry-bound-throws", 'if (++read > MAX_PARENT_ENTRIES) throw new Error("jarvis-accounts: discovery=entry-limit");'],
        ["entry-bound-unmarked", "if (++read > MAX_PARENT_ENTRIES) break;"],
        ["entry-bound-drops", 'if (++read > MAX_PARENT_ENTRIES) { partial ||= "entry-limit"; folders.length = 0; break; }'],
        ["entry-bound-stops", 'if (++read > MAX_PARENT_ENTRIES) { partial ||= "entry-limit"; return { folders, partial }; }']
    ]) {
        await mutant("bin/lib/account-folders.js", name, 'if (++read > MAX_PARENT_ENTRIES) { partial ||= "entry-limit"; break; }',
            replacement, boundReached);
        controls++;
    }
    cases++;
    // Exactly the bound is a whole search.
    const exact = worldOf("exact");
    const exactFolder = seed(exact.env.HOME, ".claude-exact");
    for (let i = 0; i < 9999; i++) fs.writeFileSync(path.join(exact.env.HOME, String(i)), "");
    assert.equal(fs.readdirSync(exact.env.HOME).length, 10000);
    const exactBound = folder => {
        const found = foldersIn(folder)(
            { home: exact.env.HOME, config: exact.env.XDG_CONFIG_HOME, data: exact.env.XDG_DATA_HOME, env: {} });
        assert.deepEqual([found.partial, byName(found).map(item => item.directory)], ["", [exactFolder]]);
    };
    exactBound(plugin);
    await mutant("bin/lib/account-folders.js", "entry-bound-off-by-one", "if (++read > MAX_PARENT_ENTRIES)", "if (++read >= MAX_PARENT_ENTRIES)", exactBound);
    controls++;
    cases++;
    // A linked parent is never followed and one that is no directory is not
    // read: the search is partial and keeps the other parents' folders. A
    // mode-000 folder is readable inside J09's user namespace, so the kinds
    // read here are a link and a file.
    for (const kind of ["link", "file"]) {
        const odd = worldOf("parent-" + kind);
        const oddHome = seed(odd.env.HOME, ".claude-home");
        const target = seed(process.env.JARVIS_TEST_ROOT, "parent-target-" + kind);
        seed(target, ".claude-behind");
        fs.rmSync(odd.env.XDG_CONFIG_HOME, { recursive: true });
        if (kind === "link") fs.symlinkSync(target, odd.env.XDG_CONFIG_HOME);
        else fs.writeFileSync(odd.env.XDG_CONFIG_HOME, "");
        const oddParent = folder => {
            let found;
            assert.doesNotThrow(() => { found = foldersIn(folder)(
                { home: odd.env.HOME, config: odd.env.XDG_CONFIG_HOME, data: odd.env.XDG_DATA_HOME, env: {} }); });
            assert.deepEqual([found.partial, byName(found).map(item => item.directory)], ["parent-unreadable", [oddHome]]);
            const judge = new (judgeIn(folder))(odd.state, odd.env);
            assert.doesNotThrow(() => judge.discover());
            assert.equal(judge.status().search.partial, "parent-unreadable");
        };
        oddParent(plugin);
        await mutant("bin/lib/account-folders.js", "parent-" + kind + "-throws",
            'if (opened.kind !== "directory") { partial ||= "parent-unreadable"; continue; }',
            'if (opened.kind !== "directory") throw new Error("jarvis-accounts: directory=" + opened.kind);', oddParent);
        controls++;
        cases++;
    }
    // A linked home leaves its default folders out, partial, and throws nothing.
    const linkedHome = worldOf("linked-home");
    const homeTarget = seed(process.env.JARVIS_TEST_ROOT, "linked-home-target");
    seed(homeTarget, ".claude");
    fs.rmSync(linkedHome.env.HOME, { recursive: true });
    fs.symlinkSync(homeTarget, linkedHome.env.HOME);
    const linkedDefault = folder => {
        const judge = new (judgeIn(folder))(linkedHome.state, linkedHome.env);
        let found;
        assert.doesNotThrow(() => { found = judge.discover(); });
        assert.equal(found.some(item => item.source.kind === "cli"), false, "nothing behind the link");
        assert.equal(judge.status().search.partial, "parent-unreadable");
    };
    linkedDefault(plugin);
    await mutant("bin/lib/account-folders.js", "default-under-link", 'else partial ||= "parent-unreadable";', "else add(row, fallback, \"default\", \"default\");", linkedDefault);
    controls++;
    cases++;
    // Only a label that is an email names an identity to compare.
    const labelled = worldOf("email-label");
    const emailFolder = seed(labelled.env.HOME, "by-hand");
    new Accounts(labelled.state, labelled.env).add({ provider: "claude", directory: emailFolder, label: "other@example.invalid" });
    seed(labelled.env.HOME, ".claude-team");
    const identities = folder => {
        const found = new (judgeIn(folder))(labelled.state, labelled.env).discover();
        assert.deepEqual([found.find(item => item.source.directory === emailFolder).identity.kind,
            found.find(item => item.label === "team").identity.kind], ["mismatch", "match"]);
    };
    identities(plugin);
    await mutant("backend/Accounts.js", "identity-any-label", 'email && label.includes("@") && email !== label',
        'email && label !== "default" && email !== label', identities);
    controls++;
    await mutant("backend/Accounts.js", "identity-never", 'email && label.includes("@") && email !== label', "false", identities);
    controls++;
    cases++;
    const many = worldOf("many");
    for (let i = 0; i < 33; i++) seed(many.env.HOME, ".claude-" + i);
    const accountBound = folder => {
        const before = calls("cli-calls").length;
        const judge = new (judgeIn(folder))(many.state, many.env);
        let found;
        assert.doesNotThrow(() => { found = judge.discover(); });
        assert.equal(judge.status().search.partial, "account-limit");
        assert.ok(found.length <= 32);
        assert.ok(calls("cli-calls").length - before <= 32, "at most the shown count of vendor commands");
    };
    accountBound(plugin);
    for (const [name, needle, replacement] of [
        ["candidate-bound-throws", 'if (candidates.length > MAX_ROWS) this.partial ||= "account-limit";',
            'if (candidates.length > MAX_ROWS) fail("discovery=account-limit");'],
        ["candidate-bound-probes", "candidates.slice(0, MAX_ROWS).map(", "candidates.map("]
    ]) {
        await mutant("backend/Accounts.js", name, needle, replacement, accountBound);
        controls++;
    }
    cases++;
    const referenceBytes = fs.readFileSync(references.file);
    fs.writeFileSync(references.file, JSON.stringify(Array.from({ length: 32 }, (_, index) => ({
        provider: "openai", account: String(index), origin: "https://api.openai.com", attributes: { id: String(index) }
    }))));
    const finalBound = Judge => {
        const judge = new Judge(directory, env);
        let found;
        assert.doesNotThrow(() => { found = judge.discover(); });
        assert.equal(found.length, 32);
        assert.equal(judge.status().search.partial, "account-limit");
    };
    finalBound(Accounts);
    await mutant("backend/Accounts.js", "status-bound", "this.accounts = result.slice(0, MAX_ROWS);", "this.accounts = result;",
        folder => finalBound(judgeIn(folder)));
    controls++;
    fs.writeFileSync(references.file, referenceBytes);
    cases++;

    for (const [name, needle, replacement, check] of [
        ["marker-open", "const stat = fs.lstatSync(markerPath);", "const stat = (fs.readFileSync(markerPath), fs.lstatSync(markerPath));",
            Judge => discovery(new Judge(directory, { ...env, CODEX_HOME: explicit, OPENAI_API_KEY: privateValue }))],
        ["marker-first", "const result = this.run(command[0], command.slice(1), this.accountConfig(row.id, candidate.directory), timeout);",
            "fs.lstatSync(path.join(candidate.directory, harness(row.id).marker));\n        const result = this.run(command[0], command.slice(1), this.accountConfig(row.id, candidate.directory), timeout);",
            Judge => discovery(new Judge(directory, { ...env, CODEX_HOME: explicit, OPENAI_API_KEY: privateValue }))],

        ["manual", "for (const item of this.added())", "for (const item of [])",
            Judge => discovery(new Judge(directory, { ...env, CODEX_HOME: explicit, OPENAI_API_KEY: privateValue }))],
        ["explicit-user", 'if (initiation !== "user")', "if (false)",
            async Judge => { const judge = new Judge(directory, env); const id = judge.discover()[0].id;
                await assert.rejects(() => judge.verify(id, "automatic", async () => ({ kind: "inference", text: "OK" })), /explicit-user-required/); }],
        ["inference-proof", 'answer.kind !== "inference"', "false",
            async Judge => { const judge = new Judge(directory, env); const id = judge.discover()[0].id;
                assert.equal((await judge.verify(id, "user", async () => ({ kind: "models", text: "OK" }))).kind, "unavailable"); }],
        ["stale-verify", "this.epoch !== epoch", "false",
            async Judge => { const judge = new Judge(directory, env); const id = judge.discover()[0].id; let done;
                const pending = judge.verify(id, "user", () => new Promise(resolve => { done = resolve; }));
                judge.discover(); done({ kind: "inference", text: "OK" }); assert.deepEqual(await pending, { kind: "superseded" }); }],
        ["vendor-token", "return /(claude[ -]?code|codex|copilot|oauth|refresh[ _-]?token|access[ _-]?token)/.test(text);", "return false;",
            Judge => assert.deepEqual(new Judge(directory, env).keyItems().map(item => item.label), ["Other tool API key"])],
        ["login-is-not-inference", 'return { kind: "signed-in", email: email, plan: plan };', 'return { kind: "verified", email: email, plan: plan };',
            Judge => discovery(new Judge(directory, { ...env, CODEX_HOME: explicit, OPENAI_API_KEY: privateValue }))],
        ["child-environment", "this.env = childEnvironment(env);", "this.env = env;",
            Judge => { const before = calls("cli-calls").length;
                new Judge(directory, { ...env, OPENAI_API_KEY: privateValue }).discover();
                for (const call of calls("cli-calls").slice(before)) assert.equal(call.env.OPENAI_API_KEY, undefined); }]
    ]) {
        const owner = name === "login-is-not-inference" ? "shell/Commons/AccountDirectories.js" : "backend/Accounts.js";
        await mutant(owner, name, needle, replacement, folder => check(require(path.join(folder, "backend/Accounts.js")).Accounts));
        controls++;
    }
    await mutant("backend/Secrets.js", "metadata-only", '"get-property",', '"call",', folder =>
        assert.doesNotThrow(() => new (require(path.join(folder, "backend/Secrets.js")).Secrets)(directory, env).items()));
    controls++;

    // Discovery finds its candidates through the shared name rule and the
    // shared anchored walk, each with its own control in its own file.
    const sharedRule = folder => discovery(new (judgeIn(folder))(directory, { ...env, CODEX_HOME: explicit, OPENAI_API_KEY: privateValue }));
    for (const [relative, name, needle, replacement] of [
        ["shell/Commons/AccountDirectories.js", "name-rule", 'if (new RegExp("^\\\\.[a-z0-9]{0,8}" + row.folder).test(name)) return row;', "if (false) return row;"],
        ["shell/Commons/AccountDirectories.js", "name-tag", '"^\\\\.[a-z0-9]{0,8}" + row.folder', '"^\\\\." + row.folder'],
        ["bin/lib/account-folders.js", "no-descent", "for (const parent of [...new Set([home, config, data])])",
            'for (const parent of [...new Set([home, config, data, path.join(home, "projects")])])']
    ]) {
        await mutant(relative, name, needle, replacement, sharedRule);
        controls++;
    }
    const linkedRoot = folder => assert.throws(() => new (judgeIn(folder))(directory,
        { ...env, CLAUDE_CONFIG_DIR: path.join(env.HOME, ".claude-link") }).discover(), /directory=link/);
    linkedRoot(plugin);
    await mutant("bin/lib/anchored.js", "no-follow", 'if (stat.isSymbolicLink()) return { kind: "link" };',
        'if (stat.isSymbolicLink()) return { kind: "absent" };', linkedRoot);
    controls++;

    // The service passes exactly the harnesses' root variables.
    const variables = folder => assert.deepEqual({ ...require(path.join(folder, "backend/Core.js")).accounts().accountVariables(name => "value-" + name) },
        { CLAUDE_CONFIG_DIR: "value-CLAUDE_CONFIG_DIR", CODEX_HOME: "value-CODEX_HOME", COPILOT_HOME: "value-COPILOT_HOME",
            PI_CODING_AGENT_DIR: "value-PI_CODING_AGENT_DIR" });
    variables(plugin);
    cases++;
    await mutant("shell/Commons/AccountDirectories.js", "account-variables",
        "result[HARNESSES[i].variable] = read(HARNESSES[i].variable);", "void read;", variables);
    controls++;

    // The roots entry: explicit roots, then hand-added ones, and never a
    // scanned candidate.
    const explicitClaude = path.join(env.HOME, "explicit-claude");
    const rootsOf = folder => {
        const { accountRoots } = require(path.join(folder, "backend/Accounts.js"));
        assert.deepEqual(accountRoots(directory, { ...env, CODEX_HOME: explicit, CLAUDE_CONFIG_DIR: explicitClaude }),
            [explicitClaude, explicit, hand]);
        assert.deepEqual(accountRoots(directory, env), [hand]);
    };
    rootsOf(plugin);
    cases++;
    for (const [name, needle, replacement] of [
        ["roots-explicit", 'if (env[row.variable]) result[row.id] = env[row.variable];', ''],
        ["roots-added", 'addedRows(path.join(stateDirectory, "accounts.json"))', '[]']
    ]) {
        await mutant("backend/Accounts.js", name, needle, replacement, rootsOf);
        controls++;
    }

    // A missing stand-in cannot reach a host executable.
    for (const [command, assertion] of [
        ["claude", judge => {
            assert.equal(judge.discover().find(row => row.provider === "claude").state.kind, "unavailable");
            assert.throws(() => discovery(judge), assert.AssertionError);
        }],
        ["ss", judge => {
            assert.equal(judge.discover().find(row => row.provider === "ollama").state.kind, "unavailable");
            assert.throws(() => discovery(judge), assert.AssertionError);
        }],
        ["busctl", judge => {
            assert.throws(() => judge.keyItems(), /busctl=missing/);
            assert.throws(() => assert.doesNotThrow(() => judge.keyItems()), assert.AssertionError);
        }]
    ]) {
        const file = path.join(process.env.JARVIS_TEST_ROOT, "standins", command);
        fs.renameSync(file, file + ".removed");
        try { assertion(new Accounts(directory, env)); }
        finally { fs.renameSync(file + ".removed", file); }
        cases++;
    }
    mode("ports", "junk");
    assert.throws(() => store.discover(), /ports=reply/);
    mode("ports", "present");

    function cli(folder, args) {
        return cp.spawnSync("node", [path.join(folder, "backend/accounts.js"), "--tree", tree, ...args], {
            env, encoding: "utf8", timeout: 15000 });
    }
    const goodCli = folder => {
        const result = cli(folder, ["list"]);
        assert.equal(result.status, 0, result.stdout + result.stderr);
        assert.ok(JSON.parse(result.stdout).some(item => item.source.directory === hand));
        safe(result.stdout + result.stderr);
    };
    goodCli(plugin);
    const normalizedError = folder => {
        const result = cli(folder, ["presence", privateValue]);
        assert.equal(result.status, 1);
        assert.equal(result.stderr, "jarvis-accounts: operation=failed\n");
        safe(result.stdout + result.stderr);
    };
    normalizedError(plugin);
    await mutant("backend/accounts.js", "safe-cli-error",
        'const reason = helperFailure(error.message) || "jarvis-accounts: operation=failed";',
        "const reason = error.message;", normalizedError);
    controls++;
    const automatic = cli(plugin, ["verify", chosen]);
    assert.equal(automatic.status, 1);
    await mutant("backend/accounts.js", "cli-discovery", "value = judge.discover();", "value = [];",
        folder => goodCli(folder));
    controls++;
    assert.equal(calls("secret-calls").length, 0);
    safe(fs.readFileSync(store.file, "utf8"));
    assert.deepEqual(keyPresence(() => ""), keyPresence(() => undefined));

    // The page's words: each outcome's tone and whether Accounts or Add key
    // is offered. A search, whole or partial, offers Accounts; every
    // failure key the helper can name, read from the helper's own table,
    // and every cause the reader names itself is a failed check that does
    // not. The words carry no diagnostic key.
    const plain = value => {
        const text = typeof value === "string" ? value : value.text;
        assert.equal(/=|jarvis-/.test(text) || text === "", false, "user words: " + text);
    };
    const failed = reason => ({ kind: "failed", reason });
    const pageWords = folder => {
        const Words = require(path.join(folder, "AccountStatus.js"));
        const { FAILURE_KEYS } = require(path.join(folder, "AccountProviders.js"));
        const reasons = Object.entries(FAILURE_KEYS).flatMap(([owner, fields]) => Object.entries(fields)
            .flatMap(([field, codes]) => codes.map(code => owner + ": " + field + "=" + code)));
        assert.ok(["jarvis-accounts: added=json", "jarvis-accounts: directory=link", "jarvis-keys: busctl=missing"]
            .every(reason => reasons.includes(reason)), "the helper's table holds its known failures");
        // A whole search adds no row of its own and counts nothing; a
        // partial one warns of what it missed and a failed one says what
        // Jarvis could not read, each as the list's last row.
        const searchCases = [
            [{ kind: "found", partial: "" }, null],
            [{ kind: "found", partial: "entry-limit" }, "warning"],
            [{ kind: "found", partial: "parent-unreadable" }, "warning"],
            [{ kind: "found", partial: "account-limit" }, "warning"],
            ...reasons.map(reason => [failed(reason), "danger"]),
            ...["process=start-failed", "process=crashed", "output=invalid", "diagnostic=oversize", "process=failed"]
                .map(reason => [failed("jarvis-accounts: " + reason), "danger"]),
            [failed(""), "danger"]
        ];
        const app = { id: "cli:a", label: "Claude Code, team@example.invalid", value: "present", state: "signed-in", source: "cli", plan: "pro" };
        for (const [outcome, tone] of searchCases) {
            const rows = Words.appRows([app], outcome);
            assert.deepEqual(rows.map(row => row.state.tone), tone === null ? ["ok"] : ["ok", tone], JSON.stringify(outcome));
            assert.equal(rows.some(row => /[0-9]+ (accounts|apps) found/.test(row.label)), false, "no row counts the search");
            plain(rows);
        }
        for (const value of ["present", "absent", "locked"]) assert.equal(Words.keyHint({ label: "fixture / test", value }), "", value);
        plain(Words.keyHint({ label: "fixture / test", value: "unavailable", hint: "jarvis-keys: busctl=failed" }));
        const hints = [];
        const presence = state => state === "locked" || state === "unavailable" ? state : "present";
        for (const state of ["signed-in", "found", "unchecked", "verifying", "verified", "locked", "unavailable"])
            for (const source of ["cli", "variable", "keyring", "local"])
                for (const mismatch of [false, true]) {
                    const hint = Words.accountHint({ state, source, value: presence(state), plan: "pro", email: "team@example.invalid", mismatch });
                    plain(hint);
                    assert.ok(hint.length <= 200);
                    hints.push([state, source, mismatch, hint]);
                }
        const hintOf = (state, source) => hints.find(row => row[0] === state && row[1] === source && !row[2])[3];
        assert.notEqual(hintOf("signed-in", "cli"), hintOf("found", "cli"), "signed in and found read apart");
        assert.notEqual(hintOf("found", "cli"), hintOf("unavailable", "cli"), "found and unavailable read apart");
        assert.notEqual(hintOf("unchecked", "cli"), hintOf("found", "cli"), "unchecked and found read apart");
        assert.equal(hintOf("signed-in", "cli").includes("team@example.invalid"), false, "the label names the email, so the hint does not");
        // A signed-out row's badge says it is signed out, so its hint is
        // empty unless the email disagrees with the folder name.
        const signedOut = mismatch => Words.accountHint({ state: "found", source: "cli", value: "signed-out", plan: "", email: "", mismatch });
        const update = Words.accountHint({ state: "found", source: "cli", value: "present", update: true });
        const reference = require("node:vm").createContext({});
        require("node:vm").runInContext(fs.readFileSync(path.join(tree, "shell", "Commons", "PageReference.js"), "utf8").replace(/^\.pragma.*$/m, ""), reference);
        const target = reference.parse(update);
        // Pi is an optional tool, so its own row on Settings offers the update.
        assert.deepEqual([target.page, target.tab], ["vgs.jarvis", "Settings/tool:pi"], "the account tool correction links the row that updates it");
        assert.ok(update.length <= 200 && update.endsWith("."));
        assert.equal(signedOut(false), "", "a signed-out row has no hint");
        plain(signedOut(true));
        for (const [state, source, value] of [["found", "cli", "present"], ["locked", "keyring", "locked"]])
            assert.notEqual(Words.accountHint({ state, source, value, plan: "", email: "", mismatch: true }),
                Words.accountHint({ state, source, value, plan: "", email: "", mismatch: false }), "a mismatch is named");
    };
    pageWords(plugin);
    for (const account of store.status().accounts) {
        const hint = require(path.join(plugin, "AccountStatus.js")).accountHint(account);
        if (account.value === "signed-out" && !account.mismatch) assert.equal(hint, "", account.label);
        else plain(hint);
    }
    cases++;
    await mutant("AccountStatus.js", "whole-search-adds-a-row", 'if (outcome.partial === "") return null;', "", pageWords);
    controls++;
    await mutant("AccountStatus.js", "signed-out-hint-repeats-badge", 'if (account.value === "signed-out") return mismatch;', "", pageWords);
    controls++;
    await mutant("AccountStatus.js", "partial-reads-complete", 'if (outcome.partial === "entry-limit") return row(', "if (false) return row(", pageWords);
    controls++;
    // Providers and keys: a stored key reads by its name alone, the
    // provider added only where another label shares that name and the name
    // does not hold the provider already, so no label names its provider
    // twice (Jarvis decision, VGS-2335). The status lists each stored key
    // with its last Check, which an explicit Check records.
    const keysFile = path.join(directory, "keys.json");
    const keysBefore = fs.existsSync(keysFile) ? fs.readFileSync(keysFile) : null;
    const own = (provider, account) => {
        const row = PROVIDERS.find(item => item.id === provider);
        return ownReference(provider, account, row.origin);
    };
    const namedKeys = [own("openai", "OpenAI"), own("openai", "Work"), own("anthropic", "Work"),
        own("openai", "Jarvis OpenAI"), own("anthropic", "Jarvis OpenAI"), own("elevenlabs", "ElevenLabs"), own("anthropic", "Personal"),
        // A remembered item that carries Jarvis's service beside an
        // attribute of its own is another app's: Remove only forgets it.
        { ...own("mistral", "Extra"), attributes: { ...own("mistral", "Extra").attributes, application: "other-tool" } }];
    const stored = async Judge => {
        mode("bus", "present");
        fs.writeFileSync(keysFile, JSON.stringify(namedKeys));
        fs.rmSync(path.join(directory, "key-checks.json"), { force: true });
        const judge = new Judge(directory, env);
        judge.discover();
        return judge;
    };
    const keyLabels = async Judge => {
        const judge = await stored(Judge);
        const status = judge.status();
        const byName = new Map(status.keys.map(key => [key.provider + "/" + key.name, key]));
        const label = (provider, name) => status.brains.find(choice => choice.value === byName.get(provider + "/" + name).id)?.label;
        assert.deepEqual([label("openai", "OpenAI"), label("openai", "Work"), label("anthropic", "Work"),
            label("openai", "Jarvis OpenAI"), label("anthropic", "Jarvis OpenAI"), label("anthropic", "Personal")],
            ["OpenAI", "Work (OpenAI)", "Work (Anthropic)", "Jarvis OpenAI", "Jarvis OpenAI (Anthropic)", "Personal"], "the AI model picker's key labels");
        for (const choice of [...status.brains, ...status.voiceAccounts])
            assert.equal(/^(.*) \((.*)\)$/.test(choice.label) && choice.label.replace(/ \([^)]*\)$/, "").includes(choice.label.match(/\(([^)]*)\)$/)[1]), false,
                "no label names its provider twice: " + choice.label);
        assert.equal(status.voiceAccounts.find(choice => choice.provider === "elevenlabs").label, "ElevenLabs", "a voice key reads by its name");
        assert.deepEqual(status.keys.map(key => [key.name, key.providerLabel, key.own, key.presence, key.checkable, key.check.kind]), [
            ["OpenAI", "OpenAI", true, "present", true, "none"], ["Work", "OpenAI", true, "present", true, "none"],
            ["Work", "Anthropic", true, "present", true, "none"], ["Jarvis OpenAI", "OpenAI", true, "present", true, "none"],
            ["Jarvis OpenAI", "Anthropic", true, "present", true, "none"], ["ElevenLabs", "ElevenLabs", true, "present", false, "none"],
            ["Personal", "Anthropic", true, "present", true, "none"], ["Extra", "Mistral", false, "present", true, "none"]],
            "the stored keys the list draws");
        assert.equal(status.keys.some(key => key.label.startsWith(key.providerLabel + ", ")), false, "no key label leads with its provider");
    };
    // A Check through a scripted port records its outcome on the key, a
    // replaced key forgets it, and no app's Check is recorded.
    const keyChecks = async Judge => {
        const judge = await stored(Judge);
        judge.now = () => 1795000000000;
        const id = judge.status().keys.find(key => key.provider === "openai" && key.name === "OpenAI").id;
        const work = judge.status().keys.find(key => key.provider === "openai" && key.name === "Work").id;
        assert.deepEqual(await judge.verify(id, "user", async () => ({ kind: "inference", text: "ok" })), { kind: "verified" });
        await judge.verify(work, "user", async () => { throw new Error("jarvis: net=refused"); });
        const checks = Object.fromEntries(judge.status().keys.map(key => [key.provider + "/" + key.name, key.check]));
        assert.deepEqual([checks["openai/OpenAI"], checks["openai/Work"], checks["anthropic/Work"]],
            [{ kind: "working", at: 1795000000000 }, { kind: "failed", reason: "network-refused", at: 1795000000000 }, { kind: "none" }], "each key's last Check");
        const again = new Judge(directory, env);
        again.discover();
        assert.deepEqual(again.status().keys.find(key => key.id === id).check, { kind: "working", at: 1795000000000 }, "a Check outlives its reader");
        // A key list that changed while the Check ran, as an Edit's save
        // changes it, takes no answer: the Check sent another key.
        const personal = judge.status().keys.find(key => key.provider === "anthropic" && key.name === "Personal").id;
        await judge.verify(personal, "user", async () => {
            judge.secrets.remember(own("groq", "Later"));
            return { kind: "inference", text: "ok" };
        });
        const after = new Judge(directory, env);
        after.discover();
        assert.deepEqual(after.status().keys.find(key => key.id === personal).check, { kind: "none" }, "a Check over a changed list records nothing");
    };
    await keyLabels(Accounts);
    await keyChecks(Accounts);
    cases += 2;
    await mutant("backend/Accounts.js", "key-reads-with-provider", '    if (item.source.kind === "keyring") return item.label.slice(0, 60);\n', "",
        folder => keyLabels(judgeIn(folder)));
    await mutant("backend/Accounts.js", "doubled-provider", "\n            || label.toLowerCase().includes(company.toLowerCase())) return label;", ") return label;",
        folder => keyLabels(judgeIn(folder)));
    await mutant("backend/Accounts.js", "unnamed-collision", 'if (item.source.kind !== "keyring" || names.filter(other => other === label).length < 2', 'if (item.source.kind !== "keyring"',
        folder => keyLabels(judgeIn(folder)));
    await mutant("backend/Accounts.js", "check-unrecorded", "        if (account.source.kind === \"keyring\" && this.secrets.revision() === revision)\n            this.secrets.recordCheck(", "        if (false)\n            this.secrets.recordCheck(",
        folder => keyChecks(judgeIn(folder)));
    await mutant("backend/Accounts.js", "check-over-changed-list", " && this.secrets.revision() === revision)", ")",
        folder => keyChecks(judgeIn(folder)));
    await mutant("backend/Accounts.js", "own-by-service", "own: this.secrets.isOwn(reference),", 'own: reference.attributes.service === "vgs-jarvis",',
        folder => keyLabels(judgeIn(folder)));
    controls += 6;
    if (keysBefore === null) fs.rmSync(keysFile, { force: true });
    else fs.writeFileSync(keysFile, keysBefore);
    fs.rmSync(path.join(directory, "key-checks.json"), { force: true });

    // The Providers and keys list's rows and their Used by features: one
    // table, each row's key, settings and running Check, and the row the
    // list draws for it (AccountStatus.keyRows).
    const keyList = folder => {
        const Words = require(path.join(folder, "AccountStatus.js"));
        const id = "keyring:openai";
        const key = over => ({ id, label: "OpenAI", name: "OpenAI", provider: "openai", providerLabel: "OpenAI", own: true,
            presence: "present", checkable: true, check: { kind: "none" }, ...over });
        const base = { brain: "", fallbacks: [], voiceAccount: "", voiceProvider: "realtime" };
        const noon = new Date(2026, 10, 23, 12).getTime();
        const table = [
            // name, key, settings, checking, [label, secondary, tone, status, actions]
            ["a key named for its provider, in use by the AI model", key(), { brain: id }, "",
                ["OpenAI", "Used by AI model", "info", "Not checked yet", ["edit", "check", "remove"]]],
            ["a key whose name does not say its provider", key({ label: "Work", name: "Work" }), {}, "",
                ["Work", "OpenAI · Not in use", "info", "Not checked yet", ["edit", "check", "remove"]]],
            ["the AI model, its one backup and the voice", key(), { brain: id, fallbacks: [{ brain: id, model: "" }], voiceAccount: id }, "",
                ["OpenAI", "Used by AI model, Backup model and Voice", "info", "Not checked yet", ["edit", "check", "remove"]]],
            ["the second of two backups", key(), { fallbacks: [{ brain: "other", model: "" }, { brain: id, model: "" }] }, "",
                ["OpenAI", "Used by Backup model 2", "info", "Not checked yet", ["edit", "check", "remove"]]],
            ["a voice key while the voice is Local", key(), { voiceAccount: id, voiceProvider: "local" }, "",
                ["OpenAI", "Not in use", "info", "Not checked yet", ["edit", "check", "remove"]]],
            ["a key a Check answered", key({ check: { kind: "working", at: noon } }), {}, "",
                ["OpenAI", "Not in use", "ok", "Working (checked 23 Nov 2026)", ["edit", "check", "remove"]]],
            ["a key the provider refused", key({ check: { kind: "failed", reason: "http-401", at: noon } }), {}, "",
                ["OpenAI", "Not in use", "danger", "Check failed: the provider refused the key", ["edit", "check", "remove"]]],
            // http-404 is also what a Check saved before the family existed.
            ...["http-404", "model-unavailable"].map(reason => ["a key whose test model is gone: " + reason, key({ check: { kind: "failed", reason, at: noon } }), {}, "",
                ["OpenAI", "Not in use", "danger", "Check failed: the test model is not available", ["edit", "check", "remove"]]]),
            ["a key whose provider gave no model list", key({ check: { kind: "failed", reason: "list-http-404", at: noon } }), {}, "",
                ["OpenAI", "Not in use", "danger", "Check failed: the provider did not list its models", ["edit", "check", "remove"]]],
            ["a key the Check could not reach", key({ check: { kind: "failed", reason: "network-timeout", at: noon } }), {}, "",
                ["OpenAI", "Not in use", "danger", "Check failed: Jarvis could not reach the provider", ["edit", "check", "remove"]]],
            ["a key whose Check runs", key(), {}, id,
                ["OpenAI", "Not in use", "info", "Checking", []]],
            ["a speech key no Check can answer", key({ id, label: "ElevenLabs", name: "ElevenLabs", provider: "elevenlabs", providerLabel: "ElevenLabs", checkable: false }),
                { voiceAccount: id, voiceProvider: "elevenlabs" }, "",
                ["ElevenLabs", "Used by Voice", "info", "Check unavailable for this provider", ["edit", "remove"]]],
            ["a key another app stored", key({ own: false }), {}, "",
                ["OpenAI", "Not in use", "info", "Not checked yet", ["check", "forget"]]],
            ["a key in a locked keyring", key({ presence: "locked" }), {}, "",
                ["OpenAI", "Not in use", "warning", "Keyring locked", ["edit", "remove"]]],
            ["a key the keyring lost", key({ presence: "absent" }), {}, "",
                ["OpenAI", "Not in use", "danger", "Not in your keyring any more", ["edit", "remove"]]],
            ["a Check record Jarvis cannot read", key({ check: { kind: "unreadable" } }), {}, "",
                ["OpenAI", "Not in use", "warning", "Could not read the last check", ["edit", "check", "remove"]]]
        ];
        for (const [name, row, settings, checking, expected] of table) {
            const merged = { ...base, ...settings };
            const [drawn] = Words.keyRows([row], checking, merged, cloudVoice(merged.voiceProvider));
            assert.deepEqual([drawn.label, drawn.secondary, drawn.state.tone, drawn.state.text, drawn.actions], expected, name);
            // Each question the row asks says what it stops, and only an
            // action that asks carries one.
            assert.deepEqual(Object.keys(drawn.confirm).sort(), drawn.actions.filter(action => action !== "edit").sort(), name + ": questions");
            if (drawn.confirm.check !== undefined) assert.ok(drawn.confirm.check.includes(row.providerLabel), name + ": the Check names its provider");
            const uses = Words.usedBy(row.id, merged, cloudVoice(merged.voiceProvider));
            for (const action of ["remove", "forget"]) if (drawn.confirm[action] !== undefined)
                assert.equal(uses.every(feature => drawn.confirm[action].includes(feature)), true, name + ": the removal names what it stops");
            assert.equal(drawn.choice, row.own ? row.provider : undefined, name + ": Edit keeps the provider of a key Jarvis stored");
            assert.ok(drawn.state.text.length <= 60, name + ": the status fits a row");
        }
        assert.deepEqual(Words.keyRows([], "", base, null), [], "no key draws no row");
    };
    keyList(plugin);
    cases++;
    for (const [name, needle, replacement] of [
        ["used-by-voice-under-local", "if (voice !== null && settings.voiceAccount === id)", "if (settings.voiceAccount === id)"],
        ["used-by-backups", 'features.push(backups.length === 1 ? "Backup model" : "Backup model " + (index + 1));', "void index;"],
        ["used-by-model", 'if (settings.brain === id) features.push("AI model");', ""],
        ["provider-twice-in-row", '(named ? "" : company + " · ")', '(company + " · ")'],
        ["check-while-checking", "var idle = checking !== key.id;", "var idle = true;"],
        ["edit-while-checking", 'var actions = key.own && idle ? ["edit"] : [];', 'var actions = key.own ? ["edit"] : [];'],
        ["stored-status", 'default: return { tone: "info", text: "Not checked yet" };', 'default: return { tone: "ok", text: "Stored" };'],
        ["unchecked-unreadable", 'case "unreadable": return { tone: "warning", text: "Could not read the last check" };', ""],
        ["speech-key-checked", 'if (!key.checkable) return { tone: "info", text: "Check unavailable for this provider" };', ""]
    ]) {
        await mutant("AccountStatus.js", "key-list-" + name, needle, replacement, keyList);
        controls++;
    }
    console.log("test-jarvis-accounts: ok cases=" + cases + " controls=" + controls);
});
