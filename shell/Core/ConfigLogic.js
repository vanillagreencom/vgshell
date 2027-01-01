.pragma library
.import "PackageManagers.js" as PackageManagers

// The configuration judgement: the shape a shell.json layer must have
// (configError), the migration of a user file of the previous format
// version (migrateConfig), the scan's plugin renames and splits
// (migratePlugins), the merge of the two layers (effectiveConfig)
// and the key grammar a plugins row's `keys` is judged by (hyprlandKey).
// PluginLogic.js and the shell files that judge or read configuration
// import it, and the offline judges that read shell.json load it alone, so
// a judge reads shell.json with the shell's own rules without loading
// PluginLogic.js.

// Object helpers of its own, as Pads.js, MonitorLogic.js and ThemeLogic.js
// keep theirs, so it imports nothing from PluginLogic.js.
function hasOwn(obj, key) {
    return obj !== null && typeof obj === "object" && Object.prototype.hasOwnProperty.call(obj, key);
}

function isPlainObject(value) {
    return value !== null && typeof value === "object" && !Array.isArray(value);
}

function clone(value) {
    return value === undefined ? undefined : JSON.parse(JSON.stringify(value));
}

// The sections of a bar layout, in section order.
var SECTIONS = ["left", "center", "right"];

// A name a plugin registers a shortcut, an IPC target or a built-in widget
// under, the name a manifest's Hyprland bind gives its shortcut, and the name
// a manifest's `tui` key declares a script under.
// Capabilities.checkName refuses any other.
var NAME_PATTERN = /^[a-z0-9][a-z0-9-]*$/;
var PLUGIN_ID_PATTERN = /^[a-z0-9]+(\.[a-z0-9-]+)+$/;
var SETTING_KEY_PATTERN = /^[A-Za-z][A-Za-z0-9]*$/;

// The caller judges the owner: a built-in requires a plugin id, and a TUI
// key also accepts "core".
function scopedName(key) {
    var slash = typeof key === "string" ? key.indexOf("/") : -1;
    if (slash === -1 || !NAME_PATTERN.test(key.slice(slash + 1)))
        return null;
    return { owner: key.slice(0, slash), name: key.slice(slash + 1) };
}

// The modifiers a Hyprland key may hold, in the order a normalised key
// writes them, and the key name after them: a keysym name, which Hyprland
// looks up without regard to case.
var HYPRLAND_MODIFIERS = ["SUPER", "CTRL", "ALT", "SHIFT"];
var HYPRLAND_KEY_NAME = /^[A-Za-z0-9_]+$/;

// The version a configuration file declares. Each user-file edit of
// PluginLogic.js (`withEnabled`, `withPlaced`, `withSetting`, `withKey`,
// `withAppearance`) writes it into a user file that has none. Version 2
// keeps every setting of a plugin in its plugins[] row; version 3 moves
// saved package review choices to the package owner; version 4 replaces
// retired shortcut defaults. Retained converters run in saved-version order.
// Version 5 also records retirement of a saved shortcut with null.
// Version 6 retires a conversation mode and its private microphone key.
// Version 7 resets selected saved shortcuts to their new defaults.
// Version 8 moves a former built-in and its settings to its own plugin.
// Version 9 updates a saved copy of the previous default bar layout.
// Version 10 moves the glass choices to the Glass page's keys.
// Version 11 moves a plugin's saved setting to another key.
// Version 12 removes the retired NordVPN profile choice (D151).
// Version 13 replaces Stay awake's duration and deadline with an on/off choice (D152).
// The review preset cutoff stays fixed when a later format takes its place.
var REVIEW_COMMAND_MIGRATION_VERSION = 14;
// Version 15 moves the retired Dock visibility choice to Hidden.
var CONFIG_VERSION = 15;

// A newer build produces whole-number versions this build cannot read.
// Classify them before inspecting any fields of that unknown format.
function configResult(config) {
    if (isPlainObject(config) && Number.isInteger(config.version) && config.version > CONFIG_VERSION)
        return { state: "newer", version: config.version };
    var error = configError(config);
    return error === "" ? { state: "loaded" } : { state: "malformed", error: error };
}

function idRowsError(list, at) {
    if (!Array.isArray(list))
        return at + " must be a list";
    for (var i = 0; i < list.length; i++) {
        if (!isPlainObject(list[i]) || typeof list[i].id !== "string")
            return at + "." + i + " must be an object with a string id";
    }
    return "";
}

function stringListError(list, at) {
    if (!Array.isArray(list))
        return at + " must be a list";
    for (var i = 0; i < list.length; i++) {
        if (typeof list[i] !== "string")
            return at + "." + i + " must be a string";
    }
    return "";
}

// The first defect of a configuration file (shipped or user), or "". The
// file is an object; `version`, when present, is CONFIG_VERSION; `plugins`
// is a list of objects each with a string `id`, and a row's `keys`, when
// present, passes keysError; `disabledPlugins` and
// `disabledTargets` are lists of strings; `bar` is an object whose `id` is
// a string and whose `layout` holds, per section in SECTIONS, a list of
// objects each with a string `id` and no other key, since a layout entry
// places a widget and its settings live in the plugins[] row; `packages` is an object whose `elevate`,
// when present, is one of PackageManagers.ELEVATORS, the command
// `vgshell pkg run` elevates through; `welcome` is an object whose `keys` is
// a list of objects each with a string `id`, a string `shortcut` and a
// non-empty string `text`, the welcome's key lines (PluginLogic.consentSlotView);
// `manager` is an object whose `id` is a string (PluginLogic.managerId); `appearance`
// is an object, whose members ThemeLogic.appearanceRefusal judges where
// the theme resolves them, so one bad member shows as Set by theme and
// blocks no other key; `sounds` is an object of plugin ids, each an object
// of event names to strings, the user's sound choices, each judged where
// it is read (PluginLogic.soundValue). A key outside that set is carried untouched. Config.qml runs this judge
// on every parsed file and reports a defect as the file's state, so no
// malformed row is dropped on the way to the screen.
function configError(config) {
    if (!isPlainObject(config))
        return "config must be an object";
    if (config.version !== undefined && config.version !== CONFIG_VERSION)
        return "version must be " + CONFIG_VERSION + ", got " + JSON.stringify(config.version);
    if (config.shortcutKeyMigrations !== undefined) {
        if (!Array.isArray(config.shortcutKeyMigrations))
            return "shortcutKeyMigrations must be a list";
        for (var m = 0; m < config.shortcutKeyMigrations.length; m++) {
            var replacement = config.shortcutKeyMigrations[m];
            if (!isPlainObject(replacement) || typeof replacement.id !== "string" || typeof replacement.shortcut !== "string" || !NAME_PATTERN.test(replacement.shortcut))
                return "shortcutKeyMigrations." + m + " must name a plugin id and shortcut";
            if (replacement.targetVersion === 7) {
                if (hasOwn(replacement, "from") || !hyprlandKey(replacement.to).ok)
                    return "shortcutKeyMigrations." + m + " must name only a valid destination key";
                continue;
            }
            if (replacement.targetVersion !== undefined && replacement.targetVersion !== 5)
                return "shortcutKeyMigrations." + m + " has unsupported targetVersion";
            if (!hyprlandKey(replacement.from).ok || !(replacement.targetVersion === 5 && replacement.to === null) && !hyprlandKey(replacement.to).ok)
                return "shortcutKeyMigrations." + m + " must name valid from and to keys";
        }
    }
    if (config.conversationSettingsMigration !== undefined) {
        var migration = config.conversationSettingsMigration;
        if (!isPlainObject(migration) || typeof migration.id !== "string" || migration.id === "")
            return "conversationSettingsMigration must name a plugin id";
        var fields = ["mode", "holdToTalk", "voiceProvider", "voiceAccount", "retiredKey"];
        for (var f = 0; f < fields.length; f++) {
            if (typeof migration[fields[f]] !== "string" || !SETTING_KEY_PATTERN.test(migration[fields[f]]))
                return "conversationSettingsMigration." + fields[f] + " must name a field";
        }
        if (!isPlainObject(migration.modeValues) || Object.keys(migration.modeValues).length === 0 || Object.keys(migration.modeValues).some(function (key) { return typeof migration.modeValues[key] !== "boolean"; }))
            return "conversationSettingsMigration.modeValues must map modes to booleans";
    }
    if (config.builtinWidgetMigration !== undefined) {
        var claim = builtinWidgetMigrationClaim(config.builtinWidgetMigration);
        if (claim.error !== undefined) return claim.error;
    }
    if (config.glassSettingsMigration !== undefined) {
        var glass = config.glassSettingsMigration;
        if (!isPlainObject(glass) || typeof glass.field !== "string" || !SETTING_KEY_PATTERN.test(glass.field)
            || glass.field === "id" || glass.field === "keys")
            return "glassSettingsMigration.field must name a field";
        if (!isPlainObject(glass.rows) || Object.keys(glass.rows).length === 0
            || Object.keys(glass.rows).some(function (id) { return !PLUGIN_ID_PATTERN.test(id) || GLASS_ROW_SURFACES.indexOf(glass.rows[id]) === -1; }))
            return "glassSettingsMigration.rows must map plugin ids to " + GLASS_ROW_SURFACES.join(" or ");
    }
    if (config.settingRenameV11 !== undefined) {
        var rename = config.settingRenameV11;
        if (!isPlainObject(rename) || typeof rename.id !== "string" || !PLUGIN_ID_PATTERN.test(rename.id))
            return "settingRenameV11 must name a plugin id";
        var renamed = [rename.from, rename.to];
        for (var r = 0; r < renamed.length; r++) {
            if (typeof renamed[r] !== "string" || !SETTING_KEY_PATTERN.test(renamed[r]) || renamed[r] === "id" || renamed[r] === "keys")
                return "settingRenameV11.from and settingRenameV11.to must name fields";
        }
        if (rename.from === rename.to)
            return "settingRenameV11.from and settingRenameV11.to must name two fields";
        if (!isPlainObject(rename.values) || Object.keys(rename.values).some(function (value) { return typeof rename.values[value] !== "string"; }))
            return "settingRenameV11.values must map saved values to strings";
    }
    if (config.settingRemovalV12 !== undefined) {
        var removal = config.settingRemovalV12;
        if (!isPlainObject(removal) || typeof removal.id !== "string" || !PLUGIN_ID_PATTERN.test(removal.id))
            return "settingRemovalV12 must name a plugin id";
        if (typeof removal.field !== "string" || !SETTING_KEY_PATTERN.test(removal.field) || removal.field === "id" || removal.field === "keys")
            return "settingRemovalV12.field must name a setting";
    }
    if (config.stayAwakeMigrationV13 !== undefined) {
        var awake = config.stayAwakeMigrationV13;
        if (!isPlainObject(awake) || typeof awake.id !== "string" || !PLUGIN_ID_PATTERN.test(awake.id))
            return "stayAwakeMigrationV13 must name a plugin id";
        var awakeKeys = [awake.minutes, awake.until, awake.on];
        if (awakeKeys.some(function (key, index) {
            return typeof key !== "string" || !SETTING_KEY_PATTERN.test(key) || key === "id" || key === "keys" || awakeKeys.indexOf(key) !== index;
        })) return "stayAwakeMigrationV13 must name three distinct setting keys";
    }
    if (config.settingValueV15 !== undefined) {
        var replacement = config.settingValueV15;
        if (!isPlainObject(replacement) || typeof replacement.id !== "string" || !PLUGIN_ID_PATTERN.test(replacement.id))
            return "settingValueV15 must name a plugin id";
        if (typeof replacement.field !== "string" || !SETTING_KEY_PATTERN.test(replacement.field)
            || replacement.field === "id" || replacement.field === "keys")
            return "settingValueV15.field must name a setting";
        if (typeof replacement.from !== "string" || typeof replacement.to !== "string" || replacement.from === replacement.to)
            return "settingValueV15 must name two distinct string values";
    }
    var bad;
    if (config.defaultBarV8 !== undefined) {
        var predecessor = config.defaultBarV8;
        if (!isPlainObject(predecessor) || Object.keys(predecessor).length !== 2
            || typeof predecessor.id !== "string" || predecessor.id === ""
            || !isPlainObject(predecessor.layout) || Object.keys(predecessor.layout).length !== SECTIONS.length)
            return "defaultBarV8 must name a bar id and its complete layout";
        for (var b = 0; b < SECTIONS.length; b++) {
            var zone = SECTIONS[b];
            bad = stringListError(predecessor.layout[zone], "defaultBarV8.layout." + zone);
            if (bad !== "") return bad;
        }
    }
    if (config.plugins !== undefined && (bad = idRowsError(config.plugins, "plugins")) !== "")
        return bad;
    if (config.plugins !== undefined) {
        for (var p = 0; p < config.plugins.length; p++) {
            if (config.plugins[p].keys !== undefined && (bad = keysError(config.plugins[p].keys, "plugins." + p + ".keys")) !== "")
                return bad;
        }
    }
    if (config.disabledPlugins !== undefined && (bad = stringListError(config.disabledPlugins, "disabledPlugins")) !== "")
        return bad;
    if (config.disabledTargets !== undefined && (bad = stringListError(config.disabledTargets, "disabledTargets")) !== "")
        return bad;
    if (config.packages !== undefined) {
        if (!isPlainObject(config.packages))
            return "packages must be an object";
        if (config.packages.review !== undefined && (bad = packageReviewError(config.packages.review)) !== "") return bad;
        if (config.packages.elevate !== undefined && PackageManagers.ELEVATORS.indexOf(config.packages.elevate) === -1)
            return "packages.elevate must be one of " + PackageManagers.ELEVATORS.join(", ") + ", got " + JSON.stringify(config.packages.elevate);
    }
    if (config.bar !== undefined) {
        if (!isPlainObject(config.bar))
            return "bar must be an object";
        if (config.bar.id !== undefined && typeof config.bar.id !== "string")
            return "bar.id must be a string";
        if (config.bar.layout !== undefined) {
            if (!isPlainObject(config.bar.layout))
                return "bar.layout must be an object";
            for (var s = 0; s < SECTIONS.length; s++) {
                var section = SECTIONS[s];
                if (config.bar.layout[section] === undefined)
                    continue;
                if ((bad = idRowsError(config.bar.layout[section], "bar.layout." + section)) !== "")
                    return bad;
                for (var e = 0; e < config.bar.layout[section].length; e++) {
                    var extra = Object.keys(config.bar.layout[section][e]).filter(function (k) { return k !== "id"; });
                    if (extra.length > 0)
                        return "bar.layout." + section + "." + e + " has key " + JSON.stringify(extra[0]) + " beside its id; a setting belongs in its plugins[] row";
                }
            }
        }
    }
    if (config.manager !== undefined) {
        if (!isPlainObject(config.manager))
            return "manager must be an object";
        if (typeof config.manager.id !== "string")
            return "manager.id must be a string";
    }
    if (config.appearance !== undefined && !isPlainObject(config.appearance))
        return "appearance must be an object";
    if (config.sounds !== undefined) {
        if (!isPlainObject(config.sounds))
            return "sounds must be an object";
        var soundIds = Object.keys(config.sounds);
        for (var d = 0; d < soundIds.length; d++) {
            var chosen = config.sounds[soundIds[d]];
            if (!isPlainObject(chosen))
                return "sounds." + soundIds[d] + " must be an object";
            var events = Object.keys(chosen);
            for (var v = 0; v < events.length; v++) {
                if (typeof chosen[events[v]] !== "string")
                    return "sounds." + soundIds[d] + "." + events[v] + " must be a string";
            }
        }
    }
    if (config.welcome !== undefined) {
        if (!isPlainObject(config.welcome))
            return "welcome must be an object";
        if ((bad = idRowsError(config.welcome.keys, "welcome.keys")) !== "")
            return bad;
        for (var w = 0; w < config.welcome.keys.length; w++) {
            var line = config.welcome.keys[w];
            if (typeof line.shortcut !== "string" || typeof line.text !== "string" || line.text === "")
                return "welcome.keys." + w + " must hold a string shortcut and a non-empty string text";
        }
    }
    return "";
}

// Retained version 1 to 2 conversion. Layout settings move to the plugin
// row; its existing fields win, then the first layout entry in section
// order. An unversioned file moves only when it holds layout settings.
// Invalid shapes remain for the current judge and never reach a write.
function migrateLayout(config) {
    var same = { config: config, migrated: false };
    if (!isPlainObject(config) || (config.version !== 1 && config.version !== undefined))
        return same;
    var out = clone(config);
    var layout = isPlainObject(out.bar) && isPlainObject(out.bar.layout) ? out.bar.layout : {};
    var moved = false;
    SECTIONS.forEach(function (section) {
        if (!Array.isArray(layout[section])) return;
        layout[section] = layout[section].map(function (entry) {
            if (!isPlainObject(entry) || typeof entry.id !== "string") return entry;
            var keys = Object.keys(entry).filter(function (k) { return k !== "id"; });
            if (keys.length === 0) return entry;
            if (out.plugins === undefined) out.plugins = [];
            if (!Array.isArray(out.plugins)) return entry;
            var row = out.plugins.filter(function (r) { return isPlainObject(r) && r.id === entry.id; })[0];
            if (row === undefined) {
                row = { id: entry.id };
                out.plugins.push(row);
            }
            keys.forEach(function (k) {
                if (!hasOwn(row, k)) row[k] = entry[k];
            });
            moved = true;
            return { id: entry.id };
        });
    });
    if (config.version === undefined && !moved)
        return same;
    out.version = 2;
    return { config: out, migrated: true };
}

// D107 retains the converters and the shipped-only source datum, including
// skipped releases. Destination presence wins independently for each field.
function migratePackageReview(config, packageReviewSettingsSource) {
    var same = { config: config, migrated: false };
    if (!isPlainObject(config) || (config.version !== undefined && config.version !== 1 && config.version !== 2)) return same;
    var layout = migrateLayout(config);
    var out = clone(layout.config);
    var source = Array.isArray(out.plugins) ? out.plugins.filter(function (row) {
        return isPlainObject(row) && row.id === packageReviewSettingsSource;
    }) : [];
    var fields = { reviewThirdParty: "enabled", reviewAgent: "agent", reviewCommand: "command" };
    var moved = false;
    for (var i = 0; i < source.length; i++) {
        var row = source[i];
        var names = Object.keys(fields);
        for (var j = 0; j < names.length; j++) {
            var old = names[j], key = fields[old];
            if (!hasOwn(row, old)) continue;
            if (typeof row[old] !== (key === "enabled" ? "boolean" : "string"))
                return { config: config, migrated: false, error: "package-review-source-type field=" + old };
            if (out.packages === undefined) out.packages = {};
            if (!isPlainObject(out.packages)) return { config: config, migrated: false, error: "packages-type" };
            if (out.packages.review === undefined) out.packages.review = {};
            if (!isPlainObject(out.packages.review)) return { config: config, migrated: false, error: "package-review-type" };
            if (!hasOwn(out.packages.review, key)) out.packages.review[key] = row[old];
            delete row[old];
            moved = true;
        }
    }
    if (config.version === undefined && !layout.migrated && !moved) return same;
    out.version = 3;
    return { config: out, migrated: true };
}

// Replacement data comes from the shipped layer, never from the user file.
// Only a saved value matching a retired default moves; null and custom keys
// stay intact. Normalizing through the key judge also reaches old spellings.
function migrateShortcutKeysV4(config, packageReviewSettingsSource, shortcutKeyMigrations) {
    var same = { config: config, migrated: false };
    if (!isPlainObject(config) || (config.version !== undefined && config.version !== 1 && config.version !== 2 && config.version !== 3)) return same;
    var previous = migratePackageReview(config, packageReviewSettingsSource);
    if (previous.error !== undefined) return previous;
    var out = clone(previous.config);
    var moved = previous.migrated;
    var replacements = shortcutKeyMigrations === undefined ? [] : shortcutKeyMigrations;
    replacements.forEach(function (replacement) {
        if (!Array.isArray(out.plugins)) return;
        out.plugins.forEach(function (row) {
            if (!isPlainObject(row) || row.id !== replacement.id || !isPlainObject(row.keys)) return;
            var value = row.keys[replacement.shortcut];
            if (value === undefined || value === null || keyValueError(value, "key", false) !== "") return;
            var from = hyprlandKey(replacement.from).key;
            var to = hyprlandKey(replacement.to).key;
            var changed = false;
            var values = (Array.isArray(value) ? value : [value]).map(function (key) {
                if (hyprlandKey(key).key !== from) return key;
                changed = true;
                return to;
            });
            if (!changed) return;
            // A valid list may already include the replacement beside the old
            // default. Keep its first occurrence after the conversion.
            values = values.filter(function (key, index) {
                return values.findIndex(function (other) { return hyprlandKey(other).key === hyprlandKey(key).key; }) === index;
            });
            row.keys[replacement.shortcut] = Array.isArray(value) ? values : values[0];
            moved = true;
        });
    });
    if (config.version === undefined && !moved) return same;
    out.version = CONFIG_VERSION;
    return { config: out, migrated: true };
}

// A current version 4 key can be a deliberate choice of a formerly retired
// default. Select by the original saved version, before retained converters
// stamp the current version. Only the shipped table supplies replacements.
function migrateShortcutKeysV5(config, packageReviewSettingsSource, shortcutKeyMigrations) {
    var same = { config: config, migrated: false };
    if (!isPlainObject(config) || (config.version !== undefined && [1, 2, 3, 4].indexOf(config.version) === -1)) return same;
    var replacements = shortcutKeyMigrations === undefined ? [] : shortcutKeyMigrations;
    var previous = migrateShortcutKeysV4(config, packageReviewSettingsSource, replacements.filter(function (row) {
        return row.targetVersion === undefined;
    }));
    if (previous.error !== undefined) return previous;
    var out = clone(previous.config);
    var moved = previous.migrated;
    replacements.filter(function (row) { return row.targetVersion === 5; }).forEach(function (replacement) {
        if (!Array.isArray(out.plugins)) return;
        out.plugins.forEach(function (row) {
            if (!isPlainObject(row) || row.id !== replacement.id || !isPlainObject(row.keys)) return;
            var value = row.keys[replacement.shortcut];
            if (value === undefined || value === null || keyValueError(value, "key", false) !== "") return;
            var from = hyprlandKey(replacement.from).key;
            var to = replacement.to === null ? null : hyprlandKey(replacement.to).key;
            var changed = false;
            var values = [];
            (Array.isArray(value) ? value : [value]).forEach(function (key) {
                if (hyprlandKey(key).key === from) {
                    changed = true;
                    if (to !== null) values.push(to);
                } else values.push(key);
            });
            if (!changed) return;
            values = values.filter(function (key, index) {
                return values.findIndex(function (other) { return hyprlandKey(other).key === hyprlandKey(key).key; }) === index;
            });
            // Null records an unbinding. Absence would restore a default.
            row.keys[replacement.shortcut] = values.length === 0 ? null : Array.isArray(value) ? values : values[0];
            moved = true;
        });
    });
    if (config.version === undefined && !moved) return same;
    return { config: Object.assign(out, { version: CONFIG_VERSION }), migrated: true };
}

// The Glass page surfaces a plugin row's own glass choice moves to, as
// shipped `glassSettingsMigration.rows` names them.
var GLASS_ROW_SURFACES = ["launcher", "notifications"];
// The surfaces the old `appearance.glass` "on" drew glass on, every
// GlassSurface caller and Hyprland's windows, which the conversion keeps on
// (ThemeLogic.GLASS_SURFACES). Jarvis already opts in by default.
var GLASS_FORMER_REACH = ["windows", "tooltips", "flyouts", "menus", "launcher", "notifications", "dialogs", "indicators", "clipboard"];

// Version 10: the old glass switch, the windows' choice and the shipped
// plugin rows' own choices move to the Glass page's keys, and the old keys
// go. `appearance.glass` "off" turns the main switch off and keeps each
// surface's choice for when it turns on again. "on" keeps glass on every
// surface it reached, and keeps each saved surface choice it overrode, an
// off one, in `glassRememberedChoices`, which the page offers to restore.
// Absent, each saved choice moves as it stands. An absent choice stays
// absent, so a surface keeps its default; a destination already present
// wins. A source of the wrong type refuses the conversion.
function migrateGlassV10(out, migration) {
    var moved = false;
    if (out.appearance !== undefined && !isPlainObject(out.appearance))
        return { error: "glass-source-type field=appearance" };
    var appearance = isPlainObject(out.appearance) ? out.appearance : {};
    var global = appearance.glass, windows = appearance.windowGlass;
    if (global !== undefined && global !== "on" && global !== "off")
        return { error: "glass-source-type field=appearance.glass" };
    if (windows !== undefined && typeof windows !== "boolean")
        return { error: "glass-source-type field=appearance.windowGlass" };
    var surfaces = {};
    if (windows !== undefined) surfaces.windows = windows ? "on" : "off";
    if (migration !== undefined && Array.isArray(out.plugins)) {
        // The layer merge uses the last row. Remove the retired field from
        // every row without making a shadowed choice effective.
        var seen = Object.create(null);
        for (var i = out.plugins.length - 1; i >= 0; i--) {
            var row = out.plugins[i];
            if (!isPlainObject(row) || !hasOwn(migration.rows, row.id)) continue;
            var last = !hasOwn(seen, row.id);
            seen[row.id] = true;
            if (!hasOwn(row, migration.field)) continue;
            if (typeof row[migration.field] !== "boolean")
                return { error: "glass-source-type field=" + row.id + "." + migration.field };
            if (last && !hasOwn(surfaces, migration.rows[row.id])) surfaces[migration.rows[row.id]] = row[migration.field] ? "on" : "off";
            delete row[migration.field];
            moved = true;
        }
    }
    var destination = function (key) {
        if (appearance[key] !== undefined && !isPlainObject(appearance[key])) return null;
        return isPlainObject(appearance[key]) ? appearance[key] : {};
    };
    var saved = destination("glassSurfaces"), remembered = destination("glassRememberedChoices");
    if (saved === null) return { error: "glass-destination-type field=appearance.glassSurfaces" };
    if (remembered === null) return { error: "glass-destination-type field=appearance.glassRememberedChoices" };
    var chosen = {};
    if (global === "on") {
        GLASS_FORMER_REACH.forEach(function (surface) { chosen[surface] = "on"; });
        Object.keys(surfaces).forEach(function (surface) {
            if (surfaces[surface] === "off" && !hasOwn(remembered, surface)) remembered[surface] = "off";
        });
    } else {
        chosen = surfaces;
        if (global === "off" && !hasOwn(appearance, "glassEnabled")) appearance.glassEnabled = false;
    }
    Object.keys(chosen).forEach(function (surface) {
        if (!hasOwn(saved, surface)) saved[surface] = chosen[surface];
    });
    if (Object.keys(saved).length > 0) appearance.glassSurfaces = saved;
    if (Object.keys(remembered).length > 0) appearance.glassRememberedChoices = remembered;
    if (global !== undefined || windows !== undefined) {
        delete appearance.glass;
        delete appearance.windowGlass;
        moved = true;
    }
    if (Object.keys(appearance).length > 0) out.appearance = appearance;
    return { moved: moved };
}

// Version 11: in each plugins[] row of the plugin shipped
// `settingRenameV11` names, the saved `from` setting moves to `to`, its
// value mapped through `values`; a value the map leaves out moves as it
// stands. A row that already holds `to` keeps it, and the old key goes
// either way. A source that is no string refuses the conversion.
function migrateSettingRenameV11(out, rename) {
    var moved = false;
    if (rename === undefined || !Array.isArray(out.plugins)) return { moved: false };
    for (var i = 0; i < out.plugins.length; i++) {
        var row = out.plugins[i];
        if (!isPlainObject(row) || row.id !== rename.id || !hasOwn(row, rename.from)) continue;
        var value = row[rename.from];
        if (typeof value !== "string")
            return { error: "setting-rename-source-type field=" + row.id + "." + rename.from };
        if (!hasOwn(row, rename.to)) row[rename.to] = hasOwn(rename.values, value) ? rename.values[value] : value;
        delete row[rename.from];
        moved = true;
    }
    return { moved: moved };
}

// Retire the exact presets from UpdatesLogic and PackageReview.
// A saved preset bypasses the current agent's launch policy as a custom
// command. Keep intentional edits, even a single change of whitespace.
var RETIRED_REVIEW_COMMANDS = [
    "claude --model opus --effort medium",
    "claude --model opus --effort medium --permission-mode default",
    "claude --model opus --effort medium --tools Read,Glob,Grep,Write --strict-mcp-config --permission-mode dontAsk",
    "claude --model opus --effort medium --tools Read,Glob,Grep,Write --strict-mcp-config --permission-mode dontAsk --no-chrome",
    "codex -m gpt-6.1-sol -c model_reasoning_effort=medium",
    "codex -m gpt-6.1-sol -c model_reasoning_effort=medium --sandbox workspace-write --ask-for-approval on-request",
    "codex -m gpt-6.1-sol -c model_reasoning_effort=medium --sandbox workspace-write --ask-for-approval never",
    "codex -m gpt-6.1-sol -c model_reasoning_effort=medium -c default_permissions=:workspace --ask-for-approval never"
];

// Select the retained chain by the saved version, since its converters
// stamp CONFIG_VERSION. Only shipped data grants authority over a row.
// Resolve automatic voice selection before removing the mode it used.
function migrateConfig(config, shipped) {
    var same = { config: config, migrated: false };
    if (!isPlainObject(config) || (config.version !== undefined &&
            (!Number.isInteger(config.version) || config.version < 1 || config.version >= CONFIG_VERSION))) return same;
    var shortcutKeyMigrations = shipped.shortcutKeyMigrations;
    var previous = migrateShortcutKeysV5(config, shipped.packageReviewSettingsSource, shortcutKeyMigrations);
    if (previous.error !== undefined) return previous;
    var out = clone(previous.config), moved = previous.migrated;
    var migration = shipped.conversationSettingsMigration;
    if ((config.version === undefined || config.version < 6) && migration !== undefined && Array.isArray(out.plugins)) {
        for (var i = 0; i < out.plugins.length; i++) {
            var row = out.plugins[i];
            if (!isPlainObject(row) || row.id !== migration.id) continue;
            var oldMode = row[migration.mode];
            if (hasOwn(row, migration.holdToTalk) && typeof row[migration.holdToTalk] !== "boolean")
                return { config: config, migrated: false, error: "conversation-setting-type field=" + migration.holdToTalk };
            if (hasOwn(row, migration.mode)) {
                if (!hasOwn(migration.modeValues, oldMode))
                    return { config: config, migrated: false, error: "conversation-setting-value field=" + migration.mode };
                if (!hasOwn(row, migration.holdToTalk)) row[migration.holdToTalk] = migration.modeValues[oldMode];
            }
            if (row[migration.voiceProvider] === "auto") {
                var account = row[migration.voiceAccount];
                if (account !== undefined && typeof account !== "string")
                    return { config: config, migrated: false, error: "conversation-setting-type field=" + migration.voiceAccount };
                row[migration.voiceProvider] = oldMode !== "always" && typeof account === "string" && account !== "" ? "realtime" : "local";
                moved = true;
            }
            if (hasOwn(row, migration.mode)) {
                delete row[migration.mode];
                moved = true;
            }
            if (isPlainObject(row.keys) && hasOwn(row.keys, migration.retiredKey)) {
                delete row.keys[migration.retiredKey];
                moved = true;
            }
        }
    }
    if ((config.version === undefined || config.version < 7) && shortcutKeyMigrations !== undefined && Array.isArray(out.plugins)) {
        shortcutKeyMigrations.forEach(function (replacement) {
            if (replacement.targetVersion !== 7) return;
            var key = hyprlandKey(replacement.to).key;
            out.plugins.forEach(function (row) {
                if (!isPlainObject(row) || row.id !== replacement.id || !isPlainObject(row.keys)) return;
                var value = row.keys[replacement.shortcut];
                if (value === undefined || value === null || keyValueError(value, "key", false) !== "") return;
                if (value === key) return;
                row.keys[replacement.shortcut] = key;
                moved = true;
            });
        });
    }
    if (config.version === undefined || config.version < 8) {
        var widget = migrateBuiltinWidgetV8(out, shipped.builtinWidgetMigration);
        if (widget.error !== undefined) return { config: config, migrated: false, error: widget.error };
        out = widget.config;
        moved = moved || widget.migrated;
    }
    if ((config.version === undefined || config.version < 9) && shipped.defaultBarV8 !== undefined
        && isPlainObject(shipped.bar) && isPlainObject(shipped.bar.layout)
        && isDefaultBarV8(out.bar, shipped.defaultBarV8)) {
        // Keep the saved Tailscale placement, which records that the VPN
        // split must not copy source settings or disablement over it (D110).
        out.bar.layout = clone(shipped.bar.layout);
        moved = true;
    }
    if (config.version === undefined || config.version < 10) {
        var glass = migrateGlassV10(out, shipped.glassSettingsMigration);
        if (glass.error !== undefined) return { config: config, migrated: false, error: glass.error };
        moved = moved || glass.moved;
    }
    if (config.version === undefined || config.version < 11) {
        var setting = migrateSettingRenameV11(out, shipped.settingRenameV11);
        if (setting.error !== undefined) return { config: config, migrated: false, error: setting.error };
        moved = moved || setting.moved;
    }
    // The effective layer uses the last matching row, but the saved file
    // must also lose the setting from the rows that one hides.
    var removal = shipped.settingRemovalV12;
    if ((config.version === undefined || config.version < 12) && removal !== undefined && Array.isArray(out.plugins)) {
        out.plugins.forEach(function (row) {
            if (!isPlainObject(row) || row.id !== removal.id || !hasOwn(row, removal.field)) return;
            delete row[removal.field];
            moved = true;
        });
    }
    var awake = shipped.stayAwakeMigrationV13;
    if ((config.version === undefined || config.version < 13) && awake !== undefined && Array.isArray(out.plugins)) {
        out.plugins.forEach(function (row) {
            if (!isPlainObject(row) || row.id !== awake.id) return;
            if (hasOwn(row, awake.until)) {
                // Only an explicitly indefinite hold grants indefinite consent.
                if (!hasOwn(row, awake.on)) row[awake.on] = row[awake.until] === 0;
                delete row[awake.until];
                moved = true;
            }
            if (hasOwn(row, awake.minutes)) {
                delete row[awake.minutes];
                moved = true;
            }
        });
    }
    var review = isPlainObject(out.packages) ? out.packages.review : undefined;
    if ((config.version === undefined || config.version < REVIEW_COMMAND_MIGRATION_VERSION) &&
            isPlainObject(review) && RETIRED_REVIEW_COMMANDS.indexOf(review.command) !== -1) {
        delete review.command;
        moved = true;
    }
    var replacement = shipped.settingValueV15;
    if (replacement !== undefined && Array.isArray(out.plugins)) {
        out.plugins.forEach(function (row) {
            if (!isPlainObject(row) || row.id !== replacement.id || row[replacement.field] !== replacement.from) return;
            row[replacement.field] = replacement.to;
            moved = true;
        });
    }
    if (config.version === undefined && !moved) return same;
    out.version = CONFIG_VERSION;
    return { config: out, migrated: true };
}

function packageReviewError(settings) {
    if (!isPlainObject(settings)) return "packages.review must be an object";
    var keys = Object.keys(settings);
    for (var i = 0; i < keys.length; i++) {
        var key = keys[i];
        // account: the account folder the review agent runs on, "" for
        // automatic (PackageReview.reviewAccount).
        if (["enabled", "agent", "command", "account"].indexOf(key) < 0) return "packages.review has unknown field " + key;
        if (typeof settings[key] !== (key === "enabled" ? "boolean" : "string")) return "packages.review." + key + " has invalid type";
    }
    return "";
}

// The editor supplies only its review choices. All other user settings stay
// with Config, and an untouched optional preference remains absent.
function withPackageReview(config, settings) {
    var bad = packageReviewError(settings);
    if (bad !== "") return { ok: false, error: bad };
    var out = config === null ? {} : clone(config);
    out.version = CONFIG_VERSION;
    if (out.packages === undefined) out.packages = {};
    out.packages.review = clone(settings);
    return { ok: true, config: out };
}

// The configuration CONFIG with each plugin id RENAMES maps, a former id
// to the id of the bundled plugin that declares it in its manifest's
// `formerIds` (PluginLogic.formerIdClaims), replaced by the new id:
// { config, renamed }. Each plugins[] row, disabledPlugins entry and
// bar.layout entry in SECTIONS with a mapped id takes the new id; no other
// key names a renamed plugin (D108). The map comes from the scan, so the
// core names no plugin (D003). A former id stays in its manifest for as
// long as the plugin ships, which makes this the converter step D107 asks
// for without a format version. A row or entry that is not an object with
// a string id is left for configError to name. CONFIG is not changed; with
// nothing renamed it comes back as it is.
function renamePlugins(config, renames) {
    var same = { config: config, renamed: false };
    if (!isPlainObject(config) || !isPlainObject(renames) || Object.keys(renames).length === 0)
        return same;
    var out = clone(config);
    var renamed = false;
    var renamedId = function (id) {
        if (typeof id !== "string" || !hasOwn(renames, id)) return id;
        renamed = true;
        return renames[id];
    };
    var renameRows = function (list) {
        if (!Array.isArray(list)) return;
        list.forEach(function (row) {
            if (isPlainObject(row) && typeof row.id === "string") row.id = renamedId(row.id);
        });
    };
    renameRows(out.plugins);
    if (Array.isArray(out.disabledPlugins)) out.disabledPlugins = out.disabledPlugins.map(renamedId);
    var layout = isPlainObject(out.bar) && isPlainObject(out.bar.layout) ? out.bar.layout : {};
    SECTIONS.forEach(function (section) { renameRows(layout[section]); });
    return renamed ? { config: out, renamed: true } : same;
}

// Convert trusted descriptor data to a split claim. A built-in's owner
// comes from its former ID, so the migration cannot name a second source.
function builtinWidgetMigrationClaim(migration) {
    var label = "builtinWidgetMigration";
    if (!isPlainObject(migration) || Object.keys(migration).length !== 3
        || !hasOwn(migration, "formerId") || !hasOwn(migration, "to") || !hasOwn(migration, "keys"))
        return { error: label + " must hold formerId, to and keys" };
    var former = scopedName(migration.formerId);
    if (former === null || !PLUGIN_ID_PATTERN.test(former.owner))
        return { error: label + ".formerId must name a built-in as <plugin id>/<name>" };
    if (typeof migration.to !== "string" || !PLUGIN_ID_PATTERN.test(migration.to) || migration.to === former.owner)
        return { error: label + ".to must name a different plugin" };
    var keys = migration.keys;
    if (!Array.isArray(keys) || keys.length === 0 || keys.some(function (key, at) {
        return typeof key !== "string" || !SETTING_KEY_PATTERN.test(key)
            || key === "id" || key === "keys" || keys.indexOf(key) !== at;
    })) return { error: label + ".keys must list unique setting names" };
    return { from: former.owner, to: migration.to, keys: keys, settingsOnly: true };
}

function pluginReferenced(config, id) {
    var layout = isPlainObject(config.bar) && isPlainObject(config.bar.layout) ? config.bar.layout : {};
    var namesId = function (row) { return row.id === id; };
    return (config.plugins || []).some(namesId) || (config.disabledPlugins || []).indexOf(id) !== -1
        || SECTIONS.some(function (section) { return (layout[section] || []).some(namesId); });
}

// The layer merge keeps the last row for a plugin. A versioned extraction
// reads the owner's saved settings from that same row.
function lastPluginRow(rows, id) {
    for (var at = rows.length - 1; at >= 0; --at)
        if (rows[at].id === id) return rows[at];
    return undefined;
}

// A split is recorded by its target's first reference in the user file.
// BEFORE_RENAMES supplies the references for a combined migration. Copy
// from the renamed source and add a target row if the rename did not
// produce one (D110). MARK_ONLY records a split on the first write of an
// absent file without copying the new edit.
function splitPlugins(config, splits, markOnly, beforeRenames) {
    var same = { config: config, split: false };
    if (!isPlainObject(config) || !Array.isArray(splits) || splits.length === 0) return same;
    var out = clone(config), changed = false;
    var layout = isPlainObject(out.bar) && isPlainObject(out.bar.layout) ? out.bar.layout : {};
    var references = beforeRenames === undefined ? out : beforeRenames;
    splits.forEach(function (claim) {
        if (pluginReferenced(references, claim.to)) return;
        var rows = out.plugins || [], disabled = out.disabledPlugins || [];
        var existing = lastPluginRow(rows, claim.to);
        var target = existing === undefined ? { id: claim.to } : existing;
        if (!markOnly) {
            var source = claim.settingsOnly === true ? lastPluginRow(rows, claim.from)
                : rows.filter(function (row) { return row.id === claim.from; })[0];
            claim.keys.forEach(function (key) {
                if (!source || !hasOwn(source, key) || hasOwn(target, key)) return;
                target[key] = clone(source[key]);
                changed = true;
            });
            // A former built-in's rename carries its own placement and
            // disablement independently of the source plugin.
            if (claim.settingsOnly !== true) {
                if (disabled.indexOf(claim.from) !== -1 && disabled.indexOf(claim.to) === -1) {
                    disabled.push(claim.to);
                    changed = true;
                }
                SECTIONS.forEach(function (section) {
                    if (!Array.isArray(layout[section])) return;
                    var placed = [];
                    layout[section].forEach(function (row) {
                        if (row.id === claim.from) {
                            placed.push({ id: claim.to });
                            changed = true;
                        }
                        placed.push(row);
                    });
                    layout[section] = placed;
                });
            }
        }
        if (existing !== undefined) return;
        rows.push(target);
        out.plugins = rows;
        changed = true;
    });
    return changed ? { config: out, split: true } : same;
}

// Decide eligibility before renaming IDs and apply both migrations before
// publishing the user's configuration.
function migratePlugins(config, renames, splits) {
    var renamed = renamePlugins(config, renames);
    var split = splitPlugins(renamed.config, splits, false, config);
    return { config: split.config, renamed: renamed.renamed, split: split.split };
}

// Run after the retained format-7 step. Rename each saved reference and
// transfer settings before the caller advances the saved version.
function migrateBuiltinWidgetV8(config, migration) {
    var same = { config: config, migrated: false };
    if (migration === undefined) return same;
    var claim = builtinWidgetMigrationClaim(migration);
    if (claim.error !== undefined) return { config: config, migrated: false, error: claim.error };
    // Retained converters check the structure they read. The read boundary
    // judges the current format after the whole chain (D107).
    var bad = config.plugins === undefined ? "" : idRowsError(config.plugins, "plugins");
    if (bad !== "") return { config: config, migrated: false, error: bad };
    bad = config.disabledPlugins === undefined ? "" : stringListError(config.disabledPlugins, "disabledPlugins");
    if (bad !== "") return { config: config, migrated: false, error: bad };
    var layout = isPlainObject(config.bar) && isPlainObject(config.bar.layout) ? config.bar.layout : {};
    for (var s = 0; s < SECTIONS.length; s++) {
        var section = SECTIONS[s];
        if (layout[section] === undefined) continue;
        bad = idRowsError(layout[section], "bar.layout." + section);
        if (bad !== "") return { config: config, migrated: false, error: bad };
    }
    var source = lastPluginRow(config.plugins || [], claim.from);
    var savedSettings = source !== undefined && claim.keys.some(function (key) { return hasOwn(source, key); });
    if (!savedSettings && !pluginReferenced(config, migration.formerId)) return same;
    var moved = migratePlugins(config, { [migration.formerId]: claim.to }, [claim]);
    return { config: moved.config, migrated: moved.renamed || moved.split };
}

// A copied default can omit the bar id. Other bar data is a customization.
function isDefaultBarV8(bar, predecessor) {
    if (!isPlainObject(bar) || !isPlainObject(bar.layout) || (hasOwn(bar, "id") && bar.id !== predecessor.id)) return false;
    if (Object.keys(bar).some(function (key) { return key !== "id" && key !== "layout"; })
        || Object.keys(bar.layout).length !== SECTIONS.length) return false;
    return SECTIONS.every(function (section) {
        var entries = bar.layout[section];
        var ids = predecessor.layout[section];
        return Array.isArray(entries) && entries.length === ids.length && entries.every(function (entry, index) {
            return isPlainObject(entry) && Object.keys(entry).length === 1 && entry.id === ids[index];
        });
    });
}

// Merge the shipped defaults with the user file. Every top-level key in the
// user file replaces the shipped key whole, except `plugins`, whose entries
// merge by id with the user entry winning, and `disabledPlugins`, which is
// the user list when present. A shipped plugin entry the user file does not
// name still applies, which is the point of keeping two layers.
function effectiveConfig(shipped, user) {
    var out = clone(shipped);
    if (!isPlainObject(user))
        return out;
    Object.keys(user).forEach(function (key) {
        if (key === "plugins") {
            var byId = {};
            var order = [];
            (Array.isArray(out.plugins) ? out.plugins : []).forEach(function (entry) {
                byId[entry.id] = entry;
                order.push(entry.id);
            });
            user.plugins.forEach(function (entry) {
                if (!hasOwn(byId, entry.id)) order.push(entry.id);
                byId[entry.id] = entry;
            });
            out.plugins = order.map(function (id) { return byId[id]; });
        } else {
            out[key] = clone(user[key]);
        }
    });
    return out;
}

// A Hyprland key written `MOD+MOD+KEY`, such as `SUPER+SPACE`, normalised:
// { ok: true, key } with keysyms upper case, `code:<uint32>` lower case,
// the modifiers in
// HYPRLAND_MODIFIERS order, each once, and the key name last, joined by
// `+`; or { ok: false, error }. A manifest's bind and a shell.json `keys`
// entry both pass through here, so two spellings of one key compare equal.
function hyprlandKey(text) {
    if (typeof text !== "string")
        return { ok: false, error: "must be a string such as SUPER+SPACE" };
    var parts = text.split("+").map(function (part) { return part.trim().toUpperCase(); });
    if (parts.some(function (part) { return part.length === 0; }))
        return { ok: false, error: "has an empty part: " + JSON.stringify(text) };
    var name = parts[parts.length - 1];
    if (HYPRLAND_MODIFIERS.indexOf(name) !== -1)
        return { ok: false, error: "ends in the modifier " + name + " and names no key" };
    if (/^CODE:[0-9]+$/.test(name) && Number(name.slice(5)) <= 4294967295)
        name = "code:" + String(Number(name.slice(5)));
    else if (!HYPRLAND_KEY_NAME.test(name))
        return { ok: false, error: "names no key: " + JSON.stringify(name) };
    var mods = parts.slice(0, -1);
    for (var i = 0; i < mods.length; i++) {
        if (HYPRLAND_MODIFIERS.indexOf(mods[i]) === -1)
            return { ok: false, error: "has the unknown modifier " + JSON.stringify(mods[i]) + ", want one of " + HYPRLAND_MODIFIERS.join(", ") };
        if (mods.indexOf(mods[i]) !== i)
            return { ok: false, error: "repeats the modifier " + mods[i] };
    }
    var ordered = HYPRLAND_MODIFIERS.filter(function (mod) { return mods.indexOf(mod) !== -1; });
    return { ok: true, key: ordered.concat([name]).join("+") };
}

function keyValueError(value, at, tap) {
    var values = Array.isArray(value) ? value : [value];
    if (Array.isArray(value) && value.length === 0)
        return at + " must not be an empty list";
    var seen = Object.create(null);
    for (var i = 0; i < values.length; i++) {
        var itemAt = Array.isArray(value) ? at + "." + i : at;
        var key = hyprlandKey(values[i]);
        if (!key.ok)
            return itemAt + " " + key.error;
        if (seen[key.key] !== undefined)
            return itemAt + " repeats " + key.key;
        if (tap === true && keyHasModifiers(key.key))
            return itemAt + " tap-lone-key";
        seen[key.key] = true;
    }
    return "";
}

// The first defect of a plugins row's `keys`, or "": an object whose names
// are shortcut names and whose values are keys hyprlandKey accepts, a
// non-empty list of those keys, or null for a shortcut the user unbinds. A
// name the plugin binds nothing under is no defect here; the Hyprland layer
// reports it (PluginLogic.hyprlandSection).
function keysError(keys, at) {
    if (!isPlainObject(keys))
        return at + " must be an object";
    var names = Object.keys(keys);
    for (var i = 0; i < names.length; i++) {
        if (!NAME_PATTERN.test(names[i]))
            return at + "." + names[i] + " is not a shortcut name";
        if (keys[names[i]] === null)
            continue;
        var bad = keyValueError(keys[names[i]], at + "." + names[i], false);
        if (bad !== "")
            return bad;
    }
    return "";
}

function keyHasModifiers(key) {
    return typeof key === "string" && key.indexOf("+") !== -1;
}
