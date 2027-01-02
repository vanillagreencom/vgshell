import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import "ClipboardHistory.js" as History

// The clipboard history's service: the one owner of the watcher and the one
// writer of the history. `entries` is the history; the store file follows it
// and is read once, as the service is built. The overlay holds no history:
// it asks for its rows and for every change through the plugin's own IPC.
//   shortcut vgs.clipboard:toggle           SUPER+CTRL+V from the manifest
//   shortcut vgs.clipboard:copy|paste|cut   SUPER+C, SUPER+V, SUPER+X
//   vgshell ipc call vgs.clipboard invoke toggle ''
//   vgshell ipc call vgs.clipboard invoke rows '<filter>'   { images, total, rows }
//   vgshell ipc call vgs.clipboard invoke paste|copy|pin|delete '<entry id>'
//   vgshell ipc call vgs.clipboard invoke clear ''
// Each change answers `ok` or a keyed `refused:` line, and a refusal sends
// a notification.
//
// One watcher, `wl-paste --watch`, runs the helper's `capture` for each
// copy, the first for the copy on the clipboard as it starts. The engine
// ends it with the shell, and a capture puts an image's file in place
// before it prints the entry's line. Every other run of the
// helper goes through one queue, one at a time and in order: a file is
// deleted only while no entry names it.
//
// A copy marked as secret stays out of the history, and so does a copy that
// can be such a one put back with no mark: History.followed decides it from
// the reports alone. A copy that stays out is not logged, its length
// included, no property keeps its text or id, and an image's file goes at
// once.
//
// A paste puts the entry on the clipboard, hides the overlay, asks the core
// which window has the keyboard and sends that window the paste key. No key
// goes out unless the core names a terminal or an application; the entry
// then stays on the clipboard and a notification says so.
//
// The copy, paste and cut shortcuts ask the core the same question and send
// what has the keyboard, a VGS surface included, that action's own key.
// Every key is History.chord's and goes out through the compositor's
// sendShortcut, which names the modifiers the target reads, so the Super
// the user still holds is no part of it.
Item {
    id: root

    // The core assigns the plugin's scoped shell object after creation.
    property var shell: null
    // The shell this service registered with, so a settings change that
    // hands over a new object registers nothing twice.
    property var registeredWith: null
    // The history, newest first.
    property var entries: []
    // What the clipboard holds, History.followed's.
    property var clipboard: History.clipboard("unread")
    // The id of the last ordinary copy, "" for one that stays out.
    property string lastClipboardCopy: ""
    property var expectedRestore: null
    property double newestDictationTurn: 0
    // `reading` until the store file is read, `sweeping` while the store's
    // directories are made and its unused images deleted, then `ready`, or
    // `failed` when the store could not be prepared: nothing is recorded.
    property string store: "reading"
    readonly property string storeProblem: "VGS could not prepare the history folder. Check that you can write to the clipboard folder in VGS state and restart VGS."
    // Image files an entry named and may name no longer.
    property var unusedFiles: []
    // The helper runs that wait, each { name, plan, done }: `plan` answers
    // { args, input } as the run starts, or null to skip it.
    property var jobs: []
    // The run in progress: { name, input, done, code }, or null.
    property var job: null
    // The paste or copy in progress, { send, type }, or null.
    property var putting: null
    // A shortcut's offered-type read, { code }, or null.
    property var pasteRead: null
    readonly property string storeDir: Paths.stateDir + "/clipboard"
    readonly property string helperPath: decodeURIComponent(String(Qt.resolvedUrl("helper/clipboard.py")).replace(/^file:\/\//, ""))
    readonly property var missing: shell === null ? [] : shell.requirements.missing
    readonly property bool watching: shell !== null && store === "ready" && missing.indexOf("wl-paste") === -1
    // The core names the window a paste goes to from Quickshell's desktop
    // entries, whose index scan starts at their first read. Reading them
    // here starts it as the service is built, before the first paste.
    readonly property int desktopEntryCount: DesktopEntries.applications.values.length

    onShellChanged: {
        if (shell === null || registeredWith !== null) return;
        registeredWith = shell;
        shell.shortcut.register("toggle", "Clipboard history", () => root.toggle());
        shell.shortcut.register("copy", "Copy", () => root.press("copy"));
        shell.shortcut.register("paste", "Paste", () => root.press("paste"));
        shell.shortcut.register("cut", "Cut", () => root.press("cut"));
        shell.ipc.handle("toggle", () => root.toggle());
        shell.ipc.handle("rows", filter => JSON.stringify({ images: root.storeDir + "/images", total: root.entries.length, rows: History.rows(root.entries, filter) }));
        shell.ipc.handle("paste", id => root.put(id, true));
        shell.ipc.handle("copy", id => root.put(id, false));
        shell.ipc.handle("pin", id => root.change(id, History.repinned(root.entries, id)));
        shell.ipc.handle("delete", id => root.change(id, History.removed(root.entries, id)));
        shell.ipc.handle("clear", () => root.keep(History.cleared(root.entries)));
    }

    function toggle() {
        const reply = shell.surfaces.toggle("overlay", "{}");
        if (reply !== "ok") console.warn("clipboard: toggle " + reply);
        return reply;
    }

    // ------------------------------------------------------------ history

    function restore(text) {
        if (store !== "reading") return;
        entries = History.parse(text);
        store = "sweeping";
        run("sweep", () => ({ args: ["sweep"].concat(History.files(root.entries)), input: null }), code => {
            root.store = code === 0 ? "ready" : "failed";
            if (code !== 0) root.notice("Clipboard history is off", root.storeProblem, false);
        });
    }

    // Make NEXT the history, write it and delete the image files it left.
    // An entry of the last copy that goes with it makes that copy one that
    // stays out, and its id goes too.
    function keep(next) {
        if (store !== "ready") return refused("store=" + store, "Clipboard history did not change",
            store === "failed" ? storeProblem : "The history is still loading. Wait a moment and try again.");
        const files = History.files(entries);
        if (History.find(entries, lastClipboardCopy) !== null && History.find(next, lastClipboardCopy) === null) {
            clipboard = History.deleted(clipboard, Date.now());
            if (expectedRestore !== null && expectedRestore.id === lastClipboardCopy) expectedRestore = null;
            lastClipboardCopy = "";
        }
        entries = next;
        if (!jobs.some(waiting => waiting.name === "save"))
            run("save", () => ({ args: ["save"], input: History.serialize(root.entries) }), code => {
                if (code !== 0) root.notice("Clipboard history is not saved",
                    "VGS could not write clipboard/history.json. Check that you can write to the clipboard folder in VGS state. VGS tries again at the next change.", false);
            });
        release(files);
        return "ok";
    }

    // Delete the image files of NAMES that no entry names.
    function release(names) {
        unusedFiles = History.unused(unusedFiles.concat(names), entries);
        if (unusedFiles.length > 0 && !jobs.some(waiting => waiting.name === "drop"))
            run("drop", () => {
                const names = History.unused(root.unusedFiles, root.entries);
                root.unusedFiles = [];
                return names.length === 0 ? null : { args: ["drop"].concat(names), input: null };
            }, null);
    }

    function change(id, next) {
        return History.find(entries, id) === null ? unknownEntry() : keep(next);
    }

    // One line of the watcher: what the clipboard holds now. A line the
    // judge refuses is counted, never printed, since it may hold copied data.
    function captured(line) {
        const report = History.reported(line);
        if (report === null) {
            console.warn("clipboard: capture line refused length=" + line.length);
            return;
        }
        const entry = report.entry;
        const known = entry !== null && History.find(entries, entry.id) !== null;
        const step = History.followed(clipboard, report.kind, known, Date.now());
        clipboard = step.clipboard;
        if (entry === null) return;
        const restored = known && expectedRestore !== null && expectedRestore.id === entry.id &&
            Date.now() <= expectedRestore.expires;
        expectedRestore = null;
        lastClipboardCopy = step.taken ? entry.id : "";
        if (!step.taken) release(History.files([entry]));
        else if (!restored) keep(History.record(entries, entry));
    }

    function dictated(line) {
        if (store !== "ready") return;
        const entry = History.captured(line);
        if (entry === null) return;
        const copy = JSON.parse(line);
        if (!Number.isSafeInteger(copy.dictationTurn) || copy.dictationTurn <= 0) return;
        if (copy.dictationTurn < newestDictationTurn && entries.length > 0) {
            // Detached sends can arrive out of order. Keep the older words
            // without taking first place from the current newest copy.
            if (History.find(entries, entry.id) === null)
                keep(History.record(History.record(entries, entry), entries[0]));
            return;
        }
        newestDictationTurn = copy.dictationTurn;
        const delay = copy.restoreMs;
        // Voxtype restores the earlier selection without a source marker.
        // Ignore only one repeat of the prior selection in its restore window.
        expectedRestore = delay > 0 && lastClipboardCopy !== "" ?
            { id: lastClipboardCopy, expires: Date.now() + delay } : null;
        keep(History.record(entries, entry));
    }

    // ------------------------------------------------------------ helper runs

    function run(name, plan, done) {
        jobs = jobs.concat([{ name: name, plan: plan, done: done }]);
        next();
    }

    function next() {
        while (job === null && jobs.length > 0) {
            const head = jobs[0];
            jobs = jobs.slice(1);
            const planned = head.plan();
            if (planned === null) continue;
            job = { name: head.name, input: planned.input, done: head.done, code: null };
            helper.stdinEnabled = planned.input !== null;
            helper.command = ["python3", helperPath, storeDir].concat(planned.args);
            helper.running = true;
        }
    }

    // ------------------------------------------------------------ paste

    // Put entry ID on the clipboard and, with SEND, paste it into the
    // window that has the keyboard.
    function put(id, send) {
        const entry = History.find(entries, id);
        if (entry === null) return unknownEntry();
        if (putting !== null) return refused("clipboard=busy", "Clipboard is busy", "An earlier entry is not pasted yet. Try again.");
        if (missing.indexOf("wl-copy") !== -1) {
            shell.requirements.offer(["wl-copy"]);
            return "refused: clipboard=missing wl-copy";
        }
        putting = { send: send, type: entry.type };
        run("copy", () => entry.type === "image" ? { args: ["copy", entry.mime, entry.id], input: null } : { args: ["copy", History.TEXT_MIME], input: entry.text }, code => root.copied(code));
        return "ok";
    }

    function copied(code) {
        if (code !== 0) {
            putting = null;
            notice("Copy failed", "VGS could not confirm the copy. Check the clipboard and try again.", true);
            return;
        }
        const reply = shell.surfaces.hide("overlay");
        if (reply !== "ok") console.warn("clipboard: hide " + reply);
        if (putting.send) {
            const kind = putting.type;
            shell.compositor.observeInput(null, seen => root.observed("pasteEntry", seen, kind));
        }
        else putting = null;
    }

    // ------------------------------------------------------------ key sends

    // One of the copy, paste and cut shortcuts.
    function press(action) {
        if (action === "paste" && pasteRead !== null) return;
        shell.compositor.observeInput(null, seen => root.observed(action, seen));
    }

    // ACTION is `copy`, `paste`, `cut` or `pasteEntry`, a paste of the
    // history entry `put` placed on the clipboard.
    function observed(action, seen, kind) {
        if (action === "pasteEntry") putting = null;
        if (!seen.ok) {
            unsent(action, seen.error);
            return;
        }
        if (action === "paste" && History.terminal(seen.target) && kind === undefined) {
            if (missing.indexOf("wl-paste") !== -1) {
                shell.requirements.offer(["wl-paste"]);
                return;
            }
            pasteRead = { code: null };
            pasteTypes.running = true;
            return;
        }
        const chord = History.chord(seen.target, action, kind);
        // A shortcut with no key for its target, a cut in a terminal, does
        // nothing; an entry that is not pasted says so.
        if (chord === null && action !== "pasteEntry") return;
        const reply = chord === null ? "target=" + seen.target.kind : shell.compositor.sendShortcut(chord[0], chord[1]);
        if (reply !== "ok") unsent(action, reply);
    }

    // An entry that is not pasted always says so: it is on the clipboard.
    // A shortcut names the cause it has: a press while the core still
    // answers an earlier one shows nothing, since that press has its own
    // key or notice.
    function unsent(action, reason) {
        console.warn("clipboard: " + action + " key not sent: " + reason);
        const cause = History.unsentCause(reason);
        if (cause === "busy" && action !== "pasteEntry") return;
        let message;
        if (cause === "unknown") message = "VGS could not identify the active app.";
        else if (cause === "busy") message = "VGS was busy checking another shortcut.";
        else if (reason === "target=vgs") message = "VGS cannot paste a history entry into its own window.";
        else if (reason === "refused: input=timeout") message = "The check for the active app timed out.";
        else if (reason.startsWith("refused: input=read-failed")) message = "VGS could not read which app has the keyboard.";
        else if (reason === "clipboard-types=failed") message = "VGS could not read the clipboard types.";
        else message = "VGS could not send the shortcut. It could not tell why.";
        if (action === "pasteEntry") {
            notice("Paste failed", "Copied to the clipboard. " + message + " Paste it in your app.", true);
            return;
        }
        const verb = action === "copy" ? "Copy" : action === "cut" ? "Cut" : "Paste";
        notice(verb + " failed", message + " Use " + verb + " in your app.", true);
    }

    // A TRANSIENT notice answers one key press and stays out of History; a
    // history that is off or not saved is a lasting fault History keeps.
    function notice(title, message, transient) {
        const reply = shell.notify.send({ title: title, message: message, tone: "warning", icon: "clipboard-list", transient: transient });
        if (reply !== "ok") console.error("clipboard: notice " + reply);
    }

    // A change the service refuses: the caller gets the keyed line, and a
    // notification says why, since the key that asked for the change shows
    // nothing else.
    function refused(key, title, message) {
        notice(title, message, true);
        return "refused: " + key;
    }

    function unknownEntry() {
        return refused("entry=unknown", "Entry not found", "The entry is not in the clipboard history. Choose another entry.");
    }

    // ------------------------------------------------------------ owners

    // Quickshell 0.3.1 Process clears running after exited and drains its
    // parsers first, as the helper below also relies on. StdioCollector
    // publishes text when the stream ends (waitForEnd defaults to true):
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/StdioCollector/
    // Observe focus after this read, so a key uses the current target.
    Process {
        id: pasteTypes
        command: ["wl-paste", "--list-types"]
        stdout: StdioCollector { id: offeredTypes }
        onExited: code => { root.pasteRead.code = code; }
        onRunningChanged: {
            if (running || root.pasteRead === null) return;
            const code = root.pasteRead.code;
            root.pasteRead = null;
            if (code !== 0) {
                root.unsent("paste", "clipboard-types=failed");
                return;
            }
            const kind = History.clipboardKind(offeredTypes.text);
            root.shell.compositor.observeInput(null, seen => root.observed("paste", seen, kind));
        }
    }

    // Reads the store once, when the service is built; a missing file and
    // one that holds no history both start empty.
    FileView {
        path: root.storeDir + "/history.json"
        printErrors: false
        onLoaded: root.restore(text())
        onLoadFailed: error => {
            if (error !== FileViewError.FileNotFound) console.warn("clipboard: history unreadable: " + error);
            root.restore("");
        }
    }

    Process {
        id: watcher
        running: root.watching && !retry.running
        command: ["wl-paste", "--watch", "python3", root.helperPath, root.storeDir, "capture"]
        stdout: SplitParser { onRead: line => root.captured(line) }
        // The helper's refusals, one keyed line each; none holds copied data.
        stderr: SplitParser { onRead: line => console.warn("clipboard: watcher " + line) }
        // A watcher that ends takes the history with it while copying still
        // works, so it is started again, from here: a failed start emits
        // only this signal, and `exited` fires with the process already
        // cleared.
        onRunningChanged: {
            // The next watcher first reports the copy it finds, which can
            // be any copy, so nothing is known until then.
            if (!running) root.clipboard = History.clipboard("unread");
            if (running || !root.watching) return;
            console.warn("clipboard: watcher ended, started again in " + retry.interval + " ms");
            retry.restart();
        }
    }

    Process {
        running: root.shell !== null && root.store === "ready"
        command: ["python3", root.helperPath, root.storeDir, "dictations"]
        stdout: SplitParser { onRead: line => root.dictated(line) }
    }

    // A watcher that ends at once, as under a compositor without the
    // data-control protocol, must not spin.
    Timer {
        id: retry
        interval: 5000
    }

    Process {
        id: helper
        stderr: StdioCollector { id: helperErrors }
        onStarted: {
            if (root.job.input === null) return;
            write(root.job.input);
            stdinEnabled = false;
        }
        onExited: code => { root.job.code = code; }
        // A run that failed to start emits only this signal, and its code
        // stays null.
        onRunningChanged: {
            if (running || root.job === null) return;
            const ended = root.job;
            root.job = null;
            // A drop names the image files it deleted, and a Process keeps its
            // last command:
            // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/Process/
            command = [];
            if (ended.code !== 0) console.warn("clipboard: " + ended.name + " failed exit=" + (ended.code === null ? "not-started" : ended.code) + " " + helperErrors.text.trim());
            if (ended.done !== null) ended.done(ended.code);
            root.next();
        }
    }
}
