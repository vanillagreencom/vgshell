import QtQuick
import Quickshell
import qs.Commons
import qs.Ui

// One row of the launcher's list: an icon tile or an application's own
// icon, the label, the detail line while a search narrows the list, and a
// chevron on a menu. The row that holds the cursor hands itself to the
// list's ListCursor, so one plate glides between rows, and a row new since
// the last rebuild enters through ListEntrance.
Item {
    id: row

    required property var look
    // The entrance outlives the launcher and needs its last motion value.
    required property var listMotion
    // The launcher: its state and the functions a row calls.
    required property var launcher
    required property ListCursor plate

    required property int index
    required property string itemId
    required property string kind
    required property string icon
    required property string appIcon
    required property string label
    required property string target
    required property string detail
    required property string path
    required property int childCount
    required property string section

    // The first search hit outside the current menu draws a hairline in the
    // gap above it, so every row keeps one pitch.
    // The launcher and the list go before their delegates as the overlay
    // is destroyed, so every binding on them reads them through a guard.
    readonly property bool live: launcher !== null && ListView.view !== null
    readonly property bool startsDrilldown: live && section === "drilldown" && index > 0 && ListView.view.model.get(index - 1).section !== "drilldown"
    readonly property bool hasCursor: live && launcher.cursorActive && index === launcher.selectedIndex
    readonly property bool imageIcon: kind === "app" || kind === "file" || kind === "folder" || (kind === "openwith" && appIcon.length > 0)
    readonly property bool hasIcon: icon.length > 0 || imageIcon
    // An image icon the theme cannot resolve, or resolves to an empty
    // image, falls back to a glyph tile, so the title never keeps an
    // empty tile's indentation.
    readonly property bool imageShown: imageIcon && image.source.toString().length > 0 && image.status !== Image.Error && !(image.status === Image.Ready && image.implicitWidth === 0)
    readonly property string fallbackGlyph: kind === "folder" ? "folder" : kind === "file" ? "file" : "app-window"
    readonly property bool isMenu: kind === "menu" || kind === "link"
    readonly property bool isFile: kind === "file" || kind === "folder"
    readonly property var detailReference: PageReference.parse(detail)
    readonly property bool showsDetail: live && (launcher.filterText.length > 0 || kind === "option" || kind === "notice" || kind === "unavailable") && detail.length > 0

    height: live ? launcher.rowHeightFor(detail) : 0

    // A row new since the last rebuild rises in, or slides in from the
    // side the menu change came from.
    opacity: entrance.progress
    transform: ListEntrance {
        id: entrance
        motion: row.listMotion
        shift: row.look.row.enterX
    }
    Component.onCompleted: {
        if (hasCursor) plate.follow(row, true);
        if (live && launcher.freshIds[itemId]) entrance.start(plate.enterSlot(), launcher.navDirection);
    }
    onHasCursorChanged: if (plate !== null) plate.follow(row, hasCursor)

    Rectangle {
        visible: row.startsDrilldown
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: row.look.row.dividerInset
        anchors.rightMargin: row.look.row.dividerInset
        y: -Math.ceil(row.look.row.spacing / 2) - row.look.row.dividerWidth
        height: row.look.row.dividerWidth
        color: row.look.row.divider
    }

    IconTile {
        id: tile
        look: row.look
        visible: row.hasIcon && !row.imageShown
        anchors.left: parent.left
        anchors.leftMargin: row.look.row.iconInset
        anchors.verticalCenter: parent.verticalCenter
        iconName: row.imageIcon ? row.fallbackGlyph : row.icon
        active: row.hasCursor
    }

    Image {
        id: image
        visible: row.imageShown
        width: tile.width
        height: tile.height
        fillMode: Image.PreserveAspectFit
        sourceSize.width: width * Screen.devicePixelRatio
        sourceSize.height: height * Screen.devicePixelRatio
        source: row.kind === "app" ? (row.appIcon ? Quickshell.iconPath(row.appIcon, true) : "") : row.appIcon
        asynchronous: true
        anchors.left: parent.left
        anchors.leftMargin: row.look.row.iconInset
        anchors.verticalCenter: parent.verticalCenter
    }

    Column {
        anchors.left: row.hasIcon ? tile.right : parent.left
        anchors.leftMargin: row.hasIcon ? row.look.row.textGap : row.look.row.textInset
        anchors.right: row.isFile ? openWith.left : rightDetail.text.length > 0 ? rightDetail.left : chevron.left
        anchors.rightMargin: row.look.row.textRight
        anchors.verticalCenter: parent.verticalCenter
        spacing: row.look.row.lineGap

        Text {
            textFormat: Text.PlainText
            width: parent.width
            text: row.label
            color: row.look.text.foreground
            opacity: row.hasCursor ? 1 : row.look.text.label.rest
            font.family: row.look.font.family.sans
            font.pixelSize: row.look.text.label.size
            font.weight: row.look.text.label.weight
            style: Text.Raised
            styleColor: row.look.text.shadow
            elide: Text.ElideRight
        }

        Row {
            width: parent.width
            visible: row.showsDetail

            Text {
                textFormat: Text.PlainText
                width: parent.width
                text: row.detail
                visible: row.detailReference.page === ""
                color: row.look.text.detail.color
                font.family: row.look.font.family.sans
                font.pixelSize: row.look.text.detail.size
                elide: Text.ElideRight
            }
            LinkText {
                visible: row.detailReference.page !== ""
                width: parent.width
                role: "itemHint"
                text: row.detail
                color: row.look.text.detail.color
                linkColor: row.look.text.link
                onPageActivated: (page, tab) => row.launcher.shell.surfaces.openPage(page, tab)
            }
        }
    }

    // Qt Text elides only with an explicit width (Qt 6 Text reference).
    Text {
        id: rightDetail
        textFormat: Text.PlainText
        text: row.live && row.kind === "plugin" && row.launcher.filterText.length === 0 ? row.detail : ""
        width: Math.min(implicitWidth, row.width / 2)
        anchors.right: parent.right
        anchors.rightMargin: row.look.chevron.inset
        anchors.verticalCenter: parent.verticalCenter
        color: row.look.text.detail.color
        font.family: row.look.font.family.sans
        font.pixelSize: row.look.text.detail.size
        elide: Text.ElideRight
    }

    ChevronGlyph {
        id: chevron
        look: row.look
        anchors.right: parent.right
        anchors.rightMargin: row.look.chevron.inset
        anchors.verticalCenter: parent.verticalCenter
        opacity: row.isMenu ? (row.hasCursor ? row.look.chevron.active : row.look.chevron.idle) : 0
        Behavior on opacity {
            Anim { duration: row.look.motion.duration.short4; curve: row.look.motion.curve.standard }
        }
    }

    // keyboard-path: the launcher's KeyNav moves the cursor here, Enter activates it, and Shift+F10/Menu opens the file flyout
    MouseArea {
        id: mouseArea
        property int pressSerial: -1
        anchors.fill: parent
        hoverEnabled: true
        PointerCursor {}
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onEntered: row.launcher.selectFromPointer(row.index, row, { x: mouseX, y: mouseY })
        onPositionChanged: mouse => row.launcher.selectFromPointer(row.index, row, mouse)
        onPressed: pressSerial = row.live ? row.launcher.layoutSerial : -1
        onCanceled: pressSerial = -1
        onClicked: mouse => {
            const serial = pressSerial;
            pressSerial = -1;
            if (!row.live || serial !== row.launcher.layoutSerial) return;
            row.launcher.selectFromClick(row.index);
            if (mouse.button === Qt.RightButton) {
                if (row.kind === "file" || row.kind === "folder") {
                    const at = mapToItem(row.launcher, mouse.x, mouse.y);
                    row.launcher.openFileFlyout(row.path, row.label, at.x, at.y);
                }
                return;
            }
            row.launcher.activateIndex(row.index, true);
        }
    }

    // Reserve the same room on every file row. Only the selected one
    // offers the action, and its right-click flyout takes precedence.
    Loader {
        id: openWith
        active: row.isFile
        // Keep typing in the field as delegates arrive. A focus move to
        // the button also focuses its Loader (Qt Quick Item.forceActiveFocus).
        visible: row.hasCursor && row.isFile && row.launcher.flyoutPath !== row.path
        anchors.right: parent.right
        anchors.rightMargin: row.look.row.iconInset
        anchors.verticalCenter: parent.verticalCenter
        sourceComponent: Button {
            property int pressSerial: -1
            text: "Open with"
            variant: "secondary"
            controlHeight: row.look.button.size
            radius: row.look.tile.radius
            textColor: row.look.text.foreground
            restFill: row.look.highlight.sheenEnd
            hoverFill: row.look.highlight.plate
            pressedFill: row.look.tile.topActive
            borderColor: row.look.highlight.border
            ringColor: row.look.text.foreground
            onPressed: pressSerial = row.live ? row.launcher.layoutSerial : -1
            onCanceled: pressSerial = -1
            onClicked: {
                // Return activates through KeyNavLogic without a preceding press.
                const serial = pressSerial;
                pressSerial = -1;
                if (!openWith.visible || (serial !== -1 && serial !== row.launcher.layoutSerial)) return;
                row.launcher.selectFromClick(row.index);
                row.launcher.showOpenWith(row.path, row.label);
            }
        }
    }
}
