import QtQuick
import qs.Commons
import qs.Ui

// UI pane: the corner of every rounded control, card and panel over the
// theme, Set by theme until the user moves it, and the shape of the
// launcher and notification cards, with a preview of controls of several
// sizes, since one value rounds a small part to a pill before a large one.
// The slider runs between the bounds the `appearance` capability lends and
// shows no number: the value is a corner at a 32 px reference no part may
// draw, so the row says only whether the theme's corners are square.
FocusScope {
    id: root

    property var shell: null
    property string problem: ""
    readonly property var appearance: shell === null ? null : shell.appearance
    readonly property Item initialFocus: radius.slider
    // The card shapes, in the order the select lists them.
    readonly property var shapes: [
        { label: "Rounded", value: "rounded" },
        { label: "Square", value: "square" }
    ]
    readonly property string shape: appearance === null || appearance.values.cardShape === undefined ? "rounded" : appearance.values.cardShape

    function open(payloadJson) {}
    function close() {}

    function answer(reply) {
        problem = reply === "ok" ? "" : "VGS could not save this setting.";
        if (reply !== "ok") console.warn("ui: appearance " + reply);
    }

    implicitWidth: Theme.size.window.width
    implicitHeight: content.implicitHeight
    focus: true

    Column {
        id: content
        width: root.width
        spacing: Theme.stack.group

        SectionHeader {
            width: parent.width
            text: "Controls"
        }

        Column {
            width: parent.width
            spacing: Theme.stack.row

            ValueSourceRow {
                id: radiusRow
                width: parent.width
                label: "Corner radius"
                themeOffered: true
                source: root.appearance === null ? "theme" : root.appearance.sources.controlRadius
                themeValue: root.appearance === null ? 0 : root.appearance.theme.controlRadius
                userValue: root.appearance === null ? undefined : root.appearance.values.controlRadius
                formatValue: value => value === 0 ? "square corners" : "rounded corners"
                onUseThemeValue: root.answer(root.shell.appearance.unset("controlRadius"))

                SavedSlider {
                    id: radius
                    from: root.appearance === null ? 0 : root.appearance.keys.controlRadius.min
                    to: root.appearance === null ? 0 : root.appearance.keys.controlRadius.max
                    showsReading: false
                    accessibleName: radiusRow.label
                    shown: radiusRow.shownValue === undefined ? 0 : radiusRow.shownValue
                    onSaved: value => root.answer(root.shell.appearance.set("controlRadius", Math.round(value)))
                }
            }

            FormRow {
                width: parent.width
                label: "Launcher and notifications"
                Select {
                    Accessible.name: "Launcher and notifications"
                    model: root.shapes
                    textRole: "label"
                    currentIndex: root.shapes.findIndex(choice => choice.value === root.shape)
                    onActivated: index => {
                        const wanted = root.shapes[index].value;
                        currentIndex = Qt.binding(() => root.shapes.findIndex(choice => choice.value === root.shape));
                        root.answer(root.shell.appearance.set("cardShape", wanted));
                    }
                }
            }
        }

        SectionHeader {
            width: parent.width
            text: "Preview"
        }

        Flow {
            id: preview
            width: parent.width
            spacing: Theme.stack.inline

            Button { text: "Button" }
            TextField { placeholderText: "Text field" }
            SegmentedControl { model: ["One", "Two"]; currentIndex: 0 }
            Badge { text: "Setup needed"; tone: "warning" }
            Switch { checked: true; Accessible.name: "Preview switch" }
        }

        Card {
            width: parent.width

            Label {
                width: parent.width
                role: "body"
                text: "Card"
            }
        }

        Label {
            visible: root.problem !== ""
            width: parent.width
            role: "hint"
            color: Theme.color.danger
            text: root.problem
            wrapMode: Text.Wrap
        }
    }
}
