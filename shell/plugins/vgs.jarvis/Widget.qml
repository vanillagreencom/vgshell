import QtQuick
import QtQuick.Effects
import qs.Commons
import qs.Ui
import "Appearance.js" as Appearance
import "WidgetView.js" as View
import "AccountProviders.js" as Providers

// The Jarvis icon in the bar. WidgetView decides the icon's state from the
// same Session phases and voice levels as the orb. The tooltip
// names the current status. A click,
// Space (which the button turns into a click), Return and keypad Enter
// call the service's `console-toggle` IPC handler, which opens the
// console at a shown reply card's answer and otherwise opens or closes it
// (Service.toggleConsole).
// The bar menu exposes the call controls and its own Settings route.
// While the reply card shows, the J's tooltip stays closed, and the card's
// box is this widget's `cover`.
BarWidget {
    id: root

    // Core/Plugins.qml createWidget hands this widget the plugin's shell,
    // whose settings hold the Talk preference and voice from the first frame;
    // the Session's own settings arrive only after the daemon's hello.
    readonly property var view: shell === null ? View.view({}, null)
        : View.view(shell.status.values, Providers.cloudVoice(shell.settings.voiceProvider))
    readonly property var meter: view.meter

    // The tasks that wait on the owner, the number the console's Owner Tasks says.
    readonly property int openTasks: shell === null ? 0 : View.openTasks(shell.status.values)
    readonly property string openTasksText: openTasks === 0 ? "" : openTasks + (openTasks === 1 ? " task for you" : " tasks for you")
    implicitWidth: item.implicitWidth
    implicitHeight: barSize
    readonly property var detail: shell === null || shell.status.values.detail === undefined ? null : shell.status.values.detail
    // System microphone and independent voice mute, as the service read them.
    readonly property var microphoneMuted: View.microphoneMuted(shell === null ? undefined : shell.status.values.microphoneMute)
    readonly property bool voiceMuted: detail !== null && detail.state.voiceMute.kind === "on"
    // The host observes this real BarItem and its existing dot. The widget
    // neither acknowledges a frame nor sends an admission grant.
    presentationItem: item
    presentationKey: detail === null ? "" : detail.state.gen + ":" + (view.state === "listening" ? "listening" : "present")
    // BarWidget looks up the clicked index before it closes the menu. Hold
    // the task's rows until then, even if the menu itself ends the task.
    property var taskMenu: null
    onFrameMenuOpenChanged: taskMenu = frameMenuOpen && view.skydive !== null ? frameActions : null
    // A new daemon can reuse operation numbers. Retire the old click
    // on withdrawal, before a replacement publishes its first Session.
    onDetailChanged: if (detail === null && taskMenu !== null) taskMenu[0].action = () => {}
    frameActions: taskMenu ?? View.menuEntries(root.microphoneMuted, root.voiceMuted, detail === null ? null : detail.state, view.skydive)
        .map(entry => {
            const action = entry.intent !== undefined ? () => {
                const intent = View.menuIntent(entry, root.detail?.state, root.view.skydive);
                if (intent !== "") root.offer(intent);
            }
                : () => root.shell.surfaces.openPage(entry.page, entry.tab);
            return { label: entry.label, icon: entry.icon, disabledReason: entry.disabledReason || "",
                action: action };
        })

    function toneColor(tone) {
        switch (tone) {
        case "calm": return Theme.bar.foreground;
        case "info": return Theme.color.info;
        case "success": return Theme.color.success;
        case "warning": return Theme.color.warning;
        case "danger": return Theme.color.danger;
        case "neutral": return Theme.color.textMuted;
        default: throw new Error("jarvis widget: tone " + JSON.stringify(tone) + " is not one of calm, info, success, warning, danger, neutral");
        }
    }

    // Open or close the console; answers the handler's reply.
    function openConsole() {
        const reply = shell.ipc.call("console-toggle", "");
        if (reply !== "ok") console.warn("jarvis widget: console " + reply);
        return reply;
    }

    // NAME, the service's handler of a Jarvis menu entry's intent;
    // answers the handler's reply.
    function offer(name) {
        const reply = shell.ipc.call(name, "");
        if (reply !== "ok") console.warn("jarvis widget: " + name + " " + reply);
        return reply;
    }

    BarItem {
        id: item
        anchors.centerIn: parent
        label: root.view.tooltip + (root.openTasksText === "" ? "" : ", " + root.openTasksText)
        // Hide changes the tooltip. The bar keeps the full-strength J
        // except while Skydive controls the pointer.
        iconName: root.view.skydive === null ? "vgs-letter-j" : root.view.icon
        tone: {
            const color = Qt.color(root.toneColor(root.meter.tone));
            if (root.meter.key === "listening" || root.meter.key === "hearing") {
                // Leave contrast for the amber fill on both light and dark
                // bars, including a silent microphone with no fill at all.
                const foreground = Qt.color(Theme.bar.foreground);
                const dark = Qt.color(Theme.contrastOf(Qt.color(Theme.bar.background))).r > 0.5;
                foreground.a = dark ? 0.45 : 0.35;
                return Theme.composite(foreground, Theme.bar.background);
            }
            if (root.meter.band !== undefined) {
                color.a = 1 / 3;
                return Theme.composite(color, Theme.bar.background);
            }
            if (!root.meter.dim) return color;
            const muted = Qt.color(Theme.color.textMuted);
            muted.a = 0.5;
            return Theme.composite(muted, color);
        }
        iconTone: ink.base
        stateDot: root.meter.dot
        stateDotForm: root.meter.form
        stateDotMotion: root.meter.motion
        count: root.openTasks > 0 ? String(root.openTasks) : ""
        tooltip: reply.drawing ? "" : root.view.tooltip
        tooltipDetails: reply.drawing ? [] : root.view.tooltipDetails.concat(root.openTasksText === "" ? [] : [root.openTasksText])
        onTooltipPageActivated: (page, tab) => root.frame.openPage(page, tab)
        onClicked: root.openConsole()

        // BarItem draws the base icon throughout. Only the moving colours
        // depend on the mask, so an empty layer leaves the icon visible.
        Item {
            id: ink
            objectName: "jarvis-ink"
            anchors.centerIn: item.contentItem
            width: Theme.bar.item.icon
            height: width
            readonly property bool still: Theme.motion.scale === 0
            readonly property real extent: mask.painted[3] - mask.painted[1]
            readonly property real level: Appearance.voiceResponse(root.meter.level, root.meter.drive)
            readonly property bool active: fill > 0 || brightness > 0 || bandStrength > 0 || beat.running || baseChange.running
            property real fill: {
                if (root.meter.drive !== "capture") return 0;
                if (!still) return level;
                // Keep the still pose for speech so the room does not flash it on.
                return root.meter.level >= View.NORMAL_VOICE_FLOOR ? 2 / 3 : 0;
            }
            property real brightness: root.meter.drive === "playback" ? (still ? 2 / 3 : level) : 0
            property real bandStrength: root.meter.band === undefined ? 0 : 1
            property color base: item.tone
            Behavior on base {
                enabled: !ink.still
                ColorAnimation { id: baseChange; duration: Theme.motion.duration.fast }
            }
            Behavior on fill {
                enabled: !ink.still
                onTargetValueChanged: rise.duration = targetValue > ink.fill ? Theme.motion.duration.fast : Theme.motion.duration.slow
                NumberAnimation { id: rise; easing.type: Theme.motion.easing.standard }
            }
            Behavior on brightness {
                enabled: !ink.still
                onTargetValueChanged: brighten.duration = targetValue > ink.brightness ? Theme.motion.duration.fast : Theme.motion.duration.slow
                NumberAnimation { id: brighten; easing.type: Theme.motion.easing.standard }
            }
            Behavior on bandStrength {
                enabled: !ink.still
                NumberAnimation { duration: Theme.motion.duration.fast }
            }
            visible: active

            Icon {
                id: mask
                name: item.iconName
                size: Theme.bar.item.icon
                visible: false
                layer.enabled: ink.active
            }
            // The gradient's bottom and top follow the painted extent,
            // excluding the empty margin in the shared icon box.
            Rectangle {
                anchors.fill: parent
                color: "transparent"
                layer.enabled: ink.active
                layer.effect: MultiEffect {
                    maskEnabled: true
                    maskSource: mask
                    // Keep the Icon's antialiased edges instead of turning
                    // every nonzero pixel into a solid part of the stroke.
                    maskThresholdMin: 0.5
                    maskSpreadAtMin: 1
                }

                Rectangle {
                    objectName: "jarvis-fill"
                    visible: height > 0
                    width: parent.width
                    height: ink.extent * ink.fill
                    y: mask.painted[3] - height
                    gradient: Gradient {
                        GradientStop { position: 0; color: Theme.bar.foreground }
                        GradientStop { position: 1; color: Theme.color.warning }
                    }
                }
                // Playback brightens the whole glyph together.
                Rectangle {
                    anchors.fill: parent
                    visible: opacity > 0
                    color: Theme.bar.foreground
                    opacity: ink.brightness
                }
                Rectangle {
                    anchors.fill: parent
                    color: Theme.bar.background
                    visible: opacity > 0
                    opacity: beat.running ? beat.amount : 0
                    SequentialAnimation {
                        id: beat
                        property real amount: 0
                        running: root.visible && root.meter.motion === "beating" && !ink.still
                        loops: Animation.Infinite
                        NumberAnimation { target: beat; property: "amount"; from: 0; to: 0.35; duration: Theme.progress.duration; easing.type: Theme.motion.easing.standard }
                        NumberAnimation { target: beat; property: "amount"; from: 0.35; to: 0; duration: Theme.progress.duration; easing.type: Theme.motion.easing.standard }
                    }
                }
                Rectangle {
                    id: light
                    objectName: "jarvis-band"
                    readonly property bool slow: root.meter.band === "slow"
                    property real travel: 0
                    visible: ink.bandStrength > 0
                    opacity: ink.bandStrength
                    width: parent.width
                    height: ink.extent * 0.4
                    y: mask.painted[3] - (ink.extent + height)
                        * (sweep.running ? travel : slow ? 1 / 3 : 1 / 2)
                    gradient: Gradient {
                        GradientStop { position: 0; color: "transparent" }
                        GradientStop { position: 0.25; color: Theme.color.info }
                        GradientStop { position: 0.75; color: Theme.color.info }
                        GradientStop { position: 1; color: "transparent" }
                    }
                    NumberAnimation on travel {
                        id: sweep
                        from: 0
                        to: 1
                        duration: light.slow ? Theme.voiceOrb.period / 2 : Theme.progress.duration
                        loops: Animation.Infinite
                        running: light.visible && !ink.still && duration > 0
                    }
                }
            }
        }
    }

    cover: reply.placedBox

    ReplyCard {
        id: reply
        parent: item
        shell: root.shell
    }
}
