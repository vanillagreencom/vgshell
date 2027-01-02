import QtQuick
import Quickshell
import qs.Commons
import qs.Ui
import "UpdatesLogic.js" as Logic

// The Updates window: where updates stand, a notice banner for a check
// that failed or could not reach the internet, one notice for the last run
// and any restart needed, one row per source with its count, the
// packages it lists when opened and its own Update when it has updates,
// unique details, and a footer with Update all, Refresh and the last run's
// log. The heading keeps the check time beside the summary, in Timestamp's
// wording. The title row ends with the gear that opens Package review
// settings, so it takes no height from the sources. It draws the
// status the service publishes and runs nothing itself: Refresh asks the
// service's `check` through the plugin's own IPC. Retry checks the
// one package source that timed out. Update all asks
// that service to offer the reboot-notice choice before its TUI; a source
// update and the log open their TUIs directly (UpdatesLogic.tuiRequest). The
// window asks to be `size.panel.lg` wide and fits its content up to
// `size.panel.maxHeight`, or the room its screen leaves when that is less, and the notices and the sources scroll
// in whatever size Hyprland gives it after. An Escape nothing here takes
// goes on to the window host, which closes the window. A payload may carry
// the refusal from a setup terminal's attempt to start the update.
FocusScope {
    id: root

    // The core assigns the plugin's scoped shell object after creation, and
    // again when the plugin's settings change.
    property var shell: null
    readonly property var screen: shell === null ? null : shell.screens.current
    readonly property var published: shell === null ? ({}) : shell.status.values
    property string requestState: "idle"
    readonly property var values: requestState === "opening" ? Object.assign({}, published, { checking: true })
        : requestState === "failed" ? Object.assign({}, published, { checking: false, admission: "unavailable" }) : published
    readonly property var view: Logic.widgetView(values, false)
    readonly property var rows: Logic.windowRows(values, shell?.settings?.snapshot)
    readonly property bool waitingForSources: view.spinning && !rows.some(row => row.spinning)
    readonly property string refreshDisabledReason: view.spinning ? "An update check is running. Wait for it to finish." : ""
    // How the last update run ended (UpdatesLogic.runOutcome), or null.
    readonly property var outcome: values.lastRun ?? null
    readonly property var restartReading: values.restartReading ?? ({})
    // The refusal the last action was answered with, "" for none.
    property string problem: ""
    property Item initialFocus: sections.firstFocus
    onPublishedChanged: if (requestState === "opening" && published.checking === true) requestState = "idle"

    function open(payloadJson) {
        // The host focuses the first source after this. The scroll area
        // reveals an item the focus moves to; told that the focus is there
        // already, it stays at its top, where the last run's notice stands.
        layout.scrollArea.lastFocus = initialFocus;
        problem = "";
        refresh();
        const payload = JSON.parse(payloadJson);
        if (typeof payload.problem === "string") problem = payload.problem;
    }
    function close() {}

    // Open the TUI for ACTION (`all`, `source` with SOURCE, or `log`);
    // answers the capability's reply.
    function run(action, source) {
        const request = Logic.tuiRequest(action, source);
        const reply = answered(action === "all" ? shell.ipc.call("update-all", "") : shell.tui.run(request.name, request.args));
        // Hiding destroys this summoned instance; finish its reply first.
        if (reply === "ok" && action !== "log" && action !== "auto-log") shell.surfaces.hide("window");
        return reply;
    }

    // Ask the service for a check now; answers its reply, `started` or
    // `queued`.
    function refresh() {
        requestState = "opening";
        // ipc.call invokes the registered handler synchronously (plugin API,
        // IPC). Its first status write starts the refresh before return.
        const reply = answered(shell.ipc.call("check", ""));
        if (reply !== "started" && reply !== "queued") {
            requestState = "failed";
        } else if (published.checking === true) requestState = "idle";
        return reply;
    }

    function answered(reply) {
        problem = Logic.replyLine(reply);
        if (problem !== "") console.warn("updates window: " + reply);
        return reply;
    }

    implicitWidth: Math.floor(Math.min(Theme.size.panel.lg, OverlayState.room(screen).width))
    implicitHeight: layout.implicitHeight
    focus: true

    // The focused source can lie below the view until a key is pressed.
    // The generic pressed signal leaves the key to its item.
    Connections {
        target: root.Window.activeFocusItem === null ? null : root.Window.activeFocusItem.Keys
        function onPressed(event) { layout.scrollArea.revealFocus(); }
    }

    // The sources' cursor, in the body's scrolling content with the rows:
    // the plate under the pointer, as every list's (ListItem.lit).
    ListCursor {
        id: plate
        parent: layout.scrollArea.contentItem
    }

    // One inset box: the heading with the summary and the refusal of the
    // last action, the scrolling notices and sources, and a footer with
    // Update all, Refresh and the last log that stays in view while they
    // scroll; Pane draws the divider over it while more lies below.
    Pane {
        id: layout
        anchors.fill: parent
        container: "window"
        fitToContent: true
        maximumHeight: Math.floor(Math.min(Theme.size.panel.maxHeight, OverlayState.windowRoom(root.screen).height))

        title: "Updates"
        // The title slot's implicit height is its children's rect, and the
        // row's height reads it: the holder takes the gear's own height, so
        // the gear's centred place never feeds back into the row (an anchored
        // centre was a binding loop in tst_list_hover). The gear takes the
        // size and look of Pane's Settings gear, but opens Package review
        // settings, not this plugin's Settings page.
        titleContent: [
            Item {
                width: parent.width
                implicitWidth: reviewSettings.implicitWidth
                implicitHeight: reviewSettings.implicitHeight

                IconButton {
                    id: reviewSettings
                    anchors.right: parent.right
                    y: Math.round((layout.titleRowHeight - height) / 2)
                    size: "sm"
                    iconName: "settings"
                    label: "AI review of packages"
                    onClicked: root.answered(shell.run.detached(["vgshell", "pkg", "review-settings"]))
                }
            }
        ]
        subtitle: [
            Column {
                width: layout.contentWidth
                spacing: layout.bodySpacing

                Row {
                    width: parent.width
                    spacing: Theme.control.gap
                    Spinner {
                        description: "Checking for updates"
                        Tooltip { text: parent.description }
                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.waitingForSources
                    }
                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - (root.waitingForSources ? Theme.spinner.size + parent.spacing : 0)
                        Label {
                            width: Math.min(implicitWidth, parent.width - checkedLabel.width)
                            role: "hint"
                            text: Logic.windowSummaryText(root.values)
                            color: Theme.color.text
                            wrapMode: Text.Wrap
                        }
                        Label {
                            id: checkedLabel
                            visible: !root.view.spinning && typeof root.values.lastCheck === "number"
                            width: visible ? implicitWidth : 0
                            role: "hint"
                            text: visible ? " · " + Timestamp.text(root.values.lastCheck, Time.now.getTime()) : ""
                            color: Theme.color.textMuted
                        }
                    }
                }
                Label {
                    width: parent.width
                    role: "hint"
                    visible: text !== ""
                    text: root.problem
                    color: Theme.color.danger
                    wrapMode: Text.Wrap
                }
            }
        ]

        // The notices scroll with the sources, so a long one leaves the
        // footer whole.
        Column {
            id: notices
            width: layout.contentWidth
            spacing: layout.bodySpacing

            Callout {
                objectName: "updates-auto"
                readonly property var notice: Logic.autoNotice(root.values.lastAuto, Time.now.getTime(), Timestamp.text, root.restartReading)
                width: parent.width
                visible: notice !== null
                tone: visible ? notice.tone : "info"
                title: visible ? notice.title : ""
                text: visible ? notice.text : ""
                plain: true
                linkText: visible && notice.logRun ? "See log" : ""
                links: visible ? notice.links : []
                onActivated: root.run("auto-log", notice.logRun)
                onActionActivated: index => notice.links[index] === Logic.PREPARED_LINK ? root.answered(root.shell.ipc.call("prepared-show", "")) : root.shell.surfaces.openPage("vgs.updates",
                    root.values.autoAccess?.action !== undefined ? "Settings/autoAccess" : "Settings/autoUpdate")
            }
            // Why the check did not finish; Refresh is its action.
            Callout {
                objectName: "updates-check"
                readonly property var notice: Logic.windowNotice(root.values)
                width: parent.width
                visible: notice !== null
                tone: visible ? notice.tone : "warning"
                title: visible ? notice.title : ""
                text: visible ? notice.text : ""
                onPageActivated: (page, tab) => root.shell.surfaces.openPage(page, tab)
            }
            // Keep the run result and restart advice together. The
            // service clears a restart-only result after the restart.
            Callout {
                objectName: "updates-run"
                readonly property var notice: Logic.runNotice(root.outcome, root.restartReading)
                width: parent.width
                visible: notice !== null
                tone: visible ? notice.tone : "warning"
                title: visible ? notice.title : ""
                text: visible ? notice.text : ""
                plain: true
            }
        }

        // The sources, one group of rows.
        Column {
            id: sections
            property Item firstFocus: null
            width: layout.contentWidth
            spacing: Theme.stack.row
            // Under a notice the sources keep the space they have under
            // the title, not the smaller one between two blocks.
            topPadding: notices.height > 0 ? layout.headerBodyGap - layout.bodySpacing : 0

            Repeater {
                id: rowsRepeater
                model: ScriptModel {
                    values: root.rows
                    objectProp: "key"
                }

                Disclosure {
                    id: source
                    required property var modelData
                    required property int index
                    // The column, not `parent`, which is null while the
                    // repeater tears the row down.
                    width: sections.width
                    cursor: plate
                    text: modelData.label
                    iconName: modelData.icon
                    chevron: false
                    expandable: modelData.detail !== "" || modelData.lines.length > 0 || modelData.more !== ""
                    Component.onCompleted: if (index === 0) sections.firstFocus = focusItem
                    // A source keeps its last count until its check answers.
                    trailing: [
                        Badge {
                            anchors.verticalCenter: parent.verticalCenter
                            size: "md"
                            text: source.modelData.badge
                            tone: source.modelData.badgeTone
                            visible: text !== ""
                        },
                        Spinner {
                            id: sourceSpinner
                            description: "Checking this source"
                            Tooltip { anchorItem: source.focusItem; text: sourceSpinner.visible ? sourceSpinner.description : "" }
                            anchors.verticalCenter: parent.verticalCenter
                            visible: source.modelData.spinning
                        },
                        RowAction {
                            id: update
                            anchors.verticalCenter: parent.verticalCenter
                            visible: source.modelData.updatable
                            text: source.modelData.actionText === undefined ? "Update" : source.modelData.actionText
                            onClicked: root.run("source", source.modelData.source)
                        },
                        RowAction {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: source.modelData.retryable === true
                            text: "Retry"
                            disabledReason: root.refreshDisabledReason
                            onClicked: root.answered(root.shell.ipc.call("retry", source.modelData.source))
                        }
                    ]

                    Label {
                        width: parent.width
                        visible: text !== ""
                        role: "hint"
                        text: source.modelData.detail
                        wrapMode: Text.Wrap
                    }
                    Repeater {
                        model: source.modelData.lines
                        Label {
                            required property string modelData
                            width: parent.width
                            role: "itemCode"
                            text: modelData
                            elide: Text.ElideRight
                        }
                    }
                    Label {
                        width: parent.width
                        visible: text !== ""
                        role: "hint"
                        text: source.modelData.more
                    }
                }
            }
        }

        Label {
            width: layout.contentWidth
            visible: root.rows.length === 0 && !root.view.spinning
            role: "hint"
            text: "No update results yet"
            wrapMode: Text.Wrap
        }

        footer: [
            Row {
                width: layout.contentWidth
                spacing: Theme.control.gap

                Button {
                    width: parent.width - refreshButton.width - logButton.width - 2 * parent.spacing
                    variant: "primary"
                    text: "Update all"
                    iconName: "download"
                    disabledReason: Logic.updateDisabledReason(root.values)
                    onClicked: root.run("all")
                }
                IconButton {
                    id: refreshButton
                    anchors.verticalCenter: parent.verticalCenter
                    label: "Refresh"
                    iconName: "refresh-cw"
                    disabledReason: root.refreshDisabledReason
                    onClicked: root.refresh()
                }
                IconButton {
                    id: logButton
                    anchors.verticalCenter: parent.verticalCenter
                    label: "Open last log"
                    iconName: "scroll-text"
                    onClicked: root.run("log")
                }
            }
        ]
    }
}
