import QtQuick
import Quickshell
import qs.Commons
import qs.Ui
import "PrintersLogic.js" as Logic

// One printer's page: what it does now, the actions of its menu in the
// list, its waiting jobs and its settings, which are the defaults of
// everyone on this computer. The pane makes every change.
Column {
    id: root

    // The printer's row of the list, PrintersLogic.printerRows's, the
    // `printers` status's `settings`, and whether the service asks the
    // printers now whether they are there.
    required property var row
    property bool asking: false
    property var settings: ({ name: "", state: "idle", list: [] })
    property string busyReason: ""
    readonly property var printer: row.printer
    readonly property string settingsState: settings.name === printer.name ? settings.state : "idle"

    signal backRequested()
    signal chose(string entry)
    signal retryRequested()
    signal cancelRequested(string job)
    signal optionRequested(string option, string value)

    function takeFocus() { title.back.forceActiveFocus(Qt.TabFocusReason); }

    spacing: Theme.stack.group

    ViewTitle {
        id: title
        width: parent.width
        text: root.printer.title
        onBackRequested: root.backRequested()
    }
    Label {
        objectName: "printers-state"
        width: parent.width
        visible: root.row.tone === ""
        role: "hint"
        text: root.row.state
    }
    // A printer that does not answer offers the question again; one that is
    // stopped offers Resume among its actions.
    Callout {
        objectName: "printers-attention"
        width: parent.width
        visible: root.row.tone !== ""
        tone: root.row.tone === "danger" ? "danger" : "warning"
        plain: true
        text: root.row.state + (root.asking && !root.row.resume ? ". Checking again." : "")
        links: root.row.resume ? [] : ["Try again"]
        onActionActivated: root.retryRequested()
    }
    RowActions {
        width: parent.width
        gap: Theme.control.gap

        Repeater {
            model: ScriptModel { values: Logic.printerMenu(root.row); objectProp: "key" }
            Button {
                required property var modelData
                text: modelData.text
                iconName: modelData.iconName
                variant: "secondary"
                disabledReason: root.busyReason
                onClicked: root.chose(modelData.key)
            }
        }
    }
    Section {
        title: "Waiting jobs"

        EmptyState {
            width: parent.width
            visible: root.printer.jobs.length === 0
            placement: "top"
            text: "No waiting jobs"
        }
        Repeater {
            model: ScriptModel { values: root.printer.jobs; objectProp: "id" }
            ContentRow {
                required property var modelData
                width: parent.width
                iconName: "file-text"
                text: Logic.jobTitle(modelData)
                secondary: Logic.jobDetail(modelData)
                actions: [{ key: "cancel", text: "Cancel job", disabledReason: root.busyReason }]
                onActionTriggered: root.cancelRequested(String(modelData.id))
            }
        }
    }
    Section {
        title: "Settings"
        description: "For everyone on this computer. An app's own print choices come first."
        visible: root.settingsState === "read" && root.settings.list.length > 0

        Repeater {
            // Keyed by name alone, so a read that brings a new value keeps
            // the control and its keyboard focus.
            model: ScriptModel { values: root.settingsState === "read" ? root.settings.list.map(setting => setting.option) : [] }
            Field {
                id: field
                required property var modelData
                readonly property var setting: root.settings.list.find(entry => entry.option === modelData) || ({ label: "", value: "", choices: [] })
                readonly property int saved: setting.choices.findIndex(choice => choice.value === setting.value)
                width: parent.width
                inline: true
                label: setting.label

                Select {
                    objectName: "printers-" + field.modelData
                    model: field.setting.choices
                    textRole: "text"
                    currentIndex: field.saved
                    placeholderText: "Other"
                    disabledReason: root.busyReason
                    // The control keeps the value CUPS holds until a read
                    // brings the new one, so a refused prompt changes
                    // nothing here. Select assigns currentIndex when an
                    // entry is chosen, which ends the binding.
                    onActivated: index => {
                        currentIndex = Qt.binding(() => field.saved);
                        if (index !== field.saved) root.optionRequested(field.modelData, field.setting.choices[index].value);
                    }
                }
            }
        }
    }
    Label {
        width: parent.width
        visible: root.settingsState === "failed"
        role: "hint"
        text: "VGS could not read this printer's settings."
        wrapMode: Text.Wrap
    }
}
