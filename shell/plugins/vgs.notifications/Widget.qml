import QtQuick
import qs.Commons
import qs.Ui
import "NotificationLogic.js" as Logic

// The bell in the bar: Do Not Disturb, Sound and the unread count the
// service publishes as `bell`, drawn as NotificationLogic.bellView and
// bellCount say. Until the service's first publish it draws the plain bell
// with no count, and its name claims no state. A click opens or closes the
// inbox through the service's `inbox` handler, the one SUPER+N runs, so the
// inbox opens where the placement setting puts it. The bar takes no
// keyboard focus: SUPER+N is the keyboard path.
BarWidget {
    id: widget

    readonly property var bell: shell === null ? undefined : shell.status.values.bell
    readonly property bool published: bell !== undefined && bell !== null
    readonly property int unread: published ? bell.unread : 0
    readonly property var view: Logic.bellView(published && bell.dnd, !published || bell.sound, unread)

    implicitWidth: button.implicitWidth
    implicitHeight: barSize

    // Open or close the inbox; answers the service's reply.
    function toggle() {
        const reply = shell.ipc.call("inbox", "");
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
