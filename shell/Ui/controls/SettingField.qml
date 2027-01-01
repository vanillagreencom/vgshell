import QtQuick
import qs.Commons
import qs.Ui

// Draw the least-effort editor for one schema entry. Booleans use Switch.
// Every enum and status-fed string uses Select. Enums draw each option's
// label and write its value. String presets use
// Select. A string's separator makes its presets independently checked
// menu entries that keep their joined string value. When custom values
// are allowed, Custom… follows the presets or the published choices, and
// a configured value no row holds shows under it; for a status-fed string
// "" is the unset value, never a custom one. A custom datetime string
// validates before it writes. A number is the shared number editor's
// (NumberSettingField), and an idle stage's time the page draws with
// IdleTimeField, which composes it. A status-fed select whose entry
// declares `addChoice` ends its
// list with that entry, led by the plus mark, which asks the page to open
// the plugin's screen that adds an offer and stores nothing; one that
// declares `preview` draws a speaker button beside each offer, which asks
// the plugin to play it. A colour uses ColorField, which writes the code
// its picker's Done returns.
//
// Every editor but a text one writes at once. A text editor keeps what is
// typed until it is saved: Enter in it writes it, a loss of focus writes
// nothing, and Escape puts back what the configuration holds. `edited` says
// a text editor holds a text the configuration does not, `save()` writes it
// and `discard()` puts the configuration's back. A text the manager
// refuses, or the custom editor's own check does, stays in its editor, so
// the field stays edited. `edits` is the page's set of unsaved edits
// (EditSet), which the field joins while edited and tells of each write
// of its text the manager accepted. A field that ends in a description or
// an error line takes the room a Field takes under it, as its own last row
// is last in this column and takes none. A description's `link`, which
// the manager judged (PluginLogic.linkError), draws as a link in it and
// asks the page to open it through `openLink`, and a page reference in
// the description (LinkText) asks for its page through `openPage`. A
// `tooltip` joins the help its dotted label opens (FormRow).
Column {
    id: root

    property string pluginId: ""
    property string key: ""
    property bool referenced: false
    property var setupBlock: null
    property var spec: ({})
    property var value
    property var choices: []
    // The manager row resolves the schema's problem from plugin status.
    property string problem: ""
    property bool editable: true
    property string liveReason: ""
    property string disabledReason: ""
    property var unlock: null
    readonly property bool offlineChoice: statusFed && liveReason !== ""
    property var edits: null
    property bool customChosen: false
    property var presetModel: []
    // The custom editor appeared and waits to be brought into view.
    property bool revealPending: false
    readonly property bool numeric: spec.type === "number"
    readonly property bool hasPresets: spec.presets !== undefined && Array.isArray(spec.presets)
    readonly property bool multiple: spec.separator !== undefined
    readonly property var selectedTokens: multiple && heldText !== "" ? heldText.split(spec.separator) : []
    readonly property bool knownSelection: multiple && selectedTokens.every(token => offerIndex(token) >= 0)
    readonly property bool statusFed: spec.optionsFrom !== undefined
    // The row of an enum's options that holds the value, or -1.
    readonly property int optionIndex: spec.type === "enum" ? spec.options.findIndex(option => option.value === value) : -1
    // A status-fed value the published choices do not hold. While the plugin
    // is off, a Select with only live offers gives its reason. A custom
    // value is still available without asking the plugin for choices.
    readonly property bool choiceMissing: statusFed && !customVisible && (selectedOfferIndex < 0 ? !editable || offlineChoice : choices[selectedOfferIndex].missing === true)
    readonly property bool choiceUnread: choiceMissing && !editable
    readonly property string missingText: !choiceMissing ? "" : choiceUnread || offlineChoice ? SettingValues.CHOICE_UNREAD : SettingValues.CHOICE_MISSING
    readonly property bool allowCustom: (hasPresets || statusFed) && spec.allowCustom === true
    readonly property int selectedOfferIndex: offerIndex(value)
    readonly property bool customVisible: numeric ? numberLoader.item !== null && numberLoader.item.customVisible
        : allowCustom && (customChosen || (multiple ? !knownSelection : selectedOfferIndex < 0 && !(statusFed && value === "")))
    readonly property string labelText: spec.label !== undefined ? String(spec.label) : key
    readonly property string hintText: spec.description !== undefined ? String(spec.description) : ""
    readonly property string infoText: spec.info !== undefined ? String(spec.info) : ""
    readonly property string tooltipText: spec.tooltip !== undefined ? String(spec.tooltip) : ""
    readonly property string linkText: spec.link !== undefined ? spec.link.text : ""
    // What the configuration holds, as a text editor shows it.
    readonly property string heldText: value === undefined ? "" : String(value)
    readonly property bool edited: editing(loader.item) || editing(customLoader.item) || editing(numberLoader.item)
    // Whether the field ends in its description or error line, which
    // takes the room under it a Field takes (Theme.subTextRoom). The line
    // stands under the label, above a custom editor.
    readonly property bool subText: numeric ? numberLoader.item !== null && numberLoader.item.subText
        : !customVisible && primary.subText
    // A key/value row: the row under it stands by ink (Field).
    readonly property bool keyValueRow: true
    signal apply(var value)
    signal openLink(var link)
    signal openPage(string page, string tab)
    signal setupActivated(string page, string tab, int reason)
    // The select of a status-fed string opened: the page asks the plugin
    // to read its choices again.
    signal choicesWanted()
    // The entry's `addChoice` was chosen: the page opens its screen, which
    // adds an offer; the field stores nothing.
    signal addWanted()
    // The speaker beside the offer VALUE, its own id, was pressed
    // (`preview`): the page asks the plugin to play it; the field stores
    // nothing.
    signal previewWanted(var value)

    width: parent === null ? implicitWidth : parent.width
    spacing: Theme.field.gap
    bottomPadding: Theme.subTextRoom(subText, Positioner.index, Positioner.isLastItem, parent)

    // A custom editor the field is built with moves no page, as for
    // NumberSettingField: a page builds its fields as it opens, some behind
    // its first frame (FirstView), and a reveal then would scroll it from
    // where it opened. `customVisible` can turn true while the field's
    // properties are assigned, before completion, so only a change after
    // it reveals.
    property bool built: false
    Component.onCompleted: {
        rebuildPresetModel();
        built = true;
    }
    Component.onDestruction: if (edits !== null) edits.forget(root)
    onEditedChanged: if (edits !== null) edits.track(root)
    // A read-only field and a hidden custom row hold no edit.
    onEditableChanged: if (!editable) discard()
    // The number editor reveals and reverts its own custom row.
    onCustomVisibleChanged: {
        if (numeric) return;
        if (customVisible) {
            if (built) revealPending = true;
        }
        else if (editing(customLoader.item)) customLoader.item.revert();
    }
    // The custom editor shows once this column has placed it
    // (Column.positioningComplete). The columns around it and the scroll
    // area's content height settle in the same polish pass, so the reveal
    // waits for the next turn (Qt.callLater) and reads them settled.
    // callLater guards a method by its object and keys it by object and
    // method (Qt 6.9 qqmldelayedcallqueue.cpp), so a destroyed field is
    // never called and each field keeps its own call.
    onPositioningComplete: {
        if (!revealPending) return;
        revealPending = false;
        Qt.callLater(root.revealCustom);
    }
    onSpecChanged: rebuildPresetModel()
    onChoicesChanged: rebuildPresetModel()
    onValueChanged: {
        if (multiple ? knownSelection : offerIndex(value) >= 0) customChosen = false;
        if (loader.item === null || loader.item.listOpen !== true) rebuildPresetModel();
    }

    Connections {
        target: Time
        function onNowChanged() {
            if (root.spec.format === "datetime" && (loader.item === null || loader.item.listOpen !== true))
                root.rebuildPresetModel();
        }
    }

    function rebuildPresetModel() {
        presetModel = root.hasPresets && !root.numeric ? SettingValues.presetRows(root.spec, root.allowCustom, v => Qt.formatDateTime(Time.now, v)) : [];
    }

    function sameValue(a, b) { return a === b; }
    // The row of the presets or the published choices that holds `v`, or -1.
    function offerIndex(v) {
        if (statusFed) return choices.findIndex(option => sameValue(option.value, v));
        return SettingValues.presetIndex(spec, v);
    }

    // Only the clicked token changes. Unknown tokens and their order survive.
    function togglePreset(token) {
        if (!editable) return;
        const next = selectedTokens.indexOf(token) >= 0 ? selectedTokens.filter(held => held !== token) : selectedTokens.concat([token]);
        root.apply(next.join(spec.separator));
    }

    // Lost status choices can expose a stored value without an edit.
    // Only an intentional Custom choice starts a draft.
    function chooseCustom() {
        if (!editable || customChosen) return;
        customChosen = true;
        if (customLoader.item !== null && !editing(customLoader.item)) customLoader.item.prefill();
    }

    function openDescriptionLink() { openLink(spec.link); }
    function openDescriptionPage(page, tab) { openPage(page, tab); }
    // The nearest enclosing ScrollArea scrolls the least distance that
    // shows the custom editor; a field outside one has nothing to scroll.
    // Stopping a plugin removes its runtime choices. The exposed custom
    // editor must leave the page at the Enabled switch the user pressed.
    function revealCustom() {
        if (!customVisible || !editable || (offlineChoice && !customChosen)) return;
        for (let at = parent; at !== null; at = at.parent) {
            if (typeof at.reveal === "function") {
                at.reveal(customField);
                return;
            }
        }
    }
    function editing(editor) { return editor !== null && editor.edited === true; }
    function save() {
        for (const editor of [loader.item, customLoader.item]) if (editing(editor)) editor.save();
        if (editing(numberLoader.item)) numberLoader.item.save();
    }
    function discard() {
        for (const editor of [loader.item, customLoader.item]) if (editing(editor)) editor.revert();
        if (editing(numberLoader.item)) numberLoader.item.discard();
    }
    // Write the text of `input`. The manager's rows come back before
    // `apply` returns, so the value is the typed one exactly when the write
    // was accepted; the editor then shows what the configuration holds, and
    // the set hears of the write.
    function commit(input) {
        const typed = input.text;
        apply(typed);
        if (!sameValue(typed, value)) return;
        input.text = heldText;
        if (edits !== null) edits.wrote();
    }

    // A number: the shared editor, which the page's set hears of through
    // `wrote`.
    Loader {
        id: numberLoader
        width: root.width
        active: root.numeric
        sourceComponent: NumberSettingField {
            width: numberLoader.width
            referenced: root.referenced
            setupBlock: root.setupBlock
            spec: root.spec
            value: root.value
            editable: root.editable
            problem: root.problem
            onApply: value => root.apply(value)
            onWrote: if (root.edits !== null) root.edits.wrote()
            onHintLinkActivated: root.openDescriptionLink()
            onPageActivated: (page, tab) => root.openDescriptionPage(page, tab)
            onSetupActivated: (page, tab, reason) => root.setupActivated(page, tab, reason)
        }
    }

    Field {
        id: primary
        visible: !root.numeric
        width: root.width
        label: root.labelText
        setupBlock: root.numeric ? null : root.setupBlock
        setupEditor: loader.item
        referenced: root.referenced
        info: root.infoText
        labelTooltip: root.tooltipText
        hint: root.missingText !== "" ? root.missingText : root.hintText
        hintLink: root.missingText !== "" ? "" : root.linkText
        error: customLoader.item !== null && customLoader.item.problemText ? customLoader.item.problemText : root.problem
        inline: true
        onHintLinkActivated: root.openDescriptionLink()
        onHintPageActivated: (page, tab) => root.openDescriptionPage(page, tab)
        onInfoPageActivated: (page, tab) => root.openDescriptionPage(page, tab)
        onSetupActivated: (page, tab, reason) => root.setupActivated(page, tab, reason)

        Loader {
            id: loader
            // An explicit Loader width sizes its item too. A toggle keeps
            // its own width inside the allocated value column.
            // https://doc.qt.io/qt-6/qml-qtquick-loader.html#loader-sizing-behavior
            width: sourceComponent === toggle || sourceComponent === unread ? implicitWidth : parent.width
            sourceComponent: root.numeric ? null
                : root.choiceUnread ? unread
                : root.spec.type === "boolean" ? toggle
                : root.spec.type === "enum" || root.spec.optionsFrom !== undefined ? choice
                : root.spec.type === "color" ? colorChoice
                : root.multiple ? multipleChoice
                : root.hasPresets ? presetChoice
                : text
        }
    }

    Field {
        id: customField
        width: root.width
        visible: root.customVisible && !root.numeric
        label: ""
        inline: true

        Loader {
            id: customLoader
            width: parent.width
            active: root.allowCustom && !root.numeric
            sourceComponent: customText
        }
    }

    // Both text editors keep what is typed until it is saved, through the
    // number editor's draft field, which reads this field's `heldText`,
    // `editable` and save().
    Component {
        id: text
        NumberSettingField.DraftField {
            id: input
            function save() { root.commit(input); }
            field: root
            focusPolicy: root.editable ? Qt.StrongFocus : Qt.NoFocus
        }
    }

    Component {
        id: customText
        Column {
            id: custom
            width: parent.width
            spacing: Theme.field.gap
            readonly property string problemCode: root.spec.format === "datetime" ? SettingValues.datetimeFormatProblem(input.text) : ""
            readonly property string problemText: problemCode === "" ? "" : SettingValues.PROBLEM_TEXT[problemCode]
            readonly property bool edited: input.edited
            function save() { if (problemText === "") root.commit(input); }
            function revert() { input.revert(); }
            // Empty defaults have no editable example. Keep the seed in
            // the draft, so Enter saves it and Escape restores heldText.
            function prefill() {
                if (root.heldText !== "" || !root.hasPresets) return;
                const preset = root.spec.presets.find(preset => preset.value !== "");
                if (preset !== undefined) input.text = String(preset.value);
            }

            NumberSettingField.DraftField {
                id: input
                field: root
                error: custom.problemText !== ""
            }

            Label {
                id: preview
                role: "hint"
                visible: root.spec.format === "datetime"
                text: custom.problemText === "" && input.text !== "" ? Qt.formatDateTime(Time.now, input.text) : ""
                width: parent.width
                wrapMode: Text.Wrap
            }
        }
    }

    // An empty item, since a Loader keeps its last size once its component
    // goes null.
    Component {
        id: unread
        Item {}
    }

    Component {
        id: toggle
        Switch {
            size: "sm"
            disabledReason: root.disabledReason
            unlock: root.unlock
            checked: root.value === true
            enabled: root.editable
            onToggled: {
                const wanted = checked;
                checked = Qt.binding(() => root.value === true);
                root.apply(wanted);
            }
        }
    }

    Component {
        id: choice
        Select {
            readonly property bool dynamic: root.statusFed
            // It reads no value, so the Custom… row adds no rebuild on a
            // write.
            // A speaker beside each offer (PluginLogic.settingChoices
            // `offer`), none beside an unavailable stored value.
            readonly property var offers: !dynamic || root.spec.preview !== true ? root.choices
                : root.choices.map(choice => ({ label: choice.label, value: choice.value, offer: choice.offer, preview: choice.offer !== undefined }))
            readonly property var candidates: !dynamic ? root.spec.options
                : root.offlineChoice ? (root.allowCustom ? [{ label: "Custom…", custom: true }] : [])
                : offers.concat(root.allowCustom ? [{ label: "Custom…", custom: true }] : [],
                    root.spec.addChoice === undefined ? [] : [{ label: root.spec.addChoice.label, add: true, icon: "plus" }])
            // Settings rebuilds its rows on unrelated status writes. A
            // searchable Select resets its cursor and scroll on each model
            // replacement. Retain the same list while every offer and action
            // still has the same meaning, including the order of the offers.
            property var searchModel: []
            readonly property var rows: searchable ? searchModel : candidates
            function updateSearchModel() {
                if (!searchable) {
                    searchModel = [];
                    return;
                }
                if (!Array.isArray(candidates)) return;
                if (candidates.length === searchModel.length && candidates.every((row, index) => {
                    const held = searchModel[index];
                    return held.label === row.label && held.value === row.value && held.offer === row.offer
                        && held.preview === row.preview && held.custom === row.custom && held.add === row.add && held.icon === row.icon;
                })) return;
                searchModel = candidates;
            }
            onCandidatesChanged: updateSearchModel()
            onSearchableChanged: updateSearchModel()
            Component.onCompleted: updateSearchModel()
            readonly property int configuredIndex: dynamic ? root.selectedOfferIndex : root.optionIndex
            readonly property int shownIndex: root.offlineChoice ? (root.customVisible ? 0 : -1) : configuredIndex >= 0 ? configuredIndex : root.customVisible ? root.choices.length : -1
            model: rows
            searchable: dynamic && root.spec.searchable === true
            textRole: "label"
            iconRole: "icon"
            actionRole: "preview"
            entryAction: root.spec.preview === true ? { iconName: "volume-2", label: "Play" } : null
            onEntryActionActivated: index => root.previewWanted(rows[index].offer)
            emptyText: dynamic ? "None found yet" : ""
            placeholderText: root.offlineChoice && !root.allowCustom ? (root.heldText === "" ? "None" : "Saved choice")
                : dynamic && root.spec.placeholder !== undefined ? root.spec.placeholder : ""
            currentIndex: shownIndex
            enabled: root.editable
            disabledReason: root.offlineChoice && !root.allowCustom ? root.liveReason : ""
            onOpened: if (dynamic && !root.offlineChoice) root.choicesWanted()
            onActivated: index => {
                const row = rows[index];
                if (dynamic && row.custom === true) {
                    root.chooseCustom();
                    return;
                }
                if (dynamic && row.add === true) {
                    root.addWanted();
                    return;
                }
                root.customChosen = false;
                if (row.value === root.value) return;
                root.apply(row.value);
            }
        }
    }

    Component {
        id: colorChoice
        ColorField {
            value: root.heldText
            enabled: root.editable
            onPicked: value => { if (value !== root.value) root.apply(value); }
        }
    }

    Component {
        id: multipleChoice
        Select {
            id: selection
            width: parent.width
            menu: choicesMenu
            summary: !root.knownSelection ? "Custom…" : root.selectedTokens.length === 0 ? "None selected"
                : root.selectedTokens.length > 2 ? root.selectedTokens.length + " selected"
                : root.selectedTokens.map(token => {
                    const preset = root.spec.presets[root.offerIndex(token)];
                    return preset.label === undefined ? token : preset.label;
                }).join(", ")
            enabled: root.editable

            Menu {
                id: choicesMenu
                Repeater {
                    model: root.spec.presets
                    MenuItem {
                        required property var modelData
                        text: modelData.label === undefined ? modelData.value : modelData.label
                        checked: root.selectedTokens.indexOf(modelData.value) >= 0
                        keepsOpen: true
                        onTriggered: root.togglePreset(modelData.value)
                    }
                }
                MenuItem {
                    text: "Custom…"
                    visible: root.allowCustom
                    onTriggered: root.chooseCustom()
                }
            }
        }
    }

    Component {
        id: presetChoice
        Select {
            model: root.presetModel
            textRole: "label"
            currentIndex: root.selectedOfferIndex >= 0 ? root.selectedOfferIndex : root.allowCustom ? root.presetModel.length - 1 : -1
            enabled: root.editable
            onActivated: index => {
                const chosen = root.presetModel[index];
                if (chosen.custom === true) {
                    root.chooseCustom();
                    return;
                }
                root.customChosen = false;
                if (chosen.value !== root.value) root.apply(chosen.value);
            }
        }
    }
}
