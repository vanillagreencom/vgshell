import QtQuick
import qs.Commons
import qs.Ui
import "PrintersLogic.js" as Logic

// System → Printers, mounted in the holder of the `panes` capability,
// which draws its title and scrolls it: a body alone, from x 0, its height
// its implicitHeight. It draws the `printers` status the service publishes
// and asks the service for every change through the plugin's IPC, so a
// change outlives the pane.
//
// Over everything stands one notice while printing is not installed, is
// off, could not be read or the list stopped following CUPS, then the last
// change's problem and the missing printer helper's. Under them stands one
// of three views: the list or its empty state, each with Add printer; Add printer
// (AddPrinter.qml); or one printer's page (PrinterPage.qml). A view opened
// over the list takes the keyboard and its Back gives it back to the row or
// the button that opened it; Escape leaves the section, as in every other.
// A printer that goes while its page is open returns to the list.
//
// While the printer helper is missing, every change offers its install
// instead. Remove asks first, from the menu, the page and the Delete key.
//
// The pane holds the service's view lease from open() until close() or
// its destruction, whichever comes first, so the service watches CUPS
// only while the pane is shown. A lease the service refused, such as one
// asked for before it was built, is logged and asked for again when
// `shell` next changes.
//
// The payload is `{}`; the pane takes no keys.
FocusScope {
    id: root

    property var shell: null
    // The service's `printers` status, null before it published.
    readonly property var values: shell === null ? ({}) : shell.status.values
    readonly property var view: values.printers === undefined ? null : values.printers
    readonly property string cups: view === null ? "unread" : view.cups
    readonly property var rows: view === null ? [] : Logic.printerRows(view.printers)
    readonly property var op: view === null ? Logic.opIdle() : view.op
    readonly property string busyReason: op.phase === "running" ? "Another printer change is still running." : ""
    readonly property bool helperMissing: view !== null && view.helper === "missing"

    // The view over the list: "" for none, "add", or "printer" for the page
    // of the printer `pageRow` holds, its last row of the list.
    property string place: ""
    property var pageRow: null
    // The printer Remove asks about, "" for none.
    property string removing: ""
    readonly property var removingRow: rows.find(row => row.key === removing) || null
    readonly property string problem: op.phase === "failed" ? Logic.problemText(op.problem) : ""

    // The notice over the views, null for none: `action` its first link. For
    // printing not installed or off it is the required step's own row, the
    // `printing` entry: its text, its reason where it offers no action, and
    // its action, the plugin's offer of CUPS's commands or the core's.
    readonly property var notice: {
        if (cups === "missing" || cups === "down") {
            const row = shell.status.rows.find(r => r.key === "printing");
            const reason = row.value.available === false ? row.hint : "";
            return { tone: "warning", title: reason === "" ? "" : row.value.text, text: reason === "" ? row.value.text : reason,
                action: cups === "missing" ? "Install printing" : row.action.offered ? row.action.label : "", retry: cups === "down" };
        }
        if (cups === "failed") return { tone: "danger", title: "", text: "VGS could not read the printers.", action: "", retry: true };
        if (cups === "read" && view.watch === "ended") return { tone: "info", title: "", text: "This list does not update by itself at the moment.", action: "", retry: true };
        return null;
    }
    // As in VPN, the empty state's action is its first Tab stop.
    readonly property Item addTarget: empty.visible ? empty.nextItemInFocusChain(true) : addButton
    readonly property Item initialFocus: place === "" && cups === "read" ? (rows.length > 0 ? printerList : addTarget) : root

    implicitWidth: Theme.size.window.width
    implicitHeight: content.implicitHeight
    focus: true

    // Whether the pane is open, and the service's id for its view lease, 0
    // while none is held.
    property bool opened: false
    property int viewLease: 0

    function open(payloadJson) {
        opened = true;
        place = "";
        syncView();
    }
    function close() {
        opened = false;
        syncView();
    }
    onShellChanged: syncView()
    Component.onDestruction: {
        opened = false;
        syncView();
    }

    function syncView() {
        if (shell === null) return;
        if (opened && viewLease === 0) {
            const reply = shell.ipc.call("view", "begin");
            const match = /^lease=([1-9][0-9]*)$/.exec(reply);
            if (match === null) console.warn("printers: view lease " + reply);
            else viewLease = Number(match[1]);
        } else if (!opened && viewLease !== 0) {
            const reply = shell.ipc.call("view", "end " + viewLease);
            viewLease = 0;
            if (reply !== "ok") console.warn("printers: view release " + reply);
        }
    }

    // A page follows its printer and closes with it, and Add printer closes
    // once the printer it added is listed.
    onRowsChanged: {
        if (view === null || view.cups !== "read") return;
        if (removing !== "" && !rows.some(row => row.key === removing)) removing = "";
        if (place === "printer") {
            const row = rows.find(row => row.key === pageRow.key);
            if (row === undefined) showList(pageRow.key);
            else pageRow = row;
        } else if (place === "add" && view.op.kind === "add" && view.op.phase === "done" && rows.some(row => row.key === view.op.target)) {
            showList(view.op.target);
        }
    }

    function openAdd() {
        find();
        place = "add";
        Qt.callLater(() => { if (addView.item !== null) addView.item.takeFocus(); });
    }
    function openPrinter(name) {
        pageRow = rows.find(row => row.key === name);
        call("settings", name);
        place = "printer";
        Qt.callLater(() => { if (pageView.item !== null) pageView.item.takeFocus(); });
    }
    // Closes the view over the list. The keyboard, where the section holds
    // it, goes to printer NAME's row, or to Add printer for "".
    function showList(name) {
        const held = activeFocus;
        place = "";
        if (!held) return;
        Qt.callLater(() => {
            if (root.place !== "" || !listView.visible) return;
            const index = root.rows.findIndex(row => row.key === name);
            if (index !== -1) printerList.current = index;
            const row = name === "" ? null : printerList.rowAt(printerList.current);
            KeyNavLogic.returnFocus(row !== null ? row : root.addTarget);
        });
    }

    // Answers the service's reply.
    function call(name, arg) {
        const reply = shell.ipc.call(name, arg);
        if (reply !== "ok") console.warn("printers: " + name + " " + reply);
        return reply;
    }
    // A change: `offered` when the press offered the printer helper's
    // install instead.
    function change(name, arg) { return helperMissing ? offerHelper() : call(name, arg); }
    function offerHelper() {
        const reply = shell.requirements.offer([Logic.HELPER]);
        if (reply !== "ok" && reply !== "satisfied") console.warn("printers: requirements " + reply);
        return "offered";
    }
    function find() { return call("find", ""); }
    function addAddress(text) {
        const reply = change("address", text);
        const refused = /^refused: address=([a-z-]+)$/.exec(reply);
        if (addView.item !== null) addView.item.addressProblem = refused === null ? "" : Logic.problemText(refused[1]);
        return reply;
    }
    // ENTRY of printer NAME's menu, PrintersLogic.printerMenu's.
    function choose(name, entry) {
        if (entry !== "remove") return change(entry, name);
        if (busyReason !== "") return "busy";
        if (helperMissing) return offerHelper();
        removing = name;
        return "ok";
    }
    function runNotice(index) {
        if (notice.action === "" || index > 0) {
            call("retry", "");
            return;
        }
        const reply = cups === "missing" ? shell.requirements.offer(Logic.CUPS_COMMANDS) : shell.status.act("printing");
        if (reply !== "ok") console.warn("printers: printing step " + reply);
    }

    ModalDialog {
        objectName: "printers-remove"
        shown: root.opened && root.removingRow !== null
        // The dialog's title reads markup and its message page links, and a
        // printer on the network chooses its name, so the body names it.
        title: "Remove this printer?"
        body: Label {
            objectName: "printers-remove-body"
            role: Theme.dialog.bodyRole
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            text: root.removingRow === null ? "" : root.removingRow.text + (root.removingRow.waiting === 0 ? "" : "\nThis also cancels " + Logic.jobCount(root.removingRow.waiting) + " waiting to print.")
        }
        actions: [{ label: "Cancel", role: "cancel", focused: true }, { label: "Remove", role: "accept", variant: "danger" }]
        onAccepted: {
            const name = root.removing;
            root.removing = "";
            root.change("remove", name);
        }
        onRejected: root.removing = ""
    }

    Column {
        id: content
        width: root.width
        spacing: Theme.stack.group

        Callout {
            objectName: "printers-notice"
            width: parent.width
            visible: root.notice !== null
            tone: root.notice === null ? "info" : root.notice.tone
            title: root.notice === null ? "" : root.notice.title
            text: root.notice === null ? "" : root.notice.text
            links: root.notice === null ? [] : (root.notice.action === "" ? [] : [root.notice.action]).concat(root.notice.retry ? ["Try again"] : [])
            onActionActivated: index => root.runNotice(index)
        }
        Callout {
            objectName: "printers-problem"
            width: parent.width
            visible: root.problem !== ""
            tone: root.op.problem === "refused" ? "info" : "danger"
            text: root.problem
        }
        FormRow {
            objectName: "printers-helper"
            width: parent.width
            visible: root.cups === "read" && root.helperMissing
            label: "Printer helper"
            info: "To add or change printers, VGS needs the printer helper."
            RowAction {
                text: "Install"
                onClicked: root.offerHelper()
            }
        }

        Column {
            id: listView
            width: parent.width
            visible: root.cups === "read" && root.place === ""
            spacing: Theme.stack.group

            EmptyState {
                id: empty
                objectName: "printers-empty"
                width: parent.width
                visible: root.rows.length === 0
                iconName: "printer"
                text: "No printers added"
                actionText: "Add printer"
                onActivated: root.openAdd()
            }
            DeviceList {
                id: printerList
                objectName: "printers-list"
                width: parent.width
                visible: root.rows.length > 0
                rows: root.rows
                removable: true
                disabledReason: root.busyReason
                menuOf: row => Logic.printerMenu(row)
                onActed: key => root.openPrinter(key)
                onChose: (key, entry) => root.choose(key, entry)
                onRemoved: key => root.choose(key, "remove")
            }
            Button {
                id: addButton
                objectName: "printers-add"
                visible: root.rows.length > 0
                text: "Add printer"
                variant: "secondary"
                iconName: "plus"
                onClicked: root.openAdd()
            }
        }
        Loader {
            id: addView
            width: parent.width
            active: root.cups === "read" && root.place === "add"
            visible: active
            sourceComponent: AddPrinter {
                found: root.view.found
                busyReason: root.busyReason
                adding: root.busyReason !== "" && root.op.kind === "add"
                onBackRequested: root.showList("")
                onSearchRequested: root.find()
                onAddRequested: key => root.change("add", key)
                onAddressRequested: text => root.addAddress(text)
            }
        }
        Loader {
            id: pageView
            width: parent.width
            active: root.cups === "read" && root.place === "printer"
            visible: active
            sourceComponent: PrinterPage {
                row: root.pageRow
                settings: root.view.settings
                jobs: root.view.jobs
                asking: root.view.asking
                busyReason: root.busyReason
                // The service itself closes the page of a printer that went:
                // a call while it publishes that would loop.
                onBackRequested: {
                    root.call("settings", "");
                    root.showList(root.pageRow.key);
                }
                onChose: entry => root.choose(root.pageRow.key, entry)
                onRetryRequested: root.call("retry", "")
                onCancelRequested: job => root.change("cancel", job)
                onOptionRequested: (option, value) => root.change("option", JSON.stringify({ name: root.pageRow.key, option: option, value: value }))
            }
        }
    }
}
