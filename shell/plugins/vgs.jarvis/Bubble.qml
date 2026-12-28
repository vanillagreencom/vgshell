import QtQuick
import Quickshell
import qs.Commons
import qs.Ui
import "Appearance.js" as Appearance
import "Session.js" as Session
import "WidgetView.js" as View
import "AccountProviders.js" as Providers

// Jarvis's overlay on the focused screen: the orb in the style the Orb
// style setting names and the look of the Session's phase, at the place
// the Orb place setting names, bottom middle or top middle, and one card
// of text on the orb's free side, above it at the bottom and below it at
// the top. The orb's centre follows only the layer's size, the setting and
// the open's move: Minimize and the console change only its diameter, and
// no text, control, request or console moves it. The card holds the
// status line nearest the orb and the body beyond it, as
// WidgetView.overlayCard chooses them; it grows away from the orb only,
// from an edge that clears both the orb and its capsule. Opening moves the
// overlay once, away from its edge into its place, and closing once, back,
// drawn whole, before it hides. It draws in the plugin's own look
// (Appearance.js). Nothing stands behind the orb: each style draws its own
// disc. Stop and More stand on a capsule beside the orb on its right, at
// its middle height. The card and the capsule are plates of the shared
// glass (the Glass page's Jarvis row), their edge light paced, since a
// fault can stay up all day; the look's `plate.gap` parts them, so each
// draws as glass (GlassSurface.overContent). A plate shows and goes at
// once; only what stands on it fades. A passive layer takes clicks only on
// `inputItems` (D026).
//
// While the overlay is active (listening, thinking, acting, speaking, a
// held request or a fault) the orb takes the pointer on the look's hit
// square over its centre, and each line of text while it shows. Stop
// shows while work can be stopped. More shows while the pointer rests on
// the orb, fading over the look's `icon.fade`; the bridge, one rectangle
// from inside the hit square to the capsule's near edge, and the look's
// `icon.hold` keep it shown on the way to it, and a menu opened while it
// shows keeps it until the menu closes. A press on the orb, or a right
// click on it or on the card, opens More's menu at the press, so touch
// reaches it too. Over the console the orb takes only its own small square
// and shows no capsule, so the console's message box and buttons stay
// free. An unavailable service takes no pointer.
Item {
    id: root
    property var screen: null
    property var service: null
    readonly property var look: Theme.appearance(Appearance.TOKENS, Appearance.LIGHT, { surface: "jarvis", clear: Appearance.CLEAR })
    readonly property var host: QsWindow.window
    // The Orb style setting, the name of the orb's shader; "" before the
    // service has a shell, when the overlay is not shown.
    readonly property string orbStyle: service === null || service.shell === null ? "" : service.shell.settings.orbStyle
    // The Orb place setting: the top middle, or the bottom middle, the
    // manifest's default. A close keeps the place it drew in.
    readonly property bool atTop: retainedPlacement !== null ? retainedPlacement.top
        : service !== null && service.shell !== null && service.shell.settings.orbPlace === "top"
    readonly property var state: service === null ? null : service.sessionState
    readonly property string phase: state === null ? "down" : Session.phaseOf(state)
    readonly property bool hidden: state !== null && state.visibility.kind === "hidden"
    // Half the drawn height of an orb SIZE wide, which draws nothing in the
    // outer `orb.reach` of its canvas.
    function drawnRadius(size) { return size / 2 - Math.round((1 - look.orb.reach) * size / 2); }
    // The orb's fixed centre in this layer: the normal orb's drawn radius
    // and the look's `layout.bottom` from the edge its place holds, moved
    // the look's `orb.rise` toward that edge while it opens or closes. It
    // reads nothing else: no Minimize, card, capsule, request or console.
    readonly property real orbRadius: drawnRadius(look.orb.size)
    readonly property real restCentre: atTop ? look.layout.bottom + orbRadius : height - look.layout.bottom - orbRadius
    readonly property real centreY: restCentre + (atTop ? -1 : 1) * (1 - rest) * look.orb.rise
    // The console shows on this output: it shows the conversation then, so
    // the card keeps only a held request and a shared screen's line.
    readonly property var consoleBox: service === null ? null : service.consoleBox
    readonly property bool consoleOpen: consoleBox !== null && screen !== null && consoleBox.output === screen.name
    // The console covers the orb's place: the normal orb's drawn square at
    // rest meets the console's box. Both are in this layer's coordinates
    // (Service.consoleBox). It judges the fixed square alone, never the card
    // or the orb's current size, which both follow this answer.
    readonly property bool covered: consoleOpen
        && consoleBox.x < width / 2 + orbRadius && consoleBox.x + consoleBox.width > width / 2 - orbRadius
        && consoleBox.y < restCentre + orbRadius && consoleBox.y + consoleBox.height > restCentre - orbRadius
    // Skydive works the screen under the overlay (Service.screenTask): the
    // overlay draws the small orb and its task's line with the Stop key, and
    // takes no pointer, so no click meant for the page lands on Jarvis; a
    // held request's card alone takes it then. Stop is the key, the bar's J
    // and the voice.
    readonly property var screenTask: service === null || !service.screenTask ? null : service.screenTask
    readonly property bool skydiving: screenTask !== null
    // How far the small orb over the console, with the plates' gap, reaches
    // into the console's box from the edge it covers, or the held request's
    // card while it stands over the console: the strip the console keeps
    // free (Service's `orbStrip`), so neither touches its message box nor
    // covers a row the question needs.
    readonly property real stripReach: hold !== null && cardShown ? overlay.cardGap + textCard.height + look.plate.gap
        : drawnRadius(look.orb.smallSize) + look.plate.gap
    readonly property real consoleStrip: !wanted || !covered ? 0 : Math.max(0, Math.ceil(atTop
        ? restCentre + stripReach - consoleBox.y
        : consoleBox.y + consoleBox.height - (restCentre - stripReach)))
    // The orb's diameter: Minimize's, the console covering its place, or
    // Skydive at work draw the small orb around the same centre.
    readonly property real orbSize: covered || skydiving || state !== null && state.orbSize.kind === "small" ? look.orb.smallSize : look.orb.size
    // The service wants the overlay on this screen. The menu holds it: qs.Ui's
    // Menu closes when the item it opened from hides.
    readonly property bool wanted: service !== null && screen !== null
        && service.bubbleWanted && service.callPlaced && (menuOpened || screen.name === service.focusedOutput)
    // The open and the close: 1 at rest, 0 the look's `orb.rise` toward the
    // place's edge. It follows `restTarget` over the look's `orb.move` and
    // `moveEasing`, from where it stood when the target changed, by the
    // frames drawn since that change. While it falls after a close the
    // overlay still draws whole as it moves, but presents nothing and takes
    // no pointer; it hides at 0. The open and the close draw the orb whole on
    // every frame: a fading orb lets the window show through its disc, which
    // then reads as two halves over a half-light window.
    property real rest: 0
    readonly property real restTarget: wanted ? 1 : 0
    property real restFrom: 0
    // The move's ms so far, one frame's time per drawn frame.
    property real restRun: 0
    onRestTargetChanged: {
        restFrom = rest;
        restRun = 0;
        moveRest();
    }
    // A move of no duration, at motion scale zero, lands in the change's
    // own turn. Easing.valueForProgress clamps its progress to 0..1 (Qt
    // 6.12.1 qqmlvaluetype.cpp, QEasingCurve::valueForProgress).
    function moveRest() {
        rest = restRun >= look.orb.move ? restTarget
            : restFrom + (restTarget - restFrom) * Easing.valueForProgress(look.orb.moveEasing, restRun / look.orb.move);
    }
    // The most one frame moves the move, in ms: one vsync interval. After a
    // slow frame Qt's animation driver advances one vsync and lets the
    // animation fall behind wall time, because catching up draws a second
    // jump (Qt 6.12.1 qsgcontext.cpp, QSGDefaultAnimationDriver::advance),
    // so a new window's slow first frame or a GUI stall moves `rest` one
    // step, not the time it lost. FrameAnimation's frameTime is wall time
    // since its last tick (qquickframeanimation.cpp, maybeTick). The
    // interval is a 60 Hz frame, the driver's own fallback: QML reads no
    // screen refresh rate (https://doc.qt.io/qt-6/qml-qtquick-screen.html),
    // so on a faster screen a slow frame steps one 60 Hz frame.
    readonly property real restStep: 1000 / 60
    // Moves `rest`, and runs from the call being wanted on this screen,
    // before its console read places it, so the open's first step needs no
    // animation started at `wanted`. A started animation joins the driver
    // only through a queued call (Qt 6.12.1 QQmlAnimationTimer::
    // registerAnimation queues startAnimations), and the open's new window
    // can take its expose first, which holds the GUI thread through its
    // first frame and then advances the driver once
    // (QSGThreadedRenderLoop::handleExposure, polishAndSync after the
    // sync). An animation started at `wanted` then misses that advance and
    // moves only on the driver's next tick, after the second frame: in the
    // jarvis-bubble orb-motion recordings at 8e52aa83e, every Gallery-hidden
    // open whose first state message landed after the first frame drew 0
    // on its first two frames. This one is already running, so that advance
    // moves `rest`. It also keeps the driver running while the call waits
    // for placement: a stopped driver starts only through a second queued
    // call (QUnifiedTimer::startAnimationTimer queues startTimers), and
    // Home's render-loop log of the opens (2026-11-30) reads
    // "- done with handleExposure()" then "- animationStarted()" in 9 of 10.
    // `running` holds through the console read's answer: there `rest` is
    // still 0, whichever of `callPlaced` and `restTarget` updates first.
    // At motion scale zero the move lands without it, so the wait does not
    // run it: motion scale zero stops every clock.
    FrameAnimation {
        running: root.rest !== root.restTarget || root.look.orb.move > 0 && root.service !== null && root.screen !== null
            && root.service.bubbleWanted && (root.menuOpened || root.screen.name === root.service.focusedOutput)
            && (!root.service.callPlaced || root.rest === 0)
        onTriggered: {
            if (root.rest === root.restTarget) return;
            root.restRun += Math.min(frameTime * 1000, root.restStep);
            root.moveRest();
        }
    }
    // Whether the layer maps the overlay (LayerHost reads `shown`): while
    // it is wanted and while it closes. Read rest directly so a wanted
    // change cannot clear placement before the closing binding updates.
    readonly property bool shown: wanted || rest > 0
    readonly property bool closing: shown && !wanted
    onShownChanged: {
        if (shown) return;
        lastPlacement = null;
        polishedPlacement = null;
        synchronizedPlacement = null;
        statusTimer.stop();
        cardHeld = View.overlayCard({ state: null });
        cardReach = 0;
    }
    // The orb's box alone: the card's fit is approvalWhole's, so a tall card
    // never withdraws the orb's presentation or its capture indicator.
    readonly property bool overlayFits: overlay.width > 0 && overlay.height > 0 && overlay.x >= 0 && overlay.y >= 0
        && overlay.width <= width && overlay.y + overlay.height <= height
    readonly property bool presented: wanted && visible && host !== null && host.presented === true && overlayFits
    // The host lends the material layer. Consent follows its own window's
    // feedback, while the orb keeps the capture indicator and closing position.
    readonly property var plateHost: plateRoot.QsWindow.window
    readonly property var plateWindow: plateRoot.Window.window
    readonly property bool platesPresented: wanted && visible && overlayFits
        && plateHost !== null && plateHost.presented === true
    onPlateWindowChanged: {
        approvalFrames = [];
        synchronizedHold = null;
        submittedFrames = [];
        displayedHold = null;
    }
    // A capture shows only on an orb a pointer can use: one at least as
    // wide as one of its own icon buttons.
    readonly property bool orbFits: orb.width >= more.width
    // LayerHost samples draw eligibility at polish, before presentation
    // has been acknowledged for the frame.
    readonly property bool captureIndicatorDrawn: wanted && visible && overlayFits && !hidden && orb.visible && orbFits
    readonly property bool capturePresented: presented && !hidden && orb.visible && orbFits
    readonly property var liveHold: state !== null && state.approval.kind === "held" ? state.approval : null
    // A new card waits for its own placement read. A card replacing another
    // card never borrows its predecessor's presentation.
    readonly property var waitingPlacement: wanted && !placed && liveHold !== null
        && lastPlacement !== null && !lastPlacement.held && lastPlacement.gen === state.gen ? lastPlacement : null
    readonly property var hold: waitingPlacement === null ? liveHold : null
    // The current hold's placement is known: the service's last finished
    // read answers this hold. Until then the request neither draws nor
    // acknowledges a frame, so its first drawn frame is the placed one.
    readonly property bool placed: service !== null && service.consoleKey === service.placementKey
    property var displayedHold: null
    property var approvalFrames: []
    // What the last drawn scene drew that cleanup changes at once, kept for
    // its exit: the place, the orb's diameter and whether a request held.
    readonly property var currentPlacement: !wanted || !visible || !placed ? null : ({
        held: hold !== null, gen: state === null ? -1 : state.gen, top: atTop, orbSize: orb.width })
    property var polishedPlacement: null
    property var synchronizedPlacement: null
    property var synchronizedHold: null
    property var lastPlacement: null
    readonly property var retainedPlacement: closing ? lastPlacement : null
    // The frames the engine numbered that drew a hold, oldest first, as
    // { serial, hold }, until the compositor answers them.
    property var submittedFrames: []
    // The plate host requests feedback while a held approval waits.
    readonly property bool platePresentationWanted: hold !== null
    readonly property bool presentationAvailable: plateHost !== null && plateHost.presentationAvailable === true
    // Without the compositor's answer no frame can acknowledge the request,
    // so Confirm stays refused (Session's `early`) until the request ends.
    readonly property bool approvalUnavailable: hold !== null && !presentationAvailable
    readonly property string unavailableReason: "Jarvis cannot make sure that the screen shows this request, so you cannot accept it."
    // The held request's column laid out whole inside the layer: it draws
    // every line it acknowledges, a payload past the room the layer leaves
    // in its scrolled region, which the pointer reaches. The card draws
    // whole and at once while a request holds, so no faded frame
    // acknowledges it.
    readonly property bool approvalWhole: hold !== null && approvalText.text === hold.text
        && approvalText.height >= approvalText.implicitHeight
        && textCard.opacity === 1
        && overlay.x + approvalText.x >= 0 && overlay.x + approvalText.x + approvalText.width <= width
        && overlay.y + approvalText.y >= 0 && overlay.y + approvalText.y + approvalText.height <= height
        // A cropped plate window can still have its previous size at
        // polish. A clipped frame cannot acknowledge the held request.
        && (plateHost === null || plateHost.viewportReady !== false)
    readonly property bool approvalPresented: platesPresented && displayedHold !== null && hold !== null
        && displayedHold.id === hold.id && displayedHold.digest === hold.digest && displayedHold.gen === hold.gen && displayedHold.op === hold.op
        && approvalWhole
    onHoldChanged: {
        if (hold === null || displayedHold === null || hold.id !== displayedHold.id
                || hold.gen !== displayedHold.gen || hold.op !== displayedHold.op || hold.digest !== displayedHold.digest) displayedHold = null;
        timeHold();
        // A screen task's request names the task on its first line
        // (VGS-2948): the action its Yes starts keeps that name, so no
        // generic line shows before Skydive publishes its own.
        if (hold !== null) heldTask = typeof hold.details === "string" && hold.details !== ""
            ? { tool: hold.tool, name: hold.text.split("\n")[0] } : null;
    }
    // { tool, name } of the last screen task's request, or null; it names
    // the action of that tool its Yes starts.
    property var heldTask: null
    readonly property string heldTaskName: heldTask !== null && acting && state.action.tool === heldTask.tool ? heldTask.name : ""
    // A request is shown only when the compositor presents a frame that
    // drew it. Qt's frameSwapped means only that a frame was queued for
    // presenting (https://doc.qt.io/qt-6/qquickwindow.html#frameSwapped),
    // and the compositor can still discard that commit: a later commit
    // supersedes it, or the layer is covered, hidden or destroyed
    // (wp_presentation_feedback, presentation-time.xml). The engine's
    // PresentationFeedback numbers each frame on the render thread after its
    // scene is recorded and before its swap, and the host forwards
    // feedbackSubmitted, then the compositor's feedbackPresented or
    // feedbackDiscarded for that serial. A frame pending at a hide or a
    // surface loss gets neither.
    //
    // Qt 6.12 emits afterAnimating on the GUI thread once polish ends, before
    // it asks for a sync; afterSynchronizing and the engine's submitted
    // signal queue from the render thread in order. Each sync takes the
    // oldest polish snapshot, including frames without a hold, so a queued
    // old frame never consumes a newer request's GUI state and no
    // acknowledgment comes early.
    // Qt does not sync every afterAnimating. The threaded loop skips
    // syncSceneGraph for a zero-size window (QSGRenderThread::sync), an empty
    // surface, a failed swapchain init or a failed beginFrame
    // (QSGRenderThread::syncAndRender, qsgthreadedrenderloop.cpp), and the
    // basic loop returns before its sync on the same failures
    // (QSGGuiThreadRenderLoop::renderWindow, qsgrenderloop.cpp). Each skip
    // leaves one more snapshot in this queue until the window changes. Each
    // sync takes the snapshot from as many frames back as there have been
    // skips. An animating window's later frames reach the current hold's
    // snapshot. On a static plate, approvalSubmitted asks for frames until
    // one draws the current hold.
    // A discarded frame asks for none: a covered layer would then draw
    // frame after frame until the request ends. The next frame, such as
    // the pointer's hover over an answer, can still acknowledge it.
    // https://doc.qt.io/qt-6/qquickwindow.html#afterSynchronizing
    function approvalPolished() {
        approvalFrames.push(wanted && visible && placed && approvalWhole ? hold : null);
    }
    function approvalSynchronized() {
        synchronizedHold = approvalFrames.length === 0 ? null : approvalFrames.shift();
    }
    function rememberDrawnPlacement() {
        if (shown && synchronizedPlacement !== null) lastPlacement = synchronizedPlacement;
    }
    function approvalSubmitted(serial) {
        const drawn = synchronizedHold;
        if (displayedHold !== null) return;
        // QQuickWindow::update forces one more polish, sync and swap
        // (QSGThreadedRenderLoop::update sets forceRenderPass). It is asked
        // only while a later frame's snapshot of the current hold waits
        // unused, so each such frame consumes one older snapshot, and the
        // requests end once a frame draws the hold, it is acknowledged or the
        // hold changes.
        const current = hold;
        const isCurrent = frame => frame !== null && current !== null && frame.id === current.id
            && frame.gen === current.gen && frame.op === current.op && frame.digest === current.digest;
        if (!isCurrent(drawn) && approvalFrames.some(isCurrent) && plateWindow !== null) plateWindow.update();
        if (drawn !== null) submittedFrames.push({ serial: serial, hold: drawn });
    }
    // A later commit supersedes an earlier one the compositor has not
    // shown, and that earlier one is discarded (presentation-time.xml), so
    // a frame older than a presented one is never presented.
    function approvalShown(serial) {
        const frame = submittedFrames.find(record => record.serial === serial);
        submittedFrames = submittedFrames.filter(record => record.serial > serial);
        if (frame === undefined || displayedHold !== null) return;
        const drawn = frame.hold;
        if (!platesPresented || !approvalWhole || hold === null || hold.id !== drawn.id || hold.gen !== drawn.gen
                || hold.op !== drawn.op || hold.digest !== drawn.digest) return;
        displayedHold = drawn;
        if (service !== null) service.shownApproval(root, drawn);
    }
    function approvalDiscarded(serial) {
        submittedFrames = submittedFrames.filter(record => record.serial !== serial);
    }
    Connections {
        target: root.plateWindow
        function onAfterAnimating() { root.approvalPolished(); }
        function onAfterSynchronizing() { root.approvalSynchronized(); }
    }
    Connections {
        target: root.Window.window
        function onAfterAnimating() { root.polishedPlacement = root.currentPlacement; }
        // A skipped sync drew no new position. The next sync takes the most recent layout.
        function onAfterSynchronizing() { root.synchronizedPlacement = root.polishedPlacement; }
        function onFrameSwapped() { root.rememberDrawnPlacement(); }
    }
    Connections {
        target: root.plateHost
        function onFeedbackSubmitted(serial) { root.approvalSubmitted(serial); }
        function onFeedbackPresented(serial) { root.approvalShown(serial); }
        function onFeedbackDiscarded(serial) { root.approvalDiscarded(serial); }
    }
    // The share of the held request's time still left, 1 to 0, which the
    // card's thin bar draws. The daemon's deadline is on its own monotonic
    // clock (jarvisd.js, performance.now), which this process cannot read,
    // so the bar runs Session's APPROVAL_TIMEOUT_MS from the request's
    // first arrival here; the state message's transit is all it lags by.
    // One animation per request, a wall-clock time the motion scale leaves;
    // at motion scale zero the bar stands still at the share left when the
    // request arrived.
    property real holdShare: 1
    property var holdTimed: null
    function timeHold() {
        if (hold === null) {
            holdTime.stop();
            holdTimed = null;
            holdShare = 1;
            return;
        }
        if (hold.id === holdTimed) return;
        holdTimed = hold.id;
        holdShare = 1;
        if (look.motion.scale > 0) holdTime.restart();
    }
    NumberAnimation {
        id: holdTime
        target: root
        property: "holdShare"
        from: 1
        to: 0
        duration: Session.APPROVAL_TIMEOUT_MS
    }

    readonly property var microphoneMute: service === null ? null : View.microphoneMuted(service.microphoneMute)
    readonly property bool micMuted: microphoneMute === true
    readonly property bool voiceMuted: state !== null && state.voiceMute.kind === "on"
    // A fault reads as the bar says it: what went wrong, then what to do.
    // A restart after a failed turn reads the same way while the orb shows.
    readonly property var fault: phase === "error" ? View.faultText(state.fault, state.engine.kind,
        service.shell === null ? null : Providers.cloudVoice(service.shell.settings.voiceProvider))
        : state === null || hidden ? null : View.restartLine(state.restart, state.conversation.kind !== "ended")
    readonly property var levels: service === null || service.shell === null ? {}
        : service.shell.status.values.level || {}
    readonly property var caption: service === null || service.shell === null ? null
        : service.shell.status.values.transcript || null
    // What keeps the microphone from hearing, "" for nothing.
    readonly property string inputText: hidden || state === null || micMuted ? ""
        : View.inputLine(state.sound, state.engine.kind === "dictation")

    // Jarvis's words for this conversation while its voice is muted and no
    // request holds. The caption is the conversation's latest line, the
    // user's or Jarvis's. The status keeps an ended conversation's caption
    // until the next one.
    readonly property string answerText: state === null || hidden || !voiceMuted || hold !== null ? ""
        : caption !== null && caption.role === "assistant" && caption.gen === state.gen ? caption.text : ""
    // The words stay the look's `lines.linger` after the answer ends.
    readonly property bool answerOver: answerText !== "" && state !== null && View.turnSettled(state) && words.settled
    onAnswerOverChanged: if (answerOver) answerHold.restart(); else answerHold.stop()
    property string answerGone: ""
    readonly property string answerShown: answerText !== answerGone ? answerText : ""
    Timer {
        id: answerHold
        interval: root.look.lines.linger
        onTriggered: root.answerGone = root.answerText
    }
    // The user's words of this turn, until the answer starts. `heardClosed`
    // holds once the turn moved past them: a task, an answer, a held
    // request, or a turn that went back to listening; new words open it.
    readonly property string heardKey: state !== null && caption !== null && caption.role === "user" && caption.gen === state.gen
        ? caption.gen + ":" + caption.text : ""
    property bool heardClosed: false
    onHeardKeyChanged: if (heardKey !== "") {
        heardClosed = false;
        doneShown = false;
    }
    readonly property string heardText: heardKey === "" || heardClosed || hidden || hold !== null
        || phase !== "listening" && phase !== "thinking" ? "" : caption.text
    property string lastPhase: "down"
    onPhaseChanged: {
        if (phase === "acting" || phase === "speaking" || phase === "confirming"
                || phase === "listening" && lastPhase === "thinking") heardClosed = true;
        // An answer the voice speaks closes the task: no Done follows it.
        if (phase === "speaking" && !voiceMuted) doneTask = null;
        lastPhase = phase;
    }

    // Done: a task that completed, then a turn that settled with no answer
    // spoken; a muted answer, whose words the card shows, still ends in
    // Done. A Stop counts as no completion (Session's `stops`). `doneTask`
    // is null, or the stops when the task started, then `ended` once it
    // completed.
    property var doneTask: null
    property bool doneShown: false
    readonly property bool acting: state !== null && state.action.kind === "running"
    onActingChanged: {
        if (acting) {
            doneTask = { stops: state.stops, ended: false };
            doneShown = false;
            doneHold.stop();
        } else if (doneTask !== null) {
            doneTask = state !== null && state.stops === doneTask.stops ? { stops: doneTask.stops, ended: true } : null;
        }
    }
    readonly property bool turnOver: state !== null && !acting && View.turnSettled(state) && phase !== "confirming"
    onTurnOverChanged: {
        if (!turnOver || doneTask === null || !doneTask.ended) return;
        doneShown = true;
        doneHold.restart();
        doneTask = null;
    }
    Timer {
        id: doneHold
        interval: root.look.lines.done
        onTriggered: root.doneShown = false
    }

    // The card's content now, WidgetView's one tagged choice.
    readonly property var cardLive: View.overlayCard({ state: state, held: hold !== null, fault: fault, micMuted: micMuted,
        inputLine: inputText, screenTask: screenTask, taskName: heldTaskName, heard: heardText, answer: answerShown, done: doneShown,
        consoleOpen: consoleOpen })
    // A card's shape: what it is, its status, its mark and its body's kind.
    // The body's words follow at once within one shape.
    function shapeOf(card) { return [card.kind, card.status, card.mark, card.body.kind].join("\n"); }
    // A shape that lasts less than the look's `lines.settle` never shows: a
    // turn passes through brief phases, such as idle between listening and
    // thinking, and each would close and open the card or swap its words. A
    // held request and a fault come and go at once.
    property var cardHeld: View.overlayCard({ state: null })
    readonly property var card: shapeOf(cardLive) === shapeOf(cardHeld) ? cardLive : cardHeld
    // Done comes at once too: it lasts the look's `lines.done` alone.
    readonly property bool cardUrgent: cardLive.kind === "hold" || cardLive.kind === "fault"
        || cardHeld.kind === "hold" || cardHeld.kind === "fault" || doneShown
    readonly property string cardShape: shapeOf(cardLive)
    onCardShapeChanged: {
        if (cardShape === shapeOf(cardHeld)) {
            statusTimer.stop();
        } else if (cardUrgent) {
            statusTimer.stop();
            cardHeld = cardLive;
        } else {
            statusTimer.restart();
        }
    }
    Timer {
        id: statusTimer
        interval: root.look.lines.settle
        onTriggered: root.cardHeld = root.cardLive
    }
    // The plate shows and goes at once with the card's content.
    readonly property bool cardShown: card.kind !== "none"
    onCardShownChanged: if (!cardShown) cardReach = 0
    // The card's lines fade in over the look's `lines.fade` each time the
    // card opens or its status changes.
    property real lineFade: 0
    readonly property string lineKey: cardShown ? card.status + "\n" + card.mark : ""
    onLineKeyChanged: {
        lineFadeIn.stop();
        lineFade = 0;
        if (lineKey !== "") lineFadeIn.start();
    }
    // The status line the card draws now, its words then its mark, "" while
    // none draws: the plate shows and the line stands on it.
    // scripts/shots/scenes/jarvis-states.sh reads it.
    readonly property string statusKey: cardShown && textCard.visible && statusRow.visible ? card.status + "\n" + card.mark : ""
    NumberAnimation { id: lineFadeIn; target: root; property: "lineFade"; from: 0; to: 1; duration: root.look.lines.fade }
    // The tallest the card has been since it opened: the plate window keeps
    // that room, so a new line never moves the window's origin.
    property real cardReach: 0
    readonly property real cardHeight: cardShown ? textCard.height : 0
    onCardHeightChanged: if (cardHeight > cardReach) cardReach = cardHeight

    readonly property var shortcutKeys: service === null ? null : service.effectiveKeys
    // Each Jarvis key as people read it, null for one with no key.
    readonly property var spelledKeys: View.spelledKeys(shortcutKeys, ShortcutLabels.shortcutText)
    readonly property string orbPhase: micMuted ? "muting" : phase
    readonly property bool active: Session.canClose(state)
    // The capsule stands beside an orb a pointer can use, never over the
    // console, whose own Stop serves there.
    readonly property bool capsuleAllowed: active && !hidden && !covered
    // Stop shows while work can be stopped, and while Skydive works.
    // A held request's Cancel answers what Stop would, so Stop steps aside.
    readonly property bool stopShown: capsuleAllowed && !skydiving && hold === null && Session.canStop(state)
    // The pointer rests on the orb, the bridge, the icon capsule or an icon;
    // More stays `icon.hold` after it leaves them all. Qt delivers a
    // hover only to the topmost item with a HoverHandler under the
    // pointer: a handler on an item stacked over a sibling takes the
    // hover from the sibling's, whatever its `blocking`, while one on a
    // child leaves its parent's hovered (qmltestrunner run, Qt 6.12.0).
    readonly property bool pointerOver: orbHover.hovered || bridgeHover.hovered || pillHover.hovered
        || stop.hovered || more.hovered
    onPointerOverChanged: if (pointerOver) iconHold.stop(); else iconHold.restart()
    // Whether More stood when the menu opened. The menu's own window takes
    // the pointer from all of them, so the open menu keeps the More it
    // opened beside; one opened on the card alone brings none.
    property bool menuHoldsIcons: false
    readonly property bool iconsWanted: capsuleAllowed && !skydiving && (pointerOver || iconHold.running || menuOpened && menuHoldsIcons)
    property real iconOpacity: iconsWanted ? 1 : 0
    Behavior on iconOpacity { NumberAnimation { duration: root.look.icon.fade; easing.type: root.look.icon.easing } }
    readonly property bool iconsShown: capsuleAllowed && iconOpacity > 0
    readonly property bool pillShown: stopShown || iconsShown
    // More's menu: the bar menu's entries (WidgetView.menuEntries).
    readonly property var menuEntries: View.menuEntries(microphoneMute, voiceMuted, state)
    readonly property bool menuOpened: menuUi.item !== null && menuUi.item.opened
    // The open menu's entries, which scripts/smoke/rows/jarvis-bubble.sh
    // reads, [] while it is closed.
    readonly property var menuTexts: menuUi.item === null ? [] : menuUi.item.texts
    readonly property var textItems: [statusLine, skydiveMark, heardLine, words, silenceLine, faultAction, sendFault, question, questionMore, fullPath, payloadArea]
    // The input items in this layer, and those on the plates, which the
    // host lends the plate layer (LayerHost.qml); while the plates still
    // draw in this layer, its input holds theirs too.
    readonly property var inputItems: (!wanted || !visible || skydiving ? [] : (active && !hidden ? [orbHit] : [])
        .concat(active && iconsShown ? [bridge] : []))
        .concat(plateRoot.parent === root ? plateInputItems : [])
    readonly property var plateInputItems: !wanted || !visible || skydiving && hold === null ? []
        : (active && pillShown ? [iconPill] : [])
        .concat(active && !skydiving ? textItems.filter(item => root.drawn(item)) : [])
        .concat(hold === null || !approvalText.visible ? [] : [cancel, confirm].concat(alwaysRow.visible ? [alwaysRow] : [],
            detailsToggle.visible ? [detailsToggle] : []))
        // A fault behind the muted microphone's look keeps its link.
        .concat(!active && faultAction.visible && faultAction.linked ? [faultAction] : [])
    // The host uses these bounds to map the plates in their own layer.
    // Derive them from the same local conditions as the plates, since
    // Item.visible reads effective visibility (QQuickItem::isVisible) and
    // Quickshell hides the parent content item along with its window.
    readonly property Item plateLayer: plateRoot
    readonly property bool plateMenuRequested: menuUi.active && menuUi.parent === plateBox
    readonly property bool platesShown: cardShown || pillShown || plateMenuRequested
    // Count each row and the gap that follows it. A whole column drops the
    // last gap, and the payload budget uses it for the inserted payload.
    // Qt 6.12.1 can defer its polish when child visibility changes
    // below a hidden ancestor (qquickpositioners.cpp). A window needs
    // these sizes before it can show, when the row dimensions already exist.
    function columnExtent(rows, gap) {
        let extent = 0;
        for (const row of rows) {
            if (row === null || row.width <= 0 || row.height <= 0) continue;
            extent += row.height;
            extent += gap;
        }
        return extent;
    }
    property point plateMenuPoint: Qt.point(0, 0)
    // The plate window's box: the card's place at the tallest it has been
    // since it opened, and the capsule's place with both its buttons while
    // a capsule may show, so neither a new line nor More's hover moves the
    // window's origin. The host shifts the plates inside the window at once,
    // but the window takes its new size only on the compositor's later
    // configure (Quickshell 0.3.1 wlr_layershell/surface.cpp,
    // LayerSurface::commit and zwlr_layer_surface_v1_configure), and the
    // plates would jump between.
    readonly property rect plateBounds: {
        const boxes = [];
        // The card's whole width, so its width's move at a change of state
        // never resizes the window.
        if (cardShown) {
            const reach = Math.max(textCard.height, cardReach);
            const wide = overlay.promptWidth + 2 * overlay.card.paddingX;
            boxes.push(Qt.rect(Math.round(overlay.centre - wide / 2), atTop ? textCard.y : textCard.y + textCard.height - reach, wide, reach));
        }
        if (pillShown || capsuleAllowed && cardShown)
            boxes.push(Qt.rect(iconPill.x, overlay.orbCentre - iconPill.fullHeight / 2, iconPill.width, iconPill.fullHeight));
        let x = Infinity, y = Infinity, right = -Infinity, bottom = -Infinity;
        const outset = textCard.paintOutset;
        for (const box of boxes) {
            x = Math.min(x, box.x - outset);
            y = Math.min(y, box.y - outset);
            right = Math.max(right, box.x + box.width + outset);
            bottom = Math.max(bottom, box.y + box.height + outset);
        }
        // A popup can outlive the capsule's hover and keeps its anchor
        // point inside this window until the popup closes.
        if (plateMenuRequested) {
            x = Math.min(x, plateMenuPoint.x);
            y = Math.min(y, plateMenuPoint.y);
            right = Math.max(right, plateMenuPoint.x + 1);
            bottom = Math.max(bottom, plateMenuPoint.y + 1);
        }
        x = Math.max(0, Math.floor(overlay.x + x));
        y = Math.max(0, Math.floor(overlay.y + y));
        right = Math.min(width, Math.ceil(overlay.x + right));
        bottom = Math.min(height, Math.ceil(overlay.y + bottom));
        return right > x && bottom > y ? Qt.rect(x, y, right - x, bottom - y) : Qt.rect(0, 0, 0, 0);
    }
    // Whether ITEM and every item over it up to the overlay or the plates'
    // box show.
    function drawn(item) {
        for (let at = item; at !== null && at !== overlay && at !== plateBox; at = at.parent)
            if (!at.visible) return false;
        return true;
    }
    // A menu entry: its intent to the service, or its page, as the bar
    // menu opens Key hints.
    function runEntry(entry) {
        if (service === null || entry.disabledReason) return;
        if (entry.page !== undefined) {
            if (service.shell !== null) service.shell.surfaces.openPage(entry.page, entry.tab);
            return;
        }
        service.intent(entry.intent);
    }

    // A Menu must open against the window that received the tap. The
    // overlay and its lent plates can live in different native windows.
    function openMenu(item, point) {
        if (menuOpened) return;
        if (item === plateBox) plateMenuPoint = point;
        menuHoldsIcons = iconsWanted;
        menuUi.parent = item;
        menuUi.active = true;
        menuUi.item.openAt(point.x, point.y);
    }
    onWantedChanged: if (!wanted && menuUi.item !== null) menuUi.item.close()

    // One button of the capsule: the look's glyph and ring colours, and
    // its Jarvis menu entry, whose intent it sends and whose label it
    // reads, with the key people read, or the label alone with none. An
    // inline component does not share this file's scope
    // (https://doc.qt.io/qt-6/qtqml-documents-definetypes.html#inline-components),
    // so each takes the look and the keys. Its instances read
    // as type RowButton, not IconButton (qml-unit run, Qt 6.12.0), which
    // scripts/smoke/rows/jarvis-bubble.sh names.
    component RowButton: IconButton {
        required property var look
        required property var keys
        required property var entry
        size: "sm"
        label: entry.label
        tooltip: keys === null || !keys[entry.intent] ? label : label + " (" + keys[entry.intent] + ")"
        // The capsule stands top to bottom, so a tooltip opens beside it.
        tooltipSide: "right"
        restColor: look.icon.rest
        activeColor: look.icon.active
        onColor: look.icon.on
        ringColor: look.icon.ring
        disabledReason: entry.disabledReason || ""
    }

    // Each approval answer draws as a shared button with the look's form.
    // A destructive answer also has its own fill and danger icon.
    component Answer: Button {
        required property var look
        property bool quiet: false
        readonly property var form: quiet ? look.answer.quiet : variant === "danger" ? look.answer.danger : look.answer.tinted
        size: "sm"
        controlHeight: look.answer.height
        paddingX: look.answer.paddingX
        centerContent: true
        radius: look.answer.radius
        restFill: form.fill
        hoverFill: form.hoverFill
        pressedFill: form.pressedFill
        borderColor: look.answer.clear
        textColor: form.ink
        ringColor: look.icon.ring
    }

    visible: shown && (closing ? lastPlacement !== null : hold === null || placed)
    Component.onCompleted: if (service !== null) service.attachBubble(root)
    Component.onDestruction: if (service !== null) service.detachBubble(root)

    // The orb's box: the normal orb's drawn square around the fixed centre,
    // as wide as the look's layout. Everything else stands from it.
    Item {
        id: overlay
        // The box scripts/smoke/rows/jarvis-bubble.sh places.
        objectName: "overlay"
        readonly property real centre: width / 2
        readonly property real orbMiddle: centre
        readonly property real orbCentre: root.orbRadius
        // The plates' layout and glass-off standard surface; the glass
        // itself is the shared material's.
        readonly property var card: root.look.plate.card
        // The orb draws nothing in the outer `orbInset` of its canvas, a
        // whole number of pixels, so the plates stand that far inside it.
        readonly property real orbInset: Math.round((1 - root.look.orb.reach) * orb.width / 2)
        // The card's edge nearest the orb stands a gap past the normal
        // orb's drawn radius or half the capsule with both its buttons,
        // whichever is more, so More's hover never reaches the card.
        // While Skydive works the orb stays small and shows no capsule, so
        // its line stands a gap past the small orb, put for the whole task.
        readonly property real cardGap: (root.skydiving ? root.drawnRadius(root.look.orb.smallSize)
            : Math.max(root.orbRadius, iconPill.fullHeight / 2)) + root.look.plate.gap
        readonly property real cardEdge: root.atTop ? orbCentre + cardGap : orbCentre - cardGap
        // The card's text column: the look's prompt width, held inside the
        // layer, so a narrow screen reflows it.
        readonly property real promptWidth: Math.min(root.look.layout.prompt, Math.max(0, width - 2 * card.paddingX))
        width: Math.min(root.look.layout.width, Math.max(0, root.width - 2 * root.look.layout.margin))
        height: 2 * root.orbRadius
        x: (root.width - width) / 2
        // The open's and the close's one move: a change of its y, which the
        // layer's input mask follows (OverlaySurface's regions watch each
        // item's x, y, width and height up its parents; a transform moves
        // none of them and would leave the mask where the move began).
        y: root.centreY - root.orbRadius

        // An open conversation at rest uses the look's idle pacing.
        ParticleOrb {
            id: orb
            look: root.look
            // On whole pixels around the fixed centre, so each point draws on
            // the pixel grid.
            width: root.retainedPlacement !== null ? root.retainedPlacement.orbSize : root.orbSize
            height: width
            x: Math.round(overlay.orbMiddle - width / 2)
            y: Math.round(overlay.orbCentre - height / 2)
            // A change of diameter, as Skydive's end, moves in one motion.
            Behavior on width {
                enabled: root.retainedPlacement === null
                NumberAnimation { duration: root.look.orb.move; easing.type: root.look.orb.moveEasing }
            }
            phase: root.orbPhase
            style: root.orbStyle
            capture: root.levels.capture || 0
            playback: root.levels.playback || 0
            visible: !root.hidden
            active: root.shown && visible
        }

        // The orb's input square while the overlay is active: the look's hit
        // square, never wider than the orb's drawn disc, so a small orb over
        // the console takes only its own square. A press on it opens More's
        // menu at the press, the way touch and a pen reach it.
        Item {
            id: orbHit
            objectName: "orbHit"
            visible: root.active && !root.hidden
            width: Math.min(root.look.layout.hit, orb.width - 2 * overlay.orbInset)
            height: width
            x: overlay.orbMiddle - width / 2
            y: overlay.orbCentre - height / 2
            HoverHandler { id: orbHover }
            PointerCursor {}
            // keyboard-path: More's menu holds the bar menu's entries, which the bar widget's menu and the Jarvis shortcuts reach
            TapHandler {
                acceptedButtons: Qt.LeftButton
                onTapped: eventPoint => root.openMenu(overlay, orbHit.mapToItem(overlay, eventPoint.position))
            }
        }

        // The bridge runs from inside the hit square to the capsule's near
        // edge, where the capsule takes the pointer in the plate layer, so
        // the two layers' input regions never overlap.
        Item {
            id: bridge
            objectName: "iconBridge"
            visible: root.active && root.iconsShown
            x: overlay.orbMiddle + root.look.layout.bridge * orbHit.width / root.look.layout.hit
            y: iconPill.y
            width: Math.max(0, iconPill.x - x)
            height: iconPill.height
            HoverHandler { id: bridgeHover }
        }

        Timer { id: iconHold; interval: root.look.icon.hold }

        // TapHandler's default DragThreshold policy takes a passive grab
        // (Qt Quick TapHandler gesturePolicy reference), and the answers and
        // icons take the left button alone, so a right click anywhere the
        // layer takes the pointer reaches this handler.
        // pointer-cursor-exempt: a right click on the orb or its text, which show no control
        // keyboard-path: voice mute and Stop have shortcuts; the bar widget's menu holds the same system microphone action
        TapHandler {
            acceptedButtons: Qt.RightButton
            enabled: root.active
            onTapped: eventPoint => root.openMenu(overlay, eventPoint.position)
        }

        // The menu is built on the first open and released once closed, so
        // an overlay at rest holds none.
        Loader {
            id: menuUi

            function release() {
                if (item !== null && !item.opened) active = false;
            }

            active: false
            sourceComponent: Item {
                id: menuAnchor

                readonly property bool opened: orbMenu.opened
                readonly property var texts: orbMenu.opened ? orbMenu.items().map(entry => entry.text) : []

                // The menu opens at this item's bottom-left corner, the
                // click.
                function openAt(clickX, clickY) {
                    x = clickX;
                    y = clickY;
                    orbMenu.open("pointer");
                }
                function close() { orbMenu.close(); }

                width: root.look.layout.anchor
                height: root.look.layout.anchor
                onOpenedChanged: if (!opened) Qt.callLater(menuUi.release)

                Menu {
                    id: orbMenu

                    Repeater {
                        model: root.menuEntries
                        MenuItem {
                            required property var modelData
                            text: modelData.label
                            iconName: modelData.icon
                            disabledReason: modelData.disabledReason || ""
                            onTriggered: root.runEntry(modelData)
                        }
                    }
                }
            }
        }
    }

    // The plates and what stands on them, in a layer of their own that the
    // host maps under the material namespace (LayerHost.qml `plateLayer`),
    // so the compositor's layer glass reaches their faint Clear body and
    // never the orb, which stays in this layer. The box mirrors `overlay`,
    // so each plate keeps its place in either window. Until the host moves
    // it, it draws in this layer. A held request is acknowledged on the
    // frames of the window that draws it (approvalPolished).
    Item {
        id: plateRoot
        objectName: "plateRoot"
        width: root.width
        height: root.height
        // Reparenting to the plate layer bypasses the overlay's own screen
        // and placement gates. Keep both windows on the same visibility.
        visible: root.visible

        Item {
            id: plateBox
            x: overlay.x
            y: overlay.y
            width: overlay.width
            height: overlay.height

            // The one card, one fixed width: the status line nearest the orb
            // and the body beyond it, from the edge that clears the orb and
            // its capsule. Its accessible name reads the status line and the
            // whole body.
            GlassSurface {
                id: textCard
                objectName: "textCard"
                readonly property real padY: overlay.card.paddingY
                readonly property real statusHeight: statusRow.visible ? statusRow.height : 0
                readonly property real bodyHeight: {
                    switch (root.card.body.kind) {
                    case "question": return approvalText.measuredHeight;
                    case "action": return faultBox.measuredHeight;
                    case "input": return silenceLine.height;
                    default: return Math.max(heardLine.opacity > 0 && heardLine.text !== "" ? heardLine.height : 0, root.wordsExtent(words));
                    }
                }
                readonly property real between: statusHeight > 0 && bodyHeight > 0 ? root.look.layout.gap : 0
                readonly property real statusTop: root.atTop ? y + padY : y + height - padY - statusHeight
                readonly property real bodyTop: root.atTop ? y + padY + statusHeight + between : y + padY
                // The room the layer leaves the card on the orb's free side:
                // from its near edge to the layer's far margin.
                readonly property real room: root.atTop ? root.height - root.look.layout.margin - (overlay.y + overlay.cardEdge)
                    : overlay.y + overlay.cardEdge - root.look.layout.margin
                visible: root.cardShown
                x: Math.round(overlay.centre - width / 2)
                y: root.atTop ? overlay.cardEdge : overlay.cardEdge - height
                // The full width while a body shows, else the status line's
                // own; it moves only with the card's state, over the look's
                // `lines.fade`, and never with a word.
                width: (root.hold !== null || root.card.body.kind !== "none" ? overlay.promptWidth
                    : Math.min(overlay.promptWidth, statusRow.implicitWidth)) + 2 * overlay.card.paddingX
                Behavior on width {
                    enabled: root.cardShown && root.hold === null
                    NumberAnimation { duration: root.look.lines.fade }
                }
                height: 2 * padY + statusHeight + between + bodyHeight
                surface: "jarvis"
                paced: true
                standard: ({ background: overlay.card.base, border: overlay.card.border, radius: overlay.card.radius })
                Accessible.role: Accessible.StaticText
                Accessible.name: [root.card.status, root.card.mark === "" ? "" : skydiveMark.Accessible.name, stopHint.visible ? stopHint.text : "",
                    root.card.body.kind === "question" ? approvalText.text : root.card.body.text].filter(part => part !== "").join(". ")
            }

            // The held request's time left: a thin bar at the card's edge
            // nearest the orb, inside its padding, so the card does not grow.
            Item {
                id: timeLeft
                objectName: "timeLeft"
                visible: root.hold !== null && textCard.visible
                x: textCard.x + overlay.card.radius
                width: Math.max(0, textCard.width - 2 * overlay.card.radius)
                height: root.look.hold.bar
                y: root.atTop ? textCard.y + Math.round((textCard.padY - height) / 2)
                    : textCard.y + textCard.height - Math.round((textCard.padY + height) / 2)
                Rectangle {
                    width: parent.width
                    height: parent.height
                    radius: root.look.plate.full
                    color: root.look.hold.track
                }
                Rectangle {
                    width: parent.width * root.holdShare
                    height: parent.height
                    radius: root.look.plate.full
                    color: root.look.hold.fill
                }
            }

            // The status line, centred, in the card's one ink at the value
            // role's size, in sentence case: the label role draws capitals
            // (Tokens.js TEXT.label). A shared screen's line never wraps: its
            // task's name gives way, cut short at its end, before the
            // screen's receiver and the Stop key that follow it.
            Row {
                id: statusRow
                objectName: "statusRow"
                readonly property bool screen: root.card.kind === "screen"
                visible: root.cardShown && root.card.status !== ""
                opacity: root.lineFade
                x: Math.round(overlay.centre - width / 2)
                y: textCard.statusTop
                spacing: root.look.mark.lead
                Label {
                    id: statusLine
                    objectName: "statusLine"
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, overlay.promptWidth - (markRow.visible ? markRow.width + statusRow.spacing : 0))
                    role: "value"
                    color: root.look.ink.state
                    text: root.card.status
                    textFormat: Text.PlainText
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: statusRow.screen ? Text.NoWrap : Text.Wrap
                    elide: statusRow.screen ? Text.ElideRight : Text.ElideNone
                }
                Row {
                    id: markRow
                    objectName: "markRow"
                    anchors.verticalCenter: parent.verticalCenter
                    visible: skydiveMark.visible || stopHint.visible
                    spacing: root.look.mark.lead
                    Row {
                        id: skydiveMark
                        objectName: "skydiveMark"
                        visible: root.card.mark !== ""
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: root.look.mark.gap
                        Accessible.role: Accessible.StaticText
                        Accessible.name: "Your screen is shared with " + root.card.mark
                        Icon {
                            anchors.verticalCenter: parent.verticalCenter
                            name: "screen-share"
                            size: root.look.mark.icon
                            color: root.look.ink.state
                        }
                        Label {
                            anchors.verticalCenter: parent.verticalCenter
                            role: "value"
                            color: root.look.ink.state
                            text: root.card.mark
                            textFormat: Text.PlainText
                        }
                        HoverHandler {}
                        Tooltip { text: skydiveMark.Accessible.name }
                    }
                    // Skydive's Stop: the Stop key, since the overlay takes no
                    // pointer while Skydive works.
                    Label {
                        id: stopHint
                        objectName: "stopHint"
                        visible: statusRow.screen && root.spelledKeys.stop !== null
                        anchors.verticalCenter: parent.verticalCenter
                        role: "value"
                        color: root.look.ink.state
                        text: "Stop " + root.spelledKeys.stop
                        textFormat: Text.PlainText
                    }
                }
            }

            // The user's words until the answer starts; the answer's words
            // take their place in one cross-fade.
            Label {
                id: heardLine
                objectName: "heardLine"
                x: overlay.centre - width / 2
                y: root.atTop ? textCard.bodyTop : textCard.bodyTop + textCard.bodyHeight - height
                width: overlay.promptWidth
                role: "body"
                color: root.look.ink.words
                text: root.card.body.kind === "heard" ? root.card.body.text : heldText
                // The words that fade out, kept while they go.
                property string heldText: ""
                onTextChanged: if (root.card.body.kind === "heard") heldText = text
                textFormat: Text.PlainText
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                maximumLineCount: root.look.words.lines
                elide: Text.ElideLeft
                visible: root.cardShown && opacity > 0 && text !== ""
                opacity: root.card.body.kind === "heard" ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: root.look.lines.fade } }
            }

            // Jarvis's words while its voice is muted, the newest line
            // nearest the orb's side of the body.
            Words {
                id: words
                objectName: "answerWords"
                window: root.look.words.lines
                stepDuration: root.look.words.step
                fadeDuration: root.look.words.fade
                liftDuration: root.atTop ? 0 : root.look.words.lift
                newestInk: root.look.ink.words
                olderInk: root.look.ink.words
                newestOpacity: root.look.words.newest
                middleOpacity: root.look.words.middle
                oldestOpacity: root.look.words.oldest
                x: overlay.centre - width / 2
                y: root.atTop ? textCard.bodyTop + root.wordsExtent(words) - height : textCard.bodyTop + textCard.bodyHeight - height
                width: overlay.promptWidth
                height: implicitHeight
                text: root.answerText
                opacity: root.cardShown && root.card.body.kind === "answer" ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: root.look.lines.fade } }
            }

            // What keeps the microphone from hearing, with its link to Sound.
            LinkText {
                id: silenceLine
                x: overlay.centre - width / 2
                y: textCard.bodyTop
                width: overlay.promptWidth
                visible: root.cardShown && root.card.body.kind === "input"
                opacity: root.lineFade
                role: "body"
                color: root.look.ink.action
                linkColor: root.look.ink.link
                text: root.card.body.kind === "input" ? root.card.body.text : ""
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                onPageActivated: (page, tab) => {
                    if (root.service === null || root.service.shell === null) return;
                    const shell = root.service.shell;
                    if (page === "vgs.sound") {
                        // System Settings owns the device controls. openPage opens plugin settings.
                        const reply = shell.run.detached(["vgshell", "ipc", "call", "shell", "summon", "window", "vgs.system",
                            '{"pane":"vgs.sound"}']);
                        if (reply !== "ok") console.warn("jarvis: open Sound " + reply);
                    } else shell.surfaces.openPage(page, tab);
                }
            }

            // A fault's action, its page reference drawn as a link that opens
            // the page (design-system.md § Copy), and an error's one more
            // route: Send to agent, which hands the error to Agent Debug's
            // chosen agent as a draft to diagnose.
            Column {
                id: faultBox
                readonly property bool sendShown: root.phase === "error" && root.fault !== null
                readonly property real measuredHeight: Math.max(0, root.columnExtent([faultAction, sendShown ? sendFault : null], spacing) - spacing)
                x: overlay.centre - width / 2
                y: textCard.bodyTop
                width: overlay.promptWidth
                visible: root.cardShown && root.card.body.kind === "action"
                opacity: root.lineFade
                spacing: root.look.layout.gap
                LinkText {
                    id: faultAction
                    width: parent.width
                    role: "body"
                    color: root.look.ink.action
                    linkColor: root.look.ink.link
                    text: root.card.body.kind === "action" ? root.card.body.text : ""
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    onPageActivated: (page, tab) => {
                        if (root.service !== null && root.service.shell !== null) root.service.shell.surfaces.openPage(page, tab);
                    }
                }
                LinkText {
                    id: sendFault
                    x: (parent.width - width) / 2
                    width: Math.min(implicitWidth, parent.width)
                    visible: faultBox.sendShown
                    wrapMode: Text.Wrap
                    horizontalAlignment: Text.AlignHCenter
                    role: "body"
                    color: root.look.ink.action
                    linkColor: root.look.ink.link
                    text: "Send to agent"
                    link: text
                    onActivated: if (root.service !== null) root.service.sendFault(root.state.fault, root.fault.title)
                }
            }

            Column {
                id: approvalText
                readonly property bool pathShown: fullPath.text !== ""
                readonly property bool payloadShown: payload.text !== ""
                readonly property bool alwaysShown: root.hold !== null && root.hold.grantable === true
                readonly property bool noteShown: root.approvalUnavailable || root.hold !== null && root.hold.pressNeeded === true
                readonly property bool keysShown: answerKeys.cancelKey !== "" || answerKeys.confirmKey !== ""
                // A screen task's whole text, which More opens under the
                // question; the question alone is the consent text, so the
                // details neither count toward nor gate the acknowledgement.
                readonly property string details: root.hold === null || typeof root.hold.details !== "string" ? "" : root.hold.details
                property var detailsOpenFor: null
                readonly property bool detailsOpen: details !== "" && root.hold !== null && detailsOpenFor === root.hold.id
                readonly property var leading: [question, questionMore.visible ? questionMore : null, details !== "" ? detailsToggle : null, detailsOpen ? detailsText : null,
                    pathShown ? fullPath : null]
                readonly property var trailing: [alwaysShown ? alwaysRow : null, answerButtons, keysShown ? answerKeys : null,
                    noteShown ? unavailableLine : null]
                readonly property real measuredHeight: Math.max(0, root.columnExtent(leading.concat(
                    [payloadShown ? payloadArea : null], trailing), spacing) - spacing)
                x: overlay.centre - width / 2
                y: textCard.bodyTop
                width: overlay.promptWidth
                visible: root.hold !== null
                spacing: root.look.layout.gap
                readonly property var prompt: View.approvalPrompt(root.hold)
                // Recombine the actual drawn labels for the existing frame
                // identity check; a missing path or detail cannot acknowledge.
                readonly property string text: height < measuredHeight ? "" : question.text
                    + (questionMore.visible ? "\n" + questionMore.text : "") + (prompt !== null && prompt.filePrompt ? "\n" + (fullPath.visible ? fullPath.text : "")
                    + (prompt.detail ? "\n" + (payload.visible ? payload.text : "") : "") : "")
                // The question's first line leads; its further lines, as a
                // screen task's sentence, read one weight lighter.
                Label {
                    id: question
                    width: parent.width
                    role: "bodyStrong"
                    color: root.look.ink.question
                    text: approvalText.prompt === null ? "" : approvalText.prompt.question.split("\n")[0]
                    textFormat: Text.PlainText
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                }
                Label {
                    id: questionMore
                    width: parent.width
                    visible: approvalText.prompt !== null && approvalText.prompt.question.indexOf("\n") !== -1
                    role: "body"
                    color: root.look.ink.question
                    text: approvalText.prompt === null ? "" : approvalText.prompt.question.split("\n").slice(1).join("\n")
                    textFormat: Text.PlainText
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                }
                // More opens the screen task's whole text in the card, which
                // grows away from the orb; Less folds it again.
                LinkText {
                    id: detailsToggle
                    objectName: "requestMore"
                    x: (parent.width - width) / 2
                    width: Math.min(implicitWidth, parent.width)
                    visible: approvalText.details !== ""
                    role: "body"
                    color: root.look.ink.action
                    linkColor: root.look.ink.link
                    text: approvalText.detailsOpen ? "Less" : "More"
                    link: text
                    onActivated: approvalText.detailsOpenFor = approvalText.detailsOpen || root.hold === null ? null : root.hold.id
                }
                Label {
                    id: detailsText
                    objectName: "requestDetails"
                    width: parent.width
                    visible: approvalText.detailsOpen
                    role: "body"
                    color: root.look.ink.payload
                    text: approvalText.details
                    textFormat: Text.PlainText
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                }
                Label {
                    id: fullPath
                    width: parent.width
                    visible: approvalText.pathShown
                    role: "hint"
                    color: root.look.ink.path
                    text: approvalText.prompt === null ? "" : approvalText.prompt.path
                    textFormat: Text.PlainText
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                }
                // The payload, whole while it fits the room the layer leaves it
                // on the orb's free side, beside the column's other lines and
                // the answers, so a keyboard user, whom this passive layer gives
                // no keys (D026), reads every line Confirm confirms. A payload
                // past that room scrolls in the larger of the room and the look's
                // `layout.payload`, keeping the answers on the screen; it takes
                // the wheel and a touchpad swipe while the overlay takes the
                // pointer. On a layer shorter than that floor the column leaves
                // the layer, and `approvalWhole` holds the request unanswered.
                ScrollArea {
                    id: payloadArea
                    // The card's other lines and gaps: Column lays out only an
                    // item that is visible and whose width and height are not 0, with
                    // one spacing between each two it lays out
                    // (https://doc.qt.io/qt-6/qml-qtquick-column.html).
                    readonly property real room: textCard.room - 2 * textCard.padY - textCard.statusHeight - root.look.layout.gap
                        - root.columnExtent(approvalText.leading.concat(approvalText.trailing), approvalText.spacing)
                    width: parent.width
                    height: Math.min(payload.implicitHeight, Math.max(root.look.layout.payload, Math.floor(room)))
                    // The payload's own text, not its visible, which reads false
                    // while this area hides it
                    // (https://doc.qt.io/qt-6/qml-qtquick-item.html#visible-prop).
                    visible: approvalText.payloadShown
                    Label {
                        id: payload
                        width: parent.width
                        // The area keeps its bar's inset on the right; the same
                        // inset on the left centres the lines on the column.
                        leftPadding: payloadArea.rightInset
                        visible: text !== ""
                        role: "body"
                        color: root.look.ink.payload
                        text: approvalText.prompt === null ? "" : approvalText.prompt.payload
                        textFormat: Text.PlainText
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                    }
                }
                // Always allow, with what it covers: checked with a Yes, the
                // daemon saves the request's key, and that kind of request asks
                // no more in any turn: a physical step, a tainted turn's
                // request, an external one and a release alike (D139). A file's
                // question and path above already say what it covers, so its
                // box says Always allow alone; any other names the key's line.
                // A hold without a savable key shows no box.
                Item {
                    id: alwaysRow
                    objectName: "alwaysAllow"
                    readonly property bool checked: root.hold !== null && root.hold.always === true
                    readonly property bool forwarding: root.hold !== null && root.hold.tool === "fleet.forward"
                    readonly property bool named: approvalText.prompt !== null && !approvalText.prompt.filePrompt
                        && root.hold.label !== undefined && root.hold.label !== ""
                    width: parent.width
                    height: alwaysContent.height
                    visible: approvalText.alwaysShown
                    Row {
                        id: alwaysContent
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: root.look.always.gap
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: root.look.always.box
                            height: width
                            radius: root.look.always.radius
                            color: alwaysRow.checked ? root.look.always.fill : root.look.answer.clear
                            border.width: alwaysRow.checked ? 0 : root.look.always.line
                            border.color: root.look.always.border
                            Icon {
                                anchors.centerIn: parent
                                name: "check"
                                size: root.look.always.check
                                color: root.look.always.mark
                                visible: alwaysRow.checked
                            }
                        }
                        Label {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(implicitWidth, alwaysRow.width - root.look.always.box - alwaysContent.spacing)
                            role: "hint"
                            color: root.look.always.ink
                            text: alwaysRow.named ? "Always allow: " + root.hold.label : "Always allow"
                            textFormat: Text.PlainText
                            // Text.Wrap can break a long destination at the label's width.
                            wrapMode: alwaysRow.forwarding ? Text.Wrap : Text.NoWrap
                            elide: alwaysRow.forwarding ? Text.ElideNone : Text.ElideRight
                        }
                    }
                    PointerCursor {}
                    // keyboard-path: the Always allow Jarvis shortcut answers Yes with the box checked
                    TapHandler {
                        acceptedButtons: Qt.LeftButton
                        onTapped: if (root.service !== null) root.service.alwaysApproval(root.displayedHold, !alwaysRow.checked)
                    }
                }
                Row {
                    id: answerButtons
                    width: parent.width
                    topPadding: root.look.answer.gap
                    spacing: root.look.answer.gap
                    // keyboard-path: the effective Confirm and Stop shortcuts.
                    Answer {
                        id: cancel
                        look: root.look
                        variant: "ghost"
                        quiet: true
                        width: (answerButtons.width - answerButtons.spacing) / 2
                        text: root.hold !== null && root.hold.purpose === "release" ? "No" : "Cancel"
                        onClicked: if (root.service !== null) root.service.cancelApproval(root.displayedHold)
                    }
                    Answer {
                        id: confirm
                        look: root.look
                        variant: root.hold !== null && root.hold.destructive ? "danger" : "secondary"
                        iconName: variant === "danger" ? "circle-alert" : ""
                        width: (answerButtons.width - answerButtons.spacing) / 2
                        text: root.hold === null ? "" : root.hold.purpose === "release" ? "Yes" : root.hold.verb
                        disabledReason: root.approvalUnavailable ? root.unavailableReason : ""
                        onClicked: if (root.service !== null) root.service.confirmApproval(root.displayedHold, "button")
                    }
                }
                // Each answer's key under its button: Deny's, or Stop's, which
                // also cancels a held request, and Confirm's.
                Row {
                    id: answerKeys
                    objectName: "answerKeys"
                    readonly property string cancelKey: root.spelledKeys.deny || root.spelledKeys.stop || ""
                    readonly property string confirmKey: root.spelledKeys.confirm || ""
                    width: parent.width
                    visible: approvalText.keysShown
                    spacing: root.look.answer.gap
                    Label {
                        width: (answerKeys.width - answerKeys.spacing) / 2
                        role: "hint"
                        color: root.look.always.ink
                        text: answerKeys.cancelKey
                        textFormat: Text.PlainText
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                    }
                    Label {
                        width: (answerKeys.width - answerKeys.spacing) / 2
                        role: "hint"
                        color: root.look.always.ink
                        text: answerKeys.confirmKey
                        textFormat: Text.PlainText
                        horizontalAlignment: Text.AlignHCenter
                        elide: Text.ElideRight
                    }
                }
                Label {
                    id: unavailableLine
                    width: parent.width
                    visible: approvalText.noteShown
                    role: "hint"
                    color: root.look.ink.action
                    text: root.approvalUnavailable ? root.unavailableReason : "Use the button or shortcut to approve."
                    textFormat: Text.PlainText
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                }
            }

            // The capsule beside the orb on its right, at the orb's middle
            // height: Stop while work can be stopped, More while the pointer
            // rests on the orb. The plate shows and goes at once; More fades.
            GlassSurface {
                id: iconPill
                objectName: "iconPill"
                readonly property var pad: root.look.plate.pill
                // The capsule's height with both buttons, the place the card
                // and the plate window keep for it.
                readonly property real fullHeight: stop.height + icons.spacing + more.height + 2 * pad.padding
                x: orb.x + orb.width - overlay.orbInset + root.look.plate.gap
                y: Math.round(overlay.orbCentre - height / 2)
                width: more.width + 2 * pad.padding
                height: icons.measuredHeight + 2 * pad.padding
                visible: root.pillShown
                surface: "jarvis"
                paced: true
                standard: ({ background: overlay.card.base, border: overlay.card.border, radius: root.look.plate.full })
                // The pointer between two icons still rests on the row.
                HoverHandler { id: pillHover }
            }

            Column {
                id: icons
                readonly property real measuredHeight: Math.max(0, root.columnExtent([root.stopShown ? stop : null, root.iconsShown ? more : null], spacing) - spacing)
                x: iconPill.x + iconPill.pad.padding
                y: iconPill.y + iconPill.pad.padding
                visible: root.pillShown
                RowButton {
                    id: stop
                    objectName: "orbStop"
                    visible: root.stopShown
                    look: root.look
                    keys: root.spelledKeys
                    entry: View.STOP
                    iconName: entry.icon
                    onClicked: root.runEntry(entry)
                }
                RowButton {
                    id: more
                    objectName: "orbMore"
                    visible: root.iconsShown
                    opacity: root.iconOpacity
                    look: root.look
                    keys: null
                    entry: View.MORE
                    iconName: entry.icon
                    onClicked: {
                        const anchor = more.mapToItem(plateBox, more.width, more.height);
                        root.openMenu(plateBox, anchor);
                    }
                }
            }

            // A right click on a plate opens the Jarvis menu, as one on the
            // orb does; the box shares the overlay's coordinates.
            // pointer-cursor-exempt: a right click on Jarvis's text, which shows no control
            // keyboard-path: voice mute and Stop have shortcuts; the bar widget's menu holds the same system microphone action
            TapHandler {
                acceptedButtons: Qt.RightButton
                enabled: root.active
                onTapped: eventPoint => root.openMenu(plateBox, eventPoint.position)
            }
        }
    }
    // The height Jarvis's words take in the card: the lines they show, less
    // the lift still to come at the bottom place, so the card's far edge
    // follows a new line up as it lifts the others.
    function wordsExtent(item) {
        if (item.count === 0 || item.opacity === 0) return 0;
        return item.shownHeight - (item.lineCount <= item.window ? item.lift : 0);
    }
}
