import QtQuick
import QtQuick.Templates as T
import Quickshell
import qs.Commons
import qs.Ui

// A column of groups: each child is one group of lines, such as a key/value
// row with its hint, its action and its command, whose own lines sit
// `row.lineGap` apart. Groups sit `groupList.gap` apart with a hairline in
// `groupList.divider` in each gap, so the lines of one group read as one
// block and the next group starts clearly after it. The hairline is centred
// between what the eye sees: the lowest drawn pixel of the group above
// (Theme.inkBelow) and the highest of the group below (Theme.inkAbove),
// so a hint's leading, a label centred in a taller row or a button that
// fills its row moves it no closer to one group than to the other. A group
// that is a heading over a group list of its own, such as a Google Drive
// folder pair over its files, takes out of the gap above it how far its
// heading's ink starts below its rows' ink, so the heading stands as far
// from the group above as one row from the next. A child that is hidden or
// has no width or height takes no gap and no hairline, as a Column skips
// it. A group list inside another is one group of the outer one and
// divides its own groups the same way, so every group of a section is
// divided alike whatever holds it. `inkAbove` and `inkBelow` are where
// the first shown group's drawn content starts and the last one's ends, so
// an outer list and a section after the list measure from that ink.
// `rowStyle` selects the default ink-spaced groups, self-padded entries,
// or settings rows. Entries divide at the row edge. One-line settings
// rows keep their box pitch. If either row has a second line, equalize
// the ink room on both sides without reducing either row's box padding.
Item {
    id: root

    default property alias groups: column.data

    property string rowStyle: "groups"
    readonly property bool dividedRows: rowStyle !== "groups"
    readonly property bool inkDividers: rowStyle === "settings"
    readonly property real rowPadding: rowStyle === "settings" ? Theme.groupList.paddingY : 0
    // A nested list shares its outer edges with its parent's row. Only the
    // parent spaces those edges, so a setting and its extras have one pitch.
    readonly property real edgePadding: parent !== null && parent.parent instanceof GroupList ? 0 : rowPadding
    readonly property bool firstRowHasSecondLine: hasSecondLine(column.shown[0], true)
    readonly property bool lastRowHasSecondLine: hasSecondLine(column.shown[column.shown.length - 1], false)

    // Read the row at the boundary. Earlier rows in a nested list and
    // details opened below a disclosure's header keep their own gaps.
    function hasSecondLine(item, first) {
        if (item === undefined || item === null) return false;
        if (item instanceof GroupList) return first ? item.firstRowHasSecondLine : item.lastRowHasSecondLine;
        if (item instanceof Loader) return hasSecondLine(item.item, first);
        if (first && item instanceof Disclosure) return hasSecondLine(item.focusItem, first);
        return item.subText === true || item.height > Theme.row.height;
    }

    readonly property var dividerPads: !dividedRows ? [] : column.shown.slice(1).map((child, i) => {
        const before = column.shown[i];
        if (!inkDividers || !hasSecondLine(before, false) && !hasSecondLine(child, true)) return [rowPadding, rowPadding];
        const below = Math.floor(Theme.inkBelow(before));
        const above = Math.floor(Theme.inkAbove(child));
        const room = Math.max(Theme.groupList.dividerRoom, below + rowPadding, above + rowPadding);
        return [room - below, room - above];
    })

    // A settings list has no plate. The surrounding heading measures
    // from the last control's ink, including the list's unused padding.
    readonly property real inkAbove: rowStyle === "entries" || column.shown.length === 0 ? 0 : edgePadding + Theme.inkAbove(column.shown[0])
    readonly property real inkBelow: rowStyle === "entries" ? 0 : height - column.height
        + (column.shown.length === 0 ? 0 : edgePadding + Theme.inkBelow(column.shown[column.shown.length - 1]))
    // How far a heading over a group list of its own starts its ink below
    // where its rows start theirs, in whole pixels; 0 for any other group.
    function headingLift(group) {
        if (!(group instanceof Column)) return 0;
        const rows = group.children.find(child => child instanceof GroupList && child.visible && child.width > 0 && child.height > 0);
        return rows === undefined ? 0 : Math.max(0, Math.round(Theme.inkAbove(group) - rows.inkAbove));
    }
    // The y of each hairline, one per gap between two shown groups.
    readonly property var hairlines: {
        if (dividedRows) return dividerPads.map((pads, i) => column.y + column.tops[i + 1] - pads[1] - Theme.divider.thickness);
        return column.shown.slice(1).map((child, i) => {
            const above = column.tops[i] + column.shown[i].height - Theme.inkBelow(column.shown[i]);
            return Math.round((above + column.tops[i + 1] + Theme.inkAbove(child) - Theme.divider.thickness) / 2);
        });
    }

    // A Control sets its contentItem's width to its availableWidth, inside
    // its padding, each time its own size changes. Bound to the Control's
    // whole width, this list would hold a second width: its groups' heights
    // and so the Control's height follow the one, and the Control writes
    // the other while those bindings still run.
    // https://doc.qt.io/qt-6/qml-qtquick-controls-control.html#availableWidth-prop
    width: parent instanceof T.Control ? parent.availableWidth : parent ? parent.width : implicitWidth
    implicitWidth: column.implicitWidth
    implicitHeight: column.implicitHeight

    // The groups in order, as a Column lays out its children: only those
    // shown and sized, each gap set by the group under it.
    Item {
        id: column

        readonly property var shown: children.filter(child => child.visible && child.width > 0 && child.height > 0)
        readonly property var tops: {
            const out = [];
            let y = root.edgePadding;
            shown.forEach((child, i) => {
                if (i > 0) {
                    const pads = root.dividerPads[i - 1];
                    y += pads === undefined ? Theme.groupList.gap - root.headingLift(child) : pads[0] + Theme.divider.thickness + pads[1];
                }
                out.push(y);
                y += child.height;
            });
            return out;
        }

        function place() { shown.forEach((child, i) => { child.y = tops[i]; }); }

        width: root.width
        implicitWidth: Math.max(0, ...shown.map(child => child.width))
        implicitHeight: shown.length === 0 ? 0 : tops[tops.length - 1] + shown[shown.length - 1].height + root.edgePadding
        onTopsChanged: place()
        Component.onCompleted: place()
    }

    Repeater {
        // One hairline per place, kept as the list grows and as a group's
        // height moves it: a Repeater over the array, or over its length,
        // builds every hairline again at each change.
        model: ScriptModel { values: root.hairlines.map((y, place) => place) }
        Divider {
            required property int index
            y: root.hairlines[index] ?? 0
            width: root.width
            color: Theme.groupList.divider
        }
    }
}
