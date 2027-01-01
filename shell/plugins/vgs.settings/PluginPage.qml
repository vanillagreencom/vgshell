import QtQuick
import Quickshell
import qs.Commons
import qs.Ui
import "Steps.js" as Steps

// Settings holds what needs the user, then every value the user changes,
// each optional extra beside the setting it serves, and Details facts, the
// plugin's tools and task screens (docs/architecture/design-system.md
// § Settings pages).
FocusScope {
    id: page

    // The Settings panel: its rows, its replies and its navigation.
    required property Item panel
    // The cap on this page's Pane, which the window host maps the window
    // at for a long page: Window.maxHeight, or 0 for none.
    property alias maximumHeight: layout.maximumHeight
    // The manager row this page draws, or null.
    property var row: null

    readonly property bool live: row !== null && row.enabled
    readonly property string offReason: live || row === null ? "" : Reply.line("refused: disabled=" + row.id)
    readonly property var turnOn: offReason === "" ? null : ({
        label: "Turn on",
        run: () => page.panel.setEnabled(page.row.id, true)
    })
    readonly property bool isSelf: row !== null && panel.shell !== null && row.id === panel.shell.manifest.id
    readonly property alias scrollArea: layout.scrollArea
    // The page's height unscrolled, with the tab it shows now; the window
    // follows it on each tab change, `tab`.
    readonly property real fitHeight: layout.uncappedHeight
    // The tab shown, by its text on the strip.
    readonly property string tab: tabs.model[tabs.currentIndex] || "Settings"
    readonly property alias titleMenu: menu
    readonly property alias title: titleHeader.titleButton
    readonly property alias initialFocus: back
    readonly property alias stickyTabs: tabs.tabs
    property Item stickyTabsSurface: null
    readonly property var destinations: {
        const current = row;
        if (current === null) return [];
        const ids = current.paneHolder !== "" && panel.plugins.some(p => p.id === current.paneHolder) ? [current.id] : [];
        for (const key of Object.keys(current.schema)) {
            const id = Steps.settingPage(current, key, panel.plugins);
            if (id !== "" && !ids.includes(id)) ids.push(id);
        }
        return ids;
    }
    // Changing pages can run a binding before another binding has caught
    // up. Keep the schema and the fields filtered from it in one snapshot.
    readonly property var fieldSet: {
        const current = row;
        const fields = current === null ? [] : current.fieldRows.filter(field => {
            if (field.reference) return !current.capabilities.includes("idleSettings");
            return Steps.settingPage(current, field.key, panel.plugins) === "";
        });
        return { owner: current, fields: fields };
    }
    readonly property var fieldRows: fieldSet.fields
    // Whether the plugin has nothing for the Settings page. It reads the
    // schema's rows before placed(), so a plugin whose fields only wait, on
    // a `shownWhen` entry or a `hideEmpty` offer, never reads as having no
    // settings.
    readonly property bool bare: row !== null && row.builtins.length === 0 && fieldRows.length === 0 && row.binds.length === 0 && destinations.length === 0
        && settingsContent.empty && moreSettings.length === 0 && problems.length === 0
    readonly property bool keysDrawn: row !== null && (row.binds.length > 0 || keyFields.length > 0)
    readonly property var keyFields: fieldSet.fields.filter(field => field.section === "Keys" && !field.list && placed(field)).map(field => field.key)
    // Whether a field of the page holds an unsaved edit.
    readonly property bool dirty: unsaved.edited

    function pluginOf(row) {
        if (row === null) return { id: "", enabled: false, name: "", startState: "starting", failureExplanation: "", keyTool: "" };
        return Object.assign({ id: row.id, name: row.name, keyTool: Steps.keyToolRow(row.requirements) }, row.setupLifecycle);
    }
    readonly property var plugin: pluginOf(row)
    readonly property var setupBlocks: {
        const current = row;
        const blocks = Object.create(null);
        if (current === null) return blocks;
        for (const key of Object.keys(current.schema)) {
            const targets = current.schema[key].blockedBySetup;
            if (targets !== undefined)
                blocks[key] = SetupState.block(current.id, targets, current.status, current.requirements, current.setupLifecycle);
        }
        return blocks;
    }

    Component {
        id: stickyTabsBackground
        Item {
            // A replaced Control background is still a sibling of its
            // content: keep the cover behind the tabs' transparent background.
            // https://doc.qt.io/qt-6/qml-qtquick-item.html#z-prop
            z: -1
            Rectangle {
                objectName: "stickyTabsSurface"
                x: -tabs.x - tabs.tabs.x - layout.scrollArea.contentPadding + layout.scrollArea.clipPadding
                y: -layout.scrollArea.focusInset - layout.ringRoom - layout.scrollArea.contentPadding + layout.scrollArea.clipPadding
                width: layout.scrollArea.width - 2 * (layout.scrollArea.focusInset + layout.scrollArea.clipPadding)
                height: layout.scrollArea.focusInset + layout.ringRoom + layout.scrollArea.contentPadding - layout.scrollArea.clipPadding + tabs.tabs.height
                color: Theme.surface.level.raised.background
            }
            Rectangle {
                objectName: "track"
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: Theme.border.thin
                color: Theme.tabs.border
                visible: !tabs.tabs.hoverMark
            }
        }
    }

    // The rows of the manager row's `fieldRows` (PluginLogic.fieldRows)
    // decide each field's section. Fields of no group are rows under the
    // switches, `fields`, before every section. Built-in placement and
    // same-named schema fields share one section; the built-ins come first,
    // then each group in the order its first field appears. A `list` field
    // whose group exists on the page follows that group; one whose group is
    // absent stays with ungrouped lists at the end. A `hideEmpty` field has
    // no place while its select model is empty and no row stands under
    // it (Steps.besideRows): nothing is offered for it. A
    // `shownWhen` field has no place while the manager row withholds it,
    // its presence entry not reading present or the setting it follows
    // holding another value (PluginLogic.withheldFields).
    // Only declared actions have an identity before a plugin reports.
    // Keep the stored key note and the tools the user can still install.
    // Count the declared rows for bare even when the switch hides them.
    readonly property var settingsContent: {
        if (row === null) return { beside: [], lists: [], empty: true };
        const beside = Steps.besideRows(row.status, row.requirements, row, panel.plugins);
        const lists = Steps.rowsEntries(row.status, "Settings").map(entry => entry.key);
        return {
            beside: live ? beside : beside.filter(item => item.kind !== "step" || row.status.some(entry => entry.key === item.key && (entry.action?.label || entry.aside?.label))),
            lists: live ? lists : [],
            empty: beside.length === 0 && lists.length === 0
        };
    }
    readonly property var besideRows: settingsContent.beside
    function rowsUnder(key) {
        return besideRows.filter(beside => beside.setting === key);
    }
    function placed(field) {
        if (field.reference) return true;
        const owner = fieldSet.owner;
        const spec = owner.schema[field.key];
        return !field.list && !(spec.shownWhen !== undefined && owner.withheldFields.indexOf(field.key) !== -1)
            && !(spec.hideEmpty === true && (owner.settingChoices[field.key] || []).length === 0 && rowsUnder(field.key).length === 0);
    }
    function fieldRow(key) {
        return fieldSet.fields.find(field => field.key === key) || null;
    }
    // What the editor of field KEY reads when it holds an idle stage's
    // time, as the core lends it, else null (ChoiceField `idleField`).
    function idleFieldOf(key) {
        const field = fieldRow(key);
        if (field === null || field.idleStage === "") return null;
        const owner = fieldSet.owner;
        const lent = owner.idleFields.find(idle => idle.stage === field.idleStage);
        if (lent !== undefined) return lent;
        // A competing owner holds the stage. The plugin still edits its
        // own saved delay through writeSetting, with the same minute list.
        return { stage: field.idleStage, spec: owner.schema[key], value: owner.settings[key], immediately: 0, reason: "" };
    }
    readonly property var fields: fieldSet.fields.filter(field => field.section === "" && placed(field)).map(field => field.key)
    readonly property var sections: {
        if (fieldSet.owner === null) return [];
        const out = fieldSet.owner.builtins.map(builtin => ({ group: builtin.name, keys: [], builtin: builtin, rows: [] }));
        for (const field of fieldSet.fields.filter(field => field.section !== "" && field.section !== "Keys" && placed(field))) {
            let section = out.find(s => s.group === field.section);
            if (section === undefined) {
                section = { group: field.section, keys: [], builtin: null, rows: [] };
                out.push(section);
            }
            section.keys.push(field.key);
        }
        for (const beside of besideRows.filter(beside => beside.group !== "" && beside.group !== Steps.EXTRAS_TITLE)) {
            let section = out.find(s => s.group === beside.group);
            if (section === undefined) {
                section = { group: beside.group, keys: [], builtin: null, rows: [] };
                out.push(section);
            }
            section.rows.push(beside);
        }
        for (const field of fieldSet.fields.filter(field => field.list && field.section !== "")) {
            const section = out.find(s => s.group === field.section);
            if (section !== undefined) {
                if (section.lists === undefined) section.lists = [];
                section.lists.push(field.key);
            }
        }
        return out;
    }

    readonly property var lists: {
        if (row === null) return [];
        const groups = page.sections.map(section => section.group);
        return fieldSet.fields.filter(field => field.list && (field.section === "" || groups.indexOf(field.section) === -1)).map(field => field.key);
    }
    // The extras that name no group, the page's last one.
    readonly property var extras: besideRows.filter(beside => beside.group === Steps.EXTRAS_TITLE)
    // The plugin's failed requirement install, which the row of each tool it
    // held shows with Try again, or null.
    readonly property var installFailure: row === null || panel === null || !Object.prototype.hasOwnProperty.call(panel.installFailures, row.id) ? null : panel.installFailures[row.id]
    // What needs the user, in drawn order (SetupState.setupProblems).
    readonly property var problems: row === null ? [] : SetupState.setupProblems(row.status, row.requirements, row.setupLifecycle, installFailure)
    readonly property var guide: row === null ? null : row.guide
    readonly property bool guideOpen: guide !== null && problems.some(problem => problem.key === guide.step)
    readonly property var moreSettings: row === null ? [] : Steps.freeScreens(row.tuis, row.status, "Settings", plugin)
    // The listed screens Details draws in its Actions row: those that are
    // no settings screens and that no status entry declares.
    readonly property var detailScreens: row === null ? [] : Steps.freeScreens(row.tuis, row.status, "Details", plugin)
    // The keys of the `rows` entries each tab draws as a section of its
    // own: those the manifest places on Settings, and the Details ones.
    readonly property var settingsRows: settingsContent.lists
    readonly property var detailRows: row === null ? [] : Steps.rowsEntries(row.status, "Details").map(entry => entry.key)
    readonly property int settingsGroupCount: sections.length + lists.length + settingsRows.length + Number(fields.length > 0)
        + Number(extras.length > 0) + Number(keysDrawn) + Number(problems.length > 0) + Number(destinations.length > 0 || moreSettings.length > 0)
    readonly property var tools: Steps.toolsView(row === null ? [] : row.requirements)
    readonly property bool toolsStandalone: tools.tools.length > 0 && (statusSections.length === 0 || detailRows.length > 0)
    // About always has Version. Tools and other sections depend on the plugin.
    readonly property int detailsGroupCount: 1 + statusSections.length + detailRows.length + Number(toolsStandalone)

    function settingsTitle(section) {
        const rows = section.keys.length + section.rows.length + section.keys.reduce((count, key) => count + rowsUnder(key).length, 0);
        const meaningful = section.builtin !== null || (section.lists ?? []).length > 0 || section.rows.some(beside => beside.kind === "keys");
        return Steps.shortGroupTitle(section.group, settingsGroupCount, rows, meaningful);
    }

    Component {
        id: toolsDisclosure
        Disclosure {
            flush: true
            text: "Tools"
            trailing: [
                Label {
                    role: "value"
                    anchors.verticalCenter: parent.verticalCenter
                    text: page.tools.text
                }
            ]
            GroupList {
                rowStyle: "settings"
                Repeater {
                    model: ScriptModel {
                        values: page.tools.tools
                        objectProp: "name"
                    }
                    RequirementRow { required property var modelData; width: parent === null ? 0 : parent.width; requirement: modelData }
                }
            }
        }
    }

    // The rows editor open the plugin asked for (PluginStatus.openEditor),
    // { id, key, form }, or null while none is open, and the state of its
    // save: the failed save's words and whether one runs. A request opens
    // once, by its serial; the core drops a plugin's request once its page
    // is no longer shown, so a later visit finds none.
    readonly property var editorAsked: row === null || panel === null ? null : panel.editorOf(row.id)
    property int editorSeen: 0
    property var editing: null
    property string editorError: ""
    property bool editorSaving: false
    onEditorAskedChanged: {
        if (editorAsked === null || editorAsked.serial <= editorSeen) return;
        editorSeen = editorAsked.serial;
        openEditor(editorAsked.form);
    }
    // The plugin whose rows the Settings view holds, "" before the first.
    property string viewId: ""
    Component.onCompleted: if (row !== null) viewId = row.id
    // A status write gives the page a new row of the same plugin, which
    // keeps the form and the Settings view; another plugin's row closes
    // the form and replaces the view's content: the view drops what the
    // last plugin built and builds its first view at open(), which
    // Window.show(), the one writer of the plugin drawn, runs in the same
    // turn (FirstView `drop`).
    onRowChanged: {
        if (editing !== null && (row === null || !row.enabled || row.id !== editing.id)) closeEditor();
        if (row === null || row.id !== viewId) revealing = "";
        if (row === null) return;
        if (viewId !== "" && row.id !== viewId) settingsPage.drop();
        viewId = row.id;
    }
    function closeEditor() {
        editing = null;
        editorError = "";
        editorSaving = false;
    }
    // Show FORM's editor on the Settings tab and bring its list into view.
    function openEditor(form) {
        revealedRow = null;
        editorError = "";
        editorSaving = false;
        editing = { id: row.id, key: form.key, form: form };
        tabs.currentIndex = 0;
        revealMoving = true;
        layout.scrollArea.contentY = 0;
        revealMoving = false;
        revealTab = "Settings";
        revealing = form.key;
        Qt.callLater(page.revealField);
    }
    // The editor's Save: the manager hands the form and the typed secret
    // to the plugin; the form stays open, disabled, until the save ends.
    // A save for a field returns to that field on Settings.
    function saveEditor(form, secret) {
        if (editing === null || row === null) return;
        const key = editing.key;
        const id = row.id;
        editorSaving = true;
        editorError = "";
        const reply = panel.saveEditor(id, key, form, secret, end => {
            if (page === null || row === null || row.id !== id || editing === null || editing.key !== key) return;
            editorSaving = false;
            if (!end.ok) {
                editorError = end.text;
                return;
            }
            closeEditor();
            if (form.target !== "") open(Qt.OtherFocusReason, "Settings/" + form.target);
        });
        if (reply !== "ok") {
            editorSaving = false;
            editorError = Reply.line(reply);
        }
    }
    function cancelEditor(form) {
        if (editing === null || row === null) return;
        const key = editing.key;
        closeEditor();
        panel.cancelEditor(row.id, key, form);
        if (form.target !== "") open(Qt.OtherFocusReason, "Settings/" + form.target);
    }
    // The keys of the status entries Details draws, by section, as
    // `sections` holds the schema's: [{ group, keys }], ungrouped first,
    // then each group in the order its first entry appears. The row's
    // `status` is in manifest order and holds no `data`, `choices` or
    // hidden entry.
    readonly property var statusSections: {
        if (row === null) return [];
        const out = [{ group: "", keys: [] }];
        for (const entry of Steps.detailEntries(row.status, plugin)) {
            let section = out.find(s => s.group === entry.group);
            if (section === undefined) {
                section = { group: entry.group, keys: [] };
                out.push(section);
            }
            section.keys.push(entry.key);
        }
        return out.filter(s => s.keys.length > 0);
    }

    function statusEntry(key) {
        return row === null ? null : row.status.find(entry => entry.key === key) || null;
    }

    // Run BUTTON, one action a line draws (Steps.js), for ENTRY, the status
    // entry of its line, or null (SetupState.lineButton): the install
    // question for its tools, a failed install again, a listed screen, the
    // entry's own action, one row action of a `rows` entry, or the row of
    // this page that holds the fix; answers the manager's reply.
    function press(button, entry) {
        switch (button.kind) {
        case "install": return panel.installRequirements(row.id, button.commands);
        case "retry": return panel.retryInstall(row.id);
        case "show": return panel.openPlugin(row.id, Qt.OtherFocusReason, button.tab);
        case "tui": return panel.openTui(row.id, button.name);
        case "status": return panel.act(row.id, entry.key);
        case "row": return panel.act(row.id, entry.key, button.row, button.action);
        }
        throw new Error("settings: action kind " + JSON.stringify(button.kind) + " has no route");
    }
    // The last refusal of BUTTON's press for ENTRY's line, "" for none,
    // each read under its action's own step key: a screen's, an entry's or
    // a row action's, under its row's id. An install's reads at the page
    // head alone, since every tool row asks one question.
    function replyFor(button, entry) {
        if (row === null || panel === null) return "";
        if (button === null) return entry === null ? "" : panel.replyOf(row.id, entry.key);
        if (button.kind === "tui") return panel.replyOf(row.id, panel.tuiKey(button.name));
        if (button.kind === "row") return entry === null ? "" : panel.replyOf(row.id, entry.key, button.row);
        return button.kind === "status" && entry !== null ? panel.replyOf(row.id, entry.key) : "";
    }

    // One row Settings draws beside its fields (Steps.besideRows): a step,
    // an optional tool that is missing or a stored key list. It reads its
    // entry again by key, so a status write, which hands the page new
    // objects, keeps a key list's open masked field.
    component BesideRow: Loader {
        id: beside
        required property var modelData
        // The key a page reference names the row by (revealField).
        readonly property string statusKey: modelData.key
        readonly property var entry: page.statusEntry(modelData.key)
        readonly property var tool: page.row === null ? null : page.row.requirements.find(tool => SetupState.toolKey(tool.name) === modelData.key) || null
        readonly property bool subText: item !== null && item.subText
        readonly property bool keyValueRow: modelData.kind !== "keys"
        width: parent === null ? 0 : parent.width
        // A row whose entry left the plugin draws nothing.
        visible: modelData.kind === "tool" ? tool !== null : entry !== null
        sourceComponent: modelData.kind === "keys" ? besideKeys : modelData.kind === "tool" ? besideTool : besideStep

        Component {
            id: besideKeys
            StatusRow {
                entry: beside.entry
                settingsContext: true
                hasFieldHint: page.row !== null && beside.modelData.setting !== ""
                    && page.row.settings[beside.modelData.setting] === false
                    && (page.row.schema[beside.modelData.setting]?.description ?? "") !== ""
                plugin: page.plugin
                panel: page.panel
                pluginId: page.row === null ? "" : page.row.id
                secretLabel: page.row === null ? "" : page.row.secretLabel
                onOpenLink: link => page.panel.openLink(page.row.id, link)
                onOpenPage: (id, tab) => page.panel.openPage(id, tab)
                onAsked: question => page.panel.confirmAction(question)
            }
        }
        Component {
            id: besideStep
            StatusLine {
                readonly property var view: Steps.stepView(beside.entry, ms => Timestamp.text(ms, Time.now.getTime()), page.plugin, page.row === null ? [] : page.row.requirements)
                readonly property var buttons: Steps.lineButtons(beside.entry, page.plugin, page.row === null ? [] : page.row.requirements)
                referenced: page.revealedRow === beside
                marksHelp: true
                label: view.label
                info: view.info
                tone: view.tone
                text: view.text
                plainState: view.plainState
                muted: view.muted
                lines: view.lines
                hint: view.hint
                hintLink: view.link === null ? "" : view.link.text
                onHintLinkActivated: page.panel.openLink(page.row.id, view.link)
                onHintPageActivated: (id, tab) => page.panel.openPage(id, tab)
                onInfoPageActivated: (id, tab) => page.panel.openPage(id, tab)
                error: [buttons.action, buttons.aside].map(button => page.replyFor(button, beside.entry)).find(reply => reply !== "") || ""
                liveReason: page.offReason
                action: buttons.action
                onAct: page.press(buttons.action, beside.entry)
                asideAction: buttons.aside
                onAside: page.press(buttons.aside, beside.entry)
            }
        }
        Component {
            id: besideTool
            Field {
                id: toolField
                readonly property var view: beside.tool === null ? null : Steps.toolView(beside.tool, page.installFailure)
                referenced: page.revealedRow === beside
                label: beside.tool === null ? "" : beside.tool.title
                inline: true
                marksHelp: false
                hint: view === null ? "" : view.hint
                error: view === null ? "" : view.error
                output: view === null ? [] : view.output
                Button {
                    visible: toolField.view !== null && toolField.view.button !== null
                    variant: "secondary"
                    text: visible ? toolField.view.button.label : ""
                    onClicked: page.press(toolField.view.button, null)
                }
            }
        }
    }

    // One field row: SettingField, or IdleTimeField for a row whose field
    // holds an idle stage's time (PluginLogic.fieldRows `idleStage`), the
    // plugin's own or, as a `reference`, another owner's, which `idleField`
    // holds as the core lends it (the manager row's `idleFields`).
    component ChoiceField: GroupList {
        id: choiceField
        required property string modelData
        // A delegate can outlive its field during page teardown.
        readonly property var source: {
            const current = page.fieldSet;
            const field = current.fields.find(entry => entry.key === modelData);
            return field === undefined ? null : { owner: current.owner, field: field };
        }
        property string pluginId: source === null ? "" : source.owner.id
        property string key: modelData
        // The key a page reference names the row by (revealField).
        readonly property string fieldKey: key
        property bool reference: source !== null && source.field.reference
        property var idleField: page.idleFieldOf(modelData)
        property var spec: source === null || source.field.reference ? ({}) : source.owner.schema[modelData]
        property var value: source === null || source.field.reference ? undefined : source.owner.settings[modelData]
        property var choices: source === null ? [] : source.owner.settingChoices[modelData] || []
        property string problem: source === null ? "" : source.field.reference ? page.panel.replyOf(source.owner.id, modelData)
            : spec.problem === undefined ? "" : source.owner.fieldProblems[modelData]
        property var edits: unsaved
        signal apply(var value)
        signal openLink(var link)
        signal openPage(string id, string tab)
        signal choicesWanted()
        signal addWanted()
        signal previewWanted(var value)
        onApply: v => { if (page !== null && page.row !== null) page.writeField(key, idleField, v); }
        onOpenLink: link => { if (page !== null && page.row !== null) page.panel.openLink(pluginId, link); }
        onOpenPage: (id, tab) => { if (page !== null && page.panel !== null) page.panel.openPage(id, tab); }
        onChoicesWanted: if (page !== null && page.row !== null) page.panel.refreshChoices(pluginId, spec.optionsFrom)
        onAddWanted: if (page !== null && page.row !== null) page.panel.addChoice(pluginId, key)
        onPreviewWanted: value => { if (page !== null && page.row !== null) page.panel.previewChoice(pluginId, key, value); }
        width: parent === null ? 0 : parent.width
        rowStyle: "settings"
        // The editor and each extra have the section's row dividers.
        Loader {
            id: editor
            readonly property bool keyValueRow: item !== null && item.keyValueRow === true
            width: parent.width
            sourceComponent: choiceField.source === null ? null : choiceField.idleField === null ? settingEditor : idleEditor
        }
        Component {
            id: settingEditor
            SettingField {
                width: editor.width
                referenced: page.revealedRow === choiceField
                pluginId: choiceField.pluginId
                key: choiceField.key
                spec: choiceField.spec
                setupBlock: spec.blockedBySetup === undefined ? null : page.setupBlocks[choiceField.key] ?? null
                value: choiceField.value
                choices: choiceField.choices
                problem: choiceField.problem
                liveReason: page.offReason
                disabledReason: page.row?.autoChoiceKeys?.includes(key) ? page.offReason : ""
                unlock: disabledReason === "" ? null : page.turnOn
                edits: choiceField.edits
                onApply: value => choiceField.apply(value)
                onOpenLink: link => choiceField.openLink(link)
                onOpenPage: (id, tab) => choiceField.openPage(id, tab)
                onSetupActivated: (id, tab, reason) => page.panel.openPage(id, tab, reason)
                onChoicesWanted: choiceField.choicesWanted()
                onAddWanted: choiceField.addWanted()
                onPreviewWanted: value => choiceField.previewWanted(value)
            }
        }
        Component {
            id: idleEditor
            IdleTimeField {
                width: editor.width
                referenced: page.revealedRow === choiceField
                field: choiceField.idleField
                inMinutes: field?.spec?.unit === "seconds"
                reference: choiceField.reference
                problem: choiceField.problem
                onApply: value => choiceField.apply(value)
                onHintLinkActivated: choiceField.openLink(field.spec.link)
                onPageActivated: (id, tab) => choiceField.openPage(id, tab)
            }
        }
        ChoiceExtras {
            key: choiceField.key
        }
    }

    // The rows that stand under a field (Steps.besideRows).
    component ChoiceExtras: Repeater {
        id: choiceExtras
        required property string key
        model: ScriptModel { values: page.rowsUnder(choiceExtras.key); objectProp: "slot" }
        BesideRow {}
    }

    // Show the page as it opens: on TAB, a tab's text, or on Settings when
    // the page has no such tab, the back button focused. A `<tab>/<key>` tab
    // (PageReference.place) also brings that row into view and marks it;
    // `Settings/Keys` brings the Keys section and `Settings/Attention` the
    // Needs attention group into view.
    function open(reason, tab) {
        revealedRow = null;
        const place = PageReference.place(tab);
        tabs.currentIndex = Math.max(0, tabs.model.indexOf(place.tab));
        // A new plugin's first view builds on the tab shown, before the
        // reveal reads it.
        settingsPage.refill();
        back.forceActiveFocus(reason);
        if (place.key === "" || tabs.model.indexOf(place.tab) === -1) {
            revealing = "";
            return;
        }
        revealMoving = true;
        layout.scrollArea.contentY = 0;
        revealMoving = false;
        revealTab = place.tab;
        revealing = place.key;
        revealField();
    }

    // Where the Settings row `revealing` names stands among the Settings
    // FirstView's parts: `group`, its group's index in `sections`, with
    // `key`, a field's index among that group's keys, or `list`, a list's
    // index among its lists, or `beside`, a row's index among its rows;
    // `list` alone, an index in `lists`; `rows`, an index in
    // `settingsRows`; `extra`, one in `extras`; or `keys`, the Keys section.
    // Each is -1, or false, for none. A row under a field stands with that
    // field, so its place is the field's.
    readonly property var revealPlace: {
        const none = { group: -1, key: -1, list: -1, beside: -1, rows: -1, extra: -1, keys: false };
        if (revealing === "" || revealTab !== "Settings") return none;
        const under = besideRows.find(beside => beside.key === revealing && beside.setting !== "");
        const wanted = under === undefined ? revealing : under.setting;
        const keyField = keyFields.indexOf(wanted);
        if (keysDrawn && (wanted === "Keys" || keyField !== -1))
            return Object.assign(none, { keys: true, key: keyField });
        for (let i = 0; i < sections.length; i++) {
            const key = sections[i].keys.indexOf(wanted);
            const list = (sections[i].lists || []).indexOf(wanted);
            const beside = sections[i].rows.findIndex(row => row.key === wanted);
            if (key !== -1 || list !== -1 || beside !== -1) return Object.assign(none, { group: i, key: key, list: list, beside: beside });
        }
        return Object.assign(none, { list: lists.indexOf(wanted), rows: settingsRows.indexOf(wanted), extra: extras.findIndex(row => row.key === wanted) });
    }

    // Build the Settings row `revealPlace` names now, with every row above
    // it. A linked open's first view has built it through the parts'
    // targets, with the room FirstView gives a target, so this builds nothing
    // more there; a link into a page past its first frame builds it here,
    // FirstView's deep-link route. Either way the scroll area around the
    // view is laid out in this turn (FirstView `ensure`). The group is
    // ensured only while unbuilt, since ensuring it completes every part
    // before it, the rows of the groups built for room after the target
    // included; in a first view the targets have built it.
    function buildRevealed() {
        const place = revealPlace;
        if (place.group !== -1) {
            const group = groupRows.itemAt(place.group) || settingsPage.ensure(groupRows, place.group);
            if (place.key !== -1) settingsPage.ensure(group.fieldRows, place.key);
            else if (place.beside !== -1) settingsPage.ensure(group.besideRows, place.beside);
            else settingsPage.ensure(group.listRows, place.list);
        } else if (place.list !== -1) {
            settingsPage.ensure(listRows, place.list);
        } else if (place.rows !== -1) {
            settingsPage.ensure(rowLists, place.rows);
        } else if (place.extra !== -1) {
            const block = settingsPage.ensure(extrasBlock);
            settingsPage.ensure(block.besideRows, place.extra);
        } else if (place.keys) {
            const section = settingsPage.ensure(keysBlock);
            if (place.key !== -1) settingsPage.ensure(section.fieldRows, place.key);
            else settingsPage.ensure(section.keyRows);
        }
    }

    // The key of the row an open asked to show, "" for none, on the tab
    // `revealTab` names. A newly shown plugin's rows lay out after the open,
    // so each layout of the tab that completes shows it again
    // (Column.positioningComplete), the call waiting for the next turn, as
    // SettingField's reveal does, until the next open, a change of tab or a
    // scroll the reveal did not make, so the page never moves under the user
    // later. Only the label of the row it shows takes the referenced state.
    property string revealing: ""
    property string revealTab: "Settings"
    property bool revealMoving: false
    // The row the last reveal found, null while none is shown.
    property Item revealedRow: null
    onRevealingChanged: if (revealing === "") revealedRow = null
    onVisibleChanged: if (!visible) revealing = ""
    // The scroll position the last move left. A move that starts past the
    // area's end is the area settling back inside it, as the window takes
    // the page's height after a reveal near the end, not the user's scroll.
    property real lastContentY: 0
    Connections {
        target: layout.scrollArea
        // The editor's Loader can finish its layout after the list's first
        // reveal. Only follow it while the user has kept the reveal.
        function onContentHeightChanged() {
            if (page.revealedRow instanceof RowsList && page.revealedRow.editorItem !== null)
                page.showRevealed(page.revealedRow);
        }
        function onContentYChanged() {
            const area = layout.scrollArea;
            const settling = page.lastContentY > Math.max(0, area.contentHeight - area.height);
            page.lastContentY = area.contentY;
            if (!page.revealMoving && !settling) page.revealing = "";
        }
        // open() reveals the row in its own turn, before the window maps,
        // and a window takes the page's height only as it maps (Window.qml
        // `implicitHeight`), so that reveal measured a shorter viewport and
        // scrolled further than the one the window draws needs. Reveal it
        // again from the page's top at each height the area takes while
        // the reveal holds. An anchored child is resized before its
        // parent's heightChanged handlers run (Qt 6.12.1, a headless run),
        // so the area's content clip, which the reveal measures, already
        // has the new height here.
        function onHeightChanged() {
            if (page.revealing === "") return;
            page.revealMoving = true;
            layout.scrollArea.contentY = 0;
            page.revealMoving = false;
            page.revealField();
        }
    }
    // Scroll the tab `revealTab` names to the row `revealing` names, which
    // carries it as `fieldKey`, a field's or a list's, or `statusKey`, any
    // other row's. A step or a tool with a row of its own on Settings shows
    // there, else its row in Needs attention shows. A key the tab draws no
    // row for, as of a problem that is solved, leaves the tab at its top.
    function revealField() {
        if (revealing === "" || row === null) return;
        const field = revealTab === "Settings" ? fieldRow(revealing) : null;
        if (field !== null && !field.list && !placed(field)) {
            revealing = "";
            return;
        }
        buildRevealed();
        const found = [revealTab === "Settings" ? settingsPage : detailsPage];
        for (let i = 0; i < found.length; i++) {
            const item = found[i];
            if (item === attention) continue;
            if ((item.fieldKey === revealing || item.statusKey === revealing) && item.visible) return showRevealed(item);
            for (const child of item.children) found.push(child);
        }
        const needed = revealTab !== "Settings" || !attention.visible ? null
            : revealing === SetupState.ATTENTION_KEY ? attention : attention.rowOf(revealing);
        if (needed !== null) return showRevealed(needed);
        revealedRow = null;
    }
    function showRevealed(item) {
        revealMoving = true;
        // A link names the heading. An editor opens at the list's end.
        const target = item instanceof RowsList && item.editorItem !== null ? item.editorItem : item;
        layout.scrollArea.reveal(target, true);
        revealMoving = false;
        revealedRow = item;
    }

    // Write VALUE to the page's field KEY: its own setting through the
    // manager, or, for a reference row, IDLE's stage time through the
    // manager's stage write, whose refusal the row shows.
    function writeField(key, idle, value) {
        if (!fieldRow(key).reference) return panel.writeSetting(row.id, key, value);
        return panel.writeIdleSetting(row.id, key, idle, value);
    }

    // Write every unsaved edit; answers whether none is left.
    function save() {
        return unsaved.save();
    }

    function discard() {
        unsaved.discard();
    }

    EditSet {
        id: unsaved
        onSaved: saveBar.confirm()
        // The bar's actions leave with the last edit, so the keyboard one
        // of them holds goes to the strip, as a page that hides hands it on.
        onEditedChanged: if (!edited && saveBar.activeFocus) tabs.tabs.forceActiveFocus(Qt.TabFocusReason)
    }

    // The back button and the title sit outside the tab pages, so the keys
    // they leave go to the pages, which step on the tab keys.
    Keys.forwardTo: [tabs]
    Keys.onPressed: event => {
        if (event.key !== Qt.Key_S || event.modifiers !== Qt.ControlModifier) return;
        save();
        event.accepted = true;
    }

    Pane {
        id: layout
        anchors.fill: parent
        container: "pluginPage"
        bodySpacing: 0
        // This page's pinned tab track is its scrolling header's line.
        dividerWidth: 0

        switches: [
            PaneSwitch {
                objectName: "settings-enabled"
                name: SettingValues.PAGE_LABELS.enabled
                shown: page.row !== null && !page.row.alwaysOn
                checked: page.row !== null && page.row.enabled
                onToggled: page.panel.setEnabled(page.row.id, !page.row.enabled)
            },
            // A plugin whose one kind is its widget is on while the widget
            // is in the bar.
            PaneSwitch {
                objectName: "settings-show-in-bar"
                name: SettingValues.PAGE_LABELS.showInBar
                shown: page.row !== null && page.row.kinds.indexOf("bar-widget") !== -1 && page.row.kinds.some(kind => kind !== "bar" && kind !== "bar-widget")
                checked: page.row !== null && page.row.placed
                disabledReason: page.offReason
                unlock: page.turnOn
                onToggled: page.panel.togglePlaced(page.row.id)
            }
        ]
        titleContent: [
            PageHeader {
                id: titleHeader
                width: parent.width
                text: page.row === null ? "" : page.row.name
                menu: menu
                leadingGap: Theme.settingsPage.titleLeadGap

                leading: [
                    IconButton {
                        id: back
                        iconName: "chevron-left"
                        label: "Back to the plugin list"
                        anchors.verticalCenter: parent.verticalCenter
                        onClicked: page.panel.back()
                    }
                ]

                trailing: [
                    RowAction {
                        text: "Open"
                        anchors.verticalCenter: parent.verticalCenter
                        visible: page.row !== null && page.row.opens !== "" && !page.isSelf
                        disabledReason: page.offReason
                        onClicked: page.panel.openSurface(page.row.id)
                    }
                ]

                // The plugin entries build behind the page's first frame
                // (FirstView rows of the Settings page); an opening builds
                // the rest first, so the keys and the checked entry see
                // every entry.
                Menu {
                    id: menu
                    onOpenedChanged: if (opened) settingsPage.ensure(pickerRows)
                    FirstView.Rows {
                        id: pickerRows
                        view: settingsPage
                        values: page.panel.plugins
                        objectProp: "id"
                        MenuItem {
                            required property var modelData
                            text: modelData.name
                            iconName: modelData.icon
                            checked: page.row !== null && modelData.id === page.row.id
                            onTriggered: page.panel.openPlugin(modelData.id, Qt.TabFocusReason)
                        }
                    }
                }
            }
        ]

        Column {
            id: body
            width: parent.width
            spacing: Theme.stack.page
            visible: page.row !== null

            TabPages {
                id: tabs
                width: parent.width
                spacing: Theme.pluginTabGap()
                model: ["Settings", "Details"]
                // The pinned strip's resting offset keeps its focus ring
                // inside the viewport; content clears that same offset.
                topInset: layout.scrollArea.focusInset + layout.ringRoom
                header: [
                    Repeater {
                        model: page.row === null ? [] : page.row.errors
                        Callout {
                            required property string modelData
                            text: Reply.line(modelData, page.panel.plugins, ShortcutLabels.shortcutText)
                            tone: SetupState.problemTone([modelData])
                            width: body.width
                            onPageActivated: (id, tab) => page.panel.openPage(id, tab)
                        }
                    },
                    Repeater {
                        model: page.row === null ? [] : page.panel.headReplies(page.row.id)
                        Callout {
                            required property string modelData
                            tone: "danger"
                            text: modelData
                            width: body.width
                            onPageActivated: (id, tab) => page.panel.openPage(id, tab)
                        }
                    }
                ]
                tabs.z: 2
                tabs.objectName: "stickyTabs"
                // The fade starts after the pinned tab band, which stays
                // opaque above content scrolling behind it.
                Component.onCompleted: {
                    const background = stickyTabsBackground.createObject(null);
                    if (background === null) throw new Error("settings: the pinned tab background did not build");
                    tabs.tabs.background = background;
                    page.stickyTabsSurface = background.children.find(item => item.objectName === "stickyTabsSurface") || null;
                    if (page.stickyTabsSurface === null) throw new Error("settings: the pinned tab surface did not build");
                }
                // True while the handler puts Settings back.
                property bool returning: false
                onCurrentIndexChanged: {
                    if (returning) return;
                    page.revealing = "";
                    if (currentIndex === 0 || !page.dirty) {
                        layout.scrollArea.contentY = 0;
                        return;
                    }
                    const wanted = currentIndex;
                    returning = true;
                    currentIndex = 0;
                    returning = false;
                    page.panel.leave(() => { tabs.currentIndex = wanted; });
                }

                // The field rows that fill the window's cap build before
                // the first frame and the rest behind it, one row at a
                // time; a linked open builds through its target row
                // (page.revealPlace), with one window of room below a row
                // past the first window. Every
                // child after the groups is a part, so no unbuilt row
                // leaves later content drawn in its place.
                FirstView {
                    id: settingsPage
                    spacing: Theme.stack.page
                    // The window fits its height to the page, up to this;
                    // a page with no maximum fits whole.
                    cap: page.maximumHeight > 0 ? page.maximumHeight : Number.MAX_VALUE
                    onPositioningComplete: if (page.revealing !== "" && page.revealTab === "Settings") Qt.callLater(page.revealField)

                    // Only the guide's own step brings the callout back.
                    Callout {
                        width: body.width
                        visible: page.guideOpen
                        iconName: "book-open"
                        title: page.guide === null ? "" : page.guide.title
                        text: page.guide === null ? "" : page.guide.text
                        linkText: page.guide === null || page.guide.url === "" ? "" : page.guide.link
                        onActivated: page.panel.openLink(page.row.id, page.guide)
                    }

                    NeedsAttention {
                        id: attention
                        width: body.width
                        problems: page.problems
                        referencedKey: page.revealedRow === attention ? SetupState.ATTENTION_KEY
                            : page.revealedRow !== null && attention.rowOf(page.revealing) === page.revealedRow ? page.revealing : ""
                        replyOf: (problem, button) => page.replyFor(button, page.statusEntry(problem.key))
                        onPressed: (problem, button) => page.press(button, page.statusEntry(problem.key))
                        onOpenLink: link => page.panel.openLink(page.row.id, link)
                        onPageActivated: (id, tab) => page.panel.openPage(id, tab)
                    }

                    // The fields of no group, in one list.
                    GroupList {
                        rowStyle: "settings"
                        width: parent.width
                        visible: page.fields.length > 0

                        Repeater {
                            model: ScriptModel {
                                values: page.fields
                            }
                            ChoiceField {}
                        }
                    }

                    Label {
                        role: "hint"
                        color: Theme.color.textMuted
                        text: "This plugin has no settings."
                        visible: page.bare
                        width: parent.width
                        wrapMode: Text.Wrap
                    }

                    // Keyed models keep each section, field and key row
                    // while the manager's rows are replaced, so an edit in
                    // progress survives an unrelated change.
                    FirstView.Rows {
                        id: groupRows
                        values: page.sections
                        objectProp: "group"
                        // The target's group builds first; its field or list
                        // rows' target then names the row, which counts the
                        // room in the group's place (FirstView).
                        target: page.revealPlace.group
                        Section {
                            id: section
                            required property var modelData
                            readonly property Item fieldRows: fieldPart
                            readonly property Item listRows: listPart
                            readonly property Item besideRows: besidePart
                            required property int index
                            readonly property bool revealed: page.revealPlace.group === index
                            width: body.width
                            title: page.settingsTitle(section.modelData)

                            GroupList {
                                rowStyle: "settings"
                                width: section.width

                                Repeater {
                                    model: ScriptModel {
                                        values: section.modelData.builtin === null ? [] : [section.modelData.builtin]
                                        objectProp: "id"
                                    }
                                    SettingField {
                                        required property var modelData
                                        pluginId: modelData.id
                                        spec: ({ type: "boolean", label: SettingValues.PAGE_LABELS.showOnBar })
                                        value: modelData.placed
                                        disabledReason: page.offReason
                                        unlock: page.turnOn
                                        onApply: v => { if (page !== null && page.row !== null) page.panel.writePlacement(pluginId, v, page.row.id); }
                                    }
                                }

                                FirstView.Rows {
                                    id: fieldPart
                                    values: section.modelData.keys
                                    target: section.revealed ? page.revealPlace.key : -1
                                    ChoiceField {}
                                }

                                FirstView.Rows {
                                    id: besidePart
                                    values: section.modelData.rows
                                    objectProp: "slot"
                                    target: section.revealed ? page.revealPlace.beside : -1
                                    BesideRow {}
                                }
                            }

                            FirstView.Rows {
                                id: listPart
                                values: section.modelData.lists || []
                                target: section.revealed ? page.revealPlace.list : -1
                                Section {
                                    id: groupedListSection
                                    required property string modelData
                                    // The key a page reference names the list by (revealField).
                                    readonly property string fieldKey: modelData
                                    width: section.width
                                    title: page.row.schema[modelData].label
                                    referenced: page.revealedRow === groupedListSection
                                    description: page.row.schema[modelData].description === undefined ? "" : page.row.schema[modelData].description
                                    onPageActivated: (id, tab) => { if (page !== null && page.panel !== null) page.panel.openPage(id, tab); }
                                    info: page.row.schema[modelData].info === undefined ? "" : page.row.schema[modelData].info

                                    ListField {
                                        width: groupedListSection.width
                                        pluginId: page.row.id
                                        key: groupedListSection.modelData
                                        spec: page.row.schema[groupedListSection.modelData]
                                        value: page.row.settings[groupedListSection.modelData]
                                        choices: page.row.settingChoices[groupedListSection.modelData] || []
                                        liveReason: page.offReason
                                        edits: unsaved
                                        onApply: v => { if (page !== null && page.row !== null) page.panel.writeSetting(pluginId, key, v); }
                                        onAsked: question => page.panel.confirmAction(question)
                                        onOpenLink: link => { if (page !== null && page.row !== null) page.panel.openLink(pluginId, link); }
                                        onOpenPage: (id, tab) => { if (page !== null && page.panel !== null) page.panel.openPage(id, tab); }
                                    }
                                    ChoiceExtras {
                                        key: groupedListSection.modelData
                                    }
                                }
                            }
                        }
                    }

                    FirstView.Rows {
                        id: listRows
                        values: page.lists
                        target: page.revealPlace.group === -1 ? page.revealPlace.list : -1
                        Section {
                            id: listSection
                            required property string modelData
                            // The key a page reference names the list by (revealField).
                            readonly property string fieldKey: modelData
                            width: body.width
                            title: page.row.schema[modelData].label
                            referenced: page.revealedRow === listSection
                            description: page.row.schema[modelData].description === undefined ? "" : page.row.schema[modelData].description
                            onPageActivated: (id, tab) => { if (page !== null && page.panel !== null) page.panel.openPage(id, tab); }
                            info: page.row.schema[modelData].info === undefined ? "" : page.row.schema[modelData].info

                            ListField {
                                width: listSection.width
                                pluginId: page.row.id
                                key: listSection.modelData
                                spec: page.row.schema[listSection.modelData]
                                value: page.row.settings[listSection.modelData]
                                choices: page.row.settingChoices[listSection.modelData] || []
                                liveReason: page.offReason
                                edits: unsaved
                                onApply: v => { if (page !== null && page.row !== null) page.panel.writeSetting(pluginId, key, v); }
                                onAsked: question => page.panel.confirmAction(question)
                                onOpenLink: link => { if (page !== null && page.row !== null) page.panel.openLink(pluginId, link); }
                                onOpenPage: (id, tab) => { if (page !== null && page.panel !== null) page.panel.openPage(id, tab); }
                            }
                            ChoiceExtras {
                                key: listSection.modelData
                            }
                        }
                    }

                    // A list of rows the user changes, each a section of
                    // its own after the schema's.
                    FirstView.Rows {
                        id: rowLists
                        values: page.settingsRows
                        target: page.revealPlace.rows
                        RowsList {
                            id: settingsList
                            required property string modelData
                            width: body.width
                            entry: page.statusEntry(modelData)
                            plugin: page.plugin
                            reply: lastPress === null ? "" : page.replyFor(lastPress, entry)
                            onPressed: button => page.press(button, entry)
                            onAsked: question => page.panel.confirmAction(question)
                            referenced: page.revealedRow === settingsList
                            editing: page.editing !== null && page.editing.key === modelData ? page.editing.form : null
                            choices: entry === null || entry.editor === null ? [] : entry.editor.offers
                            editorError: page.editorError
                            editorSaving: page.editorSaving
                            onSaveWanted: (form, secret) => page.saveEditor(form, secret)
                            onCancelWanted: form => page.cancelEditor(form)
                            onOpenLink: link => { if (page !== null && page.row !== null) page.panel.openLink(page.row.id, link); }
                            onPageActivated: (id, tab) => { if (page !== null && page.panel !== null) page.panel.openPage(id, tab); }
                        }
                    }

                    FirstView.Block {
                        id: keysBlock
                        visible: page.keysDrawn
                        target: page.revealPlace.keys
                        Section {
                            id: keysSection
                            // The row a `Settings/Keys` reference shows.
                            readonly property string fieldKey: "Keys"
                            readonly property Item fieldRows: keySettings
                            readonly property Item keyRows: keyPart
                            width: parent.width
                            title: "Keys"
                            referenced: page.revealedRow === keysSection
                            description: page.row !== null && page.row.binds.length > 0 ? "Activate a shortcut field, then press the new keys" : ""
                            // design-system.md § Copy: a line that states a time
                            // says why the limit exists.
                            info: page.row === null || page.row.binds.length === 0 || page.panel === null || !page.panel.capture ? ""
                                : "Other shortcuts stop working while this field listens.\nIt stops after " + Math.round(page.panel.capture.timeoutMs / 1000) + " seconds so your shortcuts work again."

                            GroupList {
                                rowStyle: "settings"
                                width: keysSection.width

                                FirstView.Rows {
                                    id: keySettings
                                    values: page.keyFields
                                    target: page.revealPlace.keys ? page.revealPlace.key : -1
                                    ChoiceField {}
                                }

                                // One shortcut a step, as a group's fields build.
                                FirstView.Rows {
                                    id: keyPart
                                    values: page.row === null ? [] : page.row.binds
                                    objectProp: "shortcut"
                                    KeyField {
                                        id: keyField
                                        required property var modelData
                                        width: parent === null ? 0 : parent.width
                                        pluginId: page.row.id
                                        bind: modelData
                                        liveReason: page.offReason
                                        capture: page.panel.capture
                                        edits: unsaved
                                        onOpenPage: (id, tab) => { if (page !== null && page.panel !== null) page.panel.openPage(id, tab); }
                                        onRemovalAsked: row => page.panel.confirmRemoval(keyField, row)
                                        onLineAsked: row => page.panel.openUserLine(row)
                                        onResetHolder: (id, shortcut) => page.panel.writeKey(id, shortcut, undefined)
                                        onApplyKey: key => {
                                            if (page === null || page.row === null) return;
                                            settle(key, Reply.isOk(page.panel.writeKey(pluginId, modelData.shortcut, key)));
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // The extras no setting stands for.
                    FirstView.Block {
                        id: extrasBlock
                        visible: page.extras.length > 0
                        target: page.revealPlace.extra !== -1
                        Section {
                            id: extrasSection
                            readonly property Item besideRows: extrasPart
                            width: parent.width
                            title: Steps.shortGroupTitle(Steps.EXTRAS_TITLE, page.settingsGroupCount, page.extras.length, page.extras.some(beside => beside.kind === "keys"))
                            GroupList {
                                rowStyle: "settings"
                                width: extrasSection.width
                                FirstView.Rows {
                                    id: extrasPart
                                    values: page.extras
                                    objectProp: "slot"
                                    target: page.revealPlace.extra
                                    BesideRow {}
                                }
                            }
                        }
                    }

                    // The ways to the plugin's other settings: its page in
                    // the panes holder, and its own configuration screens.
                    FirstView.Block {
                        visible: page.destinations.length > 0 || page.moreSettings.length > 0
                        GroupList {
                            rowStyle: "settings"
                            width: parent.width

                            Repeater {
                                model: page.destinations
                                Field {
                                    required property string modelData
                                    width: parent === null ? 0 : parent.width
                                    label: SettingValues.PAGE_LABELS.moreSettings
                                    hint: page.destinations.length > 1 ? page.panel.rowOf(modelData)?.name ?? "" : ""
                                    inline: true
                                    Button {
                                        text: "Open"
                                        variant: "secondary"
                                        disabledReason: modelData === page.row?.id ? page.offReason : ""
                                        onClicked: page.panel.openPane(modelData)
                                    }
                                }
                            }
                            Repeater {
                                model: ScriptModel {
                                    values: page.moreSettings
                                    objectProp: "key"
                                }
                                Field {
                                    id: moreSettingsRow
                                    required property var modelData
                                    width: parent === null ? 0 : parent.width
                                    label: SettingValues.PAGE_LABELS.moreSettings
                                    inline: true
                                    hint: modelData.reason
                                    error: page.row === null ? "" : page.panel.replyOf(page.row.id, page.panel.tuiKey(modelData.name))
                                    Button {
                                        text: moreSettingsRow.modelData.label
                                        variant: "secondary"
                                        disabledReason: moreSettingsRow.modelData.enabled ? "" : page.offReason
                                        onClicked: page.panel.openTui(page.row.id, moreSettingsRow.modelData.name)
                                    }
                                }
                            }
                        }
                    }
                }

                Column {
                    id: detailsPage
                    spacing: Theme.stack.page
                    onPositioningComplete: if (page.revealing !== "" && page.revealTab === "Details") Qt.callLater(page.revealField)

                    Label {
                        role: "body"
                        color: Theme.color.textMuted
                        text: page.row === null ? "" : page.row.description
                        visible: text !== ""
                        width: parent.width
                        wrapMode: Text.Wrap
                    }

                    // What the plugin published, read-only.
                    Repeater {
                        model: ScriptModel {
                            values: page.statusSections
                            objectProp: "group"
                        }
                        Section {
                            id: statusSection
                            required property var modelData
                            width: body.width
                            title: statusSection.modelData.group === "" ? "Status" : statusSection.modelData.group

                            // Each entry is one group, divided from the next.
                            GroupList {
                                id: statusRows
                                rowStyle: "settings"
                                width: statusSection.width

                                Repeater {
                                    model: ScriptModel {
                                        values: statusSection.modelData.keys
                                    }
                                    StatusRow {
                                        id: detailRow
                                        required property string modelData
                                        // The key a page reference names the row by (revealField).
                                        readonly property string statusKey: modelData
                                        referenced: page.revealedRow === detailRow
                                        // An installed plugin's fact can offer an action.
                                        readonly property var buttons: Steps.lineButtons(entry, page.plugin, [])
                                        width: parent === null ? 0 : parent.width
                                        entry: page.statusEntry(modelData)
                                        plugin: page.plugin
                                        action: detailRow.buttons.action
                                        asideAction: detailRow.buttons.aside
                                        actionReply: [detailRow.action, detailRow.asideAction].map(button => page.replyFor(button, detailRow.entry)).find(reply => reply !== "") || ""
                                        onActionPressed: button => page.press(button, detailRow.entry)
                                        panel: page.panel
                                        onOpenLink: link => { if (page !== null && page.row !== null) page.panel.openLink(page.row.id, link); }
                                        onOpenPage: (id, tab) => { if (page !== null && page.panel !== null) page.panel.openPage(id, tab); }
                                        onAsked: question => page.panel.confirmAction(question)
                                        pluginId: page.row === null ? "" : page.row.id
                                        secretLabel: page.row === null ? "" : page.row.secretLabel
                                    }
                                }
                                Loader {
                                    id: toolsUnderStatus
                                    width: parent.width
                                    active: page.tools.tools.length > 0 && !page.toolsStandalone
                                        && statusSection.modelData.group === page.statusSections[page.statusSections.length - 1]?.group
                                    sourceComponent: toolsDisclosure
                                }
                            }
                        }
                    }

                    // A list of rows that are facts, each a section of its
                    // own after the status sections.
                    Repeater {
                        model: ScriptModel {
                            values: page.detailRows
                        }
                        RowsList {
                            id: detailList
                            required property string modelData
                            width: body.width
                            entry: page.statusEntry(modelData)
                            plugin: page.plugin
                            reply: lastPress === null ? "" : page.replyFor(lastPress, entry)
                            onPressed: button => page.press(button, entry)
                            onAsked: question => page.panel.confirmAction(question)
                            onOpenLink: link => { if (page !== null && page.row !== null) page.panel.openLink(page.row.id, link); }
                            onPageActivated: (id, tab) => { if (page !== null && page.panel !== null) page.panel.openPage(id, tab); }
                        }
                    }

                    // Every tool the plugin uses, closed until asked for,
                    // the ones that lack first. Settings installs them.
                    GroupList {
                        rowStyle: "settings"
                        width: parent.width
                        visible: page.toolsStandalone
                        Loader {
                            width: parent.width
                            active: page.toolsStandalone
                            sourceComponent: toolsDisclosure
                        }
                    }

                    Section {
                        width: body.width
                        title: Steps.shortGroupTitle("About", page.detailsGroupCount, about.groups.filter(child => child.visible && child.height > 0).length, about.added)

                        GroupList {
                            id: about
                            readonly property bool added: page.row !== null && page.row.source === "installed"
                            rowStyle: "settings"
                            width: parent.width

                            Repeater {
                                model: page.row === null ? [] : [["Version", page.row.version + (about.added ? "" : ", included with VGS")],
                                    ["Author", about.added ? page.row.author : ""],
                                    ["License", page.row.readme === "" ? page.row.license : ""]].filter(pair => pair[1] !== "")
                                Field {
                                    id: detail
                                    required property var modelData
                                    width: parent === null ? 0 : parent.width
                                    label: modelData[0]
                                    inline: true
                                    Label { role: "value"; text: detail.modelData[1]; width: parent.width; elide: Text.ElideRight }
                                }
                            }

                            Field {
                                width: parent.width
                                label: "Readme and license"
                                inline: true
                                visible: page.row !== null && page.row.readme !== ""
                                Button {
                                    text: "Open on GitHub"
                                    variant: "secondary"
                                    onClicked: page.panel.openLink(page.row.id, { url: page.row.readme })
                                }
                            }

                            Field {
                                width: parent.width
                                label: page.guide === null ? "" : page.statusEntry(page.guide.step).label
                                inline: true
                                visible: page.guide !== null && page.guide.url !== "" && !page.guideOpen
                                Button {
                                    text: page.guide === null ? "" : page.guide.link
                                    variant: "secondary"
                                    onClicked: page.panel.openLink(page.row.id, page.guide)
                                }
                            }

                            // An included plugin is turned off, never
                            // updated or removed by itself.
                            Field {
                                width: parent.width
                                label: "Manage"
                                inline: true
                                visible: about.added
                                hint: "You can review changes before you apply them"
                                RowActions {
                                    RowAction {
                                        text: "Update"
                                        onClicked: page.panel.updatePlugin(page.row.id)
                                    }
                                    RowAction {
                                        text: "Remove"
                                        tone: "danger"
                                        onClicked: page.panel.removePlugin(page.row.id)
                                    }
                                }
                            }

                            // Each screen opens through the manager, and the
                            // last refusal of each reads under the row in its
                            // own line, so it never takes the hint's place. A
                            // screen of a plugin that is off gives its reason.
                            Column {
                                id: detailActions
                                width: parent.width
                                spacing: Theme.field.gap
                                visible: page.detailScreens.length > 0
                                Field {
                                    width: parent.width
                                    label: "Actions"
                                    inline: true
                                    hint: Steps.withheldHint(page.detailScreens)
                                    RowActions {
                                        width: Math.min(implicitWidth, parent.width)
                                        Repeater {
                                            model: ScriptModel {
                                                values: page.detailScreens
                                                objectProp: "key"
                                            }
                                            RowAction {
                                                id: detailScreen
                                                required property var modelData
                                                text: modelData.label
                                                disabledReason: modelData.enabled ? "" : page.offReason
                                                onClicked: page.panel.openTui(page.row.id, modelData.name)
                                            }
                                        }
                                    }
                                }
                                Repeater {
                                    model: page.panel === null ? [] : page.detailScreens.map(screen => page.panel.tuiKey(screen.name))
                                    Label {
                                        required property string modelData
                                        role: "hint"
                                        color: Theme.color.danger
                                        text: page.row === null || page.panel === null ? "" : page.panel.replyOf(page.row.id, modelData)
                                        visible: text !== ""
                                        width: detailActions.width
                                        wrapMode: Text.Wrap
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        footer: [
            SaveBar {
                id: saveBar
                width: parent.width
                contextKey: page.row === null ? "" : page.row.id + "/" + page.tab
                dirty: page.dirty
                onSave: page.save()
                onDiscard: page.discard()
            }
        ]
    }

    // Keep the tab bar inside TabPages' focus scope and offset it by the
    // scroll position so its viewport position stays fixed.
    Binding {
        target: tabs.tabs
        property: "y"
        value: layout.scrollArea.contentY + layout.scrollArea.focusInset + layout.ringRoom - tabs.y
    }

    Binding {
        target: layout.scrollArea
        property: "fadeTopInset"
        value: page.stickyTabsSurface === null ? 0 : Math.max(0, page.stickyTabsSurface.mapToItem(layout.scrollArea, 0, 0).y + page.stickyTabsSurface.height
            - layout.scrollArea.focusInset - layout.scrollArea.clipPadding)
    }

}
