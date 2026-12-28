import QtQuick
import qs.Commons
import qs.Ui
import "PrintersLogic.js" as Logic

// The Add printer view: the printers the search found that are not added
// yet, each with Add where VGS can add it, and one field for a printer's
// address. The pane starts the search when it opens the view and makes
// every change. `addressProblem` is the address field's refusal, "" for
// none; the pane sets it and typing clears it.
Column {
    id: root

    // The `printers` status's `found`.
    property var found: ({ state: "idle", printers: [] })
    property string busyReason: ""
    // Whether the running change adds a printer, which CUPS asks for its
    // features first.
    property bool adding: false
    property string addressProblem: ""
    readonly property var rows: Logic.foundRows(found.printers)
    readonly property bool searching: found.state === "finding"

    signal backRequested()
    signal searchRequested()
    signal addRequested(string key)
    signal addressRequested(string text)

    function takeFocus() { address.forceActiveFocus(Qt.TabFocusReason); }
    function submit() { if (address.text !== "" && busyReason === "") addressRequested(address.text); }

    spacing: Theme.stack.group

    ViewTitle {
        width: parent.width
        text: "Add printer"
        onBackRequested: root.backRequested()
    }
    Row {
        width: parent.width
        spacing: Theme.control.gap
        visible: line.text !== ""

        Spinner {
            id: spinner
            anchors.verticalCenter: parent.verticalCenter
            running: root.searching || root.adding
            visible: running
        }
        Label {
            id: line
            objectName: "printers-search-line"
            width: parent.width - (spinner.running ? spinner.width + parent.spacing : 0)
            role: "hint"
            text: root.adding ? "Adding the printer" : Logic.searchLine(root.found.state, root.rows.length)
            wrapMode: Text.Wrap
        }
    }
    DeviceList {
        objectName: "printers-found"
        width: parent.width
        visible: root.rows.length > 0
        disabledReason: root.busyReason
        rows: root.rows
        actionOf: row => row.addable ? { text: "Add" } : null
        onActed: key => { if (root.rows.find(row => row.key === key).addable) root.addRequested(key); }
    }
    Field {
        width: parent.width
        inline: true
        label: "Printer address"
        hint: "A network printer's name or IP address"
        error: root.addressProblem

        TextField {
            id: address
            objectName: "printers-address"
            placeholderText: "printer.local"
            error: root.addressProblem !== ""
            readOnly: root.busyReason !== ""
            onTextChanged: root.addressProblem = ""
            onAccepted: root.submit()
            actions: [
                IconButton {
                    iconName: "plus"
                    label: "Add this address"
                    size: "sm"
                    disabledReason: address.text === "" ? "Enter an address first." : root.busyReason
                    onClicked: root.submit()
                }
            ]
        }
    }
    Button {
        text: "Search again"
        variant: "secondary"
        iconName: "search"
        disabledReason: root.searching ? "The search is still running." : ""
        onClicked: root.searchRequested()
    }
}
