import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Services.Pipewire
import qs.Commons
import qs.Ui
import "." as Jarvis
import "JarvisProtocol.js" as Protocol
import "AccountProviders.js" as Providers
import "Session.js" as Session
import "SetupGate.js" as Gate
import "WidgetView.js" as View
import "Conversation.js" as Conversation
import "StatusPublication.js" as StatusPublication
import "Composer.js" as Composer

Item {
    id: root
    property var shell: null
    property var lifetime: ({ kind: "new" })
    property int retries: 0
    // While the service's own hello check refused its settings
    // (SetupGate.startRefusal): a retry would send the same hello, so the
    // start stops at once and starts again once the setting changes.
    property var startRefusal: null
    property int childSerial: 0
    property string outputTail: ""
    property string errorTail: ""
    property string cause: ""
    property var releaseTextOffer: null
    property bool destroying: false
    readonly property string textOfferReason: locked ? "Jarvis cannot take a message while the session is locked."
        : cause !== "" ? PageReference.plain(Gate.startCause(cause).lines[0] + " " + Gate.startCause(cause).action)
        : lifetime.kind !== "ready" || !child.running ? "The Jarvis service is not ready. Check its Settings."
        : textSessionReason()
    onTextOfferReasonChanged: refreshTextOffer()

    function textSessionReason() {
        const refusal = Session.sayRefusal(sessionState);
        if (refusal !== "down") return Composer.refusalText(refusal);
        const setup = Gate.readiness(setupAnswer, homePathRead, homeRepair.result, Gate.copyOf(mainReach));
        const blocked = ["setupHome", "setupVoice", "setupModel"].map(key => setup[key])
            .find(row => row.tone === "warning" || row.tone === "danger");
        return blocked === undefined ? Composer.refusalText(refusal)
            : "Jarvis is not ready. " + PageReference.plain(blocked.hint || blocked.text);
    }

    function refreshTextOffer() {
        if (releaseTextOffer !== null) { releaseTextOffer(); releaseTextOffer = null; }
        if (shell === null || destroying) return;
        releaseTextOffer = shell.handoff.offer("compose", textOfferReason === "" ? text => root.composeDraft(text) : null, textOfferReason);
    }

    function composeDraft(text) {
        if (textOfferReason !== "") return { ok: false, reason: textOfferReason };
        // Ask the already open console first, so an occupied composer can
        // refuse with its own cause before any summon changes the view.
        const answer = shell.ipc.call("compose-draft", text);
        if (answer !== "unknown: compose-draft") {
            const result = JSON.parse(answer);
            if (!result.ok) return result;
            const shown = shell.surfaces.summon("window", "{}");
            return { ok: shown === "ok", reason: shown === "ok" ? "" : "The Jarvis console could not open." };
        }
        const reply = shell.surfaces.summon("window", JSON.stringify({ text: text }));
        return { ok: reply === "ok", reason: reply === "ok" ? "" : "The Jarvis console could not accept this draft. Check its Settings." };
    }
    // The daemon writes diagnostics to stderr and keeps running. The last
    // complete warning becomes the cause only if the daemon then exits,
    // even when that exit writes no line of its own.
    property string lastDiagnostic: ""
    property var audioHealth: ({ kind: "reading" })
    property var echoCancel: null
    // The user is told once that the microphone closes during replies. A
    // failed send spends that one try too, so no later Talk repeats it; the
    // Details rows keep the reading.
    property bool interruptionNoticed: false
    property var sessionState: null
    property var conversationLog: []
    property double conversationStarted: 0
    property var answerChunks: null
    // Jarvis's reply card under the bar J on the focused output, which the
    // widget's ReplyCard draws from the `replyCard` status: what it shows
    // (WidgetView.replyCard) until `replyCard.duration` after its answer
    // settles, held while the pointer is on it (`reply-hover`). The service
    // owns it, so the card's click and the console shortcut open the
    // console at the same answer (summonConsole). WidgetView.replyCard
    // shows it only while the orb is hidden.
    readonly property var replyWanted: shell === null || sessionState === null ? null
        : View.replyCard(conversationLog, sessionState, childSerial + ":" + sessionState.history.epoch,
            replyCaption, Providers.cloudVoice(shell.settings.voiceProvider))
    // The caption the transcript status holds, kept here so the card's
    // decision reads no status it writes beside.
    property var replyCaption: null
    // The muted duplex answer belongs only to the overlay. The voice's
    // transcript alone feeds History and the bar.
    property var displayAnswer: null
    property string replyDismissed: ""
    property bool replyHovered: false
    readonly property var replyShown: replyWanted !== null && replyWanted.key !== replyDismissed
        ? Object.assign({ output: focusedOutput }, replyWanted) : null
    // The whole decision, so a change of words alone, as a retried device
    // turning into a fault, republishes the card; its `key` alone names it.
    readonly property string replyKey: replyShown === null ? "" : JSON.stringify(replyShown)
    onReplyKeyChanged: {
        // A card that left under the pointer hears no leave.
        if (replyShown === null) replyHovered = false;
        replyHoldUpdate();
        if (shell === null) return;
        const reply = StatusPublication.write(shell.status, "replyCard", replyShown);
        if (!shell.status.isOk(reply)) throw new Error("jarvis: " + reply);
    }
    onReplyHoveredChanged: replyHoldUpdate()
    // A new answer, its settling and the pointer's leaving each start the
    // whole hold again.
    function replyHoldUpdate() {
        if (replyShown !== null && replyShown.settled && !replyHovered) replyHold.restart();
        else replyHold.stop();
    }
    // VGS's shared hover delay (Tokens.js `tooltip.delay`): a pointer that
    // rests on the orb that long names its state (Bubble's orbPointed).
    // The overlay binds its own look, which reads no other theme value.
    readonly property int hoverDelay: Theme.tooltip.delay
    Timer {
        id: replyHold
        interval: Theme.replyCard.duration
        onTriggered: if (root.replyShown !== null) root.replyDismissed = root.replyShown.key
    }
    // A fault the card shows on the J's output: the overlay's hidden-orb
    // fault line steps aside while it shows (owner, VGS-2339).
    readonly property bool replyFaultCarded: replyShown !== null && replyShown.mode === "fault" && barIndicator !== "gone"
    // Survives daemon restarts and new conversations within this service.
    property var modelNotices: new Set()
    property var setupAnswer: ({ kind: "checking" })
    // The daemon's last instructions reading, null before one arrives.
    property var instructionsShown: null
    // The daemon's last home-drift message, null before one. The Jarvis
    // package row shows it only while it ran for the folder the setting
    // names now (SetupGate.driftKind).
    property var driftShown: null
    // A drift reading the Settings page's opening or a finished Update asked
    // for, sent once the daemon is ready (deliverDrift).
    property bool driftWanted: false
    // Whether the Home folder step reads Done: the Agent fleet row offers
    // the home's setup route only then (SetupGate.fleetRoute), so a change
    // publishes that row again.
    property bool homeReady: false
    // A role reading can outlive a Home folder selection. Keep its source
    // home with it so session actions can require a matching reading.
    property var roleReading: null
    readonly property var mainReach: shell !== null && roleReading !== null && roleReading.home === shell.settings.home
        ? roleReading.reach : null
    // The role changes what each satellite row offers (SetupGate.copyOf).
    onMainReachChanged: {
        if (!publishShellSetup() || shell === null) return;
        if (publishInstructions() && publishStartText()) publishReplies();
    }
    onHomeReadyChanged: fleetRuntime.republish()
    // The daemon's last start-text message's size, null before one: its row
    // follows the status after it too.
    property var startTextShown: null
    // The daemon's last replies message, null before one: its rows show it
    // only while it ran for the home the daemon judges now.
    property var repliesShown: null
    readonly property bool replyWritesReady: shell !== null && !locked && lifetime.kind === "ready" && cause === "" && child.running
        && mainReach !== null && mainReach.kind === "main"
    onReplyWritesReadyChanged: if (shell !== null && !destroying) publishReplies()
    // The Voice step's last published value, which shapes the Local voice
    // row (SetupGate.localVoiceStep).
    property var voiceStep: Gate.readiness({ kind: "checking" }).setupVoice
    // How many voices the daemon offers the Voice setting, from its last
    // voices message; 0 before one.
    property int voiceOffers: 0
    // The facts the ElevenLabs voices row and the Voice provider hint follow,
    // as text, so only a changed fact publishes them again.
    readonly property string elevenLabsFacts: shell === null ? "" : JSON.stringify([voiceProvider,
        accountReader.voiceKeys === undefined ? null : accountReader.voiceKeys, shell.settings.voiceAccount, setupAnswer, voiceOffers])
    onElevenLabsFactsChanged: publishElevenLabs()
    readonly property string voiceProvider: shell !== null ? shell.settings.voiceProvider : ""
    onVoiceProviderChanged: {
        publishVoiceRoute();
        publishEchoCancel();
    }
    readonly property bool holdToTalk: shell !== null && shell.settings.holdToTalk
    onHoldToTalkChanged: publishEchoCancel()
    property var homeMessage: ({ homes: [], current: "" })
    property var homePathRead: ({ kind: "empty" })
    onHomePathReadChanged: {
        if (shell === null) return;
        if (instructionsShown !== null) publishInstructions();
        if (startTextShown !== null) publishStartText();
    }
    readonly property string selectedHome: shell === null ? "" : shell.settings.home
    onSelectedHomeChanged: {
        const operation = ownerAskOperation();
        if (operation !== null && operation.home !== selectedHome) setOwnerAskOperation(null);
        // The list outlives a daemon, never its home. The daemon reads again
        // for each new text of the setting, also one that names the same
        // folder (OwnerAsks.setHome).
        if (shell !== null && lifetime.kind !== "new") {
            ownerTasks = StatusPublication.tasksEmpty();
            showOwnerTasks();
        }
        resolveHomePath();
        // A daemon that reports no role leaves the new home's role to its
        // owner's one-shot read (readRoleAlone).
        if (daemonSilent) readRoleAlone();
    }
    // The request handlers, built on the first request; see requestHandlers().
    property var requests: null
    property var bubbles: []
    property var indicatorDelivery: ({ kind: "unknown" })
    property var indicatorObservations: []
    // Quickshell's asynchronous j/monitors reply can restore the focus it
    // read before a focusedmon event (HyprlandMonitor::updateFromObject).
    // Use its model only until the service gets a fresh reading or a focus
    // event of its own.
    property var outputFocus: null
    readonly property string focusedOutput: outputFocus !== null ? outputFocus
        : Hyprland.focusedMonitor === null ? "" : Hyprland.focusedMonitor.name
    readonly property bool focusSeedNeeded: shell !== null && outputFocus === null
    onFocusSeedNeededChanged: {
        if (!focusSeedNeeded) return;
        shell.compositor.readWindows(state => {
            if (outputFocus !== null || !state.ok) return;
            const monitor = state.monitors.find(row => row.focused === true);
            outputFocus = monitor === undefined ? "" : monitor.name;
        });
    }
    readonly property bool bubbleWanted: !lockObservation() && lifetime.kind === "ready" && cause === ""
        && sessionState !== null && Session.indicatorWanted(sessionState)
        && (sessionState.visibility.kind !== "hidden" || sessionState.approval.kind === "held" || sessionState.fault.kind !== "none" && !replyFaultCarded)
    readonly property bool indicatorPresented: bubbles.some(item => item !== null && item.capturePresented)
    // Only the core bar host publishes these completed frames. Placement,
    // existence and widget-originated IPC are not presentation evidence.
    readonly property var barPresentations: shell === null ? [] : shell.layers.barIndicators
    readonly property string barIndicator: {
        if (locked || lifetime.kind !== "ready" || cause !== "" || sessionState === null) return "gone";
        const key = String(sessionState.gen);
        const current = barPresentations.filter(row => row.output === focusedOutput
            && (row.key === key + ":present" || row.key === key + ":listening"));
        return current.some(row => row.key === key + ":listening" && row.dot === "success")
            ? "listening" : current.length > 0 ? "present" : "gone";
    }
    // The console's box while the bubble shows or a request waits for an
    // answer, so the bubble on that output stands clear: { output, x, y,
    // width, height } in the logical pixels of a passive layer there, which
    // covers the output less the edges Hyprland reserves; null otherwise.
    property var consoleBox: null
    // How far the console's message box reaches up from the bottom edge of
    // the console's frame, over the orb's strip, which the console reports
    // (Console.qml reportFooter): a held question's card over the console
    // stands above it.
    property real consoleFooter: 0
    // The strip the orb takes from the edge of the console it covers, which
    // the console keeps free (Console.qml): { edge, height } in the
    // console's logical pixels, or null.
    readonly property var orbStrip: {
        const item = bubbles.find(found => found !== null && found.consoleStrip > 0);
        return item === undefined ? null : { edge: item.atTop ? "top" : "bottom", height: item.consoleStrip, card: item.questionReach };
    }
    readonly property string orbStripKey: JSON.stringify(orbStrip)
    onOrbStripKeyChanged: {
        if (shell === null) return;
        const reply = StatusPublication.write(shell.status, "orbStrip", orbStrip);
        if (!shell.status.isOk(reply)) throw new Error("jarvis: " + reply);
    }
    // Each opening/output and each held card needs its own successful read.
    // An empty success means there is no visible console. An unanswered read
    // has no authority to present a card or admit capture.
    readonly property string callKey: bubbleWanted ? JSON.stringify([focusedOutput, sessionState.gen]) : ""
    property string consoleCall: ""
    readonly property bool callPlaced: callKey !== "" && callKey === consoleCall
    readonly property string placementKey: callKey === "" ? "" : JSON.stringify([
        callKey, sessionState.approval.kind === "held" ? sessionState.approval.op : null,
        sessionState.approval.kind === "held" ? sessionState.approval.id : null,
        sessionState.approval.kind === "held" ? sessionState.approval.digest : null])
    property string consoleKey: ""
    property bool consoleReading: false
    property bool consoleReadAgain: false
    property string consoleFailure: ""
    onPlacementKeyChanged: {
        if (placementKey === "") { consoleCall = ""; consoleKey = ""; }
        readConsoleBox();
    }
    property double sentRequirementsRevision: -1
    readonly property var requirementsRevision: shell === null ? -1 : shell.requirements.revision
    readonly property bool locked: lockObservation()
    readonly property var effectiveKeys: shell === null ? null : shell.shortcut.keys
    // Skydive's screen task, the one place the overlay reads it: null, or
    // { name, phase, sharedWith } from the `screenTask` status, a task with
    // no name reading as none and a missing receiver as "".
    readonly property var screenTask: {
        const task = shell === null ? undefined : shell.status.values.screenTask;
        if (task === null || typeof task !== "object" || typeof task.name !== "string" || task.name.trim() === "") return null;
        return { name: task.name.trim(), phase: typeof task.phase === "string" ? task.phase : "",
            sharedWith: typeof task.sharedWith === "string" ? task.sharedWith.trim() : "" };
    }
    // Geometry stays with this service. Only the card's three fields go
    // through status. A stopped turn cannot reacquire its drawing from a
    // report already in flight.
    property var showTask: null
    property var showOwner: null
    onBubbleWantedChanged: if (!bubbleWanted) showTask = null
    onFocusedOutputChanged: showTask = null

    function screenStatus(message) {
        const task = message.screenTask;
        if (task === null || task.op === undefined) {
            showTask = null;
            showOwner = null;
            return task;
        }
        const s = sessionState;
        const card = { name: task.name, phase: task.phase, sharedWith: task.sharedWith };
        if (s === null || message.gen !== s.gen || task.monitor !== focusedOutput) return card;
        if (showOwner === null) {
            const action = s.action;
            if (task.phase !== "working" || action.kind !== "running" || action.tool !== "screen.show"
                    || action.gen !== s.gen || action.brain !== task.op) return card;
            const duplex = s.engine.kind === "duplex";
            if (duplex && s.speech.kind !== "open") return card;
            showOwner = { gen: s.gen, stops: s.stops, source: duplex ? s.speech.op : task.op,
                player: null, privateWindows: shell.settings.privateWindows };
        } else if (showTask === null || showTask.op !== task.op || showTask.monitor !== task.monitor
                || showTask.marks !== undefined) return card;
        showTask = task;
        checkShow();
        return card;
    }

    function checkShow() {
        if (showTask === null) return;
        const s = sessionState;
        const owner = showOwner;
        if (shell === null || !bubbleWanted || !child.running || destroying || s === null || s.gen !== owner.gen
                || s.stops !== owner.stops || s.gate.kind !== "up" || s.visibility.kind !== "shown"
                || s.conversation.kind !== "active" || s.fault.kind !== "none" || s.approval.kind !== "none"
                || !shell.settings.skydive || shell.settings.cloudVision === "never"
                || shell.settings.privateWindows !== owner.privateWindows) {
            showTask = null;
            return;
        }
        const duplex = s.engine.kind === "duplex";
        if (duplex && (s.speech.kind !== "open" || s.speech.op !== owner.source)) {
            showTask = null;
            return;
        }
        const player = s.playback;
        if (player.kind === "playing") {
            if (showTask.marks !== undefined && player.source === owner.source) {
                if (owner.player === null) owner.player = player.op;
                if (player.op === owner.player) return;
            }
            showTask = null;
            return;
        }
        // Duplex speech queues words before the first audio. A reply can
        // also wait behind a feedback line or a flushing player.
        // Once its own player has started, even a thinking turn cannot
        // extend the drawing beyond that player's end.
        const waiting = player.reply?.kind === "waiting" && player.reply.source === owner.source
            || duplex && ["due", "waiting"].includes(s.speech.reply.kind);
        const thinking = s.turn.kind === "thinking" && s.turn.gen === s.gen && s.turn.op === showTask.op;
        if (owner.player !== null || !thinking && !(showTask.marks !== undefined && waiting)
                || showTask.marks === undefined && (s.action.kind !== "running" || s.action.brain !== showTask.op
                    || s.action.cancellation.kind !== "available")) showTask = null;
    }

    function screenRequest(message) {
        const serial = childSerial;
        const done = answer => {
            if (serial === childSerial && lifetime.kind === "ready" && child.running && !destroying)
                reply(message, { answer: answer, data: null });
        };
        if (message.kind === "screen.rules") {
            const refusal = Protocol.lockedRefusal(message.kind, lockObservation(), message.args);
            if (refusal !== "") return done(refusal);
            const answer = shell.compositor.captureRules(message.args.slice(2), message.args[0] === "set" ? message.args[1] : null, done);
            if (answer !== "ok") done(answer);
            return;
        }
        const task = showTask;
        const s = sessionState;
        if (task === null || lockObservation() || message.gen !== s.gen || message.args[0] !== task.monitor
                || s.action.kind !== "running" || s.action.tool !== "screen.show" || s.action.brain !== task.op
                || s.action.gen !== s.gen || s.capture.kind !== "closed" || task.phase !== "working")
            return done("refused: screen=inactive");
        const target = bubbles.find(item => item !== null && item.screen !== null && item.screen.name === task.monitor);
        if (target === undefined) return done("refused: screen=missing");
        target.screenFrame(message.kind, done);
    }
    readonly property var spelledTalk: View.spelledKeys(effectiveKeys, ShortcutLabels.shortcutText).talk
    // Display names resolve independently of the daemon and raw bindings.
    // Qt.callLater coalesces calls to the same function after bindings settle:
    // https://doc.qt.io/qt-6/qml-qtqml-qt.html#callLater-method
    onSpelledTalkChanged: Qt.callLater(root.publishShellSetup)
    // Quickshell 0.3.1: the current default input is nullable; its mute is
    // usable only after PwObjectTracker binds the node and ready is true.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Services.Pipewire/Pipewire/
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Services.Pipewire/PwNode/
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Services.Pipewire/PwNodeAudio/
    readonly property var microphoneSource: Pipewire.defaultAudioSource
    readonly property var microphoneMute: !Pipewire.ready || microphoneSource === null || !microphoneSource.ready || microphoneSource.audio === null
        ? { kind: "unavailable" } : { kind: "ready", muted: microphoneSource.audio.muted }
    onMicrophoneMuteChanged: publishMicrophoneMute()
    PwObjectTracker { objects: [root.microphoneSource] }
    // Whether the daemon plays its tones: the user's choice for the
    // manifest's `feedback` sound event, which the Sounds page sets.
    readonly property bool feedbackSounds: shell !== null && shell.sounds.choices.feedback !== ""
    // The daemon judges one floating task at a time from this run state.
    property var taskPrompts: []
    property var taskResponse: null
    readonly property bool taskTuiRunning: shell !== null && shell.tui.state.task.running
    // File actions publish their editor's completion in the plugin's edit
    // state (TuiRunner.editFor). A folder open has no editor run.
    readonly property var homeEditEndedAt: shell === null ? null : shell.tui.state.edit.endedAt
    onHomeEditEndedAtChanged: if (homeEditEndedAt !== null) hello()
    readonly property string daemon: String(Qt.resolvedUrl("backend/jarvisd.js")).replace(/^file:\/\//, "")
    // The core's one recording (D106), which the local voice's final words
    // come from (D064): a new copy after each change, and the cause the
    // daemon holds the local voice with while it cannot start
    // (SetupGate.dictationCause), which each hello carries.
    readonly property var dictationState: shell === null ? null : shell.dictation.state
    readonly property string dictationCause: shell === null ? ""
        : Gate.dictationCause(voiceProvider, dictationState)
    onDictationCauseChanged: hello()
    // A package update can replace voxtype in place while Jarvis is the
    // only holder. Read the core's live state: Voice may already have
    // cleared the old setup reading by starting the new probe.
    readonly property bool voxtypeOutdated: shell !== null && shell.requirements.outdated.indexOf("voxtype") !== -1
    onVoxtypeOutdatedChanged: {
        if (voxtypeOutdated || shell === null || shell.requirements.missing.indexOf("voxtype") !== -1 || !shell.dictation.state?.setup?.update) return;
        const answer = shell.dictation.restart();
        if (answer !== "ok") console.warn("jarvis: dictation-restart " + answer);
    }
    // A start or state request waiting for the core's read, { message, serial }, or null.
    property var pendingStart: null
    onDictationStateChanged: startDictation(false)
    // Quickshell builds its desktop entry index on first use and fills it
    // after that; reading it here starts the scan before a list request.
    readonly property int desktopEntryCount: DesktopEntries.applications.values.length
    // Each opening of the Jarvis Settings page judges the home again, so the
    // Instructions row reads AGENTS.md as it is now.
    readonly property bool pageViewed: shell !== null && shell.status.viewed
    onPageViewedChanged: if (pageViewed) hello()
    // Each opening of its Settings tab asks for the home's package drift
    // too (D126). A Voice start asks for none.
    readonly property bool settingsViewed: shell !== null && shell.status.viewedTab === "Settings"
    onSettingsViewedChanged: if (settingsViewed) askDrift()
    // The end of each Set up or clone run of the Home folder step: the home
    // is judged again, so the step reads what the run made. A string, so
    // only a changed end, not another screen's state, notifies.
    readonly property string homeSetupEnds: shell === null ? "" : JSON.stringify(["setup-home", "clone-home"].map(name => {
        const run = shell.tui.state[name];
        return run === undefined || run === null ? null : run.endedAt;
    }))
    onHomeSetupEndsChanged: hello()
    // The screens that can change the package's role in the same home, which
    // no hello's home key changes: the Jarvis main screen, Repair and the
    // package Update (repair-home), and the Home folder step's Set up and
    // clone. Each end reads the role again (readRole).
    readonly property string roleSteps: shell === null ? "" : JSON.stringify(["main-host", "repair-home", "setup-home", "clone-home"].map(name => {
        const run = shell.tui.state[name];
        return run === undefined || run === null ? null : run.endedAt;
    }))
    onRoleStepsChanged: readRole()
    // Connect stays offered while Tailscale still reports Off. Once its
    // service withdraws the offer, read the main again even if Chat has closed.
    property bool recheckAfterTailscale: false
    readonly property bool tailscaleConnectAvailable: View.tailscaleConnectTarget(shell) !== null
    onTailscaleConnectAvailableChanged: finishTailscaleRecheck()
    function finishTailscaleRecheck() {
        if (!recheckAfterTailscale || tailscaleConnectAvailable || shell === null || destroying) return;
        recheckAfterTailscale = false;
        readRole();
    }
    // The role, read again: by the daemon while it runs; while it does not
    // run, and so reports no role, through the same owner's one-shot read
    // (backend/Satellite.js readOnce), so the Jarvis session's boot and
    // Start still follow the package's setting. A daemon that is starting
    // reads it as it starts.
    function readRole() {
        if (shell === null) return;
        if (lifetime.kind === "ready" && cause === "" && child.running) sendIntent("main-host-read");
        else if (lifetime.kind === "problem" || lifetime.kind === "stopped") readRoleAlone();
    }
    function readRoleAlone() {
        if (shell === null || destroying) return;
        if (roleReader.running) { roleReader.again = true; return; }
        roleReader.output = "";
        roleReader.home = shell.settings.home;
        roleReader.command = ["node", String(Qt.resolvedUrl("backend/Satellite.js")).replace(/^file:\/\//, ""),
            "--tree", Quickshell.shellDir + "/..", "read", roleReader.home];
        roleReader.running = true;
    }
    function roleReadAlone() {
        if (roleReader.again) {
            roleReader.again = false;
            readRoleAlone();
            return;
        }
        if (lifetime.kind !== "problem" && lifetime.kind !== "stopped") return;
        let reach = null;
        try { reach = JSON.parse(roleReader.output); } catch (error) { reach = null; }
        if (!Protocol.mainReach(reach)) {
            console.warn("jarvis: role-read=unaccepted");
            return;
        }
        publishMainReach(roleReader.home, reach);
    }
    function publishMainReach(home, reach) {
        if (shell === null || home !== shell.settings.home) return true;
        const reply = StatusPublication.write(shell.status, "mainReach", reach);
        if (!shell.status.isOk(reply)) throw new Error("jarvis: " + reply);
        if (reply !== "ok") return false;
        roleReading = reach === null ? null : { home: home, reach: reach };
        return true;
    }
    // A daemon that will report no role: its owner reads it once alone, and
    // again for each Home folder chosen meanwhile.
    readonly property bool daemonSilent: lifetime.kind === "problem" || lifetime.kind === "stopped"
    onDaemonSilentChanged: if (daemonSilent && mainReach === null) readRoleAlone()

    onShellChanged: {
        checkShow();
        refreshTextOffer();
        if (shell === null) return;
        if (roleReading !== null && roleReading.home !== shell.settings.home)
            publishMainReach(shell.settings.home, null);
        publishMicrophoneMute();
        publishGrants();
        // shell's dependent bindings can still hold the previous settings here.
        const operation = ownerAskOperation();
        if (operation !== null && (lifetime.kind === "new" || operation.home !== shell.settings.home))
            setOwnerAskOperation(null);
        if (lifetime.kind === "new") {
            // ShortcutRegistry holds each physical press through its matching release.
            shell.shortcut.register("talk", "Talk to Jarvis",
                () => intent("talk-down"), expired => intent(expired ? "talk-cancel" : "talk-up"));
            shell.shortcut.register("voice-mute", "Mute Jarvis's voice", () => intent("voice-mute"));
            shell.shortcut.register("stop", "Stop Jarvis", () => callControl("stop", true));
            shell.shortcut.register("close", "Close Jarvis", () => callControl("close"));
            shell.shortcut.register("confirm", "Confirm Jarvis", () => confirmApproval(displayedApproval(), "key"));
            // Yes with Always allow, the card's box by key.
            shell.shortcut.register("confirm-always", "Always allow Jarvis", () => {
                const hold = displayedApproval();
                if (hold === null || !hold.grantable) return;
                alwaysApproval(hold, true);
                confirmApproval(hold, "key");
            });
            shell.shortcut.register("deny", "Deny Jarvis request", () => cancelApproval(displayedApproval(), "key"));
            shell.shortcut.register("console", "Open Jarvis console", () => summonConsole());
            shell.shortcut.register("home", "Switch Jarvis home", item => switchHome(item));
            shell.ipc.handle("microphone-mute", () => toggleMicrophoneMute());
            shell.ipc.handle("voice-mute", () => { intent("voice-mute"); return "ok"; });
            // The local voice setup's release (tui/setup-local.sh, localSetup).
            shell.ipc.handle("local-setup", step => localSetup(step));
            // The bar widget's click opens the console, as the Console key does.
            shell.ipc.handle("console", () => { summonConsole(); return "ok"; });
            shell.ipc.handle("console-toggle", () => root.toggleConsole());
            shell.ipc.handle("recheck-main-after-tailscale", () => {
                if (mainReach?.cause === "main-unreachable") {
                    recheckAfterTailscale = true;
                    finishTailscaleRecheck();
                }
                return "ok";
            });
            // The console's open and close: while it shows, its model and
            // effort choices read the sign-in's list (Accounts.qml).
            shell.ipc.handle("console-footer", text => {
                const height = Number(text);
                if (text === "" || !Number.isFinite(height) || height < 0) return "refused: console-footer=" + text;
                consoleFooter = height;
                return "ok";
            });
            shell.ipc.handle("console-choices", text => {
                if (text !== "shown" && text !== "hidden") return "refused: console-choices=" + JSON.stringify(text);
                accountReader.consoleShown = text === "shown";
                return "ok";
            });
            // The reply card reports the pointer on it, which holds it; a
            // claim with no card showing holds nothing.
            shell.ipc.handle("reply-hover", text => { replyHovered = text === "true" && replyShown !== null; return "ok"; });
            shell.ipc.handle("say", text => say(text));
            for (const name of ["stop", "close"])
                shell.ipc.handle(name, () => callControl(name));
            shell.ipc.handle("new-conversation", () => newConversation());
            shell.ipc.handle("hide", () => setVisibility("hide"));
            shell.ipc.handle("show", () => setVisibility("show"));
            shell.ipc.handle("check-microphone", () => {
                if (locked || !Session.canCheck(sessionState)) return "refused: microphone-check=unavailable";
                intent("voice-check");
                return "ok";
            });
            // The speaker beside each offer of the Voice list plays it.
            const previews = shell.status.handlePreview("voice", value => previewVoice(value));
            if (previews !== "ok") console.warn("jarvis: preview=" + previews);
            // A choice on the Jarvis page of the Local voice model or the
            // Voice provider may open a setup window (voiceChosen); no other
            // change of either does.
            for (const key of ["localTier", "voiceProvider"]) {
                const choices = shell.status.handleChoice(key, (value, previous) => voiceChosen(key, value, previous));
                if (choices !== "ok") console.warn("jarvis: choice=" + key + " " + choices);
            }
            // The Edit action's screen opens the file this answers.
            shell.ipc.handle("instructions-file", () => instructionsFile());
            shell.ipc.handle("memory-confirm", text => memoryIntent("memory-confirm", text));
            shell.ipc.handle("memory-discard", text => memoryIntent("memory-discard", text));
            shell.ipc.handle("owner-asks-refresh", () => ownerAsksIntent("owner-asks-refresh", ""));
            shell.ipc.handle("owner-asks-section", section => showTaskSection(section));
            shell.ipc.handle("owner-ask-text", text => ownerTaskText(text));
            shell.ipc.handle("owner-ask-open", text => openOwnerTask(text));
            shell.ipc.handle("owner-ask-action", text => ownerAsksIntent("owner-ask-action", text));
            // The console's Stop button and `vgshell ipc call vgs.jarvis
            // stop-task <id>` stop one coding task. The Stop key does not.
            shell.ipc.handle("stop-task", task => stopTask(task));
            shell.ipc.handle("open-task", task => openTask(task));
            // Task voice and console clients read a bounded index, then one
            // prompt. No model tool can call the answer entry.
            shell.ipc.handle("task-prompts", () => JSON.stringify({ prompts: taskPrompts.map(prompt =>
                ({ task: prompt.task, id: prompt.id, kind: prompt.kind })) }));
            shell.ipc.handle("task-prompt", text => {
                let query;
                try { query = JSON.parse(text); } catch (error) { return "refused: task-prompt=json"; }
                if (query === null || typeof query !== "object") return "refused: task-prompt=shape";
                const prompt = taskPrompts.find(value => value.task === query.task && value.id === query.id);
                return JSON.stringify({ prompt: prompt === undefined ? null : prompt });
            });
            shell.ipc.handle("task-answer", text => respondTask(text));
            // tui/remove-grant.sh names the row it asks about, then removes
            // it on the user's yes.
            shell.ipc.handle("grant-label", key => {
                const item = Protocol.grantList(shell.settings.alwaysAllow).find(row => row.grant === key);
                return item === undefined ? "refused: always-allow=unknown" : item.label;
            });
            shell.ipc.handle("remove-grant", key => removeGrant(key));
            shell.ipc.handle("task-response", () => JSON.stringify({ response: taskResponse }));
            shell.layers.show(bubble);
            start();
        }
        else if (startRefusal !== null) restartRefused();
        else hello();
    }
    onLockedChanged: {
        if (locked) {
            startDictation(true);
            cancelDictation();
        }
        hello();
    }
    onFeedbackSoundsChanged: hello()
    onEffectiveKeysChanged: hello()
    onTaskTuiRunningChanged: sendTuiState()
    onIndicatorPresentedChanged: queueIndicator()
    onBarIndicatorChanged: queueIndicator()
    onSessionStateChanged: {
        checkShow();
        queueIndicator();
        if (displayAnswer !== null && (sessionState === null || sessionState.gen !== displayAnswer.gen
                || sessionState.voiceMute.kind !== "on" || sessionState.fault.kind !== "none"
                || sessionState.conversation.kind !== "active" || sessionState.turn.kind === "cancelling"
                || sessionState.turn.kind === "thinking" && sessionState.turn.op !== displayAnswer.op))
            displayAnswer = null;
    }

    function attachBubble(item) { bubbles = bubbles.concat([item]); }
    function detachBubble(item) { bubbles = bubbles.filter(found => found !== item); }

    function queueIndicator() {
        if (destroying) return;
        indicatorObservations.push({ shown: indicatorPresented, bar: barIndicator });
        // Coalesce the drain, not observations: every loss edge must survive.
        // Qt guards a QObject method's owner before delayed execution:
        // https://code.qt.io/cgit/qt/qtdeclarative.git/tree/src/qml/qml/qqmldelayedcallqueue.cpp?h=6.11
        Qt.callLater(root.flushIndicators);
    }

    function flushIndicators() {
        const observations = indicatorObservations;
        indicatorObservations = [];
        for (const observation of observations) sendIndicator(observation);
    }

    function sendIndicator(observation) {
        if (destroying || shell === null || lifetime.kind !== "ready" || sessionState === null || cause !== "" || !child.running) return;
        const shown = observation.shown && indicatorPresented;
        const bar = observation.bar === "gone" || barIndicator === "gone" ? "gone"
            : observation.bar === "listening" && barIndicator === "listening" ? "listening" : "present";
        const identity = JSON.stringify([sessionState.gen, shown, bar]);
        if (indicatorDelivery.identity === identity) return;
        try {
            const wire = JSON.stringify({ v: 1, type: "indicator", gen: sessionState.gen,
                revision: shell.manifest.__revision, shown: shown, bar: bar });
            Protocol.accept(wire, "shell");
            indicatorDelivery = { identity: identity };
            child.write(wire + "\n");
        } catch (error) { broken(error.message); }
    }
    onRequirementsRevisionChanged: refreshShell()

    function lockObservation() {
        return shell === null || shell.session === undefined || shell.session.locked !== false;
    }

    function publish(tone, text) {
        return publishDaemon({ tone: tone, text: text });
    }
    function publishDaemon(value) {
        const reply = StatusPublication.write(shell.status, "daemon", value);
        if (!shell.status.isOk(reply)) throw new Error("jarvis: " + reply);
        return reply === "ok";
    }

    // The page's summary and required steps for ANSWER
    // (SetupGate.readiness), the summary beside the Jarvis session row
    // (SetupGate.sessionSummary).
    function publishSetup(answer) {
        setupAnswer = answer;
        if (shell === null) return false;
        // start() calls this from onShellChanged. Read that shell's settings,
        // as hello() does, not the previous value of a dependent binding.
        const provider = shell.settings.voiceProvider;
        const setupCause = localRuntime.setupCause;
        const merged = answer.kind === "answered" && setupCause !== "" && answer.causes.indexOf(setupCause) === -1
            ? { kind: "answered", causes: [setupCause].concat(answer.causes) }
            : answer;
        const role = Gate.role(mainReach);
        const copy = Gate.copyOf(mainReach);
        const values = Gate.readiness(merged, homePathRead, homeRepair.result, copy);
        homeReady = values.setupHome.tone === "ok";
        values.setupHome = Gate.homeRepairResult(values.setupHome, homeRepair.result);
        values.setupPackage = Gate.packageStep(Gate.driftKind(driftShown, homeMessage.current), homeReady && homeMessage.current !== "", copy);
        // A satellite offers no Update, so its row shows no failed run.
        if (copy === null) values.setupPackage = Gate.homeRepairResult(values.setupPackage, homeRepair.result);
        values.homePath = homePathRead.kind === "ready" ? homePathRead.path : "";
        values.setup = Gate.sessionSummary(values.setup, Gate.sessionStart(shell.settings.startAtBoot, sessionStart.result, role));
        values.setupVoice = Gate.dictationSetup(values.setupVoice, dictationState);
        const voice = Providers.cloudVoice(provider);
        const talk = Gate.talkHint(shell.settings.holdToTalk, spelledTalk);
        values.setupVoice = Gate.voiceCheck(values.setupVoice, sessionState === null ? null : sessionState.check, talk);
        values.setupVoice = Gate.setupValue(values.setupVoice, Gate.actionRequires(values.setupVoice, shell.manifest), shell.requirements.missing, true);
        values.setupVoice = Gate.voiceStep(values.setupVoice, { provider: provider, voice: voice, causes: merged.kind === "answered" ? merged.causes : [], talk: talk,
            keys: accountReader.voiceKeys === undefined ? 0 : Gate.voiceKeys(accountReader.voiceKeys, voice).length,
            size: localTier.pickSize, updating: localRuntime.updateActive,
            failure: Gate.localFailure(localRuntime.reading, localTier.wantedTier, localTier.readyTier) || localRuntime.updateFailure || null });
        values.setupModel = Gate.modelStep(values.setupModel, shell.status.values["keys"], accountReader.modelAccess);
        values.setupModel = Gate.modelDone(values.setupModel, shell.status.values["brains"], shell.settings.brain);
        for (const key of Object.keys(values)) {
            const reply = StatusPublication.write(shell.status, key, values[key]);
            if (!shell.status.isOk(reply)) throw new Error("jarvis: " + reply);
            if (reply !== "ok") return false;
        }
        // The Local voice row is shaped beside the Voice step: a changed
        // Voice step publishes it again.
        if (JSON.stringify(values.setupVoice) !== JSON.stringify(voiceStep)) {
            voiceStep = values.setupVoice;
            if (!localRuntime.republish()) return false;
        }
        return true;
    }
    function publishShellSetup() {
        if (shell === null) return false;
        return publishSetup(setupAnswer);
    }
    // The optional input step, its reader's VALUE unchanged: the Settings
    // page draws an optional step's chip itself (Steps.stepView).
    function publishInput(value) {
        const reply = StatusPublication.write(shell.status, "input", value);
        if (!shell.status.isOk(reply)) throw new Error("jarvis: " + reply);
        return reply === "ok";
    }

    function start() {
        childSerial += 1;
        showTask = null;
        showOwner = null;
        lifetime = { kind: "starting" };
        sentRequirementsRevision = -1;
        outputTail = "";
        errorTail = "";
        cause = "";
        lastDiagnostic = "";
        setupAnswer = { kind: "checking" };
        instructionsShown = null;
        driftShown = null;
        startTextShown = null;
        repliesShown = null;
        voiceOffers = 0;
        audioHealth = { kind: "reading" };
        echoCancel = null;
        publishEchoCancel();
        sessionState = null;
        indicatorDelivery = { kind: "unknown" };
        answerChunks = null;
        const result = StatusPublication.write(shell.status, "detail", null);
        if (!shell.status.isOk(result)) throw new Error("jarvis: " + result);
        if (result !== "ok") return;
        const noTask = StatusPublication.write(shell.status, "screenTask", null);
        if (!shell.status.isOk(noTask)) throw new Error("jarvis: " + noTask);
        for (const key of ["microphones", "speakers", "voices"]) {
            const cleared = StatusPublication.write(shell.status, key, []);
            if (!shell.status.isOk(cleared)) throw new Error("jarvis: " + cleared);
        }
        if (!publishHomes({ homes: [], current: "" })) return;
        const audioReport = StatusPublication.write(shell.status, "audio", { tone: "info", text: "Reading devices" });
        if (!shell.status.isOk(audioReport)) throw new Error("jarvis: " + audioReport);
        const quiet = StatusPublication.write(shell.status, "level", { capture: 0, playback: 0 });
        if (!shell.status.isOk(quiet)) throw new Error("jarvis: " + quiet);
        taskPrompts = [];
        taskResponse = null;
        const idle = StatusPublication.write(shell.status, "tasks", 0);
        if (!shell.status.isOk(idle)) throw new Error("jarvis: " + idle);
        for (const key of ["instructions", "startText"]) {
            const unread = StatusPublication.write(shell.status, key, { hidden: true });
            if (!shell.status.isOk(unread)) throw new Error("jarvis: " + unread);
        }
        const memory = StatusPublication.write(shell.status, "memory", { hidden: true });
        if (!shell.status.isOk(memory)) throw new Error("jarvis: " + memory);
        const inbox = StatusPublication.write(shell.status, "memoryInbox", []);
        if (!shell.status.isOk(inbox)) throw new Error("jarvis: " + inbox);
        const silent = StatusPublication.write(shell.status, "transcript", null);
        if (!shell.status.isOk(silent)) throw new Error("jarvis: " + silent);
        replyCaption = null;
        conversationLog = Conversation.start();
        const emptyConversation = StatusPublication.write(shell.status, "conversation", conversationLog);
        if (!shell.status.isOk(emptyConversation)) throw new Error("jarvis: " + emptyConversation);
        // The new daemon reads the main again; until then no line shows.
        if (!publishMainReach(shell.settings.home, null)) return;
        if (!publishInput({ tone: "warning", text: "Input tools unavailable", action: true })) return;
        if (!publishSetup({ kind: "checking" })) return;
        if (!shellStatus({ kind: "checking" })) return;
        child.completion = null;
        child.stdinEnabled = true;
        if (!publish("info", "Jarvis is starting")) return;
        child.running = true;
    }

    function refreshShell() {
        if (shell === null || lifetime.kind !== "ready" || !child.running
                || requirementsRevision <= sentRequirementsRevision) return;
        sentRequirementsRevision = requirementsRevision;
        send({ type: "requirements-scan", scan: requirementsRevision });
    }

    function hello() {
        if (shell === null || !child.running || cause !== ""
                || (lifetime.kind !== "starting" && lifetime.kind !== "ready")) return;
        // onShellChanged can run before derived bindings settle. The wire
        // snapshot reads the new settings object itself.
        const provider = shell.settings.voiceProvider;
        const keys = shell.shortcut.keys;
        // Enablement and disposal can change the registry before the instance.
        // A partial key observation is not a complete hello snapshot.
        if (Object.keys(keys).length !== shell.manifest.hyprland.binds.length) return;
        // Close is a shell shortcut. The daemon receives its intent.
        const wireKeys = Object.assign({}, keys);
        delete wireKeys.close;
        const home = Quickshell.env("HOME");
        // The Local voice choice is the page's download request, which
        // LocalTier owns; the daemon loads the tier setup left ready.
        const settings = Object.assign({}, shell.settings);
        delete settings.localTier;
        // SessionStart owns the boot session's two settings.
        delete settings.startAtBoot;
        delete settings.bootSession;
        // The overlay alone draws the orb's style and places the orb.
        delete settings.orbStyle;
        delete settings.orbPlace;
        const message = {
            v: 1, type: "hello", gen: sessionState === null ? 0 : sessionState.gen,
            // The one place a voice is chosen for a user who chose none, and
            // where a model with no list read is. The daemon repeats the
            // model choice by the account it resolves, for a hello sent
            // before the account reader's first answer.
            settings: Object.assign(settings, { sounds: feedbackSounds, alwaysAllow: Protocol.grantList(settings.alwaysAllow),
                voiceProvider: provider, dictation: Gate.dictationCause(provider, shell.dictation.state) },
                Providers.unlistedChoice(shell.settings, accountReader.providers[shell.settings.brain])),
            directories: {
                state: Paths.stateDir + "/jarvis",
                data: (Quickshell.env("XDG_DATA_HOME") || home + "/.local/share") + "/vgshell/jarvis",
                runtime: Providers.runtimeDirectory(Quickshell.env("XDG_RUNTIME_DIR"))
            },
            revision: shell.manifest.__revision,
            locked: lockObservation(),
            keys: wireKeys
        };
        const wire = JSON.stringify(message);
        try { Protocol.accept(wire, "shell"); }
        catch (error) { refuseStart(error.message); return; }
        try { child.write(wire + "\n"); }
        catch (error) { broken(error.message); return; }
        if (localSetupRelease !== "none" && localSetupChild !== childSerial) sendLocalSetup(true);
    }

    function intent(name) {
        if (shell === null) return;
        if (name === "hide" || name === "show") {
            const reply = setVisibility(name);
            if (reply !== "ok") console.warn("jarvis: visibility " + reply);
            return;
        }
        if (["stop", "close"].includes(name)) {
            callControl(name);
            return;
        }
        if (name === "voice-mute" && (lifetime.kind === "problem" || lifetime.kind === "stopped")) {
            notice(Gate.voiceMuteRefusedNotice(cause));
            return;
        }
        if (name === "microphone-mute") { toggleMicrophoneMute(); return; }
        if (lifetime.kind !== "ready" || cause !== "" || !child.running) {
            notice({ title: "Jarvis is not ready", message: "Check [Settings > Jarvis](page:vgs.jarvis/Settings) before trying again.",
                tone: "warning", icon: "vgs-letter-j", transient: true });
            return;
        }
        if (name === "talk-down" && !locked) {
            const repair = Gate.DICTATION_REPAIRS[dictationCause];
            if (repair !== undefined) {
                notice({ title: repair.text, message: repair.hint, tone: "warning", icon: "vgs-letter-j", transient: true });
                return;
            }
        }
        sendIntent(name);
    }

    function callControl(name, physicalStop) {
        if (shell === null || lifetime.kind !== "ready" || cause !== "" || !child.running || sessionState === null)
            return "refused: jarvis=not-ready";
        // D134 gives the physical Stop key a second duty between turns.
        if (name === "stop" ? !physicalStop && !Session.canStop(sessionState) : !Session.canClose(sessionState))
            return "refused: " + name + "=unavailable";
        sendIntent(name);
        return "ok";
    }

    function newConversation() {
        if (shell === null || lifetime.kind !== "ready" || cause !== "" || !child.running || sessionState === null)
            return "refused: jarvis=not-ready";
        sendIntent("new-conversation");
        return "ok";
    }

    function setVisibility(name) {
        if (shell === null || lifetime.kind !== "ready" || cause !== "" || !child.running || sessionState === null)
            return "refused: jarvis=not-ready";
        if (name === "hide" && barIndicator === "gone") return "refused: hide=indicator";
        // The current host observation precedes the request on the same
        // ordered wire. Session rejudges it, including loss during Hide.
        sendIndicator({ shown: indicatorPresented, bar: barIndicator });
        sendIntent(name);
        return "ok";
    }

    function conversationChanged(previous, current) {
        if (current.conversation.kind !== "ended" && current.conversation.purpose === "conversation"
                && (previous === null || previous.gen !== current.gen || previous.history.epoch !== current.history.epoch
                    || previous.conversation.kind === "ended" || previous.conversation.purpose !== "conversation"))
            conversationStarted = Date.now();
        if (current.history.kind !== "reset" || previous !== null && previous.history.epoch === current.history.epoch) return;
        notice(View.conversationResetNotice(current.history.reason));
    }

    // Each added failure kind owns one restart notice. Ordinary snapshots
    // retain the same allowance set and must not repeat the notice.
    function restartChanged(previous, current) {
        if (current.restart.kind !== "restarted" || previous !== null && previous.failures.length === current.failures.length) return;
        console.warn("jarvis: restart=" + current.restart.category);
        notice(View.restartNotice(current.restart.category, current.conversation.kind !== "ended"), action => {
            if (action === View.PROBLEMS_ACTION) summonProblems();
        });
    }

    function displayedApproval() {
        const item = bubbles.find(item => item !== null && item.approvalPresented);
        if (item === undefined) return null;
        // The frame holds the identity. Playback and capture can change
        // after presentation, so the shortcuts read the live hold.
        const hold = item.hold;
        if (hold?.purpose === "question" && (!hold.played || hold.shownAt === null || hold.since !== null)) return null;
        return item.displayedHold;
    }

    function shownApproval(item, hold) {
        if (hold === null || !item.approvalPresented || item.displayedHold !== hold
                || sessionState === null || sessionState.approval.kind !== "held"
                || sessionState.approval.id !== hold.id || sessionState.gen !== hold.gen
                || sessionState.approval.op !== hold.op || sessionState.approval.digest !== hold.digest
                || lifetime.kind !== "ready" || cause !== "" || !child.running) return;
        send({ type: "shown", id: hold.id });
    }

    function confirmApproval(hold, source) {
        if (hold === null || lifetime.kind !== "ready" || cause !== "" || !child.running) return;
        send({ type: "intent", intent: "confirm", gen: hold.gen, id: hold.id, digest: hold.digest, source: source });
    }

    // The card's Always allow box for HOLD, sent as the user sets it.
    function alwaysApproval(hold, checked) {
        if (hold === null || lifetime.kind !== "ready" || cause !== "" || !child.running) return;
        send({ type: "intent", intent: "always", gen: hold.gen, id: hold.id, digest: hold.digest, always: checked });
    }

    // Settings > Jarvis's Always allowed rows, one per saved key: its row id
    // is the key, which tui/remove-grant.sh hands back.
    function publishGrants() {
        const rows = Protocol.grantList(shell.settings.alwaysAllow).map(item => ({ id: item.grant, label: item.label, actions: ["remove"] }));
        const reply = StatusPublication.write(shell.status, "alwaysAllow", rows);
        if (!shell.status.isOk(reply)) throw new Error("jarvis: " + reply);
    }

    // The daemon's audited Yes with Always allow: the key joins the saved
    // list, a forward's with the confirmation the Jarvis package checks
    // (D148). A full list or a refused write saves nothing and says so.
    function saveGrant(message) {
        const list = Protocol.grantList(shell.settings.alwaysAllow);
        if (list.some(item => item.grant === message.grant)) return;
        const row = { grant: message.grant, label: message.label };
        if (message.confirmation !== undefined) row.confirmation = message.confirmation;
        const answer = list.length >= Protocol.ALLOW_MAX ? "refused: always-allow=full limit=" + Protocol.ALLOW_MAX
            : shell.configure.set("alwaysAllow", list.concat([row]));
        if (answer === "ok") return;
        console.warn("jarvis: always-allow=" + answer);
        notice({ title: "Always allow not saved", tone: "warning", icon: "vgs-letter-j",
            message: list.length >= Protocol.ALLOW_MAX
                ? "Jarvis keeps at most " + Protocol.ALLOW_MAX + " allowed requests. Remove one in [Settings > Jarvis](page:vgs.jarvis/Settings), then allow it again."
                : "Jarvis allowed this request once. Its settings could not be saved, so it asks again next time." });
    }

    // Removes KEY from the saved list: `ok`, or the keyed refusal.
    function removeGrant(key) {
        const list = Protocol.grantList(shell.settings.alwaysAllow);
        if (!list.some(item => item.grant === key)) return "refused: always-allow=unknown";
        return shell.configure.set("alwaysAllow", list.filter(item => item.grant !== key));
    }

    function cancelApproval(hold, source) {
        if (hold === null || lifetime.kind !== "ready" || cause !== "" || !child.running) return;
        // The card's No and its Deny shortcut answer the main. Losing the
        // card withdraws the question without an answer.
        const cancel = { type: "intent", intent: "cancel", gen: hold.gen, id: hold.id };
        if (hold.purpose === "question" && (source === "button" || source === "key")) {
            cancel.source = source;
            cancel.digest = hold.digest;
        }
        send(cancel);
    }

    function sendIntent(name) {
        if (["stop", "close", "hide", "new-conversation"].includes(name)) showTask = null;
        send({ type: "intent", intent: name });
    }

    function askDrift() {
        driftWanted = true;
        deliverDrift();
    }
    function deliverDrift() {
        if (!driftWanted || shell === null || lifetime.kind !== "ready" || cause !== "" || !child.running) return;
        driftWanted = false;
        sendIntent("home-drift");
    }

    // The console's open state sets the daemon's owner-asks read period
    // (OwnerAsks.setConsole). A new daemon starts closed and is not ready
    // until its status answers, so the state goes to each daemon once it is
    // ready, and again at each open or close. A repeat changes nothing there.
    readonly property string consoleIntent: shell === null || lifetime.kind !== "ready" || cause !== "" || !child.running ? ""
        : accountReader.consoleShown ? "console-shown" : "console-hidden"
    onConsoleIntentChanged: if (consoleIntent !== "") sendIntent(consoleIntent)
    // The section of Owner Tasks on show, which the daemon reads beside the
    // open ones. It takes Open again by itself as the console closes, so a
    // console that shows needs the section once more, and so does a new
    // daemon.
    property string taskSection: "open"
    readonly property string sectionIntent: consoleIntent === "console-shown" ? taskSection : ""
    onSectionIntentChanged: if (sectionIntent !== "") send({ type: "intent", intent: "owner-asks-section", section: sectionIntent })

    function memoryIntent(name, text) {
        if (shell === null || lifetime.kind !== "ready" || cause !== "" || !child.running)
            return "refused: jarvis=not-ready";
        let request;
        try { request = JSON.parse(text); } catch (error) { return "refused: memory=json"; }
        if (request === null || typeof request !== "object") return "refused: memory=shape";
        const fields = { type: "intent", intent: name, id: request.id, hash: request.hash };
        try {
            Protocol.accept(JSON.stringify(Object.assign({ v: 1, gen: 0, revision: shell.manifest.__revision }, fields)), "shell");
        } catch (error) { return "refused: " + error.message; }
        send(fields);
        return "ok";
    }

    // The console is the one mapped client of the shell's app-id,
    // `org.vgs.shell`, titled with this plugin's name, as the window host
    // titles it,
    // and on the screen as the compositor's onScreen judges it: a console
    // on a workspace no output shows covers nothing. A reply behind a newer
    // read, including a changed hold or a hidden bubble, sets nothing.
    function readConsoleBox() {
        const key = placementKey;
        // A move, map or new call during a read needs a subsequent snapshot.
        if (consoleReading) { consoleReadAgain = true; return; }
        if (key === "" || shell === null) return;
        consoleReading = true;
        shell.compositor.readWindows(state => {
            consoleReading = false;
            if (consoleReadAgain || key !== placementKey) {
                consoleReadAgain = false;
                readConsoleBox();
                return;
            }
            const failed = why => {
                if (consoleFailure !== why) console.warn("jarvis: console-box=" + why);
                consoleFailure = why;
            };
            const answer = box => {
                consoleFailure = "";
                if (box === null ? consoleBox !== null : consoleBox === null
                        || box.output !== consoleBox.output || box.x !== consoleBox.x || box.y !== consoleBox.y
                        || box.width !== consoleBox.width || box.height !== consoleBox.height) consoleBox = box;
                consoleKey = key;
                consoleCall = callKey;
            };
            if (!state.ok) return failed(state.error);
            const own = state.clients.filter(c => c.class === "org.vgs.shell" && c.title === shell.manifest.name && c.mapped);
            if (own.length === 0) return answer(null);
            if (own.length !== 1) return failed("clients=" + own.length);
            const client = own[0];
            const monitors = state.monitors.filter(m => m.id === client.monitor);
            if (monitors.length !== 1) return failed("monitors=" + monitors.length + " id=" + client.monitor);
            const monitor = monitors[0];
            if (!shell.compositor.onScreen(client, state.monitors)) return answer(null);
            const reserved = monitor.reserved;
            if (!Array.isArray(reserved) || reserved.length !== 4 || !reserved.every(n => Number.isFinite(n)))
                return failed("reserved monitor=" + monitor.name);
            if (![client.at, client.size].every(pair => Array.isArray(pair) && pair.length === 2 && pair.every(Number.isFinite))
                    || !Number.isFinite(monitor.x) || !Number.isFinite(monitor.y))
                return failed("geometry monitor=" + monitor.name);
            answer({ output: monitor.name, x: client.at[0] - monitor.x - reserved[0],
                y: client.at[1] - monitor.y - reserved[1], width: client.size[0], height: client.size[1] });
        });
    }

    // The bar J's click: while the reply card shows an answer, the console
    // opens at it, as a click on the card does; otherwise, a fault card
    // included, the summon host's toggle opens or closes the console from
    // the host's own state.
    function toggleConsole() {
        if (shell === null) return "refused: jarvis=not-ready";
        if (replyShown !== null && replyShown.answer !== null) {
            summonConsole();
            return "ok";
        }
        const reply = shell.surfaces.toggle("window", "{}");
        if (reply !== "ok") console.warn("jarvis: console " + reply);
        return reply;
    }

    function summonConsole() {
        if (shell === null) return;
        // While the reply card shows an answer, the console opens at it,
        // and the card hides.
        const card = replyShown;
        const payload = card !== null && card.answer !== null ? JSON.stringify({ answer: card.answer }) : "{}";
        if (card !== null) replyDismissed = card.key;
        const reply = shell.surfaces.summon("window", payload);
        if (reply !== "ok") console.warn("jarvis: console " + reply);
    }

    function protocolKey(message) {
        return String(message).replace(/^jarvis: protocol=/, "");
    }

    // The console's History panel on its Problems filter (Console.openProblems).
    function summonProblems() {
        if (shell === null) return;
        const reply = shell.surfaces.summon("window", JSON.stringify({ problems: true }));
        if (reply !== "ok") console.warn("jarvis: console " + reply);
    }

    function say(text) {
        if (shell === null || lifetime.kind !== "ready" || cause !== "" || !child.running || sessionState === null)
            return "refused: jarvis=not-ready";
        const fields = { type: "intent", intent: "say", text: String(text) };
        try {
            Protocol.accept(JSON.stringify(Object.assign({ v: 1, gen: 0, revision: shell.manifest.__revision }, fields)), "shell");
        } catch (error) { return "refused: say=" + protocolKey(error.message); }
        const refusal = Session.sayRefusal(sessionState);
        if (refusal !== null) return "refused: say=" + refusal;
        send(fields); return "ok";
    }

    function send(fields) {
        try {
            const wire = JSON.stringify(Object.assign({ v: 1,
                gen: sessionState === null ? 0 : sessionState.gen,
                revision: shell.manifest.__revision }, fields));
            Protocol.accept(wire, "shell");
            child.write(wire + "\n");
        } catch (error) { broken(error.message); }
    }

    // The local voice's release for a setup-local run, which its window asks
    // for before it installs: the daemon's local speech sidecar holds
    // local-setup.lock shared for its whole life, and the install takes it
    // alone. "none"; "waiting" from the ask until the daemon answers that the
    // sidecar has exited, or the daemon itself has, since its children die
    // with it; "released" until the run ends, which sends the end. A daemon
    // started since the ask is told again after its hello (localSetupChild).
    property string localSetupRelease: "none"
    // The childSerial of the daemon last told the run started.
    property int localSetupChild: -1
    readonly property bool localSetupTuiRunning: shell !== null && shell.tui.state["setup-local"] !== undefined && shell.tui.state["setup-local"].running
    // The in-place update a status read asks for (SetupGate.localUpdateAfterRead).
    // Keep the sidecar released through the next status read so it starts
    // from the publication the update left.
    property var localUpdate: Gate.UPDATE_IDLE
    readonly property bool localUpdateActive: localUpdate.kind === "waiting" || localUpdate.kind === "running" || localUpdate.kind === "checking"
    readonly property bool localSetupRunning: localSetupTuiRunning || localUpdateActive
    // A setup window's run changes the installation an ended attempt read,
    // so the read after it decides afresh.
    onLocalSetupTuiRunningChanged: if (!localSetupTuiRunning && (localUpdate.kind === "done" || localUpdate.kind === "timed-out")) localUpdate = Gate.UPDATE_IDLE
    onLocalSetupRunningChanged: {
        if (localSetupRunning || localSetupRelease === "none") return;
        localSetupRelease = "none";
        sendLocalSetup(false);
    }
    readonly property bool daemonRunning: child.running
    // A daemon that refused the update's ask while it still ran can still
    // hold the sidecar, so that release comes once it has ended.
    onDaemonRunningChanged: if (!daemonRunning && (localSetupRelease === "waiting"
            || localSetupRelease === "none" && localUpdate.kind === "waiting")) localSetupRelease = "released"
    function sendLocalSetup(running) {
        if (shell === null || cause !== "" || !child.running) return false;
        localSetupChild = childSerial;
        send({ type: "local-setup", running: running });
        return true;
    }
    // The run's ask, STEP: `begin` tells the daemon and answers `waiting`,
    // refused outside a setup-local run, which the core reports live from
    // its launch, or while no daemon runs, which holds no sidecar, so the
    // window installs at once; `state` answers `waiting` or
    // `released`. A daemon still starting may start its sidecar, so its ask
    // waits: its hello, or its readiness for a hello already sent, tells it.
    function localSetup(step) {
        if (step === "state") return localSetupRelease === "none" ? "refused: local-setup=not-asked" : localSetupRelease;
        if (step !== "begin") return "refused: local-setup=" + step;
        if (!localSetupRunning) return "refused: local-setup=no-run";
        if (localSetupRelease !== "none") return localSetupRelease;
        if (!child.running || cause !== "" || lifetime.kind !== "ready" && lifetime.kind !== "starting")
            return "refused: jarvis=not-running";
        localSetupRelease = "waiting";
        if (lifetime.kind === "ready") sendLocalSetup(true);
        return "waiting";
    }
    onLifetimeChanged: if (lifetime.kind === "ready" && localSetupRelease === "waiting" && localSetupChild !== childSerial) sendLocalSetup(true)
    onLocalSetupReleaseChanged: if (localSetupRelease === "released" && localUpdate.kind === "waiting") runLocalUpdate()
    function localUpdateRead() {
        if (localUpdate.kind === "checking" && localRuntime.pending) return;
        const next = Gate.localUpdateAfterRead(localUpdate, localRuntime.reading, localSetupTuiRunning);
        if (next.kind === localUpdate.kind && next.key === localUpdate.key) return;
        localUpdate = next;
        if (next.kind !== "waiting") return;
        const release = localSetup("begin");
        if (release === "released") runLocalUpdate();
        else if (release !== "waiting" && !child.running) localSetupRelease = "released";
    }
    function runLocalUpdate() {
        localUpdate = Object.assign({}, localUpdate, { kind: "running" });
        localUpdateProcess.running = true;
    }

    // Play VOICE, an offer of the Voice list, in the voice provider now
    // chosen: one fixed sentence, through the daemon's one preview route.
    // A cloud voice speaks it with the user's key; the Voice field's info
    // says so (Q5: one click plays, with no question).
    function previewVoice(voice) {
        if (shell === null || lifetime.kind !== "ready" || cause !== "" || !child.running || sessionState === null)
            return "refused: jarvis=not-ready";
        const refusal = Session.previewRefusal(sessionState);
        if (refusal !== null) return "refused: preview=" + refusal;
        if (typeof voice !== "string" || voice === "") return "refused: preview=voice";
        send({ type: "intent", intent: "preview", voice: voice });
        return "ok";
    }

    // The user chose VALUE for the field KEY on the Jarvis page in place of
    // PREVIOUS (the core's choice hook). A Local voice model may open the
    // local voice's download (LocalTier.chosen). A Voice provider starts at
    // most one step, which SetupGate.providerWindow names: the key editor
    // for a cloud voice with none of its keys stored, which puts PREVIOUS
    // back if the user cancels it, else the download for a voice that
    // hears on this computer with no tier ready.
    function voiceChosen(key, value, previous) {
        if (key === "localTier") {
            localTier.chosen(value);
            return;
        }
        switch (Gate.providerWindow(previous, value, localTier.reading, accountReader.voiceKeys, Providers.cloudVoice(value))) {
        case "key-editor":
            keyEditor.providerNeedsKey(previous);
            return;
        case "setup-local":
            localTier.setUp();
            return;
        case null:
            return;
        default:
            throw new Error("jarvis: provider-window unexpected");
        }
    }

    // The read-only folder command uses Home.resolve, the daemon's path
    // owner, even while that folder's contents fail its setup check.
    function resolveHomePath() {
        homePathRead = { kind: selectedHome === "" ? "empty" : "reading" };
        if (shell !== null) publishSetup(setupAnswer);
        if (homePathProbe.running || selectedHome === "") return;
        homePathProbe.selected = selectedHome;
        homePathProbe.code = -1;
        homePathProbe.output = "";
        homePathProbe.timedOut = false;
        homePathProbe.running = true;
        homePathDeadline.restart();
    }

    function homePathFinished() {
        homePathDeadline.stop();
        if (homePathProbe.selected !== selectedHome) { resolveHomePath(); return; }
        homePathRead = homePathProbe.code === 0 && !homePathProbe.timedOut && homePathProbe.output.endsWith("\n")
            ? { kind: "ready", path: homePathProbe.output.slice(0, -1) } : { kind: "failed" };
        if (shell !== null) publishSetup(setupAnswer);
    }

    function instructionsFile() {
        return homePathRead.kind === "ready" ? homePathRead.path + "/AGENTS.md" : "refused: home=none";
    }

    // The ElevenLabs voices row: the user's step until a key is chosen, then
    // the key's voice list as the daemon last reported it.
    function publishElevenLabs() {
        if (shell === null) return;
        const reply = StatusPublication.write(shell.status, "elevenLabs", Gate.elevenLabsStep({ provider: voiceProvider,
            keys: accountReader.voiceKeys, account: shell.settings.voiceAccount, answer: setupAnswer, voices: voiceOffers }));
        if (!shell.status.isOk(reply)) throw new Error("jarvis: " + reply);
    }

    function publishVoiceRoute() {
        if (voiceProvider === "") return;
        const reply = StatusPublication.write(shell.status, "voiceRoute", Gate.voiceRoute(voiceProvider, Providers.cloudVoice(voiceProvider)));
        if (!shell.status.isOk(reply)) throw new Error("jarvis: " + reply);
    }

    function publishEchoCancel() {
        if (shell === null || voiceProvider === "") return false;
        const values = Gate.echoCancellation(voiceProvider, echoCancel, shell.settings.holdToTalk);
        for (const key of ["echoCancel", "echoRoute"]) {
            const reply = StatusPublication.write(shell.status, key, key === "echoCancel" ? values.cancellation : values.route);
            if (!shell.status.isOk(reply)) throw new Error("jarvis: " + reply);
            if (reply !== "ok") return false;
        }
        return true;
    }

    // The route can fail after Talk has opened the call. Wait for the
    // daemon's verdict, never warn on a pending check or a preview.
    function explainInterruption() {
        if (sessionState === null || sessionState.conversation.purpose !== "conversation"
                || sessionState.settings.voiceProvider !== voiceProvider) return;
        if (interruptionNoticed) return;
        const options = Gate.interruptionNotice(voiceProvider, echoCancel, shell.settings.holdToTalk);
        if (options === null) return;
        interruptionNoticed = true;
        notice(options);
    }

    function publishInstructions() {
        if (instructionsShown === null) return true;
        const reply = StatusPublication.write(shell.status, "instructions",
            Gate.instructionsRow(instructionsShown, homePathRead, Gate.copyOf(mainReach)));
        if (!shell.status.isOk(reply)) throw new Error("jarvis: " + reply);
        return reply === "ok";
    }

    // The Conversation start text row from the last start-text message and
    // the last status's cautions, which name each text over its budget.
    function publishStartText() {
        if (startTextShown === null) return true;
        const reply = StatusPublication.write(shell.status, "startText", Gate.startTextStep(startTextShown,
            setupAnswer.kind === "answered" ? setupAnswer.causes : [], homePathRead, Gate.copyOf(mainReach)));
        if (!shell.status.isOk(reply)) throw new Error("jarvis: " + reply);
        return reply === "ok";
    }

    // The Replies rows from the last replies message, while it ran for the
    // home the daemon judges now (homeMessage.current).
    function publishReplies() {
        const reading = repliesShown !== null && repliesShown.home === homeMessage.current ? repliesShown.replies : null;
        const rows = Gate.replyRows(reading, Gate.copyOf(mainReach), replyWritesReady, reading === null ? null : repliesShown.write || null);
        const reply = StatusPublication.write(shell.status, "replyChoices", rows);
        if (!shell.status.isOk(reply)) throw new Error("jarvis: " + reply);
        return reply === "ok";
    }

    function replyChoice(press) {
        if (!replyWritesReady || repliesShown === null || repliesShown.home !== homeMessage.current)
            return "refused: action=replyChoices reason=not-offered";
        send({ type: "intent", intent: "reply-set", home: homeMessage.current, key: press.row, value: press.action });
        return "ok";
    }

    function ownerAskOperation() {
        return shell === null || shell.status.values.ownerAskAnswer === undefined ? null : shell.status.values.ownerAskAnswer;
    }

    function setOwnerAskOperation(operation) {
        const reply = StatusPublication.write(shell.status, "ownerAskAnswer", operation);
        if ((operation === null || reply !== "refused: status=ownerAskAnswer reason=size") && !shell.status.isOk(reply))
            throw new Error("jarvis: " + reply);
        return reply;
    }

    function unconfirmOwnerAsk() {
        const operation = ownerAskOperation();
        if (operation === null || (operation.kind !== "first-pending" && operation.kind !== "retry-pending")) return;
        // Same keys/request/result, shorter ASCII tag: this fits the core's
        // already-admitted aggregate even when another status used its spare room.
        const reply = setOwnerAskOperation(Object.assign({}, operation, { kind: "unknown" }));
        if (!shell.status.isOk(reply)) throw new Error("jarvis: " + reply);
    }

    function ownerAsksIntent(name, text) {
        if (shell === null || lifetime.kind !== "ready" || cause !== "" || !child.running)
            return "refused: jarvis=not-ready";
        if (name === "owner-ask-action" && locked) return "refused: owner-ask=locked";
        let request = null;
        if (name === "owner-ask-action") {
            try { request = JSON.parse(text); } catch (error) { return "refused: owner-ask=json"; }
        }
        const fields = name === "owner-ask-action" ? { type: "intent", intent: name, request: request } : { type: "intent", intent: name };
        try {
            Protocol.accept(JSON.stringify(Object.assign({ v: 1, gen: 0, revision: shell.manifest.__revision }, fields)), "shell");
        } catch (error) { return "refused: " + error.message; }
        if (name === "owner-ask-action") {
            const operation = ownerAskOperation();
            let kind = "first-pending";
            if (operation !== null && operation.home === shell.settings.home) {
                if (operation.kind === "first-pending" || operation.kind === "retry-pending")
                    return "refused: owner-ask=pending";
                if (operation.kind === "unknown") {
                    if (!["action", "id", "requestId", "expectedRevision", "text", "until"]
                            .every(key => operation.request[key] === request[key])) return "refused: owner-ask=unconfirmed";
                    kind = "retry-pending";
                }
            }
            // Reserve recovery before sending. The package alone owns revision
            // admission; optional visible rows cannot establish a replay's outcome.
            const reserved = setOwnerAskOperation({ kind: kind, home: shell.settings.home, request: request, result: null });
            if (reserved !== "ok") return reserved;
            fields.request = ownerAskOperation().request;
        }
        send(fields);
        return "ok";
    }

    // The owner's tasks with their whole text (StatusPublication.tasksEmpty),
    // in memory alone. The status carries one short row per task.
    property var ownerTasks: StatusPublication.tasksEmpty()

    // Publish the counts and the short rows. False once the status takes no
    // more writes from this instance.
    function showOwnerTasks() {
        const shown = StatusPublication.taskStatus(ownerTasks, taskSection);
        const counted = StatusPublication.write(shell.status, "ownerAskCounts", shown.counts);
        // Only a status with no room for 40 bytes refuses the counts, and
        // the badge then keeps the ones it has.
        if (counted === "refused: status=ownerAskCounts reason=size") console.warn("jarvis: " + counted);
        else if (!shell.status.isOk(counted)) throw new Error("jarvis: " + counted);
        const reply = StatusPublication.write(shell.status, "ownerAsks", shown.list);
        if (!shell.status.isOk(reply)) throw new Error("jarvis: " + reply);
        return reply === "ok";
    }

    // SECTION is on show: its short rows take the room before another's, and
    // the daemon reads its view.
    function showTaskSection(section) {
        if (Protocol.OWNER_TASK_SECTIONS.indexOf(section) === -1) return "refused: owner-asks=section";
        if (section === taskSection) return "ok";
        taskSection = section;
        showOwnerTasks();
        return "ok";
    }

    // The held task TEXT names by { id, revision }, or a refusal. Plugin IPC
    // is open to the user's other programs, so a locked session reads no
    // task and opens no link of one.
    function ownerTaskOf(text) {
        if (locked) return { reply: "refused: owner-ask=locked", row: null };
        let wanted;
        try { wanted = JSON.parse(text); } catch (error) { return { reply: "refused: owner-ask=json", row: null }; }
        const row = wanted === null || typeof wanted !== "object" ? null : StatusPublication.taskAt(ownerTasks, wanted.id, wanted.revision);
        return row === null ? { reply: "refused: owner-ask=changed", row: null } : { reply: "ok", row: row, place: wanted.place };
    }
    function ownerTaskText(text) {
        const found = ownerTaskOf(text);
        return found.row === null ? found.reply : JSON.stringify({ text: StatusPublication.taskText(found.row) });
    }
    // Open the place at index `place` of the task's links.
    function openOwnerTask(text) {
        const found = ownerTaskOf(text);
        if (found.row === null) return found.reply;
        const link = found.row.links[found.place];
        return link === undefined ? "refused: owner-ask=place" : shell.run.detached(DesktopLaunch.open(link.url));
    }

    function publishOwnerAsks(message) {
        if (message.type === "owner-asks-page") {
            ownerTasks = StatusPublication.tasksPage(ownerTasks, message);
            return true;
        }
        if (message.type === "owner-asks") {
            ownerTasks = StatusPublication.tasksHeard(ownerTasks, message.snapshot);
            return showOwnerTasks();
        }
        const operation = ownerAskOperation();
        if (operation === null || operation.home !== shell.settings.home
                || (operation.kind !== "first-pending" && operation.kind !== "retry-pending")
                || operation.request.requestId !== message.result.requestId) return true;
        if (message.result.kind === "unknown" || message.result.kind === "not-sent" && operation.kind === "retry-pending") {
            unconfirmOwnerAsk();
            return true;
        }
        const answered = setOwnerAskOperation(Object.assign({}, operation, { kind: "answered", result: message.result }));
        if (message.result.kind === "accepted" && shell.status.isOk(answered))
            ownerTasks = StatusPublication.tasksActed(ownerTasks, operation.request, new Date().toISOString());
        // The daemon reads the list again after each answer of the package.
        // An action that never reached it is followed by no read.
        if (message.result.kind !== "not-sent") {
            ownerTasks = Object.assign({}, ownerTasks, { settling: true });
            if (!showOwnerTasks()) return false;
        }
        if (answered !== "refused: status=ownerAskAnswer reason=size") return answered === "ok";
        // A larger receipt can lose its room after reservation. Keep the exact
        // retry, or the smaller known-not-sent terminal, rather than lose the action.
        console.warn("jarvis: " + answered);
        const retained = setOwnerAskOperation(Object.assign({}, operation,
            { kind: message.result.kind === "not-sent" ? "not-sent" : "unknown" }));
        if (!shell.status.isOk(retained)) throw new Error("jarvis: " + retained);
        return retained === "ok";
    }

    function stopTask(task) {
        if (shell === null || lifetime.kind !== "ready" || cause !== "" || !child.running)
            return "refused: jarvis=not-ready";
        const fields = { type: "intent", intent: "task-stop", task: String(task) };
        // An id typed at the IPC is the caller's error, not a broken daemon.
        try {
            Protocol.accept(JSON.stringify(Object.assign({ v: 1, gen: 0, revision: shell.manifest.__revision }, fields)), "shell");
        } catch (error) { return "refused: " + error.message; }
        send(fields);
        return "ok";
    }

    function respondTask(text) {
        if (shell === null || lifetime.kind !== "ready" || cause !== "" || !child.running)
            return "refused: jarvis=not-ready";
        if (locked) return "refused: task-answer=locked";
        let response;
        try { response = JSON.parse(text); } catch (error) { return "refused: task-answer=json"; }
        if (response === null || typeof response !== "object") return "refused: task-answer=shape";
        const fields = { type: "intent", intent: "task-respond", task: response.task,
            prompt: response.prompt, answer: response.answer };
        try {
            Protocol.accept(JSON.stringify(Object.assign({ v: 1, gen: 0, revision: shell.manifest.__revision }, fields)), "shell");
        } catch (error) { return "refused: " + error.message; }
        taskResponse = null;
        send(fields);
        return "ok";
    }

    function openTask(task) {
        if (shell === null || lifetime.kind !== "ready" || cause !== "" || !child.running)
            return "refused: jarvis=not-ready";
        if (locked) return "refused: task-open=locked";
        const fields = { type: "intent", intent: "task-open", task: String(task) };
        try {
            Protocol.accept(JSON.stringify(Object.assign({ v: 1, gen: 0, revision: shell.manifest.__revision }, fields)), "shell");
        } catch (error) { return "refused: " + error.message; }
        send(fields);
        return "ok";
    }

    function taskOpened(message) {
        if (locked) return;
        if (message.answer === "tmux" || message.answer === "engine") {
            const view = message.answer === "engine" ? "task-engine-view" : "task-view";
            const reply = shell.tui.run(view, [message.task], result => {
                if (result.code !== 0 || result.reason !== null)
                    taskOpenFailed(message.task, result.reason === null ? "exit-" + result.code : result.reason);
            });
            if (reply !== "ok") taskOpenFailed(message.task, reply);
            return;
        } else if (message.answer === "floating") {
            notice({ title: "Coding task", message: "This task runs in the floating terminal", tone: "info", icon: "terminal" });
            return;
        }
        taskOpenFailed(message.task, message.answer);
    }

    function taskOpenFailed(task, reason) {
        console.warn("jarvis: task-open=" + reason + " task=" + task);
        notice({ title: "Coding task not opened", message: "The coding task could not be opened.", tone: "danger", icon: "terminal" });
    }

    function sendTuiState() {
        if (shell === null || lifetime.kind !== "ready" || cause !== "" || !child.running) return;
        send({ type: "tui-state", name: "task", running: taskTuiRunning });
    }

    function taskAnswer(message) {
        if (message.answer === "stopped") return;
        console.warn("jarvis: task-stop=" + message.answer + " task=" + message.task);
        notice({ title: "Coding task not stopped",
            message: message.answer === "stop-in-flight" ? "This coding task is already stopping."
                : message.answer === "already-ended" ? "This coding task has already ended."
                : message.answer === "not-alive" ? "Jarvis could not find a running program for this coding task."
                : message.answer === "task-unknown" ? "Jarvis could not find this coding task."
                : message.answer === "identity-mismatch" ? "Jarvis could not confirm which programs belong to this coding task."
                : message.answer === "daemon-ending" ? "Jarvis is stopping. Try again when it is ready."
                : "Jarvis could not stop this coding task. Open its terminal to check it.", tone: "danger", icon: "vgs-letter-j" });
    }

    // One system notification; the core sends it and no other path draws it.
    // DONE, when given, receives the action id and delivery outcome (shell.notify.send).
    function notice(options, done) {
        const reply = shell.notify.send(options, done);
        if (reply !== "ok") console.error("jarvis: notice " + reply);
        return reply === "ok";
    }

    function forwardAnswer(message) {
        if (answerChunks === null) answerChunks = { key: message.key, screenOnly: message.screen_only, parts: [] };
        if (answerChunks.key !== message.key || answerChunks.screenOnly !== message.screen_only)
            throw new Error("jarvis: protocol=forward-answer-order");
        answerChunks.parts.push(message.text);
        if (message.more) return;
        const answer = answerChunks.parts.join("");
        answerChunks = null;
        const serial = childSerial;
        const done = (action, delivery, immediate) => {
            if (delivery === "delivered" && action === "open") {
                if (lockObservation()) delivery = "failed";
                else if (shell.surfaces.summon("window", JSON.stringify({ forwardedAnswer: answer })) !== "ok") {
                    console.error("jarvis: forwarded answer window could not open");
                    delivery = "failed";
                } else if (immediate === true) delivery = "shown";
            }
            // The notice carries its answer across a daemon restart. Only
            // the daemon that sent the answer can settle its receipt.
            if (serial !== childSerial || lifetime.kind !== "ready" || !child.running) return;
            send({ type: "forward-notice", key: message.key, delivery: delivery });
        };
        if (message.screen_only === true && !lockObservation()) {
            done("open", "delivered", true);
            return;
        }
        // The send's return accepts the operation. Delivery is known
        // after the user acts or dismisses, or the notification fails.
        const posted = notice({ title: "Jarvis main answered", message: "", tone: "info", icon: "vgs-letter-j",
            actions: [{ id: "open", label: "Open answer" }] }, (action, delivery) => done(action, delivery, false));
        if (!posted) done("", "failed");
    }

    function callNotice(message) {
        if (message.reason === "unbroken") {
            notice(View.callClosedNotice());
            return;
        }
        if (message.reason !== "continued" || sessionState === null) return;
        const serial = childSerial;
        const epoch = sessionState.history.epoch;
        const current = () => !lockObservation() && serial === childSerial && sessionState !== null
            && message.gen === sessionState.gen && epoch === sessionState.history.epoch
            && sessionState.conversation.kind !== "ended";
        if (!current()) return;
        let acted = false;
        notice(View.continuedNotice(), (action, delivery) => {
            if (acted || delivery !== "delivered" || action !== View.NEW_CONVERSATION_ACTION || !current()) return;
            acted = true;
            newConversation();
        });
    }

    function voiceRenewal(message) {
        if (sessionState === null || message.gen !== sessionState.gen || sessionState.conversation.kind === "ended") return;
        notice({ title: "Jarvis needs you to repeat that",
            message: "The voice connection restarted before you finished. Please repeat what you said.",
            tone: "warning", icon: "vgs-letter-j" });
    }

    function modelFallback(message) {
        if (sessionState === null || message.gen !== sessionState.gen || modelNotices.has(message.saved)) return;
        // Hello resolves an unset model too; only a stored choice needs this notice.
        const field = message.saved === shell.settings.model ? "model"
            : shell.settings.fallbacks.some(row => row.model === message.saved) ? "fallbacks" : null;
        if (field === null) return;
        modelNotices.add(message.saved);
        notice(View.modelFallbackNotice(message, field));
    }

    function shellStatus(availability) {
        const value = availability.kind === "available" ? { tone: "ok", text: "Ready" }
            : availability.kind === "checking" ? { tone: "info", text: "Checking" }
            : { tone: "warning", text: availability.reason === "bwrap-missing" ? "Needs bwrap" : "Unavailable", hint: availability.reason === "bwrap-missing"
                ? "[Install the missing tools](page:vgs.jarvis/Settings/Attention) to enable shell commands"
                : availability.reason === "public-runtime" ? "Jarvis could not prepare protected shell commands"
                : "This system cannot run protected shell commands" };
        const result = StatusPublication.write(shell.status, "shell", value);
        if (!shell.status.isOk(result)) throw new Error("jarvis: " + result);
        return result === "ok";
    }

    function publishMicrophoneMute() {
        if (shell === null) return;
        const result = StatusPublication.write(shell.status, "microphoneMute", microphoneMute);
        if (!shell.status.isOk(result)) throw new Error("jarvis: " + result);
    }

    function toggleMicrophoneMute() {
        if (microphoneMute.kind !== "ready") return "refused: microphone=unavailable";
        microphoneSource.audio.muted = !microphoneSource.audio.muted;
        return "ok";
    }

    // One reply per daemon request, from the capability that owns the act.
    // The reply carries the shell's own answer; the daemon reads every
    // effect back from Hyprland itself. Each handler answers {answer, data}.
    function requestHandlers() {
        const handlers = {
            "tui.run": args => ({ answer: shell.tui.run("task", args, () => {
                // A launch can end before its record reports running.
                if (lifetime.kind === "ready" && cause === "" && child.running)
                    send({ type: "tui-state", name: "task", running: false });
            }), data: null }),
            "compositor.reveal": args => ({ answer: shell.compositor.reveal([args[0]], false), data: null }),
            "run.detached": args => ({ answer: shell.run.detached(args), data: null }),
            "desktop.list": () => ({ answer: "ok", data: Protocol.desktopEntries(DesktopEntries.applications.values.map(entryRecord)) }),
            "desktop.launch": args => {
                const entry = DesktopEntries.byId(args[0]);
                const data = entry === null ? null : Protocol.desktopEntry(entryRecord(entry), true);
                if (data === null) return { answer: "refused: desktop=unknown", data: null };
                return { answer: shell.run.detached(DesktopLaunch.entry(entry)), data: data };
            },
            "dictation.cancel": () => ({ answer: shell.dictation.cancel(), data: null })
        };
        for (const kind of Object.keys(Protocol.REQUESTS)) {
            if (!kind.startsWith("compositor.") || handlers[kind] !== undefined) continue;
            const name = kind.slice("compositor.".length);
            handlers[kind] = args => ({ answer: shell.compositor[name].apply(null, args), data: null });
        }
        return handlers;
    }

    function serve(message) {
        if (message.kind === "screen.rules" || message.kind === "screen.ready" || message.kind === "screen.blank" || message.kind === "screen.restore") {
            screenRequest(message);
            return;
        }
        if (message.kind === "dictation.start" || message.kind === "dictation.state") {
            queueStart(message);
            return;
        }
        // The stop answers once voxtype wrote its words, in the core's
        // callback; a reply after the daemon ended is not sent.
        if (message.kind === "dictation.stop") {
            const serial = childSerial;
            const done = result => {
                if (serial === childSerial && lifetime.kind === "ready" && child.running) reply(message, result);
            };
            const answer = shell.dictation.stop(result => done(dictationWords(result)));
            if (answer !== "ok") done({ answer: answer, data: null });
            return;
        }
        if (message.kind === "input.observe" || message.kind === "input.keys") {
            const serial = childSerial;
            const done = value => {
                if (serial !== childSerial || lifetime.kind !== "ready" || !child.running) return;
                reply(message, { answer: value.ok ? "ok" : value.error, data: value.ok ? value : null });
            };
            try {
                if (message.kind === "input.observe") {
                    const args = message.args;
                    if (args[0] === "text") {
                        if (args[1] !== shell.manifest.hyprland.textKeyboard) {
                            done({ ok: false, error: "text-context" });
                            return;
                        }
                        shell.hyprland.checkTextKeyboard(ready => {
                            if (serial !== childSerial || lifetime.kind !== "ready" || !child.running) return;
                            if (ready) shell.compositor.observeInput(null, done);
                            else done({ ok: false, error: "text-context" });
                        });
                        return;
                    }
                    const point = args.length === 2 ? { x: args[0], y: args[1] } : (args[0] ?? null);
                    shell.compositor.observeInput(point, done);
                } else {
                    const effective = Object.values(shell.shortcut.keys).filter(key => key !== null);
                    shell.hyprland.resolveKeys(message.args.concat(effective), value => {
                        const current = Object.values(shell.shortcut.keys).filter(key => key !== null);
                        if (JSON.stringify(current) !== JSON.stringify(effective))
                            value = { ok: false, error: "refused: keymap=binds-changed" };
                        else if (value.ok) value = { ok: true, keys: value.keys, translation: value.translation, effective: effective };
                        done(value);
                    });
                }
            } catch (error) { done({ ok: false, error: String(error.message) }); }
            return;
        }
        if (requests === null) requests = requestHandlers();
        const handler = requests[message.kind];
        if (handler === undefined) throw new Error("jarvis: request=unserved kind=" + message.kind);
        let result = { answer: Protocol.lockedRefusal(message.kind, lockObservation(), message.args), data: null };
        if (result.answer === "") {
            try { result = handler(message.args); }
            catch (error) {
                // A capability that refuses by throwing answers its message.
                result = { answer: String(error.message), data: null };
            }
        }
        reply(message, result);
    }

    function reply(message, result) {
        const answer = Protocol.answer(result.answer);
        const wire = JSON.stringify({ v: 1, type: "reply", gen: message.gen, revision: message.revision,
            id: message.id, kind: message.kind, answer: answer, data: answer === "ok" ? result.data : null });
        Protocol.accept(wire, "shell");
        child.write(wire + "\n");
    }

    // The stop reply for the core's RESULT: voxtype's words, "" for none,
    // or the keyed failure. A text recording is never typed.
    function dictationWords(result) {
        if (result.kind === "empty") return { answer: "ok", data: { text: "" } };
        if (result.kind !== "text") return { answer: "refused: dictation=" + result.kind
            + (result.kind === "failed" ? " reason=" + result.reason : ""), data: null };
        if (result.text.length > Protocol.TEXT_MAX) return { answer: "refused: dictation=text-long", data: null };
        return { answer: "ok", data: { text: result.text } };
    }

    // A start waits while the core reads voxtype after the last recording's
    // command (state phase `unread`), when the core refuses a start; an older
    // start still waiting answers first.
    function queueStart(message) {
        if (message.kind === "dictation.state" && pendingStart?.message.kind === "dictation.start") {
            reply(message, { answer: "refused: dictation=state", data: null });
            return;
        }
        if (pendingStart !== null) startDictation(true);
        pendingStart = { message: message, serial: childSerial };
        startWait.restart();
        startDictation(false);
    }

    // A waiting observation expires without proof. An ordinary start takes
    // the core's answer even when the bound passes. The recording
    // records to the core's file and hands its words to the stop, never to
    // voxtype's output; a locked session starts none.
    function startDictation(waited) {
        const pending = pendingStart;
        if (pending === null) return;
        const state = shell.dictation.state;
        const observing = pending.message.kind === "dictation.state";
        // DictationModel.state reports the daemon's word, not the queued
        // command. A cancel leaves phase unread until its final read.
        const phase = observing ? pending.message.args[0] : "";
        const observed = observing && !waited && (phase === "idle" || phase === "recording")
            && state.daemon === "ready" && state.device === "default"
            && state.phase === phase && state.holder === (phase === "idle" ? "" : shell.manifest.id);
        if (!waited && (observing ? !observed : state.phase === "unread")) return;
        pendingStart = null;
        startWait.stop();
        if (pending.serial !== childSerial || lifetime.kind !== "ready" || !child.running) return;
        const refusal = lockObservation() ? "refused: locked" : Gate.dictationRefusal(state);
        const answer = refusal !== "" ? refusal : !observing ? shell.dictation.start("text")
            : observed ? "ok" : "refused: dictation=state";
        reply(pending.message, { answer: answer, data: null });
    }

    // Ends the recording this plugin holds, when the daemon that asked for
    // it ended, the session locked or the plugin is released.
    function cancelDictation() {
        if (shell === null || dictationState === null || dictationState.holder !== shell.manifest.id) return;
        const answer = shell.dictation.cancel();
        if (answer !== "ok") console.warn("jarvis: dictation-cancel " + answer);
    }

    // What a reply says of an entry. The launch itself is DesktopLaunch's.
    function entryRecord(entry) {
        return { id: entry.id, name: entry.name, startupClass: entry.startupClass, noDisplay: entry.noDisplay,
            terminal: entry.runInTerminal };
    }

    // The first offer stands for the unset value (design-system.md
    // § Settings pages), and Jarvis's unset device follows the system
    // default, so a device list leads with that default under PipeWire's own
    // name for it. Settings stores "" for that entry, never the name.
    function deviceOffers(key, devices) {
        const physical = devices.filter(choice => choice.value !== "jarvis_ec_source" && choice.value !== "jarvis_ec_sink");
        if (physical.length === 0) return physical;
        const systemDefault = key === "microphones" ? "@DEFAULT_AUDIO_SOURCE@" : "@DEFAULT_AUDIO_SINK@";
        return [{ label: "System default", value: systemDefault }].concat(physical);
    }
    function homeOffers(homes) {
        const offers = [{ label: "None", value: "none" }].concat(homes);
        if (!offers.some(choice => choice.value === "~/Jarvis"))
            offers.push({ label: "~/Jarvis", value: "~/Jarvis" });
        return offers;
    }

    // The launcher entry offers a change of home, so it lists the homes only
    // while there are two to pick between; with no rows the launcher draws
    // no entry (MenuModel.isVisible).
    function publishHomes(message) {
        homeMessage = message;
        const rows = message.homes.length < 2 ? [] : message.homes.map(choice => Object.assign({ id: choice.id, label: choice.label,
            icon: choice.value === message.current ? "folder-check" : "folder" },
            choice.value === message.current ? { description: "Current" } : {}));
        for (const [key, value] of [["homes", homeOffers(message.homes.map(choice => ({ label: choice.label, value: choice.value })))], ["homeRows", rows]]) {
            const reply = StatusPublication.write(shell.status, key, value);
            if (!shell.status.isOk(reply)) throw new Error("jarvis: " + reply);
            if (reply !== "ok") return false;
        }
        // The Replies rows follow the home the daemon judges.
        return publishReplies();
    }

    function switchHome(item) {
        const choice = homeMessage.homes.find(row => row.id === item);
        if (choice === undefined) return "refused: home=" + item + " reason=unlisted";
        const reply = shell.configure.set("home", choice.value);
        if (reply !== "ok") {
            console.warn("jarvis: home-setting " + reply);
            notice({ title: "Jarvis home not changed", message: "The Home folder setting could not be saved.",
                tone: "danger", icon: "folder" });
        }
        return reply;
    }

    // The hello's refusal REASON, keyed by JarvisProtocol, names the
    // setting to change where it names one.
    function refuseStart(reason) {
        console.warn(reason);
        const key = Protocol.refusedSetting(reason);
        const entry = key === "" ? undefined : shell.manifest.schema[key];
        startRefusal = Gate.startRefusal(key, entry === undefined ? "" : entry.label, shell.settings);
        broken(startRefusal.cause);
    }

    // A refused start whose setting has changed since starts again, with
    // the whole retry allowance: the user changed what stopped it. The
    // retry timer starts it, as for a retry, outside the caller's handler.
    function restartRefused() {
        if (startRefusal === null || lifetime.kind !== "problem" || Gate.refusalHolds(startRefusal, shell.settings)) return;
        startRefusal = null;
        retries = 0;
        lifetime = { kind: "retry" };
        retry.interval = 0;
        retry.start();
    }

    function broken(reason) {
        unconfirmOwnerAsk();
        cause = reason;
        console.warn(reason);
        if (shell !== null && lifetime.kind !== "stopped") {
            const retrying = startRefusal === null;
            publishDaemon(Gate.startStatus(cause, retrying));
            publishSetup(retrying ? { kind: "problem", cause, action: Gate.RETRYING_START } : { kind: "problem", cause });
        }
        child.stdinEnabled = false;
        child.running = false;
        stopDeadline.restart();
    }

    function receive(chunk) {
        if (cause !== "" || lifetime.kind === "stopped") return;
        try {
            const framed = Protocol.feed(outputTail, chunk);
            outputTail = framed.tail;
            for (const line of framed.lines) {
                const message = Protocol.accept(line, "daemon");
                if (message.revision !== shell.manifest.__revision)
                    throw new Error("jarvis: protocol=identity");
                if (message.type === "voice-renewal") {
                    voiceRenewal(message);
                    continue;
                }
                if (message.type === "model-fallback") {
                    modelFallback(message);
                    continue;
                }
                if (message.type === "call-notice") {
                    callNotice(message);
                    continue;
                }
                if (message.type === "allow") {
                    saveGrant(message);
                    continue;
                }
                if (message.type === "devices") {
                    for (const key of ["microphones", "speakers"]) {
                        const reply = StatusPublication.write(shell.status, key, deviceOffers(key, message[key]));
                        if (!shell.status.isOk(reply)) throw new Error("jarvis: " + reply);
                        if (reply !== "ok") return;
                    }
                    // Audio sends a failure's empty list before its fault, so a
                    // list after a fault is a later discovery.
                    if (audioHealth.kind !== "ready") {
                        audioHealth = { kind: "ready" };
                        const report = StatusPublication.write(shell.status, "audio", { tone: "ok", text: "Device list ready" });
                        if (!shell.status.isOk(report)) throw new Error("jarvis: " + report);
                        if (report !== "ok") return;
                    }
                    continue;
                }
                if (message.type === "echo-cancel") {
                    echoCancel = { state: message.state, reason: message.reason };
                    if (!publishEchoCancel()) return;
                    if (sessionState !== null && message.gen === sessionState.gen) explainInterruption();
                    continue;
                }
                if (message.type === "homes") {
                    if (!publishHomes(message)) return;
                    fleetRuntime.refresh();
                    continue;
                }
                if (message.type === "voices") {
                    const reply = StatusPublication.write(shell.status, "voices", message.voices);
                    if (!shell.status.isOk(reply)) throw new Error("jarvis: " + reply);
                    if (reply !== "ok") return;
                    voiceOffers = message.voices.length;
                    continue;
                }
                if (message.type === "instructions") {
                    instructionsShown = message.instructions;
                    if (!publishInstructions()) return;
                    continue;
                }
                if (message.type === "home-drift") {
                    driftShown = message;
                    if (!publishShellSetup()) return;
                    continue;
                }
                if (message.type === "start-text") {
                    startTextShown = message.size;
                    if (!publishStartText()) return;
                    continue;
                }
                if (message.type === "replies") {
                    repliesShown = message;
                    if (!publishReplies()) return;
                    continue;
                }
                if (message.type === "request") {
                    serve(message);
                    continue;
                }
                if (message.type === "input-ready") {
                    const keys = message.commands.indexOf("wtype") !== -1;
                    const pointer = message.commands.indexOf("wlrctl") !== -1 || message.commands.indexOf("ydotool") !== -1;
                    if (!publishInput({ tone: keys && pointer ? "ok" : "warning",
                        text: "Keys " + (keys ? "ready" : "unavailable") + "; pointer " + (pointer ? "ready" : "unavailable"), action: true })) return;
                    continue;
                }
                if (message.type === "audio-fault") {
                    // The keyed reason goes to the log; the page and the bar
                    // say what stopped.
                    console.warn("jarvis: audio-fault=" + message.reason);
                    audioHealth = { kind: "fault", reason: message.reason };
                    const report = StatusPublication.write(shell.status, "audio", { tone: "danger", text: "Microphones and speakers unavailable" });
                    if (!shell.status.isOk(report)) throw new Error("jarvis: " + report);
                    if (report !== "ok") return;
                    continue;
                }
                if (message.type === "shell-status") {
                    if (!shellStatus(message.availability)) return;
                    continue;
                }
                if (message.type === "memory") {
                    const reply = StatusPublication.write(shell.status, "memory", { tone: "warning", text: "Off",
                        hint: "Memory search needs Node 22.13 or later with SQLite. Jarvis still answers without it." });
                    if (!shell.status.isOk(reply)) throw new Error("jarvis: " + reply);
                    if (reply !== "ok") return;
                    continue;
                }
                if (message.type === "screen-task") {
                    const reply = StatusPublication.write(shell.status, "screenTask", screenStatus(message));
                    if (!shell.status.isOk(reply)) throw new Error("jarvis: " + reply);
                    if (reply !== "ok") return;
                    continue;
                }
                if (message.type === "memory-inbox") {
                    const reply = StatusPublication.write(shell.status, "memoryInbox", message.entries);
                    if (!shell.status.isOk(reply)) throw new Error("jarvis: " + reply);
                    if (reply !== "ok") return;
                    continue;
                }
                if (message.type === "local-setup") {
                    if (localSetupRelease === "waiting") localSetupRelease = "released";
                    continue;
                }
                if (message.type === "tasks") {
                    const reply = StatusPublication.write(shell.status, "tasks", message.count);
                    if (!shell.status.isOk(reply)) throw new Error("jarvis: " + reply);
                    if (reply !== "ok") return;
                    continue;
                }
                if (message.type === "task-list" || message.type === "audit-failures") {
                    const reply = StatusPublication.write(shell.status, message.type === "task-list" ? "taskList" : "auditFailures", message.rows);
                    if (!shell.status.isOk(reply)) throw new Error("jarvis: " + reply);
                    if (reply !== "ok") return;
                    continue;
                }
                if (message.type === "task-open") {
                    taskOpened(message);
                    continue;
                }
                if (message.type === "task-prompts") {
                    taskPrompts = message.prompts;
                    continue;
                }
                if (message.type === "task-response") {
                    taskResponse = { task: message.task, prompt: message.prompt, answer: message.answer };
                    continue;
                }
                if (message.type === "task-answer") {
                    taskAnswer(message);
                    continue;
                }
                if (message.type === "level") {
                    if (sessionState !== null && message.gen === sessionState.gen) {
                        const reply = StatusPublication.write(shell.status, "level", message.level);
                        if (!shell.status.isOk(reply)) throw new Error("jarvis: " + reply);
                        if (reply !== "ok") return;
                    }
                    continue;
                }
                if (["owner-asks", "owner-asks-page", "owner-ask-answer"].indexOf(message.type) !== -1) {
                    if (!publishOwnerAsks(message)) return;
                    continue;
                }
                if (message.type === "main-reach") {
                    if (!publishMainReach(message.home, message.reach)) return;
                    continue;
                }
                if (message.type === "forward-answer") {
                    forwardAnswer(message);
                    continue;
                }
                if (message.type === "display") {
                    // The engine observes mute before the state snapshot
                    // reaches us. Bubble gates the words on the snapshot.
                    if (sessionState !== null && sessionState.gen === message.gen
                            && (sessionState.turn.kind !== "thinking" || sessionState.turn.op === message.op)) {
                        if (message.text !== "") displayAnswer = message;
                        else if (displayAnswer !== null && displayAnswer.op === message.op) displayAnswer = null;
                    }
                    continue;
                }
                if (message.type === "transcript") {
                    // A caption from an ended conversation never replaces the current one.
                    if (sessionState !== null && message.gen === sessionState.gen) {
                        const reply = StatusPublication.write(shell.status, "transcript", { gen: message.gen, role: message.role,
                            text: message.text, stage: message.stage, rev: message.rev });
                        if (!shell.status.isOk(reply)) throw new Error("jarvis: " + reply);
                        if (reply !== "ok") return;
                        replyCaption = View.replyCaptionOf(message, sessionState);
                        const segment = { gen: message.gen, role: message.role, text: message.text, stage: message.stage,
                            source: message.source, origin: message.origin, started: conversationStarted,
                            at: Date.now(), session: childSerial + ":" + sessionState.history.epoch };
                        conversationLog = Conversation.update(conversationLog, segment);
                        const history = StatusPublication.write(shell.status, "conversation", conversationLog);
                        if (!shell.status.isOk(history)) throw new Error("jarvis: " + history);
                        if (history !== "ok") return;
                    }
                    continue;
                }
                if (message.type === "state") {
                    // An ordered old lock snapshot can precede the latest
                    // hello's answer. Do not publish it as current state.
                    if ((message.state.gate.reason === "locked") !== lockObservation()) continue;
                    const fault = message.state.fault;
                    if (fault.kind !== "none" && (sessionState === null || JSON.stringify(sessionState.fault) !== JSON.stringify(fault)))
                        console.warn("jarvis: fault=" + fault.reason + " kind=" + fault.kind);
                    const previousState = sessionState;
                    sessionState = message.state;
                    conversationChanged(previousState, sessionState);
                    restartChanged(previousState, sessionState);
                    if (!publishShellSetup()) return;
                    const result = StatusPublication.write(shell.status, "detail", { phase: message.phase, seq: message.seq, state: message.state,
                        brain: message.brain, conversationId: childSerial + ":" + message.state.history.epoch });
                    if (!shell.status.isOk(result)) throw new Error("jarvis: " + result);
                    if (result !== "ok") return;
                    if ((sessionState.input.kind === "conversation" || sessionState.input.kind === "held")
                            && (previousState === null || previousState.gen !== sessionState.gen
                                || previousState.input.kind !== sessionState.input.kind))
                        explainInterruption();
                    continue;
                }
                // An earlier snapshot can answer after the observed lock
                // changed. Wait for the current snapshot's ordered reply.
                if (message.daemon !== (lockObservation() ? "locked" : "ready")) continue;
                lifetime = { kind: "ready" };
                helloDeadline.stop();
                if (!publish("info", message.daemon === "locked" ? "Jarvis is locked; microphone is off" : "Jarvis is ready; microphone is off")) return;
                // A home text over its budget is a caution of the home step.
                if (!publishSetup({ kind: "answered", causes: message.cautions.concat(message.causes) })) return;
                if (!publishInstructions() || !publishStartText()) return;
                sendTuiState();
                queueIndicator();
                refreshShell();
                deliverDrift();
            }
        } catch (error) { broken(error.message); }
    }

    function ended(completion) {
        helloDeadline.stop();
        stopDeadline.stop();
        if (lifetime.kind === "stopped") return;
        shell.compositor.releaseCaptureRules();
        unconfirmOwnerAsk();
        if (outputTail !== "") cause = "jarvis: protocol=unterminated-line";
        if (errorTail !== "") cause = errorTail;
        if (cause === "") cause = "jarvis: daemon=ended";
        const permanent = startRefusal !== null || completion !== null && completion.status === 0 && completion.code === 78;
        // The keyed cause goes to the log; the daemon row says what happened.
        console.warn("jarvis: ended cause=" + cause);
        pendingStart = null;
        startWait.stop();
        cancelDictation();
        // The ended child's Session state is no longer current: neither the
        // retry wait nor a problem may show or act on it.
        sessionState = null;
        shellStatus({ kind: "unavailable", reason: "daemon-ended" });
        const stale = StatusPublication.write(shell.status, "detail", null);
        if (!shell.status.isOk(stale)) throw new Error("jarvis: " + stale);
        if (stale !== "ok") return;
        // A screen task ends itself within seconds of the daemon's end.
        const noTask = StatusPublication.write(shell.status, "screenTask", null);
        if (!shell.status.isOk(noTask)) throw new Error("jarvis: " + noTask);
        // No one reads the owner's tasks now; the last list stays under a
        // notice that says so.
        if (!publishOwnerAsks({ type: "owner-asks", snapshot: { kind: "unavailable", reason: "stopped",
                at: new Date().toISOString(), asked: false } })) return;
        if (permanent || retries === 5) {
            lifetime = { kind: "problem" };
            publishDaemon(Gate.startStatus(cause, false));
            publishSetup({ kind: "problem", cause });
            notice(Gate.stoppedNotice(cause));
            // The setting can change before the child is gone.
            restartRefused();
            return;
        }
        // A successful hello does not reset the allowance: a daemon that
        // repeatedly answers then dies cannot restart forever.
        retry.interval = 250 * Math.pow(2, retries);
        retries++;
        lifetime = { kind: "retry" };
        publishDaemon(Gate.startStatus(cause, true));
        publishSetup({ kind: "problem", cause, action: Gate.RETRYING_START });
        retry.start();
    }

    Component.onDestruction: {
        // Plugins.destroyBuilt drains the context before destroying this
        // object. Readiness changes below still emit property signals.
        destroying = true;
        if (ownerAskOperation() !== null) setOwnerAskOperation(null);
        cancelDictation();
        lifetime = { kind: "stopped" };
        retry.stop();
        helloDeadline.stop();
        stopDeadline.stop();
        child.stdinEnabled = false;
    }

    Component {
        id: bubble
        Jarvis.Bubble { service: root }
    }

    // Hyprland 0.56.2 posts movewindowv2 from CWindow::moveToWorkspace
    // alone (src/desktop/view/Window.cpp:534-580). While both surfaces are
    // up, also sample the floating console on its existing workspace. A read
    // failure keeps the previous placement; an unanswered opening retries.
    Timer {
        interval: 250
        repeat: true
        running: root.placementKey !== "" && !root.consoleReading
            && (root.consoleBox !== null || root.consoleKey !== root.placementKey || root.consoleFailure !== "")
        onTriggered: root.readConsoleBox()
    }
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Hyprland/Hyprland
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (event.name === "configreloaded" && root.lifetime.kind === "ready" && child.running && root.cause === "" && !root.destroying)
                root.send({ type: "screen-reloaded" });
            if (event.name === "focusedmon") {
                root.outputFocus = event.parse(2)[0];
            } else if (event.name === "monitorremoved" && event.data === root.focusedOutput) {
                root.outputFocus = "";
            } else if (root.bubbleWanted
                    && (event.name === "openwindow" || event.name === "closewindow" || event.name === "movewindowv2"
                        || event.name === "workspacev2" || event.name === "activespecial")) {
                root.readConsoleBox();
            }
        }
    }

    Process {
        id: child
        property var completion: null
        command: ["node", root.daemon, "--tree", Quickshell.shellDir + "/.."]
        stdinEnabled: true
        clearEnvironment: true
        // The explicit account roots reach the daemon's protected path judge.
        environment: Object.assign({
            PATH: Quickshell.env("PATH"), HOME: Quickshell.env("HOME"),
            XDG_CONFIG_HOME: Quickshell.env("XDG_CONFIG_HOME"), XDG_STATE_HOME: Quickshell.env("XDG_STATE_HOME"),
            XDG_DATA_HOME: Quickshell.env("XDG_DATA_HOME"), XDG_RUNTIME_DIR: Quickshell.env("XDG_RUNTIME_DIR"),
            CLAUDE_CONFIG_DIR: Quickshell.env("CLAUDE_CONFIG_DIR"), CODEX_HOME: Quickshell.env("CODEX_HOME"),
            HYPRLAND_INSTANCE_SIGNATURE: Quickshell.env("HYPRLAND_INSTANCE_SIGNATURE"),
            // The desktop tool executors hand these to their commands alone.
            WAYLAND_DISPLAY: Quickshell.env("WAYLAND_DISPLAY"),
            DBUS_SESSION_BUS_ADDRESS: Quickshell.env("DBUS_SESSION_BUS_ADDRESS"),
            YDOTOOL_SOCKET: Quickshell.env("YDOTOOL_SOCKET"),
            // The Jarvis package's forward signs its SSH call with the
            // user's agent (Satellite.js hands it to that command alone).
            SSH_AUTH_SOCK: Quickshell.env("SSH_AUTH_SOCK"),
            // A test run's marker and its trace path: under both, and only
            // then, the engine writes what the brain wrote (ChainedEngine.js).
            VGS_TEST_RUN: Quickshell.env("VGS_TEST_RUN"), VGS_JARVIS_TRACE: Quickshell.env("VGS_JARVIS_TRACE"),
            LANG: "C.UTF-8"
        }, AccountDirectories.accountVariables(name => Quickshell.env(name)))
        stdout: SplitParser { splitMarker: ""; onRead: data => root.receive(data) }
        stderr: SplitParser {
            splitMarker: ""
            onRead: data => {
                try {
                    const framed = Protocol.feed(root.errorTail, data);
                    root.errorTail = framed.tail;
                    for (const line of framed.lines) {
                        if (line.startsWith("jarvis: info ")) console.log("jarvis: stderr=" + line);
                        else {
                            // Gate classifies the payload; jarvisd's timestamp stays in the log.
                            // A `jarvis: warn ` line is one the daemon goes on past
                            // (jarvisd.js diagnostic), never the cause it ends with.
                            if (!line.startsWith("jarvis: warn "))
                                root.lastDiagnostic = line.replace(/ time=\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$/, "");
                            console.warn("jarvis: stderr=" + line);
                        }
                    }
                } catch (error) { root.broken(error.message); }
            }
        }
        onStarted: {
            root.hello();
            if (root.cause === "") helloDeadline.start();
        }
        onExited: (code, status) => {
            completion = { code: code, status: status };
            if (root.cause === "") root.cause = root.lastDiagnostic !== "" ? root.lastDiagnostic
                : "jarvis: daemon=exit code=" + code + " status=" + status;
        }
        onRunningChanged: {
            if (running) return;
            // Process::onFinished disconnects the old QProcess and ends its
            // parsers before runningChanged, so a replacement cannot receive
            // an old child's callback through this Process.
            // https://git.outfoxxed.me/quickshell/quickshell/src/commit/2b4501a282689792b62e94f3fb30d8f512324fe6/src/io/process.cpp
            const done = completion;
            completion = null;
            root.ended(done);
        }
    }
    // Start bound: 108750 ms. It is 6 hello attempts x 5000 ms, six
    // forced-stop waits x 1000 ms, plus
    // retry backoff of 250+500+1000+2000+4000 ms, plus LocalSpeech.js
    // ready bound of 60000 ms, plus the setup probe bound of 10000 ms.
    // scripts/jarvis-selftest.sh --cold 10 on this machine on 2026-10-10
    // measured the setting place only: median 427.5 ms, max 478 ms, CPU
    // pressure some avg10=0.00 avg60=0.17 avg300=2.16.
    Timer { id: retry; onTriggered: root.start() }
    Timer { id: helloDeadline; interval: 5000; onTriggered: root.broken("jarvis: hello=timeout") }
    // A dictation start's wait for the core's read: one `voxtype status`
    // run after the last recording's command. It is the time the core gives
    // a daemon to take a cancel (DictationModel.js GRACE_MS, 2000 ms), a
    // bound on one voxtype command; no reading measured the read itself.
    Timer { id: startWait; interval: 2000; onTriggered: root.startDictation(true) }
    Timer {
        id: stopDeadline
        interval: 1000
        // Quickshell.Io Process.signal(int) is in the installed 0.3.1
        // quickshell-io.qmltypes. SIGKILL bounds a child that ignores the
        // SIGTERM sent by running=false after a hello timeout.
        onTriggered: if (child.running) child.signal(9)
    }
    // A finished key, account or local voice step can change what the
    // engine judges, so each reader's refresh sends the daemon a fresh
    // snapshot; hello() sends none while the child is not running or broken.
    Jarvis.Keys { id: keyReader; shell: root.shell; onRefreshed: root.hello() }
    // Every key write, Check and removal, and the Providers and keys list.
    Jarvis.KeyEditor {
        id: keyEditor
        shell: root.shell
        replyChoice: press => root.replyChoice(press)
        checkLocalModel: action => action === "retry" ? modelRuntime.retryRemoval() : modelRuntime.check()
        accounts: accountReader
        keys: keyReader
        // A replaced or removed key that a conversation uses ends it, so no
        // conversation goes on with a key that is no longer the stored one.
        onInUseChanged: root.newConversation()
    }
    // A tier setup changes whether the cloned voice can run, so the clone
    // row reads again after each local voice check.
    // Local voice is required only while it is the voice the daemon runs,
    // so the row reads again when that voice changes.
    Jarvis.LocalRuntime {
        id: localRuntime
        readonly property string provider: root.voiceProvider
        readonly property bool updateActive: root.localUpdateActive
        readonly property var updateFailure: root.localSetupTuiRunning ? null : Gate.localUpdateFailure(reading, root.localUpdate)
        shell: root.shell
        // The binding's value is the function: QML records the properties
        // a binding reads while it evaluates (Qt 6 Property Binding), so
        // root.voiceStep, read when the reader calls it, is no dependency.
        // publishSetup republishes the row after each Voice step value.
        shape: value => Gate.localVoiceStep(value, localRuntime.provider, root.voiceStep)
        onProviderChanged: refresh()
        onRefreshed: {
            root.localUpdateRead();
            if (!root.publishShellSetup()) return;
            root.hello();
            cloneRuntime.refresh();
        }
    }
    Timer {
        // Match setup-local release's LOCK_WAIT. In the Quickshell 0.3.1
        // guide, Timer.running controls whether its countdown is active.
        interval: 30000
        running: root.localUpdate.kind === "waiting"
        repeat: false
        onTriggered: {
            if (root.localUpdate.kind !== "waiting") return;
            root.localUpdate = Object.assign({}, root.localUpdate, { kind: "timed-out" });
            root.publishShellSetup();
        }
    }
    // Process owns the updater and its descendants when the shell exits
    // (Quickshell 0.3.1, Quickshell.Io/Process, and the engine's owned-process patch).
    Process {
        id: localUpdateProcess
        command: ["python3", "-I", localRuntime.program, "update"]
        clearEnvironment: true
        environment: ({
            PATH: Quickshell.env("PATH"), HOME: Quickshell.env("HOME"),
            XDG_STATE_HOME: Quickshell.env("XDG_STATE_HOME"),
            XDG_DATA_HOME: Quickshell.env("XDG_DATA_HOME"), LC_ALL: "C.UTF-8"
        })
        stdout: SplitParser {}
        // The run's cause, also one its record could not hold. SplitParser
        // emits read once per line by default (Quickshell 0.3.1,
        // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/SplitParser/).
        // That page leaves its order against the exit unstated, so a line
        // counts until the status read the exit starts has settled.
        stderr: SplitParser {
            onRead: data => {
                const ended = Gate.localUpdateLine(data);
                if (ended !== null && (root.localUpdate.kind === "running" || root.localUpdate.kind === "checking"))
                    root.localUpdate = Object.assign({}, root.localUpdate, ended);
            }
        }
        onRunningChanged: {
            if (running || root.localUpdate.kind !== "running") return;
            root.localUpdate = Object.assign({}, root.localUpdate, { kind: "checking" });
            localRuntime.refresh();
            localTier.refresh();
        }
    }
    // The Voice step names the download size and a failed setup from the
    // tier reading, which can arrive after the setup answer.
    Jarvis.LocalTier { id: localTier; shell: root.shell; onReadingChanged: root.publishShellSetup() }
    Jarvis.CloneRuntime {
        id: cloneRuntime
        shell: root.shell
        provider: root.voiceProvider
        selectedTier: localTier.wantedTier
        readyTier: localTier.readyTier
        onRefreshed: root.hello()
    }
    Jarvis.BrowserRuntime { shell: root.shell }
    Jarvis.ModelRuntime {
        id: modelRuntime
        shell: root.shell
        viewed: root.settingsViewed
        accounts: accountReader
    }
    // The screen task's client, read by the same setup status reader.
    Jarvis.LocalRuntime {
        shell: root.shell
        statusKey: "screenSetup"
        tuiName: "setup-screen"
        requires: ["curl"]
        command: ["python3", "-I", program, "screen", "status"]
        shape: value => Gate.skydiveStep(value, shell.settings.skydive)
    }
    Jarvis.FleetRuntime {
        id: fleetRuntime
        shell: root.shell
        satellite: Gate.role(root.mainReach) === "satellite"
        shape: value => Gate.fleetRoute(value, root.homeReady, fleetRuntime.satellite)
    }
    Jarvis.HomeRepair {
        id: homeRepair
        shell: root.shell
        wanted: root.setupAnswer.kind === "answered" && root.setupAnswer.causes.indexOf("home=package") !== -1
        onResultChanged: if (root.shell !== null) root.publishShellSetup()
        // A finished Repair or Update judges the home again and reads its
        // drift again.
        onRecheck: { root.hello(); root.askDrift(); }
    }
    Process {
        id: roleReader
        property string home: ""
        property string output: ""
        property bool again: false
        stdout: StdioCollector { onStreamFinished: roleReader.output = text }
        stderr: StdioCollector {}
        onRunningChanged: if (!running) root.roleReadAlone()
    }
    Process {
        id: homePathProbe
        property string selected: ""
        property string output: ""
        property int code: -1
        property bool timedOut: false
        command: ["node", fleetRuntime.program, "--tree", Quickshell.shellDir + "/..", "folder", selected]
        clearEnvironment: true
        environment: ({ PATH: Quickshell.env("PATH"), HOME: Quickshell.env("HOME"), LANG: "C.UTF-8" })
        stdout: StdioCollector { onStreamFinished: homePathProbe.output = text }
        stderr: StdioCollector {}
        // As in LocalRuntime: failed starts end through runningChanged;
        // successful exits supply their code before the end handler.
        onExited: (code, status) => homePathProbe.code = status === 0 ? code : -1
        onRunningChanged: if (!running) root.homePathFinished()
    }
    Timer {
        id: homePathDeadline
        // The folder probe is read-only. Reuse the local setup reader's
        // bound so a stuck helper cannot keep the file action waiting.
        interval: 10000
        repeat: false
        onTriggered: { homePathProbe.timedOut = true; homePathProbe.running = false; }
    }
    // The Setup summary names a session that cannot start.
    Jarvis.SessionStart { id: sessionStart; shell: root.shell; roleReading: root.roleReading; onResultChanged: root.publishShellSetup() }
    Jarvis.Accounts { id: accountReader; shell: root.shell; keyring: keyReader; onRefreshed: root.hello() }
}
