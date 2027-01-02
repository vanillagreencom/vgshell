.pragma library
.import qs.Commons 1.0 as Commons

var Setup = Commons.SetupState;
var SettingValues = Commons.SettingValues;
// The line an unreported step draws while its plugin is on and starting.
var CHECKING_LINE = Setup.CHECKING_LINE;
// The group of the extras that serve no setting and name no group, last on
// the page.
var EXTRAS_TITLE = "Extras";

// A sole group needs its title only when it adds meaning.
function shortGroupTitle(title, groups, meaningful) {
    return groups === 1 && !meaningful ? "" : title;
}
// The rows Settings draws beside its fields, of STATUS and REQUIREMENTS,
// each { slot, key, kind, setting, group }: KEY the page reference's key
// of the row and KIND `keys`, a stored key list, `step`, a required step
// whose choice the user can change after it is done (`settings`) or an
// optional one, or `tool`, an optional tool that is missing, which leaves
// once it is installed, since nothing is left to set. SETTING is the field
// the row stands under, "" for none, and GROUP then the group it stands
// in: its own, else Extras (PluginLogic.pagePlacementError).
function besideRows(status, requirements, row, plugins) {
    var place = function (kind, key, entry) {
        // A pane takes the setting. The plugin still owns its setup actions
        // and tools, so a row losing its anchor stands in Extras.
        var moved = row !== undefined && entry.setting !== "" && settingPage(row, entry.setting, plugins) !== "";
        var setting = moved ? "" : entry.setting;
        return { slot: kind + " " + key, key: key, kind: kind, setting: setting, group: setting !== "" ? "" : entry.group === "" ? EXTRAS_TITLE : entry.group };
    };
    var rows = [];
    status.forEach(function (entry) {
        if (entry.placement === "settings") rows.push(place("keys", entry.key, entry));
        else if (entry.setup === "optional" || entry.setup === "required" && entry.settings) rows.push(place("step", entry.key, entry));
    });
    Setup.toolGroup(requirements, true).filter(Setup.requirementApplies).forEach(function (tool) { rows.push(place("tool", Setup.toolKey(tool.name), tool)); });
    return rows;
}
// An installed, enabled pane with a holder takes its fields. Otherwise
// their plugin keeps the editors available.
function settingPage(row, key, plugins) {
    if (row === null || !Object.prototype.hasOwnProperty.call(row.schema, key)) return "";
    var id = row.schema[key].page;
    if (id === undefined) return "";
    var target = plugins.find(function (plugin) { return plugin.id === id && plugin.enabled && plugin.paneHolder; });
    if (!target) return "";
    if (row.id === id || !target.capabilities || !target.capabilities.includes("idleSettings")) return id;

    // A borrowed stage and its companion settings travel together. A
    // competing owner can replace the stage without owning these keys.
    var stage = row.fieldRows.find(function (field) {
        return !field.reference && field.idleStage !== "" && row.schema[field.key].page === id;
    });
    if (!stage) return id;
    var editor = target.idleFields.find(function (field) { return field.stage === stage.idleStage; });
    if (!editor || editor.plugin !== row.id || editor.setting !== stage.key) return "";
    return key === stage.key || editor.reason === "" ? id : "";
}

// A pane's settings link can still name a plugin-only step, tool or key.
function ownPageRow(row, key) {
    return key !== "" && !Object.prototype.hasOwnProperty.call(row.schema, key);
}
// What a step's row on Settings draws of ENTRY for PLUGIN, the page's
// { enabled, startState, ... }, as statusView: its published state, a chip
// only while it needs the user, with the hint that says what it adds, or,
// while the plugin checks or could not start, that alone.
function stepView(entry, timeText, plugin, requirements) {
    var view = statusView(entry, timeText);
    if (entry === null) return view;
    var reading = Setup.stepReading(entry, plugin, requirements);
    var held = plugin.enabled && (reading === "checking" || plugin.startState === "failed");
    if (!plugin.enabled || held) Object.assign(view, { tone: "", lines: [], muted: true, text: !held ? "" : reading === "checking" ? CHECKING_LINE : "Not available" });
    if (held) Object.assign(view, { hint: "", link: null });
    else if (reading === "unavailable") {
        view.hint = Setup.explanation(entry, plugin, requirements, reading);
        view.tone = "";
        view.text = "";
    } else if (entry.setup === "optional" && entry.type === "state" && entry.tone === "info"
            && entry.action !== null && entry.action.offered && entry.value.hint === undefined) {
        // An optional setup offer with no separate explanation stands alone.
        view.text = "";
    }
    return view;
}
// The actions a line of ENTRY offers for PLUGIN with REQUIREMENTS, the
// plugin's: { action, aside }. While off, a declared action keeps its
// label and gives a reason. An action selected by a report needs that report.
function lineButtons(entry, plugin, requirements) {
    if (entry !== null && !plugin.enabled) {
        var locked = function (action) {
            return action === null || action.label === "" ? null : Setup.lineButton("status", entry.key + " " + action.label, action.label,
                { icon: action.icon, tone: action.tone, enabled: false });
        };
        return { action: locked(entry.action), aside: locked(entry.aside) };
    }
    var live = entry !== null && plugin.enabled && plugin.startState === "running";
    return { action: live ? Setup.stepButton(entry, requirements) : null, aside: live ? Setup.asideButton(entry) : null };
}
// What an optional tool's row draws of requirement ROW with FAILURE, the
// plugin's failed install or null: { hint, error, output, button }. A
// failed install says so here alone, with Try again, since an extra never
// needs attention; a tool this computer cannot have offers nothing.
function toolView(row, failure) {
    var failed = Setup.failedBy(row, failure);
    return { hint: Setup.installable(row) ? row.purpose : row.reason, error: failed ? Setup.failureText(failure) : "", output: failed ? failure.lines.slice() : [],
        button: failed ? Setup.retryButton([row]) : Setup.installable(row) ? Setup.installButton([row]) : null };
}
// The status rows Details draws as readings, by the one placement
// PluginLogic.statusPlacement gives each row. One the plugin has published
// nothing for reads nothing, so it stands only while its first reading is
// sure to come (statusView).
function detailEntries(status, plugin) {
    return status.filter(function (entry) { return entry.placement === "details" && (entry.report === "reported" || awaited(entry, plugin)); });
}
// Whether unreported ENTRY waits on the core's first system probe while
// PLUGIN is on and started: the plugin publishes it once that probe ends.
// It may leave any other entry unpublished for good.
function awaited(entry, plugin) {
    return entry.report !== "reported" && entry.systemStep && plugin.enabled && plugin.startState !== "failed";
}
// The `rows` entries of STATUS the tab TAB, Settings or Details,
// draws as sections of their own, in manifest order (PluginLogic.statusRows
// `tab`).
function rowsEntries(status, tab) {
    return status.filter(function (entry) { return entry.placement === "rows" && entry.tab === tab; });
}
// What Details' one closed Tools row draws of REQUIREMENTS: { tools, text },
// the tools the page speaks of, every one but a request-only one, those
// that lack first, each group in manifest order, and how many are there.
function toolsView(requirements) {
    var tools = Setup.passiveTools(requirements);
    var lacking = tools.filter(Setup.requirementApplies);
    var installed = tools.filter(function (row) { return lacking.indexOf(row) === -1; });
    return { tools: lacking.concat(installed), text: installed.length + " of " + tools.length + " installed" };
}
// The word a tool's state reads as in that list, plain text.
var TOOL_WORDS = { present: "Installed", missing: "Not installed", outdated: "Outdated", "unavailable-architecture": "Not available" };
// The command the core reads and stores a plugin's keys with
// (PluginLogic.secretRequest).
var KEY_TOOL = "secret-tool";
// The key of KEY_TOOL's own row while REQUIREMENTS, the plugin's, read it
// missing, else "" while it is present or the plugin declares none.
function keyToolRow(requirements) {
    return requirements.some(function (row) { return row.name === KEY_TOOL && row.state === "missing"; }) ? Setup.toolKey(KEY_TOOL) : "";
}
function offReason(name) { return "Turn on " + name + " first"; }
// The listed screens TUIS that NAMES holds, as buttons: disabled while
// PLUGIN is off, with the reason.
function screenButtons(tuis, names, plugin) {
    return tuis.filter(function (tui) { return names.indexOf(tui.name) !== -1; }).map(function (tui) {
        return Setup.lineButton("tui", tui.name + " " + tui.label + " " + plugin.enabled, tui.label, { name: tui.name, enabled: plugin.enabled, reason: plugin.enabled ? "" : offReason(plugin.name) });
    });
}
// The listed screens a page draws apart from its status entries: PLACE
// "Settings", a configuration screen's More settings link, or "Details", a
// task, each one no status entry declares.
function freeScreens(tuis, status, place, plugin) {
    var declared = [];
    status.forEach(function (entry) { declared = declared.concat(entry.declaredTuis); });
    return screenButtons(tuis, tuis.filter(function (tui) {
        return declared.indexOf(tui.name) === -1 && (place === "Settings" ? tui.settings : !tui.settings);
    }).map(function (tui) { return tui.name; }), plugin);
}
// Why BUTTONS take no press, "" while they do: they all take none while
// their plugin is off, for one reason (screenButtons).
function withheldHint(buttons) {
    var held = buttons.filter(function (button) { return !button.enabled; });
    return held.length === 0 ? "" : held[0].reason;
}

// TONE as a chip draws it: a tag marks a problem, never good news.
function problemChip(tone) { return tone === "warning" || tone === "danger" ? tone : ""; }
// The words a `presence` value reads as on the page.
var PRESENCE_WORDS = { present: "Found", absent: "Not found", locked: "Locked", unavailable: "Unavailable", unsafe: "Not safe", "signed-out": "Signed out" };

// What a row action does to its row: the action's verb, its first word,
// then ROW, the row's name (rowName), then the rest of the action's label,
// "Remove Work from Jarvis" for Remove from Jarvis on the row Work. It names
// the row's cross and, with a question mark, is the question the action asks.
function actionName(label, row) {
    var space = label.indexOf(" ");
    return space === -1 ? label + " " + row : label.slice(0, space) + " " + row + label.slice(space);
}

// What an action calls ROW: its label, or for a row that says so its label
// and its secondary line as one sentence, "Run any command in /home/me".
function rowName(row) {
    return row.namedBySecondary ? row.label + " " + row.secondary.charAt(0).toLowerCase() + row.secondary.slice(1) : row.label;
}

// What a page draws of ENTRY, a `rows` entry of PluginLogic.statusRows, for
// PLUGIN, { enabled, name }: { rows, add, addIcon, text }. ROWS are its published
// rows as EntryList takes them: the row's id as KEY, its label, state,
// secondary line and folder, and its row actions, each { kind, key, name,
// text, iconName, confirm, question, row, action } (KIND `row`, ROW the
// row's id, ACTION the action's own name, NAME what it does to the row,
// actionName), in its own order. A danger action with no mark of its own
// removes the row it stands on: the last is the row's `remove`, any other
// stands in its `menu`. Every other action is in `actions`. One that
// declares `confirm` carries the row's sentence for it as QUESTION. An
// action that opens a terminal asks its question there.
// ADD is the entry's action on the whole list, such as Add, once the list
// is reported and while the plugin is on, with ADD_ICON the mark of its row:
// a plus for one that adds and a glass for one that looks for its rows. The
// title row's switch turns a plugin on. TEXT is "<name> is off" while the plugin is off, "Not
// known yet" while the list is not reported, "None yet" while it is empty
// and nothing can be added here, else "": an add row says so by itself.
function rowsView(entry, plugin) {
    var add = plugin.enabled ? Setup.stepButton(entry, []) : null;
    var addIcon = add !== null && /^Add /.test(add.label) ? "plus" : "search";
    if (!plugin.enabled) return { rows: [], add: null, addIcon: addIcon, text: plugin.name + " is off" };
    if (entry.report !== "reported") return { rows: [], add: add, addIcon: addIcon, text: "Not known yet" };
    return {
        rows: entry.value.map(function (row) {
            var buttons = [];
            var removing = [];
            row.actions.forEach(function (action) {
                var removes = action.tone === "danger" && action.icon === "";
                (removes ? removing : buttons).push({ kind: "row", key: action.name, action: action.name, row: row.id, name: actionName(action.label, rowName(row)),
                    text: action.label, iconName: removes ? "trash" : action.icon, confirm: action.confirm, question: action.question });
            });
            return { key: row.id, text: row.label, iconName: entry.icon, status: row.state, statusTone: row.tone, detail: row.secondary, folder: row.folder,
                opens: row.folder !== "", actions: buttons, menu: removing.slice(0, -1), remove: removing.length === 0 ? null : removing[removing.length - 1] };
        }),
        add: add,
        addIcon: addIcon,
        text: entry.value.length === 0 && add === null ? "None yet" : ""
    };
}

// VALUE of a list item's field SPEC as its editor reads it, with CHOICES
// its select's model: "" for an unset value and for an off switch, whose
// label alone says that it is on. A stored id is never the text: a value no
// choice holds reads only where the user can type it.
function fieldText(spec, value, choices) {
    if (spec.type === "boolean") return value === true ? spec.label : "";
    if (value === "" || value === undefined) return "";
    var held = (choices || spec.options || []).find(function (choice) { return choice.value === value; });
    if (held !== undefined) return held.label;
    var preset = SettingValues.presetIndex(spec, value);
    if (preset !== -1) return SettingValues.presetText(spec, spec.presets[preset], String);
    if (spec.type === "number") return spec.label + " " + (spec.unit === undefined ? value : SettingValues.quantityText(value, spec.unit));
    return spec.optionsFrom === undefined || spec.allowCustom === true ? String(value) : "";
}
// The text the field SPEC of a list item declares for its own unset value,
// its placeholder or its preset, "" for none.
function unsetText(spec) {
    if (spec.placeholder !== undefined) return spec.placeholder;
    var preset = SettingValues.presetIndex(spec, "");
    return preset === -1 ? "" : SettingValues.presetText(spec, spec.presets[preset], String);
}
// ITEM of the `list` schema entry SPEC as an EntryList entry, CHOICES its
// { field: select model }, with the item itself as `item`. The entry's
// `summary` names the fields a closed item reads, in order, its first field
// alone without one. The first text field of them with a value names the
// item, since an enum always holds one, and `secondary` holds those after
// it, each its value or its own text for none. An item with no such value
// is named by its first field's text for none. One that still holds a new
// item's values goes with no question, since nothing of the user's goes
// with it.
function listItem(spec, item, choices) {
    var fields = Object.keys(spec.items);
    var text = function (field) { return fieldText(spec.items[field], item[field], choices[field]); };
    var read = spec.summary || [fields[0]];
    var filled = read.find(function (field) { return spec.items[field].type === "string" && text(field) !== ""; });
    var named = filled || fields[0];
    var name = text(named);
    var blank = fields.every(function (field) { return item[field] === spec.defaults[field]; });
    return { key: item.name, item: item, text: name || unsetText(spec.items[named]) || "Not set",
        secondary: read.slice(read.indexOf(named) + 1)
            .map(function (field) { return text(field) || unsetText(spec.items[field]); }).filter(function (part) { return part !== ""; }).join(", "),
        remove: { key: "remove", text: "Remove", name: "Remove " + (name || "this " + (spec.noun || "entry")), confirm: !blank, question: "" } };
}

// What a page draws of ENTRY, one row of PluginLogic.statusRows, or null
// for a row whose entry left the manager row: { label, hint, info, link,
// tone, text, lines, muted, items }, `link` the words of the hint that
// open an address, { text, url } or null, `tone` that of the value's chip,
// "" for plain text, since a chip marks a value the user must act on and
// nothing else, `lines` a state's further lines and `items` a presence
// list's items with the `key` each keeps across writes (itemsKeyed).
// TIME_TEXT spells a `time` value for people. An entry the plugin has not
// published reads that it is checked: the page draws one only while its
// first reading is sure to come (detailEntries, stepView).
function statusView(entry, timeText) {
    if (entry === null) return { label: "", hint: "", info: "", link: null, tone: "", text: "", lines: [], muted: true, items: [], plainState: false };
    var out = { label: entry.label, hint: entry.hint, info: entry.info, link: entry.link, tone: "", text: CHECKING_LINE, lines: [], muted: true, items: [], plainState: false };
    if (entry.report !== "reported") return out;
    out.muted = false;
    out.tone = problemChip(entry.tone);
    switch (entry.type) {
    case "presence": out.text = PRESENCE_WORDS[entry.value]; return out;
    case "presenceList":
        out.items = itemsKeyed(entry.value);
        out.text = entry.value.length === 0 ? "None found" : "";
        out.muted = true;
        return out;
    case "state":
        out.text = entry.value.text;
        out.plainState = out.tone === "";
        if (entry.value.lines !== undefined) out.lines = entry.value.lines;
        return out;
    case "text": out.text = entry.value; return out;
    case "count": out.text = String(entry.value); return out;
    case "time": out.text = timeText(entry.value); return out;
    }
    console.error("Steps: no rule for status type " + JSON.stringify(entry.type));
    out.text = "";
    return out;
}

// What a stored key reads as beside its masked field on Settings, plain
// text that says what the key store holds and never that the key works,
// and the sentence under it, after the key's hint (hintOf), for a
// presence that has one, of what the user can do, for PLUGIN,
// { id, name, keyTool }, `keyTool` its
// keyToolRow. An unavailable key names the missing KEY_TOOL and links the
// row that installs it, since turning the plugin off and on reads the
// keys no better while it is missing. An absent key reads nothing: its Add
// key says it.
var KEY_WORDS = { present: "Saved", absent: "", locked: "Keyring locked", unavailable: "Keyring unavailable", unsafe: Setup.UNSAFE_KEY, "signed-out": "Signed out" };
function keyNote(value, plugin) {
    if (value === "locked") return "Saving may ask you to unlock your keyring";
    if (value === "unavailable" && plugin.keyTool !== "") return "[Install " + KEY_TOOL + "](page:" + plugin.id + "/Settings/" + plugin.keyTool + ") so that VGS can read this key";
    if (value === "unavailable") return "Restore the keyring, then turn " + plugin.name + " off and on to read its keys again";
    return "";
}
// What a line draws of ITEM's presence, one item of a presence list:
// { tone, text }, its chip while it needs the user (problemChip), or
// neither for a secret nothing is stored for, whose line offers Add key.
function itemView(item) {
    if (item.access === "connect" && item.value === "absent") return { tone: "", text: "" };
    return { tone: problemChip(item.tone), text: PRESENCE_WORDS[item.value] };
}

// What a stored key beside its Settings field draws of ITEM's presence,
// with no chip (docs/architecture/design-system.md § Settings pages):
// { tone, text, danger, note }, KEY_WORDS as plain text, `danger`
// for a key another user can read, and `note`, keyNote's sentence for
// PLUGIN; `tone` is "" as itemView's shape has it.
function keyView(item, plugin) {
    return { tone: "", text: KEY_WORDS[item.value], danger: item.value === "unsafe", note: keyNote(item.value, plugin) };
}

// What a key's line reads in its value's place while its own write runs,
// by the write's verb.
var WRITE_WORDS = { store: "Saving\u2026", clear: "Removing\u2026" };

// What a stored key list beside its Settings field draws of ENTRY, a
// `presenceList` row of PluginLogic.statusRows, for PLUGIN, { enabled,
// name, error, failed }: { items, note }. The list draws no head of its
// own there, since its field's label names what the keys are for: ITEMS,
// its published items keyed (itemsKeyed), each line with its own label,
// and NOTE, the one sentence the list reads in their place while it has
// none, attached under the field: while the plugin is off, that turning it
// on lists them; while it could not start, why; while it is starting, that
// it is finding them; and once it lists none, the entry's hint, which says
// how keys come to be listed, or "None found" for an entry without one.
// A disabled setting with its own hint already explains the empty list.
// An item without a hint or an info of its own reads the entry's, which
// explain each key of a list whose head is not drawn. No published item is
// drawn while the plugin is off.
function keyListView(entry, plugin, hasFieldHint) {
    if (!plugin.enabled) return { items: [], note: "Turn on " + plugin.name + " to see " + entry.label };
    if (entry.report !== "reported") return { items: [], note: plugin.startState === "failed" ? plugin.failureExplanation : "Finding " + entry.label + "\u2026" };
    if (entry.value.length === 0) {
        // The setting already explains the empty list while its switch is off.
        if (hasFieldHint) return { items: [], note: "" };
        return { items: [], note: entry.hint !== "" ? entry.hint : "None found" };
    }
    return { items: itemsKeyed(entry.value).map(function (item) {
        return Object.assign({}, item, { hint: item.hint !== "" ? item.hint : entry.hint, info: item.info !== "" ? item.info : entry.info });
    }), note: "" };
}

// ITEMS, a presence list's, each with the `key` a line keeps across
// writes, so a status write elsewhere, which hands the page new objects,
// keeps each line's delegate, an open masked field and what it holds with
// it: its secret's account, else its label, with its count among earlier
// equal names after a second one.
function itemsKeyed(items) {
    var seen = Object.create(null);
    return items.map(function (item) {
        var name = item.secret !== "" ? "secret " + item.secret : "label " + item.label;
        seen[name] = (seen[name] || 0) + 1;
        return Object.assign({ key: seen[name] === 1 ? name : name + " " + seen[name] }, item);
    });
}
