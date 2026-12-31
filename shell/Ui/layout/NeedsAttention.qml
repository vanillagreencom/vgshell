import QtQuick
import Quickshell
import qs.Commons
import qs.Ui

// The setup work that needs the user, as one titled box of rows: the rows
// of SetupState.setupProblems in the order it gives them, on a plugin's
// Settings page and in a plugin's own window or panel. It draws nothing
// while there is none. A row has its label and why at the left, and at the
// right the Failed tag of a failed row alone and its action. The first
// action of the group is the one filled button of the page while `filled`
// holds. A waiting row offers its action greyed, and a row VGS still
// checks a spinner in its place, so no row jumps when the check ends. No
// label draws a help mark, since none is a setting. A press emits
// `pressed` with the row and its line action (SetupState.lineButton), which
// the host routes; `replyOf`, a function of the two, gives the last
// refusal of that press, "" for none, which reads in the row's message
// place. `rowOf(key)` is the row a page reference names by KEY, and
// `referencedKey` the one a link opened, which marks its label.
Section {
    id: root

    property var problems: []
    property bool filled: true
    property var replyOf: () => ""
    property string referencedKey: ""
    // The slot of the first row whose action takes a press.
    readonly property string leading: {
        const first = problems.find(row => row.buttons.length > 0);
        return first === undefined ? "" : first.slot;
    }
    signal pressed(var problem, var button)
    signal openLink(var link)

    function rowOf(key) {
        for (let i = 0; i < rows.count; i++) {
            const row = rows.itemAt(i);
            if (row !== null && row.modelData.key === key) return row;
        }
        return null;
    }

    title: SetupState.ATTENTION_TITLE
    referenced: referencedKey === SetupState.ATTENTION_KEY
    visible: problems.length > 0

    GroupList {
        boxed: true
        padsRows: true
        width: root.width

        Repeater {
            id: rows
            model: ScriptModel {
                values: root.problems
                objectProp: "slot"
            }

            Field {
                id: row
                required property var modelData
                width: parent === null ? 0 : parent.width
                label: modelData.label
                referenced: root.referencedKey === modelData.key
                // Actions too wide for the room beside the label, as in a
                // flyout, stand under it.
                inline: actions.lineWidth <= width - Theme.field.labelWidth - Theme.field.labelGap
                marksHelp: false
                hint: modelData.text
                hintLink: modelData.link === null ? "" : modelData.link.text
                onHintLinkActivated: root.openLink(modelData.link)
                onHintPageActivated: (page, tab) => root.pageActivated(page, tab)
                error: modelData.buttons.map(button => root.replyOf(modelData, button)).find(reply => reply !== "") || ""
                lines: modelData.lines
                output: modelData.output

                // The tag and the actions wrap once they pass half the row.
                RowActions {
                    id: actions
                    gap: Theme.stack.inline
                    readonly property real widest: Math.max(0, ...shown.map(child => child.width))
                    width: Math.min(implicitWidth, Math.max(row.valueWidth, Math.floor(row.width / 2), widest))

                    Badge {
                        visible: row.modelData.kind === "failed"
                        text: "Failed"
                        tone: "danger"
                    }
                    Spinner {
                        visible: row.modelData.checking
                        Accessible.role: Accessible.Animation
                        Accessible.name: SetupState.CHECKING_LINE
                    }
                    Button {
                        visible: row.modelData.disabled !== "" && !row.modelData.checking
                        variant: "secondary"
                        enabled: false
                        text: row.modelData.disabled
                    }
                    Repeater {
                        model: ScriptModel {
                            values: row.modelData.buttons
                            objectProp: "key"
                        }
                        Button {
                            required property var modelData
                            required property int index
                            variant: root.filled && index === 0 && row.modelData.slot === root.leading ? "primary" : "secondary"
                            text: modelData.label
                            iconName: modelData.icon
                            onClicked: root.pressed(row.modelData, modelData)
                        }
                    }
                }
            }
        }
    }
}
