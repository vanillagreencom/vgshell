#!/usr/bin/env node
// vgs.google-drive's pure decisions, shell/plugins/vgs.google-drive/
// GoogleDriveLogic.js: the judge of the runner's status record and probe
// answer, the headline, the status values the service publishes, what the
// bar widget, its tooltip and its popover draw, the notification, and when
// idle data turns old. One table holds a row per state of the sync and
// pins the headline's words and tone; every surface (the bar's tone, icon
// and count, the tooltip's title, the popover's header and the Settings
// `sync` value) must read that one headline. The words are pinned because
// the issues (VGS-1314, VGS-1729) make them the contract of the four
// surfaces. The Settings and Setup values (VGS-1744) are held by their
// tones, actions and structure, never their words. A review row is held by
// its structured fields alone (VGS-1727): its needs mark, its local-action
// flag, its action, the file its name opens (VGS-1935), and which case of
// its kind its line takes, never its words, except an earlier copy-only
// sync's line, whose words are the issue's contract (VGS-2726): it says
// where the file is now and that nothing left the other side, where the
// owner read data loss. The popover (VGS-1745) is held by its structure: its header's
// parts, which problem callout shows and where its fix goes, whether its
// body speaks, the rows in Needs you and in the folded notes with the
// counts, and when its footer shows and lets Sync now start. The tooltip,
// the Details lines and the popover's header never carry a file name, and
// the Google account a sign-in stored reaches the account value alone.
// Controls edit a copy of the logic, one rule each, and require this suite
// to fail on it.
"use strict";
const assert = require("node:assert/strict");
const crypto = require("node:crypto");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { load } = require("../bin/lib/qml-library.js");

const file = path.join(__dirname, "..", "shell", "plugins", "vgs.google-drive", "GoogleDriveLogic.js");
const MANIFEST = path.join(__dirname, "..", "shell", "plugins", "vgs.google-drive", "manifest.json");
const Core = load(path.join(__dirname, "..", "shell", "Core", "PluginLogic.js"));
const Timestamp = load(path.join(__dirname, "..", "shell", "Commons", "Timestamp.js"));
const PageReference = load(path.join(__dirname, "..", "shell", "Commons", "PageReference.js"));
// Node has no Qt; the table reads a 24-hour locale.
Timestamp.Qt = { locale: () => ({ timeFormat: () => "HH:mm" }) };
const modules = { "qs.Commons 1.0": {
    TextList: load(path.join(__dirname, "..", "shell", "Commons", "TextList.js")),
    SettingValues: load(path.join(__dirname, "..", "shell", "Commons", "SettingValues.js")),
    Reply: load(path.join(__dirname, "..", "shell", "Commons", "Reply.js"))
} };
const same = (got, want, message) => assert.deepEqual(JSON.parse(JSON.stringify(got)), JSON.parse(JSON.stringify(want)), message || "");

const NOW = Date.parse("2026-10-10T12:00:00Z");
const HOUR = 3600 * 1000;
const iso = ms => new Date(ms).toISOString();
const ADDRESS = "a.person@example.com";

// A record as bin/google-drive renderStatus writes it: a account pair that
// synced an hour ago, an account pair whose connection Google refused, and one
// conflict of each kind.
const HOME = "/home/me";
const PAIR_MODE = { route: "copy", operation: "copy", initialization: { state: "required", reason: "baseline-missing" },
    recoveryPath: "/home/me/.local/state/vgshell/google-drive/pairs/docs/conflicts", exportsPath: "/home/me/.local/state/vgshell/google-drive/pairs/docs/exports" };
const DOCS = Object.assign({}, PAIR_MODE, { id: "docs", label: "Documents", remote: "Docs", local: "/home/me/gdrive", state: "idle", lastSuccess: iso(NOW - HOUR), staleAfter: iso(NOW + HOUR), lastError: null, changes: { added: 1, updated: 0 } });
const INBOX = Object.assign({}, PAIR_MODE, { id: "inbox", label: "Agent uploads", remote: "Inbox", local: "/home/me/outbox", state: "authorization-required", lastSuccess: iso(NOW - 2 * HOUR), staleAfter: iso(NOW), lastError: { kind: "authorization-refused", at: iso(NOW - 60000), exit: 1 }, changes: null });
// A new name longer than a window row, with no space to break at.
const RENAMED_TO = "Quarterly-planning-notes-for-the-agent-uploads-review-with-every-attachment-from-the-October-meeting.txt";
// Each carries `needs` as bin/google-drive needsOf decides it.
const CONFLICTS = [
    { kind: "both-changed", pair: "docs", pairLabel: "Documents", path: "taxes/2025.xlsx", localPath: "/home/me/gdrive/taxes/2025.xlsx", storedPath: "/home/me/.local/state/vgshell/google-drive/pairs/docs/conflicts/20261010T110000Z-7/taxes/2025.xlsx", since: iso(NOW - HOUR), needs: "you" },
    { kind: "removed-on-drive", pair: "docs", pairLabel: "Documents", path: "old.txt", localPath: "/home/me/gdrive/old.txt", since: iso(NOW - HOUR), needs: "nothing" },
    { kind: "renamed", pair: "inbox", pairLabel: "Agent uploads", path: "a.txt", to: RENAMED_TO, localPath: "/home/me/outbox/a.txt", since: iso(NOW - HOUR), needs: "nothing" },
    { kind: "removed-locally", pair: "docs", pairLabel: "Documents", path: "taxes/receipts.pdf", localPath: "/home/me/gdrive/taxes/receipts.pdf", since: iso(NOW - HOUR), needs: "nothing" }
];
// The kinds a download leg records: a dangling shortcut with no copy
// here and so no local path, then one with an older copy here, with
// rclone's reason, and a name Drive holds twice in two different files,
// one of them the user's.
const DANGLING = "failed to open source object: can't read dangling shortcut";
const DRIVE_CONFLICTS = [
    { kind: "unreadable-on-drive", pair: "docs", pairLabel: "Documents", path: "reports/Plan \u2013 first draft.pdf", reason: DANGLING, since: iso(NOW - HOUR), needs: "nothing" },
    { kind: "unreadable-on-drive", pair: "docs", pairLabel: "Documents", path: "reports/Second gone.pdf", localPath: "/home/me/gdrive/reports/Second gone.pdf", reason: DANGLING, since: iso(NOW - HOUR), needs: "nothing" },
    { kind: "duplicate-different", pair: "docs", pairLabel: "Documents", path: "reports/Twice listed.txt", localPath: "/home/me/gdrive/reports/Twice listed.txt", since: iso(NOW - HOUR), mine: true, needs: "you" }
];
// A doubled name as the runner's status record carries it (bin/google-drive
// conflictsOf): IDENTICAL or not, MINE, and OWNER when given.
const OWNER = "colleague@example.com";
const doubled = (name, identical, mine, owner) => Object.assign({ kind: identical ? "duplicate-identical" : "duplicate-different", pair: "docs", pairLabel: "Documents", path: "legal/" + name, localPath: "/home/me/gdrive/legal/" + name, since: iso(NOW - HOUR), mine: mine, needs: !identical && mine ? "you" : "nothing" }, owner === undefined ? {} : { owner: owner });
// A row's key as the runner writes one, 16 hex digits of a hash of the
// whole row, so two rows that differ in any fact have two keys. The logic
// only reads it.
const keyOf = c => crypto.createHash("sha256").update(JSON.stringify(c)).digest("hex").slice(0, 16);
const keyed = c => Object.prototype.hasOwnProperty.call(c, "key") ? c : Object.assign({ key: keyOf(c) }, c);
// A record's `needsYou` is its count of rows that need the user, unless
// OVER names it, and each row carries its key unless it names one.
function record(over) {
    const r = recordOf(over);
    if (Array.isArray(r.conflicts)) r.conflicts = r.conflicts.map(c => c !== null && typeof c === "object" ? keyed(c) : c);
    if (!Object.prototype.hasOwnProperty.call(over || {}, "needsYou")) r.needsYou = r.conflicts.filter(c => c.needs === "you").length;
    return r;
}
function recordOf(over) {
    return Object.assign({
        state: "authorization-required",
        paused: false,
        twoWaySync: false,
        copyModeMigration: false,
        units: "installed",
        lastSuccess: iso(NOW - HOUR),
        staleAfter: iso(NOW + HOUR),
        lastError: { kind: "authorization-refused", at: iso(NOW - 60000), pair: "inbox", exit: 1 },
        pairs: [DOCS, INBOX],
        conflicts: CONFLICTS,
        dismissed: [],
        attention: { reasons: ["authorization-required", "conflicts"], key: "0123456789abcdef", notified: false },
        writtenAt: iso(NOW)
    }, over || {});
}
// A world with nothing wrong: one current account pair, no conflict.
const WELL = { state: "idle", lastError: null, pairs: [DOCS], conflicts: [], attention: null };
const well = over => record(Object.assign({}, WELL, over || {}));

// The probe answer: every key present, the account token with the
// account it connected as, every key needed.
const ACCOUNTS = ["client-id", "client-secret", "token"];
function probe(over) {
    return { credentials: ACCOUNTS.map(account => Object.assign({ account, presence: "present", needed: true }, account === "token" ? { user: ADDRESS } : {}, (over || {})[account] || {})) };
}

// The bar's tone and the popover header's Badge tone for each headline
// tone, stated here apart from the logic.
const BAR = { ok: "calm", info: "calm", warning: "warning", danger: "danger" };
// The corner count's level under each headline tone: the icon's own
// warning or danger, else normal.
const COUNT_LEVEL = { ok: "normal", info: "normal", warning: "warning", danger: "danger" };
const BADGE = { ok: "success", info: "info", warning: "warning", danger: "danger" };

// The sentences that send the user to the sign-in step's row, read
// from the logic: their words are not this suite's to pin.
const SIGN_IN_LINK = "](page:vgs.google-drive/Settings/connection)";
const INVALID = { error: { kind: "pairs-invalid", detail: "pair=docs rule=repository-inside" } };
const signedOut = { kind: "credential-absent", account: "token" };
// The pair list the runner could not read: it reads no pair and refuses
// every pair change (bin/google-drive readPairs).
const invalid = detail => record({ state: "error", lastError: { kind: "pairs-invalid", detail: detail || "pair=docs rule=repository-inside" }, pairs: [], conflicts: [], attention: { reasons: ["error"], key: "k", notified: false } });

// The popover's footer: shown, and whether Sync now can start.
const SYNC = { shown: true, sync: true };
const HELD = { shown: true, sync: false };
const NO_FOOT = { shown: false };
// A pair as the runner renders it under a pause (bin/google-drive
// renderStatus): its own state reads paused.
const PAUSED_DOCS = Object.assign({}, DOCS, { state: "paused" });

// The Details sync hint of a row that sends the user to the
// sign-in step, and of one whose folder pair waits for the hourly sync,
// which says what the schedule value says. A row may instead name the
// error whose sentence its hint is, so the published error keeps the
// account it names.
const LINKED = { linksSetup: true };
const SETUP_AGAIN = { schedule: "failed" };

// The Details hint of a headline that counts the files that need the
// user: it says where to see them.
const NEEDS_SEEN = { needs: true };

// One row per state of the sync: the record, then the headline's text,
// tone and icon every surface must show, the popover's footer, the
// Details hint, and whether the bar hides its icon.
const STATES = [
    ["first run", { state: "not-set-up", units: "absent", lastSuccess: null, staleAfter: null, lastError: null, pairs: [], conflicts: [], attention: null }, "No folder pairs", "warning", "cloud", NO_FOOT, undefined, true],
    ["a folder pair whose hourly sync did not install", well({ state: "not-set-up", units: "absent" }), "Not set up", "warning", "cloud", NO_FOOT, SETUP_AGAIN],
    ["no keys", well({ state: "authorization-required", pairs: [Object.assign({}, DOCS, { state: "authorization-required", lastError: { kind: "credential-absent", account: "client-id" } })], lastError: { kind: "credential-absent", account: "client-id", pair: "docs" } }), "Sign-in needed", "danger", "cloud-alert", NO_FOOT, LINKED],
    ["no folder pair", { state: "not-set-up", units: "installed", lastSuccess: null, staleAfter: null, lastError: null, pairs: [], conflicts: [], attention: null }, "No folder pairs", "warning", "cloud", NO_FOOT, undefined, true],
    ["pair list not readable", invalid(), "Sync failed", "danger", "cloud-alert", NO_FOOT, INVALID, false],
    ["signed out", well({ state: "authorization-required", pairs: [Object.assign({}, DOCS, { state: "authorization-required", lastError: signedOut })], lastError: Object.assign({ pair: "docs" }, signedOut) }), "Sign-in needed", "danger", "cloud-alert", NO_FOOT, { error: signedOut }],
    ["syncing while another pair needs a sign-in", record({ state: "running", pairs: [Object.assign({}, DOCS, { state: "running" }), INBOX], conflicts: [] }), "Sign-in needed", "danger", "cloud-alert", HELD, LINKED],
    ["syncing while another pair failed", well({ state: "running", pairs: [Object.assign({}, DOCS, { state: "running" }), Object.assign({}, INBOX, { state: "error", lastError: { kind: "source-missing" } })], lastError: { kind: "source-missing", pair: "inbox" }, conflicts: CONFLICTS.slice(0, 1) }), "Sync failed", "danger", "cloud-alert", HELD, { error: { kind: "source-missing" } }],
    ["empty review", well(), "Up to date", "ok", "cloud-check", SYNC, undefined],
    ["data old", well({ staleAfter: iso(NOW) }), "Out of date", "warning", "cloud-alert", SYNC, undefined],
    ["never synced", well({ lastSuccess: null, staleAfter: null }), "Not synced yet", "info", "cloud", SYNC, undefined],
    ["syncing", well({ state: "running", pairs: [Object.assign({}, DOCS, { state: "running" })] }), "Syncing", "info", "cloud-sync", HELD, undefined],
    ["paused", well({ state: "paused", paused: true, pairs: [PAUSED_DOCS] }), "Paused", "info", "cloud-off", HELD, undefined],
    ["every pair paused on its own", well({ state: "paused", pairs: [PAUSED_DOCS] }), "Paused", "info", "cloud-off", NO_FOOT, undefined],
    ["error", well({ state: "error", lastError: { kind: "source-missing", pair: "docs" } }), "Sync failed", "danger", "cloud-alert", SYNC, { error: { kind: "source-missing" } }],
    ["offline", well({ state: "offline", lastError: { kind: "offline", pair: "docs" } }), "Offline", "warning", "cloud-off", SYNC, { error: { kind: "offline" } }],
    ["keyring locked", well({ state: "authorization-required", pairs: [Object.assign({}, DOCS, { state: "authorization-required", lastError: { kind: "credential-locked", account: "client-id" } })], lastError: { kind: "credential-locked", account: "client-id", pair: "docs" } }), "Sign-in needed", "danger", "cloud-alert", SYNC, "Your keyring is locked. Unlock it to sync."],
    ["sign-in needed", record({ conflicts: [] }), "Sign-in needed", "danger", "cloud-alert", SYNC, LINKED],
    ["a file that needs you and a note", well({ conflicts: CONFLICTS.slice(0, 2) }), "1 file needs you", "warning", "cloud-alert", SYNC, NEEDS_SEEN],
    ["two files that need you", well({ conflicts: [CONFLICTS[0], DRIVE_CONFLICTS[2]] }), "2 files need you", "warning", "cloud-alert", SYNC, NEEDS_SEEN],
    ["a note alone", well({ conflicts: CONFLICTS.slice(1, 2) }), "Up to date", "ok", "cloud-check", SYNC, undefined],
    ["a file that needs you while paused", well({ state: "paused", paused: true, pairs: [PAUSED_DOCS], conflicts: CONFLICTS.slice(0, 2) }), "1 file needs you", "warning", "cloud-alert", HELD, NEEDS_SEEN],
    ["sign-in needed with files to review", record(), "Sign-in needed", "danger", "cloud-alert", SYNC, LINKED]
];

// The backend status contract is exercised at its frontend boundary.
// These are producer-shaped inputs, not simulated reconciliation.
function verifyTwoWay(L) {
    const ready = Object.assign({}, DOCS, { route: "two-way", operation: "two-way", initialization: { state: "ready", reason: null } });
    const tw = over => well(Object.assign({ twoWaySync: true, pairs: [ready] }, over || {}));
    const signedIn = L.parseProbe(JSON.stringify(probe())).presence;
    const required = Object.assign({}, ready, { state: "initialization-required", operation: null, initialization: { state: "required", reason: "baseline-missing" } });
    const copy = Object.assign({}, CONFLICTS[0], { kind: "shortcut-copy", operation: "two-way", storedPath: undefined });
    const judgedCopy = L.parseStatus(JSON.stringify(tw({ conflicts: [copy] })));
    assert.equal(judgedCopy.ok, true);
    const row = L.conflictRow(L.cloudValue(judgedCopy.record, "").conflicts[0]);
    same([row.needs, row.variant, row.file], ["you", "two-way-shortcut-copy", null]);
    const invalidFields = [
        ["missing mode", { twoWaySync: undefined }, "status=twoWaySync"],
        ["text mode", { twoWaySync: "true" }, "status=twoWaySync"],
        ["missing admission", { copyModeMigration: undefined }, "status=copyModeMigration"],
        ["text admission", { copyModeMigration: "false" }, "status=copyModeMigration"],
        ["missing route", { pairs: [Object.assign({}, ready, { route: undefined })] }, "status=pairs"],
        ["unknown route", { pairs: [Object.assign({}, ready, { route: "automatic" })] }, "status=pairs"],
        ["unknown operation", { pairs: [Object.assign({}, ready, { operation: "resync" })] }, "status=pairs"],
        ["missing readiness", { pairs: [Object.assign({}, ready, { initialization: undefined })] }, "status=pairs"],
        ["unknown readiness", { pairs: [Object.assign({}, ready, { initialization: { state: "maybe", reason: null } })] }, "status=pairs"],
        ["required without cause", { pairs: [Object.assign({}, required, { initialization: { state: "required", reason: null } })] }, "status=pairs"],
        ["ready with cause", { pairs: [Object.assign({}, ready, { initialization: { state: "ready", reason: "baseline-missing" } })] }, "status=pairs"],
        ["relative recovery", { pairs: [Object.assign({}, ready, { recoveryPath: "conflicts" })] }, "status=pairs"],
        ["missing exports", { pairs: [Object.assign({}, ready, { exportsPath: undefined })] }, "status=pairs"],
        ["text mutation evidence", { lastError: { kind: "rclone-failed", operation: "two-way", mayHaveChanged: "false" } }, "status=lastError"]
    ];
    for (const [label, over, error] of invalidFields)
        same(L.parseStatus(JSON.stringify(tw(over))), { ok: false, error }, label);

    // Initialization is a visible actionable step, also while the
    // pair is paused. Copy selection and a running operation do not offer it.
    for (const [label, mode, pair, tone, action, available, actions, cause] of [
        ["required", true, required, "warning", true, true, ["initialize", "remove"], "initialization-required"],
        ["paused required", true, Object.assign({}, required, { state: "paused" }), "warning", true, true, ["initialize", "remove"], "paused"],
        ["ready", true, ready, "ok", false, true, ["remove"], "idle"],
        ["copy selected", false, Object.assign({}, required, { state: "idle", route: "copy" }), "ok", false, true, ["remove"], "idle"],
        ["initializing", true, Object.assign({}, required, { state: "running", operation: "initialize" }), "info", false, false, ["remove"], "running"]
    ]) {
        const rec = tw({ twoWaySync: mode, state: pair.state, pairs: [pair] });
        const judged = L.parseStatus(JSON.stringify(rec));
        assert.equal(judged.ok, true, label);
        const values = L.statusValues(judged.record, signedIn, "", "", NOW, HOME);
        same([values.initialization.tone, values.initialization.action === true, values.initialization.available !== false, values.pairs[0].actions],
            [tone, action, available, actions], label + ": step admission");
        if (action) {
            const manifest = JSON.parse(fs.readFileSync(MANIFEST, "utf8"));
            same(Core.statusActionRequest(manifest, "vgs.google-drive", true, values, "pairs", "docs", "initialize"),
                { ok: true, kind: "tui", name: "initialize", args: ["docs"] }, label + ": listed-pair initialization argv");
            same(Core.statusActionRequest(manifest, "vgs.google-drive", true, values, "initialization"),
                { ok: true, kind: "tui", name: "initialize" }, label + ": chooser route");
        }
        assert.equal(L.headline(values.cloud, NOW).cause, cause, label + ": visible state");
        if (cause === "initialization-required") assert.equal(L.footerView(values.cloud).shown, false, label + ": ordinary Sync now cannot initialize");
    }
    const attention = L.notification(tw({ state: "initialization-required", pairs: [required],
        attention: { reasons: ["initialization-required"], key: "0123456789abcdef", notified: false } }));
    assert.equal(attention.tone, "warning");
    // VGS-2435 makes the delivered explanation and exact setup target the
    // product contract: name stopped folders, explain the stop and offer
    // their setup directly, with no internal sync terminology.
    for (const [label, pairs, ids, words] of [
        ["one stopped folder", [required, Object.assign({}, ready, { id: "ready", label: "Already ready" })], ["docs"], "Documents needs setup for two-way sync."],
        ["several stopped folders", [required, Object.assign({}, required, { id: "inbox", label: "Agent uploads" }), Object.assign({}, ready, { id: "ready", label: "Already ready" })], [], "Documents and Agent uploads need setup for two-way sync."],
        ["three stopped folders", [required, Object.assign({}, required, { id: "inbox", label: "Agent uploads" }), Object.assign({}, required, { id: "photos", label: "Photos" })], [], "Documents, Agent uploads and Photos need setup for two-way sync."]
    ]) {
        const rec = tw({ state: "initialization-required", pairs,
            attention: { reasons: ["initialization-required"], key: "0123456789abcdef", notified: false } });
        const cloud = L.cloudValue(rec, "");
        const callout = L.problemCallout(cloud, NOW);
        const notification = L.notification(rec);
        const setup = L.initializationValue(cloud, signedIn);
        same(callout.action, { label: "Set up two-way sync", tui: "initialize", args: ids }, label + ": callout target");
        same(notification.action, callout.action, label + ": notification target");
        same([callout.text, notification.message, notification.title], [words, words, "Google Drive sync stopped"], label + ": delivered copy");
        assert.equal(callout.title, undefined, label + ": the header alone names the state");
        const messages = [callout.text, notification.message, setup.lines.join("\n")];
        for (const message of messages) {
            for (const pair of pairs.filter(p => p.initialization.state === "required"))
                assert.ok(message.includes(pair.label), label + ": stopped folder is named");
            assert.ok(!message.includes("Already ready"), label + ": ready folder is not called stopped");
            assert.match(message, /two-way sync/i, label + ": reason is explicit");
            assert.doesNotMatch(message, /baseline|initializ|settle/i, label + ": plain explanation");
        }
    }
    const manyRequired = Array.from({ length: 64 }, (_, i) => Object.assign({}, required, { id: "p" + i, label: "A long stopped folder name with documents and photos number " + i }));
    const longNotice = L.notification(tw({ state: "initialization-required", pairs: manyRequired,
        attention: { reasons: ["initialization-required"], key: "0123456789abcdef", notified: false } }));
    assert.ok(longNotice.message.length <= 600, "stopped-folder notice fits the core notification contract");
    assert.ok(longNotice.message.startsWith(manyRequired[0].label + ", " + manyRequired[1].label), "the bounded notification keeps the first folders");
    assert.match(longNotice.message, / and \d+ more folders need setup for two-way sync\.$/, "the bounded notification names the rest");
    same(longNotice.action.args, [], "a long folder list still opens its chooser");
    const noSignIn = L.statusValues(tw({ pairs: [required] }), null, "", "", NOW, HOME).initialization;
    same([noSignIn.available, noSignIn.action], [false, undefined], "initialization waits for a readable sign-in probe");

    // Route is pinned while running; operation and lastSuccess remain
    // historical when the next-run switch changes.
    for (const route of ["copy", "two-way"]) {
        const pair = Object.assign({}, ready, { state: "running", route, operation: route });
        const on = L.cloudValue(tw({ state: "running", pairs: [pair] }), "");
        const off = L.cloudValue(tw({ twoWaySync: false, state: "running", pairs: [pair] }), "");
        same([on.pairs[0].route, off.pairs[0].route, on.pairs[0].operation, off.pairs[0].operation, on.lastSuccess, off.lastSuccess],
            [route, route, route, route, NOW - HOUR, NOW - HOUR], "running " + route);
        assert.equal(L.panelHeader(on, NOW, Timestamp.text).mode, L.panelHeader(off, NOW, Timestamp.text).mode, "running mode ignores next-run selection");
    }
    const idleOn = L.cloudValue(tw(), "");
    const idleOff = L.cloudValue(tw({ twoWaySync: false, pairs: [Object.assign({}, ready, { route: "copy" })] }), "");
    assert.notEqual(L.panelHeader(idleOn, NOW, Timestamp.text).mode, L.panelHeader(idleOff, NOW, Timestamp.text).mode, "idle mode names the next route");
    same([idleOff.pairs[0].operation, idleOff.pairs[0].recoveryPath, idleOff.pairs[0].exportsPath], ["two-way", PAIR_MODE.recoveryPath, PAIR_MODE.exportsPath]);
    assert.notEqual(L.footerView(Object.assign({}, idleOn, { modePending: true })).sync.reason, "", "Sync now waits for the service's mirror");

    // Each row keeps operation, outcome and actual recovery separate.
    // Completed removals open no retired path; within-pair renames open
    // the destination. Partial recovery makes no completed removal claim.
    const stored = PAIR_MODE.recoveryPath + "/generation/old.txt";
    const base = { pair: "docs", pairLabel: "Documents", path: "old.txt", localPath: "/home/me/gdrive/old.txt", since: iso(NOW - HOUR), needs: "nothing" };
    const rows = [
        [{ kind: "removed-locally", operation: "two-way", outcome: "completed", recovery: "drive-trash" }, "two-way-removed-locally", null, null],
        [{ kind: "removed-on-drive", operation: "two-way", outcome: "completed", recovery: "local-recovery", storedPath: stored }, "two-way-removed-on-drive", stored, PAIR_MODE.recoveryPath + "/generation"],
        [{ kind: "removed-on-drive", operation: "two-way", outcome: "completed", recovery: "local-recovery" }, "two-way-removed-on-drive-expired", null, null],
        [{ kind: "renamed", operation: "two-way", outcome: "completed", to: "new/place.txt" }, "two-way-renamed", "/home/me/gdrive/new/place.txt", null],
        [{ kind: "both-changed", operation: "two-way", outcome: "completed", recovery: "drive-trash", needs: "you" }, "two-way-both-changed-drive-trash", base.localPath, null],
        [{ kind: "both-changed", operation: "two-way", outcome: "completed", recovery: "drive-revisions", needs: "you" }, "two-way-both-changed-drive-revisions", base.localPath, null],
        [{ kind: "both-changed", operation: "two-way", outcome: "completed", recovery: "local-recovery", storedPath: stored, needs: "you" }, "two-way-both-changed-local-recovery", base.localPath, PAIR_MODE.recoveryPath + "/generation"],
        [{ kind: "local-recovery", operation: "two-way", outcome: "completed", recovery: "local-recovery", storedPath: stored }, "local-recovery-completed", stored, PAIR_MODE.recoveryPath + "/generation"],
        [{ kind: "local-recovery", operation: "two-way", outcome: "partial", recovery: "local-recovery", storedPath: stored }, "local-recovery-partial", stored, PAIR_MODE.recoveryPath + "/generation"],
        [{ kind: "local-recovery", operation: "initialize", outcome: "partial", recovery: "local-recovery", storedPath: stored }, "initialize-recovery-partial", stored, PAIR_MODE.recoveryPath + "/generation"],
        [{ kind: "local-recovery", operation: "exports", outcome: "completed", recovery: "local-recovery", storedPath: stored, localPath: PAIR_MODE.exportsPath + "/old.txt" }, "exports-recovery-completed", stored, PAIR_MODE.recoveryPath + "/generation"],
        [{ kind: "local-recovery", operation: "exports", outcome: "partial", recovery: "local-recovery", storedPath: stored }, "exports-recovery-partial", stored, PAIR_MODE.recoveryPath + "/generation"],
        [{ kind: "conflict-unresolved", operation: "two-way", outcome: "completed", recovery: "active-conflicts", path: "old.txt.conflict1", localPath: "/home/me/gdrive/old.txt.conflict1", needs: "you" }, "conflict-unresolved", "/home/me/gdrive/old.txt.conflict1", "/home/me/gdrive"]
    ];
    for (const [fields, variant, file, folder] of rows) {
        const rec = tw({ conflicts: [Object.assign({}, base, fields)] });
        const judged = L.parseStatus(JSON.stringify(rec));
        assert.equal(judged.ok, true, variant + ": " + judged.error);
        const published = L.cloudValue(judged.record, "").conflicts[0];
        const row = L.conflictRow(published);
        same([row.variant, row.file, row.operation, row.outcome, row.recovery, row.needs],
            [variant, file, fields.operation, fields.outcome, fields.recovery, fields.needs || "nothing"], variant);
        const recoveryAction = row.needs === "you" ? row.action : row.recoveryAction;
        same(recoveryAction === null ? null : [recoveryAction.kind, recoveryAction.folder], folder === null ? null : ["folder", folder], variant + ": actual recovery action");
        if (row.needs === "nothing") assert.equal(row.action && row.action.kind, "dismiss", variant + ": still dismissible");
        if (row.needs === "you") assert.notEqual(row.action && row.action.kind, "dismiss", variant + ": unresolved variants stay visible");
    }
    for (const fields of [
        { kind: "removed-locally", operation: "two-way", outcome: "partial", recovery: "drive-trash" },
        { kind: "renamed", operation: "two-way", outcome: "partial", to: "new.txt" },
        { kind: "removed-locally", operation: "two-way", outcome: "completed", recovery: "local-recovery" },
        { kind: "local-recovery", operation: "copy", outcome: "completed", recovery: "local-recovery" },
        { kind: "conflict-unresolved", operation: "two-way", outcome: "partial", recovery: "active-conflicts" },
        { kind: "local-recovery", operation: "two-way", outcome: "partial", recovery: "local-recovery", storedPath: "relative" },
        { kind: "removed-locally", operation: "unknown" }
    ]) same(L.parseStatus(JSON.stringify(tw({ conflicts: [Object.assign({}, base, fields)] }))), { ok: false, error: "status=conflicts" }, "invalid outcome: " + JSON.stringify(fields));

    // Untagged old records and tagged copy records are never reworded by
    // the current switch. Their original keys and paths still work. Each
    // line says where the file is now and what the user may do, and asks for no review (VGS-2726).
    const COPY_HISTORY_TEXT = {
        "removed-locally": "You deleted this here earlier, and copying brought it back. It is now here and on Google Drive. If you do not need it, delete it in both places.",
        "removed-on-drive": "This was deleted on Google Drive earlier, and copying brought it back. It is now here and on Google Drive. If you do not need it, delete it in both places.",
        renamed: "This was renamed to new.txt on Google Drive, and now exists with both names. If you do not need this one, delete it here and on Google Drive."
    };
    for (const kind of ["removed-locally", "removed-on-drive", "renamed"])
        for (const operation of [undefined, "copy"]) {
            const c = keyed(Object.assign({}, base, { kind, to: "new.txt" }, operation === undefined ? {} : { operation }));
            const shown = [false, true].map(twoWaySync => {
                const published = L.cloudValue(tw({ twoWaySync, conflicts: [c] }), "").conflicts[0];
                assert.equal(published.key, c.key, "history key unchanged");
                return L.conflictRow(published);
            });
            same(shown[0], shown[1], "switch preserves " + operation + " " + kind);
            same([shown[0].variant, shown[0].file], [kind, base.localPath], "copy history is not a completed two-way removal");
            assert.equal(shown[0].detail, COPY_HISTORY_TEXT[kind], "copy history says nothing left the other side: " + kind);
        }
    for (const [kind, operation, mayHaveChanged] of [
        ["rclone-failed", "two-way", true],
        ["bisync-recovery-required", "two-way", true], ["comparison-changed", "initialize", false], ["credential-absent", "initialize", false],
        ["rclone-failed", "exports", true]
    ]) {
        const lastError = { kind, operation, mayHaveChanged, reason: "roots-changed" };
        const values = L.statusValues(tw({ state: "error", pairs: [Object.assign({}, ready, { state: "error", lastError })], lastError }), signedIn, "", "", NOW, HOME);
        same(values.cloud.lastError, lastError, "failure distinctions reach the panel");
        assert.equal(values.lastSync, NOW - HOUR, "failure never advances success");
        assert.equal(L.problemCallout(values.cloud, NOW).tone, "danger");
        assert.ok(values.sync.hint.length <= Core.STATUS_HINT_MAX, "typed failure still fits the status contract");
    }
    // bin/google-drive tracks changes per pair. A saved stop from before
    // VGS-3021 can also report false after an earlier pass uploaded a file.
    const uploaded = Object.assign({}, ready, { lastSuccess: iso(NOW), changes: { added: 1, updated: 0 } });
    const identity = Object.assign({}, ready, { id: "identity", label: "Identity", remote: "Identity", local: "/home/me/identity" });
    const stoppedPass = "This pass changed no files. Earlier work may have changed files.";
    for (const [label, earlierPairs, pair, mayHaveChanged, consequence] of [
        ["Docs uploaded before Identity stopped", [uploaded], identity, false, stoppedPass],
        ["saved stop after an earlier upload", [], ready, false, stoppedPass],
        ["stop after earlier work", [], ready, true, "Some files may already have changed."]
    ]) {
        const lastError = { kind: "deletion-limit", at: iso(NOW), exit: 1, mayHaveChanged };
        const stopped = Object.assign({}, pair, { state: "error", lastError });
        const judged = L.parseStatus(JSON.stringify(tw({ state: "error", pairs: [...earlierPairs, stopped],
            lastError: Object.assign({ pair: stopped.id }, lastError),
            attention: { reasons: ["error"], key: "0123456789abcdef", notified: false } })));
        assert.equal(judged.ok, true, label);
        const rec = judged.record;
        const values = L.statusValues(rec, signedIn, "", "", NOW, HOME);
        const panel = L.problemCallout(values.cloud, NOW);
        const notice = L.notification(rec);
        same(values.cloud.lastError, { kind: "deletion-limit", mayHaveChanged }, "the panel receives the runner's change flag");
        assert.equal(values.lastSync, NOW - HOUR, "a deletion stop never advances success");
        same([panel.tone, panel.action], ["danger", { label: "Review the folder pairs", tab: "Settings" }]);
        const expected = "Sync stopped at the fixed 50% deletion limit for one folder. " + consequence
            + " Check both folders. Undo unintended deletions or renames before retrying.";
        for (const [view, message] of [["panel", panel.text], ["Details", values.sync.hint], ["notice", notice.message]]) {
            assert.doesNotMatch(message, /allowance/i, view);
            assert.doesNotMatch(message, /This sync changed none/i, label + ": " + view);
            assert.equal(message, expected, label + ": " + view + " reports the deletion stop and its effect");
            assert.ok(message.length < Core.STATUS_HINT_MAX, view + " fits the Details hint");
        }
    }
    // bin/google-drive deletionSummary samples the 3,000-file fixture
    // in test-google-drive-runner.js. Only the terminal shows every name.
    const limit = { kind: "deletion-limit", at: iso(NOW), exit: 1, operation: "two-way", mayHaveChanged: false };
    const blocked = { ...ready, state: "error", lastError: limit };
    const rec = tw({ state: "error", pairs: [blocked], lastError: { pair: blocked.id, ...limit } });
    const stop = L.deletionStop(rec);
    assert.ok(stop, "the current deletion stop is available");
    assert.equal(stop.id, "docs", "the stopped pair can request its preview");
    const digest = "a".repeat(64);
    const drive = { side: "drive", count: 3000, folderCount: 6,
        folders: [0, 1, 2, 3].map(i => ({ path: "folder-" + i, count: 500 })),
        files: [0, 1, 2, 3].map(i => "folder-0/000" + i + "-" + "é".repeat(81) + "…") };
    const local = { side: "local", count: 2, folderCount: 1, folders: [{ path: ".", count: 2 }],
        files: ["<b>report.txt", "[plan](page:sample).txt"] };
    const sides = [drive, local];
    const plan = { pair: "docs", digest, sides };
    const line = value => JSON.stringify(value) + "\n";
    const answer = L.deletionAnswer(stop.id, true, line(plan), "");
    const values = L.statusValues(rec, signedIn, "", "", NOW, HOME);
    L.publishDeletion(values, answer);
    assert.ok(values.cloud.deletion.sides, "the large summary is available");
    same(values.cloud.deletion.sides, sides, "the bounded samples and all counts survive publication");
    assert.match(L.deletionLines(drive), /2996 more files/);
    assert.match(L.deletionLines(drive), /2 more folders/);
    assert.match(L.deletionLines(drive), /folder-3 \(500\)/);
    assert.match(L.deletionLines(local), /\[plan\]\(page:sample\)/);
    assert.doesNotMatch(L.deletionLines(local), /more/);
    same(values.cloud.deletion.action, { label: "Allow once", tui: "allow-once", args: ["docs", digest] });
    const published = Core.statusWrite(JSON.parse(fs.readFileSync(MANIFEST, "utf8")), {}, "cloud", values.cloud);
    assert.equal(published.ok, true, "the status provider accepts the entire review");
    same(published.values.cloud.deletion, values.cloud.deletion, "publication keeps the complete action");
    assert.equal(JSON.parse(fs.readFileSync(MANIFEST, "utf8")).tui["allow-once"].script, "tui/allow-once.sh");
    assert.equal(L.problemCallout(values.cloud, NOW).action.label, "Review the folder pairs");
    for (const [label, changes] of [
        ["paused", { paused: true }], ["copy", { twoWaySync: false }], ["running", { state: "running" }],
        ["missing pair", { pairs: [] }], ["paused pair", { pairs: [{ ...blocked, state: "paused" }] }],
        ["setup", { pairs: [{ ...blocked, operation: "initialize" }] }],
        ["different failure", { pairs: [{ ...blocked, lastError: { kind: "offline" } }] }]
    ]) assert.equal(L.deletionStop({ ...rec, ...changes }), null, label);
    for (const change of [{ label: "Other" }, { remote: "Other" }, { local: "/home/me/other" },
        { lastError: { ...limit, at: iso(NOW + 1) } }])
        assert.notEqual(L.deletionStop({ ...rec, pairs: [{ ...blocked, ...change }] }).key, stop.key, "a changed stop invalidates the old request");
    for (const [label, output] of [
        ["truncated", line(plan).slice(0, -1)], ["malformed", "{"], ["another pair", line({ ...plan, pair: "other" })],
        ["bad digest", line({ ...plan, digest: "bad" })], ["empty", line({ ...plan, sides: [] })],
        ["extra field", line({ ...plan, count: 2 })], ["wrong side", line({ ...plan, sides: [{ ...drive, side: "both" }] })],
        ["duplicate", line({ ...plan, sides: [drive, drive] })], ["unordered", line({ ...plan, sides: sides.slice().reverse() })],
        ["missing sample", line({ ...plan, sides: [{ ...drive, files: drive.files.slice(1) }] })],
        ["folder count", line({ ...plan, sides: [{ ...local, folders: [{ path: ".", count: 1 }] }] })],
        ["unsafe path", line({ ...plan, sides: [{ ...local, files: ["../x", "y"] }] })],
        ["control", line({ ...plan, sides: [{ ...local, files: ["a\u202eb", "y"] }] })],
        ["long name", line({ ...plan, sides: [{ ...local, files: ["文".repeat(97), "y"] }] })]
    ]) {
        const refused = L.deletionAnswer(stop.id, true, output, "");
        assert.equal(refused.action, undefined, label);
        assert.ok(refused.problem.length > 0, label);
    }
    const refusals = new Set();
    for (const reason of ["not-stopped", "paused", "binding", "credentials", "changed", "incomplete", "ambiguous", "all-files", "preview-failed", "busy"]) {
        const exit = reason === "busy" ? 75 : 1;
        const failure = L.deletionAnswer(stop.id, false, line(plan), "deletion-preview exit=" + exit + " google-drive: refused: allow=" + reason);
        assert.equal(failure.action, undefined, reason);
        assert.ok(failure.problem.length > 0 && !failure.problem.includes("allow="), reason);
        assert.ok(!refusals.has(failure.problem), reason + " has its own explanation");
        refusals.add(failure.problem);
    }
    const newer = { ...blocked, id: "inbox", lastError: { ...limit, at: iso(NOW + 1) } };
    const latestStop = L.deletionStop({ ...rec, pairs: [blocked, newer] });
    assert.ok(latestStop, "the newest failure also has a preview");
    assert.equal(latestStop.id, "inbox", "the newest failure owns the preview");
    assert.equal(L.deletionStop({ ...rec, pairs: [blocked, { ...newer, lastError: { ...newer.lastError, kind: "interrupted" } }] }), null,
        "an older stop cannot borrow a different failure's callout");
    assert.equal(L.deletionStop(null), null, "no record offers no action");
    const heavyStatus = L.statusValues(rec, signedIn, "", "", NOW, HOME);
    const room = Core.STATUS_MAX_BYTES - Buffer.byteLength(JSON.stringify(heavyStatus)) - 400;
    heavyStatus.cloud.problem = "文".repeat(Math.floor(room / 3));
    L.publishDeletion(heavyStatus, answer);
    assert.ok(Buffer.byteLength(JSON.stringify(heavyStatus)) <= Core.STATUS_MAX_BYTES, "the compact review fits");
    same(heavyStatus.cloud.deletion.action, answer.action, "the compact review keeps the attended action");
    same(heavyStatus.cloud.deletion.sides.map(s => [s.side, s.count, s.folderCount]), [["drive", 3000, 6], ["local", 2, 1]]);
    assert.match(L.deletionLines(heavyStatus.cloud.deletion.sides[0]), /3000 more files/);
    same(answer.sides, sides, "compaction does not change the cached answer");
    // Errors from readCredential and renderStatus must carry their cause
    // and next step even in Details, where an oversized hint loses both.
    for (const [kind, cause, step] of [
        ["secret-tool-failed", /keyring.*error/i, /check/i],
        ["secret-tool-timeout", /time/i, /try again/i],
        ["interrupted", /unknown/i, /check both folders/i],
        ["rclone-failed", /unknown/i, /check both folders/i],
        ["identity-unknown", /identify/i, /check/i],
        ["local-root-missing", /folder on this computer/i, /restore/i],
        ["listing-ambiguous", /same name/i, /rename/i],
        ["listing-unreadable", /list/i, /check/i],
        ["baseline-evidence-unreadable", /records/i, /compare/i]
    ]) {
        const lastError = { kind, operation: "two-way", mayHaveChanged: kind === "interrupted" || kind === "rclone-failed" };
        const rec = tw({ state: "error", pairs: [Object.assign({}, ready, { state: "error", lastError })], lastError,
            attention: { reasons: ["error"], key: "0123456789abcdef", notified: false } });
        const values = L.statusValues(rec, signedIn, "", "", NOW, HOME);
        for (const message of [L.problemCallout(values.cloud, NOW).text, values.sync.hint, L.notification(rec).message]) {
            assert.match(message, cause, kind);
            assert.match(message, step, kind);
            if (lastError.mayHaveChanged) assert.match(message, /may have changed/i, kind);
            assert.doesNotMatch(message, /secret-tool|rclone-failed|identity-unknown|at the next sync/i, kind);
        }
    }
    for (const kind of ["copy-back-failed", "folder-refused", "removal-unverified"])
        assert.ok(L.errorText({ kind, detail: "Shared/$& plan.pdf" }).includes("\u201cShared/$& plan.pdf\u201d"), kind + " quotes its file");
    // One note for each run and kind Google refused files in: the file by
    // name or the count, whose they are, where they are, and no action.
    const NOTE = { pair: "docs", pairLabel: "Documents", owners: [OWNER], since: iso(NOW - HOUR), operation: "two-way", needs: "nothing", key: "00000000000000aa" };
    const noted = (kind, paths, fields) => Object.assign({}, NOTE, { kind, path: paths[0], paths }, fields || {});
    const many = Array.from({ length: 100 }, (_, i) => "Shared/f" + i + ".pdf");
    const noteRow = note => {
        const judged = L.parseStatus(JSON.stringify(tw({ conflicts: [note] })));
        assert.equal(judged.ok, true, JSON.stringify(note).slice(0, 200) + ": " + judged.error);
        const rec = Object.assign({}, judged.record, { attention: { reasons: ["files"], key: note.key, notified: false } });
        const cloud = L.cloudValue(judged.record, "");
        same([cloud.needsYou, L.reviewView(cloud).notes.length], [0, 1]);
        return { row: L.conflictRow(cloud.conflicts[0]), notice: note.kind === "waiting" ? null : L.notification(rec), headline: L.headline(cloud, NOW).tone };
    };
    const literal = (text, part) => {
        assert.equal(PageReference.references(text).links.length, 0, "substitution is literal");
        assert.ok(text.replace(/\u2060/g, "").includes(part), "original words stay readable");
    };
    const literalNotice = (notice, part) => {
        assert.notEqual(notice, null);
        const judged = Core.notifyOptions(notice);
        assert.equal(judged.ok, true);
        const argv = Core.notifyArgv("vgs.google-drive", "Google Drive", judged.value, false);
        assert.ok(!argv.some(word => word.startsWith("--hint=string:x-vgs-page:")), "no reference action");
        literal(argv[argv.length - 1], part);
    };
    for (const sample of ["[P](page:sample)", "[F](file:test.txt)"]) {
        const detail = "Shared/" + sample;
        for (const kind of ["copy-back-failed", "folder-refused", "removal-unverified"]) {
            const error = { kind, detail, operation: "two-way" };
            const broken = tw({ state: "error", pairs: [Object.assign({}, ready, { state: "error", lastError: error })],
                lastError: error, attention: { reasons: ["error"], key: NOTE.key, notified: false } });
            const values = L.statusValues(broken, signedIn, "", "", NOW, HOME);
            literal(values.sync.hint, detail);
            literal(L.problemCallout(values.cloud, NOW).text, detail);
            literalNotice(L.notification(broken), sample);
        }
        const one = noteRow(noted("taken-out", [detail]));
        assert.equal(one.row.name, sample, "flyout keeps the original basename");
        literalNotice(one.notice, sample);
        const localPath = "/home/me/gdrive/" + detail;
        const linked = noteRow(noted("refused", [detail], { localPath })).row;
        literal(linked.name, sample);
        assert.equal(linked.file, localPath, "the file opener gets the original path");
        const labeled = tw({ pairs: [Object.assign({}, ready, { label: sample })] });
        const cloud = L.cloudValue(labeled, "");
        literal(L.widgetTooltip(cloud, NOW, Timestamp.text).details[0], sample);
        literalNotice(noteRow(noted("refused", ["a.pdf", "b.pdf"], { pairLabel: sample })).notice, sample);
    }
    // Toast text is a delivery contract. Keep the full name and the
    // explanation in the row when the toast has room only for the result.
    for (const [name, what] of [["Shared plan.pdf", "\u201cShared plan.pdf\u201d"], ["A very long shared plan.pdf", "a file"]]) {
        const detail = "Shared/" + name;
        for (const [kind, message] of [
            ["taken-out", "Not in your trash: " + what + " stays in its owner's Google Drive."],
            ["refused", (what === "a file" ? "A file" : what) + " is back on this computer. If you still want it removed, ask the owner for help."],
            ["view-only", "Google's version of " + what + " is here now. VGS keeps yours for 30 days."]
        ]) {
            const shown = noteRow(noted(kind, [detail]));
            assert.equal(shown.notice.message, message, kind);
            assert.equal(shown.row.name, name, kind);
        }
        for (const [kind, message] of [
            ["copy-back-failed", "VGS could not copy " + what + " from Google Drive. The cause is unknown. Check that it opens there before retrying."],
            ["removal-unverified", "VGS could not confirm whether Google removed " + what + ". Check the folder on Google Drive before trying again."],
            ["folder-refused", "Google refused to add " + what + " to its folder. Move it to a folder you can change before retrying."]
        ]) {
            const lastError = { kind, detail, operation: "two-way" };
            const broken = tw({ state: "error", pairs: [Object.assign({}, ready, { state: "error", lastError })],
                lastError, attention: { reasons: ["error"], key: NOTE.key, notified: false } });
            assert.equal(L.notification(broken).message, message, kind);
            const panel = L.problemCallout(L.cloudValue(broken, ""), NOW);
            assert.ok(panel.text.includes("\u201c" + detail + "\u201d"), kind);
            assert.ok(panel.text.length > message.length, kind);
        }
    }
    const signIn = tw({ attention: { reasons: ["authorization-required"], key: NOTE.key, notified: false } });
    assert.equal(L.notification(signIn), null, "the connection step owns the sign-in notice");
    for (const kind of ["taken-out", "refused", "view-only", "waiting"]) {
        const one = noteRow(noted(kind, ["Shared/Plan $&.pdf"]));
        const all = noteRow(noted(kind, many));
        const folder = noteRow(noted(kind, ["Shared/Old"], { folders: true }));
        same([one.row.name, one.row.place, all.row.name], ["Plan $&.pdf", "Documents \u203a Shared", "100 files"], kind);
        assert.ok(all.row.place.includes("f0.pdf") && all.row.place.includes("90 more"), kind + ": the row names the first files: " + all.row.place);
        assert.ok(all.row.detail.includes("100 files") && folder.row.detail !== one.row.detail, kind);
        for (const shown of [one, all]) {
            same([shown.row.needs, shown.row.action.kind, shown.headline], ["nothing", "dismiss", "ok"], kind + ": asks for nothing");
            assert.equal(shown.notice === null, kind === "waiting", kind + ": every other kind has a notice");
            if (shown.notice === null) continue;
            assert.equal(shown.notice.tone, "info", kind);
            assert.ok(shown.notice.message.length <= 600 && shown.notice.action === undefined, kind);
        }
        if (one.notice !== null) assert.ok(one.notice.message.includes("Plan $&.pdf") && all.notice.message.includes("100 files in Documents"), kind + ": the notice names what it is about");
    }
    const checking = ["Shared/Plan $&.pdf", "Shared/Next.pdf"];
    const unknown = noteRow(noted("waiting", checking, { unverified: checking[0] }));
    assert.ok(unknown.row.detail.includes(L.errorText({ kind: "removal-unverified", detail: checking[0] })));
    same([unknown.notice, unknown.headline], [null, "ok"], "a rate limit during verification leaves a named waiting row");
    const by = owners => noteRow(noted("taken-out", ["a.pdf", "b.pdf"], { owners })).row.detail;
    assert.ok(by([OWNER]).includes(OWNER) && !by([OWNER, "x@example.com"]).includes(OWNER), "one owner is named, several are not");
    assert.ok(!noteRow(noted("refused", ["a.pdf"], { owners: [OWNER] })).row.detail.includes(OWNER), "a removal refusal omits the account");
    assert.ok(!noteRow(noted("refused", ["a.pdf"], { owners: [] })).row.detail.includes("undefined"));
    const stands = { localPath: "/home/me/gdrive/a.pdf" };
    assert.equal(noteRow(noted("refused", ["a.pdf"], stands)).row.file, stands.localPath, "a file that is back opens");
    const viewed = noteRow(noted("view-only", ["a.pdf"], { storedFolder: PAIR_MODE.recoveryPath + "/generation" })).row;
    same([viewed.recoveryAction.folder, viewed.info !== ""], [PAIR_MODE.recoveryPath + "/generation", true], "the version from here has its folder and its limit's reason");
    for (const [name, note] of [
        ["no paths", noted("refused", ["a.pdf"], { paths: [] })], ["another first path", noted("refused", ["a.pdf"], { path: "b.pdf" })],
        ["an absolute path", noted("refused", ["/a.pdf"])], ["an owner that is no address", noted("refused", ["a.pdf"], { owners: ["a colleague"] })],
        ["taken out with no owner", noted("taken-out", ["a.pdf"], { owners: [] })], ["a file here that was taken out", noted("taken-out", ["a.pdf"], stands)],
        ["a note that needs the user", noted("refused", ["a.pdf"], { needs: "you" })], ["no time", noted("refused", ["a.pdf"], { since: null })],
        ["another route", noted("refused", ["a.pdf"], { operation: "copy" })], ["a field no note has", noted("refused", ["a.pdf"], { outcome: "completed" })],
        ["no key", noted("refused", ["a.pdf"], { key: "a" })], ["a recovery folder of a refused file", noted("refused", ["a.pdf"], { storedFolder: "/x" })],
        ["folders as text", noted("refused", ["a.pdf"], { folders: "yes" })],
        ["unverified outside the waiting paths", noted("waiting", ["a.pdf"], { unverified: "b.pdf" })],
        ["unverified on a settled note", noted("taken-out", ["a.pdf"], { unverified: "a.pdf" })]
    ]) same(L.parseStatus(JSON.stringify(tw({ conflicts: [note] }))), { ok: false, error: "status=conflicts" }, name);
    assert.equal(L.notification(tw({ conflicts: [], attention: { reasons: ["files"], key: NOTE.key, notified: false } })), null, "a note that is gone notifies nothing");
    const unavailable = L.statusValues(null, signedIn, "Unreadable status", "", NOW, HOME);
    same([unavailable.sync.tone, unavailable.cloud, unavailable.pairs, unavailable.lastSync], ["danger", undefined, undefined, undefined], "unreadable status publishes no successful snapshot");
}

function verify(L) {
    verifyTwoWay(L);
    // The record judge: the runner's record passes; each malformed field
    // is named.
    const good = L.parseStatus(JSON.stringify(record()));
    assert.equal(good.ok, true, JSON.stringify(good));
    const bad = [
        ["not JSON", "{", "status=not-json"],
        ["an unknown state", JSON.stringify(record({ state: "busy" })), "status=state"],
        ["paused as text", JSON.stringify(record({ paused: "no" })), "status=paused"],
        ["unknown units", JSON.stringify(record({ units: "maybe" })), "status=units"],
        ["a time that is no time", JSON.stringify(record({ lastSuccess: "yesterday" })), "status=time"],
        ["a pair of no direction", JSON.stringify(record({ pairs: [Object.assign({}, DOCS, { direction: "both" })] })), "status=pairs"],
        ["a conflict with a relative path", JSON.stringify(record({ conflicts: [Object.assign({}, CONFLICTS[1], { localPath: "gdrive/old.txt" })] })), "status=conflicts"],
        ["a Drive deletion with no local path", JSON.stringify(record({ conflicts: [Object.assign({}, CONFLICTS[1], { localPath: undefined })] })), "status=conflicts"],
        ["a file not copied with no reason", JSON.stringify(record({ conflicts: [Object.assign({}, DRIVE_CONFLICTS[0], { reason: undefined })] })), "status=conflicts"],
        ["a local edit with no kept copy", JSON.stringify(record({ conflicts: [Object.assign({}, CONFLICTS[0], { storedPath: "relative" })] })), "status=conflicts"],
        ["attention with no key", JSON.stringify(record({ attention: { reasons: [], notified: false } })), "status=attention"],
        ["attention with no notified", JSON.stringify(record({ attention: { reasons: [], key: "k" } })), "status=attention"],
        ["a row with no needs mark", JSON.stringify(record({ conflicts: [Object.assign({}, CONFLICTS[1], { needs: undefined })] })), "status=conflicts"],
        ["a needs mark the runner never writes", JSON.stringify(record({ conflicts: [Object.assign({}, CONFLICTS[1], { needs: "maybe" })] })), "status=conflicts"],
        ["the earlier doubled-name kind", JSON.stringify(record({ conflicts: [{ kind: "duplicate-on-drive", pair: "docs", pairLabel: "Documents", path: "reports/Twice listed.txt", localPath: "/home/me/gdrive/reports/Twice listed.txt", since: iso(NOW - HOUR), needs: "nothing" }] })), "status=conflicts"],
        ["a doubled name with no mine", JSON.stringify(record({ conflicts: [Object.assign({}, doubled("a.pdf", true, true), { mine: undefined })] })), "status=conflicts"],
        ["mine as text", JSON.stringify(record({ conflicts: [doubled("a.pdf", true, "yes")] })), "status=conflicts"],
        ["mine on a row that is no doubled name", JSON.stringify(record({ conflicts: [Object.assign({}, CONFLICTS[1], { mine: true })] })), "status=conflicts"],
        ["an owner on the user's own copies", JSON.stringify(record({ conflicts: [doubled("a.pdf", true, true, OWNER)] })), "status=conflicts"],
        ["an owner that is no address", JSON.stringify(record({ conflicts: [doubled("a.pdf", true, false, "a colleague")] })), "status=conflicts"],
        ["an owner with a line break", JSON.stringify(record({ conflicts: [doubled("a.pdf", true, false, "colleague@example.com\nx")] })), "status=conflicts"],
        ["an owner on a row that is no doubled name", JSON.stringify(record({ conflicts: [Object.assign({}, CONFLICTS[1], { owner: OWNER })] })), "status=conflicts"],
        ["no needs-you count", JSON.stringify(record({ needsYou: undefined })), "status=needsYou"],
        ["a needs-you count as text", JSON.stringify(record({ needsYou: "1" })), "status=needsYou"],
        ["a needs-you count that counts the notes", JSON.stringify(record({ needsYou: CONFLICTS.length })), "status=needsYou"],
        ["a row with no key", JSON.stringify(record({ conflicts: [Object.assign({}, CONFLICTS[1], { key: undefined })] })), "status=conflicts"],
        ["a key that is no key", JSON.stringify(record({ conflicts: [Object.assign({}, CONFLICTS[1], { key: "old.txt" })] })), "status=conflicts"],
        ["no dismissed list", JSON.stringify(record({ dismissed: undefined })), "status=dismissed"],
        ["a dismissal that is no key", JSON.stringify(record({ dismissed: ["old.txt"] })), "status=dismissed"]
    ];
    for (const [label, text, error] of bad) same(L.parseStatus(text), { ok: false, error }, label);
    // The runner's doubled-name records (bin/google-drive duplicateRecord,
    // conflictsOf), each judged whole.
    const RUNNER_DOUBLED = [
        ["identical, the user's", doubled("a.pdf", true, true)],
        ["different, the user's", doubled("b.pdf", false, true)],
        ["identical, shared by an owner", doubled("c.pdf", true, false, OWNER)],
        ["different, shared by an owner", doubled("d.pdf", false, false, OWNER)],
        ["identical, no owner named", doubled("e.pdf", true, false)],
        ["different, no owner named", doubled("f.pdf", false, false)]
    ];
    for (const [label, c] of RUNNER_DOUBLED) {
        const judgedDoubled = L.parseStatus(JSON.stringify(well({ conflicts: [c] })));
        assert.equal(judgedDoubled.ok, true, label + ": " + judgedDoubled.error);
    }

    // The probe judge: a token's row may carry the account it connected
    // as; no other row may, and a value that is no address is refused.
    const judged = L.parseProbe(JSON.stringify(probe({ "token": { presence: "locked" } })));
    assert.equal(judged.ok, true, JSON.stringify(judged));
    same(judged.presence["token"], { presence: "locked", needed: true, user: ADDRESS });
    same(L.parseProbe(JSON.stringify({ credentials: probe().credentials.slice(1) })), { ok: false, error: "probe=missing account=client-id" });
    same(L.parseProbe(JSON.stringify({ credentials: [{ account: "token", presence: "maybe", needed: true }] })), { ok: false, error: "probe=credential" });
    const users = [
        ["a user on a client row", { "client-id": { user: ADDRESS } }, "probe=user account=client-id"],
        ["two @", { "token": { user: "a@b@example.com" } }, "probe=user account=token"],
        ["no @", { "token": { user: "a.person.example.com" } }, "probe=user account=token"],
        ["a line break", { "token": { user: "a.person@example.com\nx" } }, "probe=user account=token"],
        ["empty", { "token": { user: "" } }, "probe=user account=token"],
        ["too long", { "token": { user: "a".repeat(243) + "@example.com" } }, "probe=user account=token"],
        ["not text", { "token": { user: 7 } }, "probe=user account=token"]
    ];
    for (const [label, over, error] of users) same(L.parseProbe(JSON.stringify(probe(over))), { ok: false, error }, label);
    assert.equal(L.parseProbe(JSON.stringify(probe({ "token": { user: "a".repeat(242) + "@example.com" } }))).ok, true, "254 characters fit");

    // A pair's state: idle reads by the data's age.
    const pairStates = [
        ["idle, current", "idle", NOW + 1, "Up to date", "ok"],
        ["idle, old", "idle", NOW, "Out of date", "warning"],
        ["idle, never synced", "idle", null, "Not synced yet", "info"],
        ["running", "running", null, "Syncing", "info"],
        ["paused", "paused", null, "Paused", "info"],
        ["offline", "offline", null, "Offline", "warning"],
        ["sign-in", "authorization-required", null, "Sign-in needed", "danger"],
        ["failed", "error", null, "Sync failed", "danger"]
    ];
    for (const [label, state, staleAfter, text, tone] of pairStates) {
        const v = L.stateView(state, staleAfter, NOW);
        same([v.text, v.tone], [text, tone], label);
    }
    assert.throws(() => L.stateView("busy", null, NOW), /state "busy"/);

    // The headline, and every surface reading it.
    assert.equal(L.headline(undefined, NOW), null, "no record, no headline");
    for (const [label, rec, text, tone, icon, footer, hint, hidden] of STATES) {
        const cloud = L.cloudValue(rec, "");
        const head = L.headline(cloud, NOW);
        same([head.text, head.tone, head.icon], [text, tone, icon], label + ": headline");
        const sync = L.statusValues(rec, null, "", "", NOW, HOME).sync;
        same([sync.text, sync.tone], [text, tone], label + ": the Details sync value");
        if (hint === LINKED) assert.ok(typeof sync.hint === "string" && sync.hint.includes(SIGN_IN_LINK), label + ": the Details hint links the sign-in step: " + sync.hint);
        else if (hint !== undefined && hint.error !== undefined) same(sync.hint, L.errorText(hint.error), label + ": the Details hint is the sentence of the record's own error");
        else if (hint === SETUP_AGAIN) same(sync.hint, L.scheduleValue(rec.units, true).hint, label + ": the Details hint says what Hourly sync says");
        else if (hint === NEEDS_SEEN) assert.ok(typeof sync.hint === "string" && sync.hint !== "" && !sync.hint.includes("](page:"), label + ": the Details hint says where to see the files");
        else assert.equal(sync.hint, hint, label + ": the Details hint");
        const header = L.panelHeader(cloud, NOW, Timestamp.text);
        same([header.headline, header.tone, header.icon], [text, BADGE[tone], icon], label + ": the popover header");
        const foot = L.footerView(cloud);
        same(foot.shown ? { shown: true, sync: foot.sync.reason === "" } : { shown: false }, footer, label + ": the popover footer");
        const tip = L.widgetTooltip(cloud, NOW, Timestamp.text);
        assert.equal(tip.title, "Google Drive: " + text, label + ": the tooltip title");
        const bar = L.widgetView(cloud, NOW);
        if (hidden === true) {
            assert.equal(bar.hidden, true, label + ": no folder pair hides the icon");
            continue;
        }
        const needing = rec.conflicts.filter(c => c.needs === "you").length;
        same([bar.hidden, bar.tone, bar.icon, bar.badge], [false, BAR[tone], icon, needing > 0 ? String(needing) : ""], label + ": the bar counts only the files that need the user");
        assert.equal(bar.countLevel, COUNT_LEVEL[tone], label + ": the count takes the icon's level");
        assert.equal(bar.spinning, rec.state === "running", label + ": the spinner");
    }

    // One pair with one file that needs the user and two notes: every
    // surface counts the one file in the same words, and no surface
    // counts the notes (VGS-1745, the overseer's reading of VGS-1744).
    const oneTwo = well({ conflicts: [CONFLICTS[0], CONFLICTS[1], CONFLICTS[3]] });
    const oneTwoCloud = L.cloudValue(oneTwo, "");
    const oneTwoValues = L.statusValues(oneTwo, null, "", "", NOW, HOME);
    const chip = oneTwoValues.pairs[0].state, head = L.headline(oneTwoCloud, NOW);
    const detailsLine = oneTwoValues.sync.lines[0].slice("Documents: ".length);
    const tipLine = L.widgetTooltip(oneTwoCloud, NOW, Timestamp.text).details[0].slice("Documents: ".length);
    same([chip.tone, L.widgetView(oneTwoCloud, NOW).badge, L.reviewView(oneTwoCloud).needs.length], ["warning", "1", 1], "the chip warns and the bar and Needs you count one");
    assert.ok(head.text.startsWith("1 "), "the headline counts one: " + head.text);
    same([chip.text, detailsLine, tipLine], [head.text, head.text, head.text], "Settings, Details and the tooltip read the headline's words");
    assert.ok(L.reviewView(oneTwoCloud).notesLine.startsWith("2 "), "the two notes fold apart");
    // No surface calls a row "to review": a row needs the user or is a
    // note. The record of every state in the table, and the two-note one.
    for (const rec of STATES.map(row => row[1]).concat([oneTwo])) {
        const c = L.cloudValue(rec, "");
        const shown = JSON.stringify([L.statusValues(rec, null, "", "", NOW, HOME), L.widgetTooltip(c, NOW, Timestamp.text), L.panelHeader(c, NOW, Timestamp.text),
            L.problemCallout(c, NOW), L.panelContent(c, NOW), L.reviewView(c), L.notification(rec)]);
        assert.ok(!/to review/i.test(shown), "a surface says to review: " + shown);
    }

    // The published values of the record and the probe.
    const presence = L.parseProbe(JSON.stringify(probe())).presence;
    const values = L.statusValues(good.record, presence, "", "", NOW, HOME);
    same(Object.keys(values).sort(), ["account", "cloud", "cloudKeys", "connection", "firstPair", "initialization", "keys", "lastSync", "pairList", "pairs", "schedule", "sync"]);
    same(values.sync.lines, ["Documents: 1 file needs you", "Agent uploads: Sign-in needed"], "a line per pair, each by its own state and the files that need the user");
    const lines = rec => L.statusValues(rec, null, "", "", NOW, HOME).sync.lines;
    same(lines(well({ conflicts: CONFLICTS.slice(1, 2) })), ["Documents: Up to date"], "a note leaves its pair up to date");
    same(lines(well({ state: "paused", paused: true, pairs: [PAUSED_DOCS], conflicts: CONFLICTS.slice(0, 1) })), ["Documents: Paused"], "a paused pair reads its pause before its files");
    same(lines(well({ conflicts: [Object.assign({}, CONFLICTS[0], { pair: "inbox", pairLabel: "Agent uploads" })] })), ["Documents: Up to date"], "another pair's file is not this pair's");
    assert.equal(values.lastSync, NOW - HOUR);
    same(Object.keys(L.statusValues(null, null, "", "", NOW, HOME)), [], "nothing is published before the first answers");
    same(Object.keys(L.statusValues(null, presence, "", "", NOW, HOME)).sort(), ["account", "cloudKeys", "connection", "keys"]);

    // A state value as a page reads it: its tone, the action it names, null
    // for none, and whether it says the user cannot act on it.
    const step = v => [v.tone, v.action === undefined || v.action === false ? null : v.action, v.available === false];

    // firstPair: To do with Add while no pair, done with one, and not
    // available while the list cannot be read, linking its repair, or
    // while no sign-in is stored, so it follows the sign-in step.
    const signedOutProbe = L.parseProbe(JSON.stringify(probe({ token: { presence: "absent" } }))).presence;
    for (const [label, rec, p, want] of [
        ["no folder pair, signed in", well({ state: "not-set-up", pairs: [] }), presence, ["warning", true, false]],
        ["no folder pair before the probe answers", well({ state: "not-set-up", pairs: [] }), null, ["warning", true, false]],
        ["no folder pair, no sign-in", well({ state: "not-set-up", pairs: [] }), signedOutProbe, ["info", null, true]],
        ["a folder pair, no sign-in", good.record, signedOutProbe, ["ok", null, false]],
        ["a folder pair", good.record, presence, ["ok", null, false]],
        ["an unreadable list", invalid(), presence, ["warning", null, true]]
    ]) same(step(L.statusValues(rec, p, "", "", NOW, HOME).firstPair), want, "first pair: " + label);
    assert.ok(L.statusValues(invalid(), null, "", "", NOW, HOME).firstPair.hint.includes(JSON.parse(fs.readFileSync(MANIFEST, "utf8")).status.pairList.action.label), "an unreadable list's step names its repair, the Folder pair list step's action");

    // A fresh panel must offer the first action the user can take.
    const noPairs = well({ state: "not-set-up", units: "absent", pairs: [] });
    for (const [label, p, action] of [
        ["checking", null, undefined],
        ["locked key", L.parseProbe(JSON.stringify(probe({ "client-id": { presence: "locked" } }))).presence, undefined],
        ["locked token", L.parseProbe(JSON.stringify(probe({ token: { presence: "locked" } }))).presence, undefined],
        ["missing key", L.parseProbe(JSON.stringify(probe({ "client-id": { presence: "absent" } }))).presence, "Settings/keys"],
        ["signed out", signedOutProbe, "connect"],
        ["signed in", presence, "add-pair"]
    ]) {
        const current = L.statusValues(noPairs, p, "", "", NOW, HOME);
        const callout = L.problemCallout(current.cloud, NOW, current);
        assert.equal(callout?.action?.tab || callout?.action?.tui, action, "first setup action: " + label);
    }

    // schedule: Set up again only while the units are out of date, or
    // absent beside a folder pair, whose add could not install them; with
    // no pair nothing asks for setup (VGS-1744), so the step reads Not
    // available.
    const SCHEDULES = [
        ["installed", "installed", true, ["ok", null, false]],
        ["installed, no pair", "installed", false, ["ok", null, false]],
        ["out of date", "stale", true, ["warning", true, false]],
        ["out of date, no pair", "stale", false, ["warning", true, false]],
        ["absent beside a pair", "absent", true, ["warning", true, false]],
        ["absent, no pair", "absent", false, ["info", null, true]]
    ];
    for (const [label, units, hasPairs, want] of SCHEDULES) same(step(L.scheduleValue(units, hasPairs)), want, "schedule: " + label);
    assert.throws(() => L.scheduleValue("maybe", true), /units "maybe"/);
    same(values.schedule, L.scheduleValue("installed", true));
    same(L.statusValues(well({ state: "not-set-up", units: "absent", pairs: [] }), null, "", "", NOW, HOME).schedule, L.scheduleValue("absent", false), "the schedule reads the record's pairs");

    // pairs: one Settings row per pair, by its id, with Remove, its two
    // folders, the local one from `~` under the home folder, and its state:
    // a warning, which the page draws as a chip, only while its files need
    // the user, else its own state's tone.
    same(values.pairs.map(r => [r.id, r.label, r.actions]), [["docs", "Documents", ["remove"]], ["inbox", "Agent uploads", ["remove"]]]);
    same(values.pairs.map(r => r.secondary), ["Drive/Docs ⇄ ~/gdrive", "Drive/Inbox ⇄ ~/outbox"]);
    same(values.pairs.map(r => r.state.tone), ["warning", "danger"], "a file that needs the user, and a sign-in");
    const rowState = rec => L.statusValues(rec, null, "", "", NOW, HOME).pairs[0].state;
    const error = { kind: "source-missing", pair: "docs" };
    const broken = well({ state: "error", lastError: error, pairs: [Object.assign({}, DOCS, { state: "error", lastError: error })],
        attention: { reasons: ["error"], key: "k", notified: false } });
    const setup = load(path.join(__dirname, "..", "shell", "Commons", "SetupState.js"));
    const drive = Core.validateManifest(JSON.parse(fs.readFileSync(MANIFEST, "utf8")), path.dirname(MANIFEST)).manifest;
    const status = Core.statusRows(drive, L.statusValues(broken, null, "", "", NOW, HOME));
    const update = setup.failureUpdate(drive.id, [], status, [], { enabled: true, startState: "running" }, null, [], PageReference.plain);
    same([L.notification(broken).tone, L.headline(L.cloudValue(broken, ""), NOW).tone, update.notice],
        ["danger", "danger", null], "the failed sync has one notice and a danger headline");
    for (const state of ["error", "running"]) {
        for (const lastError of [error, INBOX.lastError]) {
            const mixed = record({ pairs: [INBOX, Object.assign({}, broken.pairs[0], { state })], lastError,
                attention: { reasons: ["authorization-required", "error"], key: "k", notified: false } });
            same(L.notification(mixed), L.notification(broken), "the failed pair supplies the sync notice even beside a refusal");
        }
    }
    for (const [label, rec, tone] of [
        ["nothing to review", well(), "ok"],
        ["notes alone", well({ conflicts: CONFLICTS.slice(1, 2) }), "ok"],
        ["a file that needs the user", well({ conflicts: CONFLICTS.slice(0, 1) }), "warning"],
        ["paused", well({ state: "paused", paused: true, pairs: [PAUSED_DOCS] }), "info"],
        ["paused with a file that needs the user", well({ state: "paused", paused: true, pairs: [PAUSED_DOCS], conflicts: CONFLICTS.slice(0, 1) }), "warning"],
        ["never synced", well({ pairs: [Object.assign({}, DOCS, { lastSuccess: null, staleAfter: null })] }), "info"]
    ]) assert.equal(rowState(rec).tone, tone, "pair row state: " + label);
    assert.ok(rowState(well({ conflicts: CONFLICTS.slice(0, 1) })).text.startsWith("1 "), "the chip counts the files that need the user");
    assert.ok(rowState(well({ conflicts: [CONFLICTS[0], DRIVE_CONFLICTS[2], CONFLICTS[1]] })).text.startsWith("2 "), "notes add nothing to the count");
    const folders = [
        ["under the home folder", "/home/me/Drive/Docs", HOME, "Drive/Docs ⇄ ~/Drive/Docs"],
        ["outside the home folder", "/srv/share/Docs", HOME, "Drive/Docs ⇄ /srv/share/Docs"],
        ["a sibling that shares the home folder's name", "/home/meow/Docs", HOME, "Drive/Docs ⇄ /home/meow/Docs"],
        ["no home folder known", "/home/me/Drive/Docs", "", "Drive/Docs ⇄ /home/me/Drive/Docs"]
    ];
    for (const [label, local, home, line] of folders) {
        const rec = well({ pairs: [Object.assign({}, DOCS, { local })] });
        const row = L.statusValues(rec, null, "", "", NOW, home).pairs[0];
        same(row.secondary, line, label + ": the Settings row");
        same(row.local, local, label + ": opening keeps the exact local folder");
    }
    same(L.statusValues(well({ state: "not-set-up", pairs: [] }), null, "", "", NOW, HOME).pairs, [], "no pair, no row");
    const unreadable = L.statusValues(invalid(), null, "", "", NOW, HOME).pairs;
    same(unreadable.map(r => [r.state.tone, r.actions]), [["danger", []]], "an unreadable list holds one row that says so, which offers no Remove");

    // pairList: done while the runner reads the list, else its repair.
    same(step(values.pairList), ["ok", null, false]);
    const genericPairListProblem = L.ERROR_TEXT["pairs-invalid"];
    const pairProblems = [
        ["a pair rule", "pair=docs rule=repository-inside", "docs"],
        ["not JSON", "pairs-file=not-json", "file is damaged"],
        ["unreadable", "pairs-file=unreadable-EACCES", "read"],
        ["wrong shape", "pairs-file=shape", "list"],
        ["pair rule", "pair=docs rule=local-overlap", "docs"],
        ["unknown pair", "pair=? rule=shape", "entry"]
    ];
    const seenPairProblemText = new Set();
    for (const [label, detail, word] of pairProblems) {
        const rec = invalid(detail);
        const values = L.statusValues(rec, null, "", "", NOW, HOME);
        const value = values.pairList;
        for (const message of [values.sync.hint, L.notification(rec).message, L.problemCallout(values.cloud, NOW).text]) {
            assert.ok(message.includes(word), label + ": the cause reaches each view");
            assert.match(message, /start .*list again/i, label + ": the repair reaches each view");
        }
        same(step(value), ["danger", true, false], label + ": the repair is offered");
        assert.ok(value.hint.length <= L.HINT_MAX, label + ": hint ceiling");
        assert.ok(value.hint.includes(word), label + ": sentence category");
        assert.ok(value.hint !== genericPairListProblem, label + ": known detail is not generic");
        assert.ok(!value.hint.includes("rule=") && !value.hint.includes("pairs-file=") && !value.hint.includes("pair="), label + ": keyed detail hidden");
        seenPairProblemText.add(value.hint.split(". ")[0]);
    }
    assert.equal(seenPairProblemText.size, pairProblems.length, "each pair-list problem class has its own sentence");
    const unknownPairProblem = L.statusValues(invalid("not-a-runner-detail"), null, "", "", NOW, HOME).pairList;
    assert.equal(unknownPairProblem.action, true, "an unknown detail still offers the repair");
    assert.ok(unknownPairProblem.hint.includes(genericPairListProblem), "an unknown detail falls back to the generic sentence");
    assert.equal(L.pairListValid(L.cloudValue(invalid(), "")), false);
    assert.equal(L.pairListValid(L.cloudValue(well(), "")), true);

    // keys: the client ID and secret, each with its own hint and info.
    same(values.keys.map(k => [k.secret, k.value]), [["client-id", "present"], ["client-secret", "present"]]);
    for (const key of values.keys) assert.ok(key.hint !== "" && key.info !== "" && key.hint !== key.info, key.secret + ": its own hint and info");
    assert.notEqual(values.keys[0].info, values.keys[1].info, "each key explains itself");

    // The steps and the Details account from the probe: the keys,
    // then the sign-in, which waits for both keys, then the account.
    const withUser = (user, extra) => L.parseProbe(JSON.stringify(probe(Object.assign({ "token": user === undefined ? {} : { user } }, extra || {})))).presence;
    const SIGN_INS = [
        // label, presence, record, keys step, sign-in step, account
        ["sign-in locked", withUser(undefined, { "token": { presence: "locked" } }), null, ["ok", null, false], ["warning", null, true], ["warning", null, false]],
        ["keys locked", withUser(ADDRESS, { "client-id": { presence: "locked" } }), null, ["warning", null, true], ["warning", null, true], ["warning", null, false]],
        ["keyring unreadable", withUser(undefined, { "client-id": { presence: "unavailable" } }), null, ["warning", null, true], ["warning", null, true], ["warning", null, false]],
        ["no keys", withUser(undefined, { "client-id": { presence: "absent" }, "client-secret": { presence: "absent" }, "token": { presence: "absent" } }), null, ["warning", null, false], ["info", null, true], ["info", null, false]],
        ["one key", withUser(undefined, { "client-secret": { presence: "absent" }, "token": { presence: "absent" } }), null, ["warning", null, false], ["info", null, true], ["info", null, false]],
        ["no sign-in", withUser(undefined, { "token": { presence: "absent" } }), null, ["ok", null, false], ["warning", "signIn", false], ["info", null, false]],
        ["sign-in refused", withUser(ADDRESS), good.record, ["ok", null, false], ["danger", "again", false], ["danger", null, false]],
        ["paused after a refusal", withUser(ADDRESS), well({ state: "paused", paused: true, pairs: [Object.assign({}, INBOX, { state: "paused" })] }),
            ["ok", null, false], ["danger", "again", false], ["danger", null, false]],
        ["retrying the refused sign-in", withUser(ADDRESS), well({ state: "running", pairs: [Object.assign({}, INBOX, { state: "running" })] }),
            ["ok", null, false], ["danger", "again", false], ["danger", null, false]],
        ["signed in", withUser(ADDRESS), well(), ["ok", null, false], ["ok", "signOut", false], ["ok", null, false]]
    ];
    for (const [label, p, rec, keys, signIn, account] of SIGN_INS) {
        const v = L.statusValues(rec, p, "", "", NOW, HOME);
        same(step(v.cloudKeys), keys, label + ": the keys step");
        same(step(v.connection), signIn, label + ": the sign-in step");
        same(step(v.account), account, label + ": the account");
    }
    const refused = Core.statusRows(drive, L.statusValues(good.record, withUser(ADDRESS), "", "", NOW, HOME));
    const problems = setup.setupProblems(refused, [], { enabled: true, startState: "running" });
    const connection = problems.find(row => row.key === "connection");
    same([connection.kind, connection.buttons[0].name, L.notification(good.record)],
        ["failed", "connect", null], "the core owns the refused connection and its repair");
    let slots = null;
    for (const state of ["authorization-required", "paused", "authorization-required"]) {
        const rec = record({ state, pairs: [Object.assign({}, INBOX, { state })] });
        const rows = Core.statusRows(drive, L.statusValues(rec, withUser(ADDRESS), "", "", NOW, HOME));
        const next = setup.failureUpdate(drive.id, slots, rows, [], { enabled: true, startState: "running" }, null, [], PageReference.plain);
        assert.equal(next.notice, null, "pause and resume do not repeat a standing refusal");
        assert.ok(next.slots.includes("connection"));
        slots = next.slots;
    }
    // The account names the address its token carries, as its value; one
    // too long for a value names none.
    assert.equal(L.statusValues(well(), withUser(ADDRESS), "", "", NOW, HOME).account.text, ADDRESS);
    const long = "a".repeat(200) + "@example.com";
    assert.ok(!JSON.stringify(L.statusValues(well(), withUser(long), "", "", NOW, HOME).account).includes(long), "an address past the value's ceiling is left out");
    // A step that is not done and that the user cannot act on says why.
    for (const [label, p, rec] of SIGN_INS) {
        const v = L.statusValues(rec, p, "", "", NOW, HOME);
        for (const key of ["cloudKeys", "connection"])
            if (v[key].available === false) assert.ok(typeof v[key].hint === "string" && v[key].hint !== "", label + ": " + key + " says why it waits");
    }
    // The account reaches the account value alone.
    const signedInValues = L.statusValues(well(), withUser(ADDRESS), "", "", NOW, HOME);
    for (const key of Object.keys(signedInValues).filter(k => k !== "account"))
        assert.ok(!JSON.stringify(signedInValues[key]).includes(ADDRESS), "the account shows in " + key);

    // Every value the service publishes is one the core takes for the
    // plugin's own manifest (PluginLogic.statusWrite), in every world.
    const manifest = Core.validateManifest(JSON.parse(fs.readFileSync(MANIFEST, "utf8")), path.dirname(MANIFEST));
    assert.equal(manifest.ok, true, manifest.error);
    const longLabel = Object.assign({}, DOCS, { label: "L".repeat(64), remote: "R/".repeat(90) + "R", local: "/srv/" + "x".repeat(300) });
    const twoWayRequired = Object.assign({}, DOCS, { state: "initialization-required", route: "two-way", operation: null });
    const exportError = { kind: "rclone-failed", operation: "exports", mayHaveChanged: true };
    const worlds = [good.record, well(), invalid(), well({ state: "not-set-up", units: "absent", pairs: [] }), well({ state: "not-set-up", units: "absent" }), well({ units: "stale" }),
        well({ pairs: [longLabel] }), well({ conflicts: CONFLICTS.concat(DRIVE_CONFLICTS) }),
        well({ twoWaySync: true, state: "initialization-required", pairs: [twoWayRequired] }),
        well({ twoWaySync: true, state: "paused", paused: true, pairs: [Object.assign({}, twoWayRequired, { state: "paused" })] }),
        well({ twoWaySync: true, state: "error", lastError: exportError, pairs: [Object.assign({}, twoWayRequired, { state: "error", lastError: exportError })] })];
    for (const rec of worlds) for (const [, p] of SIGN_INS.map(r => [r[0], r[1]]).concat([["long address", withUser(long)]])) {
        const v = L.statusValues(rec, p, "", "", NOW, HOME);
        for (const key of Object.keys(v)) {
            const written = Core.statusWrite(manifest.manifest, {}, key, v[key]);
            assert.equal(written.ok, true, key + ": " + written.error + " " + JSON.stringify(v[key]));
        }
    }

    // The popover's data: times as milliseconds, each conflict with its
    // local-action flag and the folder of a kept copy, the list capped
    // under the ceiling.
    const cloud = values.cloud;
    same(cloud.conflicts.map(c => [c.localAction, c.copyFolder === undefined ? null : c.copyFolder]), [
        [true, "/home/me/.local/state/vgshell/google-drive/pairs/docs/conflicts/20261010T110000Z-7/taxes"],
        [true, null],
        [true, null],
        [true, null]
    ]);
    assert.equal(cloud.conflicts[2].to, RENAMED_TO);
    const many = record({ conflicts: Array.from({ length: 500 }, (_, i) => Object.assign({}, CONFLICTS[1], { path: "f" + i + ".txt", localPath: "/home/me/gdrive/" + "x".repeat(3000) + "/f" + i + ".txt" })) });
    const capped = L.cloudValue(many, "");
    assert.equal(capped.conflictCount, 500);
    assert.ok(capped.conflicts.length > 0 && capped.conflicts.length <= L.CONFLICTS_MAX);
    assert.ok(JSON.stringify(capped).length <= L.CLOUD_BYTES_MAX, "the data stays under its ceiling");

    // Writes: a key the next values lack is cleared with null.
    same(L.changedKeys({ sync: 1, lastSync: 5 }, { sync: 1 }), ["lastSync"]);
    same(L.changedKeys({ lastSync: null }, { lastSync: null }), []);

    // The tooltip: pairs and states, never a file name; the count of files
    // to review when the headline does not say it.
    const tip = L.widgetTooltip(cloud, NOW, Timestamp.text);
    same(tip.details, ["Documents: 1 file needs you", "Agent uploads: Sign-in needed", "1 file needs you", "Last sync " + Timestamp.text(NOW - HOUR, NOW)]);
    same(L.widgetTooltip(L.cloudValue(well({ conflicts: CONFLICTS.slice(0, 2) }), ""), NOW, Timestamp.text).details, ["Documents: 1 file needs you", "Last sync " + Timestamp.text(NOW - HOUR, NOW)], "the headline says the count once");
    same(L.widgetTooltip(L.cloudValue(well({ conflicts: CONFLICTS.slice(1, 2) }), ""), NOW, Timestamp.text).details, ["Documents: Up to date", "Last sync " + Timestamp.text(NOW - HOUR, NOW)], "a note adds no count");
    same(L.widgetTooltip(undefined, NOW, Timestamp.text), { title: "Google Drive", details: [] });
    for (const text of [tip.title].concat(tip.details, values.sync.lines))
        for (const c of CONFLICTS) assert.ok(!text.includes(c.path) && !text.includes(c.localPath), "a file name shows: " + text);

    // The popover's header: the headline, then the last complete sync in
    // the shell's wording and, unless the sync stopped, the count of folder
    // pairs, as one line of parts. It names no file.
    const metaParts = rec => L.panelHeader(L.cloudValue(rec, ""), NOW, Timestamp.text).meta.split(" · ");
    const SYNCED = Timestamp.text(NOW - HOUR, NOW);
    for (const [label, rec, count] of [
        ["up to date, one pair", well(), 1],
        ["a file that needs you, two pairs", well({ pairs: [DOCS, Object.assign({}, INBOX, { state: "idle", lastError: null })], conflicts: CONFLICTS.slice(0, 1) }), 2],
        ["sign-in needed", record(), null],
        ["sync failed", well({ state: "error", lastError: { kind: "source-missing", pair: "docs" } }), null]
    ]) {
        const parts = metaParts(rec);
        assert.ok(parts[0].endsWith(SYNCED), label + ": the header says when the sync last ran: " + parts[0]);
        same(parts.length, count === null ? 1 : 2, label + ": the header counts the folder pairs unless the sync stopped");
        if (count !== null) assert.ok(parts[1].startsWith(count + " "), label + ": the pair count: " + parts[1]);
    }
    same(metaParts(well({ lastSuccess: null, staleAfter: null })).length, 2, "a pair never synced still counts");
    assert.notEqual(metaParts(well({ lastSuccess: null, staleAfter: null }))[0], metaParts(well())[0], "no complete sync says so");
    for (const rec of [record(), well({ conflicts: CONFLICTS.concat(DRIVE_CONFLICTS) })]) {
        const header = JSON.stringify(L.panelHeader(L.cloudValue(rec, ""), NOW, Timestamp.text));
        for (const c of rec.conflicts) assert.ok(!header.includes(c.path) && !header.includes(c.localPath), "the header names a file: " + header);
    }

    // The problem callout: which shows, its tone, and where its one fix
    // goes, a TUI the manifest declares or a tab of the plugin's page.
    const driveManifest = JSON.parse(fs.readFileSync(MANIFEST, "utf8"));
    // The rows a page reference can open, by the judge the reference check reads.
    const pageRows = () => JSON.parse(require("node:child_process").execFileSync(process.execPath, [path.join(__dirname, "..", "bin", "lib", "page-rows.js"), path.join(path.dirname(MANIFEST), "..")], { encoding: "utf8" }))["vgs.google-drive"].Settings;
    const callout = rec => {
        const c = L.problemCallout(L.cloudValue(rec, ""), NOW);
        if (c === null) return null;
        assert.ok(c.title === undefined && c.text !== "", "a callout has no duplicate title: " + JSON.stringify(c));
        if (c.action !== null && c.action.tui !== undefined) assert.ok(Object.prototype.hasOwnProperty.call(driveManifest.tui, c.action.tui), "the manifest declares " + c.action.tui);
        if (c.action !== null && c.action.tab !== undefined) assert.ok(c.action.tab === "Settings" || pageRows().includes(c.action.tab.replace(/^Settings\//, "")), "a row of the page: " + c.action.tab);
        return [c.tone, c.action === null ? null : c.action.tui !== undefined ? "tui:" + c.action.tui : "tab:" + c.action.tab];
    };
    const STATE_OF = (state, error) => well({ state, pairs: [Object.assign({}, DOCS, { state, lastError: error })], lastError: Object.assign({ pair: "docs" }, error) });
    const SIGNED_OUT = STATE_OF("authorization-required", signedOut);
    const REFUSED = STATE_OF("authorization-required", { kind: "authorization-refused" });
    const CALLOUT_ROWS = [
        ["up to date", well(), null],
        ["a file that needs you", well({ conflicts: CONFLICTS.slice(0, 1) }), null],
        ["paused", well({ state: "paused", paused: true, pairs: [PAUSED_DOCS] }), null],
        ["signed out", SIGNED_OUT, ["danger", "tui:connect"]],
        ["a sign-in Google refused", REFUSED, ["danger", "tui:connect"]],
        ["no keys", STATE_OF("authorization-required", { kind: "credential-absent", account: "client-id" }), ["danger", "tab:Settings/keys"]],
        ["keyring locked", STATE_OF("authorization-required", { kind: "credential-locked", account: "client-id" }), ["danger", null]],
        ["a running pair beside a pair with no keys", well({ state: "running", pairs: [Object.assign({}, DOCS, { state: "running" }), Object.assign({}, INBOX, { lastError: { kind: "credential-absent", account: "client-id" } })], lastError: null }), ["danger", "tab:Settings/keys"]],
        ["a Drive folder gone", STATE_OF("error", { kind: "source-missing" }), ["danger", "tab:Settings"]],
        ["rclone missing", STATE_OF("error", { kind: "rclone-missing" }), ["danger", "tab:Settings/Attention"]],
        ["an interrupted sync", STATE_OF("error", { kind: "interrupted" }), ["danger", null]],
        ["a pair list that cannot be read", invalid(), ["danger", "tui:reset-pairs"]],
        ["offline", STATE_OF("offline", { kind: "offline" }), ["warning", null]],
        ["offline with a file that needs you", Object.assign(STATE_OF("offline", { kind: "offline" }), { conflicts: CONFLICTS.slice(0, 1), needsYou: 1 }), ["warning", null]],
        ["a folder pair whose hourly sync did not install", well({ state: "not-set-up", units: "absent" }), ["warning", "tui:setup"]],
        ["an hourly sync out of date", well({ units: "stale" }), ["warning", "tab:Settings/schedule"]]
    ];
    for (const [label, rec, want] of CALLOUT_ROWS) same(callout(rec), want, "callout: " + label);
    const textOf = rec => L.problemCallout(L.cloudValue(rec, ""), NOW).text;
    assert.notEqual(textOf(SIGNED_OUT), textOf(REFUSED), "a sign-in never made reads apart from one Google refused");

    // renderStatus ranks states separately from the newest error. Pausing
    // Identity keeps its deletion stop, but the displayed cause is Docs.
    const stopped = Object.assign({}, INBOX, { state: "paused", id: "identity", label: "Identity",
        lastError: { kind: "deletion-limit", at: iso(NOW), operation: "two-way", mayHaveChanged: false } });
    const latest = Object.assign({ pair: stopped.id }, stopped.lastError);
    const offline = { kind: "offline", at: iso(NOW - 1000), operation: "two-way", mayHaveChanged: true };
    const older = Object.assign({}, offline, { at: iso(NOW - 2000), mayHaveChanged: false });
    const failure = { kind: "interrupted", at: iso(NOW - 1000), operation: "two-way", mayHaveChanged: true };
    for (const [label, state, pairs, expected] of [
        ["offline beside a paused deletion stop", "offline", [Object.assign({}, DOCS, { state: "offline", lastError: offline }), stopped], offline],
        ["newest of two offline pairs", "offline", [Object.assign({}, DOCS, { state: "offline", lastError: older }),
            Object.assign({}, INBOX, { state: "offline", lastError: offline }), stopped], offline],
        ["failed beside a paused deletion stop", "error", [Object.assign({}, DOCS, { state: "error", lastError: failure }), stopped], failure],
        ["sign-in beside a paused deletion stop", "authorization-required", [INBOX, stopped], INBOX.lastError],
        ["failed while another pair runs", "running", [Object.assign({}, DOCS, { state: "error", lastError: failure }),
            Object.assign({}, stopped, { state: "running" })], failure]
    ]) {
        const rec = well({ state, pairs, lastError: latest });
        const values = L.statusValues(rec, null, "", "", NOW, HOME);
        const panel = L.problemCallout(values.cloud, NOW);
        assert.equal(values.sync.hint, L.errorText(expected), label + ": Details");
        if (state === "authorization-required") assert.equal(panel.action.tui, "connect", label);
        else assert.equal(panel.text, L.errorText(expected), label + ": panel");
        if (state === "error") {
            const notice = L.notification(Object.assign({}, rec, { attention: { reasons: ["error"], key: "0123456789abcdef", notified: false } }));
            assert.equal(notice.message, L.errorText(expected), label + ": notice");
        }
    }

    // A review row's open ends as the core file route answers: opened, a
    // file that is gone, or anything else.
    for (const [reply, want] of [
        ["ok", "opened"],
        ["refused: file=\"/home/me/Drive/a.pdf\" reason=missing", "gone"],
        ["refused: tui=core/edit reason=busy-other", "failed"],
        ["refused: file=\"/home/me/Drive/a.pdf\" reason=unreadable", "failed"],
    ]) assert.equal(L.openFileEnd(reply), want, "open file end: " + reply);

    // Healthy content lists all pairs; other states keep their text.
    const body = rec => {
        const content = L.panelContent(L.cloudValue(rec, ""), NOW);
        return content.kind === "text" ? content.text : "";
    };
    for (const [label, rec, speaks, listsPairs] of [
        ["up to date", well(), false, true],
        ["out of date", well({ staleAfter: iso(NOW) }), true],
        ["never synced", well({ lastSuccess: null, staleAfter: null }), true],
        ["paused", well({ state: "paused", paused: true, pairs: [PAUSED_DOCS] }), true],
        ["a file that needs you while paused", well({ state: "paused", paused: true, pairs: [PAUSED_DOCS], conflicts: CONFLICTS.slice(0, 1) }), true],
        ["a note alone", well({ conflicts: CONFLICTS.slice(1, 2) }), false],
        ["a file that needs you", well({ conflicts: CONFLICTS.slice(0, 1) }), false],
        ["syncing", well({ state: "running", pairs: [Object.assign({}, DOCS, { state: "running" })] }), false],
        ["sync failed", STATE_OF("error", { kind: "source-missing" }), false],
        ["an hourly sync out of date", well({ units: "stale" }), false]
    ]) {
        assert.equal(L.panelContent(L.cloudValue(rec, ""), NOW).kind, listsPairs === true ? "pairs" : "text", "content: " + label);
        assert.equal(body(rec) !== "", speaks, "body: " + label + ": " + JSON.stringify(body(rec)));
    }
    for (const pairs of [[DOCS], [DOCS, Object.assign({}, INBOX, { state: "idle", lastError: null })]]) {
        const cloud = L.cloudValue(well({ pairs }), "");
        const content = L.panelContent(cloud, NOW);
        assert.equal(content.kind, "pairs");
        same(content.pairs.map(p => [p.id, p.label, p.local]), pairs.map(p => [p.id, p.label, p.local]), "every folder pair retains its name and local path in order");
    }
    assert.notEqual(body(well({ state: "paused", paused: true, pairs: [PAUSED_DOCS] })), body(well({ state: "paused", paused: true, pairs: [PAUSED_DOCS], conflicts: CONFLICTS.slice(0, 1) })), "a pause under another headline names itself");

    // The footer: shown only while a sync can run, Pause or Resume, and
    // Sync now with the reason it cannot start now.
    const footer = rec => {
        const f = L.footerView(rec === undefined ? undefined : L.cloudValue(rec, ""));
        return f.shown ? [f.pause.action, f.sync.action, f.sync.reason !== ""] : null;
    };
    const FOOTERS = [
        ["before the first value", undefined, null],
        ["first run", well({ state: "not-set-up", units: "absent", pairs: [] }), null],
        ["a folder pair whose units did not install", well({ state: "not-set-up", units: "absent" }), null],
        ["no folder pair", well({ state: "not-set-up", pairs: [] }), null],
        ["a pair list that cannot be read", invalid(), null],
        ["signed out", SIGNED_OUT, null],
        ["set up", well(), ["pause", "sync", false]],
        ["units out of date", well({ units: "stale" }), ["pause", "sync", false]],
        ["syncing", well({ state: "running", pairs: [Object.assign({}, DOCS, { state: "running" })] }), ["pause", "sync", true]],
        ["paused", well({ state: "paused", paused: true, pairs: [PAUSED_DOCS] }), ["resume", "sync", true]],
        ["every pair paused on its own", well({ state: "paused", pairs: [PAUSED_DOCS] }), null],
        ["keyring locked", STATE_OF("authorization-required", { kind: "credential-locked", account: "client-id" }), ["pause", "sync", false]]
    ];
    for (const [label, rec, want] of FOOTERS) same(footer(rec), want, "footer: " + label);
    assert.notEqual(L.footerView(L.cloudValue(well({ state: "paused", paused: true, pairs: [PAUSED_DOCS] }), "")).sync.reason,
        L.footerView(L.cloudValue(well({ state: "running", pairs: [Object.assign({}, DOCS, { state: "running" })] }), "")).sync.reason, "a pause and a running sync each give their own reason");

    // Each review row by its fields: its needs mark and local-action flag
    // as the record and its kind give them, its name and place, the file
    // its name opens, and its action: Show older copy only on a row that
    // needs the user and whose copy VGS kept here, and Dismiss, naming the
    // row's key, on every row that needs nothing.
    const KEPT = "/home/me/.local/state/vgshell/google-drive/pairs/docs/conflicts/20261010T110000Z-7/taxes";
    const UNKNOWN_REASON = Object.assign({}, DRIVE_CONFLICTS[0], { path: "reports/Held.pdf", reason: "failed to open source object: stand-in cause", needs: "you" });
    const ROWS = [
        // label, record row, needs, local action, the action's folder or
        // null, the file the row's name opens or null
        ["a change on both sides with the copy that was here kept", CONFLICTS[0], "you", true, KEPT, "/home/me/gdrive/taxes/2025.xlsx"],
        ["a change on both sides uploaded from here", Object.assign({}, CONFLICTS[0], { storedPath: undefined }), "you", true, null, "/home/me/gdrive/taxes/2025.xlsx"],
        ["a kept copy on a row that needs nothing", Object.assign({}, CONFLICTS[0], { needs: "nothing" }), "nothing", true, null, "/home/me/gdrive/taxes/2025.xlsx"],
        ["a Drive deletion put back", CONFLICTS[1], "nothing", true, null, "/home/me/gdrive/old.txt"],
        ["a Drive rename", CONFLICTS[2], "nothing", true, null, "/home/me/outbox/a.txt"],
        ["a local deletion put back", CONFLICTS[3], "nothing", true, null, "/home/me/gdrive/taxes/receipts.pdf"],
        ["a dangling shortcut never copied", DRIVE_CONFLICTS[0], "nothing", false, null, null],
        ["a dangling shortcut with an earlier copy here", DRIVE_CONFLICTS[1], "nothing", false, null, "/home/me/gdrive/reports/Second gone.pdf"],
        ["a file not copied for another reason", UNKNOWN_REASON, "you", false, null, null],
        ["identical copies, the user's", doubled("a.pdf", true, true), "nothing", false, null, "/home/me/gdrive/legal/a.pdf"],
        ["different copies, the user's", doubled("b.pdf", false, true), "you", false, null, "/home/me/gdrive/legal/b.pdf"],
        ["identical copies shared by an owner", doubled("c.pdf", true, false, OWNER), "nothing", false, null, "/home/me/gdrive/legal/c.pdf"],
        ["different copies shared by an owner", doubled("d.pdf", false, false, OWNER), "nothing", false, null, "/home/me/gdrive/legal/d.pdf"],
        ["identical copies, no owner named", doubled("e.pdf", true, false), "nothing", false, null, "/home/me/gdrive/legal/e.pdf"],
        ["different copies, no owner named", doubled("f.pdf", false, false), "nothing", false, null, "/home/me/gdrive/legal/f.pdf"]
    ];
    const rowOf = c => {
        const judgedRow = L.parseStatus(JSON.stringify(well({ conflicts: [c] })));
        assert.equal(judgedRow.ok, true, c.path + ": " + judgedRow.error);
        const published = L.cloudValue(judgedRow.record, "").conflicts[0];
        return [published, L.conflictRow(published)];
    };
    const details = {}, needsMarks = new Set(), noteMarks = new Set();
    for (const [label, c, needs, local, folder, opens] of ROWS) {
        const [published, row] = rowOf(c);
        same([published.needs, published.localAction], [needs, local], label + ": the published row");
        const action = needs === "nothing" ? { kind: "dismiss", key: keyOf(c) } : folder === null ? null : { kind: "folder", folder: folder };
        same([row.needs, row.action === null ? null : Object.assign({ kind: row.action.kind }, row.action.kind === "folder" ? { folder: row.action.folder } : { key: row.action.key })],
            [needs, action], label + ": the popover row");
        // The name opens the file while it is on this computer, and is
        // plain text while it is not.
        assert.equal(row.file, opens, label + ": the file the name opens");
        (needs === "you" ? needsMarks : noteMarks).add(row.icon);
        // Only the line that states how long VGS keeps a copy has the info
        // that says why.
        assert.equal(row.info !== "", c.kind === "both-changed" && c.storedPath !== undefined, label + ": the limit's info");
        const at = c.path.lastIndexOf("/");
        assert.equal(row.name, c.path.slice(at + 1), label + ": the row names its file");
        assert.ok(row.place.startsWith(c.pairLabel) && (at <= 0 || c.path.slice(0, at).split("/").every(part => row.place.includes(part))), label + ": the row names its pair and folders: " + row.place);
        assert.ok(typeof row.detail === "string" && row.detail !== "", label + ": the row has its line");
        details[label] = row.detail;
    }
    assert.equal(needsMarks.size, 1, "every row that needs the user takes one mark");
    assert.ok(![...noteMarks].some(m => needsMarks.has(m)), "no note takes the mark of a row that needs the user");
    // Each case of a kind takes its own line: who can act on a doubled
    // name, a kept copy or an upload, a dangling shortcut or another cause.
    const cases = ["identical copies, the user's", "identical copies shared by an owner", "identical copies, no owner named",
        "different copies, the user's", "different copies shared by an owner", "different copies, no owner named"];
    assert.equal(new Set(cases.map(c => details[c])).size, cases.length, "each doubled-name case has its own line");
    assert.notEqual(details["a change on both sides with the copy that was here kept"], details["a change on both sides uploaded from here"]);
    assert.notEqual(details["a dangling shortcut never copied"], details["a file not copied for another reason"]);
    assert.ok(details["identical copies shared by an owner"].includes(OWNER) && details["different copies shared by an owner"].includes(OWNER), "a shared doubled name names its owner");
    for (const c of cases.filter(c => !c.includes("shared"))) assert.ok(!details[c].includes("@"), c + ": names no one");
    assert.ok(details["a Drive rename"].includes(RENAMED_TO), "a rename names its new name");
    // The needs-you count the record publishes reaches the popover's data.
    const drivenRecord = L.parseStatus(JSON.stringify(well({ conflicts: CONFLICTS.concat(DRIVE_CONFLICTS) })));
    assert.equal(drivenRecord.ok, true, drivenRecord.error);
    assert.equal(L.cloudValue(drivenRecord.record, "").needsYou, 2, "one change on both sides and one doubled name of the user's");
    // A file not copied reads by rclone's reason, never in rclone's words.
    const driveSide = L.parseStatus(JSON.stringify(well({ conflicts: DRIVE_CONFLICTS })));
    assert.equal(driveSide.ok, true, driveSide.error);
    const driveCloud = L.cloudValue(driveSide.record, "");
    same(L.headline(driveCloud, NOW).text, "1 file needs you");
    const unknown = L.cloudValue(well({ conflicts: [UNKNOWN_REASON] }), "");
    for (const value of [driveCloud, unknown]) assert.ok(!JSON.stringify(value).includes("failed to open source object"), "rclone's text is published");
    // Rows that need the user come first, in the list and in Needs you,
    // and the cap cuts notes before them.
    same(driveCloud.conflicts.map(c => c.needs), ["you", "nothing", "nothing"], "the user's doubled name comes first");
    const INBOX_NOTE = Object.assign({}, CONFLICTS[2], { path: "note.txt" });
    const mixed = L.cloudValue(well({ conflicts: [INBOX_NOTE, CONFLICTS[1], DRIVE_CONFLICTS[0], CONFLICTS[0], CONFLICTS[3], DRIVE_CONFLICTS[2]] }), "");
    same(mixed.conflicts.map(c => c.path), [CONFLICTS[0].path, DRIVE_CONFLICTS[2].path, INBOX_NOTE.path, CONFLICTS[1].path, DRIVE_CONFLICTS[0].path, CONFLICTS[3].path], "needs-you first, each part in the record's order");
    const mixedView = L.reviewView(mixed);
    same([mixedView.needs.map(r => r.name), mixedView.notes.map(r => r.name)], [["2025.xlsx", "Twice listed.txt"], ["note.txt", "old.txt", "Plan – first draft.pdf", "receipts.pdf"]], "Needs you holds the rows that need the user, the notes the rest");
    assert.ok(mixedView.notesLine.startsWith("4 "), "the fold line counts the notes: " + mixedView.notesLine);
    same([mixedView.moreNeeds, mixedView.moreNotes], ["", ""], "a whole list counts no rest");
    // One file that needs the user and eight notes: Needs you lists it,
    // the eight fold into one line, and the bar counts one.
    const eight = Array.from({ length: 8 }, (_, i) => Object.assign({}, CONFLICTS[1], { path: "kept/n" + i + ".txt" }));
    const oneAndEight = L.cloudValue(well({ conflicts: eight.concat([CONFLICTS[0]]) }), "");
    const oneAndEightView = L.reviewView(oneAndEight);
    same([oneAndEightView.needs.length, oneAndEightView.notes.length, L.widgetView(oneAndEight, NOW).badge], [1, 8, "1"]);
    assert.ok(oneAndEightView.notesLine.startsWith("8 "), "the fold line counts eight notes: " + oneAndEightView.notesLine);
    same(L.reviewView(L.cloudValue(well({ conflicts: CONFLICTS.slice(0, 1) }), "")).notesLine, "", "no note, no fold line");
    // Dismissal (VGS-1936): a dismissed row that needs nothing leaves the
    // list and the fold line's count while the record names its key, so a
    // sync that writes the same record again keeps it out; a change to the
    // row makes a new key, which shows it again, before and after the
    // runner drops the old key. A row that needs the user shows whatever
    // the list names, and the fold line goes with the last row.
    const NEED = keyed(CONFLICTS[0]), GONE = keyed(CONFLICTS[1]), STAYS = keyed(CONFLICTS[3]);
    const CHANGED = keyed(Object.assign({}, CONFLICTS[1], { since: iso(NOW) }));
    const LATER = { lastSuccess: iso(NOW), staleAfter: iso(NOW + 2 * HOUR), writtenAt: iso(NOW + 1) };
    const DISMISSALS = [
        // label, record fields, published paths, rows the fold line counts
        ["a dismissed row leaves the list", { conflicts: [NEED, GONE, STAYS], dismissed: [GONE.key] }, [NEED.path, STAYS.path], 1],
        ["a sync with the same record keeps it out", Object.assign({ conflicts: [NEED, GONE, STAYS], dismissed: [GONE.key] }, LATER), [NEED.path, STAYS.path], 1],
        ["a changed record shows it again", Object.assign({ conflicts: [NEED, CHANGED, STAYS], dismissed: [GONE.key] }, LATER), [NEED.path, CHANGED.path, STAYS.path], 2],
        ["the old key dropped, it still shows", Object.assign({ conflicts: [NEED, CHANGED, STAYS], dismissed: [] }, LATER), [NEED.path, CHANGED.path, STAYS.path], 2],
        ["a row that needs the user is never dismissed", { conflicts: [NEED, GONE], dismissed: [NEED.key] }, [NEED.path, GONE.path], 1],
        ["every row dismissed, no fold line", { conflicts: [GONE, STAYS], dismissed: [GONE.key, STAYS.key] }, [], 0]
    ];
    for (const [label, over, paths, folded] of DISMISSALS) {
        const judgedDismissal = L.parseStatus(JSON.stringify(well(over)));
        assert.equal(judgedDismissal.ok, true, label + ": " + judgedDismissal.error);
        const dismissalCloud = L.cloudValue(judgedDismissal.record, "");
        const dismissalView = L.reviewView(dismissalCloud);
        same(dismissalCloud.conflicts.map(c => c.path), paths, label + ": the published list");
        same([dismissalView.notes.length, dismissalView.notesLine === "" ? 0 : Number(dismissalView.notesLine.split(" ")[0])], [folded, folded], label + ": the fold line");
        same([dismissalCloud.needsYou, L.widgetView(dismissalCloud, NOW).badge], [over.conflicts.includes(NEED) ? 1 : 0, over.conflicts.includes(NEED) ? "1" : ""], label + ": the count of files that need the user");
    }
    const notes = Array.from({ length: L.CONFLICTS_MAX + 5 }, (_, i) => Object.assign({}, CONFLICTS[1], { path: "n" + i + ".txt" }));
    const overCap = L.cloudValue(well({ conflicts: notes.concat([CONFLICTS[0]]) }), "");
    assert.equal(overCap.conflicts.length, L.CONFLICTS_MAX);
    same([overCap.conflicts[0].path, overCap.conflicts[0].needs], [CONFLICTS[0].path, "you"], "the cap keeps the row that needs the user");
    const overCapView = L.reviewView(overCap);
    assert.ok(overCapView.notesLine.startsWith((L.CONFLICTS_MAX + 5) + " "), "the fold line counts every note the record holds: " + overCapView.notesLine);
    assert.ok(overCapView.moreNotes.startsWith((L.CONFLICTS_MAX + 5 - (L.CONFLICTS_MAX - 1)) + " "), "the notes the list leaves out are counted: " + overCapView.moreNotes);
    same(overCapView.moreNeeds, "");
    const manyNeeds = L.cloudValue(well({ conflicts: Array.from({ length: L.CONFLICTS_MAX + 2 }, (_, i) => Object.assign({}, CONFLICTS[0], { path: "y" + i + ".txt" })) }), "");
    assert.ok(L.reviewView(manyNeeds).moreNeeds.startsWith("2 "), "the files that need the user the list leaves out are counted");
    // A row carries its path, so long paths fill the ceiling first.
    const heavy = record({ conflicts: Array.from({ length: 500 }, (_, i) => Object.assign({}, CONFLICTS[1], { path: "x".repeat(3000) + "/f" + i + ".txt", localPath: "/home/me/gdrive/" + "x".repeat(3000) + "/f" + i + ".txt" })).concat([CONFLICTS[0]]) });
    const heavyCloud = L.cloudValue(heavy, "");
    assert.ok(heavyCloud.conflicts.length < L.CONFLICTS_MAX, "the byte ceiling cuts the list");
    assert.equal(heavyCloud.conflicts[0].needs, "you", "the byte ceiling keeps the row that needs the user");
    // The notification: one per reason in order of need.
    assert.equal(L.notification(good.record), null, "a refused sign-in has no second notice");
    // The conflicts reason counts the rows that need the user: four rows,
    // one of which needs the user, notify as that one row alone does, and
    // two that need the user do not.
    const asked = conflicts => L.notification(record({ conflicts, attention: { reasons: ["conflicts"], key: "k", notified: false } }));
    assert.equal(asked(CONFLICTS).tone, "warning");
    same(asked(CONFLICTS), asked(CONFLICTS.slice(0, 1)), "the notes raise no count");
    assert.notEqual(asked(CONFLICTS).message, asked([CONFLICTS[0], DRIVE_CONFLICTS[2]]).message, "the count is the rows that need the user");
    same(L.notification(record({ lastError: { kind: "offline" }, attention: { reasons: ["error"], key: "k", notified: false } })).tone, "danger");
    const stale = L.notification(record({ attention: { reasons: ["units-stale"], key: "k", notified: false } }));
    assert.equal(stale.tone, "warning");
    assert.ok(stale.message.includes("](page:vgs.google-drive/Settings/schedule)"), "out-of-date units link the hourly sync's row, which holds Set up again");
    assert.equal(L.notification(record({ attention: null })), null);
    assert.equal(L.notification(record({ lastError: Object.assign({ pair: "docs" }, signedOut) })), null, "a missing token has no second notice");
    // Each sentence that asks for a key or a sign-in links the sign-in step,
    // whose group holds the keys, the Details sync value's included.
    for (const error of [signedOut, { kind: "credential-absent", account: "client-id" }, { kind: "authorization-refused" }])
        assert.ok(L.errorText(error).includes(SIGN_IN_LINK), JSON.stringify(error) + ": links the sign-in step");
    assert.notEqual(L.errorText(signedOut), L.errorText({ kind: "credential-absent", account: "client-id" }), "a missing sign-in is no missing key");

    // RunnerClient sends the operation and first refusal. The service must
    // explain the next step without publishing the log line, key or path.
    for (const [operation, line, cause, step] of [
        ["start", "start exit=1 google-drive: refused: units=absent", /hourly sync/i, /Set up again/],
        ["start", "start exit=1 google-drive: refused: systemctl=failed args=start,--no-block,vgs-google-drive.service exit=1", /start/i, /Set up again/],
        ["pause", "pause exit=1 google-drive: refused: state-lock=timeout", /wait/i, /Pause/],
        ["resume", "resume exit=1 google-drive: refused: control=not-json", /damaged/i, /check/i],
        ["dismiss", "dismiss exit=1 google-drive: refused: dismiss=unknown key=0123456789abcdef", /no longer/i, /reopen/i],
        ["dismiss", "dismiss exit=1 google-drive: refused: dismiss=needs-you key=0123456789abcdef", /needs/i, /review/i],
        ["dismiss-all", "dismiss-all exit=1", /may already/i, /check/i],
        ["service-mode", "service-mode exit=1 google-drive: refused: control=unreadable-EACCES", /read/i, /check/i],
        ["mode-migration", "refused: user-config=changed path=/home/me/config", /changed/i, /wait/i],
        ["mode-migration", "refused: user-config=unwritable path=/home/me/config", /save/i, /try again/i],
        ["mode-migration", "refused: user-config=unreadable path=/home/me/config", /read/i, /try again/i],
        ["mode-migration", "refused: user-config=unavailable path=/home/me/config", /unavailable/i, /check/i],
        ["initialize", "refused: tui=initialize reason=busy-other", /another/i, /close/i],
        ["probe", "probe start=failed", /start/i, /reopen/i],
        ["status", "status record refused: status=not-json", /damaged/i, /reopen/i],
        ["status", "status record unreadable: Permission denied", /read/i, /check/i]
    ]) {
        const message = L.problemText(operation, line);
        assert.match(message, cause, line);
        assert.match(message, step, line);
        assert.doesNotMatch(message, /refused:|exit=|[a-f0-9]{16}|\/home\/me|EACCES|status=|user-config=/, line);
        assert.ok(message.length <= Core.STATUS_HINT_MAX, line);
    }
    assert.equal(L.problemText("", ""), "");
    for (const [operation, reply, cause, step] of [
        ["sync", "unknown: sync", /service/i, /reopen/i],
        ["dismiss", "error: private detail", /may already/i, /check/i],
        ["dismiss-all", "unknown: dismiss-all", /service/i, /reopen/i],
        ["settings", "refused: manager=none", /disabled/i, /enable/i],
        ["settings", "refused: page-open=unsaved", /could not be saved/i, /check your edits/i],
        ["settings", "refused: page-open=cancelled", /cancelled/i, /finish editing, then try again/i],
        ["settings", "unknown: vgs.google-drive", /no longer available/i, /check that Google Drive is enabled and try again/i],
        ["window", "unknown: vgs.google-drive", /cause is unknown/i, /try the action again/i],
        ["window", "refused: tui=initialize reason=busy-other", /another/i, /close/i],
        ["file", "refused: tui=core/edit reason=busy-other", /another/i, /close/i],
        ["file", "refused: file=\"/home/me/a.txt\" reason=unreadable", /read/i, /check/i],
        ["folder", "refused: file=\"/home/me/old\" reason=not-a-folder", /folder/i, /check/i],
        ["folder", "refused: file=\"/home/me/old\" reason=unreadable", /read/i, /check/i]
    ]) {
        const message = L.panelProblem(operation, reply);
        assert.match(message, cause, reply);
        assert.match(message, step, reply);
        assert.doesNotMatch(message, /private detail|\/home\/me|refused:|reason=/, reply);
    }

    // A held answer reads by its reason, in the line RunnerClient hands the
    // service: the operation, the exit and the runner's refusal
    // (bin/google-drive holdRename). The Settings sync value says why it
    // waits with or without a record, and holds no failure.
    const heldLines = [
        ["running previous sync", "status exit=75 google-drive: refused: migration=held reason=old-service-activating", "old-sync", "info"],
        ["sync started during the disable", "probe exit=75 google-drive: refused: migration=held reason=old-service-active restore=systemctl=failed args=enable,--now,vgs-cloud-sync.timer exit=1", "old-sync", "info"],
        ["unknown is-active word", "status exit=75 google-drive: refused: migration=held reason=old-service-unknown", "old-sync-unknown", "warning"],
        ["systemctl missing", "status exit=75 google-drive: refused: migration=held systemctl=missing", "systemd-missing", "warning"],
        ["failed disable", "start exit=75 google-drive: refused: migration=held systemctl=failed args=disable,--now,vgs-cloud-sync.timer exit=1", "old-timer", "warning"],
        ["unnamed hold", "status exit=75 google-drive: refused: migration=held", "other", "warning"]
    ];
    for (const [label, line, reason, tone] of heldLines) {
        assert.equal(L.heldReason(line), reason, label);
        for (const rec of [null, good.record]) {
            const sync = L.statusValues(rec, null, "", reason, NOW).sync;
            same([sync.tone, typeof sync.hint, sync.action], [tone, "string", undefined], label + (rec === null ? ": no record" : ": with a record"));
        }
    }
    assert.throws(() => L.statusValues(null, null, "", "busy", NOW), /held reason "busy"/);

    // The next moment idle data turns old.
    assert.equal(L.nextStale(record(), NOW), NOW + HOUR);
    assert.equal(L.nextStale(record({ staleAfter: null, pairs: [] }), NOW), null);
}

verify(load(file, modules));

const controls = [
    ["a deletion review belongs to its pair", "plan.pair !== id", "false"],
    ["a deletion review requires its final newline", 'JSON.stringify(plan) + "\\n" !== output', "false"],
    ["a deletion review cannot exceed the status limit", "if (answer.sides && Commons.SettingValues.utf8Bytes(JSON.stringify(values)) > 65536)", "if (false)"],
    ["a deletion review cannot run while paused", 'record.paused || !record.twoWaySync || record.copyModeMigration', '!record.twoWaySync || record.copyModeMigration'],
    ["a deletion preview requires every sample", "side.files.length !== Math.min(4, side.count)", "false"],
    ["an empty summary never offers approval", "|| plan.sides.length === 0", ""],
    ["a preview uses the runner's losing side", 'side.side !== "local" && side.side !== "drive"', 'false'],
    ["a preview preserves its folder totals", 'if (remaining < omitted || (omitted === 0 && remaining !== 0))', 'if (false)'],
    ["a preview counts omitted files", 'if (files > 0) lines.push(files +', 'if (false) lines.push(files +'],
    ["a preview bounds the displayed names", 'Array.from(name).length <= 96', 'true'],
    ["a deletion stop warns about earlier work even with a false flag", ' Earlier work may have changed files.', ''],
    ["a warning count takes the normal fill", 'return tone === "warning" || tone === "danger" ? tone : "normal";', 'return tone === "danger" ? tone : "normal";'],
    ["a danger count takes the normal fill", 'return tone === "warning" || tone === "danger" ? tone : "normal";', 'return tone === "warning" ? tone : "normal";'],
    ["the first pair waits for a sign-in", 'if (presence !== null && presence.token.presence !== "present")\n        return', 'if (false)\n        return'],
    ["first pair cannot finish empty", 'if (cloud.pairs.length > 0) return { tone: "ok", text: "A folder pair is ready" };', 'return { tone: "ok", text: "A folder pair is ready" };'],
    ["the sign-in step offers Sign in while none is stored", 'text: "Not signed in", action: "signIn" };', 'text: "Not signed in" };'],
    ["the sign-in step waits for both keys", 'if (states[0] !== "present" || states[1] !== "present")\n        return { tone: "info", text: "Keys needed"', 'if (false)\n        return { tone: "info", text: "Keys needed"'],
    ["a sign-in that waits for the keys says the user cannot act there", 'text: "Keys needed", available: false,', 'text: "Keys needed",'],
    ["the keys step needs both keys", 'if (states[0] === "present" && states[1] === "present") return { tone: "ok"', 'if (states[0] === "present") return { tone: "ok"'],
    ["the account is the token's address", 'text: user !== undefined && user.length <= ROW_TEXT_MAX ? user : "Signed in"', 'text: "Signed in"'],
    ["an address past the value's ceiling is left out", 'user !== undefined && user.length <= ROW_TEXT_MAX ? user', 'user !== undefined ? user'],

    ["the missing-key text links its step", "then [sign in on the Google Drive page](page:vgs.google-drive/Settings/connection).", "then sign in on the Google Drive page."],
    ["the judge refuses an unknown state", "if (STATES.indexOf(doc.state) === -1) return", "if (false) return"],
    ["the judge needs attention.notified", "\n        && typeof doc.attention.notified === \"boolean\")", ")"],
    ["a stored recovery path is absolute", 'if (hasOwn(c, "storedPath") && !absolutePath(c.storedPath)) return false;', ""],
    ["an address holds one @", " && value.split(\"@\").length === 2", ""],
    ["only a token's row carries a user", '(c.account !== "token" || !isAddress(c.user))', "!isAddress(c.user)"],
    ["idle data reads by its age", "return now < staleAfter ? CURRENT : OUT_OF_DATE;", "return CURRENT;"],
    ["a pair whose units are absent reads not set up", "return cloud.pairs.length > 0 ? withCause(", "return false ? withCause("],
    ["a connection needed or a failure wins over files to review", "if (danger !== undefined) return", "if (false) return"],
    ["another pair's failure wins over a running sync", "return cloud.state === state || cloud.pairs.some(function (p) { return p.state === state; });", "return cloud.state === state;"],
    ["a missing token reads as a connection", "if (error.kind === \"credential-absent\" && error.account === \"token\")", "if (false)"],
    ["the published error keeps its account", '["account", "detail", "operation", "mayHaveChanged", "reason"]', '["detail", "operation", "mayHaveChanged", "reason"]'],
    ["the published pair-list error keeps its detail", '["account", "detail", "operation", "mayHaveChanged", "reason"]', '["account", "operation", "mayHaveChanged", "reason"]'],
    ["an unreadable pair list offers its repair", "hint: pairListResetHint(cloud.lastError), action: true };", "hint: pairListResetHint(cloud.lastError) };"],
    ["an unreadable pair list shows its repair", 'if (pairListValid(cloud)) return { tone: "ok", text: "Readable" };', 'return { tone: "ok", text: "Readable" };'],
    ["an unreadable pair list says so on Settings", "if (!pairListValid(cloud)) return [UNREADABLE_ROW];", ""],
    ["an unreadable pair list keeps the bar", "(cloud.pairs.length === 0 && pairListValid(cloud))", "cloud.pairs.length === 0"],
    ["files that need the user win over the state", "if (cloud.needsYou > 0) return {", "if (false) return {"],
    ["a note never raises the headline", "if (cloud.needsYou > 0) return {", "if (cloud.conflictCount > 0) return {"],
    ["the bar reads the headline", "var head = headline(cloud, now);\n    var tone", "var head = stateView(cloud.state, cloud.staleAfter, now);\n    var tone"],
    ["the tooltip reads the headline", "var head = headline(cloud, now);\n    var lines = pairLines(cloud.pairs, now);", "var head = stateView(cloud.state, cloud.staleAfter, now);\n    var lines = pairLines(cloud.pairs, now);"],
    ["the popover header reads the headline", "var head = headline(cloud, now);\n    var stopped", "var head = withCause(stateView(cloud.state, cloud.staleAfter, now), cloud.state);\n    var stopped"],
    ["the header says when the sync stopped", "if (!stopped && cloud.pairs.length > 0) meta +=", "if (cloud.pairs.length > 0) meta +="],
    ["a refused sign-in offers Sign in again", "    return CALLOUTS[\"sign-in-refused\"];\n}", "    return null;\n}"],
    ["a missing token is no missing key", "CALLOUTS[error.account === \"token\" ? \"signed-out\" : \"keys-missing\"]", "CALLOUTS[\"keys-missing\"]"],
    ["a locked keyring offers no sign-in", "if (error !== null && error.kind === \"credential-locked\") return CALLOUTS[\"keyring-locked\"];", ""],
    ["a callout reads the pair in the headline's state", "return newest === null ? record.lastError : newest;", "return record.lastError;"],
    ["the newest matching error wins", 'if (newest === null || String(error.at).localeCompare(String(newest.at)) > 0) newest = error;', 'if (newest === null) newest = error;'],
    ["an offline sync says so", 'if (cloud.state === "offline") return { tone: "warning", text: errorText(cloud.lastError, true), action: null };', ""],
    ["a vanished dismissal has its own remedy", 'if (operation === "dismiss" && reason === "dismiss=unknown")', "if (false)"],
    ["a read error on the keyring is distinct from a timeout", '"secret-tool-failed": "The keyring returned an error. VGS could not read the Google Drive keys. Check that your keyring opens, then try again."', '"secret-tool-failed": "VGS could not read the Google Drive keys in time. Wait for the keyring to respond, then try again."'],
    ["a failed sync names its fix", "action: hasOwn(FAILED_ACTIONS, kind) ? FAILED_ACTIONS[kind] : null };", "action: null };"],
    ["out-of-date units offer their fix", "if (cloud.units === \"stale\") return CALLOUTS.stale;", ""],
    ["no pairs offer no setup", 'if (head.cause === "no-pairs" && values !== undefined) return firstPairCallout(values);', ""],
    ["absent units offer their fix", "if (head.cause === \"not-set-up\") return CALLOUTS[\"not-set-up\"];", ""],
    ["an unreadable pair list offers its repair in the popover", "action: { label: \"Start the list again\", tui: \"reset-pairs\" } };", "action: null };"],
    ["the popover says a pause", 'if (cloud.paused) return { kind: "text", text: (head.cause', 'if (false) return { kind: "text", text: (head.cause'],
    ["a gone file reads as a failure to open", 'return /^refused: file=.* reason=missing$/.test(reply) ? "gone" : "failed";', 'return "failed";'],
    ["an unsaved edit needs a save step", 'if (reply === "refused: page-open=unsaved")', 'if (false)'],
    ["a cancelled open needs an editing step", 'if (reply === "refused: page-open=cancelled")', 'if (false)'],
    ["an unavailable page names the plugin", 'if (reply.indexOf("unknown: ") === 0)', 'if (false)'],
    ["an unknown window refusal says how to retry", 'Try the action again.', ''],
    ["a note keeps its review instead of the pair list", "if (cloud.conflictCount > 0 || problemCallout(", "if (problemCallout("],
    ["the fold line counts the record's notes", "var noteCount = cloud.conflictCount - cloud.needsYou;", "var noteCount = notes.length;"],
    ["the notes the list leaves out are counted", "notesRest = noteCount - notes.length;", "notesRest = 0;"],
    ["Needs you holds only the rows that need the user", "var needs = rows.filter(function (r) { return r.needs === \"you\"; });", "var needs = rows;"],
    ["a row's name opens its file here", "var file = conflict.localPath !== undefined && conflict.kind !== \"shortcut-copy\" ? conflict.localPath : null;", "var file = null;"],
    ["a row with no file here opens none", "conflict.kind !== \"shortcut-copy\" ? conflict.localPath : null", "conflict.kind !== \"shortcut-copy\" ? conflict.localPath : conflict.path"],
    ["the file here is published", "if (c.localPath !== undefined) out.localPath = c.localPath;", ""],
    ["Show older copy only on a row that needs the user", "var action = !needs ? { kind: \"dismiss\"", "var action = !needs && conflict.copyFolder === undefined ? { kind: \"dismiss\""],
    ["a row names its pair and folders", "return [conflict.pairLabel].concat(at <= 0 ? [] : conflict.path.slice(0, at).split(\"/\")).join(PLACE_MARK);", "return conflict.pairLabel;"],
    ["the Settings sync value reads the headline", "var head = headline(cloud, now);\n    var value = {", "var head = stateView(cloud.state, cloud.staleAfter, now);\n    var value = {"],
    ["Set up again for units absent beside a pair", "return units === \"stale\" || (units === \"absent\" && hasPairs);", "return units === \"stale\";"],
    ["no Set up again for units absent with no pair", "return units === \"stale\" || (units === \"absent\" && hasPairs);", "return units !== \"installed\";"],
    ["Sign in again for a refused sign-in", "if (signInRefused(record)) return { tone: \"danger\", text: \"Google did not accept", "if (false) return { tone: \"danger\", text: \"Google did not accept"],
    ["a locked keyring comes first", "if (states.indexOf(\"locked\") !== -1) return", "if (false) return"],
    ["a row's chip counts the files that need the user", "if (pair.needsYou > 0) return", "if (pair.review > 0) return"],
    ["a pair counts the files that need the user", "needsYou: own.filter(function (c) { return c.needs === \"you\"; }).length", "needsYou: own.length"],
    ["a row's label is cut to its ceiling", "label: cut(p.label, ROW_LABEL_MAX)", "label: p.label"],
    ["a row's folders are cut to their ceiling", "secondary: cut(pairFolders(p, home), ROW_TEXT_MAX)", "secondary: pairFolders(p, home)"],
    ["a folder under the home folder reads from ~", "pair.local.indexOf(home + \"/\") === 0", "pair.local.indexOf(home) === 0"],
    ["no home folder writes the whole path", "var local = home !== \"\" && (", "var local = ("],
    ["a line that states a limit has its info", "info: hasOwn(CONFLICT_INFO, variant) ? CONFLICT_INFO[variant] : \"\"", "info: \"\""],
    ["the review list stays under its ceiling", "while (value.conflicts.length > 0 && JSON.stringify(value).length > CLOUD_BYTES_MAX) value.conflicts.pop();", ""],
    ["a cleared key is written as null", "if (!hasOwn(next, k) && previous[k] !== null) keys.push(k);", ""],
    ["the tooltip names pairs, not files", "var lines = pairLines(cloud.pairs, now);\n    if (cloud.needsYou > 0 && head.cause", "var lines = pairLines(cloud.pairs, now).concat(cloud.conflicts.map(function (c) { return c.path; }));\n    if (cloud.needsYou > 0 && head.cause"],
    ["Sync now waits for a key or a connection", "return pair.state !== \"authorization-required\" ||", "return true ||"],
    ["Sync now retries a locked keyring", " || (pair.lastError !== null && pair.lastError.kind === \"credential-locked\");", ";"],
    ["Sync now waits for a running sync", "cloud.state === \"running\" ? SYNC_REASONS.running", "false ? SYNC_REASONS.running"],
    ["Sync now waits for a pause", "reason: cloud.paused ? SYNC_REASONS.paused", "reason: false ? SYNC_REASONS.paused"],
    ["the footer offers Resume while paused", "pause: cloud.paused ? { text: \"Resume\"", "pause: false ? { text: \"Resume\""],
    ["a paused sync keeps its footer", "(cloud.paused || cloud.pairs.some(pairCanSync))", "(cloud.pairs.some(pairCanSync))"],
    ["the footer hides while the hourly units are absent", " && cloud.units !== \"absent\"", ""],
    ["Sync now waits for a paused pair", "if (pair.state === \"paused\") return false;", ""],
    ["a file not copied carries its reason", " && (c.kind !== \"unreadable-on-drive\" || isText(c.reason))", ""],
    ["a file not copied with no copy here needs no local path", "(c.kind === \"unreadable-on-drive\" && !hasOwn(c, \"localPath\")) || ", ""],
    ["only a file not copied may lack its local path", "c.kind === \"unreadable-on-drive\" && !hasOwn(c, \"localPath\")", "!hasOwn(c, \"localPath\")"],
    ["a known reason reads in its own words", "return row === undefined ? REASON_DEFAULT : row.text;", "return REASON_DEFAULT;"],
    ["an unknown reason reads in the default words", "return row === undefined ? REASON_DEFAULT : row.text;", "return row === undefined ? reason : row.text;"],
    ["a pair with files that need the user does not read up to date", "if (pair.state === \"idle\" && pair.needsYou > 0) return {", "if (false) return {"],
    ["a paused pair reads its pause", "if (pair.state === \"idle\" && pair.needsYou > 0) return {", "if (pair.needsYou > 0) return {"],
    ["a pair counts its own files", "return c.pair === p.id;", "return true;"],
    ["the pair lines read the pair's view", "return referenceLiteral(p.label) + \": \" + pairView(p, now).text;", "return referenceLiteral(p.label) + \": \" + stateView(p.state, p.staleAfter, now).text;"],
    ["a recovered copy names its actual folder", "if (conflict.storedPath !== undefined) return dirname(conflict.storedPath);", ""],
    ["a row needs its needs mark", "\n        && NEEDS.indexOf(c.needs) !== -1", ""],
    ["only a doubled name carries mine", "(duplicate ? typeof c.mine === \"boolean\" : !hasOwn(c, \"mine\"))", "true"],
    ["an owner is a not-mine doubled name's address", "(!hasOwn(c, \"owner\") || (duplicate && c.mine === false && isAddress(c.owner)))", "true"],
    ["the earlier doubled-name kind is refused", "\"duplicate-different\"];\nvar DUPLICATE_KINDS", "\"duplicate-different\", \"duplicate-on-drive\"];\nvar DUPLICATE_KINDS"],
    ["a note has its own judge", "if (NOTE_KINDS.indexOf(c.kind) !== -1) return noteOk(c);", "if (NOTE_KINDS.indexOf(c.kind) !== -1) return true;"],
    ["several owners are not one", "var owner = note.owners.length === 1 ? note.owners[0] : \"\";", "var owner = note.owners.length > 0 ? note.owners[0] : \"\";"],
    ["a note's notice finds its row", "return c.key === record.attention.key;", "return false;"],
    ["the needs-you count is judged", "if (doc.needsYou !== doc.conflicts.filter(function (c) { return c.needs === \"you\"; }).length) return", "if (false) return"],
    ["the popover's data carries the needs-you count", "needsYou: record.needsYou,", ""],
    ["rows that need the user come first", "needsFirst(shown).slice(0, CONFLICTS_MAX)", "shown.slice(0, CONFLICTS_MAX)"],
    ["the cap cuts after the sort", "needsFirst(shown).slice(0, CONFLICTS_MAX)", "needsFirst(shown.slice(0, CONFLICTS_MAX))"],
    ["a dismissed row leaves the list", "return c.needs === \"you\" || record.dismissed.indexOf(c.key) === -1;", "return true;"],
    ["a row that needs the user is never dismissed", "return c.needs === \"you\" || record.dismissed.indexOf(c.key) === -1;", "return record.dismissed.indexOf(c.key) === -1;"],
    ["the fold line counts the rows not dismissed", "conflictCount: shown.length,", "conflictCount: record.conflicts.length,"],
    ["a row carries its key", "        out.key = c.key;\n", ""],
    ["a row needs its key", "NEEDS.indexOf(c.needs) !== -1 && keyOk(c.key)", "NEEDS.indexOf(c.needs) !== -1"],
    ["the dismissed list is judged", "if (!Array.isArray(doc.dismissed) ||", "if (false &&"],
    ["a row that needs nothing offers Dismiss", "var action = !needs ? { kind: \"dismiss\"", "var action = false ? { kind: \"dismiss\""],
    ["a row carries the record's needs", "needs: c.needs, localAction:", "needs: \"you\", localAction:"],
    ["a fix in Google Drive has no local action", "return LOCAL_ACTION_KINDS.indexOf(conflict.kind) !== -1 && conflict.localPath !== undefined;", "return conflict.localPath !== undefined;"],
    ["the local-action flag is published", "localAction: hasLocalAction(c) };", "localAction: true };"],
    ["the popover row carries the needs mark", "needs: conflict.needs, action: action,", "needs: \"you\", action: action,"],
    ["a doubled name the user owns says what they do", "if (DUPLICATE_KINDS.indexOf(conflict.kind) === -1 || conflict.mine) return conflict.kind;", "if (DUPLICATE_KINDS.indexOf(conflict.kind) === -1) return conflict.kind;"],
    ["a shared doubled name names who can fix it", "conflict.kind + (conflict.owner !== undefined ? \"-shared\" : \"-unowned\")", "conflict.kind + \"-unowned\""],
    ["a change on both sides says which copy is here", "return conflict.copyFolder !== undefined ? \"both-changed-kept\" : \"both-changed\";", "return \"both-changed-kept\";"],
    ["a copy-only removal says where the file is now", "You deleted this here earlier, and copying brought it back. It is now here and on Google Drive.", "Review unwanted restored files with Jarvis before initialization."],
    ["a rename names its new name", ".replace(\"{to}\", function () { return conflict.to; })", ""],
    ["the notification counts the rows that need the user", "needsLine(record.needsYou)", "needsLine(record.conflicts.length)"],
    ["the core alone notifies a refused connection", "if (reasons.indexOf(\"authorization-required\") !== -1) return null;", "if (false) return null;"],
    ["a file name carries no reference", 'return text.replace(/\\]\\(/g, "]\\u2060(");', "return text;"],
    ["no file that needs the user draws no count", "cloud.needsYou > 0 ? String(cloud.needsYou) : \"\"", "String(cloud.needsYou)"],
    ["the bar counts only the files that need the user", "cloud.needsYou > 0 ? String(cloud.needsYou) : \"\"", "cloud.conflictCount > 0 ? String(cloud.conflictCount) : \"\""],
    ["no folder pair hides the icon", "if (cloud === undefined || cloud === null || (cloud.pairs.length === 0 && pairListValid(cloud))) return", "if (cloud === undefined || cloud === null) return"],
    ["the account key list is published", "values.keys = keyItems(presence);", "values.keys = [];"],
    ["in-sync content lists pairs instead of text", 'return { kind: "pairs", pairs: cloud.pairs };', 'return { kind: "text", text: "" };'],
    ["mode input fails closed", 'if (typeof doc.twoWaySync !== "boolean") return', 'if (false) return'],
    ["partial recovery cannot report a completed removal", 'if (twoWay && c.outcome !== "completed" && c.kind !== "local-recovery" && c.kind !== "shortcut-copy") return false;', ""],
    ["historical copy removal is not reattributed", 'if (conflict.operation === "two-way") {\n        if (conflict.kind === "removed-on-drive"', 'if (conflict.operation === "two-way" || conflict.kind === "removed-locally") {\n        if (conflict.kind === "removed-on-drive"'],
    ["operation outcome and recovery reach their consumer", 'if (hasOwn(c, key)) out[key] = c[key];', ""],
    ["the page offers the declared initialization step", 'text: "Sync stopped", action: true, hint:', 'text: "Sync stopped", hint:'],
    ["stopped folders replace the earlier generic advice", 'return stoppedFolders(pairs) + (pairs.length === 1 ? " needs" : " need") + " setup for two-way sync.";', 'return "Settle earlier removals and native-document copies with Jarvis, then initialize the matching folders on Setup.";'],
    ["a single stopped folder opens directly", 'args: pairs.length === 1 ? [pairs[0].id] : []', 'args: []'],
    ["several stopped folders open the chooser", 'args: pairs.length === 1 ? [pairs[0].id] : []', 'args: [pairs[0].id]'],
    ["initialization-needed pairs cannot run ordinary sync", 'if (pair.state === "initialization-required") return false;\n    if (pair.route === "two-way" && pair.initialization.state === "required") return false;', ""]
];

const scratch = fs.mkdtempSync(path.join(os.tmpdir(), "test-google-drive-logic-"));
try {
    const source = fs.readFileSync(file, "utf8");
    for (const [label, needle, replacement] of controls) {
        const count = source.split(needle).length - 1;
        assert.equal(count, 1, "control pattern occurs once: " + label);
        const dir = fs.mkdtempSync(path.join(scratch, "control-"));
        const mutant = path.join(dir, "GoogleDriveLogic.js");
        fs.writeFileSync(mutant, source.replace(needle, replacement));
        assert.notEqual(fs.readFileSync(mutant, "utf8"), source);
        let red = false;
        try { verify(load(mutant, modules)); } catch (e) { red = e instanceof assert.AssertionError; }
        assert.equal(red, true, "control fails without rule: " + label);
    }
} finally {
    fs.rmSync(scratch, { recursive: true, force: true });
}

console.log("test-google-drive-logic: ok");
