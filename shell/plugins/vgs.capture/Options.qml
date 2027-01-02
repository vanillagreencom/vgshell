import QtQuick
import qs.Commons
import qs.Ui

// The Capture options, the plugin window's content while no app asks to
// share the screen. The mode switch picks what to capture, the tiles pick
// its target, and one primary action runs it; a few options follow, and
// Settings holds the rest. Every action, including a setting change, goes
// through the service's IPC.
Item {
    id: root
    property var shell: null
    property bool awaitingActivation: false
    property Item initialFocus: awaitingActivation ? null : primaryAction
    property string problem: ""
    property var failedSave: null
    readonly property string mode: modes[modeSwitch.currentIndex]
    // Each mode's own target, kept while the window is open.
    property int screenshotTargetIndex: 0
    property int recordTargetIndex: 0
    readonly property var capture: shell === null || shell.status.values.capture === undefined ? ({ phase: "idle", available: {} }) : shell.status.values.capture
    readonly property bool recording: capture.phase === "recording" || capture.phase === "stopping"
    readonly property var values: shell === null ? ({}) : shell.status.values
    readonly property var languagesRow: shell === null ? null : shell.status.rows.find(row => row.key === "languages") || null
    readonly property bool languagesOffered: languagesRow !== null && languagesRow.action !== null && languagesRow.action.offered
    readonly property var modes: ["Screenshot", "Record", "Text"]
    // Each option here names its setting and its choices as the Settings
    // page does, from the manifest's schema entry.
    readonly property var schema: shell === null ? ({}) : shell.manifest.schema
    readonly property var processingChoices: choices("processing")
    // The usual delays, and the kept one when it is none of them. The
    // manifest gives `delay` no schema entry: the choice made here is kept
    // for the next open, and Settings draws no field for it.
    readonly property var delayChoices: {
        const current = setting("delay", 0);
        const seconds = [0, 3, 5, 10];
        if (seconds.indexOf(current) < 0) seconds.push(current);
        seconds.sort((a, b) => a - b);
        return seconds.map(value => ({ label: value === 0 ? "None" : value + " seconds", value: value }));
    }
    readonly property var audioChoices: choices("audio")
    // The language presets, and the saved value when Settings set codes no
    // preset names, such as deu+fra, so the select shows it.
    readonly property var languageChoices: {
        const presets = shell === null ? [] : schema.ocrLanguages.presets;
        const current = setting("ocrLanguages", "");
        return current === "" || presets.some(preset => preset.value === current) ? presets : presets.concat([{ label: current, value: current }]);
    }
    readonly property var qualityChoices: choices("quality")
    // Every target stays choosable and pressable while a tool it needs is
    // missing: the press reaches the service, which offers the install
    // notice, and the window says why the action did not start.
    readonly property var screenshotTargets: [
        { text: "Area", icon: "scan", action: "screenshot-area" },
        { text: "Window", icon: "app-window", action: "screenshot-window" },
        { text: "Display", icon: "monitor", action: "screenshot-display" },
        { text: "All", icon: "monitor-check", action: "screenshot-all" }
    ]
    readonly property var recordTargets: [
        { text: "Area", icon: "scan", action: "record" },
        { text: "Window", icon: "app-window", action: "record-window" },
        { text: "Display", icon: "monitor", action: "record-display" },
        { text: "Ask me", icon: "screen-share", action: "record-portal" }
    ]
    readonly property var currentTargets: mode === "Screenshot" ? screenshotTargets : mode === "Record" ? recordTargets : []
    readonly property int currentTargetIndex: mode === "Record" ? recordTargetIndex : screenshotTargetIndex
    readonly property var currentTarget: currentTargets.length === 0 ? null : currentTargets[currentTargetIndex]
    // The action the primary button hands the service.
    readonly property string primaryActionName: recording ? "record" : mode === "Text" ? "text" : currentTarget === null ? "" : currentTarget.action
    readonly property string primaryText: recording ? "Stop recording" : mode === "Screenshot" ? "Take screenshot" : mode === "Record" ? "Start recording" : "Copy text"
    readonly property string primaryIcon: recording ? "circle-stop" : mode === "Screenshot" ? "camera" : mode === "Record" ? "video" : "scan-text"

    function open(payloadJson) {
        problem = "";
        failedSave = null;
        if (shell !== null) {
            awaitingActivation = !Window.active && shell.requirements.missing.includes("tesseract");
            shell.ipc.call("probe", "");
        }
    }
    // Qt can assign item focus before the toplevel has the keyboard.
    // On the missing-OCR path, hand off initial focus once the window is active.
    // https://doc.qt.io/qt-6/qml-qtquick-window.html#active-attached-prop
    Window.onActiveChanged: {
        if (!awaitingActivation || !Window.active) return;
        awaitingActivation = false;
        primaryAction.forceActiveFocus(Qt.OtherFocusReason);
    }
    function close() {}
    function invoke(name) {
        const reply = shell.ipc.call(name, "");
        failedSave = null;
        const missing = /^refused: capture=missing ([a-z0-9-]+(?:,[a-z0-9-]+)*)$/.exec(reply);
        if (missing) {
            const names = missing[1].split(",");
            const purpose = mode === "Text" ? "copy text from the screen" : mode === "Record" ? "record the screen" : "take a screenshot";
            problem = "To " + purpose + ", Capture needs " + names.join(" and ") + ". Choose Install in the notice.";
        } else if (reply === "ok") problem = "";
        else if (reply === "refused: capture=busy") problem = "Capture is busy. Wait for it to finish.";
        else if (reply === "refused: capture=output-unavailable") problem = "The display is unavailable. Choose another display and try again.";
        else if (reply === "refused: capture=worker-unavailable") problem = "VGS could not start the capture tool. Try again.";
        else problem = "VGS could not start the capture. It could not tell why. Try again.";
        if (reply === "ok") shell.surfaces.hide("window");
        return reply;
    }
    function installLanguages() { return shell.status.act("languages"); }
    function fieldLabel(key) { return schema[key] === undefined ? "" : schema[key].label; }
    function choices(key) { return schema[key] === undefined ? [] : schema[key].options; }
    function setting(key, fallback) { return shell === null || shell.settings[key] === undefined ? fallback : shell.settings[key]; }
    function choiceIndex(choices, value) { return choices.findIndex(choice => choice.value === value); }
    function save(key, value) {
        const reply = shell.ipc.call("setting", JSON.stringify({ key: key, value: value }));
        problem = "";
        failedSave = Reply.saveRefusal(key, reply);
        return reply;
    }
    function openSettingsFile() {
        const save = failedSave;
        if (!save?.action) return;
        Reply.openSettingsFile(shell.surfaces, save, result => {
            if (root.failedSave === save) root.failedSave = result;
        });
    }
    function chooseTarget(index) {
        if (mode === "Record") recordTargetIndex = index;
        else screenshotTargetIndex = index;
        targetTiles.currentIndex = Qt.binding(() => root.currentTargetIndex);
    }

    implicitWidth: Theme.size.panel.lg
    implicitHeight: layout.implicitHeight
    Pane {
        id: layout
        anchors.fill: parent
        container: "window"
        title: "Capture"
        Column {
            width: layout.contentWidth
            spacing: Theme.stack.section

            Tabs {
                id: modeSwitch
                width: parent.width
                model: root.modes
                currentIndex: 0
            }

            Column {
                width: parent.width
                spacing: Theme.stack.group
                TileGroup {
                    id: targetTiles
                    width: parent.width
                    visible: root.mode !== "Text"
                    enabled: !root.recording
                    model: root.currentTargets
                    currentIndex: root.currentTargetIndex
                    onActivated: index => root.chooseTarget(index)
                }
                Label {
                    width: parent.width
                    visible: root.mode === "Text"
                    role: "hint"
                    wrapMode: Text.Wrap
                    text: "Drag over an area to copy its text to the clipboard."
                }
                Button {
                    id: primaryAction
                    width: parent.width
                    size: "lg"
                    variant: root.recording ? "danger" : "primary"
                    text: root.primaryText
                    iconName: root.primaryIcon
                    enabled: root.capture.phase !== "stopping"
                    onClicked: root.invoke(root.primaryActionName)
                }
                LinkText {
                    objectName: "capture-problem"
                    width: parent.width
                    visible: text !== ""
                    role: "hint"
                    wrapMode: Text.Wrap
                    text: root.failedSave === null ? root.problem : root.failedSave.message + (root.failedSave.action ? " " + root.failedSave.action : "")
                    link: root.failedSave?.action || ""
                    onActivated: root.openSettingsFile()
                }
            }

            Column {
                id: persistentOptions
                width: parent.width
                spacing: Theme.stack.row
                SectionHeader { text: "Saved options" }

                Column {
                    width: parent.width
                    spacing: Theme.stack.row
                    visible: root.mode === "Screenshot"
                    FormRow {
                        width: parent.width
                        label: root.fieldLabel("processing")
                        Select {
                            model: root.processingChoices
                            textRole: "label"
                            currentIndex: root.choiceIndex(root.processingChoices, root.setting("processing", "save-copy"))
                            onActivated: index => root.save("processing", root.processingChoices[index].value)
                        }
                    }
                    FormRow {
                        width: parent.width
                        label: "Delay"
                        Select {
                            model: root.delayChoices
                            textRole: "label"
                            currentIndex: root.choiceIndex(root.delayChoices, root.setting("delay", 0))
                            onActivated: index => {
                                root.save("delay", root.delayChoices[index].value);
                            }
                        }
                    }
                    FormRow {
                        width: parent.width
                        label: root.fieldLabel("cursor")
                        Switch {
                            checked: root.setting("cursor", false)
                            onClicked: { root.save("cursor", checked); checked = Qt.binding(() => root.setting("cursor", false)); }
                        }
                    }
                }

                // Build the other modes' fields on selection. The synchronous
                // load puts their controls in the tab order with the new mode.
                // https://doc.qt.io/qt-6/qml-qtquick-loader.html
                Loader {
                    width: parent.width
                    active: root.mode === "Record"
                    visible: active
                    sourceComponent: persistentOptions.recordOptions
                }

                Loader {
                    width: parent.width
                    active: root.mode === "Text"
                    visible: active
                    sourceComponent: persistentOptions.textOptions
                }

                readonly property Component recordOptions: Column {
                    spacing: Theme.stack.row
                    FormRow {
                        width: parent.width
                        label: root.fieldLabel("audio")
                        Select {
                            model: root.audioChoices
                            textRole: "label"
                            currentIndex: root.choiceIndex(root.audioChoices, root.setting("audio", "desktop"))
                            onActivated: index => root.save("audio", root.audioChoices[index].value)
                        }
                    }
                    FormRow {
                        width: parent.width
                        label: root.fieldLabel("quality")
                        Select {
                            model: root.qualityChoices
                            textRole: "label"
                            currentIndex: root.choiceIndex(root.qualityChoices, root.setting("quality", "very_high"))
                            onActivated: index => root.save("quality", root.qualityChoices[index].value)
                        }
                    }
                    FormRow {
                        width: parent.width
                        label: root.fieldLabel("recordCursor")
                        Switch {
                            checked: root.setting("recordCursor", false)
                            onClicked: { root.save("recordCursor", checked); checked = Qt.binding(() => root.setting("recordCursor", false)); }
                        }
                    }
                    FormRow {
                        width: parent.width
                        label: root.fieldLabel("webcam")
                        Switch {
                            checked: root.setting("webcam", false)
                            onClicked: { root.save("webcam", checked); checked = Qt.binding(() => root.setting("webcam", false)); }
                        }
                    }
                }

                readonly property Component textOptions: Column {
                    spacing: Theme.stack.row
                    FormRow {
                        width: parent.width
                        label: root.fieldLabel("ocrLanguages")
                        Select {
                            model: root.languageChoices
                            textRole: "label"
                            currentIndex: root.choiceIndex(root.languageChoices, root.setting("ocrLanguages", ""))
                            onActivated: index => root.save("ocrLanguages", root.languageChoices[index].value)
                        }
                    }
                    Label {
                        width: parent.width
                        visible: text !== "" && (root.languagesOffered || root.values.languages.tone !== "info")
                        role: "hint"
                        wrapMode: Text.Wrap
                        text: root.values.languages === undefined ? "" : root.values.languages.text
                    }
                    RowAction {
                        visible: root.languagesOffered
                        text: visible ? root.languagesRow.action.label : ""
                        onClicked: root.installLanguages()
                    }
                }

                Column {
                    width: parent.width
                    // One blank body line above the closing line, this
                    // column's row gap included.
                    topPadding: Theme.stack.titleSpace - parent.spacing
                    LinkText {
                        width: parent.width
                        role: "hint"
                        wrapMode: Text.Wrap
                        onPageActivated: (page, tab) => root.shell.surfaces.openPage(page, tab)
                        text: "[Capture settings](page:vgs.capture/Settings)"
                    }
                }
            }
        }
    }
}
