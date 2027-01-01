import QtQuick
import QtQuick.Window as QtWindow
import QtTest
import qs.Commons
import qs.Core
import qs.Ui
import qs.Unit
import "../../shell/plugins/vgs.settings"

Item {
    id: root
    width: 960
    height: 1040

    property var applied: []
    // The private opener: the addresses the fields' description links
    // asked the page to open, in order. No browser starts.
    property var opened: []
    // The pages the fields' page references asked for, as "page/tab".
    property var pages: []

    SettingField {
        id: field
        width: 420
        pluginId: "vgs.clock"
        key: "clockFormat"
        spec: ({
            type: "string",
            label: "Clock format",
            format: "datetime",
            allowCustom: true,
            presets: [
                { value: "HH:mm" },
                { value: "ddd HH:mm" },
                { value: "yyyy-MM-dd HH:mm" }
            ]
        })
        value: "HH:mm"
        onApply: value => root.applied.push(value)
    }

    // A choice whose unset value means nothing is chosen declares a
    // placeholder, which its Select reads while no offer is chosen.
    SettingField {
        id: picked
        y: 120
        width: 420
        pluginId: "vgs.jarvis"
        key: "brain"
        spec: ({ type: "string", label: "Model", optionsFrom: "brains", placeholder: "Pick a model" })
        choices: [{ label: "Alpha", value: "a" }, { label: "Beta", value: "b" }]
        value: ""
    }

    // A field whose description or custom field's description sits under
    // it is followed by a group space, `stack.group`; the last ends at its
    // line.
    Column {
        id: settingRows
        y: 200
        width: 420
        spacing: Theme.stack.row
        SettingField { id: described; key: "interval"; spec: ({ type: "boolean", label: "Check interval", description: "How often it checks." }); value: true }
        SettingField { id: customDescribed; key: "unit"; spec: ({ type: "string", label: "Unit", description: "The unit it shows.", allowCustom: true, presets: [{ value: "kB" }] }); value: "MiB" }
        SettingField { id: following; key: "view"; spec: ({ type: "boolean", label: "View" }); value: false }
        SettingField { id: lastDescribed; key: "last"; spec: ({ type: "boolean", label: "Last", description: "Ends the column." }); value: true }
    }

    // A key field whose description carries a link at its start, so a
    // click at the line's start lands on it, and a custom field whose
    // description carries one too. The error field's error holds its hint
    // link's words, which an error line still draws as no link.
    Column {
        id: linkRows
        y: 360
        width: 420
        spacing: Theme.stack.row
        SettingField {
            id: keyLinked
            key: "voiceAccount"
            spec: ({ type: "boolean", label: "Realtime key", description: "OpenAI API keys gives you a key.", link: { text: "OpenAI API keys", url: "https://platform.openai.com/api-keys" } })
            value: true
            onOpenLink: link => root.opened.push(link.url)
        }
        SettingField {
            id: customLinked
            key: "unit"
            spec: ({ type: "string", label: "Unit", description: "Units listed at the unit guide.", link: { text: "unit guide", url: "https://example.org/units" }, allowCustom: true, presets: [{ value: "kB" }] })
            value: "MiB"
            onOpenLink: link => root.opened.push(link.url)
        }
        Field {
            id: erred
            width: 420
            label: "Erred"
            hint: "Get one at the key page."
            hintLink: "key page"
            error: "The key page refused that key."
        }
    }

    // A field whose description opens with a page reference.
    SettingField {
        id: pageLinked
        y: 960
        width: 420
        key: "model"
        spec: ({ type: "boolean", label: "Model", description: "[Models page](page:acme.models/Details) holds the keys." })
        value: true
        onOpenPage: (page, tab) => root.pages.push(page + "/" + tab)
    }

    // A status-fed choice that takes a custom value: Custom… follows the
    // published choices, and a configured value no choice holds shows
    // under it. Without allowCustom the same value reads as the
    // unavailable row settingChoices adds, and no custom editor shows.
    SettingField {
        id: customFed
        y: 560
        width: 420
        key: "device"
        spec: ({ type: "string", label: "Device", optionsFrom: "devices", allowCustom: true })
        value: ""
        onApply: value => root.applied.push(value)
    }
    SettingField {
        id: plainFed
        y: 620
        width: 420
        key: "device"
        spec: ({ type: "string", label: "Device", optionsFrom: "devices" })
        choices: [{ label: "Alpha", value: "" }, { label: "Beta", value: "b" }, { label: "Saved choice", value: "gone", missing: true }]
        value: "gone"
    }

    // Every enum draws each option's label and writes its value in a Select.
    SettingField {
        id: fewOptions
        x: 480
        y: 220
        width: 420
        key: "mode"
        spec: ({ type: "enum", label: "Mode", options: [{ value: "save-copy", label: "Save and copy" }, { value: "copy", label: "Copy" }, { value: "save", label: "Save" }] })
        value: "copy"
        onApply: value => root.applied.push(value)
    }
    SettingField {
        id: manyOptions
        x: 480
        y: 280
        width: 420
        key: "quality"
        spec: ({ type: "enum", label: "Quality", options: [{ value: "medium", label: "Medium" }, { value: "high", label: "High" }, { value: "very_high", label: "Very high" }, { value: "ultra", label: "Ultra" }] })
        value: "very_high"
        onApply: value => root.applied.push(value)
    }

    // A page taller than its view whose status-fed field sits at the
    // view's bottom edge, so its custom editor appears under that edge.
    ScrollArea {
        id: page
        x: 480
        width: 420
        height: 200
        Column {
            width: page.contentWidth
            Item { width: parent.width; height: 160 }
            SettingField {
                id: pageFed
                key: "device"
                spec: ({ type: "string", label: "Device", optionsFrom: "devices", allowCustom: true })
                choices: [{ label: "Alpha", value: "" }, { label: "Beta", value: "b" }]
                value: ""
            }
            Item { width: parent.width; height: 400 }
        }
    }

    // The same page built with a value no choice holds: its custom editor
    // shows from the start, below the view. It takes its
    // width after it is built, as a FirstView block's Loader hands its item
    // the block's width, so the field lays out again after completion.
    Component {
        id: builtCustomPage
        ScrollArea {
            id: builtArea
            x: 480
            width: 0
            height: 200
            Column {
                width: builtArea.contentWidth
                Item { width: parent.width; height: 400 }
                SettingField {
                    key: "device"
                    spec: ({ type: "string", label: "Device", optionsFrom: "devices", allowCustom: true })
                    choices: [{ label: "Alpha", value: "" }, { label: "Beta", value: "b" }]
                    value: "gone"
                }
                Item { width: parent.width; height: 400 }
            }
        }
    }

    // Schema tooltip metadata joins the label's click-open help. A label
    // wraps and never elides; `probe` takes the labels whose drawn lines the
    // manifest judge's line count must match.
    Column {
        id: labelRows
        y: 700
        width: 420
        spacing: Theme.stack.row
        SettingField { id: unexplained; key: "cursor"; spec: ({ type: "boolean", label: "Include pointer" }); value: true }
        SettingField { id: longLabel; key: "long"; spec: ({ type: "boolean", label: "A label that is far too long for two lines of the room it has beside its switch, even though the switch takes little of the row" }); value: true }
        SettingField { id: probe; key: "probe"; spec: ({ type: "boolean", label: "Probe" }); value: true }
        SettingField { id: explainedChoice; key: "mode"; spec: ({ type: "enum", label: "Result", tooltip: "What a capture does.", options: [{ value: "both", label: "Save and copy" }, { value: "copy", label: "Copy" }] }); value: "both"; onApply: value => root.applied.push(value) }
    }
    Component { id: helpSignalSpy; SignalSpy {} }
    Component {
        id: explainedWindow
        QtWindow.Window {
            width: 420
            height: 160
            color: Theme.color.surface
            // QWindow.active also includes active transients. This boolean
            // field opens no native popup (ModalDialog is the unit Item
            // stand-in), so a non-transient window's active state identifies
            // the actual key receiver, not an earlier Select's window group.
            // https://doc.qt.io/qt-6/qwindow.html#isActive
            // https://doc.qt.io/qt-6/qml-qtquick-window.html#transientParent-prop
            transientParent: null
            property alias setting: explained
            SettingField {
                id: explained
                width: parent.width
                key: "smart"
                spec: ({ type: "boolean", label: "Click to select", tooltip: "A click takes the window under it." })
                value: true
            }
        }
    }

    Component {
        id: committingField
        SettingField {
            width: 420
            // QtTest constructor properties turn arrays into QVariant
            // sequences; decode the schema here as native JavaScript.
            required property string schemaJson
            spec: JSON.parse(schemaJson)
            property var written: []
            onApply: wanted => { written.push(wanted); value = wanted; }
        }
    }

    SettingField {
        id: languages
        x: 480
        y: 350
        width: 420
        key: "languages"
        spec: ({ type: "string", label: "Languages", separator: "+", allowCustom: true, presets: [{ value: "eng", label: "English" }, { value: "deu", label: "German" }, { value: "fra", label: "French" }] })
        value: "eng"
        property bool acceptWrites: true
        onApply: wanted => { root.applied.push(wanted); if (acceptWrites) value = wanted; }
    }

    // A colour setting: its field writes the code its picker's Done
    // returns, and nothing on Cancel or on Done with the held code.
    SettingField {
        id: colored
        x: 480
        y: 440
        width: 420
        key: "tintColor"
        spec: ({ type: "color", label: "Tint colour" })
        value: "#3b82f6"
        onApply: wanted => root.applied.push(wanted)
    }

    // A Settings page over the rest of the window, so its image holds only
    // its own ink on the surface colour.
    Item {
        id: fakePanel
        property var shell: null
        property var plugins: []
        property var installFailures: ({})
        property var capture: null
        function writeKey() { return "ok"; }
        function writeSetting() { return "ok"; }
        function writePlacement() { return "ok"; }
        function setEnabled() { return "ok"; }
        function openTui() { return "ok"; }
        function refreshChoices() {}
        function openLink() {}
        function openPage() {}
        function leave(next) { next(); }
        function replyOf() { return ""; }
        function editorOf() { return null; }
        function tuiKey(name) { return "tui:" + name; }
        function headReplies() { return []; }
    }
    Component {
        id: coveredPage
        Rectangle {
            property alias page: shown
            anchors.fill: parent
            z: 1
            color: Theme.color.surface
            PluginPage {
                id: shown
                width: 520
                height: parent.height
                panel: fakePanel
            }
        }
    }

    // Read-only key/value rows, as a device's details draw them, whose
    // values and hints hold descenders, tall glyphs, both or neither.
    Component {
        id: coveredText
        Rectangle {
            property alias rows: textRows
            anchors.fill: parent
            z: 1
            color: Theme.color.surface
            Column {
                id: textRows
                width: 420
                spacing: Theme.stack.row
                Field { label: "Name"; hint: "Seen here"; inline: true; width: parent.width; Label { role: "value"; text: "desk" } }
                Field { label: "Address"; hint: "Typing jumpy query"; inline: true; width: parent.width; Label { role: "value"; text: "100.64.0.1" } }
                Field { label: "Network"; inline: true; width: parent.width; Label { role: "value"; text: "jpqy.example" } }
                Field { label: "Account"; inline: true; width: parent.width; Label { role: "value"; text: "owner@fixture.example" } }
                Field { label: "State"; inline: true; width: parent.width; Label { role: "value"; text: "100 (connected)" } }
                Field { label: "Type"; inline: true; width: parent.width; Label { role: "value"; text: "ethernet" } }
            }
        }
    }

    // A status-fed select whose entry ends its list with an Add entry and
    // plays each offer (`addChoice`, `preview`).
    Component {
        id: offeringField
        SettingField {
            property var written: []
            property int adds: 0
            property var previews: []
            width: 420
            key: "voiceAccount"
            spec: ({ type: "string", label: "Voice key", optionsFrom: "voiceAccounts", placeholder: "Choose a key", addChoice: { label: "Add a key", tui: "add-voice-key" }, preview: true })
            choices: [{ label: "OpenAI, key 1", value: "k1", offer: "k1" }, { label: "OpenAI, key 2", value: "k2", offer: "k2" }]
            value: "k1"
            onApply: chosen => { written = written.concat([chosen]); }
            onAddWanted: adds += 1
            onPreviewWanted: offer => { previews = previews.concat([offer]); }
        }
    }

    // The Voice list as PluginLogic.settingChoices gives it under the default
    // voice: the first offer stands for the unset "" and carries its own id,
    // and a stored voice no offer holds is listed with none.
    Component {
        id: voiceField
        SettingField {
            property var previews: []
            width: 420
            key: "voice"
            spec: ({ type: "string", label: "Voice", optionsFrom: "voices", preview: true })
            choices: [{ label: "Heart", value: "", offer: "af_heart" }, { label: "Bella", value: "af_bella", offer: "af_bella" }, { label: "Saved choice", value: "af_gone", missing: true }]
            value: ""
            onPreviewWanted: offer => { previews = previews.concat([offer]); }
        }
    }

    // A field over a group list whose first group is a field, `stack.row`
    // apart by their boxes, as a Details row stands over a status list.
    Component {
        id: coveredGroup
        Rectangle {
            property alias rows: groupRows
            anchors.fill: parent
            z: 1
            color: Theme.color.surface
            Column {
                id: groupRows
                width: 420
                spacing: Theme.stack.row
                Field { label: "Above"; inline: true; width: parent.width; Switch { size: "sm" } }
                GroupList {
                    width: parent.width
                    Field { label: "First in list"; inline: true; width: parent.width; Switch { size: "sm" } }
                }
            }
        }
    }

    // A plugin's Details Tools section as PluginPage draws it: requirement
    // rows a Repeater places in a Section.
    Component {
        id: coveredTools
        Rectangle {
            property alias rows: toolRows
            anchors.fill: parent
            z: 1
            color: Theme.color.surface
            Section {
                id: toolRows
                width: 420
                title: "Tools"
                Repeater {
                    model: [
                        { name: "snapper", title: "Snapper", bus: null, state: "present", badge: { text: "Present", tone: "success" }, optional: true, purpose: "Takes a snapshot before each update" },
                        { name: "timeshift", title: "Timeshift", bus: null, state: "missing", badge: { text: "Optional", tone: "info" }, optional: true, purpose: "Takes a snapshot before each update" }
                    ]
                    RequirementRow { required property var modelData; width: toolRows.width; requirement: modelData }
                }
            }
        }
    }

    // A column of bare key/value rows, as the Displays, Capture and Sound
    // panes draw them: a select, a level slider, a level meter, a slider
    // with its reading, a slider, a select, switches, one with a
    // message, and a text value, `spacing` apart by their boxes.
    Component {
        id: coveredBare
        Rectangle {
            property alias rows: bareRows
            property real spacing: 0
            anchors.fill: parent
            z: 1
            color: Theme.color.surface
            Column {
                id: bareRows
                width: 420
                spacing: parent.spacing
                FormRow { label: "Display"; width: parent.width; Select { width: parent.width; model: ["Built-in", "External"] } }
                FormRow { label: "Volume"; width: parent.width; LevelSlider { width: parent.width; iconName: "volume-2"; buttonLabel: "Mute output"; value: 0.5 } }
                FormRow { label: "Level"; width: parent.width; ProgressBar { width: parent.width; value: 0.4 } }
                FormRow { label: "Radius"; width: parent.width; SavedSlider { width: parent.width; from: 0; to: 32; shown: 12; formatValue: value => Math.round(value) + " px" } }
                FormRow { label: "Scale"; width: parent.width; Slider { width: parent.width; from: 0; to: 100; value: 40 } }
                FormRow { label: "Mode"; width: parent.width; Select { width: parent.width; model: ["Extend", "Mirror"] } }
                FormRow { label: "Mute"; width: parent.width; Switch { size: "sm"; checked: true } }
                FormRow { label: "Speed"; warning: "Overridden by policy"; width: parent.width; Switch { size: "sm" } }
                FormRow { label: "Device"; width: parent.width; Label { role: "value"; text: "Analog stereo output" } }
                FormRow { label: "Linked"; width: parent.width; Switch { checked: false } }
            }
        }
    }

    // Rows a Repeater draws from a model a test reorders, as Sound's Apps
    // rows follow a ScriptModel: bare rows, and fields.
    ListModel { id: order }
    Component {
        id: reorderedBare
        Column {
            x: 480
            width: 420
            spacing: Theme.stack.row
            Repeater {
                model: order
                FormRow { required property string name; label: name; width: parent === null ? 0 : parent.width; Switch { size: "sm" } }
            }
        }
    }
    Component {
        id: reorderedFields
        Column {
            x: 480
            width: 420
            spacing: Theme.stack.row
            Repeater {
                model: order
                Field { required property string name; label: name; inline: true; width: parent === null ? 0 : parent.width; Switch { size: "sm" } }
            }
        }
    }

    // A preset select whose stored value, a review command, is wider than
    // its control, between two switches on the surface colour, so the
    // rendered image reads its rows' ink. Both long commands hold hyphens
    // a line could break after; `longPlain` is as long with none,
    // `shortHyphen` fits on one line, and `longWord` holds a word wider
    // than a list entry.
    readonly property string longClaude: "claude --model opus --effort medium --permission-mode default"
    readonly property string longCodex: "codex -m gpt-6.1-sol -c model_reasoning_effort=medium --sandbox workspace-write --ask-for-approval on-request"
    readonly property string longPlain: "gemini review this change with the default model and a medium effort"
    readonly property string shortHyphen: "codex --full-auto"
    readonly property string longWord: "codex --profile /home/avery/.config/codex/profiles/review_profile_for_large_changes_in_monorepos.toml"
    Component {
        id: coveredLong
        Rectangle {
            property alias rows: longRows
            property alias before: longBefore
            property alias long: longField
            property alias after: longAfter
            anchors.fill: parent
            z: 1
            color: Theme.color.surface
            Column {
                id: longRows
                width: 420
                spacing: Theme.stack.row
                SettingField { id: longBefore; key: "before"; spec: ({ type: "boolean", label: "Before" }); value: true }
                SettingField {
                    id: longField
                    key: "reviewCommand"
                    spec: ({ type: "string", label: "Review command", allowCustom: true, presets: [{ value: "", label: "Automatic" }, { value: root.longClaude }, { value: root.longCodex }, { value: root.longPlain }, { value: root.shortHyphen }, { value: root.longWord }] })
                    value: root.longCodex
                }
                SettingField { id: longAfter; key: "after"; spec: ({ type: "boolean", label: "After" }); value: true }
            }
        }
    }
    // A window on the screen a test names, which draws at that screen's
    // scale, for the long value at 2x. The plugin's own Window shadows
    // Qt's.
    Component {
        id: scaledWindow
        QtWindow.Window { width: 480; height: 360; color: Theme.color.surface }
    }
    // A TextEdit lays its text out as a Text of the same width, font and
    // wrap does, and reports where each character went.
    Component {
        id: layoutTwin
        TextEdit { textFormat: TextEdit.PlainText; readOnly: true; visible: false }
    }

    UnitCase {
        function test_warning_keeps_its_dialog_owner_when_the_icon_disappears_data() {
            return [{ tag: "choice", kind: "choice" }, { tag: "numeric", kind: "numeric" },
                { tag: "stacked", kind: "stacked" }];
        }
        function test_warning_keeps_its_dialog_owner_when_the_icon_disappears(data) {
            const block = [{ key: "step", label: "Step", state: "todo", explanation: "Fixture prerequisite",
                pageReference: { page: "acme.fixture", tab: "Settings/step" } }];
            const source = data.kind === "numeric" ? 'SettingField { width: 440; spec: ({ type: "number", label: "Fixture", min: 0, max: 10, step: 1 }); value: 4 }'
                : data.kind === "stacked" ? 'Field { width: 440; label: "Fixture"; inline: false; setupEditor: editor; Switch { id: editor } }'
                : 'SettingField { width: 440; spec: ({ type: "boolean", label: "Fixture" }); value: true }';
            const editor = Qt.createQmlObject('import QtQuick\nimport qs.Ui\n' + source, root);
            try {
                verify(renderedFrame(editor));
                verify(!descendants(editor).some(item => item instanceof SetupWarning),
                    "a row without a blocker does not allocate the warning");
                editor.setupBlock = block;
                verify(renderedFrame(editor));
                const loadedWarning = () => descendants(editor).find(item => item instanceof SetupWarning && item.setupBlock !== null && item.editor !== null);
                tryVerify(() => loadedWarning() !== undefined, 2000, "the field's actual editor and setup warning are loaded");
                const warning = loadedWarning();
                const icon = descendants(warning).find(item => item instanceof IconButton);
                icon.clicked();
                compare(warning.opened, true);
                editor.setupBlock = null;
                compare(warning.opened, true);
                compare(icon.visible, false);
                compare(warning.width, 0);
                warning.follow("step", true);
                compare(warning.opened, true);
                verify(warning.refusal !== "");
                editor.visible = false;
                compare(warning.opened, false, "hiding the row unmaps the modal without waiting for dismissal");
                compare(warning.returning, false);
            } finally { editor.destroy(); }
        }
        name: "settingfield"
        when: windowShown

        function init() {
            UnitTheme.reset();
            root.applied = [];
            root.opened = [];
            field.value = "HH:mm";
            picked.value = "";
            customFed.choices = [{ label: "Alpha", value: "" }, { label: "Beta", value: "b" }];
            customFed.value = "";
            customFed.customChosen = false;
            pageFed.value = "";
            pageFed.customChosen = false;
            page.contentY = 0;
            languages.acceptWrites = true;
            languages.editable = true;
            languages.value = "eng";
            languages.customChosen = false;
            colored.value = "#3b82f6";
            colored.editable = true;
            Time.now = new Date(2026, 8, 30, 20, 34, 0);
        }

        function descendants(item) {
            const found = [item];
            for (let i = 0; i < found.length; i++)
                for (const child of found[i].children || []) found.push(child);
            return found;
        }

        // The bottom of the row box that draws TEXT as its message.
        function rowBottom(field, text) {
            const line = displayedTextItems(field).find(child => child.role === "hint" && displayedText(child) === text);
            const row = descendants(field).find(child => child.objectName === "fieldRow" && child.messageItem === line);
            return row.mapToItem(settingRows, 0, row.boxHeight).y;
        }

        function test_a_group_space_follows_a_description() {
            verify(customDescribed.customVisible, "the custom field shows");
            tryVerify(() => customDescribed.y - rowBottom(described, "How often it checks.") === Theme.stack.group, 1000, "the field after a description");
compare(following.y - customDescribed.y - customDescribed.height, settingRows.spacing, "the field after a custom editor");
            verify(rowBottom(customDescribed, "The unit it shows.") < customDescribed.y + customDescribed.height, "whose description stands above it");
            compare(settingRows.height, rowBottom(lastDescribed, "Ends the column."), "the column's end after its last field");
        }

        // A description is separate from the field's label-help link.
        function linkOf(item) {
            return displayedTextItems(item).find(child => child instanceof LinkText && !(child instanceof InfoButton));
        }

        function test_a_description_link_opens_its_address_by_pointer() {
            const link = linkOf(keyLinked);
            verify(link !== undefined, "the description draws through a link text");
            compare(link.text, "OpenAI API keys gives you a key.");
            verify(link.linked, "the link's words are a link");
            mouseClick(link, 4, link.height / 2);
            compare(root.opened, ["https://platform.openai.com/api-keys"], "a click opens the address");
            mouseClick(link, link.width - 4, link.height / 2);
            compare(root.opened, ["https://platform.openai.com/api-keys"], "a click past the link's words opens nothing");
        }

        function test_a_description_link_opens_its_address_by_keyboard_data() {
            return [
                { tag: "wide", width: 640, stacked: false },
                { tag: "stacked", width: 280, stacked: true }
            ];
        }

        function test_a_description_link_opens_its_address_by_keyboard(data) {
            linkRows.width = data.width;
            try {
                const link = linkOf(keyLinked);
                const toggle = descendants(keyLinked).find(child => child instanceof Switch && child.visible);
                verify(toggle !== undefined);
                tryCompare(link, "width", data.stacked ? data.width : data.width - toggle.width - Theme.field.labelGap);
                compare(link.mapToItem(keyLinked, 0, 0).x, 0);
                compare(toggle.mapToItem(keyLinked, 0, 0).x, data.stacked ? 0 : data.width - toggle.width);
                verify(toggle.width < link.width, "the switch keeps its compact width");
                verify(link.activeFocusOnTab, "the link is a Tab stop");
                link.forceActiveFocus(Qt.TabFocusReason);
                keyClick(Qt.Key_Return);
                keyClick(Qt.Key_Enter);
                compare(root.opened, ["https://platform.openai.com/api-keys", "https://platform.openai.com/api-keys"], "Return and Enter open the address");
            } finally {
                linkRows.width = 420;
            }
        }

        function test_a_description_page_reference_asks_for_its_page() {
            root.pages = [];
            const link = linkOf(pageLinked);
            verify(link !== undefined && link.linked, "the reference's words are a link");
            mouseClick(link, 4, link.height / 2);
            compare(root.pages, ["acme.models/Details"], "a click asks for the page and tab");
            compare(root.opened, [], "and opens no address");
        }

        function test_a_custom_field_description_link_opens_its_address() {
            verify(customLinked.customVisible, "the custom field shows");
            const link = linkOf(customLinked);
            verify(link !== undefined && link.linked, "the custom field's description draws its link");
            link.forceActiveFocus(Qt.TabFocusReason);
            keyClick(Qt.Key_Return);
            compare(root.opened, ["https://example.org/units"]);
        }

        function test_a_field_without_a_link_draws_none() {
            const link = linkOf(described);
            verify(link !== undefined, "a description draws through a link text");
            verify(!link.linked, "a description without a link draws none");
            verify(!link.activeFocusOnTab, "and takes no Tab stop");
        }

        function test_an_error_line_carries_no_link() {
            const link = linkOf(erred);
            compare(link.text, "The key page refused that key.");
            verify(!link.linked, "the error line draws no link");
        }

        // The colour field `owner` draws and its picker.
        function colorParts(owner) {
            const box = descendants(owner).find(child => child instanceof ColorField);
            return { box: box, picker: descendants(box).find(child => child instanceof ColorPicker) };
        }
        // The open picker's hex field and Cancel button. A hidden popup
        // holds its items off its window until it shows
        // (stand-ins/PopupWindow.qml), so they are found once it is open.
        function pickerParts(picker) {
            let window = null;
            for (let i = 0; i < picker.resources.length; i++)
                if (picker.resources[i].anchor !== undefined) window = picker.resources[i];
            const items = descendants(window.contentItem);
            return { hex: items.find(item => item instanceof TextField),
                cancel: items.find(item => item instanceof Button && item.text === "Cancel") };
        }

        function test_a_colour_setting_writes_the_picked_code_data() {
            return [
                { tag: "a new code", typed: "a0b1c2", applied: ["#a0b1c2"] },
                { tag: "the held code", typed: "3b82f6", applied: [] },
                { tag: "cancel", typed: "a0b1c2", cancel: true, applied: [] }
            ];
        }
        function test_a_colour_setting_writes_the_picked_code(data) {
            const parts = colorParts(colored);
            verify(parts.box !== undefined, "a colour entry draws a colour field");
            compare(parts.box.code, "#3b82f6", "the field shows the stored code");
            try {
                parts.box.openPicker();
                tryCompare(parts.picker, "opened", true);
                const open = pickerParts(parts.picker);
                open.hex.Window.window.requestActivate();
                tryCompare(open.hex, "activeFocus", true);
                tryCompare(open.hex, "selectedText", "#3b82f6");
                for (const letter of data.typed) keyClick(letter);
                if (data.cancel) open.cancel.clicked();
                else keyClick(Qt.Key_Return);
                tryCompare(parts.picker, "opened", false);
                compare(root.applied, data.applied);
            } finally {
                // The offscreen platform gives the focus back to no window
                // when the popup closes, and the owner's window the shell's
                // Compositor activates is none here (stand-ins/QsWindow.qml),
                // so the later keyboard cases need this window active.
                if (parts.picker.opened) parts.picker.close();
                root.Window.window.requestActivate();
                tryCompare(root.Window.window, "active", true);
            }
        }

        function test_a_read_only_colour_setting_opens_nothing() {
            colored.editable = false;
            const parts = colorParts(colored);
            compare(parts.box.enabled, false);
            parts.box.openPicker();
            compare(parts.picker.opened, false);
        }

        function selectOf(item) {
            return descendants(item).find(child => String(child).indexOf("Select") === 0);
        }

        function languageMenu() {
            const button = descendants(languages).find(child => String(child).indexOf("Select") === 0 && child.listOpen !== undefined);
            verify(button !== undefined, "joined presets draw a select");
            return descendants(button).find(child => typeof child.items === "function" && typeof child.toggle === "function");
        }

        function checkedLanguages(menu) {
            return menu.items().filter(item => item.checked).map(item => item.modelData.value);
        }

        function test_joined_values_load_without_writes_data() {
            return [
                { tag: "saved pair", value: "deu+fra", checked: ["deu", "fra"], custom: false },
                { tag: "old pair", value: "eng+deu", checked: ["eng", "deu"], custom: false },
                { tag: "custom order", value: "fra+lat+deu", checked: ["deu", "fra"], custom: true },
                { tag: "empty", value: "", checked: [], custom: false }
            ];
        }

        function test_joined_values_load_without_writes(data) {
            languages.value = data.value;
            compare(checkedLanguages(languageMenu()), data.checked);
            compare(languages.customVisible, data.custom);
            compare(root.applied, []);
            compare(languages.value, data.value);
        }

        function test_language_ticks_write_joined_values_and_keep_the_menu_open() {
            const menu = languageMenu();
            menu.open("key");
            try {
                menu.items()[0].clicked();
                menu.items()[1].clicked();
                menu.items()[2].clicked();
                compare(root.applied, ["", "deu", "deu+fra"]);
                compare(languages.value, "deu+fra");
                compare(checkedLanguages(menu), ["deu", "fra"]);
                compare(languages.customVisible, false);
                compare(menu.opened, true);
                menu.move(1);
                compare(root.applied, ["", "deu", "deu+fra"]);
            } finally { menu.close(); }
        }

        function test_language_ticks_preserve_custom_order_and_refused_writes() {
            const menu = languageMenu();
            languages.value = "fra+lat+deu";
            menu.items()[1].clicked();
            menu.items()[0].clicked();
            compare(languages.value, "fra+lat+eng");
            compare(root.applied, ["fra+lat", "fra+lat+eng"]);
            languages.acceptWrites = false;
            menu.items()[2].clicked();
            compare(languages.value, "fra+lat+eng");
            compare(checkedLanguages(menu), ["eng", "fra"]);
            languages.editable = false;
            menu.items()[0].clicked();
            compare(root.applied, ["fra+lat", "fra+lat+eng", "lat+eng"]);
        }

        function test_a_short_enum_draws_a_select_data() {
            return [
                { tag: "two options", field: explainedChoice, labels: ["Save and copy", "Copy"], selected: 0, choice: 1, value: "copy" },
                { tag: "three options", field: fewOptions, labels: ["Save and copy", "Copy", "Save"], selected: 1, choice: 0, value: "save-copy" }
            ];
        }

        function test_a_short_enum_draws_a_select(data) {
            const select = selectOf(data.field);
            verify(select !== undefined, "every enum draws as a Select");
            compare(select.model.map(row => row.label), data.labels);
            compare(select.currentIndex, data.selected);
            select.choose(data.choice);
            compare(root.applied, [data.value]);
            compare(select.currentIndex, data.selected, "the Select follows what the configuration holds");
        }

        function test_a_long_enum_draws_labels_and_writes_values() {
            const select = selectOf(manyOptions);
            verify(select !== undefined, "four options draw as a Select");
            compare(select.contentItem.text, "Very high", "the Select reads the stored value's label");
            compare(select.model.map(row => row.label), ["Medium", "High", "Very high", "Ultra"], "each row reads its option's label");
            select.choose(3);
            compare(root.applied, ["ultra"], "a row writes its option's value");
            compare(select.currentIndex, 2, "the Select follows what the configuration holds");
        }

        function selectListWindow(owner) {
            let window = null;
            for (let i = 0; i < owner.resources.length; i++)
                if (owner.resources[i].anchor !== undefined) window = owner.resources[i];
            return window;
        }

        function selectList(owner) {
            return owner.frame.view;
        }

        function closeSelectPopup(owner) {
            const window = selectListWindow(owner);
            verify(window !== null);
            window.visible = false;
            tryCompare(owner, "listOpen", false);
        }

        function test_searchable_dynamic_choices_keep_the_original_value() {
            const request = new XMLHttpRequest();
            request.open("GET", Qt.resolvedUrl("../../shell/plugins/vgs.clock/manifest.json"), false);
            request.send();
            const spec = JSON.parse(request.responseText).schema.timeZone;
            const made = createTemporaryObject(committingField, root, { schemaJson: JSON.stringify(spec), value: "" });
            verify(made !== null);
            const choices = [{ label: "UTC", value: "" }, { label: "Automatic", value: "automatic" },
                { label: "Asia/Tokyo", value: "Asia/Tokyo" }, { label: "Asia/Seoul", value: "Asia/Seoul" }];
            made.choices = choices;
            const select = selectOf(made);
            verify(select.searchable);
            verify(!selectOf(plainFed).searchable);
            select.openList();
            select.searchText = "asia";
            const list = selectList(select);
            tryCompare(list, "count", 2);
            list.highlightIndex = 1;
            made.choices = JSON.parse(JSON.stringify(choices));
            compare(list.highlightIndex, 1, "an equivalent model preserves the highlighted match");
            compare(select.sourceIndex(list.highlightIndex), 3);
            made.choices = choices.slice(0, 3);
            tryCompare(list, "count", 1);
            select.searchText = "tokyo";
            tryCompare(selectList(select), "count", 1);
            select.choose(select.sourceIndex(0));
            compare(made.written, ["Asia/Tokyo"]);
        }

        function test_unset_choice_reads_its_placeholder() {
            const select = selectOf(picked);
            verify(select !== undefined, "the choice Select exists");
            compare(select.contentItem.text, picked.spec.placeholder, "unset, the Select reads the placeholder");
            compare(select.Accessible.name, picked.spec.placeholder, "unset, the Select is named by the placeholder");
            verify(Qt.colorEqual(select.contentItem.color, Theme.textField.placeholder), "the placeholder draws dimmed");
            picked.value = picked.choices[1].value;
            tryCompare(select.contentItem, "text", picked.choices[1].label, 1000, "a chosen value reads its offer");
            compare(select.Accessible.name, picked.choices[1].label, "a chosen value names its offer");
            verify(!Qt.colorEqual(select.contentItem.color, Theme.textField.placeholder), "a chosen value draws undimmed");
        }

        function test_unset_choice_opens_with_nothing_highlighted() {
            const select = selectOf(picked);
            select.openList();
            const list = selectList(select);
            tryVerify(() => list.itemAtIndex(0) !== null, 1000, "the choice list builds entries");
            compare(list.highlightIndex, -1, "an unset choice opens with no entry highlighted");
            list.Window.window.requestActivate();
            list.forceActiveFocus();
            tryCompare(list.Window, "active", true);
            tryCompare(list, "activeFocus", true);
            keyClick(Qt.Key_Down);
            compare(list.highlightIndex, 0, "Down moves to the first entry");
            keyClick(Qt.Key_Escape);
            tryCompare(select, "listOpen", false);
            compare(picked.value, "", "moving the highlight chooses nothing");
        }

        function test_open_datetime_list_keeps_highlight_across_clock_tick() {
            const select = selectOf(field);
            verify(select !== undefined, "the preset Select exists");
            select.openList();
            const list = selectList(select);
            tryVerify(() => list.itemAtIndex(0) !== null, 1000, "the preset list builds entries");
            list.Window.window.requestActivate();
            list.forceActiveFocus();
            tryCompare(list.Window, "active", true);
            tryCompare(list, "activeFocus", true);
            tryVerify(() => list.itemAtIndex(2) !== null, 1000, "the preset list builds the target entry");
            keyClick(Qt.Key_Down);
            keyClick(Qt.Key_Down);
            compare(list.highlightIndex, 2);
            Time.now = new Date(2026, 8, 30, 20, 35, 0);
            compare(list.highlightIndex, 2, "a clock tick does not reset the highlighted preset");
            keyClick(Qt.Key_Return);
            tryCompare(select, "listOpen", false);
            compare(root.applied, ["yyyy-MM-dd HH:mm"]);
        }

        // The text of the custom editor `owner` shows, or null.
        function shownCustomText(owner) {
            const input = descendants(owner).find(child => child instanceof TextInput && child.visible);
            return input === undefined ? null : input.text;
        }

        function test_a_custom_status_choice_lists_its_choices_then_custom() {
            const select = selectOf(customFed);
            compare(select.count, customFed.choices.length + 1, "one row follows the published choices");
            compare(JSON.stringify(select.model.slice(0, customFed.choices.length)), JSON.stringify(customFed.choices), "the published choices lead in order");
            compare(select.model[customFed.choices.length].custom, true, "the last row is Custom…");
            compare(select.currentIndex, 0, "the unset value reads as the first offer");
            verify(!customFed.customVisible, "an offered value opens no custom editor");
            compare(shownCustomText(customFed), null);
        }

        function test_choosing_custom_opens_the_editor_and_writes_nothing() {
            const select = selectOf(customFed);
            customFed.value = "b";
            select.choose(customFed.choices.length);
            verify(customFed.customVisible, "Custom… opens the custom editor");
            compare(shownCustomText(customFed), "b", "status-fed Custom retains the configured choice");
            compare(root.applied, [], "choosing Custom… writes nothing");
            compare(select.currentIndex, 1, "an offered value keeps its own row");
            customFed.value = "";
            verify(!customFed.customVisible, "a write of an offered value closes the custom editor");
            select.choose(customFed.choices.length);
            compare(shownCustomText(customFed), "", "status-fed choices supply no preset seed");
            select.choose(1);
            verify(!customFed.customVisible, "choosing an offer closes the custom editor");
            compare(root.applied, ["b"], "choosing an offer writes its value");
        }

        function test_custom_prefill_is_an_unsaved_draft_data() {
            const presetString = { type: "string", allowCustom: true, presets: [
                { value: "" }, { value: "first --option" }, { value: "second --option" }
            ] };
            return [
                { tag: "first nonempty preset", spec: presetString, held: "", seed: "first --option" },
                { tag: "chosen preset", spec: presetString, held: "second --option", seed: "second --option" },
                { tag: "saved custom", spec: presetString, held: "custom --option", seed: "custom --option" },
                { tag: "unbounded number", spec: { type: "number", allowCustom: true, presets: [{ value: 0 }, { value: 30 }] }, held: 0, seed: "0" },
                { tag: "bounded slider", spec: { type: "number", allowCustom: true, min: 0, max: 60, presets: [{ value: 0 }, { value: 30 }] }, held: 0, bounded: true },
                { tag: "no nonempty preset", spec: { type: "string", allowCustom: true, presets: [{ value: "" }] }, held: "", seed: "" }
            ];
        }

        function test_custom_prefill_is_an_unsaved_draft(data) {
            const made = createTemporaryObject(committingField, root, { schemaJson: JSON.stringify(data.spec), value: data.held });
            verify(made !== null);
            tryVerify(() => selectOf(made) !== undefined);
            const select = selectOf(made);
            select.choose(select.count - 1);
            if (data.bounded === true) {
                verify(made.customVisible);
                compare(shownCustomText(made), null, "bounded Custom keeps its slider");
                verify(descendants(made).some(child => String(child).indexOf("Slider") === 0));
                compare(made.written, []);
                return;
            }
            const input = descendants(made).find(child => child instanceof TextInput && child.visible);
            verify(input !== undefined);
            compare(input.text, data.seed, "Custom starts from the chosen value or the first nonempty own preset");
            compare(made.value, data.held, "opening Custom stores nothing");
            compare(made.written, []);
            input.forceActiveFocus();
            keyClick(Qt.Key_Escape);
            compare(input.text, String(data.held), "Escape drops the seeded draft");
            compare(made.written, []);
            verify(!made.edited);
            select.choose(0);
            made.value = data.held;
            made.written = [];
            select.choose(select.count - 1);
            compare(input.text, data.seed, "reopening starts a new draft");
            made.editable = false;
            compare(input.text, String(data.held), "a read-only field drops the draft");
            verify(!made.edited);
            made.editable = true;
            select.choose(0);
            made.value = data.held;
            made.written = [];
            select.choose(select.count - 1);
            const saved = data.seed !== String(data.held) ? data.seed : data.spec.type === "number" ? "31" : data.seed + " edited";
            input.text = saved;
            select.choose(select.count - 1);
            compare(input.text, saved, "choosing Custom again preserves entered text");
            input.forceActiveFocus();
            keyClick(Qt.Key_Return);
            compare(made.value, data.spec.type === "number" ? Number(saved) : saved);
            compare(made.written, [made.value], "Enter saves the draft");
            verify(!made.edited);
        }

        function test_custom_prefill_requires_an_editable_custom_choice_data() {
            const request = new XMLHttpRequest();
            request.open("GET", Qt.resolvedUrl("../../shell/plugins/vgs.jarvis/manifest.json"), false);
            request.send();
            const home = JSON.parse(request.responseText).schema.home;
            request.open("GET", Qt.resolvedUrl("../../shell/plugins/vgs.clock/manifest.json"), false);
            request.send();
            const calendar = JSON.parse(request.responseText).schema.calendarUrl;
            return [
                { tag: "read-only Custom", editable: false, statusFed: false, spec: { type: "string", allowCustom: true, presets: [{ value: "" }, { value: "example" }] } },
                { tag: "choices cleared", editable: true, statusFed: true, spec: home },
                { tag: "plugin disabled clears choices", editable: false, statusFed: true, spec: home },
                { tag: "initially visible blank calendar URL", editable: true, statusFed: false, spec: calendar, visibleInitially: true, typed: "https://calendar.example.org/" }
            ];
        }

        function test_custom_prefill_requires_an_editable_custom_choice(data) {
            // Plugin disable clears Jarvis's Home folder choices while its
            // stored folder remains. That reveals a row, not a Custom choice.
            const held = data.statusFed ? "chosen-home" : "";
            const made = createTemporaryObject(committingField, root, { schemaJson: JSON.stringify(data.spec), value: held });
            verify(made !== null);
            made.choices = [{ label: "Chosen home", value: held }];
            compare(made.customVisible, data.visibleInitially === true);
            const input = descendants(made).find(child => child instanceof TextInput);
            verify(input !== undefined);
            if (data.typed !== undefined) input.text = data.typed;
            made.editable = data.editable;
            if (data.statusFed) made.choices = [];
            else selectOf(made).choose(selectOf(made).count - 1);
            compare(input.text, data.typed === undefined ? held : data.typed, "a read-only or unchosen row gets no seed, and an entered draft survives Custom");
            compare(input.readOnly, !data.editable);
            compare(made.customChosen, data.typed !== undefined);
            compare(made.edited, data.typed !== undefined);
            compare(made.written, []);
            compare(made.customVisible, data.statusFed || data.visibleInitially === true, "a lost or custom stored value remains visible");
        }

        function test_a_value_no_choice_holds_shows_under_custom() {
            const select = selectOf(customFed);
            customFed.value = "gone";
            tryCompare(select, "currentIndex", customFed.choices.length, 1000, "the select reads Custom…");
            verify(customFed.customVisible, "the custom editor shows");
            compare(shownCustomText(customFed), "gone", "the editor holds the configured value");
            customFed.value = "";
            customFed.choices = [];
            verify(!customFed.customVisible, "the unset value is never a custom one");
            compare(select.currentIndex, -1, "an unset value with no offers reads no row");
        }

        // The bottom of the custom editor's text box in the page's view.
        function customBottomInView() {
            const input = descendants(pageFed).find(child => child instanceof TextInput && child.visible);
            return input === undefined ? Infinity : input.mapToItem(page, 0, input.height).y;
        }

        function test_an_appearing_custom_editor_scrolls_into_view() {
            verify(customBottomInView() === Infinity, "no custom editor shows at first");
            pageFed.value = "gone";
            tryVerify(() => customBottomInView() <= page.height && page.contentY > 0, 1000, "a value no choice holds brings its editor into view");
            page.contentY = 0;
            pageFed.value = "";
            verify(!pageFed.customVisible);
            selectOf(pageFed).choose(pageFed.choices.length);
            tryVerify(() => customBottomInView() <= page.height && page.contentY > 0, 1000, "choosing Custom… brings its editor into view");
        }

        function test_a_custom_editor_built_with_its_field_moves_no_page() {
            const built = createTemporaryObject(builtCustomPage, root);
            verify(built !== null);
            const field = descendants(built).find(child => child instanceof SettingField);
            verify(field.customVisible, "the stored value shows its custom editor");
            built.width = 420;
            verify(waitForPolish(built));
            verify(renderedFrame(built));
            wait(0);
            compare(built.contentY, 0, "a page that builds the field keeps where it opened");
        }

        function test_a_custom_editor_in_view_moves_no_page() {
            page.contentY = 120;
            pageFed.value = "gone";
            tryVerify(() => pageFed.customVisible && !pageFed.revealPending, 1000, "the editor is laid out");
            wait(0);
            compare(page.contentY, 120, "an editor the view already shows scrolls nothing");
            verify(customBottomInView() < page.height, "the editor shows");
        }

        function labelOf(owner) {
            return semanticLabelItems(owner).find(child => child.objectName === "fieldLabel");
        }

        function test_schema_tooltip_metadata_opens_as_label_help() {
            const fixture = createTemporaryObject(explainedWindow, null);
            verify(fixture !== null);
            const explained = fixture.setting;
            fixture.visible = true;
            const label = labelOf(explained);
            verify(label instanceof InfoButton);
            compare(label.info, explained.spec.tooltip);
            verify(!descendants(label).some(child => String(child).indexOf("Tooltip") === 0));
            compare(label.activeFocusOnTab, true);
            verify(label.enabled, "the help label accepts input");
            verify(label.linked, "tooltip metadata makes the label a link");
            compare(label.text, explained.spec.label);
            compare(label.link, label.text, "the help target is the plain label, not its drawn markup");
            compare(label.Window.window, fixture);
            compare(fixture.transientParent, null);
            const clicks = createTemporaryObject(helpSignalSpy, root, { target: label, signalName: "clicked" });
            const activations = createTemporaryObject(helpSignalSpy, root, { target: label, signalName: "activated" });
            verify(clicks !== null && activations !== null);
            try {
                fixture.requestActivate();
                tryCompare(fixture, "active", true);
                label.forceActiveFocus(Qt.TabFocusReason);
                tryCompare(label, "activeFocus", true);
                compare(fixture.activeFocusItem, label);
                verify(label.linked, "the label keeps its link while taking focus");
                compare(label.infoOpen, false, "focus does not open help");
                keyClick(Qt.Key_Return);
                compare(clicks.count, 1, "Return reaches the focused label's key handler");
                compare(activations.count, 1, "the clicked help label emits its action");
                compare(label.info, explained.spec.tooltip, "activation keeps the help metadata");
                compare(label.infoOpen, true);
                compare(explained.value, true, "opening help leaves the setting unchanged");
            } finally {
                label.closeInfo();
                fixture.visible = false;
            }
            compare(labelOf(unexplained).activeFocusOnTab, false);
        }

        function test_a_long_label_wraps_and_never_elides() {
            const label = labelOf(longLabel);
            verify(label.lineCount > 2, "the label wraps past two lines");
            compare(label.labelItem.truncated, false, "the label elides");
            // The row box, which a row stood under another by ink may
            // overlap, holds the label.
            verify(label.parent.objectName === "fieldRow" && label.parent.height >= label.implicitHeight, "the row holds every line");
        }

        // The manifest's conservative allowance fits a line of wide
        // capitals at the default theme, including with dotted help.
        function test_the_judge_line_allowance_fits_one_drawn_line_data() {
            return [
                { tag: "plain", info: false, characters: PluginLogic.LABEL_LINE_CHARACTERS },
                { tag: "with dotted help", info: true, characters: PluginLogic.LABEL_LINE_CHARACTERS }
            ];
        }

        function test_the_judge_line_allowance_fits_one_drawn_line(data) {
            const spec = { type: "boolean", label: "M".repeat(data.characters) };
            if (data.info) spec.info = "Why it matters.";
            probe.spec = spec;
            tryCompare(labelOf(probe), "lineCount", 1, 2000, data.characters + " characters");
        }

        // The judge's line count of a label is the most it draws, since
        // sentence case is narrower than its count allows: a line breaks
        // after a space or after a hyphen no digit follows.
        function test_the_judge_counts_the_drawn_lines_data() {
            return [
                { tag: "one line", label: "Include pointer" },
                { tag: "a space break", label: "Click to select a window or display" },
                { tag: "a hyphen break", label: "Review third-party packages" },
                { tag: "a hyphen break with dotted help", label: "Use third-party keys", info: true },
                { tag: "a hyphen before a digit keeps its word", label: "Aaaa bbbbbbbbbbb-10 ccccccccccccc" },
                { tag: "three lines", label: "Trim and level finished recordings" }
            ];
        }

        function test_the_judge_counts_the_drawn_lines(data) {
            const spec = { type: "boolean", label: data.label };
            if (data.info === true) spec.info = "Why it matters.";
            probe.spec = spec;
            const characters = PluginLogic.LABEL_LINE_CHARACTERS;
            tryVerify(() => labelOf(probe).text === data.label && labelOf(probe).lineCount <= PluginLogic.labelLines(data.label, characters), 2000);
        }

        // A plugin's row whose settings hold each control a Settings row
        // draws, in GROUP ("" for none): a slider, a segmented control, a
        // select, a switch, a select with a description and two switches,
        // the first with its stored key's line under it. A group follows its bar widget's Show on the bar switch, a
        // SettingField of its own.
        function controlRow(group) {
            const at = spec => group === "" ? spec : Object.assign({ group: group }, spec);
            const four = [{ value: "a", label: "Alpha" }, { value: "b", label: "Beta" }, { value: "c", label: "Gamma" }, { value: "d", label: "Delta" }];
            const schema = {
                interval: at({ type: "number", label: "Interval", min: 1, max: 60 }),
                view: at({ type: "enum", label: "View", options: [{ value: "compact", label: "Compact" }, { value: "full", label: "Full" }] }),
                sort: at({ type: "enum", label: "Sort", options: four }),
                colour: at({ type: "boolean", label: "Colour" }),
                number: at({ type: "enum", label: "Number", description: "How the bar picks one number", options: four }),
                after: at({ type: "boolean", label: "After" }),
                last: at({ type: "boolean", label: "Last" })
            };
            const status = {
                afterKeys: { type: "presenceList", label: "After keys", setting: "after" },
                numberKeys: { type: "presenceList", label: "Number keys", setting: "number", hint: "Keys come from the bar" }
            };
            return {
                id: "acme.rows", name: "Rows", version: "1.0.0", description: "", author: "", license: "", icon: "package",
                source: "bundled", enabled: true, alwaysOn: false, placed: true, kinds: ["service"], capabilities: [],
                builtins: group === "" ? [] : [{ id: "acme.rows.bar", name: group, placed: true }],
                schema: schema, settings: { interval: 15, view: "full", sort: "a", colour: true, number: "b", after: false, last: true },
                settingChoices: ({}), status: PluginLogic.statusRows({ status: status, secrets: { service: "acme-unit", label: "Key" } }, { afterKeys: [], numberKeys: [] }),
                secretLabel: "Key", guide: null, tuis: [], opens: "", paneHolder: "", binds: [], requirements: [],
                errors: [], fieldRows: PluginLogic.fieldRows(schema),
                setupLifecycle: { enabled: true, startState: "running", failureExplanation: "" }
            };
        }

        function inked(img, x, y) {
            const bg = Qt.color(Theme.color.surface);
            return Math.abs(img.red(x, y) - Math.round(bg.r * 255)) > 8 || Math.abs(img.green(x, y) - Math.round(bg.g * 255)) > 8
                || Math.abs(img.blue(x, y) - Math.round(bg.b * 255)) > 8;
        }
        function rowInked(img, y, width, from) {
            for (let x = from || 0; x < width; x++) if (inked(img, x, y)) return true;
            return false;
        }
        // A label or a reading with no descender leaves its font's descent
        // blank, since rows stand by the font's lines (FormRow.fontBelow).
        FontMetrics { id: labelMetrics; font.family: Theme.text.label.family; font.pixelSize: Theme.text.label.size }
        readonly property real descent: Math.ceil(labelMetrics.descent)

        // The blank pixel rows of the band that holds the top edge of
        // LOWER's row box: the drawn space between the row above it and
        // LOWER, 0 when ink crosses that edge.
        function gapOver(img, lower) {
            const from = Math.ceil(lower.mapToItem(root, 0, 0).x);
            const width = from + Math.floor(lower.width);
            const edge = Math.floor(lower.mapToItem(root, 0, 0).y);
            if (rowInked(img, edge, width, from)) return 0;
            let top = edge;
            let bottom = edge;
            while (top > 0 && !rowInked(img, top - 1, width, from)) top--;
            while (bottom < img.height - 1 && !rowInked(img, bottom + 1, width, from)) bottom++;
            return bottom - top + 1;
        }

        // The blank pixel rows of the band between UPPER's lowest text line
        // and LOWER's highest: the band that holds the row halfway between
        // them, 0 when ink crosses it. A column whose spacing exceeds the
        // space can put LOWER's own edge inside its ink.
        function gapBetween(img, upper, lower, width) {
            const bottom = upper.mapToItem(root, 0, upper.height - upper.lineBelow()).y;
            const top = lower.mapToItem(root, 0, lower.lineAbove()).y;
            const middle = Math.floor((bottom + top) / 2);
            if (rowInked(img, middle, width)) return 0;
            let from = middle;
            let to = middle;
            while (from > 0 && !rowInked(img, from - 1, width)) from--;
            while (to < img.height - 1 && !rowInked(img, to + 1, width)) to++;
            return to - from + 1;
        }

        // Every row ends on the same edge. A key list's empty message
        // takes the same padding and divider as a setting.
        function test_rows_of_a_group_share_one_edge_data() {
            const all = ["Interval", "View", "Sort", "Colour", "Number", "After", "Last"];
            return [
                { tag: "no group", group: "", labels: all, padding: 0 },
                { tag: "one section", group: "Bar", labels: [SettingValues.PAGE_LABELS.showOnBar].concat(all), padding: 0 },
                { tag: "a theme's padding", group: "", labels: all, padding: 10 }
            ];
        }

        function test_rows_of_a_group_share_one_edge(data) {
            if (data.padding > 0) compare(UnitTheme.override({ groupList: { paddingY: data.padding } }), "ok");
            const cover = createTemporaryObject(coveredPage, root);
            verify(cover !== null);
            cover.page.row = controlRow(data.group);
            const rows = () => descendants(cover.page).filter(item => item.objectName === "fieldRow" && item.visible && item.height > 0);
            const byLabel = label => rows().find(item => item.label === label);
            tryVerify(() => data.labels.every(label => byLabel(label) !== undefined), 2000, "the page draws every row");
            verify(renderedFrame(cover));
            const list = descendants(cover.page).find(item => item instanceof GroupList && descendants(item).includes(byLabel(data.labels[1])));
            const groups = () => Array.from(list.groups).filter(item => item.visible && item.height > 0);
            compare(list.rowStyle, "settings");
            compare(groups().length, data.labels.length, "one list holds the group's rows");
            function verifyClearance(list, line, before, after) {
                const bottom = before.mapToItem(list, 0, before.height).y;
                const top = after.mapToItem(list, 0, 0).y;
                verify(line - bottom >= Theme.groupList.paddingY);
                verify(top - line - Theme.divider.thickness >= Theme.groupList.paddingY);
            }
            groups().forEach((group, i) => {
                const label = data.labels[i];
                verify(descendants(group).includes(byLabel(label)), label + " keeps its place");
                compare(group.mapToItem(list, 0, 0).x, 0);
                compare(group.width, list.width);
                const row = byLabel(label);
                compare(row.mapToItem(list, row.valueX + row.valueExtent, 0).x, list.width, label + "'s control ends on the one edge");
                if (i === 0) compare(group.mapToItem(list, 0, 0).y, Theme.groupList.paddingY);
                else verifyClearance(list, list.hairlines[i - 1], groups()[i - 1], group);
            });
            const notes = rows().filter(item => item.label === "").sort((a, b) => a.mapToItem(root, 0, 0).y - b.mapToItem(root, 0, 0).y);
            compare(notes.length, 2, "the page draws the sentence of each key list with no key");
            for (const note of notes) {
                const group = groups().find(item => descendants(item).includes(note));
                compare(group.rowStyle, "settings");
                const parts = Array.from(group.groups).filter(item => item.visible && item.height > 0);
                compare(parts.length, 2);
                compare(group.hairlines.length, 1);
                verifyClearance(group, group.hairlines[0], parts[0], parts[1]);
            }
        }

        // A column of bare FormRows leaves the same drawn space between its
        // rows as a column of Fields, `stack.page`, by the one rule a Field
        // stands by (FormRow `inkTop`), whatever the column's spacing, and
        // each row box stays `row.height`. Spaced by their boxes, the rows
        // stand apart by the column's spacing and what each control leaves
        // blank in its box.
        function test_bare_rows_stand_one_step_apart_by_ink_data() {
            return [
                { tag: "row spacing", spacing: "row", step: 0 },
                { tag: "group spacing", spacing: "group", step: 0 },
                { tag: "a theme's step", spacing: "group", step: 20 },
                { tag: "a reading taller than the level slider's glyph", spacing: "row", step: 0, label: 24 }
            ];
        }

        function test_bare_rows_stand_one_step_apart_by_ink(data) {
            if (data.step > 0) compare(UnitTheme.override({ stack: { page: data.step } }), "ok");
            if (data.label !== undefined) compare(UnitTheme.override({ text: { value: { size: data.label } } }), "ok");
            const cover = createTemporaryObject(coveredBare, root, { spacing: Theme.stack[data.spacing] });
            verify(cover !== null);
            verify(renderedFrame(cover));
            const rows = cover.rows.children.filter(item => item.objectName === "fieldRow");
            compare(rows.length, 10);
            for (const row of rows.filter(row => row.warning === "")) compare(row.boxHeight, Theme.row.height, row.label + " keeps the row box");
            const img = grabImage(root);
            const gaps = rows.slice(1).map((row, i) => ({ pair: rows[i].label + "/" + row.label, gap: gapBetween(img, rows[i], row, cover.rows.width) }));
            const want = Theme.stack.page;
            const read = gaps.map(entry => entry.pair + " " + entry.gap).join(", ");
            for (const entry of gaps)
                verify(entry.gap >= want - 1 && entry.gap <= want + 1 + descent, "every bare row stands " + want + " blank rows under the one above: " + read);
        }

        // A group list's first row reads no row of its own list above it,
        // so it stands by the row above the list: one `stack.page` of blank
        // rows under it, as rows of one column do. Spaced by its box, it
        // stands farther.
        function test_group_list_first_row_stands_one_step_under_the_row_above() {
            const cover = createTemporaryObject(coveredGroup, root);
            verify(cover !== null);
            const first = () => descendants(cover.rows).find(item => item.objectName === "fieldRow" && item.label === "First in list");
            tryVerify(() => first() !== undefined, 2000, "the list draws its first row");
            verify(renderedFrame(cover));
            const gap = gapOver(grabImage(root), first());
            verify(Math.abs(gap - Theme.stack.page) <= 1, "the list's first row stands " + Theme.stack.page + " blank rows under the row above the list: " + gap);
        }

        // Two requirement rows of a Details Tools section stand one
        // `stack.page` of blank rows apart, as FormRow spaces any two rows,
        // and a theme's step moves it. Each wrapped in a Column of its own, a
        // row finds no row above it and stands by its column's spacing
        // whatever the step: 16 blank
        // rows on the Updates page, 21 here (VGS-2253).
        function test_requirement_rows_stand_one_step_apart_by_ink_data() {
            return [
                { tag: "the default step", step: 0 },
                { tag: "a theme's step", step: 32 }
            ];
        }

        function test_requirement_rows_stand_one_step_apart_by_ink(data) {
            if (data.step > 0) compare(UnitTheme.override({ stack: { page: data.step } }), "ok");
            const cover = createTemporaryObject(coveredTools, root);
            verify(cover !== null);
            const second = () => descendants(cover.rows).find(item => item.label === "Timeshift" && item.keyValueRow === true);
            tryVerify(() => second() !== undefined && second().height > 0, 2000, "the section draws its second tool");
            verify(renderedFrame(cover));
            const gap = gapOver(grabImage(root), second());
            verify(Math.abs(gap - Theme.stack.page) <= 1, "the second tool stands " + Theme.stack.page + " blank rows under the first: " + gap);
        }

        // Each shown key/value row of COLUMN, in its children's order, the
        // FormRow that measures it, and whether each stands under the one
        // before it.
        function orderedRows(column) {
            return column.children.filter(child => child.keyValueRow === true && child.visible);
        }
        function formRowOf(item) {
            return item.objectName === "fieldRow" ? item : item.children.find(child => child.objectName === "fieldRow");
        }
        function eachUnderTheOneBefore(column) {
            const rows = orderedRows(column);
            return rows.every((row, i) => {
                const above = formRowOf(row).rowAbove;
                return i === 0 ? above === null : above !== null && above.item === rows[i - 1];
            });
        }
        function readOrder(column) {
            return orderedRows(column).map(row => {
                const above = formRowOf(row).rowAbove;
                return row.label + "<" + (above === null ? "none" : above.item.label);
            }).join(", ");
        }
        function labelsOf(column) { return orderedRows(column).map(row => row.label).join(""); }

        function reorder_data() {
            return [{ tag: "bare rows", rows: reorderedBare }, { tag: "fields", rows: reorderedFields }];
        }

        // A Repeater that moves its rows changes no `children` of their
        // column: each row still stands under the row now above it, a row
        // under two that swap and a row that had no row above alike, and
        // the run logs no binding loop, which fails the file.
        function test_rows_follow_a_reorder_of_their_column_data() { return reorder_data(); }
        function test_rows_follow_a_reorder_of_their_column(data) {
            order.clear();
            for (const name of ["A", "B", "C"]) order.append({ name: name });
            const column = createTemporaryObject(data.rows, root);
            tryVerify(() => eachUnderTheOneBefore(column), 2000, "each row stands under the one before it: " + readOrder(column));
            const placed = orderedRows(column)[2].y;
            order.move(0, 1, 1);
            tryVerify(() => labelsOf(column) === "BAC", 2000, "the Repeater reorders its rows");
            tryVerify(() => eachUnderTheOneBefore(column), 2000, "a row under two that swap stands under the one now above it: " + readOrder(column));
            compare(orderedRows(column)[2].y, placed, "the row under the two that swap keeps its place");
            order.move(2, 0, 1);
            tryVerify(() => labelsOf(column) === "CBA", 2000, "the Repeater reorders its rows");
            tryVerify(() => eachUnderTheOneBefore(column), 2000, "a row that had no row above stands under the one moved above it: " + readOrder(column));
        }

        // A move, then a change the rows read: the first row takes a line
        // under it, which re-spaces the rows under it in their new order.
        function test_a_change_after_a_reorder_respaces_the_rows_data() { return reorder_data(); }
        function test_a_change_after_a_reorder_respaces_the_rows(data) {
            order.clear();
            for (const name of ["P", "X", "Y"]) order.append({ name: name });
            const column = createTemporaryObject(data.rows, root);
            tryVerify(() => eachUnderTheOneBefore(column), 2000, "each row stands under the one before it: " + readOrder(column));
            order.move(2, 1, 1);
            tryVerify(() => labelsOf(column) === "PYX", 2000, "the Repeater reorders its rows");
            tryVerify(() => eachUnderTheOneBefore(column), 2000, "each row stands under the one now above it: " + readOrder(column));
            const rows = orderedRows(column);
            const first = rows[0];
            const next = formRowOf(rows[1]);
            if (first.objectName === "fieldRow") first.warning = "Overridden by policy";
            else first.hint = "Overridden by policy";
            tryVerify(() => eachUnderTheOneBefore(column), 2000, "each row stands under the one before it: " + readOrder(column));
            const gap = () => next.mapToItem(column, 0, next.lineAbove()).y - first.mapToItem(column, 0, first.height - first.lineBelow()).y;
            tryVerify(() => Math.abs(gap() - Theme.stack.page) <= 1, 2000, "the row stands one step under the line: " + gap());
        }

        // The first row of ink in LABEL's box.
        function inkTop(img, label) {
            const at = label.mapToItem(root, 0, 0);
            for (let y = Math.floor(at.y); y < at.y + label.height; y++)
                for (let x = Math.floor(at.x); x < at.x + label.width; x++) if (inked(img, x, y)) return y;
            return -1;
        }

        // A text line counts from its capital top to its font's descent
        // line, so rows of text keep one pitch whatever their values and
        // hints hold: the labels' capitals stand as far apart under a hint
        // with descenders as under one without, and under a value with
        // descenders, tall glyphs or neither. Read by their glyphs, as
        // Section reads a heading's space, the labels stood 48 and 50 px
        // apart under the two hints and 30, 31 and 29 px under the values,
        // under scripts/qml-unit.sh on 732f0dae5.
        function test_text_rows_keep_one_pitch_whatever_they_read() {
            const cover = createTemporaryObject(coveredText, root);
            verify(cover !== null);
            verify(renderedFrame(cover));
            const img = grabImage(root);
            const labels = cover.rows.children.map(field => semanticLabelItems(field).find(child => child.objectName === "fieldLabel"));
            const tops = labels.map(label => inkTop(img, label));
            verify(tops.every(top => top >= 0), "every label draws: " + tops.join(", "));
            const pitch = tops.slice(1).map((top, i) => top - tops[i]);
            fuzzyCompare(pitch[0], pitch[1], 1, "under a hint with descenders as without: " + pitch.join(", "));
            verify(pitch.slice(2).every(step => step === pitch[2]), "under values with descenders, tall glyphs or neither: " + pitch.join(", "));
        }

        function fieldRowOf(item, label) { return descendants(item).find(child => child.objectName === "fieldRow" && child.visible && semanticLabelItems(child).some(owner => displayedText(owner) === label)); }

        // The value a label draws, its line breaks read as the spaces they
        // stand for.
        function seen(text) {
            return text.replace(/\n/g, " ");
        }
        // The text before each hyphen of LABEL's text that ends a drawn
        // line while more of the word follows on the next one.
        function breaksAfterHyphen(label) {
            const twin = createTemporaryObject(layoutTwin, root, { width: label.width, wrapMode: label.wrapMode, font: label.font, text: label.text });
            compare(twin.lineCount, label.lineCount, "the twin lays the text out as the label does");
            const text = label.text;
            const broken = [];
            for (let i = 0; i < text.length; i++) {
                if (text[i] !== "-") continue;
                const next = i + 1;
                if (next >= text.length || text[next] === " " || text[next] === "\n") continue;
                if (twin.positionToRectangle(next).y > twin.positionToRectangle(i).y) broken.push(seen(text.slice(Math.max(0, i - 12), i + 1)));
            }
            return broken;
        }
        // The lines of LABEL's text holding a space that it draws over
        // more than one line: its own wrap breaks only a word wider than
        // itself.
        function rewrapped(label) {
            const twin = createTemporaryObject(layoutTwin, root, { width: label.width, wrapMode: label.wrapMode, font: label.font, text: label.text });
            compare(twin.lineCount, label.lineCount, "the twin lays the text out as the label does");
            const broken = [];
            let start = 0;
            for (const line of label.text.split("\n")) {
                const end = start + line.length - 1;
                if (line.indexOf(" ") !== -1 && twin.positionToRectangle(end).y > twin.positionToRectangle(start).y) broken.push(line);
                start += line.length + 1;
            }
            return broken;
        }
        function readsInFull(label, value, where) {
            compare(seen(label.text), value, where + " draws the whole value");
            compare(label.truncated, false, where + " elides the value");
            verify(label.lineCount > 1, where + " wraps a value wider than itself: " + label.lineCount + " line");
            compare(breaksAfterHyphen(label), [], where + " breaks no line after a hyphen");
            compare(rewrapped(label), [], where + " draws each line of words it was handed on one line");
            verify(label.contentWidth <= label.width + 0.5, where + " draws no line wider than itself: " + label.contentWidth + " in " + label.width);
        }

        // The long-value rows in a window on the screen at SCALE, which a
        // device-pixel font can lay out on other lines than at 1x.
        function longAt(scale) {
            const screen = Qt.application.screens[scale - 1];
            const window = createTemporaryObject(scaledWindow, null, { screen: screen, x: screen.virtualX + 10, y: screen.virtualY + 10 });
            window.visible = true;
            const cover = createTemporaryObject(coveredLong, window.contentItem);
            verify(cover !== null);
            compare(cover.Screen.devicePixelRatio, scale, "the rows draw at their screen's scale");
            return cover;
        }

        function test_a_long_value_elides_at_one_line_height_data() {
            return [{ tag: "1x", scale: 1 }, { tag: "2x", scale: 2 }];
        }

        function test_a_long_value_elides_at_one_line_height(data) {
            const cover = longAt(data.scale);
            const select = selectOf(cover.long);
            const shown = select.contentItem;
            verify(renderedFrame(cover));
            compare(select.height, Theme.textField.height, "the long value holds the one-line control height");
            compare(shown.lineCount, 1, "the closed select shows one line");
            verify(shown.truncated, "the value is elided");
            compare(select.Accessible.name, root.longCodex, "a screen reader reads the plain value");
            const chevron = select.indicator.y + select.indicator.height / 2;
            fuzzyCompare(chevron, select.height / 2, 1, "the chevron stands beside the value");
            const label = labelOf(cover.long);
            const middle = label.mapToItem(select, 0, label.height / 2).y;
            verify(middle >= 0 && middle <= select.height, "the label stands beside the value: " + middle);
        }

        function test_a_long_value_reads_in_full_in_the_open_list_data() {
            return [{ tag: "1x", scale: 1 }, { tag: "2x", scale: 2 }];
        }

        // Each list entry too long for the list reads in full the same way,
        // a word wider than the entry wrapping inside it.
        // The unit stand-in positions no window, so the test puts the
        // list's window on its select's screen.
        function test_a_long_value_reads_in_full_in_the_open_list(data) {
            const cover = longAt(data.scale);
            const select = selectOf(cover.long);
            const screen = Qt.application.screens[data.scale - 1];
            const window = selectListWindow(select);
            window.screen = screen;
            window.x = screen.virtualX + 10;
            window.y = screen.virtualY + 10;
            select.openList();
            try {
                const list = selectList(select);
                tryCompare(list.Screen, "devicePixelRatio", data.scale, 1000, "the list draws at its screen's scale");
                // The list's window lays its content out once it shows.
                tryVerify(() => list.width >= select.width - 2 * Theme.border.thin - 0.5, 1000, "the list is as wide as the control: " + list.width);
                for (const index of [1, 2, 5]) {
                    list.positionViewAtIndex(index, ListView.Contain);
                    tryVerify(() => list.itemAtIndex(index) !== null, 1000, "the list builds entry " + index);
                    const entry = list.itemAtIndex(index);
                    const title = descendants(entry).find(child => child.role === "menuItem" && child.visible);
                    const value = select.model[index].value;
                    readsInFull(title, value, "entry " + index);
                    verify(title.mapToItem(entry, 0, title.contentHeight).y <= entry.height + 0.5, "entry " + index + " holds every line");
                    compare(entry.Accessible.name, value, "a screen reader reads entry " + index + "'s plain value");
                }
            } finally {
                // Release the native grab before temporary-window teardown,
                // including when a glyph assertion stops this case early.
                closeSelectPopup(select);
            }
        }

        function test_a_hyphen_moves_no_line_data() {
            return [{ tag: "closed 1x", list: false, scale: 1 }, { tag: "closed 2x", list: false, scale: 2 },
                { tag: "list 1x", list: true, scale: 1 }, { tag: "list 2x", list: true, scale: 2 }];
        }

        // A value's first line stands at the interface font's own height
        // whether or not it holds a hyphen: closed and as a list entry, a
        // hyphenated value's first baseline stands where an unhyphenated
        // one's does, wrapped or on one line. A word joiner put after each
        // hyphen, which the interface font did not map, was laid out in a
        // fallback font, whose taller ascent dropped the line 1.5 px.
        function test_a_hyphen_moves_no_line(data) {
            const cover = longAt(data.scale);
            const select = selectOf(cover.long);
            const pairs = [[root.longCodex, root.longPlain], [root.shortHyphen, ""]];
            let baseline = value => {
                cover.long.value = value;
                const shown = select.contentItem;
                return shown.mapToItem(select, 0, shown.baselineOffset).y;
            };
            if (data.list) {
                const screen = Qt.application.screens[data.scale - 1];
                const window = selectListWindow(select);
                window.screen = screen;
                window.x = screen.virtualX + 10;
                window.y = screen.virtualY + 10;
                select.openList();
                const list = selectList(select);
                tryCompare(list.Screen, "devicePixelRatio", data.scale, 1000, "the list draws at its screen's scale");
                tryVerify(() => list.width >= select.width - 2 * Theme.border.thin - 0.5, 1000, "the list is as wide as the control: " + list.width);
                baseline = value => {
                    const index = select.model.findIndex(option => option.value === value);
                    list.positionViewAtIndex(index, ListView.Contain);
                    tryVerify(() => list.itemAtIndex(index) !== null, 1000, "the list builds entry " + index);
                    const entry = list.itemAtIndex(index);
                    const title = descendants(entry).find(child => child.role === "menuItem" && child.visible);
                    return title.mapToItem(entry, 0, title.baselineOffset).y;
                };
            }
            for (const pair of pairs)
                compare(baseline(pair[0]), baseline(pair[1]), "\"" + pair[0] + "\" stands on the line of \"" + pair[1] + "\"");
        }

        // The rows around an elided choice keep the same ink gap as other
        // key/value rows (design-system § Layout).
        function test_rows_around_a_long_value_stand_one_step_apart_by_ink() {
            const cover = createTemporaryObject(coveredLong, root);
            verify(cover !== null);
            verify(renderedFrame(cover));
            const img = grabImage(root);
            const width = cover.rows.width;
            const row = (field, label) => fieldRowOf(field, label);
            const gaps = [["Before/Review command", gapBetween(img, row(cover.before, "Before"), row(cover.long, "Review command"), width)], ["Review command/After", gapBetween(img, row(cover.long, "Review command"), row(cover.after, "After"), width)]];
            const read = gaps.map(entry => entry.join(" ")).join(", ");
            for (const entry of gaps)
                verify(Math.abs(entry[1] - Theme.stack.page) <= 1, "each row stands " + Theme.stack.page + " blank rows under the one above: " + read);
        }

        // An Add entry ends a status-fed select's list, led by the plus
        // mark; choosing it asks for the screen and stores nothing. A
        // preview field draws the entry action on each offer, never on the
        // Add entry, and pressing it plays that offer and stores nothing.
        function test_an_add_entry_ends_the_list_and_stores_nothing() {
            const offering = createTemporaryObject(offeringField, root);
            verify(offering !== null);
            const select = selectOf(offering);
            compare(select.model.map(entry => entry.label), ["OpenAI, key 1", "OpenAI, key 2", "Add a key"]);
            compare([select.iconAt(0), select.iconAt(2)], ["", "plus"]);
            compare([select.actionAt(0), select.actionAt(1), select.actionAt(2)], [true, true, false], "each offer plays; the Add entry does not");
            select.choose(2);
            compare([offering.adds, offering.written, select.currentIndex], [1, [], 0], "the Add entry asks for its screen, stores nothing and keeps the choice");
            select.entryActionActivated(1);
            compare([offering.previews, offering.written], [["k2"], []], "a preview plays its offer and stores nothing");
            select.choose(1);
            compare(offering.written, ["k2"], "an offer still stores itself");
        }

        function test_a_wrapped_entry_keeps_its_action_on_the_first_line_data() {
            return [{ tag: "1x", scale: 1 }, { tag: "2x", scale: 2 }];
        }

        // An entry that wraps keeps its entry action's button centred on
        // its first line, where a one-line entry's button centres, beside
        // the text it plays rather than between its lines.
        function test_a_wrapped_entry_keeps_its_action_on_the_first_line(data) {
            const screen = Qt.application.screens[data.scale - 1];
            const window = createTemporaryObject(scaledWindow, null, { screen: screen, x: screen.virtualX + 10, y: screen.virtualY + 10 });
            window.visible = true;
            const offering = createTemporaryObject(offeringField, window.contentItem, { choices: [{ label: "OpenAI, key 1", value: "k1", offer: "k1" }, { label: root.longPlain, value: "k2", offer: "k2" }] });
            verify(offering !== null);
            const select = selectOf(offering);
            const listWindow = selectListWindow(select);
            listWindow.screen = screen;
            listWindow.x = screen.virtualX + 10;
            listWindow.y = screen.virtualY + 10;
            select.openList();
            try {
                const list = selectList(select);
                tryCompare(list.Screen, "devicePixelRatio", data.scale, 1000, "the list draws at its screen's scale");
                tryVerify(() => list.width >= select.width - 2 * Theme.border.thin - 0.5, 1000, "the list is as wide as the control: " + list.width);
                const buttonCentre = index => {
                    tryVerify(() => list.itemAtIndex(index) !== null, 1000, "the list builds entry " + index);
                    const entry = list.itemAtIndex(index);
                    const button = descendants(entry).find(child => child instanceof Loader && child.active).item;
                    return { entry: entry, centre: button.mapToItem(entry, 0, button.height / 2).y };
                };
                const short = buttonCentre(0);
                const long = buttonCentre(1);
                const title = descendants(long.entry).find(child => child.role === "menuItem" && child.visible);
                verify(title.lineCount > 1, "the long entry wraps: " + title.lineCount + " line");
                fuzzyCompare(long.centre, short.centre, 0.5, "the wrapped entry's button centres where a one-line entry's does, on its first line");
            } finally {
                closeSelectPopup(select);
            }
        }

        // Play on the first voice, which stands for the unset voice, plays
        // that voice by its own id; an unavailable stored voice draws no
        // speaker.
        function test_a_preview_plays_the_offer_not_the_stored_value() {
            const field = createTemporaryObject(voiceField, root);
            verify(field !== null);
            const select = selectOf(field);
            compare([select.actionAt(0), select.actionAt(1), select.actionAt(2)], [true, true, false], "each offer plays; the unavailable voice does not");
            select.entryActionActivated(0);
            compare(field.previews, ["af_heart"], "the first offer plays its own voice");
        }

        // With no offer the list holds the Add entry alone, under the
        // field's placeholder.
        function test_an_add_entry_alone_under_the_placeholder() {
            const offering = createTemporaryObject(offeringField, root, { choices: [], value: "" });
            const select = selectOf(offering);
            compare(select.model.map(entry => entry.label), ["Add a key"]);
            verify(select.showsPlaceholder, "the placeholder reads while nothing is chosen");
            compare(select.currentText, "");
        }

        function test_a_status_choice_without_custom_reads_unavailable() {
            const select = selectOf(plainFed);
            compare(select.count, plainFed.choices.length, "no row follows the choices");
            compare(select.currentIndex, 2, "the configured value reads its unavailable row");
            compare(select.currentText, plainFed.choices[2].label);
            verify(!plainFed.customVisible, "no custom editor shows");
            compare(shownCustomText(plainFed), null);
            verify(displayedTextItems(plainFed).some(item => displayedText(item) === SettingValues.CHOICE_MISSING), "the help says why the choice does not read");
        }

        function test_offline_choices_lock_only_live_offers() {
            const reason = "Turn on this plugin first.";
            plainFed.liveReason = reason;
            customFed.liveReason = reason;
            try {
                compare(selectOf(plainFed).disabledReason, reason);
                const select = selectOf(customFed);
                verify(!select.lock.locked);
                compare(select.count, 1);
                compare(select.textAt(0), "Custom…");
            } finally {
                plainFed.liveReason = "";
                customFed.liveReason = "";
            }
        }

        // A field of a plugin that is off: its published choices are gone, so
        // the row says why once and draws no control.
        function test_an_unread_choice_draws_its_reason_alone_data() {
            return [
                { tag: "stored choice", value: "gone", choices: [{ label: "Saved choice", value: "gone", missing: true }] },
                { tag: "unset choice", value: "", choices: [] }
            ];
        }
        function test_an_unread_choice_draws_its_reason_alone(data) {
            const held = { value: plainFed.value, choices: plainFed.choices };
            try {
                plainFed.value = data.value;
                plainFed.choices = data.choices;
                plainFed.editable = false;
                const texts = () => displayedTextItems(plainFed).map(item => displayedText(item));
                tryVerify(() => selectOf(plainFed) === undefined, 2000, "no control is drawn");
                compare(texts().filter(text => text === SettingValues.CHOICE_UNREAD).length, 1);
                verify(texts().indexOf("Saved choice") === -1 && texts().indexOf("None found yet") === -1, texts().join(" | "));
            } finally {
                plainFed.editable = true;
                plainFed.value = held.value;
                plainFed.choices = held.choices;
            }
            tryVerify(() => selectOf(plainFed) !== undefined, 2000, "the control returns with the plugin");
        }

        // Several choices open a menu from the same control a single one has,
        // so every drop-down keeps its arrow at the right.
        function test_joined_presets_draw_as_every_select_does() {
            const select = selectOf(languages);
            compare(select.currentText, "English");
            verify(select.indicator.x > select.width / 2, "the arrow stands at the right");
            const menu = languageMenu();
            select.forceActiveFocus();
            keyClick(Qt.Key_Return);
            try { compare(menu.opened && select.listOpen, true); }
            finally { menu.close(); }
            languages.editable = false;
            compare([select.enabled, select.lock.locked], [false, false], "off, it fades as a single choice does");
        }
    }
}
