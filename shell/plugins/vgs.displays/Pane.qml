import QtQuick
import Quickshell
import qs.Commons
import qs.Ui
import "DisplaysLogic.js" as Logic

// System → Displays: one row per display with its brightness or what keeps
// it from being ready; under a display the helper could not place,
// the screen it shows on, picked from the
// outputs Hyprland reads, and Identify, which shows each screen's name and
// flashes that display; Change brightness together; the saved
// choices, each with Forget; and, while a
// step is needed, the access entries that need one (`accessNeeded`), each
// as one line with its action while offered, or Install for a missing
// tool. The holder draws the title, the inset and the scrolling. It draws
// the status the service publishes and asks the service, or the core
// through `status.act` or `requirements.offer`, for every change; it runs
// nothing itself. Each access entry's tone and offered
// action come from the core's status rows (`status.rows`). Tab starts on
// the arrangement canvas and then moves through the controls in reading
// order; the arrows move the canvas selection, a slider and a closed
// Select.
FocusScope {
    id: root

    property var shell: null
    property bool opened: false
    property var trialDialogIpc: null
    readonly property var values: shell === null ? ({}) : shell.status.values
    readonly property var list: values.displays === undefined ? ({ state: "pending", items: [] }) : values.displays
    readonly property var assignments: values.assignments === undefined ? ({ entries: [], error: null }) : values.assignments
    readonly property var savedChoices: assignments.entries.filter(e => e.state === "stale" || e.state === "applied")
    readonly property var reportedOutputs: shell === null ? null : shell.monitors.outputs
    readonly property bool outputsFailed: shell !== null && shell.monitors.outputsFailed
    readonly property var outputs: reportedOutputs || []
    readonly property var outputRules: shell === null ? ({}) : (shell.settings.outputs || ({}))
    property var outputDraft: ({})
    property string selectedOutput: outputs.length > 0 ? outputs[0].identifier : ""
    readonly property var selected: Logic.outputByIdentifier(outputs, selectedOutput)
    readonly property var selectedRule: selected === null ? null : Logic.effectiveRule(selected, outputRules[selected.name] || outputRules[selectedOutput], outputDraft[selected.name] || outputDraft[selectedOutput])
    readonly property bool selectedOn: selectedRule !== null && selectedRule.disabled !== true
    readonly property bool selectedMirrors: selectedRule !== null && selectedRule.mirror !== undefined
    // Why the selected display may not be turned off, Logic.offBlock's key.
    readonly property string offBlock: selected === null ? "" : Logic.offBlock(outputs, outputRules, outputDraft, selectedOutput)
    readonly property var mirrorChoices: selected === null ? [] : Logic.mirrorChoices(outputs, outputRules, outputDraft, selectedOutput)
    // What the selected display's panel takes, null while unread. The pane
    // holds the panel reading while it is built.
    readonly property var support: shell === null ? null : shell.monitors.support
    readonly property var selectedPanel: selected === null ? null : Logic.panelOf(support, selected)
    property var releaseSupport: null
    // A partial panel reading cannot rule out VRR on a newly connected output.
    readonly property bool vrrUnknown: outputsFailed || (shell !== null && shell.monitors.supportFailed)
        || (support !== null && outputs.some(output => !output.disabled && output.mirrorOf === null && Logic.panelOf(support, output) === null))
    readonly property bool hasVrr: Logic.hasVrrPanel(support)
    readonly property bool vrrShown: shell !== null && (hasVrr || vrrUnknown)
    readonly property var vrrChoices: shell === null ? [] : shell.manifest.schema.vrr.presets
    readonly property int vrr: shell === null ? 0 : shell.settings.vrr
    property string vrrProblem: ""
    readonly property string primaryOutput: shell === null ? "" : shell.settings.primaryOutput
    readonly property var primaryChoices: values.primaryOutputs || [{ label: "Automatic", value: "automatic" }]
    readonly property int primaryIndex: primaryOutput === "" && primaryChoices.length > 0 ? 0 : primaryChoices.findIndex(choice => choice.value === primaryOutput)
    property string primaryProblem: ""
    readonly property var selectedColour: selectedRule === null ? null : Logic.colourOf(selected, selectedRule)
    readonly property var colourRows: selectedColour === null ? ({ mode: false, depth: false, hdr: false }) : Logic.colourRows(selectedRule, selectedPanel, selectedColour)
    readonly property var displayChoices: Logic.outputChoices(outputs)
    readonly property bool multipleDisplays: displayChoices.length > 1
    readonly property bool outputDirty: Object.keys(Logic.dirtyRules(outputDraft, outputRules)).length > 0
    readonly property var trialState: shell === null ? ({ phase: "idle", token: "", deadline: 0, failure: "" }) : shell.monitors.trialState
    readonly property bool trialHolding: trialState.phase === "holding" || trialState.phase === "keeping"
    property int nowSeconds: Math.floor(Date.now() / 1000)
    readonly property var screenChoices: Logic.screenChoices(list.items, outputs)
    // The access entries that need a step, as the core's status rows give
    // them.
    readonly property var accessRows: shell === null ? [] : shell.status.rows.filter(r => Logic.ACCESS_KEYS.indexOf(r.key) !== -1 && r.report === "reported" && Logic.accessNeeded(r.value))
    // The refusal the last step was answered with, "" for none.
    property string problem: ""
    readonly property Item initialFocus: arrangement
    readonly property Item footer: SaveBar {
        parent: null
        width: parent === null ? 0 : parent.width
        dirty: root.outputDirty && root.trialState.phase !== "holding"
        onShownChanged: if (!shown && activeFocus) root.initialFocus.forceActiveFocus(Qt.TabFocusReason)
        onSave: root.applyOutputDraft()
        onDiscard: root.outputDraft = ({})
    }

    onShellChanged: {
        if (shell !== null && releaseSupport === null) releaseSupport = shell.monitors.wantSupport();
        syncTrialDialog();
    }
    Component.onDestruction: {
        releaseTrialDialog();
        if (releaseSupport !== null) releaseSupport();
    }

    function open(payloadJson) {
        opened = true;
        problem = "";
        syncTrialDialog();
    }
    function close() {
        opened = false;
        releaseTrialDialog();
    }

    // The service hides its passive prompt only while this pane has a
    // mapped modal. Each pane releases its one hold before unloading.
    function syncTrialDialog() {
        const ipc = shell === null ? null : shell.ipc;
        const wanted = opened && trialDialog.shown && trialDialog.visible;
        if (trialDialogIpc !== null && (!wanted || trialDialogIpc !== ipc)) releaseTrialDialog();
        if (!wanted || ipc === null || trialDialogIpc !== null) return;
        const reply = ipc.call("trial-dialog", "opened");
        if (reply === "ok") trialDialogIpc = ipc;
        else console.warn("displays pane: trial dialog " + reply);
    }

    function releaseTrialDialog() {
        if (trialDialogIpc === null) return;
        const ipc = trialDialogIpc;
        trialDialogIpc = null;
        const reply = ipc.call("trial-dialog", "closed");
        if (reply !== "ok") console.warn("displays pane: trial dialog " + reply);
    }

    function answered(reply) {
        problem = Logic.replyText(reply);
        if (reply !== "ok") console.warn("displays pane: " + reply);
        return reply;
    }

    // Put DEVICE on the output OUTPUT names, "" to forget its choice;
    // answers the service's reply.
    function assign(device, output) { return answered(shell.ipc.call("assign", JSON.stringify({ device: device, output: output }))); }
    function identify(id) { return answered(shell.ipc.call("identify", id)); }
    function identifyAll() { return answered(shell.ipc.call("identify", "")); }
    // The step access ROW offers, { label }, else null: the entry's action
    // while the core offers it, else Install while the row reads its tool
    // missing, the plugin's own offer of that requirement.
    function accessStep(row) {
        if (row.action !== null && row.action.offered) return { label: row.action.label };
        return Logic.toolCommand(row.key) !== "" && row.value.tone === "warning" ? { label: "Install" } : null;
    }
    function runAction(key) {
        const command = Logic.toolCommand(key);
        if (command === "") return answered(shell.status.act(key));
        const reply = shell.requirements.offer([command]);
        return answered(reply === "satisfied" ? "ok" : reply);
    }
    function setVrr(value) {
        const reply = shell.configure.set("vrr", value);
        vrrProblem = Reply.line(reply);
        if (reply !== "ok") console.warn("displays pane: vrr " + reply);
        return reply;
    }

    function setPrimaryOutput(value) {
        const reply = shell.configure.set("primaryOutput", value);
        primaryProblem = Reply.line(reply);
        if (reply !== "ok") console.warn("displays pane: primaryOutput " + reply);
        return reply;
    }

    function setOutputDraft(patch) {
        outputDraft = Logic.withOutputDraft(outputs, outputRules, outputDraft, selectedOutput, patch);
    }

    function offBlockText(key) {
        if (key === "only-on") return "This is the only display that is on.";
        if (key === "mirrored") return "Another display mirrors this one.";
        return "";
    }

    function applyOutputDraft() {
        const rules = Logic.dirtyRules(outputDraft, outputRules);
        const reply = shell.monitors.trial(rules, outputRules);
        problem = Logic.replyText(reply);
        if (reply !== "ok") console.warn("displays pane: monitors trial " + reply);
    }

    function keepTrial() {
        const reply = shell.monitors.keep(trialState.token, result => {
            if (!result.ok) {
                problem = Logic.replyText(result.error);
                console.warn("displays pane: monitors keep " + result.error);
                return;
            }
            const write = shell.configure.set("outputs", result.rules);
            problem = Reply.line(write);
            if (write === "ok") outputDraft = ({});
            else console.warn("displays pane: outputs " + write);
        });
        if (reply !== "pending") {
            problem = Logic.replyText(reply);
            console.warn("displays pane: monitors keep " + reply);
        }
    }

    function revertTrial() {
        const reply = shell.monitors.revert(trialState.token);
        problem = Logic.replyText(reply);
        if (reply === "ok") outputDraft = ({});
        else console.warn("displays pane: monitors revert " + reply);
    }

    Keys.onReturnPressed: event => {
        if (trialState.phase === "holding") {
            keepTrial();
            event.accepted = true;
        }
    }
    Keys.onEnterPressed: event => {
        if (trialState.phase === "holding") {
            keepTrial();
            event.accepted = true;
        }
    }
    Keys.onEscapePressed: event => {
        if (trialState.phase === "holding") {
            revertTrial();
            event.accepted = true;
        }
    }

    implicitWidth: Theme.size.window.width
    implicitHeight: content.implicitHeight
    focus: true

    ModalDialog {
        id: trialDialog
        shown: root.opened && root.trialState.phase === "holding"
        onVisibleChanged: root.syncTrialDialog()
        title: "Keep these display settings?"
        message: Logic.countdownDetail(root.trialState.deadline - root.nowSeconds)
        actions: [{ label: "Keep", role: "accept" }, { label: "Revert", role: "cancel" }]
        onAccepted: root.keepTrial()
        onRejected: root.revertTrial()
    }

    component DisplaySetting: SettingField {
        width: parent === null ? 0 : parent.width
        spec: root.shell === null ? ({}) : root.shell.manifest.schema[key]
        value: root.shell === null ? undefined : root.shell.settings[key]
        onApply: value => root.answered(root.shell.configure.set(key, value))
    }

    // Each optional row builds on its first show and stays in the pane.
    // A Loader is a focus scope, but the row's controls keep the Tab stops.
    // The column reads the loaded FormRow's ink through the Loader.
    component DisplayOption: Loader {
        property bool shown: false
        property bool built: false
        readonly property bool keyValueRow: item !== null && item.keyValueRow === true

        width: parent.width
        visible: shown
        active: shown || built
        onLoaded: built = true
    }

    // The display rows and the sections that fill the window build before
    // the pane's first frame; the rest build behind it.
    FirstView {
        id: content
        width: root.width
        spacing: Theme.stack.section
        // The room stays unknown until `shell` arrives, then is the window's
        // height, as FirstView's own `cap` reads it. In a shown window the
        // pane completes before the core assigns `shell`, and its
        // display section is then shorter than the window, so a first view
        // measured there builds the saved choices, and once the displays
        // list lands, every brightness row above it, all before the first
        // frame and below it.
        cap: root.shell === null ? Infinity : Window.window !== null && Window.window.height > 0 ? Window.window.height : Infinity

        Column {
            width: parent.width
            spacing: Theme.stack.group

            Arrangement {
                id: arrangement
                width: parent.width
                outputs: root.outputs
                savedRules: root.outputRules
                draftRules: root.outputDraft
                selected: root.selectedOutput
                locked: root.trialHolding
                onSelectedChangedByUser: identifier => root.selectedOutput = identifier
                onMoved: rules => root.outputDraft = rules
                onIdentify: identifier => root.identifyAll()
            }

            GroupList {
                rowStyle: "settings"
                FormRow {
                    width: parent.width
                    visible: root.outputsFailed || root.multipleDisplays
                    label: "Primary display"
                    info: root.shell === null ? "" : root.shell.manifest.schema.primaryOutput.info
                    warning: root.primaryProblem || (root.outputsFailed ? Logic.outputReadProblem(true) : "")
                    warningTone: root.primaryProblem === "" ? "muted" : "danger"

                    Select {
                        model: root.primaryChoices
                        textRole: "label"
                        currentIndex: root.primaryIndex
                        placeholderText: root.primaryOutput === "" ? "Automatic" : root.primaryOutput + " (unavailable)"
                        disabledReason: root.trialState.phase !== "idle" || root.outputDirty ? "Save or discard your changes first." : ""
                        Accessible.name: "Primary display"
                        onActivated: index => root.setPrimaryOutput(index === 0 ? "" : root.primaryChoices[index].value)
                    }
                }

                // The canvas leaves out a display that mirrors, so this picks it.
                DisplayOption {
                    shown: arrangement.items.length < root.displayChoices.length
                    sourceComponent: FormRow {
                        label: "Display"

                        Select {
                            enabled: !root.trialHolding
                            model: root.displayChoices
                            textRole: "label"
                            currentIndex: Logic.indexByValue(root.displayChoices, root.selectedOutput)
                            Accessible.name: "Display"
                            onActivated: index => root.selectedOutput = root.displayChoices[index].value
                        }
                    }
                }

                FormRow {
                    width: parent.width
                    // Hyprland keeps a lone panel lit even with a saved off rule.
                    // Show its switch so the user can clear that rule before docking.
                    visible: root.outputsFailed || (root.selected !== null && (root.multipleDisplays || !root.selectedOn))
                    label: "Use this display"
                    warning: root.selectedOn ? root.offBlockText(root.offBlock) : ""
                    warningTone: "muted"

                    Switch {
                        size: "sm"
                        enabled: root.selected !== null && !root.trialHolding && (!root.selectedOn || root.offBlock === "")
                        checked: root.selectedOn
                        Accessible.name: "Use this display"
                        // The binding comes back after a toggle, so the draft
                        // is what shows.
                        onToggled: {
                            const wanted = checked;
                            checked = Qt.binding(() => root.selectedOn);
                            root.setOutputDraft(wanted ? { disabled: false } : { disabled: true, mirror: "" });
                        }
                    }
                }

                DisplayOption {
                    // Shown while it offers a display to mirror or one is chosen.
                    shown: root.selected !== null && root.selectedOn && (root.mirrorChoices.length > 1 || root.selectedMirrors)
                    sourceComponent: FormRow {
                        label: "Mirror"

                        Select {
                            enabled: !root.trialHolding
                            model: root.mirrorChoices
                            textRole: "label"
                            currentIndex: root.selectedRule === null ? 0 : Logic.mirrorIndex(root.mirrorChoices, root.selectedRule.mirror)
                            Accessible.name: "Mirror"
                            onActivated: index => {
                                root.setOutputDraft({ mirror: root.mirrorChoices[index].value });
                            }
                        }
                    }
                }

                FormRow {
                    id: resolutionRow
                    width: parent.width
                    enabled: !root.trialHolding
                    visible: root.selected !== null && root.selectedOn
                    label: "Resolution"

                    Select {
                        id: modeSelect
                        readonly property var choices: root.selected === null ? [] : Logic.modeChoices(root.selected)
                        enabled: !root.trialHolding
                        model: choices
                        textRole: "label"
                        currentIndex: root.selectedRule === null ? 0 : Logic.indexByValue(choices, Logic.modeKey(root.selectedRule.mode))
                        Accessible.name: "Resolution"
                        onActivated: index => {
                            root.setOutputDraft({ mode: choices[index].mode });
                        }
                    }
                }

                FormRow {
                    id: refreshRow
                    width: parent.width
                    enabled: !root.trialHolding
                    visible: root.selectedOn && refreshSelect.choices.length > 1
                    label: "Refresh rate"

                    Select {
                        id: refreshSelect
                        readonly property var choices: root.selectedRule === null ? [] : Logic.refreshChoices(root.selected, root.selectedRule.mode)
                        enabled: !root.trialHolding
                        model: choices
                        textRole: "label"
                        currentIndex: root.selectedRule === null ? 0 : Logic.indexByValue(choices, root.selectedRule.mode.refresh)
                        Accessible.name: "Refresh rate"
                        onActivated: index => {
                            root.setOutputDraft({ mode: choices[index].mode });
                        }
                    }
                }

                FormRow {
                    id: vrrRow
                    width: parent.width
                    visible: root.vrrShown
                    label: "Variable refresh rate"
                    warning: root.vrrProblem || (root.hasVrr ? "For every display that supports it." : root.vrrUnknown ? Logic.outputReadProblem(root.outputsFailed) : "")
                    warningTone: root.vrrProblem === "" ? "muted" : "warning"

                    Select {
                        model: root.vrrChoices
                        textRole: "label"
                        currentIndex: Logic.indexByValue(root.vrrChoices, root.vrr)
                        Accessible.name: "Variable refresh rate"
                        onActivated: index => root.setVrr(root.vrrChoices[index].value)
                    }
                }

                FormRow {
                    width: parent.width
                    visible: root.selected !== null && root.selectedOn && !root.selectedMirrors
                    label: "Scale"

                    Select {
                        id: scaleSelect
                        readonly property var choices: root.selectedRule === null ? [] : Logic.scaleChoices(root.selectedRule.mode, root.selectedRule.scale)
                        model: choices
                        textRole: "label"
                        currentIndex: root.selectedRule === null ? 0 : Logic.indexByValue(choices, root.selectedRule.scale)
                        Accessible.name: "Scale"
                        onActivated: index => {
                            root.setOutputDraft({ scale: choices[index].value });
                        }
                    }
                }

                FormRow {
                    width: parent.width
                    visible: root.selected !== null && root.selectedOn && !root.selectedMirrors
                    label: "Orientation"

                    Select {
                        model: Logic.TRANSFORMS
                        textRole: "label"
                        currentIndex: root.selectedRule === null ? 0 : Logic.indexByValue(model, root.selectedRule.transform)
                        Accessible.name: "Orientation"
                        onActivated: index => {
                            root.setOutputDraft({ transform: model[index].value });
                        }
                    }
                }

                DisplaySetting {
                    visible: root.outputsFailed || root.values.hdrDisplay === "present"
                    problem: root.outputsFailed ? Logic.outputReadProblem(true) : ""
                    key: "automaticHdr"
                }

                DisplayOption {
                    shown: root.colourRows.mode
                    sourceComponent: FormRow {
                        label: "Colour mode"

                        Select {
                            readonly property var choices: root.selectedColour === null ? [] : Logic.colourModeChoices(root.selectedPanel, root.selectedColour.cm)
                            enabled: !root.trialHolding
                            model: choices
                            textRole: "label"
                            currentIndex: root.selectedColour === null ? 0 : Logic.indexByValue(choices, root.selectedColour.cm)
                            Accessible.name: "Colour mode"
                            onActivated: index => {
                                root.setOutputDraft({ cm: choices[index].value });
                            }
                        }
                    }
                }

                Repeater {
                    model: root.colourRows.hdr ? Logic.SDR_LEVELS : []

                    FormRow {
                        id: levelRow
                        required property var modelData
                        readonly property real level: root.selectedColour === null ? 1 : root.selectedColour[modelData.key]
                        width: parent.width
                        label: modelData.label

                        // The draft is what shows once the change lands; a press
                        // that moved the level less than the float error of a
                        // snapped step saves no draft.
                        SavedSlider {
                            enabled: !root.trialHolding
                            from: Logic.SDR_FROM
                            to: Logic.SDR_TO
                            stepSize: Logic.SDR_STEP
                            shown: levelRow.level
                            tolerance: 0.0001
                            accessibleName: levelRow.modelData.label
                            formatValue: value => Logic.levelText(value)
                            onSaved: value => root.setOutputDraft({ [levelRow.modelData.key]: value })
                        }
                    }
                }

                DisplayOption {
                    shown: root.colourRows.depth
                    sourceComponent: FormRow {
                        label: "Colour depth"

                        Select {
                            enabled: !root.trialHolding
                            model: Logic.DEPTH_CHOICES
                            textRole: "label"
                            currentIndex: root.selectedColour === null ? 0 : Logic.indexByValue(model, root.selectedColour.bitdepth)
                            Accessible.name: "Colour depth"
                            onActivated: index => {
                                root.setOutputDraft({ bitdepth: model[index].value });
                            }
                        }
                    }
                }
            }

            LinkText {
                width: parent.width
                visible: root.trialState.phase === "idle" && root.selected !== null && root.shell !== null && (root.shell.monitors.overridden(root.outputRules)[root.selected.name] === true || root.shell.monitors.overridden(root.outputRules)[root.selectedOutput] === true)
                role: "hint"
                color: Theme.color.warning
                text: "This display does not use the settings that you saved here. If your " + PageReference.fileReference("Hyprland config", "hypr/hyprland.lua") + " sets this display, that file wins."
                wrapMode: Text.Wrap
                onPageActivated: (page, tab) => root.shell.surfaces.openPage(page, tab)
            }

            Timer {
                interval: 250
                running: root.trialState.phase === "holding"
                repeat: true
                onTriggered: root.nowSeconds = Math.floor(Date.now() / 1000)
            }
        }

        Column {
            width: parent.width
            spacing: Theme.stack.group

            SectionHeader {
                width: parent.width
                text: "Brightness"
            }

            GroupList {
                id: displaysColumn
                rowStyle: "settings"
                width: parent.width

                FirstView.Rows {
                    values: root.list.items
                    objectProp: "id"

                    GroupList {
                        id: entry
                        rowStyle: "settings"
                        required property var modelData
                        required property int index
                        readonly property bool unplaced: modelData.outputs.length === 0
                        width: displaysColumn.width

                        // A display's level row and its screen choice each
                        // build as one part, so a row built behind the
                        // first frame takes a step of its own for each.
                        FirstView.Block {
                        DisplayRow {
                            id: row
                            width: entry.width
                            shell: root.shell
                            display: entry.modelData
                        }
                        }

                        FirstView.Block {
                            visible: entry.unplaced
                        FormRow {
                            id: screenField
                            width: entry.width
                            label: entry.modelData.label
                            warning: "Choose which display this is"
                            warningTone: "muted"

                            Flow {
                                readonly property real firstLineHeight: screenSelect.height
                                // The list ends on the control edge, with
                                // Identify before it.
                                layoutDirection: Qt.RightToLeft
                                width: screenField.valueRoom
                                spacing: Theme.stack.inline

                                Select {
                                    id: screenSelect
                                    model: root.screenChoices
                                    textRole: "label"
                                    currentIndex: 0
                                    Accessible.name: "Display for " + entry.modelData.label
                                    onActivated: index => {
                                        const output = root.screenChoices[index].value;
                                        if (output !== "") root.assign(entry.modelData.device, output);
                                    }
                                }
                                Item {
                                    width: identifyButton.implicitWidth
                                    height: screenSelect.height
                                    RowAction {
                                        id: identifyButton
                                        text: "Identify"
                                        anchors.verticalCenter: parent.verticalCenter
                                        onClicked: root.identify(entry.modelData.id)
                                    }
                                }
                            }
                        }
                        }
                    }
                }
            }

            Label {
                width: parent.width
                visible: text !== ""
                role: "hint"
                text: Logic.listText(root.list.state, root.list.items.length)
                wrapMode: Text.Wrap
            }

            GroupList {
                rowStyle: "settings"

                Repeater {
                    model: ["brightnessStep", "keysTarget"]
                    DisplaySetting {
                        required property string modelData
                        key: modelData
                    }
                }

                LinkRow {
                    id: linkRow
                    width: parent.width
                    shell: root.shell
                    onReplied: reply => root.answered(reply)
                }
            }

            Label {
                width: parent.width
                visible: text !== ""
                role: "hint"
                color: Theme.color.danger
                text: root.problem
                wrapMode: Text.Wrap
            }
        }

        FirstView.Block {
            visible: root.savedChoices.length > 0 || root.assignments.error !== null
        Column {
            id: choicesColumn
            width: parent.width
            spacing: Theme.stack.group

            SectionHeader {
                width: parent.width
                text: "Saved display choices"
                description: root.assignments.error === null ? "" : Logic.savedChoicesText(root.assignments.error)
            }

            GroupList {
                rowStyle: "settings"
                Repeater {
                    model: ScriptModel {
                        values: root.savedChoices
                        objectProp: "device"
                    }

                    FormRow {
                        required property var modelData
                        width: choicesColumn.width
                        label: modelData.label
                        warning: modelData.state === "stale" ? "Not connected" : ""
                        warningTone: "muted"

                        Row {
                            width: parent.width
                            spacing: Theme.stack.inline

                            Label {
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - forgetButton.width - parent.spacing
                                role: "body"
                                text: modelData.output
                                elide: Text.ElideRight
                            }
                            RowAction {
                                id: forgetButton
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Forget"
                                onClicked: root.assign(modelData.device, "")
                            }
                        }
                    }
                }
            }

        }
        }

        FirstView.Block {
            visible: root.accessRows.length > 0
        Column {
            id: accessColumn
            width: parent.width
            spacing: Theme.stack.group

            SectionHeader {
                width: parent.width
                text: "Access"
            }

            GroupList {
                rowStyle: "settings"
                Repeater {
                    model: ScriptModel {
                        values: root.accessRows
                        objectProp: "key"
                    }

                    FormRow {
                        id: accessRow
                        required property var modelData
                        width: accessColumn.width
                        label: modelData.label
                        warning: modelData.value.text + (modelData.value.hint ? ". " + modelData.value.hint : "")
                        warningTone: Logic.formWarningTone(modelData.tone)

                        RowAction {
                            readonly property var step: root.accessStep(accessRow.modelData)
                            visible: step !== null
                            text: step === null ? "" : step.label
                            onClicked: root.runAction(accessRow.modelData.key)
                        }
                    }
                }
            }

        }
        }
    }
}
