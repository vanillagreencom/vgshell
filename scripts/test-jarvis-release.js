#!/usr/bin/env node
// Synthetic release contract from the Jarvis plan. No vendor protocol.
"use strict";
const { assert, path, tree, world, mutant } = require("./fixtures/jarvis/policy.js");
const file = path.join(tree, "shell/plugins/vgs.jarvis/backend/Policy.js");
const Policy = require(file);

world(async () => {
    const search = require("./fixtures/jarvis/search.js");
    const routerFile = path.join(tree, "shell/plugins/vgs.jarvis/backend/ToolRouter.js");
    await search.release(require(routerFile));
    await mutant(routerFile, "file-query-label", 'Policy.item(value.call.args[row.outbound], [...conversationLabels])',
        'Policy.item(value.call.args[row.outbound], ["speech"])', router => search.release(router));
    console.log("control=file-query-label detected");
    const local = { kind: "local", provider: "local-speech", account: "" };
    const remote = { kind: "network", provider: "brain", account: "fixture", origin: "https://brain.example" };
    const loopback = { ...remote, origin: "http://127.0.0.1:11434" };
    const cloudSpeech = { ...remote, provider: "voice", origin: "https://voice.example" };
    // The ElevenLabs voice: local hearing beside the network voice that
    // speaks the reply, whatever brain answers.
    const elevenLabs = { kind: "network", provider: "elevenlabs", account: "voice", origin: "https://api.elevenlabs.io" };
    const sources = ["speech", "desktop", "home", "clipboard", "file", "screen", "web", "command", "agent"];
    // What leaves with no grant: the user's own words, VGS's own reports and
    // the text of the user's home folder (D105).
    const ungranted = ["speech", "desktop", "home"];
    const sets = [
        ["local", loopback, [local]],
        ["cloud-brain", remote, [local]],
        ["cloud-speech", loopback, [cloudSpeech]],
        ["both", remote, [local, cloudSpeech]],
        ["elevenlabs", loopback, [local, elevenLabs]]
    ];
    const select = (logic, profile = "standard", cloudVision = "ask", brain = remote, speech = [cloudSpeech],
        conversation = "conversation") => logic.recipients({ conversation, profile, cloudVision, brain, speech });
    let cases = 0;
    function cell(logic, profile, vision, name, brain, speech, source, granted) {
        const recipients = select(logic, profile, vision, brain, speech);
        const value = logic.item("PRIVATE original " + source, [source]);
        const grants = granted ? [{ recipients, labels: [source] }] : [];
        let kind = "send";
        if (name !== "local" && source === "screen") {
            if (vision === "never") kind = "withhold";
            else if (vision === "ask" && !granted) kind = "ask";
        } else if (name !== "local" && !ungranted.includes(source) && profile !== "trusted" && !granted) kind = "ask";
        const result = logic.release(value, recipients, grants);
        assert.equal(result.kind, kind, [profile, vision, name, source, granted].join(" "));
        if (kind === "send") assert.equal(result.content, value.content);
        else {
            assert.equal(result.content, "[withheld: " + (source === "file" ? "file text" : source + " content") + "]");
            assert.equal(JSON.stringify(result).includes("PRIVATE"), false, "no hidden original");
        }
        cases++;
    }
    for (const profile of ["cautious", "standard", "trusted"])
        for (const vision of ["ask", "allow", "never"])
            for (const [name, brain, speech] of sets)
                for (const source of sources)
                    for (const granted of [false, true]) cell(Policy, profile, vision, name, brain, speech, source, granted);

    const selected = select(Policy);
    const { releaseQuestion, releaseLabel } = require(path.join(path.dirname(file), "ChainedEngine.js"));
    const audience = select(Policy, "standard", "ask", { ...remote, provider: "openai" }, [local, elevenLabs]);
    for (const [source, wording] of [
        ["clipboard", "clipboard text"], ["file", "file text"], ["screen", "screen content"],
        ["web", "web page text"], ["command", "command output"], ["agent", "the coding agent's message"]
    ]) {
        const needed = Policy.release(Policy.item("private", [source]), audience).needed;
        assert.equal(releaseQuestion(audience, needed), "Let OpenAI and ElevenLabs get " + wording + " until this conversation ends?");
    }
    const claude = { ...remote, provider: "claude" };
    const openai = { ...cloudSpeech, provider: "openai" };
    const both = select(Policy, "standard", "ask", claude, [openai]);
    assert.equal(releaseQuestion(both, ["agent"], true), "Jarvis has answered. May OpenAI read it to you?");
    assert.equal(releaseQuestion(both, ["file"]), "Let Claude Code and OpenAI get file text until this conversation ends?");
    assert.equal(releaseQuestion({ ...both, speech: [local] }, ["agent"], true), "Jarvis has answered. May I read it to you?");
    assert.equal(releaseQuestion({ brain: claude, speech: [openai, elevenLabs] }, ["screen", "web", "file"]),
        "Let Claude Code, OpenAI and ElevenLabs get screen content, web page text and file text until this conversation ends?");
    assert.equal(releaseQuestion(audience, ["agent", "file"], true), "Let ElevenLabs get Jarvis's answer and file text until this conversation ends?");
    // The line of Always allow names every source and every receiver, whole:
    // all the sources one card can ask for, to any brain of the provider
    // table with any two services that hear and speak.
    const { PROVIDERS } = require("../shell/plugins/vgs.jarvis/AccountProviders.js");
    const everySource = Policy.labels(Policy.SOURCES.filter(source => !["speech", "desktop", "home"].includes(source)));
    const receivers = PROVIDERS.map(row => ({ ...remote, provider: row.id }));
    let widest = "";
    for (const brain of receivers) for (const hears of receivers) for (const speaks of receivers) {
        const set = select(Policy, "standard", "ask", brain, [hears, speaks]);
        const line = Policy.grantLine(releaseLabel(set, everySource));
        for (const { provider } of [brain, hears, speaks]) {
            const { label } = PROVIDERS.find(row => row.id === provider);
            assert.ok(line.slice(line.lastIndexOf(" to ")).includes(label), line + " names " + label);
        }
        assert.ok(line.startsWith("Send clipboard text, file text, screen content, web page text, command output and ") && !line.includes("…"), line);
        if (line.length > widest.length) widest = line;
    }
    assert.ok(widest.length <= 200, widest.length + ": " + widest);
    // Always allow for a release: each needed label's key names the label
    // and the remote recipients; a saved key marks its label standing, and
    // another provider's, account's or origin's key covers none.
    const screenKey = "release:screen:recipient=brain|fixture|https%3A//brain.example:recipient=voice|fixture|https%3A//voice.example";
    const screen = Policy.item("PRIVATE pixels", ["screen", "file"]);
    const needed = Policy.release(screen, selected).needed;
    const asked = Policy.releaseGrants(selected, needed, []);
    assert.deepEqual([{ ...asked.keys }, [...asked.standing]],
        [{ screen: screenKey, file: screenKey.replace(":screen:", ":file:") }, []], "an ask names each label's key");
    assert.deepEqual([...Policy.releaseGrants(selected, needed, [screenKey]).standing], ["screen"], "a saved key stands for its label");
    for (const other of [{ provider: "other" }, { account: "other" }, { origin: "https://other.example" }]) {
        const moved = select(Policy, "standard", "ask", { ...remote, ...other });
        assert.deepEqual([...Policy.releaseGrants(moved, needed, [screenKey]).standing], [], "a key covers its recipients alone");
    }
    assert.throws(() => Policy.releaseGrants(selected, needed, "screen"), { message: "jarvis: policy=allowed" });
    const fileText = Policy.item("PRIVATE file", ["file"]);
    assert.deepEqual(Policy.release(fileText, selected), { kind: "ask", content: "[withheld: file text]", labels: ["file"], needed: ["file"] });
    assert.equal(Policy.release(fileText, selected, [{ recipients: selected, labels: ["file"] }]).kind, "send");
    assert.equal(Policy.release(fileText, selected, [{ recipients: selected, labels: ["web"] }]).kind, "ask");
    const contributing = sources.map(source => Policy.item("PRIVATE " + source, [source]));
    const combined = Policy.summary("PRIVATE compressed text", contributing);
    assert.deepEqual(combined.labels, sources);
    const nested = Policy.summary("PRIVATE nested", [Policy.summary("prior", contributing.slice(0, 4)), ...contributing.slice(4)]);
    assert.deepEqual(nested.labels, sources, "recursive summaries retain all labels");
    const grantedWithoutScreen = [{ recipients: selected, labels: sources.filter(source => source !== "screen") }];
    assert.deepEqual(Policy.release(combined, selected, grantedWithoutScreen),
        { kind: "ask", content: "[withheld: speech content, desktop content, home content, clipboard content, file text, screen content, web content, command content, agent content]", labels: sources, needed: ["screen"] });
    // D105: home text carries the one label home. It is released to the
    // conversation's recipients under every profile with no grant, and a
    // summary that mixes it keeps what its other labels need.
    const homeText = Policy.item("home persona", ["home"]);
    for (const profile of ["cautious", "standard", "trusted"])
        assert.deepEqual(Policy.release(homeText, select(Policy, profile)), { kind: "send", content: "home persona", labels: ["home"] }, profile);
    assert.deepEqual(Policy.release(Policy.summary("mixed", [homeText, fileText]), selected).needed, ["file"]);
    const webMemory = Policy.item("memory from web", ["home", "web"]);
    assert.deepEqual(Policy.release(webMemory, selected),
        { kind: "ask", content: "[withheld: home content, web content]", labels: ["home", "web"], needed: ["web"] });
    assert.equal(Policy.release(webMemory, selected, [{ recipients: selected, labels: ["web"] }]).kind, "send");
    // A reply with a label the ElevenLabs set holds no grant for is withheld
    // from the voice, though the brain is on this computer; a grant of
    // another label does not release it.
    const spoken = select(Policy, "standard", "ask", loopback, [local, elevenLabs]);
    const webReply = Policy.item("PRIVATE page text", ["web"]);
    assert.deepEqual(Policy.release(webReply, spoken), { kind: "ask", content: "[withheld: web content]", labels: ["web"], needed: ["web"] });
    assert.equal(Policy.release(webReply, spoken, [{ recipients: spoken, labels: ["file"] }]).kind, "ask");
    assert.equal(Policy.release(webReply, spoken, [{ recipients: spoken, labels: ["web"] }]).kind, "send");
    const bytes = Buffer.from("PRIVATE image");
    const labelled = Policy.item(bytes, ["screen"]);
    bytes.fill(0);
    assert.equal(labelled.content.toString(), "PRIVATE image", "producer buffer is copied");
    assert.equal(Policy.release(labelled, select(Policy, "trusted", "never")).content, "[withheld: screen content]");

    // An answer is available once and only through its own speech path.
    const ref = "vgs-audit:2026-11-03T08:10:36.642Z#7:3";
    const issue = { ref, recipients: selected, current: () => true };
    let live = true;
    const original = Policy.requestAnswer("The build passed.", issue, () => live);
    const line = Policy.answerLine(original);
    const [sentence] = Policy.answerSentences(line, selected, () => true);
    for (const [name, value] of [
        ["another answer", Policy.item(original.content, ["agent"])],
        ["copy", { ...sentence }],
        ["summary", Policy.summary(sentence.content, [sentence])],
        ["two answers", Policy.summary(sentence.content, [sentence, original])],
        ["second use", Policy.answerLine(original)],
        ...["file", "screen", "web", "clipboard", "command"].map(label =>
            [label, Policy.summary("mixed", [sentence, Policy.item("outside", [label])])])
    ]) assert.equal(Policy.release(value, selected).kind, "ask", name);
    assert.equal(Policy.answerSentences(line, selected, () => true), null, "a replay cannot start a second relay");
    for (const changed of [
        { brain: { ...remote, provider: "other" } }, { brain: { ...remote, account: "other" } },
        { speech: [{ ...cloudSpeech, provider: "other" }] }, { speech: [{ ...cloudSpeech, account: "other" }] },
        { conversation: "other" }, {}
    ]) {
        const next = Policy.recipients({ ...selected, ...changed });
        assert.equal(Policy.release(sentence, next).kind, "withhold");
        const other = Policy.requestAnswer(original.content, issue, () => true);
        const [plain] = Policy.answerSentences(Policy.answerLine(other), next, () => true);
        assert.equal(Policy.release(plain, next).kind, "ask");
    }
    assert.equal(Policy.release(sentence, selected).forwardRef, ref);
    for (const frame of [
        Policy.readerFrame("realtime", "Reader", { item: sentence, text: sentence.content }),
        Policy.readerFrame("gemini", "Reader", { item: sentence, text: sentence.content }),
        Policy.speechBody(sentence, "model")
    ]) assert.equal(Policy.release(frame, selected).forwardRef, ref);
    const mixed = Policy.readerFrame("realtime", "Reader", { item: sentence, text: sentence.content + " Other text." });
    assert.equal(Policy.release(mixed, selected).kind, "ask");
    live = false;
    assert.equal(Policy.release(sentence, selected, [{ recipients: selected, labels: ["agent"] }]).kind,
        "withhold", "a stopped request cannot send another frame even under a grant");
    assert.equal(Policy.release(Policy.item("Other agent output.", ["agent"]), selected).kind, "ask");

    // New sets invalidate grants. Ending the old net owner and dropping its
    // context belongs to the session, not to this pure judge.
    for (const next of [
        { brain: { ...remote, provider: "other" } },
        { brain: { ...remote, account: "other" } },
        { brain: { ...remote, origin: "https://other.example" } },
        { speech: [{ ...cloudSpeech, account: "other" }] },
        { profile: "cautious" },
        { conversation: "next" },
        {}
    ]) {
        const fresh = Policy.recipients({ ...selected, ...next });
        assert.equal(Policy.release(fileText, fresh, [{ recipients: selected, labels: ["file"] }]).kind, "ask");
    }
    const failedOver = Policy.recipients({ conversation: "jarvis-7-1", profile: "standard", cloudVision: "ask",
        brain: { ...remote, provider: "backup", account: "model-2", origin: "https://backup.example" }, speech: [local] });
    assert.equal(Policy.release(fileText, failedOver, [{ recipients: selected, labels: ["file"] }]).kind, "ask",
        "a failover set asks again for a grant from the old set");
    assert.deepEqual(Policy.release(Policy.item("please answer", ["speech"]), failedOver),
        { kind: "send", content: "please answer", labels: ["speech"] }, "the refused turn's speech can carry to the new set");
    remote.account = "changed";
    assert.equal(selected.brain.account, "fixture", "recipient snapshot does not borrow producer data");
    assert.ok(Object.isFrozen(selected) && Object.isFrozen(selected.brain) && Object.isFrozen(selected.speech));

    const invalid = [
        ["content", () => Policy.item({}, ["speech"]), "content"],
        ["labels-empty", () => Policy.item("", []), "labels"],
        ["labels-unknown", () => Policy.item("", ["unknown"]), "labels"],
        ["summary-empty", () => Policy.summary("", []), "summary"],
        ["profile", () => select(Policy, "unknown"), "context"],
        ["vision", () => select(Policy, "standard", "unknown"), "context"],
        ["conversation", () => select(Policy, "standard", "ask", remote, [local], ""), "context"],
        ["speech", () => select(Policy, "standard", "ask", remote, []), "speech-recipients"],
        ["recipient", () => select(Policy, "standard", "ask", { ...remote, kind: "unknown" }), "recipient"],
        ["local-origin", () => select(Policy, "standard", "ask", { ...local, origin: remote.origin }), "local-origin"],
        ["origin", () => select(Policy, "standard", "ask", { ...remote, origin: remote.origin + "/path" }), "recipient-origin"],
        ["set", () => Policy.release(fileText, { ...selected }), "recipient-set"],
        ["grants", () => Policy.release(fileText, selected, null), "grants"],
        ["grant-context", () => Policy.release(fileText, selected, [{ recipients: {}, labels: ["file"] }]), "grant-context"],
        ["grant-label", () => Policy.release(fileText, selected, [{ recipients: selected, labels: ["unknown"] }]), "labels"]
    ];
    for (const [name, run, key] of invalid) assert.throws(run, { message: "jarvis: release=" + key }, name);

    let controls = 0;
    function control(name, needle, replacement, check) { mutant(file, name, needle, replacement, check); controls++; }
    function exactQuestion(logic) {
        const recipients = select(logic);
        let current = true;
        const issue = { recipients, ref: "ref-1", current: () => current };
        const text = "Pay €27.40 to Example? Say yes.";
        const digest = require("node:crypto").createHash("sha256").update(text).digest("hex");
        const claim = logic.questionSpeech({ text, digest }, issue, () => true);
        assert.deepEqual(logic.release(claim, recipients), { kind: "send", content: text, labels: ["agent"], forwardRef: issue.ref });
        assert.equal(logic.questionSpeech({ text: text + "!", digest }, issue, () => true), null);
        const frame = logic.speechBody(claim, "fixture");
        assert.equal(logic.release(frame, select(logic)).kind, "withhold");
        current = false;
        assert.equal(logic.release(frame, recipients, [{ recipients, labels: ["agent"] }]).kind, "withhold");
    }
    exactQuestion(Policy);
    control("changed-question", "record?.hash !== question.digest", "record === undefined", exactQuestion);
    control("answer-recipient", "if (record.recipients === selected && record.current()) {", "if (record.current()) {", logic => {
        const recipients = select(logic);
        const answer = logic.requestAnswer("The build passed.", { ...issue, recipients }, () => true);
        const [spoken] = logic.answerSentences(logic.answerLine(answer), select(logic), () => true);
        assert.equal(logic.release(spoken, recipients).kind, "ask");
    });
    control("answer-replay", 'if (record !== undefined && record.stage !== "line") return null;', "", logic => {
        const recipients = select(logic);
        const value = logic.requestAnswer("The build passed.", { ...issue, recipients }, () => true);
        const line = logic.answerLine(value);
        logic.answerSentences(line, recipients, () => true);
        assert.equal(logic.answerSentences(line, recipients, () => true), null);
    });
    control("summary-labels", "items.flatMap(value => labels(value.labels))", "items.flatMap(value => labels(value.labels)).slice(0, 1)",
        logic => assert.deepEqual(logic.summary("summary", contributing).labels, sources));
    control("label-inventory", "!value.every(source => SOURCES.includes(source))", "false",
        logic => assert.throws(() => logic.item("", ["unknown"]), { message: "jarvis: release=labels" }));
    control("empty-labels", "value.length === 0", "false",
        logic => assert.throws(() => logic.item("", []), { message: "jarvis: release=labels" }));
    control("item-copy", "Buffer.from(content)", "content",
        logic => { const bytes = Buffer.from("before"); const value = logic.item(bytes, ["screen"]); bytes.fill(0);
            assert.equal(value.content.toString(), "before"); });
    control("content-shape", 'typeof content !== "string" && !(content instanceof Uint8Array)', "false",
        logic => assert.throws(() => logic.item({}, ["speech"]), { message: "jarvis: release=content" }));
    control("empty-summary", "!Array.isArray(items) || items.length === 0", "false",
        logic => assert.throws(() => logic.summary("", []), { message: "jarvis: release=summary" }));
    control("context-profile", "!Object.hasOwn(PROFILES, profile)", "false",
        logic => assert.throws(() => select(logic, "unknown"), { message: "jarvis: release=context" }));
    control("context-vision", '!["ask", "allow", "never"].includes(cloudVision)', "false",
        logic => assert.throws(() => select(logic, "standard", "unknown"), { message: "jarvis: release=context" }));
    control("context-conversation", 'typeof conversation !== "string" || conversation === ""', "false",
        logic => assert.throws(() => select(logic, "standard", "ask", remote, [local], ""), { message: "jarvis: release=context" }));
    control("missing-speech", "!Array.isArray(speech) || speech.length === 0", "false",
        logic => assert.throws(() => select(logic, "standard", "ask", remote, []), { message: "jarvis: release=speech-recipients" }));
    control("recipient-kind", '!["local", "network"].includes(value.kind)', "false",
        logic => assert.throws(() => select(logic, "standard", "ask", { ...remote, kind: "unknown" }), { message: "jarvis: release=recipient" }));
    control("local-origin", "if (value.origin !== undefined)", "if (false)",
        logic => assert.throws(() => select(logic, "standard", "ask", { ...local, origin: remote.origin }), { message: "jarvis: release=local-origin" }));
    control("origin-identity", "if (value.origin !== target.origin)", "if (false)",
        logic => assert.throws(() => select(logic, "standard", "ask", { ...remote, origin: remote.origin + "/path" }), { message: "jarvis: release=recipient-origin" }));
    control("registered-set", "if (!recipientSets.has(value))", "if (false)",
        logic => { const set = select(logic); assert.throws(() => logic.release(fileText, { ...set }), { message: "jarvis: release=recipient-set" }); });
    control("recipient-copy", "account: value.account, origin: target.origin", "account: 'wrong', origin: target.origin",
        logic => assert.equal(select(logic).brain.account, "changed"));
    control("grant-array", "if (!Array.isArray(grants))", "if (false)",
        logic => assert.throws(() => logic.release(fileText, select(logic), null), { message: "jarvis: release=grants" }));
    control("grant-context", "!grant || !recipientSets.has(grant.recipients)", "false",
        logic => assert.throws(() => logic.release(fileText, select(logic), [{ recipients: {}, labels: ["file"] }]), { message: "jarvis: release=grant-context" }));
    control("grant-labels", "labels(grant.labels);", "void grant.labels;",
        logic => { const set = select(logic); assert.throws(() => logic.release(fileText, set, [{ recipients: set, labels: ["unknown"] }]), { message: "jarvis: release=labels" }); });
    control("grant-scope", "grant.recipients === selected &&", "",
        logic => { const old = select(logic); assert.equal(logic.release(fileText, select(logic),
            [{ recipients: old, labels: ["file"] }]).kind, "ask"); });
    control("grant-source", "grant.labels.includes(source)", "true",
        logic => { const set = select(logic); assert.equal(logic.release(fileText, set,
            [{ recipients: set, labels: ["web"] }]).kind, "ask"); });
    control("whole-set", "[selectedBrain, ...selectedSpeech].every", "[selectedBrain].every",
        logic => cell(logic, "standard", "ask", "cloud-speech", loopback, [cloudSpeech], "file", false));
    control("elevenlabs-withheld", "[selectedBrain, ...selectedSpeech].every", "[selectedBrain, selectedSpeech[0]].every",
        logic => cell(logic, "standard", "ask", "elevenlabs", loopback, [local, elevenLabs], "web", false));
    control("local-send", 'if (selected.offline) return { kind: "send", ...current };', 'if (false) return { kind: "send", ...current };',
        logic => cell(logic, "standard", "never", "local", loopback, [local], "screen", false));
    for (const source of ungranted)
        control("provider-" + source, `source === "${source}"`, "false",
            logic => cell(logic, "standard", "ask", "both", remote, [cloudSpeech], source, false));
    control("screen-never", 'selected.cloudVision === "never"', "false",
        logic => cell(logic, "trusted", "never", "both", remote, [cloudSpeech], "screen", true));
    control("screen-allow", 'source === "screen" && selected.cloudVision === "allow"', "false",
        logic => cell(logic, "standard", "allow", "both", remote, [cloudSpeech], "screen", false));
    control("screen-ask-trusted", 'source !== "screen" && selected.profile === "trusted"', 'selected.profile === "trusted"',
        logic => cell(logic, "trusted", "ask", "both", remote, [cloudSpeech], "screen", false));
    control("trusted-other", 'selected.profile === "trusted"', "false",
        logic => cell(logic, "trusted", "ask", "both", remote, [cloudSpeech], "file", false));
    control("withheld-marker", 'kind: "withhold", content: marker, labels: current.labels', 'kind: "withhold", content: current.content, labels: current.labels',
        logic => { const answer = logic.release(labelled, select(logic, "trusted", "never"));
            assert.equal(answer.content, "[withheld: screen content]"); });
    control("asked-marker", 'content: marker, labels: current.labels, needed:', 'content: current.content, labels: current.labels, needed:',
        logic => assert.equal(logic.release(fileText, select(logic)).content, "[withheld: file text]"));
    console.log("test-jarvis-release: ok cases=" + cases + " controls=" + controls);
});
