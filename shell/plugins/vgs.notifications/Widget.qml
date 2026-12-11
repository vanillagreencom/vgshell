import QtQuick
import qs.Commons
import qs.Ui
import "NotificationLogic.js" as Logic

// The bell in the bar: Do Not Disturb, Sound and the unread count the
// service publishes as `bell`, drawn as NotificationLogic.bellView and
// bellCount say. Until the service's first publish it draws the plain bell
// with no count, and its name claims no state. A click opens or closes the
// inbox through the summon host's toggle, which decides from the host's
// own state, on the bell's screen at the top on the side of the bar the
// bell sits in, its section (`zone`, PluginLogic.surfacePlacement). The
// bar takes no keyboard focus: SUPER+N is the keyboard path.
BarWidget {
    id: widget

    readonly property var bell: shell === null ? undefined : shell.status.values.bell
    readonly property bool published: bell !== undefined && bell !== null
    readonly property int unread: published ? bell.unread : 0
    readonly property var view: Logic.bellView(published && bell.dnd, !published || bell.sound, unread)

    implicitWidth: button.implicitWidth
    implicitHeight: barSize

    // The bar section the bell sits in: the core parents a placed widget
    // to its bar's section container (vgs-plugin api.md, `leftSection`,
    // `centerSection`, `rightSection`); "" while a drag holds it on the bar.
    readonly property string zone: bar === null || parent === null ? ""
        : parent === bar.leftSection ? "left" : parent === bar.centerSection ? "center" : parent === bar.rightSection ? "right" : ""

    // Open or close the inbox; answers the host's reply.
    function toggle() {
        const reply = shell.surfaces.toggle("panel", JSON.stringify({ mode: "inbox", zone: zone }));
        if (reply !== "ok") console.warn("notifications widget: inbox " + reply);
        return reply;
    }

    BarItem {
        id: button
        anchors.centerIn: parent
        label: widget.view.label
        iconName: widget.view.icon
        count: Logic.bellCount(widget.unread)
        tone: widget.bar ? widget.bar.foreground : Theme.bar.foreground
        iconTone: widget.view.held ? Theme.bar.active : tone
        onClicked: widget.toggle()
    }
}
