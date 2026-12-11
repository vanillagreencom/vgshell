import QtQuick
import qs.Commons
import qs.Ui

// The caller owns state and handles requests; the header only presents it.
Item {
    id: header

    required property var look
    required property Item settingsHost
    property string mode: "inbox"
    property string subtitle: ""
    // Whether a notification that shows may play the shell's sound, and
    // whether the user chose a sound for it on the Sounds page: with none
    // chosen nothing plays.
    property bool sound: true
    property bool soundChosen: false
    property bool dnd: false
    property bool shown: false
    readonly property bool history: mode === "history"
    required property real textColumn
    signal soundRequested(bool on)
    signal dndRequested(bool on)
    signal clearRequested()
    signal markReadRequested()
    signal modeRequested(string mode)
    // The title starts on the cards' column, and never under the header's
    // own rounded end: the controls inset is the square-corner floor.
    readonly property real titleInset: Math.max(textColumn, Math.ceil(Inset.clearing(look.header.controlsInset, look.radius.card, width, height, look.radius.clearance, titles.y)))

    implicitWidth: look.header.width
    implicitHeight: look.header.height
    opacity: shown ? 1 : 0
    visible: opacity > 0
    transform: Translate { y: header.shown ? 0 : -header.look.header.drop }
    Behavior on opacity { Anim { duration: header.look.motion.duration.medium1; curve: header.look.motion.curve.standard } }

    // The header is no notification: it shows no edge light, so an inbox
    // just opened lights nothing until the pointer or the keys pick a card.
    GlassSurface {
        anchors.fill: parent
        surface: "notifications"
        radius: header.look.radius.card
        edgeShown: false
    }

    Column {
        id: titles
        anchors.left: parent.left
        anchors.leftMargin: header.titleInset
        anchors.verticalCenter: parent.verticalCenter
        spacing: header.look.header.lineGap

        Text {
            id: title
            objectName: "notificationHeaderTitleText"
            textFormat: Text.PlainText
            text: header.history ? "History" : "Notifications"
            color: header.look.text.foreground
            font.family: header.look.font.family.sans
            font.pixelSize: header.look.text.title.size
            font.weight: header.look.text.title.weight
            style: Text.Raised
            styleColor: header.look.text.shadow
        }
        Text {
            objectName: "notificationHeaderSubtitleText"
            textFormat: Text.PlainText
            visible: text.length > 0
            text: header.subtitle
            color: header.look.text.subtitle.color
            font.family: header.look.font.family.sans
            font.pixelSize: header.look.text.subtitle.size
        }
    }

    // On the title's line: the gear's glyph, not its box, stands the title
    // gap after the title, and the box is centred on the title's line on a
    // whole pixel, so the icon draws sharp.
    IconButton {
        id: gear
        objectName: "notificationSettingsGear"
        x: Math.round(titles.x + title.width + header.look.header.titleGap - glyphStart)
        y: Math.round(titles.y + title.y + (title.height - height) / 2)
        size: "sm"
        iconName: "settings"
        label: "Settings"
        restColor: header.look.header.icon.rest
        activeColor: header.look.header.icon.active
        ringColor: header.look.header.icon.active
        // The subtitle sits under the gear's line.
        tooltipSide: "right"
        onClicked: header.settingsHost.openSettingsPage()
    }

    Row {
        anchors.right: parent.right
        anchors.rightMargin: header.look.header.controlsInset
        anchors.verticalCenter: parent.verticalCenter
        spacing: header.look.header.controlsGap

        Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: header.look.header.iconGap

            // The shell's own sound. Sound off also mutes the sound an app
            // plays itself for a notification, which the Sounds page says.
            IconButton {
                id: soundIcon
                size: "sm"
                iconName: header.sound ? "volume-2" : "volume-off"
                label: header.sound ? "Mute sound" : "Unmute sound"
                Accessible.name: "Notification sound" + (header.sound ? ", on" : ", off")
                restColor: header.look.header.icon.rest
                activeColor: header.look.header.icon.active
                onColor: header.look.header.icon.warning
                ringColor: header.look.header.icon.active
                checked: !header.sound
                onClicked: header.soundRequested(!header.sound)
            }
            IconButton {
                id: dndIcon
                size: "sm"
                iconName: header.dnd ? "bell-off" : "bell"
                label: header.dnd ? "Allow notifications" : "Do not disturb"
                Accessible.name: "Do Not Disturb" + (header.dnd ? ", on" : ", off")
                restColor: header.look.header.icon.rest
                activeColor: header.look.header.icon.active
                onColor: header.look.header.icon.warning
                ringColor: header.look.header.icon.active
                checked: header.dnd
                onClicked: header.dndRequested(!header.dnd)
            }
            IconButton {
                id: historyIcon
                size: "sm"
                iconName: "rotate-ccw-clock"
                label: header.history ? "Show unread" : "Show history"
                Accessible.name: "History" + (header.history ? ", open" : ", closed")
                restColor: header.look.header.icon.rest
                activeColor: header.look.header.icon.active
                onColor: header.look.header.icon.history
                ringColor: header.look.header.icon.active
                checked: header.history
                onClicked: header.modeRequested(header.history ? "inbox" : "history")
            }
        }

        PillButton {
            anchors.verticalCenter: parent.verticalCenter
            look: header.look
            text: header.history ? "Clear history" : "Mark all read"
            onClicked: header.history ? header.clearRequested() : header.markReadRequested()
        }
    }
}
