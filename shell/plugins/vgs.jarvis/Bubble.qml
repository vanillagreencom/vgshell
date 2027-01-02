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
// the Orb position setting names, bottom middle or top middle, and one card
// of text on the orb's free side, above it at the bottom and below it at
// the top. The orb's centre follows only the layer's size, the setting and
// the open's move. A screen.show mark can use the other place to clear
// the target through the answer. The card holds the
// status line nearest the orb and the body beyond it, as
// WidgetView.overlayCard chooses them; it grows away from the orb only,
// from an edge that clears both the orb and its capsule. Opening moves the
// overlay once, away from its edge into its place, and closing once, back,
// drawn whole, before it hides. It draws in the plugin's own look
// (Appearance.js). Nothing stands behind the orb: each style draws its own
// disc. Stop stands level with the orb's centre and More below it.
// The card and the capsule are plates of the shared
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
// reaches it too. Over the console the orb takes only its own square
// and shows no capsule, so the console's message box and buttons stay
// free. An unavailable service takes no pointer.
Item {
    id: root
    property var screen: null
    property var service: null
    readonly property var look: Theme.appearance(Appearance.TOKENS, Appearance.LIGHT, { surface: "jarvis", clear: Appearance.CLEAR })
    readonly property var host: QsWindow.window
    // The Orb shape setting, the name of the orb's shader; "" before the
    // service has a shell, when the overlay is not shown.
    readonly property string orbStyle: service === null || service.shell === null ? "" : service.shell.settings.orbStyle
    // The Orb position setting: the top middle, or the bottom middle, the
    // manifest's default. A close keeps the place it drew in.
    readonly property bool configuredTop: service !== null && service.shell !== null && service.shell.settings.orbPlace === "top"
    readonly property bool atTop: retainedPlacement !== null ? retainedPlacement.top
        : showPlacement !== null && showPlacement.moved ? !configuredTop : configuredTop
    readonly property var state: service === null ? null : service.sessionState
    readonly property string phase: state === null ? "down" : Session.phaseOf(state)
    readonly property bool hidden: state !== null && state.visibility.kind === "hidden"
    // Half the drawn height of an orb SIZE wide, which draws nothing in the
    // outer `orb.reach` of its canvas.
    function drawnRadius(size) { return size / 2 - Math.round((1 - look.orb.reach) * size / 2); }
    // The orb's fixed centre in this layer: the orb's drawn radius
    // and its place's edge gap, the look's `layout.top` or `layout.bottom`,
    // from the edge its place holds, moved `rise` toward that edge while it
    // opens or closes.
    readonly property real orbRadius: drawnRadius(look.orb.size)
    readonly property real edgeGap: atTop ? look.layout.top : look.layout.bottom
    readonly property real restCentre: atTop ? edgeGap + orbRadius : height - edgeGap - orbRadius
    readonly property real centreY: restCentre + (atTop ? -1 : 1) * (1 - rest) * rise
    // The open's and the close's move toward the place's edge: the look's
    // `orb.rise`, at most the edge's own gap (`edgeGap`), so the overlay
    // never leaves the layer and `overlayFits` holds on every frame.
    readonly property real rise: Math.min(look.orb.rise, edgeGap)
    // The console shows on this output: it shows the conversation then, so
    // the card keeps only a held request and a shared screen's line.
    // Counted from this layer, which an edge window can push off the
    // reserved left and top the service counts from (LayerHost `clear`).
    readonly property var consoleBox: service === null || service.consoleBox === null ? null
        : Object.assign({}, service.consoleBox, { x: service.consoleBox.x - x, y: service.consoleBox.y - y })
    readonly property bool consoleOpen: consoleBox !== null && screen !== null && consoleBox.output === screen.name
    // The console covers the orb's place: the orb's drawn square at
    // rest meets the console's box. Both are in this layer's coordinates
    // (Service.consoleBox). It judges the fixed square alone.
    readonly property bool covered: consoleOpen
        && consoleBox.x < width / 2 + orbRadius && consoleBox.x + consoleBox.width > width / 2 - orbRadius
        && consoleBox.y < restCentre + orbRadius && consoleBox.y + consoleBox.height > restCentre - orbRadius
    // Skydive works the screen under the overlay (Service.screenTask): the
    // overlay draws the orb, its task's line and Stop alone beside
    // the orb, and takes the pointer on Stop's own button alone, so a click
    // meant for the page lands on Jarvis only there; a held request's card
    // alone takes it otherwise. Skydive's virtual pointer feeds the seat's
    // one pointer (Hyprland's virtual pointer protocol), and wl_pointer
    // names no device, so a press cannot be told apart by its source:
    // every press on Stop counts at once, Skydive's too, since a lost Stop
    // of the user's is the worse fault. Stop stands beside the orb,
    // away from the middle, no larger than its button.
    readonly property var screenTask: service === null || !service.screenTask ? null : service.screenTask
    readonly property bool skydiving: screenTask !== null
    // Keep both windows mapped with empty input while grim takes its one
    // picture. The same presented-frame queue as a held card identifies
    // the plate's ready, blank and restored frames.
    readonly property var showTask: service !== null && service.showTask && screen !== null
        && service.showTask.monitor === screen.name && wanted ? service.showTask : null
    property var showFrame: null
    readonly property bool showBlank: showFrame !== null && ["hiding", "blank"].includes(showFrame.kind)
    readonly property bool showPending: showFrame !== null && showFrame.done !== null
    readonly property bool showActive: showTask !== null && showTask.phase === "working" && state !== null
        && state.capture.kind === "closed" && liveHold === null && !menuOpened && !consoleOpen && !hidden
        && plateRoot.parent !== root && plateWindow !== null && presentationAvailable
    readonly property bool showReady: showActive && rest === 1 && capturePresented && platesPresented
        && plateHost.viewportReady && textCard.visible && textCard.opacity === 1 && stop.visible
        && card.kind === "screen" && card.status === showTask.name
    onShowActiveChanged: if (!showActive && showFrame !== null && showFrame.kind !== "restored") finishShow("refused: screen=interrupted")
    onShowReadyChanged: if (showReady && showPending) plateWindow.update()
    onShowTaskChanged: {
        if (showTask === null) {
            finishShow("refused: screen=interrupted");
            showPlacement = null;
        } else if (showTask.marks !== undefined && showFrame?.kind === "restored") {
            placeMarks(showTask);
        }
    }

    // ScreenTask waits up to two seconds for readiness and 200 ms for
    // restoration. Reserve a frame for recovery if grim never answers.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell/ElapsedTimer/
    ElapsedTimer { id: blankClock }
    Timer {
        id: frameDeadline
        onTriggered: root.finishShow("refused: screen=expired")
    }
    function screenFrame(kind, done) {
        if (!showActive) return done("refused: screen=inactive");
        if (kind === "screen.ready" && showFrame === null) {
            showFrame = { kind: "ready", done: done };
            frameDeadline.interval = 1000;
        } else if (kind === "screen.blank" && showFrame?.kind === "armed" && showReady) {
            blankClock.restart();
            showFrame = { kind: "hiding", done: done, orb: false, plates: false };
            frameDeadline.interval = 180;
        } else if (kind === "screen.restore" && showFrame?.kind === "blank" && blankClock.elapsedMs() < frameDeadline.interval) {
            showFrame = { kind: "restoring", done: done, orb: false, plates: false };
            frameDeadline.interval = 200;
        } else return done("refused: screen=unavailable");
        frameDeadline.restart();
        plateWindow.update();
    }
    function finishShow(answer) {
        const frame = showFrame;
        if (frame === null) return;
        frameDeadline.stop();
        showFrame = showTask === null ? null : { kind: "expired", done: null };
        if (frame.done !== null) frame.done(answer);
    }
    // LayerHost invalidates its presentation on each indicator edge.
    onPresentedChanged: if (presented && showPending && host.frameIndicatorDrawn === !showBlank) showPresented("orb")
    function showPresented(part) {
        const frame = showFrame;
        if (!showPending) return;
        frame[part] = true;
        if (frame.kind === "ready") {
            if (!showReady) return;
            showFrame = { kind: "armed", done: null };
        } else {
            if (!frame.orb || !frame.plates) return;
            if (showBlank && blankClock.elapsedMs() >= frameDeadline.interval) return finishShow("refused: screen=expired");
            if (!showBlank && !showReady) return finishShow("refused: screen=interrupted");
            showFrame = { kind: showBlank ? "blank" : "restored", done: null };
        }
        if (!showBlank) frameDeadline.stop();
        frame.done("ok");
    }

    // LayerHost anchors at the reserved left/top, as Service.readConsoleBox
    // does. A changed output or a clipped rectangle gets speech alone.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell/ShellScreen/
    property var showPlacement: null
    readonly property bool showMisplaced: showPlacement !== null && (showTask === null || consoleOpen
        || width !== showPlacement.width || height !== showPlacement.height
        || screen === null || screen.width !== showTask.size[0] || screen.height !== showTask.size[1])
    onShowMisplacedChanged: if (showMisplaced) showPlacement = null
    readonly property var showMarks: showPlacement === null ? [] : showPlacement.boxes
    function placeMarks(task) {
        if (screen.width !== task.size[0] || screen.height !== task.size[1]
                || !visible || !stop.visible || !textCard.visible || consoleOpen) return;
        const boxes = task.marks.map(box => ({
            x: box.x - task.inset[0] - x, y: box.y - task.inset[1] - y, w: box.w, h: box.h
        }));
        if (boxes.some(box => box.x < 0 || box.y < 0 || box.x + box.w > width || box.y + box.h > height)) return;
        // Project the same orb, pill and screen line at both existing
        // centres, including the full drawn radius and the plates' paint.
        const touches = (box, x, y, w, h) => box.x <= x + w && box.x + box.w >= x
            && box.y <= y + h && box.y + box.h >= y;
        const blocked = top => {
            const y = top ? look.layout.top : height - look.layout.bottom - 2 * orbRadius;
            const outset = textCard.paintOutset;
            const cardY = y + overlay.orbCentre + (top ? overlay.cardGap : -overlay.cardGap - textCard.height);
            return cardY - outset < 0 || cardY + textCard.height + outset > height
                || boxes.some(box => touches(box, width / 2 - orbRadius, y, 2 * orbRadius, 2 * orbRadius)
                    || touches(box, overlay.x + iconPill.x - outset, y + iconPill.y - outset,
                        iconPill.width + 2 * outset, iconPill.height + 2 * outset)
                    || touches(box, overlay.x + textCard.x - outset, cardY - outset,
                        textCard.width + 2 * outset, textCard.height + 2 * outset));
        };
        const moved = blocked(configuredTop);
        if (!moved || !blocked(!configuredTop))
            showPlacement = { moved: moved, boxes: boxes, width: width, height: height };
    }
    // How far the orb over the console, with the plates' gap, reaches
    // into the console's box from the edge it covers, or the held request's
    // card while it stands over the console: the strip the console keeps
    // free (Service's `orbStrip`), so neither touches its message box nor
    // covers a row the question needs.
    readonly property real stripReach: atTop && hold !== null && cardShown ? overlay.cardGap + textCard.height + look.plate.gap
        : orbRadius + look.plate.gap
    // At the bottom a held question's card stands above the console's
    // message box, which stays put; the console's list gives way under its
    // newest row by the card's height (Service's `orbStrip.card`).
    // Each reader of the console's box names its absence itself: the box
    // goes null in the same change that closes the console, before the
    // readers derived from it (`covered`) have followed.
    readonly property bool overMessageBox: consoleBox !== null && wanted && covered && !atTop && hold !== null && service !== null && service.consoleFooter > 0
    // Where the console's message box begins, less the strip it keeps free
    // and its footer, in this layer's coordinates.
    readonly property real messageBoxTop: consoleBox === null || service === null ? height
        : consoleBox.y + consoleBox.height - consoleStrip - service.consoleFooter
    readonly property real questionReach: overMessageBox && cardShown ? Math.ceil(textCard.height + look.plate.gap) : 0
    readonly property real consoleStrip: consoleBox === null || !wanted || !covered ? 0 : Math.max(0, Math.ceil(atTop
        ? restCentre + stripReach - consoleBox.y
        : consoleBox.y + consoleBox.height - (restCentre - stripReach)))
    // The service wants the overlay on this screen. The menu holds it: qs.Ui's
    // Menu closes when the item it opened from hides.
    readonly property bool wanted: service !== null && screen !== null
        && service.bubbleWanted && service.callPlaced && (menuOpened || screen.name === service.focusedOutput)
    // The open and the close: 1 at rest, 0 `rise` toward the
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
        // A reopened overlay shows the state's card at once: its shape did
        // not change while it was closed, so no settle would start, and the
        // card the close cleared would stay away. Stop takes its place on
        // the first frame too.
        if (shown) {
            cardHeld = cardLive;
            canStopHeld = canStopLive;
            return;
        }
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
        withdrawQuestion(drawnQuestion);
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
    // its exit: the place and whether a request held.
    readonly property var currentPlacement: !wanted || !visible || !placed ? null : ({
        held: hold !== null, gen: state === null ? -1 : state.gen, top: atTop })
    property var polishedPlacement: null
    property var synchronizedPlacement: null
    property var synchronizedHold: null
    property var lastPlacement: null
    readonly property var retainedPlacement: closing ? lastPlacement : null
    // The frames the engine numbered that drew a hold, oldest first, as
    // { serial, hold }, until the compositor answers them.
    property var submittedFrames: []
    // The plate host requests feedback while a held approval waits.
    readonly property bool platePresentationWanted: hold !== null || showPending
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
    readonly property bool approvalWhole: hold !== null && textCard.consentText === hold.text
        && (hold.purpose !== "question" || hold.id !== withdrawnQuestion && wanted && placed && textCard.visible && !menuOpened)
        && approvalText.height >= approvalText.implicitHeight
        && textCard.opacity === 1
        && overlay.x + textCard.x + approvalText.x >= 0 && overlay.x + textCard.x + approvalText.x + approvalText.width <= width
        && overlay.y + textCard.y + approvalText.y >= 0 && overlay.y + textCard.y + approvalText.y + approvalText.height <= height
        // A cropped plate window can still have its previous size at
        // polish. A clipped frame cannot acknowledge the held request.
        && (plateHost === null || plateHost.viewportReady !== false)
    readonly property bool approvalPresented: platesPresented && displayedHold !== null && hold !== null
        && displayedHold.id === hold.id && displayedHold.digest === hold.digest && displayedHold.gen === hold.gen && displayedHold.op === hold.op
        && approvalWhole && (hold.purpose !== "question" || presentationAvailable)
    // A loss ends this question even if the same card returns before the
    // daemon processes the withdrawal. Never acknowledge its queued frames.
    property string withdrawnQuestion: ""
    property var drawnQuestion: null
    function withdrawQuestion(request) {
        if (request?.purpose !== "question" || service === null || request.id === withdrawnQuestion) return;
        withdrawnQuestion = request.id;
        service.cancelApproval(request);
    }
    onApprovalPresentedChanged: if (!approvalPresented) withdrawQuestion(displayedHold)
    onApprovalWholeChanged: if (!approvalWhole) withdrawQuestion(drawnQuestion)
    onHoldChanged: {
        if (hold?.id !== drawnQuestion?.id) drawnQuestion = null;
        if (hold === null || displayedHold === null || hold.id !== displayedHold.id
                || hold.gen !== displayedHold.gen || hold.op !== displayedHold.op || hold.digest !== displayedHold.digest) displayedHold = null;
        timeHold();
    }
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
        // Wait for the plate's first configured viewport before judging fit.
        if (hold?.purpose === "question" && wanted && visible && placed && plateHost?.viewportReady !== false) {
            if (!approvalWhole) withdrawQuestion(hold);
            else drawnQuestion = hold;
        }
        if (root.showPending && (root.showReady || root.showBlank && platesPresented && !plateRoot.visible))
            approvalFrames.push(showFrame);
        else approvalFrames.push(wanted && visible && placed && approvalWhole ? hold : null);
    }
    function approvalSynchronized() {
        synchronizedHold = approvalFrames.length === 0 ? null : approvalFrames.shift();
    }
    function rememberDrawnPlacement() {
        if (shown && synchronizedPlacement !== null) lastPlacement = synchronizedPlacement;
    }
    function approvalSubmitted(serial) {
        const drawn = synchronizedHold;
        if (root.showPending) {
            if (drawn === showFrame) submittedFrames.push({ serial: serial, hold: drawn });
            else if (plateWindow !== null && approvalFrames.includes(showFrame)) plateWindow.update();
            return;
        }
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
        if (root.showPending && drawn === showFrame && platesPresented) {
            showPresented("plates");
            return;
        }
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
    // The held request's seconds left, shown only in its last ten: the
    // daemon's deadline is on its own monotonic clock (jarvisd.js,
    // performance.now), which this process cannot read, so the count runs
    // Session's APPROVAL_TIMEOUT_MS from the request's first arrival here;
    // the state message's transit is all it lags by. A second's tick runs
    // only while a request holds.
    property real holdArrived: 0
    property var holdTimed: null
    property int holdLeft: 0
    readonly property int holdWarning: 10
    // The countdown's step, in ms.
    readonly property int holdStep: 1000
    function timeHold() {
        if (hold === null) {
            holdTimed = null;
            holdLeft = 0;
            return;
        }
        if (hold.id === holdTimed) return;
        holdTimed = hold.id;
        holdArrived = Date.now();
        countHold();
    }
    function countHold() {
        const duration = hold?.purpose === "question" ? hold.timeoutMs : Session.APPROVAL_TIMEOUT_MS;
        holdLeft = Math.max(0, Math.ceil((duration - (Date.now() - holdArrived)) / 1000));
    }
    Timer {
        interval: root.holdStep
        repeat: true
        running: root.hold !== null
        onTriggered: root.countHold()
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
    readonly property var displayAnswer: service === null ? null : service.displayAnswer ?? null
    readonly property string answerText: state === null || hidden || !voiceMuted || hold !== null ? ""
        : displayAnswer !== null ? displayAnswer.text
        : caption !== null && caption.role === "assistant" && caption.gen === state.gen && captionKey !== captionSpent ? caption.text : ""
    // The caption that stood while a request held: the question's words,
    // as Jarvis said them. The card shows the question, so those words
    // never become a box of their own, while it stands or after it, when a
    // Yes, a No or the timeout ends it; Jarvis's next words show again.
    readonly property string captionKey: caption === null ? "" : caption.gen + "\n" + caption.role + "\n" + caption.text
    property string captionSpent: ""
    // A new caption also ends a gone answer's hold on its words, so a later
    // answer with the same words, as a second "Done.", shows.
    onDisplayAnswerChanged: {
        if (displayAnswer === null) captionSpent = captionKey;
        answerGone = "";
    }
    onCaptionKeyChanged: {
        if (displayAnswer !== null) return;
        if (liveHold !== null) captionSpent = captionKey;
        answerGone = "";
    }
    onLiveHoldChanged: if (liveHold !== null) captionSpent = captionKey
    // The words stay the look's `lines.linger` after the answer ends.
    readonly property bool answerOver: textCard.answerText !== "" && state !== null && View.turnSettled(state) && textCard.wordsSettled
    onAnswerOverChanged: if (answerOver) answerHold.restart(); else answerHold.stop()
    property string answerGone: ""
    readonly property string answerShown: answerText !== answerGone ? answerText : ""
    Timer {
        id: answerHold
        interval: root.look.lines.linger
        onTriggered: root.answerGone = root.answerText
    }
    // The user's words of this turn, from their send until the answer starts. `heardClosed`
    // holds once the turn moved past them: a task, an answer, a held
    // request, or a turn that went back to listening; new words open it.
    readonly property string heardKey: state !== null && caption !== null && caption.role === "user" && caption.gen === state.gen
        ? caption.gen + ":" + caption.text : ""
    property bool heardClosed: false
    onHeardKeyChanged: if (heardKey !== "") heardClosed = false
    readonly property string heardText: heardKey === "" || heardClosed || hidden || hold !== null
        || phase !== "thinking" ? "" : caption.text
    property string lastPhase: "down"
    onPhaseChanged: {
        if (phase === "acting" || phase === "speaking" || phase === "confirming"
                || phase === "listening" && lastPhase === "thinking") heardClosed = true;
        lastPhase = phase;
    }

    // The card's content now, WidgetView's one tagged choice.
    // The orb stands still at motion scale 0, so the card names its state;
    // a pointer resting on the orb has it name the state too.
    readonly property var cardLive: View.overlayCard({ state: state, held: hold !== null, fault: fault, inputLine: inputText,
        screenTask: screenTask, heard: heardText, answer: answerShown, still: look.motion.scale === 0, pointed: orbPointed,
        micMuted: micMuted, consoleOpen: consoleOpen })
    // The orb's state in words, which a screen reader reads (orbHit) and
    // the card shows (WidgetView.overlayCard reads the same orbName).
    readonly property string orbName: View.orbName(state, fault, micMuted)
    // Whether a pointer has rested on the orb for VGS's shared hover delay
    // (Service.hoverDelay), so a passing pointer names nothing; it ends
    // the moment the pointer leaves. The orb takes the pointer only where
    // it does (orbHit), and none while Skydive works.
    property bool orbPointed: false
    readonly property bool orbRested: orbHover.hovered && !skydiving
    onOrbRestedChanged: {
        if (orbRested) {
            pointDelay.restart();
            return;
        }
        pointDelay.stop();
        orbPointed = false;
    }
    Timer {
        id: pointDelay
        interval: root.service === null ? 0 : root.service.hoverDelay
        onTriggered: root.orbPointed = root.orbRested
    }
    // A shape that lasts less than the look's `lines.settle` never shows: a
    // turn passes through brief phases, such as idle between listening and
    // thinking, and each would close and open the card or swap its words. A
    // held request and a fault come and go at once.
    property var cardHeld: View.overlayCard({ state: null })
    // A shape can stay while its text grows. Keep the last words it drew
    // for the settle before the next shape, including the final caption.
    onCardLiveChanged: {
        if (View.cardShape(cardLive) === View.cardShape(cardHeld)) cardHeld = cardLive;
    }
    // A hidden orb shows the live card, whatever the handler below has
    // settled, so its card never outlasts the hide.
    readonly property var card: hidden || View.cardShape(cardLive) === View.cardShape(cardHeld) ? cardLive : cardHeld
    // Whether the card takes its new shape at once: a held request and a
    // fault come and go at once, and a hidden orb's card follows at once
    // too, so no words of Jarvis's stay on it while it hides. It reads the
    // live values when the shape changes, never a binding of its own: the
    // shape's change handler can run before such a binding takes the new
    // state, as `hidden` did, which kept a hidden orb's answer card.
    // The state's name a resting pointer asks for comes after the hover
    // delay and goes at once, so it waits out no settle either: a card of
    // the name alone while the orb moves. A held answer whose words are
    // gone takes the new shape at once, so its box leaves with its last word.
    function cardUrgent() {
        const named = card => card.kind === "state" && card.body.kind === "none" && look.motion.scale > 0;
        return cardLive.kind === "hold" || cardLive.kind === "fault" || cardHeld.kind === "hold" || cardHeld.kind === "fault"
            || named(cardLive) || named(cardHeld) || state !== null && state.visibility.kind === "hidden"
            || cardHeld.body.kind === "answer" && answerShown === "";
    }
    readonly property string cardShape: View.cardShape(cardLive)
    onCardShapeChanged: {
        if (cardShape === View.cardShape(cardHeld)) {
            statusTimer.stop();
        } else if (cardUrgent()) {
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
    // The status line the card draws now, its words then its mark, "" while
    // none draws: the plate shows and the line stands on it.
    // scripts/shots/scenes/jarvis-states.sh reads it.
    readonly property string statusKey: cardShown && textCard.visible && card.status !== "" ? card.status + "\n" + card.mark : ""
    // The drawn request's column inside the box (approvalWhole).
    readonly property Item approvalText: textCard.approvalColumn
    // The tallest the card has been since it opened: the plate window keeps
    // that room, so a new line never moves the window's origin.
    property real cardReach: 0
    readonly property real cardHeight: cardShown ? textCard.height : 0
    onCardHeightChanged: if (cardHeight > cardReach) cardReach = cardHeight

    readonly property string orbPhase: micMuted ? "muting" : phase
    readonly property bool active: Session.canClose(state)
    // The capsule stands beside an orb a pointer can use, never over the
    // console, whose own Stop serves there.
    readonly property bool capsuleAllowed: active && !hidden && !covered
    // Stop shows while work can be stopped, and while Skydive works.
    // A held request's Cancel answers what Stop would, so Stop steps aside.
    // Whether work can be stopped waits out the look's `lines.settle` as
    // the card's shape does, so a phase too short for a card neither hides
    // nor shows the drawn Stop; a held request and a fault take it at once,
    // as they take the card. The Stop key reads Session.canStop itself
    // (Service.qml), at once.
    readonly property bool canStopLive: Session.offersStop(state)
    property bool canStopHeld: false
    // Whether nothing else keeps Stop away. Whether work can be stopped
    // settles only while Stop could draw: while something else hides it,
    // the held value follows the live one, so it is current when that
    // lifts, as after a Stop that ended a held request. The handler reads the state itself, never
    // canStopLive, which may not have taken the same state yet.
    readonly property bool stopAllowed: capsuleAllowed && hold === null && state.fault.kind === "none"
    onStopAllowedChanged: {
        stopSettle.stop();
        canStopHeld = Session.offersStop(state);
    }
    onCanStopLiveChanged: {
        // Send turns into Stop as the words go, with no gap between the two.
        if (!stopAllowed || sendDrawn && canStopLive) canStopHeld = canStopLive;
        if (canStopLive === canStopHeld) stopSettle.stop(); else stopSettle.restart();
    }
    Timer {
        id: stopSettle
        interval: root.look.lines.settle
        onTriggered: root.canStopHeld = root.canStopLive
    }
    readonly property bool stopShown: stopAllowed && canStopHeld
    // Send takes Stop's place while sound without a pause holds the words
    // back (Session.canSend). It fades in once and out once.
    readonly property bool sendWanted: stopAllowed && !stopShown && Session.canSend(state)
    property real sendOpacity: sendWanted ? 1 : 0
    Behavior on sendOpacity { NumberAnimation { duration: root.look.icon.fade; easing.type: root.look.icon.easing } }
    readonly property bool sendDrawn: stopAllowed && !stopShown && sendOpacity > 0
    readonly property bool actionShown: stopShown || sendDrawn
    // The pointer rests on the orb, the bridge, the icon capsule or an icon;
    // More stays `icon.hold` after it leaves them all. Qt delivers a
    // hover only to the topmost item with a HoverHandler under the
    // pointer: a handler on an item stacked over a sibling takes the
    // hover from the sibling's, whatever its `blocking`, while one on a
    // child leaves its parent's hovered (qmltestrunner run, Qt 6.12.0).
    readonly property bool pointerOver: orbHover.hovered || bridgeHover.hovered || pillHover.hovered
        || stop.near || more.near
    onPointerOverChanged: if (pointerOver) iconHold.stop(); else iconHold.restart()
    // Whether More stood when the menu opened. The menu's own window takes
    // the pointer from all of them, so the open menu keeps the More it
    // opened beside; one opened on the card alone brings none.
    property bool menuHoldsIcons: false
    readonly property bool iconsWanted: capsuleAllowed && !skydiving && (pointerOver || iconHold.running || menuOpened && menuHoldsIcons)
    property real iconOpacity: iconsWanted ? 1 : 0
    Behavior on iconOpacity { NumberAnimation { duration: root.look.icon.fade; easing.type: root.look.icon.easing } }
    readonly property bool iconsShown: capsuleAllowed && iconOpacity > 0
    readonly property bool pillShown: actionShown || iconsShown
    // More's menu: the bar menu's entries (WidgetView.menuEntries).
    readonly property var menuEntries: View.menuEntries(microphoneMute, voiceMuted, state)
    readonly property bool menuOpened: menuUi.item !== null && menuUi.item.opened
    // The open menu's entries, which scripts/smoke/rows/jarvis-bubble.sh
    // reads, [] while it is closed.
    readonly property var menuTexts: menuUi.item === null ? [] : menuUi.item.texts
    readonly property var textItems: textCard.textItems
    // The input items in this layer, and those on the plates, which the
    // host lends the plate layer (LayerHost.qml); while the plates still
    // draw in this layer, its input holds theirs too.
    readonly property var inputItems: (!wanted || !visible || skydiving || showBlank ? [] : (active && !hidden ? [orbHit] : [])
        .concat(active && iconsShown ? [bridge] : []))
        .concat(plateRoot.parent === root ? plateInputItems : [])
    readonly property var plateInputItems: !wanted || !visible || showBlank ? []
        : skydiving && hold === null ? (stopShown ? [iconPress] : [])
        : (active && pillShown ? [iconPress] : [])
        .concat(active && !skydiving ? textItems.filter(item => root.drawn(item)) : [])
        .concat(hold === null ? [] : textCard.answerItems)
        // A fault behind the muted microphone's look keeps its link.
        .concat(!active ? textCard.textItems.filter(item => item instanceof LinkText && root.drawn(item) && item.linked) : [])
    // The host uses these bounds to map the plates in their own layer.
    // Derive them from the same local conditions as the plates, since
    // Item.visible reads effective visibility (QQuickItem::isVisible) and
    // Quickshell hides the parent content item along with its window.
    readonly property Item plateLayer: plateRoot
    readonly property bool plateMenuRequested: menuUi.active && menuUi.parent === plateBox
    readonly property bool platesShown: cardShown || pillShown || plateMenuRequested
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
        // never resizes the window; a screen task's line, which may run
        // wider, for that task.
        // The near edge follows the card, including over the console's
        // message box.
        if (cardShown) {
            const reach = Math.max(textCard.height, cardReach);
            const wide = Math.max(overlay.promptWidth + 2 * overlay.card.paddingX, textCard.width);
            const top = atTop ? overlay.orbCentre + overlay.cardGap
                : Math.min(textCard.y + textCard.height - reach, overlay.orbCentre - overlay.cardGap - reach);
            const bottom = atTop ? Math.max(textCard.y + reach, overlay.orbCentre + overlay.cardGap + reach)
                : overMessageBox ? textCard.y + textCard.height : overlay.orbCentre - overlay.cardGap;
            boxes.push(Qt.rect(Math.round(overlay.centre - wide / 2), top, wide, bottom - top));
        }
        if (pillShown || capsuleAllowed && cardShown)
            boxes.push(Qt.rect(iconPill.x, iconPill.stopTop, iconPill.width, iconPill.fullHeight));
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

    // The microphone line's link: Sound opens in System Settings, which
    // owns the device controls; openPage opens plugin settings.
    function openInputPage(page, tab) {
        if (service === null || service.shell === null) return;
        const shell = service.shell;
        if (page !== "vgs.sound") {
            shell.surfaces.openPage(page, tab);
            return;
        }
        const reply = shell.run.detached(["vgshell", "ipc", "call", "shell", "summon", "window", "vgs.system", '{"pane":"vgs.sound"}']);
        if (reply !== "ok") console.warn("jarvis: open Sound " + reply);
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
    // its Jarvis menu entry, whose intent it sends and whose label its
    // tooltip reads, with no key: the overlay shows no key hints, which
    // Settings holds. An inline component does not share this file's scope
    // (https://doc.qt.io/qt-6/qtqml-documents-definetypes.html#inline-components),
    // so each takes the look. Its instances read
    // as type RowButton, not IconButton (qml-unit run, Qt 6.12.0), which
    // scripts/smoke/rows/jarvis-bubble.sh names.
    component RowButton: IconButton {
        id: rowButton
        required property var look
        required property var entry
        // The size of the shell's other icon buttons, glyph included
        // (Tokens.js size.control.sm, button.size.sm.icon).
        size: "sm"
        label: entry.label
        // The capsule stands top to bottom, so a tooltip opens beside it.
        tooltipSide: "right"
        restColor: look.icon.rest
        activeColor: look.icon.active
        onColor: look.icon.on
        ringColor: look.icon.ring
        disabledReason: entry.disabledReason || ""
        // The button takes the press over the capsule's drawn rim too, and
        // as far again away from the orb, except where the other button
        // stands. The box and what it draws keep their place. Qt delivers
        // past the box only as far as a handler's margin reaches (BarItem).
        readonly property real rim: look.plate.pill.padding
        property bool openAbove: true
        property bool openBelow: true
        containmentMask: QtObject {
            function contains(point: point): bool {
                return point.x >= -rowButton.rim && point.x < rowButton.width + 2 * rowButton.rim
                    && point.y >= (rowButton.openAbove ? -2 * rowButton.rim : 0)
                    && point.y < rowButton.height + (rowButton.openBelow ? 2 * rowButton.rim : 0);
            }
        }
        // Qt keeps one margin for every side, so the hand also reaches a rim
        // past the capsule toward the orb, over the bridge's end, and takes
        // the hover from it there: the row counts it as its own.
        readonly property bool near: hovered || hand.hovered
        PointerCursor {
            id: hand
            margin: 2 * rowButton.rim
        }
        // The buttons fill the capsule but for its rim, and a button keeps
        // a press it does not take from the item under it.
        // pointer-cursor-exempt: a right click on a button
        // keyboard-path: the bar widget's menu holds the same entries
        TapHandler {
            acceptedButtons: Qt.RightButton
            enabled: root.wanted && root.active
            onTapped: eventPoint => root.openMenu(plateBox, parent.mapToItem(plateBox, eventPoint.position))
        }
    }

    visible: shown && (closing ? lastPlacement !== null : hold === null || placed)
    Component.onCompleted: if (service !== null) service.attachBubble(root)
    Component.onDestruction: {
        finishShow("refused: screen=removed");
        withdrawQuestion(drawnQuestion);
        if (service !== null) service.detachBubble(root);
    }

    // The accent stays on the target. Its contrasting ink edges it against
    // an application of either brightness. Neither outline takes input.
    Repeater {
        model: root.showMarks
        delegate: Rectangle {
            required property var modelData
            objectName: "showMark"
            x: modelData.x
            y: modelData.y
            width: modelData.w
            height: modelData.h
            color: root.look.answer.clear
            border.color: root.look.answer.tinted.ink
            border.width: root.look.layout.gap / 2
            Rectangle {
                anchors.fill: parent
                anchors.margins: parent.border.width / 2
                color: root.look.answer.clear
                border.color: root.look.palette.accent
                border.width: parent.border.width
            }
        }
    }

    // The orb's box: the orb's drawn square around the fixed centre,
    // as wide as the look's layout. Everything else stands from it.
    Item {
        id: overlay
        visible: !root.showBlank
        // The box scripts/smoke/rows/jarvis-bubble.sh places.
        objectName: "overlay"
        readonly property real centre: width / 2
        readonly property real orbMiddle: centre
        readonly property real orbCentre: root.orbRadius
        // The plates' layout and glass-off standard surface; the glass
        // itself is the shared material's.
        readonly property var card: root.look.plate.card
        // The card's edge nearest the orb stands the plates' gap past the
        // orb's drawn radius or the capsule's reach on the card's side,
        // whichever is more, so More's hover never reaches the card.
        // While the console covers the orb's place no capsule shows, so the
        // card stands the gap past the drawn orb alone; while Skydive works
        // the capsule holds Stop alone.
        readonly property real capsuleRoom: root.covered ? 0 : iconPill.halfStop
            + (root.atTop && !root.skydiving ? iconPill.step : 0)
        readonly property real cardGap: Math.max(root.orbRadius, capsuleRoom) + root.look.plate.gap
        readonly property real cardEdge: root.atTop ? orbCentre + cardGap
            : root.overMessageBox ? Math.min(orbCentre - cardGap,
                root.messageBoxTop - root.look.plate.gap - y)
            : orbCentre - cardGap
        // The card's text column: the look's prompt width, held inside the
        // layer, so a narrow screen reflows it.
        readonly property real promptWidth: Math.min(root.look.layout.prompt, Math.max(0, width - 2 * card.paddingX))
        // A screen task's line: as wide as the layer leaves inside its
        // margin, so a larger text size widens it before its name gives way.
        readonly property real lineWidth: Math.max(promptWidth, root.width - 2 * root.look.layout.margin - 2 * card.paddingX)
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
            x: Math.round(overlay.orbMiddle - width / 2)
            y: Math.round(overlay.orbCentre - height / 2)
            phase: root.orbPhase
            style: root.orbStyle
            capture: root.levels.capture || 0
            playback: root.levels.playback || 0
            visible: !root.hidden
            active: root.shown && visible
        }

        // The orb's input square while the overlay is active: the look's hit
        // square, never wider than the orb's drawn disc, so a orb over
        // the console takes only its own square. A press on it opens More's
        // menu at the press, the way touch and a pen reach it, or on a fault
        // the console's Problems list.
        Item {
            id: orbHit
            objectName: "orbHit"
            visible: root.active && !root.hidden
            width: Math.min(root.look.layout.hit, 2 * root.orbRadius)
            height: width
            x: overlay.orbMiddle - width / 2
            y: overlay.orbCentre - height / 2
            HoverHandler { id: orbHover }
            PointerCursor {}
            // The orb's state in words for a screen reader. A pointer that
            // rests on it shows the same words in the card (orbPointed); the
            // passive overlay takes no keys (D026), so the orb takes no focus
            // and needs no focus stop.
            Accessible.role: Accessible.Button
            Accessible.name: root.orbName
            // keyboard-path: More's menu holds the bar menu's entries, which the bar widget's menu and the Jarvis shortcuts reach; the Console key opens History's Problems filter
            TapHandler {
                acceptedButtons: Qt.LeftButton
                // On a fault the press opens the console's Problems list,
                // where the fault's words and its causes stand; More and a
                // right click still give the menu.
                onTapped: eventPoint => {
                    if (root.phase === "error" && root.service !== null) root.service.summonProblems();
                    else root.openMenu(overlay, orbHit.mapToItem(overlay, eventPoint.position));
                }
            }
            // keyboard-path: the bar widget's menu holds the same entries
            TapHandler {
                acceptedButtons: Qt.RightButton
                enabled: root.wanted && !root.skydiving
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
            // The bridge and capsule can extend below the orb's box.
            // Each takes right clicks over its own bounds, using the
            // coordinates of the window that received the press.
            // pointer-cursor-exempt: a right click on the hover bridge
            // keyboard-path: the bar widget's menu holds the same entries
            TapHandler {
                acceptedButtons: Qt.RightButton
                enabled: root.wanted
                onTapped: eventPoint => root.openMenu(overlay, bridge.mapToItem(overlay, eventPoint.position))
            }
        }

        Timer { id: iconHold; interval: root.look.icon.hold }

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
        visible: root.visible && !root.showBlank

        Item {
            id: plateBox
            x: overlay.x
            y: overlay.y
            width: overlay.width
            height: overlay.height

            // The one box: the line nearest the orb and the body beyond it,
            // from the edge that clears the orb and its capsule.
            OverlayCard {
                id: textCard
                objectName: "overlayCard"
                look: root.look
                content: root.card
                open: root.cardShown
                atTop: root.atTop
                maxWidth: overlay.promptWidth
                lineMaxWidth: overlay.lineWidth
                // From the box's near edge to the layer's far margin.
                room: root.atTop ? root.height - root.look.layout.margin - (overlay.y + overlay.cardEdge)
                    : overlay.y + overlay.cardEdge - root.look.layout.margin
                hold: root.hold
                answerReady: root.approvalPresented && hold?.played === true && hold.shownAt !== null && hold.since === null
                holdLeft: root.holdLeft
                holdStep: root.holdStep
                unavailableReason: root.approvalUnavailable ? root.unavailableReason : ""
                // The muted words reach the box only once its settled card
                // shows them, so none are revealed while the card waits out
                // `lines.settle` unseen, and leave the moment they may no
                // longer show, as when the orb hides.
                answerText: root.card.body.kind === "answer" ? root.answerShown : ""
                displayAnswer: answerText !== "" ? root.displayAnswer : null
                visible: root.cardShown && textCard.drawn
                x: Math.round(overlay.centre - width / 2)
                y: root.atTop ? overlay.cardEdge : overlay.cardEdge - height
                onCancelled: if (root.service !== null) root.service.cancelApproval(root.displayedHold, "button")
                onConfirmed: if (root.service !== null) root.service.confirmApproval(root.displayedHold, "button")
                onAlwaysToggled: checked => { if (root.service !== null) root.service.alwaysApproval(root.displayedHold, checked); }
                onPageActivated: (page, tab) => { if (root.service !== null && root.service.shell !== null) root.service.shell.surfaces.openPage(page, tab); }
                onInputPageActivated: (page, tab) => root.openInputPage(page, tab)
                onMenuRequested: at => { if (root.active) root.openMenu(plateBox, textCard.mapToItem(plateBox, at.x, at.y)); }
            }

            // The capsule beside the orb on its right: Stop while work
            // can be stopped or Send in its place, More while the pointer
            // rests on the orb. The plate shows and goes at once; More fades.
            GlassSurface {
                id: iconPill
                objectName: "iconPill"
                readonly property var pad: root.look.plate.pill
                // The capsule's height with both buttons, the place the card
                // and the plate window keep for it.
                readonly property real halfStop: stop.height / 2 + pad.padding
                readonly property real step: stop.height
                readonly property real stopTop: Math.round(overlay.orbCentre - halfStop)
                readonly property real fullHeight: step + more.height + 2 * pad.padding
                x: overlay.orbMiddle + root.orbRadius + root.look.plate.gap
                y: stopTop + (root.actionShown ? 0 : step)
                width: more.width + 2 * pad.padding
                height: (root.actionShown && root.iconsShown ? fullHeight : 2 * halfStop)
                visible: root.pillShown
                opacity: root.stopShown || root.iconsShown ? 1 : root.sendOpacity
                surface: "jarvis"
                paced: true
                // The capsule keeps the still thin rim: only a box that
                // brings something draws the moving edge light.
                edgeShown: false
                standard: ({ background: overlay.card.base, border: overlay.card.border, radius: root.look.plate.pill.radius })
                // The pointer between two icons still rests on the row.
                HoverHandler { id: pillHover }
                // The layer already limits Skydive's input to Stop.
                // pointer-cursor-exempt: a right click on the capsule behind the buttons
                // keyboard-path: the bar widget's menu holds the same entries
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    enabled: root.wanted && root.active
                    onTapped: eventPoint => root.openMenu(plateBox, iconPill.mapToItem(plateBox, eventPoint.position))
                }
            }

            // Where the capsule's buttons take the pointer, for the layer's
            // input region (RowButton's containmentMask).
            Item {
                id: iconPress
                objectName: "iconPress"
                readonly property real rim: iconPill.pad.padding
                visible: root.pillShown
                x: iconPill.x
                y: iconPill.y - rim
                width: iconPill.width + rim
                height: iconPill.height + 2 * rim
            }

            // Both targets stay in place even before Qt polishes a newly
            // visible row. Only the glass behind them changes size.
            Item {
                x: iconPill.x + iconPill.pad.padding
                y: iconPill.stopTop + iconPill.pad.padding
                width: more.width
                height: iconPill.step + more.height
                visible: root.pillShown
                RowButton {
                    id: stop
                    objectName: "orbStop"
                    visible: root.actionShown
                    openBelow: !root.iconsShown
                    opacity: root.stopShown ? 1 : root.sendOpacity
                    look: root.look
                    entry: root.sendDrawn ? View.SEND : View.STOP
                    iconName: entry.icon
                    onClicked: root.runEntry(entry)
                }
                RowButton {
                    id: more
                    y: iconPill.step
                    objectName: "orbMore"
                    visible: root.iconsShown
                    openAbove: !root.actionShown
                    opacity: root.iconOpacity
                    look: root.look
                    entry: View.MORE
                    iconName: entry.icon
                    onClicked: {
                        const anchor = more.mapToItem(plateBox, more.width, more.height);
                        root.openMenu(plateBox, anchor);
                    }
                }
            }
        }
    }
}
