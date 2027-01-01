import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import "PluginLogic.js" as Logic

// Owns the `tui` capability's provider, the list of floating TUIs it
// publishes, the launcher state and every launch process it starts: one
// `bin/vgshell-tui launch` per accepted request, one `bin/vgshell-tui ssh`
// per accepted ssh request and at most one `bin/vgshell-tui check` probe.
// TuiRecords owns the record listing, reaper and one `bin/vgshell-tui wait`
// process per live run. PluginLogic decides which
// TUI a request names, whether its plugin is enabled, the arguments, whether
// the key is busy or the launcher state refuses it, the launcher's argv, how
// each exit moves the state, what the records say, which waits run and what
// each `done` receives. The launcher forks the terminal into a session of its
// own and exits once the presenter wrote its record, so a terminal outlives
// the shell that opened it. Each run's `done` belongs to the lifetime of the
// instance that asked: a destroyed instance's callback is dropped and its
// run still ends. The core's own request, through openCore, holds its `done`
// for the shell's life.
Scope {
    id: root
    required property var notificationHub

    // Launchers still running, each a Process carrying its TUI's `key` and
    // `run`, an ssh launcher its `key` alone. Replaced whole on every
    // change.
    property var launching: []
    // Launches whose run has no record yet and whose launcher did not fail,
    // each { key, run }: the key stays busy until the record appears.
    property var pending: []
    // Each plugin script's key and each editor key, the core's
    // `core/edit` and a plugin's file action's `<id>/edit`, -> the
    // arguments of the latest run this shell started for it, so a request
    // for a live key with other arguments is told apart from a second press
    // of the same one (PluginLogic.tuiArgsShownAnswer). One entry per such
    // key, each replaced by the next start (recordStarted). Replaced whole.
    property var startedArgs: ({})
    // One of PluginLogic.TUI_LAUNCHER_STATES: the first probe answers it,
    // and every later probe and launch moves it.
    property string launcher: "unknown"
    property int launches: 0

    // Only this shell's press carries permission to save. A restored
    // presenter can still be live, but its record cannot replay a choice.
    property var autoRequest: null
    property var autoResult: Object.freeze({ pending: false, wanted: null, result: "idle", grant: "unknown" })
    // A failed wait can leave a running file behind. The next press may
    // retry through the launcher's key lock, but gets no old completion.
    readonly property bool autoWaitMissed: {
        const slot = recordStore.runs.keys[Logic.AUTO_ACCESS_KEY];
        return slot !== undefined && slot.running !== null &&
            Logic.hasOwn(recordStore.settled, recordStore.waitId(Logic.AUTO_ACCESS_KEY, slot.running.run));
    }
    readonly property var autoAccess: {
        const live = coreRunning("auto-access") && !autoWaitMissed;
        if (autoRequest !== null || live)
            return Object.freeze({ pending: true, wanted: autoRequest === null ? null : autoRequest.wanted,
                result: "pending", grant: "unknown" });
        if (autoWaitMissed && autoResult.result === "idle")
            return Object.freeze({ pending: false, wanted: null, result: "unconfirmed", grant: "unknown" });
        return autoResult;
    }

    // The directory bin/vgshell-tui writes the records in. `bin/vgshell run`
    // creates it before the shell starts: FolderListModel lists the working
    // directory for a folder that is absent.
    readonly property string recordDir: Quickshell.env("XDG_RUNTIME_DIR") + "/vgshell/tui"
    // The core's bin/ beside the shell directory, where a core TUI's command
    // lives: the shell's PATH need not hold it.
    readonly property string coreBin: Quickshell.shellDir + "/../bin"

    // The runs the records describe, PluginLogic.tuiRuns' answer, for a
    // core owner that reads what one of its runs left, such as the
    // requirement notice's failed install.
    readonly property var runs: recordStore.runs

    // Whether any run is live: launching or running, as the busy keys
    // read. Notices holds the restart notice while it is, so the notice
    // never comes up in the middle of a setup flow.
    readonly property bool live: Logic.tuiBusyKeys(recordStore.runs, pending.map(p => p.key)).length > 0

    // Every listed TUI: the core's and every enabled plugin's, as
    // PluginLogic.tuiEntries returns them.
    readonly property var entries: Logic.tuiEntries(Registry.manifests, enabledIds(), Logic.CORE_TUIS)

    Component.onCompleted: {
        probe();
    }

    // Every enabled plugin id, read through Registry.isEnabled so a binding
    // on the result follows the configuration and the manifests.
    function enabledIds() {
        return Object.keys(Registry.manifests).filter(id => Registry.isEnabled(id));
    }

    function provider(ctx) {
        return {
            run: (name, args, done) => root.run(ctx, name, args, done),
            get entries() { return root.entries; },
            open: key => root.open(key),
            edit: (path, line, done) => root.edit(path, line, root.guarded(ctx, done, "tui=edit")),
            showInFolder: file => root.showInFolder(file),
            ssh: (name, host, done) => root.ssh(name, host, root.guarded(ctx, done, "tui=ssh")),
            get state() { return root.stateOf(ctx); }
        };
    }

    function autoUpdateProvider(ctx, retry) {
        return {
            get state() { return root.frozen(Logic.autoUpdateState(root.runs, root.pending.map(p => p.key))); },
            get access() { return root.autoAccess; },
            autoGrantReport: Logic.autoGrantReport,
            get systemAvailable() { return Notices.autoSystem; },
            get systemUpgrade() { return Notices.systemUpgrade; },
            autoRight: settings => Logic.autoRight(settings, Notices.autoSystem),
            retryAccess: () => retry(ctx),
            run: () => root.start(Logic.tuiAutoUpdate(ctx, Registry.isEnabled(ctx.id),
                Registry.sourceOf(ctx.manifest), root.runner()), ctx, undefined)
        };
    }

    function chooseAutoAccess(choice) {
        if (autoRequest !== null) return "refused: setting=autoUpdate reason=busy";
        const state = runner();
        if (autoWaitMissed) state.busy = state.busy.filter(key => key !== Logic.AUTO_ACCESS_KEY);
        const launch = Logic.tuiAutoAccess(coreBin, state, choice.wanted);
        if (!launch.ok) return start(launch, null, undefined);
        choice.userText = Config.userText;
        if (Config.compareUserFile(choice.userText) !== "") return "refused: setting=autoUpdate reason=stale";
        choice.run = launch.run;
        autoRequest = choice;
        return start(launch, null, end => root.autoAccessEnded(choice, end));
    }

    function autoAccessEnded(choice, end) {
        if (autoRequest !== choice) return;
        try {
            autoResult = Object.freeze(Logic.autoChoiceResult(choice, end, Plugins.commitAutoChoice));
        } finally {
            autoRequest = null;
        }
    }

    // TuiRecords marks a wait settled just before publishing its record.
    // If the wait failed or its result was unreadable, retire the consent
    // after that publication, even if a later listing finds the old end.
    function checkAutoWait() {
        const choice = autoRequest;
        if (choice === null || !Logic.hasOwn(recordStore.settled, recordStore.waitId(Logic.AUTO_ACCESS_KEY, choice.run))) return;
        pending = pending.filter(p => p.run !== choice.run);
        recordStore.deliver(choice.run, { code: null, reason: "unconfirmed", package: null });
    }

    // run: one of the calling plugin's own declared scripts, from the
    // snapshot of the revision its instance runs. `done`, when given,
    // receives { code, reason, package } once the run ends or its launcher
    // fails, `package` the ended record's package outcome or null
    // (PluginLogic.tuiRunDone).
    // Judged by request, as runFor is, so a script that lacks a command it
    // needs raises the requirement notice for those commands and starts,
    // with ARGS and `done`, once the notice closes with them found (resume).
    // Answers as start does: the caller maps a busy refusal itself.
    function run(ctx, name, args, done) {
        if (done !== undefined && typeof done !== "function")
            throw new Error("refused: tui=" + Logic.tuiLabel(name) + " done=not-a-function");
        return request(ctx.id, ctx.manifest, { name: name, args: args, ctx: ctx, done: done });
    }

    // ssh: the user's terminal, tiled, on an ssh session to HOST in a
    // window named NAME (bin/vgshell-tui ssh), as PluginLogic.tuiSsh judges
    // the request. Answers `ok` once the launcher starts, or the refusal;
    // DONE receives { code, reason } after terminal start or checked
    // reused-client focus. Focus refusal also takes the core notification
    // route, independent of the caller. The session keeps no record or wait.
    function ssh(name, host, done) {
        const launch = Logic.tuiSsh(runner(), name, host);
        if (!launch.ok) return start(launch, null, undefined);
        const process = sshLauncherComponent.createObject(root);
        process.key = launch.key;
        process.done = done === undefined ? null : done;
        process.focusBoundary = Compositor.focusBoundary();
        // Assigned after creation, as start's launcher command is.
        process.command = [root.coreBin + "/vgshell-tui"].concat(launch.argv);
        launching = launching.concat([process]);
        process.running = true;
        return "ok";
    }

    // The end of an ssh launcher: logged and read into the launcher state
    // as a launch's is, then handed to its `done`.
    function sshFinished(process, stdout, stderr) {
        const line = Logic.tuiLaunchOutcome(process.key, process.completion, stderr);
        if (line !== "") console.error(line);
        const result = Logic.tuiSshResult(process.completion, stdout);
        // Reuse performs no terminal check. Only a terminal-start reply
        // proves presence; malformed stdout establishes nothing either.
        if (result.kind === "launched" || (result.kind === "failed" && result.done.reason !== "launcher-reply"))
            launcher = Logic.tuiLauncherAfter(launcher, process.completion);
        launching = launching.filter(p => p !== process);
        const done = process.done;
        const boundary = process.focusBoundary;
        process.destroy();
        switch (result.kind) {
        case "reused":
            const reader = sshParentsComponent.createObject(root);
            reader.pid = result.pid;
            reader.done = done;
            reader.focusBoundary = boundary;
            reader.running = true;
            break;
        case "launched":
        case "failed":
            if (result.done.reason === "launcher-reply")
                console.error("tui: ssh=launcher-reply");
            if (done !== null) done(result.done);
            break;
        default:
            throw new Error("tui: ssh result=" + JSON.stringify(result.kind));
        }
    }

    function sshParentsRead(pid, done, boundary, completion, text) {
        const read = Logic.tuiProcesses(completion, text);
        if (!read.ok) {
            sshFocusEnded(done, "focus-unread", "pid=" + pid + " " + read.error);
            return;
        }
        Compositor.readWindows(state => {
            if (!state.ok) {
                root.sshFocusEnded(done, "focus-unread", "pid=" + pid + " " + state.error);
                return;
            }
            const found = Logic.tuiWindow(state.clients, { pid: pid }, read.parents);
            if (found.state !== "found") {
                root.sshFocusEnded(done, "focus-" + found.state, "pid=" + pid + " " + JSON.stringify(found));
                return;
            }
            const queued = Compositor.focusWindow(found.address, boundary, answer =>
                root.sshFocusEnded(done, answer.ok ? null : answer.reason, answer.ok ? "" : answer.error));
            if (queued !== "ok") root.sshFocusEnded(done, "focus-failed", queued);
        });
    }

    function sshFocusEnded(done, reason, detail) {
        if (reason !== null) {
            console.error("tui: ssh=" + reason + " " + detail);
            // Yielding can destroy the caller before the focus reply.
            // This core-owned send has no waiting callback or instance lease.
            const sent = Notifier.send({ id: "core" }, "VGS", {
                title: "SSH session", message: Reply.line("refused: tui=core/ssh reason=" + reason),
                tone: "warning", icon: "terminal"
            }, notificationHub);
            if (sent !== "ok") console.error("tui: ssh-notify=" + sent);
        }
        if (done !== null) done({ code: reason === null ? 0 : null, reason: reason });
    }

    // runFor: plugin ID's own declared script NAME, with ARGS after it as
    // tuiRun takes them, absent for none, for the `manager` capability's step runner
    // (Capabilities.managerStep): its act on a status action (D061), whose
    // row action hands the row's id as the one argument, and
    // its open of a listed setup screen, a press on its Settings page.
    // Judged by request, as run is, so a disabled plugin's or an undeclared
    // script, or arguments tuiArgsValid refuses, are refused and one that lacks a required command raises the
    // requirement notice for those commands, for both steps. Answers `ok`
    // when the request starts the TUI or focuses its live window of the same
    // arguments, and `reason=busy-other` when that window is another row's,
    // as PluginLogic.tuiArgsShownAnswer decides. The plugin reads the run's end
    // from its `state`.
    function runFor(id, name, args, ctx, done) {
        const answer = request(id, Registry.manifests[id], { name: name, args: args, ctx: done === undefined ? null : ctx, done: done, manager: true });
        if (done !== undefined && answer === Logic.tuiRefusal(name, "busy").answer) return "busy";
        return Logic.tuiArgsShownAnswer(Logic.tuiOwnKey(id, name), name, answer, args, startedArgs);
    }

    // The one judge of a plugin's own script request, run's and runFor's:
    // PluginLogic.tuiRunFor against the plugin's missing commands. HELD is
    // { name, args, ctx, done }, ctx null for a core-owned request whose
    // callback follows the shell lifetime. A script that lacks a command it needs hands HELD
    // to the notice for the commands it lacks, which gives it back to
    // resume.
    function request(id, manifest, held) {
        const launch = Logic.tuiRunFor(manifest, Registry.isEnabled(id), Registry.sourceDir, runner(), held.name, Notices.missingOf(id), held.args);
        if (launch.kind === "install") return Notices.raiseHeld(id, launch.commands, held);
        const answer = start(launch, held.ctx, held.done);
        recordStarted(launch, held.args);
        return answer;
    }

    // The one record of the arguments ARGS, absent for none, that LAUNCH
    // started with, read by tuiArgsShownAnswer; a launch refused records
    // nothing, so the live run's arguments stay.
    function recordStarted(launch, args) {
        if (launch.ok) startedArgs = Object.assign({}, startedArgs, { [launch.key]: args === undefined ? [] : args.slice() });
    }

    // resume: plugin ID's HELD request, once its requirement notice closed
    // with the commands found (Notices.resume). The asking instance's
    // snapshot and `done` run while that instance lives; otherwise the
    // registered manifest runs the script with no instance. Core-owned
    // callbacks remain attached across prerequisite installation. A request that
    // does not start ends its `done` with `unstarted`, judged on start's own
    // answer: a busy key focuses a window, but starts no run to end.
    function resume(id, held) {
        // A core-owned operation can end or lose its requesting revision
        // while its package prerequisite runs. Its old consent starts no
        // replacement script after that operation has ended.
        if (held.current !== undefined && !held.current()) {
            unstarted(held);
            return Logic.tuiRefusal(held.name, "superseded").answer;
        }
        const live = held.ctx !== null && held.ctx.active;
        const answer = live
            ? request(id, held.manager === true ? Registry.manifests[id] : held.ctx.manifest, held)
            : request(id, Registry.manifests[id], held.ctx === null ? held : { name: held.name, args: held.args, ctx: null, done: undefined });
        if (answer !== "ok") unstarted(held);
        return Logic.tuiArgsShownAnswer(Logic.tuiOwnKey(id, held.name), held.name, answer, held.args, startedArgs);
    }

    // The end a held request's `done` receives when it never starts, so a
    // `done` run answered `ok` receives one while its instance or core owner lives.
    // It reaches `done` as every run's end does (TuiRecords.handOver).
    function unstarted(held) {
        if (held.done !== undefined && (held.ctx === null || held.ctx.active))
            recordStore.handOver(held.ctx === null ? "core" : held.ctx.id, held.done, { code: null, reason: "unstarted", package: null });
    }

    // open: any listed TUI by key, with no arguments; the `openTui` IPC
    // function answers `ok` when the request starts the TUI or focuses its
    // live window. A plugin script that lacks a command it needs raises
    // the requirement notice for those commands instead, as request does,
    // and the notice opens the script once they are found (resume).
    function open(key) {
        const launch = Logic.tuiOpen(Registry.manifests, enabledIds(), Registry.sourceDir, coreBin, runner(), Logic.CORE_TUIS, Registry.ownerMissing, key);
        if (launch.kind === "install") return Notices.raiseHeld(launch.id, launch.commands, { name: launch.name, args: [], ctx: null, done: undefined });
        return Logic.tuiShownAnswer(key, start(launch, null, undefined));
    }

    // openCore: the core's own TUI NAME, listed or not, with ARGS after its
    // argv, for a core component such as the requirement notice. `done`
    // receives { code, reason, package } as run's does, and belongs to the
    // shell's lifetime, since the core has no instance to drop it with.
    function openCore(name, args, done) {
        return launchCore(name, args, done).answer;
    }

    // As openCore, answering { answer, run }, `run` the id of the run an
    // `ok` started, whose ended record recordPath names, for a core owner
    // that keeps the run past the shell's lifetime, as the requirement
    // notice keeps its install's.
    function launchCore(name, args, done) {
        const launch = Logic.tuiCore(Logic.CORE_TUIS, coreBin, runner(), name, args);
        const answer = start(launch, null, done);
        return { answer: answer, run: answer === "ok" ? launch.run : null };
    }

    // The path of KEY's run RUN's ended record, which bin/vgshell-tui keeps
    // until the next run of KEY ends (TuiRecords.recordPath).
    function recordPath(key, run) {
        return recordStore.recordPath(key, run, "ended");
    }

    // edit: the one route that opens a cited file or folder, a file
    // reference's (PageReference), a notice's link or `shell.tui.edit`'s,
    // through openPath. `done`, when given, receives the answer the open
    // ends in, as openPath says, for a folder too.
    function edit(path, line, done) {
        return openPath(path, line, undefined, done);
    }

    // editFor: plugin ID's file action (PluginLogic.statusActionRequest),
    // PATH opened by edit's route, its editor run keyed as the plugin's
    // own, `<id>/edit`, so the plugin reads its end in its `state`
    // (PluginLogic.tuiStateNames) as it reads its own script's.
    function editFor(id, path) {
        return openPath(path, undefined, id, undefined);
    }

    // DONE, a plugin's callback, as a function that calls it only while
    // CTX, the instance that gave it, reads `active`, as a run's `done` is
    // dropped. OPERATION, `<capability>=<member>` the plugin called, names
    // the refusal of a DONE that is no function.
    function guarded(ctx, done, operation) {
        if (done === undefined) return undefined;
        if (typeof done !== "function") throw new Error("refused: " + operation + " done=not-a-function");
        return answer => { if (ctx.active) done(answer); };
    }

    // PATH at LINE as PluginLogic.editRoute decides: a folder through
    // openFolder, and a file once gio has read it (fileProbed), by its
    // content type: a text file through the core editor TUI, run for OWNER,
    // a plugin id, or for the core while OWNER is undefined
    // (PluginLogic.tuiCore), and any other file in its default application.
    // A second request for the same file raises the live editor and answers
    // `ok`; one for another file while that editor is open raises it and
    // answers `reason=busy-other`, as runFor does, so a caller that leaves
    // once its file opened stays. Answers `ok` once the read starts, or the
    // refusal of a path editRoute judged, which ends no DONE; the end of any
    // other open, `ok` or the refusal `refused: file=<path> reason=missing`
    // and its kin, goes to DONE, when given, else to the log when it is no
    // `ok`.
    function openPath(path, line, owner, done) {
        const route = Logic.editRoute(path, line, Paths.home, Paths.configHome);
        if (!route.ok) return route.answer;
        if (route.kind === "folder") return openFolder(route.path, done);
        const file = route.args[0];
        const probe = fileProbeComponent.createObject(root, { path: file.charAt(0) === "/" ? file : Paths.configHome + "/" + file });
        // Assigned after creation: createObject's initial properties turn
        // the route's `args` into a list tuiArgsValid does not read as an
        // array.
        probe.route = route;
        probe.owner = owner;
        probe.done = done === undefined ? null : done;
        probe.running = true;
        return "ok";
    }

    // The core editor on ROUTE's file, run for OWNER (openPath).
    function openEditor(route, owner) {
        const launch = Logic.tuiCore(Logic.CORE_TUIS, coreBin, runner(), "edit", route.args, owner);
        const answer = start(launch, null, undefined);
        recordStarted(launch, route.args);
        const named = Logic.tuiCoreNamed("edit", owner);
        return Logic.tuiArgsShownAnswer(named.key, named.label, answer, route.args, startedArgs);
    }

    // What `gio info` read of a file, COMPLETION its { code, status }, null
    // for a read that never started, OUTPUT its standard output, ERRORS its
    // standard error, in the C locale: `missing` for a path gio finds
    // nothing at, `unreadable` for a read that failed to start, to run or
    // to say, such as one the folder's permissions refuse, `not-a-file` for what is neither a file nor a
    // folder, `program` for a type that runs when opened, by the canonical
    // name gio reads, never an alias, such as a Windows or Linux
    // executable, a Windows shortcut or installer, or a Java or Flatpak bundle,
    // since a notification's sender chooses the path of a link on its
    // card and a default application would run it, `editor` for a
    // text type, every text/* type and the text formats the shared MIME
    // database files elsewhere, and `default` for the rest, which open in
    // their default application, a folder in the file manager. gio reads
    // the type from the content when the name says none, so a text file
    // with no extension is text.
    function fileKind(completion, output, errors) {
        if (completion === null) return "unreadable";
        if (completion.status !== 0 || completion.code !== 0)
            return /No such file or directory|Not a directory/.test(errors) ? "missing" : "unreadable";
        const kind = /^\s*standard::type: (\d+)$/m.exec(output);
        const type = /^\s*standard::content-type: (\S+)$/m.exec(output);
        if (kind === null || type === null) return "unreadable";
        if (kind[1] !== "1" && kind[1] !== "2") return "not-a-file";
        const programs = ["application/x-executable", "application/x-pie-executable", "application/x-sharedlib", "application/vnd.appimage",
            "application/x-ms-dos-executable", "application/x-msdos-program", "application/x-msdownload", "application/vnd.microsoft.portable-executable",
            "application/x-bat", "application/x-msi", "application/x-ms-shortcut", "application/java-archive", "application/x-java-archive", "application/x-java-jnlp-file",
            "application/vnd.flatpak", "application/vnd.flatpak.ref", "application/vnd.flatpak.repo"];
        if (programs.indexOf(type[1]) !== -1) return "program";
        const texts = ["application/json", "application/toml", "application/x-shellscript", "application/xml", "application/yaml", "application/x-yaml", "application/javascript", "application/x-desktop", "application/x-zerosize",
            "application/x-perl", "application/x-ruby", "application/x-php", "application/x-powershell", "application/sql"];
        return type[1].indexOf("text/") === 0 || texts.indexOf(type[1]) !== -1 ? "editor" : "default";
    }

    // The end of the read of PROBE's file, COMPLETION, OUTPUT and ERRORS as
    // fileKind takes them: the editor, the default application or a
    // refusal, whose answer goes to the probe's `done` or, without one,
    // to the log.
    function fileProbed(probe, completion, output, errors) {
        const kind = fileKind(completion, output, errors);
        let answer;
        if (kind === "editor") answer = openEditor(probe.route, probe.owner);
        else if (kind === "default") answer = Capabilities.runDetached(DesktopLaunch.open(probe.path));
        else answer = "refused: file=" + JSON.stringify(probe.path) + " reason=" + kind;
        if (probe.done !== null) probe.done(answer);
        else if (answer !== "ok") console.warn("tui: " + answer);
    }

    // A saved capture is an absolute filename from the worker. Keep it in
    // one environment assignment and check its parent before opening it.
    function showInFolder(file) {
        if (typeof file !== "string" || !file.startsWith("/") || file.endsWith("/") || file.includes("\u0000"))
            return "refused: tui=showInFolder reason=path";
        return openFolder(file.slice(0, file.lastIndexOf("/")) || "/", undefined, file);
    }

    // Opens PATH, an absolute folder path, in the
    // default file manager once `test -d` finds a folder there: gio drops a
    // trailing `/`, so a path naming a file would open that file in its
    // default application, and a notification's sender chooses the path of
    // a link on its card. Answers `ok` once the check starts, as
    // runDetached answers once gio starts; the check's end goes to DONE, when
    // given, else to the log (folderChecked).
    function openFolder(path, done, showFile) {
        const check = folderCheckComponent.createObject(root, { path: path, showFile: showFile === undefined ? "" : showFile });
        check.done = done === undefined ? null : done;
        check.running = true;
        return "ok";
    }

    // The end of the folder check of PATH, COMPLETION its { code, status },
    // null for a check that never started: exit 0 opens the folder, any
    // other end opens nothing and answers `refused: file=<path>
    // reason=not-a-folder`, or `reason=unreadable` for a check that never
    // started. The answer goes to DONE, when not null, else to the log when
    // it is no `ok`.
    function folderChecked(path, completion, done, showFile) {
        let answer;
        if (completion === null) answer = "refused: file=" + JSON.stringify(path) + " reason=unreadable";
        else if (completion.status !== 0 || completion.code !== 0) answer = "refused: file=" + JSON.stringify(path) + " reason=not-a-folder";
        else {
            const argv = DesktopLaunch.open(path);
            answer = Capabilities.runDetached(showFile === "" ? argv : ["env", "VGS_SHOW_FILE=" + showFile].concat(argv));
        }
        if (done !== null) done(answer);
        else if (answer !== "ok") console.warn("tui: " + answer);
    }

    // The state a request is judged against, with the id a launch gets:
    // the time and a count, unique across the shell's restarts.
    function runner() {
        launches += 1;
        return {
            launcher: launcher,
            busy: Logic.tuiBusyKeys(recordStore.runs, pending.map(p => p.key)),
            run: Date.now() + "-" + launches
        };
    }

    // The run id of core TUI NAME's latest ended run, "" before one ended,
    // whoever opened it. Bindable: a core owner whose state a run changes
    // reads it again when this changes, a run the launcher opened included.
    function coreEnded(name) {
        const keys = recordStore.runs.keys;
        const key = "core/" + name;
        return Object.prototype.hasOwnProperty.call(keys, key) && keys[key].ended !== null ? keys[key].ended.run : "";
    }

    // Keep records and pending from the same publication, as stateOf does.
    function coreRunning(name) {
        return Logic.tuiState(recordStore.runs, Logic.CORE_OWNER,
            [name], pending.map(p => p.key))[name].running;
    }

    // The calling plugin's own TUIs' state, one frozen copy per read: its
    // scripts' and its file actions' editor runs (PluginLogic.tuiStateNames),
    // a run live from its launch, before any record of it is listed.
    function stateOf(ctx) {
        return frozen(Logic.tuiState(recordStore.runs, ctx.id, Logic.tuiStateNames(ctx.manifest), pending.map(p => p.key)));
    }

    function start(launch, ctx, done) {
        if (!launch.ok) {
            switch (launch.action) {
            case "none":
                break;
            case "probe":
                probe();
                break;
            case "focus":
                focus(launch.key);
                break;
            default:
                throw new Error("tui: refusal action " + JSON.stringify(launch.action) + " is not one of " + Logic.TUI_ACTIONS.join(", "));
            }
            return launch.answer;
        }
        const process = launcherComponent.createObject(root);
        process.key = launch.key;
        process.run = launch.run;
        // Assigned after creation: a list handed to createObject crosses a
        // QVariant conversion.
        process.command = [root.coreBin + "/vgshell-tui"].concat(launch.argv);
        if (done !== undefined) wait(ctx, launch.run, done);
        pending = pending.concat([{ key: launch.key, run: launch.run }]);
        launching = launching.concat([process]);
        process.running = true;
        return "ok";
    }

    // A `done` waiting for RUN, dropped with the lifetime of CTX, the
    // instance that asked, or kept for the shell's life when CTX is null,
    // the core's own request.
    function wait(ctx, run, done) {
        let release = () => {};
        const waiter = recordStore.addWaiter(ctx === null ? "core" : ctx.id, run, result => {
            release();
            done(result);
        });
        if (ctx !== null) {
            release = ctx.onDispose(() => recordStore.releaseWaiter(waiter));
        }
    }

    function finish(process, stderr) {
        const line = Logic.tuiLaunchOutcome(process.key, process.completion, stderr);
        if (line !== "") console.error(line);
        // A detached run says nothing about the terminal launcher.
        if (process.key !== Logic.AUTO_UPDATE_KEY)
            launcher = Logic.tuiLauncherAfter(launcher, process.completion);
        launching = launching.filter(p => p !== process);
        const failed = Logic.tuiLaunchDone(process.completion);
        if (failed !== null) {
            pending = pending.filter(p => p.run !== process.run);
            recordStore.deliver(process.run, failed);
        } else {
            recordStore.launched(process.key, process.run);
        }
        process.destroy();
    }

    // Brings the window of KEY's live run into view. A key busy only because its
    // launcher still waits has no window yet. A live run with no window is
    // looked for among the dead once: a presenter killed outright leaves a
    // running record that only `vgshell-tui reap` ends. The windows come
    // from Hyprland's reply: Quickshell's Hyprland.toplevels can keep a
    // closed window.
    function focus(key) {
        const slot = Object.prototype.hasOwnProperty.call(recordStore.runs.keys, key) ? recordStore.runs.keys[key] : null;
        if (slot === null || slot.running === null) return;
        const window = slot.running.window;
        Compositor.readWindows(state => root.windowsRead(key, window, state));
    }

    function windowsRead(key, window, state) {
        if (!state.ok) {
            console.error("tui: focus=unread tui=" + key + " " + state.error);
            return;
        }
        const found = Logic.tuiWindow(windows(state.clients), window);
        switch (found.state) {
        case "found":
            Compositor.reveal([found.address], false);
            break;
        case "none":
            console.warn("tui: focus=none tui=" + key);
            recordStore.reap();
            break;
        case "ambiguous":
            console.warn("tui: focus=ambiguous tui=" + key + " windows=" + found.count);
            break;
        default:
            throw new Error("tui: window state " + JSON.stringify(found.state) + " is not one of found, none, ambiguous");
        }
    }

    // CLIENTS, Hyprland's `j/clients` reply, as tuiWindow reads windows.
    function windows(clients) {
        return clients.map(client => ({ address: String(client.address), appId: String(client["class"]), title: String(client.title) }));
    }

    // A launch whose run has a record is no longer pending. It reads the
    // record owner's runs, not a binding on them: this handler runs from
    // their change signal, before such a binding need have followed it.
    function recordsChanged() {
        pending = pending.filter(p => !Object.prototype.hasOwnProperty.call(recordStore.runs.runs, p.run));
    }

    // One probe at a time: a request refused while one runs starts none.
    function probe() {
        if (prober.running) return;
        prober.completion = null;
        prober.running = true;
    }

    function frozen(value) {
        if (value === null || typeof value !== "object") return value;
        for (const key of Object.keys(value)) frozen(value[key]);
        return Object.freeze(value);
    }

    // The launchers running, the launcher state, the runs and the waiting
    // callbacks, for the lending record.
    function record() {
        const recordState = recordStore.record();
        return {
            launching: launching.map(p => p.key),
            pending: pending.map(p => p.key),
            launcher: launcher,
            probing: prober.running,
            reaping: recordState.reaping,
            runs: recordState.runs,
            waiters: recordState.waiters,
            waits: recordState.waits
        };
    }

    TuiRecords {
        id: recordStore
        recordDir: root.recordDir
        coreBin: root.coreBin
        onRunsChanged: root.recordsChanged()
        onSettledChanged: if (root.autoRequest !== null) Qt.callLater(root.checkAutoWait)
    }

    // A command that fails to start emits only runningChanged, so the end
    // is read there: no exit recorded is a failed start.
    Process {
        id: prober
        property var completion: null
        command: [root.coreBin + "/vgshell-tui", "check"]
        stderr: StdioCollector { id: probeErrors }
        onExited: (code, status) => { prober.completion = { code: code, status: status }; }
        onRunningChanged: {
            if (running) return;
            const line = Logic.tuiProbeOutcome(prober.completion, probeErrors.text);
            if (line !== "") console.error(line);
            root.launcher = Logic.tuiLauncherAfter(root.launcher, prober.completion);
        }
    }

    // `test -d PATH`, PATH absolute, so never read as an option. Quickshell
    // 0.3.1 reports a failed start only through runningChanged, so the end
    // is judged there.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/Process
    Component {
        id: folderCheckComponent
        Process {
            id: check
            property string path: ""
            property string showFile: ""
            property var done: null
            property var completion: null
            command: ["test", "-d", check.path]
            onExited: (code, status) => { check.completion = { code: code, status: status }; }
            onRunningChanged: {
                if (running) return;
                root.folderChecked(check.path, check.completion, check.done, check.showFile);
                check.destroy();
            }
        }
    }

    // `gio info` of PATH, absolute, for the type and kind fileKind reads. As
    // the folder check, it reports a failed start only through
    // runningChanged.
    Component {
        id: fileProbeComponent
        Process {
            id: probe
            property string path: ""
            property var route: null
            property var owner: undefined
            property var done: null
            property var completion: null
            command: ["gio", "info", "-a", "standard::type,standard::content-type", "--", probe.path]
            environment: ({ LC_ALL: "C" })
            stdout: StdioCollector { id: probeOutput }
            stderr: StdioCollector { id: probeErrors }
            onExited: (code, status) => { probe.completion = { code: code, status: status }; }
            onRunningChanged: {
                if (running) return;
                try {
                    root.fileProbed(probe, probe.completion, probeOutput.text, probeErrors.text);
                } finally {
                    probe.destroy();
                }
            }
        }
    }

    // A command that fails to start emits only runningChanged, as the
    // launcher's below.
    Component {
        id: sshLauncherComponent
        Process {
            id: sshProcess
            property string key: ""
            property var done: null
            property var completion: null
            property var focusBoundary: null
            // StdioCollector closes before runningChanged on exit, as the
            // file probe above. Collect before launch, including empty output.
            // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/StdioCollector
            stdout: StdioCollector { id: sshOutput }
            stderr: StdioCollector { id: sshErrors }
            onExited: (code, status) => { sshProcess.completion = { code: code, status: status }; }
            onRunningChanged: {
                if (running) return;
                root.sshFinished(sshProcess, sshOutput.text, sshErrors.text);
            }
        }
    }

    Component {
        id: sshParentsComponent
        Process {
            id: parents
            property var pid: 0
            property var done: null
            property var completion: null
            property var focusBoundary: null
            command: ["ps", "-e", "-o", "pid=,ppid="]
            environment: ({ LC_ALL: "C", PS_PERSONALITY: "linux" })
            stdout: StdioCollector { id: parentOutput }
            onExited: (code, status) => { parents.completion = { code: code, status: status }; }
            onRunningChanged: {
                if (running) return;
                try {
                    root.sshParentsRead(parents.pid, parents.done, parents.focusBoundary, parents.completion, parentOutput.text);
                } finally {
                    parents.destroy();
                }
            }
        }
    }

    Component {
        id: launcherComponent
        Process {
            id: process
            property string key: ""
            property string run: ""
            property var completion: null
            stderr: StdioCollector { id: errors }
            onExited: (code, status) => { process.completion = { code: code, status: status }; }
            onRunningChanged: {
                if (running) return;
                root.finish(process, errors.text);
            }
        }
    }
}
