import QtQuick
import qs.Commons
import qs.Ui

FocusScope {
    id: root
    property var shell: null
    property var request: ({ id: "", windows: [], remember: false })
    property int tab: 0
    property int selected: 0
    property bool remember: false
    property var region: ({ x: 0, y: 0, width: 0, height: 0 })
    readonly property bool sharing: typeof request.id === "string" && request.id !== ""
    // ShellScreen dimensions are logical pixels, as xdph's region grammar
    // requires; monitor pixels alone would share the wrong area at scale > 1.
    // https://quickshell.org/docs/v0.3.1/types/Quickshell/ShellScreen
    readonly property var screens: shell === null ? [] : shell.screens.all
    readonly property var rows: tab === 1 ? request.windows : screens
    readonly property var current: rows[selected] || null
    readonly property string output: current === null || tab === 1 ? "" : current.name
    readonly property string address: current === null || tab !== 1 ? "" : current.address
    readonly property bool previewReady: preview.item !== null && preview.item.hasContent
    readonly property rect previewRect: previewReady ? preview.item.contentRect : Qt.rect(0, 0, imageBox.width, imageBox.height)
    readonly property var initialFocus: sharing ? tabs : captureControls.item === null ? null : captureControls.item.initialFocus
    readonly property real areaHeight: 4 * Theme.row.height + 3 * Theme.stack.row
    readonly property var hints: ["The app sees the screen or window you share.", "Drag over the preview, or adjust the area below."]
    // The window opens on Screens. Reserve room for every tab's choices
    // under the cap (OverlayState.windowRoom): the taller of
    // the two hints, the longer of the screen and window lists at
    // `listItem.twoLineHeight` a row, or the open list's own height when
    // that is more, and Area's controls. Past the cap Area compacts, then the
    // preview gives up height down to `size.preview.minHeight`; only then
    // the body scrolls. The hint and the preview sit in the pane's header,
    // which stays in place, so the body that scrolls holds only the list and
    // Area's controls, and the preview stays in view beside any row.
    // https://quickshell.org/docs/v0.3.1/guide/size-position/
    readonly property real windowCap: OverlayState.windowRoom(shell === null ? null : shell.screens.current).height
    // Keep the full layout's budget independent of the compact layout it
    // selects. The compact footer can share one line when it has room.
    readonly property real stickyGap: Math.max(Theme.stack.section, pane.stickyGap)
    readonly property real fullFooterHeight: rememberChoice.height + Theme.stack.group + actions.height
    readonly property bool joinedFooter: compactArea && rememberChoice.width + Theme.stack.group + actions.width <= pane.contentWidth
    // The pane's height outside the preview, the list and Area's controls:
    // its insets, the title, the header's tabs with `stack.section` under
    // them and its hint with a group gap under it, the sticky gaps around
    // the body, and the footer, as Pane.headerHeight and Pane.bodyRoom add
    // them up. It reads no Pane height the preview feeds, so no binding
    // loops.
    readonly property real bodyChrome: pane.topPadding + pane.bottomPadding + pane.titleBlockHeight + Theme.stack.titleSpace + tabs.implicitHeight + Theme.stack.section + hintRoom + Theme.stack.group + 2 * stickyGap + fullFooterHeight
    readonly property real hintRoom: Math.max(hint.implicitHeight, otherHint.implicitHeight)
    readonly property real sourcesRoom: Math.max(sources.height, Math.max(screens.length, request.windows.length) * Theme.listItem.twoLineHeight)
    readonly property real choicesHeight: bodyChrome + sourcesRoom + Theme.stack.group
    readonly property real fullPreviewHeight: Math.min(Theme.size.panel.sm, pane.contentWidth * 9 / 16)
    readonly property real fullHeight: choicesHeight + fullPreviewHeight + areaHeight
    readonly property bool compactArea: fullHeight > windowCap
    // The two-column fields stack their labels over the sliders. Measure
    // the grid, including those labels, before the preview takes any room.
    readonly property real areaRoom: areaControls.implicitHeight
    readonly property real compactSavings: 2 * (stickyGap - pane.bodyGap) + fullFooterHeight - pane.footerHeight
    readonly property real choicesRoom: choicesHeight + areaRoom - (compactArea ? compactSavings : 0)
    readonly property real previewHeight: Math.max(Theme.size.preview.minHeight, Math.min(fullPreviewHeight, windowCap - choicesRoom))
    readonly property real sharingHeight: choicesRoom + previewHeight
    // Off a share request the window holds the Capture options at their
    // own size; a share request maps a window of its own (ShareSession).
    implicitWidth: sharing || captureControls.item === null ? Theme.size.window.width : captureControls.item.implicitWidth
    implicitHeight: sharing ? sharingHeight : captureControls.item === null ? 0 : captureControls.item.implicitHeight
    focus: true

    function open(payloadJson) {
        const next = JSON.parse(payloadJson);
        if (sharing && request.id !== next.id) close();
        request = next.id === undefined ? { id: "", windows: [], remember: false } : next;
        // The host opens the window once its `shell` is set, so the
        // options ask for fresh devices here, not as their Loader loads.
        if (!sharing) {
            captureControls.item.open(payloadJson);
            return;
        }
        remember = request.remember;
        switchTab(0);
        // Extend preselects the leased screen. The user still confirms
        // with Share, and Capture checks the submitted choice again.
        if (request.preferred) select(screens.findIndex(screen => screen.name === request.preferred));
    }
    function close() { if (shell !== null && sharing) shell.ipc.call("share-close", JSON.stringify({ id: request.id })); }
    onScreensChanged: {
        if (sharing && request.preferred && selected < 0 && tab === 0)
            select(screens.findIndex(screen => screen.name === request.preferred));
    }
    function select(index) {
        if (selected !== index || region.width <= 0) {
            selected = index;
            const screen = screens[index];
            if (tab !== 1 && screen !== undefined) region = { x: 0, y: 0, width: screen.width, height: screen.height };
        }
        revealSelected();
    }
    // Scrolls the body so the selected row shows under the fixed preview. A
    // click first moves the focus into the list, which scrolls a list taller
    // than the body to its top (ScrollArea.revealFocus), so this runs after.
    function revealSelected() {
        const row = sourceRows.itemAt(selected);
        if (row !== null) pane.scrollArea.reveal(row);
    }
    // setCurrentIndex preserves Qt's binding for programmatic requests;
    // page keys update root.tab through currentIndexChanged.
    // https://doc.qt.io/qt-6/qml-qtquick-controls-tabbar.html
    function switchTab(index) { tab = index; tabs.setCurrentIndex(index); region = { x: 0, y: 0, width: 0, height: 0 }; select(0); }
    function share() {
        if (current === null) return;
        let choice;
        if (tab === 1) choice = { type: "window", id: current.id, remember: remember };
        else if (tab === 0) choice = { type: "screen", output: output, remember: remember };
        else choice = { type: "region", output: output, x: region.x, y: region.y, width: region.width, height: region.height, remember: remember };
        shell.ipc.call("share-choice", JSON.stringify({ id: request.id, choice: choice }));
    }
    function setRegion(key, value) {
        const next = Object.assign({}, region);
        next[key] = Math.round(value);
        next.width = Math.min(next.width, current.width - next.x);
        next.height = Math.min(next.height, current.height - next.y);
        region = next;
    }

    // The toggle, the bar widget and Settings Open show the Capture options.
    Loader {
        id: captureControls
        anchors.fill: parent
        active: !root.sharing
        sourceComponent: Component { Options { shell: root.shell } }
    }

    Pane {
        id: pane
        visible: root.sharing
        anchors.fill: parent
        container: "window"
        title: "Share your screen"
        gap: root.compactArea ? Theme.stack.group : Theme.stack.section
        bodySpacing: Theme.stack.group
        // The header stays in place while the body scrolls: the tabs, the
        // hint and the preview of the selected source.
        header: Column {
            width: pane.contentWidth
            Tabs {
                id: tabs
                width: pane.contentWidth
                model: ["Displays", "Windows", "Area"]
                currentIndex: root.tab
                onCurrentIndexChanged: if (currentIndex !== root.tab) root.switchTab(currentIndex)
            }
            // A tab page starts `stack.section` under its tab strip
            // (design-system.md § Layout), as the hint did when the body
            // held it; the sticky header then holds the list that gap less
            // a group gap lower, the room its divider needs.
            Column {
                width: pane.contentWidth
                topPadding: Theme.stack.section
                spacing: Theme.stack.group
                Label {
                    id: hint
                    width: parent.width
                    role: "hint"
                    wrapMode: Text.Wrap
                    text: root.hints[root.tab === 2 ? 1 : 0]
                }
                // Measures the hint the open tab does not show. A hidden Text
                // still lays out its wrapped lines, and Column skips it (Qt
                // 6.12.0 offscreen run, 2026-10-19).
                Label {
                    id: otherHint
                    visible: false
                    width: parent.width
                    role: "hint"
                    wrapMode: Text.Wrap
                    text: root.hints[root.tab === 2 ? 0 : 1]
                }
                // One live stream shows the selected source. The capability lends
                // its component so plugins create no Wayland capture objects.
                Rectangle {
                    id: imageBox
                    width: parent.width
                    height: root.previewHeight
                    color: Theme.color.background
                    radius: Theme.surface.radius
                    clip: true
                    Loader {
                        id: preview
                        anchors.fill: parent
                        sourceComponent: !root.sharing || root.shell === null || root.current === null ? null : root.shell.screencopy.preview
                        onLoaded: {
                            item.output = Qt.binding(() => root.output);
                            item.address = Qt.binding(() => root.address);
                        }
                    }
                    Label {
                        anchors.centerIn: parent
                        role: "hint"
                        visible: !root.previewReady
                        text: root.current === null ? "Nothing to share" : "Loading the preview"
                    }
                    Rectangle {
                        visible: root.tab === 2 && root.current !== null
                        x: root.current === null ? 0 : root.previewRect.x + root.region.x / root.current.width * root.previewRect.width
                        y: root.current === null ? 0 : root.previewRect.y + root.region.y / root.current.height * root.previewRect.height
                        width: root.current === null ? 0 : root.region.width / root.current.width * root.previewRect.width
                        height: root.current === null ? 0 : root.region.height / root.current.height * root.previewRect.height
                        color: "transparent"
                        border.width: Theme.border.thick
                        border.color: Theme.color.accent
                    }
                    // keyboard-path: the four sliders below adjust the same area
                    MouseArea {
                        x: root.previewRect.x
                        y: root.previewRect.y
                        width: root.previewRect.width
                        height: root.previewRect.height
                        enabled: root.tab === 2 && root.current !== null
                        property real startX: 0
                        property real startY: 0
                        PointerCursor {}
                        onPressed: mouse => { startX = mouse.x; startY = mouse.y; }
                        onPositionChanged: mouse => {
                            if (!pressed) return;
                            const a = Math.max(0, Math.min(width, mouse.x));
                            const b = Math.max(0, Math.min(height, mouse.y));
                            const x = Math.floor(Math.min(startX, a) / width * root.current.width);
                            const y = Math.floor(Math.min(startY, b) / height * root.current.height);
                            root.region = { x: x, y: y, width: Math.max(1, Math.floor(Math.abs(a - startX) / width * root.current.width)), height: Math.max(1, Math.floor(Math.abs(b - startY) / height * root.current.height)) };
                        }
                    }
                }
            }
        }

        Column {
            width: pane.contentWidth
            spacing: Theme.stack.group
            // focus-indicator: the list's FocusRing surrounds its one Tab stop
            FocusScope {
                id: sources
                width: parent.width
                height: sourceColumn.implicitHeight
                activeFocusOnTab: true
                // revealFocus starts a list taller than the body at its top
                // when it takes the focus; the selected row comes back after.
                onActiveFocusChanged: if (activeFocus) Qt.callLater(root.revealSelected)
                Keys.onPressed: event => { event.accepted = sourceKeys.handle(event); }
                KeyNav {
                    id: sourceKeys
                    count: root.rows.length
                    currentIndex: root.selected
                    cursor: sourceCursor
                    onMoved: index => root.select(index)
                    onActivated: index => root.share()
                }
                ListCursor { id: sourceCursor }
                Column {
                    id: sourceColumn
                    width: parent.width
                    Repeater {
                        id: sourceRows
                        model: root.rows
                        // keyboard-path: sourceKeys moves and activates the list's selection
                        ContentRow {
                            required property int index
                            required property var modelData
                            width: sourceColumn.width
                            clickable: true
                            text: root.tab === 1 ? modelData.title : modelData.name
                            secondary: root.tab === 1 ? modelData.class : modelData.width + " × " + modelData.height + (modelData.model && modelData.model !== modelData.name ? " · " + modelData.model : "")
                            iconName: root.tab === 1 ? "app-window" : "monitor"
                            cursor: sourceCursor
                            highlighted: index === root.selected
                            focusPolicy: Qt.NoFocus
                            onClicked: { sources.forceActiveFocus(Qt.MouseFocusReason); root.select(index); }
                        }
                    }
                }
                FocusRing { target: sources; targetRadius: Theme.listItem.radius }
            }
            Grid {
                id: areaControls
                width: pane.contentWidth
                visible: root.tab === 2 && root.current !== null
                columns: root.compactArea ? 2 : 1
                columnSpacing: Theme.stack.group
                rowSpacing: Theme.stack.row
                Repeater {
                    model: [{ key: "x", label: "Left" }, { key: "y", label: "Top" }, { key: "width", label: "Width" }, { key: "height", label: "Height" }]
                    FormRow {
                        id: areaField
                        required property var modelData
                        width: (areaControls.width - (areaControls.columns - 1) * areaControls.columnSpacing) / areaControls.columns
                        label: modelData.label + " · " + root.region[modelData.key]
                        Slider {
                            from: modelData.key === "width" || modelData.key === "height" ? 1 : 0
                            to: root.current === null ? 1 : modelData.key === "x" ? root.current.width - 1 : modelData.key === "y" ? root.current.height - 1 : modelData.key === "width" ? root.current.width - root.region.x : root.current.height - root.region.y
                            stepSize: 1
                            value: root.region[modelData.key]
                            onMoved: root.setRegion(modelData.key, value)
                        }
                    }
                }
            }
        }
        footer: Grid {
            width: pane.contentWidth
            columns: root.joinedFooter ? 2 : 1
            verticalItemAlignment: Grid.AlignVCenter
            spacing: Theme.stack.group
            Checkbox { id: rememberChoice; text: "Share the same thing next time"; checked: root.remember; onToggled: root.remember = checked }
            Row {
                id: actions
                spacing: Theme.stack.inline
                Button { text: "Cancel"; variant: "tertiary"; onClicked: root.shell.surfaces.hide("window") }
                Button { text: "Share"; iconName: "screen-share"; variant: "primary"; enabled: root.current !== null; onClicked: root.share() }
            }
        }
    }
}
