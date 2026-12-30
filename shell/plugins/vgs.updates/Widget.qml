import QtQuick
import qs.Commons
import qs.Ui
import "UpdatesLogic.js" as Logic

// The Updates icon in the bar. It draws the status the service publishes
// and runs nothing itself: a calm icon when every source is current, the
// accent tone with the pending count when updates wait, the warning tone
// when the check failed, a source failed or the check is stale, and a
// spinner while a check runs (UpdatesLogic.widgetView decides). The
// `hideWhenCurrent` setting hides it only while the last check succeeded
// and nothing waits. A left click opens or closes the Updates window; a
// middle click asks the service to update every source. The tooltip lists
// each source's count and when the last check ran, in the shell's one
// wording of a past moment (Timestamp). It is one BarItem, the pending
// count drawn as its corner badge.
BarWidget {
    id: widget

    readonly property var values: shell === null ? ({}) : shell.status.values
    readonly property var view: Logic.widgetView(values, setting("hideWhenCurrent", false))
    readonly property var tip: Logic.widgetTooltip(values, Time.now.getTime(), Timestamp.text)

    visible: !view.hidden
    implicitWidth: button.implicitWidth
    implicitHeight: barSize

    function toneColor(tone) {
        switch (tone) {
        case "calm": return Theme.bar.foreground;
        case "accent": return Theme.color.accent;
        case "warning": return Theme.color.warning;
        default: throw new Error("updates widget: tone " + JSON.stringify(tone) + " is not one of calm, accent, warning");
        }
    }

    // Open or close the Updates window; answers the window host's reply.
    function toggle() {
        const reply = shell.surfaces.toggle("window", "{}");
        if (reply !== "ok") console.warn("updates widget: window " + reply);
        return reply;
    }

    // Ask the service to offer the choice and update every source.
    function updateAll() {
        const reply = shell.ipc.call("update-all", "");
        const problem = Logic.replyLine(reply);
        if (problem !== "") shell.surfaces.summon("window", JSON.stringify({ problem }));
        if (reply !== "ok") console.warn("updates widget: " + reply);
        return reply;
    }

    BarItem {
        id: button
        anchors.centerIn: parent
        label: "Updates"
        iconName: widget.view.icon
        spinning: widget.view.spinning
        count: widget.view.badge
        countLevel: widget.view.countLevel
        tone: widget.toneColor(widget.view.tone)
        tooltip: widget.tip.title
        tooltipDetails: widget.tip.details
        onClicked: widget.toggle()

        // keyboard-path: the window's Update all button uses the same service gate
        // pointer-cursor-exempt: it adds the middle click to the Button it sits in, whose own PointerCursor shows the hand
        TapHandler {
            acceptedButtons: Qt.MiddleButton
            onTapped: widget.updateAll()
        }
    }
}
