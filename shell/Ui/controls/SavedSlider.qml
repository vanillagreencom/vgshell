import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import qs.Commons
import qs.Ui

// A slider whose value is saved on release, beside a reading of where it
// stands: a Slider from `from` to `to` that snaps to `stepSize`, and a
// Label `formatValue` writes. The slider follows `shown`, the saved value,
// while it is not held. A drag moves the slider and its reading alone; the
// release, a click on the track or a key emits `saved(value)` once, and
// only for a value other than the one shown. The rebound slider holds
// `shown` within its range, as Slider clamps value, so a press that moved
// nothing saves nothing, even over a saved value past the range; a value
// within `tolerance` of the shown one, such as a float the snap could not
// hit exactly, saves nothing too. The slider ends `field.labelGap` before
// the reading, which is as wide as either end of the range reads and never
// narrower than `readingWidth`, `size.control.md` unless set, so a held
// slider keeps its length and the sliders of a page end together. With `showsReading` false the slider draws no reading and
// spans the whole width, for a value whose number means nothing to the
// user. `accessibleName` names the slider to assistive technology. `slider` is the tab stop, for a page's initial focus.
Item {
    id: root

    // The inner slider keeps its field minimum beside the reading.
    readonly property real minimumWidth: bar.minimumWidth + (showsReading ? Theme.field.labelGap + reading.width : 0)
    readonly property real maximumWidth: Theme.control.maxWidth
    // Under its label in a FormRow, a longer rail takes finer steps.
    readonly property bool fillsStackedRow: true
    Layout.minimumWidth: minimumWidth
    Layout.maximumWidth: maximumWidth
    width: Math.max(minimumWidth, Math.min(maximumWidth, implicitWidth))
    InputWidth { target: root }

    property real from: 0
    property real to: 1
    property real stepSize: 1
    property real shown: 0
    property var formatValue: value => String(value)
    property bool showsReading: true
    property real tolerance: 0
    property real readingWidth: Theme.size.control.md
    property string accessibleName: ""
    readonly property Item slider: bar

    signal saved(real value)

    implicitWidth: minimumWidth
    implicitHeight: Math.max(bar.implicitHeight, showsReading ? reading.implicitHeight : 0)

    function commit() {
        const moved = bar.value;
        const wanted = bar.savedValue();
        bar.value = Qt.binding(() => root.shown);
        if (moved !== bar.value && Math.abs(wanted - bar.value) > root.tolerance) root.saved(wanted);
    }

    Slider {
        id: bar
        width: root.showsReading ? reading.x - Theme.field.labelGap : root.width
        anchors.verticalCenter: parent.verticalCenter
        from: root.from
        to: root.to
        stepSize: root.stepSize
        snapMode: T.Slider.SnapAlways
        value: root.shown
        Accessible.name: root.accessibleName
        // Slider clamps a value to the range it holds when the value
        // arrives, so a range that arrives later, as a page's does with
        // its capability, takes the shown value again.
        onFromChanged: if (!pressed) value = Qt.binding(() => root.shown)
        onToChanged: if (!pressed) value = Qt.binding(() => root.shown)
        // Slider moves the value on its own keys with nothing held.
        onPressedChanged: if (!pressed) root.commit()
        onMoved: if (!pressed) root.commit()
    }

    Label {
        id: reading
        visible: root.showsReading
        role: "value"
        text: root.formatValue(bar.value)
        width: Math.max(implicitWidth, root.readingWidth, fromReading.implicitWidth, toReading.implicitWidth)
        horizontalAlignment: Text.AlignRight
        x: root.width - width
        anchors.verticalCenter: parent.verticalCenter
    }

    // The two ends of the range as they read, so a reading that grows under
    // a press moves no rail under the pointer.
    Label { id: fromReading; visible: false; role: "value"; text: root.showsReading ? root.formatValue(root.from) : "" }
    Label { id: toReading; visible: false; role: "value"; text: root.showsReading ? root.formatValue(root.to) : "" }
}
