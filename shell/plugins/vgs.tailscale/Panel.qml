import QtQuick
import qs.Commons
import qs.Ui

// The Tailscale flyout. Its main view is TailscaleBody.qml under the title
// "Tailscale", the connection switch and the state line. The Exit node row
// swaps the body for the chooser (ExitNodes.qml) inside the same Pane: a
// Back button and "Exit nodes" in the title row, the search field as the
// sticky header, and the switch hidden; a country with several cities
// opens its own view under its name. Back or Escape leaves a view: the
// country view for the chooser, the chooser for the main view with the
// keyboard on the Exit node row, or where the flyout opens when that row
// is gone. A chosen node returns to the main view once the service's
// change ends without a problem, and so does Tailscale leaving the
// running state, which ends every choice. The Exit nodes view and the
// main view open at their top. The card keeps the height it reached while
// the chooser shows, so a search or a country never moves the footer
// under the pointer (design VGS-1923 § 4). The footer holds Open admin
// console and Tailscale settings, which opens this plugin's System
// Settings section and closes the flyout, in every view.
Item {
    id: root

    property var shell: null
    property var payload: ({})
    // Whether the chooser shows in place of the main view.
    property bool choosing: false
    // `main`, `exit-nodes` or `country`.
    readonly property var chooser: chooserBlock.item
    readonly property string view: !choosing ? "main" : chooser !== null && chooser.country !== "" ? "country" : "exit-nodes"
    readonly property bool main: view === "main"
    // The tallest the card stood since the chooser opened, 0 in the main
    // view, which fits its content.
    property real heldHeight: 0
    // The header switch while it can be used, else where the body opens.
    readonly property Item initialFocus: connectSwitch.control !== null && connectSwitch.control.enabled && body.lockReason === "" ? connectSwitch.control : body.initialFocus

    implicitWidth: Theme.size.panel.lg
    implicitHeight: Math.max(layout.cappedHeight, heldHeight)

    // Hosts own Escape (design-system.md § Keyboard): it closes the flyout
    // from the main view, and leaves the chooser's views first.
    Keys.onEscapePressed: event => {
        if (root.main) {
            event.accepted = false;
            return;
        }
        root.back();
        event.accepted = true;
    }

    function open(payloadJson) {
        payload = payloadJson ? JSON.parse(payloadJson) : {};
        leaveChooser();
        body.open();
    }
    function close() {
        leaveChooser();
        body.close();
    }
    function leaveChooser() {
        choosing = false;
        heldHeight = 0;
        if (chooser !== null) chooser.country = "";
        search.text = "";
    }

    function openSettings() {
        const reply = shell.surfaces.summon("pane", "{}");
        if (reply !== "ok") console.warn("tailscale panel: pane " + reply);
        else shell.surfaces.hide("panel");
    }

    // The search field, in the header, takes the keyboard, and the view
    // starts at its top, where Recommended is: the body scrolls to reveal
    // the item that holds the keyboard, and the Exit node row held it while
    // the view changed, already hidden. A reveal of the field, outside the
    // body, scrolls nothing after that.
    function showExitNodes() {
        body.localProblem = "";
        search.text = "";
        heldHeight = layout.cappedHeight;
        choosing = true;
        search.forceActiveFocus(Qt.OtherFocusReason);
        layout.scrollArea.contentY = 0;
        body.suggest();
    }
    function back() {
        if (view === "country") chooser.closeCountry();
        else showMain();
    }
    function showMain() {
        if (root.main) return;
        leaveChooser();
        layout.scrollArea.contentY = 0;
        Qt.callLater(() => { if (root.main && !body.focusExitRow()) root.initialFocus.forceActiveFocus(Qt.TabFocusReason); });
    }

    Surface {
        objectName: "tailscale-container"
        anchors.fill: parent
    }

    Pane {
        id: layout
        anchors.fill: parent
        container: "panel"
        // The chooser lays out at the held card's height, the footer on
        // its bottom edge.
        fitToContent: root.main
        maximumHeight: Theme.size.panel.maxHeight
        onCappedHeightChanged: if (!root.main) root.heldHeight = Math.max(root.heldHeight, cappedHeight)
        title: root.main ? "Tailscale" : ""
        titleContent: [
            Row {
                visible: !root.main
                spacing: Theme.control.gap

                IconButton {
                    objectName: "tailscale-back"
                    anchors.verticalCenter: parent.verticalCenter
                    iconName: "chevron-left"
                    label: "Back"
                    onClicked: root.back()
                }
                Label {
                    objectName: "tailscale-view-title"
                    anchors.verticalCenter: parent.verticalCenter
                    role: "h3"
                    text: root.view === "country" ? root.chooser.countryName : "Exit nodes"
                }
            }
        ]
        subtitle: [
            Label {
                objectName: "tailscale-state"
                width: layout.headerWidth
                visible: root.main && body.tailscale.state !== "unavailable" && body.tailscale.state !== "checking"
                role: "body"
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: body.tailscale.tone === "warning" ? Theme.color.warning : Theme.text.body.color
                text: body.tailscale.text
            }
        ]
        // While the service is off the switch shows locked, its unlock
        // mark the Enable step.
        switches: [
            PaneSwitch {
                id: connectSwitch
                objectName: "tailscale-switch"
                name: "Tailscale"
                shown: root.main && (body.switchable || body.tailscale.state === "service-off")
                checked: body.tailscale.state === "running" || body.tailscale.state === "starting"
                enabled: !body.busy
                disabledReason: body.lockReason
                unlock: body.unlock
                onToggled: checked => body.request(checked ? "connect" : "disconnect", "")
            }
        ]

        // The header slot counts every child it holds, shown or not, so
        // the field's holder takes no height outside the chooser.
        header: [
            Item {
                width: layout.headerWidth
                implicitWidth: 0
                height: root.view === "exit-nodes" ? search.implicitHeight : 0

                TextField {
                    id: search
                    variant: "search"
                    objectName: "tailscale-exit-search-field"
                    width: parent.width
                    visible: root.view === "exit-nodes"
                    leadingIcon: "search"
                    placeholderText: "Search countries, cities and devices"
                    Keys.onDownPressed: if (root.chooser !== null) root.chooser.focusFirst()
                }
            }
        ]

        footer: [
            Row {
                spacing: Theme.stack.inline

                Button {
                    objectName: "tailscale-admin-console"
                    text: "Open the Tailscale website"
                    variant: "tertiary"
                    iconName: "external-link"
                    onClicked: body.request("admin-console", "")
                }
                Button {
                    objectName: "tailscale-settings"
                    text: "Tailscale settings"
                    variant: "tertiary"
                    iconName: "settings"
                    onClicked: root.openSettings()
                }
            }
        ]

        Spinner {
            objectName: "tailscale-loading"
            visible: root.main && body.tailscale.state === "checking"
            description: "Checking Tailscale"
            Tooltip { text: parent.description }
        }
        TailscaleBody {
            id: body
            width: layout.contentWidth
            visible: root.main
            shell: root.shell
            promptPane: layout
            onExitNodesRequested: root.showExitNodes()
            onExitChosen: root.showMain()
            onConnectedChanged: if (!connected) root.showMain()
        }
        // Build the hidden chooser after the main view's first frame.
        FirstView {
            width: layout.contentWidth
            FirstView.Block {
                id: chooserBlock
                visible: root.choosing
                ExitNodes {
                    objectName: "tailscale-exit-nodes"
                    tailscale: body.tailscale
                    exitNodes: body.exitNodes
                    searchField: search
                    pending: body.busy ? body.pendingExit : null
                    disabledReason: body.lockReason
                    problem: body.problemText
                    onChose: id => body.chooseExit(id)
                }
            }
        }
    }
}
