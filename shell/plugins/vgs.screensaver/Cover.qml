import QtQuick
import Quickshell.Io
import qs.Commons
import "ScreensaverLogic.js" as Logic

// One screen's screensaver. The core's cover host assigns `presentation`:
// while it is active this cover draws and runs its effect, on the desktop
// cover layer or held inside the lock, as one instance across both. On the
// desktop it takes the keyboard and pointer and ends on their first input;
// inside the lock the core's barrier takes them instead.
Item {
    id: root

    property var shell: null
    property var screen: null
    property var presentation: null
    readonly property string logoPath: Logic.fileUrlPath(Qt.resolvedUrl("logo.txt"))
    readonly property string artFile: shell === null || shell.status.values.artFile === undefined ? "" : shell.status.values.artFile
    property string artPath: logoPath
    property string pendingFrame: ""
    property var frameState: Logic.createState()
    property var exitState: Logic.createExitState()
    property real effectStartedAt: 0
    property bool intentionalStop: false
    property bool pointerReady: false
    property real firstX: 0
    property real firstY: 0

    readonly property bool shown: shell !== null && presentation !== null && presentation.active
    readonly property bool onDesktop: shown && presentation.placement === "desktop"
    readonly property bool canRun: shell !== null && Logic.ttfxReady(shell.requirements.missing)
    readonly property int frameRate: shell === null || shell.settings.frameRate === undefined ? 30 : shell.settings.frameRate
    readonly property string selectedEffect: shell === null ? "random" : shell.settings.effect
    readonly property int cellWidth: Math.max(1, Math.ceil(cellSize.width))
    readonly property int cellHeight: Math.max(1, Math.ceil(fontMetrics.height))
    readonly property var canvas: Logic.canvasSize(width, height, cellWidth, cellHeight)
    readonly property color background: Theme.screensaver.background
    readonly property color gradientStart: Theme.screensaver.gradientStart
    readonly property color gradientEnd: Theme.screensaver.gradientEnd

    focus: onDesktop
    Keys.onPressed: event => {
        event.accepted = true;
        stop();
    }

    onShownChanged: {
        // Qt hover coordinates are valid while containsMouse is true:
        // https://doc.qt.io/qt-6/qml-qtquick-mousearea.html#mouseX-prop
        // Keep the entry position so the first real move can dismiss.
        pointerReady = shown && pointer.containsMouse;
        if (pointerReady) {
            firstX = pointer.mouseX;
            firstY = pointer.mouseY;
        }
        if (!shown) frameTimer.stop();
        clearRows();
        pendingFrame = "";
        exitState = Logic.createExitState();
        intentionalStop = false;
        if (shown) Qt.callLater(() => {
            if (root.onDesktop) root.forceActiveFocus(Qt.ActiveWindowFocusReason);
            start();
        });
        else stopProcess();
    }
    onCanRunChanged: if (shown) start()
    onSelectedEffectChanged: restart()
    onFrameRateChanged: restart()
    onCanvasChanged: restart()
    onWidthChanged: if (shown) restartDelay.restart()
    onHeightChanged: if (shown) restartDelay.restart()
    onArtPathChanged: restart()
    onArtFileChanged: if (artFile === "") artPath = logoPath
    onBackgroundChanged: restart()
    onGradientStartChanged: restart()
    onGradientEndChanged: restart()

    function stop() {
        if (shell !== null) shell.ipc.call("stop", "");
    }

    function start() {
        if (!shown || !canRun || effect.running) return;
        if (width <= 0 || height <= 0) return;
        intentionalStop = false;
        effect.command = Logic.command(artPath, selectedEffect, frameRate, canvas.columns, canvas.rows, background, gradientStart, gradientEnd);
        console.info("screensaver: command=" + JSON.stringify(effect.command));
        effect.running = true;
    }

    function stopProcess() {
        restartDelay.stop();
        if (effect.running) {
            intentionalStop = true;
            // Process.running=false sends SIGTERM (Quickshell 0.3.1):
            // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/Process/#running
            effect.running = false;
        }
    }

    function effectFailed() {
        restartDelay.stop();
        if (shell !== null) shell.ipc.call("effect-failed", "");
    }

    function restart() {
        if (!shown) return;
        stopProcess();
        restartDelay.restart();
    }

    function receiveFrame(frame) {
        // SplitParser can deliver empty groups or flush stdout after hide.
        // Quickshell 0.3.1: SplitParser::parseBytes and streamEnded.
        if (!shown || frame === "") return;
        pendingFrame = Logic.newestFrame(pendingFrame, frame);
        // Qt 6 Timer.start() leaves a running timer's cadence alone.
        frameTimer.start();
    }

    function clearRows() {
        frameState = Logic.createState();
        for (let i = 0; i < lineRepeater.count; i++) {
            const item = lineRepeater.itemAt(i);
            if (item !== null) item.text = "";
        }
    }

    function setRows(nextRows) {
        for (let i = 0; i < lineRepeater.count; i++) {
            const item = lineRepeater.itemAt(i);
            if (item === null) continue;
            const next = nextRows[i] || "";
            if (item.text !== next) item.text = next;
        }
    }

    FileView {
        id: configuredArt
        path: root.artFile
        watchChanges: true
        printErrors: false
        onLoaded: if (path === root.artFile) root.artPath = path
        onLoadFailed: error => { if (path === root.artFile) root.artPath = root.logoPath; }
        onFileChanged: reload()
    }

    FontMetrics {
        id: fontMetrics
        font.family: Theme.font.family.mono
        font.pixelSize: Theme.text.display.size
    }

    TextMetrics {
        id: cellSize
        font.family: Theme.font.family.mono
        font.pixelSize: Theme.text.display.size
        text: "M"
    }

    Process {
        id: effect
        stdout: SplitParser {
            splitMarker: "\u001b8"
            onRead: frame => root.receiveFrame(frame)
        }
        stderr: SplitParser { onRead: line => console.warn("screensaver: ttfx " + line) }
        onRunningChanged: {
            if (running) {
                root.effectStartedAt = Date.now();
                return;
            }
            if (root.intentionalStop) {
                root.intentionalStop = false;
                return;
            }
            if (!root.shown) return;
            if (Logic.effectExitAction(root.effectStartedAt, Date.now(), root.exitState) === "fail") root.effectFailed();
            else restartDelay.restart();
        }
    }

    Timer {
        id: restartDelay
        interval: 250
        onTriggered: root.start()
    }

    Timer {
        interval: 100
        repeat: true
        running: root.onDesktop && !root.activeFocus
        onTriggered: root.forceActiveFocus(Qt.ActiveWindowFocusReason)
    }

    Timer {
        id: frameTimer
        interval: Math.max(16, Math.round(1000 / root.frameRate))
        repeat: true
        onTriggered: {
            if (root.pendingFrame === "") {
                frameTimer.stop();
                return;
            }
            const parsed = Logic.parseFrame(root.pendingFrame, root.frameState);
            root.pendingFrame = "";
            root.frameState = parsed;
            if (parsed.rows.length === 0) return;
            root.setRows(parsed.rows);
        }
    }

    Rectangle {
        anchors.fill: parent
        color: root.background
    }

    Column {
        anchors.centerIn: parent
        spacing: 0
        Repeater {
            id: lineRepeater
            model: root.canvas.rows
            Text {
                textFormat: Text.StyledText
                text: ""
                color: Theme.screensaver.foreground
                font.family: Theme.font.family.mono
                font.pixelSize: Theme.text.display.size
                font.weight: Theme.text.body.weight
                lineHeightMode: Text.FixedHeight
                lineHeight: root.cellHeight
            }
        }
    }

    // pointer-cursor-exempt: the whole cover dismisses the screensaver and hides the cursor, not a control
    // keyboard-path: any key dismisses the cover
    MouseArea {
        id: pointer
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        cursorShape: Qt.BlankCursor
        onEntered: {
            if (!root.shown) return;
            root.firstX = mouseX;
            root.firstY = mouseY;
            root.pointerReady = true;
        }
        onPressed: mouse => {
            mouse.accepted = true;
            root.stop();
        }
        onPositionChanged: mouse => {
            if (!root.shown) return;
            if (!root.pointerReady) {
                root.firstX = mouse.x;
                root.firstY = mouse.y;
                root.pointerReady = true;
                return;
            }
            const dx = mouse.x - root.firstX;
            const dy = mouse.y - root.firstY;
            if (dx * dx + dy * dy > 16) root.stop();
        }
    }
}
