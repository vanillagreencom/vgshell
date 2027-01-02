.pragma library
.import "MonitorLogic.js" as MonitorLogic

// The Hyprland layer: the one Lua file the shell writes, which hyprland.lua
// runs from the line `vgshell hypr wire` keeps first in it, so the user's
// own unbinds and rule switches after that line act on what it made. Its
// values are applied once the whole configuration has loaded
// (appliedLines). Pure: no QML object, no I/O, so
// scripts/test-hyprland-layer.js runs it under node. HyprlandLayer.qml is
// its one caller, and PluginLogic.hyprlandSection makes every plugin section
// it renders.

// The command that writes the file again, which its header names.
var REGENERATE = "vgshell hypr render";

var CONSENT = {
    title: "Connect VGS to Hyprland?",
    message: "VGS adds one line at the top of your hyprland.lua and changes nothing else in it. Without it, the shortcuts of VGS and its settings for windows, displays, keyboard and mouse do not work.",
    connect: "Connect",
    decline: "Not now"
};

function consentView(consent) {
    if (consent.phase !== "asking") return null;
    return {
        title: CONSENT.title,
        message: CONSENT.message,
        actions: { connect: CONSENT.connect, decline: CONSENT.decline },
        failure: consent.failure,
        busy: consent.queued !== ""
    };
}

// The border colours: [Hyprland table path, theme colour name]. `colours`
// holds each name as Theme publishes a colour, `#aarrggbb`. A locked group
// looks like an unlocked one, so each locked key takes its unlocked twin's
// colour; it is still written, because Hyprland gives an unwritten locked
// key its own default colour.
var BORDERS = [
    [["general", "col", "active_border"], "accent"],
    [["general", "col", "inactive_border"], "border"],
    [["general", "col", "nogroup_border_active"], "accent"],
    [["general", "col", "nogroup_border"], "borderSubtle"],
    [["group", "col", "border_active"], "accent"],
    [["group", "col", "border_inactive"], "border"],
    [["group", "col", "border_locked_active"], "accent"],
    [["group", "col", "border_locked_inactive"], "border"],
    [["group", "groupbar", "col", "active"], "accent"],
    [["group", "groupbar", "col", "inactive"], "surfaceRaised"],
    [["group", "groupbar", "col", "locked_active"], "accent"],
    [["group", "groupbar", "col", "locked_inactive"], "surfaceRaised"],
    [["group", "groupbar", "text_color"], "onAccent"],
    [["group", "groupbar", "text_color_inactive"], "text"],
    [["group", "groupbar", "text_color_locked_active"], "onAccent"],
    [["group", "groupbar", "text_color_locked_inactive"], "text"]
];

// The floating TUI's size classes, by name, in the order the layer writes
// them. A floating TUI's terminal opens with its class's app-id, which
// bin/vgshell-tui reads from here under node, and the layer writes one window
// rule per class, named `rule`, that floats the window, centres it and
// sizes it by one rule (tuiWindowLines): `widthShare` by `heightShare` of
// its output, never under `columns` by `rows` terminal cells, inside the
// output's gutters where those cells fit there and never past its bar. A
// class holds no pixel size. Each height share is of the output's logical
// height, capped by the bar and two Theme.size.window.gutter margins; a
// content floor that needs more keeps its cells before those gutters,
// never the bar or border. `default`'s cells are what btop asks in its own
// refusal: "Needed for current config: Width = 80 Height = 36" (btop in
// the System Monitor on the owner's desktop, 2026-10-10). `wide` includes
// that same btop, so keeps 36 rows and 11/8 of the columns, not 6/5 of the
// rows. `tall`, the Updates terminals, needs 25 structural rows. The
// start plan in shell/plugins/vgs.updates/tui/pipeline.sh has at most 15
// entries: title and blank, snapshot, seven sources, both review_line and
// box_review_aur, AUR ordering, blank and log. The two review lines can
// coexist when repository packages are reviewed and an explicit AUR
// command has no paru/yay. bin/lib/tui.sh adds four header border/padding
// rows and six for the confirmation gap, question, help and buttons.
// The nine-row logo, variable wrapped lists, package table and review
// transcript scroll; none sets a minimum height. On a laptop with 900
// logical pixels, 28 for the bar and 12 for each gutter leave a ceiling of 848.
// With the unit fixture's 22 px cell, 25 rows plus padding need 572, so
// tall's 0.75 share is 675, not the whole 872 px work area.
// The 36-row btop floor with padding is 814 and still fits that ceiling.
// Its 125 columns remain pacman's verbose package table's need, or
// pacman prints "insufficient columns available for table display" and a
// plain list instead. pacman 7.1.0's table is its columns' widest cells
// with 2 columns between them (src/pacman/util.c, table_calc_widths and
// table_display); the owner's 54-package update of 2026-10-17 (VGS-1839)
// needs 41 for `cachyos-extra-znver4/python-pydantic-core`, 26 for each
// luajit version, 11 for vscodium's `-141.11 MiB` and 13 for the
// `Download Size` header, 125 with the 8 between (pacman.log and the
// package cache of a host that ran the same update). Only the core writes
// window rules: no plugin sets a size or a class pattern.
var TUI_WINDOWS = {
    "default": { appId: "org.vgs.tui", rule: "vgs:tui", widthShare: 0.4, heightShare: 0.5, columns: 80, rows: 36 },
    "wide": { appId: "org.vgs.tui.wide", rule: "vgs:tui-wide", widthShare: 0.55, heightShare: 0.6, columns: 110, rows: 36 },
    "tall": { appId: "org.vgs.tui.tall", rule: "vgs:tui-tall", widthShare: 0.4, heightShare: 0.75, columns: 125, rows: 25 }
};

// What a terminal keeps of its window beside the grid, counted in cells so
// it grows with the font the floor is measured in: the terminal's own
// padding, which the shell neither sets nor reads, and the part of a cell
// left over where the window is no whole number of cells. Ghostty 1.3.1
// pads 2 points a side unless told otherwise and kitty 0.49.2 pads none
// (`ghostty +show-config --default --docs`; kitty's options/definition.py).
var TUI_PADDING = { columns: 2, rows: 1 };

// The shell's application windows, the summon host's `window` kind. Every
// toplevel the shell maps carries the process's one app-id, which
// shell.qml's `//@ pragma AppId` line sets and Quickshell 0.3.1 gives no
// window its own, so the class is the shell's and the title names the
// window. One rule floats windows except those with a tiled title. It
// centres floating windows across the output with their top at the theme's
// `size.window.topShare` of the output's height; each keeps the size it
// asks for. While window glass is written, a second, named `glassRule`,
// holds their opacity at 1 (appWindowLines).
var APP_WINDOW = { appId: "org.vgs.shell", rule: "vgs:window", glassRule: "vgs:window-glass" };

// Whether a window class is a floating TUI's, whose window is a terminal.
function tuiClass(value) {
    return Object.keys(TUI_WINDOWS).some(function (size) { return value === TUI_WINDOWS[size].appId; });
}

// Every shell window class comes from these existing declarations.
function inputProtectedClass(value) {
    return value === APP_WINDOW.appId || tuiClass(value);
}

// The Hyprland options a manifest's `hyprland.options` may map a setting
// to: input settings and the global display options, each by its Lua
// path, which `hyprctl getoption` reads too, with the type and range
// Hyprland v0.56.2 declares for it (src/config/values/ConfigValues.cpp). A
// string row with `choices` takes those values alone. The path is the Lua
// table key, `tap_to_click`, not the hyphenated option name: Hyprland's Lua
// config refuses `["tap-to-click"]` as an unknown key. The `device` row is no
// option: Hyprland keeps `enabled` per device, so the layer writes it as one
// `hl.device` per touchpad Hyprland lists.
var OPTIONS = {
    "misc.vrr": { type: "int", min: 0, max: 3 },
    // A boolean setting selects native 0/1, not mode 2's EDID primaries.
    // Both on modes use the same client-image HDR test (PQ, HLG, scRGB).
    // https://github.com/hyprwm/Hyprland/blob/v0.57.0/src/render/Renderer.cpp#L2573-L2648
    "render.cm_auto_hdr": { type: "int", min: 0, max: 1, hdr: true },
    "input.kb_layout": { type: "string" },
    "input.kb_variant": { type: "string" },
    "input.kb_options": { type: "string" },
    "input.repeat_rate": { type: "int", min: 0, max: 200 },
    "input.repeat_delay": { type: "int", min: 0, max: 2000 },
    "input.numlock_by_default": { type: "bool" },
    "input.sensitivity": { type: "float", min: -1, max: 1 },
    "input.accel_profile": { type: "string", choices: ["adaptive", "flat"] },
    "input.natural_scroll": { type: "bool" },
    "input.left_handed": { type: "bool" },
    "input.scroll_factor": { type: "float", min: 0, max: 2 },
    "input.touchpad.tap_to_click": { type: "bool" },
    "input.touchpad.natural_scroll": { type: "bool" },
    "input.touchpad.disable_while_typing": { type: "bool" },
    "input.touchpad.clickfinger_behavior": { type: "bool" },
    "input.touchpad.scroll_factor": { type: "float", min: 0, max: 2 },
    "device.touchpad.enabled": { type: "bool", device: "touchpad" }
};

// The characters a string option's value may hold: those of XKB layout,
// variant and option names, which the user's configuration supplies. A
// quote, a backslash or a line break would end the Lua string.
var OPTION_STRING = /^[A-Za-z0-9_.,:()+-]*$/;

// A touchpad name the layer may write into `hl.device`: printable ASCII but
// the quote and the backslash. Hyprland names a device from its descriptor,
// lower case with spaces and commas as dashes, and keeps every other byte.
var DEVICE_NAME = /^[\x20\x21\x23-\x5b\x5d-\x7e]+$/;

// The program file names a manifest's `hyprland.permissions.deny` may list.
// Hyprland matches a permission rule's `binary` as an RE2 full match
// against the canonical path of the client's /proc/<pid>/exe, and a
// keyboard rule against the device name, which names a virtual keyboard
// `hl-virtual-keyboard-<file name>` while `misc:name_vk_after_proc` keeps
// its default, true (Hyprland v0.57.0 helpers/MiscFunctions.cpp
// binaryNameForWlClient, managers/permissions/DynamicPermissionManager.cpp
// clientPermissionMode and clientPermissionModeWithString,
// protocols/VirtualKeyboard.cpp). Of these characters only the dot needs
// escaping in the pattern.
var PERMISSION_BINARY = /^[a-z0-9._-]+$/;
// The permission block's first line: the Hyprland instance since which the
// file has held these rules, `unwired` for rules written while hyprland.lua
// does not load the layer, a digest of every rule line, and, for a block
// withheld, the instance that withheld it. Hyprland adds a `hl.permission`
// rule only at its first launch (LuaBindingsConfigRules.cpp hlPermission,
// isFirstLaunch, v0.57.0) and reads none back, so the rules are loaded only
// when Hyprland launched with a wired hyprland.lua and a file holding these
// same rules: an instance earlier than the running one, whose block no
// earlier instance withheld.
var PERMISSION_MARKER = /^-- Permission rules since (\S+) rules ([0-9a-f]{8})(?: withheld in (\S+))?$/m;
// The catch-all allows after the denies: with enforcement on, a client no
// rule matches gets ASK for these types, and the first matching rule wins
// (clientPermissionMode). A keyboard with no rule is allowed. Hyprland
// consults the rules only for a client whose /proc/<pid>/exe it can resolve
// (binaryNameForWlClient, std::filesystem::canonical), so a client whose
// executable a package upgrade replaced while it runs is asked all the same.
var PERMISSION_ALLOWS = ["screencopy", "cursorpos", "input-capture", "plugin"];
// The user's own calls the permission recorder keeps: `table` on `hl` holds
// `rules`, each `hl.permission` call outside the layer, and `options`, each
// PERMISSION_OPTIONS path an `hl.config` call outside the layer sets, and
// `verb` answers them as one line, `key`, `=` and a JSON object
// { rules: [{ file, line }], options: [{ file, line, path, value }] }, which
// HyprlandState.js asks for and judges.
var USER_PERMISSIONS = { table: "__vgs_permissions", verb: "report", key: "vgs-user-permissions" };
// The options whose value decides what the rules do: the user's own
// enforcement, and the virtual keyboard name the keyboard deny matches,
// `hl-virtual-keyboard-<file name>` only while `misc:name_vk_after_proc` is
// true, its default (protocols/VirtualKeyboard.cpp).
var PERMISSION_OPTIONS = ["ecosystem.enforce_permissions", "misc.name_vk_after_proc"];

function virtualKeyboardName(file) {
    return "hl-virtual-keyboard-" + file;
}

// Hyprland 0.57.2 applies keybinds before matching either hotkeys or binds.
// A disconnected writer can still have a key down (VirtualKeyboard::destroy).
// The layer records the device only after issuing its rule. Hyprland's public
// device list gives names, not the per-device keybinds or release settings.
function textKeyboardLines(sections) {
    var lines = [];
    sections.forEach(function (section) {
        if (section.textKeyboard === undefined) return;
        var name = virtualKeyboardName(section.textKeyboard);
        if (lines.length === 0) lines.push("hl.__vgs_text_keyboards = {}");
        lines.push('hl.device({ name = "' + name + '", keybinds = false, release_pressed_on_close = true })',
            'hl.__vgs_text_keyboards["' + name + '"] = true');
    });
    return lines;
}

// The marker line of TEXT, the layer on disk, or "" for none.
function permissionMarker(text) {
    var found = typeof text === "string" ? PERMISSION_MARKER.exec(text) : null;
    return found === null ? "" : found[0];
}

// The sections that declare `permissions`, by id: the first owns the block.
function permissionOwners(sections) {
    return sections.filter(function (section) { return section.permissions !== null && section.permissions !== undefined; })
        .sort(function (a, b) { return a.id < b.id ? -1 : a.id > b.id ? 1 : 0; });
}

// The consent PHASE (initialState's `consent.phase`) as permissionLines
// reads it: `wired` once hyprland.lua loads the layer, `unknown` before the
// probe answers, else `unwired`: an unwired, absent or unprobed hyprland.lua
// loads nothing, and asking, declining or a probe failure proves no wiring.
function permissionConsent(phase) {
    return phase === "wired" ? "wired" : phase === "pending" ? "unknown" : "unwired";
}

// FNV-1a over TEXT's UTF-16 code units, as eight hex digits: the marker's
// digest, which tells one block's rules from another's.
function permissionDigest(text) {
    var hash = 0x811c9dc5;
    for (var i = 0; i < text.length; i++) hash = Math.imul(hash ^ text.charCodeAt(i), 16777619) >>> 0;
    return ("0000000" + hash.toString(16)).slice(-8);
}

// The recorder of the user's own permission rules and PERMISSION_OPTIONS
// (USER_PERMISSIONS). It wraps `hl.permission` and `hl.config` after the
// layer's own calls and before any line of the user's, and calls Hyprland's
// own function from the call site's chunk, as the user binds' recorder does
// (userBindLines), so Hyprland names an error at the user's line. A call the
// layer makes is not recorded. A comment never runs, so a rule or option
// the user commented out is not recorded.
function permissionRecorderLines() {
    var u = USER_PERMISSIONS;
    return [
        "-- User permissions: the permission rules and options the user's configuration sets, which decide whether VGS writes its own.",
        "do",
        "    local record = { rules = {}, options = {} }",
        "    hl." + u.table + " = record",
        "    local caller = hl." + USER_BINDS.table + ".caller",
        "    local function json(value)",
        "        if type(value) ~= \"string\" then return tostring(value) end",
        "        return \"\\\"\" .. string.gsub(value, \"[%c\\\"\\\\]\", function(c) return string.format(\"\\\\u%04x\", string.byte(c)) end) .. \"\\\"\"",
        "    end",
        "    local function wrap(name, note)",
        "        local original = hl[name]",
        "        hl[name] = function(...)",
        "            local found, call, info = pcall(caller)",
        "            if not found or call == nil then return original(...) end",
        "            pcall(note, string.sub(info.source, 2), info.currentline, ...)",
        "            return call(original, ...)",
        "        end",
        "    end",
        "    wrap(\"permission\", function(file, line) record.rules[#record.rules + 1] = { file = file, line = line } end)",
        "    wrap(\"config\", function(file, line, tree)",
        "        if type(tree) ~= \"table\" then return end",
        "        for _, path in ipairs({ " + PERMISSION_OPTIONS.map(function (path) { return "\"" + path + "\""; }).join(", ") + " }) do",
        "            local group, key = string.match(path, \"^(%w+)%.([%w_]+)$\")",
        "            if type(tree[group]) == \"table\" and tree[group][key] ~= nil then",
        "                record.options[#record.options + 1] = { file = file, line = line, path = path, value = tree[group][key] }",
        "            end",
        "        end",
        "    end)",
        "    function record." + u.verb + "()",
        "        local rules, options = {}, {}",
        "        for _, row in ipairs(record.rules) do rules[#rules + 1] = \"{\\\"file\\\":\" .. json(row.file) .. \",\\\"line\\\":\" .. row.line .. \"}\" end",
        "        for _, row in ipairs(record.options) do",
        "            options[#options + 1] = \"{\\\"file\\\":\" .. json(row.file) .. \",\\\"line\\\":\" .. row.line .. \",\\\"path\\\":\" .. json(row.path) .. \",\\\"value\\\":\" .. json(row.value) .. \"}\"",
        "        end",
        "        return \"" + u.key + "={\\\"rules\\\":[\" .. table.concat(rules, \",\") .. \"],\\\"options\\\":[\" .. table.concat(options, \",\") .. \"]}\"",
        "    end",
        "end"
    ];
}

// Why the user's own configuration, as HyprlandState.userPermissions read
// it (USER), keeps VGS's rules out, or "": the layer's rules load first and
// the first matching rule wins, so they would shadow the user's own rules;
// a user's enforcement setting would be replaced; and with
// `misc:name_vk_after_proc` false the keyboard deny matches nothing.
function permissionConflict(user) {
    var at = function (rows) { return rows.map(function (row) { return row.file + ":" + row.line; }).join(", "); };
    if (user.rules.length > 0) return "your Hyprland configuration sets permission rules at " + at(user.rules);
    var enforce = user.options.filter(function (row) { return row.path === "ecosystem.enforce_permissions"; });
    if (enforce.length > 0) return "your Hyprland configuration sets ecosystem:enforce_permissions at " + at(enforce);
    var named = user.options.filter(function (row) { return row.path === "misc.name_vk_after_proc" && row.value !== true; });
    if (named.length > 0) return "your Hyprland configuration sets misc:name_vk_after_proc to false at " + at(named);
    return "";
}

// The permission block of the first section by id that declares
// `permissions`, as `placed` lines at the layer's top level, which Hyprland
// reads as the layer loads, and `applied` lines for the `config.reloaded`
// callback. Enforcement (`ecosystem:enforce_permissions`, off by default and
// read on every check) turns on only while the section's `enforce` holds and
// the rules are loaded: before then every capture client would be asked.
// PERMISSIONS is { instance, the Hyprland instance signature, marker, the
// permissionMarker of the layer on disk, consent, `wired`, `unwired` or
// `unknown` while the probe has not answered, and user,
// HyprlandState.userPermissions' reply: { ok: true, present: false } while
// Hyprland holds no recorder, { ok: true, present: true, rules, options }
// or { ok: false, error } }. The recorder is written whenever a section
// declares permissions; the rules only once a present record shows no
// permissionConflict. `state` is null with no declaring section, else
// { id, state, error }: `unwired` while hyprland.lua does not load the
// layer, `reading` while Hyprland holds no recorder, `withheld` with the
// conflict or the failed read as `error`, `withheld-loaded` where Hyprland
// still holds the rules it launched with, `pending-restart` until Hyprland
// launches with them, then `enforced` or `allowed`.
function permissionLines(sections, permissions) {
    var owners = permissionOwners(sections);
    if (owners.length === 0) return { placed: [], applied: [], state: null, conflicts: [] };
    var owner = owners[0];
    var conflicts = owners.slice(1).map(function (section) { return { id: section.id, heldBy: owner.id }; });
    if (permissions === null || permissions === undefined || permissions.user === null || permissions.user === undefined)
        throw new Error("HyprlandLayer: permissions of " + owner.id + " rendered before Hyprland's permission record was read");
    var rules = [];
    owner.permissions.deny.forEach(function (name) {
        var file = name.replace(/\./g, "\\\\.");
        rules.push("hl.permission({ binary = \".*/" + file + "\", type = \"screencopy\", mode = \"deny\" })",
            "hl.permission({ binary = \".*/" + file + "\", type = \"cursorpos\", mode = \"deny\" })",
            "hl.permission({ binary = \"" + virtualKeyboardName(file) + "\", type = \"keyboard\", mode = \"deny\" })");
    });
    PERMISSION_ALLOWS.forEach(function (type) { rules.push("hl.permission({ binary = \".*\", type = \"" + type + "\", mode = \"allow\" })"); });
    var digest = permissionDigest(rules.join("\n"));
    var instance = /^[\x21-\x7e]+$/.test(permissions.instance) ? permissions.instance : "";
    var prior = PERMISSION_MARKER.exec(permissions.marker);
    var launched = instance !== "" && prior !== null && prior[2] === digest
        && prior[1] !== "unwired" && prior[1] !== instance && (prior[3] === undefined || prior[3] === instance);
    var since = permissions.consent === "unwired" ? "unwired" : launched ? prior[1] : instance || "unknown";
    var user = permissions.user;
    var state = permissions.consent === "unwired" ? "unwired" : !user.ok ? "withheld" : !user.present ? "reading"
        : permissionConflict(user) !== "" ? "withheld" : "";
    var error = !user.ok ? "Hyprland's record of your permission rules is unread: " + user.error : user.present ? permissionConflict(user) : "";
    var recorder = [""].concat(permissionRecorderLines());
    if (state !== "") {
        if (state === "withheld" && launched) {
            state = "withheld-loaded";
            error += "; the rules VGS loaded when Hyprland started stay in force until you sign in again";
        }
        return {
            placed: ["-- Permission rules since " + since + " rules " + digest + " withheld in " + (instance || "unknown"),
                "-- permission rules of " + owner.id + " withheld: " + state].concat(recorder),
            applied: [],
            state: { id: owner.id, state: state, error: state === "withheld" || state === "withheld-loaded" ? error : "" },
            conflicts: conflicts
        };
    }
    var enforced = launched && owner.permissions.enforce;
    return {
        placed: ["-- Permission rules since " + since + " rules " + digest,
            "-- " + owner.id + " " + commentText(owner.version) + ": permission rules from its manifest, which Hyprland reads only when it starts."].concat(rules, recorder),
        applied: enforced ? ["-- " + owner.id + ": Hyprland enforces its permission rules.", "hl.config({ ecosystem = { enforce_permissions = true } })"] : [],
        state: { id: owner.id, state: !launched ? "pending-restart" : enforced ? "enforced" : "allowed", error: "" },
        conflicts: conflicts
    };
}

// The values the layer applies once the whole configuration has loaded:
// `table` on `hl` holds `start`, each written option's value as the layer
// loads, before any line of the user's, and `user`, the value the user's
// configuration gave an option, where it changed that option to a value
// other than the one the layer then set. `verb` answers `user` as one
// line, `key`, `=` and a JSON list of { path, value } sorted by path, which
// HyprlandState.js asks for and judges.
var USER_VALUES = { table: "__vgs_options", verb: "report", key: "vgs-user-values" };

// The binds the user's configuration makes: `table` on `hl` holds `rows`,
// one per default-submap bind made outside the layer at this load, and
// `verb` answers them as one line, `key`, `=` and a JSON list of { file,
// line, text, modmask, key, keycode } in the order the binds were made,
// which HyprlandState.js asks for and judges.
var USER_BINDS = { table: "__vgs_binds", verb: "report", key: "vgs-user-binds", sourceKey: "vgs-main-config", matchKey: "vgs-main-match" };

// The switch a plugin's manifest may map to a boolean setting: a workspace
// rule, which holds where it stands.
var APPEARANCE_GROUPS = ["noGaps"];
var APPEARANCE_DEFAULTS = { noGaps: false };
// The theme's groups, which a user's own line would replace: they are
// applied after the configuration, each while the theme's `groups` says
// so, which the user's Appearance values decide (ThemeLogic.APPEARANCE).
var APPLIED_GROUPS = ["borders", "radius", "motion", "glass", "glow"];
// The option of each applied group a user's Appearance row shows, by the
// path `hyprctl getoption` and `hl.get_config` read and its type, as for
// OPTIONS, and `member`, the shell.json `appearance` member that decides
// the group (ThemeLogic.APPEARANCE, whose `hyprland` names the same group;
// scripts/test-hyprland-layer.js holds the two equal). Kept out of
// OPTIONS, which a manifest may map a setting to. The nested Hyprland
// v0.56.2 answered `getoption` in this dot form for the first three
// (scripts/smoke/rows/appearance.sh, 2026-10-08). Window glass reads the
// active opacity, not the blur switch: Hyprland's blur is on by default,
// so only the opacity, 1 by default, tells the written group apart. Window
// glow reads its switch, off by default.
// scripts/smoke/rows/appearance.sh reads both back.
var APPEARANCE_PATHS = {
    borders: { path: "general.border_size", type: "int", member: "borderWidth" },
    radius: { path: "decoration.rounding", type: "int", member: "windowRadius" },
    motion: { path: "animations.enabled", type: "bool", member: "windowAnimations" },
    glass: { path: "decoration.active_opacity", type: "float", member: "glassSurfaces" },
    glow: { path: "decoration.glow.enabled", type: "bool", member: "windowGlow" }
};

// The getoption type of PATH, an OPTIONS or APPEARANCE_PATHS path, or null
// for one getoption cannot read: the per-device row and any other path.
function readType(path) {
    if (Object.prototype.hasOwnProperty.call(OPTIONS, path))
        return OPTIONS[path].device === undefined ? OPTIONS[path].type : null;
    var groups = Object.keys(APPEARANCE_PATHS);
    for (var i = 0; i < groups.length; i++)
        if (APPEARANCE_PATHS[groups[i]].path === path) return APPEARANCE_PATHS[groups[i]].type;
    return null;
}

// Hyprland animation presets VGS owns. `smooth` sets window, layer and fade
// timings and gives workspaces a leaf too, so the preset is complete for
// this layer's scope.
var MOTION = {
    none: { curves: {}, animations: [] },
    snappy: {
        curves: {
            vgsSnappy: [[0.15, 0], [0.1, 1]],
            vgsLinear: [[0, 0], [1, 1]]
        },
        animations: [
            { leaf: "windows", speed: 1.8, bezier: "vgsSnappy" },
            { leaf: "windowsIn", speed: 2.0, bezier: "vgsSnappy", style: "popin 85%" },
            { leaf: "windowsOut", speed: 1.0, bezier: "vgsLinear", style: "popin 85%" },
            { leaf: "layers", speed: 1.8, bezier: "vgsSnappy" },
            { leaf: "layersIn", speed: 2.0, bezier: "vgsSnappy", style: "fade" },
            { leaf: "layersOut", speed: 1.0, bezier: "vgsLinear", style: "fade" },
            { leaf: "fadeIn", speed: 1.0, bezier: "vgsSnappy" },
            { leaf: "fadeOut", speed: 0.8, bezier: "vgsLinear" },
            { leaf: "fade", speed: 1.5, bezier: "vgsSnappy" },
            { leaf: "fadeLayersIn", speed: 1.0, bezier: "vgsSnappy" },
            { leaf: "fadeLayersOut", speed: 0.8, bezier: "vgsLinear" },
            { leaf: "workspaces", speed: 1.6, bezier: "vgsSnappy", style: "slide" }
        ]
    },
    smooth: {
        curves: {
            vgsEaseOutQuint: [[0.23, 1], [0.32, 1]],
            vgsAlmostLinear: [[0.5, 0.5], [0.75, 1.0]],
            vgsQuick: [[0.15, 0], [0.1, 1]],
            vgsLinear: [[0, 0], [1, 1]]
        },
        animations: [
            { leaf: "windows", speed: 3.79, bezier: "vgsEaseOutQuint" },
            { leaf: "windowsIn", speed: 4.1, bezier: "vgsEaseOutQuint", style: "popin 87%" },
            { leaf: "windowsOut", speed: 1.49, bezier: "vgsLinear", style: "popin 87%" },
            { leaf: "layers", speed: 3.81, bezier: "vgsEaseOutQuint" },
            { leaf: "layersIn", speed: 4, bezier: "vgsEaseOutQuint", style: "fade" },
            { leaf: "layersOut", speed: 1.5, bezier: "vgsLinear", style: "fade" },
            { leaf: "fadeIn", speed: 1.73, bezier: "vgsAlmostLinear" },
            { leaf: "fadeOut", speed: 1.46, bezier: "vgsAlmostLinear" },
            { leaf: "fade", speed: 3.03, bezier: "vgsQuick" },
            { leaf: "fadeLayersIn", speed: 1.79, bezier: "vgsAlmostLinear" },
            { leaf: "fadeLayersOut", speed: 1.39, bezier: "vgsAlmostLinear" },
            { leaf: "workspaces", speed: 3.5, bezier: "vgsEaseOutQuint", style: "slide" }
        ]
    }
};

// Full-screen overlay keyboard capture. The generated layer loads first in
// hyprland.lua, so it can learn focus dispatchers the user builds after it.
// An overlay of a plugin whose surfaces are glass material maps under its
// material namespace (MATERIAL_NAMESPACES) and captures alike.
var OVERLAY_CAPTURE = {
    submap: "vgs:capture",
    namespaces: ["vgs:overlay", "vgs:overlay-glass"],
    appid: "vgs",
    shortcuts: { left: "overlay-left", right: "overlay-right", up: "overlay-up", down: "overlay-down" }
};

// The area selector's button cancel. slurp maps its selection layer under
// `namespace`, and slurp 1.5.0 ends a selection on any pointer button
// (main.c pointer_handle_button), so a right click selected the box under
// the pointer. While that layer is mapped Hyprland enters `submap`, which
// holds every plugin bind and turns each of `buttons`, every button but
// the left, into slurp's own `key` cancel, as slurp's later main.c does;
// Hyprland sends slurp neither the consumed press nor its release
// (KeybindManager::onMouseEvent, v0.56.2), and send_key_state with no
// window sends the key to the keyboard focus, which slurp's exclusive layer
// holds. It sends the press alone: slurp ends on it, and a release would
// reach whatever takes the keyboard after slurp (Actions::sendKeyState).
// A selection mapped over an overlay takes this submap; the overlay's
// returns when the selection closes.
var SELECTION_CANCEL = {
    submap: "vgs:selection",
    namespace: "selection",
    buttons: ["mouse:273", "mouse:274", "mouse:275", "mouse:276"],
    key: "Escape",
    description: "vgs:selection-cancel"
};

// The key capture pass-through: while a key field captures a combo, or a
// core capture that holds no window such as a bar drag waits for Escape, the
// shell asks Hyprland through Dispatch.js to enter `submap`, whose one bind
// is `cancel`, so every other key reaches the focused app or shell window.
// Hyprland leaves it on `cancel`, after `timeoutMs` and whenever the layer
// runs again, since a reload cancels every `hl.timer` and a submap with no
// timeout left would hold every bind; captures entered through `enter` also leave when their window
// closes. The shell leaves it on commit and teardown. `timeoutMs` bounds how
// long a wedged shell holds every bind: long enough to find and press a
// chord. `table` is the name of the Lua table on `hl` that holds the
// submap's state and its functions, named by `verbs`, which Dispatch.js
// calls.
var KEY_PASSTHROUGH = {
    submap: "vgs:passthrough",
    cancel: "Escape",
    description: "vgs:passthrough-cancel",
    timeoutMs: 10000,
    table: "__vgs_key_passthrough",
    verbs: { enter: "enter", enterAnyWindow: "enterAnyWindow", leave: "leave" }
};

// The pads a plugin's `hyprland.pads` setting lists (Pads.js): each pad's
// window lives in the special workspace `workspace` and its name, tiled
// and sized by that workspace's gaps, and `table` on `hl` holds `verb`, the
// function Dispatch.padRequest calls with a pad's name and a screen. The
// pads move in and out on `curve`, a copy of the theme's motion preset's
// workspace curve.
// The toggle's named outcomes are `vgs-pad=<answer>` with ANSWERS' keys:
// `no-pad` for a name the table does not hold, `no-window` for a pad whose
// workspace holds no window, `no-screen` for a screen Hyprland does not
// list. A plugin reads Hyprland's answer by this key.
var PADS = {
    table: "__vgs_pads",
    verb: "toggle",
    workspace: "special:vgs-pad-",
    curve: "vgsPad",
    answers: ["no-pad", "no-window", "no-screen"]
};

function overlayCaptureDirections() {
    return ["left", "right", "up", "down"];
}

function overlayCaptureGlobal(direction) {
    var name = OVERLAY_CAPTURE.shortcuts[direction];
    if (name === undefined) throw new Error("HyprlandLayer: overlay direction " + JSON.stringify(direction) + " unknown");
    return OVERLAY_CAPTURE.appid + ":" + name;
}

// A Theme colour, `#aarrggbb`, as Hyprland reads one: `rgba(rrggbbaa)`.
function hyprColour(name, value) {
    if (typeof value !== "string" || !/^#[0-9a-fA-F]{8}$/.test(value))
        throw new Error("HyprlandLayer: colour " + name + " must be #aarrggbb, got " + JSON.stringify(value));
    return "rgba(" + value.slice(3, 9) + value.slice(1, 3) + ")";
}

// TEXT for one comment line. Plugin and theme metadata reach a comment, so
// every character that could end the comment or escape the file's text is
// replaced: a newline there would put plugin text into the compositor's Lua.
function commentText(text) {
    return String(text).replace(/[^\x20-\x7e]/g, "?");
}

// The key `SUPER+SPACE` as a Hyprland bind names it, `SUPER + SPACE`.
function bindKeys(key) {
    return key.split("+").join(" + ");
}

// Starts VGS when Hyprland starts, in a session uwsm does not manage too.
// The command is named, not a tree's path, so every tree renders the same
// layer; a start leaves a running shell alone, so the XDG autostart entry
// and this line together start one.
var START_LINE = "hl.on(\"hyprland.start\", function () hl.exec_cmd(\"vgshell start\") end)";

function luaNumber(value) {
    if (typeof value !== "number" || !isFinite(value))
        throw new Error("HyprlandLayer: number must be finite, got " + JSON.stringify(value));
    var rounded = Math.round(value * 100) / 100;
    return Math.abs(rounded - Math.round(rounded)) < 0.000001 ? String(Math.round(rounded)) : String(rounded);
}

function boundedWhole(value, min, max) {
    return Math.max(min, Math.min(max, Math.round(value)));
}

// The nested table TREE, built from BORDERS, as Lua lines at DEPTH.
function tableLines(tree, depth) {
    var pad = new Array(depth + 1).join("    ");
    var lines = [];
    Object.keys(tree).forEach(function (name) {
        if (typeof tree[name] === "string") {
            lines.push(pad + name + " = \"" + tree[name] + "\",");
        } else if (typeof tree[name] === "number") {
            lines.push(pad + name + " = " + luaNumber(tree[name]) + ",");
        } else if (typeof tree[name] === "boolean") {
            lines.push(pad + name + " = " + (tree[name] ? "true" : "false") + ",");
        } else {
            lines.push(pad + name + " = {");
            lines = lines.concat(tableLines(tree[name], depth + 1));
            lines.push(pad + "},");
        }
    });
    return lines;
}

function borderLines(theme, themeName, themeShadows) {
    var tree = {};
    BORDERS.forEach(function (row) {
        var node = tree;
        var path = row[0];
        for (var i = 0; i < path.length - 1; i++) {
            if (node[path[i]] === undefined) node[path[i]] = {};
            node = node[path[i]];
        }
        node[path[path.length - 1]] = hyprColour(row[1], theme.colours[row[1]]);
    });
    // Hyprland v0.56.2 draws the caption fill only with groupbar gradients:
    // CHyprGroupBarDecoration.cpp, draw(). On-fill text needs that fill.
    tree.group.groupbar.gradients = true;
    tree.general.border_size = theme.hyprland.border.size;
    if (themeShadows)
        tree.decoration = { shadow: { color: hyprColour("hyprland.shadow.color", theme.hyprland.shadow.color) } };
    return ["-- Theme " + commentText(themeName) + ": window, group and group bar borders.", "hl.config({"]
        .concat(tableLines(tree, 1), ["})"]);
}

function radiusLines(theme, highestScale) {
    var radius = theme.hyprland.window.radius;
    var groupRadius = theme.hyprland.window.groupRadius;
    var scale = typeof highestScale === "number" && isFinite(highestScale) && highestScale > 0 ? highestScale : 1;
    var groupbar = boundedWhole(groupRadius * scale, 0, 20);
    return [
        "-- Theme appearance: corner radius.",
        "-- Group tabs use " + (groupRadius === radius ? "the window radius" : "the group tab radius (" + luaNumber(groupRadius) + ")") + " times the highest monitor scale (" + luaNumber(scale) + "), bounded to 20.",
        "hl.config({",
        "    decoration = {",
        "        rounding = " + luaNumber(radius) + ",",
        "        rounding_power = " + luaNumber(theme.hyprland.window.roundingPower) + ",",
        "    },",
        "    group = {",
        "        groupbar = {",
        "            rounding = " + luaNumber(groupbar) + ",",
        "            gradient_rounding = " + luaNumber(groupbar) + ",",
        "        },",
        "    },",
        "})"
    ];
}

function motionLines(theme) {
    var preset = theme.hyprland.motion.preset;
    var scale = theme.motionScale;
    if (scale === 0 || preset === "none")
        return ["-- Theme appearance: window animations.", "hl.config({ animations = { enabled = false } })"];
    var row = MOTION[preset];
    if (row === undefined)
        throw new Error("HyprlandLayer: motion preset " + JSON.stringify(preset) + " is not known");
    var lines = ["-- Theme appearance: window animations.", "hl.config({ animations = { enabled = true } })"];
    Object.keys(row.curves).forEach(function (name) {
        var points = row.curves[name];
        lines.push("hl.curve(\"" + name + "\", { type = \"bezier\", points = { { " + luaNumber(points[0][0]) + ", " + luaNumber(points[0][1]) + " }, { " + luaNumber(points[1][0]) + ", " + luaNumber(points[1][1]) + " } } })");
    });
    row.animations.forEach(function (animation) {
        var speed = Math.max(0.01, animation.speed * scale);
        var fields = ["leaf = \"" + animation.leaf + "\"", "enabled = true", "speed = " + luaNumber(speed), "bezier = \"" + animation.bezier + "\""];
        if (animation.style !== undefined) fields.push("style = \"" + animation.style + "\"");
        lines.push("hl.animation({ " + fields.join(", ") + " })");
    });
    return lines;
}

// The blur behind the shell's own glass while every surface draws it
// (ThemeLogic's `surfaceBlur`): the layers its hosts name, `vgs:` and a
// summoned kind other than `window` (SummonLayer.qml), the plugins'
// passive layers (LayerHost.qml), the requirement notice (NoticeHost.qml)
// and the shared dialog (ModalDialog.qml), and their popups. A popup of a
// layer surface, which a Quickshell PopupWindow of a PanelWindow is, takes
// its blur from its layer's rule `blur_popups`, never from
// `decoration.blur.popups` (Hyprland 0.56.2 LayerRuleApplicator
// `blurPopups`); the bar's popups (BarHost.qml `vgs:bar`) take a rule of
// their own, which leaves the bar itself unblurred. The key `blur_popups`
// is HL.LayerRuleSpec's in the stubs Hyprland 0.56.2 ships,
// /usr/share/hypr/stubs/hl.meta.lua. A pixel at or under `ignoreAlpha` is
// not blurred, Hyprland discarding `a <= ignore_alpha`: 0.7 lies above a
// scrim's 0.6 (Tokens.js `color.scrim`) and the transparent rest of a layer
// that covers its screen, and under the lowest glass fill, 0.8 dark and
// 0.85 light (Glass.js).
var SURFACE_BLUR = { namespace: "^vgs:(panel|menu|overlay|layer|edge|notice|dialog)$", popupsOnly: "^vgs:bar$", ignoreAlpha: 0.7 };

// Window glass, VGlass for Hyprland's own windows: the blur behind them,
// their opacity while focused and while not, and their drop shadow, from
// Theme.glass.window. Hyprland 0.56.2 draws no sheen without a shader, so
// none is written. It comes after the borders group, so its shadow colour
// is the one in force while both are written. While every surface draws
// glass, the blur also reaches the popups of toplevel windows, such as the
// Settings window's (SURFACE_BLUR): `decoration.blur.popups` is global, so
// it reaches every application's popups, not only the shell's. render
// writes the layers' rules.
function glassLines(theme, themeShadows) {
    var glass = theme.glass;
    var surfaces = theme.groups.surfaceBlur === true;
    var lines = [
        "-- Theme appearance: window glass.",
        "hl.config({",
        "    decoration = {",
        "        active_opacity = " + luaNumber(glass.opacity) + ",",
        "        inactive_opacity = " + luaNumber(glass.inactiveOpacity) + ",",
        "        blur = {",
        "            enabled = true,",
        "            size = " + luaNumber(glass.blurSize) + ",",
        "            passes = " + luaNumber(glass.blurPasses) + ","
    ];
    if (surfaces)
        lines.push("            popups = true,", "            popups_ignorealpha = " + luaNumber(SURFACE_BLUR.ignoreAlpha) + ",");
    lines.push("        },");
    if (themeShadows) lines = lines.concat([
        "        shadow = {",
        "            enabled = true,",
        "            range = " + luaNumber(glass.shadowRange) + ",",
        "            render_power = " + luaNumber(glass.shadowPower) + ",",
        "            color = \"" + hyprColour("glass.window.shadowColor", glass.shadowColor) + "\",",
        "        },"
    ]);
    return lines.concat(["    },", "})"]);
}

function customShadowLines(values, theme) {
    function colour(value, fallback) {
        return value === "" ? fallback : "rgba(" + value.slice(1) + (value.length === 7 ? "ff" : "") + ")";
    }
    var themeColour = theme.groups.glass
        ? hyprColour("glass.window.shadowColor", theme.glass.shadowColor)
        : hyprColour("hyprland.shadow.color", theme.hyprland.shadow.color);
    var active = colour(values.color, themeColour);
    var shadow = {
        enabled: values.enabled,
        range: values.range,
        render_power: values.render_power,
        sharp: values.sharp,
        // LuaConfigVec2 in Hyprland v0.57.0 accepts two numbers in a string.
        offset: luaNumber(values.offsetX) + " " + luaNumber(values.offsetY),
        scale: values.scale,
        color: active,
        color_inactive: colour(values.color_inactive, active)
    };
    return ["-- Custom window shadows.", "hl.config({"]
        .concat(tableLines({ decoration: { shadow: shadow } }, 1), ["})"]);
}

// Hyprland v0.57.0 matches `float` against the current window state and
// exposes only `no_shadow` per window. It still checks global enabled first.
function shadowRuleLines(id, values) {
    return ["tiled", "floating"].map(function (kind) {
        return "hl.window_rule({ name = \"" + id + ":shadow-" + kind + "\", match = { float = " +
            (kind === "floating") + " }, no_shadow = " + !values[kind] + " })";
    });
}

// The layer rules of SURFACE_BLUR, written beside the application window's
// rule while every surface draws glass, which writes the glass group too
// (ThemeLogic `surfaceBlur`): the shell's layers and their popups, and the
// bar's popups alone.
function surfaceBlurLines() {
    var alpha = "ignore_alpha = " + luaNumber(SURFACE_BLUR.ignoreAlpha);
    return [
        "-- The shell's own layers and popups take the blur while every surface draws glass.",
        "hl.layer_rule({ name = \"vgs:glass\", match = { namespace = \"" + SURFACE_BLUR.namespace + "\" }, blur = true, blur_popups = true, " + alpha + " })",
        "hl.layer_rule({ name = \"vgs:glass-bar\", match = { namespace = \"" + SURFACE_BLUR.popupsOnly + "\" }, blur_popups = true, " + alpha + " })"
    ];
}

// The screen freeze's surfaces (FreezeHost) map and unmap with no
// animation, the theme's or the user's own: a fade or a slide would show
// the live screen through the still frame while a capture reads the
// output. `no_anim` is Hyprland 0.57.0's layer rule effect, as its bundled
// example configuration's "no-anim-overlay" rule writes it.
var FREEZE_NAMESPACE = "^vgs:freeze$";

function freezeLines() {
    return [
        "-- The screen freeze draws its still frame at once and leaves at once.",
        "hl.layer_rule({ name = \"vgs:freeze\", match = { namespace = \"" + FREEZE_NAMESPACE + "\" }, no_anim = true })"
    ];
}

// Window glow, Hyprland 0.56.2's `decoration.glow`: a glow inside the
// focused window, from the theme's hyprland.glow tokens, a gradient from
// `color` to `colorEnd` at `angle`, and `inactive` for the other windows.
function glowLines(theme) {
    var glow = theme.hyprland.glow;
    return [
        "-- Theme appearance: window glow.",
        "hl.config({",
        "    decoration = {",
        "        glow = {",
        "            enabled = true,",
        "            range = " + luaNumber(glow.range) + ",",
        "            render_power = " + luaNumber(glow.renderPower) + ",",
        "            color = { colors = { \"" + hyprColour("hyprland.glow.color", glow.color) + "\", \"" + hyprColour("hyprland.glow.colorEnd", glow.colorEnd) + "\" }, angle = " + luaNumber(glow.angle) + " },",
        "            color_inactive = \"" + hyprColour("hyprland.glow.inactive", glow.inactive) + "\",",
        "        },",
        "    },",
        "})"
    ];
}

// No window gaps: zero inner and outer gaps on every workspace. Workspace
// rules, not `general` gaps, so a user's own `general.gaps_*` after the
// loading line leaves the switch in force; the empty selector matches every
// workspace, special ones included. Off, the layer
// writes no gaps and the user's or Hyprland's own apply, whatever the theme.
function noGapsLines() {
    return [
        "-- Window gaps: none on every workspace.",
        "hl.workspace_rule({ workspace = \"\", gaps_in = 0, gaps_out = 0 })"
    ];
}

function appearanceOwner(sections) {
    var owners = sections.filter(function (section) {
        return section.appearance !== undefined && Object.keys(section.appearance).length > 0;
    }).sort(function (a, b) { return a.id < b.id ? -1 : a.id > b.id ? 1 : 0; });
    return { owner: owners.length === 0 ? null : owners[0], conflicts: owners.slice(1).map(function (section) { return { id: section.id, heldBy: owners[0].id }; }) };
}

function groupSwitches(sections) {
    var resolved = appearanceOwner(sections);
    var groups = {};
    APPEARANCE_GROUPS.forEach(function (group) {
        if (resolved.owner !== null && resolved.owner.appearance[group] !== undefined)
            groups[group] = resolved.owner.appearance[group];
        else
            groups[group] = { setting: "core default", enabled: APPEARANCE_DEFAULTS[group] };
    });
    return { groups: groups, owner: resolved.owner, conflicts: resolved.conflicts };
}

function disabledGroupLine(group, setting) {
    return "-- Theme appearance: " + group + " left to the user's config; " + commentText(setting) + " is off.";
}

function unwrittenGroupLine(group) {
    return "-- Theme appearance: " + group + " left to the user's config by shell.json appearance." + APPEARANCE_PATHS[group].member + ".";
}

// The value the layer writes at applied group GROUP's APPEARANCE_PATHS
// path under THEME.
function appearanceValue(group, theme) {
    switch (group) {
    case "borders": return theme.hyprland.border.size;
    case "radius": return theme.hyprland.window.radius;
    case "motion": return !(theme.motionScale === 0 || theme.hyprland.motion.preset === "none");
    case "glass": return theme.glass.opacity;
    case "glow": return true;
    }
    throw new Error("HyprlandLayer: applied group " + JSON.stringify(group) + " is not one of " + APPLIED_GROUPS.join(", "));
}

// The Lua string literal of the class pattern that matches APP_ID alone: the
// pattern is anchored and each dot is escaped for the regex, then that
// backslash for Lua, so the rule and the app-id cannot differ.
function classLiteral(appId) {
    return "\"^" + appId.split(".").join("\\\\.") + "$\"";
}

// One margin of MARGINS, a length in logical pixels, refused unless it is a
// finite number of at least 0.
function tuiMargin(margins, name) {
    var value = margins === undefined || margins === null ? undefined : margins[name];
    if (typeof value !== "number" || !isFinite(value) || value < 0)
        throw new Error("HyprlandLayer: tuiMargins." + name + " must be a finite number of at least 0, got " + JSON.stringify(value));
    return value;
}

// One side of CELL, a length in logical pixels, refused unless it is a
// finite number above 0: HyprlandLayer.qml measures it from a font, and a
// side Qt could not measure would write a floor of no size.
function tuiCell(cell, name) {
    var value = cell === undefined || cell === null ? undefined : cell[name];
    if (typeof value !== "number" || !isFinite(value) || value <= 0)
        throw new Error("HyprlandLayer: tuiCell." + name + " must be a finite number above 0, got " + JSON.stringify(value));
    return value;
}

// One axis of a floating TUI's size, a Hyprland expression: SHARE of the
// output's length along AXIS, `monitor_w` or `monitor_h`, never under
// CELLS cells of CELL logical pixels each, rounded up to a whole pixel,
// and never over the output less MARGIN while those cells fit there.
// Where they do not, the axis gives up as much of MARGIN as the cells
// need and never more than leaves HARD, the part of MARGIN it keeps: the
// bar, if any, and the border Hyprland draws outside the window on each
// side. A 1366x768 output leaves 716 px under a 28 px bar and inside a
// 12 px gutter a side, and a terminal with 20 px rows opened there with 35 of
// them where btop asks 36 (the `default` and `wide` classes in the nested
// sandbox, 2026-10-10). Hyprland v0.56.2 evaluates the text with muParser
// (Math::CExpression, src/helpers/math/Expression.cpp), whose `min`,
// `max` and `*` this uses, one inside another: libmuparser 2.3.5 answered
// 814, 738 and 1080 for
// `min(max(monitor_h*0.5,814),max(monitor_h-50,min(814,monitor_h-30)))`
// with monitor_h 1000, 768 and 2160 (a C++ run against the installed
// library, 2026-10-10). A share is seldom a whole number of pixels, and
// Hyprland keeps the fraction (DefaultFloatingAlgorithm.cpp takes the
// computed size as it is).
function tuiLength(axis, share, cells, cell, margin, hard) {
    var floor = luaNumber(Math.ceil(cells * cell));
    return "\"min(max(" + axis + "*" + luaNumber(share) + "," + floor + "),max(" + axis + "-" + margin + ",min(" + floor + "," + axis + "-" + hard + ")))\"";
}

// MARGINS is { bar, gutter }: Theme.bar.height and size.window.gutter. CELL
// is { width, height }, one terminal cell as HyprlandLayer.qml estimates
// it. BORDER is the theme's window border, `general.border_size`, which
// Hyprland draws outside the window's size. Each size is two Hyprland
// expressions (tuiLength), which v0.56.2 evaluates against the monitor's
// logical size when the window maps: the class's share of the output,
// never under its cells with TUI_PADDING's, never wider than the output
// less `gutter` a side, nor taller than the output less the bar and
// `gutter` a side, while its cells fit there. A class whose cells do not
// fit there takes the gutters on that axis as far as they need, and keeps
// BORDER a side so its frame stays on the output and off the bar.
// Hyprland offers no reserved-area variable, so the bar's height is taken
// whether or not a bar is up, and a screen with no bar leaves a clamped
// TUI that many pixels short. The rule owns the geometry, so it also
// refuses a client's maximize request: kitty 0.49.2 stores a closed
// window's `window-state` and, on its next open, answers the rule's
// configure with `set_maximized`, which Hyprland 0.56.2 grants as
// fullscreen 1 at the output's whole work area unless the event is
// suppressed (WAYLAND_DEBUG=1 of kitty under this rule in the nested
// sandbox, 2026-10-12).
function tuiWindowLines(margins, cell, border) {
    var across = luaNumber(2 * tuiMargin(margins, "gutter"));
    var keptAcross = luaNumber(2 * border);
    var keptDown = luaNumber(tuiMargin(margins, "bar") + 2 * border);
    var down = luaNumber(tuiMargin(margins, "bar") + 2 * tuiMargin(margins, "gutter"));
    return ["-- Floating TUIs: each size class's app-id floats, centred, at its share of its output or its cells, inside the gutters where its cells fit there, never past the bar."].concat(Object.keys(TUI_WINDOWS).map(function (size) {
        var row = TUI_WINDOWS[size];
        var width = tuiLength("monitor_w", row.widthShare, row.columns + TUI_PADDING.columns, tuiCell(cell, "width"), across, keptAcross);
        var height = tuiLength("monitor_h", row.heightShare, row.rows + TUI_PADDING.rows, tuiCell(cell, "height"), down, keptDown);
        return "hl.window_rule({ name = \"" + row.rule + "\", match = { class = " + classLiteral(row.appId) + " }, float = true, center = true, suppress_event = \"maximize\", size = { " + width + ", " + height + " } })";
    }));
}

// TOP is the theme's `size.window.topShare`, refused unless it is a
// finite number from 0 to 1. The window rule places each shell window
// once, at map: centred across the output and with its top at TOP of the
// output's height, so a window grows downward from one top whatever height
// it asks (docs/architecture/design-system.md § Layout). Hyprland 0.56.2
// evaluates a `move` rule's two expressions with muParser against the
// monitor's logical size and the window's asked size, then adds the
// monitor's position (Window.cpp calculateSingleExpr,
// DefaultFloatingAlgorithm.cpp newTarget), and a whitespace separates the
// two, so neither holds a space. muParser 2.3.5's `rint` is
// `floor(v + 0.5)` (muParserTemplateMagic.h), which is JavaScript's
// Math.round for these positive values, so OverlayState.windowRoom
// reads the same whole-pixel top and no odd size leaves a half pixel.
// The bar is a top layer, so the output's width is the work area's and
// centring across the output centres in it. The rule stands before the
// user's lines, so a user's own later `move` or `center` rule for the class
// wins: in Hyprland 0.56.2 each clears the other (WindowRuleApplicator.cpp).
function windowTopShare(value) {
    if (typeof value !== "number" || !isFinite(value) || value < 0 || value > 1)
        throw new Error("HyprlandLayer: windowTopShare must be a finite number from 0 to 1, got " + JSON.stringify(value));
    return String(value);
}

// Quote one title for RE2. Hex escapes keep control bytes out of the Lua
// source and the string Hyprland reads, including a possible NUL.
function windowTitlePattern(title) {
    return title.replace(/[.+*?^$()|[\]{}\\]/g, "\\$&").replace(/[\x00-\x1f\x7f]/g, function (ch) {
        return "\\x" + ("0" + ch.charCodeAt(0).toString(16)).slice(-2);
    });
}

// GLASS is whether the window glass group is written (theme.groups.glass).
// The shell's windows draw their own glass, AppWindow.qml's glass fill as
// their colour, and the surfaces in them draw the solid glass, which must
// stay opaque, so window glass's `decoration.active_opacity` and
// `inactive_opacity` must not reach them:
// an opacity rule value followed by `override` sets the window's alpha
// instead of multiplying the option, its two values the active and the
// inactive window's (Hyprland 0.56.2 WindowRule.cpp parseOpacityRule; the
// wiki's window-rules page, `opacity`). It stands at the top level, before
// the user's lines, so a user's own later opacity rule for the class wins.
function appWindowLines(glass, top, sections) {
    // Hyprland 0.57.2 snapshots initial_title before reading static rules
    // (Window.cpp, WindowMetadata.cpp). RegexMatchEngine.cpp negates the
    // full match for negative:. Quote the resulting pattern for Lua last.
    var titles = sections.filter(function (section) { return section.tiledTitle !== undefined; })
        .map(function (section) { return windowTitlePattern(section.tiledTitle); });
    var match = "match = { class = " + classLiteral(APP_WINDOW.appId);
    var placement = match;
    if (titles.length > 0) {
        var pattern = "negative:^(" + titles.join("|") + ")$";
        placement += ', initial_title = "' + pattern.replace(/["\\]/g, "\\$&") + '"';
    }
    var lines = [
        "-- Application windows: floating windows keep their requested size and sit centred across the output at the theme's top share.",
        "hl.window_rule({ name = \"" + APP_WINDOW.rule + "\", " + placement + " }, float = true, move = { \"rint((monitor_w-window_w)/2)\", \"rint(monitor_h*" + windowTopShare(top) + ")\" } })"
    ];
    if (glass)
        lines.push(
            "-- Window glass: the shell's windows draw their own glass, at Hyprland's full opacity.",
            "hl.window_rule({ name = \"" + APP_WINDOW.glassRule + "\", " + match + " }, opacity = \"1 override 1 override\" })"
        );
    return lines;
}


// One conflict judge for default-map binds, overlay capture and shortcut
// key reads. Each declared shortcut has its first bound normalized key or
// null.
function resolveBinds(sections, identities, phase, foreign) {
    if (phase === undefined) phase = "admitted";
    if (phase !== "core" && phase !== "admitted")
        throw new Error("HyprlandLayer: unknown bind phase " + JSON.stringify(phase));
    var held = Object.create(null);
    var keys = Object.create(null);
    var conflicts = [];
    var rows = sections.slice().sort(function (a, b) { return a.id < b.id ? -1 : a.id > b.id ? 1 : 0; }).map(function (section) {
        keys[section.id] = Object.create(null);
        var bindRows = section.binds.map(function (bind) {
            var global = section.id + ":" + bind.shortcut;
            if (keys[section.id][bind.shortcut] === undefined)
                keys[section.id][bind.shortcut] = null;
            if (bind.key === null) return { kind: "unbound", bind: bind, global: global };
            if (bind.error !== undefined) return { kind: "refused", bind: bind, global: global, error: bind.error };
            // Core publication retains each section's non-shortcut work
            // without claiming a key before the global facts settle.
            if (phase === "core") return { kind: "withheld", bind: bind, global: global };
            if (held[bind.key] !== undefined) {
                conflicts.push({ id: section.id, shortcut: bind.shortcut, key: bind.key, heldBy: held[bind.key] });
                return { kind: "skipped", bind: bind, global: global, heldBy: held[bind.key] };
            }
            held[bind.key] = section.id;
            // Presence, not equality to a manifest value, records a Settings
            // choice. Keep plugin ownership even when the user's bind takes
            // that owner's default, so later plugins do not acquire its key.
            if ((section.chosenKeys || []).indexOf(bind.shortcut) === -1
                    && (foreign || []).some(function (key) { return sameKey(bind.key, key, identities); }))
                return { kind: "taken", bind: bind, global: global };
            if (keys[section.id][bind.shortcut] === null)
                keys[section.id][bind.shortcut] = bind.key;
            return { kind: "bound", bind: bind, global: global };
        });
        return { section: section, binds: bindRows };
    });
    // Keep the main string-ownership decision before merging alternatives:
    // two different actions still claim exactly the strings they claimed.
    // Global map facts cannot establish a device's private keymap. Only
    // alternatives of one action merge, and its physical key always stays.
    rows.forEach(function (row) {
        row.binds.forEach(function (entry) {
            if (entry.kind !== "bound" || identities === undefined || identities === null
                    || isPhysicalKey(entry.bind.key)) return;
            var identity = identities[entry.bind.key];
            if (identity === undefined) return;
            var physical = row.binds.find(function (other) {
                return other.kind === "bound" && other.global === entry.global
                    && isPhysicalKey(other.bind.key)
                    && sameKey(other.bind.key, entry.bind.key, identities);
            });
            if (physical !== undefined) entry.kind = "merged";
        });
        row.binds.forEach(function (entry) { keys[row.section.id][entry.bind.shortcut] = null; });
        row.binds.forEach(function (entry) {
            if (entry.kind === "bound" && keys[row.section.id][entry.bind.shortcut] === null)
                keys[row.section.id][entry.bind.shortcut] = entry.bind.key;
        });
    });
    return { phase: phase, sections: rows, keys: keys, conflicts: conflicts,
        identities: phase === "core" || identities === undefined ? null : identities };
}

function isPhysicalKey(key) {
    return /(?:^|\+)code:/.test(key);
}

// The keys whose resolved identities decide a merge in resolveBinds: every
// usable key of a shortcut that has both a physical and a symbolic
// alternative, sorted and unique. Only these facts gate admission, so a
// change to any other key publishes without waiting for the reader.
function mergeKeys(sections) {
    var keys = [];
    sections.forEach(function (section) {
        var byShortcut = Object.create(null);
        section.binds.forEach(function (bind) {
            if (bind.key === null || bind.error !== undefined) return;
            if (byShortcut[bind.shortcut] === undefined) byShortcut[bind.shortcut] = [];
            byShortcut[bind.shortcut].push(bind.key);
        });
        Object.keys(byShortcut).forEach(function (shortcut) {
            var group = byShortcut[shortcut];
            if (!group.some(isPhysicalKey) || group.every(isPhysicalKey)) return;
            group.forEach(function (key) { if (keys.indexOf(key) === -1) keys.push(key); });
        });
    });
    return keys.sort();
}

// All semantic comparisons consume the existing resolver's global facts.
// With no admitted facts only the original normalized string can match.
function sameKey(first, second, identities) {
    return first === second || identities !== undefined && identities !== null
        && identities[first] !== undefined && identities[first] === identities[second];
}

// One complete request for the existing keymap reader, shared by every
// action rather than one subprocess per key.
function requestedBindKeys(sections, foreign, userRows) {
    var keys = [];
    sections.forEach(function (section) {
        section.binds.forEach(function (bind) {
            if (bind.key !== null && bind.error === undefined && keys.indexOf(bind.key) === -1)
                keys.push(bind.key);
        });
    });
    (foreign || []).concat((userRows || []).map(function (row) { return row.key; })).forEach(function (key) {
        if (keys.indexOf(key) === -1) keys.push(key);
    });
    return keys;
}

// Unsupported maps retain the existing string decision. A failed read,
// timeout or malformed reply cannot establish that policy or publish keys.
// Identities come from the translation map Hyprland binds through alone, so
// a native map the active layout refuses (`keysRefused`) changes no merge.
function bindIdentities(keys, answer) {
    if (!answer.ok) {
        // HyprlandState answers a read whose keyboard layout changed under it
        // with this, after publishing the new devices: the read was
        // superseded, and says nothing about the keys.
        if (answer.error === "refused: keymap=layout-changed") return { kind: "superseded" };
        if (/^refused: keymap=(custom-file|native-rules|native-model|rules|model|keysym-unresolved|keysym-ambiguous|keycode-unresolved)$/.test(answer.error))
            return { kind: "unresolved", identities: null, error: answer.error };
        return { kind: "failed", error: answer.error };
    }
    var identities = Object.create(null);
    keys.forEach(function (key, index) {
        var row = answer.translation[index];
        identities[key] = row.modifiers.join("+") + "+code:" + row.keycode;
    });
    return { kind: "resolved", identities: identities };
}

// A dot is outside the public registration-name grammar, so the companion
// cannot collide with a shortcut a plugin registers.
function releaseShortcutName(name) {
    return name + ".release";
}

// The hold companion's global of a bound ENTRY, or null for a bind
// without `hold`.
function releaseGlobal(entry) {
    return entry.bind.hold === true ? releaseShortcutName(entry.global) : null;
}

function tapTrackerWanted(plan) {
    return plan.sections.some(function (row) {
        return row.binds.some(function (entry) { return entry.kind === "bound" && entry.bind.tap === true; });
    });
}

// Hyprland v0.56.2 has no tap bind, and its release bind fires after every
// chord and long hold, so one key tracker arms on a press while no other
// key is down, disarms on any other press, and sends the shortcut on a
// release inside `input:repeat_delay`. The shortcut's own bind is only a
// non-consuming gate, so the lock, inhibitors and submaps still decide
// whether the key reaches it.
function tapTrackerLines() {
    return [
        "-- Tap shortcuts: a lone key press and release inside Hyprland's repeat delay sends the shortcut.",
        "do",
        "    hl.__vgs_tap = { held = {}, armed = nil, gate = nil }",
        "    hl.on(\"input.keyboard.key\", function(code, ms, state)",
        "        local tap = hl.__vgs_tap",
        "        if state == 1 then",
        "            for held in pairs(tap.held) do if not hl.is_key_down(held) then tap.held[held] = nil end end",
        "            if next(tap.held) == nil then tap.armed, tap.gate = { code = code, ms = ms }, nil else tap.armed = nil end",
        "            tap.held[code] = true",
        "        elseif state == 0 then",
        "            tap.held[code] = nil",
        "            local armed, gate = tap.armed, tap.gate",
        "            tap.armed, tap.gate = nil, nil",
        "            if armed ~= nil and armed.code == code and gate ~= nil and ms - armed.ms < hl.get_config(\"input.repeat_delay\") then",
        "                hl.dispatch(hl.dsp.global(gate))",
        "            end",
        "        end",
        "    end)",
        "end"
    ];
}

function shortcutBindLines(entry) {
    var global = entry.global;
    var lines = entry.bind.tap === true
        ? ["hl.bind(\"" + bindKeys(entry.bind.key) + "\", function() hl.__vgs_tap.gate = \"" + global + "\" end, { description = \"" + global + "\", non_consuming = true, transparent = true, ignore_mods = true })"]
        : ["hl.bind(\"" + bindKeys(entry.bind.key) + "\", hl.dsp.global(\"" + global + "\"), { description = \"" + global + "\" })"];
    var release = releaseGlobal(entry);
    if (release !== null) {
        lines.push("hl.bind(\"" + bindKeys(entry.bind.key) + "\", hl.dsp.global(\"" + release + "\"), { description = \"" + release + "\", release = true, non_consuming = true, transparent = true, ignore_mods = true })");
    }
    return lines;
}

function overlayCapturePluginBindLines(plan) {
    var lines = [];
    plan.sections.forEach(function (row) {
        row.binds.forEach(function (entry) {
            if (entry.kind === "bound")
                lines = lines.concat(shortcutBindLines(entry).map(function (line) { return "    " + line; }));
        });
    });
    return lines;
}

// A learned focus bind repeats while held (HL.BindOptions.repeating,
// Hyprland 0.56.2 stubs), so holding it steps an overlay as a held arrow
// key does; theme-browser compares the two holds.
function overlayCaptureLines(plan) {
    var submap = OVERLAY_CAPTURE.submap;
    var namespaces = OVERLAY_CAPTURE.namespaces.map(function (name) { return "[\"" + name + "\"] = true"; }).join(", ");
    var globals = {};
    overlayCaptureDirections().forEach(function (direction) { globals[direction] = overlayCaptureGlobal(direction); });
    return [
        "-- Overlay keyboard capture: full-screen vgs overlays own keys through a submap.",
        "do",
        "    local capture = hl.__vgs_overlay_capture or { directions = setmetatable({}, { __mode = \"k\" }) }",
        "    hl.__vgs_overlay_capture = capture",
        "    capture.submap = \"" + submap + "\"",
        "    capture.namespaces = { " + namespaces + " }",
        "    capture.selection = { submap = \"" + SELECTION_CANCEL.submap + "\", namespaces = { [\"" + SELECTION_CANCEL.namespace + "\"] = true } }",
        "    capture.globals = { left = \"" + globals.left + "\", right = \"" + globals.right + "\", up = \"" + globals.up + "\", down = \"" + globals.down + "\", l = \"" + globals.left + "\", r = \"" + globals.right + "\", u = \"" + globals.up + "\", d = \"" + globals.down + "\" }",
        "    hl.define_submap(capture.submap, function()"
    ].concat(overlayCapturePluginBindLines(plan), [
        "    end)",
        "    hl.define_submap(capture.selection.submap, function()"
    ], overlayCapturePluginBindLines(plan), SELECTION_CANCEL.buttons.map(function (button) {
        return "        hl.bind(\"" + button + "\", hl.dsp.send_key_state({ mods = \"\", key = \"" + SELECTION_CANCEL.key + "\", state = \"down\" }), { description = \"" + SELECTION_CANCEL.description + "\", ignore_mods = true })";
    }), [
        "    end)",
        "    local function vgs_overlay_capture_open(namespaces, closing)",
        "        for _, layer in ipairs(hl.get_layers()) do",
        "            if layer ~= closing and namespaces[layer.namespace] and layer.mapped then return true end",
        "        end",
        "        return false",
        "    end",
        "    local function vgs_overlay_capture_update(closing)",
        "        local current = hl.get_current_submap()",
        "        if vgs_overlay_capture_open(capture.selection.namespaces, closing) then",
        "            hl.dispatch(hl.dsp.submap(capture.selection.submap))",
        "        elseif vgs_overlay_capture_open(capture.namespaces, closing) then",
        "            hl.dispatch(hl.dsp.submap(capture.submap))",
        "        elseif current == capture.submap or current == capture.selection.submap then",
        "            hl.dispatch(hl.dsp.submap(\"reset\"))",
        "        end",
        "    end",
        "    if not capture.wrapped then",
        "        capture.wrapped = true",
        "        capture.focus = hl.dsp.focus",
        "        capture.bind = hl.bind",
        "        hl.dsp.focus = function(opts)",
        "            local dispatcher = capture.focus(opts)",
        "            pcall(function()",
        "                if type(opts) == \"table\" and type(opts.direction) == \"string\" and capture.globals[opts.direction] ~= nil then",
        "                    capture.directions[dispatcher] = opts.direction",
        "                end",
        "            end)",
        "            return dispatcher",
        "        end",
        "        hl.bind = function(keys, dispatcher, opts)",
        "            local bind = capture.bind(keys, dispatcher, opts)",
        "            pcall(function()",
        "                local direction = capture.directions[dispatcher]",
        "                local in_default = bind ~= nil and (bind.submap == nil or bind.submap == \"\" or bind.submap == \"default\")",
        "                if direction ~= nil and in_default then",
        "                    hl.define_submap(capture.submap, function()",
        "                        capture.bind(keys, hl.dsp.global(capture.globals[direction]), { description = capture.globals[direction], repeating = true })",
        "                    end)",
        "                end",
        "            end)",
        "            return bind",
        "        end",
        "    end",
        "    if not capture.events then",
        "        capture.events = true",
        "        hl.on(\"layer.opened\", function() vgs_overlay_capture_update() end)",
        "        hl.on(\"layer.closed\", function(layer)",
        "            vgs_overlay_capture_update(layer)",
        "        end)",
        "        hl.on(\"config.reloaded\", vgs_overlay_capture_update)",
        "    end",
        "    vgs_overlay_capture_update()",
        "end"
    ]);
}

// The session lock: a new lock client may take over a lock whose client
// died, so a shell started after a crash while locked locks the session
// again. Hyprland keeps the session
// locked either way; without it only a TTY clears the dead lock.
function sessionLockLines() {
    return [
        "-- Session lock: a restarted shell takes over a lock whose client died.",
        "hl.config({ misc = { allow_session_lock_restore = true } })",
        "-- Hyprland wakes the panels while the shell is down.",
        "hl.config({ misc = { key_press_enables_dpms = true, mouse_move_enables_dpms = true } })"
    ];
}

// USER_BINDS: `hyprctl binds -j` names no bind's source file, so the layer
// records it. The layer loads first, so it wraps `hl.bind` before any line
// of the user's runs, and the overlay capture wraps it after, so this
// wrapper is the one that calls Hyprland's own `hl.bind`. It finds the
// nearest caller outside the layer's own functions: Hyprland keeps
// `debug.getinfo` (CConfigManager::reinitLuaState removes only `sethook`
// and `gethook`, v0.56.2). When that caller is a file other than this one,
// the wrapper calls Hyprland's `hl.bind` from a chunk loaded under that
// file's name, its call on that line: Hyprland names a bind's error at its
// direct caller (Internal::configError, getSourceInfo stack level 1), and
// Lua 5.5 keeps the calling frame for a tail call to a C function, so a
// call from the wrapper would name this file. It records the file and line
// of each such default-submap bind, which names its mask, key and keycode.
// `caller` stays on the table, so the permission recorder
// (permissionRecorderLines) finds a user call site the same way.
// A call site with no file, such as a chunk `load` built, is not recorded.
// `report` reads each recorded line's text from its file as it stands.
// For layer glass, the pinned Lua manager runs the selected path via
// luaL_loadfile and guardedPCall. Check the outermost chunk to distinguish
// that path from a sourced file which merely happens to load the layer.
// A callback, coroutine or tail call can hide the actual root. The report
// returns comparisons alone, with unknown roots left false. Stock lookup
// keeps the literal filename even when the hypr directory is a link. Keep
// the bytes local to the report closure to detect a changed target.
// https://github.com/hyprwm/Hyprland/blob/v0.57.2/src/config/lua/ConfigManager.cpp
// https://github.com/hyprwm/hyprutils/blob/v0.14.3/src/path/Path.cpp
// https://www.lua.org/manual/5.5/manual.html#lua_Debug
function userBindLines(configFile) {
    var u = USER_BINDS;
    // Without control characters, JSON quotes strings with Lua's escapes.
    var mainConfig = typeof configFile === "string" && configFile.charAt(0) === "/" && !/[\x00-\x1f\x7f]/.test(configFile)
        ? JSON.stringify("@" + configFile) : null;
    var source = mainConfig === null ? [] : [
        "    local activeDefaultConfig = false",
        "    local mainSource",
        "    local _, mainThread = coroutine.running()",
        "    local level = 1",
        "    while mainThread and level <= 64 do",
        "        local info = debug.getinfo(level, \"St\")",
        "        if info == nil then",
        "            activeDefaultConfig = mainSource == " + mainConfig,
        "            break",
        "        end",
        "        if info.istailcall then break end",
        "        if info.what ~= \"C\" then mainSource = info.what == \"main\" and info.source or nil end",
        "        level = level + 1",
        "    end",
        "    local function mainBytes()",
        "        local opened, file = pcall(io.open, " + JSON.stringify(configFile) + ", \"rb\")",
        "        if not opened or file == nil then return nil end",
        "        local ok, bytes = pcall(file.read, file, \"a\")",
        "        if file:close() and ok then return bytes end",
        "    end",
        "    local loaded = activeDefaultConfig and mainBytes() or nil"
    ];
    var sourceReply = mainConfig === null ? "" : ' .. "\\n' + u.sourceKey + '=" .. tostring(activeDefaultConfig)'
        + ' .. "\\n' + u.matchKey + '=" .. tostring(loaded ~= nil and loaded == mainBytes())';
    return [
        "-- User binds: where the user's configuration binds each key, which the shell names beside a key it also binds.",
        "do",
        "    local binds = hl." + u.table + " or {}",
        "    hl." + u.table + " = binds",
        "    binds.layer = debug.getinfo(1, \"S\").source",
        "    binds.rows = {}",
        "    binds.sites = {}"
    ].concat(source, [
        "    local function json(value)",
        "        return \"\\\"\" .. string.gsub(value, \"[%c\\\"\\\\]\", function(c) return string.format(\"\\\\u%04x\", string.byte(c)) end) .. \"\\\"\"",
        "    end",
        "    if not binds.wrapped then",
        "        binds.wrapped = true",
        "        binds.bind = hl.bind",
        "        local function caller()",
        "            local level = 1",
        "            while true do",
        "                local info = debug.getinfo(level, \"Sl\")",
        "                if info == nil then return nil end",
        "                if info.what ~= \"C\" and not (info.source == binds.layer and info.what ~= \"main\") then",
        "                    if info.source == binds.layer or string.sub(info.source, 1, 1) ~= \"@\" or info.currentline < 1 then return nil end",
        "                    local site = info.source .. \":\" .. info.currentline",
        "                    if binds.sites[site] == nil then",
        "                        binds.sites[site] = assert(load(string.rep(\"\\n\", info.currentline - 1) .. \"local bind = ... return (bind(select(2, ...)))\", info.source, \"t\"))",
        "                    end",
        "                    return binds.sites[site], info",
        "                end",
        "                level = level + 1",
        "            end",
        "        end",
        "        binds.caller = caller",
        "        hl.bind = function(...)",
        "            local found, call, info = pcall(caller)",
        "            if not found or call == nil then return binds.bind(...) end",
        "            local bind = call(binds.bind, ...)",
        "            pcall(function()",
        "                if bind == nil or (bind.submap ~= \"\" and bind.submap ~= \"default\") then return end",
        "                binds.rows[#binds.rows + 1] = { file = string.sub(info.source, 2), line = info.currentline, modmask = bind.modmask, key = bind.key, keycode = bind.keycode }",
        "            end)",
        "            return bind",
        "        end",
        "    end",
        "    function binds." + u.verb + "()",
        "        local files, out = {}, {}",
        "        for _, row in ipairs(binds.rows) do",
        "            if files[row.file] == nil then",
        "                local lines = {}",
        "                local handle = io.open(row.file, \"rb\")",
        "                if handle ~= nil then",
        "                    for text in handle:lines() do lines[#lines + 1] = text end",
        "                    handle:close()",
        "                end",
        "                files[row.file] = lines",
        "            end",
        "            out[#out + 1] = \"{\\\"file\\\":\" .. json(row.file) .. \",\\\"line\\\":\" .. row.line .. \",\\\"text\\\":\" .. json(files[row.file][row.line] or \"\") .. \",\\\"modmask\\\":\" .. row.modmask .. \",\\\"key\\\":\" .. json(row.key) .. \",\\\"keycode\\\":\" .. row.keycode .. \"}\"",
        "        end",
        "        return \"" + u.key + "=[\" .. table.concat(out, \",\") .. \"]\"" + sourceReply,
        "    end",
        "end"
    ]);
}

// The key capture pass-through's submap, KEY_PASSTHROUGH. Its functions
// on `hl.<table>` are what Dispatch.js asks for: `enter` records a focused
// shell window, `enterAnyWindow` records none, and `leave` resets only this
// submap. One repeating timer, armed while the submap is current and
// disarmed as it fires, is the timeout; the window close hook covers a shell
// that dies with its window mapped.
function keyPassthroughLines() {
    var p = KEY_PASSTHROUGH;
    return [
        "-- Key capture pass-through: a capture takes every key but " + p.cancel + ".",
        "do",
        "    local passthrough = { submap = \"" + p.submap + "\", class = \"" + APP_WINDOW.appId + "\" }",
        "    hl." + p.table + " = passthrough",
        "    hl.define_submap(passthrough.submap, function()",
        "        hl.bind(\"" + p.cancel + "\", hl.dsp.submap(\"reset\"), { description = \"" + p.description + "\" })",
        "    end)",
        "    function passthrough." + p.verbs.leave + "()",
        "        if hl.get_current_submap() == passthrough.submap then hl.dispatch(hl.dsp.submap(\"reset\")) end",
        "    end",
        "    function passthrough." + p.verbs.enter + "()",
        "        local window = hl.get_active_window()",
        "        if window == nil or window.class ~= passthrough.class then error(\"" + p.submap + ": the focused window is not a vgs window\") end",
        "        passthrough.window = window.address",
        "        hl.dispatch(hl.dsp.submap(passthrough.submap))",
        "    end",
        "    function passthrough." + p.verbs.enterAnyWindow + "()",
        "        passthrough.window = nil",
        "        hl.dispatch(hl.dsp.submap(passthrough.submap))",
        "    end",
        "    passthrough.timer = hl.timer(function()",
        "        passthrough.timer:set_enabled(false)",
        "        passthrough." + p.verbs.leave + "()",
        "    end, { timeout = " + p.timeoutMs + ", type = \"repeat\" })",
        "    passthrough.timer:set_enabled(false)",
        "    hl.on(\"keybinds.submap\", function(name)",
        "        passthrough.timer:set_enabled(name == passthrough.submap)",
        "        if name ~= passthrough.submap then passthrough.window = nil end",
        "    end)",
        "    hl.on(\"window.close\", function(window)",
        "        if window ~= nil and window.address == passthrough.window then passthrough." + p.verbs.leave + "() end",
        "    end)",
        "    passthrough." + p.verbs.leave + "()",
        "end"
    ];
}

// The motion a pad moves with under THEME: the speed and the bezier points
// of the `workspaces` leaf of the theme's motion preset, the speed scaled
// by its motion scale, or null while the theme moves nothing.
function padMotion(theme) {
    var preset = theme.hyprland.motion.preset;
    if (theme.motionScale === 0 || preset === "none") return null;
    var row = MOTION[preset];
    if (row === undefined)
        throw new Error("HyprlandLayer: motion preset " + JSON.stringify(preset) + " is not known");
    var leaf = row.animations.filter(function (animation) { return animation.leaf === "workspaces"; })[0];
    return { speed: Math.max(0.01, leaf.speed * theme.motionScale), points: row.curves[leaf.bezier] };
}

// The pads of SECTION, a section whose `pads` is a list, under MOTION
// (padMotion): a table of each pad's judged values, one window rule per
// pad that maps its class's windows hidden, tiled and unfocused into the
// pad's special workspace, and the functions on `hl.<PADS.table>`.
// `toggle(name, screen)` answers the callback Dispatch.padRequest invokes
// through REPL: it hides a shown pad and gives the focus back to the window
// that had it; it returns `vgs-pad=no-window` for the caller to start the
// app when its workspace holds no window; otherwise it moves
// the workspace to SCREEN's monitor, or the focused one for "", writes
// that workspace's gaps from the pad's shares of the monitor's work area,
// sets the special workspace leaves to the pad's motion, shows it there
// and focuses its window, all inside one Lua call. A `window.active` hook
// hides a shown pad once the focus moves to a window outside it, and a
// layout change, or the layer running again, fits each shown pad to its
// monitor again. The pad is tiled because a floating `size` or `move` rule
// applies once at map, while a tiled area is reapplied on every change
// (docs/architecture/hyprland.md § Configuration layer).
function padLines(section, motion) {
    // Hyprland v0.57.0 LuaMonitor.cpp:64-85 takes a workspace object or
    // nil to clear; strings are bare names (workspace/WorkspaceUtils.hpp:8-9).
    // Its setter keeps focus on the old monitor; ConfigActions.cpp:549-551
    // makes window focus reopen a special workspace there unless its monitor is focused first.
    var p = PADS;
    var lines = [
        "-- " + section.id + " " + commentText(section.version) + ": pads from its manifest",
        "do",
        "    local pads = { list = {}, before = {}, prefix = \"" + p.workspace + "\", motion = " + (motion === null ? "nil" : "{ speed = " + luaNumber(motion.speed) + ", bezier = \"" + p.curve + "\" }") + " }",
        "    hl." + p.table + " = pads"
    ];
    if (motion !== null)
        lines.push("    hl.curve(\"" + p.curve + "\", { type = \"bezier\", points = { { " + luaNumber(motion.points[0][0]) + ", " + luaNumber(motion.points[0][1]) + " }, { " + luaNumber(motion.points[1][0]) + ", " + luaNumber(motion.points[1][1]) + " } } })");
    section.pads.forEach(function (pad) {
        lines.push("    pads.list[\"" + pad.name + "\"] = { x = \"" + pad.x + "\", y = \"" + pad.y + "\", width = " + luaNumber(pad.width) + ", height = " + luaNumber(pad.height) + ", margin = " + luaNumber(pad.margin) + ", entry = \"" + pad.entry + "\", motion = \"" + pad.motion + "\" }");
        lines.push("    hl.window_rule({ name = \"" + section.id + ":pad-" + pad.name + "\", match = { class = " + classLiteral(pad["class"]) + " }, workspace = \"" + p.workspace + pad.name + " silent\", tile = true, no_initial_focus = true, suppress_event = \"activate activatefocus\" })");
    });
    return lines.concat([
        "    local opposite = { top = \"bottom\", bottom = \"top\", left = \"right\", right = \"left\" }",
        "    local function offset(anchor, free, margin)",
        "        if anchor == \"start\" then return math.min(margin, free) end",
        "        if anchor == \"end\" then return math.max(free - margin, 0) end",
        "        return math.floor(free / 2)",
        "    end",
        "    local function fit(name, mon)",
        "        local pad = pads.list[name]",
        "        if mon.scale == nil or mon.scale <= 0 then return end",
        "        local width, height = mon.width, mon.height",
        "        if mon.transform % 2 == 1 then width, height = height, width end",
        "        local reserved = mon.reserved",
        "        width = math.floor(width / mon.scale - reserved.left - reserved.right)",
        "        height = math.floor(height / mon.scale - reserved.top - reserved.bottom)",
        "        local w, h = math.floor(width * pad.width / 100), math.floor(height * pad.height / 100)",
        "        local margin = math.floor(math.min(width, height) * pad.margin / 100)",
        "        local left, top = offset(pad.x, width - w, margin), offset(pad.y, height - h, margin)",
        "        hl.workspace_rule({ workspace = pads.prefix .. name, gaps_in = 0, gaps_out = { top = top, right = width - w - left, bottom = height - h - top, left = left } })",
        "        hl.exec_scheduled_prop_refresh_immediately()",
        "    end",
        "    local function animate(name)",
        "        local pad = pads.list[name]",
        "        if pads.motion == nil or pad.motion == \"none\" then",
        "            hl.animation({ leaf = \"specialWorkspaceIn\", enabled = false })",
        "            hl.animation({ leaf = \"specialWorkspaceOut\", enabled = false })",
        "            return",
        "        end",
        "        local into, out = \"fade\", \"fade\"",
        "        if pad.motion == \"slide\" then into, out = \"slide \" .. pad.entry, \"slide \" .. opposite[pad.entry] end",
        "        hl.animation({ leaf = \"specialWorkspaceIn\", enabled = true, speed = pads.motion.speed, bezier = pads.motion.bezier, style = into })",
        "        hl.animation({ leaf = \"specialWorkspaceOut\", enabled = true, speed = pads.motion.speed, bezier = pads.motion.bezier, style = out })",
        "    end",
        "    local function hide(name, mon, refocus)",
        "        animate(name)",
        "        mon:set_special_workspace(nil)",
        "        local before = pads.before[name] ~= nil and hl.get_window(\"address:\" .. pads.before[name]) or nil",
        "        pads.before[name] = nil",
        "        if refocus and before ~= nil and before.workspace ~= nil and before.workspace.visible then hl.dispatch(hl.dsp.focus({ window = \"address:\" .. before.address })) end",
        "    end",
        "    local function shown(name)",
        "        local ws = hl.get_workspace(pads.prefix .. name)",
        "        if ws ~= nil and ws.visible and ws.monitor ~= nil then return ws end",
        "        return nil",
        "    end",
        "    function pads." + p.verb + "(name, screen)",
        "        return function()",
        "            if pads.list[name] == nil then error(\"vgs-pad=no-pad name=\" .. name) end",
        "            local id = pads.prefix .. name",
        "            local visible = shown(name)",
        "            if visible ~= nil then hide(name, visible.monitor, true) return \"ok\" end",
        "            local ws = hl.get_workspace(id)",
        "            if ws == nil or ws.windows == 0 then return \"vgs-pad=no-window name=\" .. name end",
        "            local mon = screen == \"\" and hl.get_active_monitor() or hl.get_monitor(screen)",
        "            if mon == nil then error(\"vgs-pad=no-screen screen=\" .. screen) end",
        "            if ws.monitor == nil or ws.monitor.name ~= mon.name then hl.dispatch(hl.dsp.workspace.move({ workspace = id, monitor = mon.name })) end",
        "            fit(name, mon)",
        "            animate(name)",
        "            local active = hl.get_active_window()",
        "            pads.before[name] = active ~= nil and active.workspace ~= nil and active.workspace.name ~= id and active.address or nil",
        "            mon:set_special_workspace(ws)",
        "            hl.dispatch(hl.dsp.focus({ monitor = mon.name }))",
        "            local windows = hl.get_workspace_windows(id)",
        "            if windows[1] ~= nil then hl.dispatch(hl.dsp.focus({ window = \"address:\" .. windows[1].address })) end",
        "            return \"ok\"",
        "        end",
        "    end",
        "    hl.on(\"window.active\", function(window)",
        "        if window == nil then return end",
        "        local current = window.workspace ~= nil and window.workspace.name or \"\"",
        "        for name in pairs(pads.list) do",
        "            local visible = shown(name)",
        "            if visible ~= nil and current ~= pads.prefix .. name then hide(name, visible.monitor, false) end",
        "        end",
        "    end)",
        "    local function refit()",
        "        for name in pairs(pads.list) do",
        "            local visible = shown(name)",
        "            if visible ~= nil then fit(name, visible.monitor) end",
        "        end",
        "    end",
        "    hl.on(\"monitor.layout_changed\", refit)",
        "    refit()",
        "end"
    ]);
}

// The pads' sweep, written after every plugin section: as the layer loads,
// each window in a pad's workspace whose pad the table does not hold, as
// after the pad's removal or its plugin's disabling, moves to the focused
// workspace, so no app stays where no key reaches it.
function padSweepLines() {
    return [
        "-- Pads: a window in a pad's workspace that no pad holds comes to the focused workspace.",
        "do",
        "    local pads = hl." + PADS.table + " ~= nil and hl." + PADS.table + ".list or {}",
        "    local active = hl.get_active_workspace()",
        "    for _, window in ipairs(hl.get_windows()) do",
        "        local name = window.workspace ~= nil and string.match(window.workspace.name, \"^" + PADS.workspace.replace(/-/g, "%-") + "(.+)$\") or nil",
        "        if name ~= nil and pads[name] == nil and active ~= nil then",
        "            hl.dispatch(hl.dsp.window.move({ workspace = tostring(active.id), window = \"address:\" .. window.address, follow = false }))",
        "        end",
        "    end",
        "end"
    ];
}

// A layer rule as data: its namespace and effects, which two plugins
// declaring the same rule share.
function ruleKey(rule) {
    return JSON.stringify([rule.namespace, rule.blur === undefined ? null : rule.blur, rule.ignoreAlpha === undefined ? null : rule.ignoreAlpha,
        rule.noAnimation === undefined ? null : rule.noAnimation]);
}

function ruleLine(id, rule) {
    var name = id + ":" + rule.namespace.slice(5, -1);
    var fields = ["name = \"" + name + "\"", "match = { namespace = \"" + rule.namespace + "\" }"];
    if (rule.blur !== undefined) fields.push("blur = " + (rule.blur ? "true" : "false"));
    if (rule.ignoreAlpha !== undefined) fields.push("ignore_alpha = " + String(rule.ignoreAlpha));
    if (rule.noAnimation !== undefined) fields.push("no_anim = " + (rule.noAnimation ? "true" : "false"));
    return "hl.layer_rule({ " + fields.join(", ") + " })";
}

// The Lua literal of VALUE for option row ROW: { ok: true, lua } or
// { ok: false, error }. VALUE fitted the setting's schema entry, whose type
// PluginLogic matched to the row's, so a value of another type breaks that
// invariant; a fractional `int` and a string outside OPTION_STRING are a
// user's values the schema admits.
function optionLiteral(row, value) {
    switch (row.type) {
    case "bool":
        if (typeof value === "boolean") return { ok: true, lua: value ? "true" : "false" };
        break;
    case "int":
        if (typeof value === "number" && Number.isInteger(value)) return { ok: true, lua: String(value) };
        if (typeof value === "number") return { ok: false, error: "want=whole-number" };
        break;
    case "float":
        if (typeof value === "number" && isFinite(value)) return { ok: true, lua: String(value) };
        break;
    case "string":
        if (typeof value === "string") return OPTION_STRING.test(value) ? { ok: true, lua: "\"" + value + "\"" } : { ok: false, error: "want=characters:" + OPTION_STRING.source };
        break;
    default:
        throw new Error("HyprlandLayer: option type " + JSON.stringify(row.type) + " has no literal");
    }
    throw new Error("HyprlandLayer: option value " + JSON.stringify(value) + " fitted its schema but is no " + row.type);
}

// The `hl.config` table text of TREE, nested objects of Lua literals keyed
// in the order each key was first set.
function optionTree(tree) {
    return Object.keys(tree).map(function (key) {
        return key + " = " + (typeof tree[key] === "string" ? tree[key] : "{ " + optionTree(tree[key]) + " }");
    }).join(", ");
}

// Whether a section sets an option the layer writes per touchpad, so the
// shell reads Hyprland's devices for it.
function wantsTouchpads(sections) {
    return sections.some(function (section) {
        return section.options.some(function (option) { return OPTIONS[option.path].device === "touchpad"; });
    });
}

// The descriptions of the binds the layer writes in the default submap:
// each bound shortcut's global and its hold companion's.
function boundDescriptions(plan) {
    var out = [];
    plan.sections.forEach(function (row) {
        row.binds.forEach(function (entry) {
            if (entry.kind !== "bound") return;
            out.push(entry.global);
            var release = releaseGlobal(entry);
            if (release !== null) out.push(release);
        });
    });
    return out;
}

// Resolution makes fresh maps per read, so plugin mutations stay local.
// An undeclared name is absent; no enabled section means an empty map.
function shortcutKeys(sections, id, bindPlan) {
    var resolved = bindPlan === undefined ? resolveBinds(sections) : bindPlan;
    return Object.assign(Object.create(null), resolved === null ? {} : resolved.keys[id] || {});
}

// One plugin section's options, as PluginLogic.hyprlandSection lists the
// ones its plugins row sets, appended to OUT: `applied`, one `hl.config({
// input = ... })` line holding every option written, in the manifest's
// order, for appliedLines, and `placed`, one `hl.device` line per touchpad
// for the device row, then a comment for each option not written, which
// stay with the plugin's section. HELD maps each path written so far to its
// plugin, so a path two plugins set stays with the first by id. TOUCHPADS
// is the touchpad names Hyprland lists, or null while they are unread.
function optionLines(section, held, touchpads, touchpadFailure, out) {
    var tree = {};
    var devices = [];
    var notes = [];
    section.options.forEach(function (option) {
        var name = section.id + ":" + option.setting;
        var refuse = function (error) {
            out.refusals.push({ id: section.id, setting: option.setting, path: option.path, error: error });
            notes.push("-- skipped " + commentText(option.path) + " for " + commentText(name) + ": " + commentText(error));
        };
        switch (option.kind) {
        case "unfit":
            refuse(option.error);
            return;
        case "set":
            break;
        default:
            throw new Error("HyprlandLayer: option kind " + JSON.stringify(option.kind) + " is not one of set, unfit");
        }
        if (!Object.prototype.hasOwnProperty.call(OPTIONS, option.path))
            throw new Error("HyprlandLayer: option path " + JSON.stringify(option.path) + " is not one of OPTIONS");
        if (held[option.path] !== undefined) {
            out.conflicts.push({ id: section.id, setting: option.setting, path: option.path, heldBy: held[option.path] });
            notes.push("-- skipped " + commentText(option.path) + " for " + commentText(name) + ": already set by " + commentText(held[option.path]));
            return;
        }
        var row = OPTIONS[option.path];
        if (typeof option.lua !== "string")
            throw new Error("HyprlandLayer: option " + JSON.stringify(option.path) + " was not judged to a Lua literal");
        var recordWritten = function () {
            held[option.path] = section.id;
            out.written.push({ id: section.id, setting: option.setting, path: option.path, value: option.value });
        };
        if (row.device === "touchpad") {
            if (touchpads === null || touchpads === undefined) {
                if (touchpadFailure !== "") refuse("touchpads unread: " + touchpadFailure);
                devices.push("-- " + commentText(option.path) + " for " + commentText(name) + ": Hyprland's touchpads are not read yet");
                return;
            }
            if (touchpads.length === 0) {
                refuse("Hyprland lists no touchpad");
                devices.push("-- " + commentText(option.path) + " for " + commentText(name) + ": Hyprland lists no touchpad");
                return;
            }
            var wrote = false;
            touchpads.forEach(function (touchpad) {
                if (DEVICE_NAME.test(touchpad)) {
                    devices.push("hl.device({ name = \"" + touchpad + "\", enabled = " + option.lua + " })");
                    wrote = true;
                } else {
                    out.refusals.push({ id: section.id, setting: option.setting, path: option.path, error: "touchpad name refused" });
                    devices.push("-- skipped touchpad " + commentText(touchpad) + " for " + commentText(name) + ": its name holds a quote, a backslash or a control character");
                }
            });
            if (wrote) {
                recordWritten();
            }
            return;
        }
        recordWritten();
        var parts = option.path.split(".");
        var node = tree;
        for (var i = 0; i < parts.length - 1; i++) {
            if (node[parts[i]] === undefined) node[parts[i]] = {};
            node = node[parts[i]];
        }
        node[parts[parts.length - 1]] = option.lua;
    });
    return { applied: Object.keys(tree).length > 0 ? ["hl.config({ " + optionTree(tree) + " })"] : [], placed: devices.concat(notes) };
}

function monitorOwner(sections, ownerId) {
    var owners = sections.filter(function (section) { return section.monitors !== null && section.monitors !== undefined; })
        .sort(function (a, b) { return a.id < b.id ? -1 : a.id > b.id ? 1 : 0; });
    var owner = owners.filter(function (section) { return section.id === ownerId; })[0] || null;
    return { owner: owner, conflicts: owner === null ? [] : owners.filter(function (section) { return section.id !== owner.id; }).map(function (section) { return { id: section.id, heldBy: owner.id }; }) };
}

function monitorLines(section, out) {
    var rendered = MonitorLogic.rulesLines(section.monitors.value || {});
    if (!rendered.ok) {
        out.refusals.push({ id: section.id, setting: section.monitors.setting, error: rendered.error });
        return ["-- monitor rules of " + section.id + " skipped: " + commentText(rendered.error)];
    }
    if (rendered.lines.length === 0) return [];
    return ["-- " + section.id + " " + commentText(section.version) + ": monitor rules from its settings"].concat(rendered.lines);
}

// The section that applies VALUES, Lua lines, once the whole configuration
// has loaded: Hyprland runs a `config.reloaded` callback at the end of every
// load, the first included, so a value set there holds over the user's own
// line for it, and the user's other keys of the same table keep theirs. A
// reload resets every option and `hl.device` setting, so a value set
// anywhere else lasts only until the next reload.
// PATHS are the options among VALUES that `getoption` reads. As the layer
// loads, the first line of hyprland.lua, it reads each one's value; the
// callback reads each again before VALUES and after, and keeps the middle
// reading as the user's where it is neither the first nor the last
// (USER_VALUES). An option the user's configuration leaves alone, or sets
// to the value the layer sets or to Hyprland's own default, has no user
// value: `hl.get_config` answers a value and not whether a line set it.
function appliedLines(values, paths) {
    var u = USER_VALUES;
    return [
        "-- Applied once the whole configuration has loaded: each value holds over the user's own line for it.",
        "do",
        "    local options = { start = {}, user = {} }",
        "    hl." + u.table + " = options",
        "    for _, path in ipairs({ " + paths.map(function (path) { return "\"" + path + "\""; }).join(", ") + " }) do options.start[path] = hl.get_config(path) end",
        "    local function json(value)",
        "        if type(value) ~= \"string\" then return tostring(value) end",
        "        return \"\\\"\" .. string.gsub(value, \"[%c\\\"\\\\]\", function(c) return string.format(\"\\\\u%04x\", string.byte(c)) end) .. \"\\\"\"",
        "    end",
        "    function options." + u.verb + "()",
        "        local rows = {}",
        "        for path, value in pairs(options.user) do rows[#rows + 1] = \"{\\\"path\\\":\\\"\" .. path .. \"\\\",\\\"value\\\":\" .. json(value) .. \"}\" end",
        "        table.sort(rows)",
        "        return \"" + u.key + "=[\" .. table.concat(rows, \",\") .. \"]\"",
        "    end",
        "    hl.on(\"config.reloaded\", function()",
        "        local theirs = {}",
        "        for path in pairs(options.start) do theirs[path] = hl.get_config(path) end"
    ].concat(values.map(function (line) { return "        " + line; }), [
        "        for path, start in pairs(options.start) do",
        "            if theirs[path] ~= start and theirs[path] ~= hl.get_config(path) then options.user[path] = theirs[path] end",
        "        end",
        "    end)",
        "end"
    ]);
}

// hyprpm v0.57.1 DataState::getDataStatePath and addNewPluginRepo install
// this repository's binary here, using getpwuid's name (the core reads
// id -un, not an inherited USER value). On Hyprland 0.57.1/0.57.2 no pin
// matches, so hyprpm builds hyprglass main; 317ed8c1 is proved on VGS-2534.
// Its README documents that hl.plugin.load declares a config-owned
// lifetime, reconciled at the end
// of parsing. Its first load recursively parses again before returning to
// drawing. Keep the declaration when the module appears. The parse call
// seeds hg.layer's queue before the plugin commits; the later Lua callback
// reseeds for the outer reload's repeated commit. Lookup stays inside the
// function so an unload leaves no captured native function table.
// layers.manage_blur (default true) replaces Hyprland's blur and voids the
// layer rule's ignore_alpha. Carry SURFACE_BLUR's cutoff in mask_threshold
// on the shared passive layer, so glass lies only where Hyprland blurred
// before, not behind other passive content under the cutoff. The material
// layers (MATERIAL_NAMESPACES) hold glass cards alone, so its cutoff lies
// under Clear's faint body. Once a namespace is listed, only listed layers
// get glass (README "Layer surfaces"); with the Glass page's main switch off
// the one listed namespace is one no surface uses, so no layer gets glass
// while the plugin, its layers feature and its state stay as they are.
// The built-in glass preset supplies edge bend and colour fringe:
// BuiltInPresets.hpp makeGlass sets refraction 8, chromatic aberration 0.5
// and clear tint. Clear inherits it with the approved tone and a shallower
// bend (CLEAR_PRESET).
// https://github.com/hyprwm/Hyprland/blob/v0.57.1/hyprpm/src/core/DataState.cpp
// https://github.com/hyprnux/hyprglass/blob/317ed8c1b06be00990ccdca02bf9ade936f47f13/README.md#configuration
// https://github.com/hyprnux/hyprglass/blob/317ed8c1b06be00990ccdca02bf9ade936f47f13/README.md#layer-surfaces
// https://github.com/hyprnux/hyprglass/blob/317ed8c1b06be00990ccdca02bf9ade936f47f13/src/PluginConfig.cpp
// https://github.com/hyprnux/hyprglass/blob/317ed8c1b06be00990ccdca02bf9ade936f47f13/src/BuiltInPresets.hpp
// https://github.com/hyprwm/Hyprland/blob/v0.57.1/src/config/lua/ConfigManager.cpp
// https://github.com/hyprwm/Hyprland/blob/v0.57.1/src/plugins/PluginSystem.cpp
// The layer namespaces of the surfaces of a plugin whose manifest sets
// `glassMaterial`, which hold only glass cards: the host's own namespace
// with "-glass" (LayerHost.qml, SummonLayer.qml), whose window marks itself
// `glassMaterial`. Their cutoff lies between the transparent rest of the
// layer and Clear's 20/255 body (Glass.js CLEAR), as the approved third
// Clear candidate's 0.04 does (VGS-2594 comment 015d8e66).
var MATERIAL_NAMESPACES = ["vgs:layer-glass", "vgs:overlay-glass", "vgs:panel-glass"];
var MATERIAL_CUTOFF = 0.04;
// The namespace listed while the Glass page's main switch is off.
var GLASS_OFF_NAMESPACE = "vgs:glass-off";
// Clear's tone (VGS-2594 comment 015d8e66): the glass preset with neutral
// brightness and contrast, 20% less colour, the compositor's adaptive
// dimming of bright backdrops at 0.53, and no boost of dark ones, vibrancy,
// grain or tint, the same in both of hyprglass's themes. hyprglass resolves
// a preset's own values before those it inherits (README "Configuration").
var CLEAR_TONE = { brightness: 1, contrast: 1, saturation: 0.8, vibrancy: 0, adaptive_dim: 0.53, adaptive_boost: 0, noise_strength: 0 };
// Clear's edge bend. The glass preset's refraction 8 suits its lens edge; on
// the soft edge, which Clear uses, the pull is the strength times 50 px at
// the outline (src/Shaders.hpp EDGE REFRACTION at c65931aa), so 8 shows the
// backdrop from 400 px away along a card's edge: the bar's black under a
// toast's lower edge and the orb's colours along a Jarvis plate's top
// (VGS-2594's nested pictures). 0.4 bends 20 px, inside the card.
var CLEAR_REFRACTION = 0.4;
var CLEAR_PRESET = { name: "vgs-clear", values: "inherits = \"glass\", " + Object.keys(CLEAR_TONE).map(function (key) {
    return key + " = " + luaNumber(CLEAR_TONE[key]);
}).join(", ") + ", refraction_strength = " + luaNumber(CLEAR_REFRACTION) + ", tint_color = 0xffffff00" };

// What Clear's tone makes of BACKDROP, the blurred backdrop as an sRGB
// colour { r, g, b, a } with channels from 0 to 1, as hyprglass's layer
// shader tones it before the surface draws over it: its frosted tint block
// (src/Shaders.hpp at c65931aa, the revision VGS-2594 built) with
// CLEAR_TONE, whose boost, vibrancy and tint are 0. The Glass.js CLEAR
// ground is this over white under Clear's body, and
// scripts/check-theme-contrast.js judges Clear's inks over it.
function clearTone(backdrop) {
    var luminance = 0.2126 * backdrop.r + 0.7152 * backdrop.g + 0.0722 * backdrop.b;
    var t = Math.min(1, Math.max(0, (luminance - 0.25) / 0.3));
    var curve = t * t * (3 - 2 * t);
    var dim = CLEAR_TONE.brightness * (1 - CLEAR_TONE.adaptive_dim * curve);
    function channel(c) {
        var toned = (luminance + (c - luminance) * CLEAR_TONE.saturation) * dim;
        return Math.min(1, Math.max(0, 0.5 + (toned - 0.5) * CLEAR_TONE.contrast));
    }
    return { r: channel(backdrop.r), g: channel(backdrop.g), b: channel(backdrop.b), a: 1 };
}

function layerGlassPath(username) {
    return typeof username === "string" && /^[A-Za-z0-9_.-]+$/.test(username) && username !== "." && username !== ".."
        ? "/var/cache/hyprpm/" + username + "/HyprGlass/hyprglass.so" : null;
}
// Hyprland 0.57.1's main.cpp accepts a canonicalized config path as a
// separate -c or --config operand. An empty result leaves selection to
// Hyprland's default lookup. An unknown or unsafe launch cannot prove it.
// https://github.com/hyprwm/Hyprland/blob/v0.57.1/src/main.cpp
function configArgument(args) {
    var path = "";
    for (var i = 0; i < args.length; i++) {
        switch (args[i]) {
        case "-c":
        case "--config":
            if (path !== "" || ++i === args.length || args[i] === "") return null;
            path = args[i];
            break;
        case "--socket":
        case "--wayland-fd":
        case "--watchdog-fd":
        case "--locked-cmd":
            if (++i === args.length) return null;
            break;
        case "--locked":
        case "--i-am-really-stupid":
            break;
        default:
            return null;
        }
    }
    return path;
}

// HyprlandLayer.qml uses the refusal from this readback to explain why the
// checked render cannot authorize Clear.
function layerGlassFilesReason(expected, reply, activeDefaultConfig, mainMatches) {
    var files;
    try {
        files = JSON.parse(reply);
    } catch (e) {
        return "probe";
    }
    if (files === null || (typeof files.activeConfig !== "boolean" && files.activeConfig !== "default" && files.activeConfig !== "linked") || typeof files.sourcesClear !== "boolean"
        || (files.text !== null && typeof files.text !== "string")) return "probe";
    if (files.wiring === "unwired" || files.wiring === "absent") return "wiring";
    if (files.wiring !== "wired") return "probe";
    if (files.activeConfig !== true && !(files.activeConfig === "default" && activeDefaultConfig === true)
        && !(files.activeConfig === "linked" && activeDefaultConfig === true && mainMatches === true)) return "active-config";
    if (!files.sourcesClear) return "sources";
    if (files.text === null || files.text !== expected) return "layer-bytes";
    return "";
}

function layerGlassBlock(theme) {
    if (theme.layerGlass !== true) return { lines: [], application: null };
    var path = layerGlassPath(theme.layerGlassUser);
    if (path === null)
        throw new Error("HyprlandLayer: layer glass has no managed username");
    // A preparation/rebuild can span another theme or config reload.
    // Keep the safe configuration but withhold loading throughout it.
    var load = theme.layerGlassLoad === false ? [] : ['if hl.plugin.hyprglass or ' + (theme.layerGlassPermit === true ? "true" : "false") + ' then hl.plugin.load("' + path + '") end'];
    var application = theme.layerGlassLoad !== false && layerGlassHasDraw(theme.glassEnabled)
        ? { style: theme.glassStyle } : null;
    var lines = load.concat([
        "do",
        "    local function configure()",
        "        local hg = hl.plugin.hyprglass",
        "        if not hg then return end",
        "        hg.config({ enabled = false, layers = { enabled = true } })"
    ].concat(layerGlassNamespaceLines(theme), [
        "    end",
        "    configure()",
        '    hl.on("config.reloaded", configure)',
        "end"
    ]));
    return { lines: lines, application: application };
}

// The namespaces layer glass reaches, inside configure(), for THEME's main
// switch and style.
function layerGlassNamespaceLines(theme) {
    if (!layerGlassHasDraw(theme.glassEnabled))
        return ['        hg.layer("' + GLASS_OFF_NAMESPACE + '")'];
    var clear = theme.glassStyle === "clear";
    return (clear ? ['        hg.preset("' + CLEAR_PRESET.name + '", { ' + CLEAR_PRESET.values + ' })'] : []).concat([
        '        hg.layer("vgs:layer", { mask_mode = "contour", mask_threshold = ' + luaNumber(SURFACE_BLUR.ignoreAlpha) + ', preset = "glass" })'
    ], MATERIAL_NAMESPACES.map(function (namespace) {
        return '        hg.layer("' + namespace + '", { mask_mode = "contour", mask_threshold = ' + luaNumber(MATERIAL_CUTOFF) + ', preset = "' + (clear ? CLEAR_PRESET.name : "glass") + '" })';
    }));
}

// The off whitelist contains no mapped namespace. The operation must
// not start waiting for shaders that only compile on a whitelisted draw.
function layerGlassHasDraw(glassEnabled) {
    return glassEnabled !== false;
}

// The layer's text and the binds, options or appearance owner declarations
// it could not write.
//
// SECTIONS are PluginLogic.hyprlandSection results for the enabled plugins,
// in any order; they are written by plugin id, a section that asks nothing
// not at all. Each written section opens with its plugin's id and version,
// then its layer rules, then its binds, then, for the first section by id
// whose `pads` is a list, its pads (padLines); a later one's are a comment,
// since the pads' functions are one table on `hl`. A key two sections bind goes to the
// first by id: the later bind becomes a `skipped` comment and one conflict,
// { id, shortcut, key, heldBy }. A bind whose key the user set to null
// becomes an `unbound` comment. A layer rule an earlier section already
// wrote, the same namespace and effects, is written once. THEME gives the
// theme's colours and Hyprland tokens, `glass`, the window glass values
// (Theme.glass.window), `groups`, whether each of
// APPLIED_GROUPS is written, `tuiMargins`, the bar and the gutter
// tuiWindowLines keeps the floating TUIs inside,
// `tuiCell`, the terminal cell it counts their smallest size in, and
// `windowTopShare`, where appWindowLines puts the shell windows' top. After
// the header comes appliedLines: the APPLIED_GROUPS the theme writes, in
// order, then each section's `hl.config` options line under its heading.
// A group the theme leaves to the user is a comment after it, naming the
// Appearance member that decides it, and `noGaps` follows them, written
// where it stands, as its switch says. The floating
// TUIs' window rules follow them, then the shell's application window
// rules (appWindowLines), the user binds' recorder (userBindLines), the overlay capture, the
// key capture pass-through and the session lock's restore, before any
// plugin section, whatever the sections. A
// section whose plugins row sets options is preceded by its options
// section, the touchpad lines and comments of optionLines, when it has
// any; an option two sections set goes to the first by
// id. TOUCHPADS is the touchpad names Hyprland lists, or null while unread.
// The pads' sweep, padSweepLines, ends the file whatever the sections.
// The result also lists each option written,
// as { id, setting, path, value }, each one skipped as a conflict, { id,
// setting, path, heldBy }, or refused, { id, setting, path, error },
// `padConflicts`, each section whose pads a section before it by id
// defines, { id, heldBy }, `appearance`, each applied group's option
// written, { id: "", setting, the Appearance member, path, value }, and
// `binds`, the description of every bind
// written in the default submap. PERMISSIONS is permissionLines' input:
// its block follows the session lock's restore, its enforcement line joins
// the applied values, and the result's `permissions` and
// `permissionConflicts`, each later declaring section as { id, heldBy },
// are its state and conflicts.
function render(sections, theme, themeName, highestScale, touchpads, touchpadFailure, monitorOwnerId, bindPlan, permissions) {
    var plan = bindPlan === undefined ? resolveBinds(sections)
        : bindPlan === null ? resolveBinds(sections, null, "core") : bindPlan;
    var switches = groupSwitches(sections);
    var layerGlass = layerGlassBlock(theme);
    var applied = [];
    var groups = [];
    var options = { written: [], conflicts: [], refusals: [] };
    var shadowOwners = sections.filter(function (section) { return section.shadows !== undefined; })
        .sort(function (a, b) { return a.id < b.id ? -1 : a.id > b.id ? 1 : 0; });
    var shadowOwner = shadowOwners[0];
    var shadows = shadowOwner === undefined ? { kind: "theme" } : shadowOwner.shadows;
    shadowOwners.slice(1).forEach(function (section) {
        options.conflicts.push({ id: section.id, setting: "shadows", path: "decoration.shadow", heldBy: shadowOwner.id });
    });
    if (shadows.kind === "unfit")
        options.refusals.push({ id: shadowOwner.id, setting: shadows.setting, path: "decoration.shadow", error: shadows.error });
    var themeShadows = shadows.kind === "theme" || shadows.kind === "unfit";
    var groupLines = { borders: function () { return borderLines(theme, themeName, themeShadows); }, radius: function () { return radiusLines(theme, highestScale); }, motion: function () { return motionLines(theme); }, glass: function () { return glassLines(theme, themeShadows); }, glow: function () { return glowLines(theme); } };
    var appearance = [];
    APPLIED_GROUPS.forEach(function (group) {
        if (theme.groups === null || typeof theme.groups !== "object" || typeof theme.groups[group] !== "boolean")
            throw new Error("HyprlandLayer: theme.groups." + group + " must be a boolean, got " + JSON.stringify(theme.groups && theme.groups[group]));
        if (!theme.groups[group]) {
            groups.push(unwrittenGroupLine(group), "");
            return;
        }
        applied = applied.concat(groupLines[group]());
        appearance.push({ id: "", setting: APPEARANCE_PATHS[group].member, path: APPEARANCE_PATHS[group].path, value: appearanceValue(group, theme) });
    });
    if (switches.groups.noGaps.enabled) groups = groups.concat(noGapsLines());
    else groups.push(disabledGroupLine("noGaps", switches.groups.noGaps.setting));
    var lines = [""].concat(groups, [""], tuiWindowLines(theme.tuiMargins, theme.tuiCell, theme.hyprland.border.size), [""], appWindowLines(theme.groups.glass, theme.windowTopShare, sections));
    if (shadows.kind === "custom") {
        applied = applied.concat(customShadowLines(shadows.values, theme));
        if (shadows.values.enabled)
            lines = lines.concat([""], shadowRuleLines(shadowOwner.id, shadows.values));
    }
    if (theme.groups.surfaceBlur === true) lines = lines.concat([""], surfaceBlurLines());
    lines = lines.concat([""], freezeLines());
    // REVISIT(D171): Hyprland 0.57.2 (arrangeLayersForMonitor) gives higher
    // orders space first. The bar still briefly narrows on remap beside a
    // side window before it takes its place ahead of EdgeHost.
    lines.push("", "-- The bar takes its place before every other layer that reserves space.",
        "hl.layer_rule({ name = \"vgs:bar-order\", match = { namespace = \"^vgs:bar$\" }, order = 1 })");
    if (tapTrackerWanted(plan)) lines = lines.concat([""], tapTrackerLines());
    lines = lines.concat([""], userBindLines(theme.layerGlass === true ? theme.layerGlassConfigPath : null), [""], overlayCaptureLines(plan), [""], keyPassthroughLines(), [""], sessionLockLines());
    lines = lines.concat(textKeyboardLines(sections));
    var permitted = permissionLines(sections, permissions);
    if (permitted.placed.length > 0) lines = lines.concat([""], permitted.placed);
    applied = applied.concat(permitted.applied);
    var written = Object.create(null);
    var optionsHeld = Object.create(null);
    var monitors = { refusals: [] };
    var monitor = monitorOwner(sections, monitorOwnerId || "");
    var padsOwner = null;
    var padConflicts = [];
    if (monitor.owner !== null) {
        var monitorText = monitorLines(monitor.owner, monitors);
        if (monitorText.length > 0) lines = lines.concat([""], monitorText);
    }
    plan.sections.forEach(function (row) {
        var section = row.section;
        if (section.options.length > 0) {
            var heading = "-- " + section.id + " " + commentText(section.version) + ": input options its settings set";
            var optionText = optionLines(section, optionsHeld, touchpads, touchpadFailure || "", options);
            if (optionText.applied.length > 0) applied = applied.concat([heading], optionText.applied);
            if (optionText.placed.length > 0) lines = lines.concat(["", heading], optionText.placed);
        }
        if (section.binds.length === 0 && section.layerRules.length === 0 && !Array.isArray(section.pads)) return;
        lines.push("", "-- " + section.id + " " + commentText(section.version) + ": binds and layer rules from its manifest");
        section.layerRules.forEach(function (rule) {
            var key = ruleKey(rule);
            if (written[key] !== undefined) {
                lines.push("-- layer rule for " + rule.namespace + " already written by " + written[key]);
                return;
            }
            written[key] = section.id;
            lines.push(ruleLine(section.id, rule));
        });
        row.binds.forEach(function (entry) {
            if (entry.kind === "taken") return;
            if (entry.kind === "merged" || entry.kind === "withheld") return;
            if (entry.kind === "unbound") {
                lines.push("-- unbound " + entry.global + ": no key is set");
                return;
            }
            if (entry.kind === "refused") {
                lines.push("-- skipped " + entry.bind.key + ": " + commentText(entry.error));
                return;
            }
            if (entry.kind === "skipped") {
                lines.push("-- skipped " + entry.bind.key + ": already bound by " + entry.heldBy);
                return;
            }
            lines = lines.concat(shortcutBindLines(entry));
        });
        if (!Array.isArray(section.pads)) return;
        if (padsOwner !== null) {
            lines.push("-- pads of " + section.id + " skipped: " + padsOwner + " defines them");
            padConflicts.push({ id: section.id, heldBy: padsOwner });
            return;
        }
        padsOwner = section.id;
        lines = lines.concat([""], padLines(section, padMotion(theme)));
    });
    var paths = options.written.concat(appearance).filter(function (option) { return readType(option.path) !== null; }).map(function (option) { return option.path; });
    lines = [
        "-- Generated by the vgs shell; an edit here is lost. The shell writes this",
        "-- file again when a plugin, shell.json or the theme changes, and",
        "-- `" + REGENERATE + "` writes it on demand. hyprland.lua runs it from the",
        "-- line `vgshell hypr wire` keeps first there, so an unbind or a rule",
        "-- switch after that line acts on what this file made.",
        "",
        START_LINE,
        ""
    ].concat(layerGlass.lines, appliedLines(applied, paths), lines);
    lines = lines.concat([""], padSweepLines());
    return {
        text: lines.join("\n") + "\n",
        layerGlassApplication: layerGlass.application,
        plan: plan,
        conflicts: plan.conflicts,
        appearanceConflicts: switches.conflicts,
        monitorConflicts: monitor.conflicts,
        monitorRefusals: monitors.refusals,
        padConflicts: padConflicts,
        options: options.written,
        optionConflicts: options.conflicts,
        optionRefusals: options.refusals,
        appearance: appearance,
        permissions: permitted.state,
        permissionConflicts: permitted.conflicts,
        binds: boundDescriptions(plan)
    };
}

// The writer's sequence, HyprlandLayer.qml's one decision about what to do
// next: step(state, event, text) answers { state, action }, and the QML runs
// the action and feeds its result back as the next event. TEXT is the
// rendered layer, or null before the inputs are ready.
//
// A cycle reads the file when it must, makes the directory, writes the text
// and reloads Hyprland. Once one write-and-reload cycle completes, the
// machine probes hyprland.lua and asks before it wires the loading line.
// Quickshell's FileView writes nothing, and
// reports nothing, for the bytes it last read or wrote, and it keeps the
// bytes of a failed write as those; so a failed write leaves the view
// `stale`, and the next cycle reads the file before any write. A text whose
// directory or write failed is not written again until the text changes or
// a render forces it, so an unwritable directory costs one attempt per
// change, never a loop. A render asked while a step runs is queued in
// `queuedForce` and starts its own cycle, a read first, once the step ends.
// A display trial's rules live in Hyprland only until its next reload, which
// loads the saved rule or the user's later `hl.monitor` line in their place,
// and the trial's own scale change renders the layer again. So while a trial
// runs (`trialHeld`) the machine starts no write and no reload: a cycle under
// way stops before its next one, and a write that landed leaves its reload
// owed (`reloadOwed`, the owner that reload would have had). A reload
// already sent ends as it would. The trial's end starts the one cycle every
// held render and force asked for, from the text rendered then, whose
// reload stands for the owed one; with nothing to write, it runs the owed
// reload alone.
// The same hold stands while Hyprland lists FALLBACK (`fallbackHeld`,
// MonitorLogic.fallbackLit): a reload then aborts Hyprland 0.57 at
// FALLBACK's 0x0 framebuffer. A held cycle starts once neither reason
// stands. REVISIT(VGS-2136): remove the FALLBACK hold once the oldest
// Hyprland VGS supports carries hyprwm/Hyprland#16927.
//
// State: phase (`reading`, `idle`, `preparing`, `writing`, `reloading`,
// `probing`, `checkingDecline`, `declining`, `wiring`);
// onDisk, the bytes last read or written, null when absent or unreadable,
// undefined before the first read ends; stale; queuedForce; forcing, which
// writes and reloads whatever the bytes; pending, the text being written;
// failedText; failure, the last step's keyed failure, "" once a cycle
// completes; reloadOwner, `layer` for the layer writer and `wire` for a
// Connect reload; reloaded, whether this run has asked Hyprland to reload,
// failed reloads included, set by the first reload of either owner and
// never cleared; trialHeld; fallbackHeld; reloadOwed, "" or the owner of
// the reload a hold kept; consent, a tagged
// state for the Hyprland wiring question.
// Actions: `none`, `read`, `mkdir`, `write` (state.pending), `reload`,
// `probe`, `checkDecline`, `ask`, `decline` and `wire`.
function initialState() {
    return {
        phase: "reading",
        onDisk: undefined,
        stale: false,
        queuedForce: false,
        forcing: false,
        pending: "",
        failedText: null,
        failure: "",
        reloadOwner: "",
        reloaded: false,
        trialHeld: false,
        fallbackHeld: false,
        reloadOwed: "",
        consent: { phase: "pending", queued: "", failure: "" }
    };
}

// Only a settled writer may ask the compositor which material rules ran.
// The file may already be current when the reload is still owed or refused.
function currentLayerReadyForRead(state, text) {
    return text !== null && state.phase === "idle" && !held(state) && !state.queuedForce
        && state.reloadOwed === "" && state.failure === "" && state.onDisk === text;
}

function withChanges(state, changes) {
    var out = {};
    Object.keys(state).forEach(function (key) { out[key] = state[key]; });
    Object.keys(changes).forEach(function (key) { out[key] = changes[key]; });
    return out;
}

function expectPhase(state, event, phase) {
    if (state.phase !== phase)
        throw new Error("HyprlandLayer.step: event " + event.type + " arrived in phase " + state.phase + ", want " + phase);
}

function consentChanges(state, changes) {
    return withChanges(state, { consent: withChanges(state.consent, changes) });
}

// Whether a hold stands: a display trial runs or Hyprland lists FALLBACK.
function held(state) {
    return state.trialHeld || state.fallbackHeld;
}

// The hold's REASON, `trialHeld` or `fallbackHeld`, set to ON; the cycle
// every held render asked for starts once no reason stands.
function holdChanged(state, reason, on, text) {
    if (state[reason] === on) return { state: state, action: "none" };
    var changes = {};
    changes[reason] = on;
    var next = withChanges(state, changes);
    return !held(next) && state.phase === "idle" ? begin(next, text) : { state: next, action: "none" };
}

// An idle writer: start the next cycle, or rest.
function begin(state, text) {
    if (held(state)) return { state: state, action: "none" };
    if (state.queuedForce || state.stale)
        return { state: withChanges(state, { phase: "reading", forcing: state.forcing || state.queuedForce, queuedForce: false, stale: false }), action: "read" };
    if (text !== null && (state.forcing || (text !== state.onDisk && text !== state.failedText)))
        return { state: withChanges(state, { phase: "preparing", pending: text }), action: "mkdir" };
    if (state.reloadOwed !== "") return reload(withChanges(state, { reloadOwed: "" }), state.reloadOwed);
    if (state.consent.phase === "asking" && state.consent.queued === "connect")
        return { state: withChanges(state, { phase: "wiring" }), action: "wire" };
    if (state.consent.phase === "asking" && state.consent.queued === "decline")
        return { state: withChanges(state, { phase: "declining" }), action: "decline" };
    if (state.consent.phase === "pending" && text !== null && text === state.onDisk)
        return { state: withChanges(state, { phase: "probing" }), action: "probe" };
    if (state.consent.phase === "unwired")
        return { state: withChanges(state, { phase: "checkingDecline" }), action: "checkDecline" };
    // A shell stopped between a write's rename and its reload left bytes
    // Hyprland never loaded, and this run found them equal to its render, so
    // nothing above reloads: reload once per run. Only a wired hyprland.lua
    // loads the layer, so any other consent gains nothing and reruns the
    // user's own reload hooks. A worked reload ends with failure "", and this
    // one completes no write, so it waits while an earlier step's failure is
    // the one reported.
    if (state.consent.phase === "wired" && state.failure === "" && text !== null && text === state.onDisk && !state.reloaded)
        return { state: withChanges(state, { phase: "reloading", reloadOwner: "layer", reloaded: true }), action: "reload" };
    return { state: withChanges(state, { forcing: false }), action: "none" };
}

// The bytes are on disk: reload the layer after every write.
// The reload after a write stands for one a hold left owed, with its owner.
function written(state) {
    return reload(withChanges(state, { onDisk: state.pending, failedText: null, reloadOwed: "" }), state.reloadOwed || "layer");
}

// Reload Hyprland for OWNER, or owe that reload while a hold stands.
function reload(state, owner) {
    if (held(state)) return { state: withChanges(state, { phase: "idle", reloadOwed: owner }), action: "none" };
    return { state: withChanges(state, { phase: "reloading", reloadOwner: owner, reloaded: true }), action: "reload" };
}

function idleDecision(state, failure, text, clearForcing) {
    return begin(withChanges(state, { phase: "idle", failure: failure, forcing: clearForcing ? false : state.forcing, reloadOwner: "" }), text);
}

// EVENT is one of { type: "loaded", content }, { type: "loadFailed",
// notFound, detail }, { type: "render" } (the text changed), { type: "force" }
// (a render request), { type: "verifyReload" } (verify settled bytes),
// { type: "mkdirDone", failure }, { type: "saved" },
// { type: "saveFailed", failure }, { type: "reloadDone", failure },
// { type: "probeDone", answer|failure }, { type: "declineChecked",
// declined|failure }, { type: "connect" }, { type: "decline" },
// { type: "declineDone", failure }, { type: "wireDone", failure } and
// { type: "trial", running } and { type: "fallback", lit }, a failure being
// "" when the step worked.
function step(state, event, text) {
    switch (event.type) {
    case "loaded":
        expectPhase(state, event, "reading");
        return idleDecision(withChanges(state, { onDisk: event.content }), state.failure, text, false);
    case "loadFailed":
        expectPhase(state, event, "reading");
        return idleDecision(withChanges(state, {
            onDisk: null,
            failure: event.notFound ? state.failure : "read=failed " + event.detail
        }), event.notFound ? state.failure : "read=failed " + event.detail, text, false);
    case "render":
        return state.phase === "idle" ? begin(state, text) : { state: state, action: "none" };
    case "force":
        var queued = withChanges(state, { queuedForce: true });
        return state.phase === "idle" ? begin(queued, text) : { state: queued, action: "none" };
    case "verifyReload":
        return currentLayerReadyForRead(state, text) && state.consent.phase === "wired"
            ? reload(state, "layer") : { state: state, action: "none" };
    case "mkdirDone":
        expectPhase(state, event, "preparing");
        if (event.failure !== "") return idleDecision(withChanges(state, { failedText: state.pending }), event.failure, text, true);
        // FileView skips the bytes it holds already, and reports nothing.
        if (state.pending === state.onDisk) return written(withChanges(state, { phase: "writing" }));
        if (held(state)) return { state: withChanges(state, { phase: "idle" }), action: "none" };
        return { state: withChanges(state, { phase: "writing" }), action: "write" };
    case "saved":
        expectPhase(state, event, "writing");
        return written(state);
    case "saveFailed":
        expectPhase(state, event, "writing");
        return idleDecision(withChanges(state, { stale: true, failedText: state.pending }), event.failure, text, true);
    case "reloadDone":
        expectPhase(state, event, "reloading");
        if (state.reloadOwner === "wire") {
            if (event.failure !== "")
                return idleDecision(consentChanges(state, { phase: "asking", queued: "", failure: event.failure }), event.failure, text, true);
            return idleDecision(consentChanges(state, { phase: "wired", queued: "", failure: "" }), "", text, true);
        }
        if (state.reloadOwner === "layer")
            return idleDecision(state, event.failure, text, true);
        throw new Error("HyprlandLayer.step: reload owner " + JSON.stringify(state.reloadOwner) + " is not one of layer, wire");
    case "probeDone":
        expectPhase(state, event, "probing");
        if (event.failure !== undefined && event.failure !== "")
            return idleDecision(consentChanges(state, { phase: "settled", queued: "", failure: "" }), event.failure, text);
        switch (event.answer) {
        case "wired":
            return idleDecision(consentChanges(state, { phase: "wired", queued: "", failure: "" }), state.failure, text);
        case "absent":
            return idleDecision(consentChanges(state, { phase: "settled", queued: "", failure: "" }), state.failure, text);
        case "unwired":
            return idleDecision(consentChanges(state, { phase: "unwired", queued: "", failure: "" }), state.failure, text);
        }
        throw new Error("HyprlandLayer.step: unknown probe answer " + JSON.stringify(event.answer));
    case "declineChecked":
        expectPhase(state, event, "checkingDecline");
        if (event.failure !== undefined && event.failure !== "")
            return idleDecision(consentChanges(state, { phase: "settled", queued: "", failure: "" }), event.failure, text);
        if (event.declined) return idleDecision(consentChanges(state, { phase: "declined", queued: "", failure: "" }), state.failure, text);
        return idleDecision(consentChanges(state, { phase: "asking", queued: "", failure: "" }), state.failure, text);
    case "connect":
        if (state.consent.phase !== "asking")
            throw new Error("HyprlandLayer.step: event connect arrived in consent phase " + state.consent.phase + ", want asking");
        if (state.consent.queued !== "") return { state: state, action: "none" };
        return state.phase === "idle" ? begin(consentChanges(state, { queued: "connect", failure: "" }), text) : { state: consentChanges(state, { queued: "connect", failure: "" }), action: "none" };
    case "decline":
        if (state.consent.phase !== "asking")
            throw new Error("HyprlandLayer.step: event decline arrived in consent phase " + state.consent.phase + ", want asking");
        if (state.consent.queued !== "") return { state: state, action: "none" };
        return state.phase === "idle" ? begin(consentChanges(state, { queued: "decline", failure: "" }), text) : { state: consentChanges(state, { queued: "decline", failure: "" }), action: "none" };
    case "declineDone":
        expectPhase(state, event, "declining");
        return idleDecision(consentChanges(state, { phase: "declined", queued: "", failure: "" }), event.failure, text);
    case "trial":
        return holdChanged(state, "trialHeld", event.running, text);
    case "fallback":
        return holdChanged(state, "fallbackHeld", event.lit, text);
    case "wireDone":
        expectPhase(state, event, "wiring");
        if (event.failure !== "")
            return idleDecision(consentChanges(state, { phase: "asking", queued: "", failure: event.failure }), event.failure, text);
        return reload(consentChanges(state, { phase: "asking", queued: "connect", failure: "" }), "wire");
    }
    throw new Error("HyprlandLayer.step: unknown event " + JSON.stringify(event.type));
}
