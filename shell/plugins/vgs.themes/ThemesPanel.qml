import QtQuick
import qs.Commons
import qs.Ui
import "BrowserLogic.js" as BrowserLogic

// Read retained runner state on open so a panel closed during an apply
// still shows the result when reopened.
Item {
    id: root

    property var shell: null
    property var packages: []
    // The last list's theme file: its state, its named package and whether
    // it is modified; null before the list arrives or after it failed.
    property var file: null
    property string listReason: ""
    property var catalogEntries: []
    property string catalogReason: ""
    // Follow the core's apply and download state directly, including a
    // result from elsewhere that writes no new theme or browser data.
    readonly property var last: shell === null ? ({ applying: null, result: null, downloading: null }) : shell.theme.last
    // The package a click asked for and the refusal `apply` answered at
    // once, or null; shown on its row until the next click.
    property var refusal: null
    readonly property string wallpaperName: wallpaper.path === "" ? "" : wallpaper.path.slice(wallpaper.path.lastIndexOf("/") + 1)
    readonly property string downloadProgress: BrowserLogic.progressText(last.downloading)
    property bool stepping: false
    // Why the last wallpaper step failed, "" when it did not; shown until
    // the next click.
    property string stepProblem: ""
    property string catalogAction: ""
    // The catalog action kind: "install", "wallpapers" or "".
    property string catalogActionKind: ""
    // The last catalog action problem, or null. Shown on its catalog row.
    property var catalogProblem: null
    property string tuiProblem: ""
    readonly property bool canStep: wallpaper.path !== "" && !stepping
    property string currentKey: ""
    property Item initialFocus: themeList
    readonly property var installedKeys: packages.map(p => keyOf("installed", p))
    readonly property var catalogKeys: catalogEntries.map(e => keyOf("catalog", e))
    readonly property var rowKeys: installedKeys.concat(catalogKeys)

    // The panel takes no payload; what a summoner passes is ignored.
    function open(payloadJson) {
        refresh();
        Qt.callLater(() => {
            ensureCurrentKey();
        });
    }
    function close() {}

    function refresh() {
        const known = shell.theme.listing;
        const data = browserData.snapshot;
        // Fill the first view once, with both sections and the selection ready.
        themeBody.hold(() => {
            const nextPackages = known === null ? [] : known.packages;
            if (rowsChanged(packages, nextPackages)) packages = nextPackages;
            file = known === null ? null : known.file;
            if (data !== null) {
                listReason = data.listReason;
                catalogReason = data.catalog.reason === null ? "" : data.catalog.reason;
                const nextEntries = data.catalog.entries === null ? [] : data.catalog.entries;
                if (rowsChanged(catalogEntries, nextEntries)) catalogEntries = nextEntries;
            }
            ensureCurrentKey();
        });
    }

    // A new snapshot can carry the same rows, for example after an image read.
    function rowsChanged(current, next) {
        return current !== next && (current.length !== next.length || JSON.stringify(current) !== JSON.stringify(next));
    }

    function labelAt(index) {
        const row = index < packages.length ? packages[index] : catalogEntries[index - packages.length];
        return row === undefined ? "" : row.name;
    }

    function refreshCatalog() {
        browserData.refresh();
    }

    function apply(name) {
        const reply = shell.theme.apply(name, result => root.refresh());
        refusal = reply === "ok" ? null : { name: name, reply: reply };
        if (reply !== "ok") console.warn("themes panel: " + reply);
        return reply;
    }

    // Move to the applied package's `next` or `previous` wallpaper; answers
    // the capability's reply. `done` never runs before the reply.
    function step(direction) {
        stepProblem = "";
        const reply = shell.theme.background(direction, result => {
            root.stepping = false;
            if (result.state !== "ok") root.stepProblem = "The wallpaper could not be changed. " + BrowserLogic.reasonText(result.reason);
        });
        if (reply !== "ok") {
            stepProblem = BrowserLogic.reasonText(reply);
            console.warn("themes panel: " + reply);
            return reply;
        }
        stepping = true;
        return reply;
    }

    function addFromUrl() {
        const reply = shell.tui.open("core/theme-add");
        tuiProblem = reply === "ok" ? "" : BrowserLogic.reasonText(reply);
        if (reply !== "ok") console.warn("themes panel: " + reply);
        return reply;
    }

    function catalogSwatch(entry) {
        const out = {};
        for (const key of Object.keys(entry.palette)) out[key] = Theme.toColor(entry.palette[key]);
        return out;
    }

    function wallpaperText(entry) {
        return entry.imagery === null ? "no wallpapers" : "wallpapers " + BrowserLogic.sizeText(entry.imagery.size);
    }

    function catalogActionLabel(entry) {
        if (!entry.installed) return "Install";
        if (entry.imagery !== null && !entry.imageryInstalled) return "Download wallpapers";
        return "";
    }

    function catalogLines(entry) {
        const lines = [];
        if (catalogProblem !== null && catalogProblem.name === entry.name) lines.push(catalogProblem.message);
        return lines;
    }

    function catalogBusyLabel(entry) {
        if (catalogAction === entry.name && catalogActionKind === "install") return "Installing";
        if ((catalogAction === entry.name && catalogActionKind === "wallpapers") || (last.downloading !== null && last.downloading.name === entry.name))
            return downloadProgress === "" ? "Downloading wallpapers" : downloadProgress;
        return "";
    }


    function displayedKey() {
        for (const p of packages)
            if (p.state === "ok" && p.name === Theme.name) return keyOf("installed", p);
        for (const e of catalogEntries)
            if (e.installed && e.name === Theme.name) return keyOf("catalog", e);
        return "";
    }

    function keyOf(section, row) {
        if (section === "installed") return "installed:" + row.source + "/" + row.name;
        if (section === "catalog") return "catalog:" + row.name;
        throw new Error("themes panel: section=" + section);
    }

    function keyIndex(key) {
        return rowKeys.indexOf(key);
    }

    function ensureCurrentKey() {
        if (rowKeys.length === 0) {
            currentKey = "";
            return;
        }
        if (keyIndex(currentKey) >= 0) return;
        const displayed = displayedKey();
        currentKey = displayed !== "" ? displayed : rowKeys[0];
    }

    function rowItemAt(index) {
        if (index < 0 || index >= rowKeys.length) return null;
        if (index < packages.length) return themeBody.ensure(installedRows, index);
        const slot = themeBody.ensure(catalogRows, index - packages.length);
        return slot === null ? null : slot.row;
    }

    function catalogRowFits(slot) {
        if (layout === null) return false;
        const viewport = layout.scrollArea;
        if (viewport === null) return false;
        const inset = viewport.focusInset + viewport.clipPadding;
        const room = viewport.height - 2 * inset;
        // Track relayout and scrolling through the same offsets as ScrollArea.
        let top = 0;
        for (let item = slot; item !== viewport; item = item.parent) {
            if (item === null) return false;
            top += item.y;
        }
        // A row taller than the viewport must remain readable by scrolling.
        return room > 0 && (slot.height > room || (top >= inset && top + slot.height <= viewport.height - inset));
    }

    function activateRow(index) {
        const item = rowItemAt(index);
        if (item !== null) item.activate();
    }

    function secondaryRow(index) {
        const item = rowItemAt(index);
        return item !== null && item.requestAction();
    }

    function installCatalog(name) {
        catalogProblem = null;
        catalogAction = name;
        catalogActionKind = "install";
        const reply = shell.theme.install(name, result => {
            root.catalogAction = "";
            root.catalogActionKind = "";
            if (result.state !== "ok") root.catalogProblem = { name: name, message: BrowserLogic.problem("install", name, result, root.packages) };
            root.refreshCatalog();
            root.refresh();
        });
        if (reply !== "ok") {
            catalogAction = "";
            catalogActionKind = "";
            catalogProblem = { name: name, message: BrowserLogic.reasonText(reply) };
            console.warn("themes panel: " + reply);
        }
        return reply;
    }

    function downloadCatalogWallpapers(name) {
        catalogProblem = null;
        catalogAction = name;
        catalogActionKind = "wallpapers";
        const reply = shell.theme.wallpapers(name, result => {
            root.catalogAction = "";
            root.catalogActionKind = "";
            if (result.state !== "ok")
                root.catalogProblem = { name: name, message: BrowserLogic.problem("download", name, result, root.packages) };
            root.refreshCatalog();
            root.refresh();
        });
        if (reply !== "ok") {
            catalogAction = "";
            catalogActionKind = "";
            catalogProblem = { name: name, message: BrowserLogic.reasonText(reply) };
            console.warn("themes panel: " + reply);
        }
        return reply;
    }

    WallpaperState { id: wallpaper }
    BrowserData {
        id: browserData
        shell: root.shell
        onSnapshotChanged: if (root.shell !== null) root.refresh()
    }

    // The lines the row of package `name` shows for the last result: the
    // result's own refusal reason, then every target that did not land and
    // was not skipped, with its state and reason as the runner wrote them,
    // and one line per file of the package the apply dropped in favour of
    // the target's template, whatever the target's state. Only the states
    // that mean nothing went wrong are named here, so a state the runner
    // adds is shown without a change to the panel. A row with no `dropped`
    // dropped nothing.
    function resultLines(name) {
        const result = last.result;
        if (result === null || result.theme !== name) return [];
        const quiet = ["written", "unchanged", "skipped"];
        const lines = result.reason === null ? [] : [BrowserLogic.reasonText(result.reason)];
        for (const target of result.targets) {
            if (quiet.indexOf(target.state) === -1)
                lines.push(target.name + ": " + BrowserLogic.reasonText(target.reason));
            for (const file of target.dropped === undefined ? [] : target.dropped)
                lines.push(target.name + " uses the VGS settings for " + file);
        }
        return lines;
    }

    function linesFor(name) {
        const lines = resultLines(name);
        if (refusal !== null && refusal.name === name) lines.push(BrowserLogic.reasonText(refusal.reply));
        return lines;
    }

    // The runner prints a new theme into the file before `done` runs, and
    // the shell's revision moves once it holds it: list again so the rows'
    // `current` and `modified` follow.
    Connections {
        target: Theme
        function onDocumentRevisionChanged() { root.refresh(); }
    }

    implicitWidth: Theme.size.panel.lg
    implicitHeight: layout.implicitHeight

    Surface {
        id: panelSurface
        anchors.fill: parent
    }

    Pane {
        id: layout
        anchors.fill: parent
        container: "panel"
        fitToContent: true
        maximumHeight: Theme.size.panel.maxHeight

        title: "Themes"

        // In the item that holds the theme rows alone, so the pointer on
        // the wallpaper buttons is off the list.
        ListCursor {
            id: themeCursor
            parent: themeList
        }

        // focus-indicator: the ListCursor plate marks the selected theme row.
        Item {
            id: themeList
            width: layout.contentWidth
            implicitHeight: themeBody.implicitHeight
            activeFocusOnTab: true
            focus: true
            Keys.onPressed: event => {
                if (event.modifiers === Qt.AltModifier && event.key === Qt.Key_D) {
                    event.accepted = root.secondaryRow(themeNav.currentIndex);
                    return;
                }
                event.accepted = themeNav.handle(event);
            }

            KeyNav {
                id: themeNav
                count: root.rowKeys.length
                currentIndex: root.keyIndex(root.currentKey)
                wrap: false
                viewHeight: layout.scrollArea.height
                rowHeight: Theme.listItem.height
                labelAt: root.labelAt
                cursor: themeCursor
                flickable: layout.scrollArea
                itemAt: index => root.rowItemAt(index)
                onMoved: index => root.currentKey = root.rowKeys[index]
                onActivated: index => root.activateRow(index)
            }

            // The rows that fill the panel's cap, and the current theme's
            // row with a cap after it, build before the first frame; the
            // rest build behind it.
            FirstView {
                id: themeBody
                width: parent.width
                spacing: layout.bodySpacing
                cap: layout.maximumHeight

                Section {
            id: wallpaperSection
            title: "Wallpaper"
            description: "Use the arrows to change to another wallpaper from this theme."

            Item {
                width: wallpaperSection.width
                implicitHeight: Math.max(wallpaperLabel.lineBox, nextWallpaper.implicitHeight)

                Label {
                    id: wallpaperLabel
                    role: "item"
                    anchors.left: parent.left
                    anchors.right: previousWallpaper.left
                    anchors.rightMargin: Theme.stack.inline
                    y: topForCapCenter(parent.height)
                    elide: Text.ElideMiddle
                    text: root.wallpaperName === "" ? "None" : root.wallpaperName
                }
                IconButton {
                    id: previousWallpaper
                    anchors.right: nextWallpaper.left
                    anchors.rightMargin: Theme.stack.inline
                    anchors.verticalCenter: parent.verticalCenter
                    size: "sm"
                    iconName: "chevron-left"
                    label: "Previous wallpaper"
                    enabled: root.canStep
                    onClicked: root.step("previous")
                }
                IconButton {
                    id: nextWallpaper
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    size: "sm"
                    iconName: "chevron-right"
                    label: "Next wallpaper"
                    enabled: root.canStep
                    onClicked: root.step("next")
                }
            }

            Label {
                role: "hint"
                width: wallpaperSection.width
                visible: text !== ""
                text: root.stepProblem
                color: Theme.color.danger
                wrapMode: Text.Wrap
            }
        }

        Section {
            id: installedSection
            title: "Installed"
            description: "Applies to VGS and the apps you theme with it."

            Label {
                role: "hint"
                width: installedSection.width
                visible: text !== ""
                text: root.listReason === "" ? "" : "The theme list is unavailable. " + BrowserLogic.reasonText(root.listReason)
                color: Theme.color.danger
                wrapMode: Text.Wrap
            }

            // A list asked for during an apply arrives after it, so a
            // panel opened while one runs names it here until then.
            Row {
                spacing: Theme.control.gap
                visible: root.last.applying !== null
                Spinner { anchors.verticalCenter: parent.verticalCenter }
                Label {
                    role: "item"
                    text: "Applying " + root.last.applying
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            FirstView.Rows {
                id: installedRows
                values: root.packages.map(p => Object.assign({ key: p.source + "/" + p.name }, p))
                objectProp: "key"
                target: themeNav.currentIndex < root.packages.length ? themeNav.currentIndex : -1

                ThemeRow {
                    required property var modelData
                    // The section, not `parent`, which is null while the
                    // repeater tears the row down.
                    width: installedSection.width
                    rowKey: root.keyOf("installed", modelData)
                    currentKey: root.currentKey
                    cursor: themeCursor
                    listActiveFocus: themeList.activeFocus
                    name: modelData.name
                    source: modelData.source
                    packageState: modelData.state
                    reason: modelData.reason === null ? "" : BrowserLogic.reasonText(modelData.reason)
                    swatch: modelData.state === "ok" ? root.shell.theme.swatch(modelData.name) : null
                    displayed: modelData.state === "ok" && modelData.name === Theme.name
                    modified: modelData.state === "ok" && modelData.current && root.file !== null && root.file.modified === true
                    applying: modelData.state === "ok" && root.last.applying === modelData.name
                    applicable: modelData.state === "ok" && root.last.applying === null
                    lines: modelData.state === "shadowed" ? [] : root.linesFor(modelData.name)
                    onActivated: root.apply(modelData.name)
                }
            }
        }

        Section {
            id: catalogSection
            title: "Catalog"
            description: "Install a theme before downloading its wallpapers."

            Label {
                role: "hint"
                width: catalogSection.width
                visible: text !== ""
                text: root.catalogReason === "" ? "" : "The theme catalog is unavailable. " + BrowserLogic.reasonText(root.catalogReason)
                color: Theme.color.danger
                wrapMode: Text.Wrap
            }

            FirstView.Rows {
                id: catalogRows
                values: root.catalogEntries
                objectProp: "name"
                target: themeNav.currentIndex - root.packages.length

                Item {
                    id: catalogSlot
                    required property var modelData
                    readonly property alias row: catalogRow
                    width: catalogSection.width
                    implicitHeight: catalogRow.height

                    // Keep the row's full layout height when its contents are clipped.
                    // FirstView builds the same row prefix.
                    Item {
                        width: catalogSlot.width
                        height: root !== null && catalogSlot !== null && root.catalogRowFits(catalogSlot) ? catalogSlot.height : 0
                        clip: height === 0

                        ThemeRow {
                            id: catalogRow
                            readonly property var entry: catalogSlot.modelData
                            width: catalogSlot.width
                            rowKey: root.keyOf("catalog", entry)
                            currentKey: root.currentKey
                            cursor: themeCursor
                            listActiveFocus: themeList.activeFocus
                            name: entry.name
                            source: entry.mode + ", " + root.wallpaperText(entry)
                            packageState: "catalog"
                            swatch: root.catalogSwatch(entry)
                            // The rows lie over the panel's surface, not inside it.
                            hintGround: panelSurface.hintGround
                            installed: entry.installed
                            displayed: entry.installed && entry.name === Theme.name
                            definitionUpdate: entry.definitionUpdate
                            imageryUpdate: entry.imageryUpdate
                            applicable: entry.installed && root.last.applying === null
                            applying: root.last.applying === entry.name
                            actionLabel: root.catalogActionLabel(entry)
                            actionEnabled: root.catalogAction === "" && root.last.applying === null
                            lines: root.catalogLines(entry)
                            busyText: root.catalogBusyLabel(entry)
                            onActivated: root.apply(entry.name)
                            onActionRequested: entry.installed ? root.downloadCatalogWallpapers(entry.name) : root.installCatalog(entry.name)
                        }
                    }
                }
            }
        }

            }
        }

        footer: [
            Column {
                width: layout.contentWidth
                spacing: Theme.stack.row

                Button {
                    width: parent.width
                    variant: "secondary"
                    text: "Add from URL"
                    iconName: "package-plus"
                    onClicked: root.addFromUrl()
                }
                Label {
                    role: "hint"
                    width: parent.width
                    visible: text !== ""
                    text: root.tuiProblem
                    color: Theme.color.danger
                    wrapMode: Text.Wrap
                }
            }
        ]
    }
}
