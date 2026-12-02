#!/usr/bin/env node
// Exercises the production page judge with PluginLogic manager rows.
// Required work, an optional step or an optional tool creates Setup,
// whose chips are Done, To do, Not available and Optional, or an optional
// state's published warning or danger. Unknown and
// blocked required work stays open; a required step the user cannot act on, by its
// value or because its plugin could not start, reads neutral and raises no
// Setup needed; a step a missing tool blocks, required or optional, offers
// the one install action on its own row. Required To do steps come first, then
// required Not available steps, then every optional step that is not
// done, then Done steps. An optional step raises no Setup needed. The
// required tools form the Tools step and the optional tools the Optional
// tools step on Setup; Details lists the optional tools as readings.
// Request-only tools stay in request-time consent, without either passive row.
// Settings draws only values and their stored key lists. Every To do step
// draws an action that takes a press while the plugin is on and none while
// it is off, save the Tools step's Review; every Details fact that holds
// work draws one with the plugin on and off; a fact whose feature is set
// up draws none.
// Expected placements and actions are independent data. The source check
// reaches the actual Setup body: it proves that body declares no boxed
// Button, not rendered behavior. Each control edits production source and
// fails its named assertion.
// loads: shell/Commons/* shell/Ui/* shell/Core/* -- the world links the shell folders and core files it lists
"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const { load } = require("../bin/lib/qml-library.js");
const root = path.join(__dirname, "..");
const file = path.join(root, "shell/plugins/vgs.settings/Steps.js");
const setupFile = path.join(root, "shell/Commons/SetupState.js");
const setup = load(setupFile);
const loadSteps = (from, readiness = setup) => load(from, { "qs.Commons 1.0": { SetupState: readiness } });
const producerFile = path.join(root, "shell/Core/PluginLogic.js");
const pageFile = path.join(root, "shell/plugins/vgs.settings/PluginPage.qml");
const same = (got, want, message) => assert.deepEqual(JSON.parse(JSON.stringify(got)), want, message);
const REVIEW = "Review all missing or outdated tools";
const TURN_ON = "Turn on Fixture";
const schema = {
    feature: { type: "boolean", label: "Feature", description: "Turns the feature on" },
    mode: { type: "boolean", label: "Mode", description: "Changes the mode" }
};
const entry = (label, more) => Object.assign({ label: label, icon: "wrench", group: "Fixture" }, more);
const tui = {
    required: { entry: entry("Set model"), requires: ["required-a"] },
    feature: { entry: entry("Configure feature"), requires: [] },
    configure: { entry: entry("Configure", { settings: true }), requires: [] },
    task: { entry: entry("Sign in"), requires: ["optional-tool"] },
    chore: { entry: entry("Run chore"), requires: [] },
    extra: { entry: entry("Feature action"), requires: [] },
    fixing: { entry: null, requires: [] }
};
const status = {
    model: { type: "state", label: "Model", setup: true, action: { label: "Set model", tui: "required" } },
    home: { type: "state", label: "Home", setup: true, hint: "Choose a home folder first" },
    account: { type: "state", label: "Account", setup: true, actions: { signIn: { label: "Sign in", tui: "task" }, key: { label: "Add key", tui: "required" } } },
    optional: { type: "state", label: "Feature state", action: { label: "Configure feature", tui: "feature" } },
    keys: { type: "presenceList", label: "Provider keys", setting: "feature" },
    ownedState: { type: "state", label: "Owned state", action: { label: "Fix owned", tui: "fixing" } },
    connection: { type: "state", label: "Connection", setup: true },
    connectionKeys: { type: "presenceList", label: "Connection keys", step: "connection" },
    fact: { type: "state", label: "Automatic work" }
};
const ready = { tone: "ok", text: "Ready", action: false };
const blocked = { tone: "warning", text: "Waiting for account" };
const allDone = { model: ready, home: ready, account: ready, connection: ready, ownedState: ready,
    optional: { tone: "warning", text: "Feature unavailable", action: true }, fact: { tone: "danger", text: "Alternative unavailable" } };
const homeUnreported = Object.fromEntries(Object.entries(allDone).filter(([key]) => key !== "home"));
const on = { id: "acme.fixture", enabled: true, name: "Fixture", startState: "running", failureExplanation: "", keyTool: "" };
const off = { ...on, enabled: false };
// A step the user cannot act on, as its plugin publishes it, and one a
// missing or outdated required tool blocks.
const unavailable = { tone: "warning", text: "No reader on this computer", hint: "Connect a reader to set this up", available: false };
const toolBlocked = { tone: "warning", text: "Needs its tool", action: "tools" };
const items = sections => sections.flatMap(section => section.items);
// What BUTTONS, Steps.detailButtons', offer to press: [label, takes a
// press] per action, in order.
const offers = buttons => [buttons.action, buttons.aside].filter(button => button !== null).map(button => [button.label, button.enabled]);

function verify(logic, producer, readiness = setup) {
    const manifest = {
        status: status, tui: tui,
        requirements: producer.normalRequirements([
            { command: "required-a", packages: { pacman: "pkg-a" }, purpose: "Basic work" },
            { command: "required-b", purpose: "Basic work" },
            { command: "optional-tool", packages: { pacman: "pkg-optional", aur: "pkg-a" }, optional: true, purpose: "Optional feature" },
            { dbus: { bus: "system", name: "org.example.Tool", label: "Tool service" }, optional: true, purpose: "Its own feature" },
            { command: "automatic-tool", optional: true, purpose: "Automatic alternative" }
        ])
    };
    const fields = producer.fieldRows(schema, status);
    const screens = producer.listedTuis(manifest);
    const rows = values => producer.statusRows(manifest, values);
    const requirements = missing => producer.requirementRows(manifest, missing, {});
    const page = (values, missing) => ({ schema: schema, status: rows(values), tuis: screens, requirements: requirements(missing) });
    const lines = (values, missing) => fields.flatMap(field => logic.featureRow(field, page(values, missing)).map(line => [field.key, line.kind, line.key]));
    const buttonsOf = (key, values, plugin) => logic.detailButtons(rows(values).find(entry => entry.key === key), plugin);

    const status0 = rows(allDone), sections = logic.setupSections(screens, status0);
    same(items(sections).map(item => item.key), ["model", "home", "account", "connection", "connectionKeys"], "optional entries never draw on Setup");
    same(lines(allDone, ["optional-tool"]), [["feature", "keys", "keys"]], "a Settings field draws its stored key list alone: no state, tools or screens line");
    same(logic.detailEntries(status0).map(entry => entry.key), ["optional", "ownedState", "fact"], "Details lists each former Settings entry and excludes Setup steps and Settings key lists");
    same(logic.setupTab(sections, []), true, "completed required steps keep Setup");
    same(logic.setupTab([], requirements([])), true, "present required tools keep Setup");
    const optionalOnly = requirements(["optional-tool"]).filter(row => row.optional);
    same(items(logic.setupSections(screens, [], optionalOnly)).map(item => item.key), ["optional-tools"], "optional tools alone create Setup, with their one step");
    same(logic.toolsStep(optionalOnly, false), null, "optional tools never create the Tools step");
    same(logic.detailRequirements(requirements(["required-b", "optional-tool"])).map(row => [row.name, row.badge.text]),
        [["required-a", "Present"], ["required-b", "Missing"], ["optional-tool", "Optional"], ["org.example.Tool", "Present"], ["automatic-tool", "Present"]],
        "every tool is on Details with its badge, required and optional");
    const optionalFirst = { requirements: producer.normalRequirements([
        { command: "extra-tool", optional: true, purpose: "Optional feature" },
        { command: "base-tool", purpose: "Basic work" }
    ]) };
    same(logic.detailRequirements(producer.requirementRows(optionalFirst, [], {})).map(row => row.name), ["base-tool", "extra-tool"],
        "Details lists required tools before optional ones");
    for (const [label, values, missing, enabled, expected] of [
        ["all required work ready", allDone, [], true, false],
        ["only Home blocked", Object.assign({}, allDone, { home: blocked }), [], true, true],
        ["Home not reported", homeUnreported, [], true, true],
        ["failed required step", Object.assign({}, allDone, { model: { tone: "danger", text: "Refused" } }), [], true, true],
        ["required tool missing", allDone, ["required-a"], true, true],
        ["only optional tool missing", allDone, ["optional-tool"], true, false],
        ["only Home not available", Object.assign({}, allDone, { home: unavailable }), [], true, false],
        ["Home blocked by a missing tool", Object.assign({}, allDone, { home: toolBlocked }), ["required-a"], true, true],
        ["disabled plugin", {}, ["required-a"], false, false]
    ]) same(readiness.setupNeeds(rows(values), requirements(missing), enabled ? on : off), expected, "readiness: " + label);
    // The two tools steps: [name, missing tools, the Tools step and the
    // Optional tools step, each [done, chip, tone, Review] or null, and
    // the tools each names].
    const toolSteps = missing => ["required-tools", "optional-tools"].map(key => items(logic.setupSections(screens, [], requirements(missing))).find(item => item.key === key) || null);
    const toolReading = item => item === null ? null : ((view) => [item.label, view.text, view.tone, item.button === null ? null : [item.button.label, item.button.enabled]])(logic.stepView(item.entry, String, on));
    for (const [label, missing, want, named] of [
        ["every tool present", [], [["Tools", "Done", "success", null], ["Optional tools", "Done", "success", null]], [null, null]],
        ["a required tool missing", ["required-a"], [["Tools", "To do", "warning", [REVIEW, true]], ["Optional tools", "Done", "success", null]], ["required-a (missing)", null]],
        ["an optional tool missing", ["optional-tool"], [["Tools", "Done", "success", null], ["Optional tools", "Optional", "neutral", [REVIEW, true]]], [null, "optional-tool (missing)"]],
        ["both missing", ["required-a", "required-b", "optional-tool"], [["Tools", "To do", "warning", [REVIEW, true]], ["Optional tools", "Optional", "neutral", [REVIEW, true]]],
            ["required-a (missing), required-b (missing)", "optional-tool (missing)"]]
    ]) {
        const steps = toolSteps(missing);
        same(steps.map(toolReading), want, "tools steps " + label);
        named.forEach((hint, i) => { if (hint !== null) same(steps[i].entry.hint, hint, "tools steps " + label + ": each names its own tools"); });
    }
    same(readiness.setupNeeds([], requirements(["optional-tool"]), on), false, "a missing optional tool raises no Setup needed");
    const outdated = requirements([]).map(row => Object.assign({}, row, { state: row.name === "required-b" ? "outdated" : "present" }));
    same(logic.toolsStep(outdated, false).done, false, "outdated required tools stay open");
    same(logic.toolsStep(outdated, false).hint, "required-b (outdated)", "Tools identifies outdated tools");
    same(readiness.setupNeeds(status0, outdated, on), true, "outdated required tools warn");
    same(items(logic.setupSections(screens, status0, requirements(["required-a"]))).map(item => item.key), ["required-tools", "model", "home", "account", "connection", "connectionKeys", "optional-tools"], "pending Tools precede completed required steps");
    same(items(logic.setupSections(screens, status0, requirements([]))).map(item => item.key), ["model", "home", "account", "connection", "connectionKeys", "required-tools", "optional-tools"], "completed Tools retain their one step");
    const openRows = rows(Object.assign({}, allDone, { home: blocked, model: { tone: "warning", text: "Needs a key", action: true, lines: ["Open Settings"] } }));
    same(items(logic.setupSections(screens, rows(Object.assign({}, allDone, { home: blocked })))).map(item => item.key), ["home", "model", "account", "connection", "connectionKeys"], "Home-only blocker is first");
    const model = openRows.find(entry => entry.key === "model"), view = logic.stepView(model, String, on);
    same([view.text, view.tone, view.lines], ["To do", "warning", ["Needs a key", "Open Settings"]], "pending chip keeps explanation");
    const complete = logic.stepView(status0.find(entry => entry.key === "model"), String, on);
    same([complete.text, complete.tone], ["Done", "success"], "completed chip uses two-state vocabulary");
    same(logic.stepView(rows({}).find(entry => entry.key === "home"), String, off).text, "To do", "unreported required chip stays To do");


    // Setup steps: what each To do step offers to press, with the plugin
    // on and off. The page draws a step's own action while on and none
    // while off, where the tab's one Turn on notice stands for them
    // (Steps.stepAction); the Tools step's Review takes a press in every
    // state.
    const stepOffers = (values, missing, plugin) => items(logic.setupSections(screens, rows(values), requirements(missing))).filter(item => !item.keys).map(item => {
        const button = item.tools === true ? item.button : logic.stepAction(item.entry, requirements(missing), plugin);
        return [item.key, button === null ? null : [button.label, button.enabled]];
    });
    same(stepOffers({}, ["required-a"], off), [["model", null], ["home", null], ["account", null], ["connection", null], ["required-tools", [REVIEW, true]], ["optional-tools", null]],
        "off: no step offers Turn on and the Tools step offers Review");
    same(stepOffers(Object.assign({}, allDone, { model: { tone: "warning", text: "Needs a key", action: true } }), [], on).find(([key]) => key === "model"), ["model", ["Set model", true]],
        "on: an offered step draws its own action");
    // Account's Sign in opens a screen that needs a missing optional tool;
    // the step offers it, and its press asks for the tool first.
    const signIn = rows(Object.assign({}, allDone, { account: { tone: "warning", text: "Signed out", action: "signIn" } })).find(entry => entry.key === "account");
    const signInButton = logic.stepButton(signIn);
    same([signInButton === null ? null : [signInButton.label, signInButton.enabled, signInButton.kind], signIn.hint.includes(REVIEW)],
        [["Sign in", true, "status"], false], "on: a step whose screen lacks an optional tool offers its own action");
    // A danger action's mark reaches the button the line draws (RowAction's `markName`).
    const signOut = { key: "account", action: { label: "Sign out", icon: "log-out", tone: "danger", offered: true, tui: "out" }, aside: { label: "Remove key", icon: "key", tone: "danger", offered: true, tui: "remove" } };
    same([logic.stepButton(signOut).icon, logic.asideButton(signOut).icon], ["log-out", "key"], "on: a step's action and aside carry their marks");
    const byHand = rows(Object.assign({}, allDone, { home: blocked })).find(entry => entry.key === "home");
    same([logic.stepButton(byHand), logic.stepView(byHand, String, on).hint], [null, status.home.hint], "on: a by-hand step draws its explanation");
    const waiting = logic.stepView(rows({}).find(entry => entry.key === "home"), String, on);
    same([readiness.stepReading(rows({}).find(entry => entry.key === "home"), on, []), waiting.tone, waiting.lines.length, typeof waiting.lines[0]], ["todo", "warning", 1, "string"],
        "on, unreported: the step stays To do and names the wait on one line");
    same(logic.stepView(rows({}).find(entry => entry.key === "home"), String, off).lines, [], "off: an unreported step names no wait");
    // A Details reading that offers a core system step waits on the core's
    // first probe, whose end the plugin publishes, so while the plugin is on
    // and started it reads Checking. Any other unpublished reading reads Not
    // reported, since a plugin may leave it unpublished for good.
    const probe = { status: { access: { type: "state", label: "Access", action: { label: "Allow", system: "i2c-dev" } }, note: { type: "text", label: "Note" } } };
    const probeTexts = (values, plugin) => producer.statusRows(probe, values).map(entry => logic.statusView(entry, String, plugin).text);
    const notStarted = { ...on, failureExplanation: "This plugin could not start.", startState: "failed" };
    same([probeTexts({}, on), probeTexts({}, off), probeTexts({}, notStarted), probeTexts({}, undefined), probeTexts({ access: ready }, on)],
        [[logic.CHECKING_LINE, "Not reported"], ["Not reported", "Not reported"], ["Not reported", "Not reported"], ["Not reported", "Not reported"], ["Ready", "Not reported"]],
        "Details: an unpublished system step's reading checks while its plugin runs");

    // The neutral reading: a required step the user cannot act on, by its
    // value, or because the plugin, on, could not start, a failed build or
    // a refusal, which turning it off and on does not mend. [name, values, missing tools,
    // the plugin, Home's reading and chip tone, the step order].
    const failed = notStarted;
    const refused = { ...failed, failureExplanation: "Another plugin uses this feature." };
    const accountOpen = { tone: "warning", text: "Signed out", action: "signIn" };
    for (const [name, values, missing, plugin, reading, order] of [
        ["by its value, between To do and Done", Object.assign({}, allDone, { model: { tone: "warning", text: "Needs a key", action: true }, account: accountOpen, home: unavailable }), [], on,
            ["unavailable", "neutral"], ["model", "account", "home", "connection", "connectionKeys", "required-tools", "optional-tools"]],
        ["by its value, after a pending Tools step", Object.assign({}, allDone, { account: accountOpen, home: unavailable }), ["required-a"], on,
            ["unavailable", "neutral"], ["account", "required-tools", "home", "model", "connection", "connectionKeys", "optional-tools"]],
        ["after a failed build", {}, ["required-a"], failed,
            ["unavailable", "neutral"], ["required-tools", "model", "home", "account", "connection", "connectionKeys", "optional-tools"]],
        ["while refused", {}, ["required-a"], refused,
            ["unavailable", "neutral"], ["required-tools", "model", "home", "account", "connection", "connectionKeys", "optional-tools"]]
    ]) {
        const status = rows(values), home = status.find(entry => entry.key === "home");
        same([readiness.stepReading(home, plugin, []), logic.stepView(home, String, plugin).tone], reading, "Not available " + name + ": the chip");
        same(items(logic.setupSections(screens, status, requirements(missing), plugin)).map(item => item.key), order, "Not available " + name + ": the order");
        same(logic.stepAction(home, requirements(missing), plugin), null, "Not available " + name + ": no action");
    }
    const neutral = logic.stepView(rows(Object.assign({}, allDone, { home: unavailable })).find(entry => entry.key === "home"), String, on);
    same([neutral.hint, neutral.lines], [unavailable.hint, [unavailable.text]], "Not available by its value: the step says why and what changes it");
    for (const [name, plugin] of [["after a failed build", failed], ["while refused", refused]]) {
        const view = logic.stepView(rows({}).find(entry => entry.key === "home"), String, plugin);
        same([view.lines, view.hint, view.link], [[plugin.failureExplanation], "", null], "Not available " + name + ": the step draws the plain line alone");
    }
    same(items(logic.setupSections(screens, rows({}), requirements([]), failed)).filter(item => !item.keys && item.tools !== true)
        .map(item => logic.stepAction(item.entry, requirements([]), failed)), [null, null, null, null], "after a failed build no step draws an action");
    // Setup needed, as the Plugins list, the row's tab and the Setup tab
    // read it from the row's errors (Registry.managerRows): [name, errors,
    // missing tools, Setup needed], Home unreported throughout.
    const buildLine = "build failed: service: file:///fixture/Service.qml:12: No such type";
    const refusalLine = "refused: capability=fixture.audio held-by=acme.other";
    for (const [name, lifecycle, missing, needed] of [
        ["after a failed build", failed, [], false],
        ["after a failed build, a required tool missing", failed, ["required-a"], true],
        ["waiting for service", { ...on, startState: "starting" }, [], false],
        ["built", on, [], true],
        ["refused", refused, [], false]
    ]) same(readiness.setupNeeds(rows(homeUnreported), requirements(missing), lifecycle), needed, "Setup needed " + name);
    const disabled = { ...off, startState: "starting" };
    const disabledHome = rows({}).find(entry => entry.key === "home");
    const disabledView = logic.stepView(disabledHome, String, disabled);
    same([readiness.stepReading(disabledHome, disabled, []), disabledView.hint, disabledView.lines,
        logic.stepAction(disabledHome, [], disabled), readiness.setupNeeds([disabledHome], [], disabled)],
        ["todo", status.home.hint, [], null, false], "a disabled plugin has no service but keeps its step's reading and hint");
    const pending = { tone: "info", text: "Working", pending: true };
    for (const [value, accepted] of [[pending, true], [{ ...pending, pending: "true" }, false],
        [{ ...pending, tone: "ok" }, false], [{ ...pending, available: false }, false], [{ ...pending, action: true }, false]]) {
        const written = producer.statusWrite(manifest, {}, "home", value);
        same(written.ok, accepted, "pending is an exclusive typed publication");
        if (accepted)
            same(rows(written.values).find(entry => entry.key === "home").value.pending, true, "published pending reaches the Setup reading");
    }
    for (const [name, value, lifecycle, expected, target] of [
        ["unpublished before service builds", undefined, { ...on, startState: "starting" }, "checking", null],
        ["service refusal", undefined, failed, "unavailable", null],
        ["service refusal with a cached ready report", ready, failed, "unavailable", null],
        ["reported progress", pending, on, "checking", null],
        ["reported setup", blocked, on, "todo", "Setup/home"],
        ["reported unavailable", unavailable, on, "unavailable", null],
        ["finished", ready, on, null, null],
        ["turned off", blocked, off, null, null]
    ]) {
        const status = rows(value === undefined ? {} : { home: value });
        const block = readiness.block(on.id, ["home"], status, [], lifecycle);
        const home = block === null ? null : block[0];
        same([home && home.state, home && home.pageReference && home.pageReference.tab], [expected, target], "field readiness: " + name);
        if (lifecycle === failed) same(home.explanation, logic.stepView(status.find(entry => entry.key === "home"), String, lifecycle).lines[0], "pane and Setup share the failure");
    }

    // A step a missing or outdated tool blocks, required or optional, as a
    // required step waits on an optional tool: [name, missing tools, the
    // action kind on Home's own row, Setup needed]. The step stays To do
    // until its plugin publishes again after the scan that found its tool;
    // Review is offered while one of the plugin's tools lacks.
    for (const [name, missing, want, needed] of [
        ["a missing required tool", ["required-a"], "tools", true],
        ["an outdated required tool", null, "tools", true],
        ["a missing optional tool alone", ["optional-tool"], "tools", true],
        ["every tool present", [], null, true]
    ]) {
        const reqs = missing === null ? outdated : requirements(missing);
        const status = rows(Object.assign({}, allDone, { home: toolBlocked }));
        const home = items(logic.setupSections(screens, status, reqs, on)).find(item => item.key === "home");
        same([home.button === null ? null : home.button.kind, readiness.setupNeeds(status, reqs, on)], [want, needed], "tools: " + name);
        const drawn = logic.stepAction(home.entry, reqs, on);
        same(drawn === null ? null : [drawn.kind, drawn.enabled], want === null ? null : ["tools", true], "tools: " + name + ": the step's own row draws Review");
    }
    same(items(sections).find(item => item.key === "model").button, null, "unoffered required action draws nowhere");
    // Rescans restart the smoke publisher. Its absent check is unreported,
    // not an offered action blocked by a tool. The action owner reads only
    // the published state; missing tools are handled on its press.
    for (const [name, key, values, missing, plugin, want] of [
        ["required tool present", "model", { model: { tone: "warning", text: "Needs setup", action: true } }, [], on, ["status", true]],
        ["required tool missing", "model", { model: { tone: "warning", text: "Needs setup", action: true } }, ["required-a"], on, ["status", true]],
        ["optional tool missing", "account", { account: { tone: "warning", text: "Signed out", action: "signIn" } }, ["optional-tool"], on, ["status", true]],
        ["required tool outdated", "model", { model: { tone: "warning", text: "Needs setup", action: true } }, [], on, ["status", true]],
        ["reported without action", "model", { model: blocked }, ["required-a"], on, null],
        ["completed", "model", { model: ready }, ["required-a"], on, null],
        ["unreported after rescan", "model", {}, ["required-a"], on, null],
        ["by-hand explanation", "home", { home: blocked }, ["required-a"], on, null],
        ["disabled", "model", {}, ["required-a"], off, null]
    ]) {
        const current = page(values, missing);
        if (name === "required tool outdated") current.requirements = outdated;
        const currentEntry = current.status.find(entry => entry.key === key);
        const button = logic.stepAction(currentEntry, current.requirements, plugin);
        same(button === null ? null : [button.kind, button.enabled], want, "step action owner: " + name);
    }

    // An optional step, declared before a required one: Setup reads it
    // Optional in the neutral tone after the required steps that are not
    // done, To do and Not available, and before the Done ones, offers its
    // own action, and raises neither Setup needed nor the tab's mark, which
    // read setupNeeds; the required step beside it still raises them. Done,
    // it reads Done; an optional warning/danger keeps its problem text and
    // tone without changing readiness or rank. One the user cannot act on
    // keeps its unavailable reading and
    // still follows a required step that reads Not available, as Power's
    // Disk sleep follows Wake sources; a hidden value takes it off Setup.
    // [name, values, its reading, its chip, Setup needed, the step order].
    const optionalStatus = {
        extra: { type: "state", label: "Extra", setup: "optional", action: { label: "Configure feature", tui: "feature" } },
        need: { type: "state", label: "Need", setup: true, action: { label: "Set model", tui: "required" } }
    };
    const optionalManifest = Object.assign({}, manifest, { status: optionalStatus });
    const optionalRows = values => producer.statusRows(optionalManifest, values);
    const extraOpen = { tone: "info", text: "Not set up", action: true };
    const needOpen = { tone: "warning", text: "Needs a key", action: true };
    for (const [name, values, reading, chip, needed, order] of [
        ["open beside a done required step", { extra: extraOpen, need: ready }, "optional", ["Optional", "neutral"], false, ["extra", "need"]],
        ["open beside a required step To do", { extra: extraOpen, need: needOpen }, "optional", ["Optional", "neutral"], true, ["need", "extra"]],
        ["warning beside a done required step", { extra: blocked, need: ready }, "optional", [blocked.text, "warning"], false, ["extra", "need"]],
        ["danger beside a required step To do", { extra: { tone: "danger", text: "Feature failed" }, need: needOpen }, "optional", ["Feature failed", "danger"], true, ["need", "extra"]],
        ["unreported", { need: ready }, "optional", ["Optional", "neutral"], false, ["extra", "need"]],
        ["done", { extra: ready, need: ready }, "done", ["Done", "success"], false, ["extra", "need"]],
        ["not available", { extra: unavailable, need: ready }, "unavailable", [unavailable.text, "warning"], false, ["extra", "need"]],
        ["open beside a required step Not available", { extra: extraOpen, need: unavailable }, "optional", ["Optional", "neutral"], false, ["need", "extra"]],
        ["not available beside a required step Not available", { extra: unavailable, need: unavailable }, "unavailable", [unavailable.text, "warning"], false, ["need", "extra"]]
    ]) {
        const current = optionalRows(values), extra = current.find(entry => entry.key === "extra"), view = logic.stepView(extra, String, on);
        same([readiness.stepReading(extra, on, []), view.text, view.tone], [reading === "optional" ? "todo" : reading].concat(reading === "unavailable" ? ["Not available", "neutral"] : chip), "optional step " + name + ": the chip");
        same(readiness.setupNeeds(current, [], on), needed, "optional step " + name + ": Setup needed");
        same(items(logic.setupSections(screens, current, [], on)).map(item => item.key), order, "optional step " + name + ": the order");
    }
    // The Optional tools step stands after the optional steps that are not
    // done while an optional tool is missing, before every Done step, and
    // last once none is: [name, values, missing tools, the step order].
    for (const [name, values, missing, order] of [
        ["a pending Optional tools step beside Done steps", { extra: ready, need: ready }, ["optional-tool"], ["optional-tools", "extra", "need", "required-tools"]],
        ["a pending Optional tools step after an open optional step", { extra: extraOpen, need: ready }, ["optional-tool"], ["extra", "optional-tools", "need", "required-tools"]],
        ["a done Optional tools step", { extra: extraOpen, need: ready }, [], ["extra", "need", "required-tools", "optional-tools"]]
    ]) same(items(logic.setupSections(screens, optionalRows(values), requirements(missing), on)).map(item => item.key), order, "optional step: " + name + ": the order");
    const extraStep = values => optionalRows(values).find(entry => entry.key === "extra");
    const extraOffer = (values, plugin) => { const b = logic.stepAction(extraStep(values), [], plugin); return b === null ? null : b.label; };
    same([extraOffer({ extra: extraOpen }, on), extraOffer({ extra: extraOpen }, off), extraOffer({ extra: ready }, on)], ["Configure feature", null, null],
        "optional step: its own action while on, none while off or once done");
    same([producer.statusWrite(optionalManifest, {}, "extra", { hidden: true }).ok, producer.statusWrite(optionalManifest, {}, "need", { hidden: true }).ok], [true, false],
        "optional step: a hidden value is admitted on an optional step alone");
    same(items(logic.setupSections(screens, optionalRows({ extra: { hidden: true }, need: ready }), [], on)).map(item => item.key), ["need"], "optional step: a hidden value takes it off Setup");
    same(logic.detailEntries(optionalRows({})).map(entry => entry.key), [], "optional step: Details draws no step");
    // An optional step a missing optional tool blocks reads Optional, offers
    // Review on its own row and raises no Setup needed.
    const extraTools = optionalRows({ extra: { tone: "info", text: "Needs its tool", action: "tools" }, need: ready }).find(entry => entry.key === "extra");
    const optionalMissing = requirements(["optional-tool"]);
    same([readiness.stepReading(extraTools, on, optionalMissing), (logic.stepButton(extraTools, optionalMissing) || {}).kind, readiness.setupNeeds([extraTools], optionalMissing, on)],
        ["todo", "tools", false], "optional step: a missing optional tool offers Review on its row");
    same(readiness.block(on.id, ["extra", "optional-tools"], [extraTools], optionalMissing, on).map(step => step.pageReference.tab),
        ["Setup/extra", "Setup/optional-tools"], "optional blockers link to both exact rows");
    same(readiness.block(on.id, ["optional-tools"], [], [], on), null, "an absent tool group has no dead link");
    // An optional state step and an optional presence step beside a
    // required one: [name, values, the step order, Setup needed]. Optional
    // steps alone keep Setup and never need setup.
    const mixedManifest = { tui: tui, requirements: [], status: { needed: { type: "state", label: "Needed", setup: true },
        extra: { type: "state", label: "Extra", setup: "optional", action: { label: "Configure feature", tui: "feature" } }, other: { type: "presence", label: "Other", setup: "optional" } } };
    const mixedScreens = producer.listedTuis(mixedManifest);
    const notAdded = { tone: "warning", text: "Not set up", action: true };
    for (const [name, values, order, needed] of [
        ["unreported", {}, ["needed", "extra", "other"], true],
        ["the required step open", { needed: blocked, extra: notAdded, other: "absent" }, ["needed", "extra", "other"], true],
        ["the required step done", { needed: ready, extra: notAdded, other: "absent" }, ["extra", "other", "needed"], false],
        ["the required step not available", { needed: unavailable, extra: notAdded }, ["needed", "extra", "other"], false],
        ["an optional step done", { needed: blocked, extra: ready, other: "absent" }, ["needed", "other", "extra"], true],
        ["every step done", { needed: ready, extra: ready, other: "present" }, ["needed", "extra", "other"], false],
        ["an optional step the user cannot act on", { needed: ready, extra: unavailable, other: "absent" }, ["extra", "other", "needed"], false]
    ]) {
        const steps = producer.statusRows(mixedManifest, values);
        same(items(logic.setupSections(mixedScreens, steps, [], on)).map(item => item.key), order, "optional steps " + name + ": the order");
        same(readiness.setupNeeds(steps, [], on), needed, "optional steps " + name + ": Setup needed");
    }
    const onlyOptional = { tui: tui, requirements: [], status: { extra: mixedManifest.status.extra } };
    same(logic.setupTab(logic.setupSections(producer.listedTuis(onlyOptional), producer.statusRows(onlyOptional, {})), []), true, "optional steps alone keep Setup");
    same(readiness.setupNeeds(producer.statusRows(onlyOptional, {}), [], on), false, "optional steps alone never need setup");

    // The tab of each `rows` entry, by the placement statusRows carries: a
    // Settings list on Settings alone, a Setup list on Setup alone, any
    // other on Details as a section of its own, never as a Details reading.
    const listRows = producer.statusRows({ requirements: [], tui: {}, status: { pairs: { type: "rows", label: "Pairs", settings: true },
        steps: { type: "rows", label: "Steps", tab: "setup" }, history: { type: "rows", label: "History" } } }, {});
    same(["Settings", "Setup", "Details"].map(tab => logic.rowsEntries(listRows, tab).map(entry => entry.key)).concat([logic.detailEntries(listRows).map(entry => entry.key)]),
        [["pairs"], ["steps"], ["history"], []], "rows: each list on its own tab, as a section");

    // The status value judge: [name, the manifest, entry, value, admitted].
    const noRequiredTool = Object.assign({}, manifest, { requirements: manifest.requirements.filter(row => row.optional) });
    const noRequirement = Object.assign({}, manifest, { requirements: [] });
    for (const [name, judged, key, value, admitted] of [
        ["tools on a required step of a plugin with a required tool", manifest, "home", toolBlocked, true],
        ["tools on a required step of a plugin with optional tools alone", noRequiredTool, "home", toolBlocked, true],
        ["tools on an optional step", optionalManifest, "extra", toolBlocked, true],
        ["tools on a plugin with no requirement", noRequirement, "home", toolBlocked, false],
        ["tools on a Details fact", manifest, "fact", toolBlocked, false],
        ["Not available on a required step", manifest, "home", unavailable, true],
        ["Not available on a Details fact", manifest, "fact", unavailable, false],
        ["Not available on an optional step", optionalManifest, "extra", unavailable, true],
        ["Not available on a done step", manifest, "home", Object.assign({}, unavailable, { tone: "ok" }), false],
        ["Not available with an action", manifest, "model", Object.assign({}, unavailable, { action: true }), false],
        ["Not available with tools", manifest, "home", Object.assign({}, unavailable, { action: "tools" }), false],
        ["available true", manifest, "home", Object.assign({}, unavailable, { available: true }), false],
        ["Not available with no hint", manifest, "home", (({ hint, ...value }) => value)(unavailable), false]
    ]) same(producer.statusWrite(judged, {}, key, value).ok, admitted, "judge: " + name);
    // A `tools` value adds no second install route: the entry's own act
    // offers nothing for it, whether it declares one action or several.
    for (const key of ["model", "account"]) {
        const values = Object.assign({}, allDone, { [key]: toolBlocked });
        let request = null;
        assert.doesNotThrow(() => { request = producer.statusActionRequest(manifest, "fixture", true, values, key); }, "act on a tools value: " + key);
        same(request, { ok: false, answer: producer.statusActionRefusal(key, "not-offered") }, "act on a tools value: " + key);
        same(rows(values).find(entry => entry.key === key).action.offered, false, "act on a tools value: " + key + ": its declared action is not offered");
    }

    // A file action and a value's own info. A Setup step that declares a
    // file action offers it as its status action, and the act opens its
    // path as the plugin's own edit run; a state value's `info` stands in
    // the entry's while present, judged as an entry's.
    const filedStatus = Object.assign({}, status, { notes: { type: "state", label: "Notes", setup: true, info: "Notes hold what the fixture reads",
        action: { label: "Open notes", file: "~/.local/share/fixture/notes.md" } } });
    const filed = Object.assign({}, manifest, { status: filedStatus });
    const tooLong = { tone: "warning", text: "Notes are too long", action: true, info: "The fixture reads the first 4 KB of the notes, so the rest never reaches it" };
    same(producer.statusError(filedStatus, ["status", "tui"], tui, undefined), "", "file action: a file action is admitted");
    for (const [name, path, scripts] of [
        ["a path that climbs out", "~/../notes.md", tui],
        ["a path with a control character", "notes\n.md", tui],
        ["an empty path", "", tui],
        ["a path that is no string", 3, tui],
        ["a manifest whose script is named edit", "~/notes.md", Object.assign({ edit: { entry: null, requires: [] } }, tui)]
    ]) {
        const bad = Object.assign({}, filedStatus, { notes: Object.assign({}, filedStatus.notes, { action: { label: "Open notes", file: path } }) });
        assert.ok(producer.statusError(bad, ["status", "tui"], scripts, undefined).startsWith("status.notes.action.file "), "file action: " + name + " is refused at its path");
    }
    same(producer.statusActionRequest(filed, "fixture", true, { notes: tooLong }, "notes"), { ok: true, kind: "file", path: "~/.local/share/fixture/notes.md" }, "file action: the act opens the declared path");
    same(producer.statusActionRequest(filed, "fixture", true, { notes: ready }, "notes"), { ok: false, answer: producer.statusActionRefusal("notes", "not-offered") }, "file action: a done step offers no file");
    const filedRows = values => producer.statusRows(filed, values);
    const notesStep = values => items(logic.setupSections(screens, filedRows(values), manifest.requirements, on)).find(item => item.key === "notes");
    same(((b) => [b.kind, b.label, b.enabled])(notesStep({ notes: tooLong }).button), ["status", "Open notes", true], "file action: a Setup step offers Open file on the status route");
    same(notesStep({ notes: ready }).button, null, "file action: a done step offers no file");
    same(producer.statusWrite(filed, {}, "notes", tooLong).ok, true, "value info: a value with its own info is admitted");
    for (const [name, info] of [["empty", ""], ["past the bound", "x".repeat(producer.INFO_MAX + 1)], ["no string", 4]])
        same(producer.statusWrite(filed, {}, "notes", Object.assign({}, tooLong, { info: info })).ok, false, "value info: an info " + name + " is refused");
    same(filedRows({ notes: tooLong }).find(row => row.key === "notes").info, tooLong.info, "value info: a value's info stands in the entry's");
    same(filedRows({ notes: ready }).find(row => row.key === "notes").info, "Notes hold what the fixture reads", "value info: without its own info the entry's applies");
    same(filedRows({}).find(row => row.key === "notes").info, "Notes hold what the fixture reads", "value info: an unreported step reads the entry's info");
    same(logic.stepView(notesStep({ notes: tooLong }).entry, String, on).info, tooLong.info, "value info: the Setup step draws the value's info");

    // A file action whose path its value supplies: a folder the user
    // chooses in Settings is the writer's to know, so the action declares
    // `file: true` and the value that offers it carries the path, judged as
    // a declared path is. The value carries `file` exactly while it offers
    // such an action.
    const chosenStatus = Object.assign({}, filedStatus, { homeFiles: { type: "state", label: "Home files", setup: true,
        actions: { agents: { label: "Open AGENTS.md", file: true }, skills: { label: "Open skills folder", file: true }, notes: { label: "Open notes", file: "notes.md" } } } });
    const chosen = Object.assign({}, manifest, { status: chosenStatus });
    const agentsLong = { tone: "warning", text: "AGENTS.md is long", action: "agents", file: "/srv/home/AGENTS.md" };
    const skillsFull = { tone: "warning", text: "Too many skills", action: "skills", file: "~/jarvis/skills/" };
    same(producer.statusError(chosenStatus, ["status", "tui"], tui, undefined), "", "file value: a file action whose value supplies the path is admitted");
    assert.ok(producer.statusError(Object.assign({}, chosenStatus, { held: { type: "presence", label: "Held", action: { label: "Open held", file: true } } }), ["status", "tui"], tui, undefined)
        .startsWith("status.held.action.file "), "file value: a presence entry, which carries no path, is refused a value path");
    same(producer.statusWrite(chosen, {}, "homeFiles", agentsLong).ok, true, "file value: a value naming its file action with a path is admitted");
    same(producer.statusActionRequest(chosen, "fixture", true, { homeFiles: agentsLong }, "homeFiles"), { ok: true, kind: "file", path: "/srv/home/AGENTS.md" }, "file value: the act opens the value's path");
    same(producer.statusActionRequest(chosen, "fixture", true, { homeFiles: skillsFull }, "homeFiles"), { ok: true, kind: "file", path: "~/jarvis/skills/" }, "file value: the act opens the value's folder");
    for (const [name, value] of [
        ["a value naming a file action without its path", { tone: "warning", text: "AGENTS.md is long", action: "agents" }],
        ["a value path beside a declared path", { tone: "warning", text: "Notes are long", action: "notes", file: "/srv/home/notes.md" }],
        ["a value path with no action", { tone: "ok", text: "Ready", file: "/srv/home/AGENTS.md" }],
        ["a value path on a done step", { tone: "ok", text: "Ready", action: false, file: "/srv/home/AGENTS.md" }],
        ["a value path that climbs out", Object.assign({}, agentsLong, { file: "/srv/home/../AGENTS.md" })],
        ["a value path with a control character", Object.assign({}, agentsLong, { file: "/srv/home/AGENTS\n.md" })],
        ["an empty value path", Object.assign({}, agentsLong, { file: "" })]
    ])
        same(producer.statusWrite(chosen, {}, "homeFiles", value).ok, false, "file value: " + name + " is refused");
    same(producer.statusWrite(filed, {}, "notes", Object.assign({}, tooLong, { file: "/srv/home/notes.md" })).ok, false, "file value: a value path beside the entry's declared path is refused");
    const chosenStep = values => items(logic.setupSections(screens, producer.statusRows(chosen, values), manifest.requirements, on)).find(item => item.key === "homeFiles");
    same(((b) => [b.kind, b.label, b.enabled])(chosenStep({ homeFiles: skillsFull }).button), ["status", "Open skills folder", true], "file value: a Setup step offers the value's file action on the status route");

    // Details facts: [name, entry, published values, the plugin, what the
    // fact offers]. A former Settings entry keeps its action beside its
    // fact: a fact that holds work offers a press, Turn on while the
    // plugin is off, and one whose feature is set up offers none.
    for (const [name, key, values, plugin, want] of [
        ["off: a former Settings entry offers Turn on", "optional", {}, off, [[TURN_ON, true]]],
        ["off: a fact that declares no action offers nothing", "fact", {}, off, []],
        ["on: a former Settings entry offers its action", "optional", allDone, on, [["Configure feature", true]]],
        ["on: a fact whose feature is set up offers nothing", "optional", Object.assign({}, allDone, { optional: ready }), on, []],
        ["on: a fact not reported yet offers nothing", "ownedState", {}, on, []],
        ["on: a fact that declares no action offers nothing", "fact", allDone, on, []]
    ]) same(offers(buttonsOf(key, values, plugin)), want, "Details: " + name);
    same(buttonsOf("optional", allDone, on).action.kind, "status", "Details: a fact's action takes the status route its entry's replies are kept under");
    same(logic.freeScreens(screens, status0, "Settings", on).map(screen => screen.name), ["configure"], "settings screens stay in More settings");
    same(logic.freeScreens(screens, status0, "Details", on).map(screen => [screen.name, screen.enabled]), [["chore", true], ["extra", true]], "task screens alone stay in Details");
    for (const place of ["Settings", "Details"]) {
        const held = logic.freeScreens(screens, status0, place, off);
        same([held.every(screen => !screen.enabled && screen.reason === logic.offReason(off.name)), logic.withheldHint(held)], [true, logic.offReason(off.name)], "off: " + place + " screens take no press and name why");
        same(logic.withheldHint(logic.freeScreens(screens, status0, place, on)), "", "on: " + place + " screens name no reason");
    }
    same(logic.itemView({ access: "connect", value: "absent", tone: "info" }), { tone: "", text: "" }, "absent stored key gives Add key its place");
    same(logic.itemView({ access: "disconnect", value: "present", tone: "success" }, true), { tone: "success", text: "Done", reason: "" }, "required stored key uses Done");
    same(logic.itemView({ access: "connect", value: "locked", tone: "info" }, true), { tone: "warning", text: "To do", reason: "Locked" }, "required blocked key keeps its reason outside the chip");
    same(logic.itemView({ access: "connect", value: "absent", tone: "warning" }, true), { tone: "warning", text: "To do", reason: "" }, "required absent key leaves its reason to To do and Add key");
    // A stored key beside its Settings field draws no chip, whatever its
    // presence: [presence, whether it reads text, whether in the danger
    // colour, whether a sentence under it says what the user can do].
    for (const [presence, reads, danger, noted] of [
        ["present", true, false, false], ["absent", false, false, false], ["locked", true, false, true],
        ["unavailable", true, false, true], ["unsafe", true, true, false], ["signed-out", true, false, false]
    ]) {
        const got = logic.keyView({ access: "connect", value: presence, tone: "warning" }, on);
        same([got.tone, got.text !== "", got.danger, got.note !== ""], ["", reads, danger, noted], "Settings: a " + presence + " key reads plain text");
        // A signed-out account reads the same on both tabs.
        if (reads && presence !== "signed-out") assert.notEqual(got.text, logic.itemView({ access: "connect", value: presence, tone: "warning" }).text, "Settings: a " + presence + " key reads what is stored, not the Details reading");
    }
    // The step a key's note links while the tool the core reads keys with
    // is missing: [name, the plugin's requirements, whether it is optional,
    // or null for no step].
    const keyTool = (state, optional, name) => ({ name: name || "secret-tool", title: name || "secret-tool", optional: optional, state: state });
    for (const [name, requirements, optional] of [
        ["an optional key tool missing", [keyTool("missing", true)], true],
        ["a required key tool missing", [keyTool("missing", false)], false],
        ["the key tool present", [keyTool("present", true)], null],
        ["another tool missing", [keyTool("missing", true, "curl")], null],
        ["no tools declared", [], null]
    ]) same(logic.keyToolStep(requirements), optional === null ? "" : logic.toolsStep(requirements, optional).label, "Settings: " + name + ": the step a key's note links");
    // An unavailable key while that tool is missing links the step that
    // installs it on the plugin's Setup tab, in place of the keyring's
    // remedy; a locked key's note does not depend on the tool.
    const toolMissing = Object.assign({}, on, { keyTool: logic.keyToolStep([keyTool("missing", true)]) });
    const noteOf = (presence, plugin) => logic.keyView({ access: "connect", value: presence, tone: "warning" }, plugin).note;
    assert.notEqual(noteOf("unavailable", toolMissing), noteOf("unavailable", on), "Settings: an unavailable key names the missing key tool, not the keyring");
    assert.ok(noteOf("unavailable", toolMissing).includes("](page:" + on.id + "/Setup)"), "Settings: an unavailable key links its plugin's Setup tab while the key tool is missing");
    assert.ok(!noteOf("unavailable", on).includes("](page:"), "Settings: an unavailable key with its tool present links no step");
    same(noteOf("locked", toolMissing), noteOf("locked", on), "Settings: a locked key's note does not read the key tool");
    // A key's note reads alone under a key with no hint, and after the
    // key's hint otherwise: one sentence with no full stop, and two each
    // ending with one, as the manifest judge holds a hint (§ Copy).
    const keyNotes = ["locked", "unavailable"].flatMap(presence => [noteOf(presence, on), noteOf(presence, toolMissing)]);
    same(keyNotes.filter(note => !producer.hintFits(note)), [], "Settings: a key's note alone keeps the one-sentence hint rule");
    same(keyNotes.map(note => logic.hintOf(["Each key unlocks the feature", note])).filter(hint => !producer.hintFits(hint) || producer.hintSentences(hint).length !== 2), [],
        "Settings: a key's note after its hint makes two sentences, each ending with a full stop");
    // A stored key list beside its Settings field: what it draws for the
    // plugin's state and its published list.
    const keyEntry = (report, value, hint) => ({ key: "keys", type: "presenceList", label: "Workspaces", hint: hint, info: "", report: report, value: value });
    const keyItem = (label, more) => Object.assign({ label: label, value: "absent", hint: "", info: "", tone: "warning", secret: "acme:" + label, access: "connect" }, more);
    const failedOn = { ...on, failureExplanation: "Fixture could not start.", startState: "failed" };
    const keysOf = (entryValue, plugin) => logic.keyListView(entryValue, plugin);
    const offKeys = keysOf(keyEntry("reported", [keyItem("A")], "None listed"), off);
    same([offKeys.items.length, offKeys.note !== "" && offKeys.note !== "None listed"], [0, true], "Settings: an off plugin's key list draws no key and says why");
    const finding = keysOf(keyEntry("unreported", null, "None listed"), on);
    same([finding.items.length, finding.note !== "" && finding.note !== offKeys.note && finding.note !== "None listed"], [0, true], "Settings: a starting plugin's key list says it is finding its keys");
    // Its own sentences stand where the list's hint does, so they keep the
    // hint's copy rule, the manifest judge's
    // (docs/architecture/design-system.md § Copy).
    same([offKeys.note, finding.note].filter(note => !producer.hintFits(note)), [], "Settings: a key list's own sentences keep the one-sentence hint rule");
    same(keysOf(keyEntry("unreported", null, "None listed"), failedOn), { items: [], note: failedOn.failureExplanation }, "Settings: a key list of a plugin that could not start says why");
    same(keysOf(keyEntry("reported", [], "None listed"), on), { items: [], note: "None listed" }, "Settings: an empty key list reads its hint");
    assert.notEqual(keysOf(keyEntry("reported", [], ""), on).note, "", "Settings: an empty key list with no hint still reads a sentence");
    const listed = keysOf(keyEntry("reported", [keyItem("A", { hint: "Its own" }), keyItem("B")], "Each key unlocks the feature"), on);
    same([listed.note, listed.items.map(item => [item.key, item.hint])], ["", [["secret acme:A", "Its own"], ["secret acme:B", "Each key unlocks the feature"]]], "Settings: each key reads its own hint, else its list's");
    same(logic.itemsKeyed([{ secret: "provider:key", label: "Provider" }, { secret: "", label: "Local" }, { secret: "", label: "Local" }]).map(item => item.key), ["secret provider:key", "label Local", "label Local 2"], "stored key rows keep stable identities");
    // A failed install (the manager's installFailures entry): each step
    // that offers Review for a tool whose package the install held offers
    // Try again in its place, and the first of them alone draws the
    // install's last lines (Steps.failedView): [name, manager, packages,
    // want as [key, button kind, draws the lines] per step].
    const failure = { action: "install", manager: "pacman", packages: ["pkg-a", "pkg-b"], lines: ["error: failed retrieving file", "error: failed to commit transaction"], run: "1-1", key: "core/requirements-install", path: "/run/r.json" };
    const done = [["model", null, null], ["account", null, null], ["connection", null, null]];
    const failedRows = [
        ["a required tool's install fails its steps alone", "pacman", ["pkg-a", "pkg-b"], [["home", "retry", true], ["required-tools", "retry", false], ["optional-tools", "tools", null]]],
        ["an optional tool's install fails its steps alone", "pacman", ["pkg-optional"], [["home", "retry", true], ["required-tools", "tools", null], ["optional-tools", "retry", false]]],
        ["another manager's package of the same name fails the tool it installs", "aur", ["pkg-a"], [["home", "retry", true], ["required-tools", "tools", null], ["optional-tools", "retry", false]]],
        ["a package no lacking tool names fails no step", "pacman", ["pkg-other"], [["home", "tools", null], ["required-tools", "tools", null], ["optional-tools", "tools", null]]],
    ];
    for (const [name, manager, packages, want] of failedRows) {
        const drawn = items(logic.setupSections(screens, rows(Object.assign({}, allDone, { home: toolBlocked })), requirements(["required-a", "optional-tool"]), on, Object.assign({}, failure, { manager: manager, packages: packages })))
            .filter(item => !item.keys).map(item => [item.key, item.button === null ? null : item.button.kind, item.failure === undefined ? null : item.failure.lines]);
        same(drawn, want.concat(done), "a failed install: " + name);
    }
    same(items(logic.setupSections(screens, rows(Object.assign({}, allDone, { home: toolBlocked })), requirements(["required-a"]), on, null)).filter(item => item.failure !== undefined), [],
        "no failure: no step reads failed");
    const failedHome = logic.failedView(logic.stepView(rows(Object.assign({}, allDone, { home: toolBlocked })).find(entry => entry.key === "home"), String, on), failure, true);
    same([failedHome.text, failedHome.tone, failedHome.lines.length, failedHome.output], [logic.STEP_CHIPS.failed.text, "danger", 1, failure.lines], "a failed step reads Failed in the danger tone, what failed as its one line, and the last lines apart");
    same(failure.packages.every(name => failedHome.lines[0].includes(name)) && !/pkg run|pacman/.test(failedHome.lines[0]), true, "what failed names its packages and no command");
    same([logic.failedView(failedHome, failure, false).lines.length, logic.failedView(failedHome, failure, false).output], [1, []], "a later failed step names what failed alone");
    for (const [errors, tone] of [
        [[], "warning"],
        [["hyprland: SUPER+COMMA for acme.example:toggle skipped: already bound by acme.other"], "warning"],
        [[buildLine], "danger"],
        [[refusalLine], "danger"],
        [["hyprland: SUPER+COMMA for acme.example:toggle skipped: already bound by acme.other", buildLine], "danger"]
    ]) same(readiness.problemTone(errors), tone, "problem tone follows start failure");
    const excluded = producer.requirementRows({ requirements: producer.normalRequirements([
        { command: "need-two", packages: { aur: "need-two" }, purpose: "Animates the screensaver text art" }
    ]) }, ["need-two"], {}, { primary: { id: "pacman", binary: "pacman" }, overlays: [{ id: "aur", binary: "paru" }], sources: [],
        aurAvailability: { machine: "aarch64", packages: { "need-two": { arches: ["x86_64"] } } } });
    const excludedTools = logic.toolsStep(excluded, false);
    same([excludedTools.done, excludedTools.available, excludedTools.button],
        [false, false, null], "architecture exclusion: a required tool is unfinished but has no install action");
    const excludedItem = items(logic.setupSections({}, [], excluded, on))[0];
    same([readiness.stepReading(excludedItem.entry, on, excluded), excludedItem.button, readiness.setupNeeds([], excluded, on)],
        ["unavailable", null, false], "architecture exclusion: Setup shows an unavailable step with no actionable warning");
    same(logic.stepButton(rows({ home: toolBlocked }).find(entry => entry.key === "home"), excluded), null,
        "architecture exclusion: a blocked step offers no impossible tool install");
    const excludedBlockedStatus = rows({ home: toolBlocked }).filter(entry => entry.key === "home");
    const excludedHome = items(logic.setupSections({}, excludedBlockedStatus, excluded, on)).find(item => item.key === "home");
    same([readiness.stepReading(excludedHome.entry, on, excluded), excludedHome.button, readiness.setupNeeds(excludedBlockedStatus, excluded, on)],
        ["unavailable", null, false], "architecture exclusion: tool-blocked work never reads To do without an action");
    const requestOnlyOwner = { requirements: producer.normalRequirements([
        { command: "request-tool", optional: true, requestOnly: true, floor: "2.0.0", packages: { pacman: "builder" }, purpose: "Builds the optional feature" }
    ]) };
    for (const [state, missing, versions] of [
        ["present", [], {}], ["missing", ["request-tool"], {}], ["outdated", [], { "request-tool": "1.0.0" }]
    ]) {
        const held = producer.requirementRows(requestOnlyOwner, missing, versions);
        const passive = logic.setupSections(screens, [], held);
        same([held[0].state, logic.detailRequirements(held), passive, logic.setupTab(passive, held), readiness.setupNeeds([], held, on)],
            [state, [], [], false, false], "request-only tools have no passive placement: " + state);
        const mixed = requirements([]).concat(held);
        same([logic.detailRequirements(mixed).map(row => row.name), items(logic.setupSections(screens, [], mixed)).map(item => item.key)],
            [["required-a", "required-b", "optional-tool", "org.example.Tool", "automatic-tool"], ["required-tools", "optional-tools"]],
            "request-only tools preserve ordinary tools and completed required work: " + state);
    }
    const requestFailure = { action: "install", manager: "pacman", packages: ["builder"], lines: [] };
    const mixedFailureRows = requirements(["optional-tool"]).concat(producer.requirementRows(requestOnlyOwner, ["request-tool"], {}));
    const ordinaryStep = items(logic.setupSections(screens, [], mixedFailureRows, on, requestFailure)).find(item => item.key === "optional-tools");
    same([Object.hasOwn(ordinaryStep, "failure"), ordinaryStep.button.kind], [false, "tools"], "request-only failure does not mark an unrelated passive tools step failed");
}

// Mask comments and strings before counting braces, so explanatory text
// cannot change the source check's reach.
function setupBody(source) {
    const masked = source.replace(/\/\*[\s\S]*?\*\/|\/\/[^\n]*|"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'/g, text => text.replace(/[^\n]/g, " "));
    const match = /\bColumn\s*\{\s*id:\s*setupPage\b/.exec(masked);
    assert.ok(match, "Setup source check locates the actual Setup body");
    const start = masked.indexOf("{", match.index);
    let depth = 1, end = start + 1;
    for (; depth > 0 && end < masked.length; end++) {
        if (masked[end] === "{") depth++;
        if (masked[end] === "}") depth--;
    }
    assert.equal(depth, 0, "Setup source check reaches the body's closing brace");
    return masked.slice(start + 1, end - 1);
}
function verifyPage(source) { assert.doesNotMatch(setupBody(source), /\bButton\s*\{/, "Setup actions never declare a boxed Button"); }
verify(loadSteps(file), load(producerFile));
verifyPage(fs.readFileSync(pageFile, "utf8"));
const controls = [
    ["a failed install keeps Review", "item.button = retryButton();", "", "a failed install: a required tool's install fails its steps alone"],
    ["every failed step draws the lines", "first = false;", "", "a failed install: a required tool's install fails its steps alone"],
    ["every step that offers Review reads failed", "            if (!failedBy(rows, failure)) return;\n", "", "a failed install: a required tool's install fails its steps alone"],
    ["a failed tool is one of the step's own", 'return row.optional === (item.entry.setup === "optional") && !row.requestOnly; }) : required;', "return true; }) : required;", "a failed install: a required tool's install fails its steps alone"],
    ["a failed package is the failed manager's", "failure.packages.indexOf(row.packages[failure.manager]) !== -1;", "Object.keys(row.packages).some(function (m) { return failure.packages.indexOf(row.packages[m]) !== -1; });", "a failed install: a required tool's install fails its steps alone"],
    ["the last lines draw among the plain lines", 'lines: [failureText(failure) + (unread ? FAILURE_UNREAD : "")],', 'lines: [failureText(failure) + (unread ? FAILURE_UNREAD : "")].concat(lines ? failure.lines : []),', "a failed step reads Failed in the danger tone"],
    ["Optional reads in a warning tone", 'optional: { text: "Optional", tone: "neutral" }', 'optional: { text: "Optional", tone: "warning" }', "tools steps an optional tool missing"],
    ["an optional problem reads as Optional", '? view : STEP_CHIPS.optional', '? STEP_CHIPS.optional : STEP_CHIPS.optional', "optional step warning beside a done required step: the chip"],
    ["an optional step sorts with To do", 'optional: 2, done: 3 };', 'optional: 0, done: 3 };', "optional step open beside a required step To do: the order"],
    ["an optional step sorts after Done", 'optional: 2, done: 3 };', 'optional: 4, done: 3 };', "optional step open beside a done required step: the order"],
    ["an optional step Not available sorts with the required ones", 'return reading !== "done" && entry.setup === "optional" ?', 'return reading !== "done" && reading !== "unavailable" && entry.setup === "optional" ?', "optional step not available beside a required step Not available: the order"],
    ["a pending Optional tools step stands last", 'var after = items.findIndex(', 'var after = tools.optional ? -1 : items.findIndex(', "optional step: a pending Optional tools step beside Done steps: the order"],
    ["Not available sorts with To do", 'checking: 1, unavailable: 1,', 'checking: 1, unavailable: 0,', "Not available by its value, between To do and Done: the order"],
    ["Not available sorts with Done", 'checking: 1, unavailable: 1,', 'checking: 1, unavailable: 3,', "Not available by its value, after a pending Tools step: the order"],
    ["Not available reads To do", 'unavailable: { text: "Not available", tone: "neutral" }', 'unavailable: { text: "Not available", tone: "warning" }', "Not available by its value, between To do and Done: the chip"],
    ["a tools step offers nothing", 'return Setup.toolReading(Setup.passiveTools(requirements)) === "todo" ? reviewButton() : null;', 'return null;', "tools: a missing required tool"],
    ["a tools step offers Review with every tool present", 'return Setup.toolReading(Setup.passiveTools(requirements)) === "todo" ? reviewButton() : null;', 'return reviewButton();', "tools: every tool present"],
    ["a tools step waits on required tools alone", 'return Setup.toolReading(Setup.passiveTools(requirements)) === "todo" ? reviewButton() : null;', 'return Setup.toolReading(Setup.toolGroup(requirements, false)) === "todo" ? reviewButton() : null;', "tools: a missing optional tool alone"],
    ["an excluded tool offers Review", 'button: actionable ? reviewButton() : null', 'button: reading !== "done" ? reviewButton() : null', "architecture exclusion: a required tool is unfinished but has no install action"],
    ["a Settings list draws on Details", 'return entry.placement === "rows" && entry.tab === tab;', 'return entry.placement === "rows";', "rows: each list on its own tab"],
    ["optional tools create no step", '[toolsStep(required, false), toolsStep(required, true)]', '[toolsStep(required, false)]', "optional tools alone create Setup"],
    ["request-only tools appear on Details", 'var listed = requirements.filter(function (entry) { return !entry.requestOnly; });', 'var listed = requirements;', "request-only tools have no passive placement"],
    ["optional tool becomes required Tools", 'var rows = Setup.toolGroup(requirements, optional);', 'var rows = optional ? Setup.toolGroup(requirements, true) : Setup.passiveTools(requirements);', "optional tools alone create Setup"],
    ["the optional tools step names the required tools", 'var reading = Setup.toolReading(rows);', 'var reading = Setup.toolReading(optional ? Setup.toolGroup(requirements, false) : rows);', "tools steps a required tool missing"],
    ["ready tools drop their step", 'if (rows.length === 0) return null;', 'if (rows.length === 0 || rows.every(function (row) { return row.state === "present"; })) return null;', "tools steps every tool present"],
    ["pending chip leaks status words", 'view.text = chip.text;', 'view.text = entry.value.text;', "tools steps every tool present"],
    ["completed chip stays pending", 'view.text = chip.text;', 'view.text = STEP_CHIPS.todo.text;', "tools steps every tool present"],
    ["open steps follow completed ones", 'return rank(a.entry) - rank(b.entry) || a.index - b.index;', 'return rank(b.entry) - rank(a.entry) || a.index - b.index;', "Home-only blocker is first"],
    ["pending Tools follow completed steps", 'if (after !== -1) items.splice(after, 0, toolItem);', 'if (false) items.splice(after, 0, toolItem);', "pending Tools precede completed required steps"],
    ["keys leave their required step", 'keyList.step === entry.key', 'false', "optional entries never draw on Setup"],
    ["unoffered action is drawn", 'entry.action === null || !entry.action.offered', 'entry.action === null', "unoffered required action draws nowhere"],
    ["a primary status action uses a separate screen reply", 'return { kind: "status", key: entry.key', 'return { kind: "tui", key: entry.key', "on: a step whose screen lacks an optional tool offers its own action"],
    ["More settings leaves Settings", 'place === "Settings" ? tui.settings', 'place === "Settings" ? false', "settings screens stay in More settings"],
    ["required keys keep ordinary chips", 'if (setup) {', 'if (false) {', "required stored key uses Done"],
    ["a Settings key draws a chip", 'return { tone: "", text: KEY_WORDS[item.value]', 'return { tone: item.tone, text: KEY_WORDS[item.value]', "Settings: a present key reads plain text"],
    ["a locked key's note ends with a full stop", 'return "Saving may ask you to unlock your keyring";', 'return "Saving may ask you to unlock your keyring.";', "Settings: a key's note alone keeps the one-sentence hint rule"],
    ["a hint and a note join as one sentence", ': part + "."; }).join(" ");', ': part; }).join(" ");', "Settings: a key's note after its hint makes two sentences, each ending with a full stop"],
    ["the Turn on sentence ends with a full stop", '" to load " + entry.label };', '" to load " + entry.label + "." };', "Settings: a key list's own sentences keep the one-sentence hint rule"],
    ["an off plugin's Settings keys are drawn", 'if (!plugin.enabled) return { items: [], note: "Turn on "', 'if (false) return { items: [], note: "Turn on "', "Settings: an off plugin's key list draws no key and says why"],
    ["a Settings key reads no hint of its list", 'hint: item.hint !== "" ? item.hint : entry.hint', 'hint: item.hint', "Settings: each key reads its own hint, else its list's"],
    ["a plugin that is off offers nothing", 'if (!plugin.enabled) return open ? turnOn(plugin.name) : null;', 'if (!plugin.enabled) return null;', "Details: off: a former Settings entry offers Turn on"],
    ["every Setup step offers Turn on while the plugin is off", 'return plugin.enabled ? stepButton(entry, requirements) : null;', 'return lineAction(stepButton(entry, requirements), Setup.stepReading(entry, plugin, requirements) === "todo", plugin);', "off: no step offers Turn on and the Tools step offers Review"],
    ["an absent required key repeats its To do as a reason", 'var reason = done || item.value === "absent" ? ""', 'var reason = done ? ""', "required absent key leaves its reason to To do and Add key"],
    ["a screen that is off names no reason", 'reason: plugin.enabled ? "" : offReason(plugin.name)', 'reason: ""', "off: Settings screens take no press and name why"],
    ["a screen takes a press while the plugin is off", 'enabled: plugin.enabled, reason:', 'enabled: true, reason:', "off: Settings screens take no press and name why"],
    ["a Settings field draws a line for each entry with an action", 'lines.push({ slot: "keys " + key, kind: "keys", key: key });\n    });', 'lines.push({ slot: "keys " + key, kind: "keys", key: key });\n    });\n    row.status.forEach(function (entry) { if (entry.action !== null) lines.push({ slot: "own " + entry.key, kind: "keys", key: entry.key }); });', "a Settings field draws its stored key list alone"],
    ["Details drops a fact with an action", 'return entry.placement === "details"; });', 'return entry.placement === "details" && entry.action === null; });', "Details lists each former Settings entry"],
    ["a Details fact offers no action", 'action: lineAction(stepButton(entry), entry.action !== null, plugin)', 'action: lineAction(null, entry.action !== null, plugin)', "Details: on: a former Settings entry offers its action"],
    ["a Details fact offers no Turn on while the plugin is off", 'action: lineAction(stepButton(entry), entry.action !== null, plugin)', 'action: lineAction(stepButton(entry), false, plugin)', "Details: off: a former Settings entry offers Turn on"],
    ["a Details fact draws its declared action dead", 'action: lineAction(stepButton(entry), entry.action !== null, plugin)', 'action: lineAction(stepButton(entry) || (entry.action === null ? null : { kind: "status", key: "dead", name: "", label: entry.action.label, tone: "", enabled: false, reason: "" }), entry.action !== null, plugin)', "Details: on: a fact whose feature is set up offers nothing"],
    ["optional tools leave Details", 'return listed.filter(function (entry) { return !entry.optional; }).concat(listed.filter(function (entry) { return entry.optional; }));', 'return listed.filter(function (entry) { return !entry.optional; });', "every tool is on Details with its badge"],
    ["an unreported step names no wait", 'if (plugin.enabled && (entry.report !== "reported" || failed || reading === "checking" && plugin.startState === "starting"))', 'if (false)', "on, unreported: the step stays To do and names the wait"],
    ["a step that could not start keeps the declaration's hint", 'if (failed || reading === "checking" || entry.report !== "reported" && reading === "unavailable") {', 'if (false) {', "Not available after a failed build: the step draws the plain line alone"],
    ["every unpublished reading checks", 'entry.report !== "reported" && entry.systemStep && plugin', 'entry.report !== "reported" && plugin', "Details: an unpublished system step's reading checks"],
    ["a plugin that could not start checks", 'plugin.enabled && plugin.startState !== "failed";', 'plugin.enabled;', "Details: an unpublished system step's reading checks"],
    ["a system step's reading reads not reported", 'text: checking ? CHECKING_LINE : "Not reported"', 'text: "Not reported"', "Details: an unpublished system step's reading checks"],
    ["an unavailable key blames the keyring while its tool is missing", 'if (value === "unavailable" && plugin.keyTool !== "")', 'if (value === "unavailable" && false)', "names the missing key tool"],
    ["a key's note links no step for an optional key tool", 'return tool === undefined ? "" : Setup.toolsLabel(tool.optional);', 'return tool === undefined || tool.optional ? "" : Setup.toolsLabel(tool.optional);', "an optional key tool missing"]
];
// Each producer control edits PluginLogic, whose rows the page draws.
const producerControls = [
    ["a step leaves Setup for Details", '    if (setupStep(entry) !== "") return "setup";\n', '', "optional entries never draw on Setup"],
    ["Details draws a Settings key list", '    if (entry.setting !== undefined) return "settings";\n', '', "Details lists each former Settings entry"],
    ["a step's key list leaves its step for Details", '    if (entry.step !== undefined) return "step";\n', '', "optional entries never draw on Setup"],
    ["no entry is a system step's", "            systemStep: statusEntryActions(entry).some(", "            systemStep: false && statusEntryActions(entry).some(", "Details: an unpublished system step's reading checks"],
    ["a step whose screen needs an optional tool is withheld", "            action: statusRowAction(entry, value),",
        "            action: statusRowAction(entry, statusEntryActions(entry).some(function (a) { return a.action.tui !== undefined && (manifest.tui[a.action.tui].requires || []).some(function (name) { return manifest.requirements.some(function (r) { return r.optional && r.name === name; }); }); }) ? null : value),",
        "on: a step whose screen lacks an optional tool offers its own action"],
    ["tools on a plugin with no requirement passes", 'return setupStep(entry) !== "" && manifest.requirements.length > 0;', 'return setupStep(entry) !== "";',
        "judge: tools on a plugin with no requirement"],
    ["tools on a Details fact passes", 'return setupStep(entry) !== "" && manifest.requirements.length > 0;', 'return manifest.requirements.length > 0;',
        "judge: tools on a Details fact"],
    ["tools on an optional step is refused", 'return setupStep(entry) !== "" && manifest.requirements.length > 0;', 'return entry.setup === true && manifest.requirements.length > 0;',
        "judge: tools on an optional step"],
    ["tools waits on a required tool alone", 'return setupStep(entry) !== "" && manifest.requirements.length > 0;', 'return setupStep(entry) !== "" && manifest.requirements.some(function (row) { return !row.optional; });',
        "judge: tools on a required step of a plugin with optional tools alone"],
    ["a list draws as a Details reading", '    if (entry.type === "rows") return "rows";\n', '', "rows: each list on its own tab"],
    ["Not available on a Details fact passes", 'value.available === false && (setupStep(entry) === "" || ', 'value.available === false && (false || ', "judge: Not available on a Details fact"],
    ["Not available on an optional step is refused", 'value.available === false && (setupStep(entry) === "" || ', 'value.available === false && (entry.setup !== true || ', "judge: Not available on an optional step"],
    ["an optional step is never hidden", '        if (entry.setup === true && statusStateHidden(value)) return false;', '        if (setupStep(entry) !== "" && statusStateHidden(value)) return false;', "optional step: a hidden value is admitted on an optional step alone"],
    ["an optional step is no step", '            setup: setupStep(entry),', '            setup: entry.setup === true ? "required" : "",', "optional step open beside a done required step: the chip"],
    ["Not available with an action passes", ' || (value.action !== undefined && value.action !== false) || ', ' || ', "judge: Not available with an action"],
    ["Not available with no hint passes", ' || value.aside === true\n            || value.hint === undefined))', ' || value.aside === true))', "judge: Not available with no hint"],
    ["available true passes", '&& (value.available === undefined || value.available === false);', ';', "judge: available true"],
    ["a tools value offers a declared action", '        if (value.action === STATUS_TOOLS_ACTION) return null;\n', '', "act on a tools value: account"],
    ["no info key in a state value", '"available", "info", "file", "pending"];', '"available", "file", "pending"];', "value info: a value with its own info is admitted"],
    ["no file key in a state value", '"available", "info", "file", "pending"];', '"available", "info", "pending"];', "file value: a value naming its file action with a path is admitted"],
    ["a value's info is not judged", '            && infoError(value.info, "", true) === ""\n', '', "value info: an info empty is refused"],
    ["the entry's info stands over the value's", '        var info = entry.type === "state" && value !== null && value.info !== undefined\n            ? value.info : entry.info', '        var info = false\n            ? value.info : entry.info', "value info: a value's info stands in the entry's"],
    ["no file route", 'var STATUS_ACTION_ROUTES = ["tui", "system", "undo", "dictation", "file", "handler"];', 'var STATUS_ACTION_ROUTES = ["tui", "system", "undo", "dictation", "handler"];', "file action: a file action is admitted"],
    ["a file act opens a script", '    if (action.file !== undefined)\n        return { ok: true, kind: "file", path: action.file === true ? values[key].file : action.file };\n', '', "file action: the act opens the declared path"],
    ["a file act ignores the value's path", 'path: action.file === true ? values[key].file : action.file };', 'path: action.file };', "file value: the act opens the value's path"],
    ["a value path is not judged", '(typeof value.file === "string" && editArgs(value.file).ok)', '(typeof value.file === "string")', "file value: a value path that climbs out is refused"],
    ["a value need not carry its action's path", '        if ((value.file !== undefined) !== statusValueOffersFile(entry, value)) return false;\n', '        if (value.file !== undefined && !statusValueOffersFile(entry, value)) return false;\n', "file value: a value naming a file action without its path is refused"],
    ["a value path need not match its action", '        if ((value.file !== undefined) !== statusValueOffersFile(entry, value)) return false;\n', '        if (value.file === undefined && statusValueOffersFile(entry, value)) return false;\n', "file value: a value path beside a declared path is refused"],
    ["a value path on any entry type", '            if (type !== "state")\n                return at + ".file true needs type state, whose value supplies the path";\n', '', "file value: a presence entry, which carries no path, is refused a value path"],
    ["a file path is not judged", '        } else if (typeof action.file !== "string" || !editArgs(action.file).ok)', '        } else if (typeof action.file !== "string")', "file action: a path that climbs out is refused at its path"],
    ["a file action beside a script named edit", '        if (isPlainObject(tui) && hasOwn(tui, STATUS_FILE_TUI))', '        if (false)', "file action: a manifest whose script is named edit is refused at its path"]
];
const temp = fs.mkdtempSync(path.join("/tmp", "settings-steps-control-"));
function mustFail(label, run, message) {
    let failed = false;
    try { run(); } catch (error) {
        assert.ok(error instanceof assert.AssertionError, `${label}: control must fail an assertion, not loading or execution: ${error}`);
        assert.ok(error.message.includes(message), `${label}: its named rule must reject the defect: ${error.message}`);
        failed = true;
    }
    assert.ok(failed, `${label}: the planted defect passed`);
}
function mutant(source, label, needle, replacement, name) {
    assert.equal(source.split(needle).length, 2, `${label}: source mutation must match once`);
    const copy = path.join(temp, name);
    fs.writeFileSync(copy, source.replace(needle, () => replacement));
    return copy;
}
try {
    const source = fs.readFileSync(file, "utf8"), producerSource = fs.readFileSync(producerFile, "utf8");
    for (const [label, needle, replacement, failure] of controls)
        mustFail(label, () => verify(loadSteps(mutant(source, label, needle, replacement, "Steps.js")), load(producerFile)), failure);
    const setupSource = fs.readFileSync(setupFile, "utf8");
    for (const [label, needle, replacement, failure] of [
        ["pending reads as actionable", '        if (entry.value.pending === true) return "checking";\n', "", "field readiness: reported progress"],
        ["failure reads as actionable", '        if (lifecycle.startState === "failed") return "unavailable";\n', "", "Not available after a failed build: the chip"],
        ["off plugins are treated as starting", 'if (lifecycle.enabled && !isToolKey(entry.key))', 'if (!isToolKey(entry.key))', "a disabled plugin has no service but keeps its step's reading and hint"],
        ["optional work raises the plugin-wide warning", 'entry.setup !== "optional" && ', "", "optional step open beside a done required step: Setup needed"],
        ["request-only tools create Setup", 'return requirements.filter(row => !row.requestOnly);', 'return requirements;', "request-only tools have no passive placement"],
        ["optional tool warns", 'toolReading(toolGroup(requirements, false))', 'toolReading(passiveTools(requirements))', "only optional tool missing"],
        ["disabled plugin warns", 'return lifecycle.enabled && (', 'return (', "disabled plugin"],
        ["outdated tool passes", 'return row.state !== "present";', 'return row.state === "missing";', "outdated required tools stay open"]
    ]) {
        const changed = load(mutant(setupSource, label, needle, replacement, "SetupState.js"));
        mustFail(label, () => verify(loadSteps(file, changed), load(producerFile), changed), failure);
    }
    // The producer's copy imports its neighbours by relative path, so it
    // stands in a tree of links to theirs.
    const core = path.join(temp, "shell", "Core");
    fs.mkdirSync(core, { recursive: true });
    // loads: shell/Commons/* shell/Ui/* -- the world links the shell folders it lists
    for (const dir of ["Commons", "Ui"]) fs.symlinkSync(path.join(root, "shell", dir), path.join(temp, "shell", dir));
    for (const name of fs.readdirSync(path.join(root, "shell", "Core")).filter(name => name.endsWith(".js") && name !== "PluginLogic.js"))
        fs.symlinkSync(path.join(root, "shell", "Core", name), path.join(core, name));
    for (const [label, needle, replacement, failure] of producerControls)
        mustFail(label, () => verify(loadSteps(file), load(mutant(producerSource, label, needle, replacement, path.join("shell", "Core", "PluginLogic.js")))), failure);
    const page = fs.readFileSync(pageFile, "utf8"), needle = "id: setupPage";
    assert.equal(page.split(needle).length, 2, "boxed-action-on-Setup: production body must match once");
    const pageMutant = path.join(temp, "PluginPage.qml");
    fs.writeFileSync(pageMutant, page.replace(needle, needle + '\n Button { text: "Set up" }'));
    mustFail("boxed-action-on-Setup", () => verifyPage(fs.readFileSync(pageMutant, "utf8")), "Setup actions never declare a boxed Button");
} finally { fs.rmSync(temp, { recursive: true, force: true }); }
console.log(`test-settings-steps: ok controls=${controls.length + producerControls.length + 1}`);
