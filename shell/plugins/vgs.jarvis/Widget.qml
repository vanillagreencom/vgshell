import QtQuick
import qs.Commons
import qs.Ui
import "WidgetView.js" as View
import "AccountProviders.js" as Providers

// The Jarvis icon in the bar. It draws the status the service publishes
// and runs nothing itself: one closed state table decides off, loading,
// ready, listening, working, speaking, muted and problem. The tooltip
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

    readonly property var ownerAsks: shell === null || shell.status.values.ownerAsks === undefined ? null : shell.status.values.ownerAsks
    // The asks still on the person, the number the console's Needs you says.
    readonly property int asksCount: View.asksNeedingYou(ownerAsks)
    readonly property bool hasAsks: asksCount > 0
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
    frameActions: View.menuEntries(root.microphoneMuted, root.voiceMuted, detail === null ? null : detail.state)
        .map(entry => {
            const action = entry.intent !== undefined ? () => root.offer(entry.intent)
                : () => root.shell.surfaces.openPage(entry.page, entry.tab);
            return { label: entry.label, icon: entry.icon, disabledReason: entry.disabledReason || "",
                action: action };
        })

    function toneColor(tone) {
        switch (tone) {
        case "calm": return Theme.bar.foreground;
        case "accent": return Theme.color.accent;
        case "info": return Theme.color.info;
        case "danger": return Theme.color.danger;
        case "neutral": return Theme.color.textMuted;
        default: throw new Error("jarvis widget: tone " + JSON.stringify(tone) + " is not one of calm, accent, info, danger, neutral");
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
        label: root.view.tooltip + (root.hasAsks ? ", " + root.asksCount + " asks need you" : "")
        iconName: root.view.icon
        tone: root.toneColor(root.view.tone)
        stateDot: root.view.stateDot
        count: root.hasAsks ? String(root.asksCount) : ""
        tooltip: reply.drawing ? "" : root.view.tooltip
        tooltipDetails: reply.drawing ? [] : root.view.tooltipDetails
        onTooltipPageActivated: (page, tab) => root.frame.openPage(page, tab)
        onClicked: root.openConsole()
    }

    cover: reply.placedBox

    ReplyCard {
        id: reply
        parent: item
        shell: root.shell
    }
}
