import QtQuick

// The panel's one entry. It draws the question its payload names and tells
// the service, the owner of the open question, when the panel is gone.
Item {
    id: root
    property var shell: null
    property string question: ""
    readonly property string problem: view.item?.problem ?? ""
    property Item initialFocus: view.item?.initialFocus ?? null
    implicitWidth: view.implicitWidth
    implicitHeight: view.implicitHeight

    function open(payloadJson) {
        question = JSON.parse(payloadJson).question;
        view.item.open(payloadJson);
    }
    function holdsHide() { return question === "restart" && view.item.holdsHide(); }
    function close() {
        view.item?.close();
        shell.ipc.call("question-closed", "");
    }

    Loader {
        id: view
        anchors.fill: parent
        sourceComponent: ({ restart: restart, prepared: prepared })[root.question] ?? null
    }
    Component { id: restart; RebootNotice { shell: root.shell } }
    Component { id: prepared; PreparedNotice { shell: root.shell } }
}
