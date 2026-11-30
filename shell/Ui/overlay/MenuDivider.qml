import QtQuick
import qs.Commons
import qs.Ui

// A line between groups of a Menu's entries, declared among them: a
// hairline in `menu.divider` that runs from the menu's border to its
// border, past the entries' side inset (MenuList), with `menu.inset` above
// and below it. It has no `triggered`, so the menu's keys and type-ahead
// pass over it.
Item {
    id: root

    // The entries' side inset inside the border, which the line reaches
    // past on both sides (MenuList.rowInset).
    readonly property real reach: Theme.menu.inset - Theme.border.thin

    width: parent ? parent.width : 0
    implicitHeight: 2 * Theme.menu.inset + Theme.divider.thickness
    Accessible.ignored: true

    Divider {
        x: -root.reach
        y: Theme.menu.inset
        width: root.width + 2 * root.reach
        color: Theme.menu.divider
    }
}
