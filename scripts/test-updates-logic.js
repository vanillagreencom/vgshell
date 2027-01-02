#!/usr/bin/env node
// Table-driven checks for vgs.updates pure decisions: probe normalization,
// snapshot judging, status values, cadence, staleness, TUI end detection, the
// review's agent and verdict, the install script change, the packages that
// need a reboot by the distribution's reboot hook, the reboot notice's
// status, and what the bar widget and the window draw from the published
// values, including the combined run and restart notice.
// Controls edit a copy of the logic and require this suite to fail.
"use strict";
require("./fixtures/pkg-review/logic-test.js");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { load } = require("../bin/lib/qml-library.js");
const Connectivity = require("../bin/lib/connectivity.js");

const file = path.join(__dirname, "..", "shell", "plugins", "vgs.updates", "UpdatesLogic.js");
const commons = { "qs.Commons 1.0": { PageReference: load(path.join(__dirname, "../shell/Commons/PageReference.js")) } };
// The shell's one wording of a past moment, which the widget and the window
// hand the checked line.
const Timestamp = load(path.join(__dirname, "..", "shell", "Commons", "Timestamp.js"));
// Node has no Qt; the table reads a 24-hour locale.
Timestamp.Qt = { locale: () => ({ timeFormat: () => "HH:mm" }) };
const same = (got, want, message) => assert.deepEqual(JSON.parse(JSON.stringify(got)), JSON.parse(JSON.stringify(want)), message || "");
const settingsRefreshPath = /\bOpen\b.*\bUpdates\b.*\bRefresh\b/;

// The [Trigger] of CachyOS's reboot hook,
// /usr/share/libalpm/hooks/cachyos-reboot-required.hook of cachyos-hooks.
const REBOOT_HOOK = `[Trigger]
Operation = Upgrade
Type = Package
Target = amd-ucode
Target = intel-ucode
Target = btrfs-progs
Target = e2fsprogs
Target = xfsprogs
Target = cryptsetup
Target = linux
Target = linux-hardened
Target = linux-lts
Target = linux-zen
Target = linux-firmware
Target = linux-cachyos*
Target = linux-cacule*
Target = nvidia
Target = nvidia-dkms
Target = nvidia-*xx-dkms
Target = nvidia-*xx
Target = nvidia-*lts-dkms
Target = nvidia*-lts
Target = mesa
Target = systemd*
Target = wayland
Target = egl-wayland
Target = xf86-video-*
Target = xorg-server*
Target = xorg-fonts*
Target = mkinitcpio*
Target = booster*
Target = dracut*
Target = winesync-dkms
`;

// `vgshell self status --json` for an install with nothing to update.
const SELF_CURRENT = { version: "0.1.0", method: "checkout", package: null, current: "0.1.0", latest: "0.1.0", behind: false, step: "none", reason: null, error: null };

function probe(value, status = 0, stderr = "") {
  return { status, stdout: typeof value === "string" ? value : JSON.stringify(value), stderr };
}

function probeSnapshot(logic, probes, now) {
  const sources = logic.normalizePkg(probes.pkg);
  sources.push(logic.normalizeSelf(probes.self, now, sources),
    logic.normalizeOutdated("plugins", probes.plugins, now), logic.normalizeOutdated("themes", probes.themes, now));
  return { checkedAt: now, sources, error: null };
}

// Paru's request failure spelling: Morganamilo/paru issues 1473 and 1172.
// A request can fail at DNS, connect or TLS; none proves DNS alone failed.
function verifyProbeErrors(logic) {
    const rows = [
      ["exit=1 stderr=error: error sending request for url (https://aur.archlinux.org/rpc): error trying to connect: unexpected EOF", "fetch=failed"],
      ["exit=1 stderr=error: error sending request for url (https://aur.archlinux.org/rpc): dns error: failed to lookup address information", "fetch=failed"],
      ["exit=1 stderr=Could not resolve host: aur.archlinux.org", "fetch=failed"],
      ["exit=1 stderr=error: failed to get aur packages", "unexpected: key=value"],
      ["exit=1 stderr=error sending request for url: timeout", "timeout=120"]
    ];
    for (const [diagnostic, kin] of rows)
      for (const inWindow of [false, true])
        assert.equal(logic.errorText(diagnostic, inWindow), logic.errorText(kin, inWindow), diagnostic);
}

function verify(logic) {
    verifyProbeErrors(logic);
    const { PageReference } = commons["qs.Commons 1.0"];
    const missingTool = "helper-missing=checkupdates";
    const missingHint = logic.errorText(missingTool);
    const missingState = logic.checkState(null, false, 0, 0, missingTool);
    const { links } = PageReference.references(missingHint);
    same(links.map(link => [link.page, link.tab]), [["vgs.updates", "Settings/Attention"]], "the missing tool links to the group that installs it");
    assert.equal(missingState.hint, missingHint);
    const missingNotice = logic.windowNotice({ checkState: missingState });
    same([missingNotice.tone, missingNotice.title], ["danger", logic.summaryText({ checkState: missingState })],
      "the missing-tool banner leads with the tooltip's short cause");
    same(PageReference.references(missingNotice.text).links.map(link => [link.page, link.tab]), [["vgs.updates", "Settings/Attention"]],
      "the missing-tool banner keeps its link to that group");
    // Producer diagnostics never cross the display boundary.
    for (const diagnostic of ["spawn=failed", "unparseable pkg", "timeout=120", "fetch=failed", "helper-missing=checkupdates", "unexpected: key=value"]) {
        const text = logic.errorText(diagnostic);
        assert.ok(text.length > 0, "a failed operation must tell the user");
        assert.doesNotMatch(text, /[a-z][a-z-]*=|start-failed|output-unreadable/, "diagnostic fields stay in logs");
    }
    // `vgshell self status` reads GitHub's compare and release (bin/lib/self.js).
    // A server that answered never asks for the connection to be checked.
    // Each row: [diagnostic, the diagnostic whose sentence it shares].
    const github = [
      ["compare=unreachable url=u", "fetch=failed"],
      ["compare=timeout seconds=10 url=u", "timeout=120"],
      ["compare=malformed url=u", "unparseable pkg"],
      ["release=http status=429 url=u", "compare=http status=403 url=u"],
      ["release=http status=500 url=u", "compare=http status=502 url=u"]
    ];
    for (const [diagnostic, kin] of github) assert.equal(logic.errorText(diagnostic), logic.errorText(kin), diagnostic + " reads as " + kin);
    const causes = ["compare=http status=404 url=u", "compare=http status=403 url=u", "compare=http status=502 url=u", "fetch=failed", "timeout=120", "unparseable pkg", "unexpected: key=value"];
    assert.equal(new Set(causes.map(c => logic.errorText(c))).size, causes.length, "each GitHub answer names its own cause");
    // Source rows deliver a known cause alone; Settings keeps recovery
    // instructions. Unknown or absent causes add no row detail.
    for (const [diagnostic, cause, recovery] of [
      ["compare=http status=404 url=u", "GitHub no longer has the VGS version installed here, so VGS cannot tell what changed since.", "reinstall"],
      ["compare=http status=403 url=u", "GitHub limits how often VGS may check.", "refresh"],
      ["compare=http status=502 url=u", "GitHub could not answer the update check.", "refresh"],
      ["fetch=failed", "The update source could not be reached.", "refresh"],
      ["unparseable pkg", "The update result could not be read.", "refresh"],
      ["spawn=failed", "The update check could not start.", "refresh"],
      [missingTool, "To check system updates, VGS needs checkupdates.", "setup"],
      ["unexpected: key=value", "", "refresh"], ["", "", "refresh"], [null, "", "refresh"]
    ]) {
      const hint = logic.errorText(diagnostic);
      const row = logic.windowRows({ sources: [{ source: "pacman", count: null, error: diagnostic }] })[0];
      assert.equal(row.detail, cause, String(diagnostic) + ": source detail is a known cause only");
      assert.equal(row.badge, "Failed");
      if (cause !== "") assert.ok(hint.startsWith(cause), String(diagnostic) + ": the hint preserves the cause");
      if (recovery === "refresh") assert.match(hint, settingsRefreshPath, String(diagnostic) + ": Settings tells the user where to refresh");
      if (recovery === "reinstall") assert.match(hint, /\breinstall\b.*\bVGS\b/i, diagnostic + ": Settings offers reinstall");
    }

  const now = 1000000;
  const snapshot = probeSnapshot(logic, {
    pkg: probe([
      { source: "pacman", count: 2, packages: [{ name: "linux", old: "1", new: "2" }], checkedAt: now - 10, error: null },
      { source: "aur", count: 1, packages: [{ name: "tool", old: "3", new: "4" }], checkedAt: now - 9, error: null },
      { source: "flatpak", count: 0, packages: [], checkedAt: now - 8, error: null },
      { source: "mise", count: null, packages: [], checkedAt: null, error: "skipped=no-check" }
    ]),
    self: probe({ version: "0.1.0", method: "checkout", package: null, current: "0.1.0.r1.g1111111", latest: "0.1.0.r2.g2222222", behind: true, step: "self", reason: null, error: null }),
    plugins: probe([{ id: "acme.one", behind: 2, head: "a", upstream: "b", error: null }]),
    themes: probe([{ id: "moss", behind: 0, head: "c", upstream: "c", error: null }])
  }, now);
  assert.equal(snapshot.checkedAt, now);
  same(snapshot.sources.map(s => [s.source, s.count, s.label]), [["pacman", 2, "System"], ["aur", 1, "AUR"], ["flatpak", 0, "Flatpak"], ["mise", null, "mise"], ["vgs", 1, "VGS"], ["plugins", 1, "Plugins"], ["themes", 0, "Themes"]]);
  same(snapshot.sources[4].packages, [{ name: "vgs", old: "0.1.0.r1.g1111111", new: "0.1.0.r2.g2222222" }]);
  assert.equal(logic.pendingCount(snapshot), 5);
  same(logic.checkState(snapshot, false, now, 6 * 60 * 60 * 1000, ""), { tone: "warning", text: "mise failed", hint: logic.errorText(snapshot.sources[3].error) });
  const clean = JSON.parse(JSON.stringify(snapshot));
  clean.sources[3].error = null;
  clean.sources[3].count = 0;
  same(logic.checkState(clean, false, now, 6 * 60 * 60 * 1000, ""), { tone: "ok", text: "Updates available" });
  clean.sources.forEach(s => { s.count = 0; });
  same(logic.checkState(clean, false, now, 6 * 60 * 60 * 1000, ""), { tone: "ok", text: "Up to date" });
  same(logic.checkState(clean, true, now, 6, ""), { tone: "info", text: "Checking" });
  clean.checkedAt = now - 13;
  const staleState = logic.checkState(clean, false, now, 6, "");
  same([staleState.tone, staleState.text], ["warning", "Last check is old"]);
  assert.equal(typeof staleState.hint, "string");
  assert.ok(staleState.hint.length > 0);
  clean.error = "exit=1";
  same(logic.checkState(clean, false, now, 6, ""), { tone: "danger", text: "Failed", hint: logic.errorText(clean.error) });
  same(logic.publishValues(snapshot, false, now, 6 * 60 * 60 * 1000, "").pending, 5);
  assert.equal(logic.publishValues(snapshot, false, now, 6, "").lastCheck, now);
  assert.equal(logic.nextCheckDelay(null, false, now, 6, null, null), 0);
  assert.equal(logic.nextCheckDelay({ checkedAt: now - 2, sources: [], error: null }, false, now, 6, null, null), 4);
  assert.equal(logic.nextCheckDelay({ checkedAt: now - 7, sources: [], error: null }, false, now, 6, null, null), 0);
  assert.equal(logic.parseBootTime("cpu  1 2 3\nbtime 12345\nintr 9\n"), 12345000);
  assert.equal(logic.parseBootTime("cpu  1 2 3\n"), null);
  assert.equal(logic.parseBootTime("btime nope\n"), null);
  assert.equal(logic.nextCheckDelay({ checkedAt: now - 2, sources: [], error: null, cached: true }, false, now, 6, null, now - 1), 0);
  assert.equal(logic.shouldRunCheck({ checkedAt: now - 2, sources: [], error: null, cached: true }, false, now, 6, null, now - 1), true);
  assert.equal(logic.nextTimerDelay({ checkedAt: now - 2, sources: [], error: null, cached: true }, false, now, 6, null, true, true, now - 1), 0);
  assert.equal(logic.nextCheckDelay({ checkedAt: now - 2, sources: [], error: null, cached: true }, false, now, 6, null, now - 3), 4);
  assert.equal(logic.shouldRunCheck({ checkedAt: now - 2, sources: [], error: null, cached: true }, false, now, 6, null, now - 3), false);
  // The wall clock stepped back past the boot time read at start: a check
  // run's snapshot is stamped before it, and is still due one interval on.
  const hours = 6 * 60 * 60 * 1000;
  const stepped = { checkedAt: now - 60000, sources: [], error: null, cached: false };
  assert.equal(logic.nextCheckDelay(stepped, false, now - 59990, hours, null, now), hours - 10);
  assert.equal(logic.nextTimerDelay(stepped, false, now - 59990, hours, null, true, true, now), hours - 10);
  assert.equal(logic.shouldRunCheck(stepped, false, now - 59990, hours, null, now), false);
  assert.equal(logic.nextCheckDelay({ checkedAt: now - 2, sources: [], error: null }, false, now, 6, null, null), 4);
  assert.equal(logic.intervalMs({ intervalHours: 0 }), 3600000);
  assert.equal(logic.intervalMs({ intervalHours: 49 }), 48 * 3600000);
  same(snapshot.sources[5].packages, [{ name: "acme.one", old: "a", new: "b", behind: 2 }]);
  same(logic.checkState(clean, false, now, 6, "timeout=120"), { tone: "danger", text: "Failed", hint: logic.errorText("timeout=120") });
  same(logic.statusWrites({}, { pending: 1, lastCheck: null, checkState: { tone: "ok", text: "Up to date" }, sources: [] }).map(w => w.key), ["pending", "checkState", "sources"]);
  same(logic.statusWrites({ pending: 1 }, { pending: 1, checkState: { tone: "ok", text: "Up to date" } }).map(w => w.key), ["checkState"]);
  assert.equal(logic.nextCheckDelay(snapshot, false, now + 1000, 99999999, now, null), logic.RETRY_AFTER_FAILURE_MS - 1000);
  assert.equal(logic.nextCheckDelay(snapshot, false, now + logic.RETRY_AFTER_FAILURE_MS, 6, now, null), 0);
  assert.equal(logic.nextTimerDelay({ checkedAt: now - 7, sources: [], error: null }, false, now, 6, null, true, true, null), 0);
  assert.equal(logic.nextTimerDelay(null, false, now, 6, null, true, true, null), 0);
  assert.equal(logic.nextTimerDelay(null, false, now, 6, null, false, true, null), null);
  assert.equal(logic.nextTimerDelay(null, false, now, 6, null, true, false, null), null);
  // The timer wakes when the snapshot turns stale, and not again while a
  // failure retry waits on a snapshot already stale.
  assert.equal(logic.nextTimerDelay({ checkedAt: now - 7, sources: [], error: null }, false, now, 6, now, true, true, null), 5);
  assert.equal(logic.nextTimerDelay({ checkedAt: now - 13, sources: [], error: null }, false, now, 6, now - 1000, true, true, null), logic.RETRY_AFTER_FAILURE_MS - 1000);
  const many = probeSnapshot(logic, {
    pkg: probe([{ source: "pacman", count: 3000, packages: Array.from({ length: 3000 }, (_, i) => ({ name: "pkg-" + i + "-".repeat(120), old: "1".repeat(120), new: "2".repeat(120) })), checkedAt: now, error: null }]),
    self: probe(SELF_CURRENT),
    plugins: probe([]),
    themes: probe([])
  }, now);
  const bounded = logic.publishValues(many, false, now, 6 * 60 * 60 * 1000, "");
  assert.equal(bounded.pending, 3000);
  assert.equal(bounded.sources[0].packages.length, logic.PUBLISHED_PACKAGES_PER_SOURCE_MAX);
  assert.equal(bounded.sources[0].more, 3000 - logic.PUBLISHED_PACKAGES_PER_SOURCE_MAX);
  assert.equal(bounded.sources[0].packages[0].name.length, logic.PUBLISHED_PACKAGE_TEXT_MAX);
  assert.equal(logic.statusRecordBytes(bounded) < logic.STATUS_MAX_BYTES, true);
  assert.equal(logic.statusRecordBytes(Object.assign({}, bounded, { sources: many.sources })) > logic.STATUS_MAX_BYTES, true);

  same(logic.parseSnapshotText(JSON.stringify(snapshot)), { ok: true, snapshot });
  same(logic.parseSnapshotText("{"), { ok: false, error: "not-json" });
  // D107: a cache the previous release wrote with a failed rebuild's note
  // reads as its count.
  const rebuildCached = { checkedAt: now, error: null, sources: [{ source: "vgs", count: 1, packages: [], checkedAt: now, error: null, note: { kind: "rebuildFailed", conflict: null } }] };
  const migrated = logic.parseSnapshotText(JSON.stringify(rebuildCached));
  same(migrated.snapshot.sources[0].note, null);
  const migratedRow = logic.windowRows(migrated.snapshot)[0];
  same([migratedRow.updatable, migratedRow.badgeTone], [true, "accent"]);
  same(logic.snapshotFromObject({ checkedAt: now, sources: [{ source: "x", count: -1 }] }), { ok: false, error: "sources.0.count" });

  const failedPlugins = probeSnapshot(logic, { pkg: probe([]), self: probe(SELF_CURRENT), plugins: probe([{ id: "bad", behind: null, head: null, upstream: null, error: "fetch=bad" }, { id: "good", behind: 3, head: "a", upstream: "b", error: null }]), themes: probe([]) }, now);
  const pluginRow = failedPlugins.sources.find(s => s.source === "plugins");
  same([pluginRow.count, pluginRow.error], [1, "bad: fetch=bad"]);
  same(logic.checkState(failedPlugins, false, now, 6 * 60 * 60 * 1000, ""), { tone: "warning", text: "Plugins failed", hint: logic.errorText(pluginRow.error) });
  // `plugin outdated` emits refusals from installed_dir and the checkout
  // check. A refused unmanaged folder does not hide a real fetch failure.
  for (const [error, expectedError, tone] of [
    ["not-a-checkout=/home/u/.config/vgshell/plugins/local", null, "ok"],
    ["symlink=/home/u/.config/vgshell/plugins/local", null, "ok"],
    ["fetch=local", "local: fetch=local", "warning"]
  ]) {
    const checked = probeSnapshot(logic, { pkg: probe([]), self: probe(SELF_CURRENT), plugins: probe([{ id: "local", behind: null, head: null, upstream: null, error }]), themes: probe([]) }, now);
    const row = checked.sources.find(s => s.source === "plugins");
    same([row.count, row.packages, row.error], [0, [], expectedError], error);
    assert.equal(logic.checkState(checked, false, now, 6 * 60 * 60 * 1000, "").tone, tone, error);
    assert.equal(logic.windowRows(checked).find(s => s.source === "plugins").badgeTone, expectedError === null ? "neutral" : "warning", error);
  }
  const noManager = probeSnapshot(logic, { pkg: probe([]), self: probe(SELF_CURRENT), plugins: probe([]), themes: probe([]) }, now);
  same(noManager.sources.map(s => s.source), ["vgs", "plugins", "themes"]);
  const failedPkg = probeSnapshot(logic, { pkg: probe("", 1, "vgshell: refused: lock=failed"), self: probe(SELF_CURRENT), plugins: probe([]), themes: probe([]) }, now);
  same(failedPkg.sources[0], { source: "packages", label: "Packages", count: null, packages: [], checkedAt: null, error: "exit=1 lock=failed", note: null });

  const local = (day, hour, minute) => new Date(2026, 10, day, hour, minute).getTime();
  for (const [time, now, expected] of [
    ["", local(21, 2, 59), 0],
    ["03:00", local(21, 2, 59), local(21, 3, 0)],
    ["03:00", local(21, 3, 0), local(22, 3, 0)],
    ["03:00", local(21, 3, 1), local(22, 3, 0)],
    ["00:00", local(30, 23, 59), local(31, 0, 0)]
  ]) assert.equal(logic.nextAutoSlot(time, now), expected);
  const manifestLogic = load(path.join(__dirname, "../shell/Core/PluginLogic.js"));
  const managers = load(path.join(__dirname, "../shell/Core/PackageManagers.js"));
  const steps = load(path.join(__dirname, "../shell/plugins/vgs.settings/Steps.js"), { "qs.Commons 1.0": {
    SetupState: load(path.join(__dirname, "../shell/Commons/SetupState.js")),
    SettingValues: load(path.join(__dirname, "../shell/Commons/SettingValues.js"))
  } });
  const manifest = manifestLogic.validateManifest(JSON.parse(fs.readFileSync(path.join(path.dirname(file), "manifest.json"))), "/updates").manifest;
  assert.equal(manifest.requirements.find(row => row.name === "checkupdates").optional, true);
  for (const [os, binary] of [["ID=fedora\nVERSION_ID=44", "dnf5"], ["ID=debian\nVERSION_CODENAME=forky", "apt-get"], ["ID=nixos", "nix"]]) {
    const found = managers.detect(os, command => command === binary);
    const available = managers.autoSystem(found).ok;
    assert.equal(available, false);
    for (const enabled of [false, true]) {
      const settings = { ...manifest.settings, autoUpdate: enabled };
      const values = logic.scheduleAccess(available, enabled, false, "unread", null);
      values.snapshotOptions = managers.systemUpgrade(found) ? "present" : "absent";
      for (const [key, value] of Object.entries(values))
        assert.ok(manifestLogic.statusWrite(manifest, {}, key, value).ok, os + " " + key);
      const withheld = manifestLogic.withheldFields(manifest, values, settings);
      for (const key of ["autoSystem", "autoAur", "autoVgs", "aurCommand"]) assert.ok(withheld.includes(key), os + " " + key);
      assert.equal(withheld.includes("snapshot"), binary === "nix");
      assert.equal(withheld.includes("autoMise"), !enabled);
      const support = manifestLogic.statusRows(manifest, values).find(row => row.key === "autoSupport");
      assert.equal(support.setting, "autoUpdate");
      assert.equal(support.action, null);
      const view = steps.stepView(support, String, { enabled: true, startState: "running" }, []);
      same([view.label, view.hint, view.text, view.tone], ["System updates", "Auto update can install system packages only on Arch. On this computer, it updates only developer tools.", "", ""]);
      assert.equal(values.autoAccess.action, undefined);
    }
  }
  for (const enabled of [false, true]) {
    const values = logic.scheduleAccess(true, enabled, false, "unread", null);
    const withheld = manifestLogic.withheldFields(manifest, values, { ...manifest.settings, autoUpdate: enabled });
    assert.ok(!withheld.includes("aurCommand"));
    assert.equal(withheld.includes("autoSystem"), !enabled);
    assert.ok(!manifestLogic.statusRows(manifest, values).some(row => row.key === "autoSupport"));
  }
  for (const grant of ["active", "unknown", "unread", "inactive", "checking"]) {
    const operation = { pending: false, result: "idle" };
    const failed = logic.scheduleAccess(null, true, false, grant, operation);
    assert.equal(failed.autoAccess.action, ["active", "unknown", "unread"].includes(grant) ? "remove" : undefined);
    assert.equal(failed.systemSchedule, "absent");
    assert.equal(logic.scheduleAccess(false, true, false, grant, operation).autoAccess.action, undefined);
    const recovered = logic.scheduleAccess(true, true, true, grant, operation);
    assert.equal(recovered.systemSchedule, "present");
    assert.equal(recovered.autoAccess.action, ["unknown", "inactive"].includes(grant) ? "retry" : undefined);
  }
  // The access stands in one place. PLACE is `step` for Needs attention,
  // `reading` for the row under the switch and "" for neither. Only a
  // change that did not finish has the danger tone, and its text says so.
  for (const [enabled, grant, result, place, tone, action] of [
    [false, "unread", "idle", "", undefined, undefined], [false, "inactive", "idle", "", undefined, undefined],
    [true, "active", "saved", "reading", "ok", undefined], [true, "active", "repaired", "reading", "ok", undefined],
    [true, "inactive", "idle", "step", "warning", "retry"], [false, "active", "idle", "step", "warning", "remove"],
    [true, "unknown", "idle", "step", "warning", "retry"], [false, "unknown", "idle", "reading", "info", undefined],
    [true, "inactive", "failed", "step", "danger", "retry"], [true, "unknown", "stale", "step", "danger", "retry"],
    [false, "unknown", "unconfirmed", "step", "danger", "remove"], [false, "inactive", "failed", "reading", "ok", undefined],
    [false, "active", "pending", "reading", "info", undefined], [true, "checking", "saved", "reading", "info", undefined]
  ]) {
    const label = ["access", enabled, grant, result].join(" ");
    const access = logic.autoAccess(enabled, grant, { result, pending: result === "pending", grant: "active" });
    const shown = [];
    if (access.step.tone !== "ok") shown.push("step");
    if (access.reading.hidden !== true) shown.push("reading");
    same(shown, place === "" ? [] : [place], label + " stands in one place");
    const row = place === "" ? {} : access[place];
    same([row.tone, row.action, row.pending === true], [tone, action, result === "pending" || grant === "checking"], label);
    if (["failed", "stale", "unconfirmed"].includes(result)) {
      assert.match(row.hint, /permission/i, label + " names the change");
      assert.match(row.hint, action === "retry" ? /choose Allow/ : action === "remove" ? /Take back/ : /Reopen Updates settings/,
        label + " points to a step that is available");
    }
    if (grant === "unknown" && result === "idle")
      assert.match(row.hint, enabled ? /If you want.*choose Allow/ : /Reopen Updates settings/, label + " names the available step");
  }
  assert.equal(logic.tuiRunEnded({}, {}), false);
  assert.equal(logic.tuiRunEnded(null, { update: { running: false, code: 0, endedAt: "2026-10-05T03:30:10.000Z" } }), false);
  assert.equal(logic.tuiRunEnded({}, { update: { running: false, code: 0, endedAt: "2026-10-05T03:30:10.000Z" } }), true);
  assert.equal(logic.tuiRunEnded({ update: { running: true, endedAt: null } }, { update: { running: false, code: 0, endedAt: "2026-10-05T03:30:11.000Z" } }), true);
  assert.equal(logic.tuiRunEnded({ update: { running: false, endedAt: "2026-10-05T03:30:12.000Z" } }, { update: { running: false, endedAt: "2026-10-05T03:30:12.000Z" } }), false);
  assert.equal(logic.tuiRunEnded({ update: { running: false, endedAt: "2026-10-05T03:30:12.000Z" } }, { update: { running: false, endedAt: "2026-10-05T03:30:12.027Z" } }), true);
  assert.equal(logic.tuiRunEnded({ update: { running: true, endedAt: "2026-10-05T03:30:12.000Z" } }, { update: { running: false, endedAt: "2026-10-05T03:30:12.000Z" } }), false);


  same([logic.publishValues(snapshot, true, now, 6, "").checking, logic.publishValues(snapshot, false, now, 6, "").checking], [true, false]);
  same(logic.statusWrites({ checking: true }, { checking: false }), [{ key: "checking", value: false }]);
  // A withdrawn outcome clears the published one; other nulls write nothing.
  same(logic.statusWrites({ lastRun: { ended: "failed" } }, { lastRun: null }), [{ key: "lastRun", value: null }], "a withdrawn outcome clears the banner");
  same(logic.statusWrites({}, { lastRun: null }), [], "no outcome before one was published writes nothing");
  same(logic.statusWrites({ lastAuto: { status: "finished" } }, { lastAuto: null }), [{ key: "lastAuto", value: null }]);
  same(logic.statusWrites({}, { accessState: { hidden: true } }), [{ key: "accessState", value: { hidden: true } }]);
  const pkg = (name, result, pending = true) => ({ name, result, pending, source: "pacman", cause: "" });
  const waiting = (name, reason, cause) => ({ ...pkg(name, "unchanged"), source: reason === "vgs" ? "vgs" : "aur", reason, cause });
  const autoNotice = (outcome, prepared = null, unread = false) => logic.autoNotice(logic.autoNamed(outcome, prepared, unread), 20, Timestamp.text);
  const autoReport = { run: "7-1", endedAt: 10, status: "finished", cause: "", incomplete: false,
    log: "7-1/update.log", unchanged: 3, packages: [waiting("one", "aur", "AUR waits for Update all."),
      waiting("two", "vgs", "VGS waits for Update all."), { ...pkg("three", "unchanged"), cause: "Unchanged." },
      pkg("dependency", "unchanged", false), pkg("replaced", "updated")] };
  for (const [label, value, ended, tone, count, showPackages = true] of [
    ["three starting targets", autoReport, "7-1", "warning", 3],
    ["failed system upgrade", { ...autoReport, status: "failed", systemExit: 1 }, "7-1", "danger", null],
    ["Qt mismatch", { ...autoReport, status: "failed", systemExit: 0, engine: { state: "mismatch", cause: "Quickshell needs a rebuild." } }, "7-1", "danger", null],
    ["an unread engine", { ...autoReport, status: "failed", systemExit: 0, engine: { state: "unread", cause: "VGS could not check Quickshell compatibility." } }, "7-1", "danger", null],
    ["an inventory error", { ...autoReport, inventory: [{ source: "aur", error: "unreadable" }] }, "7-1", "warning", null],
    ["ready", { ...autoReport, packages: [pkg("one", "updated")], unchanged: 0 }, "7-1", "info", 0, false],
    ["skipped", { ...autoReport, status: "skipped", cause: "Another update was running." }, "7-1", "info", null, false],
    ["permission", { ...autoReport, status: "failed", cause: "System updates need permission. Set up access in Updates." }, "7-1", "danger", null],
    ["partial list", { ...autoReport, incomplete: true }, "7-1", "warning", null],
    ["unknown package", { ...autoReport, packages: autoReport.packages.concat(pkg("unknown", "unknown")) }, "7-1", "warning", null],
    ["duplicate package", { ...autoReport, unchanged: 4, packages: autoReport.packages.concat(pkg("one", "unchanged")) }, "7-1", "warning", null, false],
    ["unknown waiting reason", { ...autoReport, unchanged: 1, packages: [waiting("one", "other", "Waiting.")] }, "7-1", "warning", null, false],
    ["wrong count", { ...autoReport, unchanged: 4 }, "7-1", "warning", null, false],
    ["foreign log", { ...autoReport, log: "8-1/update.log" }, "7-1", "warning", null, false],
    ["interrupted run", autoReport, "8-1", "warning", null, false],
    ["unreadable result", undefined, "7-1", "warning", null, false]
  ]) {
    const outcome = logic.autoOutcome(value, ended, 12, ended);
    const notice = autoNotice(outcome);
    same([notice.tone, outcome.unchanged, notice.logRun], [tone, count, ended], label);
    if (notice.tone === "warning" && count === null) assert.equal(outcome.status, "incomplete", label);
    if (outcome.status === "incomplete") assert.match(notice.text, /Refresh/, label + ": check again after a partial result");
    const rows = notice.text.split("\n").filter(line => /^(one|two|three|dependency|replaced|unknown):/.test(line));
    same(rows, showPackages ? [
      "one: AUR waits for Update all.", "two: VGS waits for Update all.", "three: Unchanged."
    ] : [], label + ": only known unchanged targets get a line in the window");
    assert.equal(outcome.restartHeld === true, !!value?.engine, label);
    same(notice.links, label === "permission" ? [logic.ACCESS_LINK] : [], label);
  }
  const packages = Array.from({ length: 300 }, (_, i) => waiting("example-" + i, "aur", "Waiting.\nSee the log."));
  const longRun = logic.autoOutcome({ ...autoReport, packages, unchanged: packages.length }, "7-1", 12, "7-1");
  const longNotice = autoNotice(longRun);
  same(longNotice.text.split("\n"), [
    ...packages.slice(0, 5).map(p => p.name + ": Waiting. See the log."),
    "295 more packages in the log.", Timestamp.text(10, 20)
  ]);
  assert.equal(longNotice.logRun, "7-1");
  assert.ok(Buffer.byteLength(JSON.stringify({ ...bounded, lastAuto: logic.autoNamed(longRun, null, false) })) < logic.STATUS_MAX_BYTES);
  // The record of prepared packages owns the state of each package it
  // holds. Another package keeps its cause from the outcome, and all of
  // them share the notice's line limit.
  const ready = (...names) => ({ base: names[0], tree: "t", names, version: "2", reviewed: true });
  const prepared = (lists, reviewed = true) => ({ run: "7-1", open: false, reviewed, ready: [], flagged: [], waiting: [], ...lists });
  const flaggedTwo = { ...ready("two"), concerns: ["It downloads a program."], brings: [] };
  const threeRows = logic.autoOutcome(autoReport, "7-1", 12, "7-1");
  for (const [label, reading, unread, first, links, tone] of [
    ["no reading yet", null, false, ["one: AUR waits for Update all.", "two: VGS waits for Update all.", "three: Unchanged."], [], "warning"],
    ["nothing held", prepared({}), false, ["one: AUR waits for Update all.", "two: VGS waits for Update all.", "three: Unchanged."], [], "warning"],
    ["each state", prepared({ ready: [ready("one")], flagged: [flaggedTwo], waiting: [{ names: ["four"], reason: "It needs five first." }] }), false,
      ["one: Ready to install.", "two: The AI review found a concern.", "four: It needs five first.", "three: Unchanged."], [logic.PREPARED_LINK], "warning"],
    ["no review", prepared({ ready: [{ ...ready("one"), reviewed: false }] }, false), false,
      ["one: Ready to install, but not reviewed.", "two: VGS waits for Update all.", "three: Unchanged."], [logic.PREPARED_LINK], "warning"],
    ["one of two reviewed", prepared({ ready: [ready("one"), { ...ready("two"), reviewed: false }] }), false,
      ["one: Ready to install.", "two: Ready to install, but not reviewed.", "three: Unchanged."], [logic.PREPARED_LINK], "warning"],
    ["only waiting", prepared({ waiting: [{ names: ["one"], reason: "The build failed." }] }), false,
      ["one: The build failed.", "two: VGS waits for Update all.", "three: Unchanged."], [], "warning"],
    ["a split package past the limit", prepared({ ready: [ready("a", "b", "c", "d")] }), false,
      ["a: Ready to install.", "b: Ready to install.", "c: Ready to install.", "d: Ready to install.", "one: AUR waits for Update all.", "2 more packages in the log."], [logic.PREPARED_LINK], "warning"]
  ]) {
    const notice = autoNotice(threeRows, reading, unread);
    same([notice.text.split("\n").slice(0, -1), notice.links, notice.tone], [first, links, tone], "prepared packages: " + label);
  }
  const skippedRun = logic.autoOutcome({ ...autoReport, status: "skipped", cause: "On battery." }, "7-1", 12, "7-1");
  same(autoNotice(skippedRun, prepared({ ready: [ready("one")] })).links, [logic.PREPARED_LINK], "a skipped run keeps what an earlier one prepared");
  const readable = autoNotice(skippedRun);
  const unreadable = autoNotice(skippedRun, null, true);
  same([readable.tone, unreadable.tone, unreadable.text.split("\n").length], ["info", "warning", readable.text.split("\n").length + 1], "an unread record is said, not taken for empty");
  assert.equal(logic.autoNamed(null, prepared({}), false), null);
  same(logic.tuiRequest("install"), { name: "prepared", args: [] });
  same(logic.tuiRequest("anyway", ["two", "t"]), { name: "prepared", args: ["--anyway", "two", "t"] });
  // The mise reading belongs to its own step. Keep the package result,
  // the unchanged lines and the run's log even when the tool upgrade fails.
  const failedMise = { status: "failed", exit: 1, cause: "The download timed out." };
  const finishedMise = { status: "finished", exit: 0, cause: "" };
  for (const [label, report, mise, tone] of [
    ["mise failed after packages", autoReport, failedMise, "danger"],
    ["mise failed with no pending packages", { ...autoReport, packages: [], unchanged: 0 }, failedMise, "danger"],
    ["mise failed without an exit", autoReport, { ...failedMise, exit: null }, "danger"],
    ["mise succeeded after a package failure", { ...autoReport, status: "failed", systemExit: 1 }, finishedMise, "info"],
    ["both steps failed", { ...autoReport, status: "failed", systemExit: 1 }, failedMise, "danger"],
    ["incomplete inventory", { ...autoReport, incomplete: true }, finishedMise, "info"],
    ["no mise", autoReport, { status: "unavailable", exit: null, cause: "mise is not installed." }, "warning"],
    ["skipped slot", { ...autoReport, status: "skipped" }, { status: "skipped", exit: null, cause: "On battery." }, null],
    ["contradictory exit", autoReport, { ...finishedMise, exit: 1 }, "warning"]
  ]) {
    const base = autoNotice(logic.autoOutcome(report, "7-1", 12, "7-1"));
    const outcome = logic.autoOutcome({ ...report, mise }, "7-1", 12, "7-1");
    const notice = autoNotice(outcome);
    same([notice.title, notice.logRun, notice.links], [base.title, base.logRun, base.links], label);
    assert.equal(outcome.mise?.tone ?? null, tone, label);
    const lines = notice.text.split("\n");
    assert.equal(lines.at(-1), Timestamp.text(10, 20), label);
    if (tone !== null) {
      const reading = lines.splice(-2, 1)[0];
      assert.ok(reading.startsWith("mise tools: "), label);
      if (tone === "danger") assert.ok(reading.includes(mise.cause), label);
    }
    same(lines, base.text.split("\n"), label);
  }
  assert.equal(logic.autoOutcome({ ...autoReport, mise: failedMise }, "8-1", 12, "8-1").mise, undefined);
  assert.equal(logic.autoOutcome(null, "", null, null), null);
  same(logic.tuiRequest("auto-log", "7-1"), { name: "log", args: ["auto", "7-1"] });
  assert.throws(() => logic.tuiRequest("auto-log", "../log"));
  same(logic.statusWrites({ pending: 1 }, { pending: null }), [], "an unknown count keeps the published one");
  // The last run's outcome.json: a valid file is the published value, a
  // malformed one none.
  const stopped = { version: 1, ended: "stopped", title: "Update stopped during Flatpak", text: "Nothing after it ran.", remedy: "", endedAt: 1000 };
  same(logic.runOutcome(JSON.stringify(stopped) + "\n"), stopped);
  const finished = { version: 1, ended: "finished", title: "", text: "", remedy: "", endedAt: 1000 };
  same(logic.runOutcome(JSON.stringify(finished)), finished);
  const restart = { version: 1, ended: "failed", title: "VGS could not restart", text: "Restart the computer when you are ready.", remedy: "computer-restart", endedAt: 1000 };
  same(logic.migrateOutcome({ ended: "failed", text: "VGS could not restart. Restart the computer when you are ready." }, 1000.9), restart);
  const legacy = "The update failed. A package supplied more detail.";
  same(logic.migrateOutcome({ ended: "failed", text: legacy }, 1000), Object.assign({}, restart, { title: "Update failed", text: legacy, remedy: "" }));
  for (const [outcome, start, boot, visible] of [
    [restart, 999, 500, true], [restart, 1001, 500, false], [restart, null, 1001, false],
    [Object.assign({}, restart, { remedy: "shell-restart" }), 1001, 500, false],
    [Object.assign({}, restart, { remedy: "" }), 1001, 1001, true], [stopped, 1001, 1001, true],
    [restart, null, null, true], [restart, 1000, 1000, true]
  ]) same(logic.pendingOutcome(outcome, start, boot), visible ? outcome : null, "only a completed restart clears its remedy");
  // The Updates window's plain Callout takes the title and body verbatim,
  // for each ending under each restart reading. A run shows only when it
  // leaves the user a step: a stop with no remedy reads as no run.
  const failed = { ended: "failed", title: "Update failed", text: "Open the last log.", remedy: "" };
  const repair = { ended: "failed", title: "Quickshell engine needs attention", text: "Run Update all before you restart the shell.", remedy: "update-all" };
  const stoppedRetry = { ended: "stopped", title: "Update stopped during Quickshell engine", text: "Nothing after it ran. Run Update all and wait for it to succeed before you restart the shell.", remedy: "update-all" };
  const readings = { none: {}, owed: { owed: true }, unread: { unread: true }, both: { owed: true, unread: true } };
  const restartText = "Restart the computer to finish installing updates.";
  const unreadText = "VGS could not check whether the computer needs a restart. Check your system’s update history before deciding.";
  const finishText = "Restart the computer to finish installing them.";
  const restartNeeded = { tone: "warning", title: "Restart needed", text: restartText };
  const restartNeededUnread = { tone: "warning", title: "Restart needed", text: restartText + "\n" + unreadText };
  const onlyUnread = { tone: "warning", title: "", text: unreadText };
  const asIs = (run, tone) => ({ tone, title: run.title, text: run.text });
  for (const [label, outcome, wants] of [
    ["no run", null, { none: null, owed: restartNeeded, unread: onlyUnread, both: restartNeededUnread }],
    ["finished", finished, { none: null, owed: { tone: "warning", title: "Updates installed", text: finishText }, unread: onlyUnread,
      both: { tone: "warning", title: "Updates installed", text: finishText + "\n" + unreadText } }],
    ["stopped with no remedy", stopped, { none: null, owed: restartNeeded, unread: onlyUnread, both: restartNeededUnread }],
    ["stopped with the engine retry", stoppedRetry, { none: asIs(stoppedRetry, "warning"), owed: asIs(stoppedRetry, "warning"),
      unread: asIs(stoppedRetry, "warning"), both: asIs(stoppedRetry, "warning") }],
    ["failed", failed, { none: asIs(failed, "danger"), owed: { tone: "danger", title: failed.title, text: failed.text + "\n" + restartText },
      unread: { tone: "danger", title: failed.title, text: failed.text + "\n" + unreadText },
      both: { tone: "danger", title: failed.title, text: failed.text + "\n" + restartText } }],
    ["failed with a restart remedy", restart, { none: asIs(restart, "danger"), owed: asIs(restart, "danger"), unread: asIs(restart, "danger"), both: asIs(restart, "danger") }],
    ["failed with the engine repair", repair, { none: asIs(repair, "danger"), owed: asIs(repair, "danger"), unread: asIs(repair, "danger"), both: asIs(repair, "danger") }]
  ]) for (const reading of Object.keys(readings))
    same(logic.runNotice(outcome, readings[reading]), wants[reading], label + ", restart reading " + reading);
  const held = { owed: true, held: true };
  for (const outcome of [null, finished, stopped, restart, { ...restart, remedy: "shell-restart" }])
    same(logic.runNotice(outcome, held), null, "daily repair withholds restart advice");
  same(logic.runNotice(failed, held), asIs(failed, "danger"), "an unrelated failure keeps its own advice");
  same(logic.runNotice(repair, held), asIs(repair, "danger"), "an attended repair remains visible");
  same(logic.runNotice(null, { ...held, unread: true }), onlyUnread, "the unread restart check remains visible");
  const dailyHold = { status: "failed", cause: "Quickshell needs attention.", restartHeld: true, logRun: "7-1" };
  const warning = "Choose Update all before you restart VGS.";
  assert.ok(logic.autoNotice(dailyHold, 20, Timestamp.text, held).text.includes(warning));
  const history = logic.autoNotice(dailyHold, 20, Timestamp.text, { ...held, held: false });
  same([history.text, history.logRun], [dailyHold.cause, dailyHold.logRun], "proof releases only the warning");
  const done = { code: 0, status: 0 };
  for (const [result, output, errors, compatible] of [
    [done, "state match\n", "", true], [done, "state absent\n", "", true],
    [done, "state mismatch\n", "", false], [done, "state unread\n", "", false],
    [done, "state match\nextra\n", "", false], [done, "state match\n", "error", false],
    [null, "state match\n", "", false], [{ code: 1, status: 0 }, "state match\n", "", false],
    [{ code: 0, status: 1 }, "state absent\n", "", false]
  ]) assert.equal(logic.compatibleEngine(result, output, errors), compatible, "only clean compatibility proof releases a hold");
  for (const source of ["aur", "verified-file", "deb-file", "rpm-file"]) {
    const reading = logic.rowReading({ source, count: 1, error: null, packages: [] });
    assert.equal(reading.detail, "", "a single-package update adds no detail");
  }
  for (const text of ["", "{", JSON.stringify(Object.assign({}, stopped, { ended: "ended" })), JSON.stringify({ ended: "failed", text: "" })])
    assert.equal(logic.runOutcome(text), null, "a malformed outcome is refused: " + text);
  verifyView(logic);
  verifyStream(logic);
  verifySelf(logic);
}

function verifyStream(logic) {
  const now = 1000;
  const source = (id, count, name, error = null) =>
    ({ source: id, count, packages: name === "" ? [] : [{ name, old: "1", new: "2" }], checkedAt: now, error });
  const system = source("pacman", 2, "kernel");
  const group = source("aur", 1, "older-tool");
  const currentGroup = source("aur", 3, "new-tool");
  const previous = { checkedAt: now - 1, sources: [system, group], error: null };
  const frame = (reading, event, target = "", earlier = previous.sources) =>
    logic.checkFrame(reading, JSON.stringify(event), earlier, target);
  const publish = (reading, running = true, failure = "") =>
    logic.publishValues(previous, running, now, 0, failure, "", "online", reading);
  const rowView = reading => logic.windowRows(publish(reading)).map(row => [row.badge, row.lines, row.spinning, row.updatable]);
  const starting = frame(null, { kind: "start", sources: ["pacman", "aur"] });
  same(rowView(starting), [["2", ["kernel 1 → 2"], true, false], ["1", ["older-tool 1 → 2"], true, false]],
    "previous results stay visible until their source answers");
  const partial = frame(starting, { kind: "source", source: "aur", row: currentGroup });
  same(rowView(partial), [["2", ["kernel 1 → 2"], true, false], ["3", ["new-tool 1 → 2"], false, true]],
    "the finished source can update while the other source waits");
  assert.equal(logic.windowSummaryText(publish(partial)), "Checking system packages");

  const failure = logic.checkFrame(partial, "{", previous.sources, "");
  const recovered = logic.windowRows(publish(logic.completedReadings(failure), false, failure.error));
  same(recovered.map(row => [row.badge, row.spinning, row.updatable]), [["2", false, false], ["3", false, true]],
    "an unreadable stream does not withdraw results it already delivered");
  assert.match(frame(partial, { kind: "source", source: "aur", row: group }).error, /source$/);
  assert.match(frame(partial, { kind: "snapshot", snapshot: previous }).error, /snapshot$/);

  for (const [seconds, duration] of [[1, "1 second"], [120, "2 minutes"]]) {
    const timeout = source("pacman", null, "", "timeout=" + seconds);
    const values = { sources: [timeout, currentGroup] };
    const rows = logic.windowRows(values);
    same(rows.map(row => [row.retryable === true, row.updatable]), [[true, false], [false, true]]);
    assert.equal(rows[0].detail, "System packages did not answer within " + duration + ".");
    assert.equal(logic.retryableSource(values.sources, "pacman"), true);
    assert.equal(logic.retryableSource(values.sources, "aur"), false);
    const partial = { ...values, checkState: { tone: "warning", text: "System failed", hint: logic.errorText(timeout.error) } };
    assert.match(logic.windowNotice(partial).text, /Retry/);
    assert.match(logic.windowNotice({ ...partial, sources: [{ ...timeout, retryBlocked: true }] }).text, /Refresh/);
    assert.equal(logic.windowNotice({ ...partial, checking: true }), null);
  }

  for (const [row, unchecked, badge, updatable] of [[group, 2, "1", true], [source("aur", 0, ""), 1, "Failed", false]]) {
    const snapshot = { checkedAt: now, sources: [{ ...row, unchecked }], error: null };
    const parsed = logic.parseSnapshotText(JSON.stringify(snapshot));
    const values = logic.publishValues(parsed.snapshot, false, now, 0, "", "", "online");
    assert.equal(values.checkState.tone, "warning");
    assert.equal(logic.retryableSource(values.sources, "aur"), true);
    const [view] = logic.windowRows(values);
    same([view.badge, view.updatable, view.retryable, view.lines.length], [badge, updatable, true, row.count]);
    assert.match(view.detail, new RegExp("^" + unchecked + " [^\\n]+$"));
    assert.equal(logic.widgetTooltip(values, now, Timestamp.text).details[0].value, row.count || "check failed");
    const clean = logic.publishValues({ ...snapshot, sources: [row] }, false, now, 0, "", "", "online");
    assert.equal(logic.windowRows(clean)[0].detail, "");
    assert.equal(logic.retryableSource(clean.sources, "aur"), false);
  }
  const past = { checkedAt: now - 2, sources: [source("pacman", null, "", "timeout=120"), group], cached: true, error: null };
  const target = "pacman";
  const retry = frame(null, { kind: "start", sources: [target] }, target, past.sources);
  const retryResult = frame(retry, { kind: "source", source: target, row: system }, target);
  const finished = frame(retryResult, { kind: "snapshot", snapshot: { checkedAt: now, sources: [system, currentGroup], error: null } }, target);
  assert.equal(finished.error, undefined);
  const accepted = logic.checkSnapshot(past, finished, target);
  same(accepted.sources.map(row => [row.source, row.count]), [["pacman", 2], ["aur", 1]],
    "a reply to Retry changes only the selected source, even if another client updated the shared cache");
  same([accepted.checkedAt, accepted.cached], [past.checkedAt, true], "a targeted answer does not advance the full-check clock");
}

// The VGS row from `vgshell self status --json`, through the snapshot file
// and the published status to the window. Each row: [name, status, count,
// note, the window row's { updatable, badgeTone }].
function verifySelf(logic) {
  const now = 1000000;
  const git = { version: "0.1.0", method: "package", package: "vgshell-git", current: "0.1.0.r2510.g111603e", latest: "c".repeat(40), error: null };
  const rebuild = Object.assign({}, git, { behind: true, step: "rebuild", reason: null });
  const current = { ...git, behind: false, step: "none", reason: null, parts: ["vsys-git", "helper"] };
  const packages = ["vsys-git", "other", "helper"].map(name => ({ name, old: "1", new: "2" }));
  function grouped(status) {
    return probeSnapshot(logic, { pkg: probe([{ source: "aur", count: 3, packages, error: null }]),
      self: probe(status), plugins: probe([]), themes: probe([]) }, now);
  }
  const groupedSnapshot = grouped(current);
  const groupedRows = logic.windowRows(logic.publishValues(groupedSnapshot, false, now, 1, null), "auto");
  const vgs = groupedRows.find(row => row.source === "vgs");
  const aur = groupedRows.find(row => row.source === "aur");
  same([vgs.updatable, vgs.lines, aur.lines], [true, ["vsys-git 1 → newest version", "helper 1 → 2"], ["other 1 → 2"]],
    "a current VGS offers only its pending dependencies");
  assert.equal(logic.pendingCount(groupedSnapshot), 3);
  assert.equal(grouped({ ...current, parts: ["--flag", "helper"] }).sources.find(row => row.source === "aur").count, 3);
  assert.equal(grouped({ ...current, error: "unread" }).sources.find(row => row.source === "aur").count, 3);
  assert.equal(grouped({ ...rebuild, parts: current.parts }).sources.find(row => row.source === "vgs").count, 3);
  const cached = groupedSnapshot.sources.find(row => row.source === "vgs");
  const empty = logic.sourceRow("aur", 0, [], now);
  const cleared = logic.retryAur(probe(current), empty, cached);
  same([cleared.vgs.count, cleared.vgs.packages], [0, []], "an empty retry clears grouped dependencies");
  const remaining = logic.retryAur(probe(current), logic.sourceRow("aur", 1, [packages[1]], now), cached);
  same([remaining.vgs.count, remaining.aur.count], [0, 1], "an unrelated update clears old dependencies");
  const failed = logic.sourceRow("vgs", null, [], now, "unread");
  const retry = logic.retryAur(probe(current), logic.sourceRow("aur", 3, packages, now), failed);
  assert.equal(retry.aur.count, 3, "a failed comparison leaves the full AUR answer visible");
  const candidates = [{ name: "vgshell-git", old: "1", new: "latest-commit" }, packages[0]];
  const fresh = logic.retryAur(probe(current), logic.sourceRow("aur", 2, candidates, now), failed);
  same([fresh.aur.count, fresh.aur.packages.map(pkg => pkg.name)], [1, ["vsys-git"]],
    "a fresh current status removes only the tracked candidate when the cached comparison failed");
  const unanswered = Object.assign({}, git, { latest: null, behind: null, step: null, reason: null, error: "compare=http status=404 url=https://api.github.com/x" });
  const rows = [
    ["a checkout behind runs self update", Object.assign({}, SELF_CURRENT, { behind: true, step: "self" }), 1, null, { updatable: true, badgeTone: "accent" }],
    ["vgshell-git behind with a helper rebuilds", rebuild, 1, null, { updatable: true, badgeTone: "accent" }],
    ["vgshell-git behind without a helper installs one", Object.assign({}, git, { behind: true, step: "install-helper", reason: null }), 1, { kind: "installHelper" }, { updatable: true, badgeTone: "accent" }],
    ["a current package", Object.assign({}, git, { behind: false, step: "none", reason: null }), 0, null, { updatable: false, badgeTone: "neutral" }],
    ["the release package without a helper", Object.assign({}, git, { package: "vgshell", behind: true, step: "none", reason: "no-aur-helper" }), 0, { kind: "reason", reason: "no-aur-helper" }, { updatable: false, badgeTone: "accent" }],
    ["the release package updates with the system", Object.assign({}, git, { package: "vgshell", current: "0.1.0", latest: "0.2.0", behind: true, step: "none", reason: "package-manager" }), 0, { kind: "reason", reason: "package-manager" }, { updatable: false, badgeTone: "accent" }],
    ["paru's tracked vgshell-git offers Update", Object.assign({}, git, { behind: true, step: "aur-upgrade", reason: null }), 0, { kind: "aurUpgrade" }, { updatable: true, badgeTone: "accent" }],
    ["a Nix tree updates with its flake", Object.assign({}, git, { method: "nix", package: null, current: "0.1.0", latest: "0.2.0", behind: true, step: "none", reason: "nix" }), 0, { kind: "reason", reason: "nix" }, { updatable: false, badgeTone: "accent" }],
    ["a compare GitHub cannot answer", unanswered, null, null, { updatable: false, badgeTone: "warning" }],
    ["a step the status does not name", Object.assign({}, rebuild, { step: "later" }), null, null, { updatable: false, badgeTone: "warning" }],
    ["a reason on a step that runs", Object.assign({}, rebuild, { reason: "nix" }), null, null, { updatable: false, badgeTone: "warning" }],
    ["a reason on helper setup is refused", Object.assign({}, rebuild, { step: "install-helper", reason: "no-aur-helper" }), null, null, { updatable: false, badgeTone: "warning" }]
  ];
  const seen = {};
  for (const [name, status, count, note, want] of rows) {
    const snapshot = probeSnapshot(logic, { pkg: probe([]), self: probe(status), plugins: probe([]), themes: probe([]) }, now);
    const vgs = snapshot.sources.find(s => s.source === "vgs");
    same([vgs.count, vgs.note], [count, note], name);
    const reread = logic.parseSnapshotText(JSON.stringify(snapshot));
    assert.equal(reread.ok, true, name);
    const values = logic.publishValues(reread.snapshot, false, now, 6 * 60 * 60 * 1000, "");
    const row = Object.assign({ values: values }, logic.windowRows(values).find(r => r.source === "vgs"));
    same({ updatable: row.updatable, badgeTone: row.badgeTone }, want, name);
    assert.equal(Object.hasOwn(row, "secondary"), false, name);
    assert.equal(row.detail !== "", note?.kind === "installHelper" || note?.kind === "reason" || count === null, name + ": row-specific information has its detail");
    assert.equal(row.lines.length, count !== null && status.behind === true ? 1 : 0, name);
    const snapshotText = "Makes a snapshot first if Snapper or Timeshift is set up.";
    const auto = logic.windowRows(values, "auto").find(r => r.source === "vgs");
    const off = logic.windowRows(values, "off").find(r => r.source === "vgs");
    assert.equal(auto.detail.includes(snapshotText), want.updatable && status.package === "vgshell-git", name + ": Automatic explains when the update takes a snapshot");
    assert.equal(off.detail, row.detail, name + ": Off adds no snapshot detail");
    seen[name] = row;
  }
  // Each reason and a failed check read apart from an update and from up
  // to date.
  const update = seen["vgshell-git behind with a helper rebuilds"];
  const setup = seen["vgshell-git behind without a helper installs one"];
  assert.notEqual(setup.actionText, update.actionText, "helper setup names its own action");
  same(logic.tuiRequest("source", setup.source), { name: "update-source", args: ["vgs"] }, "helper setup uses the existing floating TUI");
  same([setup.values.pending, logic.widgetView(setup.values, true).hidden], [1, false], "helper setup counts as an available update");
  assert.equal(setup.detail, "To update, VGS needs paru or yay. The update window asks for your password if needed.",
    "helper setup explains its own requirements");
  const unreached = seen["a compare GitHub cannot answer"];
  // The `aurCommand` setting is read when the service publishes, not in the
  // snapshot. Each row: [name, package, aurCommand, published reason].
  const helperless = Object.assign({}, git, { behind: true, step: "none", reason: "no-aur-helper" });
  const reasonDetail = { "package-manager": seen["the release package updates with the system"].detail, "no-aur-helper": seen["the release package without a helper"].detail };
  for (const [name, pkg, aurCommand, reason] of [
    ["the release package with no helper and no AUR command", "vgshell", "", "no-aur-helper"],
    ["a blank AUR command runs nothing", "vgshell", " \t", "no-aur-helper"],
    ["the release package updates through the AUR command", "vgshell", "aur sync -u", "package-manager"],
    ["vgshell-git under an AUR command still needs a helper", "vgshell-git", "aur sync -u", "no-aur-helper"]
  ]) {
    const snapshot = probeSnapshot(logic, { pkg: probe([]), self: probe(Object.assign({}, helperless, { package: pkg })), plugins: probe([]), themes: probe([]) }, now);
    same(snapshot.sources.find(s => s.source === "vgs").note, { kind: "reason", reason: "no-aur-helper" }, name + ": the snapshot keeps the status's reason");
    const values = logic.publishValues(logic.parseSnapshotText(JSON.stringify(snapshot)).snapshot, false, now, 6 * 60 * 60 * 1000, "", aurCommand);
    same(values.sources.find(s => s.source === "vgs").note, { kind: "reason", reason }, name);
    const row = logic.windowRows(values).find(r => r.source === "vgs");
    same([row.detail, row.updatable], [reasonDetail[reason], false], name + ": the window row");
  }
  // A release package reads behind from GitHub's latest release, which its
  // package manager may not offer yet: the text promises no time.
  assert.equal(seen["the release package updates with the system"].detail, "Your package manager may not have it yet. Update all installs it as soon as it does.");
  assert.equal(unreached.detail, logic.errorText(unanswered.error, true), "a compare GitHub cannot answer names its cause");
  // A behind tree no step here installs names the new version in the
  // summary, though it counts none; up to date is the control.
  for (const name of ["the release package without a helper", "the release package updates with the system", "a Nix tree updates with its flake"]) {
    assert.equal(logic.summaryText(seen[name].values), "New VGS version", name + " summary");
    assert.equal(seen[name].values.checkState.text, "New VGS version", name + " check state");
    same(logic.widgetView(seen[name].values, true).hidden, false, name + " shows under hideWhenCurrent");
  }
  assert.equal(logic.summaryText(seen["a current package"].values), "Up to date", "a current VGS row reads up to date");
  same(logic.widgetView(seen["a current package"].values, true).hidden, true, "a current VGS row hides under hideWhenCurrent");
  assert.equal(seen["a step the status does not name"].detail, logic.errorText("unparseable self", true), "an unknown step reads unreadable");
}

// The widget and the window, from published values as the service writes
// them. Each row: [name, values, hideWhenCurrent, the widget's view].
function verifyView(logic) {
  const ok = { tone: "ok", text: "Up to date" };
  const widgetRows = [
    ["current", { pending: 0, checkState: ok, checking: false }, false, { state: "current", icon: "refresh-cw", tone: "calm", spinning: false, badge: "", badgeTone: "neutral", countLevel: "normal", hidden: false }],
    ["current hidden", { pending: 0, checkState: ok, checking: false }, true, { state: "current", icon: "refresh-cw", tone: "calm", spinning: false, badge: "", badgeTone: "neutral", countLevel: "normal", hidden: true }],
    ["pending", { pending: 7, checkState: { tone: "ok", text: "Updates available" }, checking: false }, true, { state: "pending", icon: "refresh-cw", tone: "accent", spinning: false, badge: "7", badgeTone: "accent", countLevel: "normal", hidden: false }],
    ["a new VGS version no step installs", { pending: 0, checkState: ok, checking: false, sources: [{ source: "vgs", count: 0, note: { kind: "reason", reason: "nix" } }] }, true, { state: "newVersion", icon: "refresh-cw", tone: "accent", spinning: false, badge: "", badgeTone: "accent", countLevel: "normal", hidden: false }],
    ["a VGS row with no note", { pending: 0, checkState: ok, checking: false, sources: [{ source: "vgs", count: 0, note: null }] }, true, { state: "current", icon: "refresh-cw", tone: "calm", spinning: false, badge: "", badgeTone: "neutral", countLevel: "normal", hidden: true }],
    ["pending past the badge", { pending: 150, checkState: { tone: "ok", text: "Updates available" } }, false, { state: "pending", icon: "refresh-cw", tone: "accent", spinning: false, badge: "150", badgeTone: "accent", countLevel: "normal", hidden: false }],
    ["failed source", { pending: 3, checkState: { tone: "warning", text: "AUR: exit=1 network down" }, checking: false }, true, { state: "attention", icon: "triangle-alert", tone: "warning", spinning: false, badge: "3", badgeTone: "warning", countLevel: "warning", hidden: false }],
    ["failed check", { pending: 0, checkState: { tone: "danger", text: "exit=2 lock" }, checking: false }, true, { state: "attention", icon: "triangle-alert", tone: "warning", spinning: false, badge: "", badgeTone: "warning", countLevel: "warning", hidden: false }],
    ["stale", { pending: 0, checkState: { tone: "warning", text: "Check stale" }, checking: false }, true, { state: "attention", icon: "triangle-alert", tone: "warning", spinning: false, badge: "", badgeTone: "warning", countLevel: "warning", hidden: false }],
    ["checking", { pending: 2, checkState: { tone: "info", text: "Checking" }, checking: true }, true, { state: "checking", icon: "refresh-cw", tone: "calm", spinning: true, badge: "", badgeTone: "accent", countLevel: "normal", hidden: false }],
    ["not checked", { checkState: { tone: "info", text: "Not checked" }, checking: false }, true, { state: "unchecked", icon: "circle-dashed", tone: "calm", spinning: false, badge: "", badgeTone: "neutral", countLevel: "normal", hidden: false }],
    ["nothing published", {}, true, { state: "unchecked", icon: "circle-dashed", tone: "calm", spinning: false, badge: "", badgeTone: "neutral", countLevel: "normal", hidden: false }]
  ];
  for (const [name, values, hide, want] of widgetRows) same(logic.widgetView(values, hide), want, "widget " + name);
  assert.throws(() => logic.widgetView({ checkState: { tone: "loud", text: "x" } }, false), /checkState tone "loud"/);

  // NetworkManager's Connectivity through the shared reader's one-shot
  // JSON, its state decided by the reader's one rule: [name, exit, stdout,
  // admission]. NONE and PORTAL skip the check; LIMITED is how px13 read
  // NetworkManager's probe blocked by a VPN firewall while a fetch of the
  // same URL answered, so it runs the check.
  const ok0 = { code: 0, status: 0 };
  const read = value => JSON.stringify({ connectivity: value, state: Connectivity.connectivityState(value) });
  for (const [name, done, text, want] of [
    ["unknown", ok0, read(0), "unavailable"],
    ["none", ok0, read(1), "offline"],
    ["portal", ok0, read(2), "offline"],
    ["limited, behind a VPN firewall", ok0, read(3), "online"],
    ["full", ok0, read(4), "online"],
    ["unread connectivity", ok0, read(null), "unavailable"],
    ["a reading with no state", ok0, '{"connectivity":4}', "unavailable"],
    ["a helper that failed", { code: 1, status: 0 }, read(4), "unavailable"],
    ["a helper that never ran", null, "", "unavailable"],
    ["unparseable output", ok0, "not json", "unavailable"],
    ["empty output", ok0, "", "unavailable"]
  ]) assert.equal(logic.connectivityAdmission(done, text), want, "connectivity: " + name);

  // A whole check that reached none of its servers is a failed check:
  // [name, rows, plugin and theme outdated lists, unreached]. Every source
  // that asked a server must have failed with a reach cause, a connection
  // failure or a timeout; a source that asked none is left out. A row is
  // [source, error], answered when error is null; the outdated lists are
  // `vgshell plugin|theme outdated --json`'s, as the check's probes read them.
  const reachRow = ([source, error]) => ({ source, label: source, count: error === null ? 0 : null, packages: [], checkedAt: 1, note: null, error });
  const aurDown = ["aur", "exit=1 stderr=error: error sending request for url (https://aur.archlinux.org/rpc)"];
  const pacmanDown = ["pacman", "exit=1 stderr==> ERROR: Cannot fetch updates"];
  const vgsDown = ["vgs", "compare=unreachable url=https://api.github.com/repos/x/y/compare/a...b"];
  const fetched = { id: "acme.clock", behind: 0, head: "a".repeat(40), upstream: "a".repeat(40), error: null };
  const symlinked = { id: "acme.copy", behind: null, head: null, upstream: null, error: "symlink=/home/u/src/acme.copy" };
  const handMade = { id: "acme.made", behind: null, head: null, upstream: null, error: "not-a-checkout=/home/u/.config/vgshell/plugins/acme.made" };
  const catalogTheme = { id: "nord", behind: 0, head: "b".repeat(64), upstream: "b".repeat(64), error: null };
  for (const [name, rows, lists, want] of [
    ["every source unreachable", [pacmanDown, aurDown, ["flatpak", "timeout=120"]], null, true],
    ["one source answered", [["pacman", "fetch=failed"], ["aur", null]], null, false],
    ["a source failed for another cause", [["pacman", "fetch=failed"], ["aur", "helper-missing=checkupdates"]], null, false],
    ["a source with an unknown failure", [["pacman", "fetch=failed"], ["aur", "exit=1 network down"]], null, false],
    ["no sources", [], null, false],
    ["a stock install: no plugin or theme installed", [pacmanDown, aurDown, vgsDown, ["plugins", null], ["themes", null]], { plugins: [], themes: [] }, true],
    ["plugins copied or linked, a catalog theme", [pacmanDown, vgsDown, ["plugins", null], ["themes", null]], { plugins: [symlinked, handMade], themes: [catalogTheme] }, true],
    ["a plugin checkout answered its fetch", [pacmanDown, vgsDown, ["plugins", null], ["themes", null]], { plugins: [symlinked, fetched], themes: [] }, false],
    ["a package source with no query", [["nix", "skipped=no-check"], vgsDown, ["plugins", null], ["themes", null]], { plugins: [], themes: [] }, true],
    ["no source asked a server", [["nix", "skipped=no-check"], ["plugins", null], ["themes", null]], { plugins: [], themes: [] }, false]
  ]) {
    const outdated = lists === null ? {} : { plugins: probe(lists.plugins), themes: probe(lists.themes) };
    assert.equal(logic.unreachedCheck(rows.map(reachRow), outdated), want, "unreached: " + name);
  }
  same(logic.checkState(null, false, 0, 0, "exit=1 updates-check: refused: " + logic.UNREACHED_CHECK).hint, logic.errorText("fetch=failed"),
    "an unreached check reads as a connection failure");


  const old = { checkedAt: 0, sources: [], error: null };
  const oldState = logic.checkState(old, false, 13, 6, "");
  const failedState = logic.checkState(null, false, 0, 0, "timeout=120");
  // rows: [values, the short summary, the window heading when it differs]
  const summaryRows = [
    [{ pending: 0, checkState: ok }, "Up to date"],
    [{ pending: 1, checkState: ok, sources: [{ source: "pacman", count: 1 }] }, "1 update"],
    [{ pending: 7, checkState: ok, sources: [{ source: "pacman", count: 7 }] }, "7 updates"],
    [{ pending: 0, checkState: ok, sources: [{ source: "vgs", count: 0, note: { kind: "reason", reason: "nix" } }] }, "New VGS version", "1 update"],
    [{ pending: 2, checkState: ok, sources: [{ source: "pacman", count: 2 }, { source: "vgs", count: 0, note: { kind: "reason", reason: "nix" } }] }, "2 updates", "3 updates"],
    [{ pending: 7, checkState: { tone: "warning", text: "Check stale" } }, "Check stale", "Not checked yet"],
    [{ pending: 7, lastCheck: 0, checkState: oldState, sources: [{ source: "pacman", count: 7 }] }, "Last check is old", "7 updates"],
    [{ checkState: failedState }, "Update check timed out", "Not checked yet"],
    [{ pending: 7, lastCheck: 0, admission: "offline", checkState: ok, sources: [{ source: "pacman", count: 7 }] }, "No internet connection", "7 updates"],
    [{ lastCheck: 0, admission: "unavailable", checkState: ok, sources: [] }, "Could not check internet access", "0 updates"],
    [{ checking: true }, "Checking for updates"],
    [{}, "Not checked yet"]
  ];
  for (const [values, want, heading = want] of summaryRows) {
    assert.equal(logic.summaryText(values), want);
    // The window counts the builds named by its chips; the widget counts
    // pending work. A check that did not finish keeps the last known total.
    assert.equal(logic.windowSummaryText(values), heading);
    const notice = logic.windowNotice(values);
    assert.equal(notice === null, logic.widgetView(values, false).state !== "attention", "only a check that did not finish has a banner: " + want);
  }
  const waitBeforeRefresh = /\bwait\b[^.]*\b(?:an|one|1) hour\b.*\bRefresh\b/i;
  for (const [name, reason, rateLimited] of [
    ["a failed check", "timeout=120", false],
    ["GitHub's limit", "compare=http status=429 url=u", true]
  ]) {
    const checkState = logic.checkState(null, false, 0, 0, reason);
    const notice = logic.windowNotice({ checkState });
    assert.equal(checkState.tone, "danger", name + ": the whole check failed");
    same([notice.tone, notice.title], ["danger", logic.summaryText({ checkState })], name + ": the banner leads with the tooltip's short cause");
    assert.match(checkState.hint, settingsRefreshPath, name + ": Settings tells the user where to refresh");
    assert.match(notice.text, /\bRefresh\b/, name + ": the banner points to the window's Refresh control");
    assert.doesNotMatch(notice.text, /\bOpen\b/, name + ": the banner names no Open action");
    if (rateLimited) {
      assert.match(checkState.hint, waitBeforeRefresh, name + ": Settings keeps the wait before Refresh");
      assert.match(notice.text, waitBeforeRefresh, name + ": the banner keeps the wait before Refresh");
    } else {
      assert.doesNotMatch(notice.text, /\bwait\b.*\bRefresh\b/i, name + ": a timeout offers an immediate retry");
    }
  }
  const oldNotice = logic.windowNotice({ checkState: oldState });
  assert.equal(oldNotice.tone, "warning", "an old check limits updates");
  assert.doesNotMatch(oldNotice.text, /\bOpen\b/, "an old check's banner names no Open button");
  for (const admission of ["offline", "unavailable"]) {
    const notice = logic.windowNotice({ admission, lastCheck: 0, checkState: ok });
    same([notice.tone, notice.title], ["warning", logic.summaryText({ admission })], admission + ": the banner leads with the tooltip's short cause");
    assert.match(notice.text, /\bRefresh\b/, admission + ": the banner points to Refresh");
  }
  assert.throws(() => logic.windowNotice({ checkState: { tone: "danger", text: "Failed", hint: "a hint from no table row" } }), /unknown check hint/);

  const now = new Date(2026, 8, 29, 14, 30).getTime();
  const today = new Date(2026, 8, 29, 14, 2).getTime();
  const yesterday = new Date(2026, 8, 28, 23, 59).getTime();
  const when = Timestamp.text;
  assert.equal(logic.checkedText(today, now, when), "Checked 28m ago");
  assert.equal(logic.checkedText(yesterday, now, when), "Checked Mon 28 Sep, 23:59");
  assert.equal(logic.checkedText(undefined, now, when), "Never checked");
  // The flyout's heading is the product result requested by VGS-2587.
  for (const [pending, summary] of [[7, "7 updates"], [0, "Up to date"]]) {
    const values = { pending, lastCheck: today, checkState: ok, sources: [{ source: "pacman", count: pending }] };
    assert.equal(logic.windowSummaryText(values, now, when), summary + " · 28m ago");
    assert.equal(logic.windowSummaryText(Object.assign({}, values, { checking: true }), now, when), "Checking for updates");
    assert.equal(logic.windowSummaryText(Object.assign({}, values, { admission: "offline" }), now, when), pending + " updates · 28m ago",
      "offline keeps the last known total and time; the banner says why");
    assert.equal(logic.widgetTooltip(values, now, when).title, summary);
  }

  const sources = [
    { source: "pacman", label: "System", count: 2, packages: [{ name: "linux", old: "6.1", new: "6.2" }, { name: "mesa", old: null, new: "25.2" }], checkedAt: today, error: null, more: 3 },
    { source: "aur", label: "AUR", count: null, packages: [], checkedAt: null, error: "exit=1 network down", more: 0 },
    { source: "flatpak", label: "Flatpak", count: 0, packages: [], checkedAt: today, error: null, more: 0 },
    { source: "plugins", label: "Plugins", count: 1, packages: [{ name: "acme.one", old: "a".repeat(40), new: "b".repeat(40), behind: 2 }], checkedAt: today, error: "bad: fetch=bad", more: 0 },
    { source: "later", label: "later", count: 1, packages: [{ name: "x", old: null, new: null }], checkedAt: today, error: null, more: 0 }
  ];
  const values = { pending: 4, lastCheck: today, checkState: { tone: "warning", text: "AUR: exit=1 network down" }, checking: false, sources };
  same(logic.widgetTooltip(values, now, when), {
    title: "AUR: exit=1 network down",
    details: [
      { label: "System", value: 2 },
      { label: "AUR", value: "check failed" },
      { label: "Flatpak", value: 0 },
      { label: "Plugins", value: 1 },
      { label: "later", value: 1 },
      { secondary: "Checked 28m ago" }
    ]
  });
  same(logic.widgetTooltip({}, now, when), { title: "Not checked yet", details: [{ secondary: "Never checked" }] });
  const timeoutRows = [sources[0], { source: "vgs", label: "VGS", count: null, error: "compare=timeout" }];
  const timeoutState = logic.checkState({ checkedAt: today, sources: timeoutRows, error: null }, false, now, 0, "");
  same(logic.widgetTooltip({ sources: timeoutRows, lastCheck: today, checkState: timeoutState }, now, when), {
    title: "Update check timed out",
    details: [
      { label: "System", value: 2 },
      { label: "VGS", value: "check failed" },
      { secondary: "Checked 28m ago" }
    ]
  });
  // A whole check that failed, or an offline one, reads in the shared
  // tooltip order: the short cause, the counts, the check time.
  for (const extra of [{ checkState: logic.checkState(null, false, 0, 0, "timeout=120") }, { checkState: ok, admission: "offline" }]) {
    const tip = logic.widgetTooltip(Object.assign({ sources: [sources[0]], lastCheck: today }, extra), now, when);
    same(tip, { title: logic.summaryText(extra), details: [{ label: "System", value: 2 }, { secondary: "Last checked 28m ago" }] },
      "a failed or offline check's tooltip adds no line before its counts");
  }
  same(logic.windowRows(values).map(row => { const made = Object.assign({}, row); delete made.spinning; return made; }), [
    { key: "pacman", source: "pacman", label: "System", icon: "package", badge: "2", badgeTone: "accent", updatable: true, detail: "", lines: ["linux 6.1 → 6.2", "mesa → 25.2"], more: "+3 more" },
    { key: "aur", source: "aur", label: "AUR", icon: "package-open", badge: "Failed", badgeTone: "warning", updatable: false, detail: logic.errorText(sources[1].error, true), lines: [], more: "" },
    { key: "flatpak", source: "flatpak", label: "Flatpak", icon: "boxes", badge: "0", badgeTone: "neutral", updatable: false, detail: "", lines: [], more: "" },
    { key: "plugins", source: "plugins", label: "Plugins", icon: "puzzle", badge: "1", badgeTone: "warning", updatable: true, detail: logic.errorText(sources[3].error, true), lines: ["acme.one: 2 commits behind"], more: "" },
    { key: "later", source: "later", label: "later", icon: "package", badge: "1", badgeTone: "accent", updatable: true, detail: "", lines: ["x"], more: "" }
  ]);
  same(logic.windowRows({}), []);
  same(logic.windowRows({ sources: [{ source: "pacman", count: 150, packages: [], checkedAt: today, error: null, more: 0 }] })[0].badge, "99+",
    "a source's count past the badge reads 99+");
  for (const [source, pkg, line] of [
    ["aur", { name: "kendex-git", old: "1:r1621.bf9bed514-1", new: "latest-commit" }, "kendex-git 1:r1621.bf9bed514-1 → newest version"],
    ["vgs", { name: "vgshell-git", old: "abc123", new: "def456" }, "vgshell-git abc123 → newest version"],
    ["pacman", { name: "another-git", old: null, new: "r10.abc-1" }, "another-git → newest version"],
    ["aur", { name: "release", old: "1", new: "2" }, "release 1 → 2"],
    ["aur", { name: "tool-git-extra", old: "1", new: "2" }, "tool-git-extra 1 → 2"],
    ["aur", { name: "unknown-git", old: "1", new: null }, "unknown-git"]
  ]) {
    const value = { sources: [{ source, count: 1, packages: [pkg], checkedAt: today, error: null }] };
    const raw = JSON.stringify(value);
    same(logic.windowRows(value)[0].lines, [line]);
    assert.equal(JSON.stringify(value), raw, "display formatting preserves the raw package versions");
  }
  // Under a failed source, the banner repeats no row and counts the
  // sources that could not be checked: here AUR and Plugins.
  const failedSource = Object.assign({}, values, { checkState: { tone: "warning", text: "AUR failed", hint: logic.errorText(sources[1].error) } });
  const banner = logic.windowNotice(failedSource);
  for (const row of logic.windowRows(failedSource)) assert.ok(!(banner.title + banner.text).includes(row.detail) || row.detail === "", "the banner repeats no row: " + row.key);
  assert.notEqual(banner.title, logic.windowNotice(Object.assign({}, failedSource, { sources: sources.slice(0, 2) })).title, "the banner counts the failed sources");
  assert.match(banner.title, /^2 /, "the banner counts the failed sources");
  assert.equal(banner.tone, "warning", "a failed source limits updates");
  assert.match(banner.text, /Refresh/, "the failed-source banner offers the next step");

  same(logic.tuiRequest("all"), { name: "update", args: [] });
  same(logic.tuiRequest("source", "aur"), { name: "update-source", args: ["aur"] });
  same(logic.tuiRequest("log"), { name: "log", args: [] });
  assert.throws(() => logic.tuiRequest("source", ""), /needs a source/);
  assert.throws(() => logic.tuiRequest("everything"), /is not one of all, source, log/);
  same(["ok", "started", "queued", "refused: tui=update reason=busy"].map(logic.replyLine), ["", "", "", ""]);
  assert.equal(logic.replyLine("refused: tui=update reason=launcher-missing"), "The setup window could not open. VGS is missing its terminal launcher, xdg-terminal-exec. Reinstall VGS to restore it.");
  assert.equal(logic.replyLine("refused: tui=update reason=launcher-failed"), "VGS could not open the update action. Try again.");

  // The reboot question reads the distribution's reboot hook and applies
  // its script's conditions: [name, hook, changes, running kernel, mounted
  // file systems, the packages a reboot needs].
  const up = names => names.map(name => ({ operation: "Upgrade", name }));
  const rebootRows = [
    ["the running kernel", REBOOT_HOOK, up(["linux-cachyos"]), "linux-cachyos", [], ["linux-cachyos"]],
    ["another kernel, as the script's other branch", REBOOT_HOOK, up(["linux-lts"]), "linux-cachyos", [], ["linux-lts"]],
    ["nvidia beside linux-cachyos", REBOOT_HOOK, up(["nvidia"]), "linux-cachyos", [], []],
    ["nvidia beside linux", REBOOT_HOOK, up(["nvidia"]), "linux", [], ["nvidia"]],
    ["nvidia-lts beside linux", REBOOT_HOOK, up(["nvidia-lts"]), "linux", [], []],
    ["nvidia-lts beside linux-lts", REBOOT_HOOK, up(["nvidia-lts"]), "linux-lts", [], ["nvidia-lts"]],
    ["linux-cachyos-nvidia beside linux-cachyos-lts", REBOOT_HOOK, up(["linux-cachyos-nvidia-open"]), "linux-cachyos-lts", [], ["linux-cachyos-nvidia-open"]],
    ["linux-cachyos-nvidia beside linux-zen", REBOOT_HOOK, up(["linux-cachyos-nvidia-open"]), "linux-zen", [], []],
    ["btrfs-progs with no btrfs mounted", REBOOT_HOOK, up(["btrfs-progs"]), "linux-cachyos", ["ext4", "tmpfs"], []],
    ["btrfs-progs with btrfs mounted", REBOOT_HOOK, up(["btrfs-progs"]), "linux-cachyos", ["btrfs"], ["btrfs-progs"]],
    ["xfsprogs with no xfs mounted", REBOOT_HOOK, up(["xfsprogs"]), "linux-cachyos", ["btrfs"], []],
    ["xfsprogs with xfs mounted", REBOOT_HOOK, up(["xfsprogs"]), "linux-cachyos", ["xfs"], ["xfsprogs"]],
    ["e2fsprogs with no ext4 mounted", REBOOT_HOOK, up(["e2fsprogs"]), "linux-cachyos", ["btrfs"], []],
    ["e2fsprogs with ext4 mounted", REBOOT_HOOK, up(["e2fsprogs"]), "linux-cachyos", ["ext4"], ["e2fsprogs"]],
    ["mesa", REBOOT_HOOK, up(["mesa"]), "linux-cachyos", [], ["mesa"]],
    ["firefox", REBOOT_HOOK, up(["firefox"]), "linux-cachyos", [], []],
    ["globbed targets, in the run's order", REBOOT_HOOK, up(["systemd-libs", "linux-headers", "nvidia-470xx", "mesa-utils", "xf86-video-amdgpu"]), "linux-cachyos", [], ["systemd-libs", "nvidia-470xx", "xf86-video-amdgpu"]],
    ["a new package under an Upgrade trigger", REBOOT_HOOK, [{ operation: "Install", name: "linux-lts" }], "linux-cachyos", [], []],
    ["no hook", null, up(["linux-cachyos", "mesa"]), "linux-cachyos", [], []],
    ["an Install trigger", "[Trigger]\nOperation = Install\nType = Package\nTarget = linux*\n", [{ operation: "Install", name: "linux-lts" }, { operation: "Upgrade", name: "linux" }], "linux", [], ["linux-lts"]],
    ["the last matching target decides", "[Trigger]\nOperation = Upgrade\nType = Package\nTarget = linux*\nTarget = !linux-*-headers\n", up(["linux-zen", "linux-zen-headers"]), "linux", [], ["linux-zen"]],
    ["a Path trigger names no package", "[Trigger]\nOperation = Upgrade\nType = Path\nTarget = linux\n", up(["linux"]), "linux", [], []],
    ["an action section names no target", "[Action]\nOperation = Upgrade\nTarget = linux\n", up(["linux"]), "linux", [], []]
  ];
  for (const [name, hook, changes, kernel, mounted, want] of rebootRows) same(logic.rebootPackages(hook, changes, kernel, mounted), want, "reboot: " + name);
  // [pattern, name, matches]: fnmatch(3) as alpm matches a Target.
  const globRows = [
    ["linux-cachyos*", "linux-cachyos-lts", true], ["linux-cachyos*", "linux-zen", false],
    ["nvidia-*xx", "nvidia-470xx", true], ["nvidia-?70xx", "nvidia-470xx", true], ["nvidia-?xx", "nvidia-470xx", false],
    ["xf86-video-[ai]*", "xf86-video-intel", true], ["xf86-video-[!ai]*", "xf86-video-intel", false], ["xf86-video-[^ai]*", "xf86-video-nouveau", true],
    ["lib\\*", "lib*", true], ["lib\\*", "libx", false], ["a.b", "axb", false], ["a+", "aa", false]
  ];
  for (const [pattern, name, want] of globRows) assert.equal(logic.globMatch(pattern, name), want, "glob: " + pattern + " " + name);
  // [/proc/version text, the running kernel's package]
  const kernelRows = [
    ["Linux version 7.2.9-1-cachyos (linux-cachyos@cachyos) (clang version 23.1.1, LLD 23.1.1) #1 SMP PREEMPT_DYNAMIC Sat, 03 Oct 2026 14:14:24 +0000", "linux-cachyos"],
    ["Linux version 6.10.3-arch1-1 (linux@archlinux) (gcc (GCC) 14.2.1 20240805, GNU ld (GNU Binutils) 2.43.0) #1 SMP PREEMPT_DYNAMIC", "linux"],
    ["Linux version 6.1.0", ""]
  ];
  for (const [text, want] of kernelRows) assert.equal(logic.kernelPackage(text), want, "kernel: " + text);
  // [the reboot-notice step, the rebootNotice status value]
  const noticeRows = [
    [{ state: "absent", reason: "hook-missing" }, { hidden: true }],
    [undefined, { hidden: true }],
    [{ state: "needed", reason: "notice-on" }, { tone: "info", text: "CachyOS and VGS", action: "vgsOnly" }],
    [{ state: "ready", reason: "notice-off" }, { tone: "ok", text: "VGS only", action: "both" }],
    [{ state: "denied", reason: "foreign-file" }, { hidden: true }],
    [{ state: "denied", reason: "foreign-link" }, { hidden: true }],
    [{ state: "unknown", reason: "probe-failed" }, null],
    [null, { hidden: true }]
  ];
  for (const [step, want] of noticeRows) {
    const value = logic.rebootNoticeValue(step);
    if (want !== null) same(value, want, "reboot notice: " + JSON.stringify(step));
    else same([value.hidden, value.action], [undefined, undefined], "reboot notice offers nothing: " + JSON.stringify(step));
  }
  same(logic.statusWrites({}, { rebootNotice: { hidden: true } }), [{ key: "rebootNotice", value: { hidden: true } }]);
  same(logic.statusWrites({}, { rebootNotices: [] }), [{ key: "rebootNotices", value: [] }]);
  // [the rebootNotice status value, the Reboot notice setting's choices]
  const both = { label: "CachyOS and VGS", value: "both" };
  const vgsOnly = { label: logic.REBOOT_NOTICE_LABELS.vgsOnly, value: "vgsOnly" };
  const choiceRows = [
    [{ tone: "info", text: "CachyOS and VGS", action: "vgsOnly" }, [both, vgsOnly]],
    [{ tone: "ok", text: "VGS only", action: "both" }, [vgsOnly, both]],
    [{ hidden: true }, []],
    [{ tone: "warning", text: "Not set by VGS" }, []],
    [null, []]
  ];
  for (const [value, want] of choiceRows) same(logic.rebootNoticeChoices(value), want, "reboot notice choices: " + JSON.stringify(value));
  // [the setting, the rebootNotice status value, whether it asks for the value's change]
  const requestRows = [
    ["vgsOnly", { tone: "info", text: "CachyOS and VGS", action: "vgsOnly" }, true],
    ["both", { tone: "ok", text: "VGS only", action: "both" }, true],
    ["both", { tone: "info", text: "CachyOS and VGS", action: "vgsOnly" }, false],
    ["vgsOnly", { tone: "ok", text: "VGS only", action: "both" }, false],
    ["", { tone: "info", text: "CachyOS and VGS", action: "vgsOnly" }, false],
    ["vgsOnly", { tone: "warning", text: "Not set by VGS" }, false],
    ["vgsOnly", { hidden: true }, false],
    ["vgsOnly", undefined, false]
  ];
  for (const [request, value, want] of requestRows) assert.equal(logic.rebootNoticeRequested(request, value), want, "reboot notice request: " + request + " " + JSON.stringify(value));
  for (const state of [undefined, "needed", "absent", "ready", "denied", "unknown"]) {
    for (const answered of [false, true]) {
      assert.equal(logic.offerRebootNotice(state === undefined ? undefined : { state }, answered),
        state === "needed" && !answered, "offer state: " + JSON.stringify([state, answered]));
    }
  }
  verifyNoticeOwner(logic);
}

function verifyNoticeOwner(logic) {
  for (const step of [undefined, null, { state: "absent" }, { state: "needed" }, { state: "ready" }, { state: "unknown" },
    { state: "denied", reason: "foreign-file" }, { state: "denied", reason: "foreign-link" }]) {
    const value = logic.rebootNoticeOwnerValue(step);
    if (!step || step.state !== "denied") {
      same(value, { hidden: true });
      continue;
    }
    assert.equal(value.hidden, undefined);
    assert.equal(value.tone, "warning");
    assert.ok(value.text.length > 0);
    assert.equal(value.action, undefined, "the foreign hook offers no action");
    assert.ok(value.hint.includes("CachyOS"));
    assert.ok(!value.hint.includes("/etc/pacman.d/hooks"));
    same(logic.rebootNoticeChoices(logic.rebootNoticeValue(step)), [], "a denied hook offers no Settings choice");
    same(logic.statusWrites({}, { rebootNoticeOwner: value }), [{ key: "rebootNoticeOwner", value: value }]);
  }
}

verify(load(file, commons));

const probeScratch = fs.mkdtempSync(path.join(os.tmpdir(), "test-updates-probe-errors-"));
try {
  const source = fs.readFileSync(file, "utf8");
  const needle = "/fetch|remote|unreachable|could not resolve host|error sending request for url/i";
  assert.equal(source.split(needle).length - 1, 1, "the transport pattern occurs once");
  const mutant = path.join(probeScratch, "UpdatesLogic.js");
  fs.writeFileSync(mutant, source.replace(needle, "/fetch|remote|unreachable/"));
  assert.throws(() => verifyProbeErrors(load(mutant, commons)), assert.AssertionError,
    "the old classifier cannot explain paru transport failures");
} finally {
  fs.rmSync(probeScratch, { recursive: true, force: true });
}

const controls = [
  ["the normal unreadable Off case offers no removal", 'enabled || grant === "active" || failed', 'true'],
  ["an interrupted grant exposes removal", 'enabled || grant === "active" || failed', 'enabled || grant === "active"'],
  ["a confirmed mismatch reaches Needs attention", 'if (matches || !(enabled ||', 'if (known || !(enabled ||'],
  ["a failed daily upgrade stays failed", 'if (value.status === "failed") return result;', 'if (false) return result;'],
  ["the Qt mismatch holds restart", 'result.restartHeld = true;', 'result.restartHeld = false;'],
  ["only a named waiting reason is shown", '["aur", "vgs", "qt-mismatch"].indexOf(pkg.reason) < 0', 'false'],
  ["an interrupted Auto update cannot inherit a previous result", "(endedRun && endedRun !== value.run)", "false"],
  ["Auto update names every known unchanged package", "else unchanged.push(pkg);", "else if (unchanged.length === 0) unchanged.push(pkg);"],
  ["Auto update keeps the package's own reason", "if (!cause) cause = pkg.result", "if (true) cause = pkg.result"],
  ["a prepared package shows its own state", "return !held[pkg.name];", "return true;"],
  ["an unread record is said", "if (outcome.unread) {", "if (false) {"],
  ["only a package to decide on offers the prompt", "if (outcome.decide) notice", "if (true) notice"],
  ["each package follows its own review", 'entry.reviewed ? "Ready to install." : ', 'prepared.reviewed ? "Ready to install." : '],
  ["Auto update bounds a long list", "Math.min(5, packages.length)", "packages.length"],
  ["access not given yet is no failure", 'row.tone = failed ? "danger" : "warning";', 'row.tone = "danger";'],
  ["the access stands in one place", 'return { step: row, reading: { hidden: true } };', 'return { step: row, reading: row };'],
  ["Auto update left off asks for nothing", 'if (matches && !failed && !enabled) return quiet({ hidden: true });', 'if (matches && !failed && !enabled) return { step: { tone: "warning", text: "Not allowed" }, reading: { hidden: true } };'],
  ["mise failure keeps its reason", 'var cause = step.cause.replace(/\\s+/g, " ").trim().slice(0, 200);', 'var cause = "";'],
  ["a failed mise exit cannot read as success", 'step.status === "finished" && step.exit === 0', 'step.status === "finished"'],
  ["the scheduled minute is already past at activation", "slot.getTime() <= now", "slot.getTime() < now"],
  ["git update rows show the commit target", 'pkg.new !== null && /-git$/.test(pkg.name) ? "newest version" : pkg.new', 'pkg.new'],
  ["a missing launcher needs installation repair", 'if (/reason=launcher-missing/.test(reply))', 'if (false)'],
    ["diagnostics stay out of display text", 'function errorText(reason, causeOnly) {', 'function errorText(reason, causeOnly) { return String(reason);'],
  ["package rows count", "total += snapshot.sources[i].count;", "total += 0;"],
  ["outdated rows count once", "count += 1;", "count += behind;"],
  ["outdated packages keep behind", "behind: behind", "oldBehind: behind"],
  ["check failure wins state", "if (checkFailure !== null && checkFailure !== undefined && checkFailure !== \"\") return { tone: \"danger\", text: \"Failed\", hint: errorText(checkFailure) };", "if (false) return { tone: \"danger\", text: \"\" };"],
  ["status writes skip unchanged", "if (!hasOwn(before, key) || !sameJson(before[key], next[key])) out.push({ key: key, value: clone(next[key]) });", "out.push({ key: key, value: clone(next[key]) });"],
  ["failure retry uses short delay", "failedAt + RETRY_AFTER_FAILURE_MS - now", "failedAt + interval - now"],
  ["proc stat btime is parsed as milliseconds", "if (m !== null) return Number(m[1]) * 1000;", "if (false) return Number(m[1]) * 1000;"],
  ["a pre-boot snapshot is due now", "if (snapshotBeforeBoot(snapshot, bootedAt)) return 0;", "if (false) return 0;"],
  ["only a cached snapshot is judged against boot", "snapshot !== null && snapshot.cached === true && typeof bootedAt", "snapshot !== null && typeof bootedAt"],
  ["a failed package probe is one packages row", "if (!parsed.ok) return [sourceRow(\"packages\", null, [], null, parsed.error)];", "if (!parsed.ok) return [];"],
  ["published packages are bounded", "var limit = Math.min(row.packages.length, PUBLISHED_PACKAGES_PER_SOURCE_MAX);", "var limit = row.packages.length;"],
  ["published rows carry the omitted package count", "made.more = Math.max(0, row.packages.length - packages.length);", "made.more = 0;"],
  ["published package text is bounded", "return text.length > PUBLISHED_PACKAGE_TEXT_MAX ? text.slice(0, PUBLISHED_PACKAGE_TEXT_MAX) : text;", "return text;"],
  ["source errors set warning", "if (source !== null) return { tone: \"warning\", text: ((source.label || source.source) + \" failed\").slice(0, 200), hint: errorText(source.error) };", "if (false) return { tone: \"warning\", text: \"\" };"] ,
  ["a failed source names what to do", "text: ((source.label || source.source) + \" failed\").slice(0, 200), hint: errorText(source.error) };", "text: ((source.label || source.source) + \" failed\").slice(0, 200) };"],
  ["a stale check names what to do", "text: \"Last check is old\", hint:", "text: \"Last check is old\", oldHint:"],
  ["the attention summary reads the short cause", "return check.hint !== undefined ? checkHintRow(check.hint)[2] : String(check.text);", "return String(check.text);"],
  ["stale after twice the interval", "now - snapshot.checkedAt >= 2 * intervalMs", "now - snapshot.checkedAt > 3 * intervalMs"],
  ["a stale snapshot sets no stale timer", "return delay > 0 ? delay : null;", "return Math.max(0, delay);"],
  ["the timer wakes when the snapshot turns stale", "return delay > 0 ? delay : null;", "return null;"],
  ["TUI endedAt advances", "if (next.endedAt > prior.endedAt) return true;", "if (false) return true;"],
  ["a running record that goes ends no run", "if (next.endedAt > prior.endedAt) return true;", "if (next.endedAt > prior.endedAt || prior.running === true) return true;"],
  ["outdated error makes a source error", "if (!UNTRACKED_REFUSAL.test(String(row.error))) errors.push(row.id + \": \" + row.error);", "count += 0;"],
  ["an untracked directory is not a source error", "var UNTRACKED_REFUSAL = /^(not-a-checkout|symlink)=/;", "var UNTRACKED_REFUSAL = /^$never/;"],
  ["a hand-linked directory is not a source error", "var UNTRACKED_REFUSAL = /^(not-a-checkout|symlink)=/;", "var UNTRACKED_REFUSAL = /^not-a-checkout=/;"],
  ["one failing checkout keeps the others' count", "return sourceRow(source, count, packages, checkedAt, errors.length > 0 ? errors.join(\"; \") : null);", "return sourceRow(source, errors.length > 0 ? null : count, packages, checkedAt, errors.length > 0 ? errors.join(\"; \") : null);"],
  ["only a current widget hides", "hidden: hideWhenCurrent === true && state === \"current\"", "hidden: hideWhenCurrent === true && state !== \"checking\""],
  ["a warning or danger check draws attention", "case \"danger\": return \"attention\";", "case \"danger\": return \"current\";"],
  ["a running check spins", "if (v.checking === true) return \"checking\";", "if (false) return \"checking\";"],
  ["a completed source stops spinning before the next source answers", "var spinning = v.checking === true && row.checking === true;", "var spinning = v.checking === true;"],
  ["pending needs a count", 'if (pendingOf(v) > 0) return "pending";', 'return "pending";'],
  ["a warning count takes the normal fill", "return tone === \"warning\" ? \"warning\" : \"normal\";", "return \"normal\";"],
  ["the badge is capped", "return count > BADGE_COUNT_MAX ? BADGE_COUNT_MAX + \"+\" : String(count);", "return String(count);"],
  ["the checked line reads the shared wording at now", "return \"Checked \" + timeText(lastCheck, now);", "return \"Checked \" + timeText(lastCheck, lastCheck);"],
  ["a source with no count reads failed in the tooltip", 'var value = row.count !== null && !(row.count === 0 && row.unchecked > 0) ? row.count', 'var value = true ? row.count'],
  ["a failed source keeps its badge", "badge: failed ? \"Failed\" : badgeText(count),", "badge: badgeText(count),"],
  ["only a source with updates offers Update", 'return Object.assign(badge, { updatable: updatable, detail: updatable ? detail : "" });', 'return Object.assign(badge, { updatable: true, detail: updatable ? detail : "" });'],
  ["the VGS row discloses its automatic snapshot", 'vgs && (rebuild || step === "parts") && input.snapshotSetting === "auto"', 'vgs && (rebuild || step === "parts") && input.snapshotSetting === "off"'],
  ["a known failure cause is the row's detail", "detail: errorText(error, true) };", "detail: \"\" };"],
  ["a row's failure adds no recovery instructions", "detail: errorText(error, true) };", "detail: errorText(error) };"],
  ["the banner's ending names Refresh, not Open", "RETRY_ENDINGS[checkHintRow(check.hint)[1]].window", "RETRY_ENDINGS[checkHintRow(check.hint)[1]].hint"],
  ["an unreached check needs every source unreached", "return requesting.length > 0 && requesting.every(", "return requesting.length > 0 && requesting.some("],
  ["a timeout counts as unreached", '"Update check timed out", true],', '"Update check timed out"],'],
  ["the banner counts failed sources", 'if (check.tone === "warning" && failing.length > 0) {', "if (false) {"],
  ["a hint from no table row is refused", 'throw new Error("updates: unknown check hint "', 'return [hint, "again"]; throw new Error("updates: unknown check hint "'],
  ["an AUR command updates the release package", '&& row.packages[0].name === "vgshell" && /\\S/.test(String(aurCommand || ""))', '&& row.packages[0].name === "vgshell" && false'],
  ["vgshell-git keeps its helper reason", '&& row.packages[0].name === "vgshell" &&', "&&"],
  ["a blank AUR command runs nothing", '/\\S/.test(String(aurCommand || ""))', 'String(aurCommand || "") !== ""'],
  ["the snapshot keeps the status's reason", "var counted = behind && row.step !== \"none\" && row.step !== \"aur-upgrade\";", "var counted = behind && row.step !== \"none\" && row.step !== \"aur-upgrade\"; if (row.reason === \"no-aur-helper\" && row.package === \"vgshell\") row.reason = \"package-manager\";"],
  ["VGS counts an update only for a step that runs", "var counted = behind && row.step !== \"none\" && row.step !== \"aur-upgrade\";", "var counted = behind;"],
  ["the AUR row alone counts paru's tracked vgshell-git", "row.step !== \"none\" && row.step !== \"aur-upgrade\";", "row.step !== \"none\";"],
  ["paru's tracked vgshell-git keeps its own note", 'else if (behind && row.step === "aur-upgrade") note = { kind: "aurUpgrade" };', ""],
  ["paru's tracked vgshell-git offers Update", 'case "aurUpgrade": return Object.assign(badge, { updatable: true,', 'case "aurUpgrade": return Object.assign(badge, { updatable: false,'],
  ["the status's step and reason are narrowed", "if (!hasOwn(SELF_STEPS, row.step) || SELF_STEPS[row.step].indexOf(row.reason) < 0) return", "if (false) return"],
  ["the status's error decides the VGS row", "if (row.error !== null && row.error !== undefined) return sourceRow(\"vgs\", null, [], checkedAt, row.error);", ""],
  ["a reason makes the VGS note", "if (behind && row.reason !== null) note = { kind: \"reason\", reason: row.reason };", "if (false) note = null;"],
  ["helper setup keeps its own action through the snapshot", 'if (behind && row.step === "install-helper") note = { kind: "installHelper" };', 'if (false) note = null;'],
  ["the snapshot keeps the note", "count, row.packages, toMs(row.checkedAt), row.error, row.note, row.unchecked)", "count, row.packages, toMs(row.checkedAt), row.error, null, row.unchecked)"],
  ["the published row keeps the note", "var note = clone(row.note);", "var note = null;"],
  ["a reason alone offers no Update", "updatable: updatable, detail: SELF_REASON_TEXT[note.reason]", "updatable: true, detail: SELF_REASON_TEXT[note.reason]"],
  ["a compare of a commit GitHub lost names it", "[/\\bcompare=http status=404\\b/, ", "[/$^/, "],
  ["a 403 from GitHub reads as its limit", "[/=http status=(?:403|429)\\b/, ", "[/$^/, "],
  ["a 429 from GitHub reads as its limit", "(?:403|429)", "(?:403)"],
  ["another GitHub answer is not a connection to check", "[/=http status=/, ", "[/$^/, "],
  ["a reason note keeps the widget out of current", 'return newVersionNoted(sourcesOf(v)) ? "newVersion" : "current";', 'return "current";'],
  ["only a reason note names a new version", 'isPlainObject(row.note) && row.note.kind === "reason"', "true"],
  ["the check state names a new VGS version", 'text: newVersionNoted(snapshot.sources) ? "New VGS version" : "Up to date" };', 'text: "Up to date" };'],
  ["the summary names a new VGS version", 'case "newVersion": return "New VGS version";', 'case "newVersion": return "Up to date";'],
  ["a new VGS version draws the accent", 'newVersion: { icon: "refresh-cw", tone: "accent",', 'newVersion: { icon: "refresh-cw", tone: "calm",'],
  ["the omitted packages read +N more", "more: typeof row.more === \"number\" && row.more > 0 ? \"+\" + row.more + \" more\" : \"\"", "more: \"\""],
  ["a checkout reads its commits behind", "if (typeof pkg.behind === \"number\") return", "if (false) return"],
  ["one source's update names its source", "return { name: \"update-source\", args: [source] };", "return { name: \"update-source\", args: [] };"],
  ["a first TUI state read counts no ended run", "if (previous === null) return false;", "if (false) return false;"],
  ["no timer before the cache read answers", "if (cacheRead !== true) return null;", "if (false) return null;"],
  ["no timer before the boot read answers", "if (bootRead !== true) return null;", "if (false) return null;"],
  ["the service publishes whether it checks", "checking: checking === true,", "checking: false,"],
  ["nvidia needs linux", 'if (name === "nvidia") return kernel === "linux";', 'if (name === "nvidia") return true;'],
  ["nvidia-lts needs linux-lts", 'if (name === "nvidia-lts") return kernel === "linux-lts";', 'if (name === "nvidia-lts") return true;'],
  ["linux-cachyos-nvidia needs linux-cachyos", 'return globMatch("linux-cachyos*", kernel);', "return true;"],
  ["a file system tool needs its file system mounted", "return mounted.indexOf(FILESYSTEM_TOOLS[name]) !== -1;", "return true;"],
  ["each file system tool serves its own file system", 'var FILESYSTEM_TOOLS = { "btrfs-progs": "btrfs", "xfsprogs": "xfs", "e2fsprogs": "ext4" };', 'var FILESYSTEM_TOOLS = {};'],
  ["only the hook's targets need a reboot", "&& targetsMatch(trigger.targets, change.name);", ";"],
  ["a trigger lists the run's operation", "return trigger.operations.indexOf(change.operation) !== -1 && targetsMatch", "return targetsMatch"],
  ["only a Package trigger names packages", '.filter(function (trigger) { return trigger.type === "Package"; })', ""],
  ["only a Trigger section holds targets", 'current = section[1] === "Trigger" ? { operations: [], type: "", targets: [] } : null;', 'current = { operations: [], type: "Package", targets: [] };'],
  ["the last matching target decides", "for (var i = targets.length - 1; i >= 0; i--) {", "for (var i = 0; i < targets.length; i++) {"],
  ["a ! target excludes", "if (globMatch(inverted ? targets[i].slice(1) : targets[i], name)) return !inverted;", "if (globMatch(inverted ? targets[i].slice(1) : targets[i], name)) return true;"],
  ["a glob * matches any run", 'if (c === "*") { out += "[\\\\s\\\\S]*"; continue; }', 'if (c === "*") { out += "[\\\\s\\\\S]"; continue; }'],
  ["a glob ? matches one character", 'if (c === "?") { out += "[\\\\s\\\\S]"; continue; }', 'if (c === "?") { out += "[\\\\s\\\\S]*"; continue; }'],
  ["a glob bracket negates", 'out += "[" + (negated ? "^" : "")', 'out += "[" + ""'],
  ["a glob \\ quotes", 'if (c === "\\\\" && i + 1 < pattern.length) { i++; out += pattern.charAt(i)', 'if (false) { i++; out += pattern.charAt(i)'],
  ["a glob matches a literal literally", 'out += c.replace(/[\\\\^$.*+?()[\\]{}|\\/-]/g, "\\\\$&");\n    }', "out += c;\n    }"],
  ["the kernel is read from /proc/version", 'return m === null ? "" : m[1];', 'return "";'],
  ["an absent hook hides the reboot notice", 'if (!step || state === "absent") return { hidden: true };', 'if (!step) return { hidden: true };'],
  ["a step with no reading hides the reboot notice", 'if (!step || state === "absent") return { hidden: true };', 'if (state === "absent") return { hidden: true };'],
  ["the CachyOS notice on offers VGS only", 'case "needed": return { tone: "info", text: "CachyOS and VGS", action: "vgsOnly" };', 'case "needed": return { tone: "info", text: "CachyOS and VGS" };'],
  ["a file or link VGS did not make offers nothing", 'case "denied": return { hidden: true };', 'case "denied": return { tone: "warning", text: "Foreign hook", action: "both" };'],
  ["VGS only offers both", 'case "ready": return { tone: "ok", text: "VGS only", action: "both" };', 'case "ready": return { tone: "ok", text: "VGS only", action: "vgsOnly" };'],
  ["the reboot notice is written", '"sources", "admission", "rebootNotice", "rebootNotices", "rebootNoticeOwner"]', '"sources", "admission", "rebootNotices", "rebootNoticeOwner"]'],
  ["the reboot notice choices are written", '"rebootNotice", "rebootNotices", "rebootNoticeOwner"]', '"rebootNotice", "rebootNoticeOwner"]'],
  ["the owner reading is written", '"rebootNotices", "rebootNoticeOwner"]', '"rebootNotices"]'],
  ["the notice in place is the first choice", "return [held, value.action].map(", "return [value.action, held].map("],
  ["a notice without a change offers no choice", 'if (value === null || value === undefined || typeof value.action !== "string") return [];', 'if (value === null || value === undefined) return [];'],
  ["a request names the offered change", "&& request === value.action;", "&& request !== \"\";"],
  ["only a needed unanswered choice offers restart notices", 'step.state === "needed" && answered !== true', 'answered !== true'],
  ["an outcome names how the run ended", "value.version !== 1 || RUN_ENDINGS.indexOf(value.ended) < 0 ||", "value.version !== 1 ||"],
  ["a newer shell clears restart-only results", 'if (typeof startedAt === "number" && startedAt > outcome.endedAt) return null;', ""],
  ["a newer boot clears restart-only results", 'if (typeof bootedAt === "number" && bootedAt > outcome.endedAt) return null;', ""],
  ["other failures survive a restart", 'if (outcome === null || (outcome.remedy !== "shell-restart" && outcome.remedy !== "computer-restart")) return outcome;', 'if (outcome === null || (outcome.remedy !== "shell-restart" && outcome.remedy !== "computer-restart" && outcome.remedy !== "")) return outcome;'],
  ["a computer restart remedy does not repeat the step", 'if (run.remedy !== "update-all" && run.remedy !== "computer-restart") {', 'if (run.remedy !== "update-all") {'],
  ["a daily repair defers reboot advice", 'var owed = reading.owed === true && reading.held !== true;', 'var owed = reading.owed === true;'],
  ["a daily repair defers restart remedies", 'if (reading.held === true && (run.remedy === "computer-restart" || run.remedy === "shell-restart")) return null;', ""],
  ["a repaired engine releases the warning", 'if (outcome.restartHeld && (!restartReading || restartReading.held !== false))', 'if (outcome.restartHeld)'],
  ["a failed compatibility check cannot release a hold", 'return !!done && done.code === 0 && done.status === 0 && errors === ""', 'return !!done'],
  ["a withdrawn outcome is written", 'if (next[key] === null && (["lastRun", "lastAuto"].indexOf(key) === -1 || !hasOwn(before, key) || before[key] === null)) continue;', "if (next[key] === null) continue;"],
  ["failed probe is reported", "if (!probe || probe.status !== 0) return { ok: false, error: commandError(name, probe || { status: null, stderr: \"\" }) };", "if (!probe || probe.status !== 0) return { ok: true, value: [] };"],
];

const scratch = fs.mkdtempSync(path.join(os.tmpdir(), "test-updates-logic-"));
try {
  const source = fs.readFileSync(file, "utf8");
  for (const [label, needle, replacement] of controls) {
    const count = source.split(needle).length - 1;
    assert.equal(count, 1, "control pattern occurs once: " + label);
    const mutant = path.join(scratch, "UpdatesLogic.js");
    fs.writeFileSync(mutant, source.replace(needle, replacement));
    let red = false;
    try { verify(load(mutant, commons)); } catch (e) { red = true; }
    assert.equal(red, true, "control fails without rule: " + label);
  }
} finally {
  fs.rmSync(scratch, { recursive: true, force: true });
}

console.log("test-updates-logic: ok");
