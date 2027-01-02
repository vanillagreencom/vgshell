.pragma library
.import "HyprlandLayer.js" as HyprlandLayer

// Pure construction of every Hyprland dispatch the shell sends, and the
// decisions of bringing a window into view (Compositor.reveal). No QML
// objects, no I/O, so scripts/test-dispatch.js runs it under node.
//
// A Lua session and a classic session take different syntax; every
// dispatcher here carries both forms. Every argument is checked against a
// pattern that admits no quote, backslash, space or comma before it is
// spliced into the request, so no argument can end the Lua string or the
// classic argument list it sits in.

var WORKSPACE = /^[A-Za-z0-9_.:+-]+$/;
var ADDRESS = /^0x[0-9a-fA-F]+$/;
var SPECIAL = /^[A-Za-z0-9_-]+$/;
var ACTION = /^(toggle|set|unset)$/;
var FULLSCREEN_MODE = /^(fullscreen|maximized)$/;
var DISPLAY_POWER = /^(on|off)$/;
// Classic movecursor uses std::stoi. Keep numeric arguments in its signed
// 32-bit range in both dialects, with decimal spelling safe in Lua too.
var INTEGER = {
    test: function (value) {
        return /^-?(0|[1-9][0-9]*)$/.test(value) && Number(value) >= -2147483648 && Number(value) <= 2147483647;
    }
};
var SIZE = {
    test: function (value) { return INTEGER.test(value) && Number(value) > 0; }
};

// Hyprland reads a modifier list by the names it holds (stringToModMask),
// so `_` joins them with no space or comma. A key is a keysym name alone:
// Hyprland also takes a bare number, `code:N` and `mouse:N` there, which
// would send a key outside the keymap or a pointer button.
var MODIFIERS = /^(CTRL|SHIFT|ALT|SUPER)(_(CTRL|SHIFT|ALT|SUPER))*$/;
var KEYSYM = /^[A-Za-z][A-Za-z0-9_]*$/;

// Bound pending input independently of how long the compositor takes.
var QUEUE_LIMIT = 32;
var MONITOR_EVAL = /^[\x09\x0a\x0d\x20-\x7e]+$/;

// name -> { args: [pattern per argument], lua(args), classic(args) }
var DISPATCHERS = {
    displayPower: {
        args: [DISPLAY_POWER],
        lua: function (a) { return "hl.dsp.dpms({ action = \"" + (a[0] === "on" ? "enable" : "disable") + "\" })"; },
        classic: function (a) { return "dpms " + a[0]; }
    },
    focusWorkspace: {
        args: [WORKSPACE],
        lua: function (a) { return "hl.dsp.focus({ workspace = \"" + a[0] + "\" })"; },
        classic: function (a) { return "workspace " + a[0]; }
    },
    focusWindow: {
        args: [ADDRESS],
        lua: function (a) { return "hl.dsp.focus({ window = \"address:" + a[0] + "\" })"; },
        classic: function (a) { return "focuswindow address:" + a[0]; }
    },
    moveWindowToWorkspace: {
        args: [ADDRESS, WORKSPACE],
        // Pinning assigns the monitor's current workspace (Hyprland 0.57.2
        // ConfigActions.cpp, pinWindow). A silent move cannot restore the
        // pin at an arbitrary destination. Check at execution, before moving.
        lua: function (a) {
            var window = '"address:' + a[0] + '"';
            return 'function() local w = hl.get_window(' + window + ')'
                + ' if w then for _, tag in ipairs(w.tags) do if tag == "' + REPIN_TAG + '" then'
                + ' return { ok = false, error = "refused: moveWindowToWorkspace=restore-pin-first ' + PIN_MOVE_HINT + '" }'
                + ' end end end'
                + ' return hl.dispatch(hl.dsp.window.move({ workspace = "' + a[1] + '", window = ' + window + ', follow = false })) end';
        },
        classic: function (a) { return "movetoworkspacesilent " + a[1] + ",address:" + a[0]; }
    },
    toggleSpecialWorkspace: {
        args: [SPECIAL],
        lua: function (a) { return "hl.dsp.workspace.toggle_special(\"" + a[0] + "\")"; },
        classic: function (a) { return "togglespecialworkspace " + a[0]; }
    },
    closeWindow: {
        args: [ADDRESS],
        lua: function (a) { return "hl.dsp.window.close({ window = \"address:" + a[0] + "\" })"; },
        classic: function (a) { return "closewindow address:" + a[0]; }
    },
    // Classic fullscreen has no window selector. Both forms act on the
    // focused window; a caller targeting an address must focus it first.
    fullscreenWindow: {
        args: [FULLSCREEN_MODE, ACTION],
        lua: function (a) { return "hl.dsp.window.fullscreen({ mode = \"" + a[0] + "\", action = \"" + a[1] + "\" })"; },
        classic: function (a) { return "fullscreen " + (a[0] === "maximized" ? "1" : "0") + " " + a[1]; }
    },
    floatWindow: {
        args: [ADDRESS, ACTION],
        lua: function (a) { return "hl.dsp.window.float({ action = \"" + (a[1] === "set" ? "enable" : a[1] === "unset" ? "disable" : "toggle") + "\", window = \"address:" + a[0] + "\" })"; },
        classic: function (a) { return (a[1] === "set" ? "setfloating" : a[1] === "unset" ? "settiled" : "togglefloating") + " address:" + a[0]; }
    },
    // The focused window's group lock; neither form names a window. Lua
    // lock's `enable` and `disable` are idempotent; `toggle`, `lock` and
    // `unlock` toggle the lock and answer `ok` (scripts/validate VGS-2069,
    // nested Hyprland 0.57.0,
    // each word sent twice from a known state, 2026-11-01).
    // A window in no group answers a warning.
    lockActiveGroup: {
        args: [ACTION],
        lua: function (a) { return "hl.dsp.group.lock({ action = \"" + (a[0] === "set" ? "enable" : a[0] === "unset" ? "disable" : "toggle") + "\" })"; },
        classic: function (a) { return "lockactivegroup " + (a[0] === "set" ? "lock" : a[0] === "unset" ? "unlock" : "toggle"); }
    },
    moveWindow: {
        args: [ADDRESS, INTEGER, INTEGER],
        lua: function (a) { return "hl.dsp.window.move({ x = " + a[1] + ", y = " + a[2] + ", relative = false, window = \"address:" + a[0] + "\" })"; },
        classic: function (a) { return "movewindowpixel exact " + a[1] + " " + a[2] + ",address:" + a[0]; }
    },
    resizeWindow: {
        args: [ADDRESS, SIZE, SIZE],
        lua: function (a) { return "hl.dsp.window.resize({ x = " + a[1] + ", y = " + a[2] + ", relative = false, window = \"address:" + a[0] + "\" })"; },
        classic: function (a) { return "resizewindowpixel exact " + a[1] + " " + a[2] + ",address:" + a[0]; }
    },
    // Whether captures show the window black. `unset` returns it to what the
    // user's own rules say. `hyprctl getprop <window> no_screen_share` reads
    // the effect: true and false (nested Hyprland 0.57.2, VGS-2948,
    // 2026-12-28). The classic form is setprop of
    // https://wiki.hypr.land/0.54.0/Configuring/Dispatchers/.
    hideFromCapture: {
        args: [ADDRESS, /^(set|unset)$/],
        lua: function (a) { return "hl.dsp.window.set_prop({ prop = \"no_screen_share\", value = \"" + (a[1] === "set" ? "1" : "unset") + "\", window = \"address:" + a[0] + "\" })"; },
        classic: function (a) { return "setprop address:" + a[0] + " no_screen_share " + (a[1] === "set" ? "1" : "unset"); }
    },
    focusMonitor: {
        args: [WORKSPACE],
        lua: function (a) { return "hl.dsp.focus({ monitor = \"" + a[0] + "\" })"; },
        classic: function (a) { return "focusmonitor " + a[0]; }
    },
    moveCursor: {
        args: [INTEGER, INTEGER],
        lua: function (a) { return "hl.dsp.cursor.move({ x = " + a[0] + ", y = " + a[1] + " })"; },
        classic: function (a) { return "movecursor " + a[0] + " " + a[1]; }
    },
    // No window is named, so Hyprland sends the chord to the surface that
    // holds the keyboard, a layer included, with the named modifiers in
    // place of the held ones (Actions::pass, Hyprland 0.56.2). Classic
    // sendshortcut wants three fields; the blank third names no window.
    sendShortcut: {
        args: [MODIFIERS, KEYSYM],
        lua: function (a) { return "hl.dsp.send_shortcut({ mods = \"" + a[0] + "\", key = \"" + a[1] + "\" })"; },
        classic: function (a) { return "sendshortcut " + a[0] + "," + a[1] + ", "; }
    }
};

// The dispatchers a plugin may call through its compositor capability:
// every one above. Capabilities.qml builds the provider from this list.
var PLUGIN_DISPATCHERS = Object.keys(DISPATCHERS);

// A power reading must cover every current output with a boolean status.
// Empty, partial and failed hyprctl replies establish neither on nor off.
function displayPowerState(text) {
    var monitors;
    try { monitors = JSON.parse(text); } catch (e) { monitors = null; }
    if (!Array.isArray(monitors) || monitors.length === 0 || monitors.some(function (m) {
        return m === null || typeof m !== "object" || typeof m.dpmsStatus !== "boolean";
    })) return { ok: false, error: "refused: display-power=monitors " + JSON.stringify(text) };
    return { ok: true, on: monitors.every(function (m) { return m.dpmsStatus; }),
        off: monitors.every(function (m) { return !m.dpmsStatus; }) };
}

// ------------------------------------------------------- window place

// Size and place a floating window in one request: resizeWindow to WIDTH by
// HEIGHT, then moveWindow to X, Y, each judged and built as its dispatcher
// is, joined as one `hyprctl --batch` of two dispatches. Hyprland 0.56.2's
// floating resize keeps the window's centre (DefaultFloatingAlgorithm.cpp
// resizeTarget), so a resize alone moves the top by half the height's
// change. Two separate requests let the animation tick and a frame draw
// between them, and the top visibly travels out and back. A batch runs both
// commands in one socket callback (HyprCtl.cpp dispatchBatch, run from
// hyprCtlFDTick), and the animation ticks and the renderer run from other
// event-loop sources, so only the final box is drawn, under any animation
// setting. dispatchBatch splits the text at each `;` outside `[]`, which
// neither dispatcher's text holds. { ok: true, argv } or { ok: false,
// error } with the refusing dispatcher's keyed line.
function placeWindowRequest(address, x, y, width, height, usingLua, readBack) {
    var resize = request("resizeWindow", [address, width, height], usingLua);
    if (!resize.ok) return resize;
    var move = request("moveWindow", [address, x, y], usingLua);
    if (!move.ok) return move;
    return { ok: true, argv: ["hyprctl", "--batch", "dispatch " + resize.request + " ; dispatch " + move.request
        + (readBack ? " ; " + WINDOW_STATE_REQUEST : "")] };
}

// The queue's answer to a place: `ok` when the batch answered `ok` to the
// resize and to the move, else a keyed line holding the whole answer. A
// batch exits 0 whatever its commands answer (hyprctl main.cpp), so each
// reply is judged.
function placeWindowAnswer(answer) {
    var replies = batchReplies(answer, 2, "place");
    if (replies.ok && replies.parts[0] === "ok" && replies.parts[1] === "ok") return "ok";
    return "refused: place=" + JSON.stringify(String(answer));
}

// Keep the readback in the dispatch's own socket callback. A later client
// read can include a user's resize instead of the box these commands set.
function placeWindowState(answer) {
    var replies = batchReplies(answer, 4, "place");
    if (!replies.ok) return replies;
    var applied = placeWindowAnswer(replies.parts.slice(0, 2).join("\n\n\n"));
    if (applied !== "ok") return { ok: false, error: applied };
    return windowState(replies.parts.slice(2).join("\n\n\n"));
}

// ---------------------------------------------------- key pass-through

// The key capture pass-through's requests, which the core's key capture
// owner sends and no plugin may. Each calls the function the Hyprland layer
// defines for that verb (HyprlandLayer.KEY_PASSTHROUGH), so `leave` resets
// only the pass-through submap, `enter` records a focused shell window, and
// `enterAnyWindow` holds no window. An enter the layer cannot serve, as in
// a session that declined the layer, answers an error: the key field then
// tells the user that keys Hyprland already uses do not arrive. The shell
// writes its layer in Lua alone, so a classic session is refused.
// { ok: true, request } or { ok: false, error } with a keyed line.
function passthroughRequest(verb, usingLua) {
    var passthrough = HyprlandLayer.KEY_PASSTHROUGH;
    if (typeof verb !== "string" || !Object.prototype.hasOwnProperty.call(passthrough.verbs, verb))
        return { ok: false, error: "refused: passthrough=" + JSON.stringify(verb) + " unknown" };
    if (usingLua !== true)
        return { ok: false, error: "refused: passthrough=" + verb + " session=classic" };
    return { ok: true, request: "hl." + passthrough.table + "." + passthrough.verbs[verb] };
}

// ----------------------------------------------------------------- pads

// Show or hide pad NAME on SCREEN, an output name, or the focused monitor
// for "", through the function the Hyprland layer defines for a plugin's
// `hyprland.pads` (HyprlandLayer.PADS): a plugin sends it through its
// compositor capability. The callback returns `ok` or `vgs-pad=no-window`
// for the caller to start its app; unknown pads and screens raise errors.
// Hyprland v0.57.0 ConfigManager.cpp:881-899 publishes return values only
// in REPL mode; Commands.cpp:1325 selects it for `hyprctl repl`, whereas
// dispatch's ordinary eval discards them (1337-1340).
// https://github.com/hyprwm/Hyprland/blob/v0.57.0/src/config/lua/ConfigManager.cpp#L881-L899
// https://github.com/hyprwm/Hyprland/blob/v0.57.0/src/ipc/s1/Commands.cpp#L1325-L1340
// Invoke the returned callback once in that value-returning chunk.
// Both arguments pass the
// dispatchers' own patterns, so neither ends the Lua string it sits in.
// The layer is Lua alone, so a classic session is refused.
// { ok: true, argv } or { ok: false, error } with a keyed line.
function padRequest(name, screen, usingLua) {
    if (typeof name !== "string" || !SPECIAL.test(name))
        return { ok: false, error: "refused: pad=" + JSON.stringify(name) + " malformed" };
    if (typeof screen !== "string" || (screen !== "" && !WORKSPACE.test(screen)))
        return { ok: false, error: "refused: pad=" + name + " screen=" + JSON.stringify(screen) + " malformed" };
    if (usingLua !== true)
        return { ok: false, error: "refused: pad=" + name + " session=classic" };
    var pads = HyprlandLayer.PADS;
    return { ok: true, argv: ["hyprctl", "repl", "return hl." + pads.table + "." + pads.verb + "(\"" + name + "\",\"" + screen + "\")()"] };
}

// The special workspace that holds pad NAME's window, which the layer's
// window rule maps it to and a plugin reads Hyprland's events by.
function padWorkspace(name) {
    return HyprlandLayer.PADS.workspace + name;
}

// ----------------------------------------------------------- group lock

// The focused window's group lock, which Compositor.readGroupLock reads.
// Hyprland 0.56.2 shows it only to Lua: j/activewindow and j/clients carry
// no lock field, socket2's `lockgroups` covers only the global lock, and
// `hyprctl eval` answers `ok` with no value. `hyprctl repl` runs one chunk
// and prints its return value through tostring(), and exits 7 on a Lua
// error; a window's `group` is nil out of a group and its `locked` a
// boolean (nested Hyprland 0.56.2, 2026-10-16):
// https://github.com/hyprwm/hyprland-wiki/blob/main/content/configuring/core/advanced-configuration/using-hyprctl.md
// https://github.com/hyprwm/hyprland-wiki/blob/main/content/configuring/core/advanced-configuration/lua-utilities.md
// The chunk is constant, so no argument reaches Lua, and a `locked` that is
// no boolean answers a word groupLockState refuses, never `unlocked`.
var GROUP_LOCK_READ = "local w = hl.get_active_window() if w == nil then return \"none\" end"
    + " if w.group == nil then return \"ungrouped\" end"
    + " if w.group.locked == true then return \"locked\" end"
    + " if w.group.locked == false then return \"unlocked\" end"
    + " return \"locked=\" .. tostring(w.group.locked)";
var GROUP_LOCK_STATES = ["locked", "unlocked", "ungrouped", "none"];

// The read's argv, { ok: true, argv }, or { ok: false, error } with a keyed
// line: a classic session has no Lua to read it with.
function groupLockReadRequest(usingLua) {
    if (usingLua !== true)
        return { ok: false, error: "refused: group-lock=session=classic" };
    return { ok: true, argv: ["hyprctl", "repl", GROUP_LOCK_READ] };
}

// The queue's answer to the read: { ok: true, state }, one of
// GROUP_LOCK_STATES, `none` when no window has the focus, or { ok: false,
// error } naming any other answer, a Lua error's `exit=7 reply=...` among
// them.
function groupLockState(answer) {
    if (GROUP_LOCK_STATES.indexOf(answer) === -1)
        return { ok: false, error: "refused: group-lock=" + JSON.stringify(answer) };
    return { ok: true, state: answer };
}

// ------------------------------------------------------------- reveal

// Bringing a window into view (Compositor.reveal) for a caller that names
// the windows of one application: at most REVEAL_WINDOWS_MAX of them.
var REVEAL_WINDOWS_MAX = 16;

var MINIMIZED = "special:vgs-away";
var REPIN_TAG = "vgs-repin";
var PIN_MOVE_HINT = "This window is minimized. Bring it back before you move it to another workspace.";

// Both j/clients and the Lua window expose the same static tags in Hyprland
// 0.57.0–0.57.2 (ipc/s1/Commands.cpp, config/lua/objects/LuaWindow.cpp).
function pendingRepin(client) {
    return !!(client && Array.isArray(client.tags) && client.tags.indexOf(REPIN_TAG) !== -1);
}

function minimized(client) {
    return !!(client && client.workspace && client.workspace.name === MINIMIZED && client.workspace.type === "special");
}

function awayOpened(name, data) {
    return name === "activespecial" && data.indexOf(MINIMIZED + ",") === 0;
}

// A static tag follows the window across shell restarts. Hyprland 0.57.2,
// src/config/lua/objects/LuaWindow.cpp and bindings/LuaBindingsDispatchers.cpp.
function minimizeRequest(address, usingLua) {
    if (!usingLua) return { ok: false, error: "refused: minimize=requires-lua" };
    if (address !== undefined && (typeof address !== "string" || !ADDRESS.test(address)))
        return { ok: false, error: "refused: minimize=address" };
    var lookup = address === undefined ? "hl.get_active_window()" : 'hl.get_window("address:' + address + '")';
    return { ok: true, request: "function() local w = " + lookup
        + ' if not w or not w.workspace or w.workspace.addressable_name == "' + MINIMIZED + '" then return end'
        + ' local wasPinned = w.pinned if wasPinned then'
        + ' local tagged = hl.dispatch(hl.dsp.window.tag({ window = w, tag = "+' + REPIN_TAG + '" }))'
        + ' if not tagged.ok then return tagged end'
        + ' local unpinned = hl.dispatch(hl.dsp.window.pin({ window = w, action = "disable" }))'
        + ' if not unpinned.ok then ' + clearPinTag() + ' return unpinned end end'
        + ' local moved = hl.dispatch(hl.dsp.window.move({ window = w, workspace = "' + MINIMIZED + '", follow = false }))'
        + ' if wasPinned and not moved.ok then ' + repin() + ' end return moved end' };
}

function clearPinTag() {
    return 'hl.dispatch(hl.dsp.window.tag({ window = w, tag = "-' + REPIN_TAG + '" }))';
}

function repin() {
    return 'local pinned = hl.dispatch(hl.dsp.window.pin({ window = w, action = "enable" }))'
        + ' if not pinned.ok then return pinned end local cleared = ' + clearPinTag()
        + ' if not cleared.ok then return cleared end';
}

// Pass the workspace object so named workspaces and duplicate display names
// work too (Hyprland 0.57.2 LuaBindingsInternal.cpp, workspaceSelectorFromLuaSelectorOrObject).
function bringBack(follow) {
    return 'local dest = hl.get_active_monitor().active_workspace'
        + ' local moved = hl.dispatch(hl.dsp.window.move({ window = w, workspace = dest, follow = ' + follow + ' }))'
        + ' if not moved.ok then return moved end'
        + ' for _, tag in ipairs(w.tags) do if tag == "' + REPIN_TAG + '" then'
        + ' ' + repin() + ' end end'
        + ' return moved';
}

function recoverAwayRequest() {
    return { ok: true, request: 'function() local w = hl.get_active_window()'
        + ' if w and w.workspace and w.workspace.addressable_name == "' + MINIMIZED + '" then '
        + bringBack(true) + ' end end' };
}

function restoreAllRequest() {
    return { ok: true, request: 'function() local function restore(w) ' + bringBack(false)
        + ' end for _, w in ipairs(hl.get_windows()) do'
        + ' if w.workspace and w.workspace.addressable_name == "' + MINIMIZED + '" then'
        + ' local result = restore(w) if not result.ok then return result end end end end' };
}

// Compositor.stateRead found this address in j/clients, but the window can
// close before the queue sends its focus. In Lua, hl.get_window and the
// focus run in the same dispatcher callback, so no close can land between
// them (scripts/smoke/rows/compositor-reveal.sh). A direct focus request
// still refuses an unknown address. Return hl.dispatch's result so other
// focus failures reach the reply judge. hl.dispatch runs the dispatcher table:
// https://github.com/hyprwm/hyprland-wiki/blob/main/content/configuring/core/dispatchers.md
function revealFocusRequest(address, usingLua) {
    var focus = request("focusWindow", [address], usingLua);
    if (!focus.ok || !usingLua) return focus;
    return { ok: true, request: 'function() local w = hl.get_window("address:' + address + '") if w ~= nil then'
        + ' if w.workspace and w.workspace.addressable_name == "' + MINIMIZED + '" then ' + bringBack(true)
        + ' end return hl.dispatch(' + focus.request + ') end end' };
}

// How long a reveal that follows an action the caller delivered waits for
// the application to bring its own window forward before the shell does.
// An application that raised itself on a notification action in the
// nested sandbox did so within 11 ms, six of six runs (a gdbus monitor
// loop dispatching the focus through hyprctl, host cachy, 2026-09-29). The
// bound is what a click may wait when the application raises nothing,
// the common case, since Quickshell 0.3.1's notification server sends no
// activation token (docs/decisions/D051-notification-actions-reveal-the-sender.md
// § Quickshell 0.3.1); an application slower than the bound raises its
// window after the shell did.
var SENDER_WAIT_MS = 250;

// Judge a reveal request: { ok: true, addresses } with each address once,
// or { ok: false, error } with a keyed line naming the refused value.
function revealRequest(addresses) {
    if (!Array.isArray(addresses) || addresses.length === 0 || addresses.length > REVEAL_WINDOWS_MAX)
        return { ok: false, error: "refused: reveal windows=" + (Array.isArray(addresses) ? addresses.length : "none") + " want=1-" + REVEAL_WINDOWS_MAX };
    var out = [];
    for (var i = 0; i < addresses.length; i++) {
        if (typeof addresses[i] !== "string" || !ADDRESS.test(addresses[i]))
            return { ok: false, error: "refused: reveal window=" + i + " value=" + JSON.stringify(addresses[i]) };
        var address = addresses[i].toLowerCase();
        if (out.indexOf(address) === -1) out.push(address);
    }
    return { ok: true, addresses: out };
}

// What a Hyprland event means to a reveal waiting on `addresses`:
// { by: "sender", address } when the application focused one of its
// windows itself (`activewindowv2`), { by: "named", address } when it
// asked for one and Hyprland marked it urgent instead (`urgent`), or
// { by: "" } for any other event. Both events name the window in
// hexadecimal without the 0x prefix.
function revealEvent(addresses, name, data) {
    if (name !== "activewindowv2" && name !== "urgent") return { by: "" };
    var address = "0x" + String(data || "").toLowerCase();
    if (addresses.indexOf(address) === -1) return { by: "" };
    return { by: name === "activewindowv2" ? "sender" : "named", address: address };
}

// The state a reveal judges, from one `hyprctl --batch
// "j/clients;j/activewindow;j/monitors"` reply: Hyprland answers the three
// in one pass and joins them with a blank line pair, "\n\n\n", which its
// JSON never holds. { ok: true, clients, active, monitors }, `active` {}
// when no window has the focus, or { ok: false, error } with a keyed line.
var REVEAL_STATE_REQUEST = "j/clients;j/activewindow;j/monitors";

// Hyprland answers a `hyprctl --batch` request in order, joined by
// "\n\n\n", which its JSON never holds.
function batchReplies(text, want, label) {
    var parts = String(text || "").split("\n\n\n").map(function (p) { return p.trim(); }).filter(function (p) { return p !== ""; });
    if (parts.length !== want) return { ok: false, error: "refused: " + label + "=parts count=" + parts.length + " want=" + want };
    return { ok: true, parts: parts };
}

// A batch of JSON replies, one per SHAPES row [name, "array"|"object"] in
// request order: { ok: true, values } or { ok: false, error } keyed by
// LABEL. Every batch-of-JSON read the shell and Jarvis make goes here.
function jsonReplies(text, shapes, label) {
    var replies = batchReplies(text, shapes.length, label);
    if (!replies.ok) return { ok: false, error: replies.error };
    var values = [];
    for (var i = 0; i < shapes.length; i++) {
        try {
            values.push(JSON.parse(replies.parts[i]));
        } catch (e) {
            return { ok: false, error: "refused: " + label + "=unparsed part=" + i };
        }
    }
    for (var j = 0; j < shapes.length; j++) {
        var value = values[j];
        var list = Array.isArray(value);
        if (shapes[j][1] === "array" ? !list : (value === null || typeof value !== "object" || list))
            return { ok: false, error: "refused: " + label + "=shape want=" + shapes.map(function (s) { return s[0]; }).join(",") };
    }
    return { ok: true, values: values };
}

var REVEAL_STATE = [["clients", "array"], ["activewindow", "object"], ["monitors", "array"]];

function revealState(text) {
    var read = jsonReplies(text, REVEAL_STATE, "reveal state");
    if (!read.ok) return read;
    return { ok: true, clients: read.values[0], active: read.values[1], monitors: read.values[2] };
}

var FOCUS_STATE_REQUEST = "j/activewindow;j/layers";

// Only registered layer-shell roots can be checked for absence. Hyprland
// v0.57.0 layersRequest enumerates mapped roots, not their xdg_popups;
// activeWindowRequest reads focusState()->window(), not keyboard delivery.
// A grab present before hide stays unprovable even after local native hide.
// https://github.com/hyprwm/Hyprland/blob/v0.57.0/src/ipc/s1/Commands.cpp
function focusWindowState(text, address, namespaces, pid, unobservableGrab) {
    var read = jsonReplies(text, [["activewindow", "object"], ["layers", "object"]], "focus state");
    if (!read.ok) return { ok: false, reason: "focus-unread", error: read.error };
    var active = read.values[0], layers = read.values[1], held = "";
    for (var output of Object.keys(layers)) {
        var levels = layers[output] && layers[output].levels;
        if (!levels || typeof levels !== "object" || Array.isArray(levels)
                || Object.keys(levels).length !== 4 || !["0", "1", "2", "3"].every(function (level) { return Array.isArray(levels[level]); }))
            return { ok: false, reason: "focus-unread", error: "refused: focus=unread cause=layers-shape" };
        for (var level of Object.keys(levels)) {
            for (var surface of levels[level]) {
                if (!surface || typeof surface.namespace !== "string" || !Number.isSafeInteger(surface.pid) || surface.pid <= 0)
                    return { ok: false, reason: "focus-unread", error: "refused: focus=unread cause=layer-shape" };
                if (surface.pid === pid && namespaces.indexOf(surface.namespace) !== -1) held = surface.namespace;
            }
        }
    }
    if (unobservableGrab)
        return { ok: false, reason: "focus-unconfirmed", error: "refused: focus=not-confirmed cause=grab-release-unobservable" };
    if (held !== "")
        return { ok: false, reason: "focus-unconfirmed", error: "refused: focus=not-confirmed cause=layer-held namespace=" + held };
    if (active.address !== address)
        return { ok: false, reason: "focus-unconfirmed", error: "refused: focus=not-confirmed cause=target-inactive address=" + address };
    return { ok: true };
}

// The workspaces and the monitors that show them, from one `hyprctl
// --batch` of WORKSPACE_STATE_REQUEST: { ok: true, workspaces, monitors }
// or { ok: false, error }.
var WORKSPACE_STATE_REQUEST = "j/workspaces;j/monitors";

function workspaceState(text) {
    var read = jsonReplies(text, [["workspaces", "array"], ["monitors", "array"]], "workspace state");
    if (!read.ok) return read;
    return { ok: true, workspaces: read.values[0], monitors: read.values[1] };
}

// The windows and the monitors, from one `hyprctl --batch` of
// WINDOW_STATE_REQUEST: { ok: true, clients, monitors } or { ok: false,
// error }. Quickshell 0.3.1's Hyprland.toplevels can keep a window Hyprland
// closed, so a reader that needs the windows that exist reads them here.
var WINDOW_STATE_REQUEST = "j/clients;j/monitors";

function windowState(text) {
    var read = jsonReplies(text, [["clients", "array"], ["monitors", "array"]], "window state");
    if (!read.ok) return read;
    return { ok: true, clients: read.values[0], monitors: read.values[1] };
}

// j/clients reports the layout box, including the goal of an animated resize
// (scripts/smoke/rows/settings.sh, pinned-top frames). Do not fit a window
// the compositor has tiled or made fullscreen, or one whose size departed
// from the host's last observed/requested box.
function floatingFitBox(state, pid, address, expectedSize) {
    if (!state.ok) return null;
    var client = state.clients.find(function (c) {
        return c && c.mapped && c.pid === pid && c.address === address;
    });
    if (!client || client.floating !== true || client.fullscreen !== 0
        || !Array.isArray(client.at) || client.at.length !== 2 || !client.at.every(Number.isInteger)
        || !Array.isArray(client.size) || client.size.length !== 2 || !client.size.every(function (n) { return Number.isInteger(n) && n > 0; }))
        return null;
    if (expectedSize !== null && (client.size[0] !== expectedSize[0] || client.size[1] !== expectedSize[1])) return null;
    var monitor = state.monitors.find(function (m) { return m && m.id === client.monitor; });
    if (!monitor || typeof monitor.name !== "string") return null;
    return { at: client.at, size: client.size, output: monitor.name };
}

function floatingFitHeight(box, content, outputs, roomFor, capFor) {
    var output = outputs.find(function (screen) { return screen.name === box.output; });
    if (!output) return null;
    var room = roomFor(output);
    // The client top is in global logical pixels, not output-local pixels.
    var belowTop = Math.floor(output.y + room.y + room.height - box.at[1]);
    return Math.min(content, capFor(output).height, belowTop);
}

var ACTIVATION_STATE_REQUEST = "j/clients;j/getoption cursor:no_warps";

// Associate a host's first map with its native address, excluding the
// known host addresses before showing. Compositor refuses same-title maps
// before either can consume this result, so a sibling cannot lend its id.
function windowMapAddress(clients, before, pid, title) {
    var added = clients.filter(function (c) {
        return c && c.mapped && c.pid === pid && c.title === title
            && !before.some(function (old) { return old && old.address === c.address; });
    });
    if (added.length === 0) return { ok: false, pending: true, error: "refused: window-map=unmapped" };
    if (added.length !== 1) return { ok: false, error: "refused: window-map=windows count=" + added.length };
    if (typeof added[0].address !== "string" || !ADDRESS.test(added[0].address))
        return { ok: false, error: "refused: window-map=address" };
    return { ok: true, address: added[0].address };
}

// CWindow::activate in Hyprland 0.56.2 skips a window it already names
// active, even when a popup took its native keyboard focus. focusWindow
// reaches fullWindowFocus instead. Suppress its warp rather than restoring
// the cursor: moveCursor simulates mouse movement and follow-mouse can give
// the keyboard to a different client. alterZOrder does that too, so raise
// before the final focus. Scope no_warps to this one socket callback and
// restore it before judging replies. Lua reads the boolean in its callback;
// classic's getoption snapshot carries it as `int` (HyprCtl.cpp).
// https://github.com/hyprwm/Hyprland/blob/v0.56.2/src/config/shared/actions/ConfigActions.cpp
// https://github.com/hyprwm/Hyprland/blob/v0.57.0/src/config/shared/actions/ConfigActions.cpp
// https://github.com/hyprwm/Hyprland/blob/v0.57.0/src/pointer/PointerController.cpp
// https://wiki.hypr.land/configuring/core/advanced-configuration/lua-utilities/
// https://wiki.hypr.land/0.54.0/Configuring/Using-hyprctl/#batch
// Focus does not raise an already focused floating window (VGS-2246
// Capture Settings-link screenshots, cachy, 2026-11-04). Stack it explicitly:
// https://wiki.hypr.land/configuring/core/dispatchers/#window
// https://wiki.hypr.land/0.54.0/Configuring/Dispatchers/
function activationRequest(text, pid, address, usingLua) {
    var read = jsonReplies(text, [["clients", "array"], ["no-warps", "object"]], "activation state");
    if (!read.ok) return read;
    var clients = read.values[0].filter(function (c) { return c && c.mapped && c.pid === pid && c.address === address; });
    if (clients.length === 0) return { ok: false, pending: true, error: "refused: activation=unmapped" };
    if (clients.length !== 1) return { ok: false, error: "refused: activation=windows count=" + clients.length };
    var focus = request("focusWindow", [clients[0].address], usingLua);
    if (!focus.ok) return focus;
    var raise = usingLua ? "hl.dsp.window.alter_zorder({ mode = \"top\", window = \"address:" + clients[0].address + "\" })" : "alterzorder top,address:" + clients[0].address;
    if (!usingLua) {
        var noWarps = read.values[1].int;
        if (noWarps !== 0 && noWarps !== 1) return { ok: false, error: "refused: activation=no-warps " + JSON.stringify(read.values[1]) };
        return { ok: true, argv: ["hyprctl", "--batch", "dispatch " + raise
            + " ; keyword cursor:no_warps 1 ; dispatch " + focus.request + " ; keyword cursor:no_warps " + noWarps] };
    }
    return { ok: true, argv: ["hyprctl", "dispatch", "function() if hl.get_window(\"address:" + clients[0].address
        + "\") == nil then return end; local raised = hl.dispatch(" + raise
        + "); local noWarps = hl.get_config(\"cursor.no_warps\"); hl.config({ [\"cursor.no_warps\"] = true }); local r = hl.dispatch(" + focus.request
        + "); hl.config({ [\"cursor.no_warps\"] = noWarps }); if not raised.ok then return raised end; return r end"] };
}

function activationAnswer(answer, usingLua) {
    if (usingLua && answer === "ok") return "ok";
    var replies = batchReplies(answer, 4, "activation");
    if (!usingLua && replies.ok && replies.parts.every(function (part) { return part === "ok"; })) return "ok";
    return "refused: activation=" + JSON.stringify(String(answer));
}

// One compositor snapshot. hyprctl exposes no input-region geometry.
var INPUT_STATE_REQUEST = "j/clients;j/activewindow;j/monitors;j/layers;j/cursorpos";

// The executable index is rebuilt on window lifecycle events, never on a key
// press. Excess windows remain unknown rather than growing retained state.
var INPUT_EXECUTABLE_LIMIT = 256;

function inputExecutableClients(text) {
    var clients;
    try { clients = JSON.parse(text); } catch (e) { return { ok: false }; }
    if (!Array.isArray(clients)) return { ok: false };
    return { ok: true, away: clients.some(minimized), clients: clients.filter(function (c) {
        return c && c.mapped && Number.isInteger(c.pid) && c.pid > 0
            && typeof c.address === "string" && /^0x[0-9a-f]+$/.test(c.address)
            && typeof c.class === "string";
    }).slice(0, INPUT_EXECUTABLE_LIMIT).map(function (c) {
        return { address: c.address, pid: c.pid, class: c.class };
    }) };
}

function inputExecutableReply(clients, text) {
    var lines = text.split("\n");
    if (lines.pop() !== "" || lines.length !== clients.length) return { ok: false };
    return { ok: true, clients: clients.map(function (client, i) {
        return lines[i][0] === "/" ? Object.assign({}, client, { executable: lines[i] }) : null;
    }).filter(function (client) { return client !== null; }) };
}

// procps-ng ps --ppid prints only direct children. Treat an unreadable
// executable as unknown for its parent, rather than proving uniqueness.
function terminalChildPaths(clients, text) {
    var children = new Map(clients.map(function (client) { return [client.pid, []]; }));
    for (var line of text.split("\n")) {
        if (line === "") continue;
        var row = /^[ \t]*([0-9]+)[ \t]+(.*)$/.exec(line);
        if (row === null || !children.has(Number(row[1]))) return new Map();
        children.get(Number(row[1])).push(row[2]);
    }
    return children;
}

function terminalProgram(children, entries) {
    if (!Array.isArray(children)) return "";
    var matched = "";
    for (var executable of children) {
        if (typeof executable !== "string" || executable[0] !== "/") return "";
        var basename = executable.slice(executable.lastIndexOf("/") + 1);
        for (var entry of entries) {
            if (!entry.runInTerminal || (entry.command[0] !== executable && entry.command[0] !== basename)) continue;
            if (matched !== "") return "";
            matched = entry.id;
        }
    }
    return matched;
}

// A shell window's target. A floating TUI's window carries `terminal`: a
// caller that sends it a key must know that it reads Ctrl+C as an interrupt.
function shellWindowTarget(windowClass) {
    return HyprlandLayer.tuiClass(windowClass) ? { kind: "vgs", id: windowClass, terminal: true } : { kind: "vgs", id: windowClass };
}

// A box { x, y, w, h } of finite numbers with a positive width and height.
function rect(r) { return r && [r.x, r.y, r.w, r.h].every(Number.isFinite) && r.w > 0 && r.h > 0; }

// The compositor gets a changed mask with the next frame. Delivery follows
// a second observation and the start of the input program.
var INPUT_PART_HOLD_MS = 250;

function inputMaskHistory(parts) {
    var retired = [];
    function expire(now) {
        retired = retired.filter(function (old) { return now - old.at < INPUT_PART_HOLD_MS; });
    }
    return {
        replace: function (next, now) {
            expire(now);
            for (var old of parts) {
                if (!next.some(function (part) {
                    return old && part && part.x === old.x && part.y === old.y && part.w === old.w && part.h === old.h;
                })) retired.push({ part: old, at: now });
            }
            parts = next;
        },
        read: function (current, now) {
            if (parts !== current || !current.length) return null;
            expire(now);
            return current.concat(retired.map(function (old) { return old.part; }));
        }
    };
}

// REVISIT(D161): use compositor input regions if Hyprland exposes them.
// Only LayerHost's passive overlays can lend their own mask. Match the
// entire namespace on this output one to one, including a separate plate
// window. A missing or duplicated record protects the whole rectangle.
function passiveGap(levels, monitor, surface, point, records, contains) {
    if (surface.namespace !== "vgs:layer" && surface.namespace !== "vgs:layer-glass") return false;
    if (!Array.isArray(records)) return false;
    var masks = [];
    for (var record of records) {
        if (typeof record.readMask !== "function") continue;
        var mask;
        try { mask = record.readMask(monitor); }
        catch (e) { return false; } // A QML item can disappear during teardown.
        if (mask && mask.output === monitor.name && mask.namespace === surface.namespace) masks.push(mask);
    }
    var layers = [];
    for (var level of Object.keys(levels)) {
        if (!Array.isArray(levels[level])) return false;
        for (var layer of levels[level]) {
            if (layer && layer.pid !== -1 && layer.namespace === surface.namespace) layers.push(layer);
        }
    }
    if (layers.length !== masks.length) return false;
    var matched = null;
    for (var layer of layers) {
        var candidates = masks.filter(function (mask) {
            return rect(mask) && Number.isSafeInteger(mask.pid) && mask.pid > 0 && mask.pid === layer.pid
                && mask.x === layer.x - monitor.x && mask.y === layer.y - monitor.y
                && mask.w === layer.w && mask.h === layer.h;
        });
        if (candidates.length !== 1) return false;
        if (layer === surface) matched = candidates[0];
        masks.splice(masks.indexOf(candidates[0]), 1);
    }
    if (!matched || !Array.isArray(matched.parts) || matched.parts.length === 0) return false;
    var local = { x: point.x - surface.x, y: point.y - surface.y };
    return matched.parts.every(function (part) { return rect(part) && !contains(part, local); });
}

function inputTarget(text, point, keyboardProtected, entries, lookup, executables, records) {
    var read = jsonReplies(text, [["clients", "array"], ["active", "object"], ["monitors", "array"],
        ["layers", "object"], ["cursor", "object"]], "input state");
    if (!read.ok) return read;
    var clients = read.values[0], active = read.values[1], monitors = read.values[2], layers = read.values[3], cursor = read.values[4];
    var refusal = function (error) { return { ok: false, error: "refused: input=" + error }; };
    var contains = function (r, p) { return p.x >= r.x && p.x < r.x + r.w && p.y >= r.y && p.y < r.y + r.h; };
    if (!Number.isFinite(cursor.x) || !Number.isFinite(cursor.y) || typeof keyboardProtected !== "boolean" || !Array.isArray(entries) || typeof lookup !== "function")
        return refusal("observation");
    // Hit-test the cursor from this snapshot at its reported precision.
    if (point === "cursor") point = cursor;
    else if (point !== null && (!point || !Number.isInteger(point.x) || !Number.isInteger(point.y))) return refusal("point");
    var target = null;
    var lowerLayer = null;
    if (point === null && keyboardProtected) return { ok: true, target: { kind: "vgs", id: "keyboard" }, cursor: cursor };
    if (point !== null) {
        for (var output of Object.keys(layers)) {
            if (!layers[output] || !layers[output].levels || typeof layers[output].levels !== "object" || Array.isArray(layers[output].levels)) return refusal("layers");
            var origins = monitors.filter(function (m) { return m.name === output; });
            if (origins.length !== 1 || !Number.isFinite(origins[0].x) || !Number.isFinite(origins[0].y)) return refusal("layer-output");
            var origin = origins[0];
            for (var level of Object.keys(layers[output].levels)) {
                if (!/^[0-3]$/.test(level)) return refusal("layers");
                var surfaces = layers[output].levels[level];
                if (!Array.isArray(surfaces)) return refusal("layers");
                for (var surface of surfaces) {
                    // Hyprland retains retired rectangles until removal. They
                    // have no client that can receive input (pid -1).
                    if (surface && surface.pid === -1) continue;
                    if (!rect(surface) || typeof surface.namespace !== "string") return refusal("layer-shape");
                    // Hyprland 0.57.2 layersRequest reports global logical geometry:
                    // arrangeLayerArray starts at the monitor position. Only masks are monitor-local.
                    if (surface.namespace.indexOf("vgs:") === 0 && contains(surface, point)) {
                        if (level === "3" && passiveGap(layers[output].levels, origin, surface, point, records, contains)) continue;
                        if (Number(level) >= 2)
                            return { ok: true, target: { kind: "vgs", id: surface.namespace }, cursor: cursor };
                        lowerLayer = surface.namespace;
                    }
                }
            }
        }
        var shown = clients.filter(function (c) { return c.mapped && onScreen(c, monitors); });
        for (var client of shown) {
            var box = { x: client.at && client.at[0], y: client.at && client.at[1], w: client.size && client.size[0], h: client.size && client.size[1] };
            if (!rect(box)) return refusal("window-shape");
            if (contains(box, point)) {
                if (HyprlandLayer.inputProtectedClass(client.class))
                    return { ok: true, target: shellWindowTarget(client.class), cursor: cursor };
                // An overlapping client has no public stacking index. Refuse
                // that ambiguity rather than guessing which receives input.
                if (target !== null) return refusal("overlap");
                target = client;
            }
        }
    } else target = clients.find(function (c) { return c.mapped && c.address === active.address; }) || null;
    if (target === null && lowerLayer !== null) return { ok: true, target: { kind: "vgs", id: lowerLayer }, cursor: cursor };
    if (target === null || typeof target.class !== "string" || target.class === "") return refusal("target");
    if (HyprlandLayer.inputProtectedClass(target.class)) return { ok: true, target: shellWindowTarget(target.class), cursor: cursor };
    // DesktopEntries.heuristicLookup includes NoDisplay entries, unlike its
    // applications model (Quickshell v0.3.1 src/core/desktopentry.cpp:447–463,
    // 582). The owner supplies that lookup; all callers share this decision.
    var entry = lookup(target.class) || undefined;
    if (entry === undefined && Array.isArray(executables)) {
        // The lifecycle index binds an executable to the complete client
        // identity. A reused pid or address alone cannot classify a window.
        var identity = executables.find(function (e) {
            return Number.isInteger(target.pid) && target.pid > 0 && e.pid === target.pid
                && e.address === target.address && e.class === target.class;
        });
        if (identity !== undefined && typeof identity.executable === "string" && identity.executable[0] === "/") {
            var basename = function (value) { return typeof value === "string" ? value.slice(value.lastIndexOf("/") + 1) : ""; };
            var binary = basename(identity.executable);
            var matches = entries.filter(function (e) {
                return binary !== "" && Array.isArray(e.command) && basename(e.command[0]) === binary;
            });
            // Entries for one executable can name several launch modes.
            // Mixed terminal categories cannot prove which chord is safe.
            if (matches.length > 0 && matches.every(function (e) { return e.terminal === matches[0].terminal; })) entry = matches[0];
        }
    }
    if (entry === undefined) return refusal("unknown-application");
    return { ok: true, target: { kind: entry.terminal ? "terminal" : "application", id: entry.id,
        window: target.address }, cursor: cursor };
}

// Whether a client is on the screen: drawn (a background group tab is
// not, nor a window under a fullscreen or maximized one it is not allowed
// over: Hyprland 0.57.2 lists `visible` as mapped, accepting input and of
// non-zero alpha, and CWindow::isBlockedByFullscreen blocks input for any
// fullscreen mode), on a special workspace some monitor shows, or on the
// regular workspace its own monitor shows with no special workspace over it.
function onScreen(client, monitors) {
    if (client.visible === false) return false;
    var ws = client.workspace || {};
    var name = String(ws.name || "");
    if (name.indexOf("special:") === 0)
        return monitors.some(function (m) { return m.specialWorkspace && m.specialWorkspace.name === name; });
    var key = workspaceKey(ws);
    if (key === "") return false;
    return monitors.some(function (m) {
        return m.id === client.monitor && m.activeWorkspace && workspaceKey(m.activeWorkspace) === key && !(m.specialWorkspace && m.specialWorkspace.name);
    });
}

// What names a regular workspace in a j/clients or j/monitors reply, "" for
// none. A `name` is a display name any `renameworkspace` can repeat or
// empty. 0.57.0 writes the `address` and omits the `id` of a workspace with
// no number; 0.56.2 writes no `address`, and an `id` of 0 for none.
function workspaceKey(ws) {
    if (typeof ws.address === "string") return ws.address;
    return Number.isInteger(ws.id) && ws.id !== 0 ? String(ws.id) : "";
}

// Which window a reveal brings into view, from revealState's reading:
// { state: "reveal", address } for the window to focus, which is `named`
// when it is one of `addresses`, else the one the user focused last
// (lowest `focusHistoryID`, -1 never); { state: "shown", address } when
// that window is the active window and on the screen, so nothing moves;
// { state: "none" } when no window of `addresses` is mapped any more.
// `focusHistoryID` only ranks: the window focused last keeps 0 after the
// focus moves to an empty workspace, where no window has it.
function revealTarget(state, addresses, named) {
    var mapped = state.clients.filter(function (c) { return c.mapped && addresses.indexOf(String(c.address).toLowerCase()) !== -1; });
    if (mapped.length === 0) return { state: "none" };
    var rank = function (c) { return c.focusHistoryID < 0 ? Infinity : c.focusHistoryID; };
    var target = mapped.find(function (c) { return String(c.address).toLowerCase() === named; });
    if (target === undefined) target = mapped.reduce(function (a, b) { return rank(b) < rank(a) ? b : a; });
    var address = String(target.address).toLowerCase();
    var focused = String(state.active.address || "").toLowerCase() === address;
    return { state: focused && onScreen(target, state.monitors) && !minimized(target) ? "shown" : "reveal", address: address };
}

// Whether a bar click finds the window at ADDRESS in front, so its toggle
// hides it, from windowState's clients and monitors: the window is on the
// screen (onScreen) and no other mapped floating client, not hidden, on
// its workspace or pinned, overlaps it and draws above it. A window on a
// workspace no monitor shows, or under a special workspace, is not in
// front: hiding it would answer the click with nothing to see, so the
// toggle raises it as a summon does. onScreen already rejects a client
// Hyprland hides under fullscreen; a pinned client checks that same
// visibility field itself. Hyprland v0.57.0 draws tiled
// windows, then floating ones in its window list's order, then pinned ones
// (src/render/Renderer.cpp renderWorkspaceWindows); j/clients prints that
// list in order (src/ipc/s1/Commands.cpp clientsRequest), and a raise moves
// a window to its end (src/desktop/state/WindowState.cpp moveToTop). Focus
// alone restacks nothing (src/desktop/state/FocusState.cpp rawWindowFocus),
// so the window holding the keyboard is judged by its place in the list.
// A tiled window is never covered: no raise draws it above a floating one.
// No documented field names a stacking position: neither hyprctl's nor
// Quickshell 0.3.1's HyprlandToplevel
// (https://quickshell.org/docs/v0.3.1/types/Quickshell.Hyprland/HyprlandToplevel/),
// so this reads the list's order; revisit if Hyprland changes it.
// { ok: true, front } or { ok: false, error }.
function windowInFront(clients, monitors, address) {
    var want = String(address).toLowerCase();
    var box = function (c) { return { x: c.at && c.at[0], y: c.at && c.at[1], w: c.size && c.size[0], h: c.size && c.size[1] }; };
    var index = -1;
    for (var i = 0; i < clients.length; i++) {
        if (!clients[i] || !clients[i].mapped || String(clients[i].address).toLowerCase() !== want) continue;
        if (index !== -1) return { ok: false, error: "refused: cover=windows address=" + want };
        index = i;
    }
    if (index === -1) return { ok: false, error: "refused: cover=unmapped address=" + want };
    var self = clients[index], own = box(self), key = workspaceKey(self.workspace || {});
    if (!rect(own)) return { ok: false, error: "refused: cover=window-shape address=" + want };
    // A pinned floating window follows its monitor and draws above an open
    // special workspace (Hyprland v0.57.0 renders pinned windows last,
    // src/render/Renderer.cpp renderWorkspaceWindows), so only its monitor
    // and its own visibility decide whether it shows.
    var shown = self.pinned === true
        ? self.visible !== false && monitors.some(function (m) { return m.id === self.monitor; })
        : onScreen(self, monitors);
    if (!shown) return { ok: true, front: false };
    if (self.floating !== true) return { ok: true, front: true };
    for (var j = 0; j < clients.length; j++) {
        var c = clients[j];
        if (j === index || !c || !c.mapped || c.hidden === true || c.floating !== true) continue;
        if (c.pinned !== true && (key === "" || workspaceKey(c.workspace || {}) !== key)) continue;
        var other = box(c);
        if (!rect(other)) return { ok: false, error: "refused: cover=window-shape address=" + String(c.address) };
        if (other.x >= own.x + own.w || own.x >= other.x + other.w || other.y >= own.y + own.h || own.y >= other.y + other.h) continue;
        var above = (c.pinned === true && self.pinned !== true)
            || (c.pinned === true) === (self.pinned === true) && j > index;
        if (above) return { ok: true, front: false };
    }
    return { ok: true, front: true };
}

// ------------------------------------------------------- keyboard layout

// The keyboard layout switch, the `hyprland` capability's
// switchKeyboardLayout. `switchxkblayout` is a top-level hyprctl command,
// not a dispatcher: `hyprctl dispatch switchxkblayout ...` is refused in a
// Lua session as a syntax error, so the switch runs as its own argv. `all`
// moves every keyboard: `next`, `prev`, or the index of a layout in each keyboard's list, which Hyprland reads with
// std::stoi, so an index stays in its signed 32-bit range.
var LAYOUT_TARGET = {
    test: function (value) {
        return value === "next" || value === "prev" || (/^(0|[1-9][0-9]*)$/.test(value) && Number(value) < 2147483648);
    }
};

// Judge one switch: { ok: true, argv } or { ok: false, error } with a keyed
// line naming the refused target. TARGET is `next`, `prev`, or an index as
// a whole number or its decimal text.
function switchLayoutRequest(target) {
    var value = typeof target === "number" && Number.isInteger(target) ? String(target) : target;
    if (!(typeof value === "string" && LAYOUT_TARGET.test(value)))
        return { ok: false, error: "refused: layout=" + JSON.stringify(target === undefined ? null : target) + " want=next|prev|index" };
    return { ok: true, argv: ["hyprctl", "switchxkblayout", "all", value] };
}

// Hyprland 0.57.2 hlWindowRule reuses a named rule, and its RE2 matcher
// takes the whole field. Escape each literal before quoting the Lua string.
function captureRulesRequest(patterns, identity, usingLua) {
    if (usingLua !== true) return { ok: false, error: "refused: capture-rules=session=classic" };
    if (!Array.isArray(patterns) || patterns.some(p => typeof p !== "string" || !p || /[\x00-\x1f\x7f,]/.test(p))
            || patterns.join(",").length > 1024)
        return { ok: false, error: "refused: capture-rules=patterns" };
    if (identity === null ? patterns.length !== 0 : typeof identity !== "string" || !/^[0-9a-f]{32}$/.test(identity))
        return { ok: false, error: "refused: capture-rules=identity" };
    var regex = JSON.stringify("(?is).*(" + patterns.map(HyprlandLayer.windowTitlePattern).join("|") + ").*");
    var rules = ["class", "initial_class", "title", "initial_title"].map(function (field) {
        var name = 'hl.window_rule({ name = "vgs-capture-' + field + '", ';
        return name + (patterns.length ? "enabled = true, match = { " + field + " = " + regex + " }, no_screen_share = true" : "enabled = false") + " })";
    });
    rules.push("hl.exec_scheduled_prop_refresh_immediately()");
    // Hyprland 0.57.2's Lua reload rebuilds the state that owns the rules and this global.
    rules.push("vgs_capture_rules = " + (identity === null ? "nil" : JSON.stringify(identity)));
    return { ok: true, argv: ["hyprctl", "eval", rules.join("\n")] };
}

// Hyprland 0.57.2 prints Lua return values only for repl, not eval.
var CAPTURE_RULES_READ = ["repl", "return vgs_capture_rules"];

function monitorEvalRequest(lua, usingLua) {
    if (usingLua !== true)
        return { ok: false, error: "refused: monitor-eval=session=classic" };
    if (typeof lua !== "string" || lua === "" || !MONITOR_EVAL.test(lua) || lua.indexOf("hl." + "monitor({ ") !== 0)
        return { ok: false, error: "refused: monitor-eval=lua" };
    return { ok: true, argv: ["hyprctl", "eval", lua] };
}

// Build one request. Returns { ok: true, request } or { ok: false, error }
// with a keyed error line naming the dispatcher and the refused argument.
function request(name, args, usingLua) {
    if (!Object.prototype.hasOwnProperty.call(DISPATCHERS, name))
        return { ok: false, error: "refused: dispatcher=" + name + " unknown" };
    var d = DISPATCHERS[name];
    if (!Array.isArray(args) || args.length !== d.args.length)
        return { ok: false, error: "refused: dispatcher=" + name + " arguments=" + (Array.isArray(args) ? args.length : "none") + " want=" + d.args.length };
    var text = [];
    for (var i = 0; i < args.length; i++) {
        var value = typeof args[i] === "number" && isFinite(args[i]) ? String(args[i]) : args[i];
        if (typeof value !== "string" || !d.args[i].test(value))
            return { ok: false, error: "refused: dispatcher=" + name + " argument=" + i + " value=" + JSON.stringify(args[i]) };
        text.push(value);
    }
    return { ok: true, request: usingLua ? d.lua(text) : d.classic(text) };
}
