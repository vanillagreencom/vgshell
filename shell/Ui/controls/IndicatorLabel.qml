import QtQuick
import qs.Commons
import qs.Ui

// The label of a checkbox, a radio or a switch, internal to the module:
// the control's text in `item`, its line box on a whole pixel centred in
// the control, after the indicator and the control's spacing.
// `indicatorY(height)` is where an indicator that tall centres on the
// label's capital centre on a whole pixel, or on the control without text.
// The control sizes itself by `contentHeight`, never by `implicitHeight`:
// the top padding follows the control's height, so a control sized by the
// padded label loops wherever the line box is taller than
// `size.control.sm`. A Text's implicit height is its `contentHeight` plus
// its padding (Qt 6.11 qquicktext.cpp updateSize and contentHeight:
// https://code.qt.io/cgit/qt/qtdeclarative.git/tree/src/quick/items/qquicktext.cpp?h=6.11).
Label {
    id: label

    required property Item control
    readonly property real lineTop: Math.round((control.height - lineBox) / 2)

    function indicatorY(height) {
        return control.text !== "" ? lineTop + topForLeadingIcon(height) : Math.round((control.height - height) / 2);
    }

    role: "item"
    text: control.text
    leftPadding: control.indicator.width + control.spacing
    topPadding: lineTop
    verticalAlignment: Text.AlignTop
}
