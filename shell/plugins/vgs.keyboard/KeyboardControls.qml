import QtQuick
import qs.Commons
import qs.Ui
import "KeyboardLogic.js" as Logic

Column {
    id: root
    property var shell: null
    property bool layoutLimit: false
    property string shortcutProblem: ""
    readonly property string problem: layoutLimit ? "You can use up to four layouts." : shortcutProblem
    property var failedSave: null
    property int layoutChoice: 0
    property int variantChoice: 0
    readonly property int statusRevision: shell === null ? 0 : shell.status.revision
    property var catalogStatus: ({ state: "pending", layouts: [] })
    property string catalogKey: ""
    readonly property var catalog: catalogStatus.layouts
    // The sources while saveSources() writes them, or null. Its two writes
    // come back one by one, and between them the layouts would stand beside
    // another list's variants, which names every changed source anew.
    property var held: null
    readonly property var sources: held !== null ? held : shell === null ? [] : Logic.sources(layoutSource.shownValue || "", variantSource.shownValue || "", shell.hyprland.devices)
    readonly property var variants: catalog.length === 0 ? [] : [{ code: "", name: "Default" }].concat(catalog[Math.min(layoutChoice, catalog.length - 1)].variants)
    // Start at the first source or at Add layout if the list is empty.
    readonly property Item firstFocus: sourceList.firstControl !== null ? sourceList.firstControl : addRow.focusItem
    // The question a source's Remove asks, shown until it is answered.
    property var question: null
    readonly property Item footer: SaveBar {
        width: parent === null ? root.width : parent.width
        dirty: modifierEditor.edited
        onSave: {
            modifierEditor.save();
            if (!modifierEditor.edited) confirm();
        }
        onDiscard: modifierEditor.discard()
    }
    spacing: Theme.stack.group
    onStatusRevisionChanged: refreshStatus()
    onShellChanged: refreshStatus()
    Keys.onPressed: event => {
        const key = sourceList.keyOf(root.Window.activeFocusItem);
        if (key === "") return;
        if (event.key === Qt.Key_Delete) sourceList.remove(key);
        else if ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_Up || event.key === Qt.Key_Down)) moveSource(key, event.key === Qt.Key_Up ? -1 : 1);
        else return;
        event.accepted = true;
    }

    function refreshStatus() {
        const values = shell === null ? {} : shell.status.values;
        const next = values.catalog === undefined ? ({ state: "pending", layouts: [] }) : values.catalog;
        const key = JSON.stringify(next);
        // Active-layout writes must retain the catalog and its list models.
        if (key === catalogKey) return;
        catalogKey = key;
        catalogStatus = next;
    }

    function addSource() {
        const result = Logic.addSource(sources, catalog[layoutChoice].code, variants[variantChoice].code);
        layoutLimit = !result.ok;
        if (layoutLimit) return;
        saveSources(result.rows);
        if (failedSave === null) {
            addRow.expanded = false;
            addRow.focusItem.forceActiveFocus(Qt.TabFocusReason);
        }
    }

    function useSystemLayout() {
        if (useHyprlandValue("variants") === "ok") useHyprlandValue("layouts");
    }

    function saved(key, reply) {
        // The list owns both writes, even if the variants row is hidden.
        if (key === "layouts" || key === "variants") layoutLimit = false;
        failedSave = Reply.saveRefusal(key === "variants" ? "layouts" : key, reply);
        if (reply !== "ok") console.warn("keyboard: configure " + reply);
        return reply;
    }

    function setValue(key, value) {
        return saved(key, shell.configure.set(key, value));
    }

    function saveSources(rows) {
        const values = Logic.serialize(rows);
        held = sources;
        if (setValue("variants", values.variants) === "ok") setValue("layouts", values.layouts);
        held = null;
    }

    function moveSource(key, delta) { saveSources(Logic.moveSource(sources, sourceList.placeOf(key), delta)); }
    function answer(accepted) {
        const asked = question;
        question = null;
        if (asked !== null) asked.answer(accepted);
    }

    function useHyprlandValue(key) {
        // Variants share the source-list editor, outside this read-only row.
        if (key === "variants") firstFocus.forceActiveFocus(Qt.TabFocusReason);
        return saved(key, shell.configure.unset(key));
    }

    function openSettingsFile() {
        const save = failedSave;
        Reply.openSettingsFile(shell.surfaces, save, result => {
            if (root.failedSave === save) root.failedSave = result;
        });
    }

    function openHyprlandConfig() {
        const reply = shell.tui.edit("hypr/hyprland.lua");
        if (reply !== "ok") console.warn("keyboard: edit " + reply);
    }

    component KeyboardRow: ValueSourceRow {
        property string setting: ""

        width: parent.width
        hyprland: root.shell === null ? null : root.shell.hyprland
        path: root.shell === null ? "" : root.shell.manifest.hyprland.options[setting] || ""
        source: hyprlandValue !== undefined ? "hyprland" : "user"
        userValue: root.shell === null ? undefined : root.shell.settings[setting]
        refusal: root.failedSave?.key === setting ? root.failedSave : null
        onRefusalActivated: root.openSettingsFile()
        onUseHyprlandValue: root.useHyprlandValue(setting)
        onOpenHyprlandConfig: root.openHyprlandConfig()
    }

    Section {
        width: parent.width
        title: "Keyboard layouts"
        KeyboardRow {
            id: layoutSource
            setting: "layouts"
            labelColumn: false
            GroupList {
                width: layoutSource.width
                rowStyle: "settings"
                EntryList {
                    id: sourceList
                    objectName: "inputSources"
                    width: parent.width
                    attached: true
                    rows: Logic.sourceRows(root.sources, root.catalog)
                    onActed: (key, action) => {
                        if (action.key === "system") root.useSystemLayout();
                        else if (action.key === "remove") root.saveSources(Logic.removeSource(root.sources, placeOf(key)));
                        else root.moveSource(key, action.key === "up" ? -1 : 1);
                    }
                    onAsked: question => root.question = question
                }

                Disclosure {
                    id: addRow
                    objectName: "addInputSource"
                    width: parent.width
                    iconName: "plus"
                    text: "Add layout"
                    Loader {
                        width: parent.width
                        active: addRow.expanded
                        visible: active
                        sourceComponent: root.layoutEditor
                    }
                }
            }
        }
        KeyboardRow {
            id: variantSource
            setting: "variants"
            label: "Variants"
            visible: messageKind === "config" || messageKind === "overridden"
        }

        Label {
            visible: root.catalogStatus.state !== "ready"
            width: parent.width
            role: "hint"
            text: root.catalogStatus.state === "failed" ? "VGS could not read the list of keyboard layouts. Restart VGS to read it again." : "Loading the keyboard layouts…"
            wrapMode: Text.Wrap
        }
    }

    // Keep the choices on the page, but build the pickers only while editing.
    readonly property Component layoutEditor: Column {
        width: parent.width
        GroupList {
            rowStyle: "settings"
            FormRow {
                width: parent.width
                label: "Layout"
                Select {
                    id: layoutPicker
                    objectName: "layoutPicker"
                    enabled: root.catalog.length > 0
                    model: root.catalog
                    textRole: "name"
                    currentIndex: root.layoutChoice
                    onActivated: index => { root.layoutChoice = index; root.variantChoice = 0; }
                }
            }
            FormRow {
                width: parent.width
                label: "Variant"
                Select {
                    objectName: "variantPicker"
                    enabled: root.variants.length > 0
                    model: root.variants
                    textRole: "name"
                    currentIndex: root.variantChoice
                    onActivated: index => root.variantChoice = index
                }
            }
        }

        Button {
            objectName: "addSource"
            text: "Add"
            enabled: root.catalog.length > 0
            onClicked: root.addSource()
        }
    }

    // The page scrolls inside its window, so the question stands on its own
    // surface.
    ModalDialog {
        shown: root.question !== null
        title: root.question === null ? "" : root.question.title
        message: root.question === null ? "" : root.question.message
        actions: root.question === null ? [] : root.question.actions
        onAccepted: root.answer(true)
        onRejected: root.answer(false)
    }

    // Reserve the widest supported value so both slider tracks stay aligned.
    Label { id: repeatColumn; visible: false; role: "value"; text: "2000 ms" }
    Section {
        width: parent.width
        title: "Key repeat"
        GroupList {
            rowStyle: "settings"
            Repeater {
                model: [{ key: "repeatRate", label: "Speed", maximum: 200, unit: "/s" }, { key: "repeatDelay", label: "Delay", maximum: 2000, unit: "ms" }]
                KeyboardRow {
                    id: repeatRow
                    required property var modelData
                    width: parent === null ? 0 : parent.width
                    label: modelData.label
                    setting: modelData.key
                    formatValue: value => value + " " + modelData.unit
                    SavedSlider {
                        id: repeatSaved
                        from: 0
                        to: repeatRow.modelData.maximum
                        stepSize: 1
                        shown: root.shell === null ? 0 : repeatRow.shownValue
                        formatValue: value => Math.round(value) + " " + repeatRow.modelData.unit
                        readingWidth: repeatColumn.implicitWidth
                        onSaved: value => { if (root.shell !== null) root.setValue(repeatRow.modelData.key, Math.round(value)); }
                        // The smoke reads the slider by its setting's key.
                        Binding { target: repeatSaved.slider; property: "objectName"; value: repeatRow.modelData.key }
                    }
                }
            }
            FormRow {
                width: parent.width
                label: "Try it"
                TextField { objectName: "repeatTest"; placeholderText: "Hold a key here"; Accessible.name: "Test key repeat" }
            }
        }
    }

    Section {
        width: parent.width
        title: "Modifier keys"
        GroupList {
            rowStyle: "settings"
            KeyboardRow {
                id: optionsSource
                setting: "options"
                label: "Key changes"
                labelColumn: false
                SettingField {
                    id: modifierEditor
                    // The whole row, so its control ends on the group's edge.
                    width: optionsSource.valueRoom
                    key: "options"
                    spec: root.shell === null ? ({}) : root.shell.manifest.schema.options
                    value: optionsSource.shownValue
                    onApply: value => root.setValue("options", value)
                }
            }
            Label {
                width: parent.width
                visible: modifierEditor.customVisible
                role: "hint"
                text: "For other options, type their XKB names with commas between them."
                wrapMode: Text.Wrap
            }
            KeyboardRow {
                id: numlockSource
                setting: "numlockByDefault"
                label: "Num Lock at startup"
                formatValue: value => value ? "On" : "Off"
                Switch {
                    checked: root.shell !== null && numlockSource.shownValue === true
                    onToggled: {
                        const wanted = checked;
                        checked = Qt.binding(() => root.shell !== null && numlockSource.shownValue === true);
                        root.setValue("numlockByDefault", wanted);
                    }
                }
            }
            RowAction {
                text: "Keyboard shortcuts…"
                onClicked: {
                    const reply = root.shell.run.detached(["vgshell", "ipc", "call", "shell", "summon", "window", "vgs.keyhints", "{}"]);
                    if (reply !== "ok") root.shortcutProblem = "VGS could not open Keyboard shortcuts. Try again.";
                }
            }
        }
    }
    Label { visible: root.problem !== ""; width: parent.width; role: "hint"; color: Theme.color.danger; text: root.problem; wrapMode: Text.Wrap }
}
