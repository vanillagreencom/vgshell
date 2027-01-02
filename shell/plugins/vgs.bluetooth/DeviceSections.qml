import QtQuick
import Quickshell.Bluetooth
import qs.Commons
import qs.Ui
import qs.Ui as Ui
import "BluetoothLogic.js" as Logic

// The two device lists the flyout and the pane share, each a qs.Ui
// DeviceList over BluetoothLogic.deviceRows. A row's icon stands on a bright
// ground while its device is connected and on a grey one otherwise, and a
// click connects or disconnects it (BluetoothLogic.clickAction), so the row
// draws no word for either. A device that can pair draws Pair, which
// asks the owner through `pairRequested`, hidden while `pairBusy` holds.
// The words Connecting…, Disconnecting… and Pairing… show while they last,
// and a failed connect shows one sentence under My devices. The row's menu
// names the same actions, and with `manage` My devices adds Rename, which
// asks the owner through `renameRequested`, Trust or Don't trust, and
// Forget, which Delete runs too. A page pairing's follow-up connect (`connectPaired`) is pressed and
// recorded as a row's Connect is. Both lists show only while Bluetooth is on.
// Between them stand the listening mode and the battery of connected
// AirPods, once the service's link has a report of either
// (BluetoothLogic.airpodsState).
Column {
    id: root

    property var shell: null
    property bool powerOn: false
    property bool opened: false
    onPowerOnChanged: root.refreshLifecycle()
    onOpenedChanged: root.refreshLifecycle()
    property bool manage: false
    property bool pairBusy: false
    property var attempts: ({})
    // Quickshell 0.3.1 publishes BluetoothDevice.state with stateChanged,
    // and BluetoothDeviceState.toString returns the four state names.
    readonly property var states: Logic.stateMap(Bluetooth.devices.values, root.stateOf)
    onStatesChanged: {
        root.attempts = Logic.settleAttempts(root.attempts, root.states);
        root.refresh(true);
    }
    onAttemptsChanged: root.refresh(true)
    property var lists: ({ mine: [], nearby: [] })
    property real lastPublication: 0
    readonly property var failures: root.lists.mine.filter(r => r.failed).map(r => Logic.failureText(r.text))
    readonly property var search: shell === null ? null : shell.status.values.bluetooth
    property string discoveryProblem: ""
    readonly property bool searchFailed: discoveryProblem !== "" || !!search && search.searchFailed === true
    readonly property bool searching: !searchFailed && root.opened && root.powerOn
    readonly property var airpods: search ? search.airpods : null
    // A string, so a new report of the same AirPods rebuilds no choice.
    readonly property string airpodsProduct: airpods === null ? "" : airpods.product
    readonly property Item mine: controls.item?.mine ?? null

    signal pairRequested(string address)
    signal renameRequested(string address)

    spacing: Theme.stack.group

    function deviceFor(address) { return Logic.deviceAt(Bluetooth.devices.values, address); }
    function stateOf(device) { return BluetoothDeviceState.toString(device.state); }

    function refreshLifecycle() {
        // My devices remains immediate if a rapid reopen or power change
        // reaches the full publication guard. The opening Nearby snapshot
        // must exist before the floating host takes its first size request.
        root.refresh(true);
        root.refresh(false);
    }

    function refresh(mineOnly) {
        if (!root.opened || !root.powerOn || controls.item === null) return;
        const mineList = controls.item.mine, nearbyList = controls.item.nearby;
        const now = Date.now();
        // Qt Timer follows animation ticks. This clock check holds the
        // publication bound even when adjacent ticks are slightly early.
        // https://doc.qt.io/qt-6/qml-qtqml-timer.html
        if (!mineOnly && now - root.lastPublication < Logic.DEVICE_REFRESH_MS) return;
        const mineKey = mineList.currentKey, nearbyKey = nearbyList.currentKey;
        const mineIndex = mineList.current, nearbyIndex = nearbyList.current;
        const focused = mineList.activeFocus ? mineList : nearbyList.activeFocus ? nearbyList : null;
        // Pane.scrollArea is the shared container's public scroll owner.
        // Qt Item.parent is the visual parent, including the mounted pane:
        // https://doc.qt.io/qt-6/qml-qtquick-item.html#parent-prop
        let pane = root.parent;
        while (pane !== null && !(pane instanceof Ui.Pane)) pane = pane.parent;
        const view = pane === null ? null : pane.scrollArea;
        const offset = view === null ? 0 : view.contentY;
        const next = Logic.deviceRows(Bluetooth.devices.values, root.stateOf, root.attempts, root.lists, now,
            mineOnly, root.search && root.search.facts || {}, Bluetooth.defaultAdapter);
        root.lists = next;
        function restore(list, key, index) {
            const at = list.rows.findIndex(row => row.key === key);
            list.current = at >= 0 ? at : Math.max(0, Math.min(index, list.rows.length - 1));
            if (focused === list && list.currentKey !== key) list.focusCurrent(Qt.TabFocusReason);
            else if (focused === list && list.current !== index) list.focusCurrent(Qt.TabFocusReason);
        }
        restore(mineList, mineKey, mineIndex);
        restore(nearbyList, nearbyKey, nearbyIndex);
        // Reading and restoring both lists completes synchronous row
        // notifications. Start the next interval after that work so its
        // cost cannot shorten the gap between Nearby publications.
        if (!mineOnly) root.lastPublication = Date.now();
        // Focus transfer can make ScrollArea reveal a different row. Restore
        // the held offset after layout, within the remaining scroll extent.
        Qt.callLater(() => {
            if (root !== null && view !== null && root.opened)
                view.contentY = Math.max(0, Math.min(offset, view.contentHeight - view.height));
        });
    }

    Timer {
        // At most one Nearby publication every 500 ms (2 per second), while
        // this view is open. Qt Timer stops when running becomes false:
        // https://doc.qt.io/qt-6/qml-qtqml-timer.html#running-prop
        interval: Logic.DEVICE_REFRESH_MS
        repeat: true
        running: root.opened && root.visible && root.powerOn
        onTriggered: root.refresh(false)
    }

    // The click of the row of ROWS whose key is ADDRESS.
    function act(rows, address) {
        const row = rows.find(row => row.key === address);
        const action = row === undefined ? null : Logic.clickAction(row, root.pairBusy);
        if (action !== null) choose(address, action);
    }

    // A page pairing's follow-up once its device reads paired.
    function connectPaired(address) {
        const device = deviceFor(address);
        if (device !== null) press(device, address, Logic.pairFollowUp(stateOf(device)));
    }

    function press(device, address, action) {
        if (action === null) return;
        device.connected = action === "connect";
        // Quickshell 0.3.1 sets Connecting or Disconnecting during this write.
        // Recording after it keeps settlement from reading the old state, and no failure reason is exposed.
        root.attempts = Logic.attemptPressed(root.attempts, address, action);
    }

    // A menu entry of a device, or its row's click. The device can connect
    // or drop by itself after the row or the menu drew, so a connect or a
    // disconnect runs only while its state still asks for it.
    function choose(address, key) {
        const device = deviceFor(address);
        if (device === null) return;
        switch (key) {
        case "connect":
        case "disconnect":
            if (Logic.pressAction(stateOf(device)) === key) press(device, address, key);
            break;
        case "pair":
            root.pairRequested(address);
            break;
        case "rename":
            root.renameRequested(address);
            break;
        case "trust":
            device.trusted = true;
            break;
        case "untrust":
            device.trusted = false;
            break;
        case "forget":
            device.forget();
            break;
        default:
            throw new Error("bluetooth: device menu key " + JSON.stringify(key) + " is not one of connect, disconnect, pair, rename, trust, untrust, forget");
        }
    }

    // A blocked or powered-off page keeps its state, but has no lists
    // to draw. Load synchronously and publish both snapshots before the
    // host takes the size of a newly shown section.
    Loader {
        id: controls
        width: parent.width
        active: root.visible && root.powerOn
        sourceComponent: root.deviceControls
        onLoaded: root.refreshLifecycle()
    }

    readonly property Component deviceControls: Column {
        readonly property alias mine: mineList
        readonly property alias nearby: nearbyList
        width: parent.width
        spacing: Theme.stack.group

        Section {
            title: "My devices"
            width: parent.width
            DeviceList {
                id: mineList
                width: parent.width
                rows: root.lists.mine
                removable: root.manage
                actionOf: row => Logic.drawnAction(row, root.pairBusy)
                menuOf: row => root.manage ? Logic.manageMenu(row, root.pairBusy) : Logic.deviceMenu(row, root.pairBusy)
                onActed: key => root.act(rows, key)
                onChose: (key, entry) => root.choose(key, entry)
                onRemoved: key => root.choose(key, "forget")
            }
            Repeater {
                model: root.failures
                Label {
                    width: parent.width
                    role: "hint"
                    color: Theme.color.danger
                    wrapMode: Text.Wrap
                    text: modelData
                }
            }
            Label {
                width: parent.width
                visible: root.lists.mine.length === 0
                role: "hint"
                text: "No devices yet"
            }
        }

        Section {
            title: {
                const device = root.airpods === null ? null : root.deviceFor(root.airpods.address);
                return device === null ? "" : Logic.deviceName(device);
            }
            visible: root.airpods !== null
            width: parent.width
            GroupList {
                rowStyle: "settings"
                Field {
                    width: parent.width
                    visible: root.airpods !== null && root.airpods.mode !== null
                    label: "Listening mode"
                    inline: true
                    // Narrower than its limit, beside its label in the flyout,
                    // the control cuts the longer modes off.
                    controlMinimumWidth: Theme.field.maxWidth
                    Select {
                        objectName: "listeningMode"
                        Accessible.name: "Listening mode, " + (currentText === "" ? placeholderText : currentText)
                        model: Logic.listeningModes(root.airpodsProduct)
                        textRole: "label"
                        // The AirPods' own report decides, so a mode they
                        // refuse goes back by itself.
                        currentIndex: root.airpods === null ? -1 : model.findIndex(choice => choice.value === root.airpods.mode)
                        placeholderText: "Another mode"
                        onActivated: index => root.shell.ipc.call("listening", model[index].value)
                        // Qt keeps the focus of an item that hides:
                        // https://doc.qt.io/qt-6/qml-qtquick-item.html#visible-prop
                        onVisibleChanged: {
                            if (visible || !root.visible) return;
                            const held = activeFocus || listOpen;
                            const row = mineList.rowAt(mineList.current);
                            if (held && row !== null) KeyNavLogic.returnFocus(row);
                        }
                    }
                }
                Repeater {
                    model: Logic.batteryParts(root.airpodsProduct)
                    Field {
                        id: part
                        required property var modelData
                        readonly property var level: root.airpods === null ? undefined : root.airpods.battery[modelData.value]
                        width: parent === null ? 0 : parent.width
                        visible: level !== undefined
                        label: modelData.label
                        inline: true
                        Label { role: "value"; text: part.level + "%" }
                    }
                }
            }
        }

        Section {
            title: "Nearby"
            width: parent.width
            DeviceList {
                id: nearbyList
                width: parent.width
                rows: root.lists.nearby
                actionOf: row => Logic.drawnAction(row, root.pairBusy)
                menuOf: row => Logic.deviceMenu(row, root.pairBusy)
                onActed: key => root.act(rows, key)
                onChose: (key, entry) => root.choose(key, entry)
            }
            Row {
                id: searchLine
                width: parent.width
                // Keep Nearby's scroll extent when Pair first becomes available.
                height: Math.max(spinner.implicitHeight, hint.implicitHeight)
                spacing: Theme.control.gap
                Spinner {
                    id: spinner
                    anchors.verticalCenter: parent.verticalCenter
                    visible: root.searching && hint.visible
                }
                Label {
                    id: hint
                    objectName: "bluetooth-search-note"
                    visible: root.searchFailed || !root.lists.nearby.some(row => row.pairable)
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - (root.searching ? searchLine.spacing + spinner.width : 0)
                    wrapMode: Text.Wrap
                    role: "hint"
                    text: root.discoveryProblem !== "" ? root.discoveryProblem
                        : root.searchFailed ? "The search for nearby devices stopped. VGS could not tell why. Close the Bluetooth panel and section, then reopen either one."
                        : "Still looking for devices you can pair."
                }
            }
        }
    }
}
