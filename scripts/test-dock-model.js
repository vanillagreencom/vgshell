#!/usr/bin/env node
// The dock's decisions, shell/plugins/vgs.dock/DockModel.js, under node:
// which app a window belongs to, the items and their order, the marks, the
// clicks and the menus, the list of kept apps, when the dock is out and how
// long it is. Every expected value is written out by hand; the web app's
// entry and its window class come from the plugin that makes them.
"use strict";
const assert = require("node:assert/strict");
const path = require("node:path");
const { load } = require("../bin/lib/qml-library.js");

const plugins = path.join(__dirname, "..", "shell", "plugins");
const model = load(path.join(plugins, "vgs.dock", "DockModel.js"), { "qs.Commons 1.0": {
    SettingValues: load(path.join(plugins, "..", "Commons", "SettingValues.js")),
    TuiArguments: load(path.join(plugins, "..", "Commons", "TuiArguments.js"))
} });
const pluginLogic = load(path.join(plugins, "..", "Core", "PluginLogic.js"));
const manifest = require("../shell/plugins/vgs.dock/manifest.json");
const WebApps = load(path.join(plugins, "vgs.webapps", "WebApps.js"));

let failures = 0;
// The model runs in its own context, whose arrays and objects are not this
// one's; values are compared as JSON.
function check(label, got, want) {
    try {
        assert.deepEqual(got === undefined ? got : JSON.parse(JSON.stringify(got)), want);
    } catch (e) {
        failures += 1;
        console.log(`not ok ${label}\n  got  ${JSON.stringify(got)}\n  want ${JSON.stringify(want)}`);
    }
}

const entry = (id, name, more) => Object.assign({ id, name, startupClass: "", comment: "", command: [id] }, more);

// ------------------------------------------------------------ the entries

const mail = WebApps.apps([{ name: "mail", url: "https://mail.example.test:8443/inbox/new?folder=1" }]).good[0];
const mailText = WebApps.desktopEntry(mail, "Mail", "/icon.png", "/usr/bin/vgshell");
const mailLine = key => mailText.split("\n").find(line => line.startsWith(key + "=")).slice(key.length + 1);
const ENTRIES = [
    entry("firefox", "Firefox"),
    entry("org.gnome.Nautilus", "Files"),
    entry("codium", "VSCodium", { startupClass: "VSCodium" }),
    entry("codium-links", "VSCodium links", { startupClass: "VSCodium" }),
    entry("vgs-webapp-mail", mailLine("Name"), { comment: mailLine("Comment"), command: mailLine("Exec").split(" ") }),
    entry("calendar", "Calendar", { command: ["chromium", "--app=https://calendar.example.test"] }),
    entry("com.mitchellh.ghostty", "Ghostty", { command: ["ghostty"], icon: "ghostty" }),
    entry("webapp-linear", "Linear", { startupClass: "chrome-linear.app", command: ["launch-linear"], icon: "/icons/linear.png" }),
    entry("chromium", "Chromium", { command: ["chromium"], icon: "chromium" }),
    entry("herdr-app", "Herdr", { icon: "herdr" }),
    entry("btop", "btop", { command: ["xdg-terminal-exec", "--app-id=org.vgs.app.btop", "btop"] }),
    entry("first-tool", "First", { command: ["xdg-terminal-exec", "--app-id=TUI.tile", "first"] }),
    entry("second-tool", "Second", { command: ["ghostty", "--class=TUI.tile", "-e", "second"] })
];
const index = model.index(ENTRIES);

for (const [label, windowClass, want] of [
    ["class equal to the id", "firefox", "firefox"],
    ["StartupWMClass, the first of two entries", "VSCodium", "codium"],
    ["the id in another letter case", "org.gnome.nautilus", "org.gnome.Nautilus"],
    ["StartupWMClass in another letter case", "vscodium", "codium"],
    ["a VGS web app's window", `chrome-${WebApps.classKey(mail.url)}-Default`, "vgs-webapp-mail"],
    ["a browser's own web app, in another profile", "brave-calendar.example.test__-Profile_1", "calendar"],
    ["a site whose host only starts alike", "chrome-my-calendar.example.test.org__-Default", ""],
    ["a site named by its StartupWMClass", "chrome-linear.app__-Scratch", "webapp-linear"],
    ["a different host with the same prefix", "chrome-linear.app.example__-Scratch", ""],
    ["a browser's own site in a profile", "chrome-linear.app__inbox-Default", "webapp-linear"],
    ["the exact application id", "herdr-app", "herdr-app"],
    ["a terminal", "com.mitchellh.ghostty", "com.mitchellh.ghostty"],
    ["a terminal program with its own app id", "org.vgs.app.btop", "btop"],
    ["an app id two programs share", "TUI.tile", ""],
    ["no entry", "acme.unlisted", ""],
    ["no class", "", ""]
]) check(`entry: ${label}`, (model.entryOf(index, windowClass) || { id: "" }).id, want);

// -------------------------------------------------------------- the items

const kept = [{ name: "app-1", app: "firefox" }, { name: "app-2", app: "codium" }];
// A client of Hyprland's j/clients reply; RANK is its focusHistoryID.
const client = (address, windowClass, rank, workspace, more) => Object.assign({ address, class: windowClass,
    title: `Title ${address}`, mapped: true, workspace: { name: workspace || "1" }, focusHistoryID: rank }, more);
const AWAY = "special:vgs-away";
// The core lends the classification. These fixtures name the hidden workspace.
const isMinimized = window => window.workspace.name === AWAY;
const items = (clients, more, before) => model.items(Object.assign({ kept, clients, active: "", index, isMinimized, terminals: new Map(),
    padPrefix: "special:vgs-pad-", onScreen: window => window.visible !== false }, more), before || []);
const keys = list => Array.from(list, item => item.key);
const at = (list, key) => list.find(item => item.key === key);

{
    const terminal = client("0xa", "com.mitchellh.ghostty", 0, "1", { pid: 51 });
    const program = { address: terminal.address, pid: terminal.pid, class: terminal.class, entry: "btop", program: "ghostty" };
    const pins = [{ name: "app-1", app: "btop" }];
    const terminals = new Map([[program.address, program]]);
    const drawn = items([terminal], { kept: pins, active: terminal.address, terminals });
    check("a direct terminal program joins its kept app with its own entry", drawn,
        [{ key: "app:btop", kind: "app", entry: "btop", name: "btop", kept: true, mark: "in-use", windows: ["0xa"], recent: "0xa", fallbackIcon: "ghostty", glyph: "terminal" }]);
    const reused = items([Object.assign({}, terminal, { pid: 52 })], { kept: [], terminals });
    check("a reused address with another PID still shows the terminal", keys(reused), ["app:com.mitchellh.ghostty"]);
}

{
    const site = client("0xa", "chrome-linear.app__-Scratch", 0, "special:linear");
    const pins = [{ name: "app-1", app: "webapp-linear" }];
    const drawn = items([site], { kept: pins });
    check("the site joins its kept app once", keys(drawn), ["app:webapp-linear"]);
    check("the site gets the desktop entry name and icon", [drawn[0].name, index.ids.get(drawn[0].entry).icon], ["Linear", "/icons/linear.png"]);
    const normal = client("0xb", "com.mitchellh.ghostty", 1);
    const scratch = client("0xc", "com.ghostty.scratchpad", 2, "special:ghostty", { pid: 43 });
    const unknown = client("0xd", "chrome-chatgpt.com__-Scratch", 3, "special:chat", { pid: 44 });
    const terminals = new Map([[scratch.address, { address: scratch.address, class: scratch.class, pid: 43, entry: "", program: "ghostty" }],
        [unknown.address, { address: unknown.address, class: unknown.class, pid: 44, entry: "", program: "chromium" }]]);
    const fallback = items([normal, scratch, unknown], { kept: [], terminals });
    check("a program's icon does not merge windows of different classes", keys(fallback),
        ["app:com.mitchellh.ghostty", "class:com.ghostty.scratchpad", "class:chrome-chatgpt.com__-scratch"]);
    check("the custom terminal and unlisted site have local icons", fallback.map(item => item.fallbackIcon), [null, "ghostty", "chromium"]);
    check("a reused address with a different class cannot inherit the program icon",
        items([Object.assign({}, scratch, { class: "foreign" })], { kept: [], terminals })[0].fallbackIcon, undefined);
}

check("items: kept apps alone", items([]), [
    { key: "app:firefox", kind: "app", entry: "firefox", name: "Firefox", kept: true, mark: "none", windows: [], recent: "" },
    { key: "app:codium", kind: "app", entry: "codium", name: "VSCodium", kept: true, mark: "none", windows: [], recent: "" }
]);

const mixed = [client("0xa", "acme.unlisted", 2), client("0xb", "firefox", 1), client("0xc", "btop", 3, AWAY), client("0xd", "firefox", 0),
    client("0xe", "firefox", 4, AWAY)];
check("items: each section, an app once, a separator between", items(mixed, { active: "0xd" }), [
    { key: "app:firefox", kind: "app", entry: "firefox", name: "Firefox", kept: true, mark: "in-use", windows: ["0xb", "0xd"], recent: "0xd" },
    { key: "app:codium", kind: "app", entry: "codium", name: "VSCodium", kept: true, mark: "none", windows: [], recent: "" },
    { key: "class:acme.unlisted", kind: "app", entry: "", name: "Title 0xa", kept: false, mark: "running", windows: ["0xa"], recent: "0xa" },
    { key: "separator:minimized", kind: "separator" },
    { key: "window:0xc", kind: "window", entry: "btop", name: "Title 0xc", address: "0xc" },
    { key: "window:0xe", kind: "window", entry: "firefox", name: "Title 0xe", address: "0xe" }
]);

for (const [label, state, want] of [
    ["nothing kept and nothing open", { kept: [], clients: [] }, []],
    ["running apps alone take no separator", { kept: [], clients: [client("0xa", "btop", 0)] }, ["app:btop"]],
    ["minimized windows alone take no separator", { kept: [], clients: [client("0xa", "btop", 0, AWAY)] }, ["window:0xa"]],
    ["a scratchpad's window is running", { kept: [], clients: [client("0xa", "btop", 0, "special:vgs-pad-notes")] }, ["app:btop"]],
    ["the user's own special workspace holds running apps", { kept: [], clients: [client("0xa", "btop", 0, "special:magic")] }, ["app:btop"]],
    ["an unmapped window is nowhere", { kept: [], clients: [client("0xa", "btop", 0, "1", { mapped: false })] }, []],
    ["a kept app stands once, and one with no entry not at all",
        { kept: [{ name: "a", app: "firefox" }, { name: "b", app: "Firefox" }, { name: "c", app: "gone" }, { name: "d", app: "" }], clients: [] }, ["app:firefox"]]
]) check(`items: ${label}`, keys(items(state.clients, { kept: state.kept })), want);

const shellWindows = items([client("0xa", "org.vgs.shell", 1), client("0xb", "org.vgs.shell", 0)], { kept: [] });
check("VGS windows have separate names and their own mark without an entry",
    shellWindows.map(item => [item.name, item.entry, item.glyph]), [["Title 0xa", "", "VGS"], ["Title 0xb", "", "VGS"]]);
check("items: a window with neither an entry nor a title shows its class", items([client("0xa", "acme.unlisted", 0, "1", { title: "" })], { kept: [] })[0].name, "acme.unlisted");
check("items: a minimized window without a title shows its app", items([client("0xa", "btop", 0, AWAY, { title: "" })], { kept: [] })[0].name, "btop");

// The order holds while windows, focus and Hyprland's list order change.
const orderSteps = [
    ["the first reading", [client("0xa", "btop", 1), client("0xb", "org.gnome.Nautilus", 0)], ["app:btop", "app:org.gnome.Nautilus"]],
    ["a focus change that reorders the list", [client("0xb", "org.gnome.Nautilus", 1), client("0xa", "btop", 0)], ["app:btop", "app:org.gnome.Nautilus"]],
    ["another window and a new app", [client("0xd", "calendar", 0), client("0xc", "org.gnome.Nautilus", 1), client("0xa", "btop", 2), client("0xb", "org.gnome.Nautilus", 3)],
        ["app:btop", "app:org.gnome.Nautilus", "app:calendar"]],
    ["the oldest window closed", [client("0xc", "org.gnome.Nautilus", 0), client("0xd", "calendar", 1), client("0xa", "btop", 2)],
        ["app:btop", "app:org.gnome.Nautilus", "app:calendar"]],
    ["two windows minimized", [client("0xc", "org.gnome.Nautilus", 0, AWAY), client("0xd", "calendar", 1), client("0xa", "btop", 2, AWAY)],
        ["app:calendar", "separator:minimized", "window:0xc", "window:0xa"]],
    ["the minimized windows listed the other way", [client("0xa", "btop", 2, AWAY), client("0xc", "org.gnome.Nautilus", 0, AWAY), client("0xd", "calendar", 1)],
        ["app:calendar", "separator:minimized", "window:0xc", "window:0xa"]]
];
let before = [];
for (const [label, clients, want] of orderSteps) {
    before = items(clients, { kept: [] }, before);
    check(`order: ${label}`, keys(before), want);
}

for (const [label, clients, active, want] of [
    ["not open", [], "", "none"],
    ["open", [client("0xa", "firefox", 1)], "0xb", "running"],
    ["in use", [client("0xa", "firefox", 0)], "0xa", "in-use"],
    ["the last focus, on an empty workspace", [client("0xa", "firefox", 0)], "", "running"],
    ["every window minimized", [client("0xa", "firefox", 0, AWAY)], "", "running"],
    ["only in a scratchpad", [client("0xa", "firefox", 0, "special:vgs-pad-web")], "0xa", "in-use"]
]) check(`mark: ${label}`, at(items(clients, { active }), "app:firefox").mark, want);

// -------------------------------------------------- the clicks and the menu

const one = [client("0xa", "firefox", 0)];
const two = [client("0xa", "firefox", 1), client("0xb", "firefox", 0)];
const allAway = [client("0xa", "firefox", 3, AWAY), client("0xb", "firefox", 1, AWAY), client("0xc", "firefox", -1, AWAY)];
const unlisted = [client("0xa", "acme.unlisted", 0)];
const open = { id: "open", entry: "firefox" };
const web = "vgs-webapp-mail";
const webWindow = client("0xa", `chrome-${WebApps.classKey(mail.url)}-Default`, 0);
const special = client("0xa", "firefox", 0, "special:spotify");
const pad = client("0xa", "firefox", 0, "special:vgs-pad-web");
for (const [label, windows, active, want, mark] of [
    ["hidden special workspace", [special], "", { id: "focus", address: "0xa" }, "running"],
    ["in front", [special], "0xa", { id: "toggle-special", name: "spotify" }, "in-use"],
    ["hidden with a stale active address", [Object.assign({}, special, { visible: false })], "0xa", { id: "focus", address: "0xa" }, "running"],
    ["pad hidden", [pad], "", { id: "toggle-pad", name: "web" }, "running"],
    ["pad shown", [pad], "0xa", { id: "toggle-pad", name: "web" }, "in-use"],
    ["cycle out of a scratchpad", [special, two[1]], "0xa", { id: "focus", address: "0xb" }, "in-use"],
    ["cycle into a scratchpad", [special, two[1]], "0xb", { id: "focus", address: "0xa" }, "in-use"]
]) {
    const item = at(items(windows, { active }), "app:firefox");
    check("scratchpad click: " + label, model.click(item), want);
    check("scratchpad mark: " + label, item.mark, mark);
}
for (const [label, clients, active, key, left, middle, menu] of [
    ["a running Web Apps site", [webWindow], "0xa", "app:" + web, { id: "focus", address: "0xa" }, null,
        [[{ id: "keep", entry: web }], [{ id: "close", address: "0xa" }]]],
    ["a browser's own web app", [client("0xa", "brave-calendar.example.test__-Profile_1", 0)], "", "app:calendar",
        { id: "focus", address: "0xa" }, { id: "open", entry: "calendar" },
        [[{ id: "open", entry: "calendar" }, { id: "keep", entry: "calendar" }], [{ id: "close", address: "0xa" }]]],
    ["a kept app that is not open", [], "", "app:firefox", open, open, [[open, { id: "remove", entry: "firefox" }]]],
    ["a kept app with one window", one, "", "app:firefox", { id: "focus", address: "0xa" }, open,
        [[open, { id: "remove", entry: "firefox" }], [{ id: "close", address: "0xa" }]]],
    ["several windows, the app not in use", two, "", "app:firefox", { id: "focus", address: "0xb" }, open,
        [[open, { id: "remove", entry: "firefox" }], [{ id: "close", address: "0xb" }]]],
    ["a kept app with every window minimized", allAway, "", "app:firefox", { id: "bring-back", address: "0xb" }, open, [[open, { id: "remove", entry: "firefox" }]]],
    ["a running app that is not kept", [client("0xa", "btop", 0)], "0xa", "app:btop", { id: "focus", address: "0xa" }, { id: "open", entry: "btop" },
        [[{ id: "open", entry: "btop" }, { id: "keep", entry: "btop" }], [{ id: "close", address: "0xa" }]]],
    ["a window no entry matches", unlisted, "", "class:acme.unlisted", { id: "focus", address: "0xa" }, null,
        [[{ id: "keep", entry: "" }], [{ id: "close", address: "0xa" }]]],
    ["a minimized window", allAway, "", "window:0xa", { id: "bring-back", address: "0xa" }, open,
        [[{ id: "bring-back", address: "0xa" }, { id: "close", address: "0xa" }]]],
    ["a minimized window no entry matches", [client("0xa", "acme.unlisted", 0, AWAY)], "", "window:0xa", { id: "bring-back", address: "0xa" }, null,
        [[{ id: "bring-back", address: "0xa" }, { id: "close", address: "0xa" }]]]
]) {
    const item = at(items(clients, { active }), key);
    check(`left click: ${label}`, model.click(item), left);
    check(`middle click: ${label}`, model.middleClick(item), middle);
    check(`menu: ${label}`, model.menu(item, [], false), menu);
}

check("a display name alone does not minimize a window",
    keys(items([client("0xa", "firefox", 0, AWAY)], { kept: [], isMinimized: () => false })), ["app:firefox"]);
for (const [label, clients, key, target] of [
    ["last used window", two, "app:firefox", "0xb"],
    ["open window beside a minimized one", [one[0], allAway[1]], "app:firefox", "0xa"],
    ["unlisted app", unlisted, "class:acme.unlisted", "0xa"],
    ["last used on a special workspace", [client("0xa", "firefox", 0, "special:magic"), client("0xb", "firefox", 1)], "app:firefox", ""],
    ["kept app with no open window", allAway, "app:firefox", ""],
    ["minimized window", allAway, "window:0xa", ""]
]) {
    const list = items(clients);
    const actions = model.menu(at(list, key), list, true, clients).reduce((all, group) => all.concat(group), []);
    check("minimize: " + label, actions.filter(action => action.id === "minimize"),
        target ? [{ id: "minimize", address: target }] : []);
}

const keptSite = items([], { kept: [{ name: "app-1", app: web }] })[0];
check("a kept site opens by ordinary click", model.click(keptSite), { id: "open", entry: web });
check("a kept site has no middle-click action", model.middleClick(keptSite), null);
check("a kept site's menu offers removal alone", model.menu(keptSite), [[{ id: "remove", entry: web }]]);

// From the most recent window through every one and around, while each
// focus reorders Hyprland's list and its focus history.
let ring = [client("0xa", "firefox", 2), client("0xb", "firefox", 0), client("0xc", "firefox", 1)];
let shown = items(ring);
const visited = [];
for (let press = 0; press < 5; press += 1) {
    const address = model.click(at(shown, "app:firefox")).address;
    visited.push(address);
    const target = ring.find(window => window.address === address);
    if (target === undefined) break;
    ring = model.focused(ring.filter(window => window !== target).concat([target]), address);
    shown = items(ring, { active: address }, shown);
}
check("left click: several windows in a fixed cycle", visited, ["0xb", "0xc", "0xa", "0xb", "0xc"]);

check("focused: the window goes first in the history, and one never focused stays out", model.focused(
    [client("0xa", "firefox", 0), client("0xb", "firefox", 2), client("0xc", "firefox", 1), client("0xd", "firefox", -1)], "0xb").map(window => window.focusHistoryID), [1, 0, 2, -1]);
check("focused: no window has the focus", model.focused(two, "").map(window => window.focusHistoryID), [1, 0]);

// A focused Firefox title change reposts activewindowv2. Only a real
// change publishes new clients and triggers the service's facts binding.
const repost = model.focusEvent(two, "0xb", "B");
check("a title repost publishes nothing", repost, null);
check("a new focus updates history", model.focusEvent(two, "0xb", "a"),
    { active: "0xa", clients: [client("0xa", "firefox", 0), client("0xb", "firefox", 1)] });
check("a focus loss clears the address", model.focusEvent(two, "0xb", ""), { active: "", clients: two });
check("the first empty focus still settles the initial state", model.focusEvent(two, null, ""), { active: "", clients: two });
check("a stale read still corrects the active window's rank", model.focused(two, "0xa").map(window => window.focusHistoryID), [0, 1]);

// ------------------------------------------------------- the kept apps

check("kept: only whole rows of the setting count", model.keptRows([null, "firefox", { name: "a" }, { name: "b", app: 3 }, { app: "btop" }, { name: "c", app: "btop" }]),
    [{ name: "c", app: "btop" }]);

const settingsPins = [{ name: "app-2", app: "org.gnome.Nautilus" },
    { name: "app-1", app: "removed-web-app" }, { name: "app-3", app: "ORG.GNOME.NAUTILUS" }];
const settingsRows = model.keptSettingsRows(settingsPins, index);
check("kept settings show apps in dock order and let the user remove a missing app",
    settingsRows, [
        { id: "app-2", label: "Files", actions: ["remove"] },
        { id: "app-1", label: "removed-web-app", actions: ["remove"] },
        { id: "app-3", label: "Files", actions: ["remove"] }
    ]);
check("the Add app picker offers only apps not already kept",
    model.availableApps(ENTRIES.slice(0, 3), settingsPins).map(app => app.id), ["firefox", "codium"]);
const dockManifest = pluginLogic.validateManifest(manifest, path.join(plugins, "vgs.dock"));
assert.equal(dockManifest.ok, true, dockManifest.error);
const published = pluginLogic.statusWrite(dockManifest.manifest, {}, "keptApps", settingsRows);
assert.equal(published.ok, true, published.error);
check("the Pinned apps section can open the app picker",
    pluginLogic.statusActionRequest(dockManifest.manifest, manifest.id, true, published.values, "keptApps"),
    { ok: true, kind: "handler", key: "keptApps", action: "", row: "" });
check("the Pinned apps section can remove an unavailable app",
    pluginLogic.statusActionRequest(dockManifest.manifest, manifest.id, true, published.values, "keptApps", "app-1", "remove"),
    { ok: true, kind: "handler", key: "keptApps", action: "remove", row: "app-1" });

check("keep: an app goes to the end under a free name", model.keep([{ name: "app-2", app: "firefox" }], "btop"),
    [{ name: "app-2", app: "firefox" }, { name: "app-1", app: "btop" }]);
check("keep: the first app", model.keep([], "btop"), [{ name: "app-1", app: "btop" }]);
check("keep: an app already there", model.keep(kept, "firefox"), kept);
check("remove: an app leaves, in whatever letter case it stands", model.remove([{ name: "a", app: "Firefox" }, { name: "b", app: "codium" }], "firefox"),
    [{ name: "b", app: "codium" }]);
check("remove: an app that is not there", model.remove(kept, "btop"), kept);

const full = Array.from({ length: 64 }, (_, i) => ({ name: "app-" + (i + 1), app: "test-" + i }));
const overfull = full.concat({ name: "app-65", app: "test-64" });
check("keep: the 64th app fits", model.keep(full.slice(0, 63), full[63].app), full);
for (const list of [full, overfull]) {
    check(`keep: a new app is refused with ${list.length} already kept`, model.keep(list, "firefox"), null);
}
check("keep: a repeated choice at 64 keeps the same apps", model.keep(full, full[0].app), full);
check("drag: an existing pin can move at 64", model.move(full, full[0].app), full.slice(1).concat(full[0]));
check("keep: a removed pin frees a slot at 64", model.keep(model.remove(full, full[0].app), "firefox"),
    full.slice(1).concat({ name: "app-1", app: "firefox" }));
const filledPage = pluginLogic.statusWrite(dockManifest.manifest, {}, "keptApps", model.keptSettingsRows(full, index));
assert.equal(filledPage.ok, true, filledPage.error);
const filledList = pluginLogic.statusRows(dockManifest.manifest, filledPage.values)[0];
check("Settings exposes 64 removable rows and the full-list hint", [
    filledList.value.length, filledList.action.offered, filledList.hint
], [64, false, manifest.status.keptApps.limit.hint]);

const pins = [{ name: "app-1", app: "firefox" }, { name: "app-2", app: "codium" }];
check("grid drop: insert before the second app", model.keep(pins, "btop", "codium"),
    [pins[0], { name: "app-3", app: "btop" }, pins[1]]);
check("grid drop: no duplicate", model.keep(pins, "Firefox", "codium"), pins);
check("grid drop: after the last app", model.keep(pins, "btop", ""), pins.concat({ name: "app-3", app: "btop" }));
check("grid: first arrow selects the first app", model.gridStep(-1, 8, 10), 0);
check("grid: down stops in a short last row", model.gridStep(5, 8, 10), 9);
check("grid: no selection without results", model.gridStep(-1, 1, 0), -1);
check("grid: up from the last row", model.gridStep(9, -8, 10), 1);

check("drag: move to the front", model.move(pins, "codium", "firefox"), [pins[1], pins[0]]);
check("drag: move to the end", model.move(pins, "firefox", ""), [pins[1], pins[0]]);
check("drag: stay in place", model.move(pins, "firefox", "firefox"), pins);
{
    const clients = [client("0xa", "btop", 0), client("0xb", "calendar", 1)];
    const row = items(clients, { kept: pins });
    const moved = model.reorder(row, "app:codium", "app:calendar");
    check("moving right opens the next gap at the midpoint", [29, 30, 59, 60].map(x => model.dragGap(x, 60, 4)), [0, 1, 1, 1]);
    check("moving left uses the same midpoint", [150, 149, 90, 89].map(x => model.dragGap(x, 60, 4)), [3, 2, 2, 1]);
    check("the gap stops before the minimized windows", model.dragGap(500, 60, 4), 3);
    check("a pin can sit between running apps", keys(moved), ["app:firefox", "app:btop", "app:codium", "app:calendar"]);
    check("the mixed order holds across a focus change", keys(items(clients.slice().reverse(), { kept: pins }, moved)), keys(moved));
    const dragged = model.reorder(moved, "app:calendar", "app:firefox");
    check("a running app moves without gaining a pin", dragged.map(item => item.kept), [false, true, false, true]);
    check("pinning in place saves the gap between pins", model.pinBefore(moved, "app:btop"), "codium");
    const shifted = model.shift(pins, moved, "firefox", 1);
    check("a menu move crosses a running neighbour", keys(shifted.items), ["app:btop", "app:firefox", "app:codium", "app:calendar"]);
    check("crossing a running app leaves the saved pins in order", shifted.kept, pins);
    const swapped = model.shift(shifted.kept, shifted.items, "firefox", 1);
    check("a menu move also changes the live pin order", keys(swapped.items), ["app:btop", "app:codium", "app:firefox", "app:calendar"]);
    check("the saved order survives restart", keys(items([], { kept: swapped.kept })), ["app:codium", "app:firefox"]);
    const dropped = model.reorder(moved, "app:codium", "app:firefox");
    const savedDrop = model.move(pins, "codium", model.pinBefore(dropped, "app:codium"));
    check("a grid drop across a running app saves the new pin order", keys(items([], { kept: savedDrop })), ["app:codium", "app:firefox"]);
    check("a new running app joins the end of the mixed row",
        keys(items(clients.concat(client("0xc", "org.gnome.Nautilus", 0)), { kept: pins }, moved)),
        keys(moved).concat("app:org.gnome.Nautilus"));
}
const removed = { name: "app-3", app: "removed-web-app" };
const saved = [pins[0], removed, pins[1]];
const visible = items([], { kept: saved });
check("menu: skip a removed app but keep its saved slot", model.shift(saved, visible, "firefox", 1).kept, [pins[1], removed, pins[0]]);
check("menu: first cannot move left", model.shift(saved, visible, "firefox", -1).kept, saved);
check("menu: first app can move right only", model.menu(visible[0], visible)[0].map(a => a.id),
    ["open", "remove", "right"]);
check("menu: final app can move left only", model.menu(visible[1], visible)[0].map(a => a.id),
    ["open", "remove", "left"]);
const trailing = items([], { kept: [pins[0], removed] });
check("menu: a missing last pin offers no move", model.menu(trailing[0], trailing)[0].map(a => a.id), ["open", "remove"]);

// ------------------------------------------------- when the dock is out

check("visibility: new docks reserve space and offer two choices", [manifest.settings.when, manifest.schema.when], [
    "always", { type: "enum", label: "Visibility", options: [
        { value: "always", label: "Always show" }, { value: "edge", label: "Hidden" }
    ] }
]);
const WAITS = { shown: false, strip: true, reserve: false };
const PULLED = { shown: true, strip: true, reserve: false };
const GONE = { shown: false, strip: false, reserve: false };
for (const [label, state, want] of [
    ["Always show", { when: "always" }, { shown: true, strip: false, reserve: true }],
    ["Hidden, on an empty workspace", { when: "edge" }, WAITS],
    ["Hidden, the pointer there", { when: "edge", atEdge: true }, PULLED],
    ["Hidden, its menu open", { when: "edge", menuOpen: true }, PULLED],
    ["Always show, with nothing to show", { when: "always", empty: true }, GONE],
    ["Hidden, with nothing to show", { when: "edge", empty: true, atEdge: true }, GONE]
]) check(`out: ${label}`, model.presence(Object.assign({ empty: false, atEdge: false, menuOpen: false }, state)), want);

// ------------------------------------------------------------ the length

const app = { kind: "app" }, line = { kind: "separator" }, away = { kind: "window" };
const row = (count, more) => Array(count).fill(app).concat(more || []);
const measures = { icon: 48, gap: 10, padding: 12, separator: 5 };
for (const [label, list, room, want] of [
    ["five apps", row(5), 1000, { icon: 48, gap: 10, padding: 12, separator: 5, length: 304 }],
    ["three sections", row(2, [line, app, app, line, away]), 1000, { icon: 48, gap: 10, padding: 12, separator: 5, length: 334 }],
    ["one app has no gap", row(1), 1000, { icon: 48, gap: 10, padding: 12, separator: 5, length: 72 }],
    ["exactly the room", row(5), 304, { icon: 48, gap: 10, padding: 12, separator: 5, length: 304 }],
    ["half the room: everything gives way alike", row(5), 152, { icon: 24, gap: 5, padding: 6, separator: 2, length: 152 }],
    ["whole pixels below the room", row(5), 290, { icon: 45, gap: 9, padding: 11, separator: 4, length: 283 }],
    ["nothing", [], 1000, { icon: 48, gap: 10, padding: 12, separator: 5, length: 0 }]
]) check(`length: ${label}`, model.layout(list, measures, room), want);

// A full-screen overlay releases the pointer over a centred edge window.
// Hyprland's j/monitors counts the bar and a reserving dock in `reserved`.
const output = { width: 1200, height: 800 };
for (const [edge, reserved, x, y, want] of [
    ["bottom", [0, 40, 0, 60], 485, 760, { x: 35, y: 20 }],
    ["top", [0, 100, 0, 0], 485, 60, { x: 35, y: 20 }],
    ["left", [60, 40, 0, 0], 20, 305, { x: 20, y: 35 }],
    ["right", [0, 40, 60, 0], 1160, 305, { x: 20, y: 35 }]
]) {
    check("grid release on " + edge, model.gridPoint(edge, output, reserved, 300, 60, true, x, y), want);
    check("grid release without reservation on " + edge,
        model.gridPoint(edge, output, [0, 40, 0, 0], 300, 60, false, x, y), want);
}

const pose = model.spread(row(3), measures, 94, 10, 20);
check("growth: the middle app grows most", pose.sizes, [53, 58, 53]);
check("growth: the neighbours part around it", pose.offsets, [-7.5, 0, 7.5]);
check("growth: fits the available space", model.spread(row(3), measures, 94, 10, 4).extra, 4);
check("growth: no movement without room", model.spread(row(3), measures, 94, 10, 0).extra, 0);
check("growth: separators stay narrow", model.spread([app, line, app], measures, 94, 10, 20).sizes[1], 5);

if (failures > 0) { console.log(`test-dock-model: ${failures} failing`); process.exit(1); }
console.log("test-dock-model: ok");
