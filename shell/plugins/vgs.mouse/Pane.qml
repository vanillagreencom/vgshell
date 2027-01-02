import QtQuick
import qs.Commons
import qs.Ui

FocusScope {
    id: root

    property var shell: null
    property int clicks: 0
    readonly property Item initialFocus: controls.firstFocus

    function open(payloadJson) {}
    function close() {}

    implicitWidth: Theme.size.window.width
    implicitHeight: content.implicitHeight
    focus: true

    Column {
        id: content
        width: root.width
        spacing: Theme.stack.group

        MouseControls {
            id: controls
            width: parent.width
            shell: root.shell
        }

        FormRow {
            width: parent.width
            label: "Try it"

            Item {
                width: parent.width
                height: Math.max(target.height, strip.height)

                Button {
                    id: target
                    anchors.verticalCenter: parent.verticalCenter
                    variant: "secondary"
                    size: "sm"
                    text: "Click " + root.clicks
                    onClicked: root.clicks += 1
                }

                ScrollArea {
                    id: strip
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: target.right
                    anchors.leftMargin: Theme.stack.inline
                    anchors.right: parent.right
                    height: Math.min(contentHeight, Theme.row.height)
                    keyboardScroll: true

                    Column {
                        spacing: Theme.stack.row
                        Repeater {
                            model: ["Scroll", "1", "2", "3", "4", "5"]
                            Label {
                                role: "body"
                                text: modelData
                            }
                        }
                    }
                }
            }
        }
    }
}
