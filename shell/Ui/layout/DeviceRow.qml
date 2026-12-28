import QtQuick
import qs.Commons
import qs.Ui

// One device of a list, of any kind: a NavigationRow with the device's
// icon, its name as `text`, its state as `secondary`, then at the row's
// end, as its accessories, a level Badge, the `actions` slot for the
// device's own buttons, such as Pair, an overflow IconButton that opens a
// Menu of `menuEntries`, the MenuItems the caller supplies, and the
// battery. Its click acts in place, so it draws no chevron; a row that
// opens a page names one in `chevronName`. The row takes keyboard
// focus and draws its FocusRing while focus is visual; Enter, Return and
// Space emit `clicked`, the row's primary action, as a click does. A right
// click, Shift+F10 and the Menu key open the overflow menu, the keys as
// KeyNavLogic reads them, and none of them emits `clicked`. Arrows go to
// the list. Without entries the overflow button is hidden, a right click
// does nothing and the menu keys pass on. `drawnEntries` counts the menu's
// entries the row already offers without it, as buttons in `actions` or as
// its own click: the overflow button shows only for an entry past them, so
// no button opens a menu that repeats the row, and the menu keys and a
// right click still open it. While the button is hidden the menu opens
// under the actions, or under the row when it draws none.
//
// A row whose icon shows the device's state (ListItem `iconState`) says
// that state in `stateText`, which the accessible name carries after the
// name and the row's tooltip shows, since the colour alone tells some users
// nothing.
//
// `battery`, a share of one, draws the percentage and a battery icon at
// the row's end, after every action, so the icons of a list's rows share
// one column. It draws `warning` at or below `deviceRow.battery.warning`
// and `danger` at or below `deviceRow.battery.danger`; a battery that is
// not a number draws none. `badge` draws in `badgeTone` with `badgeIcon`,
// for a level such as a signal's. The row owns `trailing` and
// `accessories`; a list names its ListCursor in `cursor`, as for every
// ListItem.
// focus-indicator: ListItem draws its FocusRing for the row
NavigationRow {
    id: root

    property real battery: NaN
    property string badge: ""
    property string badgeTone: "neutral"
    property string badgeIcon: ""
    property alias actions: actionRow.data
    property alias menuEntries: overflowMenu.entries
    property int drawnEntries: 0
    property string menuLabel: "More actions"
    property string stateText: ""
    readonly property bool hasBattery: Number.isFinite(battery)
    readonly property real batteryShare: hasBattery ? Math.max(0, Math.min(1, battery)) : 0
    readonly property string batteryTone: batteryShare <= Theme.deviceRow.battery.danger ? "danger" : batteryShare <= Theme.deviceRow.battery.warning ? "warning" : "neutral"
    readonly property string batteryIcon: batteryTone === "danger" ? "battery-warning" : batteryTone === "warning" ? "battery-low" : batteryShare < Theme.deviceRow.battery.full ? "battery-medium" : "battery-full"
    readonly property color batteryInk: batteryTone !== "neutral" ? Theme.badge.tone[batteryTone].foreground : lit ? Theme.listItem.selectedForeground : Theme.color.textMuted

    // Open the overflow menu from `opener`, "key" or "pointer"; answers
    // whether there was one to open.
    function openMenu(opener) {
        if (overflowMenu.items().length === 0) return false;
        overflowMenu.open(opener);
        return true;
    }

    chevronName: ""
    focusPolicy: Qt.StrongFocus
    Accessible.name: stateText === "" ? text : text + ", " + stateText
    Keys.onPressed: event => {
        const action = KeyNavLogic.intent(event.key, event.modifiers, "vertical", false);
        if (action === "activate") event.accepted = KeyNavLogic.activate(root);
        else if (action === "menu") event.accepted = root.openMenu("key");
    }

    // On top of the content, so a right click anywhere on the row, its
    // buttons included, reaches it; a left click passes through. It is no
    // TapHandler: a passive grab also takes a press an item above the row
    // accepted, such as a dialog over the page. The area reads each press's
    // button itself, as TrayButton's does.
    // pointer-cursor-exempt: the row's own PointerCursor and each button's show the hand; one here, on top, would take the hover from the row's buttons
    // keyboard-path: Shift+F10 and the Menu key open the same menu
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.RightButton
        onPressed: mouse => mouse.accepted = mouse.button === Qt.RightButton && overflowMenu.items().length > 0
        onClicked: root.openMenu("pointer")
    }

    // Built only for a row that names its state. It stands down while the
    // pointer is on the overflow button: entered together, both tooltips end
    // their delay together, and the row's would close the button's.
    Loader {
        active: root.stateText !== ""
        sourceComponent: Tooltip {
            objectName: "stateTip"
            anchorItem: root
            text: more.hovered ? "" : root.stateText
            side: "clear"
        }
    }

    accessories: [
        Badge {
            visible: root.badge !== ""
            text: root.badge
            tone: root.badgeTone
            iconName: root.badgeIcon
            anchors.verticalCenter: parent.verticalCenter
        },
        Row {
            id: actionRow
            spacing: Theme.stack.inline
            anchors.verticalCenter: parent.verticalCenter
        },
        IconButton {
            id: more
            visible: overflowMenu.items().length > root.drawnEntries
            iconName: "ellipsis"
            label: root.menuLabel
            size: "sm"
            anchors.verticalCenter: parent.verticalCenter
            onClicked: overflowMenu.toggle(KeyNavLogic.opener(more))

            // A menu follows its parent and closes when it hides
            // (AnchorTracker), so with the button hidden it hangs from the
            // actions it repeats, or from the row whose click it repeats.
            Menu { id: overflowMenu; parent: more.visible ? more : actionRow.width > 0 ? actionRow : root }
        },
        Row {
            id: batteryRow
            visible: root.hasBattery
            spacing: Theme.control.sm.gap
            anchors.verticalCenter: parent.verticalCenter
            Label {
                role: "itemHint"
                text: Math.round(root.batteryShare * 100) + "%"
                color: root.batteryInk
                anchors.verticalCenter: parent.verticalCenter
            }
            Icon {
                name: root.batteryIcon
                color: root.batteryInk
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    ]
}
