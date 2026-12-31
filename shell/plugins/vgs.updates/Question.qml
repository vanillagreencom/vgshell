import QtQuick
import "UpdatesLogic.js" as Logic

// The panel's one entry. It draws the prepared packages for a payload that
// names them and brings a reading with something to decide, and the restart
// notices for any other. It tells the service, the owner of the open
// question, what it shows and when the panel is gone.
Item {
    id: root
    property var shell: null
    property string question: ""
    readonly property string problem: view.item?.problem ?? ""
    property Item initialFocus: view.item?.initialFocus ?? null
    implicitWidth: view.implicitWidth
    implicitHeight: view.implicitHeight

    function open(payloadJson) {
        const payload = Logic.parsedJson(payloadJson);
        question = payload?.question === "prepared" && Logic.preparedOwed(Logic.preparedReading(payload.prepared)) ? "prepared" : "restart";
        view.item.open(payloadJson);
        shell.ipc.call("question-shown", question);
    }
    function holdsHide() { return question === "restart" && view.item?.holdsHide() === true; }
    function close() {
        view.item?.close();
        shell.ipc.call("question-closed", "");
    }

    Loader {
        id: view
        anchors.fill: parent
        sourceComponent: root.question === "" ? null : root.question === "prepared" ? prepared : restart
    }
    Component { id: restart; RebootNotice { shell: root.shell } }
    Component { id: prepared; PreparedNotice { shell: root.shell } }
}
