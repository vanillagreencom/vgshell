#!/usr/bin/env node
// Table-driven checks for shell/Core/Dispatch.js, loaded under node through
// bin/lib/qml-library.js: every dispatcher in both syntaxes, one refusal
// per argument class, the keyboard layout switch's argv and refusals, the
// group lock read's argv and the answers it takes, and a control per rule.
// The compositor-dispatchers
// smoke row also reads the new effects back from nested Hyprland.
"use strict";
const path = require("path");
const os = require("node:os");
const { spawnSync } = require("node:child_process");

const ctx = require("../bin/lib/qml-library.js").load(path.join(__dirname, "..", "shell", "Core", "Dispatch.js"));

let failures = 0;
function check(name, got, want) {
    const g = JSON.stringify(got), w = JSON.stringify(want);
    if (g === w) { console.log("  ok    " + name); return; }
    failures += 1;
    console.log("  FAIL  " + name + "\n        got  " + g + "\n        want " + w);
}

// rows: [dispatcher, args, lua request, classic request]
const formRows = [
    ["displayPower", ["on"], 'hl.dsp.dpms({ action = "enable" })', "dpms on"],
    ["displayPower", ["off"], 'hl.dsp.dpms({ action = "disable" })', "dpms off"],
    ["focusWorkspace", [2], "hl.dsp.focus({ workspace = \"2\" })", "workspace 2"],
    ["focusWorkspace", ["e+1"], "hl.dsp.focus({ workspace = \"e+1\" })", "workspace e+1"],
    ["focusWindow", ["0x55d0ac920c60"], "hl.dsp.focus({ window = \"address:0x55d0ac920c60\" })", "focuswindow address:0x55d0ac920c60"],
    ["moveWindowToWorkspace", ["0xabc", 3],
        'function() local w = hl.get_window("address:0xabc")'
        + ' if w then for _, tag in ipairs(w.tags) do if tag == "vgs-repin" then'
        + ' return { ok = false, error = "refused: moveWindowToWorkspace=restore-pin-first This window is minimized. Bring it back before you move it to another workspace." }'
        + ' end end end'
        + ' return hl.dispatch(hl.dsp.window.move({ workspace = "3", window = "address:0xabc", follow = false })) end',
        "movetoworkspacesilent 3,address:0xabc"],
    ["toggleSpecialWorkspace", ["magic"], "hl.dsp.workspace.toggle_special(\"magic\")", "togglespecialworkspace magic"],
    ["closeWindow", ["0xabc"], "hl.dsp.window.close({ window = \"address:0xabc\" })", "closewindow address:0xabc"],
    ["fullscreenWindow", ["fullscreen", "set"], 'hl.dsp.window.fullscreen({ mode = "fullscreen", action = "set" })', "fullscreen 0 set"],
    ["fullscreenWindow", ["fullscreen", "unset"], 'hl.dsp.window.fullscreen({ mode = "fullscreen", action = "unset" })', "fullscreen 0 unset"],
    ["fullscreenWindow", ["maximized", "toggle"], 'hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" })', "fullscreen 1 toggle"],
    ["floatWindow", ["0xabc", "toggle"], 'hl.dsp.window.float({ action = "toggle", window = "address:0xabc" })', "togglefloating address:0xabc"],
    ["floatWindow", ["0xabc", "set"], 'hl.dsp.window.float({ action = "enable", window = "address:0xabc" })', "setfloating address:0xabc"],
    ["floatWindow", ["0xabc", "unset"], 'hl.dsp.window.float({ action = "disable", window = "address:0xabc" })', "settiled address:0xabc"],
    ["lockActiveGroup", ["set"], 'hl.dsp.group.lock({ action = "enable" })', "lockactivegroup lock"],
    ["lockActiveGroup", ["unset"], 'hl.dsp.group.lock({ action = "disable" })', "lockactivegroup unlock"],
    ["lockActiveGroup", ["toggle"], 'hl.dsp.group.lock({ action = "toggle" })', "lockactivegroup toggle"],
    ["moveWindow", ["0xabc", -40, 0], 'hl.dsp.window.move({ x = -40, y = 0, relative = false, window = "address:0xabc" })', "movewindowpixel exact -40 0,address:0xabc"],
    ["resizeWindow", ["0xabc", 640, "480"], 'hl.dsp.window.resize({ x = 640, y = 480, relative = false, window = "address:0xabc" })', "resizewindowpixel exact 640 480,address:0xabc"],
    ["resizeWindow", ["0xABC", 1, 2147483647], 'hl.dsp.window.resize({ x = 1, y = 2147483647, relative = false, window = "address:0xABC" })', "resizewindowpixel exact 1 2147483647,address:0xABC"],
    ["hideFromCapture", ["0xabc", "set"], 'hl.dsp.window.set_prop({ prop = "no_screen_share", value = "1", window = "address:0xabc" })', "setprop address:0xabc no_screen_share 1"],
    ["hideFromCapture", ["0xabc", "unset"], 'hl.dsp.window.set_prop({ prop = "no_screen_share", value = "unset", window = "address:0xabc" })', "setprop address:0xabc no_screen_share unset"],
    ["focusMonitor", ["DP-1"], 'hl.dsp.focus({ monitor = "DP-1" })', "focusmonitor DP-1"],
    ["focusMonitor", [0], 'hl.dsp.focus({ monitor = "0" })', "focusmonitor 0"],
    ["focusMonitor", ["+1"], 'hl.dsp.focus({ monitor = "+1" })', "focusmonitor +1"],
    ["focusMonitor", ["desc:Built-in"], 'hl.dsp.focus({ monitor = "desc:Built-in" })', "focusmonitor desc:Built-in"],
    ["moveCursor", [120, -30], 'hl.dsp.cursor.move({ x = 120, y = -30 })', "movecursor 120 -30"],
    ["moveCursor", [-2147483648, 2147483647], 'hl.dsp.cursor.move({ x = -2147483648, y = 2147483647 })', "movecursor -2147483648 2147483647"],
    ["sendShortcut", ["CTRL", "v"], 'hl.dsp.send_shortcut({ mods = "CTRL", key = "v" })', "sendshortcut CTRL,v, "],
    ["sendShortcut", ["CTRL_SHIFT", "Insert"], 'hl.dsp.send_shortcut({ mods = "CTRL_SHIFT", key = "Insert" })', "sendshortcut CTRL_SHIFT,Insert, "],
];

// rows: [name, dispatcher, args, want error]
const refusalRows = [
    ...["", "toggle", "enable", "disable", "ON", "off DP-1", 'off" })', null, true, 1, {}].map(value =>
        ["power state " + JSON.stringify(value), "displayPower", [value], "refused: dispatcher=displayPower argument=0 value=" + JSON.stringify(value)]),
    ["power names no output", "displayPower", ["off", "DP-1"], "refused: dispatcher=displayPower arguments=2 want=1"],
    ["power needs a state", "displayPower", [], "refused: dispatcher=displayPower arguments=0 want=1"],
    ["unknown dispatcher", "exec", ["x"], "refused: dispatcher=exec unknown"],
    ["prototype name is unknown", "constructor", [], "refused: dispatcher=constructor unknown"],
    ["too few arguments", "moveWindowToWorkspace", ["0xabc"], "refused: dispatcher=moveWindowToWorkspace arguments=1 want=2"],
    ["arguments not a list", "focusWorkspace", "2", "refused: dispatcher=focusWorkspace arguments=none want=1"],
    ["a quote cannot end the Lua string", "focusWorkspace", ["1\" }) hl.dsp.exec_cmd(\"x"], "refused: dispatcher=focusWorkspace argument=0 value=\"1\\\" }) hl.dsp.exec_cmd(\\\"x\""],
    ["a comma cannot split the classic arguments", "moveWindowToWorkspace", ["0xabc", "3,address:0xdef"], "refused: dispatcher=moveWindowToWorkspace argument=1 value=\"3,address:0xdef\""],
    ["a space cannot add a classic argument", "toggleSpecialWorkspace", ["a b"], "refused: dispatcher=toggleSpecialWorkspace argument=0 value=\"a b\""],
    ["an address must be hexadecimal", "focusWindow", ["0xzz"], "refused: dispatcher=focusWindow argument=0 value=\"0xzz\""],
    ["a backslash is refused", "focusWorkspace", ["a\\"], "refused: dispatcher=focusWorkspace argument=0 value=\"a\\\\\""],
    ["NaN is not a workspace", "focusWorkspace", [NaN], "refused: dispatcher=focusWorkspace argument=0 value=null"],
    ["fullscreen mode is an enum", "fullscreenWindow", ["2", "set"], 'refused: dispatcher=fullscreenWindow argument=0 value="2"'],
    ["fullscreen action is an enum", "fullscreenWindow", ["fullscreen", "enable"], 'refused: dispatcher=fullscreenWindow argument=1 value="enable"'],
    ["fullscreen cannot take an address", "fullscreenWindow", ["fullscreen", "set", "0xabc"], "refused: dispatcher=fullscreenWindow arguments=3 want=2"],
    ["float address is checked", "floatWindow", ["0xabc,0xdef", "set"], 'refused: dispatcher=floatWindow argument=0 value="0xabc,0xdef"'],
    ["float action is an enum", "floatWindow", ["0xabc", true], "refused: dispatcher=floatWindow argument=1 value=true"],
    ["group lock takes no Hyprland word, which toggles", "lockActiveGroup", ["lock"], 'refused: dispatcher=lockActiveGroup argument=0 value="lock"'],
    ["group lock action is an enum", "lockActiveGroup", ["bogus"], 'refused: dispatcher=lockActiveGroup argument=0 value="bogus"'],
    ["empty group lock action is refused", "lockActiveGroup", [""], 'refused: dispatcher=lockActiveGroup argument=0 value=""'],
    ["group lock action cannot add a classic argument", "lockActiveGroup", ["set toggle"], 'refused: dispatcher=lockActiveGroup argument=0 value="set toggle"'],
    ["group lock action cannot end the Lua string", "lockActiveGroup", ['set" })'], 'refused: dispatcher=lockActiveGroup argument=0 value="set\\" })"'],
    ["group lock names no window", "lockActiveGroup", ["0xabc", "set"], "refused: dispatcher=lockActiveGroup arguments=2 want=1"],
    ["move address is checked", "moveWindow", ["active", 0, 0], 'refused: dispatcher=moveWindow argument=0 value="active"'],
    ["move x cannot carry Lua", "moveWindow", ["0xabc", "0;hl.dsp.exit()", 0], 'refused: dispatcher=moveWindow argument=1 value="0;hl.dsp.exit()"'],
    ["move y must be an integer", "moveWindow", ["0xabc", 0, 1.5], 'refused: dispatcher=moveWindow argument=2 value=1.5'],
    ["resize address is checked", "resizeWindow", ["0xgg", 640, 480], 'refused: dispatcher=resizeWindow argument=0 value="0xgg"'],
    ["resize width must be positive", "resizeWindow", ["0xabc", 0, 480], "refused: dispatcher=resizeWindow argument=1 value=0"],
    ["resize height must be positive", "resizeWindow", ["0xabc", 640, -1], "refused: dispatcher=resizeWindow argument=2 value=-1"],
    ["resize width must be an integer", "resizeWindow", ["0xabc", "1.5", 480], 'refused: dispatcher=resizeWindow argument=1 value="1.5"'],
    ["resize height cannot add an argument", "resizeWindow", ["0xabc", 640, "480,address:0xdef"], 'refused: dispatcher=resizeWindow argument=2 value="480,address:0xdef"'],
    ["capture address is checked", "hideFromCapture", ["class:mail", "set"], 'refused: dispatcher=hideFromCapture argument=0 value="class:mail"'],
    ["capture action is a word", "hideFromCapture", ["0xabc", "toggle"], 'refused: dispatcher=hideFromCapture argument=1 value="toggle"'],
    ["monitor cannot end a Lua string", "focusMonitor", ['DP-1"'], 'refused: dispatcher=focusMonitor argument=0 value="DP-1\\\""'],
    ["monitor cannot add a classic argument", "focusMonitor", ["DP-1 DP-2"], 'refused: dispatcher=focusMonitor argument=0 value="DP-1 DP-2"'],
    ["empty monitor is refused", "focusMonitor", [""], 'refused: dispatcher=focusMonitor argument=0 value=""'],
    ["cursor x must be finite", "moveCursor", [Infinity, 0], "refused: dispatcher=moveCursor argument=0 value=null"],
    ["cursor y must be an integer", "moveCursor", [0, "1e2"], 'refused: dispatcher=moveCursor argument=1 value="1e2"'],
    ["cursor x cannot overflow stoi", "moveCursor", [2147483648, 0], "refused: dispatcher=moveCursor argument=0 value=2147483648"],
    ["cursor y cannot underflow stoi", "moveCursor", [0, -2147483649], "refused: dispatcher=moveCursor argument=1 value=-2147483649"],
    ["cursor x cannot use Lua's leading-zero spelling", "moveCursor", ["01", 0], 'refused: dispatcher=moveCursor argument=0 value="01"'],
    ["cursor y cannot be an object", "moveCursor", [0, {}], "refused: dispatcher=moveCursor argument=1 value={}"],
    ["shortcut modifiers are named", "sendShortcut", ["HYPER", "v"], 'refused: dispatcher=sendShortcut argument=0 value="HYPER"'],
    ["shortcut modifiers cannot be empty", "sendShortcut", ["", "v"], 'refused: dispatcher=sendShortcut argument=0 value=""'],
    ["shortcut modifiers cannot add a classic field", "sendShortcut", ["CTRL,v,class:x", "v"], 'refused: dispatcher=sendShortcut argument=0 value="CTRL,v,class:x"'],
    ["shortcut modifiers cannot hold a space", "sendShortcut", ["CTRL SHIFT", "v"], 'refused: dispatcher=sendShortcut argument=0 value="CTRL SHIFT"'],
    ["shortcut key cannot end the Lua string", "sendShortcut", ["CTRL", 'v" })'], 'refused: dispatcher=sendShortcut argument=1 value="v\\" })"'],
    ["shortcut key cannot name a window", "sendShortcut", ["CTRL", "v,class:x"], 'refused: dispatcher=sendShortcut argument=1 value="v,class:x"'],
    ["shortcut key cannot be a pointer button", "sendShortcut", ["CTRL", "mouse:272"], 'refused: dispatcher=sendShortcut argument=1 value="mouse:272"'],
    ["shortcut key cannot be a key code", "sendShortcut", ["CTRL", 36], "refused: dispatcher=sendShortcut argument=1 value=36"],
    ["shortcut cannot take a window", "sendShortcut", ["CTRL", "v", "0xabc"], "refused: dispatcher=sendShortcut arguments=3 want=2"],
];

function verifyDispatch(lib, report, forms = formRows) {
    let bad = 0;
    const row = (name, got, want) => {
        if (JSON.stringify(got) !== JSON.stringify(want)) bad += 1;
        if (report) check(name, got, want);
    };
    for (const [name, args, lua, classic] of forms) {
        row("lua " + name + " " + JSON.stringify(args), lib.request(name, args, true), { ok: true, request: lua });
        row("classic " + name + " " + JSON.stringify(args), lib.request(name, args, false), { ok: true, request: classic });
    }
    for (const name of lib.PLUGIN_DISPATCHERS)
        row("plugin dispatcher " + name + " has a form row", forms.some(r => r[0] === name), true);
    row("the provider exposes every supported operation", lib.PLUGIN_DISPATCHERS.slice().sort(),
        ["closeWindow", "displayPower", "floatWindow", "focusMonitor", "focusWindow", "focusWorkspace", "fullscreenWindow", "hideFromCapture", "lockActiveGroup", "moveCursor", "moveWindow", "moveWindowToWorkspace", "resizeWindow", "sendShortcut", "toggleSpecialWorkspace"]);
    for (const [name, dispatcher, args, want] of refusalRows) {
        for (const lua of [true, false]) {
            const r = lib.request(dispatcher, args, lua);
            row("refusal " + (lua ? "lua: " : "classic: ") + name, r.ok ? "accepted" : r.error, want);
        }
    }
    return bad;
}
verifyDispatch(ctx, true);

// A silent move cannot repin a window on an arbitrary destination. Read
// the tag at dispatch time, including when the window changed in the queue.
const workspaceMove = ctx.request("moveWindowToWorkspace", ["0xabc", 3], true).request;
const moveRun = spawnSync("lua", ["-"], { encoding: "utf8", timeout: 10000, input: [
    'local w = { workspace = "special:vgs-away", tags = { "other", "vgs-repin" } }',
    'hl = { dsp = { window = {} } }',
    'function hl.get_window(a) if a == "address:0xabc" then return w end end',
    'function hl.dispatch(f) return f() end',
    'function hl.dsp.window.move(a) return function()',
    '    assert(a.window == "address:0xabc" and a.follow == false)',
    '    w.workspace = a.workspace; return { ok = true }',
    'end end',
    'local move = ' + workspaceMove,
    'local refused = hl.dispatch(move)',
    'assert(not refused.ok and refused.error:find("This window is minimized", 1, true))',
    'assert(w.workspace == "special:vgs-away" and w.tags[2] == "vgs-repin")',
    'w.tags = { "other" }; assert(hl.dispatch(move).ok and w.workspace == "3")'
].join("\n") });
check("the silent move preserves a pending pin and moves ordinary windows", moveRun.stderr, "");
check("the silent workspace move callbacks ran", moveRun.status, 0);
// These replies come from the queue, including transport failure words.
for (const [text, want] of [
    ['[{"dpmsStatus":true},{"dpmsStatus":true}]', { ok: true, on: true, off: false }],
    ['[{"dpmsStatus":false},{"dpmsStatus":false}]', { ok: true, on: false, off: true }],
    ['[{"dpmsStatus":true},{"dpmsStatus":false}]', { ok: true, on: false, off: false }],
    ...['[]', '{}', 'null', '[null]', '[{}]', '[{"dpmsStatus":"false"}]', '[{"dpmsStatus":true},{}]', '', 'ok', 'exit=1'].map(text =>
        [text, { ok: false, error: "refused: display-power=monitors " + JSON.stringify(text) }])
]) check("power reading " + text, ctx.displayPowerState(text), want);
check("control: a plugin dispatcher without form rows fails coverage", verifyDispatch(ctx, false, formRows.filter(r => r[0] !== "moveCursor")), 1);

function verifyMonitorEval(lib, report) {
    let bad = 0;
    const row = (name, got, want) => {
        if (JSON.stringify(got) !== JSON.stringify(want)) bad += 1;
        if (report) check(name, got, want);
    };
    row("monitor eval: accepted in Lua sessions", lib.monitorEvalRequest('hl.monitor({ output = "DP-1", scale = 2 })', true),
        { ok: true, argv: ["hyprctl", "eval", 'hl.monitor({ output = "DP-1", scale = 2 })'] });
    row("monitor eval: classic sessions are refused", lib.monitorEvalRequest('hl.monitor({ output = "DP-1", scale = 2 })', false),
        { ok: false, error: "refused: monitor-eval=session=classic" });
    row("monitor eval: a non-monitor Lua string is refused", lib.monitorEvalRequest('hl.exec("x")', true),
        { ok: false, error: "refused: monitor-eval=lua" });
    row("monitor eval: empty Lua is refused", lib.monitorEvalRequest("", true), { ok: false, error: "refused: monitor-eval=lua" });
    return bad;
}
failures += verifyMonitorEval(ctx, true);

// Exercise the Lua boundary with quotes, regex operators and a literal backslash.
const patterns = ['a.b[1]"\\', "vault (2)"];
const identity = "0123456789abcdef".repeat(2);
const on = ctx.captureRulesRequest(patterns, identity, true);
const off = ctx.captureRulesRequest([], null, true);
const rules = spawnSync("lua", ["-"], { encoding: "utf8", env: { PATH: "/usr/bin:/bin", LANG: "C" }, input: `
hl = { window_rule = function(r)
    local field, pattern = next(r.match or {})
    print(r.name, tostring(r.enabled), field or "-", pattern or "-", tostring(r.no_screen_share))
end, exec_scheduled_prop_refresh_immediately = function() print("refresh") end }
${on.argv[2]}
print(vgs_capture_rules)
${off.argv[2]}
print(vgs_capture_rules)
` });
const fields = ["class", "initial_class", "title", "initial_title"];
const literal = '(?is).*(a\\.b\\[1\\]"\\\\|vault \\(2\\)).*';
check("capture rules eval", on.argv.slice(0, 2), ["hyprctl", "eval"]);
check("capture rules read", ctx.CAPTURE_RULES_READ, ["repl", "return vgs_capture_rules"]);
check("capture rules literal and cleanup", rules.stdout.trim().split("\n"), [
    ...fields.map(field => ["vgs-capture-" + field, "true", field, literal, "true"].join("\t")), "refresh", identity,
    ...fields.map(field => ["vgs-capture-" + field, "false", "-", "-", "nil"].join("\t")), "refresh", "nil"
]);
for (const bad of [null, ["a\nb"], ["a,b"], [""], [1], ["x".repeat(1025)]])
    check("invalid capture pattern", ctx.captureRulesRequest(bad, identity, true).ok, false);
for (const bad of [null, undefined, 1, "", identity.toUpperCase(), identity + "\n", identity.slice(1)])
    check("invalid capture identity", ctx.captureRulesRequest(patterns, bad, true).error, "refused: capture-rules=identity");
check("capture with no private patterns still sets an identity", ctx.captureRulesRequest([], identity, true).ok, true);
check("classic session refuses capture rules", ctx.captureRulesRequest(patterns, identity, false).ok, false);

// The group lock read: its argv, which runs the core's own Lua chunk, the
// classic refusal, and the queue answers it takes as a state or refuses.
function verifyGroupLock(lib, report) {
    let bad = 0;
    const row = (name, got, want) => {
        if (JSON.stringify(got) !== JSON.stringify(want)) bad += 1;
        if (report) check(name, got, want);
    };
    row("group lock: the read runs the core's chunk through repl", lib.groupLockReadRequest(true), { ok: true, argv: ["hyprctl", "repl",
        'local w = hl.get_active_window() if w == nil then return "none" end if w.group == nil then return "ungrouped" end'
        + ' if w.group.locked == true then return "locked" end if w.group.locked == false then return "unlocked" end'
        + ' return "locked=" .. tostring(w.group.locked)'] });
    row("group lock: a classic session is refused", lib.groupLockReadRequest(false), { ok: false, error: "refused: group-lock=session=classic" });
    // rows: [name, queue answer, want]
    const answers = [
        ["a locked group", "locked", { ok: true, state: "locked" }],
        ["an unlocked group", "unlocked", { ok: true, state: "unlocked" }],
        ["a window in no group", "ungrouped", { ok: true, state: "ungrouped" }],
        ["no focused window", "none", { ok: true, state: "none" }],
        ["a bare boolean", "true", { ok: false, error: 'refused: group-lock="true"' }],
        ["a nil result", "nil", { ok: false, error: 'refused: group-lock="nil"' }],
        ["a lock field that is no boolean", "locked=nil", { ok: false, error: 'refused: group-lock="locked=nil"' }],
        ["a Lua error", 'exit=7 reply="error: [string \\"local w\\"]:1: attempt to index a nil value"', { ok: false, error: 'refused: group-lock="exit=7 reply=\\"error: [string \\\\\\"local w\\\\\\"]:1: attempt to index a nil value\\""' }],
        ["an empty answer", "", { ok: false, error: 'refused: group-lock=""' }],
        ["a transport that did not start", "dispatch-start=failed", { ok: false, error: 'refused: group-lock="dispatch-start=failed"' }]
    ];
    for (const [name, answer, want] of answers) row("group lock state: " + name, lib.groupLockState(answer), want);
    return bad;
}
failures += verifyGroupLock(ctx, true);

// Bringing a window into view: the request's judge, what a Hyprland event
// means to a waiting reveal and which window a reveal focuses. Every value
// is written out by hand; verifyReveal answers how many rows failed, so
// the controls below can require a mutant to fail it.
function verifyReveal(lib, report) {
    let bad = 0;
    const row = (name, got, want) => {
        const ok = JSON.stringify(got) === JSON.stringify(want);
        if (!ok) bad += 1;
        if (report) check(name, got, want);
    };
    // rows: [name, addresses, want]
    const requests = [
        ["one window", ["0xABC"], { ok: true, addresses: ["0xabc"] }],
        ["each window once", ["0xabc", "0xABC", "0xdef"], { ok: true, addresses: ["0xabc", "0xdef"] }],
        ["no window", [], { ok: false, error: "refused: reveal windows=0 want=1-16" }],
        ["not a list", "0xabc", { ok: false, error: "refused: reveal windows=none want=1-16" }],
        ["past the bound", Array.from({ length: 17 }, (_, i) => "0x" + (i + 1)), { ok: false, error: "refused: reveal windows=17 want=1-16" }],
        ["an address that is not hexadecimal", ["0xabc", "0xzz"], { ok: false, error: "refused: reveal window=1 value=\"0xzz\"" }],
        ["an address that is not text", [12], { ok: false, error: "refused: reveal window=0 value=12" }]
    ];
    for (const [name, addresses, want] of requests) row("reveal request: " + name, lib.revealRequest(addresses), want);
    const focusRequests = [
        ["a classic focus", "0xabc", false, { ok: true, request: "focuswindow address:0xabc" }],
        ["an unchecked address cannot reach Lua", "0xzz", true, { ok: false, error: 'refused: dispatcher=focusWindow argument=0 value="0xzz"' }]
    ];
    for (const [name, address, lua, want] of focusRequests) row("reveal focus: " + name, lib.revealFocusRequest(address, lua), want);
    row("a classic session refuses Minimize", lib.minimizeRequest("0xabc", false).ok, false);
    row("a selector cannot reach Minimize", lib.minimizeRequest("class:all", true).ok, false);
    row("an empty address cannot minimize the focused window", lib.minimizeRequest("", true).ok, false);
    row("the hidden workspace opening needs recovery", lib.awayOpened("activespecial", "special:vgs-away,DP-2"), true);
    row("a pad opening needs no recovery", lib.awayOpened("activespecial", "special:vgs-away-other,DP-2"), false);
    row("avoid a second recovery for the same opening", lib.awayOpened("activespecialv2", "special:vgs-away,special:vgs-away,DP-2"), false);
    const hidden = { mapped: true, workspace: { type: "special", name: "special:vgs-away" } };
    row("startup finds minimized windows outside the executable index",
        lib.inputExecutableClients(JSON.stringify([hidden])).away, true);
    row("a regular workspace with the same display name stays put",
        lib.inputExecutableClients(JSON.stringify([{ workspace: { type: "normal", name: "special:vgs-away" } }])).away, false);
    // Exercise the emitted callbacks. Only the window and its tags survive
    // between Minimize and the fresh callback that brings it back.
    const program = [
        'local front = { name = "docs" }',
        'local w = { workspace = front, pinned = true, tags = {} }',
        'local sibling = { workspace = { name = "special:vgs-away", addressable_name = "special:vgs-away" }, tags = {} }',
        'local active = w',
        'hl = { dsp = { window = {} }, get_active_window = function() return active end,',
        '    get_active_monitor = function() return { active_workspace = front } end,',
        '    get_window = function(a) if a == "address:0xabc" then return w end end }',
        'function hl.dispatch(f) return f() or { ok = true } end',
        'function hl.dsp.window.tag(a) return function() a.window.tags = a.tag:sub(1,1) == "+" and { a.tag:sub(2) } or {} end end',
        'function hl.dsp.window.pin(a) return function() a.window.pinned = a.action == "enable" end end',
        'function hl.dsp.window.move(a) return function()',
        '    assert(not a.window.pinned)',
        '    a.window.workspace = type(a.workspace) == "string" and { name = a.workspace, addressable_name = a.workspace } or a.workspace',
        '    if a.follow then active = a.window end',
        'end end',
        'function hl.dsp.focus(a) return function() active = hl.get_window(a.window); assert(active) end end',
        'local minimize = ' + lib.minimizeRequest(undefined, true).request,
        'local reveal = ' + lib.revealFocusRequest("0xabc", true).request,
        'local recover = ' + lib.recoverAwayRequest().request,
        'local restore = ' + lib.restoreAllRequest().request,
        'minimize(); assert(w.workspace.name == "special:vgs-away" and not w.pinned and #w.tags == 1)',
        'active = sibling; reveal(); assert(active == w and w.workspace == front and w.pinned and #w.tags == 0)',
        'assert(sibling.workspace.name == "special:vgs-away")',
        'recover(); assert(sibling.workspace.name == "special:vgs-away")',
        'active = sibling; recover(); assert(sibling.workspace == front and active == sibling)',
        'active = sibling; reveal(); assert(active == w)',
        'minimize(); active = sibling; hl.get_windows = function() return { w, sibling } end',
        'restore(); assert(w.pinned and w.workspace == front and #w.tags == 0 and active == sibling)',
        'active = w; hl.dsp.window.move = function() return function() return { ok = false } end end',
        'assert(not minimize().ok and w.pinned and #w.tags == 0)',
        'hl.dsp.window.pin = hl.dsp.window.move',
        'assert(not minimize().ok and w.pinned and #w.tags == 0)',
        'w = nil; reveal(); assert(active ~= nil)'
    ].join("\n");
    const run = spawnSync("lua", ["-"], { input: program, encoding: "utf8", timeout: 10000 });
    row("Lua Minimize, restore, recovery and close race", run.stderr, "");
    row("Lua callbacks executed", run.status, 0);
    row("a direct Lua focus still reaches Hyprland's refusal", lib.request("focusWindow", ["0xabc"], true), { ok: true, request: 'hl.dsp.focus({ window = "address:0xabc" })' });
    // rows: [name, event, data, want]
    const events = [
        ["the application focused its window", "activewindowv2", "ABC", { by: "sender", address: "0xabc" }],
        ["the application asked for its window", "urgent", "def", { by: "named", address: "0xdef" }],
        ["another window took the focus", "activewindowv2", "123", { by: "" }],
        ["focus left every window", "activewindowv2", "", { by: "" }],
        ["another event naming the window", "closewindow", "abc", { by: "" }]
    ];
    for (const [name, event, data, want] of events) row("reveal event: " + name, lib.revealEvent(["0xabc", "0xdef"], event, data), want);
    // A client on workspace 1 of monitor 0 unless told otherwise; a
    // monitor showing workspace `ws` and special workspace `special` ("" for
    // none).
    const client = (address, focusHistoryID, extra) => Object.assign({ address: address, mapped: true, visible: true, monitor: 0, workspace: { id: 1, name: "1" }, focusHistoryID: focusHistoryID }, extra || {});
    const monitor = (id, ws, special) => ({ id: id, activeWorkspace: { id: ws, name: String(ws) }, specialWorkspace: special ? { id: -98, name: "special:" + special } : { id: 0, name: "" } });
    const shows1 = [monitor(0, 1, "")];
    const state = (clients, active, monitors) => ({ clients: clients, active: active, monitors: monitors || shows1 });
    // rows: [name, state, named, want]
    const targets = [
        ["the window focused last", state([client("0xabc", 3), client("0xdef", 1), client("0x999", 2)], {}), "", { state: "reveal", address: "0xdef" }],
        ["a window never focused comes last", state([client("0xabc", -1), client("0xdef", 4)], {}), "", { state: "reveal", address: "0xdef" }],
        ["the window the application asked for", state([client("0xabc", 3), client("0xdef", 1)], {}), "0xabc", { state: "reveal", address: "0xabc" }],
        ["the active window on the screen moves nothing", state([client("0xABC", 0), client("0xdef", 1)], { address: "0xabc" }), "", { state: "shown", address: "0xabc" }],
        ["the window focused last with no window active, as on an empty workspace", state([client("0xabc", 0), client("0xdef", 1)], {}, [monitor(0, 5, "")]), "", { state: "reveal", address: "0xabc" }],
        ["the window focused last while another window is active", state([client("0xabc", 0), client("0x999", 1)], { address: "0x999" }), "", { state: "reveal", address: "0xabc" }],
        ["the active window whose workspace its monitor does not show", state([client("0xabc", 0)], { address: "0xabc" }, [monitor(0, 5, "")]), "", { state: "reveal", address: "0xabc" }],
        ["the active window under a special workspace", state([client("0xabc", 0)], { address: "0xabc" }, [monitor(0, 1, "scratch")]), "", { state: "reveal", address: "0xabc" }],
        ["the active window on a special workspace a monitor shows", state([client("0xabc", 0, { workspace: { id: -98, name: "special:scratch" } })], { address: "0xabc" }, [monitor(1, 1, "scratch")]), "", { state: "shown", address: "0xabc" }],
        ["the active window on the open minimized workspace still needs bringing back", state([client("0xabc", 0, { workspace: { type: "special", name: "special:vgs-away" } })], { address: "0xabc" }, [monitor(0, 1, "vgs-away")]), "0xabc", { state: "reveal", address: "0xabc" }],
        ["the active window on a hidden special workspace", state([client("0xabc", 0, { workspace: { id: -98, name: "special:scratch" } })], { address: "0xabc" }), "", { state: "reveal", address: "0xabc" }],
        ["the active window its own monitor does not show", state([client("0xabc", 0, { monitor: 1 })], { address: "0xabc" }, [monitor(0, 1, ""), monitor(1, 7, "")]), "", { state: "reveal", address: "0xabc" }],
        ["the active window on a 0.57.0 monitor with no special workspace id", state([client("0xabc", 0)], { address: "0xabc" }, [{ id: 0, activeWorkspace: { address: "1", id: 1, type: "normal", name: "1" }, specialWorkspace: { address: "", type: "", name: "" } }]), "", { state: "shown", address: "0xabc" }],
        ["the active window on a named workspace its monitor does not show, 0.57.0", state([client("0xabc", 0, { workspace: { address: "web", type: "normal", name: "web" } })], { address: "0xabc" }, [{ id: 0, activeWorkspace: { address: "docs", type: "normal", name: "docs" }, specialWorkspace: { address: "", type: "", name: "" } }]), "", { state: "reveal", address: "0xabc" }],
        ["the active window on a named workspace its monitor shows, 0.57.0", state([client("0xabc", 0, { workspace: { address: "web", type: "normal", name: "web" } })], { address: "0xabc" }, [{ id: 0, activeWorkspace: { address: "web", type: "normal", name: "web" }, specialWorkspace: { address: "", type: "", name: "" } }]), "", { state: "shown", address: "0xabc" }],
        ["the active window on a workspace sharing its display name with the one shown, 0.57.0", state([client("0xabc", 0, { workspace: { address: "1", id: 1, type: "normal", name: "web" } })], { address: "0xabc" }, [{ id: 0, activeWorkspace: { address: "2", id: 2, type: "normal", name: "web" }, specialWorkspace: { address: "", type: "", name: "" } }]), "", { state: "reveal", address: "0xabc" }],
        ["the active window on a workspace sharing its display name with the one shown, 0.56.2", state([client("0xabc", 0, { workspace: { id: 1, name: "web" } })], { address: "0xabc" }, [{ id: 0, activeWorkspace: { id: 2, name: "web" }, specialWorkspace: { id: 0, name: "" } }]), "", { state: "reveal", address: "0xabc" }],
        ["the active window on a shown workspace renamed to nothing, 0.57.0", state([client("0xabc", 0, { workspace: { address: "4", id: 4, type: "normal", name: "" } })], { address: "0xabc" }, [{ id: 0, activeWorkspace: { address: "4", id: 4, type: "normal", name: "" }, specialWorkspace: { address: "", type: "", name: "" } }]), "", { state: "shown", address: "0xabc" }],
        ["the active window on a shown workspace renamed to nothing, 0.56.2", state([client("0xabc", 0, { workspace: { id: 4, name: "" } })], { address: "0xabc" }, [{ id: 0, activeWorkspace: { id: 4, name: "" }, specialWorkspace: { id: 0, name: "" } }]), "", { state: "shown", address: "0xabc" }],
        ["the active window with no workspace, 0.57.0", state([client("0xabc", 0, { workspace: { address: "", type: "", name: "" } })], { address: "0xabc" }, [{ id: 0, activeWorkspace: { address: "", type: "", name: "" }, specialWorkspace: { address: "", type: "", name: "" } }]), "", { state: "reveal", address: "0xabc" }],
        ["the active window with no workspace, 0.56.2", state([client("0xabc", 0, { workspace: { id: 0, name: "" } })], { address: "0xabc" }, [{ id: 0, activeWorkspace: { id: 0, name: "" }, specialWorkspace: { id: 0, name: "" } }]), "", { state: "reveal", address: "0xabc" }],
        ["an active background group tab", state([client("0xabc", 0, { visible: false })], { address: "0xabc" }), "", { state: "reveal", address: "0xabc" }],
        ["an unmapped window is none", state([client("0xabc", 1, { mapped: false })], {}), "", { state: "none" }],
        ["no window of the application", state([client("0x999", 0)], { address: "0x999" }), "", { state: "none" }]
    ];
    for (const [name, st, named, want] of targets) row("reveal target: " + name, lib.revealTarget(st, ["0xabc", "0xdef"], named), want);
    // rows: [name, reply text, want]; the reply is hyprctl --batch's.
    const replies = [
        ["three replies", '[{"address": "0xabc"}]\n\n\n{"address": "0xabc"}\n\n\n[{"id": 0}]\n', { ok: true, clients: [{ address: "0xabc" }], active: { address: "0xabc" }, monitors: [{ id: 0 }] }],
        ["no active window", '[]\n\n\n{}\n\n\n[]', { ok: true, clients: [], active: {}, monitors: [] }],
        ["a reply missing", '[]\n\n\n{}', { ok: false, error: "refused: reveal state=parts count=2 want=3" }],
        ["a reply that is no JSON", '[]\n\n\nok\n\n\n[]', { ok: false, error: "refused: reveal state=unparsed part=1" }],
        ["replies in another order", '{}\n\n\n[]\n\n\n[]', { ok: false, error: "refused: reveal state=shape want=clients,activewindow,monitors" }]
    ];
    for (const [name, text, want] of replies) row("reveal state: " + name, lib.revealState(text), want);
    row("reveal state request asks for the three in that order", lib.REVEAL_STATE_REQUEST, "j/clients;j/activewindow;j/monitors");
    row("batch replies split a hyprctl batch", lib.batchReplies("one\n\n\ntwo\n", 2, "batch"), { ok: true, parts: ["one", "two"] });
    const workspaces = [
        ["the two replies", '[{"id":1}]\n\n\n[{"name":"DP-1"}]\n', { ok: true, workspaces: [{ id: 1 }], monitors: [{ name: "DP-1" }] }],
        ["a reply missing", '[]', { ok: false, error: "refused: workspace state=parts count=1 want=2" }],
        ["a reply that is no JSON", '[]\n\n\nok', { ok: false, error: "refused: workspace state=unparsed part=1" }],
        ["an object in place of a list", '{}\n\n\n[]', { ok: false, error: "refused: workspace state=shape want=workspaces,monitors" }],
        ["a null reply", 'null\n\n\n[]', { ok: false, error: "refused: workspace state=shape want=workspaces,monitors" }]
    ];
    for (const [name, text, want] of workspaces) row("workspace state: " + name, lib.workspaceState(text), want);
    row("workspace state request asks for the two in that order", lib.WORKSPACE_STATE_REQUEST, "j/workspaces;j/monitors");
    const windows = [
        ["the two replies", '[{"address":"0xabc"}]\n\n\n[{"id":0}]\n', { ok: true, clients: [{ address: "0xabc" }], monitors: [{ id: 0 }] }],
        ["no window", '[]\n\n\n[{"id":0}]', { ok: true, clients: [], monitors: [{ id: 0 }] }],
        ["a reply missing", '[]', { ok: false, error: "refused: window state=parts count=1 want=2" }],
        ["a reply that is no JSON", '[]\n\n\nok', { ok: false, error: "refused: window state=unparsed part=1" }],
        ["an object in place of a list", '{}\n\n\n[]', { ok: false, error: "refused: window state=shape want=clients,monitors" }]
    ];
    for (const [name, text, want] of windows) row("window state: " + name, lib.windowState(text), want);
    row("window state request asks for the two in that order", lib.WINDOW_STATE_REQUEST, "j/clients;j/monitors");
    row("reveal state: a null active window is refused", lib.revealState('[]\n\n\nnull\n\n\n[]'), { ok: false, error: "refused: reveal state=shape want=clients,activewindow,monitors" });
    return bad;
}
failures += verifyReveal(ctx, true);

// Whether a bar click finds an application window in front, which decides
// whether it closes it or raises it. Every value is written out by hand;
// verifyCover answers how many rows failed, so the controls below can
// require a mutant to fail it.
function verifyCover(lib, report) {
    let bad = 0;
    const row = (name, got, want) => {
        const ok = JSON.stringify(got) === JSON.stringify(want);
        if (!ok) bad += 1;
        if (report) check(name, got, want);
    };
    // A mapped floating client on workspace 1 of monitor 0, overlapping the
    // window at 0xa1 unless placed elsewhere; the list is Hyprland's, bottom
    // first. Monitor 0 shows workspace 1 and monitor 1 shows workspace 3.
    const win = (address, extra) => Object.assign({ address: address, mapped: true, hidden: false, floating: true, pinned: false,
        at: [400, 200], size: [800, 600], workspace: { id: 1, name: "1" }, monitor: 0, focusHistoryID: 1 }, extra || {});
    const self = win("0xa1");
    const shown = (special) => [{ id: 0, activeWorkspace: { id: 1, name: "1" }, specialWorkspace: { id: special ? -98 : 0, name: special || "" } },
        { id: 1, activeWorkspace: { id: 3, name: "3" }, specialWorkspace: { id: 0, name: "" } }];
    const front = { ok: true, front: true }, behind = { ok: true, front: false };
    // rows: [name, clients, want, monitors]
    const covers = [
        ["a held task terminal above it", [self, win("0xb2", { at: [500, 300], size: [600, 400], focusHistoryID: 0 })], behind],
        ["a tiled window holding the keyboard", [win("0xc3", { floating: false, at: [0, 40], size: [1920, 1040], focusHistoryID: 0 }), self], front],
        ["the window itself holding the keyboard, on top", [win("0xb2", { focusHistoryID: 1 }), win("0xa1", { focusHistoryID: 0 })], front],
        ["a floating window below it, unfocused", [win("0xb2", { focusHistoryID: 2 }), self], front],
        ["a floating window below it holding the keyboard", [win("0xb2", { focusHistoryID: 0 }), self], front],
        ["a tiled window listed after it", [self, win("0xc3", { floating: false, at: [0, 40], size: [1920, 1040], focusHistoryID: 0 })], front],
        ["a floating window above it that does not overlap", [self, win("0xb2", { at: [1300, 200], size: [200, 200], focusHistoryID: 0 })], front],
        ["a floating window touching its edge", [self, win("0xb2", { at: [1200, 200], size: [200, 200] })], front],
        ["a floating window above it on another workspace", [self, win("0xb2", { workspace: { id: 2, name: "2" } })], front],
        ["a pinned window from another workspace", [self, win("0xb2", { workspace: { id: 2, name: "2" }, pinned: true })], behind],
        ["a pinned window listed below it", [win("0xb2", { pinned: true }), self], behind],
        ["a window listed above a pinned one", [win("0xa1", { pinned: true }), win("0xb2")], front],
        ["a hidden group member above it", [self, win("0xb2", { hidden: true })], front],
        ["an unmapped window above it", [self, win("0xb2", { mapped: false })], front],
        ["a tiled window under a floating one listed after it", [win("0xa1", { floating: false }), win("0xb2")], front],
        ["a tiled window under a floating one listed before it", [win("0xb2"), win("0xa1", { floating: false })], front],
        ["the window at an address in capitals", [win("0xA1"), win("0xb2")], behind],
        ["the window alone on a workspace no monitor shows", [win("0xa1", { workspace: { id: 2, name: "2" } })], behind],
        ["a tiled window on a workspace no monitor shows", [win("0xa1", { floating: false, workspace: { id: 2, name: "2" } })], behind],
        ["the window on the other monitor's shown workspace", [win("0xa1", { workspace: { id: 3, name: "3" }, monitor: 1 })], front],
        ["the window under a special workspace its monitor shows", [self], behind, shown("special:magic")],
        ["the window on the special workspace its monitor shows", [win("0xa1", { workspace: { id: -98, name: "special:magic" } })], front, shown("special:magic")],
        ["the window on a special workspace no monitor shows", [win("0xa1", { workspace: { id: -98, name: "special:magic" } })], behind],
        ["a pinned window over a special workspace its monitor shows", [win("0xa1", { pinned: true })], front, shown("special:magic")],
        ["a pinned window on a monitor Hyprland no longer lists", [win("0xa1", { pinned: true, monitor: 7 })], behind],
        ["the window unmapped", [win("0xa1", { mapped: false })], { ok: false, error: "refused: cover=unmapped address=0xa1" }],
        ["the window listed twice", [self, self], { ok: false, error: "refused: cover=windows address=0xa1" }],
        ["the window with no size", [win("0xa1", { size: [0, 0] })], { ok: false, error: "refused: cover=window-shape address=0xa1" }],
        ["another window with no position", [self, win("0xb2", { at: null })], { ok: false, error: "refused: cover=window-shape address=0xb2" }]
    ];
    for (const [name, clients, want, monitors] of covers) row("window in front: " + name, lib.windowInFront(clients, monitors || shown(""), "0xa1"), want);
    // The Updates smoke row's reading of Hyprland 0.57.2 (j/clients and
    // j/monitors, fields the judge reads): Updates floating beside a tiled
    // kitty on workspace 1. Maximized (fullscreen 1), the kitty hides it, and
    // Hyprland lists Updates not visible (CWindow::isBlockedByFullscreen, for
    // any fullscreen mode): a click raises it. Not maximized, Updates is
    // drawn and in front, and a click hides it.
    const captured = (maximized) => [
        { address: "0x564ec9daf440", mapped: true, hidden: false, visible: !maximized, at: [638, 187], size: [480, 559],
            workspace: { address: "1", id: 1, type: "normal", name: "1" }, floating: true, monitor: 0, pinned: false,
            fullscreen: 0, allowedOverFullscreen: false, focusHistoryID: 1 },
        { address: "0x564ecf1264e0", mapped: true, hidden: false, visible: true, at: [22, 50], size: [1711, 861],
            workspace: { address: "1", id: 1, type: "normal", name: "1" }, floating: false, monitor: 0, pinned: false,
            fullscreen: maximized ? 1 : 0, allowedOverFullscreen: true, focusHistoryID: 0 }
    ];
    const capturedMonitors = [{ id: 0, name: "WAYLAND-1", activeWorkspace: { address: "1", id: 1, type: "normal", name: "1" },
        specialWorkspace: { address: "", type: "", name: "" } }];
    for (const [name, maximized, want] of [
        ["Updates under a maximized tiled window, as Hyprland 0.57.2 lists it", true, behind],
        ["Updates beside the same tiled window not maximized", false, front]
    ]) row("window in front: " + name, lib.windowInFront(captured(maximized), capturedMonitors, "0x564ec9daf440"), want);
    return bad;
}
failures += verifyCover(ctx, true);

// The keyboard layout switch: the argv it runs, never a dispatch, and the
// targets it refuses. verifySwitch answers how many rows failed.
function verifySwitch(lib, report) {
    let bad = 0;
    const row = (name, got, want) => {
        if (JSON.stringify(got) !== JSON.stringify(want)) bad += 1;
        if (report) check(name, got, want);
    };
    const argv = target => ({ ok: true, argv: ["hyprctl", "switchxkblayout", "all", target] });
    // rows: [name, target, want]
    const switches = [
        ["the next layout", "next", argv("next")],
        ["the previous layout", "prev", argv("prev")],
        ["an index as a number", 1, argv("1")],
        ["the first index as text", "0", argv("0")],
        ["the last index std::stoi reads", "2147483647", argv("2147483647")],
        ["an index past std::stoi", 2147483648, { ok: false, error: "refused: layout=2147483648 want=next|prev|index" }],
        ["a negative index", -1, { ok: false, error: "refused: layout=-1 want=next|prev|index" }],
        ["a fractional index", 1.5, { ok: false, error: "refused: layout=1.5 want=next|prev|index" }],
        ["a leading zero", "01", { ok: false, error: "refused: layout=\"01\" want=next|prev|index" }],
        ["another word", "up", { ok: false, error: "refused: layout=\"up\" want=next|prev|index" }],
        ["a second command", "next; reload", { ok: false, error: "refused: layout=\"next; reload\" want=next|prev|index" }],
        ["an empty target", "", { ok: false, error: "refused: layout=\"\" want=next|prev|index" }],
        ["no target", undefined, { ok: false, error: "refused: layout=null want=next|prev|index" }]
    ];
    for (const [name, target, want] of switches) row("switch: " + name, lib.switchLayoutRequest(target), want);
    return bad;
}
failures += verifySwitch(ctx, true);

// The key capture pass-through's core requests: each names the Hyprland
// layer's function of that verb (HyprlandLayer.keyPassthroughLines), and a
// classic session, which loads no layer, or another verb is refused.
function verifyPassthrough(lib, report) {
    let bad = 0;
    const row = (name, got, want) => {
        if (JSON.stringify(got) !== JSON.stringify(want)) bad += 1;
        if (report) check(name, got, want);
    };
    // rows: [name, verb, usingLua, want]
    const rows = [
        ["enter in a Lua session", "enter", true, { ok: true, request: "hl.__vgs_key_passthrough.enter" }],
        ["window-free enter in a Lua session", "enterAnyWindow", true, { ok: true, request: "hl.__vgs_key_passthrough.enterAnyWindow" }],
        ["leave in a Lua session", "leave", true, { ok: true, request: "hl.__vgs_key_passthrough.leave" }],
        ["enter in a classic session", "enter", false, { ok: false, error: "refused: passthrough=enter session=classic" }],
        ["window-free enter in a classic session", "enterAnyWindow", false, { ok: false, error: "refused: passthrough=enterAnyWindow session=classic" }],
        ["leave in a classic session", "leave", false, { ok: false, error: "refused: passthrough=leave session=classic" }],
        ["an unknown verb", "reset", true, { ok: false, error: "refused: passthrough=\"reset\" unknown" }],
        ["a verb that carries Lua", "leave()", true, { ok: false, error: "refused: passthrough=\"leave()\" unknown" }],
        ["a prototype name is no verb", "constructor", true, { ok: false, error: "refused: passthrough=\"constructor\" unknown" }],
        ["a verb that is no text", 1, true, { ok: false, error: "refused: passthrough=1 unknown" }]
    ];
    for (const [name, verb, usingLua, want] of rows) row("pass-through: " + name, lib.passthroughRequest(verb, usingLua), want);
    row("pass-through requests are no plugin dispatcher", lib.PLUGIN_DISPATCHERS.some(name => /passthrough/i.test(name)), false);
    return bad;
}
failures += verifyPassthrough(ctx, true);

// A pad's toggle and its workspace: the request calls the function the
// Hyprland layer defines for a plugin's pads (HyprlandLayer.padLines) with
// the pad's name and the screen, "" for the focused one; a classic session,
// which loads no layer, a name or a screen that could end the Lua string,
// and a value that is no text are refused.
function verifyPads(lib, report) {
    let bad = 0;
    const row = (name, got, want) => {
        if (JSON.stringify(got) !== JSON.stringify(want)) bad += 1;
        if (report) check(name, got, want);
    };
    // rows: [name, pad, screen, usingLua, want]
    const rows = [
        ["a pad on the focused screen", "1", "", true, { ok: true, argv: ["hyprctl", "repl", "return hl.__vgs_pads.toggle(\"1\",\"\")()"] }],
        ["a pad on a named screen", "term", "DP-1", true, { ok: true, argv: ["hyprctl", "repl", "return hl.__vgs_pads.toggle(\"term\",\"DP-1\")()"] }],
        ["a classic session", "1", "", false, { ok: false, error: "refused: pad=1 session=classic" }],
        ["a name that ends the string", "1\")", "", true, { ok: false, error: "refused: pad=\"1\\\")\" malformed" }],
        ["an empty name", "", "", true, { ok: false, error: "refused: pad=\"\" malformed" }],
        ["a name that is no text", 1, "", true, { ok: false, error: "refused: pad=1 malformed" }],
        ["a screen that ends the string", "1", "DP-1\")", true, { ok: false, error: "refused: pad=1 screen=\"DP-1\\\")\" malformed" }],
        ["a screen with a space", "1", "DP 1", true, { ok: false, error: "refused: pad=1 screen=\"DP 1\" malformed" }],
        ["a screen that is no text", "1", null, true, { ok: false, error: "refused: pad=1 screen=null malformed" }]
    ];
    for (const [name, pad, screen, usingLua, want] of rows) row("pads: " + name, lib.padRequest(pad, screen, usingLua), want);
    row("pads: a pad's workspace is the layer's special workspace of its name", lib.padWorkspace("term"), "special:vgs-pad-term");
    row("pads: a pad's toggle is no plugin dispatcher", lib.PLUGIN_DISPATCHERS.some(name => /pad/i.test(name)), false);
    return bad;
}
failures += verifyPads(ctx, true);

// Execute the production chunk and generated callback, not a second toggle
// implementation. Only Hyprland's object/dispatcher boundary is a fixture.
// Service.qml consumes these exact protocol strings to decide whether to
// start an app; a nil return must not become a successful show or hide.
function verifyPadAnswers(lib, report) {
    const layer = lib.HyprlandLayer.padLines({ id: "acme.pads", version: "1.0.0",
        pads: [{ name: "1", class: "org.acme.pad", x: "center", y: "start", width: 60, height: 50, margin: 2, entry: "top", motion: "none" }] }, null).join("\n");
    const cases = [
        ["absent workspace", "absent", "1", "", "return:vgs-pad=no-window name=1"],
        ["empty workspace", "empty", "1", "", "return:vgs-pad=no-window name=1"],
        ["show", "hidden", "1", "DP-1", "return:ok"],
        ["hide", "shown", "1", "", "return:ok"],
        ["unknown pad", "hidden", "missing", "", "error:vgs-pad=no-pad name=missing"],
        ["unknown screen", "hidden", "1", "missing", "error:vgs-pad=no-screen screen=missing"]
    ];
    const program = `
local function answer(state, request)
    local mon = { name = "DP-1", scale = 1, width = 1920, height = 1080, transform = 0,
        reserved = { left = 0, right = 0, top = 0, bottom = 0 } }
    function mon:set_special_workspace(ws) self.special = ws end
    local ws = state ~= "absent" and { name = "special:vgs-pad-1", windows = state == "empty" and 0 or 1,
        visible = state == "shown", monitor = mon } or nil
    hl = {
        window_rule = function() end, workspace_rule = function() end, animation = function() end,
        exec_scheduled_prop_refresh_immediately = function() end, on = function() end,
        get_workspace = function() return ws end, get_active_monitor = function() return mon end,
        get_monitor = function(name) if name == mon.name then return mon end end,
        get_active_window = function() return nil end,
        get_workspace_windows = function() return { { address = "0xabc" } } end,
        dispatch = function() end, dsp = { focus = function(args) return args end,
            workspace = { move = function(args) return args end } }
    }
    assert(load(${JSON.stringify(layer)}))()
    local ok, value = pcall(assert(load(request)))
    return ok and "return:" .. tostring(value) or "error:" .. (tostring(value):match("vgs%-pad=.+$") or tostring(value))
end
` + cases.map(([, state, pad, screen]) => {
        const request = lib.padRequest(pad, screen, true);
        if (!request.ok) throw new Error("pad fixture request refused: " + request.error);
        return "print(answer(" + JSON.stringify(state) + ", " + JSON.stringify(request.argv[2]) + "))";
    }).join("\n");
    const run = spawnSync("lua", ["-"], { input: program, encoding: "utf8", timeout: 10000,
        env: { PATH: "/usr/bin:/bin", LANG: "C" } });
    if (run.error || run.status !== 0) throw new Error("pad Lua fixture failed: " + (run.error || run.stderr));
    const answers = run.stdout.trim().split("\n");
    let bad = answers.length === cases.length ? 0 : 1;
    if (report) check("pad answers: every case ran", answers.length, cases.length);
    cases.forEach(([name, , , , want], i) => {
        if (answers[i] !== want) bad += 1;
        if (report) check("pad answer: " + name, answers[i], want);
    });
    return bad;
}
failures += verifyPadAnswers(ctx, true);

const fitClient = { mapped: true, pid: 123, address: "0xabc", floating: true, fullscreen: 0,
    at: [-120, 75], size: [600, 400], monitor: 7 };
const fitBox = { at: [-120, 75], size: [600, 400], output: "DP-2" };
for (const [name, client, expectedSize, want] of [
    ["a new map establishes the compositor's size", fitClient, null, fitBox],
    ["a resize echo still permits fitting", fitClient, [600, 400], fitBox],
    ["a manual height change stops fitting", { ...fitClient, size: [600, 500] }, [600, 400], null],
    ["a manual width change stops fitting", { ...fitClient, size: [700, 400] }, [600, 400], null],
    ["a tiled window is left alone", { ...fitClient, floating: false }, [600, 400], null],
    ["a maximized window is left alone", { ...fitClient, fullscreen: 1 }, [600, 400], null],
    ["a reused address from another process is left alone", { ...fitClient, pid: 456 }, [600, 400], null],
]) {
    const state = { ok: true, clients: [client], monitors: [{ id: 7, name: "DP-2" }] };
    check("floating fit: " + name, ctx.floatingFitBox(state, 123, "0xabc", expectedSize), want);
}

// DP-1 is where the window opened. Its answer must not bind a window
// moved to DP-2, and DP-2's local room must be translated by its origin.
const fitOutputs = [
    { name: "DP-1", y: 0, room: { y: 50, height: 1000 }, cap: { height: 600 } },
    { name: "DP-2", y: 1080, room: { y: 50, height: 1350 }, cap: { height: 864 } }
];
for (const [name, top, content, want] of [
    ["uses the current output's cap, not the opening output's", 1140, 1000, 864],
    ["uses only the room below a dragged window", 1970, 800, 510],
]) {
    check("floating fit height: " + name,
        ctx.floatingFitHeight({ ...fitBox, at: [70, top] }, content, fitOutputs, s => s.room, s => s.cap), want);
}

// A window's place: the resize and the move of one window as one hyprctl
// batch in each dialect, each half refused by its own dispatcher's rule,
// no `;` or `[` in either half, which hyprctl's batch splitter reads, and
// each of the batch's two replies judged, since the batch exits 0 whatever
// they say.
function verifyPlace(lib, report) {
    let bad = 0;
    const row = (name, got, want) => {
        if (JSON.stringify(got) !== JSON.stringify(want)) bad += 1;
        if (report) check(name, got, want);
    };
    row("place: a Lua session batches the resize, then the move", lib.placeWindowRequest("0xabc", 660, 216, 600, 648, true), { ok: true, argv: ["hyprctl", "--batch",
        'dispatch hl.dsp.window.resize({ x = 600, y = 648, relative = false, window = "address:0xabc" }) ; dispatch hl.dsp.window.move({ x = 660, y = 216, relative = false, window = "address:0xabc" })'] });
    row("place: a classic session batches the resize, then the move", lib.placeWindowRequest("0xabc", -40, 0, "600", 431, false), { ok: true, argv: ["hyprctl", "--batch",
        "dispatch resizewindowpixel exact 600 431,address:0xabc ; dispatch movewindowpixel exact -40 0,address:0xabc"] });
    for (const lua of [true, false]) {
        const r = lib.placeWindowRequest("0xabc", 660, 216, 600, 648, lua);
        const halves = r.ok ? r.argv[2].split(" ; ") : [];
        row("place: " + (lua ? "lua" : "classic") + " halves hold no batch separator or bracket", halves.length === 2 && halves.every(h => !/[;[\]]/.test(h)), true);
        const fitted = lib.placeWindowRequest("0xabc", 660, 216, 600, 648, lua, true);
        row("place: " + (lua ? "lua" : "classic") + " reads the result after both dispatches in the same batch",
            fitted.argv, ["hyprctl", "--batch", r.argv[2] + " ; j/clients;j/monitors"]);
    }
    // rows: [name, args, want]
    const refusals = [
        ["an address that is no window", ["active", 0, 0, 600, 648], 'refused: dispatcher=resizeWindow argument=0 value="active"'],
        ["a zero height", ["0xabc", 0, 0, 600, 0], "refused: dispatcher=resizeWindow argument=2 value=0"],
        ["a width that carries a batch command", ["0xabc", 0, 0, "600;dispatch exit", 648], 'refused: dispatcher=resizeWindow argument=1 value="600;dispatch exit"'],
        ["a fractional y", ["0xabc", 0, 216.5, 600, 648], "refused: dispatcher=moveWindow argument=2 value=216.5"],
        ["an x that carries a bracket", ["0xabc", "[0]", 0, 600, 648], 'refused: dispatcher=moveWindow argument=1 value="[0]"']
    ];
    for (const [name, args, want] of refusals)
        for (const lua of [true, false]) {
            const r = lib.placeWindowRequest(...args, lua);
            row("place refusal " + (lua ? "lua: " : "classic: ") + name, r.ok ? "accepted" : r.error, want);
        }
    // rows: [name, queue answer, want]
    const answers = [
        ["both halves answered ok", "ok\n\n\nok", "ok"],
        ["a refused resize", "Invalid dispatcher\n\n\nok", 'refused: place="Invalid dispatcher\\n\\n\\nok"'],
        ["a refused move", "ok\n\n\nerror: no window", 'refused: place="ok\\n\\n\\nerror: no window"'],
        ["a lone ok", "ok", 'refused: place="ok"'],
        ["a transport that did not start", "dispatch-start=failed", 'refused: place="dispatch-start=failed"']
    ];
    for (const [name, answer, want] of answers) row("place answer: " + name, lib.placeWindowAnswer(answer), want);
    const clients = [{ ...fitClient, at: [-120, -411], size: [600, 402] }];
    const monitors = [{ id: 7, name: "DP-2" }];
    for (const [name, parts, want] of [
        ["readback keeps the rounded height from Hyprland", ["ok", "ok", JSON.stringify(clients), JSON.stringify(monitors)], true],
        ["readback refuses a rejected move", ["ok", "error: no window", "[]", "[]"], false],
        ["readback refuses missing monitor state", ["ok", "ok", "[]"], false],
    ]) {
        const state = lib.placeWindowState(parts.join("\n\n\n"));
        row("place answer: " + name, state.ok ? state.clients[0].size : null, want ? [600, 402] : null);
    }
    row("place: a window's place is no plugin dispatcher", lib.PLUGIN_DISPATCHERS.indexOf("placeWindow"), -1);
    return bad;
}
failures += verifyPlace(ctx, true);

// Each control removes one reveal rule from a copy of Dispatch.js and keeps
// the text around it; verifyReveal must fail on every copy.
const fs = require("fs");
const vm = require("vm");

function qmlMethods(source, names) {
    return names.map(name => {
        const found = source.match(new RegExp("^    function " + name + "\\([^)]*\\) \\{\\n[\\s\\S]*?^    \\}", "m"));
        if (!found) throw new Error("production method not found: " + name);
        return found[0];
    }).join("\n");
}

// Execute the native map owner with its Qt allocation and IPC transport
// replaced. An unanswered reply must not keep any new tool invisible.
function verifyWindowMapping(compositorSource, verbose) {
    const methods = qmlMethods(compositorSource, ["windowRecord", "showWindow", "readWindowAddress"]);
    let bad = 0;
    for (const [name, state, reads] of [["first host", null, 1], ["bound sibling", { phase: "bound", address: "0xab" }, 1],
        ["unknown sibling", { phase: "mapping", before: [] }, 0]]) {
        const unanswered = [];
        const owner = {
            appWindows: state === null ? [] : [{ window: {}, title: "Window", state }],
            appWindowRecord: { createObject: (_parent, properties) => Object.assign({ state: {} }, properties) },
            readWindows: done => unanswered.push(done),
            readActivation: () => {}, Quickshell: { processId: 42 }, Dispatch: ctx
        };
        owner.root = owner;
        vm.runInNewContext(methods, owner);
        const window = { title: "Window", visible: false };
        owner.showWindow(window);
        if (window.visible !== true) bad++;
        if (verbose) {
            check("native map " + name + " maps before any IPC reply", window.visible, true);
            check("native map " + name + " holds the identity read", unanswered.length, reads);
        }
    }
    return bad;
}

const compositorSource = fs.readFileSync(path.join(__dirname, "..", "shell", "Core", "Compositor.qml"), "utf8");
verifyWindowMapping(compositorSource, true);
{
    const entries = [
        { id: "btop", runInTerminal: true, command: ["btop"] },
        { id: "files", runInTerminal: false, command: ["kitten"] },
        { id: "monitor", runInTerminal: true, command: ["/opt/monitor"] }
    ];
    const rows = [
        ["early empty sample", [], entries, ""],
        ["program with terminal helpers", ["/usr/bin/kitten", "/usr/bin/btop", "/usr/bin/kitten"], entries, "btop"],
        ["a program started inside a shell is below the direct child", ["/usr/bin/bash"], entries, ""],
        ["two matching children with the same executable", ["/usr/bin/btop", "/usr/bin/btop"], entries, ""],
        ["two different programs", ["/usr/bin/btop", "/opt/monitor"], entries, ""],
        ["an absolute desktop command matches its path", ["/opt/monitor"], entries, "monitor"],
        ["an absolute desktop command elsewhere does not match", ["/usr/bin/monitor"], entries, ""],
        ["one executable claimed by two desktop entries", ["/usr/bin/btop"], entries.concat({ id: "alternate", runInTerminal: true, command: ["btop"] }), ""],
        ["one of the child executables was unreadable", ["/usr/bin/btop", null], entries, ""],
        ["the terminal owner could not be read", null, entries, ""]
    ];
    for (const [name, children, apps, want] of rows)
        check("terminal program: " + name, ctx.terminalProgram?.(children, apps), want);
    const parents = [{ pid: 41 }, { pid: 42 }];
    for (const [name, result, want] of [
        ["separate parent groups and spaces in paths", "  42 /usr/bin/kitten\n 41 /opt/App Tools/monitor\n 42 /usr/bin/btop\n",
            [[41, ["/opt/App Tools/monitor"]], [42, ["/usr/bin/kitten", "/usr/bin/btop"]]]],
        ["a child has no readable executable", "  41 -\n", [[41, ["-"]], [42, []]]],
        ["an unrelated parent cannot enter a batch", "  43 /usr/bin/btop\n", []],
        ["truncated data cannot establish uniqueness", "  41 /usr/bin/btop\n  41", []]
    ]) check("terminal child read: " + name, Array.from(ctx.terminalChildPaths(parents, result)), want);
}

function verifyTerminalBatch(source) {
    const requests = [], draws = [];
    let starts = 0;
    const normal = { id: "btop", runInTerminal: true, categories: [], command: ["btop"] };
    const saved = { id: "inspect", noDisplay: true, runInTerminal: true, command: ["inspect"] };
    const owner = {
        Dispatch: ctx, terminalObserver: null, terminalWindows: new Map(), terminalSharedOwners: new Set(),
        terminalReading: false, inputExecutables: [{ address: "0xa", pid: 41, class: "kitty", executable: "/usr/bin/kitty" }],
        desktopApplications: { values: [normal, { categories: ["TerminalEmulator"], command: ["ghostty"] }] },
        DesktopEntries: {
            heuristicLookup: name => name === "kitty" ? { categories: ["TerminalEmulator"] } : null,
            byId: id => id === saved.id ? saved : null
        },
        terminalSettle: {
            running: false,
            start() { starts++; this.running = true; },
            stop() { this.running = false; }
        },
        terminalReader: { item: { read(argv, action) { requests.push({ argv, action }); } } },
        deliver: (callback, value) => callback(value)
    };
    vm.runInNewContext(qmlMethods(source, ["watchTerminalPrograms", "trackTerminalWindows", "readTerminalPrograms",
        "finishTerminalPrograms", "terminalProgramEntries", "forgetTerminalWindow", "publishTerminalPrograms"]), owner);
    const watch = () => owner.watchTerminalPrograms(value => draws.push(value), () => [saved.id]);
    const tick = () => { owner.terminalSettle.running = false; owner.readTerminalPrograms(); };
    const startup = owner.inputExecutables[0];
    const later = { address: "0xb", pid: 42, class: "kitty", executable: "/usr/bin/kitty" };
    const duplicate = { address: "0xc", pid: 42, class: "kitty", executable: "/usr/bin/kitty" };
    const release = watch();
    owner.trackTerminalWindows([startup, later, duplicate]);
    check("terminal opens and startup share one settling timer", starts, 1);
    tick();
    const first = requests.shift();
    check("terminal batch asks ps once and leaves shared owners alone", first?.argv, ["ps", "-ww", "--ppid", "41", "-o", "ppid=,exe="]);
    owner.finishTerminalPrograms(first.action, "41 /usr/bin/kitten\n41 /usr/bin/btop\n");
    check("one startup result and two conservative no-matches are published", draws.at(-1),
        [{ address: "0xa", pid: 41, class: "kitty", program: "kitty", entry: "btop" }, { address: "0xb", pid: 42, class: "kitty", program: "kitty", entry: "" }, { address: "0xc", pid: 42, class: "kitty", program: "kitty", entry: "" }]);
    owner.trackTerminalWindows([startup, later, duplicate]);
    tick();
    check("a snapshot of the same windows does not retry them", requests.length, 0);

    const replaced = { address: "0xd", pid: 43, class: "kitty", executable: "/usr/bin/kitty" };
    owner.trackTerminalWindows([startup, later, duplicate, replaced]);
    tick();
    const old = requests.shift();
    owner.forgetTerminalWindow(replaced.address);
    owner.trackTerminalWindows([startup, later, duplicate, replaced]);
    owner.finishTerminalPrograms(old.action, "43 /usr/bin/btop\n");
    check("a closed and reopened address rejects its prior result even with the same PID",
        draws.at(-1).some(window => window.address === replaced.address), false);
    tick();
    const current = requests.shift();
    release();
    owner.trackTerminalWindows([startup, later, duplicate]);
    tick();
    check("release cancels pending reads and closes the observer", [owner.terminalWindows.size, requests.length], [0, 0]);

    const releaseNext = watch();
    tick();
    const next = requests.shift();
    const count = draws.length;
    owner.finishTerminalPrograms(current.action, "43 /usr/bin/inspect\n");
    check("a disposed observer's callback cannot finish the next observer's batch", [owner.terminalReading, draws.length], [true, count]);
    owner.finishTerminalPrograms(next.action, "41 /usr/bin/inspect\n");
    check("a kept NoDisplay entry can be the uniquely identified child", draws.at(-1), [{ address: "0xa", pid: 41, class: "kitty", program: "kitty", entry: "inspect" }]);
    owner.forgetTerminalWindow(startup.address);
    check("closing a published window drops the mapping", draws.at(-1), []);
    const browser = { address: "0xe", pid: 44, class: "chrome-example.org__-Default", executable: "/usr/lib/chromium/chromium" };
    const scratch = { address: "0xf", pid: 45, class: "com.ghostty.scratchpad", executable: "/usr/bin/ghostty" };
    owner.trackTerminalWindows([browser, scratch]);
    check("a browser's program is available without a terminal child lookup", draws.at(-1),
        [{ address: browser.address, pid: browser.pid, class: browser.class, program: "chromium", entry: "" }]);
    tick();
    const child = requests.shift();
    check("a custom terminal class still receives one child lookup", child?.argv, ["ps", "-ww", "--ppid", "45", "-o", "ppid=,exe="]);
    owner.finishTerminalPrograms(child.action, "45 /usr/bin/btop\n");
    check("the custom class takes its child's desktop entry", draws.at(-1).at(-1),
        { address: scratch.address, pid: scratch.pid, class: scratch.class, program: "ghostty", entry: "btop" });
    const published = draws.length;
    owner.trackTerminalWindows([browser, scratch]);
    check("the same window's executable publishes once", draws.length, published);
    owner.forgetTerminalWindow(browser.address);
    check("the closed browser's executable is gone", draws.at(-1).map(item => item.address), [scratch.address]);
    releaseNext();
}
verifyTerminalBatch(compositorSource);
{
    const pending = [], warnings = [];
    const owner = { Dispatch: ctx, Hyprland: { usingLua: true }, captureState: null, captureReset: { running: false, stop() {} },
        queue: [], windowsWaiting: [], windowsReader: { read() {} }, console: { warn: key => warnings.push(key) },
        enqueue(argv, done) { pending.push({ argv, done }); return "ok"; } };
    vm.runInNewContext(qmlMethods(compositorSource, ["captureRules", "captureAnswer", "cancelCaptureSets", "readWindows"]), owner);
    owner.captureRules(patterns, identity, () => {}); pending.shift().done("ok");
    owner.captureRules([], null, () => {}); pending.shift().done("refused");
    owner.readWindows(() => {});
    check("a refused unset retries on the next window read", [warnings.length, pending.map(item => item.argv)], [1, [off.argv]]);
    pending.shift()?.done("ok"); owner.readWindows(() => {});
    check("a confirmed unset ends cleanup", [owner.captureState, pending.length], [null, 0]);
}

// The initial clients read and the enabled plugin set can arrive in either
// order. Rebuilding an enabled dock must leave its minimized windows alone.
function startupRestore(steps) {
    const queued = [];
    const owner = {
        Dispatch: ctx, minimizeEnabled: null, startupAway: null, minimizeStarted: false, canMinimize: true,
        enqueueRequest: request => queued.push(request.request)
    };
    vm.runInNewContext(qmlMethods(compositorSource, ["checkStartupAway"]), owner);
    return steps.map(step => {
        Object.assign(owner, step);
        owner.checkStartupAway();
        return queued.length;
    });
}
check("startup with no minimized windows costs no dispatch",
    startupRestore([{ minimizeEnabled: false }, { startupAway: false }]), [0, 0]);
check("a disabled dock restores after the registry catches up",
    startupRestore([{ startupAway: true }, { minimizeEnabled: false }]), [0, 1]);
check("an enabled dock keeps minimized windows until switched off",
    startupRestore([{ minimizeEnabled: true }, { startupAway: true }, { minimizeEnabled: false }]), [0, 0, 1]);
check("a classic session never sends Lua",
    startupRestore([{ canMinimize: false, startupAway: true }, { minimizeEnabled: false }]), [0, 0]);

// Run the production host methods with explicit IPC and configure delivery.
// In Hyprland v0.57.2, the centred resize at y=-411 can round a 401-pixel
// request from 400 to an applied size of 402 before moving the top back.
const appWindowSource = fs.readFileSync(path.join(__dirname, "..", "shell", "Hosts", "AppWindow.qml"), "utf8");
function fitHarness(source, contentHeight) {
    const output = { name: "DP-2", y: -900 };
    const monitors = [{ id: 7, name: output.name }];
    const state = height => ({ ok: true, clients: [{ ...fitClient, at: [70, -411], size: [600, height] }], monitors });
    const reads = [], placements = [];
    const owner = {
        followsContentHeight: true, backingWindowVisible: true, mappedState: { phase: "bound", address: fitClient.address },
        width: 600, height: 400, contentHeight,
        fit: { phase: "ready", content: 400, size: [600, 400], confirmed: true },
        Quickshell: { processId: fitClient.pid, screens: [output] },
        OverlayState: { grabs: 0, room: () => ({ y: 0, height: 1000 }), windowRoom: () => ({ height: 500 }) },
        Dispatch: ctx,
        Compositor: {
            readWindows: done => reads.push(done),
            placeWindow: (address, x, y, width, height, done) => {
                placements.push({ args: [address, x, y, width, height], done });
                return "ok";
            }
        }
    };
    owner.win = owner;
    vm.runInNewContext(qmlMethods(source, ["fitContent", "placeFitWindow", "fitApplied"]), owner);
    return { owner, reads, placements, state };
}

function runRoundedFit(source) {
    const { owner, reads, placements, state } = fitHarness(source, 401);
    owner.fitContent();
    reads.shift()(state(400));
    const first = placements.shift();
    const applied = 402;
    first.done(state(applied));
    owner.height = applied;
    owner.fitApplied();
    const acknowledged = owner.fit.phase === "ready" && owner.fit.confirmed === true;
    const repeated = reads.length + placements.length;
    owner.contentHeight = 420;
    owner.fitContent();
    if (reads.length === 1) reads.shift()(state(applied));
    return { firstHeight: first.args[4], acknowledged, repeated, second: placements.shift()?.args ?? null };
}
check("rounded configure is acknowledged and the next content change places again", runRoundedFit(appWindowSource),
    { firstHeight: 401, acknowledged: true, repeated: 0, second: ["0xabc", 70, -411, 600, 420] });
{
    const { owner, reads, placements } = fitHarness(appWindowSource, 420);
    owner.followsContentHeight = false;
    owner.fitContent();
    check("a stable viewport queues no fit when content changes", [reads.length, placements.length], [0, 0]);
}
const appliedSize = "size: applied.size";
for (const duringRead of [false, true]) {
    const { owner, reads, placements, state } = fitHarness(appWindowSource, 420);
    if (duringRead) owner.fitContent();
    owner.OverlayState.grabs = 1;
    if (duringRead) reads.shift()(state(400));
    else owner.fitContent();
    check("a grab " + (duringRead ? "starting during the read" : "already open") + " holds placement",
        [reads.length, placements.length], [0, 0]);
    owner.contentHeight = 430;
    owner.OverlayState.grabs = 0;
    owner.fitContent();
    if (reads.length === 1) reads.shift()(state(400));
    check("release fits the latest content once", placements.map(call => call.args[4]), [430]);
}
if (appWindowSource.split(appliedSize).length !== 2) check("rounded fit control finds the remembered size", false, true);
else check("remembering the request loses acknowledgment and the second fit",
    runRoundedFit(appWindowSource.replace(appliedSize, "size: [box.size[0], wanted]")),
    { firstHeight: 401, acknowledged: false, repeated: 0, second: null });

// Hold the content-change read until after the manual resize. A size
// sample taken before that read would pass even if the host later shrank.
function runManualFit(source) {
    const { owner, reads, placements, state } = fitHarness(source, 350);
    owner.fitContent();
    owner.width = 616;
    owner.fitApplied();
    const manual = state(400);
    manual.clients[0].size[0] = owner.width;
    reads.shift()(manual);
    const late = placements.shift();
    if (late !== undefined) {
        const applied = state(late.args[4]);
        applied.clients[0].size[0] = owner.width;
        late.done(applied);
        owner.height = late.args[4];
        owner.fitApplied();
    }
    return { phase: owner.fit.phase, reason: owner.fit.reason ?? null, size: [owner.width, owner.height] };
}
const manualGuard = 'last.phase === "ready" ? last.size : null';
check("the settled content change preserves the user's manual size", runManualFit(appWindowSource),
    { phase: "stopped", reason: "compositor-size-changed", size: [616, 400] });
if (appWindowSource.split(manualGuard).length !== 2) check("manual fit control finds the size guard", false, true);
else check("ignoring the manual size lets the delayed fit shrink the window",
    runManualFit(appWindowSource.replace(manualGuard, "null")), { phase: "ready", reason: null, size: [616, 350] });

const revealControls = [
    ["an observed window is checked at focus execution", 'if w ~= nil then', 'if true then'],
    ["the window bound", "addresses.length > REVEAL_WINDOWS_MAX)", "false)"],
    ["an address is checked", "!ADDRESS.test(addresses[i]))", "false)"],
    ["each window once", "if (out.indexOf(address) === -1) out.push(address);", "out.push(address);"],
    ["the application's own focus ends the wait", "by: name === \"activewindowv2\" ? \"sender\" : \"named\"", "by: \"named\""],
    ["only the application's windows count", "if (addresses.indexOf(address) === -1) return { by: \"\" };", ""],
    ["only focus and urgency count", "if (name !== \"activewindowv2\" && name !== \"urgent\") return { by: \"\" };", ""],
    ["the window focused last", "return rank(b) < rank(a) ? b : a;", "return a;"],
    ["a window never focused comes last", "return c.focusHistoryID < 0 ? Infinity : c.focusHistoryID;", "return c.focusHistoryID;"],
    ["the named window first", "if (target === undefined) target =", "target ="],
    ["the active window on the screen moves nothing", "state: focused && onScreen(target, state.monitors) && !minimized(target) ? \"shown\" : \"reveal\"", "state: \"reveal\""],
    ["the old rule: the window focused last is shown", "state: focused && onScreen(target, state.monitors) && !minimized(target) ? \"shown\" : \"reveal\"", "state: target.focusHistoryID === 0 ? \"shown\" : \"reveal\""],
    ["the active window alone is shown", "state: focused && onScreen(target, state.monitors) && !minimized(target) ? \"shown\" : \"reveal\"", "state: onScreen(target, state.monitors) ? \"shown\" : \"reveal\""],
    ["only a window on the screen is shown", "state: focused && onScreen(target, state.monitors) && !minimized(target) ? \"shown\" : \"reveal\"", "state: focused ? \"shown\" : \"reveal\""],
    ["a background group tab is not on the screen", "if (client.visible === false) return false;", ""],
    ["the window state keeps the clients and the monitors apart", "return { ok: true, clients: read.values[0], monitors: read.values[1] };", "return { ok: true, clients: read.values[1], monitors: read.values[0] };"],
    ["a special workspace shows on some monitor", "return monitors.some(function (m) { return m.specialWorkspace && m.specialWorkspace.name === name; });", "return false;"],
    ["a regular workspace shows on its own monitor", "return m.id === client.monitor && m.activeWorkspace", "return m.activeWorkspace"],
    ["workspaces compare by identity", "workspaceKey(m.activeWorkspace) === key", "m.activeWorkspace.name === name"],
    ["no special workspace over it", "&& !(m.specialWorkspace && m.specialWorkspace.name);", ";"],
    ["a window with no workspace is not on the screen", 'if (key === "") return false;', ""],
    ["0.57.0 names a workspace by its address", 'if (typeof ws.address === "string") return ws.address;', ""],
    ["0.56.2 names a workspace by its id", "return Number.isInteger(ws.id) && ws.id !== 0 ? String(ws.id) : \"\";", 'return "";'],
    ["the state has three replies", "if (parts.length !== want) return", "if (false) return"],
    ["the state replies are in order", "if (shapes[j][1] === \"array\" ? !list : (value === null || typeof value !== \"object\" || list))", "if (false)"],
    ["an object reply is not null", "(value === null || typeof value !== \"object\" || list)", "(typeof value !== \"object\" || list)"],
    ["each reply is parsed", "values.push(JSON.parse(replies.parts[i]));", "values.push(replies.parts[i]);"],
    ["only mapped windows", "return c.mapped && addresses", "return addresses"]
];
const dispatchFile = path.join(__dirname, "..", "shell", "Core", "Dispatch.js");
const source = fs.readFileSync(dispatchFile, "utf8");
fs.mkdirSync(os.tmpdir(), { recursive: true });
const scratch = fs.mkdtempSync(path.join(os.tmpdir(), "test-dispatch-"));
fs.copyFileSync(path.join(path.dirname(dispatchFile), "HyprlandLayer.js"), path.join(scratch, "HyprlandLayer.js"));
fs.copyFileSync(path.join(path.dirname(dispatchFile), "MonitorLogic.js"), path.join(scratch, "MonitorLogic.js"));
try {
    const visibilityNeedle = "        window.visible = true;\n        readWindowAddress(record);";
    if (compositorSource.split(visibilityNeedle).length !== 2) check("control native visibility matches once", false, true);
    else {
        const mutant = path.join(scratch, "Compositor.qml");
        fs.writeFileSync(mutant, compositorSource.replace(visibilityNeedle,
            "        readWindows(() => { window.visible = true; readWindowAddress(record); });"));
        check("control IPC-gated native mapping fails the visibility rows",
            verifyWindowMapping(fs.readFileSync(mutant, "utf8"), false) > 0, true);
    }
    const dispatchControls = [
        ["known dispatcher", "if (!Object.prototype.hasOwnProperty.call(DISPATCHERS, name))", "if (false)"],
        ["argument count", "if (!Array.isArray(args) || args.length !== d.args.length)", "if (!Array.isArray(args))"],
        ["argument type", 'typeof value !== "string"', "false"],
        ["window address", "var ADDRESS = /^0x[0-9a-fA-F]+$/;", "var ADDRESS = /.*/;"],
        ["selector syntax", "var WORKSPACE = /^[A-Za-z0-9_.:+-]+$/;", "var WORKSPACE = /.*/;"],
        ["special name", "var SPECIAL = /^[A-Za-z0-9_-]+$/;", "var SPECIAL = /.*/;"],
        ["power state enum", "var DISPLAY_POWER = /^(on|off)$/;", "var DISPLAY_POWER = /.*/;"],
        ["action enum", "var ACTION = /^(toggle|set|unset)$/;", "var ACTION = /.*/;"],
        ["fullscreen mode", "var FULLSCREEN_MODE = /^(fullscreen|maximized)$/;", "var FULLSCREEN_MODE = /.*/;"],
        ["decimal integer", "/^-?(0|[1-9][0-9]*)$/.test(value)", "true"],
        ["signed lower bound", "Number(value) >= -2147483648", "true"],
        ["signed upper bound", "Number(value) <= 2147483647", "true"],
        ["positive size", "INTEGER.test(value) && Number(value) > 0", "INTEGER.test(value)"],
        ["named shortcut modifiers", "var MODIFIERS = /^(CTRL|SHIFT|ALT|SUPER)(_(CTRL|SHIFT|ALT|SUPER))*$/;", "var MODIFIERS = /^[A-Za-z_]*$/;"],
        ["joined shortcut modifiers", "var MODIFIERS = /^(CTRL|SHIFT|ALT|SUPER)(_(CTRL|SHIFT|ALT|SUPER))*$/;", "var MODIFIERS = /^(CTRL|SHIFT|ALT|SUPER)([_ ,](CTRL|SHIFT|ALT|SUPER))*$/;"],
        ["a shortcut key is a keysym name", "var KEYSYM = /^[A-Za-z][A-Za-z0-9_]*$/;", "var KEYSYM = /^[A-Za-z0-9_:]+$/;"]
    ];
    for (const [name, needle, replacement] of dispatchControls) {
        if (source.split(needle).length !== 2) { check("control " + name + " matches once", false, true); continue; }
        const mutant = path.join(scratch, "Dispatch.js");
        fs.writeFileSync(mutant, source.replace(needle, () => replacement));
        const lib = require("../bin/lib/qml-library.js").load(mutant);
        let bad;
        try { bad = verifyDispatch(lib, false); }
        catch (e) { bad = 1; }
        check("control " + name + " fails the dispatcher rows", bad > 0, true);
    }
    // One dropped effect per new dispatcher, in each dialect. Mutate the
    // table in a separately loaded copy, never the live judge or its file.
    for (const name of ["displayPower", "fullscreenWindow", "floatWindow", "lockActiveGroup", "moveWindow", "resizeWindow", "focusMonitor", "moveCursor", "sendShortcut"]) {
        for (const dialect of ["lua", "classic"]) {
            const mutant = path.join(scratch, "Dispatch.js");
            fs.writeFileSync(mutant, source);
            const lib = require("../bin/lib/qml-library.js").load(mutant);
            lib.DISPATCHERS[name][dialect] = () => dialect === "lua" ? "hl.dsp.no_op()" : "nop";
            check("control " + dialect + " drops " + name, verifyDispatch(lib, false) > 0, true);
        }
    }
    // Each place control removes one rule from a copy; verifyPlace must
    // fail on every copy.
    const placeControls = [
        ["the halves are one batch", '["hyprctl", "--batch", "dispatch " + resize.request + " ; dispatch " + move.request', '["hyprctl", "dispatch", resize.request'],
        ["the resize runs before the move", '"dispatch " + resize.request + " ; dispatch " + move.request', '"dispatch " + move.request + " ; dispatch " + resize.request'],
        ["the resize is judged", "if (!resize.ok) return resize;", ""],
        ["the move is judged", "if (!move.ok) return move;", ""],
        ["the resize's reply is judged", 'replies.parts[0] === "ok" && replies.parts[1] === "ok"', 'replies.parts[1] === "ok"'],
        ["the move's reply is judged", 'replies.parts[0] === "ok" && replies.parts[1] === "ok"', 'replies.parts[0] === "ok"'],
        ["the batch answers two replies", "var replies = batchReplies(answer, 2, \"place\");", "var replies = { ok: true, parts: [\"ok\", \"ok\"] };"]
    ];
    for (const [name, needle, replacement] of placeControls) {
        if (source.split(needle).length !== 2) { check("control place " + name + " matches once", false, true); continue; }
        const mutant = path.join(scratch, "Dispatch.js");
        fs.writeFileSync(mutant, source.replace(needle, () => replacement));
        let bad;
        try { bad = verifyPlace(require("../bin/lib/qml-library.js").load(mutant), false); }
        catch (e) { bad = 1; }
        check("control place " + name + " fails the place rows", bad > 0, true);
    }
    // Each switch control removes one rule from a copy; the first sends the
    // switch through `hyprctl dispatch`, which a Lua session refuses.
    const switchControls = [
        ["the switch is its own command, not a dispatch", 'argv: ["hyprctl", "switchxkblayout", "all", value]', 'argv: ["hyprctl", "dispatch", "switchxkblayout all " + value]'],
        ["the switch moves every keyboard", '"switchxkblayout", "all", value]', '"switchxkblayout", "current", value]'],
        ["the target is judged", "if (!(typeof value === \"string\" && LAYOUT_TARGET.test(value)))", "if (false)"],
        ["an index is decimal", "/^(0|[1-9][0-9]*)$/.test(value)", "/^[0-9]+$/.test(value)"],
        ["an index stays in std::stoi's range", " && Number(value) < 2147483648", ""],
        ["a whole number is an index", "Number.isInteger(target) ? String(target) : target", "false ? String(target) : target"]
    ];
    for (const [name, needle, replacement] of switchControls) {
        if (source.split(needle).length !== 2) { check("control " + name + " matches once", false, true); continue; }
        const mutant = path.join(scratch, "Dispatch.js");
        fs.writeFileSync(mutant, source.replace(needle, () => replacement));
        let bad;
        try { bad = verifySwitch(require("../bin/lib/qml-library.js").load(mutant), false); }
        catch (e) { bad = 1; }
        check("control " + name + " fails the switch rows", bad > 0, true);
    }
    const monitorEvalControls = [
        ["classic sessions are refused", "if (usingLua !== true)\n        return { ok: false, error: \"refused: monitor-eval=session=classic\" };", "if (false)\n        return { ok: false, error: \"refused: monitor-eval=session=classic\" };"],
        ["the request starts with hl.monitor", "lua.indexOf(\"hl.\" + \"monitor({ \") !== 0", "false"],
        ["the request is sent as eval", 'argv: ["hyprctl", "eval", lua]', 'argv: ["hyprctl", "dispatch", lua]']
    ];
    for (const [name, needle, replacement] of monitorEvalControls) {
        if (source.split(needle).length !== 2) { check("control monitor eval " + name + " matches once", false, true); continue; }
        const mutant = path.join(scratch, "Dispatch.js");
        fs.writeFileSync(mutant, source.replace(needle, () => replacement));
        let bad;
        try { bad = verifyMonitorEval(require("../bin/lib/qml-library.js").load(mutant), false); }
        catch (e) { bad = 1; }
        check("control monitor eval " + name + " fails the rows", bad > 0, true);
    }
    const groupLockControls = [
        ["a classic session is refused", "if (usingLua !== true)\n        return { ok: false, error: \"refused: group-lock=session=classic\" };", "if (false)\n        return { ok: false, error: \"refused: group-lock=session=classic\" };"],
        ["the read is sent through repl", 'argv: ["hyprctl", "repl", GROUP_LOCK_READ]', 'argv: ["hyprctl", "eval", GROUP_LOCK_READ]'],
        ["only the four states are read", "if (GROUP_LOCK_STATES.indexOf(answer) === -1)", "if (answer === \"\")"],
        ["the state is the answer", "return { ok: true, state: answer };", "return { ok: true, state: \"unlocked\" };"]
    ];
    for (const [name, needle, replacement] of groupLockControls) {
        if (source.split(needle).length !== 2) { failures += 1; console.log("  FAIL  control group lock " + name + ": the text to replace must occur once"); continue; }
        const mutant = path.join(scratch, "Dispatch.js");
        fs.writeFileSync(mutant, source.replace(needle, () => replacement));
        // Loaded outside the try, so a copy that does not evaluate fails the
        // suite instead of passing for a control.
        const lib = require("../bin/lib/qml-library.js").load(mutant);
        let bad;
        try { bad = verifyGroupLock(lib, false); }
        catch (e) { bad = 1; }
        check("control group lock " + name + " fails the rows", bad > 0, true);
    }
    const passthroughControls = [
        ["the verb is judged", "if (typeof verb !== \"string\" || !Object.prototype.hasOwnProperty.call(passthrough.verbs, verb))", "if (typeof verb !== \"string\")"],
        ["a classic session is refused", "if (usingLua !== true)\n        return { ok: false, error: \"refused: passthrough=", "if (false)\n        return { ok: false, error: \"refused: passthrough="],
        ["the request names the layer's table", "request: \"hl.\" + passthrough.table + \".\" + passthrough.verbs[verb]", "request: \"hl.dsp.submap(\\\"reset\\\")\""],
        ["the request names the layer's function for the verb", "passthrough.table + \".\" + passthrough.verbs[verb]", "passthrough.table + \".\" + passthrough.verbs.leave"]
    ];
    const padControls = [
        ["the pad name is judged", "if (typeof name !== \"string\" || !SPECIAL.test(name))", "if (typeof name !== \"string\")"],
        ["the screen is judged", "(screen !== \"\" && !WORKSPACE.test(screen))", "false"],
        ["the screen is text", "if (typeof screen !== \"string\" || (", "if (("],
        ["a pad's classic session is refused", "if (usingLua !== true)\n        return { ok: false, error: \"refused: pad=", "if (false)\n        return { ok: false, error: \"refused: pad="],
        ["the pad request names the layer's function", "\"return hl.\" + pads.table + \".\" + pads.verb + \"(\\\"\"", "\"return hl.\" + pads.table + \".show(\\\"\""],
        ["the pad request passes the screen", "\"\\\",\\\"\" + screen + \"\\\")()\"", "\"\\\",\\\"\\\")()\""],
        ["the pad request uses the value-returning transport", 'argv: ["hyprctl", "repl", "return hl."', 'argv: ["hyprctl", "dispatch", "return hl."'],
        ["the pad request invokes the callback", '+ screen + "\\")()"]', '+ screen + "\\")"]'],
        ["a pad's workspace is the layer's", "return HyprlandLayer.PADS.workspace + name;", "return \"special:\" + name;"]
    ];
    for (const [name, needle, replacement] of padControls) {
        if (source.split(needle).length !== 2) { failures += 1; console.log("  FAIL  control " + name + ": the text to replace must occur once"); continue; }
        const mutant = path.join(scratch, "Dispatch.js");
        fs.writeFileSync(mutant, source.replace(needle, () => replacement));
        // Loaded outside the try, so a copy that does not evaluate fails the
        // suite instead of passing for a control.
        const lib = require("../bin/lib/qml-library.js").load(mutant);
        let bad;
        try { bad = verifyPads(lib, false); }
        catch (e) { bad = 1; }
        check("control " + name + " fails the pad rows", bad > 0, true);
    }
    for (const [name, needle, replacement] of passthroughControls) {
        if (source.split(needle).length !== 2) { failures += 1; console.log("  FAIL  control " + name + ": the text to replace must occur once"); continue; }
        const mutant = path.join(scratch, "Dispatch.js");
        fs.writeFileSync(mutant, source.replace(needle, () => replacement));
        // Loaded outside the try, so a copy that does not evaluate fails the
        // suite instead of passing for a control.
        const lib = require("../bin/lib/qml-library.js").load(mutant);
        let bad;
        try { bad = verifyPassthrough(lib, false); }
        catch (e) { bad = 1; }
        check("control " + name + " fails the pass-through rows", bad > 0, true);
    }
    for (const [name, needle, replacement] of revealControls) {
        if (source.split(needle).length !== 2) { failures += 1; console.log("  FAIL  control " + name + ": the text to replace must occur once"); continue; }
        const mutant = path.join(scratch, "Dispatch.js");
        fs.writeFileSync(mutant, source.replace(needle, () => replacement));
        const lib = require("../bin/lib/qml-library.js").load(mutant);
        let bad;
        try {
            bad = verifyReveal(lib, false);
        } catch (e) {
            bad = 1;
        }
        check("control " + name + " fails the reveal rows", bad > 0, true);
    }
    const coverControls = [
        ["the old rule: an inactive window is covered", "if (above) return { ok: true, front: false };", "if (self.focusHistoryID !== 0) return { ok: true, front: false };"],
        ["only floating windows cover", "c.hidden === true || c.floating !== true) continue;", "c.hidden === true) continue;"],
        ["the list's order is the stacking", "|| (c.pinned === true) === (self.pinned === true) && j > index;", "|| (c.pinned === true) === (self.pinned === true);"],
        ["the keyboard's window counts as above", "if (above) return { ok: true, front: false };", "if (above || c.focusHistoryID === 0) return { ok: true, front: false };"],
        ["a raise cannot lift a tiled window", "    if (self.floating !== true) return { ok: true, front: true };\n", ""],
        ["pinned windows draw last", "(c.pinned === true && self.pinned !== true)", "false"],
        ["only an overlap covers", "if (other.x >= own.x + own.w || own.x >= other.x + other.w || other.y >= own.y + own.h || own.y >= other.y + other.h) continue;", ""],
        ["only its workspace covers", "if (c.pinned !== true && (key === \"\" || workspaceKey(c.workspace || {}) !== key)) continue;", ""],
        ["a hidden window covers nothing", "c.hidden === true || c.floating !== true) continue;", "c.floating !== true) continue;"],
        ["a window Hyprland lists not visible is not in front", "if (client.visible === false) return false;", ""],
        ["a pinned window shows over a special workspace", "var shown = self.pinned === true\n        ? self.visible !== false && monitors.some(function (m) { return m.id === self.monitor; })\n        : onScreen(self, monitors);", "var shown = onScreen(self, monitors);"]
    ];
    for (const [name, needle, replacement] of coverControls) {
        if (source.split(needle).length !== 2) { failures += 1; console.log("  FAIL  control " + name + ": the text to replace must occur once"); continue; }
        const mutant = path.join(scratch, "Dispatch.js");
        fs.writeFileSync(mutant, source.replace(needle, () => replacement));
        const lib = require("../bin/lib/qml-library.js").load(mutant);
        let bad;
        try {
            bad = verifyCover(lib, false);
        } catch (e) {
            bad = 1;
        }
        check("control " + name + " fails the cover rows", bad > 0, true);
    }
} finally {
    fs.rmSync(scratch, { recursive: true, force: true });
}

if (failures > 0) { console.log("test-dispatch: " + failures + " failing"); process.exit(1); }
console.log("test-dispatch: ok");
