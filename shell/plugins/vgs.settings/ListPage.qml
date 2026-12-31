import QtQuick
import Quickshell
import qs.Commons
import qs.Ui

// Each plugin that needs the user has the count of its problems on its row
// (SetupState.setupProblems), as its page lists them first.
FocusScope {
    id: page

    // The Settings panel: its rows, its notice and its navigation.
    required property Item panel
    // The cap on this page's Pane, which the window host maps the window
    // at for a long page: Window.maxHeight, or 0 for none.
    property alias maximumHeight: layout.maximumHeight
    property string query: ""
    // The index in `shown` the keyboard has highlighted.
    property int current: 0

    // The rows whose name, id or description holds the query.
    readonly property var shown: {
        const wanted = query.trim().toLowerCase();
        return panel.plugins.filter(p => wanted === "" || [p.name, p.id, p.description].some(t => String(t).toLowerCase().indexOf(wanted) !== -1));
    }
    readonly property alias scrollArea: layout.scrollArea
    // The height the list takes unscrolled with every row: its heading,
    // its rows and the window's insets. The search filter never sizes the
    // window: a filtered list keeps the height it last had with an empty
    // search, the height the window host maps it at, since the search is
    // empty when the list is built.
    readonly property real fitHeight: query === "" ? layout.uncappedHeight : fullHeight
    property real fullHeight: 0

    // RestoreNone keeps the last value while `when` is false
    // (https://doc.qt.io/qt-6/qml-qtqml-binding.html#restoreMode-prop).
    Binding {
        target: page
        property: "fullHeight"
        value: layout.uncappedHeight
        when: page.query === ""
        restoreMode: Binding.RestoreNone
    }
    readonly property alias initialFocus: search

    Keys.onPressed: event => { event.accepted = handleKey(event); }

    // The rows change under a resting pointer, as each status write in the
    // shell publishes them again: it takes no other row until it moves, the
    // pointed row keeps the plate while it stands, and else the cursor lands
    // on the row the keyboard keeps (ListCursor.rebuilt).
    onShownChanged: {
        plate.rebuilt();
        current = Math.max(0, Math.min(current, shown.length - 1));
    }

    function focusSearch(reason) { search.forceActiveFocus(reason === undefined ? Qt.TabFocusReason : reason); }

    function handleKey(event) {
        const accepted = nav.handle(event);
        if (accepted) return true;
        const typed = KeyNavLogic.printable(event.text, event.modifiers);
        if (typed === "" || search.activeFocus) return false;
        focusSearch(Qt.ShortcutFocusReason);
        search.insert(search.cursorPosition, typed);
        return true;
    }

    function openCurrent(reason) {
        if (current >= 0 && current < shown.length) panel.openRow(shown[current].id, reason);
    }

    // The rows' cursor, in the body's scrolling content with the rows.
    ListCursor {
        id: plate
        parent: layout.scrollArea.contentItem
    }

    KeyNav {
        id: nav
        count: page.shown.length
        currentIndex: page.current
        textEntry: true
        viewHeight: layout.scrollArea.height
        rowHeight: Theme.listItem.twoLineHeight
        cursor: plate
        flickable: layout.scrollArea
        itemAt: index => rows.itemAt(index)
        onMoved: index => page.current = index
        onActivated: index => page.openCurrent(Qt.TabFocusReason)
    }

    Pane {
        id: layout
        anchors.fill: parent
        container: "window"
        bodySpacing: 0

        titleContent: [
            PageHeader {
                width: layout.contentWidth
                text: page.panel.title

                trailing: [
                    Row {
                        spacing: Theme.stack.inline
                        anchors.verticalCenter: parent.verticalCenter

                        Button {
                            id: add
                            text: "Add plugin"
                            iconName: "circle-plus"
                            variant: "secondary"
                            onClicked: page.panel.addPlugin()
                        }
                        Button {
                            text: "Reset VGS"
                            iconName: "rotate-ccw"
                            variant: "secondary"
                            onClicked: page.panel.resetVgs()
                        }
                    }
                ]
            }
        ]

        header: [
            Column {
                width: layout.contentWidth
                spacing: Theme.stack.group

                Callout {
                    objectName: "plugins-notice"
                    text: page.panel.notice
                    visible: text !== ""
                    tone: "danger"
                    width: parent.width
                }
                TextField {
                    id: search
                    variant: "search"
                    searchUnderline: false
                    width: parent.width
                    placeholderText: "Search plugins"
                    leadingIcon: "search"
                    focus: true
                    onTextChanged: page.query = text
                    Keys.onPressed: event => { event.accepted = nav.handle(event); }
                }
            }
        ]

        // The empty result: an icon, one line and a way back.
        EmptyState {
            id: empty
            visible: page.shown.length === 0
            width: layout.contentWidth
            iconName: "search-x"
            text: "No plugin matches " + JSON.stringify(page.query.trim())
            actionText: "Clear search"
            onActivated: {
                search.clear();
                search.forceActiveFocus();
            }
        }

        Repeater {
            id: rows
            model: ScriptModel {
                values: page.shown
                objectProp: "id"
            }

            NavigationRow {
                id: entry
                required property var modelData
                required property int index
                // Judged once per row the manager publishes; the search
                // filter and the cursor leave a kept row's data as it was.
                readonly property var problems: SetupState.setupProblems(modelData.status, modelData.requirements, modelData.setupLifecycle, page.panel.installFailures[modelData.id] ?? null)
                readonly property int attention: SetupState.attentionCount(problems)
                width: layout.contentWidth
                text: modelData.name
                secondary: modelData.version + "  " + (modelData.source === "bundled" ? "Included" : "Installed")
                iconName: modelData.icon
                highlighted: index === page.current
                cursor: plate
                onClicked: page.panel.openRow(modelData.id, Qt.MouseFocusReason)
                titleTags: [
                    // The loaders build only badges the row shows. A Loader
                    // takes its item's size and loads local components
                    // synchronously by default; the badge keeps its Tab stop.
                    // https://doc.qt.io/qt-6/qml-qtquick-loader.html
                    Loader {
                        readonly property bool shown: entry.modelData.errors.length > 0
                        property bool built: false

                        // When the last error clears, keep the badge in its
                        // focus scope so it can still consume activation keys
                        // if it held focus. The Row skips the hidden loader.
                        // https://doc.qt.io/qt-6/qml-qtquick-item.html#visible-prop
                        active: shown || built
                        visible: shown
                        anchors.verticalCenter: parent.verticalCenter
                        onLoaded: built = true
                        sourceComponent: Badge {
                            readonly property var problemLines: entry.modelData.errors.map(line => Reply.line(line, page.panel.plugins, ShortcutLabels.shortcutText))
                            tone: SetupState.problemTone(entry.modelData.errors)
                            iconName: "circle-alert"
                            text: String(entry.modelData.errors.length)
                            tooltip: problemLines[0] || ""
                            tooltipDetails: problemLines.slice(1)
                            onTooltipPageActivated: (id, tab) => page.panel.openPage(id, tab)
                        }
                    },
                    Loader {
                        active: entry.attention > 0
                        visible: active
                        anchors.verticalCenter: parent.verticalCenter
                        sourceComponent: Badge {
                            tone: SetupState.attentionTone(entry.problems)
                            text: String(entry.attention)
                            tooltip: SetupState.ATTENTION_TITLE
                            tooltipDetails: entry.problems.filter(problem => problem.kind !== "waiting").map(problem => problem.label)
                        }
                    }
                ]
                accessories: [
                    // keyboard-path: open the row and use the plugin page's Enabled switch
                    Switch {
                        size: "sm"
                        visible: !entry.modelData.alwaysOn
                        checked: entry.modelData.enabled
                        focusPolicy: Qt.NoFocus
                        anchors.verticalCenter: parent.verticalCenter
                        onToggled: {
                            checked = Qt.binding(() => entry.modelData.enabled);
                            page.panel.setEnabled(entry.modelData.id, !entry.modelData.enabled);
                        }
                    }
                ]
            }
        }
    }
}
