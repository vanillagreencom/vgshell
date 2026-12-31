import QtQuick
import QtQuick.Templates as T
import qs.Commons
import qs.Ui

// A row of columns, one per entry of `values`: a level from 0 to 100, or
// null for a reading there is none of, which draws no column and leaves
// the base line bare. It knows no unit and no time. `currentIndex` is the
// column under the pointer, or the one the arrow keys chose while the
// chart holds the focus, whichever moved last, and -1 for neither; the
// owner writes the words for it, the accessible name included. The keys
// start on the last column. The current column stands on a full-height
// track as well as in the accent, since a theme's accent and its muted
// ink can be equally light and an empty column has no fill to colour.
T.Control {
    id: root

    property var values: []
    readonly property int currentIndex: pointer.hovered && !keyed ? columnAt(pointer.point.position.x) : activeFocus ? Math.min(keyIndex, values.length - 1) : -1
    property bool focusPreview: false
    property int keyIndex: values.length - 1
    property bool keyed: false
    readonly property real pitch: values.length === 0 ? 0 : (width + Theme.levelChart.gap) / values.length

    function columnAt(x) {
        return Math.max(-1, Math.min(values.length - 1, Math.floor(x / pitch)));
    }

    implicitWidth: Theme.size.panel.sm / 2
    implicitHeight: Theme.levelChart.height
    focusPolicy: Qt.TabFocus
    Accessible.role: Accessible.Chart
    Accessible.focusable: true
    Keys.onPressed: event => { event.accepted = nav.handle(event); }

    property KeyNav nav: KeyNav {
        focusTarget: root
        count: root.values.length
        currentIndex: root.keyIndex
        orientation: "horizontal"
        wrap: false
        onMoved: index => {
            root.keyIndex = index;
            root.keyed = true;
        }
    }

    HoverHandler {
        id: pointer
        onPointChanged: root.keyed = false
    }

    contentItem: Item {
        Repeater {
            model: root.values.length
            Item {
                id: column
                required property int index
                readonly property var level: root.values[index] ?? null
                readonly property bool current: index === root.currentIndex
                x: Math.round(index * root.pitch)
                width: Math.max(Theme.border.thin, Math.round((index + 1) * root.pitch) - Theme.levelChart.gap - x)
                height: parent.height - base.height

                Rectangle {
                    anchors.fill: parent
                    visible: column.current
                    color: Theme.progress.track
                }
                Rectangle {
                    anchors.bottom: parent.bottom
                    visible: column.level !== null
                    width: parent.width
                    height: Math.max(Theme.border.thin, Math.round(parent.height * Math.max(0, Math.min(100, column.level)) / 100))
                    color: column.current ? Theme.progress.fill : Theme.progress.neutral
                }
            }
        }
        Rectangle {
            id: base
            anchors.bottom: parent.bottom
            width: parent.width
            height: Theme.border.thin
            color: Theme.color.border
        }
    }
    background: Item {
        FocusRing { target: root; outside: true }
    }
}
