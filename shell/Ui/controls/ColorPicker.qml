import QtQuick
import QtQuick.Templates as T
import qs.Commons
import qs.Ui
import "ColorLogic.js" as ColorLogic

// A colour picker: a popover with no title under the item it is declared
// in, as Popover is. `show()` opens it on `value`, a `#rrggbb` code. From
// the top: the shade area, saturation from left to right and brightness
// from top to bottom of the chosen hue; the hue strip, a Slider over the
// spectrum; the colour it opened on beside the chosen one; the hex code;
// and Cancel and Done. Nothing is chosen until Done, which emits `picked`
// with the hex field's code: the field is the one record of the choice,
// so a typed code comes back as typed. Cancel and Escape emit `cancelled`,
// and both close it and give native keys back to the owner, which puts
// its focus back; a press outside closes it and emits neither.
//
// The hex field holds the keyboard as it opens, its text selected, so a
// typed code replaces it. Tab moves through the shade area, the strip,
// the field and the buttons, each one stop. In the shade area Left and
// Right move the saturation and Up and Down the brightness by 1 %, 10 %
// with Shift, and Home and End go to its left and right edges; the strip
// takes the Slider's keys. Enter in the area, the strip or the field is
// Done; no arrow chooses. A press in the area or on the strip moves its
// marker there and a drag follows it. A code the field cannot read draws
// the field in error and locks Done with the reason.
//
// The area and the strip draw the colours a user picks from, which
// ColorLogic computes from the hue: content, not drawing values.
Popover {
    id: root

    property string value: ""
    property real hue: 0
    property real saturation: 0
    property real brightness: 0
    // What the hex field reads, "" while it reads no code.
    readonly property string typed: ColorLogic.parse(hex.text)
    readonly property string chosen: typed !== "" ? typed : ColorLogic.code(hue, saturation, brightness)
    readonly property real shadeStep: 0.01
    readonly property real shadeLeap: 0.1

    signal picked(string value)
    signal cancelled()

    width: Theme.size.panel.sm
    initialFocus: hex

    function show() {
        const code = ColorLogic.parse(value);
        const start = ColorLogic.hsv(code, hue, saturation);
        if (start === null) console.error("ColorPicker: value " + JSON.stringify(value) + " is no hex code");
        setColor(start === null ? { h: 0, s: 0, v: 0 } : start, start === null);
        // The field shows the code it opened on, not one rebuilt from it.
        if (start !== null) hex.text = code;
        open();
        Qt.callLater(() => { if (root.opened) hex.selectAll(); });
    }
    // HSV, { h, s, v } each 0 to 1, becomes the choice; WRITE puts its code
    // in the hex field, which a typed code leaves as typed.
    function setColor(hsv, write) {
        hue = Math.max(0, Math.min(1, hsv.h));
        saturation = Math.max(0, Math.min(1, hsv.s));
        brightness = Math.max(0, Math.min(1, hsv.v));
        strip.value = hue;
        if (write) hex.text = ColorLogic.code(hue, saturation, brightness);
    }
    function setShade(s, v) { setColor({ h: hue, s: s, v: v }, true); }
    function confirm() {
        if (typed === "") return;
        const code = typed;
        close(true);
        picked(code);
    }
    function cancel() {
        close(true);
        cancelled();
    }

    // Every control sits in this column, so an Escape none of them takes
    // is Cancel before the popover's own dismissal sees it.
    Column {
        width: parent.width
        spacing: Theme.popover.gap
        Keys.onEscapePressed: root.cancel()

        T.Control {
            id: area
            width: parent.width
            height: Theme.colorPicker.area
            focusPolicy: Qt.StrongFocus
            Accessible.name: "Shade"
            Keys.onPressed: event => {
                const step = (event.modifiers & Qt.ShiftModifier) ? root.shadeLeap : root.shadeStep;
                if (event.key === Qt.Key_Left) root.setShade(root.saturation - step, root.brightness);
                else if (event.key === Qt.Key_Right) root.setShade(root.saturation + step, root.brightness);
                else if (event.key === Qt.Key_Up) root.setShade(root.saturation, root.brightness + step);
                else if (event.key === Qt.Key_Down) root.setShade(root.saturation, root.brightness - step);
                else if (event.key === Qt.Key_Home) root.setShade(0, root.brightness);
                else if (event.key === Qt.Key_End) root.setShade(1, root.brightness);
                else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) root.confirm();
                else {
                    event.accepted = false;
                    return;
                }
                KeyNavLogic.focusNavigation(area);
                event.accepted = true;
            }

            background: Rectangle {
                radius: Theme.colorPicker.areaRadius
                border.width: Theme.border.thin
                border.color: Theme.colorPicker.outline
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: ColorLogic.code(0, 0, 1) }
                    GradientStop { position: 1; color: ColorLogic.code(root.hue, 1, 1) }
                }

                Rectangle {
                    anchors.fill: parent
                    radius: parent.radius
                    gradient: Gradient {
                        GradientStop { position: 0; color: "transparent" }
                        GradientStop { position: 1; color: ColorLogic.code(0, 0, 0) }
                    }
                }

                FocusRing { target: area }
            }

            // keyboard-path: the area's arrows, Home and End move the marker as a press does
            MouseArea {
                anchors.fill: parent
                preventStealing: true
                onPressed: mouse => pick(mouse)
                onPositionChanged: mouse => { if (pressed) pick(mouse); }
                function pick(mouse) {
                    area.forceActiveFocus(Qt.MouseFocusReason);
                    // The last pixel of each side is its end, so a press
                    // there reaches the full hue, white or black.
                    root.setShade(mouse.x / Math.max(1, width - 1), 1 - mouse.y / Math.max(1, height - 1));
                }

                PointerCursor {}
            }

            // The marker: the chosen colour inside the slider handle's two
            // rings, the text colour and the background colour, so one of
            // them stands out on any shade under it.
            Rectangle {
                x: root.saturation * area.width - width / 2
                y: (1 - root.brightness) * area.height - height / 2
                width: Theme.slider.handle
                height: Theme.slider.handle
                radius: Theme.slider.handleRadius
                color: root.chosen
                border.width: Theme.border.thick
                border.color: Theme.slider.handleColor

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: -Theme.border.thin
                    radius: Theme.slider.handleRadius
                    color: "transparent"
                    border.width: Theme.border.thin
                    border.color: Theme.slider.handleBorder
                }
            }
        }

        // The hue, through the Slider's handle, keys and focus ring, over the
        // spectrum in place of its track.
        Slider {
            id: strip
            width: parent.width
            from: 0
            to: 1
            stepSize: 1 / 360
            pageStep: 10 / 360
            Accessible.name: "Hue"
            onMoved: root.setColor({ h: value, s: root.saturation, v: root.brightness }, true)
            Keys.onReturnPressed: root.confirm()
            Keys.onEnterPressed: root.confirm()

            background: Rectangle {
                x: strip.leftPadding
                y: strip.topPadding + (strip.availableHeight - height) / 2
                width: strip.availableWidth
                height: Theme.colorPicker.strip
                radius: Theme.colorPicker.stripRadius
                border.width: Theme.border.thin
                border.color: Theme.colorPicker.outline
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: ColorLogic.code(0, 1, 1) }
                    GradientStop { position: 1 / 6; color: ColorLogic.code(1 / 6, 1, 1) }
                    GradientStop { position: 2 / 6; color: ColorLogic.code(2 / 6, 1, 1) }
                    GradientStop { position: 3 / 6; color: ColorLogic.code(3 / 6, 1, 1) }
                    GradientStop { position: 4 / 6; color: ColorLogic.code(4 / 6, 1, 1) }
                    GradientStop { position: 5 / 6; color: ColorLogic.code(5 / 6, 1, 1) }
                    GradientStop { position: 1; color: ColorLogic.code(1, 1, 1) }
                }
            }
        }

        Row {
            id: codeRow
            width: parent.width
            spacing: Theme.stack.inline

            Row {
                id: preview
                spacing: Theme.space.xs
                anchors.verticalCenter: parent.verticalCenter

                Rectangle {
                    width: Theme.size.control.md
                    height: Theme.size.control.md
                    radius: Theme.colorPicker.swatchRadius
                    color: ColorLogic.parse(root.value) !== "" ? ColorLogic.parse(root.value) : "transparent"
                    border.width: Theme.border.thin
                    border.color: Theme.colorPicker.outline
                    Accessible.name: "Current colour"
                }
                Rectangle {
                    width: Theme.size.control.md
                    height: Theme.size.control.md
                    radius: Theme.colorPicker.swatchRadius
                    color: root.chosen
                    border.width: Theme.border.thin
                    border.color: Theme.colorPicker.outline
                    Accessible.name: "New colour"
                }
            }

            TextField {
                id: hex
                width: codeRow.width - preview.width - codeRow.spacing
                placeholderText: "#rrggbb"
                error: root.typed === ""
                Accessible.name: "Hex code"
                // A code it reads moves the area and the strip as it is typed.
                onTextEdited: {
                    if (root.typed === "") return;
                    const read = ColorLogic.hsv(root.typed, root.hue, root.saturation);
                    root.setColor(read, false);
                }
                Keys.onReturnPressed: root.confirm()
                Keys.onEnterPressed: root.confirm()
            }
        }

        Row {
            anchors.right: parent.right
            spacing: Theme.stack.inline

            Button {
                text: "Cancel"
                variant: "secondary"
                onClicked: root.cancel()
            }
            Button {
                text: "Done"
                disabledReason: root.typed === "" ? "Enter a hex code such as #3b82f6." : ""
                onClicked: root.confirm()
            }
        }
    }
}
