import QtQuick
import qs.Commons
import qs.Ui
import "Steps.js" as Steps

// The Plugins window: every plugin the manager lists, and one page per
// plugin, drawn from its manager row alone. The window host builds it as a
// Hyprland window titled Plugins, which Hyprland floats, frames and
// focuses like any other window, its top at `size.window.topShare` of the
// monitor's height. It asks to be `size.window.width` wide, or the
// screen's room's width when that is less, and as tall as the page it
// shows, the list or a plugin page's shown tab, up to the one cap on a
// shell window's height (OverlayState.windowRoom), read from the screen
// its `screens` capability gives; each page's Pane takes the same cap, so
// the window host can follow the shown page's height without moving
// the window or overriding a manual resize.
// The pages fill whatever size the window has, and a page taller than it
// scrolls, with the scroll area's edge cue. The list page and the plugin page
// sit side by side and slide on `motion.duration.normal`, so a
// `motion.scale` of 0 makes a push or a pop instant; the page not shown is
// hidden once the slide ends, so the keyboard reaches the shown page alone.
// Escape pops a page; on the list it is left to the window host, which
// closes the window. Enabling, disabling, showing a widget in the bar, a
// setting and a key go through the manager capability; the rows come back
// from the core, so the window shows what the configuration holds. Adding,
// updating and removing a plugin open the manager's core TUIs, a floating
// terminal where each question stays a question, a plugin's setup button
// opens its own TUI, and Install shows the core's requirement notice; the
// window stays open behind them, and its rows change once the command
// there ends. Each open asks the manager for
// a scan, so a command installed or a setup run from a terminal while the
// shell ran reads as it now is: each scan raises the requirements revision
// a plugin's service re-reads its own state on.
//
// The payload is a JSON object: `{}` opens the list, `{"plugin":"<id>"}`
// that plugin's page on its Settings tab, `{"plugin":"<id>","tab":"<tab>"}`
// on that tab, or on Settings when the page has no such tab, and an id no
// plugin has opens the list with a notice naming it. A row of the list
// opens its plugin's page on Settings, whose first group holds what needs
// the user. Any other key,
// a tab without a plugin, or a payload that is no object, throws out of
// open(), which refuses the summon. A plugin that leaves the manager's rows
// while its page is shown, as a removal's rescan does, returns the window
// to the list with a notice naming it.
//
// A plugin page that holds an unsaved edit is left only after a prompt:
// the back button, Escape, the title's menu, a deep link to another page,
// another tab and a hide by the shell each ask once, Save, Discard or
// Cancel, over a scrim. Save writes every edit and leaves when each was
// accepted, Discard drops them and leaves, and Cancel, Escape and a press
// on the scrim stay. A request that comes while the prompt shows replaces
// the one it waits on, so no second prompt opens. The window host asks
// `holdsHide()` before it hides the window, and the window hides itself
// through its `surfaces` capability once the prompt is answered. A close
// through Hyprland asks nothing: the window is gone, and its edits with it.
//
// Remove the Hyprland shortcut on a Keys row asks first, over a scrim: the confirmation
// says which line of which file goes, that Hyprland reloads and that Undo
// puts it back. Remove line runs it; Cancel, Escape and a press on the
// scrim keep the line. Either answer returns the keyboard to the row.
FocusScope {
    id: root

    property var shell: null
    readonly property var plugins: shell === null ? [] : shell.manager.plugins
    // Plugin id -> its failed requirement install, which its tools' rows
    // show with Try again (retryInstall).
    readonly property var installFailures: shell === null ? ({}) : shell.manager.installFailures
    readonly property string title: shell === null ? "" : shell.manifest.name
    readonly property var screen: shell === null ? null : shell.screens.current
    // The key capture a Keys row's field asks to press a combo.
    readonly property var capture: shell === null ? null : shell.shortcut.capture
    // The last refusal or failure the manager answered, by stepKey: a call
    // for a plugin, shown on its page, a status step (D061), shown under
    // its line, and a setup screen, shown under its buttons, each until a
    // later call there succeeds.
    property var replies: ({})
    // The secret write running, { step, verb }, its stepKey and "store" or
    // "clear", or null.
    property var writing: null
    // The page shown: "" for the list, else a plugin id.
    property string page: ""
    // The plugin page drawn, kept while it slides out on a pop.
    property string drawn: ""
    property PluginPage detail: null
    // A line the list shows over the search field, such as a deep link to
    // an id no plugin has.
    property string notice: ""
    // False while a summon places the page, so the window opens on it
    // without a slide.
    property bool sliding: false

    // What leaving the page waits on while the prompt asks: a function
    // that leaves, or null while no prompt shows.
    property var pending: null
    // The item that held the keyboard when the prompt opened, and how it
    // took it, so an answer hands the keyboard back with its ring.
    property Item askedFrom: null
    property int askedReason: Qt.OtherFocusReason

    readonly property var current: drawn === "" ? null : rowOf(drawn)
    // The Keys row whose user line waits on the removal prompt, and that
    // line, as { field, row }, or null.
    property var removal: null
    // A list's question before it runs an action on one of its entries
    // (EntryList `asked`), or null.
    property var question: null
    property Item initialFocus: pending !== null || removal !== null || question !== null ? prompt : page === "" ? list.initialFocus : detail.initialFocus

    implicitWidth: Math.floor(Math.min(Theme.size.window.width, OverlayState.room(screen).width))
    // The tallest the window opens, which each page takes as its
    // maximumHeight, so the window host maps a long page at it too.
    readonly property real maxHeight: screen === null ? Theme.size.panel.maxHeight : OverlayState.windowRoom(screen).height
    implicitHeight: Math.min(maxHeight, Math.ceil(page === "" ? list.fitHeight : detail.fitHeight))
    readonly property string shownPage: page === "" ? "" : page + "/" + detail.tab
    focus: true

    function rowOf(id) { return plugins.find(p => p.id === id) || null; }

    // The list that asked goes with its page.
    onPageChanged: question = null
    onShownPageChanged: Qt.callLater(reportPage)
    // The core tells each plugin while its page is the one shown, and the
    // tab it shows (shell.status.viewed and viewedTab), once both settle:
    // show() sets the page before the tab, so the page passes through the
    // tab the last page showed. After close() the core hears
    // no page again: the window host destroys the instance next
    // (PluginSlot.unload), and a report still queued would outlive it.
    property bool closed: false
    function reportPage() {
        if (!closed) shell.manager.viewPage(page, page === "" ? "" : detail.tab);
    }

    onPluginsChanged: {
        const row = page === "" ? null : rowOf(page);
        // A plugin turned off elsewhere takes the lists off its page, and
        // the one that asked with them.
        if (row !== null && !row.enabled && question !== null) {
            question = null;
            detail.initialFocus.forceActiveFocus(Qt.TabFocusReason);
        }
        if (page === "" || row !== null) return;
        const gone = page;
        // Its fields went with its row, so nothing is left to ask about.
        cancelLeave();
        askedFrom = null;
        showList();
        notice = gone + " is no longer listed. Choose another plugin from the list.";
    }

    // Run `then`, which leaves the shown plugin page: now when the page
    // holds no unsaved edit, else once the prompt is answered Save or
    // Discard. A waiting summon can report why its continuation did not run.
    function leave(then, cancelled) {
        if (detail === null || !detail.dirty) {
            cancelLeave();
            then();
            return true;
        }
        if (pending === null) {
            askedFrom = root.Window.activeFocusItem;
            askedReason = askedFrom !== null && askedFrom.focusReason !== undefined ? askedFrom.focusReason : Qt.OtherFocusReason;
        }
        const previous = pending;
        pending = { run: then, cancel: cancelled };
        if (previous !== null && previous.cancel !== undefined) previous.cancel("cancelled");
        return false;
    }

    function cancelLeave() {
        const previous = pending;
        pending = null;
        if (previous !== null && previous.cancel !== undefined) previous.cancel("cancelled");
    }

    // The prompt's answer: `save`, `discard` or `cancel`.
    function answer(choice) {
        const then = pending;
        if (then === null) return;
        const left = choice === "save" ? detail.save() : choice === "discard";
        if (choice === "discard") detail.discard();
        // A refused key takes the keyboard to its field; else it returns
        // to the item the prompt took it from.
        const held = prompt.activeFocus;
        pending = null;
        if (held && askedFrom !== null) askedFrom.forceActiveFocus(askedReason);
        askedFrom = null;
        if (left) then.run();
        else if (then.cancel !== undefined) then.cancel(choice === "save" ? "unsaved" : "cancelled");
    }

    // Open ROW, a user line a Keys row cites, at its line in the user's
    // editor.
    function openUserLine(row) {
        const answer = shell.tui.edit(row.config, row.line);
        if (answer !== "ok") console.warn("settings: edit " + answer);
    }

    // FIELD, a Keys row, asks to take ROW, a user line holding its key, out
    // of the user's file.
    function confirmRemoval(field, row) {
        removal = { field: field, row: row };
    }

    // Show QUESTION, one an entry's action asks first, in the window's
    // prompt, Cancel first in focus.
    function confirmAction(asked) {
        question = asked;
    }

    function answerQuestion(accepted) {
        const asked = question;
        question = null;
        if (asked !== null) asked.answer(accepted);
    }

    // The rows editor plugin ID asked its page to open last, its save
    // with the typed SECRET, whose end reaches DONE, and its cancel
    // (PluginStatus.openEditor). A refusal reads in the form.
    function editorOf(id) {
        return shell.manager.editorOf(id);
    }
    function saveEditor(id, key, form, secret, done) {
        return shell.manager.saveEditor(id, key, form, secret, done);
    }
    function cancelEditor(id, key, form) {
        return keep(stepKey(id, key), shell.manager.cancelEditor(id, key, form));
    }

    function answerRemoval(accepted) {
        const asked = removal;
        removal = null;
        if (asked === null) return;
        asked.field.forceActiveFocus(Qt.OtherFocusReason);
        if (accepted) asked.field.removeLine(asked.row);
    }

    // The window host asks before it hides the window: true keeps it open
    // while the prompt asks about the page's unsaved edit.
    function holdsHide() {
        if (detail === null || !detail.dirty) return false;
        leave(() => Qt.callLater(() => root.shell.surfaces.hide("window")));
        return true;
    }

    // Where a reply is kept: plugin `id`, then, for a status step, its
    // entry `key` and, for a secret, its `account`, or for a row action,
    // its row's id, joined by "/".
    function stepKey(id, key, account) {
        return [id].concat(key === undefined ? [] : [key], account === undefined ? [] : [account]).join("/");
    }
    // The reply kept under stepKey(id, key, account), or "".
    function replyOf(id, key, account) {
        return replies[stepKey(id, key, account)] || "";
    }

    // Keep one manager reply under STEP, a stepKey, and answer it.
    function keep(step, reply, destination) {
        const next = Object.assign({}, replies);
        if (Reply.isOk(reply)) delete next[step];
        else {
            next[step] = Reply.line(reply, plugins, undefined, destination);
            console.warn("settings: " + step + " " + reply);
        }
        replies = next;
        return reply;
    }

    function open(payloadJson, done) {
        const payload = JSON.parse(payloadJson === "" ? "{}" : payloadJson);
        if (payload === null || typeof payload !== "object" || Array.isArray(payload))
            throw new Error("payload must be a JSON object, got " + payloadJson);
        for (const key of Object.keys(payload))
            if (key !== "plugin" && key !== "tab") throw new Error("payload key " + JSON.stringify(key) + " unknown, want plugin or tab");
        if (payload.plugin !== undefined && typeof payload.plugin !== "string")
            throw new Error("payload plugin must be a plugin id, got " + JSON.stringify(payload.plugin));
        if (payload.tab !== undefined && (payload.plugin === undefined || typeof payload.tab !== "string"))
            throw new Error("payload tab must be a tab's text beside a plugin, got " + payloadJson);
        // Each open reads the system again: a scan asked for while one runs
        // starts when it ends, so `ok` and `busy` both mean a fresh one.
        shell.manager.rescan();
        const place = () => {
            let result = "ok";
            sliding = false;
            // The summoned page takes the keyboard, so a question that
            // stands over it goes unanswered.
            question = null;
            notice = "";
            if (payload.plugin === undefined) showList(Qt.OtherFocusReason);
            else if (rowOf(payload.plugin) === null) {
                showList(Qt.OtherFocusReason);
                notice = "No plugin named " + payload.plugin + " is available. Choose a plugin from the list.";
                result = "unknown: " + payload.plugin;
            } else {
                const target = settingPage(payload.plugin, payload.tab ?? "");
                if (target !== "") result = openPane(target);
                else show(payload.plugin, Qt.OtherFocusReason, payload.tab);
            }
            Qt.callLater(() => { root.sliding = true; });
            return result;
        };
        // A bare summon of the current plugin refreshes it in place.
        if (done === undefined && payload.tab === undefined && payload.plugin === page) {
            cancelLeave();
            place();
            return "ok";
        }
        leave(() => {
            const result = place();
            if (done !== undefined) done(result);
        }, done === undefined ? undefined : reason => done("refused: page-open=" + reason));
        return "ok";
    }

    function close() {
        cancelLeave();
        closed = true;
        shell.manager.viewPage("", "");
    }

    function showList(reason) {
        page = "";
        list.focusSearch(reason);
    }

    function show(id, reason, tab) {
        // Build the detail page on its first visit. createObject parents it
        // alongside the list, so it stays available for slides and focus
        // until the window closes.
        // https://doc.qt.io/qt-6/qml-qtqml-component.html#createObject-method
        if (detail === null) {
            detail = detailComponent.createObject(pages);
            if (detail === null) throw new Error("could not build the plugin page");
        }
        notice = "";
        drawn = id;
        page = id;
        detail.open(reason === undefined ? Qt.TabFocusReason : reason, tab === undefined ? "Settings" : tab);
    }

    // Open the page of plugin `id` on `tab`, a tab's text, Settings when
    // none is named or the page has no such tab; answers `ok`,
    // `unknown: <id>`, or `refused: unsaved=<page>` while the prompt asks.
    // A reference passes `done(source, outcome)` to receive the answer
    // after that prompt, including on a link within the shown plugin.
    function openPlugin(id, reason, tab, done) {
        if (rowOf(id) === null) return "unknown: " + id;
        if (id === page && done === undefined) {
            show(id, reason, tab);
            return "ok";
        }
        const from = page;
        const accepted = leave(() => {
            show(id, reason, tab);
            if (done !== undefined) done(from, "ok");
        }, done === undefined ? undefined : refusal => done(from, "refused: page-open=" + refusal));
        return accepted || done !== undefined ? "ok" : "refused: unsaved=" + from;
    }

    // Open the page of plugin `id` as its row of the list does; answers as
    // openPlugin does.
    function openRow(id, reason) {
        return openPlugin(id, reason, "Settings");
    }

    // Pop the plugin page to the list; answers `ok`, or `refused:
    // unsaved=<page>` while the prompt asks first.
    function back() {
        const from = page;
        return leave(() => showList(Qt.TabFocusReason)) ? "ok" : "refused: unsaved=" + from;
    }

    // Turn plugin `id` on or off, ENABLED, as its Enabled switch asks;
    // answers the manager's reply, kept under its own step key, which the
    // page head reads.
    function setEnabled(id, enabled) {
        if (rowOf(id) === null) return "unknown: " + id;
        return keep(stepKey(id, actionKey("enable")), shell.manager.setEnabled(id, enabled));
    }

    // Show plugin `id`'s widget in the bar, or hide it, the opposite of its
    // placement now; answers the manager's reply. The page offers it only
    // for a plugin with a kind besides its widget, which stays enabled.
    function togglePlaced(id) {
        const row = rowOf(id);
        if (row === null) return "unknown: " + id;
        return writePlacement(id, !row.placed, id);
    }

    function writePlacement(id, placed, pageId) {
        return keep(pageId, shell.manager.setPlaced(id, placed));
    }

    // Write VALUE, the user's choice on the page, to plugin `id`'s setting
    // `key` through the manager's choice route, which tells the plugin of
    // it (PluginStatus.handleChoice); a refusal reads at the page head.
    function writeSetting(id, key, value) {
        return keep(id, shell.manager.setSetting(id, key, value));
    }

    // Write VALUE as the time of FIELD, an idle stage another plugin owns
    // that plugin `id`'s page draws as its row KEY (PluginLogic.fieldRows
    // `reference`), through the manager's stage write; its refusal is
    // kept under the row.
    function writeIdleSetting(id, key, field, value) {
        return keep(stepKey(id, key), shell.manager.setIdleSetting(field.stage, value, field.identity));
    }

    // Open the screen the Add entry of plugin `id`'s field `key` names,
    // which adds an offer; a refusal reads at the page head.
    function addChoice(id, key) {
        return keep(id, shell.manager.addChoice(id, key));
    }
    // Ask plugin `id` to play VALUE, an offer of its field `key` that
    // declares `preview`; a refusal reads at the page head.
    function previewChoice(id, key, value) {
        return keep(id, shell.manager.previewChoice(id, key, value));
    }
    // Ask plugin `id` to read its choices status `key` again, as its select
    // opens; answers the manager's reply, which no page shows.
    function refreshChoices(id, key) {
        return shell.manager.refreshChoices(id, key);
    }

    // Open the update of installed plugin `id` or its removal in a floating
    // terminal, or the install question for its lacking COMMANDS, through
    // the manager; each answers the manager's reply, the question's kept
    // under its own step key, which the page head reads. The terminal is a newer
    // window, which Hyprland focuses and stacks over this one, and the
    // notice sits on a layer over every window, so this window stays open
    // behind them and its rows show the command's result once it ends.
    function updatePlugin(id) { return keep(id, shell.manager.update(id)); }
    function removePlugin(id) { return keep(id, shell.manager.remove(id)); }
    function installRequirements(id, commands) { return keep(stepKey(id, actionKey("tools")), shell.manager.installRequirements(id, commands)); }
    // Run plugin `id`'s failed requirement install again, its tool row's
    // Try again; its reply is kept under its own step key.
    function retryInstall(id) { return keep(stepKey(id, actionKey("retry")), shell.manager.retryInstall(id)); }

    // Run the action of plugin `id`'s status entry `key` through the
    // manager, or with `row` its row action `rowAction` on the row of that
    // id, a reply kept under the row's id: its floating TUI, which Hyprland focuses over this window,
    // or the requirement notice; answers the manager's reply (D061).
    function act(id, key, row, rowAction) {
        return keep(stepKey(id, key, row), shell.manager.act(id, key, row, rowAction));
    }

    // Run the source action of plugin `id`'s stored key list `key` for its
    // key `account` (PluginLogic.statusActionRequest), the floating TUI that
    // makes such a key, which Hyprland focuses over this window; answers the
    // manager's reply, kept under sourceKey, apart from the key's writes.
    function actSource(id, key, account) {
        return keep(stepKey(id, key, sourceKey(account)), shell.manager.act(id, key, account, "source"));
    }

    // Where a key's source action keeps its reply in stepKey's account
    // place: no account holds a space (PluginLogic.SECRET_ACCOUNT_PATTERN),
    // so it never meets the key's own write.
    function sourceKey(account) {
        return "source " + account;
    }

    // The step key of setup screen `name`, which `replyOf` reads its reply
    // under: a status key holds no colon, so a screen and a status entry of
    // one name keep their replies apart.
    function tuiKey(name) {
        return "tui:" + name;
    }

    // The step key of a page action that is neither a screen nor a status
    // entry's: "enable", the Enabled switch, "tools", the install question,
    // "retry", a failed install's Try again, or "row-link", a link to a row
    // of a plugin's own page. The
    // colon keeps it apart from a status key.
    function actionKey(kind) {
        return "action:" + kind;
    }

    // Every refusal the page head shows once: the plugin's own, kept under
    // its id, then its separate action replies.
    function headReplies(id) {
        return [replyOf(id), replyOf(id, actionKey("enable")), replyOf(id, actionKey("tools")),
            replyOf(id, actionKey("retry")), replyOf(id, actionKey("row-link"))].filter(reply => reply !== "");
    }

    // Open plugin `id`'s setup screen `name`, a TUI its manifest lists,
    // through the manager, which opens it as it opens a status step's;
    // answers the manager's reply.
    function openTui(id, name) {
        return keep(stepKey(id, tuiKey(name)), shell.manager.openTui(id, name));
    }

    // Open the plugin's window or panel over this window. This page stays
    // open and shows the reply.
    function openSurface(id) {
        return keep(id, shell.manager.open(id));
    }

    // Open `link`, a setting description's or a status hint's link, which
    // the manager judged (PluginLogic.linkError): its https address opens
    // in the default browser through the desktop open route. Plugin `id`'s
    // page shows the reply.
    function openLink(id, link) {
        return keep(id, shell.run.detached(DesktopLaunch.open(link.url)));
    }

    // Open what a hint's or an info's reference names (LinkText): a file
    // reference's path (PageReference.file) through the core edit route,
    // `shell.tui.edit`, else plugin `id`'s page on `tab`, Settings for "",
    // after the edit prompt resolves. A pane plugin opens in the
    // panes holder unless the reference names a row only its own page draws
    // (Steps.ownPageRow).
    // A reference to a plugin that is not
    // listed opens nothing.
    function settingPage(id, tab) {
        const place = PageReference.place(tab);
        return place.tab === "Settings" ? Steps.settingPage(rowOf(id), place.key, plugins) : "";
    }

    function openPage(id, tab, reason = Qt.OtherFocusReason) {
        const file = PageReference.file(id);
        if (file !== "") {
            const answer = shell.tui.edit(file);
            if (answer !== "ok") console.warn("settings: file link " + answer);
            return answer;
        }
        const row = rowOf(id);
        const place = PageReference.place(tab);
        const target = settingPage(id, tab);
        if (target !== "") return openPane(target);
        const ownRow = row !== null && place.tab === "Settings" && Steps.ownPageRow(row, place.key);
        if (row !== null && row.kinds.indexOf("pane") !== -1 && !ownRow && row.schema[place.key]?.page === undefined) return openPane(id);
        const destination = ownRow ? { page: id, tab: tab } : undefined;
        const reply = openPlugin(id, reason, tab === "" ? undefined : tab, (source, outcome) => {
            if (destination !== undefined) keep(stepKey(source, actionKey("row-link")), outcome, destination);
        });
        if (reply.startsWith("unknown: ")) console.warn("settings: page link " + reply);
        return reply;
    }

    // Open the plugin's page in the panes holder over this window, as
    // Open does its surface.
    function openPane(id) {
        return keep(id, shell.manager.openPane(id));
    }

    // Store what the user typed as plugin `id`'s secret `account`, listed
    // in its status entry `key`, or clear it, through the manager, which
    // writes libsecret; each answers the manager's reply, and the write's
    // end, a failure included, reads under the line. The secret goes to the
    // manager alone: no reply, log line or property here holds it.
    function storeSecret(id, key, account, secret) {
        return secretStep(stepKey(id, key, account), "store", done => shell.manager.storeSecret(id, key, account, secret, done));
    }
    function clearSecret(id, key, account) {
        return secretStep(stepKey(id, key, account), "clear", done => shell.manager.clearSecret(id, key, account, done));
    }

    function secretStep(step, verb, call) {
        const reply = keep(step, call(result => {
            if (root.writing !== null && root.writing.step === step) root.writing = null;
            root.keep(step, result.ok ? "ok" : "refused: secret write failed " + result.reason);
        }));
        if (Reply.isOk(reply)) writing = { step: step, verb: verb };
        return reply;
    }

    // One of the list heading's manager steps, VERB, run by CALL: its
    // refusal stays over the list until a later step answers, and the log
    // keeps the machine reply; answers that reply.
    function listStep(verb, call) {
        const reply = call();
        notice = Reply.line(reply);
        if (notice !== "") console.warn("settings: " + verb + " " + reply);
        return reply;
    }

    // Open the add of a plugin from a git URL in a floating terminal through
    // the manager.
    function addPlugin() {
        return listStep("add", () => shell.manager.add());
    }

    // Ask the core's reset question through the manager; the notice sits on
    // a layer over every window, so this window stays open behind it.
    function resetVgs() {
        return listStep("reset", () => shell.manager.reset());
    }

    // Set the key of shortcut `shortcut` of plugin `id`: a key string
    // rebinds, null unbinds, undefined resets to the manifest's key;
    // answers the manager's reply.
    function writeKey(id, shortcut, key) {
        return keep(id, shell.manager.setKey(id, shortcut, key));
    }

    // Escape on a plugin page pops it; on the list it goes on to the window
    // host, which closes the window.
    Keys.onEscapePressed: event => {
        if (page === "") event.accepted = false;
        else back();
    }

    Item {
        anchors.fill: parent
        clip: true

        Item {
            id: pages
            width: 2 * root.width
            height: root.height
            x: root.page === "" ? 0 : -root.width
            Behavior on x {
                enabled: root.sliding
                NumberAnimation { id: slide; duration: Theme.motion.duration.normal; easing.type: Theme.motion.easing.standard }
            }

            // The page not shown is hidden once the slide ends, so Tab,
            // Shift+Tab and the pointer reach the shown page alone; both
            // draw while they slide.
            ListPage {
                id: list
                panel: root
                maximumHeight: root.maxHeight
                width: root.width
                height: root.height
                visible: root.page === "" || slide.running
                focus: root.page === ""
            }

            Component {
                id: detailComponent

                PluginPage {
                    panel: root
                    maximumHeight: root.maxHeight
                    row: root.current
                    x: root.width
                    width: root.width
                    height: root.height
                    visible: root.page !== "" || slide.running
                    focus: root.page !== ""
                }
            }
        }
    }

    Scrim {
        visible: prompt.visible
        onClicked: prompt.removing ? root.answerRemoval(false) : prompt.asking ? root.answerQuestion(false) : root.answer("cancel")
    }

    // The window's one prompt: the unsaved edit's, else a Keys row's
    // removal, else an entry's question before its action.
    Dialog {
        id: prompt
        readonly property var asked: root.removal
        readonly property bool removing: root.pending === null && asked !== null
        readonly property bool asking: root.pending === null && asked === null && root.question !== null
        anchors.centerIn: parent
        visible: root.pending !== null || root.removal !== null || root.question !== null
        availableHeight: root.height
        title: removing ? "Remove your Hyprland shortcut?" : asking ? root.question.title : "Save your changes?"
        message: removing && asked !== null ? "VGS deletes line " + asked.row.line + " of " + asked.row.place + ". After that, " + asked.field.bind.key + " only does this: " + asked.field.label + ". You can undo this until you leave the page."
            : asking ? root.question.message
            : root.current === null ? "" : root.current.name + " has unsaved changes."
        actions: removing ? [
            { label: "Remove line", role: "accept" },
            { label: "Cancel", role: "cancel", focused: true }
        ] : asking ? root.question.actions : [
            { label: "Discard", role: "discard" },
            { label: "Save", role: "accept" }
        ]
        onVisibleChanged: if (visible) forceActiveFocus()
        onAccepted: removing ? root.answerRemoval(true) : asking ? root.answerQuestion(true) : root.answer("save")
        onDiscarded: root.answer("discard")
        // Escape and the scrim stay on the page.
        onRejected: removing ? root.answerRemoval(false) : asking ? root.answerQuestion(false) : root.answer("cancel")
    }
}
