import QtQuick
import QtQuick.Window
import QtQuick.Layouts
import QtQml
import QtTest 1.2 as QtTest
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.Core
import qs.Commons
import qs.Ui as Ui
import "Commons/ThemeLogic.js" as ThemeLogic

// Loaded only into the sandbox copy. It observes the shipped objects and
// owns test setup, so tests add no callable methods to the shipped shell.
Scope {
    id: root
    required property ShellRoot productShell
    required property bool archivedTree
    readonly property double notificationGeneration: Date.now()
    property var noticeOrderGate: null

    // TestResult is the QObject lookup behind Qt TestCase.findChild. A
    // TestCase would touch QTestRootObject, which accepts only one engine
    // while a Quickshell reload holds the old and new engines together.
    // https://github.com/qt/qtdeclarative/blob/v6.12.1/src/qmltest/quicktestresult.cpp#L726
    // https://github.com/qt/qtdeclarative/blob/v6.12.1/src/qmltest/quicktest_p.h#L37
    QtTest.TestResult { id: childReader }

    property LazyLoader hyprland: null
    property WatchedFile userConfigWatch: null
    Component.onCompleted: {
        const loader = childReader.findChild(productShell, "vgs-hyprland-layer-loader");
        if (loader instanceof LazyLoader) hyprland = loader;
        if (archivedTree) return;
        const watcher = childReader.findChild(Config, "vgs-config-user-file");
        if (watcher instanceof WatchedFile && watcher.path === Config.userPath)
            userConfigWatch = watcher;
    }

    // Archived screenshot scenes wait after a write. Compare a fresh disk
    // read with the text Config consumed or saved. In Quickshell 0.3.1,
    // reload with preload off invalidates the old read and text starts a
    // new one, whose receipt waitForJob delivers as in Config.compareUserFile.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/FileView/
    FileView {
        id: archivedConfigFile
        path: root.archivedTree ? Config.userPath : ""
        preload: false
        printErrors: false
        property bool readSucceeded: false
        onLoaded: readSucceeded = true
    }

    function archivedConfigSettled() {
        if (!Config.ready || Config.userState !== "loaded" || typeof Config.userText !== "string") return false;
        archivedConfigFile.readSucceeded = false;
        archivedConfigFile.reload();
        archivedConfigFile.text();
        archivedConfigFile.waitForJob();
        return archivedConfigFile.readSucceeded && archivedConfigFile.text() === Config.userText;
    }

    property Item savedFooterBar: null
    property QtObject savedFooterTimer: null
    property bool savedFooterRepeat: false

    // Disabling Binding restores the duration's original theme binding.
    // createObject parents each override to the animation it holds, so
    // the override is destroyed with that animation.
    // https://doc.qt.io/qt-6/qml-qtqml-binding.html#when-prop
    // https://doc.qt.io/qt-6/qml-qtqml-component.html#createObject-method
    property Binding edgeSlideBinding: null
    Component {
        id: edgeSlideHold
        Binding {
            property: "duration"
            value: 60000
            when: false
        }
    }

    function holdBarEdgeSlide(hostKey, zoneName) {
        if (edgeSlideBinding !== null) return "refused: edge-slide=held";
        const bar = instance(hostKey, "vgs.bar");
        if (bar === null) return "refused: edge-slide=bar-absent";
        const zones = descendants(bar).filter(item => item.objectName === zoneName && matchesType(item, "Zone"));
        if (zones.length !== 1) return "refused: edge-slide=zone-identity";
        const zone = zones[0];
        // Item's default data list puts standalone animations in resources.
        // https://doc.qt.io/qt-6/qml-qtquick-item.html#resources-prop
        // https://doc.qt.io/qt-6/qml-qtquick-propertyanimation.html
        const slides = Array.from(zone.resources).filter(resource => resource instanceof NumberAnimation
            && resource.target === zone && resource.property === "lag");
        if (slides.length !== 1) return "refused: edge-slide=animation-identity";
        const slide = slides[0];
        const held = edgeSlideHold.createObject(slide, { target: slide });
        if (held === null) return "refused: edge-slide=binding";
        edgeSlideBinding = held;
        held.when = true;
        if (slide.duration === held.value) return "held";
        releaseBarEdgeSlide();
        return "refused: edge-slide=duration";
    }

    function releaseBarEdgeSlide() {
        const held = edgeSlideBinding;
        if (held === null) return;
        edgeSlideBinding = null;
        held.when = false;
        held.destroy();
    }

    function endSavedFooter() {
        if (savedFooterTimer !== null) {
            savedFooterTimer.stop();
            savedFooterTimer.repeat = savedFooterRepeat;
        }
        savedFooterTimer = null;
        savedFooterBar = null;
    }

    function savedFooterFrame(bar) {
        for (let at = bar.parent; at !== null; at = at.parent)
            if (at.footerHeight !== undefined && at.scrollArea !== undefined) return at;
        return null;
    }

    // Hold the real confirmation clock until the row samples its pointer target.
    // A non-repeating Timer expires by setting running false; repeat keeps it
    // running until the explicit stop forces that same transition and fade.
    // https://doc.qt.io/qt-6/qml-qtqml-timer.html#running-prop
    function savedFooter(hostKey, id, operation) {
        if (operation === "release") {
            endSavedFooter();
            return "ok";
        }
        const item = root.instance(hostKey, id);
        if (item === null) return "absent";
        if (operation === "hold") {
            endSavedFooter();
            const bars = root.descendants(item).filter(child => root.typeName(child) === "SaveBar");
            if (bars.length !== 1) return "bars=" + bars.length;
            const bar = bars[0];
            if (bar.dirty) return "dirty";
            const timers = Array.from(bar.data).filter(child => child instanceof Timer);
            if (timers.length !== 1) return "timers=" + timers.length;
            savedFooterBar = bar;
            savedFooterTimer = timers[0];
            savedFooterRepeat = savedFooterTimer.repeat;
            savedFooterTimer.repeat = true;
            bar.confirm();
            return "holding";
        }
        const bar = savedFooterBar;
        const timer = savedFooterTimer;
        if (bar === null || timer === null || root.descendants(item).indexOf(bar) === -1) return "absent";
        if (operation === "expire") {
            timer.stop();
            timer.repeat = savedFooterRepeat;
            return "ok";
        }
        const frame = savedFooterFrame(bar);
        if (frame === null) return "no-frame";
        const phase = !timer.running && !bar.drawn ? "expired"
            : timer.running && bar.shown && bar.drawn && bar.opacity === 1 && bar.height > 0 && frame.footerHeight >= bar.height ? "held"
            : "transition";
        if (operation === "phase") return phase;
        if (operation === "read") {
            const slot = root.descendants(item).find(child => child.label === "Remove shortcut" && child.button !== undefined);
            return root.json({ phase: phase, drawn: bar.drawn, shown: bar.shown, barHeight: bar.height,
                footerHeight: frame.footerHeight, footerGap: frame.footerGap,
                viewport: root.windowBox(frame.scrollArea), contentY: frame.scrollArea.contentY,
                contentHeight: frame.scrollArea.contentHeight,
                button: slot === undefined || slot.button === null ? null : root.windowBox(slot.button) });
        }
        return "unknown-operation";
    }

    property var rememberedBarWidgets: []
    property Item barEmptyBar: null
    property QtObject barEmptyHandler: null
    property var barEmptyRecord: null
    property int barEmptyTapCount: 0
    function endBarEmptyObservation() {
        barEmptyHandler = null;
        barEmptyBar = null;
        barEmptyRecord = null;
        barEmptyTapCount = 0;
    }
    property QtObject popupYieldTarget: null
    // Typed references clear on destruction, as coveredReason's unit
    // proves. This watches the parent-owned popup without a JS closure.
    property QtObject popupYieldWindow: null
    property string popupYieldPluginId: ""
    property int popupYieldEpoch: 0
    property bool popupYieldArmed: false
    property int popupYieldTriggerCount: 0
    property bool popupYieldVisibleAtTrigger: false
    property bool popupYieldBackingVisibleAtTrigger: false
    property real popupYieldMotionAtTrigger: -1
    property string popupYieldDisableReply: "not-triggered"
    property int popupYieldDestroyedCount: 0
    property bool popupYieldBarrierComplete: false
    function endPopupYieldObservation() {
        popupYieldArmed = false;
        popupYieldEpoch += 1;
        popupYieldTarget = null;
        popupYieldWindow = null;
    }
    onPopupYieldWindowChanged: {
        if (popupYieldWindow !== null || !popupYieldArmed || popupYieldTriggerCount !== 1) return;
        popupYieldDestroyedCount += 1;
        popupYieldArmed = false;
        const epoch = popupYieldEpoch;
        // Start after the watched QObject has gone, then return through
        // the event loop twice before the row judges its delayed errors.
        // Neither callback captures the popup or its plugin instance.
        Qt.callLater(() => {
            if (epoch !== root.popupYieldEpoch) return;
            Qt.callLater(() => {
                if (epoch === root.popupYieldEpoch) root.popupYieldBarrierComplete = true;
            });
        });
    }
    Connections {
        target: root.popupYieldTarget
        function onClosingChanged() {
            if (!root.popupYieldArmed || root.popupYieldTarget === null || !root.popupYieldTarget.closing) return;
            root.popupYieldTriggerCount += 1;
            root.popupYieldVisibleAtTrigger = root.popupYieldTarget.visible;
            root.popupYieldBackingVisibleAtTrigger = root.popupYieldTarget.backingWindowVisible;
            root.popupYieldMotionAtTrigger = root.popupYieldTarget.motionProgress;
            // Disconnect before the production disable drops the popup.
            root.popupYieldTarget = null;
            root.popupYieldDisableReply = Plugins.setEnabled(root.popupYieldPluginId, false);
        }
    }

    property var captureStageObservation: null
    property int captureStageEpoch: 0

    function captureStageProbe(enabled) {
        if (!enabled) {
            const observation = captureStageObservation;
            if (observation === null) return "off";
            for (const binding of observation.bindings) {
                if (binding.lifetime.drain === binding.wrapper) binding.lifetime.drain = binding.original;
                else observation.problem = "drain-replaced";
            }
            observation.emit("disarm", { problem: observation.problem });
            observation.active = false;
            observation.bindings = [];
            observation.current = null;
            captureStageObservation = null;
            return observation.problem === "" ? "off" : "unavailable: capture-stage=" + observation.problem;
        }
        if (captureStageObservation === null) {
            const observation = { active: true, epoch: ++captureStageEpoch, sequence: 0,
                problem: "", bindings: [], current: undefined };
            // The lifetime wrapper retains this plain record, not Probe or a service QObject.
            observation.emit = function(stage, facts) {
                if (!observation.active) return;
                try {
                    console.info("VGS_SMOKE_CAPTURE_STAGE " + JSON.stringify(Object.assign({
                        schema: "vgs.capture-stage.v1", epoch: observation.epoch,
                        sequence: ++observation.sequence, at: Date.now(), stage: stage,
                        id: "vgs.capture" }, facts || {})));
                } catch (error) {
                    // Diagnostic failure must not replace a disposer result or exception.
                    if (observation.problem === "") observation.problem = "log-failed";
                }
            };
            captureStageObservation = observation;
            observation.emit("arm");
        }
        const state = captureStageRefresh();
        return state.startsWith("unavailable:") ? state : "armed";
    }

    function captureStageRefresh() {
        const observation = captureStageObservation;
        if (observation === null || !observation.active) return "off";
        if (observation.problem !== "") return "unavailable: capture-stage=" + observation.problem;
        const rows = (Plugins.built.service || []).filter(row => row.id === "vgs.capture" && row.origin === "core");
        if (rows.length > 1) {
            observation.problem = "ambiguous-service";
            observation.emit("unavailable", { problem: observation.problem });
            return "unavailable: capture-stage=" + observation.problem;
        }
        const lifetime = rows.length === 1 ? rows[0].lifetime : null;
        if (lifetime !== observation.current) {
            observation.current = lifetime;
            observation.emit("service-record-notified", { present: lifetime !== null });
        }
        if (observation.problem !== "") return "unavailable: capture-stage=" + observation.problem;
        if (lifetime === null) return "waiting-service";
        let binding = observation.bindings.find(value => value.lifetime === lifetime);
        if (!lifetime.active && binding !== undefined && lifetime.drain === binding.wrapper) return "retiring-service";
        if (!lifetime.active || typeof lifetime.drain !== "function") {
            observation.problem = "service-lifetime-unavailable";
            observation.emit("unavailable", { problem: observation.problem });
            return "unavailable: capture-stage=" + observation.problem;
        }
        if (binding === undefined) {
            const original = lifetime.drain;
            const generation = observation.bindings.length + 1;
            const wrapper = function(...args) {
                observation.emit("drain-enter", { generation: generation });
                try {
                    const answer = original.apply(this, args);
                    observation.emit("drain-return", { generation: generation });
                    return answer;
                } catch (error) {
                    observation.emit("drain-throw", { generation: generation });
                    throw error;
                }
            };
            lifetime.drain = wrapper;
            binding = { lifetime: lifetime, original: original, wrapper: wrapper };
            observation.bindings.push(binding);
            observation.emit("drain-wrapped", { generation: generation });
        }
        if (lifetime.drain !== binding.wrapper) {
            observation.problem = "drain-replaced";
            observation.emit("unavailable", { problem: observation.problem });
            return "unavailable: capture-stage=" + observation.problem;
        }
        return observation.problem === "" ? "ready" : "unavailable: capture-stage=" + observation.problem;
    }

    function captureStageFreezeChanged() {
        const observation = captureStageObservation;
        if (observation === null) return;
        const holder = ScreenFreeze.holder;
        observation.emit("freeze-notified", { serial: ScreenFreeze.serial,
            holding: ScreenFreeze.holding, owner: holder === null ? null : holder.pluginId });
    }

    Connections {
        target: root.captureStageObservation === null ? null : ScreenFreeze
        function onHolderChanged() { root.captureStageFreezeChanged(); }
        function onHoldingChanged() { root.captureStageFreezeChanged(); }
    }

    Component.onDestruction: {
        root.captureStageProbe(false);
        releaseBarEdgeSlide();
        endPopupYieldObservation();
        endBarEmptyObservation();
        root.endDisplayEvents("interrupted", "probe-destroyed");
        root.detachDisplayEvents();
    }

    // These are storage limits, not measured performance budgets. The
    // final event has reserved space. No event history stays in QML.
    readonly property int displayEventCapacityEvents: 4096
    readonly property int displayEventCapacityChars: 16777216
    readonly property int displayEventTerminalReserve: 4096
    // processId identifies this shell process; the epoch separates Probe
    // instances on a reload. The harness binds these to its owned launch.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell/Quickshell/
    readonly property string displayEventInstance: String(Quickshell.processId) + "/" + String(Date.now())
    property string displayEventStatus: "absent"
    property string displayEventReason: ""
    property real displayEventSequence: 0
    property int displayEventChars: 0
    property bool displayEventPriming: false
    property var displayEventMonitors: null
    property var displayEventCompositor: null
    property var displayEventLoader: null
    property var displayEventLayer: null
    property var displayEventReloader: null
    property var displayEventHyprland: null
    property var displayEventQuickshell: null

    function detachDisplayEvents() {
        displayEventPriming = false;
        displayEventMonitors = null;
        displayEventCompositor = null;
        displayEventLoader = null;
        displayEventLayer = null;
        displayEventReloader = null;
        displayEventHyprland = null;
        displayEventQuickshell = null;
    }

    // Copy plain owner data without making an unbounded serialized value.
    // A value over the remaining budget ends capture; it is never cut.
    function encodeDisplayEvent(value, limit) {
        const full = {};
        let left = limit;
        function take(text) {
            if (text.length > left) throw full;
            left -= text.length;
            return text;
        }
        function string(text) {
            if (text.length > left) throw full;
            return take(JSON.stringify(text));
        }
        function encode(v) {
            if (v === null) return take("null");
            if (v === undefined) return take('{"unavailable":"undefined"}');
            if (typeof v === "string") return string(v);
            if (typeof v === "boolean" || typeof v === "number") return take(JSON.stringify(v));
            const array = Array.isArray(v);
            const parts = [take(array ? "[" : "{")];
            let first = true;
            if (array) {
                for (let i = 0; i < v.length; i++) {
                    if (!first) parts.push(take(","));
                    first = false;
                    parts.push(encode(v[i]));
                }
            } else {
                for (const key in v) {
                    if (!Object.prototype.hasOwnProperty.call(v, key)) continue;
                    if (!first) parts.push(take(","));
                    first = false;
                    parts.push(string(key), take(":"), encode(v[key]));
                }
            }
            parts.push(take(array ? "]" : "}"));
            return parts.join("");
        }
        try { return encode(value); }
        catch (error) { if (error === full) return null; throw error; }
    }

    function displayEventEnvelope(kind, producer, data) {
        return { schema: "VGS-1714.display-event.v1", instance: displayEventInstance,
            sequence: displayEventSequence + 1, realtimeMs: Date.now(), kind: kind, producer: producer, data: data };
    }

    function endDisplayEvents(status, reason) {
        if (displayEventStatus !== "armed" && !(displayEventStatus === "absent" && status === "missing")) return;
        displayEventStatus = status;
        displayEventReason = reason;
        const text = JSON.stringify(displayEventEnvelope(status, "Probe", { reason: reason }));
        displayEventSequence += 1;
        displayEventChars += text.length;
        console.log("VGS_DISPLAY_EVENT " + text);
        root.detachDisplayEvents();
    }

    function emitDisplayEvent(kind, producer, data) {
        if (displayEventStatus !== "armed") return false;
        if (displayEventSequence >= displayEventCapacityEvents - 1) {
            root.endDisplayEvents("overflow", "capacity-events");
            return false;
        }
        const text = root.encodeDisplayEvent(root.displayEventEnvelope(kind, producer, data),
            displayEventCapacityChars - displayEventTerminalReserve - displayEventChars);
        if (text === null) {
            root.endDisplayEvents("overflow", "capacity-chars");
            return false;
        }
        displayEventSequence += 1;
        displayEventChars += text.length;
        console.log("VGS_DISPLAY_EVENT " + text);
        return true;
    }

    function displayEventMonitorFacts() {
        const m = displayEventMonitors;
        return { active: m.active, ownerId: m.ownerId, trialState: m.trialState, outputs: m.outputs,
            tokenPath: m.tokenPath, trialLua: m.trialLua, restoreLua: m.restoreLua,
            restoreRules: m.restoreRules, keptRules: m.keptRules };
    }
    function displayEventQueueFacts() {
        const c = displayEventCompositor;
        return { queue: c.queue.map(request => ({ argv: request.argv, judged: request.judged })),
            pending: c.pending, pendingJudged: c.pendingJudged, completion: c.completion, reply: c.reply };
    }
    function displayEventLayerFacts() {
        const layer = displayEventLayer;
        return { highestMonitorScale: layer.highestMonitorScale, machine: layer.machine,
            renderedText: layer.rendered === null ? null : layer.rendered.text };
    }
    function displayEventReloaderFacts() {
        const process = displayEventReloader;
        return { running: process.running, command: Array.from(process.command), completion: process.completion };
    }

    // This binding samples existing publications when their properties
    // notify. It is not protocol configure history or an atomic snapshot.
    // API names retain their original units; no pixel conversion is inferred.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell/ShellScreen/
    // https://quickshell.org/docs/v0.3.1/types/Quickshell.Hyprland/HyprlandMonitor/
    // https://quickshell.org/docs/v0.3.1/types/Quickshell/ObjectModel/
    readonly property var displayEventGeometry: displayEventStatus !== "armed" ? null : ({
        screens: Array.from(displayEventQuickshell.screens).map(screen => ({ name: screen.name,
            width: screen.width, height: screen.height, x: screen.x, y: screen.y, devicePixelRatio: screen.devicePixelRatio })),
        monitors: displayEventHyprland.monitors.values.map(monitor => ({ id: monitor.id, name: monitor.name,
            width: monitor.width, height: monitor.height, x: monitor.x, y: monitor.y, scale: monitor.scale,
            lastIpcObject: monitor.lastIpcObject }))
    })
    onDisplayEventGeometryChanged: {
        if (displayEventStatus === "armed" && !displayEventPriming && displayEventGeometry !== null)
            root.emitDisplayEvent("sample-on-property-notification", "Quickshell/Hyprland", displayEventGeometry);
    }

    // A null Connections target attaches to no object.
    // https://doc.qt.io/qt-6/qml-qtqml-connections.html#target-prop
    Connections {
        target: root.displayEventMonitors
        // MonitorState.trial assigns arming after its acceptance checks.
        // This records that publication, not the caller's return value.
        function onTrialStateChanged() { root.emitDisplayEvent("trialStateChanged", "MonitorState", root.displayEventMonitors.trialState); }
        function onOutputsChanged() { root.emitDisplayEvent("outputsChanged", "MonitorState", root.displayEventMonitors.outputs); }
        function onActiveChanged() { root.emitDisplayEvent("activeChanged", "MonitorState", root.displayEventMonitors.active); }
        function onOwnerIdChanged() { root.emitDisplayEvent("ownerIdChanged", "MonitorState", root.displayEventMonitors.ownerId); }
        function onTokenPathChanged() { root.emitDisplayEvent("tokenPathChanged", "MonitorState", root.displayEventMonitors.tokenPath); }
        function onTrialLuaChanged() { root.emitDisplayEvent("trialLuaChanged", "MonitorState", root.displayEventMonitors.trialLua); }
        function onRestoreLuaChanged() { root.emitDisplayEvent("restoreLuaChanged", "MonitorState", root.displayEventMonitors.restoreLua); }
        function onRestoreRulesChanged() { root.emitDisplayEvent("restoreRulesChanged", "MonitorState", root.displayEventMonitors.restoreRules); }
        function onKeptRulesChanged() { root.emitDisplayEvent("keptRulesChanged", "MonitorState", root.displayEventMonitors.keptRules); }
    }
    Connections {
        target: root.displayEventCompositor
        // Compositor clears pending before its callback and next drain.
        // Copy the existing completion/reply with that notification.
        function onPendingChanged() { root.emitDisplayEvent("pendingChanged", "Compositor", root.displayEventQueueFacts()); }
        function onQueueChanged() { root.emitDisplayEvent("queueChanged", "Compositor", root.displayEventQueueFacts()); }
        function onCompletionChanged() { root.emitDisplayEvent("completionChanged", "Compositor", root.displayEventQueueFacts()); }
        function onReplyChanged() { root.emitDisplayEvent("replyChanged", "Compositor", root.displayEventQueueFacts()); }
        function onPendingJudgedChanged() { root.emitDisplayEvent("pendingJudgedChanged", "Compositor", root.displayEventCompositor.pendingJudged); }
    }
    Connections {
        target: root.displayEventLoader
        function onActiveChanged() {
            if (root.displayEventStatus === "armed" && !root.displayEventLoader.active)
                root.endDisplayEvents("interrupted", "layer-loader-inactive");
        }
    }
    Connections {
        target: root.displayEventLayer
        function onHighestMonitorScaleChanged() { root.emitDisplayEvent("highestMonitorScaleChanged", "HyprlandLayer", root.displayEventLayer.highestMonitorScale); }
        function onRenderedChanged() { root.emitDisplayEvent("renderedChanged", "HyprlandLayer", root.displayEventLayerFacts()); }
        function onMachineChanged() { root.emitDisplayEvent("machineChanged", "HyprlandLayer", root.displayEventLayer.machine); }
    }
    Connections {
        target: root.displayEventReloader
        function onRunningChanged() { root.emitDisplayEvent("runningChanged", "HyprlandLayer.reloader", root.displayEventReloaderFacts()); }
        function onCompletionChanged() { root.emitDisplayEvent("completionChanged", "HyprlandLayer.reloader", root.displayEventReloaderFacts()); }
        function onCommandChanged() { root.emitDisplayEvent("commandChanged", "HyprlandLayer.reloader", root.displayEventReloaderFacts()); }
        // Observe the existing Process. Do not replace its output parser
        // or handlers. Completion may already be reset by its owner.
        // https://quickshell.org/docs/v0.3.1/types/Quickshell.Io/Process/
        function onExited(code, status) { root.emitDisplayEvent("exited", "HyprlandLayer.reloader", { code: code, status: status }); }
    }

    function armDisplayEvents(label) {
        if (displayEventStatus !== "absent") return "refused: display-events=" + displayEventStatus;
        let missing = "";
        let layer = null;
        // Reading item while loading forces completion in Quickshell 0.3.1.
        // https://quickshell.org/docs/v0.3.1/types/Quickshell/LazyLoader/
        if (typeof hyprland === "undefined" || !(hyprland instanceof LazyLoader) || !hyprland.active)
            missing = "layer-loader-unavailable";
        else {
            layer = hyprland.item;
            if (layer === null || !(layer instanceof HyprlandLayer)) missing = "layer-unavailable";
            else if (!(layer.reloadProcess instanceof Process)) missing = "reloader-identity";
        }
        if (missing !== "") {
            root.endDisplayEvents("missing", missing);
            return "refused: display-events=" + missing;
        }
        displayEventMonitors = Capabilities.monitors;
        displayEventCompositor = Compositor;
        displayEventLoader = hyprland;
        displayEventLayer = layer;
        displayEventReloader = layer.reloadProcess;
        displayEventHyprland = Hyprland;
        displayEventQuickshell = Quickshell;
        displayEventPriming = true;
        displayEventStatus = "armed";
        root.emitDisplayEvent("arm", "Probe", { label: label,
            capacityEvents: displayEventCapacityEvents, capacityJsonChars: displayEventCapacityChars,
            terminalReserveJsonChars: displayEventTerminalReserve,
            order: "Probe handler-entry and IPC marker order only",
            clock: "Date.now wall-clock milliseconds; adjustments can reverse time",
            delivery: "console output can buffer; collector receipt order is not producer causal order" });
        if (displayEventStatus === "armed") root.emitDisplayEvent("initial-sample", "MonitorState", root.displayEventMonitorFacts());
        if (displayEventStatus === "armed") root.emitDisplayEvent("initial-sample", "Compositor", root.displayEventQueueFacts());
        if (displayEventStatus === "armed") root.emitDisplayEvent("initial-sample", "HyprlandLayer", root.displayEventLayerFacts());
        if (displayEventStatus === "armed") root.emitDisplayEvent("initial-sample", "HyprlandLayer.reloader", root.displayEventReloaderFacts());
        if (displayEventStatus === "armed") root.emitDisplayEvent("initial-sample", "Quickshell/Hyprland", displayEventGeometry);
        displayEventPriming = false;
        return displayEventStatus === "armed" ? "ok" : "refused: display-events=" + displayEventStatus;
    }
    // Observe the existing handler's release point without another grab.
    // https://doc.qt.io/qt-6/qml-qtquick-taphandler.html#tapped-signal
    Connections {
        target: root.barEmptyHandler
        function onTapped(eventPoint, button) {
            if (button !== Qt.RightButton) return;
            const at = eventPoint.position;
            root.barEmptyTapCount += 1;
            root.barEmptyRecord = root.barEmptyFacts(at.x, at.y);
        }
    }
    function barEmptyFacts(x, y) {
        const bar = barEmptyBar;
        const screen = bar.mapToGlobal(x, y);
        // Native contains honors containmentMask; bounding boxes alone do not.
        // https://doc.qt.io/qt-6/qml-qtquick-item.html#contains-method
        const facts = item => {
            const at = item.mapFromItem(bar, x, y);
            return { point: [at.x, at.y], contains: item.contains(at),
                visible: item.visible, width: item.width, height: item.height };
        };
        return { point: [x, y], screen: [screen.x, screen.y],
            insideBar: bar.contains(Qt.point(x, y)),
            windowVisible: bar.Window.window !== null && bar.Window.window.visible,
            overWidget: bar.overWidget(x, y),
            sections: ConfigLogic.SECTIONS.map(name => {
                const section = bar[name + "Section"];
                return { section: name, parent: Object.assign(facts(section.parent), { clip: section.parent.clip }),
                    children: Array.from(section.children).map(item => facts(item)) };
            }),
            controls: root.descendants(bar).filter(item => /^bar-zone-.+-(start|end)$/.test(item.objectName))
                .map(item => Object.assign(facts(item), { name: item.objectName })) };
    }
    // The Bluetooth row observes actual Nearby row publications.
    // This reader lives only in the disposable sandbox shell.
    property var bluetoothObserved: null
    property var bluetoothList: null
    property var bluetoothView: null
    property var bluetoothTrace: []
    property var bluetoothPublications: []
    property string bluetoothOpeningId: ""
    property int bluetoothOpeningCount: -1

    function attachBluetoothOpeningProbe() {
        if (bluetoothOpeningId === "") return;
        const record = (Plugins.built.window || []).find(row => row.id === bluetoothOpeningId);
        if (record === undefined || record.instance === null) return;
        const sections = root.descendants(record.instance).find(child => root.typeName(child) === "DeviceSections");
        if (sections === undefined) return;
        bluetoothOpeningId = "";
        // Plugins records the instance before PaneHost calls open(). The
        // section's own openedChanged handler runs before this observer.
        const capture = () => {
            if (!sections.opened) return;
            sections.openedChanged.disconnect(capture);
            root.bluetoothOpeningCount = sections.lists.nearby.length;
        };
        sections.openedChanged.connect(capture);
    }
    function bluetoothFacts() {
        const item = root.bluetoothObserved;
        const list = root.bluetoothList;
        if (item === null || list === null) return { state: "absent" };
        return {
            at: Date.now(),
            keys: item.lists.nearby.map(row => row.key),
            names: item.lists.nearby.map(row => row.text),
            focusedKey: list.activeFocus ? list.currentKey : "",
            focusedRowKey: list.activeFocus && list.rowAt(list.current) !== null
                ? list.rowAt(list.current).key : "",
            contentY: root.bluetoothView === null ? null : root.bluetoothView.contentY
        };
    }
    Connections {
        target: root.bluetoothList
        function onRowsChanged() {
            root.bluetoothPublications = root.bluetoothPublications.concat([Date.now()]);
            // The production refresh restores scroll after layout. Read
            // after that queued operation, before the next publication.
            Qt.callLater(() => Qt.callLater(() => {
                if (root.bluetoothObserved !== null && root.bluetoothTrace.length < 4096)
                    root.bluetoothTrace = root.bluetoothTrace.concat([root.bluetoothFacts()]);
            }));
        }
    }
    // Scoped install observations. Millisecond stamps come from Date.now;
    // they separate core state changes from the row's IPC observer cost.
    property string runTraceKey: ""
    property var runTraceEvents: []
    readonly property var runTraceState: runTraceKey === "" ? null : Capabilities.tuis.stateOf({ id: runTraceKey.split("/")[0], manifest: { tui: { [runTraceKey.split("/")[1]]: {} } } })
    onRunTraceStateChanged: {
        if (runTraceState !== null) root.traceRun("core-read", runTraceState[runTraceKey.split("/")[1]]);
    }
    function traceRun(stage, value) {
        if (runTraceKey !== "") runTraceEvents = runTraceEvents.concat([{ stage: stage, at: Date.now(), value: value }]);
    }
    Connections {
        target: PluginStatus
        function onSerialChanged() { root.traceRun("status-write", PluginStatus.serial); }
    }
    Connections {
        target: Capabilities.tuis
        function onPendingChanged() { root.traceRun("pending", Capabilities.tuis.pending.map(p => p.key)); }
    }
    // The core's own time each TUI key went idle, which harness.sh's
    // expect_run_end reads through tuiIdleAt. Busy is what key_idle reads
    // from the same lending record: pending, or a run still running. The
    // binding follows every property record() reads, so a key's stamp is
    // taken in the change that idled it. Only a key seen busy gets a stamp,
    // and a busy key holds none.
    readonly property var tuiBusy: {
        const t = Capabilities.tuis.record();
        return t.pending.concat(Object.keys(t.runs).filter(key => t.runs[key].running !== null));
    }
    property var tuiBusyBefore: []
    property var tuiIdleStamps: ({})
    onTuiBusyChanged: {
        const now = Date.now();
        const stamps = Object.assign({}, tuiIdleStamps);
        for (const key of tuiBusyBefore) if (tuiBusy.indexOf(key) === -1) stamps[key] = now;
        for (const key of tuiBusy) delete stamps[key];
        tuiIdleStamps = stamps;
        tuiBusyBefore = tuiBusy;
    }
    // The Jarvis self-test's trace (scripts/jarvis-selftest.sh). While
    // jarvisTraceBar names the bar that holds the Jarvis widget, each change
    // of the widget's state, of the Session phase and of the caption the
    // service publishes is kept with its Date.now stamp, and a mark the
    // runner sets is stamped by the same clock. The caption is compared as
    // text: the service's values are a new object on every status write.
    property string jarvisTraceBar: ""
    property var jarvisTraceEvents: []
    readonly property var jarvisTraceWidget: jarvisTraceBar === "" ? null : root.instance(jarvisTraceBar, "vgs.jarvis")
    readonly property var jarvisTraceService: jarvisTraceBar === "" ? null : root.instance("service", "vgs.jarvis")
    readonly property var jarvisTraceValues: jarvisTraceService === null ? null : jarvisTraceService.shell.status.values
    readonly property string jarvisTraceState: jarvisTraceWidget === null ? "" : jarvisTraceWidget.view.state
    readonly property string jarvisTracePhase: jarvisTraceValues === null || !jarvisTraceValues.detail ? "" : jarvisTraceValues.detail.phase
    readonly property string jarvisTraceCaption: jarvisTraceValues === null || !jarvisTraceValues.transcript ? "" : JSON.stringify(jarvisTraceValues.transcript)
    onJarvisTraceStateChanged: root.traceJarvis("widget", jarvisTraceState)
    onJarvisTracePhaseChanged: root.traceJarvis("phase", jarvisTracePhase)
    onJarvisTraceCaptionChanged: if (jarvisTraceCaption !== "") root.traceJarvis("caption", JSON.parse(jarvisTraceCaption))
    function traceJarvis(kind, value) {
        if (jarvisTraceBar !== "") jarvisTraceEvents = jarvisTraceEvents.concat([{ kind: kind, at: Date.now(), value: value }]);
    }
    property string rememberedBarHost: ""
    property var rememberedNetworkDevice: null
    property Item rememberedNetworkShare: null
    property var networkOriginalShell: null
    property int builds: 0
    property int holdMarkers: 0
    property var holdMarker: null
    Component {
        id: notificationPaintBinding
        Binding {
            id: captureBinding
            objectName: "captureNotificationPaint"
            property: "color"
            value: "transparent"
            when: false
            property int queuedFrames: 0
            readonly property var captureWindow: target === null ? null : target.Window.window
            // frameSwapped acknowledges a queued Qt frame, not compositor
            // presentation. Actual output captures prove the painted state:
            // doc.qt.io/qt-6/qml-qtquick-window.html#frameSwapped-signal.
            property QtObject frameListener: Connections {
                target: captureBinding.captureWindow
                function onFrameSwapped() {
                    captureBinding.queuedFrames += 1;
                    if (captureBinding.queuedFrames < 2) captureBinding.captureWindow.update();
                }
            }
        }
    }
    function releaseCapturePaint(binding) {
        binding.when = false;
        binding.objectName = "";
        binding.destroy();
    }
    function windowDrawnEntry(win) {
        let entry = root.drawnWindows.find(row => row[0] === win);
        if (entry === undefined) {
            entry = [win, "", 0];
            root.drawnWindows = root.drawnWindows.concat([entry]);
            win.frameSwapped.connect(() => { entry[1] = win.width + "x" + win.height; entry[2] += 1; });
        }
        return entry;
    }
    function notificationCapturePaint(targets, name, property, value, hidden) {
        let pending = false;
        const bindings = [];
        for (const target of targets) {
            let binding = Array.from(target.data).find(child => child.objectName === name);
            if (binding === undefined && hidden) {
                binding = notificationPaintBinding.createObject(target, { objectName: name, target: target, property: property, value: value });
                if (binding === null) {
                    for (const owner of targets) {
                        const created = Array.from(owner.data).find(child => child.objectName === name);
                        if (created !== undefined) root.releaseCapturePaint(created);
                    }
                    return "paint-binding-failed";
                }
                // Dynamic parenting alone does not append this resource to
                // Item.data. Keep its owned handle where restore looks:
                // doc.qt.io/qt-6/qml-qtquick-item.html#data-prop.
                target.data.push(binding);
            }
            if (binding === undefined) continue;
            bindings.push(binding);
            if (binding.when !== hidden) {
                binding.queuedFrames = 0;
                binding.when = hidden;
                if (binding.captureWindow !== null) binding.captureWindow.update();
            }
            if (binding.captureWindow === null || binding.queuedFrames < 2) pending = true;
        }
        if (pending) return "pending";
        if (!hidden) for (const binding of bindings) root.releaseCapturePaint(binding);
        return String(targets.length);
    }
    Component {
        id: holdMarkerComponent
        GlobalShortcut {
            appid: "smoke"
            name: "hold-marker"
            description: "Order hold shortcut observations"
            onPressed: root.holdMarkers += 1
        }
    }
    property string layerFramePluginId: ""
    property QtObject layerFrameSurface: null
    readonly property QtObject layerFrameWindow: layerFrameSurface === null ? null : layerFrameSurface.contentItem.Window.window
    property int layerFrames: 0
    property bool layerFrameListening: true
    property QtObject layerFrameAdmissionWindow: null
    property var layerFrameAdmission: ({ id: 0, state: "idle" })
    // QsWindow.visible is intent; backingWindowVisible records whether
    // its native window is shown. Keep both for this fixture admission:
    // quickshell.org/docs/v0.3.1/types/Quickshell/QsWindow/.
    readonly property bool layerFrameShown: layerFrameSurface !== null && layerFrameSurface.visible && layerFrameSurface.backingWindowVisible && layerFrameWindow !== null && layerFrameWindow.visible
    onLayerFrameWindowChanged: root.cancelLayerFrameAdmission("window-changed")
    onLayerFrameShownChanged: if (!layerFrameShown) root.cancelLayerFrameAdmission("hidden")
    onLayerFrameListeningChanged: if (!layerFrameListening) root.cancelLayerFrameAdmission("disconnected")
    function cancelLayerFrameAdmission(reason) {
        if (layerFrameAdmission.id !== 0 && !layerFrameAdmission.state.startsWith("refused:"))
            layerFrameAdmission = { id: layerFrameAdmission.id, state: "refused:" + reason };
        layerFrameAdmissionWindow = null;
    }
    function layerFrameRefusal() {
        if (layerFrameSurface === null) return "absent";
        const entry = Layers.entries.find(e => e.pluginId === layerFramePluginId);
        if (entry === undefined) return "absent";
        const surface = entry.screens[Object.keys(entry.screens).sort()[0]];
        if (surface === undefined || surface.QsWindow.window !== layerFrameSurface) return "replaced";
        if (layerFrameWindow === null) return "no-window";
        if (!layerFrameShown) return "hidden";
        if (!layerFrameListening || layerFrameObserver.target !== layerFrameWindow) return "disconnected";
        return "";
    }
    property int changes: 0
    property int userLoads: 0
    property int successfulUserLoads: 0
    property int userReadStarts: 0
    property var previousRows: []
    // What the shell did from its start, in order, for rows/start-order.sh:
    // ["scan"] per ended scan and ["scan-turn-end"] once the event loop has
    // run past the turn that ended it, ["frame", n] when a bar window
    // presents its first frame, n the bar windows presented so far,
    // ["service", id] per service the core built, ["release", reason] when
    // ServiceGate releases the services, and ["follow"] per follow job the
    // theme runner queued.
    property var startOrder: []
    property var presentedWindows: []
    property var followJobs: []
    property var heldField: null
    property var heldEditor: null
    property string grab: ""
    // A plugin instance's status provider, kept past the instance, so a row
    // writes through it once the core has retired the instance.
    property var heldStatus: null
    // How often the manager listing every plugin shares has changed, which
    // statusWriteReach reads around one status write.
    property int managerListingChanges: 0
    property string setupNavigationResult: ""
    // Config commits user once per successful write. The chooser row arms
    // this observer only around Add, so a place-then-move pair counts twice.
    property bool chooserCounting: false
    property int chooserCommits: 0
    Connections {
        target: root.chooserCounting ? Config : null
        function onUserChanged() { root.chooserCommits += 1; }
    }
    Connections {
        target: Registry
        function onManagerListingChanged() { root.managerListingChanges += 1; }
    }
    // A copy of the core's ThemeRunner built from a file for a control, and
    // what each of its members' callbacks received: verb -> { count,
    // result }. The copy's context is never torn down.
    property var runnerCopy: null
    property var runnerAnswers: ({})
    // Copies of a core popup, a qs.Ui overlay or SummonPopup, built from a
    // file a row writes beside the shipped one for a dismissal control, by
    // the name the row gives each.
    property var popupCopies: ({})
    // name -> how many times the SummonLayer copy of that name was dismissed.
    property var layerDismissals: ({})
    // [window, size, frames] per window the IPC frame readers listen on:
    // the size, `WxH`, of the last frame it presented, and the number
    // of swapped frames.
    property var drawnWindows: []
    property var rememberedLayers: []
    // The vgs.polkit prompt over a stand-in authentication flow, for the
    // polkit scene of scripts/sandbox-shots.sh: no sandbox path runs a live
    // flow (docs/decisions/D062-native-lock-and-polkit-plugins.md). While shown it
    // is { surface, prompt, flow }, else null.
    property var polkitStandIn: null
    readonly property var runnerContext: ({ id: "smoke-runner-copy", onDispose: () => () => {} })

    // JSON reply helper for every probe answer that can grow.
    function json(value) {
        const text = JSON.stringify(value);
        return IpcPages.answer(text === undefined ? "undefined" : text);
    }

    // Call the copy's member VERB with ARGS, then `done`, its answers kept
    // by verb; the member's reply, `ok` for none.
    function callRunner(verb, args) {
        if (root.runnerCopy === null) return "absent";
        const done = result => {
            const next = Object.assign({}, root.runnerAnswers);
            next[verb] = { count: (verb in root.runnerAnswers ? root.runnerAnswers[verb].count : 0) + 1, result: result };
            root.runnerAnswers = next;
        };
        const reply = root.runnerCopy[verb](root.runnerContext, ...args, done);
        return reply === undefined ? "ok" : IpcPages.answer(String(reply));
    }

    function note(event) { root.startOrder = root.startOrder.concat([event]); }

    Connections {
        target: Plugins
        function onBuiltChanged() {
            root.attachBluetoothOpeningProbe();
            root.captureStageRefresh();
            const rows = [];
            for (const key of Object.keys(Plugins.built))
                for (const row of Plugins.built[key])
                    if (row.origin === "core") rows.push(row);
            for (const row of rows)
                if (root.previousRows.indexOf(row) === -1) {
                    root.builds += 1;
                    if (row.kind === "service") root.note(["service", row.id]);
                }
            root.previousRows = rows;
        }
    }
    Connections {
        target: Registry
        function onScanFinished() {
            root.traceRun("scan-end", Registry.requirementsRevision);
            root.note(["scan"]);
            Qt.callLater(() => root.note(["scan-turn-end"]));
        }
    }
    Connections {
        target: ServiceGate
        function onReleaseChanged() { root.note(["release", ServiceGate.release]); }
    }
    Connections {
        target: Capabilities.themes
        function onJobsChanged() {
            for (const job of Capabilities.themes.jobs)
                if (job.verb === "follow" && root.followJobs.indexOf(job) === -1) {
                    root.followJobs = root.followJobs.concat([job]);
                    root.note(["follow"]);
                }
        }
    }
    Connections {
        target: Config
        function onEffectiveChanged() {
            root.changes += 1;
            if (root.captureStageObservation !== null) root.captureStageObservation.emit("config-effective-notified");
        }
    }
    Connections {
        target: root.userConfigWatch
        function onBusyChanged() {
            if (root.userConfigWatch.operation === "reading") root.userReadStarts += 1;
        }
        function onLoaded() {
            root.userLoads += 1;
            root.successfulUserLoads += 1;
        }
        function onLoadFailed(error) { root.userLoads += 1; }
    }
    Variants {
        model: {
            const windows = [];
            for (const key of Object.keys(Plugins.built))
                for (const row of Plugins.built[key])
                    if (row.origin === "core" && row.kind === "bar") windows.push(row.instance.Window.window);
            return windows;
        }
        Connections {
            required property var modelData
            target: modelData
            function onFrameSwapped() {
                if (root.presentedWindows.indexOf(modelData) !== -1) return;
                root.presentedWindows = root.presentedWindows.concat([modelData]);
                root.note(["frame", root.presentedWindows.length]);
            }
        }
    }

    FileView { id: uiModule; path: Qt.resolvedUrl("Ui/qmldir"); blockLoading: true }
    // The ink box textInk measures, one text at a time.
    TextMetrics { id: inkMetrics }

    // The stand-in flow holds the members of Quickshell's AuthFlow that
    // PolkitModel.viewOf and the prompt read, as pkexec asks for a
    // program. Its submit and cancel only count, so nothing reaches polkitd
    // or PAM, and no password is ever typed into it.
    Component {
        id: polkitStandInFlow
        QtObject {
            property string message: "Authentication is needed to run `/usr/bin/pacman' as the super user"
            property string actionId: "org.freedesktop.policykit.exec"
            property var identities: [{ displayName: "Ada Lovelace", string: "ada", isGroup: false }]
            property var selectedIdentity: identities[0]
            property bool isResponseRequired: true
            property string inputPrompt: "Password: "
            property bool responseVisible: false
            property string supplementaryMessage: ""
            property bool supplementaryIsError: false
            property bool failed: false
            property bool isCompleted: false
            property bool isCancelled: false
            property int submits: 0
            property int cancels: 0
            function submit(response) { submits += 1; }
            function cancelAuthenticationRequest() {
                cancels += 1;
                isCancelled = true;
            }
        }
    }

    // The overlay layer surface the summon host builds for an unanchored
    // summon (the `layer` component of shell/Hosts/SummonHost.qml), with
    // the placement and keyboard focus the core's judge gives kind overlay.
    Component {
        id: polkitStandInSurface
        PanelWindow {
            readonly property var place: PluginLogic.surfacePlacement("overlay", {}, Theme.space.md)
            anchors { top: place.anchors.top; bottom: place.anchors.bottom; left: place.anchors.left; right: place.anchors.right }
            margins { top: place.margins.top; bottom: place.margins.bottom; left: place.margins.left; right: place.margins.right }
            exclusionMode: place.exclusion === "ignore" ? ExclusionMode.Ignore : ExclusionMode.Normal
            exclusiveZone: 0
            color: "transparent"
            WlrLayershell.namespace: "vgs:overlay"
            WlrLayershell.layer: place.layer === "top" ? WlrLayer.Top : WlrLayer.Overlay
            WlrLayershell.keyboardFocus: PluginLogic.layerKeyboardFocus("overlay", false) === "exclusive" ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.OnDemand
        }
    }

    Connections {
        id: layerFrameObserver
        target: root.layerFrameListening ? root.layerFrameWindow : null
        function onFrameSwapped() {
            root.layerFrames += 1;
            const request = root.layerFrameAdmission;
            if (request.state !== "pending-first" && request.state !== "pending-next") return;
            const refusal = root.layerFrameRefusal();
            if (refusal !== "" || root.layerFrameAdmissionWindow !== target) {
                root.cancelLayerFrameAdmission(refusal === "" ? "window-changed" : refusal);
                return;
            }
            // The first callback can already have been queued when the
            // request arrived. Request another frame from that callback,
            // as notificationPaintBinding does, then acknowledge the next.
            // update() schedules a render; frameSwapped acknowledges a
            // queued Qt frame, not compositor paint or presentation:
            // doc.qt.io/qt-6/qquickwindow.html#update
            // doc.qt.io/qt-6/qml-qtquick-window.html#frameSwapped-signal.
            root.layerFrameAdmission = { id: request.id, state: request.state === "pending-first" ? "pending-next" : "ready" };
            if (request.state === "pending-first") root.layerFrameAdmissionWindow.update();
        }
    }

    // The Jarvis overlay's opens and closes, for jarvis-bubble's motion
    // reading: one record per change of the content's `wanted`, its times
    // in ms after that change, negative before it. `map` when the content
    // last asked its layer to map (`shown`) and `window` when a Qt window
    // last came to hold it, each read at the change while it holds, null
    // while it does not (Quickshell builds a new window on each show,
    // Bubble.qml's `shown`), `listening` the first `orbPhase` of listening,
    // `polish` the first
    // afterAnimating after that with `restPolish`, the `rest` that frame
    // draws, `swap` the first frameSwapped with `restSwap`, `presented` the
    // first presentation feedback, `end` when `rest` reaches its target,
    // `hidden` when a close stops showing, and `swaps`, [ms, rest] for each
    // frameSwapped up to the first one after `end`, `rest` the value that
    // frame drew (null where no polish was paired with it). Each
    // afterAnimating queues the `rest` it polished; each afterSynchronizing
    // takes the oldest, the value its frame syncs, as Bubble.qml's
    // approvalPolished and approvalSynchronized pair them; and each
    // frameSwapped records the last synced value. Read at delivery, `rest`
    // can already be an animation step past the frame. afterAnimating runs
    // on the GUI thread before the sync; frameSwapped is emitted on the
    // render thread once a frame is queued, so its time here is the GUI
    // thread's delivery, which a busy GUI thread delays:
    // doc.qt.io/qt-6/qquickwindow.html#afterAnimating
    // doc.qt.io/qt-6/qquickwindow.html#frameSwapped.
    // Presentation feedback is asked only while the host's frame is pending
    // (LayerHost.qml framePending), so a close records none.
    // Until that first swap after `end`, a record also keeps where the GUI
    // thread's time went, since a frameSwapped delivered late shows only
    // that it was busy: `ticks`, each afterAnimating, the start of a frame
    // on the GUI thread; `states`, [ms, capture kind, turn end] for each
    // change of the service's sessionState, the turn end being when a
    // Qt.callLater queued at the change ran, after the rest of that
    // daemon read and every binding it set off, and after any event queued
    // before it, so an upper bound; `writes`, each status write that
    // changed the watched plugin's record; and `bytes`, that record's size
    // at the `wanted` change, which every whole-status copy a write or a
    // `status.values` read takes scales with (PluginStatus.valuesOf).
    property Item orbMotionItem: null
    property string orbMotionPlugin: ""
    property var orbMotionRecords: []
    property var orbMotionCurrent: null
    readonly property QtObject orbMotionWindow: orbMotionItem === null ? null : orbMotionItem.Window.window
    readonly property QtObject orbMotionHost: orbMotionItem === null ? null : orbMotionItem.QsWindow.window
    property double orbMotionMapAt: 0
    property double orbMotionWindowAt: 0
    property var orbMotionPolished: []
    property var orbMotionDrawn: null
    function orbMotionSince() { return Date.now() - root.orbMotionCurrent.at; }
    onOrbMotionWindowChanged: {
        root.orbMotionWindowAt = Date.now();
        root.orbMotionPolished = [];
        root.orbMotionDrawn = null;
        const record = root.orbMotionCurrent;
        if (record !== null && record.window === null && orbMotionWindow !== null) record.window = root.orbMotionSince();
    }
    Connections {
        target: root.orbMotionItem
        function onWantedChanged() {
            const item = root.orbMotionItem;
            const at = Date.now();
            const held = PluginStatus.recordOf(root.orbMotionPlugin);
            root.orbMotionCurrent = { phase: item.wanted ? "open" : "close", at: at, glass: Theme.glassFor("jarvis", false).on,
                bytes: held === null ? null : held.bytes, ticks: [], states: [], writes: [],
                map: item.shown ? root.orbMotionMapAt - at : null,
                window: root.orbMotionWindow === null ? null : root.orbMotionWindowAt - at,
                listening: item.orbPhase === "listening" ? 0 : null, polish: null, restPolish: null, swap: null, restSwap: null,
                presented: null, end: null, hidden: null, done: false, swaps: [] };
            root.orbMotionRecords.push(root.orbMotionCurrent);
        }
        function onRestChanged() {
            const record = root.orbMotionCurrent;
            if (record === null || record.end !== null) return;
            if (root.orbMotionItem.rest === (record.phase === "open" ? 1 : 0)) record.end = root.orbMotionSince();
        }
        function onOrbPhaseChanged() {
            const record = root.orbMotionCurrent;
            if (record !== null && record.listening === null && root.orbMotionItem.orbPhase === "listening") record.listening = root.orbMotionSince();
        }
        function onShownChanged() {
            if (root.orbMotionItem.shown) root.orbMotionMapAt = Date.now();
            const record = root.orbMotionCurrent;
            if (record !== null && record.phase === "close" && !root.orbMotionItem.shown) record.hidden = root.orbMotionSince();
        }
    }
    Connections {
        target: root.orbMotionWindow
        function onAfterAnimating() {
            root.orbMotionPolished.push(root.orbMotionItem.rest);
            const record = root.orbMotionCurrent;
            if (record !== null && !record.done) record.ticks.push(root.orbMotionSince());
            if (record === null || record.polish !== null || record.window === null) return;
            record.polish = root.orbMotionSince();
            record.restPolish = root.orbMotionItem.rest;
        }
        function onAfterSynchronizing() {
            root.orbMotionDrawn = root.orbMotionPolished.length === 0 ? null : root.orbMotionPolished.shift();
        }
        function onFrameSwapped() {
            const record = root.orbMotionCurrent;
            if (record === null || record.done) return;
            const at = root.orbMotionSince(), drawn = root.orbMotionDrawn;
            const rest = drawn === null ? null : Math.round(drawn * 1000) / 1000;
            if (record.swap === null) {
                record.swap = at;
                record.restSwap = rest;
            }
            record.swaps.push([at, rest]);
            record.done = record.end !== null;
        }
    }
    Connections {
        target: root.orbMotionHost
        function onFeedbackPresented(serial) {
            const record = root.orbMotionCurrent;
            if (record !== null && record.presented === null) record.presented = root.orbMotionSince();
        }
    }
    Connections {
        target: root.orbMotionItem === null ? null : root.orbMotionItem.service
        function onSessionStateChanged() {
            const record = root.orbMotionCurrent;
            if (record === null || record.done) return;
            const state = root.orbMotionItem.service.sessionState;
            const entry = [root.orbMotionSince(), state === null ? null : state.capture.kind, null];
            record.states.push(entry);
            Qt.callLater(() => { entry[2] = Date.now() - record.at; });
        }
    }
    Connections {
        target: PluginStatus
        function onSerialChanged() {
            const record = root.orbMotionCurrent;
            if (record === null || record.done) return;
            const held = PluginStatus.recordOf(root.orbMotionPlugin);
            if (held !== null && held.serial === PluginStatus.serial) record.writes.push(root.orbMotionSince());
        }
    }

    function shortcutRegistry() {
        // The capability's key-capture alias identifies its one live registry.
        const registry = childReader.findChild(Capabilities, "vgs-shortcut-registry");
        const capture = Capabilities.keyCapture;
        return registry instanceof ShortcutRegistry && capture !== null && registry.keyCapture === capture ? registry : null;
    }

    function registeredShortcut(registry, pluginId, name) {
        const target = registry.shortcuts[pluginId + ":" + name];
        return target instanceof GlobalShortcut && target.appid === pluginId && target.name === name
            && typeof target.handler === "function" ? target : null;
    }

    Scope {
        id: notificationKeyProbe

        property GlobalShortcut shortcut: null
        property var originalHandler: null
        property var observedHandler: null

        function start() {
            if (observedHandler !== null) return "refused: notification-key-trace=busy";
            const service = (Plugins.built.service || []).find(row => row.id === "vgs.notifications" && row.kind === "service");
            const registry = root.shortcutRegistry();
            const target = registry === null ? null : root.registeredShortcut(registry, "vgs.notifications", "inbox");
            if (service === undefined || service.instance === null || target === null)
                return "refused: notification-key-trace=owner-absent";
            const instance = service.instance;
            // ShortcutRegistry calls its stored handler directly from onPressed.
            // Record before that same callback can open or close the panel.
            const original = target.handler;
            const wrapper = function(...args) {
                console.log("notification-key-event:" + JSON.stringify({ event: "inbox-callback", at_ms: Date.now(), panelOpen: instance.panelOpen }));
                return original.apply(this, args);
            };
            target.handler = wrapper;
            if (target.handler !== wrapper) return "refused: notification-key-trace=handler-install";
            originalHandler = original;
            observedHandler = wrapper;
            shortcut = target;
            return "ok";
        }

        function stop() {
            if (shortcut !== null) {
                if (shortcut.handler !== observedHandler) return "refused: notification-key-trace=handler-replaced";
                shortcut.handler = originalHandler;
                if (shortcut.handler !== originalHandler) return "refused: notification-key-trace=handler-restore";
            }
            shortcut = null;
            observedHandler = null;
            originalHandler = null;
            return "ok";
        }

        Component.onDestruction: if (shortcut !== null) stop()
    }

    Scope {
        id: keyHintsProbe

        readonly property string pluginId: "vgs.keyhints"
        property GlobalShortcut shortcut: null
        property var originalHandler: null
        property var timedHandler: null
        property bool awaitingFrame: false
        property string earlyHide: "idle"
        readonly property Item observedItem: shortcut !== null || earlyHide === "armed" ? currentItem() : null
        readonly property QtObject nativeWindow: shortcut === null || observedItem === null ? null : observedItem.Window.window
        readonly property Item firstView: {
            if (earlyHide !== "armed" || observedItem === null) return null;
            const views = root.descendants(observedItem).filter(child => child.firstViewRoot === true);
            return views.length === 1 ? views[0] : null;
        }

        function currentItem() {
            const host = Plugins.hosts.window;
            return host === undefined ? null : host.instances[pluginId] || null;
        }

        function startTiming() {
            if (shortcut !== null || earlyHide === "armed" || currentItem() !== null)
                return "refused: keyhints-timing=busy";
            const registry = root.shortcutRegistry();
            if (registry === null) return "refused: keyhints-timing=registry-identity";
            const target = root.registeredShortcut(registry, pluginId, "toggle");
            if (target === null) return "refused: keyhints-timing=shortcut-identity";
            // The pinned engine emits pressedChanged after pressed. Wrap the
            // callback that ShortcutRegistry invokes on pressed to include the
            // synchronous build in the sample (2b4501a, global_shortcuts/qml.cpp).
            const original = target.handler;
            const wrapper = function(...args) {
                if (!keyHintsProbe.awaitingFrame && keyHintsProbe.currentItem() === null) {
                    keyHintsProbe.awaitingFrame = true;
                    console.info("keyhints-timing: shortcut=" + Date.now());
                }
                return original.apply(this, args);
            };
            target.handler = wrapper;
            if (target.handler !== wrapper) return "refused: keyhints-timing=handler-install";
            originalHandler = original;
            timedHandler = wrapper;
            shortcut = target;
            return "ok";
        }

        function stopTiming() {
            if (shortcut === null) return timedHandler === null ? "ok" : "refused: keyhints-timing=shortcut-gone";
            if (shortcut.handler !== timedHandler) return "refused: keyhints-timing=handler-replaced";
            shortcut.handler = originalHandler;
            if (shortcut.handler !== originalHandler) return "refused: keyhints-timing=handler-restore";
            shortcut = null;
            timedHandler = null;
            originalHandler = null;
            awaitingFrame = false;
            return "ok";
        }

        function armEarlyHide() {
            if (shortcut !== null || earlyHide === "armed" || currentItem() !== null)
                return "refused: keyhints-early-hide=busy";
            earlyHide = "armed";
            return "ok";
        }

        Component.onDestruction: if (shortcut !== null) stopTiming()

        Connections {
            // AppWindow defers show until after its host has registered the
            // item. Follow the native window before its first swap.
            // https://doc.qt.io/qt-6/qml-qtquick-window.html#frameSwapped-signal
            target: keyHintsProbe.nativeWindow
            function onFrameSwapped() {
                if (!keyHintsProbe.awaitingFrame) return;
                const at = Date.now();
                keyHintsProbe.awaitingFrame = false;
                console.info("keyhints-timing: frame=" + at);
            }
        }

        Connections {
            target: keyHintsProbe.firstView === null ? null : keyHintsProbe.firstView.latch
            function onFired() {
                const view = keyHintsProbe.firstView;
                if (view === null || !view.first || view.settled) {
                    keyHintsProbe.earlyHide = "refused: keyhints-early-hide=no-deferred-rows";
                    return;
                }
                // FirstView queues its step from this same signal. Hide
                // before that callLater can build any of the deferred rows.
                keyHintsProbe.earlyHide = keyHintsProbe.observedItem.shell.surfaces.hide("window");
            }
        }
    }

    // The instance a row reads, built whole: a FirstView in it
    // (shell/Ui/layout/FirstView.qml) builds its later parts after the
    // first frame, and a reader of the page reads every shown part, so
    // each view the lookup reaches builds its shown parts now through
    // its own ensureAll, a block whose load is in flight included, since
    // its height would land after the read. A hidden part, such as a
    // hidden tab's page, builds when it shows. open-split reads its
    // figures from stamps and reads through here only once every view has
    // settled. A row that checks the
    // deferral itself reads the instance as built (`readAsBuilt`).
    property bool readAsBuilt: false
    function instance(hostKey, id) {
        const rows = Plugins.built[hostKey] || [];
        const row = rows.find(r => r.id === id);
        if (row === undefined) return null;
        if (row.instance !== null && !root.readAsBuilt) buildViews(row.instance);
        return row.instance;
    }
    function buildViews(item) {
        const found = [item];
        for (let i = 0; i < found.length; i++) {
            const node = found[i];
            if (node.firstViewRoot === true) node.ensureAll();
            for (const child of node.children || []) found.push(child);
        }
    }

    // Whether OBJECT or an object under it is still settling: an Image whose
    // asynchronous load is in flight, or a WatchedFile (shell/Commons) with
    // a read in flight, read through its `inRead`. A WatchedFile is a Scope,
    // no Item: an Item keeps such objects in `resources`, not `children`
    // (doc.qt.io/qt-6/qml-qtquick-item.html#resources-prop), and a Scope's
    // default property is its `children` list of QtObjects
    // (quickshell.org/docs/v0.3.1/types/Quickshell/Scope), so both are walked.
    function settling(object) {
        const found = [object];
        for (let i = 0; i < found.length; i++) {
            const node = found[i];
            if (node instanceof Image && node.status === Image.Loading) return true;
            if (node.inRead === true) return true;
            for (const child of node.children || []) found.push(child);
            for (const child of node.resources || []) found.push(child);
        }
        return false;
    }

    // An item and every item under it. A layer content that lends its
    // plates to a window of their own (LayerHost.qml `plateLayer`) holds
    // them there, outside its children, so the walk takes them too.
    function descendants(item) {
        const found = [item];
        const seen = new Set(found);
        for (let i = 0; i < found.length; i++) {
            const plates = found[i].plateLayer;
            for (const child of (found[i].children || []).concat(plates ? [plates] : [])) {
                if (seen.has(child)) continue;
                seen.add(child);
                found.push(child);
            }
        }
        return found;
    }

    function layerContents(id) {
        const items = [];
        for (const entry of Layers.entries)
            if (entry.pluginId === id)
                for (const name of Object.keys(entry.screens))
                    items.push(entry.screens[name]);
        return items;
    }

    function choiceFieldKey(item, boundary) {
        for (let parent = item.parent; parent !== null && parent !== boundary; parent = parent.parent)
            if (typeName(parent) === "ChoiceField") return parent.key;
        return "";
    }

    // The setup work the shown tab of a plugin's page draws: the rows of
    // Needs attention in drawn order, then each step and optional tool that
    // stands beside a setting. `kind` is the row's kind in Needs attention
    // (SetupState.setupProblems), "" beside a setting; `text` is the value a
    // step beside a setting states with no chip, and `tui` the screen a
    // button opens, "" for another route.
    function setupWork(item) {
        const shown = descendants(item).filter(child => child.visible && child.modelData !== undefined && child.modelData !== null && child.modelData.slot !== undefined);
        const held = shown.filter(child => child.modelData.buttons !== undefined).concat(shown.filter(child => child.modelData.buttons === undefined));
        return held.map(host => {
            const field = host.modelData.buttons === undefined ? host.item : host;
            const parts = descendants(field).filter(child => child.visible);
            const badges = parts.filter(child => typeName(child) === "Badge");
            const buttons = parts.filter(child => child instanceof Ui.Button || typeName(child) === "RowAction");
            const inside = child => badges.concat(buttons).some(owner => descendants(owner).indexOf(child) !== -1);
            return {
                key: host.modelData.key,
                kind: host.modelData.kind !== undefined && field === host ? host.modelData.kind : "",
                label: host.modelData.label ?? field.label ?? "",
                text: field.text ?? "",
                chips: badges.map(badge => [badge.text, badge.tone]),
                buttons: buttons.map(button => {
                    const line = button.modelData ?? button.button ?? null;
                    return { text: button.text || button.label || "", tui: line === null ? "" : line.name, tone: line === null ? "" : line.tone, enabled: button.enabled, filled: button.variant === "primary" };
                }),
                lines: root.displayedTextItems(field).filter(child => !inside(child)).map(child => root.displayedText(child))
                    .filter(text => text !== "" && text !== field.label && text !== field.text)
            };
        });
    }

    // The rows of a plugin page with a Setup tab, which a before picture
    // draws (scripts/sandbox-shots.sh --rev): its steps, or with SETUP false
    // the readings of its other tabs.
    function pageEntryRows(item, setup) {
        const fields = descendants(item).filter(child => child.visible && child.setup === setup && child.entry !== undefined && child.entry !== null && child.action !== undefined);
        return fields.map(field => {
            const shown = descendants(field).filter(child => child.visible);
            const value = shown.find(child => typeName(child) === "FormRow");
            const inValue = value === undefined ? [] : descendants(value);
            const step = field.action;
            return {
                key: field.entry.key,
                setting: setup ? "" : field.entry.setting,
                field: setup ? "" : choiceFieldKey(field, item),
                label: field.label,
                chips: shown.filter(child => typeName(child) === "Badge").map(badge => [badge.text, badge.tone]),
                buttons: shown.filter(child => typeName(child) === "RowAction").map(button => {
                    const action = field.asideAction !== null && button.text === field.asideLabel ? field.asideAction : step;
                    return { text: button.text, tui: action === null ? "" : action.name, tone: button.tone, enabled: button.enabled };
                }),
                lines: root.displayedTextItems(field).filter(child => !root.isSemanticLabel(child)
                    && root.displayedText(child) !== "" && inValue.indexOf(child) === -1).map(child => root.displayedText(child))
            };
        });
    }

    property bool credentialRecordSaved: false
    property var credentialOriginalRecord: null
    property var credentialIdEditor: null
    property string credentialIdDraft: "synthetic-client-id-draft"
    property string credentialSecretDraft: "synthetic-client-secret-draft"

    function credentialLines(item) {
        if (item === null || item.shownPage !== "acme.status/Settings") return null;
        const list = descendants(item).find(child => typeName(child) === "StatusRow" && visibleInTree(child)
            && child.settingsContext === true && child.entry !== null && child.entry.key === "credentials");
        if (list === undefined) return null;
        const lines = descendants(list).filter(child => typeName(child) === "StatusLine" && visibleInTree(child) && child.access !== "");
        const id = lines.find(child => child.label === "Client ID");
        const secret = lines.find(child => child.label === "Client secret");
        return id === undefined || secret === undefined ? null : { id: id, secret: secret };
    }
    function credentialEditor(line) {
        return descendants(line).find(child => child instanceof Ui.TextField && visibleInTree(child));
    }

    // status.set publishes one value at a time. This fixture needs one
    // publication that changes and moves a key list. Judge every value
    // through the production writer, then publish its record once.
    function credentialPublish(values) {
        const manifest = Registry.manifests["acme.status"];
        if (!credentialRecordSaved || manifest === undefined || !Registry.isEnabled("acme.status")) return "fixture-unavailable";
        const keys = Object.keys(values);
        if (keys.length !== 3 || keys.some(key => ["connection", "credentials", "other"].indexOf(key) === -1)) return "fixture-values-refused";
        let result = { values: PluginStatus.valuesOf("acme.status") };
        for (const key of keys) {
            result = PluginLogic.statusWrite(manifest, result.values, key, values[key]);
            if (!result.ok) return result.error;
        }
        PluginStatus.store("acme.status", manifest.__revision, result);
        return "ok";
    }

    function titledPanes(item) {
        return item === null ? [] : descendants(item).filter(child => child instanceof Ui.Pane && child.hasTitle && visibleInTree(child));
    }

    function lastPaneRow(pane) {
        function lastIn(items) {
            const shown = Array.from(items).filter(child => child instanceof Item && child.visible && child.width > 0 && child.height > 0
                && !["TouchpadScroll", "ScrollBar", "SlimScrollBar"].includes(typeName(child)));
            const last = shown[shown.length - 1];
            if (last === undefined) return null;
            if (last instanceof Flickable) return lastIn(last.contentItem.children);
            if (last instanceof Ui.Pane) return last.footerHeight > 0 ? lastIn(last.children[4].children) : lastPaneRow(last);
            // Mounted sections and tab pages wrap their rows in Items and
            // FocusScopes. Measure the last row, not that entire page.
            if (last instanceof Column || last instanceof Grid || last instanceof GridLayout || last instanceof FocusScope
                || last instanceof Loader || typeName(last) === "QQuickItem" || typeName(last) === "CardScroll")
                return lastIn(last.children) || last;
            return last;
        }
        const wrapper = pane.scrollArea.contentItem.children.find(child => typeName(child) !== "TouchpadScroll");
        return wrapper === undefined || wrapper.children.length === 0 ? null : lastIn(wrapper.children[0].children);
    }

    function paneScrolls(pane) {
        const views = [pane.scrollArea];
        const row = lastPaneRow(pane);
        for (let at = row === null ? null : row.parent; at !== null && at !== pane.parent; at = at.parent)
            if (at instanceof Flickable && at !== pane.scrollArea) views.push(at);
        return views;
    }

    function reachLastPaneRow(pane) {
        for (const view of paneScrolls(pane)) view.contentY = Math.max(0, view.contentHeight - view.height);
        const row = lastPaneRow(pane);
        // A nested transcript can leave blank room after its last entry.
        // Use the shipped reveal path to reach that entry in each outer view.
        for (let at = row === null ? null : row.parent; at !== null && at !== pane.parent; at = at.parent)
            if (at instanceof Flickable && typeof at.reveal === "function") at.reveal(row);
    }

    function paneContentFacts(pane) {
        const view = pane.scrollArea;
        const row = lastPaneRow(pane);
        const top = row === null ? null : row.mapToItem(view, 0, 0).y;
        const bottom = row === null ? null : top + row.height;
        const footer = pane.children[4];
        const clips = row === null ? [] : paneScrolls(pane).map(child => {
            const rowY = row.mapToItem(child, 0, 0).y;
            // Pane extends its viewport into reserved ring room. Content
            // must fit the actual clip; the row's ring margin is separate.
            const inset = child.focusInset === undefined ? 0 : child.focusInset + child.clipPadding;
            const ringInset = child === view ? pane.ringRoom : inset;
            return { type: typeName(child), top: rowY, bottom: rowY + row.height, height: child.height,
                clipInset: inset, ringInset: ringInset,
                fits: rowY >= inset - 0.5 && rowY + row.height <= child.height - inset + 0.5,
                ringFits: rowY >= ringInset - 0.5 && rowY + row.height <= child.height - ringInset + 0.5 };
        });
        return {
            title: pane.title,
            titleTexts: root.displayedTextItems(pane.children[0]).map(child => root.displayedText(child)).filter(text => text !== ""),
            container: pane.container,
            paneHeight: pane.height,
            requestedHeight: pane.uncappedHeight,
            titleSpace: Theme.stack.titleSpace,
            titleBlockBottom: pane.children[0].y + pane.children[0].height,
            footerTop: footer.y,
            bodyHeight: pane.bodyContentHeight,
            viewportHeight: view.height,
            contentHeight: view.contentHeight,
            contentY: view.contentY,
            overflow: view.overflowing,
            scrollbarVisible: view.bar.visible,
            scrollbarOpacity: view.bar.opacity,
            scrollbarFade: Theme.scrollArea.fade,
            nestedScrolls: paneScrolls(pane).filter(child => child !== view).map(child => ({
                type: typeName(child), height: child.height, contentHeight: child.contentHeight, contentY: child.contentY,
                overflow: child.contentHeight > child.height, scrollbarVisible: child.bar === undefined ? null : child.bar.visible
            })),
            lastRowType: row === null ? null : typeName(row),
            lastRowTexts: row === null ? [] : root.displayedTextItems(row).map(child => root.displayedText(child)).filter(text => text !== ""),
            lastRowTop: top,
            lastRowBottom: bottom,
            lastRowClips: clips,
            lastRowVisible: clips.every(child => child.fits),
            lastRowRingMarginFits: clips.every(child => child.ringFits),
            footerBottom: footer.y + footer.height,
            footerFits: footer.y + footer.height <= pane.height - pane.contentInset + 0.5
        };
    }

    function shownScrollAreas(item) {
        const shown = child => { for (let at = child; at !== null; at = at.parent) if (!at.visible) return false; return true; };
        const isScroll = child => child.bar !== undefined && child.contentY !== undefined;
        const nested = child => {
            for (let at = child.parent; at !== null && at !== item; at = at.parent)
                if (isScroll(at) && shown(at)) return true;
            return false;
        };
        return root.descendants(item).filter(child => isScroll(child) && shown(child) && !nested(child) && child.mapToItem(item, 0, 0).x >= 0 && child.mapToItem(item, 0, 0).x < item.width);
    }

    // The first visible, enabled item named `type` whose `text` is `text`
    // under an instance, or null.
    function textItem(hostKey, id, type, text) {
        const item = root.instance(hostKey, id);
        if (item === null) return null;
        const found = root.descendants(item).find(child => root.matchesType(child, type) && root.reads(child, text) && child.visible && child.enabled);
        return found === undefined ? null : found;
    }

    // The first visible, enabled item named `type` whose `property` reads
    // `value` in a plugin's layer copies, sorted by screen, or null.
    function layerItem(id, type, property, value) {
        for (const entry of Layers.entries.filter(e => e.pluginId === id))
            for (const screen of Object.keys(entry.screens).sort()) {
                const found = root.descendants(entry.screens[screen]).find(child => root.matchesType(child, type) && String(child[property]) === value && child.visible && child.enabled);
                if (found !== undefined) return found;
            }
        return null;
    }

    // The first visible, enabled item named `type` whose `text`, `name`
    // for an icon, `label` for an icon button or `currentText` for a
    // Select is `text` inside the first visible item named
    // `scopeType` that draws `scopeText`, under an instance, or null: one
    // row's button among rows that each draw a button with the same text.
    function scopedItem(hostKey, id, scopeType, scopeText, type, text) {
        const item = root.instance(hostKey, id);
        if (item === null) return null;
        const draws = node => root.descendants(node).some(child => root.visibleInTree(child) && root.displayedText(child) === scopeText);
        const scope = root.descendants(item).find(child => root.matchesType(child, scopeType) && child.visible && draws(child));
        if (scope === undefined) return null;
        // A null text lets a property reader follow the same control as its value changes.
        const found = root.descendants(scope).find(child => root.matchesType(child, type) && (text === null || root.reads(child, text)) && child.visible && child.enabled);
        return found === undefined ? null : found;
    }

    // The first visible, enabled item named `type` that reads `text`
    // (reads) inside an open overlay of an instance, a Menu, a Popover or a
    // Select's list, whose content lives in its own popup window, found
    // through the overlay's AnchorTracker; inside the first item named
    // `scopeType` that draws `scopeText` when `scopeType` is not empty, as
    // scopedItem scopes. null when there is none.
    function popupOf(owner) {
        const anchored = owner.tracker !== undefined && owner.tracker !== null ? owner.tracker.popup : null;
        if (anchored !== null && anchored !== undefined) return anchored;
        // ModalDialog's Loader owns an OverlaySurface rather than a
        // visual child. Read its content through the same popup queries.
        return owner instanceof Loader && owner.item !== null && !(owner.item instanceof Item)
            && owner.item.contentItem !== undefined ? owner.item : null;
    }

    function popupItem(hostKey, id, scopeType, scopeText, type, text) {
        const item = root.instance(hostKey, id);
        if (item === null) return null;
        const draws = node => root.descendants(node).some(child => root.visibleInTree(child) && root.displayedText(child) === scopeText);
        for (const owner of root.descendants(item)) {
            const popup = root.popupOf(owner);
            if (popup === null || popup === undefined || !popup.visible) continue;
            let within = popup.contentItem;
            if (scopeType !== "") {
                const scope = root.descendants(within).find(child => root.matchesType(child, scopeType) && root.visibleInTree(child) && draws(child));
                if (scope === undefined) continue;
                within = scope;
            }
            const found = root.descendants(within).find(child => root.matchesType(child, type) && root.reads(child, text) && root.visibleInTree(child) && child.enabled);
            if (found !== undefined) return found;
        }
        return null;
    }

    // Plain displayed text belongs to the link control; its child Text
    // contains styling markup. Scope discovery and target reads share it.
    function displayedText(child) {
        return child instanceof Ui.LinkText ? child.plain : child instanceof Text ? child.text : undefined;
    }

    // A semantic label is the current label control, never a painted Text
    // which happens to use the same typography role.
    function isSemanticLabel(item) {
        return item instanceof Ui.InfoButton && item instanceof Ui.LinkText;
    }
    function isDisplayedOwner(item) {
        if (!(item instanceof Ui.LinkText) && !(item instanceof Text)) return false;
        for (let at = item.parent; at !== null && at !== undefined; at = at.parent)
            if (at instanceof Ui.LinkText) return false;
        return true;
    }
    function displayedTextItems(item, includeHidden) {
        if (item === null || item === undefined || (!includeHidden && !root.visibleInTree(item))) return [];
        if (item instanceof Ui.LinkText || item instanceof Text) return [item];
        return [].concat(...Array.from(item.children || []).map(child => root.displayedTextItems(child, includeHidden)));
    }
    function displayedTextRenderer(item) {
        return item instanceof Ui.LinkText ? item.labelItem : item instanceof Text ? item : null;
    }
    function semanticLabelItems(item, includeHidden) {
        return root.displayedTextItems(item, includeHidden).filter(child => root.isSemanticLabel(child));
    }
    function displayedFacts(item) {
        const owner = root.isDisplayedOwner(item);
        return { semanticLabel: root.isSemanticLabel(item), displayedOwner: owner,
            words: owner ? root.displayedText(item) : null };
    }
    // Requested properties are component data, even when named "words".
    // Only the reserved @display namespace requests a derived reader fact;
    // it cannot be confused with a QML property identifier.
    function propertyValue(item, name) {
        let value = item;
        if (name.startsWith("@display.")) {
            const key = name.slice("@display.".length);
            const facts = root.displayedFacts(item);
            if (!Object.prototype.hasOwnProperty.call(facts, key))
                throw new Error("probe-property: unknown-display-fact=" + key);
            value = facts[key];
        } else {
            for (const key of name.split("."))
                value = value === null || value === undefined ? undefined : value[key];
        }
        return value !== null && typeof value === "object" && "hslHue" in value ? value.toString() : value;
    }

    // The modal and its loaded body are private scene shape. Only this
    // owner crosses that boundary; rows query titles and parsed targets.
    function helpModal(label) {
        if (!root.isSemanticLabel(label)) return null;
        const dialogs = root.descendants(label).filter(child => child instanceof Ui.ModalDialog);
        return dialogs.length === 1 ? dialogs[0] : null;
    }
    function modalSurface(modal) {
        if (modal === null || !modal.shown) return null;
        const surfaces = Array.from(modal.children).filter(child => child instanceof Loader && child.item !== null
            && child.item.contentItem !== undefined).map(child => child.item);
        return surfaces.length === 1 && surfaces[0].visible ? surfaces[0] : null;
    }
    function modalCard(modal) {
        const surface = root.modalSurface(modal);
        if (surface === null) return null;
        const cards = root.descendants(surface.contentItem).filter(child => child instanceof Ui.Dialog && root.visibleInTree(child));
        return cards.length === 1 ? cards[0] : null;
    }
    function helpSurface(label) {
        return root.modalSurface(root.helpModal(label));
    }
    function helpDialog(label) {
        return root.modalCard(root.helpModal(label));
    }
    function helpParagraphItems(label) {
        const modal = root.helpModal(label), surface = root.helpSurface(label);
        if (modal === null || surface === null) return [];
        const loaders = root.descendants(surface.contentItem).filter(child => child instanceof Loader
            && child.item !== null && child.sourceComponent === modal.body);
        if (loaders.length !== 1) return [];
        return root.displayedTextItems(loaders[0].item).filter(child => child instanceof Ui.LinkText && !root.isSemanticLabel(child));
    }
    function helpLabel(item, title) {
        const labels = root.semanticLabelItems(item, true).filter(child => root.displayedText(child) === title
            && (root.visibleInTree(child) || child.infoOpen));
        return labels.length === 0 ? null : labels.length === 1 ? labels[0] : "error: help-labels=" + labels.length;
    }
    function helpParagraph(item, title, page) {
        const label = root.helpLabel(item, title);
        if (label === null || typeof label === "string") return label;
        const paragraphs = root.helpParagraphItems(label).filter(child =>
            PageReference.references(child.text).links.some(link => link.page === page));
        return paragraphs.length === 0 ? null : paragraphs.length === 1 ? paragraphs[0] : "error: help-paragraphs=" + paragraphs.length;
    }

    // Whether an item reads `text`: its display text, icon name, button
    // label, or a Select's current choice.
    function reads(child, text) {
        if (root.isSemanticLabel(child)) return root.displayedText(child) === text;
        return root.displayedText(child) === text || child.text === text || child.name === text || child.label === text || child.currentText === text;
    }

    // The window box of the first visible item named `type` under an
    // instance that reads `text` (reads), and enabled when `enabledOnly`
    // holds, or "absent".
    function namedItem(hostKey, id, type, name) {
        const item = root.instance(hostKey, id);
        if (item === null) return null;
        return root.descendants(item).find(child => root.matchesType(child, type) && child.objectName === name && child.visible && child.enabled) ?? null;
    }

    function labelledBox(hostKey, id, type, text, enabledOnly) {
        const item = root.instance(hostKey, id);
        if (item === null) return "absent";
        const found = root.descendants(item).find(child => root.matchesType(child, type) && root.reads(child, text) && child.visible && (child.enabled || !enabledOnly));
        return found === undefined ? "absent" : root.json(root.pointerBox(found, false));
    }

    function fieldOf(panel, id, key) {
        return descendants(panel).find(item => item.pluginId === id && item.key === key && typeof item.apply === "function") || null;
    }

    // A Select's list as drawn: whether it is open, the texts its open
    // window shows, the entries it can choose and its `emptyText`.
    function selectList(select) {
        const content = select.tracker.popup.contentItem;
        const view = descendants(content).find(child => child instanceof ListView);
        return { open: select.listOpen, empty: select.emptyText,
            lines: select.listOpen ? root.displayedTextItems(content).map(child => root.displayedText(child)).filter(text => text !== "") : [],
            entries: view === undefined ? -1 : view.count };
    }

    function visibleInTree(child) {
        for (let at = child; at !== null; at = at.parent)
            if (at.visible === false) return false;
        return true;
    }

    function geometry(item) {
        if (item === null) return "absent";
        const at = item.mapToGlobal(0, 0);
        return root.json([at.x, at.y, item.width, item.height]);
    }

    function topRoot(item) {
        let at = item;
        while (at !== null && at.parent !== null) at = at.parent;
        return at;
    }

    function chromeRoots() {
        const roots = [];
        const add = item => {
            if (item === null || item === undefined) return;
            const top = root.topRoot(item);
            if (top !== null && roots.indexOf(top) === -1) roots.push(top);
        };
        for (const key of Object.keys(Plugins.built))
            for (const row of Plugins.built[key]) add(row.instance);
        for (const entry of Layers.entries)
            for (const screen of Object.keys(entry.screens).sort()) add(entry.screens[screen]);
        return roots;
    }

    function chromeShown(child) {
        const target = root.typeName(child) === "Tooltip" ? child.anchorItem : child;
        if (target === null || target === undefined || target.width <= 0 || target.height <= 0) return false;
        for (let at = target; at !== null; at = at.parent)
            if (at.visible === false) return false;
        const window = target.Window.window;
        if (window === null) return false;
        const onWindow = target.mapToItem(null, 0, 0);
        if (onWindow.x + target.width <= 0 || onWindow.y + target.height <= 0 || onWindow.x >= window.width || onWindow.y >= window.height)
            return false;
        for (let at = target.parent; at !== null; at = at.parent) {
            if (at.clip !== true) continue;
            const pos = target.mapToItem(at, 0, 0);
            if (pos.x + target.width <= 0 || pos.y + target.height <= 0 || pos.x >= at.width || pos.y >= at.height)
                return false;
        }
        return true;
    }

    function clearVisualFocusFrom(item) {
        for (const child of root.descendants(item)) {
            try {
                if (child.visualFocus === true && ("focusReason" in child))
                    child.focusReason = Qt.OtherFocusReason;
            } catch (e) {}
        }
    }

    function chromeWord(clear) {
        const roots = root.chromeRoots();
        if (clear) for (const item of roots) root.clearVisualFocusFrom(item);
        const words = [];
        const add = word => { if (words.indexOf(word) === -1) words.push(word); };
        for (const item of roots) {
            for (const child of root.descendants(item)) {
                const type = root.typeName(child);
                try {
                    if (type === "Tooltip" && child.opened === true && root.chromeShown(child)) add("tooltip");
                    if (type === "FocusRing" && child.visible === true && root.chromeShown(child)) add("focus-ring");
                    // ScrollBar.qml holds full opacity while `active` and
                    // then fades to Theme.scrollArea.idleOpacity, so a bar
                    // short of that opacity has not settled.
                    if (type === "ScrollBar" && child.thumb !== undefined && child.visible === true && root.chromeShown(child)
                        && (child.active === true || child.opacity !== Theme.scrollArea.idleOpacity)) add("scroll-bar");
                } catch (e) {}
            }
        }
        return words.length === 0 ? "clean" : words.join(",");
    }

    // An item's box in its own window's coordinates, as [x, y, w, h]: a
    // layer surface the compositor centres knows no place of its own on the
    // screen, so a row adds the layer's position from `hyprctl layers`.
    // The innermost shown ScrollArea under `item` that holds `target`.
    function scrollAreaHolding(item, target) {
        const areas = root.shownScrollAreas(item).filter(area => root.descendants(area).indexOf(target) !== -1);
        return areas.find(area => !areas.some(other => other !== area && root.descendants(area).indexOf(other) !== -1));
    }
    // revealText moves the target a third of the way down its view.
    function revealIn(item, target) {
        if (item === null || target === null) return "absent";
        const flick = root.scrollAreaHolding(item, target);
        if (flick === undefined) return "unscrolled";
        const y = target.mapToItem(flick.contentItem, 0, 0).y - flick.height / 3;
        flick.contentY = Math.max(0, Math.min(y, flick.contentHeight - flick.height));
        return String(flick.contentY);
    }

    // viewHolding's view: the nearest Flickable ancestor of the first
    // shown item under the instance that reads `text`, or `absent` for no
    // such item, `no-view` for one no Flickable holds.
    function viewOf(hostKey, id, text) {
        const item = root.instance(hostKey, id);
        if (item === null) return "absent";
        const target = root.descendants(item).find(child => root.reads(child, text) && root.visibleInTree(child));
        if (target === undefined) return "absent";
        for (let at = target.parent; at !== null && at !== item.parent; at = at.parent)
            if (at.contentY !== undefined && at.flickableDirection !== undefined) return at;
        return "no-view";
    }

    // dialogCard's items: the one Dialog under the instance and the
    // MouseArea its card holds, the GlassSurface it draws behind its
    // content, or `absent`, `dialogs=<n>` or `no-card-area`.
    function dialogCardArea(hostKey, id) {
        const item = root.instance(hostKey, id);
        if (item === null) return "absent";
        const dialogs = root.descendants(item).filter(child => root.typeName(child) === "Dialog");
        if (dialogs.length !== 1) return "dialogs=" + dialogs.length;
        for (const card of dialogs[0].children) {
            if (root.typeName(card) !== "GlassSurface") continue;
            const area = root.descendants(card).find(child => root.typeName(child) === "QQuickMouseArea");
            if (area !== undefined) return { dialog: dialogs[0], area: area };
        }
        return "no-card-area";
    }

    // Text-only help takes the pointer on its words, not the empty part
    // of a form's label column. Use its first rendered span as a click box.
    function pointerBox(item, global) {
        const spans = root.isSemanticLabel(item) ? item.underlined : [];
        const span = spans.length > 0 ? spans[0] : null;
        const x = span === null ? 0 : span.left;
        const y = span === null ? 0 : span.line * item.linePitch;
        const at = global ? item.mapToGlobal(x, y) : item.mapToItem(null, x, y);
        return [at.x, at.y, span === null ? item.width : span.right - span.left, span === null ? item.height : item.linePitch];
    }
    function pointerHovered(item) {
        return item instanceof Ui.LinkText && item.linked ? item.hoveredLink === true : item.hovered === true;
    }

    function windowBox(item) {
        const at = item.mapToItem(null, 0, 0);
        return [at.x, at.y, item.width, item.height];
    }

    // An item's type name, with the engine's suffixes for a QML-defined type
    // and for one extended in place (a delegate that declares a property of
    // its own) removed.
    function typeName(item) {
        return String(item).split("(")[0].replace(/(_QML(TYPE)?_\d+)+$/, "");
    }

    // A native Text query includes QML types that inherit Text, as the
    // scope's text reader above does. A TextField query finds a
    // PasswordField too. Other declared component queries stay exact.
    function matchesType(item, type) {
        return type === "SemanticLabel" ? root.isSemanticLabel(item) : type === "DisplayedText" ? root.isDisplayedOwner(item)
            : type === "QQuickText" ? item instanceof Text : type === "Field" ? item instanceof Ui.Field : type === "TextField" && item instanceof Ui.PasswordField || typeName(item) === type;
    }

    // How many instances of plugin `id` the core records under `hostKey`.
    function instancesUnder(hostKey, id) {
        return (Plugins.built[hostKey] || []).filter(row => row.id === id).length;
    }

    function read(hostKey, id, property) {
        const item = instance(hostKey, id);
        if (item === null) return "absent";
        const value = item[property];
        const json = root.json(value);
        return json === undefined ? "undefined" : json;
    }

    // Build a disposable host copy from FILE on the focused screen, kept
    // under NAME for popupDrop, with the properties PROPERTIESOF returns for
    // that screen: the made copy, or the answer that refuses it.
    function hostCopy(name, file, propertiesOf) {
        if (name in root.popupCopies) return "loaded";
        const screen = Compositor.focusedScreen();
        if (screen === null) return "refused: screen=none";
        const component = Qt.createComponent("file://" + file);
        if (component.status !== Component.Ready) return IpcPages.answer("error: " + component.errorString().trim().replace(/\n/g, " "));
        const made = component.createObject(root, propertiesOf(screen));
        if (made === null) return "error: create";
        const next = Object.assign({}, root.popupCopies);
        next[name] = made;
        root.popupCopies = next;
        return made;
    }

    function invoke(hostKey, id, name, arg) {
        const item = instance(hostKey, id);
        if (item === null) return "absent";
        // A Settings step as its button hands it to the window (D061):
        // `act` {id, key}, `openTui` {id, name}, `storeSecret` {id, key,
        // account, secret} and `clearSecret` {id, key, account}; each
        // answers the manager.
        if (name === "act") {
            const a = JSON.parse(arg);
            return item.act(a.id, a.key);
        }
        if (name === "openTui") {
            const a = JSON.parse(arg);
            return item.openTui(a.id, a.name);
        }
        if (name === "storeSecret") {
            const a = JSON.parse(arg);
            return item.storeSecret(a.id, a.key, a.account, a.secret);
        }
        if (name === "clearSecret") {
            const a = JSON.parse(arg);
            return item.clearSecret(a.id, a.key, a.account);
        }
        if (name === "applySetting") {
            const a = JSON.parse(arg);
            return IpcPages.answer(item.writeSetting(a.id, a.key, a.value));
        }
        if (name === "fieldChoice" || name === "chooseField" || name === "focusField") {
            const a = JSON.parse(arg);
            const field = fieldOf(item, a.id, a.key);
            if (field === null) return "absent";
            const editor = descendants(field).find(child => typeName(child) === "Select");
            if (editor === undefined) return "no-select";
            if (name === "chooseField") {
                editor.choose(a.index);
                return "chosen";
            }
            if (name === "focusField") {
                // As a Tab gives it, so a row's real key press reaches it.
                editor.forceActiveFocus(Qt.TabFocusReason);
                return editor.activeFocus ? "focused" : "unfocused";
            }
            return root.json({ model: editor.model, index: editor.currentIndex, text: editor.currentText, value: field.value, enabled: editor.enabled,
                shown: editor.contentItem.text, list: root.selectList(editor) });
        }
        if (name === "fieldBoolean" || name === "focusBoolean") {
            const a = JSON.parse(arg);
            const field = fieldOf(item, a.id, a.key);
            if (field === null) return "absent";
            const editor = descendants(field).find(child => typeName(child) === "Switch");
            if (editor === undefined) return "no-switch";
            if (name === "focusBoolean") {
                editor.forceActiveFocus(Qt.TabFocusReason);
                return editor.activeFocus ? "focused" : "unfocused";
            }
            return root.json({ type: field.spec.type, value: field.value, checked: editor.checked, enabled: editor.enabled });
        }
        if (name === "fieldCustom" || name === "editFieldCustom") {
            const a = JSON.parse(arg);
            const field = fieldOf(item, a.id, a.key);
            if (field === null) return "absent";
            const shown = descendants(field).filter(child => visibleInTree(child));
            const editor = shown.find(child => child instanceof TextInput);
            const formatted = editor === undefined || SettingValues.datetimeFormatProblem(editor.text) !== "" ? "" : Qt.formatDateTime(Time.now, editor.text);
            const problem = editor === undefined ? "" : SettingValues.datetimeFormatProblem(editor.text);
            const problemText = problem === "" ? "" : SettingValues.PROBLEM_TEXT[problem];
            const labels = shown.filter(child => root.isDisplayedOwner(child) && child.role === "hint");
            const preview = labels.find(child => formatted !== "" && root.displayedText(child) === formatted) || null;
            const error = labels.find(child => problemText !== "" && root.displayedText(child) === problemText) || null;
            if (name === "editFieldCustom") {
                if (editor === undefined) return "absent";
                editor.forceActiveFocus();
                editor.text = a.text;
                return "edited";
            }
            return root.json({
                visible: editor !== undefined,
                text: editor === undefined ? "" : editor.text,
                preview: preview === null ? "" : root.displayedText(preview),
                formatted: formatted,
                previewBox: preview === null ? [0, 0, 0, 0] : root.windowBox(preview),
                error: problemText !== "" ? problemText : error === null ? "" : root.displayedText(error)
            });
        }
        if (name === "fieldPresetPreviews") {
            const a = JSON.parse(arg);
            const field = fieldOf(item, a.id, a.key);
            if (field === null) return "absent";
            const editor = descendants(field).find(child => typeName(child) === "Select");
            if (editor === undefined) return "no-select";
            const row = item.plugins.find(plugin => plugin.id === a.id);
            if (row === undefined) return "no-plugin";
            const spec = row.schema[a.key];
            const out = [];
            for (let i = 0; i < spec.presets.length; i++) {
                const want = Qt.formatDateTime(Time.now, spec.presets[i].value);
                if (editor.model[i].label !== want) out.push(spec.presets[i].value + "=" + editor.model[i].label + " want=" + want);
            }
            return root.json(out);
        }
        if (name === "openPluginByPointer") {
            // The Settings window's page for plugin ARG, opened as a click
            // opens it, so no keyboard focus ring or tooltip shows. The
            // window takes the focus first: a back button that holds it
            // from a page opened by keys keeps that reason otherwise.
            item.forceActiveFocus(Qt.MouseFocusReason);
            return item.openPlugin(arg, Qt.MouseFocusReason);
        }
        if (name === "focusInstance") {
            // The instance's root takes the keyboard focus as a click on
            // its blank area gives it, so no control draws its focus ring.
            item.forceActiveFocus(Qt.MouseFocusReason);
            for (const child of root.descendants(item))
                if (child !== item && child.focus === true) child.focus = false;
            return item.activeFocus ? "focused" : "unfocused";
        }
        if (name === "listItems" || name === "listAdd" || name === "listRemove" || name === "listApply") {
            // A drawn `list` field of the Settings page (ListField over
            // EntryList): `listItems` reads each drawn item's name and its
            // fields' values, `listAdd` and `listRemove` press its add row
            // and an item's removing control, whose question the row then
            // answers, and `listApply` opens an item and sends one of its
            // fields' drawn editor a value as the editor does.
            const a = JSON.parse(arg);
            const list = descendants(item).find(child => child.pluginId === a.id && child.key === a.key && Array.isArray(child.items));
            if (list === undefined) return "absent";
            // A before picture's tree draws its items without EntryList.
            if (list.rows === undefined) return name === "listItems" ? root.json(list.items) : "no-entry-list";
            const units = descendants(list).filter(child => child.modelData !== undefined && child.removal !== undefined && child.control !== undefined && child.row !== undefined);
            if (name === "listItems") return root.json(units.map(unit => unit.row.item));
            if (name === "listAdd") {
                const add = descendants(list).find(child => child.objectName === "entryAdd");
                if (add === undefined || !add.visible || !add.enabled) return "no-add";
                add.clicked();
                return "clicked";
            }
            const unit = units.find(unit => unit.modelData === a.name);
            if (unit === undefined) return "no-item";
            if (name === "listRemove") {
                if (unit.control === null || !unit.control.enabled) return "no-remove";
                unit.control.clicked();
                return "clicked";
            }
            unit.start();
            const editor = descendants(unit).find(child => child instanceof Ui.SettingField && child.key === a.field);
            if (editor === undefined) return "no-field";
            editor.apply(a.value);
            return "applied";
        }
        if (name === "fieldGeometry") {
            // The Select's chevron can sit well before the row's right edge.
            const a = JSON.parse(arg);
            const field = fieldOf(item, a.id, a.key);
            if (field === null) return "absent";
            const select = descendants(field).find(child => typeName(child) === "Select" && visibleInTree(child));
            return root.geometry(select === undefined ? null : select);
        }
        if (name === "applyKey") {
            // A drawn Keys row's edit, as the row emits it: `key` absent
            // is a reset.
            const a = JSON.parse(arg);
            const row = descendants(item).find(child => child.pluginId === a.id && child.bind !== undefined && child.bind.shortcut === a.shortcut && typeof child.applyKey === "function");
            if (row === undefined) return "absent";
            row.applyKey("key" in a ? a.key : undefined);
            return "applied";
        }
        if (name === "keyField" || name === "focusKeyField" || name === "typeKeyField") {
            // A drawn Keys row's ShortcutField: `keyField` reads it,
            // `focusKeyField` gives it the keyboard focus as a Tab does, and
            // `typeKeyField` opens its text entry as its keyboard button
            // does.
            const a = JSON.parse(arg);
            const row = descendants(item).find(child => child.pluginId === a.id && child.bind !== undefined && child.bind.shortcut === a.shortcut && typeof child.applyKey === "function");
            if (row === undefined) return "absent";
            const field = descendants(row).find(child => typeName(child) === "ShortcutField");
            if (field === undefined) return "no-field";
            const box = descendants(field).find(child => typeName(child) === "QQuickAbstractButton");
            if (box === undefined) return "no-box";
            if (name === "focusKeyField") {
                field.forceActiveFocus(Qt.TabFocusReason);
                return box.activeFocus ? "focused" : "unfocused";
            }
            if (name === "typeKeyField") {
                field.startTyping();
                return field.typing ? "typing" : "not-typing";
            }
            return root.json({ key: field.key, capturing: field.capturing, typing: field.typing, caps: field.caps,
                conflict: field.conflict, notice: field.notice, hint: field.hint, focus: box.activeFocus, visualFocus: box.visualFocus });
        }
        if (name === "applyField" || name === "holdField") {
            const a = JSON.parse(arg);
            const field = fieldOf(item, a.id, a.key);
            if (field === null) return "absent";
            if (name === "applyField") { field.apply(a.value); return "applied"; }
            const editor = descendants(field).find(child => child instanceof TextInput);
            if (editor === undefined) return "absent";
            editor.forceActiveFocus();
            editor.text = a.text;
            editor.cursorPosition = 1;
            heldField = { id: a.id, key: a.key, field: field };
            heldEditor = editor;
            return root.json(windowBox(editor));
        }
        if (name === "heldFieldState") {
            if (heldField === null || heldEditor === null) return "absent";
            return root.json({ same: fieldOf(item, heldField.id, heldField.key) === heldField.field,
                focus: heldEditor.focus, activeFocus: heldEditor.activeFocus,
                text: heldEditor.text, cursor: heldEditor.cursorPosition });
        }
        if (typeof item[name] !== "function") return "no-function";
        const result = item[name](arg);
        return result === undefined ? "" : IpcPages.answer(String(result));
    }

    // A token's QML value as JSON.
    function themeValue(path) {
        let node = Theme;
        for (const key of path.split(".")) {
            if (node === undefined || node === null) return "absent";
            node = node[key];
        }
        return node === undefined ? "absent" : root.json(node);
    }

    IpcHandler {
        target: "smoke"
        function notificationReloadGeneration(): string { return String(root.notificationGeneration); }
        // Return the receipt before the soft reload replaces this handler.
        // https://quickshell.org/docs/v0.3.1/types/Quickshell/Quickshell/
        function notificationReload(): string {
            Qt.callLater(() => Quickshell.reload(false));
            return "ok";
        }

        // inputSurfaces is the hosts' existing raw-window registry; lock
        // surfaces publish their content roots through CoverPresentation.
        // AnchorTracker links reach separate overlay windows, as popupItem
        // does, including overlays opened inside another popup.
        function keyboardFocus(): string {
            const windows = [];
            const seen = [];
            try {
                const pending = Compositor.inputSurfaces.map(record => ({ window: record.window, identity: "" }));
                const secure = Capabilities.covers.secureRoots;
                for (const name of Object.keys(secure).sort())
                    pending.push({ window: secure[name].Window.window, identity: "lock:" + name });
                for (let i = 0; i < pending.length; i++) {
                    const entry = pending[i];
                    const window = entry.window;
                    if (window === null || window === undefined) throw new Error("window-unavailable");
                    if (seen.indexOf(window) !== -1) continue;
                    seen.push(window);
                    const content = window.contentItem;
                    if (content === null || content === undefined) throw new Error("content-unavailable");
                    // QsWindow.window names the shell proxy, whereas
                    // Window.window names its backing QQuickWindow:
                    // quickshell.org/docs/v0.3.1/types/Quickshell/QsWindow/
                    // doc.qt.io/qt-6/qml-qtquick-window.html#window-attached-prop
                    const proxy = content.QsWindow.window;
                    let identity = entry.identity;
                    if (identity === "") {
                        if (proxy === null || proxy === undefined) throw new Error("proxy-unavailable");
                        const owner = proxy instanceof PanelWindow ? proxy.WlrLayershell.namespace
                            : typeof proxy.pluginId === "string" ? proxy.pluginId : root.typeName(proxy);
                        const screen = proxy.screen === null ? "no-screen" : proxy.screen.name;
                        identity = root.typeName(proxy) + ":" + owner + ":" + screen;
                    }
                    // Window.active includes transient-family activation;
                    // activeFocusItem plus Item.activeFocus observes the
                    // item holding keyboard focus instead of focus intent.
                    // doc.qt.io/qt-6/qwindow.html#isActive
                    // doc.qt.io/qt-6/qml-qtquick-window.html#activeFocusItem-prop
                    // doc.qt.io/qt-6/qml-qtquick-item.html#activeFocus-prop
                    const focused = window.activeFocusItem;
                    if (focused === undefined) throw new Error("focus-unavailable");
                    if (focused !== null && focused.activeFocus) windows.push(identity);
                    // Item.resources contains declared non-Item windows;
                    // children alone misses PassivePopup's own surface.
                    // doc.qt.io/qt-6/qml-qtquick-item.html#resources-prop
                    const items = [content];
                    const visited = new Set();
                    for (let j = 0; j < items.length; j++) {
                        const item = items[j];
                        if (visited.has(item)) continue;
                        visited.add(item);
                        // QsMenuOpener.children is a model, not a list of
                        // objects (Quickshell 2b4501a core/qsmenu.hpp).
                        if (item instanceof Item || item instanceof Scope)
                            for (const child of item.children || []) items.push(child);
                        if (item instanceof Item)
                            for (const resource of item.resources) items.push(resource);
                        const tracker = item.tracker;
                        const popup = item instanceof PopupWindow ? item
                            : tracker === undefined || tracker === null ? null : tracker.popup;
                        if (popup === null || popup === undefined || !popup.visible) continue;
                        pending.push({ window: popup.contentItem.Window.window,
                            identity: identity + "/popup:" + root.typeName(item) + ":" + j });
                    }
                }
                return root.json({ status: "read", focused: windows.length > 0, windows: windows.sort() });
            } catch (error) {
                return root.json({ status: "unavailable", focused: windows.length > 0 ? true : null,
                    windows: windows.sort(), reason: error.message });
            }
        }
        function savedFooter(hostKey: string, id: string, operation: string): string { return root.savedFooter(hostKey, id, operation); }
        function captureStageProbe(enabled: bool): string { return root.captureStageProbe(enabled); }
        function captureStageReady(): string { return root.captureStageRefresh(); }
        function displayEventArm(label: string): string { return root.armDisplayEvents(label); }
        function displayEventBoundary(label: string): string {
            if (root.displayEventStatus !== "armed") return "refused: display-events=" + root.displayEventStatus;
            return root.emitDisplayEvent("boundary", "smoke IPC", { label: label })
                ? "ok" : "refused: display-events=" + root.displayEventStatus;
        }
        function displayEventStop(reason: string): string {
            if (root.displayEventStatus !== "armed") return "refused: display-events=" + root.displayEventStatus;
            if (root.encodeDisplayEvent(reason, root.displayEventTerminalReserve / 4) === null) {
                root.endDisplayEvents("overflow", "capacity-stop-reason");
                return "refused: display-events=overflow";
            }
            root.endDisplayEvents("stopped", reason);
            return "ok";
        }
        function displayEventState(): string {
            return JSON.stringify({ schema: "VGS-1714.display-state.v1", instance: root.displayEventInstance,
                status: root.displayEventStatus, reason: root.displayEventReason,
                sequence: root.displayEventSequence, jsonChars: root.displayEventChars });
        }
        function beginRunTrace(key: string): string {
            root.runTraceEvents = [];
            root.runTraceKey = key;
            return "ok";
        }
        function endRunTrace(): string {
            const events = root.runTraceEvents;
            root.runTraceKey = "";
            root.runTraceEvents = [];
            return root.json(events);
        }
        // `busy` while KEY is busy, else the Date.now stamp of its last
        // change to idle, `0` for a key idle since before the probe looked.
        function tuiIdleAt(key: string): string {
            if (root.tuiBusy.indexOf(key) !== -1) return "busy";
            return String(root.tuiIdleStamps[key] ?? 0);
        }
        // The self-test's trace: begin over the bar HOSTKEY names, a mark
        // the runner sets at its input's start, and the events so far.
        function beginJarvisTrace(hostKey: string): string {
            root.jarvisTraceBar = "";
            root.jarvisTraceEvents = [];
            root.jarvisTraceBar = hostKey;
            return "ok";
        }
        function markJarvisTrace(name: string): string {
            if (root.jarvisTraceBar === "") return "off";
            root.traceJarvis("mark", name);
            return "ok";
        }
        function jarvisTrace(): string { return root.json(root.jarvisTraceEvents); }
        // The Confirm key's handler as Service.qml registers it: the request
        // the bubble shows, confirmed as a key press; `none` with none shown.
        function jarvisConfirm(): string {
            const service = root.instance("service", "vgs.jarvis");
            if (service === null) return "absent";
            const hold = service.displayedApproval();
            if (hold === null) return "none";
            service.confirmApproval(hold, "key");
            return "sent";
        }
        function pageChars(): int { return IpcPages.replyChars; }
        // The shell process's value of an environment variable after its
        // pragmas, "" when unset: Quickshell.env reads the process
        // environment, which an Env pragma sets before the engine starts.
        function environment(name: string): string { return Quickshell.env(name) ?? ""; }
        function themeValue(path: string): string { return root.themeValue(path); }
        // Each surface the layer host built for a plugin, sorted by screen:
        // [screen, takes no keyboard, on the overlay layer, clear of
        // reserved space].
        function layerSurfaces(id: string): string {
            const out = [];
            for (const entry of Layers.entries.filter(e => e.pluginId === id))
                for (const name of Object.keys(entry.screens).sort()) {
                    const win = entry.screens[name].QsWindow.window;
                    out.push([name, win.WlrLayershell.keyboardFocus === WlrKeyboardFocus.None, win.WlrLayershell.layer === WlrLayer.Overlay, win.exclusionMode === ExclusionMode.Normal]);
                }
            return root.json(out);
        }
        function layerWindows(id: string): string {
            const out = [];
            for (const entry of Layers.entries.filter(e => e.pluginId === id))
                for (const name of Object.keys(entry.screens).sort()) {
                    const item = entry.screens[name];
                    const win = item.QsWindow.window;
                    out.push({ screen: name, shown: item.shown, visible: win !== null && win.visible,
                        presented: win !== null && win.presented, width: win === null ? 0 : win.width,
                        height: win === null ? 0 : win.height });
                }
            return root.json(out);
        }
        // The per-screen layer hosts shell.qml builds, one per kind and
        // screen, for the leak check's layers reading (scripts/smoke/leaks.sh):
        // { kind, namespace, screen, visible, settling }. `visible` is
        // whether the host window holding the core's instances shows,
        // `settling` the plugins the host should hold that have not come to
        // rest: `<id>=unbuilt` for one the core has not built, the id for
        // one with an image decoding or a file read in flight. A plugin the
        // host does not build, refused or failed at its revision as
        // BackgroundHost's `ids` reads them, is left out. Until the first
        // scan has landed and the user configuration has answered, no
        // plugin has a slot key (Registry.buildRefusal), so every host
        // reads `scan=pending` or `config=pending` in place of its plugins.
        function perScreenLayers(): string {
            const namespaces = { background: "vgs:background", cover: "vgs:cover" };
            const pending = !Registry.scanned ? ["scan=pending"] : Config.notReady === "pending" ? ["config=pending"] : [];
            const out = [];
            for (const kind of Object.keys(namespaces))
                for (const screen of Quickshell.screens) {
                    const hostKey = kind + ":" + screen.name;
                    const rows = (Plugins.built[hostKey] || []).filter(row => row.origin === "core" && row.instance !== null);
                    const settling = pending.slice();
                    for (const id of Registry.enabledOfKind(kind)) {
                        if (Registry.slotKey(id) === "" || Plugins.failedRevision(hostKey, kind, id) === Registry.manifests[id].__revision) continue;
                        const row = rows.find(r => r.id === id);
                        if (row === undefined) settling.push(id + "=unbuilt");
                        else if (root.settling(row.instance)) settling.push(id);
                    }
                    // QsWindow attaches to any Item and its `window` is the
                    // Quickshell window holding it, as layerWindows reads it
                    // (quickshell.org/docs/v0.3.1/types/Quickshell/QsWindow).
                    const visible = rows.some(row => row.instance.QsWindow.window !== null && row.instance.QsWindow.window.visible);
                    out.push({ kind: kind, namespace: namespaces[kind], screen: screen.name, visible: visible, settling: settling });
                }
            return root.json(out);
        }
        function layerWindowRemember(id: string): string {
            const entries = Layers.entries.filter(e => e.pluginId === id);
            if (entries.length !== 1) return "registrations=" + entries.length;
            const entry = entries[0];
            root.rememberedLayers = Object.keys(entry.screens).map(name =>
                ({ serial: entry.serial, name: name, window: entry.screens[name].QsWindow.window }));
            return "ok";
        }
        function layerWindowForget(): string { root.rememberedLayers = []; return "ok"; }
        // Withdraw the host that actually admitted the capture, not the
        // other per-screen copies, which may have no backing window.
        function withdrawPresentedLayer(id: string, property: string): string {
            const windows = root.layerContents(id).map(item => item.QsWindow.window)
                .filter(win => win !== null && win.presented);
            if (windows.length !== 1) return "presented-windows=" + windows.length;
            if (property === "screen") windows[0].targetScreen = null;
            else if (property === "visible") windows[0].visible = false;
            else return "refused: property";
            return "ok";
        }
        // Plant lost map, screen or presentation in the owned sandbox host.
        // Disable/redraw restores its original bindings.
        function layerWindowSet(id: string, property: string, value: bool): string {
            const entries = Layers.entries.filter(e => e.pluginId === id);
            if (entries.length !== 1) return "registrations=" + entries.length;
            for (const name of Object.keys(entries[0].screens)) {
                let win = entries[0].screens[name].QsWindow.window;
                if (win === null) {
                    const remembered = root.rememberedLayers.find(row => row.serial === entries[0].serial && row.name === name);
                    if (remembered !== undefined) win = remembered.window;
                }
                if (win === null) return "no-window";
                if (property === "screen") win.targetScreen = null;
                else if (property === "visible") win.visible = value;
                else if (property === "framePresented") win.framePresented = value;
                else return "refused: property";
            }
            return "ok";
        }
        // Shows or hides the shader of the first active item named TYPE in
        // a plugin's layer copies, as a pixel reader's control.
        function layerShaderSet(id: string, type: string, visible: bool): string {
            const item = root.layerItem(id, type, "active", "true");
            if (item === null) return "absent";
            const shader = root.descendants(item).find(child => child.fragmentShader !== undefined);
            if (shader === undefined) return "missing-shader";
            shader.visible = visible;
            return "ok";
        }
        // A missing LayerHost inputItems binding, planted only in the
        // sandbox instance. A redraw restores the shipped binding.
        function layerInputDrop(id: string): string {
            const entries = Layers.entries.filter(e => e.pluginId === id);
            if (entries.length !== 1) return "registrations=" + entries.length;
            for (const name of Object.keys(entries[0].screens))
                entries[0].screens[name].QsWindow.window.inputItems = [];
            return "ok";
        }
        // The box of the first visible, enabled item named `type` whose
        // `property` reads `value` in a plugin's layer copies, sorted by
        // screen, as [x, y, w, h] in its window, or "absent". A layer the
        // compositor places knows no position of its own, so a row adds the
        // layer's position from `hyprctl layers`.
        function layerItemGeometry(id: string, type: string, property: string, value: string): string {
            const found = root.layerItem(id, type, property, value);
            return found === null ? "absent" : root.json(root.windowBox(found));
        }
        // Whether that item reports the pointer over it: "true", "false",
        // or "absent" with no such item, as itemHovered answers for an
        // instance's item.
        function layerItemHovered(id: string, type: string, property: string, value: string): string {
            const found = root.layerItem(id, type, property, value);
            return found === null ? "absent" : String(found.hovered === true);
        }
        // Every item of a type in a plugin's layer copies, sorted by screen:
        // [screen, [x, y, width, height] in its window, { property: value }]
        // for each property named in the comma list.
        function layerItems(id: string, type: string, properties: string): string {
            const names = properties === "" ? [] : properties.split(",");
            const out = [];
            for (const entry of Layers.entries.filter(e => e.pluginId === id))
                for (const screen of Object.keys(entry.screens).sort())
                    for (const item of root.descendants(entry.screens[screen]).filter(i => root.matchesType(i, type))) {
                        const at = item.mapToGlobal(0, 0);
                        const values = {};
                        // A colour reads as its #aarrggbb name, not its channels.
                        for (const name of names) values[name] = root.propertyValue(item, name);
                        out.push([screen, [Math.round(at.x), Math.round(at.y), Math.round(item.width), Math.round(item.height)], values]);
                    }
            return root.json(out);
        }
        // The notification row's vertical text envelope is ink, not leading.
        // Horizontal edges remain the allocated text column, so an unused
        // line end cannot hide a column alignment or rounded-end regression.
        function layerCardTextSpace(id: string, summary: string): string {
            const card = root.layerItem(id, "NotificationCard", "summary", summary);
            if (card === null) return "absent";
            const lines = root.descendants(card).filter(item => item.visible
                && (item.objectName === "notificationTitleText" && item.text !== ""
                    || item.objectName === "notificationBodyText" && item.lineCount > 0));
            if (lines.length === 0) return "no-text";
            const boxes = lines.map(item => {
                const at = item.mapToItem(card, 0, 0);
                return { left: at.x, right: at.x + item.width,
                    top: at.y + Theme.inkAbove(item), bottom: at.y + item.height - Theme.inkBelow(item) };
            });
            return "top=" + Math.round(Math.min(...boxes.map(box => box.top)))
                + " bottom=" + Math.round(card.height - Math.max(...boxes.map(box => box.bottom)))
                + " left=" + Math.round(Math.min(...boxes.map(box => box.left)))
                + " right=" + Math.round(card.width - Math.max(...boxes.map(box => box.right)))
                + " height=" + Math.round(card.height) + " slot=" + Math.round(card.slotLeft)
                + " pad=" + Math.round(card.pad) + " column=" + Math.round(card.textColumn);
        }
        // The count of visible items named TYPE whose PROPERTY text
        // contains NEEDLE, in a plugin's layer copies.
        function layerItemsWith(id: string, type: string, property: string, needle: string): int {
            let total = 0;
            for (const entry of Layers.entries.filter(e => e.pluginId === id))
                for (const screen of Object.keys(entry.screens).sort()) {
                    for (const item of root.descendants(entry.screens[screen]).filter(i => root.matchesType(i, type) && i.visible))
                        if (String(item[property]).indexOf(needle) !== -1) total += 1;
                }
            return total;
        }
        // The count of visible text items whose text contains NEEDLE under
        // the items named SCOPE whose PROPERTY reads VALUE, in a plugin's
        // layer copies: one card's texts, not those of other cards the
        // layers still hold.
        function layerTextsWithin(id: string, scope: string, property: string, value: string, needle: string): int {
            let total = 0;
            for (const entry of Layers.entries.filter(e => e.pluginId === id))
                for (const screen of Object.keys(entry.screens).sort())
                    for (const holder of root.descendants(entry.screens[screen]).filter(i => root.matchesType(i, scope) && String(i[property]) === value))
                        for (const item of root.displayedTextItems(holder))
                            if (root.displayedText(item).indexOf(needle) !== -1) total += 1;
            return total;
        }
        // Saves the first item of a type in a plugin's layer copies whose
        // property reads the value to PATH as a PNG: the item and its
        // children as its window draws them, without the items under or
        // over it. Answers grabbing, absent, or refused when the item cannot
        // be grabbed now; grabbed() answers the outcome.
        function grabLayerItem(id: string, type: string, property: string, value: string, path: string): string {
            for (const entry of Layers.entries.filter(e => e.pluginId === id))
                for (const screen of Object.keys(entry.screens).sort())
                    for (const item of root.descendants(entry.screens[screen]).filter(i => root.matchesType(i, type) && String(i[property]) === value)) {
                        root.grab = "pending " + path;
                        if (!item.grabToImage(result => root.grab = (result.saveToFile(path) ? "saved " : "unsaved ") + path)) {
                            root.grab = "";
                            return "refused";
                        }
                        return "grabbing";
                    }
            return "absent";
        }
        // pending, saved or unsaved, and the path, for the last grab.
        function grabbed(): string { return IpcPages.answer(root.grab); }
        // Check the effect on the shown card, not whether this instance
        // prepared the bytecode. Qt 6.12's QQuickShaderEffectPrivate::
        // updateShader does not change the manager's status on a cache hit.
        // The GL render case in tst_glasssurface proves the shader paints.
        function glassPass(hostKey: string, id: string, surface: string): string {
            const items = hostKey === "layer" ? root.layerContents(id) : [root.instance(hostKey, id)];
            let bound = false;
            for (const item of items) {
                if (item === null) continue;
                for (const card of root.descendants(item)) {
                    if (!(card instanceof Ui.GlassSurface) || card.surface !== surface || !card.visible) continue;
                    const window = card.Window.window;
                    if (window === null || !window.visible) continue;
                    for (const effect of root.descendants(card)) {
                        if (!(effect instanceof ShaderEffect) || !effect.visible || effect.width <= 0 || effect.height <= 0
                                || !String(effect.fragmentShader).endsWith("/foundation/shaders/glasslens.frag.qsb")) continue;
                        if (effect.status === ShaderEffect.Error) return "shader-error";
                        bound = true;
                    }
                }
            }
            return bound ? "bound" : "absent";
        }
        // A service's ListModel property as a list of rows, each the roles
        // named in the comma list.
        function modelRows(id: string, property: string, roles: string): string {
            const model = root.instance("service", id);
            if (model === null) return "absent";
            const list = model[property];
            const out = [];
            for (let i = 0; i < list.count; i++) {
                const row = list.get(i);
                out.push(roles.split(",").map(r => row[r]));
            }
            return root.json(out);
        }
        // The capture's acknowledgment before changing its private core files.
        function coreWatchState(): string {
            return root.json({ ready: Registry.startCoreRevision !== "", changed: Registry.coreChanged, error: Registry.coreWatchError });
        }
        // The core notice dialog: whether an item in it holds the keyboard
        // focus, and what it draws as { title, message, rows, groups,
        // actions, busy }, `rows` the visible lines under the message and
        // `groups` each chip with the lines under it.
        function noticeFocused(): bool {
            const dialog = Plugins.hosts.notice === undefined ? null : Plugins.hosts.notice.dialog;
            return dialog !== null && root.descendants(dialog).some(child => child.activeFocus);
        }
        // Drive the same message-link signal a drawn reference emits.
        // An empty page activates the first reference in the actual message.
        function noticeReference(page: string, tab: string): string {
            const dialog = Plugins.hosts.notice === undefined ? null : Plugins.hosts.notice.dialog;
            if (dialog === null) return "absent";
            if (page === "") {
                const reference = PageReference.parse(dialog.message);
                if (reference.page === "") return "unlinked";
                page = reference.page;
                tab = reference.tab;
            }
            dialog.messagePageActivated(page, tab);
            return "ok";
        }
        // Hold the open and its answer separately so the row can read the
        // real notice hand-off before probing the file and before acceptance.
        function noticeOrderStart(): string {
            if (root.noticeOrderGate !== null) return "refused: notice-order=busy";
            const host = Plugins.hosts.notice;
            if (host === undefined || host.dialog === null) return "absent";
            const reference = PageReference.parse(host.dialog.message);
            if (PageReference.file(reference.page) === "") return "refused: notice-order=no-file-reference";
            host.activateReference(done => {
                root.noticeOrderGate = { phase: "waiting-to-open", open: () => {
                    root.noticeOrderGate = { phase: "opening" };
                    const reply = Plugins.openReference(reference.page, reference.tab, answer => {
                        root.noticeOrderGate = { phase: "held", answer: answer, release: () => done(answer) };
                    });
                    if (reply !== "ok") {
                        root.noticeOrderGate = null;
                        done(reply);
                    }
                    return reply;
                } };
                return "ok";
            }, { kind: "editor" });
            return root.noticeOrderGate === null ? "refused: notice-order=not-armed" : "ok";
        }
        function noticeOrderPending(): bool {
            const host = Plugins.hosts.notice;
            return host !== undefined && host.reference !== null && host.reference.opening;
        }
        function noticeOrderOpen(): string {
            const gate = root.noticeOrderGate;
            return gate !== null && gate.phase === "waiting-to-open" ? gate.open() : "refused: notice-order=not-armed";
        }
        function noticeOrderHeld(): bool {
            const gate = root.noticeOrderGate;
            return gate !== null && gate.phase === "held" && gate.answer === "ok";
        }
        function noticeOrderRelease(): string {
            const gate = root.noticeOrderGate;
            if (gate === null || gate.phase !== "held") return "refused: notice-order=no-answer";
            root.noticeOrderGate = null;
            gate.release();
            return gate.answer;
        }
        // QsWindow.window gives an Item's shell window; keyboardFocus is
        // WlrLayershell's attached mode (Quickshell v0.3.1 reference).
        function noticeKeyboardMode(): string {
            const dialog = Plugins.hosts.notice === undefined ? null : Plugins.hosts.notice.dialog;
            const win = dialog === null ? null : dialog.QsWindow.window;
            if (win === null) return "absent";
            const mode = win.WlrLayershell.keyboardFocus;
            if (mode === WlrKeyboardFocus.OnDemand) return "on-demand";
            if (mode === WlrKeyboardFocus.Exclusive) return "exclusive";
            return "none";
        }
        // The dialog's box, its title's for `title`, its cancel button's
        // for `dismiss` or the scrim's for
        // `scrim`, in the notice window's coordinates, or "absent" while no
        // notice shows.
        function noticeWindowGeometry(part: string): string {
            const dialog = Plugins.hosts.notice === undefined ? null : Plugins.hosts.notice.dialog;
            if (dialog === null) return "absent";
            if (part === "card") return root.json(root.windowBox(dialog));
            if (part === "scrim") return Plugins.hosts.notice.scrim === null ? "absent" : root.json(root.windowBox(Plugins.hosts.notice.scrim));
            if (part === "dismiss") {
                const index = dialog.entries.findIndex(entry => entry.role === "cancel");
                const button = dialog.buttons()[index];
                return button === undefined || !button.visible || !button.enabled ? "absent" : root.json(root.windowBox(button));
            }
            if (part !== "title") return "refused: part=" + part + " want=card|title|scrim";
            const title = root.displayedTextItems(dialog).find(child => root.displayedText(child) === dialog.title);
            return title === undefined ? "absent" : root.json(root.windowBox(title));
        }
        // How the notice's scrim is drawn, as { visible, opacity, color,
        // scrimToken, token, under }: the colour it draws, `color.scrim`,
        // whether the two are one colour, and whether it paints below the
        // dialog, a lower `z` or the same `z` earlier in their shared
        // parent's `children` (Qt 6 Item.z reference, the order
        // Scrim.washesContent reads); "absent" while no notice shows.
        function noticeScrim(): string {
            const host = Plugins.hosts.notice;
            const scrim = host === undefined ? null : host.scrim;
            if (scrim === null || host.dialog === null) return "absent";
            const kids = scrim.parent === host.dialog.parent ? scrim.parent.children : [];
            const under = kids.length > 0 && (scrim.z < host.dialog.z || (scrim.z === host.dialog.z && kids.indexOf(scrim) < kids.indexOf(host.dialog)));
            return root.json({ visible: scrim.visible, opacity: scrim.opacity, color: String(scrim.color), scrimToken: String(Theme.color.scrim), token: Qt.colorEqual(scrim.color, Theme.color.scrim), under: under });
        }
        // The dialog's height, its window's, and how many of its shown
        // scroll areas overflow, or "absent" while no notice shows.
        function noticeFit(): string {
            const dialog = Plugins.hosts.notice === undefined ? null : Plugins.hosts.notice.dialog;
            if (dialog === null) return "absent";
            let top = dialog;
            while (top.parent !== null) top = top.parent;
            return root.json({ dialog: dialog.height, surface: top.height, overflowing: root.shownScrollAreas(dialog).filter(area => area.overflowing).length });
        }
        // The requirement notice's entry list, in its GroupList's
        // coordinates: each shown entry's ink top and ink bottom
        // (Theme.inkAbove, Theme.inkBelow) and each shown hairline's y and
        // height, in drawn order, or "absent" while no notice draws a
        // GroupList.
        function noticeEntryInk(): string {
            const dialog = Plugins.hosts.notice === undefined ? null : Plugins.hosts.notice.dialog;
            if (dialog === null) return "absent";
            const list = root.descendants(dialog).find(child => root.typeName(child) === "GroupList" && child.visible);
            if (list === undefined) return "absent";
            // The list's own plain Item holds the entries; its other
            // children are the hairlines and their Repeater.
            const column = list.children.find(child => root.typeName(child) === "QQuickItem");
            if (column === undefined) return "absent";
            const byY = (a, b) => a.y - b.y;
            const entries = column.children.filter(child => child.visible && child.width > 0 && child.height > 0).map(child => {
                const y = child.mapToItem(list, 0, 0).y;
                return { y: y, top: y + Theme.inkAbove(child), bottom: y + child.height - Theme.inkBelow(child) };
            }).sort(byY);
            const hairlines = list.children.filter(child => root.typeName(child) === "Divider" && child.visible).map(line => ({ y: line.y, height: line.height })).sort(byY);
            return root.json({ entries: entries.map(e => ({ top: e.top, bottom: e.bottom })), hairlines: hairlines });
        }
        function noticeDrawn(): string {
            const dialog = Plugins.hosts.notice === undefined ? null : Plugins.hosts.notice.dialog;
            if (dialog === null) return "absent";
            const words = root.displayedTextItems(dialog);
            const linkTexts = words.filter(child => child instanceof Ui.LinkText);
            const keyCaps = root.descendants(dialog).filter(child => root.typeName(child) === "KeyCaps" && child.visible);
            const keyTitle = words.find(child => child.role === "subheader");
            const hasAncestor = (item, type) => {
                for (let p = item.parent; p !== null; p = p.parent)
                    if (root.matchesType(p, type)) return true;
                return false;
            };
            const inKeyRow = item => (item.parent !== null && root.descendants(item.parent).some(child => root.typeName(child) === "KeyCaps")) || hasAncestor(item, "KeyCaps") || hasAncestor(item, "Kbd");
            const labels = words.filter(child => !(child instanceof Ui.LinkText) && !inKeyRow(child) && child.role !== "subheader");
            const keyRows = keyCaps.map(cap => {
                const label = root.displayedTextItems(cap.parent).find(child => !hasAncestor(child, "KeyCaps") && !hasAncestor(child, "Kbd"));
                return { shortcut: cap.shortcut, text: label === undefined ? "" : root.displayedText(label) };
            });
            // A requirement notice's entries: each name chip's text, the
            // lines drawn under it in its block, then the state chip
            // beside it. The name chip is the verbatim one, and it shares
            // a row with its state inside the entry's block.
            const groups = root.descendants(dialog).filter(child => root.typeName(child) === "Badge" && child.visible && child.verbatim).map(badge => {
                const block = badge.parent.parent;
                const chips = root.descendants(block).filter(child => root.typeName(child) === "Badge" && child.visible);
                const inChip = item => chips.some(chip => root.descendants(chip).indexOf(item) !== -1);
                const lines = root.displayedTextItems(block).filter(child => !inChip(child));
                return [badge.text, lines.map(line => root.displayedText(line)), chips.filter(chip => chip !== badge).map(chip => chip.text)];
            });
            return root.json({
                title: dialog.title,
                message: dialog.message,
                rows: linkTexts.concat(labels).map(child => root.displayedText(child)).filter(text => text !== dialog.title
                    && text !== PageReference.plain(dialog.message) && !dialog.entries.some(entry => entry.label === text)),
                groups: groups,
                keysTitle: keyTitle === undefined ? "" : root.displayedText(keyTitle),
                keys: keyRows,
                // The button that holds the keyboard, by its text or label.
                focused: (() => {
                    const held = root.descendants(dialog).find(child => child.activeFocus === true && ["Button", "IconButton"].includes(root.typeName(child)));
                    if (held !== undefined) return held.text || held.label;
                    const linked = words.find(child => child.activeFocus === true && child instanceof Ui.LinkText);
                    return linked === undefined ? null : "link:" + linked.link;
                })(),
                actions: dialog.entries.map(entry => entry.label),
                busy: dialog.busy
            });
        }
        // The components of qs.Ui, read from its qmldir, that the gallery
        // draws no instance of; an empty list is the pass. A QML-defined
        // type prints as `<Name>_QMLTYPE_<n>(...)`. PointerCursor is a
        // pointer handler, which no item list holds; every gallery control
        // declares one. ListEntrance is a transform, read from each item's
        // `transform` list.
        function galleryMissing(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            if (item === null || item.examples === undefined) return "absent";
            const names = [];
            for (const line of uiModule.text().split("\n")) {
                const m = /^(\w+) 1\.0 (\S+)$/.exec(line);
                if (m !== null && m[1] !== "BarWidget" && m[1] !== "PointerCursor" && !m[2].endsWith(".js")) names.push(m[1]);
            }
            if (names.length < 20) return "qmldir-read-broken=" + names.length;
            const seen = {};
            for (const child of root.descendants(item.examples)) {
                const drawn = [child].concat(Array.from(child.transform || []));
                // PaneSwitch is a QtObject. Its title delegate holds the
                // entry and the Switch that Pane assigns to entry.control.
                const entry = child.paneSwitch;
                if (entry && child.visible && entry.control && entry.control === child.control && entry.control.visible)
                    drawn.push(entry);
                for (const example of drawn) {
                    const m = /^(\w+)_QMLTYPE_/.exec(String(example));
                    if (m !== null) seen[m[1]] = true;
                }
            }
            return root.json(names.filter(name => !seen[name]));
        }
        // Focus examples that the Gallery promises. Most controls must draw
        // through focusPreview, while composite controls use their own
        // selected item or modal setting as the focus contract.
        function galleryFocusMissingAt(copyName: string, hostKey: string, id: string): string {
                const item = copyName === "" ? root.instance(hostKey, id) : root.popupCopies[copyName];
                if (item === null || item === undefined || item.examples === undefined) return "absent";
                const required = [
                    "Button primary", "Button secondary", "Button tertiary", "Button ghost", "Button danger",
                    "IconButton", "ToggleButton", "BarItem", "Switch", "Checkbox", "Radio",
                    "TileGroup", "Select", "TextField", "PasswordField", "ShortcutField", "Slider", "TitleButton", "RowAction", "ContentRow action",
                    "Tabs", "Disclosure", "DeviceRow", "Dialog accept action", "CardCarousel", "KeyCaps", "KeyNav list"
                ];
                const previewRequired = {
                    "Button primary": true, "Button secondary": true, "Button tertiary": true, "Button ghost": true, "Button danger": true,
                    "IconButton": true, "ToggleButton": true, "BarItem": true, "Switch": true, "Checkbox": true, "Radio": true,
                    "TileGroup": true, "Select": true, "TextField": true, "PasswordField": true, "ShortcutField": true, "Slider": true, "TitleButton": true, "RowAction": true,
                    "ContentRow action": true
                };
                const found = {};
                for (const child of root.descendants(item.examples)) {
                    try {
                        if (child.focusExample === undefined || child.focusExample === "") continue;
                        found[String(child.focusExample)] = child;
                    } catch (e) {}
                }
                const missing = [];
                for (const name of required) {
                    const child = found[name];
                    if (child === undefined) {
                        missing.push(name + ":absent");
                        continue;
                    }
                    if (previewRequired[name] === true && child.focusPreview !== true) missing.push(name + ":focusPreview");
                    else if (name === "Dialog accept action" && child.modal !== false) missing.push(name + ":modal");
                    else if (name === "CardCarousel" && child.tabSteps !== false) missing.push(name + ":tabSteps");
                    else if (name === "KeyNav list" && child.activeFocusOnTab !== true) missing.push(name + ":tabStop");
                }
                return root.json(missing);
        }
        function galleryFocusMissing(hostKey: string, id: string): string {
                return galleryFocusMissingAt("", hostKey, id);
        }
        function galleryFocusMissingCopy(name: string): string {
                return galleryFocusMissingAt(name, "", "");
        }
        // Examples drawn past the gallery's right edge, so a row that does
        // not wrap to the panel names itself; an empty list is the pass.
        function galleryOverflow(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            if (item === null || item.examples === undefined) return "absent";
            const out = [];
            for (const child of root.descendants(item.examples)) {
                if (!child.visible || child.width === undefined || child.width === 0) continue;
                if (root.typeName(child) === "QQuickItem") continue;
                const right = child.mapToItem(item, child.width, 0).x;
                if (right > item.width + 1) out.push(String(child).split("(")[0] + ":" + Math.round(right));
            }
            return root.json(out);
        }
        // Scrolls the one shown ScrollArea under an instance to `y`, held
        // inside its content, so scripts/sandbox-shots.sh captures each
        // page of a scrolling panel. Answers [contentY, contentHeight,
        // height], or shown-scroll-areas=N when the target is ambiguous.
        // Scrolls the shown ScrollArea holding the first shown, enabled
        // item named `type` that reads `text` (reads) under an instance so
        // the item sits a third of the way down its view, for a real click
        // on a control below the fold. Answers the new contentY, `absent`
        // for no such item, or `unscrolled` for one no shown area holds.
        function revealText(hostKey: string, id: string, type: string, text: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const target = root.descendants(item).find(child => root.matchesType(child, type) && root.reads(child, text) && child.visible && child.enabled);
            return root.revealIn(item, target === undefined ? null : target);
        }
        // revealText for the item scopedItem finds, such as one row's
        // control among rows that each draw one with the same text.
        function revealScopedText(hostKey: string, id: string, scopeType: string, scopeText: string, type: string, text: string): string {
            return root.revealIn(root.instance(hostKey, id), root.scopedItem(hostKey, id, scopeType, scopeText, type, text));
        }
        // The first shown Section, or a type built on it, titled `title`
        // under an instance, as [top, bottom, contentY, height]: its span in
        // its one shown scroll area's content and that area's scroll and
        // height, for a reader that brings the whole section into view
        // through scrollTo;
        // "absent" without such a section or scroll area.
        function sectionSpan(hostKey: string, id: string, title: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const section = root.descendants(item).find(child => child instanceof Ui.Section && child.visible && child.title === title);
            const areas = root.shownScrollAreas(item);
            if (section === undefined || areas.length !== 1) return "absent";
            const flick = areas[0];
            const top = section.mapToItem(flick.contentItem, 0, 0).y;
            return root.json([top, top + section.height, flick.contentY, flick.height]);
        }
        function scrollTo(hostKey: string, id: string, y: int): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const areas = root.shownScrollAreas(item);
            if (areas.length !== 1) return "shown-scroll-areas=" + areas.length;
            const flick = areas[0];
            flick.contentY = Math.max(0, Math.min(y, flick.contentHeight - flick.height));
            return root.json([flick.contentY, flick.contentHeight, flick.height]);
        }
        function galleryHeadings(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            if (item === null || item.examples === undefined) return "absent";
            const drawn = root.descendants(item.examples).filter(child => /^SectionHeader_QMLTYPE_/.test(String(child)) && child.width > 0 && child.height > 0);
            return String(drawn.length);
        }
        // Use the component's reveal path to bring the whole orb into view.
        function revealVoiceOrb(hostKey: string, id: string, index: int): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const orbs = root.descendants(item).filter(child => root.typeName(child) === "VoiceOrb");
            if (index < 0 || index >= orbs.length) return "absent";
            const viewport = root.scrollAreaHolding(item, orbs[index]);
            if (viewport === undefined) return "unscrolled";
            viewport.reveal(orbs[index]);
            return String(viewport.contentY);
        }
        // VoiceOrb examples and their actual shader status. A disposable
        // popup copy supplies the uncompiled control without a shipped hook.
        function galleryOrbs(hostKey: string, id: string, copyName: string): string {
            const item = copyName === "" ? root.instance(hostKey, id) : root.popupCopies[copyName];
            if (item === null || item === undefined) return "absent";
            const orbs = copyName === "" ? root.descendants(item).filter(child => root.typeName(child) === "VoiceOrb") : [item];
            const title = root.displayedTextItems(item).find(child => root.displayedText(child) === "VGS Components");
            const viewport = root.shownScrollAreas(item)[0];
            let clip = viewport === undefined ? null : viewport.contentItem.parent;
            while (clip !== null && !clip.clip) clip = clip.parent;
            const clipPoint = clip === null ? null : clip.mapToItem(viewport, 0, 0);
            return root.json(orbs.map(orb => {
                const shader = root.descendants(orb).find(child => child instanceof ShaderEffect);
                const point = orb.mapToGlobal(0, 0);
                const viewPoint = viewport === undefined ? null : orb.mapToItem(viewport, 0, 0);
                const window = orb.Window.window;
                return {
                    tone: orb.tone, active: orb.active, level: orb.level, secondaryLevel: orb.secondaryLevel,
                    width: orb.width, height: orb.height,
                    box: root.windowBox(orb),
                    ink: ThemeLogic.formatColor(Qt.color(Theme.voiceOrb.tone[orb.tone])),
                    scrollOffset: title === undefined ? null : Math.round(orb.mapToGlobal(0, 0).y - title.mapToGlobal(0, 0).y),
                    url: shader === undefined ? "" : String(shader.fragmentShader),
                    shaderLog: shader === undefined ? "no-shader" : shader.log,
                    shaderStatus: shader === undefined ? null : shader.status,
                    visible: orb.visible, shaderVisible: shader !== undefined && shader.visible,
                    windowVisible: window !== null && window.visible,
                    windowVisibility: window === null ? null : window.visibility,
                    global: [point.x, point.y],
                    viewportPosition: viewPoint === null ? null : [viewPoint.x, viewPoint.y],
                    viewport: viewport === undefined ? null : {
                        contentY: viewport.contentY, originY: viewport.originY,
                        contentHeight: viewport.contentHeight, width: viewport.width, height: viewport.height,
                        clip: clipPoint === null ? null : [clipPoint.x, clipPoint.y, clip.width, clip.height]
                    },
                    compiled: shader !== undefined && shader.status === ShaderEffect.Compiled
                };
            }));
        }
        // ImageText items under an instance or popup copy. Each held image
        // names the pool URL, load status and sourceSize in device pixels.
        function imageTextItems(hostKey: string, id: string, copyName: string): string {
            const item = copyName === "" ? root.instance(hostKey, id) : root.popupCopies[copyName];
            if (item === null || item === undefined) return "absent";
            const statusName = status => status === Image.Null ? "Null" : status === Image.Ready ? "Ready" : status === Image.Loading ? "Loading" : status === Image.Error ? "Error" : String(status);
            return root.json(root.descendants(item).filter(child => root.typeName(child) === "ImageText").map(text => {
                const held = [];
                for (const url of Object.keys(text.held)) {
                    const image = text.held[url];
                    held.push({
                        url: url,
                        status: statusName(image.status),
                        source: String(image.source),
                        sourceSize: [image.sourceSize.width, image.sourceSize.height]
                    });
                }
                const point = text.mapToGlobal(0, 0);
                const window = text.Window.window;
                return {
                    box: root.windowBox(text),
                    global: [point.x, point.y],
                    imageMode: text.imageMode,
                    failed: text.failed,
                    imageSize: text.imageSize,
                    deviceSize: text.deviceSize,
                    held: held,
                    visible: text.visible,
                    windowVisible: window !== null && window.visible
                };
            }));
        }
        // Bring the indexed ImageText item under an instance into view.
        function revealImageText(hostKey: string, id: string, index: int): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const texts = root.descendants(item).filter(child => root.typeName(child) === "ImageText");
            return index < 0 || index >= texts.length ? "absent" : root.revealIn(item, texts[index]);
        }
        // A colour one gallery example draws with, read as a property: the
        // first shown item named `type` (the default variant for TextField)
        // in the section under the SectionHeader reading `section`, through
        // `property`, a dotted path. Written as
        // ThemeLogic writes a resolved colour, `#rrggbbaa`, so a row compares
        // it with the package's token without reading a frame.
        function galleryColour(hostKey: string, id: string, section: string, type: string, property: string): string {
            const item = root.instance(hostKey, id);
            if (item === null || item.examples === undefined) return "absent";
            const typeOf = child => String(child).split("_QMLTYPE_")[0];
            const header = root.descendants(item.examples).find(child => typeOf(child) === "SectionHeader"
                && root.semanticLabelItems(child).some(label => root.displayedText(label) === section));
            if (header === undefined) return "no-section";
            const siblings = header.parent.children;
            let at = 0;
            while (siblings[at] !== header) at++;
            for (at++; at < siblings.length && typeOf(siblings[at]) !== "SectionHeader"; at++) {
                const example = root.descendants(siblings[at]).find(child => typeOf(child) === type && (type !== "TextField" || child.variant === "default") && root.visibleInTree(child));
                if (example === undefined) continue;
                let value = example;
                for (const key of property.split(".")) value = value === null || value === undefined ? undefined : value[key];
                if (value === null || value === undefined || typeof value.a !== "number") return "not-colour";
                return IpcPages.answer(ThemeLogic.formatColor(value));
            }
            return "no-example";
        }
        function themeName(): string { return IpcPages.answer(Theme.name); }
        function fontAvailable(family: string): bool { return Qt.fontFamilies().indexOf(family) !== -1; }
        function buildCount(): int { return root.builds; }
        // Disable and enable plugin `id` inside this one call, so no turn
        // of the event loop runs between them, and answer how many
        // instances of `id` the core records under `hostKey` once both
        // returned, or both replies when either refused.
        function reenablePlugin(id: string, hostKey: string): string {
            const off = Plugins.setEnabled(id, false);
            const on = Plugins.setEnabled(id, true);
            if (!off.startsWith("ok") || on !== "ok") return root.json([off, on]);
            return String(root.instancesUnder(hostKey, id));
        }
        function pluginInstances(hostKey: string, id: string): int { return root.instancesUnder(hostKey, id); }
        // Each listed plugin's source, `bundled` or `installed`, as the
        // plugin manager names it (Registry.sourceOf), for open-split's
        // sweep: `shell listPlugins` carries each plugin's dir, not its
        // source.
        function pluginSources(): string {
            const out = {};
            for (const id of Object.keys(Registry.manifests)) out[id] = Registry.sourceOf(Registry.manifests[id]);
            return JSON.stringify(out);
        }
        function setReadAsBuilt(on: bool): string { root.readAsBuilt = on; return "ok"; }
        function notificationKeyTraceStart(): string { return notificationKeyProbe.start(); }
        function notificationKeyTraceStop(): string { return notificationKeyProbe.stop(); }
        function keyHintsStartTiming(): string { return keyHintsProbe.startTiming(); }
        function keyHintsStopTiming(): string { return keyHintsProbe.stopTiming(); }
        function keyHintsArmEarlyHide(): string { return keyHintsProbe.armEarlyHide(); }
        function keyHintsEarlyHide(): string { return keyHintsProbe.earlyHide; }
        // The shown text and focus the open-split instrument records at a
        // first frame (scripts/smoke/open-split.py, a harness copy's
        // Plugins.openSplitContent), read once the instance's views settle.
        function openSplitContent(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            if (typeof Plugins.openSplitContent !== "function") return "uninstrumented";
            return JSON.stringify(Plugins.openSplitContent(item));
        }
        function holdMarkerCount(): int { return root.holdMarkers; }
        function holdMarkerStart(): string {
            if (root.holdMarker !== null) return "held";
            root.holdMarkers = 0;
            root.holdMarker = holdMarkerComponent.createObject(root);
            return root.holdMarker === null ? "error: marker-create" : "ok";
        }
        function holdMarkerStop(): string {
            if (root.holdMarker === null) return "absent";
            root.holdMarker.destroy();
            root.holdMarker = null;
            return "ok";
        }
        // Exercise Talk's own timeout after a real press arms it. Each
        // control uses a disposable shell and leaves the handler in place.
        function jarvisTalkDeadline(cancel: bool): string {
            const registry = root.shortcutRegistry();
            if (registry === null) return "no-registry";
            const talk = root.registeredShortcut(registry, "vgs.jarvis", "talk");
            if (talk === null || talk.stroke.kind !== "held") return "not-held";
            const timer = talk.holdDeadline;
            if (!(timer instanceof Timer) || !timer.running) return "not-armed";
            if (cancel) {
                timer.stop();
                return "stopped";
            }
            timer.interval = 3000;
            timer.restart();
            return "accelerated";
        }
        // Observe only the selected layer's own QQuickWindow, not any bar.
        function watchLayerFrames(id: string): string {
            root.cancelLayerFrameAdmission("watch-changed");
            root.layerFrameSurface = null;
            root.layerFramePluginId = id;
            const entry = Layers.entries.find(e => e.pluginId === id);
            if (entry === undefined) return "absent";
            const surface = entry.screens[Object.keys(entry.screens).sort()[0]];
            if (surface === undefined) return "no-screen";
            root.layerFrameSurface = surface.QsWindow.window;
            root.layerFrames = 0;
            return root.layerFrameSurface.contentItem.Window.window === null ? "no-window" : "ok";
        }
        function layerFrames(): string {
            return root.layerFrameSurface === null ? "absent" : String(root.layerFrames);
        }
        // Start the motion recorder over plugin ID's layer content with no
        // records, or stop it for "". The reading names no screen, so a
        // plugin with a copy on more than one screen answers `screens=N`.
        function orbMotionWatch(id: string): string {
            root.orbMotionItem = null;
            root.orbMotionCurrent = null;
            root.orbMotionRecords = [];
            root.orbMotionPlugin = id;
            if (id === "") return "ok";
            const entry = Layers.entries.find(e => e.pluginId === id);
            if (entry === undefined) return "absent";
            const screens = Object.keys(entry.screens);
            if (screens.length !== 1) return "screens=" + screens.length;
            root.orbMotionItem = entry.screens[screens[0]];
            return "ok";
        }
        function orbMotionTrace(): string {
            return root.orbMotionItem === null ? "absent" : root.json(root.orbMotionRecords);
        }
        function layerFrameRequest(): string {
            const id = root.layerFrameAdmission.id + 1;
            const refusal = root.layerFrameRefusal();
            root.layerFrameAdmission = { id: id, state: refusal === "" ? "pending-first" : "refused:" + refusal };
            root.layerFrameAdmissionWindow = refusal === "" ? root.layerFrameWindow : null;
            if (refusal !== "") return root.layerFrameAdmission.state;
            root.layerFrameAdmissionWindow.update();
            return "pending:" + id;
        }
        // Polling is passive, so it cannot keep the measured layer drawing.
        function layerFrameStatus(requestId: int): string {
            const request = root.layerFrameAdmission;
            if (requestId !== request.id) return "stale";
            if (request.state === "idle" || request.state.startsWith("refused:")) return request.state;
            const refusal = root.layerFrameRefusal();
            if (refusal !== "" || root.layerFrameAdmissionWindow !== root.layerFrameWindow)
                root.cancelLayerFrameAdmission(refusal === "" ? "window-changed" : refusal);
            const state = root.layerFrameAdmission.state;
            return state === "pending-first" || state === "pending-next" ? "pending" : state;
        }
        function layerFrameListening(listen: bool): string {
            root.layerFrameListening = listen;
            return "ok";
        }
        function layerFrameVisible(show: bool): string {
            if (root.layerFrameSurface === null) return "absent";
            root.layerFrameSurface.visible = show;
            return "ok";
        }
        // A driver mutant draws in the same real layer as the fixture.
        // popupDrop owns it with the other disposable object copies.
        function layerOrbLoad(name: string, file: string): string {
            if (name in root.popupCopies) return "loaded";
            if (root.layerFrameSurface === null) return "absent";
            const component = Qt.createComponent("file://" + file);
            if (component.status !== Component.Ready) return "error: " + component.errorString();
            const made = component.createObject(root.layerFrameSurface.contentItem, { active: true, level: 0.8 });
            if (made === null) return "error: create";
            const next = Object.assign({}, root.popupCopies);
            next[name] = made;
            root.popupCopies = next;
            return "ok";
        }
        function dropLayerFrames(): string {
            root.cancelLayerFrameAdmission("watch-changed");
            root.layerFramePluginId = "";
            root.layerFrameSurface = null;
            return "ok";
        }
        function startOrder(): string { return root.json(root.startOrder); }
        // A detached process the shell starts that runs until GATE exists,
        // for SECONDS at most, so it can outlive the shell and never the
        // row. It stands in for a long child of the shell, such as a
        // download, in rows/start-order.sh's instance lock readings: it
        // inherits the shell's descriptors, and holds the instance lock
        // only under a runner that hands the shell the lock's descriptor.
        function holdUntil(gate: string, seconds: int): string {
            Quickshell.execDetached(["timeout", String(seconds), "sh", "-c", 'until [ -e "$1" ]; do sleep 0.05; done', "sh", gate]);
            return "ok";
        }
        function configChanges(): int { return root.changes; }
        function configUserLoads(): int { return root.userConfigWatch === null ? -1 : root.userLoads; }
        function configWatchState(): string {
            return root.userConfigWatch === null ? "absent" : root.json({busy: root.userConfigWatch.busy,
                readStarts: root.userReadStarts, successfulLoads: root.successfulUserLoads, changes: root.changes});
        }
        function failedBuilds(hostKey: string): int {
            return Object.keys(Plugins.failedBuilds).filter(key => JSON.parse(key)[0] === hostKey).length;
        }
        function configSettled(): bool {
            return root.archivedTree ? root.archivedConfigSettled() : root.userConfigWatch !== null && !root.userConfigWatch.busy;
        }
        function hyprlandReadiness(): string {
            if (typeof hyprland === "undefined" || !(hyprland instanceof LazyLoader) || !hyprland.active)
                return JSON.stringify({ available: false });
            const layer = hyprland.item;
            const state = Capabilities.hyprland;
            if (!(layer instanceof HyprlandLayer) || state.devices === null)
                return JSON.stringify({ available: false });
            return JSON.stringify({ available: true, admitted: layer.admissionReady,
                currentPlan: layer.rendered !== null && layer.bindPlan !== null && layer.rendered.plan === layer.bindPlan,
                writerPhase: layer.machine.phase, resolvingKeys: state.resolvingKeys,
                keymapRevision: state.keymapRevision, keyboards: state.devices.keyboards });
        }
        function readInstance(hostKey: string, id: string, property: string): string { return root.read(hostKey, id, property); }
        function rememberBarWidgets(hostKey: string): string {
            const rows = Plugins.built[hostKey];
            if (!rows) return "absent";
            root.rememberedBarHost = hostKey;
            root.rememberedBarWidgets = rows.filter(row => row.origin === "plugin" || row.kind === "bar-widget")
                .map(row => ({ id: row.id, item: row.instance }));
            return root.json(root.rememberedBarWidgets.map(row => row.id).sort());
        }
        function barWidgetIdentities(): string {
            const rows = Plugins.built[root.rememberedBarHost];
            if (!rows || root.rememberedBarWidgets.length === 0) return "absent";
            return root.json(root.rememberedBarWidgets.filter(saved => !rows.some(row => row.instance === saved.item))
                .map(saved => saved.id).sort());
        }
        function forgetBarWidgets(): string {
            root.rememberedBarWidgets = [];
            root.rememberedBarHost = "";
            return "ok";
        }
        // The key capture's begin count and whether a control holds it, as
        // [generation, capturing]: a bar drag begins one capture and its
        // release or cancel ends it, so a row waits for both.
        function keyCaptureState(): string {
            return root.json([Capabilities.keyCapture.generation, Capabilities.keyCapture.capturing]);
        }
        function barDragGeometry(hostKey: string): string {
            const drag = Plugins.barDrag;
            if (drag === null || drag.hostKey !== hostKey) return "absent";
            const bar = Plugins.mounts[hostKey].row.instance;
            const section = bar[drag.section + "Section"];
            const state = { section: drag.section, index: drag.index,
                item: root.windowBox(drag.item), gap: root.windowBox(drag.gap),
                target: root.windowBox(section) };
            const held = root.edgeSlideBinding;
            const slide = held === null ? null : held.target;
            if (slide !== null && slide.target !== null && slide.target.content === section)
                state.edgeMotion = [section.x, section.settledX];
            return root.json(state);
        }
        function holdBarEdgeSlide(hostKey: string, zoneName: string): string { return root.holdBarEdgeSlide(hostKey, zoneName); }
        function releaseBarEdgeSlide(): string { root.releaseBarEdgeSlide(); return "ok"; }

        // The chrome a shot would show beside the surfaces, as
        // comma-separated words, or `clean` for none: `tooltip` for an
        // open tooltip, `focus-ring` for a drawn focus ring and
        // `scroll-bar` for a shown embedded scroll bar that has not faded
        // to its idle opacity. CLEAR first drops every visual focus.
        function shotChrome(clear: bool): string { return root.chromeWord(clear); }

        // The core's session lock, taken and released without a password,
        // for rows/lock.sh: a sandbox row never runs PAM against the real
        // account (docs/decisions/D062-native-lock-and-polkit-plugins.md). The bare
        // lock takes the session over with no lock screen, as after a lock
        // client died, so the release can follow.
        function sessionUnlock(): string { return Capabilities.sessionLock.unlock(); }
        function sessionLockBare(): string { Capabilities.sessionLock.lockRequested = true; return "ok"; }
        // Each lock screen the lock plugin ID reports in its service's
        // `views`: its surface's size and the box, in that surface's
        // coordinates, of each descendant that carries an object name.
        function lockScreens(id: string): string {
            const service = root.instance("service", id);
            if (service === null) return "absent";
            if (!Array.isArray(service.views)) return "no-views";
            return root.json(service.views.filter(view => view !== null).map(view => {
                const parts = {};
                for (const child of root.descendants(view))
                    if (child.objectName !== "") parts[child.objectName] = root.windowBox(child);
                return { width: view.width, height: view.height, parts: parts };
            }));
        }
        // A plugin's published status values, as each of its instances reads them.
        function statusValues(id: string): string { return JSON.stringify(PluginStatus.valuesOf(id)); }
        function settingsCredentialBegin(): string {
            if (root.credentialRecordSaved) return "already-held";
            root.credentialOriginalRecord = PluginStatus.recordOf("acme.status");
            root.credentialRecordSaved = true;
            root.credentialIdEditor = null;
            return "ok";
        }
        function settingsCredentialPublish(values: string): string {
            return root.credentialPublish(JSON.parse(values));
        }
        function settingsCredentialHold(hostKey: string, id: string): string {
            const lines = root.credentialLines(root.instance(hostKey, id));
            if (lines === null) return "absent";
            const client = root.credentialEditor(lines.id), secret = root.credentialEditor(lines.secret);
            if (client === undefined || secret === undefined || client.width <= 0 || client.height <= 0
                || secret.width <= 0 || secret.height <= 0) return "editors-not-open";
            client.clear();
            client.insert(0, root.credentialIdDraft);
            secret.clear();
            secret.insert(0, root.credentialSecretDraft);
            root.credentialIdEditor = client;
            return "held";
        }
        function settingsCredentialState(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id), lines = root.credentialLines(item);
            if (lines === null) return "absent";
            const client = root.credentialEditor(lines.id), secret = root.credentialEditor(lines.secret);
            const field = label => root.descendants(item).find(child => child instanceof Ui.Field && child.label === label && root.visibleInTree(child));
            const labels = ["Connection", "Client ID", "Other step"];
            if (labels.some(label => field(label) === undefined)) return "incomplete";
            const positions = labels.map(label => field(label).mapToItem(item, 0, 0).y);
            if (positions.some((top, index) => positions.indexOf(top) !== index)) return "unsettled";
            const order = labels.slice().sort((a, b) => field(a).mapToItem(item, 0, 0).y - field(b).mapToItem(item, 0, 0).y);
            return root.json({
                order: order,
                chips: [lines.id.text, lines.secret.text],
                secretActions: root.descendants(lines.secret).filter(child => child instanceof Ui.RowAction && root.visibleInTree(child)).map(child => child.text),
                idEditorOpen: client !== undefined && client.width > 0 && client.height > 0,
                secretEditorClosed: secret === undefined,
                sameEditor: client !== undefined && client === root.credentialIdEditor,
                sameDraft: client !== undefined && client.text === root.credentialIdDraft
            });
        }
        function settingsCredentialRestore(): string {
            if (!root.credentialRecordSaved) return "not-held";
            const saved = root.credentialOriginalRecord;
            if (saved === null) PluginStatus.drop(["acme.status"]);
            else {
                const manifest = Registry.manifests["acme.status"];
                if (manifest === undefined) return "fixture-unavailable";
                let result = { values: {} };
                for (const key of Object.keys(saved.values)) {
                    result = PluginLogic.statusWrite(manifest, result.values, key, saved.values[key]);
                    if (!result.ok) return result.error;
                }
                PluginStatus.store("acme.status", manifest.__revision, result);
            }
            root.credentialIdEditor = null;
            root.credentialOriginalRecord = null;
            root.credentialRecordSaved = false;
            return "ok";
        }
        // Sandbox-only scanner and masked-field observations. Never read a PSK.
        function networkScan(): string {
            const service = root.instance("service", "vgs.network");
            if (service === null) return "absent";
            const device = service.scannerDevice;
            return root.json({ leases: service.leaseCount, device: device === null ? null : device.name,
                scanning: service.wifiDevice === null ? false : service.wifiDevice.scannerEnabled });
        }
        function networkRememberDevice(): string {
            const service = root.instance("service", "vgs.network");
            if (service === null) return "absent";
            root.rememberedNetworkDevice = service.wifiDevice;
            return "ok";
        }
        function networkRememberedScanning(): bool {
            return root.rememberedNetworkDevice !== null && root.rememberedNetworkDevice.scannerEnabled;
        }
        function networkWatchdog(fast: bool): string {
            const service = root.instance("service", "vgs.network");
            if (service === null) return "absent";
            const timer = Array.from(service.resources).find(resource => resource.objectName === "network-operation-watchdog");
            if (timer === undefined) return "no-timer";
            if (fast) { timer.interval = 60; return "ok"; }
            return root.json({ running: timer.running, bounded: timer.interval > 0 && timer.interval <= service.transitionTimeout });
        }
        function networkBackgroundFailure(unrelated: bool): string {
            const service = root.instance("service", "vgs.network");
            if (service === null || service.wifiObjects.length === 0) return "absent";
            const network = unrelated ? { name: "Other", device: { name: "wlan0" }, known: true } : service.wifiObjects[0];
            service.failed(network, service.failureVariants.NoSecrets);
            return "ok";
        }
        function networkPermissionsTool(present: bool): string {
            const service = root.instance("service", "vgs.network");
            if (service === null) return "absent";
            if (present && root.networkOriginalShell !== null) {
                service.shell = root.networkOriginalShell;
                root.networkOriginalShell = null;
            } else if (!present && root.networkOriginalShell === null) {
                root.networkOriginalShell = service.shell;
                service.shell = Object.assign({}, service.shell, { requirements: { missing: ["nmcli"], revision: service.shell.requirements.revision } });
            }
            return "ok";
        }
        function networkPermissionNotice(hostKey: string): string {
            const item = root.instance(hostKey, "vgs.network");
            if (item === null) return "absent";
            const notice = root.descendants(item).find(child => child.objectName === "network-permission-notice");
            if (notice === undefined) return "no-notice";
            let shown = true;
            for (let at = notice; at !== null && at !== item; at = at.parent) if (!at.visible) shown = false;
            return root.json({ visible: shown, text: notice.text });
        }
        function networkDetails(hostKey: string): string {
            const item = root.instance(hostKey, "vgs.network");
            if (item === null) return "absent";
            const section = root.descendants(item).find(child => child.objectName === "network-details");
            if (section === undefined) return "no-section";
            let shown = true;
            for (let at = section; at !== null && at !== item; at = at.parent) if (!at.visible) shown = false;
            const rows = root.descendants(section).filter(child => root.typeName(child) === "Field").map(field => [field.label, Array.from(field.control).map(child => child.text).join("")]);
            return root.json({ visible: shown, rows: rows });
        }
        function networkHotspotFocus(): string {
            const item = root.instance("window", "vgs.network");
            if (item === null) return "absent";
            const modal = root.descendants(item).find(child => child.objectName === "network-hotspot-dialog");
            const card = modal === undefined ? null : root.modalCard(modal);
            if (card === null) return "closed";
            const focused = root.descendants(card).find(child => child.activeFocus && child.objectName.startsWith("network-hotspot-"));
            if (focused === undefined) return "other";
            if (focused.objectName === "network-hotspot-password" && focused.echoMode !== TextInput.Password) return "unmasked";
            return focused.objectName;
        }
        function networkField(hostKey: string): string {
            const item = root.instance(hostKey, "vgs.network");
            if (item === null) return "absent";
            const field = root.descendants(item).find(child => child.objectName === "network-password");
            if (field === undefined) return "no-field";
            return root.json({ masked: field.echoMode === TextInput.Password, length: field.text.length, focused: field.activeFocus });
        }
        // The QR matrix is secret-derived. Report geometry and owner lifetime,
        // never matrix data or collector output through the smoke IPC.
        function networkShare(hostKey: string): string {
            const item = root.instance(hostKey, "vgs.network");
            if (item === null) return "absent";
            const view = root.descendants(item).find(child => child.objectName === "network-share-view");
            if (view === undefined) return "closed";
            const matrix = root.descendants(view).find(child => child.objectName === "network-share-matrix");
            return root.json({ state: view.shareState.kind, side: matrix.side, moduleSize: matrix.moduleSize,
                visible: matrix.visible });
        }
        function networkRememberShare(hostKey: string): string {
            const item = root.instance(hostKey, "vgs.network");
            if (item === null) return "absent";
            const view = root.descendants(item).find(child => child.objectName === "network-share-view");
            if (view === undefined) return "closed";
            root.rememberedNetworkShare = view;
            return "ok";
        }
        function networkRememberedShareAlive(): bool { return root.rememberedNetworkShare !== null; }
        function jarvisProcess(): string {
            const service = root.instance("service", "vgs.jarvis");
            if (service === null) return "absent";
            const process = Array.from(service.resources).find(resource => resource.processId !== undefined);
            if (process === undefined) return "missing";
            return JSON.stringify({ pid: process.processId, lifetime: service.lifetime, retries: service.retries,
                cause: service.cause, audioHealth: service.audioHealth, status: service.shell.status.values });
        }
        // The one active ParticleOrb in a plugin's layers as `PHASE:settled`
        // once each eased look value has reached the value its phase's tone
        // sets, `PHASE:easing` while one still moves, or `orbs=N`. A phase
        // change rebinds the tone and starts each Behavior's animation in
        // the same turn, so a settled reading of the phase is the look's
        // final state, which jarvis-bubble's look reader then reads once.
        // The pairs are ParticleOrb.qml's eased values and their tone keys.
        function orbEased(id: string): string {
            const pairs = { topStop: "top", upperStop: "upper", lowerStop: "lower", bottomStop: "bottom",
                coreTint: "core", hotTint: "hot", ringRadius: "radius", amp: "amp", scatter: "scatter",
                sparks: "sparks", interior: "interior", rim: "rim", saturation: "saturation",
                presence: "presence", brightness: "brightness", fold: "fold", throbDepth: "throbDepth",
                driveAmp: "driveAmp", driveScatter: "driveScatter", driveBright: "driveBright", driveRadius: "driveRadius" };
            const orbs = [];
            for (const entry of Layers.entries.filter(e => e.pluginId === id))
                for (const screen of Object.keys(entry.screens).sort())
                    for (const item of root.descendants(entry.screens[screen]))
                        if (root.matchesType(item, "ParticleOrb") && item.active) orbs.push(item);
            if (orbs.length !== 1) return "orbs=" + orbs.length;
            const orb = orbs[0];
            const eased = root.descendants(orb).find(item => item !== orb && item.transition !== undefined && item.topStop !== undefined);
            if (eased === undefined) return "eased=absent";
            const moving = Object.keys(pairs).some(name => typeof eased[name] === "number"
                ? eased[name] !== orb.tone[pairs[name]] : !Qt.colorEqual(eased[name], orb.tone[pairs[name]]));
            return orb.phase + (moving ? ":easing" : ":settled");
        }
        function instanceGeometry(hostKey: string, id: string): string { return root.geometry(root.instance(hostKey, id)); }
        function barSectionGeometry(hostKey: string, section: string): string {
            if (ConfigLogic.SECTIONS.indexOf(section) === -1) return "unknown";
            const mount = Plugins.mounts[hostKey];
            return root.geometry(mount === undefined ? null : mount.row.instance[section + "Section"]);
        }
        function barEmptyObserve(hostKey: string): string {
            root.endBarEmptyObservation();
            const mount = Plugins.mounts[hostKey];
            if (mount === undefined) return "absent";
            const bar = mount.row.instance;
            // Item.data includes the nonvisual handler; descendants does not.
            // https://doc.qt.io/qt-6/qml-qtquick-item.html#data-prop
            const handlers = Array.from(bar.data).filter(item => item instanceof TapHandler
                && item.parent === bar && item.acceptedButtons === Qt.RightButton);
            if (handlers.length !== 1 || !handlers[0].enabled) return "handler-unavailable";
            root.barEmptyBar = bar;
            root.barEmptyHandler = handlers[0];
            return "observing";
        }
        function barEmptyObservation(): string {
            if (root.barEmptyHandler === null || root.barEmptyBar === null) return "inactive";
            return root.json({ taps: root.barEmptyTapCount, delivered: root.barEmptyRecord });
        }
        function barEmptyObserveEnd(): string {
            root.endBarEmptyObservation();
            return "ended";
        }
        // All mounted entries and the production drop reader, without a
        // visibility projection that could hide an empty layout slot.
        function barParticipationGeometry(hostKey: string): string {
            const mount = Plugins.mounts[hostKey];
            if (mount === undefined) return "absent";
            const bar = mount.row.instance;
            // Hide unmaps BarHost and clears the attached Window.window.
            // The mounted Items remain alive. Effective visibility and
            // section geometry return when BarHost maps the window again.
            return root.json({ shown: PluginLogic.barShown(bar), windowVisible: bar.Window.window !== null && bar.Window.window.visible,
                sections: ConfigLogic.SECTIONS.map(section => {
                    const container = bar[section + "Section"];
                    return { section: section, width: container.width, gap: container.spacing,
                        drop: Plugins.barDragSectionGeometry(hostKey, section),
                        entries: mount.sections[section].entries.map(entry => {
                            const item = entry.widget;
                            return { id: entry.locator.id, locator: entry.locator, present: item !== null,
                                visible: item === null ? false : item.visible,
                                box: item === null ? null : [item.x, item.y, item.width, item.height] };
                        }) };
                }) });
        }
        function barWidgetFrameFacts(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            return item === null || item.frame === null ? "absent" : root.json(item.frame.describe());
        }
        // `drawn` once the window of plugin ID's HOST_KEY instance has
        // presented a frame at its current size, else `pending`. The first
        // read starts listening, and each pending read asks the window for
        // a frame. A layer surface takes a press only where its presented
        // buffer reaches, so a row waits for this before it presses beside
        // a summon that has just mapped.
        function windowDrawn(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const win = item.Window.window;
            if (win === null) return "no-window";
            let entry = root.windowDrawnEntry(win);
            if (entry[1] === win.width + "x" + win.height) return "drawn";
            win.update();
            return "pending";
        }
        // frameSwapped acknowledges a queued Qt frame, not compositor
        // presentation. A row pairs it with output captures to prove paint:
        // doc.qt.io/qt-6/qml-qtquick-window.html#frameSwapped-signal.
        function windowFrames(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const win = item.Window.window;
            if (win === null) return "no-window";
            let entry = root.windowDrawnEntry(win);
            win.update();
            return entry[2].toString();
        }
        // Observe the actual typed activation reference without keeping it
        // alive. A layer owner can be present without a toplevel title.
        function windowActivationState(): string {
            const win = Compositor.activationWindow;
            return root.json({
                activationWindow: win === null || win.title === undefined ? null : String(win.title),
                activationWindowPresent: win !== null,
                activationEpoch: Compositor.activationEpoch,
                activationWaiting: Compositor.activationWaiting,
                grabs: Ui.OverlayState.grabs
            });
        }
        // QsWindow.window is the shell proxy, not Qt's backing QWindow.
        // backingWindowVisible observes native hide; it does not acknowledge
        // compositor processing or establish native keyboard delivery.
        // https://quickshell.org/docs/v0.3.1/types/Quickshell/QsWindow/
        function summonWindowState(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return root.json({ state: "absent" });
            const win = item.QsWindow.window;
            if (win === null) return root.json({ state: "no-window" });
            return root.json({
                state: "present",
                type: root.typeName(win),
                visible: win.visible,
                backingWindowVisible: win.backingWindowVisible,
                closing: win.closing === undefined ? null : win.closing,
                motionProgress: win.motionProgress === undefined ? null : win.motionProgress,
                grabCounted: win.grabCounted === undefined ? null : win.grabCounted
            });
        }
        function windowFitState(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            const win = item === null ? null : item.QsWindow.window;
            if (win === null || win.fit === undefined) return root.json({ phase: "absent" });
            const fit = win.fit;
            return root.json({
                phase: fit.phase,
                contentHeight: win.contentHeight,
                handledContent: fit.content === undefined ? null : fit.content,
                confirmed: fit.confirmed === true,
                reason: fit.reason === undefined ? null : fit.reason
            });
        }
        // Only the real popup's normal close transition triggers disable.
        // The row causes that transition by summoning an application window,
        // through AppWindow -> Plugins.yieldToWindow -> SummonHost.hide.
        function popupYieldDestroyArm(hostKey: string, id: string): string {
            root.endPopupYieldObservation();
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            // https://quickshell.org/docs/v0.3.1/types/Quickshell/QsWindow/
            const win = item.QsWindow.window;
            if (win === null || root.typeName(win) !== "SummonPopup") return "not-popup";
            if (!win.visible || !win.backingWindowVisible || win.closing) return "not-visible";
            if (Theme.motion.flyout.travel.duration <= 0) return "motion-disabled";
            root.popupYieldPluginId = id;
            root.popupYieldTriggerCount = 0;
            root.popupYieldVisibleAtTrigger = false;
            root.popupYieldBackingVisibleAtTrigger = false;
            root.popupYieldMotionAtTrigger = -1;
            root.popupYieldDisableReply = "not-triggered";
            root.popupYieldDestroyedCount = 0;
            root.popupYieldBarrierComplete = false;
            root.popupYieldWindow = win;
            root.popupYieldTarget = win;
            root.popupYieldArmed = true;
            return "armed";
        }
        function popupYieldDestroyState(): string {
            return root.json({ armed: root.popupYieldArmed,
                triggerCount: root.popupYieldTriggerCount,
                visibleAtTrigger: root.popupYieldVisibleAtTrigger,
                backingVisibleAtTrigger: root.popupYieldBackingVisibleAtTrigger,
                motionAtTrigger: root.popupYieldMotionAtTrigger,
                disableReply: root.popupYieldDisableReply,
                destroyedCount: root.popupYieldDestroyedCount,
                barrierComplete: root.popupYieldBarrierComplete });
        }
        function popupYieldDestroyEnd(): string {
            root.endPopupYieldObservation();
            return "ended";
        }
        // Every item under an instance, the instance first, breadth first:
        // its type name as typeName writes it, its objectName, its box in screen
        // coordinates, its implicit size, the index of its parent in the
        // list, a Label's role and a text's line height, at which only 1
        // makes a box its glyphs. A row measures alignment from it, so the
        // shipped item carries no readback of its own.
        function descendantGeometry(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const items = root.descendants(item);
            return root.json(items.map(child => {
                const at = child.mapToGlobal(0, 0);
                const facts = root.displayedFacts(child);
                const label = facts.semanticLabel ? child.labelItem : undefined;
                const group = child.visible && child.parent !== null && child.parent.parent instanceof Ui.GroupList;
                const firstLineCentre = label !== undefined && typeof label.capCentre === "number"
                    ? label.mapToGlobal(0, label.capCentre).y
                    : child.firstLineHeight > 0 ? at.y + child.firstLineHeight / 2 : undefined;
                return Object.assign(facts, {
                    type: root.typeName(child),
                    box: [at.x, at.y, child.width, child.height],
                    inkInsets: group ? [Math.floor(Theme.inkAbove(child)), Math.floor(Theme.inkBelow(child))] : undefined,
                    implicit: [child.implicitWidth, child.implicitHeight],
                    minimumWidth: child.minimumWidth,
                    maximumWidth: child.maximumWidth,
                    labelColumn: child.objectName === "fieldRow" ? child.labelColumn : undefined,
                    firstLineCentre: firstLineCentre,
                    parent: items.indexOf(child.parent),
                    name: child.objectName,
                    visible: child.visible,
                    role: child.role,
                    lineHeight: root.isDisplayedOwner(child) ? root.displayedTextRenderer(child).lineHeight : child.lineHeight,
                    text: child.text
                });
            }));
        }
        // Geometry of every shown title, including inline title slots.
        // The capture inventory compares these before and after scrolling.
        function titledPaneContent(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            return item === null ? "absent" : root.json(root.titledPanes(item).map(pane => root.paneContentFacts(pane)));
        }
        // Where the shown page ends in its window: the instance's implicit
        // and drawn heights, the bottom of the last row of its one shown
        // titled pane in window coordinates, with that row's texts, and the
        // pane's scroll offset and whether each edge fades; panes=<n> while another number
        // of titled panes shows, as while a page slides.
        function paneEnd(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const panes = root.titledPanes(item);
            if (panes.length !== 1) return "panes=" + panes.length;
            const row = root.lastPaneRow(panes[0]);
            if (row === null) return "no-row";
            const box = root.windowBox(row);
            const view = panes[0].scrollArea;
            return root.json({
                implicitHeight: item.implicitHeight,
                height: item.height,
                lastRowBottom: box[1] + box[3],
                lastRowTexts: root.displayedTextItems(row).map(child => root.displayedText(child)).filter(text => text !== "").slice(0, 4),
                contentY: view.contentY,
                cueAbove: view.fadeAbove > 0,
                cueBelow: view.fadeBelow > 0
            });
        }
        function titledPaneScrollEnd(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            for (const pane of root.titledPanes(item)) root.reachLastPaneRow(pane);
            return root.json(root.titledPanes(item).map(pane => root.paneContentFacts(pane)));
        }
        // Read and restore the scroll offsets in one call. The scene keeps
        // its opened/Tab state while the log proves the end is reachable.
        function titleInventory(): string {
            const out = [];
            const seen = [];
            for (const hostKey of Object.keys(Plugins.built)) {
                for (const entry of Plugins.built[hostKey]) {
                    const trees = [entry.instance];
                    for (const owner of root.descendants(entry.instance)) {
                        const popup = root.popupOf(owner);
                        if (popup !== null && popup !== undefined && popup.visible) trees.push(popup.contentItem);
                    }
                    for (const tree of trees) {
                        for (const pane of root.titledPanes(tree)) {
                            if (seen.includes(pane)) continue;
                            seen.push(pane);
                            const views = root.paneScrolls(pane);
                            const offsets = views.map(view => view.contentY);
                            const opened = root.paneContentFacts(pane);
                            root.reachLastPaneRow(pane);
                            const end = root.paneContentFacts(pane);
                            for (let i = views.length - 1; i >= 0; i--) views[i].contentY = offsets[i];
                            out.push({ host: hostKey, id: entry.id, instanceHeight: entry.instance.height,
                                instanceRequestedHeight: entry.instance.implicitHeight,
                                screenRoom: entry.screen === null || entry.screen === undefined ? null : entry.screen.height - 2 * Theme.size.window.gutter,
                                opened: opened, end: end });
                        }
                    }
                }
            }
            return root.json(out);
        }
        // Every item named `type` under an instance, in tree order, as the
        // texts it draws, depth first. A LinkText owns its displayed words;
        // stop there instead of reading its styled label and hidden help
        // tree too. Hidden rows still contribute an empty list.
        function itemTexts(hostKey: string, id: string, type: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const texts = node => root.displayedTextItems(node).map(child => root.displayedText(child)).filter(text => text !== "");
            return root.json(root.descendants(item).filter(child => root.matchesType(child, type)).map(texts));
        }
        // Every item named `type` under an instance, in tree order, as the
        // colours its visible descendants named `childType` fill with,
        // written as ThemeLogic writes a resolved colour, `#rrggbbaa`.
        function itemColours(hostKey: string, id: string, type: string, childType: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            return root.json(root.descendants(item).filter(child => root.matchesType(child, type)).map(found =>
                root.descendants(found).filter(child => child !== found && child.visible && root.matchesType(child, childType)).map(child => ThemeLogic.formatColor(child.color))));
        }
        // A test-owned Binding removes the fade for the reference capture.
        // Restoring it gives the same Panel its original layer expression.
        function notificationFadeReference(hostKey: string, id: string, enabled: bool): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const scrolls = root.descendants(item).filter(child => root.typeName(child) === "CardScroll");
            if (scrolls.length !== 1) return "scroll-target-absent";
            return root.notificationCapturePaint([scrolls[0].flickable], "captureNotificationPaint", "layer.enabled", false, enabled);
        }
        // Place a real card inside a named fade band. The row supplies its
        // independently checked current service summary before this call.
        // At the top the card's title sits halfway through the band; at
        // the bottom the whole card sits in the band.
        function notificationFadePosition(hostKey: string, id: string, summary: string, edge: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const target = root.descendants(item).find(child => root.typeName(child) === "NotificationCard" && child.summary === summary);
            if (target === undefined) return "card-absent";
            const view = root.viewOf(hostKey, id, summary);
            if (typeof view === "string") return view;
            if (edge !== "top" && edge !== "bottom") return "edge-refused";
            const scroll = root.descendants(item).find(child => root.typeName(child) === "CardScroll");
            const title = root.descendants(target).find(child => child.objectName === "notificationTitleText");
            if (title === undefined) return "title-absent";
            const inset = scroll.look.card.gap;
            const desired = edge === "top" ? scroll.topExtent / 2 - title.mapToItem(target, 0, title.height / 2).y : view.height - scroll.fadeExtent / 2 - title.mapToItem(target, 0, title.height / 2).y;
            const position = target.mapToItem(view, 0, 0);
            view.contentY = Math.max(0, Math.min(view.contentHeight - view.height, view.contentY + position.y - desired));
            return "ok";
        }
        // A failed capture still restores every acquired property and
        // releases its child frame listener, even if no frame arrives.
        function notificationPaintCleanup(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            for (const target of root.descendants(item)) {
                for (const binding of Array.from(target.data || [])) {
                    if (binding.objectName === "captureNotificationPaint") root.releaseCapturePaint(binding);
                }
            }
            return "ok";
        }
        // The box of the first visible, enabled item named `type` whose
        // `text` is `text`, in screen coordinates, so a row can click it.
        function itemGeometry(hostKey: string, id: string, type: string, text: string): string {
            const found = root.textItem(hostKey, id, type, text);
            return found === null ? "absent" : root.json(root.pointerBox(found, true));
        }
        // itemGeometry for the first visible, enabled item named `type`
        // whose objectName is `name`, such as a Pane's header switch, which
        // draws no text of its own; namedWindowGeometry answers its window
        // box, as windowGeometry does.
        function namedGeometry(hostKey: string, id: string, type: string, name: string): string {
            const found = root.namedItem(hostKey, id, type, name);
            return found === null ? "absent" : root.json(root.pointerBox(found, true));
        }
        function namedWindowGeometry(hostKey: string, id: string, type: string, name: string): string {
            const found = root.namedItem(hostKey, id, type, name);
            return found === null ? "absent" : root.json(root.pointerBox(found, false));
        }
        // Whether that item reports the pointer over it: "true", "false",
        // or "absent" with no such item. The compositor routes a click by
        // where it has placed the surface, which can trail the layout
        // itemGeometry reads, so a row clicks once this reads "true".
        function itemHovered(hostKey: string, id: string, type: string, text: string): string {
            const found = root.textItem(hostKey, id, type, text);
            return found === null ? "absent" : String(root.pointerHovered(found));
        }
        // The same for the first visible, enabled item named `type` whose
        // `label` is `label`, for an icon button, which draws no text.
        function labelledGeometry(hostKey: string, id: string, type: string, label: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const found = root.descendants(item).find(child => !root.isSemanticLabel(child)
                && root.matchesType(child, type) && child.label === label && child.visible && child.enabled);
            return root.geometry(found === undefined ? null : found);
        }
        // Every Image under an instance, in tree order, as the local path it
        // draws, without a query ("" for none), its status (`null`, `ready`, `loading` or
        // `error`), its box's size, the size it decoded the file to, and
        // its requested source size, so a row reads what a background draws.
        function images(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const states = { [Image.Null]: "null", [Image.Ready]: "ready", [Image.Loading]: "loading", [Image.Error]: "error" };
            const local = url => url === "" ? "" : decodeURIComponent(url.replace(/^file:\/\//, "").replace(/\?.*$/, ""));
            return root.json(root.descendants(item).filter(child => child instanceof Image).map(image =>
                [local(image.source.toString()), states[image.status], [image.width, image.height], [image.implicitWidth, image.implicitHeight], [image.sourceSize.width, image.sourceSize.height]]));
        }
        // The screen the host handed an instance, as [width, height,
        // devicePixelRatio], the size in logical pixels, or "absent", so a
        // row reads the scale the shell started on.
        function screenOf(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            if (item === null || !item.screen) return "absent";
            return root.json([item.screen.width, item.screen.height, item.screen.devicePixelRatio]);
        }
        function textOf(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            const labels = item === null ? [] : root.displayedTextItems(item);
            return labels.length === 0 ? "absent" : root.json(root.displayedText(labels[0]));
        }
        function drawnFields(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const counts = {};
            for (const row of item.plugins) counts[row.id] = 0;
            for (const field of root.descendants(item))
                // ChoiceField forwards apply and pluginId. Count only its
                // drawn SettingField editor, not that attachment wrapper.
                if (root.typeName(field) === "SettingField" && root.visibleInTree(field)
                    && typeof field.apply === "function" && field.pluginId !== undefined) counts[field.pluginId] += 1;
            return root.json(counts);
        }
        function invokeInstance(hostKey: string, id: string, name: string, arg: string): string { return root.invoke(hostKey, id, name, arg); }
        function chooserCount(begin: bool): string {
            if (begin) root.chooserCommits = 0;
            root.chooserCounting = begin;
            return String(root.chooserCommits);
        }
        // The real chooser's row controls and window-local boxes, not a
        // second projection of the plugin inventory.
        function chooserRows(): string {
            const item = root.instance("window", "vgs.bar");
            if (item === null) return "absent";
            // `action` is the row's typed action, `add`, `remove` or
            // `enable`; `type` the type of the one control it shows and
            // `control` its box, with `text` the link's words, "" for the
            // switch, `checked` the switch's state, null for the link, and
            // `focused` whether it holds the keyboard; `chips` the shown
            // Badges' texts; `truncated` whether a shown line of the row
            // elides.
            return root.json(root.descendants(item).filter(child => child.control !== undefined && child.rowAction !== undefined).map(row => {
                const type = root.typeName(row.control);
                return {
                    id: row.modelData.id, enabled: row.modelData.enabled, placed: row.modelData.placed,
                    action: row.rowAction, secondary: row.secondary,
                    type, text: type === "RowAction" ? row.control.text : "",
                    checked: type === "Switch" ? row.control.checked : null,
                    focused: row.control.activeFocus,
                    chips: root.descendants(row).filter(child => root.typeName(child) === "Badge" && child.visible).map(badge => badge.text),
                    truncated: root.displayedTextItems(row).some(child => root.displayedTextRenderer(child).truncated === true),
                    row: JSON.parse(root.geometry(row)), control: JSON.parse(root.geometry(row.control))
                };
            }));
        }
        function chooserInsert(id: string, screen: string, x: real): string {
            const item = root.instance("window", "vgs.bar");
            return item === null ? "absent" : item.shell.manager.insertWidget(id, screen, x);
        }
        function chooserControl(file: string): string {
            const item = root.instance("window", "vgs.bar");
            if (item === null) return "absent";
            const reply = popupLoad("chooser-inventory", file, "window", "vgs.bar", JSON.stringify({ visible: false, width: item.width, height: item.height }));
            if (reply !== "ok") return reply;
            root.popupCopies["chooser-inventory"].shell = item.shell;
            return "ok";
        }
        // Calls the instance's member NAME with the list ARGS_JSON's `args`
        // holds, spread, answering as invokeInstance does. The list sits in
        // an object, since qs ipc call strips the brackets of an argument
        // that opens with `[`.
        function invokeInstanceArgs(hostKey: string, id: string, name: string, argsJson: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            if (typeof item[name] !== "function") return "no-function";
            const result = item[name](...JSON.parse(argsJson).args);
            return result === undefined ? "" : IpcPages.answer(String(result));
        }
        // Calls the instance's member NAME with ARG COUNT times in one turn,
        // as a burst of input events lands between two frames: the answers,
        // one JSON list.
        function invokeBurst(hostKey: string, id: string, name: string, arg: string, count: int): string {
            const answers = [];
            for (let i = 0; i < count; i++) answers.push(root.invoke(hostKey, id, name, arg));
            return root.json(answers);
        }
        // Every StatusRow under an instance, in tree order, as the type
        // names of its descendants that take an edit: a text input, a text
        // edit that is not read-only, a checkable control, or an item with
        // a setting's or a key's apply. A masked field is listed as the
        // TextField it is. A read-only row lists none.
        function statusRowInputs(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const takesEdit = child => child instanceof TextInput || (child instanceof TextEdit && !child.readOnly) || child.checkable === true || typeof child.apply === "function" || typeof child.applyKey === "function";
            return root.json(root.descendants(item).filter(child => root.typeName(child) === "StatusRow").map(row =>
                root.descendants(row).filter(child => child !== row && takesEdit(child)).map(child => root.matchesType(child, "TextField") ? "TextField" : root.typeName(child))));
        }
        // Each shown TextField of every StatusRow as [the length of its text,
        // whether it or an item inside it holds the keyboard], one list per
        // row: a row reads a Connect field's state without its secret.
        function statusRowFields(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            return root.json(root.descendants(item).filter(child => root.typeName(child) === "StatusRow").map(row =>
                root.descendants(row).filter(child => root.matchesType(child, "TextField") && child.visible).map(field =>
                    [field.text.length, field.activeFocus || root.descendants(field).some(inner => inner.activeFocus === true)])));
        }
        // Keep an instance's `status` provider, answering `held` or `absent`.
        function holdStatus(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            if (item === null || item.shell === null || item.shell.status === undefined) return "absent";
            root.heldStatus = item.shell.status;
            return "held";
        }
        // Publish VALUE_JSON under KEY through an instance's own `status`
        // provider, answering as JSON its reply, how often the shared
        // manager listing changed during the write, and the value the
        // manager's row of the plugin then shows for KEY, or `absent`.
        function statusWriteReach(hostKey: string, id: string, key: string, valueJson: string): string {
            const item = root.instance(hostKey, id);
            if (item === null || item.shell === null || item.shell.status === undefined) return "absent";
            const before = root.managerListingChanges;
            const reply = item.shell.status.set(key, JSON.parse(valueJson));
            const changes = root.managerListingChanges - before;
            const row = Registry.managerRows().find(plugin => plugin.id === id);
            const entry = row === undefined ? undefined : row.status.find(shown => shown.key === key);
            return root.json([reply, changes, entry === undefined ? null : entry.value]);
        }
        function setupLifecycleRead(id: string): string {
            const row = Registry.managerListing.find(plugin => plugin.id === id);
            if (row === undefined) return "absent";
            const owner = root.instance("window", id) ?? root.instance("service", id);
            const scoped = owner === null || owner.shell === null ? null : owner.shell.status.setupLifecycle;
            return root.json({ manager: row.setupLifecycle, scoped: scoped, catalogChanges: root.managerListingChanges });
        }
        function setupNavigation(page: string, key: string): string {
            root.setupNavigationResult = "";
            return Plugins.openReference(page, "Settings/" + key, result => { root.setupNavigationResult = result; });
        }
        function setupNavigationReply(): string { return root.setupNavigationResult; }
        // The `sudo` capability of an instance: a grant of DURATION with no
        // `done`, answering its reply, or `absent` while the instance holds
        // no `sudo`.
        function sudoGrant(hostKey: string, id: string, duration: string): string {
            const item = root.instance(hostKey, id);
            if (item === null || item.shell === null || item.shell.sudo === undefined) return "absent";
            return IpcPages.answer(item.shell.sudo.grant(duration));
        }
        // The `doctor` capability of an instance: an offer for OWNER's
        // COMMANDS, comma-separated since qs reads a bracketed argument as a
        // list, and its `missing` as JSON.
        function doctorOffer(hostKey: string, id: string, owner: string, commands: string): string {
            const item = root.instance(hostKey, id);
            if (item === null || item.shell === null || item.shell.doctor === undefined) return "absent";
            return IpcPages.answer(item.shell.doctor.offer(owner, commands.split(",")));
        }
        function doctorMissing(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            if (item === null || item.shell === null || item.shell.doctor === undefined) return "absent";
            return root.json(item.shell.doctor.missing);
        }
        // Publish a JSON value through the kept provider; its reply.
        function heldStatusSet(key: string, valueJson: string): string {
            return root.heldStatus === null ? "absent" : IpcPages.answer(root.heldStatus.set(key, JSON.parse(valueJson)));
        }
        // Publish the value WRAPPED_JSON holds under `value`, as
        // heldStatusSet does, or "no-value". A list goes this way: qs ipc
        // call strips the brackets of an argument that opens with `[`
        // (invokeInstanceArgs), so docs/architecture/runtime.md § Process
        // sends a list inside an object.
        function heldStatusSetWrapped(key: string, wrappedJson: string): string {
            const wrapped = JSON.parse(wrappedJson);
            if (wrapped === null || typeof wrapped !== "object" || !Object.prototype.hasOwnProperty.call(wrapped, "value")) return "no-value";
            return root.heldStatus === null ? "absent" : IpcPages.answer(root.heldStatus.set(key, wrapped.value));
        }
        // The first visible, enabled item named `type` under an instance
        // whose `text`, or `label` for an icon button, is `text`, as its
        // box in its window's coordinates, or "absent".
        // popupItem's box in screen coordinates, so a row clicks an entry
        // of an open menu or a control in an open popover, and whether it
        // reports the pointer over it: "true", "false", or "absent"; a
        // LinkText also answers whether the pointer is on its link words.
        function popupItemGeometry(hostKey: string, id: string, scopeType: string, scopeText: string, type: string, text: string): string {
            const target = root.popupItem(hostKey, id, scopeType, scopeText, type, text);
            return target === null ? "absent" : root.json(root.pointerBox(target, true));
        }
        function popupItemHovered(hostKey: string, id: string, scopeType: string, scopeText: string, type: string, text: string): string {
            const target = root.popupItem(hostKey, id, scopeType, scopeText, type, text);
            return target === null ? "absent" : String(root.pointerHovered(target));
        }
        // Read the actual popup item, rather than a registered disposable
        // copy. LinkText.linkBox is local to that item; its paragraph box
        // stays separate in popupItemGeometry. hoveredLink reports whether
        // the pointer reaches the rendered words, independently of focus.
        function popupItemRead(hostKey: string, id: string, scopeType: string, scopeText: string, type: string, text: string, property: string): string {
            const found = root.popupItem(hostKey, id, scopeType, scopeText, type, text);
            return found === null ? "absent" : root.json(found[property]);
        }
        function helpLabelRead(hostKey: string, id: string, title: string, property: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const label = root.helpLabel(item, title);
            if (label === null) return "absent";
            if (typeof label === "string") return label;
            return label[property] === undefined ? "error: help-label-property=" + property : root.json(label[property]);
        }
        function helpParagraphs(hostKey: string, id: string, title: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const label = root.helpLabel(item, title);
            if (label === null) return "absent";
            if (typeof label === "string") return label;
            return root.json(root.helpParagraphItems(label).map(paragraph => ({
                text: paragraph.text, words: root.displayedText(paragraph),
                links: PageReference.references(paragraph.text).links, box: root.windowBox(paragraph)
            })));
        }
        function helpParagraphGeometry(hostKey: string, id: string, title: string, page: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const paragraph = root.helpParagraph(item, title, page);
            return paragraph === null ? "absent" : typeof paragraph === "string" ? paragraph : root.json(root.windowBox(paragraph));
        }
        function helpParagraphRead(hostKey: string, id: string, title: string, page: string, property: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const paragraph = root.helpParagraph(item, title, page);
            if (paragraph === null) return "absent";
            if (typeof paragraph === "string") return paragraph;
            return paragraph[property] === undefined ? "error: help-paragraph-property=" + property : root.json(paragraph[property]);
        }
        function setupWarningModal(hostKey: string, id: string, label: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const owner = root.descendants(item).find(child => child instanceof Ui.SetupWarning && child.label === label && child.opened);
            if (owner === undefined) return "absent";
            const modal = root.descendants(owner).find(child => child instanceof Ui.ModalDialog);
            const card = modal === undefined ? null : root.modalCard(modal);
            if (card === null) return "absent";
            const links = root.descendants(card).filter(child => child instanceof Ui.LinkText && child.linked && child.visible).map(link => {
                const box = link.linkBox;
                const outer = root.windowBox(link);
                return [outer[0] + box.x, outer[1] + box.y, box.width, box.height];
            });
            return root.json({ refused: owner.refusal !== "", links: links });
        }
        function setupWarningDestination(id: string, key: string): string {
            const item = root.instance("window", id);
            if (item === null) return "absent";
            const fields = root.descendants(item).filter(child => child instanceof Ui.Field && child.referenced && root.visibleInTree(child));
            const row = root.setupWork(item).find(work => work.key === key);
            return root.json({ key: row === undefined ? "" : row.key, referenced: row !== undefined && fields.length === 1 && fields[0].label === row.label });
        }
        // The focused item inside an instance's open overlay as [type,
        // text, visualFocus], "no-focus" when an overlay is open and none
        // of its items holds the focus, or "absent".
        function popupFocus(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            for (const owner of root.descendants(item)) {
                const popup = root.popupOf(owner);
                if (popup === null || popup === undefined || !popup.visible) continue;
                const focused = root.descendants(popup.contentItem).filter(child => child.activeFocus);
                if (focused.length === 0) return "no-focus";
                const target = focused[focused.length - 1];
                return root.json([root.typeName(target), String(target.text !== undefined ? target.text : ""), target.visualFocus === true]);
            }
            return "absent";
        }
        // windowGeometry for the item scopedItem finds, and whether it
        // reports the pointer over it: "true", "false", or "absent".
        function scopedWindowGeometry(hostKey: string, id: string, scopeType: string, scopeText: string, type: string, text: string): string {
            const found = root.scopedItem(hostKey, id, scopeType, scopeText, type, text);
            return found === null ? "absent" : root.json(root.pointerBox(found, false));
        }
        function scopedItemHovered(hostKey: string, id: string, scopeType: string, scopeText: string, type: string, text: string): string {
            const found = root.scopedItem(hostKey, id, scopeType, scopeText, type, text);
            return found === null ? "absent" : String(root.pointerHovered(found));
        }
        function scopedItemRead(hostKey: string, id: string, scopeType: string, scopeText: string, type: string, property: string): string {
            const found = root.scopedItem(hostKey, id, scopeType, scopeText, type, null);
            return found === null ? "absent" : root.json(found[property]);
        }
        function windowGeometry(hostKey: string, id: string, type: string, text: string): string {
            return root.labelledBox(hostKey, id, type, text, true);
        }
        // windowGeometry for a shown item enabled or not, so a row reaches
        // a disabled control.
        function shownWindowGeometry(hostKey: string, id: string, type: string, text: string): string {
            return root.labelledBox(hostKey, id, type, text, false);
        }
        // The keyboard's focus chain from the focused item under an
        // instance: the page, `ListPage` or `PluginPage`, owning that item
        // and each of the next STEPS items Tab reaches, or Shift+Tab for a
        // negative count, "none" for one outside both, as a list. Nothing
        // is focused by the walk.
        function focusChain(hostKey: string, id: string, steps: int): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const focused = root.descendants(item).filter(child => child.activeFocus);
            if (focused.length === 0) return "no-focus";
            const pageOf = node => {
                for (let at = node; at !== null && at !== undefined; at = at.parent) {
                    const type = root.typeName(at);
                    if (type === "ListPage" || type === "PluginPage") return type;
                }
                return "none";
            };
            let at = focused[focused.length - 1];
            const out = [pageOf(at)];
            for (let i = 0; i < Math.abs(steps) && at; i++) {
                at = at.nextItemInFocusChain(steps > 0);
                out.push(at ? pageOf(at) : "end");
            }
            return root.json(out);
        }
        // Every Menu under an instance, in tree order, as it stands: open or
        // not, its entries' texts, the checked ones, the highlighted one and
        // whether its entries scroll. A menu builds the window that holds
        // its list on its first open, so one never opened reads no scroll.
        function menus(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            return root.json(root.descendants(item).filter(child => typeof child.items === "function" && child.opened !== undefined).map(menu => {
                const entries = menu.items();
                const area = menu.scrollArea;
                return {
                    opened: menu.opened,
                    entries: entries.map(e => e.text),
                    checked: entries.filter(e => e.checked).map(e => e.text),
                    current: menu.currentIndex >= 0 && menu.currentIndex < entries.length ? entries[menu.currentIndex].text : null,
                    overflowing: area !== null && area.overflowing,
                    barVisible: area !== null && area.bar.visible,
                    barHovered: area !== null && area.bar.hovered,
                    anchorType: root.typeName(menu.anchorItem)
                };
            }));
        }
        // The one open Menu under an instance scrolled so its highlighted
        // entry's top is `offset` above the list's top edge, held inside
        // its entries, as the distance the entry's top then lies above that
        // edge; `menus-open=<n>` or `no-highlight` when there is none.
        function scrollMenu(hostKey: string, id: string, offset: real): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const open = root.descendants(item).filter(child => typeof child.items === "function" && child.opened === true);
            if (open.length !== 1) return "menus-open=" + open.length;
            const entries = open[0].items();
            const current = open[0].currentIndex;
            if (current < 0 || current >= entries.length) return "no-highlight";
            const area = open[0].scrollArea;
            area.contentY = Math.max(0, Math.min(entries[current].y + offset, area.contentHeight - area.height));
            return root.json(area.contentY - entries[current].y);
        }
        // Every shown ScrollArea under an instance, in tree order: its
        // scroll position, content height and height, and its bar's and
        // thumb's boxes in the window's coordinates.
        function scrollAreas(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            return root.json(root.shownScrollAreas(item).map(area => ({
                contentY: area.contentY,
                contentHeight: area.contentHeight,
                height: area.height,
                contentWidth: area.contentWidth,
                width: area.width,
                barVisible: area.bar.visible,
                bar: root.windowBox(area.bar),
                thumb: root.windowBox(area.bar.thumb)
            })));
        }
        // The innermost Flickable, a ScrollArea or a list view included,
        // holding the first shown item under an instance that reads `text`
        // (reads): its type, scroll position, content height, height, the
        // mouse buttons that drag it and its box in the window's
        // coordinates, or `absent` / `no-view`.
        function viewHolding(hostKey: string, id: string, text: string): string {
            const view = root.viewOf(hostKey, id, text);
            if (typeof view === "string") return view;
            return root.json({
                type: root.typeName(view), contentY: view.contentY, contentHeight: view.contentHeight,
                height: view.height, acceptedButtons: view.acceptedButtons, box: root.windowBox(view)
            });
        }
        // A virtual notification face can unload during a native wheel.
        // Choose its view and read that view in the same event-loop turn.
        function notificationViewHolding(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const face = root.descendants(item).find(child => root.typeName(child) === "CardFace" && root.visibleInTree(child));
            if (face === undefined) return "absent";
            for (let view = face.parent; view !== null && view !== item.parent; view = view.parent) {
                if (view.contentY === undefined || view.flickableDirection === undefined) continue;
                return root.json({
                    type: root.typeName(view), contentY: view.contentY, contentHeight: view.contentHeight,
                    height: view.height, acceptedButtons: view.acceptedButtons, box: root.windowBox(view)
                });
            }
            return "no-view";
        }
        // Sets viewHolding's view to a clamped scroll position and answers it.
        function setViewY(hostKey: string, id: string, text: string, y: real): string {
            const view = root.viewOf(hostKey, id, text);
            if (typeof view === "string") return view;
            view.contentY = Math.max(0, Math.min(y, view.contentHeight - view.height));
            return String(view.contentY);
        }
        // Sets the mouse buttons that drag the view viewHolding finds, so a
        // row's control gives one view Qt's left-button drag back; answers
        // the buttons it held before.
        function setViewButtons(hostKey: string, id: string, text: string, buttons: int): string {
            const view = root.viewOf(hostKey, id, text);
            if (typeof view === "string") return view;
            const before = view.acceptedButtons;
            view.acceptedButtons = buttons;
            return String(before);
        }
        // Turns the touchpad scroll of the view viewHolding finds off, or
        // back on while the view is interactive, as it declares it, so a
        // row's control gives one view Qt's own handling of a swipe back;
        // answers whether it was on before, or `no-touchpad` for a view
        // that declares none.
        function setViewTouchpad(hostKey: string, id: string, text: string, on: bool): string {
            const view = root.viewOf(hostKey, id, text);
            if (typeof view === "string") return view;
            const area = view.contentItem.children.find(child => root.typeName(child) === "TouchpadScroll");
            if (area === undefined) return "no-touchpad";
            const before = area.enabled;
            area.enabled = on ? Qt.binding(() => view.interactive) : false;
            return String(before);
        }
        // The one Dialog under an instance: its box in the window's
        // coordinates and whether its card's own MouseArea, which takes the
        // presses that land on the card's empty space, is enabled; or a
        // failure word from dialogCardArea.
        function dialogCard(hostKey: string, id: string): string {
            const area = root.dialogCardArea(hostKey, id);
            if (typeof area === "string") return area;
            return root.json({ box: root.windowBox(area.dialog), enabled: area.area.enabled, shown: root.visibleInTree(area.dialog) });
        }
        // Turns that MouseArea on or off, so a row's control lets a click
        // on the card fall through to what lies under the dialog; answers
        // whether it was enabled before.
        function setDialogCard(hostKey: string, id: string, enabled: bool): string {
            const area = root.dialogCardArea(hostKey, id);
            if (typeof area === "string") return area;
            const before = area.area.enabled;
            area.area.enabled = enabled;
            return String(before);
        }
        // Whether an item under the instance holds keyboard focus in an
        // active window, so a row types only once the compositor gave the
        // surface the keyboard.
        // PROPERTY of the first item named TYPE under an instance, in tree
        // order, as JSON: a view a Loader holds inside an overlay.
        // Every item named `type` under an instance, in tree order, as the
        // values of its comma-separated `properties`, a colour as its
        // #aarrggbb name, as layerItems reads a layer's.
        // The setup work the shown tab draws (setupWork), or the steps of a
        // page with a Setup tab.
        function setupRows(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const old = root.pageEntryRows(item, true);
            return root.json(old.length > 0 ? old : root.setupWork(item));
        }
        function settingRows(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            return item === null ? "absent" : root.json(root.pageEntryRows(item, false));
        }
        // Rendered settings editors, including rows below the scroll viewport.
        // Read geometry alone: a password field's text never leaves its owner.
        // Nested bounded controls belong to their composite (for example a
        // SavedSlider's rail), so its outer allocation is the measured input.
        function settingsInputGeometry(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const inputs = [];
            for (const input of root.descendants(item)) {
                // SettingField's multi-choice menu is a Button, with compact
                // bounds but the same full-width boxed allocation as Select.
                const menuInput = input.minimumWidth === Theme.control.minWidth && input.listOpen !== undefined;
                if (!root.visibleInTree(input) || !(input.minimumWidth >= Theme.field.minWidth || menuInput) || !Number.isFinite(input.maximumWidth)) continue;
                let row = null;
                for (let at = input.parent; at !== null; at = at.parent) {
                    if (at.objectName === "fieldRow") { row = at; break; }
                    if (typeof at.minimumWidth === "number" && typeof at.maximumWidth === "number") break;
                }
                if (row === null) continue;
                const box = target => {
                    const at = target.mapToItem(row, 0, 0);
                    return [at.x, at.y, target.width, target.height];
                };
                const shortcut = root.matchesType(input, "ShortcutField");
                const actual = shortcut ? root.descendants(input).find(child => input.typing
                    ? child.escapeReverts === true : String(child).indexOf("QQuickAbstractButton") === 0) : input;
                if (actual === undefined) return "input-box-absent";
                inputs.push({ type: root.typeName(input), label: row.label, box: box(actual),
                    allocation: row.valueWidth, start: row.valueX,
                    shortcut: shortcut, editable: shortcut && input.editable,
                    tools: !shortcut || !input.toolsShown ? [] : root.descendants(input).filter(child => child.inUse !== undefined && child.iconName !== undefined && root.visibleInTree(child)).map(box),
                    caps: !shortcut ? [] : root.descendants(input).filter(child => root.matchesType(child, "Kbd") && root.visibleInTree(child)).map(box) });
            }
            return root.json(inputs);
        }
        // The rendered key list's real ChoiceField ancestor, not its
        // declared destination. A list moved to Details has no such field.
        function settingKeyRows(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const rows = root.descendants(item).filter(child => root.typeName(child) === "StatusRow"
                && root.visibleInTree(child) && child.width > 0 && child.height > 0
                && child.entry !== null && child.entry.type === "presenceList");
            return root.json(rows.map(row => ({ key: row.entry.key, setting: row.entry.setting,
                field: root.choiceFieldKey(row, item) })));
        }
        // Every shown Text item named TYPE under an instance, in tree order,
        // as { text, ink: [x, y, width, height] }: its glyphs' ink box in
        // screen coordinates, as descendantGeometry reads boxes:
        // TextMetrics.tightBoundingRect placed at the item's first baseline
        // and at the line start its horizontal alignment gives. One line of
        // text each.
        function textInk(hostKey: string, id: string, type: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            return root.json(root.displayedTextItems(item).filter(child => root.matchesType(child, type)).map(owner => {
                const child = root.displayedTextRenderer(owner);
                inkMetrics.font = child.font;
                inkMetrics.text = root.displayedText(owner);
                const rect = inkMetrics.tightBoundingRect;
                const free = child.width - inkMetrics.advanceWidth;
                const start = child.horizontalAlignment === Text.AlignHCenter ? free / 2 : child.horizontalAlignment === Text.AlignRight ? free : 0;
                const at = child.mapToGlobal(start + rect.x, child.baselineOffset + rect.y);
                return { text: root.displayedText(owner), ink: [at.x, at.y, rect.width, rect.height] };
            }));
        }
        function itemValues(hostKey: string, id: string, type: string, properties: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const names = properties === "" ? [] : properties.split(",");
            return root.json(root.descendants(item).filter(child => root.matchesType(child, type)).map(child => {
                const values = {};
                for (const name of names) values[name] = root.propertyValue(child, name);
                return values;
            }));
        }
        // Plant an oversized rendered control for the input-width smoke
        // check. Disable the private allocation correction on this instance.
        // Closing the disposable window destroys the planted fault.
        function forceInputWidth(hostKey: string, id: string, type: string, width: real): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const input = root.descendants(item).find(child => root.matchesType(child, type) && child.visible && child.maximumWidth !== undefined);
            if (input === undefined) return "absent";
            const constraint = Array.from(input.data).find(child => root.typeName(child) === "InputWidth");
            if (constraint === undefined) return "constraint-absent";
            constraint.ready = false;
            input.width = width;
            return root.json(input.width);
        }
        function readDescendant(hostKey: string, id: string, type: string, property: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const found = root.descendants(item).find(child => root.matchesType(child, type));
            if (found === undefined) return "absent";
            const json = root.json(found[property]);
            return json === undefined ? "undefined" : json;
        }
        function bluetoothObserve(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const sections = root.descendants(item).find(child => root.typeName(child) === "DeviceSections");
            if (sections === undefined) return "absent";
            const section = root.descendants(sections).find(child => child instanceof Ui.Section && child.title === "Nearby");
            if (section === undefined) return "nearby-section-absent";
            const list = root.descendants(section).find(child => child instanceof Ui.DeviceList);
            if (list === undefined) return "nearby-list-absent";
            let pane = sections.parent;
            while (pane !== null && !(pane instanceof Ui.Pane)) pane = pane.parent;
            root.bluetoothView = pane === null ? null : pane.scrollArea;
            root.bluetoothObserved = sections;
            root.bluetoothList = list;
            root.bluetoothPublications = [];
            root.bluetoothTrace = [root.bluetoothFacts()];
            return "observing";
        }
        function bluetoothObservation(): string {
            return root.json({ samples: root.bluetoothTrace, publications: root.bluetoothPublications, current: root.bluetoothFacts() });
        }
        function bluetoothObserveEnd(): string {
            root.bluetoothObserved = null;
            root.bluetoothList = null;
            root.bluetoothView = null;
            root.bluetoothTrace = [];
            root.bluetoothPublications = [];
            return "ended";
        }
        function bluetoothFocus(index: int): string {
            const list = root.bluetoothList;
            if (list === null) return "absent";
            if (index < 0 || index >= list.rows.length) return "index-absent";
            list.current = index;
            list.focusCurrent(Qt.TabFocusReason);
            return list.currentKey;
        }
        function bluetoothMiddle(): string {
            const view = root.bluetoothView;
            if (view === null) return "absent";
            view.contentY = Math.max(0, (view.contentHeight - view.height) / 2);
            return root.json([view.contentY, view.contentHeight, view.height]);
        }
        function bluetoothOpeningArm(id: string): string {
            if ((Plugins.built.window || []).some(row => row.id === id)) return "already-open";
            root.bluetoothOpeningCount = -1;
            root.bluetoothOpeningId = id;
            return "armed";
        }
        function bluetoothOpeningPublication(): int { return root.bluetoothOpeningCount; }
        // Compare the actual native height to the settled request.
        // https://quickshell.org/docs/v0.3.1/types/Quickshell/QsWindow/
        function bluetoothOpeningHeight(id: string): string {
            const item = root.instance("window", id);
            if (item === null) return root.json({ state: "absent" });
            const win = item.QsWindow.window;
            if (win === null || !win.backingWindowVisible) return root.json({ state: "hidden" });
            return root.json({ state: "shown", height: win.height, requestedHeight: win.implicitHeight });
        }
        function bluetoothTimerState(): string {
            const sections = root.bluetoothObserved;
            if (sections === null) return "absent";
            return root.json(sections.resources.filter(child => child instanceof Timer).map(timer => timer.running));
        }
        function bluetoothViewOpened(hostKey: string, id: string, opened: bool): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            if (opened) item.open("{}");
            else item.close();
            return opened ? "opened" : "closed";
        }
        function readMatchingDescendant(hostKey: string, id: string, type: string, key: string, value: string, property: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const found = root.descendants(item).find(child => root.matchesType(child, type) && String(child[key]) === value);
            if (found === undefined) return "absent";
            const json = root.json(found[property]);
            return json === undefined ? "undefined" : json;
        }
        // The first titled Pane under an instance: the title, its content
        // edges, the title row centre, and the boxes of the h3 title label,
        // the header switch and the settings gear, all in the pane's own
        // coordinates. Rows use it for shared dropdown header geometry
        // without adding readbacks to the shipped Pane API.
        function paneHeader(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const pane = root.descendants(item).find(child => root.typeName(child) === "Pane" && child.title !== undefined && child.title !== "");
            if (pane === undefined) return "absent";
            const titleOwner = root.displayedTextItems(pane).find(child => child.role === "h3" && root.displayedText(child) === pane.title);
            const title = titleOwner === undefined ? undefined : root.displayedTextRenderer(titleOwner);
            const gear = root.descendants(pane).find(child => root.typeName(child) === "IconButton" && child.label === "Settings" && child.visible);
            // The header switch beside the gear: the last shown entry's
            // drawn Switch.
            const shown = Array.from(pane.switches).filter(entry => entry.control !== null);
            const sw = shown.length === 0 ? null : shown[shown.length - 1].control;
            // Boxes in the pane's own coordinates, the frame its content
            // edges and title row are read in.
            const box = child => { const at = child.mapToItem(pane, 0, 0); return [at.x, at.y, child.width, child.height]; };
            return root.json({
                title: pane.title,
                contentLeft: pane.contentInset,
                contentRight: pane.contentInset + pane.contentWidth,
                inlineGap: Theme.stack.inline,
                titleCenterY: pane.contentInset + pane.titleRowHeight / 2,
                titleBox: title === undefined ? null : box(title),
                switchBox: sw === null ? null : box(sw),
                switchChecked: sw === null ? null : sw.checked,
                switchEnabled: sw === null ? null : sw.enabled,
                gearBox: gear === undefined ? null : box(gear)
            });
        }
        // readDescendant over the items whose every ancestor is visible:
        // a list's own cursor rather than one in a closed flyout of the
        // same instance, whatever the cursor itself shows.
        function readShownDescendant(hostKey: string, id: string, type: string, property: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const placed = child => { for (let at = child.parent; at !== null && at !== item; at = at.parent) if (!at.visible) return false; return true; };
            const found = root.descendants(item).find(child => root.matchesType(child, type) && placed(child));
            if (found === undefined) return "absent";
            const json = root.json(found[property]);
            return json === undefined ? "undefined" : json;
        }
        // The name the theme browser's centre card draws, as JSON, or
        // `absent` while no ThemeCard is current.
        function currentThemeCardName(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const found = root.descendants(item).find(child => root.typeName(child) === "ThemeCard" && child.current === true);
            return found === undefined ? "absent" : root.json(found.modelData.name);
        }
        function paletteStrips(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const shown = child => {
                for (let at = child; at !== null && at !== item; at = at.parent)
                    if (at.visible === false) return false;
                return true;
            };
            return root.json(root.descendants(item)
                .filter(child => root.typeName(child) === "ThemeCard")
                .map(card => {
                    const strip = root.descendants(card).find(child => child.objectName === "paletteStrip" || (root.typeName(child) === "Row" && child.parent === card && child.height === Theme.space.xxl));
                    const swatches = strip === undefined ? [] : root.descendants(strip).filter(child => child !== strip && child.visible && child.width > 0 && child.color !== undefined);
                    return [card.modelData.name, shown(card), strip !== undefined && shown(strip), swatches.length];
                }));
        }
        // The deepest item under an instance holding the active focus, as
        // [type, text], an icon button's label as its text, so a keyboard row types only once the field it
        // means holds the keys, or "no-focus".
        function activeFocusItem(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const focused = root.descendants(item).filter(child => child.activeFocus);
            if (focused.length === 0) return "no-focus";
            const at = focused[focused.length - 1];
            const words = root.displayedText(at);
            return root.json([root.typeName(at), words !== undefined ? words
                : at.label !== undefined && at.label !== "" ? String(at.label) : at.text !== undefined ? String(at.text) : null]);
        }
        // The focused catalog action and the ToolRow that owns it. Qt also
        // marks enclosing FocusScopes active, so use the deepest focused
        // item, as activeFocusItem does, and follow its visual parents
        // (doc.qt.io/qt-6/qml-qtquick-item.html#activeFocus-prop and
        // #parent-prop). Details links have no model action.
        function focusedRowAction(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return root.json({ state: "absent" });
            const focused = root.descendants(item).filter(child => child.activeFocus);
            if (focused.length === 0) return root.json({ state: "no-focus" });
            const target = focused[focused.length - 1];
            if (!root.matchesType(target, "RowAction")) return root.json({ state: "not-row-action" });
            if (target.modelData === undefined || target.modelData === null) return root.json({ state: "no-action" });
            for (let at = target.parent; at !== null && at !== item; at = at.parent) {
                if (!root.matchesType(at, "ToolRow")) continue;
                if (at.row === null) return root.json({ state: "no-row" });
                return root.json({ state: "row-action", rowKey: at.row.key, action: target.modelData });
            }
            return root.json({ state: "no-row" });
        }
        // Whether the item holding the keys under an instance lies inside
        // an item named `type`, such as a page, whichever of its controls
        // holds them.
        function activeFocusWithin(hostKey: string, id: string, type: string): bool {
            const item = root.instance(hostKey, id);
            if (item === null) return false;
            const focused = root.descendants(item).filter(child => child.activeFocus);
            if (focused.length === 0) return false;
            for (let at = focused[focused.length - 1]; at !== null && at !== undefined && at !== item; at = at.parent)
                if (root.matchesType(at, type)) return true;
            return false;
        }
        function activeFocusIn(hostKey: string, id: string): bool {
            const item = root.instance(hostKey, id);
            return item !== null && root.descendants(item).some(child => child.activeFocus);
        }
        // Whether Qt has activated the window that holds an instance: its
        // root item, the instance's topmost ancestor, holds the active
        // focus. A plugin that takes no focus leaves it on the host's slot,
        // so this reads a window whatever its plugin focuses.
        function windowFocused(hostKey: string, id: string): bool {
            let at = root.instance(hostKey, id);
            if (at === null) return false;
            while (at.parent !== null) at = at.parent;
            return at.activeFocus;
        }
        // The focused descendant of an instance as [type, text or label,
        // visualFocus, ringShown, inView], or no-focus / absent.
        function focused(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const focused = root.descendants(item).filter(child => child.activeFocus);
            if (focused.length === 0) return "no-focus";
            const target = focused[focused.length - 1];
            const label = () => {
                for (let at = target; at !== null && at !== item && at !== undefined; at = at.parent) {
                    try {
                        if (at.focusExample !== undefined && at.focusExample !== "") return String(at.focusExample);
                    } catch (e) {}
                }
                const words = root.displayedText(target);
                if (words !== undefined && words !== "") return words;
                if (target.text !== undefined && target.text !== "") return String(target.text);
                if (target.label !== undefined && target.label !== "") return String(target.label);
                try {
                    if (target.Accessible !== undefined && target.Accessible.name !== "") return String(target.Accessible.name);
                } catch (e) {}
                return "";
            };
            const targetIsScrollAreaProxy = target.parent !== null && root.typeName(target.parent) === "ScrollArea";
            const ringOwner = targetIsScrollAreaProxy ? target.parent : target;
            const ringShown = root.descendants(ringOwner).some(child => root.typeName(child) === "FocusRing" && child.visible);
            const window = target.Window.window;
            let inView = window !== null && target.width > 0 && target.height > 0;
            if (inView) {
                const at = target.mapToItem(null, 0, 0);
                inView = at.x >= 0 && at.y >= 0 && at.x + target.width <= window.width && at.y + target.height <= window.height;
            }
            for (let at = target.parent; inView && at !== null && at !== item; at = at.parent) {
                if (at.contentY === undefined || at.contentX === undefined || at.clip !== true) continue;
                const pos = target.mapToItem(at, 0, 0);
                inView = pos.x >= 0 && pos.y >= 0 && pos.x + target.width <= at.width && pos.y + target.height <= at.height;
            }
            return root.json([targetIsScrollAreaProxy ? "ScrollArea" : root.typeName(target), label(), target.visualFocus === true || ringShown, ringShown, inView]);
        }
        function focusExample(hostKey: string, id: string, name: string): string {
            return focusExampleAt("", hostKey, id, name);
        }
        function popupFocusExample(copyName: string, name: string): string {
            return focusExampleAt(copyName, "", "", name);
        }
        function focusExampleAt(copyName: string, hostKey: string, id: string, name: string): string {
            const item = copyName === "" ? root.instance(hostKey, id) : root.popupCopies[copyName];
            if (item === null || item === undefined) return "absent";
            const owner = root.descendants(item).find(child => {
                try { return child.focusExample === name; } catch (e) { return false; }
            });
            if (owner === undefined) return "absent";
            let target = owner;
            const focusable = child => child !== undefined && child.forceActiveFocus !== undefined && child.visible !== false && child.enabled !== false && (child.activeFocusOnTab === true || child.focusPolicy === Qt.StrongFocus || child.focusPolicy === Qt.TabFocus);
            if (!focusable(target)) {
                target = root.descendants(owner).find(child => focusable(child));
            }
            if (target === undefined) return "no-focusable";
            // As a Tab gives it: the ring shows focus a key moved (D154).
            Ui.KeyNavLogic.noteNavigation();
            target.forceActiveFocus(Qt.TabFocusReason);
            return "focused";
        }
        // The launcher's rows as it draws them, in list order: each
        // LauncherRow delegate's kind, label and detail.
        function launcherRows(hostKey: string, id: string): string {
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const rows = root.descendants(item).filter(child => /^LauncherRow_QMLTYPE_/.test(String(child)) && child.index >= 0);
            rows.sort((a, b) => a.index - b.index);
            return root.json(rows.map(row => [row.kind, row.label, row.detail]));
        }
        // Build a copy of a popup from FILE, a path beside the shipped file
        // so its imports and sibling types resolve as the shipped one's do,
        // as a child of the instance HOST_KEY/ID, whose item it anchors to,
        // with PROPERTIES, a JSON object, as its initial properties; a value
        // "@instance" there, at the top or one object down, is that item.
        // A list is assigned once the copy is made, since a list handed to
        // createObject stops being an array. Kept under
        // NAME: `ok`, or the component's error.
        function popupLoad(name: string, file: string, hostKey: string, id: string, properties: string): string {
            if (name in root.popupCopies) return "loaded";
            const item = root.instance(hostKey, id);
            if (item === null) return "absent";
            const resolve = value => value === "@instance" ? item : value === "@reader" ? root : value;
            const given = JSON.parse(properties);
            const initial = {};
            const lists = {};
            for (const key of Object.keys(given)) {
                const value = given[key];
                if (Array.isArray(value)) lists[key] = value;
                else if (value !== null && typeof value === "object") {
                    const inner = {};
                    for (const k of Object.keys(value)) inner[k] = resolve(value[k]);
                    initial[key] = inner;
                } else initial[key] = resolve(value);
            }
            const component = Qt.createComponent("file://" + file);
            if (component.status !== Component.Ready) return IpcPages.answer("error: " + component.errorString().trim().replace(/\n/g, " "));
            const made = component.createObject(item, initial);
            if (made === null) return "error: create";
            for (const key of Object.keys(lists)) made[key] = lists[key];
            const next = Object.assign({}, root.popupCopies);
            next[name] = made;
            root.popupCopies = next;
            return "ok";
        }
        // Call member VERB of copy NAME with no argument: `ok`, or `absent`.
        function popupCall(name: string, verb: string): string {
            const copy = root.popupCopies[name];
            if (copy === undefined) return "absent";
            copy[verb]();
            return "ok";
        }
        // Call member VERB of copy NAME with the one argument ARG: `ok`, or
        // `absent`.
        function popupCallWith(name: string, verb: string, arg: string): string {
            const copy = root.popupCopies[name];
            if (copy === undefined) return "absent";
            copy[verb](arg);
            return "ok";
        }
        // PROPERTY of copy NAME as JSON, or `absent`.
        function popupRead(name: string, property: string): string {
            const copy = root.popupCopies[name];
            return copy === undefined ? "absent" : root.json(copy[property]);
        }
        function popupDrop(name: string): string {
            if (!(name in root.popupCopies)) return "absent";
            const copy = root.popupCopies[name];
            const next = Object.assign({}, root.popupCopies);
            delete next[name];
            root.popupCopies = next;
            // A host-close case may already have destroyed its child copy.
            if (copy !== undefined && copy !== null && typeof copy.destroy === "function") copy.destroy();
            return "ok";
        }
        // Build a disposable panel host copy from FILE on the focused
        // screen. Rows use this for host controls whose window activation
        // must behave like a real unanchored summon.
        function panelHostLoad(name: string, file: string, id: string): string {
            const made = root.hostCopy(name, file, screen => ({ pluginId: id, screen: screen }));
            return typeof made === "string" ? made : "ok";
        }
        // Build a disposable SummonLayer copy from FILE: plugin ID's KIND
        // summoned without an anchor on the focused screen, as SummonHost
        // builds it; the row calls the plugin's open(), as the host does
        // once the slot has built it. The copy's `dismissed` is counted
        // under NAME, which summonLayerDismissals reads.
        function summonLayerLoad(name: string, file: string, id: string, kind: string): string {
            const made = root.hostCopy(name, file, screen => ({ pluginId: id, kind: kind, request: { payloadJson: "{}", anchor: null, anchored: false, screen: screen, returnFocus: null, returnFocusWasVisual: false } }));
            if (typeof made === "string") return made;
            const counts = Object.assign({}, root.layerDismissals);
            counts[name] = 0;
            root.layerDismissals = counts;
            made.dismissed.connect(() => {
                const next = Object.assign({}, root.layerDismissals);
                next[name] = (next[name] || 0) + 1;
                root.layerDismissals = next;
            });
            return "ok";
        }
        function summonLayerDismissals(name: string): string {
            return name in root.layerDismissals ? String(root.layerDismissals[name]) : "absent";
        }
        // Build a disposable OverlaySurface copy with the real layer
        // component, on its first screen. Only the copy's mask differs;
        // the fixture, pointer and receiver are the row's normal ones.
        // popupDrop owns its teardown with the other surface copies.
        function layerSurfaceLoad(name: string, file: string, id: string): string {
            if (name in root.popupCopies) return "loaded";
            const entry = Layers.entries.find(e => e.pluginId === id);
            if (entry === undefined) return "absent";
            const original = entry.screens[Object.keys(entry.screens).sort()[0]];
            if (original === undefined) return "no-screen";
            const component = Qt.createComponent("file://" + file);
            if (component.status !== Component.Ready) return IpcPages.answer("error: " + component.errorString().trim().replace(/\n/g, " "));
            const made = component.createObject(root, { placement: "center", inset: 0, visible: false });
            if (made === null) return "error: create";
            made.screen = original.screen;
            made.WlrLayershell.namespace = "vgs:layer-control";
            made.WlrLayershell.keyboardFocus = WlrKeyboardFocus.None;
            const content = entry.component.createObject(made.contentItem);
            if (content === null) {
                made.destroy();
                return "error: content";
            }
            content.screen = original.screen;
            content.anchors.fill = made.contentItem;
            made.inputItems = Qt.binding(() => content.inputItems);
            made.inputAll = Qt.binding(() => content.inputAll);
            const next = Object.assign({}, root.popupCopies);
            next[name] = made;
            root.popupCopies = next;
            made.visible = true;
            return "ok";
        }
        // The prompt of FILE, the sandbox tree's vgs.polkit Prompt.qml,
        // built in a stand-in of the summon host's overlay layer surface on
        // the focused screen and opened as the host opens it, over a fresh
        // stand-in flow its `shell` lends as the polkit agent's. The plugin
        // itself stays disabled, so the core builds no agent. `ok`, or a
        // keyed refusal.
        function polkitStandInOpen(file: string): string {
            if (root.polkitStandIn !== null) return "refused: stand-in=open";
            const screen = Compositor.focusedScreen();
            if (screen === null) return "refused: screen=none";
            const component = Qt.createComponent("file://" + file);
            if (component.status !== Component.Ready) return IpcPages.answer("error: " + component.errorString().trim().replace(/\n/g, " "));
            const flow = polkitStandInFlow.createObject(root);
            const surface = polkitStandInSurface.createObject(root, { visible: false });
            if (flow === null || surface === null) {
                if (flow !== null) flow.destroy();
                if (surface !== null) surface.destroy();
                return "error: create";
            }
            const prompt = component.createObject(surface.contentItem);
            if (prompt === null) {
                surface.destroy();
                flow.destroy();
                return "error: prompt";
            }
            surface.screen = screen;
            prompt.anchors.fill = surface.contentItem;
            // Assigned after creation, as the core assigns it: a JS object
            // handed to createObject crosses a QVariant conversion.
            prompt.shell = { polkit: { agent: { flow: flow } } };
            root.polkitStandIn = { surface: surface, prompt: prompt, flow: flow };
            surface.visible = true;
            try {
                prompt.open("{}");
            } catch (e) {
                return IpcPages.answer("error: open " + e.message);
            }
            return "ok";
        }
        // The stand-in flow after a failed attempt: PAM asks again and
        // the prompt shows the failed note.
        function polkitStandInFail(): string {
            if (root.polkitStandIn === null) return "absent";
            root.polkitStandIn.flow.failed = true;
            return "ok";
        }
        // Close the prompt as the host does before it hides a surface,
        // then destroy the surface, the prompt and the flow. Answers the
        // flow's submit and cancel counts as JSON, read after the close.
        function polkitStandInDrop(): string {
            const standIn = root.polkitStandIn;
            if (standIn === null) return "absent";
            root.polkitStandIn = null;
            standIn.prompt.close();
            const counts = root.json({ submits: standIn.flow.submits, cancels: standIn.flow.cancels });
            standIn.surface.destroy();
            standIn.flow.destroy();
            return counts;
        }
        // Build a copy of ThemeRunner from FILE, a path under the shell's
        // Core directory so its imports resolve as the shipped one's do:
        // `ok`, or the component's error.
        function runnerLoad(file: string): string {
            if (root.runnerCopy !== null) return "loaded";
            const component = Qt.createComponent("file://" + file);
            if (component.status !== Component.Ready) return IpcPages.answer("error: " + component.errorString());
            const made = component.createObject(root, { notificationHub: Capabilities.themes.notificationHub });
            if (made === null) return "error: create";
            root.runnerAnswers = {};
            root.runnerCopy = made;
            return "ok";
        }
        // Call the copy's member VERB with ARG as a capability call would,
        // its answers kept by verb; the member's reply, `ok` for none.
        function runnerCall(verb: string, arg: string): string {
            return root.callRunner(verb, [arg]);
        }
        // How many times the copy answered VERB.
        function runnerAnswered(verb: string): int {
            return verb in root.runnerAnswers ? root.runnerAnswers[verb].count : 0;
        }
        function themeNoticeRuns(): int { return Notifier.runs.length; }
        // The copy's lending record, or `absent`.
        function runnerRecord(): string { return root.runnerCopy === null ? "absent" : root.json(root.runnerCopy.record()); }
        function runnerDrop(): string {
            if (root.runnerCopy === null) return "absent";
            root.runnerCopy.destroy();
            root.runnerCopy = null;
            return "ok";
        }
        // Count visible text nodes under items named `type` whose text
        // contains NEEDLE. Rows use this for large drawn-text checks where
        // the count is the contract and the full text would page.
        function itemTextCount(hostKey: string, id: string, type: string, needle: string): int {
            const item = root.instance(hostKey, id);
            if (item === null) return 0;
            const found = root.descendants(item).find(child => root.matchesType(child, type) && root.visibleInTree(child));
            return found === undefined ? 0 : root.displayedTextItems(found).filter(child => root.displayedText(child).indexOf(needle) !== -1).length;
        }
        // Count visible ImageText items under items named `type` that hold
        // at least one image segment. The row separately controls paged IPC.
        function itemImageTextCount(hostKey: string, id: string, type: string): int {
            const item = root.instance(hostKey, id);
            if (item === null) return 0;
            const shown = child => {
                for (let at = child; at !== null && at !== item; at = at.parent)
                    if (at.visible === false) return false;
                return true;
            };
            const hasImage = child => {
                for (const segment of child.segments || [])
                    if (segment.image !== undefined && segment.image !== "") return true;
                return false;
            };
            const found = root.descendants(item).find(child => root.matchesType(child, type) && shown(child));
            if (found === undefined) return 0;
            return root.descendants(found).filter(child => root.typeName(child) === "ImageText" && shown(child) && hasImage(child)).length;
        }
    }
}
