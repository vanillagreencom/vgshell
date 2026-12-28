import QtQuick
import Quickshell
import qs.Commons
import qs.Ui
import "Appearance.js" as Appearance
import "Session.js" as Session
import "WidgetView.js" as View
import "AccountProviders.js" as Providers

// Jarvis's overlay at the bottom centre of the focused screen: the orb in
// the style the Orb style setting names and the look of the Session's
// phase, its icon row beside the orb, a fault or the microphone's mute
// under it, the held request in place of that line, and Jarvis's words
// above the orb while its voice is muted. The orb alone shows the state:
// no state name stands under it, and its name shows only on a deliberate
// hover over the orb's middle, on a capsule over the orb that takes no
// room. Opening moves the overlay once, up into its place, and closing
// once, back down, drawn whole, before it hides. It draws in the plugin's
// own look (Appearance.js). Nothing stands behind the orb: each style
// draws its own disc. The icon row stands on a capsule beside it, and the
// words and the line or the held request each on a card that hugs its
// lines. Each is a plate of the shared glass (the Glass page's Jarvis row), its
// edge light paced, since a fault can stay up all day. No plate's box
// enters another's:
// the look's `plate.gap` parts them, so each draws as glass
// (GlassSurface.overContent). A passive layer takes clicks only on
// `inputItems` (D026).
//
// While the overlay is active (listening, thinking, acting, speaking, a
// held request or a fault) the orb takes the pointer on the look's hit
// square over its centre, and each line of text and answer while it
// shows. The icon row shows only while the pointer rests there, fading
// over the look's `icon.fade`; the bridge, one rectangle from inside the
// hit square to the capsule's far edge, and the look's `icon.hold` keep it
// shown on the way to an icon, and a menu opened while it shows keeps it
// until the menu closes. A right click on any of them opens the
// size and visibility menu at the click. A conversation at rest keeps its icon row
// reachable. An unavailable service takes no pointer.
Item {
    id: root
    property var screen: null
    property var service: null
    readonly property var look: Theme.appearance(Appearance.TOKENS, Appearance.LIGHT, { surface: "jarvis", clear: Appearance.CLEAR })
    readonly property var host: QsWindow.window
    // The Orb style setting, the name of the orb's shader; "" before the
    // service has a shell, when the overlay is not shown.
    readonly property string orbStyle: service === null || service.shell === null ? "" : service.shell.settings.orbStyle
    readonly property var state: service === null ? null : service.sessionState
    readonly property string phase: state === null ? "down" : Session.phaseOf(state)
    readonly property real orbSize: state !== null && state.orbSize.kind === "small" ? look.orb.smallSize : look.orb.size
    readonly property bool hidden: state !== null && state.visibility.kind === "hidden"
    // The service wants the overlay on this screen. The menu holds it: qs.Ui's
    // Menu closes when the item it opened from hides.
    readonly property bool wanted: service !== null && screen !== null
        && service.bubbleWanted && service.callPlaced && (menuOpened || screen.name === service.focusedOutput)
    // The open and the close: 1 at rest, 0 the look's `orb.rise` under it.
    // It follows `restTarget` over the look's `orb.move` and `moveEasing`,
    // from where it stood when the target changed, by the frames drawn since
    // that change. While it falls after a close the overlay still draws whole
    // as it sinks, but presents nothing and takes no pointer; it hides at
    // 0. The open and the close draw the orb whole on every frame: a fading
    // orb lets the window show through its disc, which then reads as two
    // halves over a half-light window.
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
    }
    readonly property bool overlayFits: overlay.width > 0 && overlay.height > 0 && overlay.x >= 0 && overlay.y >= 0
        && overlay.width <= width && overlay.height + look.layout.bottom <= height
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
    readonly property bool orbFits: orb.width >= voice.width
    // LayerHost samples draw eligibility at polish, before presentation
    // has been acknowledged for the frame.
    readonly property bool captureIndicatorDrawn: wanted && visible && overlayFits && !hidden && orb.visible && orbFits
    readonly property bool capturePresented: presented && !hidden && orb.visible && orbFits
    readonly property var liveHold: state !== null && state.approval.kind === "held" ? state.approval : null
    // A new card can arrive while an orb already stands beside the console.
    // Keep that orb in place until the card's own geometry is known. A card
    // replacing another card never borrows its predecessor's presentation.
    readonly property var waitingPlacement: wanted && !placed && liveHold !== null
        && lastPlacement !== null && !lastPlacement.held && lastPlacement.gen === state.gen ? lastPlacement : null
    readonly property var hold: waitingPlacement === null ? liveHold : null
    // Judge the centred bottom box, not the fitted box: moving beside the
    // Console or wrapping a line there must not change this decision.
    // Both boxes are in this layer's coordinates (Service.consoleBox).
    readonly property real bottomWidth: Math.min(look.layout.width, Math.max(0, width - 2 * look.layout.margin))
    readonly property real bottomInset: Math.round((1 - look.orb.reach) * orbSize / 2)
    readonly property real bottomRowTop: words.count > 0 ? words.y + words.height + look.plate.card.paddingY + look.plate.gap : 0
    readonly property real bottomRowEnd: bottomRowTop + Math.max(orbSize - 2 * bottomInset, iconPill.height)
    readonly property real bottomBelow: hidden ? look.plate.card.paddingY
        : bottomRowEnd + look.plate.gap + look.plate.card.paddingY
    readonly property real bottomHeight: hold !== null ? overlay.height
        : Math.max(hidden ? 0 : bottomRowEnd, stateShown ? bottomBelow + bottomMeasure.height + look.plate.card.paddingY : 0)
    // A card's side inset on a side BOX_WIDTH wide whose widest word is
    // WIDEST: the look's padding where that word fits inside it, so the
    // lines break only at spaces; on a narrower side, as much less as the
    // word needs, down to the glass's rim plus what the rounded corner
    // takes from the first line's edge, past which the text would meet the
    // rim (design-system.md § Glass plates over wallpaper).
    readonly property real cardInsetFloor: {
        const r = look.plate.card.radius, rise = Math.max(0, r - look.plate.card.paddingY);
        return Math.ceil(wordsCard.rimWidth + r - Math.sqrt(r * r - rise * rise));
    }
    function cardInset(boxWidth, widest) {
        return Math.max(cardInsetFloor, Math.min(look.plate.card.paddingX, Math.floor((boxWidth - widest) / 2)));
    }
    readonly property real stateWidest: Math.max(stateWidestWord.implicitWidth, bodyWidestWord.implicitWidth)
    readonly property var consoleBox: service === null ? null : service.consoleBox
    readonly property bool overConsole: consoleBox !== null && screen !== null
        && consoleBox.output === screen.name
        && consoleBox.y + consoleBox.height > height - look.layout.bottom - bottomHeight
        && consoleBox.y < height - look.layout.bottom
        && consoleBox.x < (width + bottomWidth) / 2 && consoleBox.x + consoleBox.width > (width - bottomWidth) / 2
    // The roomier side needs a margin at the console and both overlay
    // margins before it can hold an orb as wide as its button. A held
    // request or a console that leaves less room uses the centred top.
    readonly property real leftRoom: overConsole ? Math.max(0, Math.min(width, consoleBox.x)) : 0
    readonly property real rightRoom: overConsole ? Math.max(0, Math.min(width, width - consoleBox.x - consoleBox.width)) : 0
    readonly property bool besideConsole: hold === null && overConsole
        && Math.max(leftRoom, rightRoom) >= voice.width + 3 * look.layout.margin
    readonly property rect placementRoom: {
        if (!besideConsole) return Qt.rect(0, 0, width, height);
        return leftRoom >= rightRoom
            ? Qt.rect(0, 0, leftRoom - look.layout.margin, height)
            : Qt.rect(width - rightRoom + look.layout.margin, 0, rightRoom - look.layout.margin, height);
    }
    // The current hold's placement is known: the service's last finished
    // read answers this hold. Until then the request neither draws nor
    // acknowledges a frame, so its first drawn frame is the placed one.
    readonly property bool placed: service !== null && service.consoleKey === service.placementKey
    property var displayedHold: null
    property var approvalFrames: []
    // Keep just the coordinates of the last drawn scene for its exit.
    // Cleanup can clear the card or restore the full orb size immediately.
    readonly property var currentPlacement: !wanted || !visible || !placed ? null : ({
        held: hold !== null, gen: state === null ? -1 : state.gen,
        top: overlay.state === "top", x: overlay.x, width: overlay.width, height: overlay.height,
        orbX: orb.x, orbY: orb.y, orbSize: orb.width })
    property var polishedPlacement: null
    property var synchronizedPlacement: null
    property var synchronizedHold: null
    property var lastPlacement: null
    readonly property var retainedPlacement: closing ? lastPlacement : waitingPlacement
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
    // in its scrolled region, which the pointer reaches.
    readonly property bool approvalWhole: hold !== null && approvalText.text === hold.text
        && approvalText.height >= approvalText.implicitHeight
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
    readonly property var microphoneMute: service === null ? null : View.microphoneMuted(service.microphoneMute)
    readonly property bool micMuted: microphoneMute === true
    readonly property bool voiceMuted: state !== null && state.voiceMute.kind === "on"
    // A fault reads as the bar says it: what went wrong, then what to do.
    // A restart after a failed turn reads the same way while the orb shows.
    readonly property var fault: phase === "error" ? View.faultText(state.fault, state.engine.kind,
        service.shell === null ? null : Providers.cloudVoice(service.shell.settings.voiceProvider))
        : state === null || hidden ? null : View.restartLine(state.restart, state.conversation.kind !== "ended")
    // The line under the orb: what keeps Jarvis from hearing or answering,
    // never the state's name.
    readonly property string stateText: state === null ? "" : !hidden && state.forwardWait.kind === "waiting" ? View.FORWARD_WAIT_TEXT
        : hidden && fault !== null ? fault.title : micMuted ? "Microphone muted"
        : fault !== null ? fault.title : ""
    readonly property var levels: service === null || service.shell === null ? {}
        : service.shell.status.values.level || {}
    readonly property var caption: service === null || service.shell === null ? null
        : service.shell.status.values.transcript || null
    // Jarvis's words for this conversation, shown only while its voice is
    // muted. The caption is the conversation's latest line, the user's or
    // Jarvis's; only Jarvis's draws, so the user's words clear it. The
    // status keeps an ended conversation's caption until the next one.
    // A held request shows its own question in their place.
    readonly property string words: state === null || hidden || !voiceMuted || root.hold !== null ? ""
        : caption !== null && caption.role === "assistant" && caption.gen === state.gen ? caption.text : ""
    readonly property var shortcutKeys: service === null ? null : service.effectiveKeys
    readonly property string orbPhase: micMuted ? "muting" : phase
    readonly property bool active: Session.canClose(state)
    // The pointer rests on the shown name, the orb, the bridge, the icon capsule or an icon;
    // the icons stay `icon.hold` after it leaves them all. Qt delivers a
    // hover only to the topmost item with a HoverHandler under the
    // pointer: a handler on an item stacked over a sibling takes the
    // hover from the sibling's, whatever its `blocking`, while one on a
    // child leaves its parent's hovered (qmltestrunner run, Qt 6.12.0).
    // So the orb's middle is a child of its hit square, each sibling laid
    // over the square, the name and the bridge, counts here itself, and
    // the shown name stands over the bridge, which its ends reach.
    readonly property bool pointerOver: plateHover.hovered || orbHover.hovered || bridgeHover.hovered || pillHover.hovered
        || mic.hovered || voice.hovered || stop.hovered || closeButton.hovered || more.hovered
    onPointerOverChanged: if (pointerOver) iconHold.stop(); else iconHold.restart()
    // Whether the icon row stood when the menu opened. The menu's own window
    // takes the pointer from all of them, so the open menu keeps the row it
    // opened beside; one opened on a card alone brings no row.
    property bool menuHoldsIcons: false
    readonly property bool iconsWanted: !hidden && active && (pointerOver || iconHold.running || menuOpened && menuHoldsIcons)
    property real iconOpacity: iconsWanted ? 1 : 0
    Behavior on iconOpacity { NumberAnimation { duration: root.look.icon.fade; easing.type: root.look.icon.easing } }
    readonly property bool iconsShown: !hidden && iconOpacity > 0
    readonly property var muteEntries: View.muteEntries(microphoneMute, voiceMuted)
    readonly property var menuEntries: View.presentationEntries(state)
    readonly property bool menuOpened: menuUi.item !== null && menuUi.item.opened
    // The open menu's entries, which scripts/smoke/rows/jarvis-bubble.sh
    // reads, [] while it is closed.
    readonly property var menuTexts: menuUi.item === null ? [] : menuUi.item.texts
    readonly property var textItems: [words, stateLine, silenceLine, faultAction, viewLog, sendFault, question, fullPath, payloadArea]
    // The input items in this layer, and those on the plates, which the
    // host lends the plate layer (LayerHost.qml); while the plates still
    // draw in this layer, its input holds theirs too.
    readonly property var inputItems: (!wanted || !visible ? [] : (active && !hidden ? [orbHit] : [])
        .concat(active && iconsShown ? [bridge] : []))
        .concat(plateRoot.parent === root ? plateInputItems : [])
    readonly property var plateInputItems: !wanted || !visible ? [] : (active && iconsShown ? [iconPill] : [])
        .concat(active ? textItems.filter(item => root.drawn(item)) : [])
        .concat(hold === null || !approvalText.visible ? [] : [cancel, confirm].concat(alwaysRow.visible ? [alwaysRow] : []))
        // A fault behind the muted microphone's look keeps its link.
        .concat(!active && faultAction.visible && faultAction.linked ? [faultAction] : [])
    // The host uses these bounds to map the plates in their own layer.
    // Derive them from the same local conditions as the plates, since
    // Item.visible reads effective visibility (QQuickItem::isVisible) and
    // Quickshell hides the parent content item along with its window.
    readonly property Item plateLayer: plateRoot
    readonly property bool stateShown: hold === null && (!hidden || fault !== null)
        && (stateText !== "" || silenceLine.text !== "" || faultAction.text !== "")
    readonly property bool plateMenuRequested: menuUi.active && menuUi.parent === plateBox
    readonly property bool platesShown: words.count > 0 || iconsShown || hold !== null || stateShown || plateMenuRequested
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
    readonly property rect plateBounds: {
        const cards = [];
        const cardShown = hold !== null || stateShown;
        if (words.count > 0) cards.push(wordsCard);
        // While a card stands under an orb the pointer can use, the window
        // keeps the hidden capsule's place. The capsule stands higher than the
        // card, so adding it on a hover would move the window's origin: the
        // host shifts the plates inside the window at once, but the window
        // takes its new size only on the compositor's later configure
        // (Quickshell 0.3.1 wlr_layershell/surface.cpp, LayerSurface::commit
        // and zwlr_layer_surface_v1_configure), and the card jumps between.
        // A hidden orb or a closed conversation shows no capsule on a hover,
        // so there the window holds the card alone.
        if (iconsShown || active && !hidden && cardShown) cards.push(iconPill);
        if (cardShown) cards.push(textCard);
        let x = Infinity, y = Infinity, right = -Infinity, bottom = -Infinity;
        for (const card of cards) {
            x = Math.min(x, card.x - card.paintOutset);
            y = Math.min(y, card.y - card.paintOutset);
            right = Math.max(right, card.x + card.width + card.paintOutset);
            bottom = Math.max(bottom, card.y + card.height + card.paintOutset);
        }
        // A popup can outlive the capsule's hover and keeps its anchor
        // point inside this window until the popup closes.
        if (plateMenuRequested) {
            x = Math.min(x, plateMenuPoint.x);
            y = Math.min(y, plateMenuPoint.y);
            right = Math.max(right, plateMenuPoint.x + 1);
            bottom = Math.max(bottom, plateMenuPoint.y + 1);
        }
        if (overlay.clip) {
            x = Math.max(0, x);
            y = Math.max(0, y);
            right = Math.min(overlay.width, right);
            bottom = Math.min(overlay.height, bottom);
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
    function runEntry(entry) {
        if (service === null || entry.disabledReason) return;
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
    // The state's name on a deliberate hover over the orb's middle: one of
    // the four names of the approved design (VGS-2593), acting reading as
    // thinking. Another look shows a line of its own, a fault, the
    // microphone's mute or a held request, or nothing.
    readonly property var stateNames: ({ idle: "Ready", listening: "Listening", thinking: "Thinking", acting: "Thinking", speaking: "Speaking" })
    readonly property string stateName: stateNames[orbPhase] || ""
    // The pointer is on the orb's middle, or on the shown name, which it
    // may move onto without the name going (WCAG 2.2 SC 1.4.13); a hidden
    // capsule takes no hover.
    readonly property bool nameHovered: middleHover.hovered || plateHover.hovered
    // The pointer rested the look's `name.delay` there since it came and
    // since the overlay last opened or closed.
    property bool nameRested: false
    onNameHoveredChanged: {
        if (!nameHovered) {
            nameRested = false;
            nameDelay.stop();
        } else if (!nameRested) {
            nameDelay.restart();
        }
    }
    onWantedChanged: {
        nameRested = false;
        nameDelay.stop();
        if (!wanted && menuUi.item !== null) menuUi.item.close();
    }
    // Where the name may stand: the overlay at rest, not hidden, in a
    // state with a name. Outside it the shown name goes at once, with no
    // fade, so an open or a close starts with no label and the capsule
    // never draws a name the person did not rest on (VGS-2593 design).
    readonly property bool nameAllowed: wanted && rest === 1 && !hidden && stateName !== ""
    readonly property bool nameWanted: nameAllowed && nameHovered && nameRested
    property real nameOpacity: nameWanted ? 1 : 0
    Behavior on nameOpacity { NumberAnimation { duration: root.look.name.fade } }

    // One button of the icon row: the look's glyph and ring colours, and
    // its Jarvis menu entry, whose intent it sends and whose label it
    // reads, with the effective key, or the label alone with none. An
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

    // Text implicit sizes measure the un-fitted bottom column without
    // depending on the side's width (Quickshell 0.3.1 size and position:
    // https://quickshell.org/docs/v0.3.1/guide/size-position/).
    // The drawn controls still own their text and typography.
    Item {
        id: bottomMeasure
        visible: false
        width: Math.min(root.look.layout.line, Math.max(0, root.bottomWidth - 2 * root.cardInset(root.bottomWidth, root.stateWidest)))
        height: bottomTitle.implicitHeight
            + (stateBox.silenceShown ? root.look.layout.gap + bottomSilence.implicitHeight : 0)
            + (stateBox.actionShown ? root.look.layout.gap + bottomAction.implicitHeight : 0)
            + (stateBox.linksShown ? root.look.layout.gap + faultLinks.heightAt(width) : 0)
        Label {
            id: bottomTitle
            width: parent.width
            role: stateLine.role
            color: stateLine.color
            text: stateLine.text
            wrapMode: stateLine.wrapMode
        }
        LinkText {
            id: bottomSilence
            width: parent.width
            role: silenceLine.role
            color: silenceLine.color
            linkColor: silenceLine.linkColor
            text: silenceLine.text
            wrapMode: silenceLine.wrapMode
        }
        // Each card's words one to a line and never wrapped, so each label
        // is as wide as its widest word.
        Label {
            id: stateWidestWord
            role: stateLine.role
            textFormat: Text.PlainText
            text: root.stateText.trim().split(/\s+/).join("\n")
        }
        Label {
            id: bodyWidestWord
            role: "body"
            textFormat: Text.PlainText
            text: root.stateShown ? ((stateBox.silenceShown ? silenceLine.plain : "") + " "
                + (stateBox.actionShown ? faultAction.plain : "")).trim().split(/\s+/).join("\n") : ""
        }
        Label {
            id: wordsWidestWord
            role: "body"
            textFormat: Text.PlainText
            text: root.words.trim().split(/\s+/).join("\n")
        }
        LinkText {
            id: bottomAction
            width: parent.width
            role: faultAction.role
            color: faultAction.color
            linkColor: faultAction.linkColor
            text: faultAction.text
            wrapMode: faultAction.wrapMode
        }
    }

    Component.onDestruction: if (service !== null) service.detachBubble(root)

    Item {
        id: overlay
        // The box scripts/smoke/rows/jarvis-bubble.sh places.
        objectName: "overlay"
        readonly property real centre: width / 2
        readonly property real orbMiddle: orb.x + orb.width / 2
        readonly property real orbCentre: orb.y + orb.height / 2
        // The plates' layout and glass-off standard surface; the glass
        // itself is the shared material's.
        readonly property var card: root.look.plate.card
        // Where what the orb draws starts: the top, or the plates' gap under
        // the words' card.
        readonly property real rowTop: words.count > 0 ? words.y + words.height + card.paddingY + root.look.plate.gap : 0
        // The whole group stacked with the capsule under an orb fitted to
        // the full side: the orb's drawn height, the capsule and the state
        // card. It reads only sizes this box's width sets, never this box's
        // height or the chosen orb, which both follow the choice.
        readonly property real belowOrb: Math.min(root.orbSize, width)
        readonly property real belowExtent: rowTop + belowOrb - 2 * Math.round((1 - root.look.orb.reach) * belowOrb / 2)
            + root.look.plate.gap + iconPill.height
            + (root.stateShown ? root.look.plate.gap + 2 * card.paddingY + stateBox.measuredHeight : 0)
        // The height `presented` lets this box take above the layer's margin.
        readonly property real layerRoom: root.height - root.look.layout.bottom
        readonly property real rowRoom: width - iconPill.width - root.look.plate.gap
        // Choose the group arrangement before assigning any box. A row that
        // leaves the orb's normal hover target stays a row. A tighter side
        // stacks the capsule under the orb when the whole stack fits the
        // layer, or when the row would leave the orb narrower than one of
        // its icon buttons; otherwise the smaller row keeps the orb and the
        // cards on the output. A stack that then overflows the layer is not
        // presented. Hidden icons keep the same geometry, so entering the
        // orb cannot move it out from under the pointer.
        readonly property bool capsuleBelow: root.besideConsole
            && width < root.look.layout.hit + iconPill.width + root.look.plate.gap
            && (rowRoom < voice.width || belowExtent <= layerRoom)
        readonly property real orbRoom: root.besideConsole && !capsuleBelow ? rowRoom : width
        // The orb draws nothing in the outer `orbInset` of its canvas, a
        // whole number of pixels, so the plates stand that far inside it.
        readonly property real orbInset: Math.round((1 - root.look.orb.reach) * orb.width / 2)
        readonly property real orbEnd: orb.y + orb.height - orbInset
        readonly property real rowEnd: Math.max(orbEnd, iconPill.y + iconPill.height)
        // A taller capsule beside the orb reserves room above and below the
        // fitted orb so neither it nor the next card is clipped.
        readonly property real orbTop: rowTop - orbInset
            + (capsuleBelow ? 0 : Math.max(0, (iconPill.height - orb.height + 2 * orbInset) / 2))
        // The first line under the orb row: inside its card, the plates'
        // gap under both the orb and its capsule.
        readonly property real below: root.hidden ? card.paddingY
            : rowEnd + root.look.plate.gap + card.paddingY
        // The prompt's width, held inside this overlay's, which the layer
        // bounds, so a narrow screen reflows it.
        readonly property real promptWidth: Math.min(root.look.layout.prompt, Math.max(0, width - 2 * card.paddingX))
        // The state card's and the words card's side insets on this side.
        readonly property real stateInset: root.cardInset(width, root.stateWidest)
        readonly property real wordsInset: root.cardInset(width, wordsWidestWord.implicitWidth)
        width: root.retainedPlacement !== null ? root.retainedPlacement.width : Math.min(root.look.layout.width, Math.max(0, root.placementRoom.width - 2 * root.look.layout.margin))
        height: root.retainedPlacement !== null ? root.retainedPlacement.height : Math.max(root.hidden ? 0 : rowEnd,
            root.hold !== null ? approvalText.y + approvalText.measuredHeight + card.paddingY
            : root.stateShown ? stateBox.y + stateBox.measuredHeight + card.paddingY : 0)
        x: root.retainedPlacement !== null ? root.retainedPlacement.x : root.placementRoom.x + (root.placementRoom.width - width) / 2
        // Qt Quick clips descendants to this box, including overwide
        // words on a side too narrow for their natural size.
        // https://doc.qt.io/qt-6/qml-qtquick-item.html#clip-prop
        clip: root.besideConsole
        // The open's and the close's one move, in the margin of whichever
        // edge holds the box: a change of its y, which the layer's input
        // mask follows (OverlaySurface's regions watch each item's x, y,
        // width and height up its parents; a transform moves none of them
        // and would leave the mask where the move began).
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root.look.layout.bottom - (1 - root.rest) * root.look.orb.rise
        anchors.topMargin: root.look.layout.margin + (1 - root.rest) * root.look.orb.rise
        // AnchorChanges releases the bottom anchor as it sets the top one,
        // where two bindings could hold both for a moment and stretch the
        // overlay: https://doc.qt.io/qt-6/qml-qtquick-anchorchanges.html
        states: State {
            name: "top"
            when: root.retainedPlacement !== null ? root.retainedPlacement.top : root.overConsole && !root.besideConsole
            AnchorChanges { target: overlay; anchors.bottom: undefined; anchors.top: root.top }
        }

        // An open conversation at rest uses the look's idle pacing.
        ParticleOrb {
            id: orb
            look: root.look
            // On whole pixels, so each point draws on the pixel grid.
            x: root.retainedPlacement !== null ? root.retainedPlacement.orbX : Math.round((root.besideConsole ? overlay.orbRoom : overlay.width) / 2 - width / 2)
            y: root.retainedPlacement !== null ? root.retainedPlacement.orbY : overlay.orbTop
            width: root.retainedPlacement !== null ? root.retainedPlacement.orbSize : root.besideConsole ? Math.min(root.orbSize, overlay.orbRoom) : root.orbSize
            height: width
            phase: root.orbPhase
            style: root.orbStyle
            capture: root.levels.capture || 0
            playback: root.levels.playback || 0
            visible: !root.hidden
            active: root.shown && visible
        }


        // The orb's input square while the overlay is active.
        Item {
            id: orbHit
            objectName: "orbHit"
            visible: root.active && !root.hidden
            width: root.besideConsole ? Math.min(root.look.layout.hit, overlay.orbRoom) : root.look.layout.hit
            height: width
            x: overlay.orbMiddle - width / 2
            y: overlay.orbCentre - height / 2
            HoverHandler { id: orbHover }

            // The orb's middle: a pointer that rests there the look's
            // `name.delay` shows the state's name. As a child it leaves
            // the square's hover, and so the icon row, to the orb.
            Item {
                id: orbMiddle
                objectName: "orbMiddle"
                width: Math.min(root.look.name.middle, orbHit.width)
                height: width
                anchors.centerIn: parent
                HoverHandler { id: middleHover }
            }
        }

        Timer {
            id: nameDelay
            interval: root.look.name.delay
            onTriggered: root.nameRested = true
        }

        // The state's name on a capsule of the plates' glass over the orb,
        // centred across it and standing below the middle square,
        // so the pointer resting on the middle, whose arrow hangs below its
        // tip, does not cover it. It takes no layout space. The orb draws
        // under it in this window, so the capsule must draw solid: the
        // compositor cannot blur the orb through a translucent capsule.
        GlassSurface {
            id: namePlate
            objectName: "stateName"
            // Over the bridge, so the pointer on the name's ends keeps it.
            z: 1
            x: Math.round(overlay.orbMiddle - width / 2)
            y: Math.round(overlay.orbCentre + orbMiddle.height / 2)
            width: nameLine.implicitWidth + 2 * root.look.name.paddingX
            height: nameLine.implicitHeight + 2 * root.look.name.paddingY
            visible: root.nameAllowed && root.nameOpacity > 0
            opacity: root.nameOpacity
            surface: "jarvis"
            solidOnly: true
            standard: ({ background: overlay.card.base, border: overlay.card.border, radius: root.look.plate.full })
            HoverHandler { id: plateHover }
            Label {
                id: nameLine
                x: root.look.name.paddingX
                y: root.look.name.paddingY
                role: "label"
                color: root.look.ink.name
                text: root.stateName
                textFormat: Text.PlainText
            }
        }

        // The bridge follows the chosen edge from inside the hit square
        // to the capsule's near edge, where the capsule takes the pointer in
        // the plate layer, so the two layers' input regions never overlap.
        // Both arrangements keep one connected pointer route, including when
        // the hit square fits a narrow side.
        Item {
            id: bridge
            objectName: "iconBridge"
            opacity: root.iconOpacity
            visible: root.active && root.iconsShown
            x: overlay.capsuleBelow ? iconPill.x
                : overlay.orbMiddle + root.look.layout.bridge * orbHit.width / root.look.layout.hit
            y: overlay.capsuleBelow ? overlay.orbCentre + root.look.layout.bridge * orbHit.height / root.look.layout.hit
                : iconPill.y
            width: overlay.capsuleBelow ? iconPill.width : Math.max(0, iconPill.x - x)
            height: overlay.capsuleBelow ? Math.max(0, iconPill.y - y) : iconPill.height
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

        // The menu is built on the first right click and released once
        // closed, so an overlay at rest holds none.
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
            clip: overlay.clip

            // The words' card is as wide as the caption's column, so no word
            // moves its sides, and as tall as the lines shown, the newest at
            // its bottom: it follows a new line up as that line lifts the
            // others.
            GlassSurface {
                id: wordsCard
                objectName: "wordsCard"
                visible: words.count > 0
                x: Math.round(overlay.centre - width / 2)
                y: words.y + words.height - words.shownHeight
                    + (words.lineCount <= words.window ? words.lift : 0) - overlay.card.paddingY
                width: words.width + 2 * overlay.wordsInset
                height: words.y + words.height + overlay.card.paddingY - y
                surface: "jarvis"
                paced: true
                standard: ({ background: overlay.card.base, border: overlay.card.border, radius: overlay.card.radius })
            }

            Words {
                id: words
                window: root.look.words.lines
                stepDuration: root.look.words.step
                fadeDuration: root.look.words.fade
                liftDuration: root.look.words.lift
                newestInk: root.look.ink.words
                olderInk: root.look.ink.words
                newestOpacity: root.look.words.newest
                middleOpacity: root.look.words.middle
                oldestOpacity: root.look.words.oldest
                x: overlay.centre - width / 2
                y: overlay.card.paddingY
                width: Math.min(root.look.layout.prompt, Math.max(0, overlay.width - 2 * overlay.wordsInset))
                height: count > 0 ? implicitHeight : 0
                text: root.words
            }

            // The capsule follows the group's chosen edge and fades with its icons.
            GlassSurface {
                id: iconPill
                objectName: "iconPill"
                readonly property var pad: root.look.plate.pill
                readonly property real rest: orb.x + orb.width - overlay.orbInset + root.look.plate.gap
                x: overlay.capsuleBelow ? Math.round(overlay.centre - width / 2) : rest
                y: overlay.capsuleBelow ? overlay.orbEnd + root.look.plate.gap : Math.round(overlay.orbCentre - height / 2)
                width: voice.width + 2 * pad.paddingX
                height: icons.measuredHeight + 2 * pad.paddingY
                visible: root.iconsShown
                opacity: root.iconOpacity
                surface: "jarvis"
                paced: true
                standard: ({ background: overlay.card.base, border: overlay.card.border, radius: root.look.plate.full })
                // The pointer between two icons still rests on the row.
                HoverHandler { id: pillHover }
            }

            Column {
                id: icons
                readonly property bool stopShown: Session.canStop(root.state)
                readonly property bool closeShown: Session.canClose(root.state)
                readonly property real measuredHeight: root.columnExtent([voice, mic, stopShown ? stop : null, closeShown ? closeButton : null, more], spacing)
                x: iconPill.x + iconPill.pad.paddingX
                y: iconPill.y + iconPill.pad.paddingY
                opacity: root.iconOpacity
                visible: root.iconsShown
                RowButton {
                    id: voice
                    look: root.look
                    keys: root.shortcutKeys
                    entry: root.muteEntries[0]
                    iconName: root.voiceMuted ? "volume-x" : "volume-2"
                    checked: root.voiceMuted
                    onClicked: root.runEntry(entry)
                }
                RowButton {
                    id: mic
                    look: root.look
                    keys: root.shortcutKeys
                    entry: root.muteEntries[1]
                    iconName: root.micMuted ? "mic-off" : "mic"
                    checked: root.micMuted
                    onClicked: root.runEntry(entry)
                }
                RowButton {
                    id: stop
                    visible: icons.stopShown
                    look: root.look
                    keys: root.shortcutKeys
                    entry: View.STOP
                    iconName: entry.icon
                    onClicked: root.runEntry(entry)
                }
                RowButton {
                    id: closeButton
                    objectName: "closeJarvis"
                    visible: icons.closeShown
                    look: root.look
                    keys: root.shortcutKeys
                    entry: View.CLOSE
                    iconName: entry.icon
                    onClicked: root.runEntry(entry)
                }
                RowButton {
                    id: more
                    objectName: "orbMore"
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

            // The card under the orb hugs the state line, the fault's lines
            // or the held request's column. A link's wrapped width is its
            // column's.
            GlassSurface {
                id: textCard
                objectName: "textCard"
                readonly property Item column: root.hold !== null ? approvalText : stateBox
                readonly property real lines: root.hold !== null ? approvalText.width
                    : Math.min(stateBox.width, Math.max(stateLine.contentWidth,
                        stateBox.silenceShown ? silenceLine.implicitWidth : 0, stateBox.actionShown ? faultAction.implicitWidth : 0,
                        stateBox.linksShown ? faultLinks.width : 0))
                visible: root.hold !== null || root.stateShown
                x: Math.round(overlay.centre - width / 2)
                y: column.y - overlay.card.paddingY
                width: 2 * Math.ceil(lines / 2) + 2 * (root.hold !== null ? overlay.card.paddingX : overlay.stateInset)
                height: column.measuredHeight + 2 * overlay.card.paddingY
                surface: "jarvis"
                paced: true
                standard: ({ background: overlay.card.base, border: overlay.card.border, radius: overlay.card.radius })
            }

            Column {
                id: stateBox
                readonly property bool silenceShown: silenceLine.text !== ""
                readonly property bool actionShown: root.fault !== null
                readonly property bool linksShown: root.phase === "error" && root.fault !== null
                readonly property real measuredHeight: Math.max(0, root.columnExtent([
                    root.stateText !== "" ? stateLine : null, silenceShown ? silenceLine : null,
                    actionShown ? faultAction : null, linksShown ? faultLinks : null
                ], spacing) - spacing)
                x: overlay.centre - width / 2
                y: overlay.below
                width: Math.min(root.look.layout.line, Math.max(0, overlay.width - 2 * overlay.stateInset))
                visible: root.stateShown
                spacing: root.look.layout.gap
                Label {
                    id: stateLine
                    visible: text !== ""
                    width: parent.width
                    role: root.fault !== null ? "bodyStrong" : "label"
                    color: root.fault !== null ? root.look.ink.title : root.look.ink.state
                    text: root.stateText
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                }
                LinkText {
                    id: silenceLine
                    width: parent.width
                    visible: stateBox.silenceShown
                    role: "body"
                    color: root.look.ink.action
                    linkColor: root.look.ink.link
                    text: !root.hidden && root.state !== null && !root.micMuted ? View.inputLine(root.state.sound, root.state.engine.kind === "dictation") : ""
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
                // The fault's action, its page reference drawn as a link that
                // opens the page (design-system.md § Copy).
                LinkText {
                    id: faultAction
                    width: parent.width
                    visible: stateBox.actionShown
                    role: "body"
                    color: root.look.ink.action
                    linkColor: root.look.ink.link
                    text: root.fault === null ? "" : root.fault.action
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    onPageActivated: (page, tab) => {
                        if (root.service !== null && root.service.shell !== null) root.service.shell.surfaces.openPage(page, tab);
                    }
                }
                // An error's View log and Send to agent, the actions Local Sync
                // gives a failed job: the log's Jarvis lines, and the error as
                // a draft Agent Debug's chosen agent diagnoses.
                // Grid centres each link in its column when the side needs
                // two rows. https://doc.qt.io/qt-6/qml-qtquick-grid.html
                Grid {
                    id: faultLinks
                    readonly property real rowWidth: viewLog.implicitWidth + spacing + sendFault.implicitWidth
                    function heightAt(available) {
                        return rowWidth <= available ? viewLog.lineBox : viewLog.lineBox + spacing + sendFault.lineBox;
                    }
                    columns: rowWidth <= parent.width ? 2 : 1
                    horizontalItemAlignment: Grid.AlignHCenter
                    x: (parent.width - width) / 2
                    visible: stateBox.linksShown
                    spacing: root.look.layout.actions
                    LinkText {
                        id: viewLog
                        width: Math.min(implicitWidth, stateBox.width)
                        wrapMode: Text.Wrap
                        horizontalAlignment: Text.AlignHCenter
                        role: "body"
                        color: root.look.ink.action
                        linkColor: root.look.ink.link
                        text: "View log"
                        link: text
                        onActivated: if (root.service !== null) root.service.viewLog()
                    }
                    LinkText {
                        id: sendFault
                        width: Math.min(implicitWidth, stateBox.width)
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
            }

            Column {
                id: approvalText
                readonly property bool pathShown: fullPath.text !== ""
                readonly property bool payloadShown: payload.text !== ""
                readonly property bool alwaysShown: root.hold !== null && root.hold.grantable === true
                readonly property bool noteShown: root.approvalUnavailable || root.hold !== null && root.hold.pressNeeded === true
                readonly property var leading: [question, pathShown ? fullPath : null]
                readonly property var trailing: [alwaysShown ? alwaysRow : null, answerButtons, noteShown ? unavailableLine : null]
                readonly property real measuredHeight: Math.max(0, root.columnExtent(leading.concat(
                    [payloadShown ? payloadArea : null], trailing), spacing) - spacing)
                x: overlay.centre - width / 2
                y: overlay.below
                width: overlay.promptWidth
                visible: root.hold !== null
                spacing: root.look.layout.gap
                readonly property var prompt: View.approvalPrompt(root.hold)
                // Recombine the actual drawn labels for the existing frame
                // identity check; a missing path or detail cannot acknowledge.
                readonly property string text: height < measuredHeight ? "" : question.text + (prompt !== null && prompt.filePrompt ? "\n" + (fullPath.visible ? fullPath.text : "")
                    + (prompt.detail ? "\n" + (payload.visible ? payload.text : "") : "") : "")
                Label {
                    id: question
                    width: parent.width
                    role: "bodyStrong"
                    color: root.look.ink.question
                    text: approvalText.prompt === null ? "" : approvalText.prompt.question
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
                // under the orb, beside the column's other lines and the answers,
                // so a keyboard user, whom this passive layer gives no keys
                // (D026), reads every line Confirm confirms. A payload past that
                // room scrolls in the larger of the room and the look's
                // `layout.payload`, keeping the answers on the screen; it takes
                // the wheel and a touchpad swipe while the overlay takes the
                // pointer. On a layer shorter than that floor the column leaves
                // the layer, and `approvalWhole` holds the request unanswered.
                ScrollArea {
                    id: payloadArea
                    // The column's other lines and gaps: Column lays out only an
                    // item that is visible and whose width and height are not 0, with
                    // one spacing between each two it lays out
                    // (https://doc.qt.io/qt-6/qml-qtquick-column.html). The
                    // overlay keeps the margin to the layer's edge at its bottom,
                    // or at its top over the console.
                    readonly property real room: root.height - root.look.layout.bottom - overlay.below - overlay.card.paddingY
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
                // request, an external one and a release alike (D139). A hold
                // without a savable key shows no box.
                Item {
                    id: alwaysRow
                    objectName: "alwaysAllow"
                    readonly property bool checked: root.hold !== null && root.hold.always === true
                    readonly property bool forwarding: root.hold !== null && root.hold.tool === "fleet.forward"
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
                            text: root.hold === null || root.hold.label === undefined || root.hold.label === "" ? "Always allow"
                                : "Always allow: " + root.hold.label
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
}
