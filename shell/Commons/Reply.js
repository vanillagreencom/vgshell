.pragma library
.import "SettingValues.js" as SettingValues
.import "PageReference.js" as PageReference

// The one judge of a manager or surface reply: `ok`, or `ok <detail>` such
// as `ok hidden=<ids>`, is success; every other reply is a refusal to show.
function isOk(reply) {
    return reply === "ok" || reply.indexOf("ok ") === 0;
}

// The attended release in vgshell-system checks both firewall tables.
// A lost presenter carries no evidence of the final state.
function killSwitchResult(end) {
    switch (end && end.reason === null ? end.code : null) {
    case 0: return { tone: "info", text: "The VPN kill switch was turned off." };
    case 10: return { tone: "danger", text: "The VPN kill switch is still on. Try again." };
    case 12: return { tone: "warning", text: "The block is off now. VGS could not save the change, so the block can return. Try again to save it." };
    case 13: return { tone: "info", text: "No change was made." };
    case 14: return { tone: "warning", text: "Use the account that set up the VPN kill switch to turn it off." };
    case 15: return { tone: "warning", text: "VGS could not confirm who can turn off the VPN kill switch. See the VPN guide under Kill switch." };
    default: return { tone: "warning", text: "VGS could not tell whether the VPN kill switch is off. Try again." };
    }
}

// The editor resolves paths under the configuration home. The path in a
// refusal is diagnostic only, including when it names a different file.
var settingsFile = Object.freeze({
    message: "Not saved. Your settings file has an error, so VGS keeps the last working settings.",
    action: "Open settings file",
    path: "vgshell/shell.json"
});

function settingsFileError(state) {
    return state === "malformed" || state === "unparseable";
}

function settingsFileRefusal(reply) {
    const match = /^refused: user-config=([^ ]+)(?: |$)/.exec(reply);
    return match !== null && settingsFileError(match[1]);
}

function settingsFileReference() {
    return PageReference.parse(PageReference.fileReference(settingsFile.action, settingsFile.path));
}

function settingsFileOpenProblem(reply) {
    if (isOk(reply)) return "";
    if (/^refused: tui=core\/edit reason=busy-other$/.test(reply)) return "Close the other editor window and try again.";
    if (/^refused: file=.* reason=missing$/.test(reply)) return "VGS could not find the settings file. Try saving the setting again.";
    if (/^refused: file=.* reason=unreadable$/.test(reply)) return "VGS could not read the settings file. Try again.";
    return "VGS could not open the settings file. It could not tell why. Try again.";
}

// Keep a rejected edit with its field. Only the two damaged-file replies
// offer the editor, and its path comes from the shared reference above.
function saveRefusal(key, reply) {
    return isOk(reply) ? null : {
        key: key, message: line(reply), action: settingsFileRefusal(reply) ? settingsFile.action : ""
    };
}

function openSettingsFile(surfaces, save, done) {
    const file = settingsFileReference();
    const finish = answer => {
        const error = settingsFileOpenProblem(answer);
        done({ key: save.key, message: settingsFile.message + (error === "" ? "" : "\n" + error), action: save.action });
    };
    const answer = surfaces.openPage(file.page, file.tab, finish);
    if (!isOk(answer)) finish(answer);
}

// Display only. Plugins, Config and PluginLogic keep their reply contracts;
// Registry keeps build failures and launcher row conflicts, and
// HyprlandLayer keeps shortcut problems.
var MESSAGES = [
    [/^unknown: /, "This plugin is no longer available. Close Plugins and open it again."],
    [/^refused: user-config=pending(?: |$)/, "VGS is loading your settings. Try again shortly."],
    [/^refused: user-config=unreadable(?: |$)/, "VGS could not read your settings file, shell.json. Try again."],
    [/^refused: user-config=newer(?: |$)/, "Your settings need a newer version of VGS. Update VGS and try again."],
    [/^refused: user-config=migration-blocked(?: |$)/, "VGS could not save a backup before updating your settings. Try again."],
    [/^refused: user-config=unwritable(?: |$)/, "VGS could not save this change to the settings file. It could not tell why. Try again."],
    [/^refused: disabled=\S+$|^refused: (?:action|secret|placed|tui)=\S+ reason=disabled$/, "Turn on this plugin first."],
    [/^refused: bundled=\S+$/, "This plugin is included with VGS. Update VGS to update it, or turn it off to stop it."],
    [/^refused: setting=\S+ undeclared$|^refused: appearance=\S+ unknown$/, "This setting is no longer available. Close Plugins and open it again."],
    [/^refused: setting=\S+ want=number$/, "Enter a number."],
    [/^refused: setting=\S+ want=string$/, "Enter text for this setting."],
    [/^refused: setting=\S+ want=boolean$|^refused: (?:motion|glassEnabled)=.* want=boolean$/, "Use the switch to change this setting."],
    [/^refused: setting=\S+ want=list$/, "The list is invalid. Check the entries and try again."],
    [/^refused: setting=\S+ want=object$/, "This setting has an invalid value. Try again."],
    [/^refused: setting=\S+ want=null$/, "Clear the value for this setting."],
    [/^refused: setting=\S+ want=color-code$/, "Type a color such as #3366FF."],
    [/^refused: setting=\S+ item=\d+ name=.* want=unique$/, "This name is already in use. Choose a different name."],
    [/^refused: setting=\S+ item=\d+ want=name$/, "Choose a valid name for this entry."],
    [/^refused: setting=\S+ item=\d+ field=\S+ missing$/, "A value is missing. Complete the entry and try again."],
    [/^refused: setting=\S+ item=\d+ field=\S+ undeclared$/, "This entry has an unsupported field. Add the entry again."],
    [/^refused: setting=\S+ item=\d+ (?:field=\S+ )?want=(?:object|string|number|boolean|color-code|one-of-presets|one-of:.+|at-least:\S+|at-most:\S+|datetime-format reason=\S+)$/, "A value is invalid. Check the entry and try again."],
    [/^refused: setting=\S+ want=(?:one-of-presets|one-of:.+)$/, "Choose a value from the list."],
    [/^refused: setting=\S+ want=datetime-format reason=(?:empty|multiline|too-long|unclosed-quote|no-field)$/, "The date or time format is invalid. Change the format."],
    [/^refused: setting=\S+ want=at-least:(-?\d+(?:\.\d+)?(?:e[+-]?\d+)?)$/, function (match) { return "Use a value of at least " + match[1] + "."; }],
    [/^refused: setting=\S+ want=at-most:(-?\d+(?:\.\d+)?(?:e[+-]?\d+)?)$/, function (match) { return "Use a value of at most " + match[1] + "."; }],
    // ThemeLogic.appearanceRefusal includes the rejected JSON value.
    // Only the numeric bounds belong in the display text.
    [/^refused: (?:interfaceFont|terminalFont)=.* want=family$/, "Choose a font from the list."],
    [/^refused: (?:windowRadius|borderWidth|controlRadius)=.* want=whole (\d+)\.\.(\d+)(?:\|hyprland)?$/, function (match) { return "Use a whole number from " + match[1] + " to " + match[2] + "."; }],
    [/^refused: motionSpeed=.* want=(\d+(?:\.\d+)?)\.\.(\d+(?:\.\d+)?)$/, function (match) { return "Use a number from " + match[1] + " to " + match[2] + "."; }],
    [/^refused: (?:windowAnimations|windowGlow)=.* want=true$/, "Turn this on or use the system setting."],
    [/^refused: (?:cardShape|glassStyle|motionStyle)=.* want=\S+\|\S+$/, "Choose a value from the list."],
    [/^refused: (?:glassSurfaces|glassRememberedChoices)=.* want=\{.*: on\|off\}$/, "The glass settings include an invalid choice. Try again."],
    [/^refused: sound=\S+ reason=undeclared$/, "This sound is no longer available. Close Sounds and open it again."],
    [/^refused: sound=\S+ reason=value$|^refused: feedback=.* reason=value$/, "Choose a sound from the list."],
    [/^refused: sound=\S+ reason=unheld$/, "The plugin is unavailable. Open it and try again."],
    [/^refused: feedback=.* reason=voxtype-missing$/, "Voice needs voxtype for dictation. Install it in Voice and try again."],
    [/^refused: (?:setting|user-config|appearance|sound|feedback)=/, "VGS could not save this setting. It could not tell why. Try again."],
    [/^refused: key=\S+ undeclared$/, "This shortcut is no longer available. Close Plugins and open it again."],
    [/^refused: key=\S+ (?:want=string-or-null|must be a string such as SUPER\+SPACE)$/, "Select the shortcut field and press its new keys."],
    [/^refused: key=\S+ (?:has an empty part: .+|ends in the modifier .+ and names no key|names no key: .+)$/, "The shortcut needs a key. Select the field and press its new keys."],
    [/^refused: key=\S+ has the unknown modifier .+, want one of .+$/, "VGS could not use this shortcut. Select the field and press its new keys."],
    [/^refused: key=\S+ repeats the modifier \S+$/, "The shortcut repeats a key. Select the field and press its new keys."],
    [/^refused: placed=\S+ reason=no-bar-widget$/, "This plugin has no bar item."],
    [/^refused: action=\S+ reason=undeclared$|^refused: tui=\S+ reason=(?:undeclared|args)$/, "This action is no longer available. Close Plugins and open it again."],
    [/^refused: action=\S+ reason=not-offered$/, "This setup step is not needed now."],
    [/^refused: action=\S+ reason=row-changed$/, "This row has changed. Check the list and try again."],
    [/^refused: tui=\S+ reason=busy-other$/, "Finish the open window first, then try again."],
    [/^refused: requirements=\S+ reason=satisfied$/, "All tools are installed."],
    [/^refused: notices=full limit=\d+$/, "Close an open setup notice and try again."],
    [/^refused: tui=\S+ reason=launcher-missing$/, "The setup window could not open. VGS is missing its terminal launcher, xdg-terminal-exec. Reinstall VGS to restore it."],
    [/^refused: tui=core\/ssh reason=focus-(?:unread|none|ambiguous|failed|unconfirmed)$/, "The session opened in your existing terminal. VGS could not confirm keyboard focus there. Select that terminal before typing."],
    [/^refused: tui=core\/ssh reason=launcher-failed$/, "VGS could not open your terminal. Try again."],
    [/^refused: tui=core\/ssh reason=launcher-reply$/, "VGS could not confirm whether the SSH session opened. Check your terminal before trying again."],
    [/^refused: secret=\S+ reason=busy$/, "VGS is saving another account. Try again shortly."],
    [/^refused: secret=\S+ reason=(?:undeclared|unlisted)$/, "This account is no longer available. Close Plugins and open it again."],
    [/^refused: secret=\S+ reason=not-offered$/, "This account has changed. Close Plugins and open it again."],
    [/^refused: secret=\S+ reason=value$/, "Enter a key on one line with at most 4096 characters."],
    [/^refused: secret write failed start-failed$/, "VGS could not open the key store. Try again."],
    [/^refused: secret write failed exit=-?\d+$/, "VGS could not change the saved account. Try again."],
    [/^refused: secret write failed locked$/, "The key store is locked. Unlock it and try again."],
    [/^(?:build failed: [^:]+: )?refused: capability=\S+ held-by=\S+$/, "Another plugin uses this feature. Turn off that plugin before you turn on this one."],
    [/^refused: hyprland\.monitors=\S+ held-by=\S+$/, "Another plugin sets the display rules. Turn off that plugin to use this one."],
    [/^refused: idle-setting=\S+ reason=stale$/, "This time changed on another page. Choose it again."],
    [/^refused: idle-setting=(\S+) owner=(\S+) reason=off$/, idleOwnerOff],
    [/^refused: idle-setting=(\S+) owner=none$/, function (match) { return "No plugin that " + SettingValues.IDLE_STAGE_TEXT[match[1]].owner + " is installed."; }],
    [/^refused: preview=\S+ reason=none$/, "This plugin cannot play a preview now. Turn it on and try again."],
    [/^refused: add-choice=\S+ reason=undeclared$/, "This list no longer offers that entry. Close Plugins and open it again."],
    [/^build failed: [^:]+: /, "This plugin could not start. Check for an update."],
    [/^refused: restart=owed$/, "Restart VGS to start this plugin."],
    [/^refused: page-open=(cancelled|unsaved)$/, pageOpenProblem],
    [/^hyprland: (.+) for (\S+):\S+ skipped: already bound by ([^:\s]+)(?::\S+)?$/, shortcutProblem],
    [/^hyprland: appearance declaration ignored for \S+: already owned by .+$/, "Another plugin controls the window appearance. Turn off that plugin to use this one."],
    [/^hyprland: .+ for \S+:\S+ skipped: already set by .+$/, "Another plugin controls this setting. Turn off that plugin to use this one."],
    [/^hyprland: \S+ for \S+:\S+ skipped: want=(?:whole-number|characters:.+)$/, "A saved setting is invalid. Choose another value."],
    [/^hyprland: shell\.json keys\.\S+ names no bind of \S+$/, "VGS ignored a saved shortcut that this plugin no longer supports."],
    [/^hyprland: pad \S+ of \S+ skipped: class=\S+ held by pad \S+$/, "Two pads use the same window class. Give each pad its own window class."],
    [/^hyprland: pad \S+ of \S+ skipped: class=.+ want=.+$/, "A pad's window class is not an app-id. Use letters, digits, dots, dashes and underscores."],
    [/^hyprland: pads of \S+ skipped: already defined by \S+$/, "Another plugin holds the pads. Turn off that plugin to use this one."],
    [/^menu: \S+ for \S+ skipped: already listed by \S+$/, "Another plugin adds this launcher row. Turn off that plugin to use this one."],
    [/^settings: (\S+) of (\S+) withheld: .+$/, withheldSetting]
];

// HyprlandLayer's diagnostic carries ids, while the manager inventory
// carries display names. QML callers supply ShortcutLabels' layout-aware
// resolution data, keeping this shared judge free of Qt objects.
function shortcutProblem(match, plugins, shortcutText) {
    const holder = (plugins || []).find(function (plugin) { return plugin.id === match[3]; });
    const label = shortcutText(match[1]);
    const key = label.kind === "resolved" ? label.text : "";
    const cause = holder === undefined ? "Another plugin uses this shortcut" + (key === "" ? "" : ": " + key)
        : holder.name + " already uses " + (key === "" ? "this shortcut" : key);
    return cause + ".\n[Change shortcut](page:" + match[2] + "/Settings/Keys)";
}

// An idle time's owner is off: the words its field reads (IdleTimeField),
// with the owner's name from the manager inventory, else what it does.
function idleOwnerOff(match, plugins) {
    const owner = (plugins || []).find(function (plugin) { return plugin.id === match[2]; });
    return "Turn on " + (owner === undefined ? "the plugin that " + SettingValues.IDLE_STAGE_TEXT[match[1]].owner : owner.name) + " to change this time.";
}

// A stored value PluginLogic.deliveredSettings withheld: the setting's
// label from the manager inventory's schema, with a link to its field. A
// setting no Settings field draws has neither.
function withheldSetting(match, plugins) {
    const plugin = (plugins || []).find(function (row) { return row.id === match[2]; });
    const entry = plugin === undefined || plugin.schema === undefined ? undefined : plugin.schema[match[1]];
    if (entry === undefined) return "VGS cannot use a saved setting of this plugin. It uses the default value.";
    return "VGS cannot use the saved value of " + entry.label + ". It uses the default value.\n[Change " + entry.label + "](page:" + match[2] + "/Settings/" + match[1] + ")";
}

function pageOpenProblem(match, plugins, shortcutText, destination) {
    const page = destination === undefined ? "this page"
        : "[the page](page:" + destination.page + "/" + destination.tab + ")";
    return match[1] === "cancelled" ? "Opening " + page + " was cancelled."
        : "VGS did not open " + page + " because your changes could not be saved. Check your edits and try again.";
}

function line(reply, plugins, shortcutText, destination) {
    if (isOk(reply)) return "";
    const text = String(reply);
    if (settingsFileRefusal(text)) return settingsFile.message;
    for (const row of MESSAGES) {
        const match = row[0].exec(text);
        if (match !== null) return typeof row[1] === "function" ? row[1](match, plugins, shortcutText, destination) : row[1];
    }
    return "VGS could not complete this action. Close Plugins and open it again to retry.";
}
