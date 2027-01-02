import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import "AccountProviders.js" as Providers
import "AccountStatus.js" as Words
import "SetupGate.js" as Gate

// One metadata reader. An accounts TUI end, a sign-in's end, a key write
// or a keyring change invalidates its old discovery. It
// publishes the accounts, the brain choices and the AI apps and models on this computer
// list in the page's words, and holds the stored keys for KeyEditor's
// Accounts and keys list; a failure's safe cause goes to the log alone. A second
// reader, the chosen sign-in's model list, runs only as the Settings window
// shows the Jarvis page or while the console is open (consoleShown).
Item {
    id: root
    property var shell: null
    property Item keyring: null
    property var queuedMetadataOnly: null
    readonly property bool pending: queuedMetadataOnly !== null
    property bool metadataOnly: false
    property var completion: ({ kind: "starting" })
    property var diagnostic: ({ kind: "collected", text: "" })
    property string output: ""
    property var modelAccess: ({ kind: "checking" })
    // The stored cloud voice keys of the last read, each with its provider,
    // undefined while no read has an answer: before the first one and after
    // a failed one.
    property var voiceKeys: undefined
    // The stored keys of the last read (Accounts.status `keys`), undefined
    // while no read has an answer.
    property var keyList: undefined
    // Whether a key removal cleared the Voice key, which then waits for the
    // user's own choice: no sole key left is chosen for it until the Voice
    // provider or the Voice key changes (Jarvis decision, VGS-2335).
    property bool voiceCleared: false
    // The provider of each offered AI model choice by its id, from the last
    // read; none before its answer and after a failed one.
    property var providers: ({})
    // The account's identity is independent of whether the listener was up
    // when we last read the list. Never guess it from a display label.
    property string ollama: ""
    property var localIds: []
    readonly property string brain: shell === null ? "" : shell.settings.brain
    // The sign-in and the model save() last saw, null before its first
    // sight of them.
    property var seenBrain: null
    property var seenModel: null
    onBrainChanged: Qt.callLater(save)
    // Whether the console is open, which offers the list's model and
    // effort choices as the page does (Service.qml `console-choices`).
    property bool consoleShown: false
    // The sign-in whose model list the page or the console wants: the
    // chosen one while either shows, else none. Nothing else starts a list
    // read: not the shell's start and not another setting's change.
    readonly property string wanted: shell !== null && (shell.status.viewed || consoleShown) ? brain : ""
    onWantedChanged: readList(shell !== null && shell.status.viewed || listed.kind === "failed")
    // The last read, of sign-in `brain`, kept while nothing shows: `kind` is
    // "reading" until it ends, then readOffers' answer; "none" before the
    // first read and after an accounts change (forgetList).
    property var listed: ({ brain: "", kind: "none" })
    // The chosen sign-in's own read: one for another sign-in counts as none.
    readonly property var list: listed.brain === brain ? listed : ({ kind: "none" })
    // The page's model and effort choices, the model a model field shows,
    // and the model and effort a read list saves.
    readonly property var choice: Providers.modelChoice(shell === null ? ({ model: "", effort: "" }) : shell.settings, list, providers[brain])
    onChoiceChanged: publishChoice()
    readonly property var tuiState: shell === null ? null : shell.tui.state["accounts"]
    readonly property var signInState: shell === null ? null : shell.tui.state["sign-in"]
    readonly property var endedAt: tuiState === null || tuiState === undefined ? null : tuiState.endedAt
    readonly property var signInEndedAt: signInState === null || signInState === undefined ? null : signInState.endedAt
    // The Voice key choices are the keys of the selected cloud voice's
    // provider, so a change of Voice service publishes them again from the
    // last read. configure.set replaces `shell`, which this binding reads,
    // so the publication waits for the event loop (see save()).
    readonly property string voiceKeyProvider: voice === null ? "" : voice.provider
    // The cloud voice the settings name (AccountProviders.cloudVoice), null
    // for Local or without a shell.
    readonly property var voice: shell === null ? null : Providers.cloudVoice(shell.settings.voiceProvider)
    onVoiceKeyProviderChanged: {
        voiceCleared = false;
        Qt.callLater(republishVoice);
    }
    readonly property string voiceAccount: shell === null ? "" : shell.settings.voiceAccount
    onVoiceAccountChanged: if (voiceAccount !== "") voiceCleared = false
    readonly property string program: String(Qt.resolvedUrl("backend/accounts.js")).replace(/^file:\/\//, "")
    onShellChanged: refresh()
    onEndedAtChanged: if (endedAt !== null) keysChanged()
    onSignInEndedAtChanged: if (signInEndedAt !== null) { refresh(); forgetList(); }
    // Configuration checks refresh the daemon. Keyring events read metadata only.
    signal refreshed()

    Connections {
        target: root.keyring
        function onKeyringChanged() { root.refresh(true); }
    }

    // Write the model and effort the page's state asks for. A model belongs
    // to its sign-in's list: a sign-in changed on the page drops the saved
    // model and effort, the first sight of the saved sign-in is no change,
    // and a read list saves its choice while the page shows. Without the
    // page a write ends the conversation, which the console does only after
    // asking, so a read saves nothing then and leaves an unset model unset,
    // except the effort of a model changed to another one: that change has
    // ended the conversation already. configure.set replaces `shell`
    // before it returns, so a call from the change handler of `brain` or
    // `choice` updates that binding inside its own update: Qt logs a
    // binding loop and keeps the old value, as a run of
    // scripts/qml-tests/tst_jarvis_accounts.qml under qmltestrunner 6.11.2
    // shows. Qt.callLater runs this once the engine is back in the event
    // loop, one call for the changes of a turn
    // (https://doc.qt.io/qt-6/qml-qtqml-qt.html#callLater-method), so it
    // judges the sign-in, the list and the settings it finds then.
    function save() {
        if (shell === null) return;
        const changed = seenBrain !== null && seenBrain !== brain && shell.status.viewed;
        const modelChanged = seenModel !== null && seenModel !== shell.settings.model && shell.settings.model !== "";
        seenBrain = brain;
        seenModel = shell.settings.model;
        const fills = shell.status.viewed || modelChanged;
        const wanted = changed ? { model: "", effort: "" } : list.kind === "read" && fills ? choice : shell.settings;
        for (const key of ["model", "effort"])
            if (wanted[key] !== shell.settings[key] && shell.configure.set(key, wanted[key]) !== "ok")
                console.warn("jarvis-accounts: model-selection=refused");
    }

    // The setup and removal windows have already asked. Keep the previous
    // provider and model first, reusing its list name when it was there.
    function applyLocalModel(model, noCloud) {
        if (shell === null || ollama === "" || !model) return false;
        const saved = shell.settings;
        const same = row => row.brain === saved.brain && row.model === saved.model;
        const local = row => localIds.includes(row.brain);
        let fallbacks = noCloud ? saved.fallbacks.filter(local) : saved.fallbacks;
        if (saved.brain !== "" && (!noCloud || local(saved)) && !same({ brain: ollama, model })) {
            let previous = fallbacks.find(same);
            if (previous === undefined) {
                let n = 1;
                while (fallbacks.some(row => row.name === String(n))) n++;
                previous = { name: String(n), brain: saved.brain, model: saved.model };
            }
            fallbacks = [previous].concat(fallbacks.filter(row => !same(row)));
        }
        return saveLocalChoice({ fallbacks, brain: ollama, model, effort: "" });
    }

    // Only names the removal actually returned belong to this operation.
    function removeLocalModels(names) {
        if (shell === null || ollama === "" || !Array.isArray(names)) return false;
        const saved = shell.settings;
        const removed = row => row.brain === ollama && names.includes(row.model);
        const fallbacks = saved.fallbacks.filter(row => !removed(row));
        if (!removed(saved))
            return saveLocalChoice({ fallbacks, brain: saved.brain, model: saved.model, effort: saved.effort });
        const index = fallbacks.findIndex(row => row.brain !== "");
        const next = index < 0 ? { brain: "", model: "" } : fallbacks.splice(index, 1)[0];
        return saveLocalChoice({ fallbacks, brain: next.brain, model: next.model, effort: "" });
    }

    // Each write replaces shell. Record the final choice before the queued
    // save() sees a changed sign-in and clears the model we just selected.
    function saveLocalChoice(next) {
        const saved = shell.settings;
        const written = [];
        let ok = true;
        for (const key of ["fallbacks", "brain", "model", "effort"]) {
            if (JSON.stringify(saved[key]) === JSON.stringify(next[key])) continue;
            if (shell.configure.set(key, next[key]) !== "ok") {
                ok = false;
                for (const undo of written.reverse())
                    if (shell.configure.set(undo, saved[undo]) !== "ok")
                        console.warn("jarvis-accounts: local-model-restore=refused key=" + undo);
                break;
            }
            written.push(key);
        }
        seenBrain = shell.settings.brain;
        seenModel = shell.settings.model;
        if (ok) keysChanged();
        return ok;
    }

    function publishChoice() {
        if (shell === null) return;
        const replies = [shell.status.set("models", choice.models), shell.status.set("modelShown", choice.shown),
            shell.status.set("efforts", choice.efforts)];
        if (replies.some(reply => !shell.status.isOk(reply)))
            throw new Error("jarvis-accounts: status=refused");
        if (replies.some(reply => reply !== "ok")) return;
        Qt.callLater(save);
    }

    // Start the read `wanted` names, unless the kept read is that sign-in's
    // and AGAIN does not ask for a fresh one: the console reads a sign-in's
    // list once, not on each open, since a CLI sign-in's read starts its
    // vendor's program, and Copilot's leaves a session in the account's
    // history (CopilotHarness.models). The page's show asks again, and so
    // does the next show after a failed read (onWantedChanged), whose cause,
    // such as a local server that was not running yet, can pass by then; the
    // failed read's own end does not, so it starts no loop. One program runs at a
    // time: a running read runs to its end, where its helper removes its
    // program's private folder, keeps its answer for its own sign-in, and
    // starts the read wanted then.
    function readList(again) {
        if (wanted === "" || listed.brain === wanted && listed.kind !== "none" && !again) return;
        if (lister.running) {
            lister.again = true;
            return;
        }
        listed = { brain: wanted, kind: "reading" };
        lister.output = "";
        lister.command = ["node", program, "--tree", Quickshell.shellDir + "/..", "models", wanted];
        lister.running = true;
    }

    // A change of the accounts or keys: read them again, and forget the
    // kept model list, which the change can change.
    function keysChanged() {
        refresh();
        forgetList();
    }

    // An accounts change can change any sign-in's list: the kept read goes,
    // and a shown page or console reads again.
    function forgetList() {
        listed = { brain: "", kind: "none" };
        readList(false);
    }

    function listRead(text) {
        if (listed.kind !== "reading") return;
        let answer;
        try { answer = JSON.parse(text); } catch (error) { answer = { kind: "failed", reason: "helper" }; }
        if (answer.kind === "failed") console.warn("jarvis-accounts: models=" + answer.reason);
        listed = Object.assign({ brain: listed.brain }, answer);
    }

    function refresh(onlyMetadata = false) {
        if (shell === null) return;
        if (probe.running) {
            // A configuration refresh also reads metadata, so it takes precedence.
            queuedMetadataOnly = queuedMetadataOnly !== false && onlyMetadata;
            return;
        }
        queuedMetadataOnly = null;
        metadataOnly = onlyMetadata;
        completion = { kind: "starting" };
        diagnostic = { kind: "collected", text: "" };
        output = "";
        probe.command = ["node", program, "--tree", Quickshell.shellDir + "/..", "presence", JSON.stringify(Providers.keyPresence(name => Quickshell.env(name)))];
        probe.running = true;
    }
    // The Voice key choices for KEYS, the last read's cloud voice keys,
    // under the Voice service the settings name now, and the key Jarvis
    // selects for the user. KEYS holds only present references.
    // configure.set writes the plugin's row through the core writer. A
    // queued refresh can publish status, but cannot select a stale key. A
    // Voice key a removal cleared stays unchosen (voiceCleared).
    function publishVoice(keys) {
        const voice = Providers.cloudVoice(shell.settings.voiceProvider);
        const voiceChoices = Gate.voiceKeys(keys, voice);
        const choices = shell.status.set("voiceAccounts", voiceChoices);
        if (!shell.status.isOk(choices)) throw new Error("jarvis-accounts: status=refused");
        if (choices !== "ok") return false;
        const chosen = pending || voiceCleared && shell.settings.voiceAccount === "" ? null : Gate.voiceChoice(keys, voice, shell.settings.voiceAccount);
        if (chosen !== null && chosen !== shell.settings.voiceAccount && shell.configure.set("voiceAccount", chosen) !== "ok")
            console.warn("jarvis-accounts: voice-selection=refused");
        return true;
    }
    function republishVoice() {
        if (shell !== null && voiceKeys !== undefined) publishVoice(voiceKeys);
    }
    function publish() {
        const code = completion.kind === "exited" ? completion.code : -1;
        try {
            if (code !== 0) throw new Error("probe");
            const value = JSON.parse(output);
            modelAccess = Gate.accountAccess(value.accounts);
            voiceKeys = value.voiceAccounts;
            keyList = value.keys;
            providers = value.providers;
            if (typeof value.ollama === "string") ollama = value.ollama;
            if (value.localIds) localIds = Object.values(value.localIds);
            const accounts = value.accounts.map(item => Words.accountHint(item) === "" ? { label: item.label, value: item.value }
                : { label: item.label, value: item.value, hint: Words.accountHint(item) });
            const apps = Words.appRows(value.apps, { kind: "found", partial: value.search.partial });
            const replies = [shell.status.set("accounts", accounts), shell.status.set("brains", value.brains),
                shell.status.set("apps", apps), shell.status.set("copilotMemory", Gate.copilotMemory(value.accounts))];
            if (replies.some(reply => !shell.status.isOk(reply))) throw new Error("status");
            if (replies.some(reply => reply !== "ok")) return false;
            if (!publishVoice(value.voiceAccounts)) return false;
        } catch (error) {
            modelAccess = { kind: "checking" };
            voiceKeys = undefined;
            keyList = undefined;
            providers = {};
            const reason = Providers.probeFailure(completion, diagnostic);
            console.warn(reason);
            const replies = [shell.status.set("accounts", []), shell.status.set("brains", []), shell.status.set("voiceAccounts", []),
                shell.status.set("apps", Words.appRows([], { kind: "failed", reason: reason })),
                shell.status.set("copilotMemory", Gate.copilotMemory([]))];
            if (replies.some(reply => !shell.status.isOk(reply))) throw new Error("jarvis-accounts: status=refused");
            if (replies.some(reply => reply !== "ok")) return false;
        }
        if (!root.metadataOnly) refreshed();
        return true;
    }
    Process {
        id: probe
        clearEnvironment: true
        environment: ({
            PATH: Quickshell.env("PATH"), HOME: Quickshell.env("HOME"),
            XDG_CONFIG_HOME: Quickshell.env("XDG_CONFIG_HOME"), XDG_STATE_HOME: Quickshell.env("XDG_STATE_HOME"),
            XDG_DATA_HOME: Quickshell.env("XDG_DATA_HOME"), XDG_RUNTIME_DIR: Quickshell.env("XDG_RUNTIME_DIR"),
            DBUS_SESSION_BUS_ADDRESS: Quickshell.env("DBUS_SESSION_BUS_ADDRESS"),
            CLAUDE_CONFIG_DIR: Quickshell.env("CLAUDE_CONFIG_DIR"), CODEX_HOME: Quickshell.env("CODEX_HOME"),
            COPILOT_HOME: Quickshell.env("COPILOT_HOME"), PI_CODING_AGENT_DIR: Quickshell.env("PI_CODING_AGENT_DIR"),
            LANG: "C.UTF-8"
        })
        stdout: StdioCollector { onStreamFinished: root.output = text }
        stderr: SplitParser {
            splitMarker: ""
            onRead: data => root.diagnostic = Providers.feedDiagnostic(root.diagnostic, data)
        }
        onExited: (code, status) => root.completion = status === 0 ? { kind: "exited", code: code } : { kind: "crashed" }
        onRunningChanged: {
            if (running) return;
            if (root.publish() && root.pending) Qt.callLater(root.refresh, root.queuedMetadataOnly);
        }
    }
    Process {
        id: lister
        // True while a fresh read waits for this one's end.
        property bool again: false
        property string output: ""
        clearEnvironment: true
        environment: probe.environment
        stdout: StdioCollector { onStreamFinished: lister.output = text }
        onRunningChanged: {
            if (running) return;
            root.listRead(output);
            const fresh = again;
            again = false;
            root.readList(fresh);
        }
    }
}
