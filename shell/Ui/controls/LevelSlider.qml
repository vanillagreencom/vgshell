import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Ui

// One level a user sets, such as a device's volume or a display's
// brightness: an IconButton, a Slider from 0 to 1 that the arrows move by
// `stepSize`, and a LevelLabel readout. The button's glyph, not its box,
// sits on the row's start edge, so it lines up with the controls above and
// below it; the box draws no fill, so hover and press change only the
// icon's colour, and it keeps its click target and focus ring. The slider
// starts `stack.inline` past the button's box less its end padding, the
// same place whatever the icon, and ends `stack.inline` before the
// readout. The slider follows `value` whenever it is not held, so a change
// made elsewhere moves it, and a drag in progress is never pulled back.
// `text` reads `value` as a percentage unless the caller names it, such as
// Muted, and a value above 1 reads as it is while the slider stands at its
// end. The button's `buttonLabel` names its action, Mute unless the caller
// names another, as an icon button needs. `began` fires when a drag
// starts, so a caller can keep what the drag changes; `moved(value)` hands
// each new share from a drag, a click or a key, and `buttonClicked` a
// press on the button. The button and the slider are each a tab stop.
Item {
    id: root

    // The inner slider keeps its field minimum beside the button and readout.
    readonly property real minimumWidth: bar.x + bar.minimumWidth + spacing + readout.width
    readonly property real maximumWidth: Theme.control.maxWidth
    // Under its label in a FormRow, a longer rail takes finer steps.
    readonly property bool fillsStackedRow: true
    Layout.minimumWidth: minimumWidth
    Layout.maximumWidth: maximumWidth
    width: Math.max(minimumWidth, Math.min(maximumWidth, implicitWidth))
    InputWidth { target: root }

    property string iconName: ""
    property string buttonLabel: "Mute"
    property real value: 0
    property real stepSize: 0
    property string text: Math.round(value * 100) + "%"
    readonly property Item slider: bar
    readonly property int spacing: Theme.stack.inline

    signal began()
    signal moved(real value)
    signal buttonClicked()

    // How far below its top edge and above its bottom edge the drawn parts
    // start and end, the button's glyph (Icon `painted`), the slider's
    // track or handle and the readout's line, so a key/value row of a
    // column reads the slider as drawn, not its box (FormRow `inkTop`).
    readonly property real inkAbove: {
        return Math.min(button.y + button.contentItem.y + button.contentItem.painted[1], bar.y + bar.inkAbove, readout.y + readout.inkAbove);
    }
    readonly property real inkBelow: {
        return height - Math.max(button.y + button.contentItem.y + button.contentItem.painted[3], bar.y + bar.height - bar.inkBelow, readout.y + readout.height - readout.inkBelow);
    }

    implicitWidth: minimumWidth
    implicitHeight: Math.max(button.implicitHeight, bar.implicitHeight, readout.height)

    IconButton {
        id: button
        // Whole pixels, so the icon draws where IconButton centres it.
        x: -Math.round(glyphStart)
        anchors.verticalCenter: parent.verticalCenter
        iconName: root.iconName
        label: root.buttonLabel
        onClicked: root.buttonClicked()
    }

    Slider {
        id: bar
        // One start for every icon, so the sliders of a page line up.
        x: button.width - button.leftPadding + root.spacing
        anchors.verticalCenter: parent.verticalCenter
        width: readout.x - root.spacing - x
        from: 0
        to: 1
        stepSize: root.stepSize
        onPressedChanged: if (pressed) root.began()
        onMoved: root.moved(value)
    }

    Binding {
        target: bar
        property: "value"
        value: root.value
        when: !bar.pressed
        restoreMode: Binding.RestoreNone
    }

    LevelLabel {
        id: readout
        maxWidth: root.maximumWidth - bar.x - bar.minimumWidth - root.spacing
        x: root.width - width
        anchors.verticalCenter: parent.verticalCenter
        height: lineBox
        text: root.text
    }
}
