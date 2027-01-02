import QtQuick
import qs.Commons
import qs.Ui

// Corners pane: the corner of every rounded control, card and panel over the
// theme, Set by theme until the user moves it, and the shape of the
// launcher and notification cards, with a preview of controls of several
// sizes, since one value rounds a small part to a pill before a large one.
// The slider runs between the bounds the `appearance` capability lends and
// shows the shape, since the saved corner is a reference for controls of
// many sizes and does not give their actual radius.
FocusScope {
    id: root

    property var shell: null
    property var failedSave: null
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

    function answer(key, reply) {
        failedSave = Reply.saveRefusal(key, reply);
        if (reply !== "ok") console.warn("ui: appearance " + reply);
    }
    function openSettingsFile() {
        const save = failedSave;
        Reply.openSettingsFile(shell.surfaces, save, result => {
            if (root.failedSave === save) root.failedSave = result;
        });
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

        GroupList {
            width: parent.width
            rowStyle: "settings"

            ValueSourceRow {
                id: radiusRow
                width: parent.width
                label: "Corner radius"
                refusal: root.failedSave?.key === "controlRadius" ? root.failedSave : null
                onRefusalActivated: root.openSettingsFile()
                themeOffered: true
                source: root.appearance === null ? "theme" : root.appearance.sources.controlRadius
                themeValue: root.appearance === null ? 0 : root.appearance.theme.controlRadius
                userValue: root.appearance === null ? undefined : root.appearance.values.controlRadius
                formatValue: value => value === 0 ? "square corners" : "rounded corners"
                onUseThemeValue: root.answer("controlRadius", root.shell.appearance.unset("controlRadius"))

                SavedSlider {
                    id: radius
                    from: root.appearance === null ? 0 : root.appearance.keys.controlRadius.min
                    to: root.appearance === null ? 0 : root.appearance.keys.controlRadius.max
                    formatValue: value => value === 0 ? "Square" : "Rounded"
                    accessibleName: radiusRow.label
                    shown: radiusRow.shownValue === undefined ? 0 : radiusRow.shownValue
                    onSaved: value => root.answer("controlRadius", root.shell.appearance.set("controlRadius", Math.round(value)))
                }
            }

            FormRow {
                width: parent.width
                label: "Launcher and notifications"
                refusal: root.failedSave?.key === "cardShape" ? root.failedSave : null
                onRefusalActivated: root.openSettingsFile()
                Select {
                    Accessible.name: "Launcher and notifications"
                    model: root.shapes
                    textRole: "label"
                    currentIndex: root.shapes.findIndex(choice => choice.value === root.shape)
                    onActivated: index => {
                        const wanted = root.shapes[index].value;
                        root.answer("cardShape", root.shell.appearance.set("cardShape", wanted));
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
            Badge { text: "Badge"; tone: "warning" }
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
    }
}
