import QtQuick
import QtQuick.Templates as T
import Quickshell
import qs.Commons
import qs.Ui

// Power draws each idle stage in the core's order. The borrowed editors
// keep their owners' identity and seconds, including the lock snapshot.
FocusScope {
    id: root

    property var shell: null
    property string problem: ""
    readonly property var stages: shell === null ? [] : shell.idle.stages
    readonly property var editors: shell === null ? [] : shell.idleSettings.fields
    // A replacement owner can have the same time. Keep drafts only while
    // the core lends the same identity, including its manifest revision.
    readonly property var timelineStages: Object.keys(stageText).map(stage => editorOf(stage))
        .filter(field => field !== null && field.reason !== "none")
    property var editorProblems: ({})
    readonly property var schema: shell === null ? ({}) : shell.manifest.schema
    readonly property var presence: shell === null ? ({}) : shell.status.values
    readonly property var settingChoices: shell === null ? ({}) : (shell.manager.plugins.find(plugin => plugin.id === shell.manifest.id)?.settingChoices ?? ({}))
    readonly property var wakeRow: shell === null ? null : shell.status.rows.find(row => row.key === "wakeSources") || null
    readonly property var wakeBlock: wakeRow === null ? null : SetupState.block(shell.manifest.id, [wakeRow.key],
        [wakeRow], shell.status.requirements, shell.status.setupLifecycle)
    readonly property var wakeBlocker: wakeBlock === null ? null : wakeBlock[0]
    readonly property var displayWake: shell === null ? { keyPress: "unreadable", pointerMovement: "unreadable" } : shell.hyprland.displayWake
    readonly property var displayWakeRows: [
        { label: "Key press wake", state: displayWake.keyPress, path: "misc.key_press_enables_dpms" },
        { label: "Pointer movement wake", state: displayWake.pointerMovement, path: "misc.mouse_move_enables_dpms" }
    ]
    readonly property string profilesService: "org.freedesktop.UPower.PowerProfiles"
    readonly property bool profilesMissing: shell !== null && shell.requirements.missing.indexOf(profilesService) !== -1
    readonly property var diskSleep: shell === null ? null : shell.status.rows.find(row => row.key === "diskSleep" && row.report === "reported") || null
    // The schema's groups in the order their first entry appears, each with
    // its keys in key order.
    readonly property var groups: {
        const out = [];
        for (const key of Object.keys(schema)) {
            const name = schema[key].group;
            if (name === "When idle" || name === "During Stay awake" || name === "Wake") continue;
            let group = out.find(g => g.name === name);
            if (group === undefined) out.push(group = { name: name, keys: [] });
            group.keys.push(key);
        }
        return out;
    }
    readonly property var stayAwakeFields: Object.keys(schema).filter(key => schema[key].group === "During Stay awake")
    readonly property var companionKeys: ({ dim: "dimPercent", screensaver: "idleEnabled" })
    readonly property bool showWakeSources: wakeRow !== null && presence.power?.wakeAbsent !== true
    readonly property bool showWakeOnLan: schema.wakeOnLan !== undefined && shown("wakeOnLan")
    readonly property var buttons: ({ powerKeyAction: "powerKey", lidAction: "lidSwitch" })
    readonly property Item initialFocus: content

    // Each stage's row label, what it does as a verb for its own row, and
    // as a clause for a row it fires before, in the record's order. The
    // record holds no other stage (PluginLogic.IDLE_STAGES).
    readonly property var stageText: ({
        dim: { label: "Dim displays after", verb: "Dims", clause: "the displays dim" },
        screensaver: { label: "Screensaver after", verb: "Starts", clause: "the screensaver starts" },
        lock: { label: "Lock after", verb: "Locks", clause: "the screen locks" },
        displayOff: { label: "Turn displays off after", verb: "Turns off", clause: "the displays turn off" },
        sleep: { label: "Sleep after", verb: "Sleeps", clause: "the computer sleeps" }
    })

    function open(payloadJson) {}
    function close() {}

    function openHyprlandConfig() {
        const reply = shell.tui.edit("hypr/hyprland.lua");
        if (reply !== "ok") console.warn("power pane: edit " + reply);
    }

    // STAGE's entry of the core's record, or null.
    function stageRowOf(stage) {
        return stages.find(entry => entry.stage === stage) || null;
    }
    function editorOf(stage) {
        const entry = shell?.manifest.idleStages?.[stage];
        if (entry === undefined) return editors.find(field => field.stage === stage) ?? null;
        const key = entry.seconds;
        return { stage: stage, plugin: shell.manifest.id, setting: key, spec: schema[key],
            value: shell.settings[key], reason: "", immediately: 0, identity: stage };
    }

    function turnOn(field) {
        const reply = shell.manager.setEnabled(field.plugin, true);
        problem = Reply.line(reply, shell.manager.plugins);
    }

    function writeBorrowed(owner, key, value) {
        const reply = shell.manager.setSetting(owner.id, key, value);
        problem = Reply.line(reply, shell.manager.plugins);
    }

    function applyAction(key) {
        const reply = shell.status.act(key);
        problem = Reply.line(reply, shell.manager.plugins);
    }

    function beforeText(stage) {
        if (stage.before.length === 0) return "";
        const clauses = stage.before.map(name => stageText[name].clause);
        const list = clauses.length === 1 ? clauses[0] : clauses.slice(0, -1).join(", ") + " and " + clauses[clauses.length - 1];
        return stageText[stage.stage].verb + " before " + list;
    }

    function shown(key) {
        const when = schema[key].shownWhen;
        if (schema[key].hideEmpty && !(settingChoices[key]?.length > 0)) return false;
        return when === undefined || presence[when] === "present";
    }

    // A number's presets, with the stored value as one more choice when no
    // preset holds it, as the Settings page offers a custom value. A
    // boolean has none: its switch reads the value.
    function choicesOf(key) {
        const entry = schema[key];
        if (entry.type === "boolean") return [];
        if (entry.type === "enum") return entry.options.map(option => ({ label: option.label, value: option.value }));
        if (entry.optionsFrom !== undefined) return settingChoices[key] ?? [];
        const value = shell.settings[key];
        const choices = entry.presets.map(preset => ({ label: SettingValues.presetText(entry, preset), value: preset.value }));
        if (!choices.some(choice => choice.value === value)) choices.push({ label: SettingValues.presetText(entry, { value: value }), value: value });
        return choices;
    }

    function installProfiles() {
        const reply = shell.requirements.offer([profilesService]);
        problem = reply === "ok" || reply === "satisfied" ? "" : "VGS could not open the install for the power profiles service.";
        if (problem !== "") console.warn("power pane: requirements " + reply);
    }

    function allowDiskSleep() {
        const reply = shell.ipc.call("disk-sleep", "");
        problem = reply === "ok" || reply === "satisfied" ? "" : "VGS could not open the disk sleep setup.";
        if (problem !== "") console.warn("power pane: disk sleep " + reply);
    }

    function configure(key, value) {
        if (value === shell.settings[key]) return "ok";
        const reply = shell.configure.set(key, value);
        problem = Reply.line(reply, shell.manager.plugins);
        if (reply !== "ok") console.warn("power pane: configure " + key + " " + reply);
        return reply;
    }

    // Writes SECONDS as FIELD's stage time through the stage's owner,
    // keeping a refusal for the row.
    function writeStage(field, seconds) {
        if (field.plugin === shell.manifest.id) return configure(field.setting, seconds);
        const reply = shell.idleSettings.set(field.stage, seconds, field.identity);
        const next = Object.assign({}, editorProblems);
        if (reply === "ok") delete next[field.stage];
        else {
            next[field.stage] = Reply.line(reply, shell.manager.plugins);
            console.warn("power pane: idle setting " + field.stage + " " + reply);
        }
        editorProblems = next;
        return reply;
    }

    function openWakeSetup(page, tab) {
        const destination = { page: page, tab: tab };
        const showReply = result => { root.problem = Reply.line(result, undefined, undefined, destination); };
        showReply(shell.surfaces.openPage(page, tab, showReply));
    }

    implicitWidth: Theme.size.window.width
    implicitHeight: content.implicitHeight
    focus: true

    // Each Repeater delegate sizes from an id, not its parent: the
    // holder's teardown unparents a delegate while its bindings still run,
    // and a parent read there is a TypeError the log keeps (the
    // system-window row's log check). Each Section measures its own
    // `stack.heading` above it, less this column's spacing, which is the
    // problem line's space. The stages, groups and fields that fill the
    // window build before the pane's first frame; the rest build behind it.
    FirstView {
        id: content
        width: root.width
        spacing: Theme.stack.group

        StayAwake {
            width: content.width
            switchSize: "sm"
            shell: root.shell
        }

        Section {
            visible: root.stayAwakeFields.length > 0
            width: content.width
            title: "During Stay awake"

            GroupList {
                rowStyle: "settings"
                Repeater {
                    model: root.stayAwakeFields

                    SettingField {
                        required property string modelData
                        width: parent === null ? 0 : parent.width
                        pluginId: root.shell === null ? "" : root.shell.manifest.id
                        key: modelData
                        spec: root.schema[key]
                        value: root.shell === null ? undefined : root.shell.settings[key]
                        onApply: value => root.configure(key, value)
                    }
                }
            }
        }

        Section {
            width: content.width
            title: "When idle"

            GroupList {
                rowStyle: "settings"
                FirstView.Rows {
                    values: root.timelineStages
                    objectProp: "identity"

                    Loader {
                        id: stageRow
                        required property var modelData
                        readonly property var row: root.stageRowOf(modelData.stage)
                        readonly property var field: modelData
                        width: parent === null ? 0 : parent.width
                        sourceComponent: field === null ? null : field.reason === "off" ? enableRow : editorRow

                        Component {
                            id: enableRow
                            Field {
                                width: stageRow.width
                                label: root.stageText[stageRow.field.stage].label
                                inline: true
                                Button {
                                    text: "Turn on"
                                    variant: "secondary"
                                    onClicked: root.turnOn(stageRow.field)
                                }
                            }
                        }

                        Component {
                            id: editorRow
                            IdleTimeField {
                                width: stageRow.width
                                field: stageRow.field
                                inMinutes: field.spec?.unit === "seconds"
                                label: root.stageText[stageRow.field.stage].label
                                warning: stageRow.row === null ? "" : root.beforeText(stageRow.row)
                                problem: root.editorProblems[stageRow.field.stage] ?? (field.spec?.problem === undefined ? "" : root.presence[field.spec.problem] ?? "")
                                onApply: value => root.writeStage(field, value)
                                onPageActivated: (page, tab) => root.shell.surfaces.openPage(page, tab)
                            }
                        }
                    }
                }

                FirstView.Rows {
                    values: root.timelineStages.filter(field => field.reason === "" && root.companionKeys[field.stage] !== undefined)
                    objectProp: "identity"

                    Loader {
                        id: companion
                        required property var modelData
                        readonly property var owner: root.shell?.manager.plugins.find(plugin => plugin.id === modelData.plugin) ?? null
                        readonly property string key: root.companionKeys[modelData.stage]
                        readonly property var entry: owner?.schema[key]
                        width: parent === null ? 0 : parent.width
                        active: entry !== undefined && entry.page === root.shell?.manifest.id
                        sourceComponent: SettingField {
                            pluginId: companion.modelData.plugin
                            key: companion.key
                            spec: companion.entry ?? ({})
                            value: companion.owner?.settings[key]
                            onApply: value => root.writeBorrowed(companion.owner, key, value)
                        }
                    }
                }

                Repeater {
                    model: root.displayWakeRows.filter(row => row.state !== "enabled")

                    ValueSourceRow {
                        id: wakeInput
                        required property var modelData
                        width: parent === null ? 0 : parent.width
                        label: modelData.label
                        path: modelData.path
                        hyprland: ({ values: {}, userValues: [], overridden: modelData.state === "disabled" ? [modelData.path] : [] })
                        warning: modelData.state === "unreadable" ? "Could not check" : wakeInput.messageText(wakeInput.messageKind)
                        onOpenHyprlandConfig: root.openHyprlandConfig()
                        tag: modelData.state === "disabled" ? "Disabled" : ""
                        tagTone: "warning"
                    }
                }
            }
        }

        FirstView.Rows {
            values: root.groups
            objectProp: "name"

            Section {
                id: group
                required property var modelData
                readonly property var keys: modelData.keys.filter(key => root.shown(key))
                visible: keys.length > 0
                width: content.width
                title: modelData.name

                GroupList {
                    rowStyle: "settings"
                    FirstView.Rows {
                        values: group.keys

                        Field {
                            id: field
                            required property string modelData
                            readonly property var entry: root.schema[modelData]
                            readonly property var action: root.shell?.status.rows.find(row => row.key === root.buttons[modelData]) ?? null
                            readonly property var choices: root.shell === null ? [] : root.choicesOf(modelData)
                            readonly property int current: root.shell === null ? -1 : choices.findIndex(choice => choice.value === root.shell.settings[modelData])
                            width: parent === null ? 0 : parent.width
                            inline: true
                            label: entry.label
                            hint: action?.value?.available === false ? action.hint
                                : choices[current]?.missing === true ? SettingValues.CHOICE_MISSING : entry.description ?? ""
                            info: entry.info ?? ""
                            error: entry.problem === undefined ? "" : root.presence[entry.problem] ?? ""
                            onHintPageActivated: (page, tab) => root.shell.surfaces.openPage(page, tab)
                            onInfoPageActivated: (page, tab) => root.shell.surfaces.openPage(page, tab)

                            // The binding comes back after a choice, so the
                            // control shows the value the configuration holds.
                            // The row's slot is as tall as all its children,
                            // shown or not (FormRow `slot`), so a hidden
                            // control takes no height.
                            Switch {
                                visible: field.entry.type === "boolean"
                                height: visible ? implicitHeight : 0
                                size: "sm"
                                checked: root.shell !== null && root.shell.settings[field.modelData] === true
                                Accessible.name: field.entry.label
                                onToggled: {
                                    root.configure(field.modelData, checked);
                                    checked = Qt.binding(() => root.shell !== null && root.shell.settings[field.modelData] === true);
                                }
                            }

                            Flow {
                                visible: field.entry.type !== "boolean"
                                height: visible ? implicitHeight : 0
                                spacing: Theme.stack.inline
                                width: parent.width
                                // Allocate the Select through InputWidth. If the button
                                // would crowd the choice, Flow puts it on the next line.
                                readonly property real buttonRoom: applyButton.visible ? applyButton.width + spacing : 0
                                readonly property real inputWidth: width - buttonRoom >= Theme.field.minWidth ? width - buttonRoom : width

                                Select {
                                    model: field.choices
                                    textRole: "label"
                                    currentIndex: field.current
                                    Accessible.name: field.entry.label
                                    onOpened: {
                                        if (field.entry.optionsFrom !== undefined)
                                            root.shell.manager.refreshChoices(root.shell.manifest.id, field.entry.optionsFrom);
                                    }
                                    onActivated: index => root.configure(field.modelData, field.choices[index].value)
                                }
                                Button {
                                    id: applyButton
                                    visible: field.action?.action?.offered === true
                                    text: "Apply"
                                    variant: "secondary"
                                    size: "md"
                                    onClicked: root.applyAction(field.action.key)
                                }
                            }
                        }
                    }

                }
            }
        }

        Section {
            visible: root.diskSleep !== null
            width: content.width
            title: "Hard disks"

            GroupList {
                rowStyle: "settings"
                Field {
                    width: parent.width
                    inline: true
                    label: root.diskSleep === null ? "" : root.diskSleep.label
                    hint: root.presence.diskSleepInstall === "present" ? root.diskSleep?.hint ?? "" : ""
                    info: root.diskSleep === null ? "" : root.diskSleep.value.available === false ? root.diskSleep.hint : root.diskSleep.info

                    tag: root.diskSleep !== null && root.diskSleep.tone === "warning" ? root.diskSleep.value.text : ""
                    tagTone: "warning"
                    Label {
                        visible: root.diskSleep !== null && root.diskSleep.tone === "success"
                        role: "value"
                        text: root.diskSleep === null ? "" : root.diskSleep.value.text
                    }
                    RowAction {
                        visible: root.diskSleep !== null && (root.presence.diskSleepInstall === "present" || (root.diskSleep.action !== null && root.diskSleep.action.offered))
                        text: root.diskSleep === null || root.diskSleep.action === null ? "" : root.diskSleep.action.label
                        onClicked: root.allowDiskSleep()
                    }
                }
            }
        }

        Section {
            visible: root.profilesMissing
            width: content.width
            title: "Power profiles"
            GroupList {
                rowStyle: "settings"
                Field {
                    width: parent.width
                    inline: true
                    label: "Power profiles"
                    Button {
                        text: "Install"
                        variant: "secondary"
                        onClicked: root.installProfiles()
                    }
                }
            }
        }

        Section {
            visible: root.showWakeOnLan || root.showWakeSources
            width: content.width
            title: "Wake"

            GroupList {
                rowStyle: "settings"
                Field {
                    id: wakeOnLan
                    width: parent.width
                    visible: root.showWakeOnLan
                    inline: true
                    label: root.schema.wakeOnLan?.label ?? ""
                    hint: root.schema.wakeOnLan?.description ?? ""
                    info: root.schema.wakeOnLan?.info ?? ""
                    error: root.presence.wakeOnLanProblem ?? ""
                    Switch {
                        size: "sm"
                        Accessible.name: wakeOnLan.label
                        checked: root.shell?.settings.wakeOnLan === true
                        onToggled: {
                            root.configure("wakeOnLan", checked);
                            checked = Qt.binding(() => root.shell?.settings.wakeOnLan === true);
                        }
                    }
                }

                Field {
                    width: parent.width
                    inline: true
                    visible: root.showWakeSources
                    label: "Wake sources"
                    setupBlock: root.wakeRow?.action?.offered ? null : root.wakeBlock
                    setupEditor: wakeReading
                    info: root.wakeRow?.info ?? ""
                    hint: root.wakeBlocker?.state === "unavailable" ? root.wakeBlocker.explanation : ""
                    onSetupActivated: (page, tab) => root.openWakeSetup(page, tab)

                    Button {
                        visible: root.wakeRow?.action?.offered === true
                        height: visible ? implicitHeight : 0
                        text: "Allow"
                        variant: "secondary"
                        onClicked: root.applyAction("wakeSources")
                    }

                    // This reading has no editor. It can receive returned focus
                    // without becoming a tab stop of its own.
                    T.Control {
                        id: wakeReading
                        visible: root.wakeRow?.action?.offered !== true && (root.wakeBlocker === null || root.wakeBlocker.state !== "unavailable")
                        focusPolicy: Qt.NoFocus
                        height: visible ? implicitHeight : 0
                        implicitWidth: implicitContentWidth
                        implicitHeight: implicitContentHeight
                        contentItem: Label {
                            role: "value"
                            text: root.wakeBlocker === null ? root.wakeRow === null ? SetupState.CHECKING_LINE : "Ready"
                                : ({ checking: SetupState.CHECKING_LINE, todo: "Not allowed yet", unavailable: "" })[root.wakeBlocker.state]
                        }
                        FocusRing { target: wakeReading; outside: true }
                    }
                }
            }
        }

        LinkText {
            visible: root.problem !== ""
            width: parent.width
            role: "hint"
            color: Theme.color.danger
            text: root.problem
            wrapMode: Text.Wrap
            onPageActivated: (page, tab) => root.openWakeSetup(page, tab)
        }
    }
}
