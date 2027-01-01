.pragma library
.import qs.Commons 1.0 as Commons

// What the dock shows and does, from plain data: which app a window belongs
// to, the items in their order, the clicks and the menus, the list of kept
// apps, when the dock is out and how long it is. The view draws the answers
// and runs the actions.

// A web app the vgs.webapps plugin made: its Exec names the app alone, and
// its Comment holds the site.
var WEB_APP = "vgs-webapp-";

// The part a Chromium-family browser puts into the class of a site's own
// window, `<browser>-<host>_<path>-<profile>` with each "/" as "_", or ""
// for text that is no web address. vgs.webapps' classKey owns the rule; no
// plugin may import another, so the test holds this copy to it.
function siteKey(text) {
    const site = /^(?:--app=)?https?:\/\/([^\/:?#]+)(?::\d+)?(\/[^?#]*)?/i.exec(text);
    return site === null ? "" : ("-" + site[1] + "_" + (site[2] || "/").replace(/\//g, "_") + "-").toLowerCase();
}

// index(ENTRIES): what entryOf reads, built once per change of the desktop
// entries, each { id, name, startupClass, comment, command } with the argv
// that starts it. The first entry of a StartupWMClass has it. An app id that
// several commands give their windows names none of them.
function index(entries) {
    const out = { ids: new Map(), classes: new Map(), appIds: new Map(), sites: [] };
    entries.forEach(entry => {
        const id = entry.id.toLowerCase();
        const windowClass = entry.startupClass.toLowerCase();
        out.ids.set(id, entry);
        if (windowClass !== "" && !out.classes.has(windowClass)) out.classes.set(windowClass, entry);
        entry.command.concat(id.indexOf(WEB_APP) === 0 ? [entry.comment] : []).forEach(word => {
            const named = /^--(?:app-id|class)=(.+)$/.exec(word.toLowerCase());
            const site = siteKey(word);
            if (named !== null) out.appIds.set(named[1], out.appIds.has(named[1]) ? null : entry);
            if (site !== "") out.sites.push({ key: site, entry: entry });
        });
    });
    return out;
}

// The entry a window of class WINDOWCLASS belongs to, or null.
function entryOf(index, windowClass) {
    const name = windowClass.toLowerCase();
    const site = index.sites.find(site => name.indexOf(site.key) !== -1);
    return index.ids.get(name) || index.classes.get(name) || index.appIds.get(name) || (site ? site.entry : null);
}

// The dock shows no scratchpad (shell/Core/HyprlandLayer.js, PADS).
var SCRATCHPAD = "special:vgs-pad-";

// NOW in the order BEFORE had, with what is new at the end. Hyprland's own
// list is no order to show: a raise moves a window to its end
// (windowInFront in shell/Core/Dispatch.js).
function steady(before, now) {
    return before.filter(key => now.indexOf(key) !== -1).concat(now.filter(key => before.indexOf(key) === -1));
}

// The address of the client used last, or "" for none. Hyprland gives -1 to
// a window that was never focused.
function lastUsed(clients) {
    const rank = client => client.focusHistoryID < 0 ? Infinity : client.focusHistoryID;
    return clients.length === 0 ? "" : clients.reduce((a, b) => rank(b) < rank(a) ? b : a).address;
}

// Hyprland 0.57.2 reposts activewindowv2 when the focused title changes
// (Window.cpp, CWindow::onUpdateMeta). Return null so the service publishes
// nothing. A fresh reading still needs focused() even at the same address.
function focusEvent(clients, active, data) {
    const address = /^[0-9a-f]+$/i.test(data) ? "0x" + data.toLowerCase() : "";
    if (address === active) return null;
    return { active: address, clients: focused(clients, address) };
}

// CLIENTS once the window at ADDRESS takes the focus: first in the focus
// history, the ones used after it one place back. Hyprland tells a focus
// change as an event, so the history needs no new reading.
function focused(clients, address) {
    const target = clients.find(client => client.address === address);
    if (target === undefined) return clients;
    const place = target.focusHistoryID < 0 ? Infinity : target.focusHistoryID;
    return clients.map(client => client.focusHistoryID < 0 && client !== target || client.focusHistoryID > place ? client
        : Object.assign({}, client, { focusHistoryID: client === target ? 0 : client.focusHistoryID + 1 }));
}

// The windows of one app: ENTRY's, or those of CLASS, which has none.
function emptyGroup(entry, windowClass) {
    return { entry: entry === null ? "" : entry.id, name: entry === null ? windowClass : entry.name, open: [], away: [] };
}

function appItem(key, group, kept, active, before) {
    const inUse = group.open.some(client => client.address === active);
    const drawn = before.find(item => item.key === key);
    const windows = group.open.length > 0 ? group.open : group.away;
    const recent = inUse ? active : lastUsed(windows);
    const title = group.entry === "" ? windows.find(client => client.address === recent).title : "";
    return {
        key: key, kind: "app", entry: group.entry, name: title || group.name, kept: kept,
        mark: inUse ? "in-use" : group.open.length + group.away.length > 0 ? "running" : "none",
        windows: steady(drawn === undefined ? [] : drawn.windows, group.open.map(client => client.address)),
        recent: recent
    };
}

// items(STATE, BEFORE): the dock's items in order. STATE holds `kept`, the
// setting's list; `clients`, Hyprland's j/clients reply; `active`, the
// address of the window that has the focus or ""; `isMinimized`, the core's
// decision for a client; and `index`. BEFORE is the
// last answer, which gives apps and minimized windows their order. Pinned
// and running apps share a row, with minimized windows at the end.
//   { key, kind: "app", entry, name, kept, mark, windows, recent }: `entry`
//     the entry's id, "" when no entry matches, and `name` then the title
//     of the window used last; `mark` in-use, running or
//     none; `windows` the open windows' addresses; `recent` the one used
//     last, a minimized one when none is open;
//   { key, kind: "window", entry, name, address }: a minimized window;
//   { key, kind: "separator" }: between two sections that have items.
function items(state, before) {
    const groups = new Map();
    const away = [];
    state.clients.forEach(client => {
        const place = client.workspace.name;
        if (!client.mapped || place.indexOf(SCRATCHPAD) === 0) return;
        const terminal = state.terminals.get(client.address);
        const app = terminal !== undefined && terminal.pid === client.pid ? state.index.ids.get(terminal.entry.toLowerCase()) : undefined;
        const entry = app || entryOf(state.index, client.class);
        const key = entry === null ? "class:" + client.class.toLowerCase() : "app:" + entry.id;
        if (!groups.has(key)) groups.set(key, emptyGroup(entry, client.class));
        const group = groups.get(key);
        if (state.isMinimized(client)) {
            group.away.push(client);
            away.push({ key: "window:" + client.address, kind: "window", entry: group.entry, name: client.title || group.name, address: client.address });
        } else group.open.push(client);
    });
    const drawn = before.map(item => item.key);
    const kept = [];
    state.kept.forEach(row => {
        const entry = state.index.ids.get(row.app.toLowerCase());
        const key = entry === undefined ? "" : "app:" + entry.id;
        if (entry === undefined || kept.some(item => item.key === key)) return;
        kept.push(appItem(key, groups.get(key) || emptyGroup(entry), true, state.active, before));
    });
    const others = Array.from(groups.keys()).filter(key => groups.get(key).open.length > 0 && !kept.some(item => item.key === key));
    const running = steady(drawn, others).map(key => appItem(key, groups.get(key), false, state.active, before));
    const minimized = steady(drawn, away.map(item => item.key)).map(key => away.find(item => item.key === key));
    const apps = kept.concat(running);
    const byKey = new Map(apps.map(item => [item.key, item]));
    const row = steady(drawn, apps.map(item => item.key)).map(key => byKey.get(key));
    if (row.length && minimized.length) row.push({ key: "separator:minimized", kind: "separator" });
    return row.concat(minimized);
}

// The gap moves at the midpoint between resting centres, independent of
// the icon offsets that open it. Keep the final gap before the divider.
function dragGap(distance, stride, count) {
    return Math.max(0, Math.min(count - 1, Math.round(distance / stride)));
}

// Move one app in memory. A drag never changes which apps are pinned.
function reorder(row, key, before) {
    const from = row.findIndex(item => item.kind === "app" && item.key === key);
    if (from < 0 || before === key) return row;
    const next = row.slice();
    const item = next.splice(from, 1)[0];
    const to = next.findIndex(other => other.key === before || other.kind !== "app");
    next.splice(to < 0 ? next.length : to, 0, item);
    return next;
}

// Only the relative order of pins survives a restart. The next visible
// pin is the anchor even when running apps stand in between.
function pinBefore(row, key) {
    const at = row.findIndex(item => item.key === key);
    if (at < 0) return "";
    return pinAt(row, row[at + 1] && row[at + 1].key);
}

function pinAt(row, key) {
    const at = row.findIndex(item => item.key === key);
    if (at < 0) return "";
    const next = row.slice(at).find(item => item.kept);
    return next ? next.entry : "";
}

// An action the view runs, one of { id, entry } or { id, address }:
//   open        start the app, a new window when it runs (New window)
//   keep        Pin to dock
//   remove      Unpin from dock
//   focus       go to the window
//   bring-back  show a minimized window again
//   minimize    Minimize window
//   close       Close window
// click(ITEM), middleClick(ITEM) and menu(ITEM) answer them for an app or a
// minimized window.

// An app in use goes to its next window in the fixed order of `windows`.
function click(item) {
    if (item.kind === "window") return { id: "bring-back", address: item.address };
    if (item.recent === "") return { id: "open", entry: item.entry };
    if (item.windows.length === 0) return { id: "bring-back", address: item.recent };
    const step = item.mark === "in-use" ? 1 : 0;
    return { id: "focus", address: item.windows[(item.windows.indexOf(item.recent) + step) % item.windows.length] };
}

// Web Apps' generated entry raises the site's existing window (windowsRead
// in vgs.webapps/Service.qml). It can launch the site but cannot ask for another.
function middleClick(item) {
    return item.entry === "" || item.entry.toLowerCase().startsWith(WEB_APP) ? null : { id: "open", entry: item.entry };
}

// The menu's groups in order, a separator between two. With several windows
// it speaks of the one used last.
function menu(item, visible, available, clients) {
    if (item.kind === "window") return [[{ id: "bring-back", address: item.address }, { id: "close", address: item.address }]];
    const app = [{ id: item.kept ? "remove" : "keep", entry: item.entry }];
    if (item.kept && visible) {
        if (neighbour(visible, item.entry, -1)) app.push({ id: "left", entry: item.entry });
        if (neighbour(visible, item.entry, 1)) app.push({ id: "right", entry: item.entry });
    }
    const open = middleClick(item);
    if (open !== null) app.unshift(open);
    const windows = [];
    if (item.windows.length > 0) {
        const recent = available && clients.find(client => client.address === item.recent);
        if (recent && !recent.workspace.name.startsWith("special:"))
            windows.push({ id: "minimize", address: item.recent });
        windows.push({ id: "close", address: item.recent });
    }
    return [app, windows].filter(group => group.length > 0);
}

// The kept apps are the setting's list of { name, app } rows, `app` an
// entry's id and `name` the unique name the core asks of a list's row.
// keptRows leaves out what a hand edit of the settings file broke, since
// the core judges this setting as a list alone. keep and remove answer the
// list to store.
function keptRows(list) {
    return list.filter(row => row !== null && typeof row === "object" && typeof row.name === "string" && typeof row.app === "string");
}

// Settings shows each saved slot, including an app whose desktop entry
// has gone. Its stored name stays fixed when the user moves or renames an app.
function keptSettingsRows(list, index) {
    const rows = new Map();
    const controls = new RegExp(Commons.SettingValues.CONTROL_OR_SEPARATOR.source, "g");
    for (const row of list) {
        const id = row.name;
        if (rows.has(id) || !Commons.TuiArguments.valid([id])) continue;
        const entry = index.ids.get(row.app.toLowerCase());
        const saved = row.app.replace(controls, " ").trim() || "Unavailable app";
        const label = entry === undefined ? saved : entry.name.replace(controls, " ").trim() || saved;
        // PluginLogic.STATUS_LABEL_MAX bounds every Settings row label.
        rows.set(id, { id: id, label: label.slice(0, 60), actions: ["remove"] });
    }
    return Array.from(rows.values());
}

function availableApps(applications, kept) {
    const ids = new Set(kept.map(row => row.app.toLowerCase()));
    return applications.filter(app => !ids.has(app.id.toLowerCase()));
}

// Settings draws one status row per pin (PluginLogic.STATUS_LIST_MAX).
var KEPT_MAX = 64;

function keptFull(list) {
    return list.length >= KEPT_MAX;
}

// An existing pin needs no room. null refuses an insertion when all the
// slots are taken, so the caller can tell the user why no write happened.
function keep(list, app, before) {
    const id = app.toLowerCase();
    if (list.some(row => row.app.toLowerCase() === id)) return list;
    if (keptFull(list)) return null;
    let number = 1;
    while (list.some(row => row.name === "app-" + number)) number += 1;
    const row = { name: "app-" + number, app: app };
    const index = before ? list.findIndex(item => item.app.toLowerCase() === before.toLowerCase()) : -1;
    return index < 0 ? list.concat([row]) : list.slice(0, index).concat([row], list.slice(index));
}

// The first arrow selects the first app. A step past the last cell of
// a short row lands on its last app.
function gridStep(current, step, count) {
    if (count === 0) return -1;
    return current < 0 ? 0 : Math.max(0, Math.min(count - 1, current + step));
}

function remove(list, app) {
    return list.filter(row => row.app.toLowerCase() !== app.toLowerCase());
}

// Drop before an existing pin or at the end. Keep the original row name
// and any other data on it, even if the entry's spelling has changed.
function move(list, app, before) {
    const id = app.toLowerCase();
    const from = list.findIndex(row => row.app.toLowerCase() === id);
    if (from < 0) return list;
    const target = before ? list.findIndex(row => row.app.toLowerCase() === before.toLowerCase()) : -1;
    const to = target < 0 ? list.length : target;
    if (to === from || to === from + 1) return list;
    const next = list.slice();
    const row = next.splice(from, 1)[0];
    next.splice(to > from ? to - 1 : to, 0, row);
    return next;
}

// A menu move takes one place in the mixed row. A missing launcher still
// keeps its slot in the saved list.
function neighbour(visible, app, direction) {
    const index = visible.findIndex(item => item.kept && item.entry === app);
    const other = visible[index + direction];
    return index >= 0 && other && other.kind === "app" ? other : null;
}

function shift(list, visible, app, direction) {
    const other = neighbour(visible, app, direction);
    if (!other) return { kept: list, items: visible };
    const from = visible.findIndex(item => item.kept && item.entry === app);
    const items = visible.slice();
    items[from] = other;
    items[from + direction] = visible[from];
    if (!other.kept) return { kept: list, items: items };
    const index = list.findIndex(row => row.app.toLowerCase() === app.toLowerCase());
    const target = list.findIndex(row => row.app.toLowerCase() === other.entry.toLowerCase());
    if (index < 0 || target < 0) return { kept: list, items: visible };
    const next = list.slice();
    next[index] = list[target];
    next[target] = list[index];
    return { kept: next, items: items };
}

// X is measured from the resting row's left edge, including its padding.
// The pointer's influence falls to zero two slots away. The extra widths
// move the icons apart symmetrically without moving their hit boxes.
function spread(items, sizes, x, amount, room) {
    let centre = sizes.padding;
    let total = 0;
    const widths = items.map(item => {
        const width = item.kind === "separator" ? sizes.separator : sizes.icon;
        const distance = Math.abs(x - centre - width / 2);
        centre += width + sizes.gap;
        const weight = item.kind === "app" ? Math.max(0, 1 - distance / (2 * (sizes.icon + sizes.gap))) : 0;
        total += amount * weight;
        return amount * weight;
    });
    const scale = total > room ? room / total : 1;
    const extra = Math.min(total, room);
    let offset = -extra / 2;
    const offsets = widths.map(width => {
        const middle = offset + width * scale / 2;
        offset += width * scale;
        return middle;
    });
    return { extra, offsets, sizes: widths.map((width, i) =>
        (items[i].kind === "separator" ? sizes.separator : sizes.icon) + width * scale) };
}

// The grid spans the screen. Hyprland centres the dock in the space
// left by other panels (EdgeHost.qml). Subtract the dock's own zone
// from j/monitors before mapping the release into the edge window.
function gridPoint(edge, screen, reserved, length, depth, reserve, x, y) {
    const own = reserve ? depth : 0;
    const [left, top, right, bottom] = reserved;
    const centreX = (screen.width + left - right - length) / 2;
    const centreY = (screen.height + top - bottom - length) / 2;
    switch (edge) {
    case "top": return { x: x - centreX, y: y - top + own };
    case "bottom": return { x: x - centreX, y: y - screen.height + bottom + depth - own };
    case "left": return { x: x - left + own, y: y - centreY };
    case "right": return { x: x - screen.width + right + depth - own, y: y - centreY };
    }
    throw new Error("dock: unknown edge " + edge);
}

// presence(STATE): what the edge window does, { shown, strip, reserve } of
// its content. STATE holds `when`, the setting; `empty`, no item to show;
// `occupied`, a window on the workspace this screen shows; `atEdge`; and
// `menuOpen`, whose pointer is off the dock. A window with nothing in it
// would have no length, so none is asked for.
function presence(state) {
    const always = state.when === "always";
    if (state.empty) return { shown: false, strip: false, reserve: false };
    const free = state.when === "until-window" && !state.occupied;
    return { shown: always || free || state.atEdge || state.menuOpen, strip: !always, reserve: always };
}

// layout(ITEMS, MEASURES, ROOM): the sizes to draw with and the dock's
// length along its edge. MEASURES holds the logical pixels of an `icon`,
// the `gap` between two items, the `padding` at each end and the room of a
// `separator`; ROOM is the length the screen has. When the items do not
// fit, all four shrink by one share, to whole pixels.
function layout(items, measures, room) {
    const lines = items.filter(item => item.kind === "separator").length;
    const length = sizes => items.length === 0 ? 0 : 2 * sizes.padding + (items.length - lines) * sizes.icon
        + lines * sizes.separator + (items.length - 1) * sizes.gap;
    const share = Math.min(1, room / Math.max(1, length(measures)));
    const sizes = { icon: Math.floor(measures.icon * share), gap: Math.floor(measures.gap * share),
        padding: Math.floor(measures.padding * share), separator: Math.floor(measures.separator * share) };
    return Object.assign(sizes, { length: length(sizes) });
}
