// Session guidance for the J33 chained engine and J37 duplex delegation.
// compose(engine, brainClass, language, home, replies) returns { instructions, layers,
// afterToolResult, overBudget, size, withHome }. Engines are "chained" or "duplex";
// classes are "duplex" (the voice model), "text" or "local" (a brain). The
// local chained consumer appends afterToolResult as instructions after EACH
// tool result. overBudget holds the causes of the texts over their budget,
// which the Setup page names. size is { home, start }: home each home
// layer's { layer, bytes } in layer order, start the bytes of the whole
// instructions, which the Jarvis page shows as tokens(). home is
// the user's Jarvis home folder or null: a brain gets the base package's
// persona and the home's whole AGENTS.md, the user's instructions, after the
// shipped layers, then the whole voice rules file an own skill names, which
// wins over the shipped speech.md, then the index of its skills, the package's and the
// skills its persona requires among them, each read on demand through the
// help tool, then memory/MEMORY.md,
// the memory bootstrap that points to the memory tools when they are offered,
// then the path of the home's state/ folder, the one its file tools reach,
// then, with REPLIES, the home's reply choices { technical, style } as the
// daemon read them through the package (Replies.js): their values and the
// route to communication's Reader modes, which the persona's required
// guidance holds and help reads as base/communication/messages; VGS keeps
// no copy of that rule.
// The voice model only reads the brain's words aloud and gets no
// home text (D105).
// Read failures and the shipped layers' bound throw keyed errors; a home text
// over its budget does not. No cache or session store.
"use strict";
const fs = require("node:fs");
const path = require("node:path");
const { languageCode } = require("./SpeechLanguage.js");
const Home = require("./Home.js");
// The bound of one shipped layer, a file of this package.
const MAX_LAYER_BYTES = 8192;
// The size budgets, in bytes, of the texts a conversation starts with. A
// text over its budget still loads whole: compose names it in overBudget.
// The persona's budget is the one its kendex package sets.
const PERSONA_BUDGET = 3072;
const AGENTS_BUDGET = 8192;
const SKILLS_BUDGET = 8192;
// MEMORY.md's, about 1,000 tokens: a synthetic index of 62 lines and 4,018
// bytes counted 1,023 tokens under tiktoken 0.14.0's o200k_base encoding
// (VGS-1256, 2026-10-10).
const MEMORY_BUDGET = 4096;
const MEASURED_BYTES = 4018;
const MEASURED_TOKENS = 1023;
// The voice rules file's, about 1,000 tokens at the ratio above.
const VOICE_RULES_BUDGET = 4096;
// The whole start text's: the shipped layers and the home's together.
const START_BUDGET = 32768;
const ROOT = path.join(__dirname, "skills/voice");

function layer(name) {
    const file = path.join(ROOT, name);
    let fd;
    try {
        fd = fs.openSync(file, "r");
        const buffer = Buffer.alloc(MAX_LAYER_BYTES + 1);
        let size = 0;
        while (size < buffer.length) {
            const read = fs.readSync(fd, buffer, size, buffer.length - size, null);
            if (read === 0) break;
            size += read;
        }
        if (size > MAX_LAYER_BYTES) throw new Error("layer-too-large");
        const text = new TextDecoder("utf-8", { fatal: true }).decode(buffer.subarray(0, size)).trim();
        if (text === "") throw new Error("layer-empty");
        return text;
    } catch (error) {
        throw new Error("jarvis: guidance=layer file=" + name + " cause=" + (error.code || error.message));
    } finally {
        if (fd !== undefined) fs.closeSync(fd);
    }
}

// The home's layers as {layers, over}: layers the [name, text] pairs of the
// persona, then the user's AGENTS.md, which may refine it, the voice rules
// file, the skill index, the memory layer and the state folder's path; over
// the causes of the texts over their budget, in that order. A voice rules
// mark Home refuses, or one naming a file that is absent or a link, is a
// cause there too and loads no rules: the conversation starts without them. Each text loads whole whatever its size,
// and a budget only informs, so Setup names the text over it (owner decision
// C, VGS-1771): a cut persona would read as the user's own words, a cut memory
// index would hide the notes below the cut, and a refusal would stop Jarvis
// over a file the user can shorten later. A skill set over Home's entry bound
// still refuses: that bound stops a runaway folder scan, and is no budget.
function homeLayers(home) {
    const out = [];
    const over = [];
    const whole = (entry, budget, cause) => {
        const text = Home.read(home, entry, null).text;
        if (Buffer.byteLength(text) > budget) over.push(cause);
        return text.trim();
    };
    const personaFile = Home.baseSet(home) + "/" + Home.PACKAGE + "/persona.md";
    const persona = whole(personaFile, PERSONA_BUDGET, "guidance=persona-over-budget");
    // The AGENTS.md the package's init writes routes to this file and says
    // to use its text once it is loaded (jarvis-session init, KEN-4957), so
    // naming the file here keeps the persona to one load.
    if (persona !== "") out.push(["home/persona", "The text of " + personaFile + ", loaded for you:\n\n" + persona]);
    const agents = whole("AGENTS.md", AGENTS_BUDGET, "guidance=agents-over-budget");
    if (agents !== "")
        out.push(["home/AGENTS.md", "The user's own instructions for you, from their Jarvis home folder:\n\n" + agents]);
    const listed = Home.skills(home);
    if (!listed.complete) throw new Error("jarvis: guidance=home-skills-too-large");
    const rules = listed.rules;
    if (rules.kind === "refused") over.push("guidance=voice-rules-" + rules.cause);
    if (rules.kind === "file") {
        let text = "";
        try { text = whole(rules.file, VOICE_RULES_BUDGET, "guidance=voice-rules-over-budget"); }
        catch (error) {
            const code = /^jarvis: home=(absent|link)$/.exec(error.message);
            if (code === null) throw error;
            over.push(code[1] === "absent" ? "guidance=voice-rules-missing" : "guidance=voice-rules-link");
        }
        if (text !== "")
            out.push(["home/voice-rules", "The user's own rules for how you speak, from " + rules.file + " in their Jarvis home folder."
                + " Where they differ from the voice style above, follow them:\n\n" + text]);
    }
    // The rules file is in the start text already: it takes no index line.
    const index = listed.skills.filter(skill => rules.kind !== "file" || skill.file !== rules.file)
        .map(skill => "- " + skill.topic + (skill.line === "" ? "" : ": " + skill.line)).join("\n");
    if (Buffer.byteLength(index) > SKILLS_BUDGET) over.push("guidance=skills-over-budget");
    if (index !== "")
        out.push(["home/skills", "Skills in the user's Jarvis home folder. Read a skill with the help tool, by its topic, before you use it."
            + " A file under .agents/skills/<name>/ that a text names is the topic base/<name> for its SKILL.md,"
            + " base/<name>/<reference> for references/<reference>.md and base/<name>/workflows/<workflow> for workflows/<workflow>.md:\n\n" + index]);
    const memory = whole("memory/MEMORY.md", MEMORY_BUDGET, "guidance=memory-over-budget");
    if (memory !== "")
        out.push(["home/MEMORY.md", "The user's memory notes. When offered, use memory search before answering from memory, then memory read by id. Say which note the answer came from. The memory/MEMORY.md bootstrap:\n\n" + memory]);
    // The folder the gate leaves open, by the name the gate reads, since the
    // file tools take only absolute paths.
    out.push(["home/state", "Your state folder is " + path.join(home, Home.guard(home).open) + ". It is the one place in your home folder that your file tools can list, read and write. They refuse every other path in the home folder, and a search of the home folder itself."]);
    return { layers: out, over };
}

/**
 * About how many tokens BYTES of start text cost, at the ratio measured
 * above and rounded to ten, since no tokenizer runs here and each model
 * counts its own way: an estimate, never a count.
 */
function tokens(bytes) {
    return Math.round(bytes * MEASURED_TOKENS / MEASURED_BYTES / 10) * 10;
}

/** Compose only the layers assigned to this consumer by the voice contract. */
function compose(engine, brainClass, language, home = null, replies = null) {
    if (engine !== "chained" && engine !== "duplex") throw new Error("jarvis: guidance=engine");
    if (!["duplex", "text", "local"].includes(brainClass)) throw new Error("jarvis: guidance=class");
    if (engine === "chained" && brainClass === "duplex") throw new Error("jarvis: guidance=consumer");
    if (home !== null && brainClass === "duplex") throw new Error("jarvis: guidance=consumer");
    const code = languageCode(language);
    let names;
    if (engine === "duplex") {
        // The duplex voice reads the brain's words aloud and decides nothing.
        names = brainClass === "duplex" ? ["class/duplex.md"] : ["core.md", "speech.md", "actions.md"];
    } else {
        names = ["core.md", "speech.md", "turns.md", "actions.md"];
        if (brainClass === "local") names.push("class/local.md");
        names.push("lang/" + code + ".md");
    }
    const content = names.map(layer);
    const read = home === null ? { layers: [], over: [] } : homeLayers(home);
    const homeSize = [];
    for (const [name, text] of read.layers) {
        names.push(name);
        content.push(text);
        homeSize.push(Object.freeze({ layer: name, bytes: Buffer.byteLength(text) }));
    }
    // The choices are the home's settings, so a consumer with no home text
    // gets none; the Setup page's start-text reading names no such layer.
    if (home !== null && replies !== null) {
        if (typeof replies.technical !== "string" || typeof replies.style !== "string") throw new Error("jarvis: guidance=replies");
        names.push("home/replies");
        content.push("The user's reply choices, from the settings of their Jarvis home: Technical " + replies.technical + ", Style " + replies.style + "."
            + " Write every reply with these two choices, as the Reader modes section of the help topic base/communication/messages defines them.");
    }
    const instructions = content.join("\n\n");
    // A start text larger than a model can take fails that turn alone: the
    // model or its app refuses it, or a wire brain's request bound does
    // (WireBrain REQUEST_BYTES). No brain passes it in an argument.
    const start = Buffer.byteLength(instructions);
    const overBudget = start > START_BUDGET ? [...read.over, "guidance=start-over-budget"] : read.over;
    // The same core rule reaches the model again, not a second spelling of it.
    const afterToolResult = engine === "chained" && brainClass === "local" ? content[0] + "\n\n" + content[4] : null;
    return Object.freeze({ instructions, layers: Object.freeze(names), afterToolResult, overBudget: Object.freeze(overBudget),
        size: Object.freeze({ home: Object.freeze(homeSize), start }),
        /** This consumer's guidance with the text of the home FOLDER as it reads now, and its reply CHOICES or null. */
        withHome: (folder, choices = null) => compose(engine, brainClass, language, folder, choices) });
}

module.exports = { AGENTS_BUDGET, compose, tokens };
