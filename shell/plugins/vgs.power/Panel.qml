import QtQuick
import qs.Commons
import qs.Ui
import "PowerLogic.js" as Logic

// The Power flyout under the bar widget. It shows the service's published
// battery view, with the health, the last 24 hours and the last sleep of a
// computer's one battery, Stay awake's control and one full-width TileGroup
// that lists the profiles the daemon offers, with the active one marked.
// The service reads the hours when this opens and drops them when it closes.
// A user choice goes to the service through IPC, which owns the profile
// write, the remembered profile for this power source and the Stay awake
// hold.
FocusScope {
    id: root

    property var shell: null
    readonly property var power: shell === null || shell.status.values.power === undefined ? null : shell.status.values.power
    readonly property var battery: power && power.battery ? power.battery : { present: false, level: 0, charging: false, state: "absent", secondsToEmpty: 0, secondsToFull: 0 }
    readonly property var batteryState: Logic.stateView(battery)
    readonly property var chargeLimit: power && power.chargeLimit ? power.chargeLimit : Logic.chargeLimitView(null, false, "")
    readonly property var profile: power && power.profile ? power.profile : { available: false, active: "balanced", choices: [] }
    readonly property var profileTiles: profile.choices.map(p => ({ text: Logic.profileLabel(p), icon: Logic.profileIcon(p), available: true }))
    readonly property int activeIndex: Math.max(0, profile.choices.indexOf(profile.active))
    readonly property bool soleBattery: power !== null && power.soleBattery === true
    readonly property var health: soleBattery ? power.health : null
    readonly property var lastSleep: soleBattery ? power.lastSleep : null
    // null until the read this opening asked for ends.
    readonly property var history: shell !== null && shell.status.values.batteryHistory ? shell.status.values.batteryHistory : null
    readonly property bool charted: history !== null && history.state === "ready"
    property real openedAt: Date.now()
    property string problem: ""
    property Item initialFocus: profileControl.visible ? profileControl : null
    focus: true

    function open(payloadJson) {
        problem = "";
        stayAwake.error = "";
        openedAt = Date.now();
        const reply = shell.ipc.call("history", "open");
        if (reply !== "ok") console.warn("power panel: history " + reply);
        Qt.callLater(() => {
            if (profileControl.visible) profileControl.forceActiveFocus(Qt.OtherFocusReason);
        });
    }
    function close() { shell.ipc.call("history", "close"); }

    function chooseProfile(index) {
        if (index < 0 || index >= profile.choices.length) return "";
        const reply = shell.ipc.call("profile", profile.choices[index]);
        profileControl.currentIndex = Qt.binding(() => root.activeIndex);
        problem = Logic.profileProblem(reply);
        if (!Logic.validProfile(reply)) console.warn("power panel: profile " + reply);
        return reply;
    }

    implicitWidth: Theme.size.panel.md
    implicitHeight: layout.implicitHeight

    Surface { anchors.fill: parent }

    Pane {
        id: layout
        anchors.fill: parent
        container: "panel"
        fitToContent: true
        maximumHeight: Theme.size.panel.maxHeight

        title: "Power"

        Column {
            width: layout.contentWidth
            spacing: Theme.stack.group

            Column {
                visible: root.battery.present
                width: parent.width
                spacing: Theme.stack.group

                Field {
                    width: parent.width
                    inline: false
                    label: "Battery"
                    hint: Logic.timeText(root.battery)
                    Column {
                        width: parent.width
                        spacing: Theme.field.gap
                        Label {
                            role: "value"
                            text: root.battery.level + "%"
                        }
                        Row {
                            id: stateRow
                            width: parent.width
                            spacing: Theme.stack.inline
                            Icon {
                                name: root.batteryState.icon
                                size: Theme.icon.size.sm
                                color: Theme.color[root.batteryState.tone]
                                y: stateText.topForLeadingIcon(height)
                            }
                            Label {
                                id: stateText
                                role: "value"
                                text: root.batteryState.label
                                width: parent.width - x
                                wrapMode: Text.Wrap
                            }
                        }
                    }
                }
                ProgressBar {
                    width: parent.width
                    from: 0
                    to: 100
                    value: root.battery.level
                }
                Field {
                    visible: root.health !== null
                    width: parent.width
                    inline: true
                    label: "Battery health"
                    Label { role: "value"; text: root.health + "%" }
                }
                Column {
                    visible: root.soleBattery
                    width: parent.width
                    spacing: Theme.field.gap

                    Item {
                        width: parent.width
                        height: chartTitle.implicitHeight
                        Label { id: chartTitle; role: "label"; text: "Last 24 hours" }
                        Label {
                            id: hour
                            anchors.right: parent.right
                            anchors.baseline: chartTitle.baseline
                            role: "hint"
                            text: Logic.historyHourText(root.history, chart.currentIndex, Timestamp.clock)
                        }
                    }
                    // One height in every state, so nothing moves when the
                    // reading arrives.
                    Item {
                        width: parent.width
                        height: chart.implicitHeight + Theme.field.gap + chartEnd.implicitHeight
                        LevelChart {
                            id: chart
                            visible: root.charted
                            width: parent.width
                            values: root.charted ? root.history.values : []
                            Accessible.name: chartTitle.text + (hour.text === "" ? "" : ", " + hour.text)
                        }
                        Label {
                            anchors.bottom: parent.bottom
                            role: "hint"
                            text: root.charted ? Timestamp.clock(root.history.start * 1000) : ""
                        }
                        Label {
                            id: chartEnd
                            visible: root.charted
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            role: "hint"
                            text: "Now"
                        }
                        Label {
                            anchors.centerIn: parent
                            role: "hint"
                            width: parent.width
                            wrapMode: Text.Wrap
                            text: root.history === null || root.charted ? "" : root.history.state === "empty" ? "No earlier readings" : "VGS could not read battery history. Reopen the flyout to try again."
                        }
                    }
                }
                Field {
                    visible: root.lastSleep !== null
                    width: parent.width
                    inline: true
                    label: "Last sleep on battery"
                    hint: root.lastSleep === null ? "" : Logic.lastSleepEnd(root.lastSleep, root.openedAt, Timestamp.clock, Timestamp.text)
                    Label { role: "value"; text: root.lastSleep === null ? "" : Logic.lastSleepUse(root.lastSleep) }
                }
            }

            Field {
                visible: root.chargeLimit.supported
                width: parent.width
                label: "Charge limit"
                inline: true
                info: "Your battery lasts more years if it is not always full. Turn this off when you need a full charge."
                hint: Logic.chargeLimitHint(root.chargeLimit)
                error: root.chargeLimit.problem

                Switch {
                    id: chargeControl
                    Accessible.name: "Charge limit"
                    checked: root.chargeLimit.enabled
                    disabledReason: root.chargeLimit.pending ? "Wait until the change is finished." : ""
                    onToggled: {
                        const reply = root.shell.ipc.call("charge-limit", checked ? "on" : "off");
                        checked = Qt.binding(() => root.chargeLimit.enabled);
                        if (reply !== "ok") console.warn("power panel: charge limit " + reply);
                    }
                }
            }

            StayAwake {
                id: stayAwake
                width: parent.width
                shell: root.shell
            }

            Column {
                visible: root.profile.available
                width: parent.width
                spacing: Theme.stack.row

                TileGroup {
                    id: profileControl
                    width: parent.width
                    visible: root.profile.choices.length > 0
                    model: root.profileTiles
                    currentIndex: root.activeIndex
                    onActivated: index => root.chooseProfile(index)
                }
            }
            Label {
                width: parent.width
                visible: text !== ""
                role: "hint"
                color: Theme.color.danger
                text: root.problem || root.power?.profileProblem || ""
                wrapMode: Text.Wrap
            }
            Label {
                visible: !root.profile.available
                role: "body"
                width: parent.width
                wrapMode: Text.Wrap
                text: root.shell !== null && root.shell.requirements.missing.indexOf("org.freedesktop.UPower.PowerProfiles") !== -1
                    ? "Power profiles are not available. Open Power in System Settings to install the power profiles service."
                    : "Power profiles are not available. Check that the power profiles service is running."
            }
        }
    }
}
