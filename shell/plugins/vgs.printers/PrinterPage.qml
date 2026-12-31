import QtQuick
import Quickshell
import qs.Commons
import qs.Ui
import "PrintersLogic.js" as Logic

// One printer's page: what it does now, the actions of its menu in the
// list, its waiting jobs and its settings, which are the defaults of
// everyone on this computer, then Remove, the one action that ends it. The
// pane makes every change.
Column {
    id: root

    // The printer's row of the list, PrintersLogic.printerRows's, the
    // `printers` status's `settings` and `jobs`, the first of the row's
    // `waiting` ones, and whether the service asks the printers now whether
    // they are there.
    required property var row
    property bool asking: false
    property var settings: ({ name: "", state: "idle", list: [] })
    property var jobs: []
    property string busyReason: ""
    readonly property string settingsState: settings.name === row.key ? settings.state : "idle"
    readonly property var actions: Logic.printerMenu(row).filter(entry => entry.key !== "remove")

    signal backRequested()
    signal chose(string entry)
    signal retryRequested()
    signal cancelRequested(string job)
    signal optionRequested(string option, string value)

    function takeFocus() { KeyNavLogic.returnFocus(title.back); }

    spacing: Theme.stack.group

    ViewTitle {
        id: title
        width: parent.width
        text: root.row.text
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
        visible: root.actions.length > 0
        gap: Theme.control.gap

        Repeater {
            model: ScriptModel { values: root.actions; objectProp: "key" }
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
            visible: root.row.waiting === 0
            placement: "top"
            text: "No waiting jobs"
        }
        Repeater {
            model: ScriptModel { values: root.jobs; objectProp: "id" }
            ContentRow {
                id: job
                required property var modelData
                width: parent.width
                iconName: "file-text"
                text: Logic.jobTitle(modelData)
                secondary: Logic.jobDetail(modelData)
                trailing: [
                    RowAction {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Cancel job"
                        Accessible.name: "Cancel job " + job.text
                        disabledReason: root.busyReason
                        onClicked: root.cancelRequested(String(job.modelData.id))
                    }
                ]
            }
        }
        Label {
            objectName: "printers-more-jobs"
            width: parent.width
            visible: text !== ""
            role: "hint"
            text: Logic.moreJobs(root.row.waiting - root.jobs.length)
        }
    }
    Section {
        title: "Settings"
        description: "For everyone on this computer. An app's own print choices come first."
        visible: root.settingsState === "read" && root.settings.list.length > 0

        GroupList {
            boxed: true
            padsRows: true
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
                        // nothing here.
                        onActivated: index => {
                            if (index !== field.saved) root.optionRequested(field.modelData, field.setting.choices[index].value);
                        }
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
    Button {
        objectName: "printers-page-remove"
        text: "Remove"
        iconName: "trash"
        variant: "secondary"
        disabledReason: root.busyReason
        onClicked: root.chose("remove")
    }
}
