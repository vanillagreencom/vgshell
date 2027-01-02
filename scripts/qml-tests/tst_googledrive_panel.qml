import QtQuick
import QtTest
import qs.Commons
import qs.Ui
import qs.Unit
import "../../shell/plugins/vgs.google-drive" as Drive
import "../../shell/plugins/vgs.google-drive/GoogleDriveLogic.js" as Logic

// The Google Drive popover by keyboard alone, over a stub status value:
// one folder pair whose hourly sync is out of date (so the callout shows
// its fix), one file that needs the user with a kept copy, and two notes.
// Tab and Backtab reach every control in reading order, each with its
// focus ring: the gear, the callout's fix, the file's name link, the
// kept-copy info, Show older copy, the notes fold line, Pause and Sync
// now. On the fold line Return,
// Enter and Space toggle the notes, Right opens and Left closes them. Return
// on each action asks the stub shell exactly what a click asks. The slot
// that hosts a summoned plugin is a stand-in naming the plugin's Settings
// page, as in tst_pane.
Item {
    id: root
    width: 800
    height: 600

    // Each request the panel makes of the stub shell, in order.
    property var calls: []
    property int settingsOpened: 0
    // The answer the stub's file route ends in, by file; `ok` for the rest.
    property var editEnds: ({})

    function record(call) {
        root.calls = root.calls.concat([call]);
        return "ok";
    }

    Button { id: outside; text: "Outside" }

    Component {
        id: hostComponent
        Item {
            id: host
            y: outside.height + Theme.space.md
            width: panel.implicitWidth
            height: panel.implicitHeight
            property string settingsPage: "vgs.google-drive"
            property alias panel: panel
            function openSettingsPage() { root.settingsOpened += 1; }
            Drive.Panel { id: panel; anchors.fill: parent }
        }
    }

    UnitCase {
        name: "googledrive_panel"
        when: windowShown

        property Item host: null
        property Item panel: null

        // A status record as bin/google-drive writes it, with times read
        // from the clock the panel reads (test-google-drive-logic.js holds
        // the same shapes): the both-changed row whose older copy VGS kept
        // needs the user; a removal on each side is a note. DISMISSED is
        // the record's dismissed keys, none when not given.
        function cloud(dismissed, over) {
            const now = Time.now.getTime(), hour = 3600 * 1000;
            const iso = ms => new Date(ms).toISOString();
            const pair = { id: "docs", label: "Documents", remote: "Docs", local: "/home/me/gdrive", state: "idle",
                route: "copy", operation: "copy", initialization: { state: "required", reason: "baseline-missing" },
                recoveryPath: "/home/me/state/pairs/docs/conflicts", exportsPath: "/home/me/state/pairs/docs/exports",
                lastSuccess: iso(now - hour), staleAfter: iso(now + hour), lastError: null, changes: { added: 1, updated: 0 } };
            const conflicts = [
                { kind: "both-changed", pair: "docs", pairLabel: "Documents", path: "taxes/2025.xlsx", localPath: "/home/me/gdrive/taxes/2025.xlsx", storedPath: "/home/me/.local/state/vgshell/google-drive/pairs/docs/conflicts/20261010T110000Z-7/taxes/2025.xlsx", since: iso(now - hour), needs: "you", key: "00000000000000a1" },
                { kind: "removed-on-drive", pair: "docs", pairLabel: "Documents", path: "old.txt", localPath: "/home/me/gdrive/old.txt", since: iso(now - hour), needs: "nothing", key: "00000000000000a2" },
                { kind: "removed-locally", pair: "docs", pairLabel: "Documents", path: "taxes/receipts.pdf", localPath: "/home/me/gdrive/taxes/receipts.pdf", since: iso(now - hour), needs: "nothing", key: "00000000000000a3" }
            ];
            const record = Object.assign({ state: "idle", paused: false, twoWaySync: false, copyModeMigration: false, units: "stale", lastSuccess: iso(now - hour), staleAfter: iso(now + hour), lastError: null, pairs: [pair], conflicts: conflicts, needsYou: 1, dismissed: dismissed || [], attention: { reasons: ["conflicts", "units-stale"], key: "0123456789abcdef", notified: false }, writtenAt: iso(now) }, typeof over === "function" ? over(pair) : over || {});
            const parsed = Logic.parseStatus(JSON.stringify(record));
            verify(parsed.ok, "the stub record is one the runner writes: " + JSON.stringify(parsed));
            return Logic.cloudValue(parsed.record, "");
        }

        function shell() {
            return {
                status: { values: { cloud: cloud() } },
                ipc: { call: (name, payload) => root.record(["ipc", name, payload]) },
                tui: { edit: (file, line, done) => {
                    root.record(["edit", file]);
                    if (done !== undefined) done(Object.prototype.hasOwnProperty.call(root.editEnds, file) ? root.editEnds[file] : "ok");
                    return "ok";
                }, run: (name, args) => root.record(["tui", name, args]) },
                surfaces: { openPage: (page, tab, done) => {
                    const reply = root.record(["openPage", page, tab]);
                    done(reply);
                    return reply;
                }, hide: kind => root.record(["hide", kind]) }
            };
        }

        function init() {
            root.Window.window.requestActivate();
            tryCompare(root.Window.window, "active", true);
            root.calls = [];
            root.settingsOpened = 0;
            root.editEnds = ({});
            host = createTemporaryObject(hostComponent, root);
            verify(host !== null);
            panel = host.panel;
            panel.shell = shell();
            renderedFrame(panel);
            outside.forceActiveFocus(Qt.OtherFocusReason);
        }

        function cleanup() {
            host = null;
            panel = null;
        }

        function find(item, wanted) {
            for (const child of item.children) {
                if (child.visible && wanted(child)) return child;
                const found = find(child, wanted);
                if (found !== null) return found;
            }
            return null;
        }

        // A shown control whose text is TEXT, as the logic words it.
        function control(text) {
            const found = find(panel, item => "focusPolicy" in item && item.text === text);
            verify(found !== null, "a control reads " + JSON.stringify(text));
            return found;
        }

        // Every focus stop of the popover in reading order, found by what
        // each one is, never by a word the test states.
        function stops() {
            const gear = find(panel, item => "focusPolicy" in item && item.iconName === "settings");
            verify(gear !== null, "the gear shows");
            const info = semanticLabelItems(panel).find(item => item.info !== "") || null;
            verify(info !== null, "the kept-copy info shows");
            const name = displayedTextItems(panel).find(item => item instanceof LinkText && displayedText(item) === panel.review.needs[0].name) || null;
            verify(name !== null, "the file's name shows as a link");
            return [gear, control(panel.callout.action.label), name, info, control(panel.review.needs[0].action.label),
                control(panel.review.notesLine), control(panel.footer.pause.text), control(panel.footer.sync.text)];
        }

        function rings(item, target) {
            let found = [];
            for (const child of item.children) {
                if ("keyboardFocus" in child && child.target === target) found.push(child);
                found = found.concat(rings(child, target));
            }
            return found;
        }

        function focused() { return root.Window.window.activeFocusItem; }

        // Tab from the control before the popover onto STOP.
        function tabTo(stop) {
            for (let presses = 0; focused() !== stop; presses++) {
                verify(presses < 20, "Tab reaches " + stop);
                keyClick(Qt.Key_Tab);
            }
        }

        // The note rows show while the fold is open, and only then.
        function notesShown() {
            const name = displayedTextItems(panel).find(item => displayedText(item) === panel.review.notes[0].name) || null;
            return name !== null;
        }

        function test_tab_reaches_every_control_in_reading_order_data() {
            return [{ tag: "tab", key: Qt.Key_Tab, reason: Qt.TabFocusReason }, { tag: "backtab", key: Qt.Key_Backtab, reason: Qt.BacktabFocusReason }];
        }

        function test_tab_reaches_every_control_in_reading_order(data) {
            const order = stops();
            const expected = data.key === Qt.Key_Tab ? order : order.slice().reverse();
            for (const stop of expected) {
                keyClick(data.key);
                compare(focused(), stop, "the next stop is " + stop);
                compare(stop.activeFocus, true);
                compare(stop.focusReason, data.reason);
                const ring = rings(stop, stop).concat(rings(stop.parent, stop));
                verify(ring.length > 0, "the stop draws a focus ring: " + stop);
                verify(ring.some(r => r.visible), "the focus ring shows on " + stop);
            }
            keyClick(data.key);
            compare(focused(), outside, "the popover holds no other stop");
        }

        function test_fold_line_keys() {
            const fold = control(panel.review.notesLine);
            tabTo(fold);
            compare([panel.notesOpen, notesShown()], [false, false], "the notes start folded");
            const steps = [
                [Qt.Key_Return, true], [Qt.Key_Return, false],
                [Qt.Key_Enter, true], [Qt.Key_Enter, false],
                [Qt.Key_Space, true], [Qt.Key_Space, false],
                [Qt.Key_Right, true], [Qt.Key_Right, true],
                [Qt.Key_Left, false], [Qt.Key_Left, false]
            ];
            for (const [key, open] of steps) {
                keyClick(key);
                compare(panel.notesOpen, open, "key " + key);
                compare(notesShown(), open, "the notes list follows the fold after key " + key);
                compare(focused(), fold, "the fold line keeps focus");
            }
            compare(root.calls, [], "the fold asks the shell nothing");
        }

        // The fold plate stays inside the content edge and the shared row
        // keeps its words inside the plate.
        function test_fold_line_keeps_shared_padding() {
            const fold = control(panel.review.notesLine);
            const column = fold.parent.parent;
            compare(fold.mapToItem(column, 0, 0).x, 0);
            compare(fold.width, column.width);
            verify(fold.contentItem.mapToItem(column, 0, 0).x >= Theme.space.sm);
            mouseMove(fold, fold.width / 2, fold.height / 2);
            mouseMove(fold, fold.width / 2 + 1, fold.height / 2);
            verify(fold.cursor !== null && fold.cursor.placed === fold, "the hover puts the plate on the line");
            compare(fold.cursor.width, fold.width, "the plate spans the line's reach");
            compare(String(fold.background.color), "#00000000", "the line draws no fill of its own");
            compare(root.calls, [], "the hover asks the shell nothing");
        }

        // A click and Return on each action make the same requests.
        function test_return_does_what_a_click_does_data() {
            return [
                { tag: "gear", which: 0 },
                { tag: "callout fix", which: 1 },
                { tag: "file name", which: 2 },
                { tag: "show older copy", which: 4 },
                { tag: "pause", which: 6 },
                { tag: "sync now", which: 7 }
            ];
        }

        function test_return_does_what_a_click_does(data) {
            const stop = stops()[data.which];
            mouseClick(stop);
            const clicked = [root.calls, root.settingsOpened];
            verify(root.calls.length > 0 || root.settingsOpened > 0, "a click asks something");
            root.calls = [];
            root.settingsOpened = 0;
            outside.forceActiveFocus(Qt.OtherFocusReason);
            tabTo(stop);
            keyClick(Qt.Key_Return);
            compare([root.calls, root.settingsOpened], clicked);
        }

        // The requests themselves, held apart from the panel's code: the
        // name opens the stub record's file and closes the popover.
        function test_each_action_asks_its_owner() {
            const order = stops();
            const folder = panel.review.needs[0].action.folder;
            const rows = [
                [1, [["openPage", "vgs.google-drive", "Settings/schedule"], ["hide", "panel"]]],
                [2, [["edit", "/home/me/gdrive/taxes/2025.xlsx"], ["hide", "panel"]]],
                [4, [["edit", folder + "/"]]],
                [6, [["ipc", "pause", ""]]],
                [7, [["ipc", "sync", ""]]]
            ];
            for (const [which, wanted] of rows) {
                root.calls = [];
                outside.forceActiveFocus(Qt.OtherFocusReason);
                tabTo(order[which]);
                keyClick(Qt.Key_Return);
                compare(root.calls, wanted);
            }
            outside.forceActiveFocus(Qt.OtherFocusReason);
            tabTo(order[0]);
            keyClick(Qt.Key_Return);
            compare(root.settingsOpened, 1, "the gear opens the Settings page");
        }

        // Dismiss on the first row that needs no action asks the service to
        // dismiss that row's key, by Return and by a click. An action that
        // holds the keyboard focus hands it to the fold line, which stays
        // when the row leaves. Tab reaches the action first, since the body
        // scrolls to what takes the focus and the row sits below the window.
        function test_dismiss_asks_the_service_and_keeps_the_keyboard() {
            const fold = control(panel.review.notesLine);
            tabTo(fold);
            keyClick(Qt.Key_Return);
            compare(panel.notesOpen, true, "the fold opens");
            renderedFrame(panel);
            const key = panel.review.notes[0].action.key;
            const dismiss = find(panel, item => "focusPolicy" in item && item.text === panel.review.notes[0].action.label);
            verify(dismiss !== null, "the first row that needs no action draws its Dismiss");
            root.calls = [];
            tabTo(dismiss);
            keyClick(Qt.Key_Return);
            compare(root.calls, [["ipc", "dismiss", key]], "Return asks the service to dismiss the row's key");
            compare(focused(), fold, "Return hands the focus to the fold line");
            tabTo(dismiss);
            renderedFrame(panel);
            root.calls = [];
            mouseClick(dismiss);
            compare(root.calls, [["ipc", "dismiss", key]], "a click asks what Return asks");
        }

        // Return on the last row's Dismiss moves the focus on to Pause, the
        // stop after the fold, which keeps it when the runner's record takes
        // the row and the fold line away.
        function test_dismiss_on_the_last_row_moves_the_focus_on() {
            panel.shell = Object.assign(shell(), { status: { values: { cloud: cloud(["00000000000000a2"]) } } });
            const fold = control(panel.review.notesLine);
            tabTo(fold);
            keyClick(Qt.Key_Return);
            renderedFrame(panel);
            const dismiss = find(panel, item => "focusPolicy" in item && item.text === panel.review.notes[0].action.label);
            tabTo(dismiss);
            keyClick(Qt.Key_Return);
            const pause = control(panel.footer.pause.text);
            compare(focused(), pause, "Return hands the focus to Pause");
            panel.shell = Object.assign(shell(), { status: { values: { cloud: cloud(["00000000000000a2", "00000000000000a3"]) } } });
            compare(panel.review.notesLine, "", "the fold line goes with the last row");
            compare(focused(), pause, "Pause keeps the focus");
        }

        // Dismiss all shows only in the opened list, as its first stop, and
        // a click and Return each ask the service once to dismiss every row
        // that needs no action. Return hands the focus past the fold to
        // Pause, which keeps it when the record takes the fold away.
        function test_dismiss_all_asks_the_service_once_and_moves_the_focus_on() {
            const fold = control(panel.review.notesLine);
            verify(find(panel, item => "focusPolicy" in item && item.text === Logic.DISMISS_ALL) === null, "the folded list draws no Dismiss all");
            tabTo(fold);
            keyClick(Qt.Key_Return);
            renderedFrame(panel);
            keyClick(Qt.Key_Tab);
            const all = control(Logic.DISMISS_ALL);
            compare(focused(), all, "Dismiss all is the opened list's first stop");
            root.calls = [];
            mouseClick(all);
            compare(root.calls, [["ipc", "dismiss-all", ""]], "a click asks once for every row");
            outside.forceActiveFocus(Qt.OtherFocusReason);
            tabTo(all);
            root.calls = [];
            keyClick(Qt.Key_Return);
            compare(root.calls, [["ipc", "dismiss-all", ""]], "Return asks what a click asks");
            const pause = control(panel.footer.pause.text);
            compare(focused(), pause, "Return hands the focus to Pause");
            panel.shell = Object.assign(shell(), { status: { values: { cloud: cloud(["00000000000000a2", "00000000000000a3"]) } } });
            compare(panel.review.notesLine, "", "the fold goes with the rows");
            compare(focused(), pause, "Pause keeps the focus");
        }

        // The route answers `reason=missing` for a file that is gone: the
        // popover stays, the row says so and keeps its link.
        function test_a_gone_file_keeps_its_row_and_says_so() {
            const file = "/home/me/gdrive/taxes/2025.xlsx";
            root.editEnds = { [file]: "refused: file=\"" + file + "\" reason=missing" };
            const sentence = "This file is no longer on this computer. Check its folder for a new name or look for it on Google Drive.";
            verify(!displayedTextItems(panel).some(c => displayedText(c) === sentence), "the row says nothing before a click");
            panel.openFile(file);
            compare(root.calls, [["edit", file]]);
            compare(panel.goneFiles, [file]);
            compare(panel.problem, "");
            verify(displayedTextItems(panel).some(c => displayedText(c) === sentence), "the row says the file is gone");
            verify(displayedTextItems(panel).some(c => c instanceof LinkText && displayedText(c) === "2025.xlsx"), "the row keeps its link");
        }

        function test_a_file_that_fails_to_open_says_so_under_the_list() {
            const file = "/home/me/gdrive/taxes/2025.xlsx";
            root.editEnds = { [file]: "refused: tui=core/edit reason=busy-other" };
            ignoreWarning(/google-drive panel: refused: tui=core\/edit reason=busy-other/);
            panel.openFile(file);
            compare(root.calls, [["edit", file]]);
            compare(panel.goneFiles, []);
            compare(panel.problem, "Another file is open in the editor. Close it, then open this file again.");
        }

        function test_folder_check_reports_the_end_of_the_open() {
            const folder = "/home/me/gdrive";
            root.editEnds = { [folder + "/"]: "refused: file=\"" + folder + "\" reason=not-a-folder" };
            ignoreWarning(/google-drive panel: refused: file=.* reason=not-a-folder/);
            panel.showFolder(folder);
            compare(root.calls, [["edit", folder + "/"]]);
            compare(panel.problem, "VGS could not find a folder there. Check whether it was moved or renamed.");
            root.editEnds = ({});
            panel.showFolder(folder);
            compare(panel.problem, "");
        }

        function test_immediate_path_refusal_needs_no_callback() {
            panel.shell = Object.assign(shell(), { tui: { edit: () => "refused: edit=/home/me/../a.txt reason=parent" } });
            ignoreWarning(/google-drive panel: refused: edit=.* reason=parent/);
            panel.openFile("/home/me/../a.txt");
            compare(panel.problem, "VGS refused the file path. Check the folder and open the file there.");
            compare(panel.goneFiles, []);
        }

        function test_unsaved_settings_keep_the_panel_open() {
            const surfaces = Object.assign({}, panel.shell.surfaces, { openPage: (page, tab, done) => {
                root.record(["openPage", page, tab]);
                done("refused: page-open=unsaved");
                return "ok";
            } });
            panel.shell = Object.assign(shell(), { surfaces });
            ignoreWarning(/google-drive panel: refused: page-open=unsaved/);
            panel.fix(panel.callout.action);
            compare(root.calls, [["openPage", "vgs.google-drive", "Settings/schedule"]]);
            verify(panel.problem.includes("could not be saved"));
        }

        function folderButtons(item) {
            let buttons = [];
            for (const child of item.children) {
                if (child instanceof IconButton && child.visible && child.iconName === "folder") buttons.push(child);
                buttons = buttons.concat(folderButtons(child));
            }
            return buttons;
        }

        function twoWayCloud(conflicts, state) {
            return cloud([], pair => ({ twoWaySync: true, units: "installed", attention: null, state: state || "idle",
                pairs: [Object.assign({}, pair, { route: "two-way", operation: "two-way", state: state || "idle",
                    initialization: state === "initialization-required" ? { state: "required", reason: "baseline-missing" } : { state: "ready", reason: null } })],
                conflicts, needsYou: conflicts.filter(c => c.needs === "you").length }));
        }

        function useCloud(value) {
            panel.shell = Object.assign(shell(), { status: { values: { cloud: value } } });
            renderedFrame(panel);
        }

        function test_actual_recovery_actions_by_keyboard_data() {
            return [
                { tag: "remote-removal", kind: "removed-on-drive", operation: "two-way", outcome: "completed", recovery: "local-recovery", needs: "nothing" },
                { tag: "partial-bytes", kind: "local-recovery", operation: "two-way", outcome: "partial", recovery: "local-recovery", needs: "nothing" },
                { tag: "native-copy", kind: "local-recovery", operation: "exports", outcome: "partial", recovery: "local-recovery", needs: "nothing" },
                { tag: "unresolved-active", kind: "conflict-unresolved", operation: "two-way", outcome: "completed", recovery: "active-conflicts", needs: "you" }
            ];
        }

        function test_actual_recovery_actions_by_keyboard(data) {
            const active = data.kind === "conflict-unresolved";
            const c = { kind: data.kind, operation: data.operation, outcome: data.outcome, recovery: data.recovery, needs: data.needs,
                pair: "docs", pairLabel: "Documents", path: active ? "a.txt.conflict1" : "a.txt",
                localPath: active ? "/home/me/gdrive/a.txt.conflict1" : data.operation === "exports" ? "/home/me/state/pairs/docs/exports/a.txt" : "/home/me/gdrive/a.txt",
                since: new Date(Time.now.getTime()).toISOString(), key: "0000000000000011" };
            if (!active) c.storedPath = "/home/me/state/pairs/docs/conflicts/generation/a.txt";
            useCloud(twoWayCloud([c]));
            const row = active ? panel.review.needs[0] : panel.review.notes[0];
            if (!active) {
                tabTo(control(panel.review.notesLine));
                keyClick(Qt.Key_Return);
                renderedFrame(panel);
            }
            const action = active ? row.action : row.recoveryAction;
            const button = control(action.label);
            tabTo(button);
            verify(rings(button, button).some(r => r.visible), "the existing RowAction focus ring is visible");
            root.calls = [];
            keyClick(Qt.Key_Return);
            compare(root.calls, [["edit", active ? "/home/me/gdrive/" : "/home/me/state/pairs/docs/conflicts/generation/"]]);
            if (!active) compare(row.action.kind, "dismiss", "recovery does not remove the historical note");
        }

        function test_recovery_and_exports_folders_use_existing_route() {
            useCloud(twoWayCloud([]));
            const disclosure = find(panel, c => "focusItem" in c && "expanded" in c && c.iconName === "folder");
            verify(disclosure !== null);
            tabTo(disclosure.focusItem);
            keyClick(Qt.Key_Return);
            renderedFrame(panel);
            compare(disclosure.expanded, true);
            const buttons = [];
            function collect(item) {
                for (const child of item.children) {
                    if (child instanceof RowAction && child.visible) buttons.push(child);
                    collect(child);
                }
            }
            collect(disclosure);
            compare(buttons.length, 2, "the actual pair has one recovery and one native-copy action");
            for (const [button, folder] of [[buttons[0], "/home/me/state/pairs/docs/conflicts/"], [buttons[1], "/home/me/state/pairs/docs/exports/"]]) {
                tabTo(button);
                root.calls = [];
                keyClick(Qt.Key_Enter);
                compare(root.calls, [["edit", folder]]);
            }
        }

        function test_deletion_summary_is_plain_and_attended() {
            const value = twoWayCloud([], "error");
            const error = { kind: "deletion-limit", operation: "two-way", mayHaveChanged: false };
            value.lastError = error;
            value.pairs[0].lastError = error;
            const sides = [
                { side: "drive", count: 3000, folderCount: 6,
                    folders: [0, 1, 2, 3].map(i => ({ path: "folder-" + i, count: 500 })),
                    files: ["folder-0/<b>report.txt", "folder-0/a.txt", "folder-0/b.txt", "folder-0/c.txt"] },
                { side: "local", count: 2, folderCount: 1, folders: [{ path: ".", count: 2 }], files: ["a.txt", "b.txt"] }
            ];
            const digest = "a".repeat(64);
            value.deletion = Logic.deletionAnswer("docs", true, JSON.stringify({ pair: "docs", digest, sides }) + "\n", "");
            useCloud(value);
            verify(find(panel, item => item.text === "Google Drive · 3000 files in 6 folders") !== null);
            verify(find(panel, item => item.text === "This computer · 2 files in 1 folder") !== null);
            const row = find(panel, item => typeof item.text === "string" && item.text.includes("<b>report.txt"));
            verify(row !== null);
            compare(row.textFormat, Text.PlainText);
            verify(row.text.includes("folder-3 (500)") && row.text.includes("2 more folders") && row.text.includes("2996 more files"));
            tabTo(control("Allow once"));
            root.calls = [];
            keyClick(Qt.Key_Return);
            compare(root.calls, [["tui", "allow-once", ["docs", digest]], ["hide", "panel"]]);
            const unavailable = Object.assign({}, value, { deletion: { problem: "VGS could not verify the whole list of removals." } });
            useCloud(unavailable);
            verify(find(panel, item => item.text === "Allow once") === null);
            verify(find(panel, item => item.text === unavailable.deletion.problem) !== null);
            compare(panel.callout.action.label, "Review the folder pairs");
        }

        function test_stopped_callout_opens_setup_for_its_folders_data() {
            return [{ tag: "one", count: 1, args: ["docs"] }, { tag: "several", count: 2, args: [] }];
        }

        function test_stopped_callout_opens_setup_for_its_folders(data) {
            const value = twoWayCloud([], "initialization-required");
            if (data.count > 1) value.pairs.push(Object.assign({}, value.pairs[0], { id: "inbox", label: "Agent uploads" }));
            useCloud(value);
            compare(panel.footer.shown, false);
            const fix = control(panel.callout.action.label);
            tabTo(fix);
            root.calls = [];
            keyClick(Qt.Key_Return);
            compare(root.calls, [["tui", "initialize", data.args], ["hide", "panel"]]);
        }

        function test_completed_rename_opens_destination() {
            const c = { kind: "renamed", operation: "two-way", outcome: "completed", pair: "docs", pairLabel: "Documents", path: "old.txt", to: "new/place.txt",
                localPath: "/home/me/gdrive/old.txt", since: new Date(Time.now.getTime()).toISOString(), needs: "nothing", key: "0000000000000022" };
            useCloud(twoWayCloud([c]));
            tabTo(control(panel.review.notesLine));
            keyClick(Qt.Key_Return);
            renderedFrame(panel);
            const link = displayedTextItems(panel).find(c => c instanceof LinkText && displayedText(c) === panel.review.notes[0].name) || null;
            verify(link !== null);
            tabTo(link);
            root.calls = [];
            keyClick(Qt.Key_Return);
            compare(root.calls, [["edit", "/home/me/gdrive/new/place.txt"], ["hide", "panel"]]);
        }

        function test_in_sync_pairs_scroll_and_open_by_keyboard_data() {
            return [{ tag: "one", count: 1 }, { tag: "overflow", count: 20 }];
        }

        // Drive the production Panel, not a row model: each independent
        // action is a Tab stop, and ScrollArea reveals the focused icon.
        function test_in_sync_pairs_scroll_and_open_by_keyboard(data) {
            const value = cloud();
            value.units = "installed";
            value.conflicts = [];
            value.conflictCount = 0;
            value.needsYou = 0;
            value.pairs = Array.from({ length: data.count }, (_, i) => Object.assign({}, value.pairs[0], {
                id: "pair-" + i,
                label: data.count > 1 && i === 0 ? "A folder pair with a long name that wraps without cutting off any of its words" : "Folder " + i,
                local: "/home/me/Drive/folder " + i
            }));
            panel.shell = Object.assign(shell(), { status: { values: { cloud: value } } });
            renderedFrame(panel);
            compare(panel.body, "");
            const buttons = folderButtons(panel);
            compare(buttons.length, data.count);
            let scroll = buttons[0].parent;
            while (!("overflowing" in scroll)) scroll = scroll.parent;
            compare(scroll.height, Math.min(scroll.contentHeight, Theme.menu.maxHeight));
            compare(scroll.overflowing, data.count > 1);
            compare(scroll.contentY, 0);

            for (let i = 0; i < buttons.length; i++) {
                const button = buttons[i];
                const name = displayedTextItems(button.parent).find(item => displayedText(item) === value.pairs[i].label) || null;
                verify(name !== null, "the full published name is drawn");
                if (data.count > 1 && i === 0) verify(name.lineCount > 1, "long names wrap");
                tabTo(button);
                compare(button.visualFocus, true);
                const ring = rings(button, button);
                verify(ring.some(r => r.visible), "the shared icon focus ring shows");
                tryCompare(button.contentItem, "color", button.activeColor);
                compare(button.label, "Open folder");
                compare(button.tooltip, "Open folder");
                root.calls = [];
                keyClick(Qt.Key_Enter);
                compare(root.calls, [["edit", "/home/me/Drive/folder " + i + "/"]]);
            }
            if (data.count > 1) verify(scroll.contentY > 0, "Tab reveals rows past the height cap");
            keyClick(Qt.Key_Tab);
            compare(focused(), control(panel.footer.pause.text), "Tab leaves the last folder for the footer");

            outside.forceActiveFocus(Qt.OtherFocusReason);
            tabTo(buttons[0]);
            renderedFrame(panel);
            root.calls = [];
            mouseClick(buttons[0]);
            compare(root.calls, [["edit", "/home/me/Drive/folder 0/"]], "click uses the same folder route");
            outside.forceActiveFocus(Qt.OtherFocusReason);
            mouseMove(outside, outside.width / 2, outside.height / 2);
            tryCompare(buttons[0].contentItem, "color", buttons[0].restColor);
            mouseMove(buttons[0], buttons[0].width / 2, buttons[0].height / 2);
            tryCompare(buttons[0].contentItem, "color", buttons[0].activeColor);
        }
    }
}
