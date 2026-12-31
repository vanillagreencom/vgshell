#!/usr/bin/env node
// Source: the Jarvis plan attached to VGS-623, § 5. Voice-agent skill
// Synthetic fixtures authored 2026-09-30. No provider wire or recording.
"use strict";
const { assert, fs, path, backend, world, control } = require("./fixtures/jarvis-voice/assertions.js");
const Guidance = require(path.join(backend, "Guidance.js"));
const fixtures = require("./fixtures/jarvis-voice/guidance.json");
function composed(logic, row, root = backend) {
    const value = logic.compose(row.engine, row.class, row.language, null, null, {});
    assert.deepEqual(value.layers, row.layers);
    assert.equal(value.instructions, row.layers.map(name =>
        fs.readFileSync(path.join(root, "skills/voice", name), "utf8").trim()).join("\n\n"));
    assert.equal(value.afterToolResult, row.repeat ? ["core.md", "class/local.md"].map(name =>
        fs.readFileSync(path.join(root, "skills/voice", name), "utf8").trim()).join("\n\n") : null);
}
assert.equal(fixtures.length, 7, "class/language coverage floor");
assert.deepEqual([...new Set(fixtures.map(row => row.class))].sort(), ["duplex", "local", "text"]);
for (const row of fixtures) composed(Guidance, row);
assert.equal(Guidance.compose("chained", "text", "").instructions, Guidance.compose("chained", "text", "en").instructions);
const invalid = [
    ["other", "text", "en", "engine"], ["chained", "other", "en", "class"],
    ["chained", "duplex", "en", "consumer"], ["chained", "text", "../en", "speech=language"]
];
for (const [engine, brain, language, cause] of invalid)
    assert.throws(() => Guidance.compose(engine, brain, language),
        { message: cause.startsWith("speech") ? "jarvis: " + cause : "jarvis: guidance=" + cause });

// The Jarvis page's estimate: the ratio Guidance records, 4,018 bytes
// counted 1,023 o200k_base tokens, rounded to ten.
function tokenEstimate(logic) {
    assert.deepEqual([0, 4018, 40180, 200].map(logic.tokens), [0, 1020, 10230, 50]);
}
tokenEstimate(Guidance);
let controls = 0;
// The words a brain reads, the one consumer of these files: every brain is
// told to state one step before a tool call and to speak only its result, and
// no layer asks it to narrate.
function quietTools(logic) {
    for (const row of fixtures.filter(row => row.class !== "duplex")) {
        const text = logic.compose(row.engine, row.class, row.language).instructions;
        assert.deepEqual(["Before a tool call, write only one short `<step>` element", "except the `<step>` element", "speak only its result"].map(words => text.includes(words)), [true, true, true],
            row.engine + " " + row.class + ": states a step before a tool call, the result after it");
        assert.equal(/narrat/i.test(text), false, row.engine + " " + row.class + ": no narration");
    }
}
quietTools(Guidance);
// The owner directives in VGS-2446 are the contract for the instructions
// delivered to each brain, even without a home persona. This checks the
// product's instruction text, not compliance by a real model.
const brainConsumers = [
    ["chained", "text"], ["chained", "local"], ["duplex", "text"], ["duplex", "local"]
];
function identity(logic) {
    for (const [engine, brain] of brainConsumers) {
        const text = logic.compose(engine, brain, "en", null).instructions;
        const who = "You are Jarvis, one assistant everywhere.";
        assert.equal(text.split(who).length - 1, 1, engine + " " + brain + ": one identity");
        assert.equal(/\bJarvis\b/i.test(text.replace(who, "")), false, "no other party named Jarvis");
        for (const words of [
            "Speak in the first person.", 'Call the long-running session "my main brain".',
            'call yourself "the voice brain"', "never describe the session as another assistant",
            'you already say "Let me check my main brain for that.": do not say the hand-off again'
        ]) assert.ok(text.includes(words), engine + " " + brain + ": " + words);
    }
}
function replyEnding(logic) {
    for (const [engine, brain] of brainConsumers) {
        const text = logic.compose(engine, brain, "en", null).instructions;
        for (const words of [
            "End a reply where its answer ends.", "Give no greeting or sign-off.",
            "Add no closing offer and no question about more help.",
            "Keep a question the user must answer to go on."
        ]) assert.equal(text.split(words).length - 1, 1, engine + " " + brain + ": " + words);
        assert.equal(/(?:^|[.!?]\s+)(?:(?:offer|ask)[^.]*more help|(?:close|end)[^.]*with a question)/im.test(text), false,
            engine + " " + brain + ": no generic help offer or closing question");
        assert.ok(text.includes("Only when you actually cut an answer short, give a spoken summary and offer to show the rest as one plain statement after the answer, never a question."),
            "only an actually cut answer offers its unheard rest, as a statement");
        if (engine === "chained") {
            assert.ok(text.includes("Only when you actually withhold exact identifiers, offer to show exact identifiers as one plain statement after the answer, never a question, instead of reading symbols or paths."),
                "only actually withheld identifiers get a statement offering to show them");
            assert.ok(text.includes("On silence, ask only whether the user is still there, once, then close."),
                "silence asks only about presence");
        }
    }
}
identity(Guidance);
replyEnding(Guidance);
world("jg-spoken", root => {
    const oldFleet = "Hand a request for the user's agent fleet to the mailbox of the user's Jarvis session, the session that runs it, through the offered fleet request tool, in the user's own words, one request a turn. When the request is in the mailbox, Jarvis already says that it is asking the session: do not say the hand-off again. The row id stays in the result; give it whole, every digit of it, only when the user asks for it. When the request failed or is unknown, say so from the result. The session acts on the request when it next reads its mail: do not say that it has the request or has started. Jarvis Voice delivers the session's answer when it arrives on Jarvis main. Where the forward tool is offered instead, hand the request to Jarvis main through it in the user's own words; Jarvis already says that it is forwarding, so do not say it again. State only the delivery the tool result confirms; never direct the user to Slack for the answer.";
    const oldSpeech = "# Speech\n\nSpeak one or two short sentences a turn. Give a spoken summary and offer to show the rest. Read no list, table, code, markdown, URL, path or symbol aloud.\n\nSay numbers, units, dates and times as a person says them in the selected language. Do not spell a web address or a file path. Name the site or the file's purpose instead.\n";
    for (const [name, edits, check] of [
        ["old-fleet-identity", [["actions.md", /^Hand a request[^\n]+$/m, oldFleet]], identity],
        ["old-duplex-ending", [["speech.md", /^[\s\S]+$/, oldSpeech],
            ["actions.md", /^Hand a request[^\n]+$/m, oldFleet]],
            logic => {
                for (const brain of ["text", "local"])
                    assert.ok(logic.compose("duplex", brain, "en", null).instructions.includes("End a reply where its answer ends."),
                        "duplex delegation must receive the closing rule without turns.md");
            }],
        ["unconditional-rest-offer", [["speech.md", /Only when you actually cut an answer short, /, ""]], replyEnding],
        ["generic-help-offer", [["speech.md", /Read no list/, "Offer more help. Read no list"]], replyEnding],
        ["closing-question", [["speech.md", /Read no list/, "End with a question. Read no list"]], replyEnding],
    ]) {
        const copy = path.join(root, name);
        fs.cpSync(backend, copy, { recursive: true });
        for (const [layer, needle, replacement] of edits) {
            const file = path.join(copy, "skills/voice", layer);
            const source = fs.readFileSync(file, "utf8");
            assert.equal([...source.matchAll(new RegExp(needle.source, needle.flags + "g"))].length, 1, name + " mutation match");
            const changed = source.replace(needle, replacement);
            assert.notEqual(changed, source, name + " changes the disposable layer");
            fs.writeFileSync(file, changed);
        }
        assert.throws(() => check(require(path.join(copy, "Guidance.js"))), assert.AssertionError, name + " must turn red");
        console.log("control=" + name + " detected");
        controls++;
    }
});
world("jg", root => {
    const config = path.join(root, "config");
    fs.mkdirSync(config);
    const file = path.join(config, "user-dirs.dirs");
    const home = path.join(root, "account");
    const env = { HOME: home, XDG_CONFIG_HOME: config };
    fs.mkdirSync(path.join(home, "Documents"), { recursive: true });
    fs.mkdirSync(path.join(home, "Downloads"));
    fs.writeFileSync(path.join(home, "Pictures"), "a file");
    for (const [engine, brain] of brainConsumers) {
        const value = Guidance.compose(engine, brain, "en", null, null, env);
        const facts = JSON.parse(value.instructions.split("\n").at(-1));
        assert.deepEqual(facts, { HOME: home, XDG_DOCUMENTS_DIR: home + "/Documents", XDG_DOWNLOAD_DIR: home + "/Downloads" });
    }
    const folders = logic => {
        for (const [engine, brain] of brainConsumers) {
            const value = logic.compose(engine, brain, "en", null, null, env);
            assert.equal(value.layers.at(-1), "user/folders");
            const facts = JSON.parse(value.instructions.split("\n").at(-1));
            assert.deepEqual(facts, { HOME: home, XDG_DOCUMENTS_DIR: home + "/My Documents", XDG_DOWNLOAD_DIR: "/data/downloads" });
            assert.ok(value.instructions.includes("files.mkdir"));
            assert.ok(value.instructions.includes("Decide if the action is available before looking up any path."));
            assert.ok(value.instructions.includes("Do not try the shell as a substitute"));
        }
        const voice = logic.compose("duplex", "duplex", "en", null, null, env);
        assert.equal(voice.layers.includes("user/folders"), false);
    };
    fs.writeFileSync(file, 'XDG_DOCUMENTS_DIR="$HOME/My Documents"\nXDG_DOWNLOAD_DIR="/data/downloads"\nXDG_MUSIC_DIR="$OTHER/dir"\n');
    folders(Guidance);
    control(root, "user-folder-prefix", "Guidance.js", "const base = prefix === undefined", "const base = true", folders);
    controls++;
    fs.writeFileSync(file, "x".repeat(8193));
    const fallback = Guidance.compose("chained", "text", "en", null, null, { HOME: home, XDG_CONFIG_HOME: config });
    assert.deepEqual(JSON.parse(fallback.instructions.split("\n").at(-1)), { HOME: home, XDG_DOCUMENTS_DIR: home + "/Documents", XDG_DOWNLOAD_DIR: home + "/Downloads" });
});
world("jg", root => {
    for (const [name, layer, needle, replacement] of [
        ["tool-step", "core.md", "Before a tool call, write only one short `<step>` element", "Before a tool call, write prose"],
        ["tool-step-markup", "core.md", "except the `<step>` element", "with any markup"],
        ["tool-result", "core.md", "speak only its result", "say what you did"],
        ["tool-narration", "turns.md", "Ask before a long action.", "Ask before a long action. Narrate progress."]
    ]) {
        const copy = path.join(root, name);
        fs.cpSync(backend, copy, { recursive: true });
        const file = path.join(copy, "skills/voice", layer);
        const source = fs.readFileSync(file, "utf8");
        assert.equal(source.split(needle).length - 1, 1, name + " mutation match");
        fs.writeFileSync(file, source.replace(needle, replacement));
        assert.throws(() => quietTools(require(path.join(copy, "Guidance.js"))), assert.AssertionError, name + " must turn red");
        controls++;
    }
});
world("jg", root => {
    const rows = [
        ["voice-layers", '? ["class/duplex.md"]', '? ["core.md", "class/duplex.md"]', logic => composed(logic, fixtures[0])],
        ["delegation-layers", '["core.md", "speech.md", "actions.md"]',
            '["core.md", "speech.md", "turns.md"]', logic => composed(logic, fixtures[1])],
        ["frontier-language", 'names.push("lang/" + code + ".md");', 'names.push("lang/en.md");',
            logic => composed(logic, fixtures[4])],
        ["local-layer", 'if (brainClass === "local") names.push("class/local.md");',
            'if (false) names.push("class/local.md");', logic => composed(logic, fixtures[5])],
        ["tool-repeat", 'engine === "chained" && brainClass === "local" ? content[0] + "\\n\\n" + content[4] : null',
            'engine === "chained" && brainClass === "local" ? null : null', logic => composed(logic, fixtures[5])],
        ["engine", 'engine !== "chained" && engine !== "duplex"', 'false',
            logic => assert.throws(() => logic.compose("other", "text", "en"), { message: "jarvis: guidance=engine" })],
        ["class", '!["duplex", "text", "local"].includes(brainClass)', 'false',
            logic => assert.throws(() => logic.compose("chained", "other", "en"), { message: "jarvis: guidance=class" })],
        ["consumer", 'engine === "chained" && brainClass === "duplex"', 'false',
            logic => assert.throws(() => logic.compose("chained", "duplex", "en"), { message: "jarvis: guidance=consumer" })],
        ["token-ratio", "const MEASURED_TOKENS = 1023;", "const MEASURED_TOKENS = 1000;", tokenEstimate]
    ];
    for (const [name, needle, replacement, check] of rows) {
        control(root, name, "Guidance.js", needle, replacement, check); controls++;
    }
    for (const [name, content, cause] of [
        ["missing", null, "ENOENT"], ["empty", "", "layer-empty"],
        ["oversize", "x".repeat(8193), "layer-too-large"], ["utf8", Buffer.from([255]), "ERR_ENCODING_INVALID_ENCODED_DATA"]
    ]) {
        const copy = path.join(root, name);
        fs.cpSync(backend, copy, { recursive: true });
        const file = path.join(copy, "skills/voice/core.md");
        if (content === null) fs.unlinkSync(file); else fs.writeFileSync(file, content);
        assert.throws(() => require(path.join(copy, "Guidance.js")).compose("chained", "text", "en"),
            { message: "jarvis: guidance=layer file=core.md cause=" + cause });
    }
    control(root, "layer-bound", "Guidance.js", 'if (size > MAX_LAYER_BYTES)', 'if (false)', logic => {
        const copy = path.join(root, "layer-bound/skills/voice/core.md");
        fs.writeFileSync(copy, "x".repeat(8193));
        assert.throws(() => logic.compose("duplex", "text", "en"), /layer-too-large/);
    }); controls++;
    // A start text over its whole budget composes whole and names that
    // budget: every selected shipped layer at its own bound, no home.
    const startOver = (logic, copy) => {
        for (const file of fixtures[5].layers) fs.writeFileSync(path.join(copy, "skills/voice", file), "x".repeat(8192));
        let value;
        assert.doesNotThrow(() => { value = logic.compose("chained", "local", "en", null, null, {}); }, "a start text over its budget composes");
        assert.equal(value.instructions, fixtures[5].layers.map(() => "x".repeat(8192)).join("\n\n"), "and is whole");
        assert.deepEqual(value.overBudget, ["guidance=start-over-budget"]);
    };
    {
        const large = path.join(root, "large");
        fs.cpSync(backend, large, { recursive: true });
        startOver(require(path.join(large, "Guidance.js")), large);
    }
    for (const [name, needle, replacement] of [
        ["start-budget", "start > START_BUDGET", "false"],
        ["start-refuses", "    const overBudget = start > START_BUDGET",
            '    if (start > START_BUDGET) throw new Error("jarvis: guidance=compose-too-large");\n    const overBudget = start > START_BUDGET']
    ]) {
        control(root, name, "Guidance.js", needle, replacement, logic => startOver(logic, path.join(root, name))); controls++;
    }
    for (const [name, needle, replacement, content, cause] of [
        ["empty-bound", 'if (text === "")', 'if (false)', "", "layer-empty"],
        ["utf8-bound", '{ fatal: true }).decode(buffer).trim()', '{ fatal: false }).decode(buffer).trim()', Buffer.from([255]), "ERR_ENCODING_INVALID_ENCODED_DATA"]
    ]) {
        control(root, name, "Guidance.js", needle, replacement, logic => {
            fs.writeFileSync(path.join(root, name, "skills/voice/core.md"), content);
            assert.throws(() => logic.compose("chained", "text", "en"),
                { message: "jarvis: guidance=layer file=core.md cause=" + cause });
        }); controls++;
    }
    // The user's home folder: a brain gets the base package's persona and
    // then its AGENTS.md after the shipped layers, the index of its skills and
    // memory/MEMORY.md, the index of its memory notes; the voice model gets
    // none. A text over its budget composes whole, and overBudget names it; a
    // skill set over Home's entry bound refuses. The folder is made by
    // hand, as a user's is, with the package where kendex renders it.
    const tree = path.resolve(backend, "../../../..");
    const home = (name, agents, skills = {}, persona = "# Persona\nPERSONA-MARKER\n", memory = "") => {
        const folder = path.join(root, "home-" + name);
        for (const set of [".agents/skills/jarvis", "skills"]) fs.mkdirSync(path.join(folder, set), { recursive: true });
        fs.mkdirSync(path.join(folder, "memory"));
        fs.writeFileSync(path.join(folder, "memory/MEMORY.md"), memory);
        fs.writeFileSync(path.join(folder, "AGENTS.md"), agents);
        fs.writeFileSync(path.join(folder, ".agents/skills/jarvis/SKILL.md"), "# Jarvis package\n");
        fs.writeFileSync(path.join(folder, ".agents/skills/jarvis/persona.md"), persona);
        for (const [file, text] of Object.entries(skills)) {
            fs.mkdirSync(path.dirname(path.join(folder, "skills", file)), { recursive: true });
            fs.writeFileSync(path.join(folder, "skills", file), text);
        }
        return folder;
    };
    // Its persona holds a character of two bytes, so a size in characters
    // differs from one in bytes.
    const full = home("full", "\nHOME-MARKER persona\n", { "alpha/SKILL.md": "---\njarvis-voice: true\n---\n# Alpha skill\nALPHA-BODY\n" },
        "# Persona\nPERSONA-MARKER caf\u00e9\n", "\n- [Team](facts/team.md): MEMORY-MARKER\n");
    // The package requires one skill, whose SKILL.md joins the index (D126).
    fs.writeFileSync(path.join(full, ".agents/skills/jarvis/SKILL.md"), "---\ndescription: Jarvis package\ndependencies:\n  required: [communication]\n---\n# Jarvis\n");
    fs.mkdirSync(path.join(full, ".agents/skills/communication"));
    fs.writeFileSync(path.join(full, ".agents/skills/communication/SKILL.md"), "# Communication\nCOMM-BODY\n");
    // A persona left where VGS copied the package before kendex's layout is
    // no persona of the home: the one the brain gets is the render's.
    fs.mkdirSync(path.join(full, "skills/base/jarvis"), { recursive: true });
    fs.writeFileSync(path.join(full, "skills/base/jarvis/persona.md"), "# Old persona\nOLD-PERSONA\n");
    const bare = home("bare", "  \n", {}, "\n", " \n");
    const memoryEdge = home("memory-edge", "", {}, "\n", "m".repeat(4096));
    const memoryOver = home("memory-over", "", {}, "\n", "m".repeat(4097));
    const personaEdge = home("persona-edge", "", {}, "p".repeat(3072));
    const personaOver = home("persona-over", "", {}, "p".repeat(3073));
    const edge = home("edge", "x".repeat(8192));
    const oversize = home("oversize", "x".repeat(8193));
    const crowded = home("crowded", "persona", Object.fromEntries(Array.from({ length: 60 }, (_, index) => ["s" + index + "/SKILL.md", "---\njarvis-voice: true\n---\n" + "y".repeat(200) + "\n"])));
    const startHome = home("start", "s".repeat(32768));
    const many = home("many", "persona", Object.fromEntries(Array.from({ length: 257 }, (_, index) => ["s" + index + "/SKILL.md", "z\n"])));
    const linked = home("linked", "");
    fs.rmSync(path.join(linked, "AGENTS.md"));
    fs.symlinkSync(path.join(full, "AGENTS.md"), path.join(linked, "AGENTS.md"));
    // A voiced own skill whose front matter names its voice rules reference
    // (FLT-1708's mark), beside another reference that keeps its index line.
    const owner = (mark, rules = "RULES-MARKER\n") => Object.assign({
        "owner/SKILL.md": "---\njarvis-voice: true\njarvis-voice-rules: " + mark + "\n---\n# Owner rules\n",
        "owner/references/other.md": "# Other\n"
    }, rules === null ? {} : { "owner/references/spoken.md": rules });
    const marked = home("marked", "\nHOME-MARKER persona\n", owner("spoken"), undefined, "- [Team](facts/team.md): MEMORY-MARKER\n");
    const rulesEdge = home("rules-edge", "", owner("spoken", "r".repeat(4096)));
    const rulesOver = home("rules-over", "", owner("spoken", "r".repeat(4097)));
    const rulesTwice = home("rules-twice", "", { ...owner("spoken"), "second/SKILL.md": "---\njarvis-voice: true\njarvis-voice-rules: spoken\n---\n# Second\n" });
    const rulesUp = home("rules-up", "", owner("../spoken"));
    const rulesWorkflow = home("rules-workflow", "", { ...owner("workflows/spoken"), "owner/workflows/spoken.md": "RULES-MARKER\n" });
    const rulesMissing = home("rules-missing", "", owner("spoken", null));
    const rulesLinked = home("rules-linked", "", owner("spoken", null));
    fs.symlinkSync(path.join(marked, "skills/owner/references/spoken.md"), path.join(rulesLinked, "skills/owner/references/spoken.md"));
    // The state layer is last and holds no blank line: split it off the
    // text before it, and require the folder's own state/ path in it.
    const stateLast = (instructions, folder, what) => {
        const cut = instructions.lastIndexOf("\n\n");
        assert.equal(instructions.slice(cut + 2).includes(path.join(folder, "state") + "."), true, what + ": the last layer names <folder>/state");
        return instructions.slice(0, cut);
    };
    // The size the Jarvis page shows: each home layer's bytes in order,
    // and the whole start text's, which the shipped files, those layers and
    // the blank line between each two add up to.
    const sized = (value, row, copy, homeLayers, what) => {
        assert.deepEqual(value.size.home.map(entry => entry.layer), homeLayers, what + ": a size for each home layer, in order");
        assert.equal(value.size.start, Buffer.byteLength(value.instructions), what + ": the whole start text's bytes");
        const counted = [...row.layers.map(name => Buffer.byteLength(fs.readFileSync(path.join(copy, "skills/voice", name), "utf8").trim())),
            ...value.size.home.map(entry => entry.bytes)];
        if (row.class !== "duplex") {
            const folders = value.instructions.split("\n\n").find(layer => layer.includes('{"HOME":'));
            assert.equal(JSON.parse(folders.split("\n").at(-1)).HOME, process.env.HOME);
            counted.push(Buffer.byteLength(folders));
        }
        assert.equal(counted.reduce((sum, bytes) => sum + bytes, 0) + 2 * (counted.length - 1), value.size.start,
            what + ": the layers and the blank lines between them are the whole start text");
    };
    function homeText(logic, copy = backend) {
        require(path.join(copy, "Core.js")).use(tree);
        for (const row of fixtures) {
            const plain = logic.compose(row.engine, row.class, row.language);
            sized(plain, row, copy, [], row.engine + " " + row.class + " with no home");
            if (row.class === "duplex") {
                assert.throws(() => logic.compose(row.engine, row.class, row.language, full), { message: "jarvis: guidance=consumer" },
                    "the voice that reads the brain's words aloud takes no home text");
                continue;
            }
            const value = logic.compose(row.engine, row.class, row.language, full);
            assert.equal(value.instructions.startsWith(plain.instructions + "\n\n"), true, "the shipped layers lead, unchanged");
            const added = value.instructions.slice(plain.instructions.length);
            assert.equal(added.includes("HOME-MARKER persona"), true, row.class + ": the home's AGENTS.md");
            assert.equal(added.indexOf("PERSONA-MARKER") > -1 && added.indexOf("PERSONA-MARKER") < added.indexOf("HOME-MARKER"), true,
                row.class + ": the package's persona, before the user's AGENTS.md");
            assert.equal(added.includes("OLD-PERSONA"), false, row.class + ": no persona of an older copy");
            assert.deepEqual(["- base/communication: Communication", "- base/jarvis: Jarvis package", "- own/alpha: Alpha skill"].map(line => added.split("\n").includes(line)), [true, true, true],
                row.class + ": the skill index, name and first line, the skill the package requires among them");
            assert.equal(added.includes("COMM-BODY"), false, "a required skill's body is read on demand");
            // The persona layer names its file, so the route line the
            // package's init writes in AGENTS.md finds it loaded (KEN-4957).
            assert.equal(added.includes("\n\nThe text of .agents/skills/jarvis/persona.md, loaded for you:\n\n# Persona\nPERSONA-MARKER"), true,
                row.class + ": the persona layer names persona.md");
            assert.equal(added.split("PERSONA-MARKER").length - 1, 1, row.class + ": the persona loads once");
            assert.equal(added.includes("ALPHA-BODY"), false, "a skill body is read on demand, never composed");
            assert.equal(stateLast(added, full, row.class).endsWith("\n\n- [Team](facts/team.md): MEMORY-MARKER"), true, row.class + ": the memory index, each line whole");
            assert.deepEqual(value.layers, [...row.layers, "user/folders", "home/persona", "home/AGENTS.md", "home/skills", "home/MEMORY.md", "home/state"]);
            sized(value, row, copy, ["home/persona", "home/AGENTS.md", "home/skills", "home/MEMORY.md", "home/state"], row.class + " full home");
            assert.equal(value.size.home[0].bytes, Buffer.byteLength("The text of .agents/skills/jarvis/persona.md, loaded for you:\n\n# Persona\nPERSONA-MARKER caf\u00e9"),
                "the persona layer's size in bytes");
            assert.deepEqual(value.overBudget, [], row.class + ": a home within its budgets names none");
            assert.equal(value.afterToolResult, plain.afterToolResult, "the home text is not repeated after a tool result");
            assert.equal(plain.withHome(full).instructions, value.instructions, "a composed guidance reads the home again");
            // The home's reply choices, as the daemon read them through the
            // package (Replies.js), reach every brain as one last layer that
            // names both values and routes to communication's Reader modes,
            // which the persona's required guidance holds and help reads:
            // VGS sends no copy of that rule. No choices, or no home, adds
            // none, and the Conversation start text size names no such layer.
            for (const [technical, style] of [["off", "concise"], ["on", "fun"], ["off", "friendly"], ["on", "concise"]]) {
                const what = row.class + " " + technical + "/" + style;
                const replied = logic.compose(row.engine, row.class, row.language, full, { technical, style });
                assert.deepEqual(replied.layers, [...value.layers, "home/replies"], what + ": the reply choices are the last layer");
                assert.equal(replied.instructions.startsWith(value.instructions + "\n\n"), true, what + ": the home's layers lead, unchanged");
                const layer = replied.instructions.slice(value.instructions.length + 2);
                assert.deepEqual(["Technical " + technical, "Style " + style, "base/communication/messages"].map(words => layer.includes(words)), [true, true, true],
                    what + ": the layer names both choices and the rule's help topic");
                assert.equal(layer.includes("CEO"), false, what + ": the layer holds no copy of the Reader modes");
                assert.deepEqual(replied.size.home, value.size.home, what + ": the home sizes name no reply layer");
                assert.equal(replied.size.start, Buffer.byteLength(replied.instructions), what + ": the start text counts the layer");
                assert.equal(plain.withHome(full, { technical, style }).instructions, replied.instructions, what + ": a composed guidance takes the choices again");
                assert.equal(logic.compose(row.engine, row.class, row.language, null, { technical, style }).instructions, plain.instructions,
                    what + ": no home, no choices");
            }
            assert.equal(logic.compose(row.engine, row.class, row.language, full, null).instructions, value.instructions, "no reading yet adds no layer");
            assert.throws(() => logic.compose(row.engine, row.class, row.language, full, { technical: 1, style: "fun" }), { message: "jarvis: guidance=replies" });
            const empty = logic.compose(row.engine, row.class, row.language, bare);
            // Every home holds the package, whose SKILL.md is a skill of its own.
            const bareAdded = stateLast(empty.instructions, bare, row.class + " empty home");
            assert.equal(bareAdded.startsWith(plain.instructions + "\n\n"), true, "an empty home keeps the shipped layers");
            assert.equal(bareAdded.slice(plain.instructions.length).split("\n").includes("- base/jarvis: Jarvis package"), true, "the package's skill");
            assert.deepEqual(empty.layers, [...row.layers, "user/folders", "home/skills", "home/state"], "an empty home adds only the package's skill and its state folder");
            sized(empty, row, copy, ["home/skills", "home/state"], row.class + " empty home");
            // The voice rules file loads whole after AGENTS.md and before the
            // skill index, which lists it no more.
            const ruled = logic.compose(row.engine, row.class, row.language, marked);
            const ruledLayers = ["home/persona", "home/AGENTS.md", "home/voice-rules", "home/skills", "home/MEMORY.md", "home/state"];
            assert.deepEqual(ruled.layers, [...row.layers, "user/folders", ...ruledLayers], row.class + ": the voice rules layer, in order");
            sized(ruled, row, copy, ruledLayers, row.class + " voice rules");
            const ruledLines = ruled.instructions.slice(plain.instructions.length).split("\n");
            assert.deepEqual(["HOME-MARKER persona", "RULES-MARKER", "- own/owner: Owner rules"].map(line => ruledLines.indexOf(line)).every((at, index, all) => at > -1 && (index === 0 || at > all[index - 1])),
                true, row.class + ": AGENTS.md, then the rules file, then the skill index");
            assert.deepEqual(["- own/owner/other: Other", "- own/owner/spoken: RULES-MARKER"].map(line => ruledLines.includes(line)), [true, false],
                row.class + ": the rules file takes no index line; another reference keeps its line");
            assert.deepEqual(ruled.overBudget, [], row.class + ": voice rules within their budget name none");
        }
        // A voice rules mark Home refuses, or a file it names that is absent
        // or a link, loads no rules, names its cause and still composes.
        for (const [name, folder, cause] of [
            ["two skills carry the mark", rulesTwice, "guidance=voice-rules-twice"],
            ["a name outside references/", rulesUp, "guidance=voice-rules-name"],
            ["a workflow's name", rulesWorkflow, "guidance=voice-rules-name"],
            ["a missing file", rulesMissing, "guidance=voice-rules-missing"],
            ["a link", rulesLinked, "guidance=voice-rules-link"]
        ]) {
            let value;
            assert.doesNotThrow(() => { value = logic.compose("chained", "local", "en", folder); }, name + ": composes");
            assert.deepEqual([value.layers.includes("home/voice-rules"), value.instructions.split("\n").includes("RULES-MARKER")], [false, false], name + ": loads no rules");
            assert.deepEqual(value.overBudget, [cause], name + ": names its cause");
        }
        // Each text at and over its budget: the layer is whole where the
        // blank lines around it hold it alone, or it ends the text before
        // the state layer.
        const skillLines = text => Array.from({ length: 60 }, (_, index) => "- own/s" + index + ": " + "y".repeat(160)).every(line => text.split("\n").includes(line));
        for (const [name, folder, whole, over] of [
            ["AGENTS.md at its budget", edge, text => text.includes("\n\n" + "x".repeat(8192) + "\n\n"), []],
            ["AGENTS.md over its budget", oversize, text => text.includes("\n\n" + "x".repeat(8193) + "\n\n"), ["guidance=agents-over-budget"]],
            ["persona at its budget", personaEdge, text => text.includes("\n\n" + "p".repeat(3072) + "\n\n"), []],
            ["persona over its budget", personaOver, text => text.includes("\n\n" + "p".repeat(3073) + "\n\n"), ["guidance=persona-over-budget"]],
            ["MEMORY.md at its budget", memoryEdge, text => text.endsWith("\n\n" + "m".repeat(4096)), []],
            ["MEMORY.md over its budget", memoryOver, text => text.endsWith("\n\n" + "m".repeat(4097)), ["guidance=memory-over-budget"]],
            ["voice rules at their budget", rulesEdge, text => text.includes("\n\n" + "r".repeat(4096) + "\n\n"), []],
            ["voice rules over their budget", rulesOver, text => text.includes("\n\n" + "r".repeat(4097) + "\n\n"), ["guidance=voice-rules-over-budget"]],
            ["a skill list over its budget", crowded, skillLines, ["guidance=skills-over-budget"]],
            ["a start text over its budget", startHome, text => text.includes("\n\n" + "s".repeat(32768) + "\n\n"), ["guidance=agents-over-budget", "guidance=start-over-budget"]]
        ]) {
            let value;
            assert.doesNotThrow(() => { value = logic.compose("chained", "local", "en", folder); }, name + ": composes");
            assert.equal(whole(stateLast(value.instructions, folder, name)), true, name + ": whole");
            assert.deepEqual(value.overBudget, over, name + ": the budgets it is over");
        }
        // A skill set's entry bound guards the folder scan and still refuses.
        assert.throws(() => logic.compose("chained", "local", "en", many), { message: "jarvis: guidance=home-skills-too-large" });
        assert.throws(() => logic.compose("chained", "text", "en", linked), { message: "jarvis: home=link" });
    }
    homeText(Guidance);
    for (const [name, needle, replacement] of [
        ["home-refuses", 'const agents = whole("AGENTS.md", AGENTS_BUDGET, "guidance=agents-over-budget");',
            'const agents = whole("AGENTS.md", AGENTS_BUDGET, "guidance=agents-over-budget");\n    if (Buffer.byteLength(agents) > AGENTS_BUDGET) throw new Error("jarvis: guidance=home-too-large");'],
        ["home-whole", 'const text = Home.read(home, entry, null).text;', 'const text = Home.read(home, entry, budget).text ?? "";'],
        ["over-named", "if (Buffer.byteLength(text) > budget) over.push(cause);", ""],
        ["home-layer", "        content.push(text);\n", ""],
        ["home-order", "        content.push(text);\n", "        content.unshift(text);\n"],
        ["home-empty", 'if (agents !== "")', "if (true)"],
        ["persona-layer", 'if (persona !== "") out.push(["home/persona", "The text of " + personaFile + ", loaded for you:\\n\\n" + persona]);', ""],
        ["persona-named", '"The text of " + personaFile + ", loaded for you:\\n\\n" + persona', "persona"],
        ["persona-empty", 'if (persona !== "")', "if (true)"],
        ["persona-render", 'Home.baseSet(home) + "/" + Home.PACKAGE', '"skills/base/" + Home.PACKAGE'],
        ["voice-home", 'if (home !== null && brainClass === "duplex") throw new Error("jarvis: guidance=consumer");', ""],
        ["memory-cap-high", "const MEMORY_BUDGET = 4096;", "const MEMORY_BUDGET = 4097;"],
        ["memory-cap-low", "const MEMORY_BUDGET = 4096;", "const MEMORY_BUDGET = 4095;"],
        ["memory-cut", 'bootstrap:\\n\\n" + memory]);', 'bootstrap:\\n\\n" + memory.slice(0, 4096)]);'],
        ["memory-empty", 'if (memory !== "")', "if (true)"],
        ["memory-file", 'whole("memory/MEMORY.md", MEMORY_BUDGET', 'whole("AGENTS.md", MEMORY_BUDGET'],
        ["skills-budget", 'if (Buffer.byteLength(index) > SKILLS_BUDGET) over.push("guidance=skills-over-budget");', ""],
        ["skills-complete", 'if (!listed.complete) throw new Error("jarvis: guidance=home-skills-too-large");', ""],
        ["skill-line", '(skill.line === "" ? "" : ": " + skill.line)', '""'],
        ["read-again", "withHome: (folder, choices = null) => compose(engine, brainClass, language, folder, choices, environment)", "withHome: () => compose(engine, brainClass, language)"],
        ["replies-read-again", "withHome: (folder, choices = null) => compose(engine, brainClass, language, folder, choices, environment)", "withHome: folder => compose(engine, brainClass, language, folder)"],
        ["replies-layer", "    if (home !== null && replies !== null) {", "    if (false) {"],
        ["replies-without-home", "    if (home !== null && replies !== null) {", "    if (replies !== null) {"],
        ["state-root", "path.join(home, Home.guard(home).open)", "home"],
        ["state-layer", 'out.push(["home/state", ', 'if (false) out.push(["home/state", '],
        ["size-layer", "        homeSize.push(", '        if (name !== "home/skills") homeSize.push('],
        ["size-bytes", "homeSize.push(Object.freeze({ layer: name, bytes: Buffer.byteLength(text) }));",
            "homeSize.push(Object.freeze({ layer: name, bytes: text.length }));"],
        ["size-start", "const start = Buffer.byteLength(instructions);", "const start = instructions.length;"]
    ]) {
        control(root, name, "Guidance.js", needle, replacement, logic => homeText(logic, path.join(root, name))); controls++;
    }
    for (const [name, file, needle, replacement] of [
        ["rules-layer", "Guidance.js", "        if (text !== \"\")\n            out.push([\"home/voice-rules\", ", "        if (false)\n            out.push([\"home/voice-rules\", "],
        ["rules-indexed", "Guidance.js", "listed.skills.filter(skill => rules.kind !== \"file\" || skill.file !== rules.file)", "listed.skills"],
        ["rules-refusal-holds", "Guidance.js", "            if (code === null) throw error;\n", "            throw error;\n"],
        ["rules-twice", "Home.js", "    if (marked.length > 1) return { kind: \"refused\", cause: \"twice\" };\n", ""],
        ["rules-folder", "Home.js", "named === null || named.folder !== \"references\"", "named === null"]
    ]) {
        control(root, name, file, needle, replacement, () => homeText(require(path.join(root, name, "Guidance.js")), path.join(root, name))); controls++;
    }
});
console.log("test-jarvis-guidance: ok fixtures=" + fixtures.length + " controls=" + controls);
