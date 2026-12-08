import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import qs.Commons
import qs.Ui
import "ColorLogic.js" as ColorLogic

// A colour field: a closed box drawn as a Select's, with a swatch of
// `value`, a `#rrggbb` code, its code and the down chevron. A click,
// Space, Enter or Down opens its ColorPicker under it; Done there emits
// `picked` with the new code, and the field keeps showing `value` until
// its owner writes it. Done and Cancel give the keyboard back to the
// field. A disabled field opens nothing.
T.AbstractButton {
    id: root

    readonly property real minimumWidth: Theme.field.minWidth
    readonly property real maximumWidth: Theme.control.maxWidth
    Layout.minimumWidth: minimumWidth
    Layout.maximumWidth: maximumWidth
    width: Math.max(minimumWidth, Math.min(maximumWidth, implicitWidth))
    InputWidth { target: root }

    property string value: ""
    readonly property string code: ColorLogic.parse(value)
    readonly property bool pickerOpen: picker.opened
    readonly property real sidePadding: Theme.controlPadding(Theme.textField.paddingX, Theme.textField.radius, Math.max(Theme.textField.height, height), shown.lineBox)
    readonly property color outline: focusRing.visible || picker.opened ? Theme.textField.focus : hovered ? Theme.textField.hover : Theme.textField.borderColor

    signal picked(string value)

    function openPicker() {
        if (!enabled || picker.opened) return;
        picker.value = code;
        picker.show();
    }

    implicitWidth: Theme.size.panel.sm / 2
    implicitHeight: Theme.textField.height
    leftPadding: sidePadding
    rightPadding: sidePadding + Theme.icon.size.sm + Theme.textField.gap
    hoverEnabled: true
    PointerCursor {}
    focusPolicy: Qt.StrongFocus
    opacity: enabled ? 1 : Theme.opacity.disabled
    // The code it shows, which is also its accessible name.
    text: code !== "" ? code : "No colour"
    onClicked: openPicker()
    Keys.onDownPressed: openPicker()
    Keys.onReturnPressed: openPicker()
    Keys.onEnterPressed: openPicker()

    contentItem: Row {
        spacing: Theme.textField.gap

        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.colorPicker.chip
            height: Theme.colorPicker.chip
            radius: Theme.colorPicker.chipRadius
            color: root.code !== "" ? root.code : "transparent"
            border.width: Theme.border.thin
            border.color: Theme.colorPicker.outline
        }
        Label {
            id: shown
            anchors.verticalCenter: parent.verticalCenter
            text: root.text
            textFormat: Text.PlainText
            role: "item"
            color: root.code !== "" ? shown.typography.color : Theme.textField.placeholder
        }
    }

    indicator: Icon {
        name: "chevron-down"
        size: Theme.icon.size.sm
        color: root.enabled ? Theme.textField.icon : Theme.color.textDisabled
        x: root.width - width - root.sidePadding
        y: (Theme.textField.height - height) / 2
    }

    background: Rectangle {
        radius: Theme.textField.radius
        color: Theme.textField.background
        border.width: Theme.textField.border
        border.color: root.outline
        FocusRing { id: focusRing; target: root }
    }

    ColorPicker {
        id: picker
        onPicked: value => {
            root.forceActiveFocus(Qt.OtherFocusReason);
            root.picked(value);
        }
        onCancelled: root.forceActiveFocus(Qt.OtherFocusReason)
    }
}
