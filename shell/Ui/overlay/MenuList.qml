import QtQuick
import QtQuick.Effects
import qs.Commons
import qs.Ui

// The frame of a menu's or a select's list, internal to the module: the
// menu surface, the list's place inside it, the cut to its rounded corner
// and the one hover plate, so Menu and Select differ only in their entries
// and keys. It fills the popup it stands in. `view` is the caller's
// scrolling list, a Flickable declared as the frame's child: the frame
// moves it into the interior inside the border and places it there. The
// view spans the interior from border to border and stands `rowInset`
// below its top and above its bottom, so the list's edge is `inset` from
// the window's on those sides; each entry the caller lays out stands
// `rowInset` from the view's sides, `inset` from the window's, and spans
// the width between. So the first entry's fill stands `inset` from the
// window's left, top and right, and the last entry's from its left, bottom
// and right, and a MenuDivider reaches from border to border. The plate
// is a ListCursor in `rows`, the item that holds the entries: the view's
// content unless the caller names an item inset as its entries are, so a
// pointer in the side inset leaves the entries. Its corner is
// `Theme.menuItemCorner`, which runs inside the menu's corner `inset` from
// it (`menu.item.radius`).
// Under a rounded corner the interior is cut to its curve (ListMask), so an
// entry scrolled part way past an edge, its plate and the scroll bar stay
// inside it. `chrome` is the height and width the frame adds round the
// entries, for the popup's size.
Item {
    id: root

    required property Flickable view
    readonly property real inset: Theme.menu.inset
    readonly property real rowInset: inset - Theme.border.thin
    readonly property real chrome: 2 * inset
    readonly property alias plate: plate
    // Qt evaluates this before the caller's `view` binding, so `view` is null
    // on the first read. Qt drops a read that failed once a later one
    // succeeds, but reports it when an asynchronous load stops between the
    // two (Qt 6.12.1 qqmlincubator.cpp QQmlIncubator::clear;
    // tst_vpn_views.qml stops one there).
    property Item rows: view === null ? null : view.contentItem
    // Whether the interior draws through its corner mask.
    readonly property bool cuts: listMask.cuts

    anchors.fill: parent

    GlassSurface {
        anchors.fill: parent
        surface: "menus"
        standard: Theme.menu
    }

    Item {
        id: interior
        x: Theme.border.thin
        y: Theme.border.thin
        width: root.width - 2 * Theme.border.thin
        height: root.height - 2 * Theme.border.thin
        layer.enabled: listMask.cuts
        layer.smooth: true
        layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: listMask
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1
        }
    }

    ListMask {
        id: listMask
        anchors.fill: interior
        frameWidth: root.width
        frameHeight: root.height
    }

    ListCursor {
        id: plate
        parent: root.rows
        radius: Theme.menuItemCorner
    }

    // The view, declared as this item's child, moves under the interior,
    // where the mask's layer draws it.
    Component.onCompleted: {
        view.parent = interior;
        view.anchors.fill = interior;
        view.anchors.topMargin = Qt.binding(() => root.rowInset);
        view.anchors.bottomMargin = Qt.binding(() => root.rowInset);
    }
}
